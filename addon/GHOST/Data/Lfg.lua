local ADDON, ns = ...

local Lfg = ns:NewModule("Lfg")

Lfg.CHANNEL = "GHOSTLFG"
Lfg.EVERY = 600
Lfg.KEEP = 7 * 86400
Lfg.JOIN_DELAY = 10
Lfg.POLL = 2
Lfg.SETTLE = 6
Lfg.WAIT_MAX = 90
Lfg.MAX_MOVES = 20
Lfg.LEAVE_DELAY = 5

local function now() return ns.Ledger and ns.Ledger:Now() or (time and time()) or 0 end

local function faction()
    return UnitFactionGroup and UnitFactionGroup("player") or nil
end

local function store(name)
    ns.db[name] = ns.db[name] or {}
    return ns.db[name]
end

function Lfg:Listing()
    ns.char.lfg = ns.char.lfg or { on = false, nights = {}, wants = {}, pace = "steady" }
    return ns.char.lfg
end

function Lfg:Wanted()
    if IsInGuild and IsInGuild() then
        if not (ns.Ledger and ns.Ledger:IsOfficerKey(ns:PlayerKey())) then return false end
        local r = ns.Ledger:State().recruiting
        return (r and r.on) and true or false
    end
    return self:Listing().on or self.browsing or false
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

local function hideEverywhere()
    if not ChatFrame_RemoveChannel then return end
    for i = 1, (NUM_CHAT_WINDOWS or 10) do
        local frame = _G["ChatFrame" .. i]
        if frame then pcall(ChatFrame_RemoveChannel, frame, Lfg.CHANNEL) end
    end
end

function Lfg:MoveLast()
    local swap = C_ChatInfo and C_ChatInfo.SwapChatChannelsByChannelIndex
    local id = self:ChannelId()
    if not (swap and id and GetChannelList) or (self.moves or 0) >= Lfg.MAX_MOVES then return end
    local higher = {}
    for _, v in ipairs({ GetChannelList() }) do
        if type(v) == "number" and v > id then higher[#higher + 1] = v end
    end
    if #higher == 0 then return end
    self.moves = (self.moves or 0) + 1
    table.sort(higher)
    for _, idx in ipairs(higher) do
        if not pcall(swap, id, idx) then return end
        id = idx
    end
end

function Lfg:Join()
    if self:ChannelId() or not JoinTemporaryChannel or not self.ready then return false end
    JoinTemporaryChannel(Lfg.CHANNEL)
    hideEverywhere()
    C_Timer.After(1, function()
        hideEverywhere()
        Lfg:MoveLast()
    end)
    return true
end

function Lfg:Leave()
    if self:ChannelId() and LeaveChannelByName then LeaveChannelByName(Lfg.CHANNEL) end
end

function Lfg:Update()
    local want = self:Wanted()
    if want and not self:ChannelId() then
        if self:Join() then
            C_Timer.After(3, function()
                send("LFG_ASK", {})
                Lfg:Announce()
            end)
        end
    elseif not want and self:ChannelId() then
        self:Leave()
    end
end

function Lfg:Browse()
    if self.browsing then return end
    self.browsing = true
    self:Update()
end

local function channelSig()
    if not GetChannelList then return "" end
    local list = { GetChannelList() }
    for i = 1, #list do list[i] = tostring(list[i]) end
    return table.concat(list, ",")
end

function Lfg:WaitForChannels()
    if self.ready or self.waiting then return end
    self.waiting = true
    local start, last, steady = GetTime(), nil, 0
    local ticker
    ticker = C_Timer.NewTicker(Lfg.POLL, function()
        local sig = channelSig()
        steady = (sig == last) and (steady + Lfg.POLL) or 0
        last = sig
        local waited = GetTime() - start
        local first = GetChannelName and (GetChannelName(1) or 0) ~= 0
        if waited >= Lfg.WAIT_MAX or (waited >= Lfg.JOIN_DELAY and first and steady >= Lfg.SETTLE) then
            ticker:Cancel()
            Lfg.waiting, Lfg.ready = false, true
            Lfg:Update()
            if Lfg:ChannelId() then Lfg:MoveLast() end
        end
    end)
end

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

function Lfg:Retract()
    send("LFG_OFF", {})
end

local function prune(list)
    local cut = now() - Lfg.KEEP
    for k, v in pairs(list) do
        if v.at < cut then list[k] = nil end
    end
end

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

Lfg.MAX = 200
Lfg.ASK_COOLDOWN = 120
local FIELDS = { cls = 16, role = 12, spec = 24, nights = 40, hours = 24, pace = 12, wants = 60, note = 120, g = 48,
    needs = 400, fac = 12 }

function Lfg._clean(d)
    local out = {}
    for field, max in pairs(FIELDS) do
        local v = d[field]
        if type(v) == "string" and not (issecretvalue and issecretvalue(v)) then
            out[field] = v:gsub("[|%c]", ""):sub(1, max)
        end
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
        if not clean.g or clean.g == "" then return end
        keep(store("guildsSeen"), clean.g .. "|" .. sender, { d = clean, at = now(), from = sender })
        ns:Fire("LFG_UPDATED")
    end)
    ns.Comm:Register("LFG_ASK", function(d, _, channel)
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
    ns:On("PLAYER_ENTERING_WORLD", function() Lfg:WaitForChannels() end)
    ns:On("CHANNEL_UI_UPDATE", function()
        if Lfg:ChannelId() then Lfg:MoveLast() end
    end)
    C_Timer.NewTicker(Lfg.EVERY, function() Lfg:Announce() end)
    ns:On("PLAYER_GUILD_UPDATE", function()
        if IsInGuild and IsInGuild() then
            if Lfg:Listing().on then Lfg:Retract() end
            Lfg:Listing().on = false
            Lfg.browsing = false
        end
        C_Timer.After(Lfg.LEAVE_DELAY, function() Lfg:Update() end)
    end)
    ns.RegisterCallback(Lfg, "LEDGER_UPDATED", function() Lfg:Update() end)
    Lfg:WaitForChannels()
end
