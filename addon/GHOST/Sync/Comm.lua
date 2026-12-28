local ADDON, ns = ...

local Comm = ns:NewModule("Comm")
LibStub("AceComm-3.0"):Embed(Comm)

Comm.PREFIX = "GHOST"
Comm.GAME_PREFIX = "GHOSTGAME"
Comm.GAME_TYPES = { PK_STATE = true, PK_ACT = true, PK_HOLE = true, PK_ACK = true, PK_MOVE = true }

Comm.MAX_QUEUE = 100
Comm.MAX_RETRIES = 3
Comm.REFUSED_WAIT = 15
Comm.MAX_GROUP_TEXT = 16000
Comm.MAX_PUBLIC_TEXT = 3000
Comm.SINGLE_PART = 255
Comm.INFLIGHT_WAIT = 120

local handlers = {}
local queue = {}
local refusedOn = {}
local inflight = {}
local encounterActive = false
local flushTicker
local playerKey
local warnedUpdate = false
Comm.versions = {}
Comm.gameLane = {}

local function isSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) and true or false
end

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

local function fullName(name, realm)
    return ns:NameKey(name, realm or false)
end
Comm._fullName = fullName

local function compareProtocol(theirs, ours)
    if type(theirs) ~= "number" then return "older" end
    if theirs > ours then return "newer" end
    if theirs < ours then return "older" end
    return "ok"
end
Comm._compareProtocol = compareProtocol

Comm.hostWarned = {}

Comm.RECEIVE_ONLY_HOLDS = {
    LEDGER = true, LEDGER_O = true, OFFER = true, SYNC = true, BANK = true, NOTE = true, NOTE_DEL = true,
}
Comm.MAX_SCHEMA = 1000
Comm.OLD_COPY_KEEP = 7 * 86400
Comm.RECEIVE_ONLY_KEEP = 14 * 86400
Comm.schemaSeen = {}
Comm.schemaCount = 0

function Comm:NoteSchema(sv, av, sender)
    if sv == nil then
        Comm.oldCopyHeard = true
        local g = ns.GuildData and ns:GuildData()
        if g then g.oldCopyAt = GetServerTime() end
        return
    end
    if type(sv) ~= "number" or sv ~= math.floor(sv) or sv <= ns.schema or sv > Comm.MAX_SCHEMA then return end
    self:SchemaWitness(sender, sv, av)
end

local function testBuild(av)
    return type(av) == "string" and av:find("-", 1, true) ~= nil and not tostring(ns.version):find("-", 1, true)
end

function Comm:SchemaWitness(key, sv, av)
    if type(key) ~= "string" or key == self:PlayerKey() or not self:IsGuildMember(key) then return false end
    av = av or Comm.versions[key]
    if testBuild(av) then return false end
    if not sv and Comm.CompareVersions(ns.version, av) >= 0 then return false end
    sv = sv or (ns.schema + 1)
    local held = Comm.schemaSeen[key]
    if not held then
        Comm.schemaCount = Comm.schemaCount + 1
        Comm.schemaSeen[key] = sv
    elseif sv > held then
        Comm.schemaSeen[key] = sv
    end
    if Comm.schemaCount < Comm.VERSION_WITNESSES then return false end
    local best, officer = 0, false
    local L = ns.Ledger
    for k, v in pairs(Comm.schemaSeen) do
        if v > best then best = v end
        if L and L.IsOfficerKey and L:IsOfficerKey(k) then officer = true end
    end
    if not officer then return false end
    self:StartReceiveOnly(best)
    return true
end

function Comm:StartReceiveOnly(sv)
    if type(sv) ~= "number" or sv <= ns.schema then return false end
    local saved = ns.db and ns.db.staleSchema
    if Comm.receiveOnly and Comm.receiveOnly >= sv then
        if type(saved) == "table" then saved.at, saved.av = GetServerTime(), ns.version end
        return false
    end
    local fresh = Comm.receiveOnly == nil
    Comm.receiveOnly = sv
    if ns.db then
        ns.db.staleSchema = { sv = sv, av = ns.version, at = GetServerTime(),
            shown = type(saved) == "table" and saved.shown or nil }
    end
    if fresh then self:AnnounceReceiveOnly() end
    ns:Fire("RECEIVE_ONLY", sv, fresh)
    return true
end

Comm.RECEIVE_ONLY_LINE = "GHOST needs an update to keep syncing with the guild. Until it updates this copy only"
    .. " receives guild data and can't save sign-ups or other guild changes."

function Comm:AnnounceReceiveOnly()
    if Comm.receiveOnlyAnnounced or not Comm.receiveOnly then return false end
    Comm.receiveOnlyAnnounced = GetTime()
    ns:Print(Comm.RECEIVE_ONLY_LINE)
    return true
end

function Comm:RestoreReceiveOnly()
    local saved = ns.db and ns.db.staleSchema
    if type(saved) ~= "table" then return end
    local at = type(saved.at) == "number" and saved.at or 0
    if type(saved.sv) == "number" and saved.sv > ns.schema and saved.av == ns.version
        and GetServerTime() - at < Comm.RECEIVE_ONLY_KEEP then
        Comm.receiveOnly = saved.sv
    else
        ns.db.staleSchema = nil
    end
end

function Comm:LightLoad()
    if not ns.reloaded or Comm.oldCopyHeard then return false end
    local g = ns.GuildData and ns:GuildData()
    local at = g and g.oldCopyAt
    return not (type(at) == "number" and GetServerTime() - at < Comm.OLD_COPY_KEEP)
end

function Comm.KeyHash(key)
    local h = 5381
    for i = 1, #key do h = (h * 33 + key:byte(i)) % 4294967296 end
    return h
end

function Comm.MixHash(h, key, a, b, c)
    local kh = Comm.KeyHash(key)
    c = c or 0
    local v = (kh * (c % 65521 + 1) + c) % 4294967296
    v = (v + (kh % 65521) * ((a or 0) * 7 + (b or 0) + 1)) % 4294967296
    return (h + v) % 4294967296
end

Comm.HI_REPLY_MIN = 1
Comm.HI_REPLY_MAX = 4
Comm.HI_WAIT = 20
Comm.HI_COOLDOWN = 30

function Comm:PreCheck(msgType, mine, full, heardFull)
    local check = { replied = {}, asked = {} }
    self:Register(msgType, function(payload, sender, channel)
        if channel ~= "GUILD" or not Comm:IsGuildMember(sender) then return end
        local now = GetTime()
        if payload.to ~= nil then
            if payload.to == Comm:PlayerKey() then
                if check.waiting and now - check.waiting < Comm.HI_WAIT then
                    check.waiting = nil
                    full()
                end
            elseif type(payload.to) == "string" then
                check.replied[payload.to] = now
            end
            return
        end
        if Comm.receiveOnly then return end
        local h, n = payload.h, payload.n
        if type(h) ~= "number" or type(n) ~= "number" then return end
        if check.asked[sender] and now - check.asked[sender] < Comm.HI_COOLDOWN then return end
        check.asked[sender] = now
        local mh, mn = mine()
        if mh == nil or (mh == h and mn == n) then return end
        local wait = Comm.HI_REPLY_MIN + math.random() * (Comm.HI_REPLY_MAX - Comm.HI_REPLY_MIN)
        C_Timer.After(wait, function()
            if (check.replied[sender] or -math.huge) >= now then return end
            if heardFull and heardFull(sender, now) then return end
            check.replied[sender] = GetTime()
            Comm:Send(msgType, { to = sender }, "GUILD", nil, "NORMAL")
        end)
    end)
    function check.Send()
        local h, n = mine()
        if h == nil then return false end
        check.waiting = GetTime()
        return Comm:Send(msgType, { h = h, n = n }, "GUILD", nil, "NORMAL")
    end
    return check
end

function Comm:HostNewer(host)
    local theirs = host and self.versions[host]
    if type(theirs) ~= "string" or #theirs > 24 or not theirs:find("^%d+%.%d+%.%d+[%w%.%-]*$") then return nil end
    if Comm.CompareVersions(ns.version, theirs) >= 0 then return nil end
    return theirs
end

function Comm:WarnHostNewer(host, game)
    if not host or host == ns:PlayerKey() or self.hostWarned[host] then return false end
    local theirs = self:HostNewer(host)
    if not theirs then return false end
    self.hostWarned[host] = true
    local name = (ns.UI and ns.UI.MemberName and ns.UI.MemberName(host)) or host:gsub("%-.*$", "")
    ns:FakeWhisper(name .. "'s " .. game .. " runs GHOST " .. theirs .. " and this copy is " .. tostring(ns.version)
        .. ". Update GHOST to the latest version to keep the game in sync.")
    return true
end

Comm.VERSION_WITNESSES = 2
Comm.newerSeen = {}
Comm.MAX_NEWER = 20

local function prerelease(v)
    return type(v) == "string" and v:find("-", 1, true) ~= nil
end

function Comm.Vouched(av, sender)
    if type(av) ~= "string" or #av > 24 then return false end
    if prerelease(av) and not prerelease(ns.version) then return false end
    local seen = Comm.newerSeen[av]
    if not seen then
        local count = 0
        for _ in pairs(Comm.newerSeen) do count = count + 1 end
        if count >= Comm.MAX_NEWER then Comm.newerSeen = {} end
        seen = { n = 0 }
        Comm.newerSeen[av] = seen
    end
    if not seen[sender] then
        seen[sender] = true
        seen.n = seen.n + 1
    end
    return seen.n >= Comm.VERSION_WITNESSES
end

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

local function lane(channel, target, prefix)
    return (prefix and prefix ~= Comm.PREFIX and (prefix .. ":") or "") .. channel .. ":" .. (target or "")
end

local function laneRefused(key)
    local at = refusedOn[key]
    if at and GetTime() - at < Comm.REFUSED_WAIT then return true end
    refusedOn[key] = nil
    return false
end

function Comm:IsHeld(channel, target, prefix)
    if encounterActive then return true, "encounter" end
    if channel then
        if laneRefused(lane(channel, target, prefix)) then return true, "refused" end
    else
        for key in pairs(refusedOn) do
            if laneRefused(key) then return true, "refused" end
        end
    end
    if ns.IsEncounterInProgress() then return true, "encounter" end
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

local function startTicker()
    if flushTicker or not C_Timer or not C_Timer.NewTicker then return end
    flushTicker = C_Timer.NewTicker(2, function() Comm:Flush() end)
end

local function enqueue(item)
    if #queue >= Comm.MAX_QUEUE then
        local dropped = table.remove(queue, 1)
        if dropped.onSent then pcall(dropped.onSent, false) end
    end
    queue[#queue + 1] = item
end

local GROUP_CHANNELS = { RAID = true, PARTY = true, INSTANCE_CHAT = true, RAID_WARNING = true }

local function stillReachable(item)
    if GROUP_CHANNELS[item.channel] then return IsInGroup == nil or IsInGroup() end
    if item.channel == "GUILD" or item.channel == "OFFICER" then return IsInGuild == nil or IsInGuild() end
    return true
end

local function transmit(item)
    if item.chat then
        local send = ns.SendChatMessage
        if send then pcall(send, item.chat[1], item.chat[2], nil, item.chat[3]) end
        return true
    end
    local text, err = item.text, nil
    if not text then
        text, err = ns.Codec.Encode(item.envelope)
        item.text = text
    end
    if not text then
        if ns.debug then ns:Print("Send failed", item.envelope.t, err) end
        return false
    end
    local key = lane(item.channel, item.target, item.prefix)
    local multi = #text > Comm.SINGLE_PART
    if multi then
        local busy = inflight[key]
        if busy and busy.prio ~= item.prio and GetTime() - busy.at < Comm.INFLIGHT_WAIT then
            queue[#queue + 1] = item
            startTicker()
            return true
        end
        inflight[key] = { prio = item.prio, at = GetTime(), n = (busy and busy.prio == item.prio and busy.n or 0) + 1 }
    end
    if ns.debug then ns:Print("Out", item.envelope.t, item.channel, item.target or "", #text .. " bytes") end
    local refused = false
    local function callback(_, bytesSoFar, total, didSend)
        if didSend == false then refused = true end
        if bytesSoFar < total then return end
        local busy = multi and inflight[key]
        if busy then
            busy.n = busy.n - 1
            if busy.n <= 0 then inflight[key] = nil end
        end
        if refused and (item.tries or 0) < Comm.MAX_RETRIES and stillReachable(item) then
            item.tries = (item.tries or 0) + 1
            refusedOn[lane(item.channel, item.target, item.prefix)] = GetTime()
            if ns.debug then ns:Print("Refused by the game, retrying", item.envelope.t, item.channel) end
            table.insert(queue, 1, item)
            startTicker()
            return
        end
        if ns.debug and refused then ns:Print("Refused by the game", item.envelope.t, item.channel) end
        if item.onSent then item.onSent(not refused) end
    end
    Comm:SendCommMessage(item.prefix or Comm.PREFIX, text, item.channel, item.target, item.prio, callback)
    return true
end

local function laneHeld(item)
    if item.chat then return Comm:IsHeld("CHAT") end
    return Comm:IsHeld(item.channel, item.target, item.prefix)
end

function Comm:Flush()
    stopTicker()
    local pending = queue
    queue = {}
    for _, item in ipairs(pending) do
        if laneHeld(item) then
            queue[#queue + 1] = item
        else
            transmit(item)
        end
    end
    if #queue > 0 then startTicker() end
end

function Comm:Send(msgType, payload, channel, target, prio, onSent)
    if type(msgType) ~= "string" or type(channel) ~= "string" then return false end
    if channel == "WHISPER" and (type(target) ~= "string" or target:sub(1, 1) == "*") then return false end
    if not self:Allowed(msgType, channel, target and ns:NameKey(target)) then
        if ns.debug then ns:Print("Kept off", channel, msgType) end
        return false
    end
    if Comm.receiveOnly and Comm.RECEIVE_ONLY_HOLDS[msgType] then
        if ns.debug then ns:Print("Receive only, kept back", msgType) end
        return false
    end
    payload = payload or {}
    if containsSecret(payload) or isSecret(target) or isSecret(channel) then
        if ns.debug then ns:Print("Secret value kept out of", msgType) end
        return false
    end

    local item = {
        envelope = { v = ns.protocol, sv = ns.schema, av = ns.version, t = msgType, d = payload,
            ro = Comm.receiveOnly and 1 or nil, g = 1 },
        channel = channel,
        target = target,
        prio = prio or "NORMAL",
        onSent = onSent,
    }
    if channel == "WHISPER" and Comm.GAME_TYPES[msgType] and Comm.gameLane[ns:NameKey(target) or target] then
        item.prefix = Comm.GAME_PREFIX
    end

    if laneHeld(item) then
        enqueue(item)
        startTicker()
        return true
    end
    return transmit(item)
end

function Comm:Say(text, chatType, target)
    if type(text) ~= "string" or type(chatType) ~= "string" or not ns.SendChatMessage then return false end
    local item = { chat = { text, chatType, target } }
    if self:IsHeld("CHAT") then
        if chatType == "GUILD" or chatType == "OFFICER" then return false end
        enqueue(item)
        startTicker()
        return true
    end
    return transmit(item)
end

Comm.PUBLIC = { LFG = true, LFG_ASK = true, LFG_OFF = true, RECRUIT_PUB = true }

Comm.GROUP = {
    ROLL_START = true, ROLL_PASS = true, ROLL_BID = true, ROLL_AWARD = true, ROLL_END = true, ROLL_ASK = true,
    ROLL_CLOSED = true,
    DR_STATE = true, DR_ACT = true, DR_WATCH = true,
    PK_STATE = true, PK_ACT = true, PK_HOLE = true, PK_ACK = true, PK_MOVE = true,
    SR_STATE = true, SR_PICK = true, SR_END = true, SR_ASK = true,
    SWAP_REQ = true, PUG_INFO = true,
}

Comm.muted = {}
Comm.MUTE_TIME = 600
Comm.heardInGuild = {}
Comm.readOnly = {}
Comm.heardInGroup = {}
function Comm:IsGuildMember(key)
    if not key then return false end
    local g = ns.GuildData and ns:GuildData()
    local members = g and g.members
    local m = members and members[key]
    if m then return not m.left end
    return Comm.heardInGuild[key] == true
end

function Comm:InGroup(key)
    if not key or not (IsInGroup and IsInGroup()) then return false end
    local listed = 0
    if IsInRaid and IsInRaid() and GetRaidRosterInfo then
        for i = 1, (GetNumGroupMembers and GetNumGroupMembers() or 0) do
            local name = GetRaidRosterInfo(i)
            if type(name) == "string" and not isSecret(name) then
                listed = listed + 1
                if ns:NameKey(name) == key then return true end
            end
        end
    else
        for i = 1, 4 do
            local name, realm
            if UnitName then name, realm = UnitName("party" .. i) end
            if type(name) == "string" and not isSecret(name) then
                listed = listed + 1
                if ns:NameKey(name, realm) == key then return true end
            end
        end
    end
    return listed == 0 and Comm.heardInGroup[key] == true
end

function Comm:Allowed(msgType, channel, who)
    if channel == "GUILD" or channel == "OFFICER" then return not IsInGuild or IsInGuild() end
    if channel == "CHANNEL" then return Comm.PUBLIC[msgType] == true end
    if channel == "WHISPER" then
        if self:IsGuildMember(who) then return true end
        return Comm.GROUP[msgType] == true and self:InGroup(who)
    end
    if Comm.GROUP[msgType] then return true end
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

function Comm:Receive(text, channel, sender, game)
    if isSecret(text) or isSecret(sender) or isSecret(channel) then return end
    sender = fullName(sender, ns:Realm())
    if not sender or sender == self:PlayerKey() then return end

    local limit = Comm.MAX_GROUP_TEXT
    if channel == "GUILD" or channel == "OFFICER" or (channel == "WHISPER" and self:IsGuildMember(sender)) then
        limit = nil
    elseif channel == "CHANNEL" then
        limit = Comm.MAX_PUBLIC_TEXT
    end
    local muteKey = sender .. ":" .. tostring(channel)
    local mutedAt = Comm.muted[muteKey]
    if mutedAt and GetTime() - mutedAt < Comm.MUTE_TIME then return end
    local ok, envelope = ns.Codec.DecodeWithin(text, limit)
    if not ok then
        if envelope == "too large" then Comm.muted[muteKey] = GetTime() end
        return
    end
    if type(envelope.t) ~= "string" then return end
    if game and not Comm.GAME_TYPES[envelope.t] then return end
    if not self:Allowed(envelope.t, channel, sender) then return end
    if channel == "CHANNEL" then
        if envelope.v ~= ns.protocol then return end
        return self:Dispatch(envelope, channel, sender)
    end

    Comm.versions[sender] = type(envelope.av) == "string" and envelope.av or nil
    if Comm.CompareVersions(ns.version, envelope.av) < 0
        and Comm.CompareVersions(Comm.newestVersion or ns.version, envelope.av) < 0
        and (channel == "GUILD" or channel == "OFFICER") and Comm.Vouched(envelope.av, sender) then
        Comm.newestVersion = envelope.av
        ns:Fire("NEWER_VERSION", envelope.av, sender)
    end

    if channel == "GUILD" or channel == "OFFICER" then Comm:NoteSchema(envelope.sv, envelope.av, sender) end

    local verdict = compareProtocol(envelope.v, ns.protocol)
    if verdict == "newer" then
        if not warnedUpdate then
            warnedUpdate = true
            Comm.updateNeeded = envelope.v
            ns:Fire("UPDATE_NEEDED", envelope.v, sender)
        end
        return
    elseif verdict == "older" then
        return
    end

    Comm.readOnly[sender] = envelope.ro == 1 or nil
    Comm.gameLane[sender] = envelope.g == 1 or nil
    if channel == "RAID" or channel == "PARTY" or channel == "INSTANCE_CHAT" then Comm.heardInGroup[sender] = true end
    if channel == "GUILD" then
        Comm.heardInGuild[sender] = true
        Comm.lastSync = GetServerTime()
    end
    self:Dispatch(envelope, channel, sender)
end

function Comm:Dispatch(envelope, channel, sender)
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
    if prefix == Comm.GAME_PREFIX then
        if channel == "WHISPER" then self:Receive(text, channel, sender, true) end
        return
    end
    if prefix ~= Comm.PREFIX then return end
    self:Receive(text, channel, sender)
end

function Comm:OnInit()
    self:RegisterComm(Comm.PREFIX, "OnCommReceived")
    self:RegisterComm(Comm.GAME_PREFIX, "OnCommReceived")
    self:RestoreReceiveOnly()

    ns:On("GROUP_LEFT", function() Comm.heardInGroup = {} end)
    ns:On("ENCOUNTER_START", function()
        encounterActive = true
    end)
    ns:On("ENCOUNTER_END", function()
        encounterActive = false
        Comm:Flush()
    end)
    local function recheck()
        if encounterActive and not ns.IsEncounterInProgress() then
            encounterActive = false
        end
        Comm:Flush()
    end
    ns:On("PLAYER_REGEN_ENABLED", recheck)
    ns:On("PLAYER_ENTERING_WORLD", recheck)
end

function Comm:OnLogin()
    if Comm.receiveOnly then
        self:AnnounceReceiveOnly()
        ns:Fire("RECEIVE_ONLY", Comm.receiveOnly, false)
    end
end
