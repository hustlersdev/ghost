-- Looking for guild works over a hidden chat channel that every copy of GHOST that needs it joins, so listings only
-- travel within one realm, and each carries its faction so the other side's are dropped. A player in no guild who
-- turns their listing on is listed to recruiters, and a guild whose officers ticked List publicly is listed to
-- players in no guild. Only these listing messages are read from the channel; Comm drops anything else that
-- arrives there, so nobody outside the guild can reach its data.
--
-- Whether the Forever client carries addon messages on a custom channel still has to be checked in game.

local ADDON, ns = ...

local Lfg = ns:NewModule("Lfg")

Lfg.CHANNEL = "GHOSTLFG"
Lfg.EVERY = 600
Lfg.KEEP = 7 * 86400
Lfg.JOIN_DELAY = 20

local function now() return ns.Ledger and ns.Ledger:Now() or (time and time()) or 0 end

local function faction()
    return UnitFactionGroup and UnitFactionGroup("player") or nil
end

local function store(name)
    ns.db[name] = ns.db[name] or {}
    return ns.db[name]
end

-- Listing is the player's own listing, kept for the character.
function Lfg:Listing()
    ns.char.lfg = ns.char.lfg or { on = false, nights = {}, wants = {}, pace = "steady" }
    return ns.char.lfg
end

-- Wanted says whether this copy should be on the channel: a player in no guild with a listing on looks for
-- guilds, and an officer reads listings and publishes the guild's own when it is public.
function Lfg:Wanted()
    if IsInGuild and IsInGuild() then
        return ns.Ledger and ns.Ledger:IsOfficerKey(ns:PlayerKey()) or false
    end
    return true
end

function Lfg:ChannelId()
    if not GetChannelName then return nil end
    local id = GetChannelName(Lfg.CHANNEL)
    return (id and id > 0) and id or nil
end

local function send(msgType, payload)
    local id = Lfg:ChannelId()
    if not id then return false end
    payload.fac = faction()
    return ns.Comm:Send(msgType, payload, "CHANNEL", tostring(id), "BULK")
end

-- Join puts the copy on the channel and keeps it out of every chat window.
function Lfg:Join()
    if self:ChannelId() or not JoinTemporaryChannel then return end
    JoinTemporaryChannel(Lfg.CHANNEL)
    for i = 1, (NUM_CHAT_WINDOWS or 10) do
        local frame = _G["ChatFrame" .. i]
        if frame and ChatFrame_RemoveChannel then ChatFrame_RemoveChannel(frame, Lfg.CHANNEL) end
    end
end

function Lfg:Leave()
    if self:ChannelId() and LeaveChannelByName then LeaveChannelByName(Lfg.CHANNEL) end
end

-- Announce sends what this copy lists: the player's own listing, or the guild's public recruiting status.
function Lfg:Announce()
    if not self:ChannelId() then return end
    local inGuild = IsInGuild and IsInGuild()
    if not inGuild then
        local l = self:Listing()
        if l.on then
            local class
            if UnitClass then class = select(2, UnitClass("player")) end
            send("LFG", { cls = class, lvl = UnitLevel and UnitLevel("player"), role = l.role, spec = l.spec,
                nights = table.concat(l.nights, ","), hours = l.hours, pace = l.pace,
                wants = table.concat(l.wants, ","), note = l.note })
        end
    else
        local r = ns.Ledger:State().recruiting
        if r and r.on and r.pub then
            send("RECRUIT_PUB", { g = GetGuildInfo and GetGuildInfo("player"), open = r.open, needs = r.needs,
                nights = ns.UI and ns.UI.RaidNightsText and ns.UI.RaidNightsText() or nil })
        end
    end
end

-- Retract takes the player's listing off recruiters' lists. Copies from before LFG_OFF ignore it and drop the
-- listing when it ages out.
function Lfg:Retract()
    send("LFG_OFF", {})
end

local function prune(list)
    local cut = now() - Lfg.KEEP
    for k, v in pairs(list) do
        if v.at < cut then list[k] = nil end
    end
end

-- Players gives the listed players this copy has heard from in the last week.
function Lfg:Players()
    local list = store("lfgSeen")
    prune(list)
    return list
end

function Lfg:Guilds()
    local list = store("guildsSeen")
    prune(list)
    return list
end

-- A listing heard on the public channel comes from a stranger, so only the fields the pages show are kept, each
-- within a length, and each list holds at most MAX entries, the oldest making room.
Lfg.MAX = 200
Lfg.ASK_COOLDOWN = 120
local FIELDS = { cls = 16, role = 12, spec = 24, nights = 40, hours = 24, pace = 12, wants = 60, note = 120, g = 48,
    needs = 400, fac = 12 }

function Lfg._clean(d)
    local out = {}
    for field, max in pairs(FIELDS) do
        local v = d[field]
        if type(v) == "string" and not (issecretvalue and issecretvalue(v)) then out[field] = v:sub(1, max) end
    end
    if type(d.lvl) == "number" and d.lvl >= 1 and d.lvl <= 200 then out.lvl = math.floor(d.lvl) end
    if d.open ~= nil then out.open = d.open and true or false end
    return out
end

local function keep(list, key, entry)
    list[key] = entry
    local n, oldest, oldestAt = 0, nil, nil
    for k, v in pairs(list) do
        n = n + 1
        if not oldestAt or v.at < oldestAt then oldest, oldestAt = k, v.at end
    end
    if n > Lfg.MAX and oldest then list[oldest] = nil end
end

local function sameSide(d)
    return not d.fac or not faction() or d.fac == faction()
end

function Lfg:OnInit()
    ns.Comm:Register("LFG", function(d, sender, channel)
        if channel ~= "CHANNEL" or not sameSide(d) then return end
        if not (IsInGuild and IsInGuild()) then return end
        keep(store("lfgSeen"), sender, { d = Lfg._clean(d), at = now() })
        ns:Fire("LFG_UPDATED")
    end)
    ns.Comm:Register("LFG_OFF", function(_, sender, channel)
        if channel ~= "CHANNEL" then return end
        local list = store("lfgSeen")
        if list[sender] then
            list[sender] = nil
            ns:Fire("LFG_UPDATED")
        end
    end)
    ns.Comm:Register("RECRUIT_PUB", function(d, sender, channel)
        if channel ~= "CHANNEL" or not sameSide(d) or type(d.g) ~= "string" then return end
        if IsInGuild and IsInGuild() then return end
        local clean = Lfg._clean(d)
        keep(store("guildsSeen"), clean.g, { d = clean, at = now(), from = sender })
        ns:Fire("LFG_UPDATED")
    end)
    ns.Comm:Register("LFG_ASK", function(d, _, channel)
        -- However many ask, the listing goes out once, and then not again for a while.
        if channel ~= "CHANNEL" or not sameSide(d) or Lfg.answering then return end
        if Lfg.answeredAt and GetTime() - Lfg.answeredAt < Lfg.ASK_COOLDOWN then return end
        Lfg.answering = true
        C_Timer.After(math.random(1, 20), function()
            Lfg.answering, Lfg.answeredAt = false, GetTime()
            Lfg:Announce()
        end)
    end)
end

function Lfg:OnLogin()
    -- The channel joins late, so the game's own channels keep their usual numbers.
    C_Timer.After(Lfg.JOIN_DELAY, function()
        if not Lfg:Wanted() then return end
        Lfg:Join()
        C_Timer.After(3, function()
            send("LFG_ASK", {})
            Lfg:Announce()
        end)
    end)
    C_Timer.NewTicker(Lfg.EVERY, function() Lfg:Announce() end)
    -- Joining a guild ends the player's own listing.
    ns:On("PLAYER_GUILD_UPDATE", function()
        if IsInGuild and IsInGuild() then Lfg:Listing().on = false end
    end)
end
