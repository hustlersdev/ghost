-- Comm carries every GHOST message between players on the single prefix "GHOST". Each message is a table
-- wrapped in an envelope { v = protocol, t = type, d = payload }, encoded by Codec and sent through AceComm,
-- which splits long text into parts and paces it through ChatThrottleLib.
--
-- Two rules shape this file. The game blocks addon messages during a boss fight on Forever (the reference
-- project's finding, still to be checked in game), so outgoing messages wait in a queue while the hold is on.
-- And C_ChatInfo.SendAddonMessage raises when any argument is a secret value, so nothing secret is ever passed
-- to it.

local ADDON, ns = ...

local Comm = ns:NewModule("Comm")
LibStub("AceComm-3.0"):Embed(Comm)

Comm.PREFIX = "GHOST"

-- The queue is capped so that a long fight with a chatty guild cannot grow it without bound. The oldest
-- message goes first when it is full, since a newer report replaces what an older one said anyway.
Comm.MAX_QUEUE = 100
Comm.MAX_RETRIES = 3
Comm.REFUSED_WAIT = 15
Comm.MAX_GROUP_TEXT = 16000
Comm.MAX_PUBLIC_TEXT = 3000

local handlers = {}
local queue = {}
local refusedAt
local encounterActive = false
local flushTicker
local playerKey
local warnedUpdate = false
-- The release each guildmate's copy last reported, by name.
Comm.versions = {}

------------------------------------------------------------------------------------------------------------
-- Pure helpers, kept on the module so the test harness can reach them
------------------------------------------------------------------------------------------------------------

local function isSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) and true or false
end

-- A payload is walked before it is encoded, because one secret anywhere inside it would make the send raise.
-- Tables nested deeper than eight levels are refused too, since no GHOST message is shaped like that.
local function containsSecret(value, depth)
    if isSecret(value) then return true end
    if type(value) ~= "table" then return false end
    depth = depth or 0
    if depth > 8 then return true end
    for k, v in pairs(value) do
        if isSecret(k) or containsSecret(k, depth + 1) or containsSecret(v, depth + 1) then return true end
    end
    return false
end
Comm._containsSecret = containsSecret

-- AceComm hands over the sender with the realm left off when it is the player's own realm, but GHOST keys
-- everything by the full "Name-Realm", so the realm is put back here.
local function fullName(name, realm)
    return ns:NameKey(name, realm or false)
end
Comm._fullName = fullName

-- The protocol check returns "ok", "newer" (the sender runs a later protocol than ours) or "older".
local function compareProtocol(theirs, ours)
    if type(theirs) ~= "number" then return "older" end
    if theirs > ours then return "newer" end
    if theirs < ours then return "older" end
    return "ok"
end
Comm._compareProtocol = compareProtocol

------------------------------------------------------------------------------------------------------------
-- The hold during boss fights
------------------------------------------------------------------------------------------------------------

-- Every decision about whether a message may leave now goes through this one function, so the probe's
-- findings can change it in one place. Today it holds during a boss encounter and while the client reports a
-- chat messaging lockdown.
-- CompareVersions orders two release versions such as "0.1.0-alpha.5" and "1.0.0": -1 when a is older, 1 when
-- newer and 0 when the same or when either cannot be read, as with a "dev" copy. A pre-release comes before its
-- release, and pre-release parts compare as numbers where both are numbers.
function Comm.CompareVersions(a, b)
    if type(a) ~= "string" or type(b) ~= "string" then return 0 end
    local function parse(v)
        local core, pre = v:match("^(%d+%.%d+%.%d+)%-?(.*)$")
        if not core then return nil end
        local nums = {}
        for n in core:gmatch("%d+") do nums[#nums + 1] = tonumber(n) end
        local parts = {}
        for p in pre:gmatch("[^%.]+") do parts[#parts + 1] = tonumber(p) or p end
        return nums, parts
    end
    local an, ap = parse(a)
    local bn, bp = parse(b)
    if not an or not bn then return 0 end
    for i = 1, 3 do
        if an[i] ~= bn[i] then return an[i] < bn[i] and -1 or 1 end
    end
    if #ap == 0 or #bp == 0 then
        if #ap == #bp then return 0 end
        return #ap == 0 and 1 or -1
    end
    for i = 1, math.max(#ap, #bp) do
        local x, y = ap[i], bp[i]
        if x == nil then return -1 end
        if y == nil then return 1 end
        if x ~= y then
            if type(x) == type(y) then return x < y and -1 or 1 end
            return type(x) == "number" and -1 or 1
        end
    end
    return 0
end

function Comm:IsHeld()
    if encounterActive then return true, "encounter" end
    -- After the game refuses a message, everything waits a while, since the refusal is the surest sign of a
    -- lockdown the flags have not caught up with.
    if refusedAt and GetTime() - refusedAt < Comm.REFUSED_WAIT then return true, "refused" end
    if IsEncounterInProgress and IsEncounterInProgress() then return true, "encounter" end
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
        local ok, locked = pcall(C_ChatInfo.InChatMessagingLockdown)
        if ok and not isSecret(locked) and locked then return true, "lockdown" end
    end
    return false
end

function Comm:QueueSize()
    return #queue
end

local function stopTicker()
    if flushTicker then
        flushTicker:Cancel()
        flushTicker = nil
    end
end

-- A lockdown has no end event that GHOST knows of yet, so while anything waits a slow ticker looks again.
-- It stops as soon as the queue is empty.
local function startTicker()
    if flushTicker or not C_Timer or not C_Timer.NewTicker then return end
    flushTicker = C_Timer.NewTicker(2, function() Comm:Flush() end)
end

------------------------------------------------------------------------------------------------------------
-- Sending
------------------------------------------------------------------------------------------------------------

-- A message pushed out of a full queue is told so, since whoever paces a long sync on onSent would otherwise wait
-- for a callback that never comes.
local function enqueue(item)
    if #queue >= Comm.MAX_QUEUE then
        local dropped = table.remove(queue, 1)
        if dropped.onSent then pcall(dropped.onSent, false) end
    end
    queue[#queue + 1] = item
end

local function transmit(item)
    if item.chat then
        local send = ns.SendChatMessage
        if send then pcall(send, item.chat[1], item.chat[2], nil, item.chat[3]) end
        return true
    end
    local text, err = ns.Codec.Encode(item.envelope)
    if not text then
        if ns.debug then ns:Print("Send failed", item.envelope.t, err) end
        return false
    end
    if ns.debug then ns:Print("Out", item.envelope.t, item.channel, item.target or "", #text .. " bytes") end
    -- AceComm calls back once per part as (its own argument, bytes sent so far, total bytes, whether the game took
    -- the part). The in-game boss test showed the lockdown flag can still read false at the pull, so a message
    -- accepted just before a fight may reach the game during it and be refused. A refused part marks the whole
    -- message, which goes back on the queue once its last part is done, up to Comm.MAX_RETRIES times.
    local refused = false
    local function callback(_, bytesSoFar, total, didSend)
        if didSend == false then refused = true end
        if bytesSoFar < total then return end
        if refused and (item.tries or 0) < Comm.MAX_RETRIES then
            item.tries = (item.tries or 0) + 1
            refusedAt = GetTime()
            if ns.debug then ns:Print("Refused by the game, retrying", item.envelope.t, item.channel) end
            enqueue(item)
            startTicker()
            return
        end
        if ns.debug and refused then ns:Print("Refused by the game", item.envelope.t, item.channel) end
        if not refused and item.channel == "GUILD" then Comm.lastSync = GetServerTime() end
        if item.onSent then item.onSent(not refused) end
    end
    Comm:SendCommMessage(Comm.PREFIX, text, item.channel, item.target, item.prio, callback)
    return true
end

function Comm:Flush()
    if self:IsHeld() then
        if #queue > 0 then startTicker() end
        return
    end
    stopTicker()
    while #queue > 0 do
        local item = table.remove(queue, 1)
        transmit(item)
    end
end

-- Send(type, payload, channel, target, prio, onSent) sends one message. The channel is an addon channel such as
-- "GUILD" or "WHISPER", target is the player for a whisper, and prio is "BULK", "NORMAL" or "ALERT". The
-- optional onSent(didSend) runs once the whole message has been handed to the game, which lets a long sync pace itself.
-- It returns false when the message was refused, and true when it was sent or queued.
function Comm:Send(msgType, payload, channel, target, prio, onSent)
    if type(msgType) ~= "string" or type(channel) ~= "string" then return false end
    if channel == "WHISPER" and type(target) ~= "string" then return false end
    if not self:Allowed(msgType, channel, target and ns:NameKey(target)) then
        if ns.debug then ns:Print("Kept off", channel, msgType) end
        return false
    end
    payload = payload or {}
    if containsSecret(payload) or isSecret(target) or isSecret(channel) then
        if ns.debug then ns:Print("Secret value kept out of", msgType) end
        return false
    end

    local item = {
        envelope = { v = ns.protocol, av = ns.version, t = msgType, d = payload },
        channel = channel,
        target = target,
        prio = prio or "NORMAL",
        onSent = onSent,
    }

    if self:IsHeld() then
        enqueue(item)
        startTicker()
        return true
    end
    return transmit(item)
end

-- Say puts a line in group, guild or whisper chat. In a fight the game may refuse chat as it refuses addon
-- messages, and the in-game boss test saw the lock still on as a fight ends, which is when loot is rolled, so a
-- line waits in the same queue and goes out once the lock lifts.
function Comm:Say(text, chatType, target)
    if type(text) ~= "string" or type(chatType) ~= "string" or not ns.SendChatMessage then return false end
    local item = { chat = { text, chatType, target } }
    if self:IsHeld() then
        enqueue(item)
        startTicker()
        return true
    end
    return transmit(item)
end

------------------------------------------------------------------------------------------------------------
-- Receiving
------------------------------------------------------------------------------------------------------------

-- Register(type, handler) adds a handler that is called as handler(payload, sender, channel), with sender
-- given as the full "Name-Realm". A type may have several handlers.
Comm.PUBLIC = { LFG = true, LFG_ASK = true, RECRUIT_PUB = true }

-- Group channels and whispers reach players outside the guild, so only these message types may use them: a loot
-- roll, a deathroll, a group's soft reserve and a layer swap. Everything else is guild data, which goes on the
-- guild channel or in a whisper to a current guild member only, and is refused anywhere else on the way out and
-- dropped on the way in. tools/guardrails.py checks every send against this list.
Comm.GROUP = {
    ROLL_START = true, ROLL_PASS = true, ROLL_BID = true, ROLL_AWARD = true, ROLL_END = true, ROLL_ASK = true,
    DR_STATE = true, DR_ACT = true, DR_WATCH = true,
    SR_STATE = true, SR_PICK = true, SR_END = true, SR_ASK = true,
    SWAP_REQ = true,
}

-- A guild member is one heard on the guild channel this session, which only guildmates can use, or one in the
-- saved roster who has not left. Before the first roster scan nobody is known, and a whisper is then allowed.
Comm.heardInGuild = {}
-- Players heard on a party or raid channel this session, which shows they run GHOST.
Comm.heardInGroup = {}
function Comm:IsGuildMember(key)
    if key and Comm.heardInGuild[key] then return true end
    local g = ns.GuildData and ns:GuildData()
    local members = g and g.members
    if not members or next(members) == nil then return g ~= nil end
    local m = members[key]
    return m ~= nil and not m.left
end

-- Allowed says whether a message type may go out, or be taken in, on a channel with a player.
function Comm:Allowed(msgType, channel, who)
    -- A player outside any guild, such as one in a pickup run, sends nothing there: the game would refuse it and
    -- hold every other message back for a while.
    if channel == "GUILD" or channel == "OFFICER" then return not IsInGuild or IsInGuild() end
    if channel == "CHANNEL" then return Comm.PUBLIC[msgType] == true end
    if Comm.GROUP[msgType] then return true end
    if channel == "WHISPER" then return self:IsGuildMember(who) end
    return false
end

function Comm:Register(msgType, handler)
    handlers[msgType] = handlers[msgType] or {}
    table.insert(handlers[msgType], handler)
end

function Comm:PlayerKey()
    if not playerKey then playerKey = ns:PlayerKey() end
    return playerKey
end

-- The handler is split from the AceComm callback so that the harness can feed it messages directly.
function Comm:Receive(text, channel, sender)
    if isSecret(text) or isSecret(sender) or isSecret(channel) then return end
    sender = fullName(sender, ns:Realm())
    if not sender or sender == self:PlayerKey() then return end

    -- A message is unpacked before its type can be read, so its size is held to what its channel can carry first:
    -- the guild channel and a guildmate's whisper take a whole sync, a group takes a roll or a soft reserve list,
    -- and the public channel, which anyone on the realm can write to, takes a short listing.
    local limit = Comm.MAX_GROUP_TEXT
    if channel == "GUILD" or channel == "OFFICER" or (channel == "WHISPER" and self:IsGuildMember(sender)) then
        limit = nil
    elseif channel == "CHANNEL" then
        limit = Comm.MAX_PUBLIC_TEXT
    end
    local ok, envelope = ns.Codec.DecodeWithin(text, limit)
    if not ok or type(envelope.t) ~= "string" then return end

    -- Every message carries the sender's release, so a copy learns it is out of date the first time it hears from
    -- a guildmate on a newer one, and says so once for each newer release it hears of.
    Comm.versions[sender] = type(envelope.av) == "string" and envelope.av or nil
    if Comm.CompareVersions(ns.version, envelope.av) < 0
        and Comm.CompareVersions(Comm.newestVersion or ns.version, envelope.av) < 0 then
        Comm.newestVersion = envelope.av
        ns:Print("GHOST " .. envelope.av .. " is out, this copy is " .. tostring(ns.version) .. ", update")
        ns:Fire("NEWER_VERSION", envelope.av, sender)
    end

    local verdict = compareProtocol(envelope.v, ns.protocol)
    if verdict == "newer" then
        -- A later protocol means this copy is out of date. The UI is told once and the message is dropped,
        -- because it may mean something this copy would read wrongly.
        if not warnedUpdate then
            warnedUpdate = true
            Comm.updateNeeded = envelope.v
            ns:Fire("UPDATE_NEEDED", envelope.v, sender)
        end
        return
    elseif verdict == "older" then
        return
    end

    -- The Looking for guild channel is open to anyone on the realm, so only its listing messages are read there,
    -- and from a group or a whisper only what a player outside the guild may send.
    if channel == "RAID" or channel == "PARTY" then Comm.heardInGroup[sender] = true end
    if channel == "GUILD" then
        Comm.heardInGuild[sender] = true
        -- The footer shows when the guild was last heard from or written to.
        Comm.lastSync = GetServerTime()
    end
    if not self:Allowed(envelope.t, channel, sender) then return end

    if ns.debug then ns:Print("In", envelope.t, channel, sender) end
    local list = handlers[envelope.t]
    if not list then return end
    local payload = type(envelope.d) == "table" and envelope.d or {}
    for i = 1, #list do
        local okCall, err = pcall(list[i], payload, sender, channel)
        if not okCall and geterrorhandler then geterrorhandler()(err) end
    end
end

function Comm:OnCommReceived(prefix, text, channel, sender)
    if prefix ~= Comm.PREFIX then return end
    self:Receive(text, channel, sender)
end

------------------------------------------------------------------------------------------------------------
-- Start-up
------------------------------------------------------------------------------------------------------------

function Comm:OnInit()
    self:RegisterComm(Comm.PREFIX, "OnCommReceived")

    ns:On("ENCOUNTER_START", function()
        encounterActive = true
    end)
    ns:On("ENCOUNTER_END", function()
        encounterActive = false
        Comm:Flush()
    end)
    -- A wipe or a reload in the middle of a fight can skip ENCOUNTER_END, so leaving combat and entering the
    -- world both clear the flag when the game no longer reports an encounter.
    local function recheck()
        if encounterActive and not (IsEncounterInProgress and IsEncounterInProgress()) then
            encounterActive = false
        end
        Comm:Flush()
    end
    ns:On("PLAYER_REGEN_ENABLED", recheck)
    ns:On("PLAYER_ENTERING_WORLD", recheck)
end
