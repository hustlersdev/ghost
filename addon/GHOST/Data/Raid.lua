local ADDON, ns = ...
local PromoteToLeader = ns.PromoteToLeader

local Raid = ns:NewModule("Raid")

Raid.LOOK_EVERY = 60
Raid.SEND_EVERY = 600
Raid.LOOK_DELAY = 3
Raid.AUTO_MIN = 3

local seen = {}
local dirty = {}
local lastSent = {}
local pendingInvites

local function nameOf(key)
    return (ns.UI and ns.UI.MemberName and ns.UI.MemberName(key)) or key
end

local SOLO_ROLE = { ROGUE = "melee", HUNTER = "ranged", MAGE = "ranged", WARLOCK = "ranged" }

local function guessRole(class, raidRole, combat)
    if combat == "TANK" or raidRole == "MAINTANK" then return "tank" end
    if combat == "HEALER" then return "healer" end
    return SOLO_ROLE[class or ""]
end
Raid._guessRole = guessRole

local function groupKeys()
    local out, info = {}, {}
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    if n == 0 then return out, info end
    if IsInRaid and IsInRaid() then
        for i = 1, n do
            local name, _, _, _, _, class, _, _, _, raidRole, _, combat = GetRaidRosterInfo(i)
            local key = name ~= UNKNOWNOBJECT and ns:NameKey(name)
            if key then
                out[#out + 1] = key
                info[key] = { class = class, role = guessRole(class, raidRole, combat) }
            end
        end
    else
        out[#out + 1] = ns:PlayerKey()
        for i = 1, n - 1 do
            local unit = "party" .. i
            local name, realm = UnitName(unit)
            local key = name ~= UNKNOWNOBJECT and ns:NameKey(name, realm ~= "" and realm or nil)
            if key then
                out[#out + 1] = key
                local class = UnitClass and select(2, UnitClass(unit))
                local combat = UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit)
                info[key] = { class = class, role = guessRole(class, nil, combat) }
            end
        end
    end
    return out, info
end

local pugTried = {}
local reported = {}
Raid.REPORT_WAIT_MIN = 5
Raid.REPORT_WAIT_MAX = 45

local function profNames(prof)
    return (prof or ""):gsub("%s*%d+", "")
end

function Raid._reportFrom(payload)
    if type(payload) ~= "table" then return nil end
    local spec = ns.Ledger.IsSpec(payload.spec) and payload.spec or nil
    local prof = payload.prof
    if type(prof) ~= "string" or #prof > 120 or not prof:find("^[%a%d ,']+$") then prof = nil end
    if not spec and not prof then return nil end
    return { spec = spec, prof = prof }
end

local function flushReports()
    local L = ns.Ledger
    local st = L:State()
    local list = {}
    for key, r in pairs(reported) do
        local p = st.pugs[key]
        local ev, newest
        for evId in pairs(p and p.runs or {}) do
            local run = st.runs[evId]
            local at = run and run.start or 0
            if (not newest or at > newest) and L:MayRun(evId) then ev, newest = evId, at end
        end
        if ev then
            if r.spec and p.auto ~= r.spec then
                list[#list + 1] = { "pug", { op = "spec", m = key, ev = ev, spec = r.spec, auto = true } }
            end
            if r.prof and profNames(p.prof) ~= profNames(r.prof) then
                list[#list + 1] = { "pug", { op = "prof", m = key, ev = ev, prof = r.prof } }
            end
        end
    end
    if #list > 0 then L:AddMany(list) end
end

Raid.REPORT_GAP = 600
local reportedAt = {}
local function onReport(payload, sender, ch)
    if ch ~= "RAID" and ch ~= "PARTY" and ch ~= "INSTANCE_CHAT" then return end
    local key = ns:SameKey(sender)
    if not key or ns.Ledger.InGuild(key) then return end
    local r = Raid._reportFrom(payload)
    if not r then return end
    local t = GetTime and GetTime() or 0
    if reportedAt[key] and t - reportedAt[key] < Raid.REPORT_GAP then return end
    reportedAt[key] = t
    reported[key] = r
    Raid.ScheduleReports()
end

local reportsWaiting = false
function Raid.ScheduleReports()
    if reportsWaiting then return end
    reportsWaiting = true
    local wait = Raid.REPORT_WAIT_MIN + math.random() * (Raid.REPORT_WAIT_MAX - Raid.REPORT_WAIT_MIN)
    C_Timer.After(wait, function()
        reportsWaiting = false
        flushReports()
    end)
end

local function isPug(key)
    local Roster = ns.Roster
    if not Roster or key == ns:PlayerKey() or #Roster:GetMembers() == 0 then return false end
    return not ns.Ledger.InGuild(key)
end

local function notePugs(id, keys, info)
    local pugs = ns.Ledger:State().pugs
    local list = {}
    for _, raw in ipairs(keys) do
        local key = ns:SameKey(raw)
        local tag = id .. "|" .. key
        if not pugTried[tag] and not (pugs[key] and pugs[key].runs[id]) and isPug(key) then
            pugTried[tag] = true
            local i = info[key] or {}
            local sign = pugs[key] and pugs[key].signs and pugs[key].signs[id]
            list[#list + 1] = { "pug", { op = "seen", ev = id, m = key, class = i.class,
                role = (sign and sign.role) or i.role } }
        end
    end
    if #list > 0 then ns.Ledger:AddMany(list) end
    if next(reported) then Raid.ScheduleReports() end
end

function Raid:NotePugs(id, keys)
    notePugs(id, keys, {})
end

function Raid:Active()
    local Ledger = ns.Ledger
    local now, out = Ledger:Now(), {}
    for evId, run in pairs(Ledger:State().runs) do
        local evs = run.start > now - Ledger.DAY and Ledger:Events(math.floor(run.start / Ledger.DAY), 1) or {}
        for _, ev in ipairs(evs) do
            if ev.id == evId and now < ev.at + (ev.len or 180) * 60 and Ledger:MayRun(evId) then
                out[#out + 1] = { ev = ev, run = run }
            end
        end
    end
    return out
end

function Raid:Look(force)
    local Ledger = ns.Ledger
    local grouped = IsInGroup and IsInGroup()
    if not grouped and not (force and next(dirty)) then return end
    local now = Ledger:Now()
    local keys, info = {}, {}
    if grouped then keys, info = groupKeys() end
    local fighting = not force and InCombatLockdown and InCombatLockdown()
    if grouped and not fighting then self:AutoStart(keys) end
    for _, item in ipairs(self:Active()) do
        local id = item.ev.id
        seen[id] = seen[id] or {}
        local minute = math.max(0, math.floor((now - item.ev.at) / 60))
        for _, key in ipairs(keys) do
            local held = seen[id][key] or item.run.seen[key]
            if not held or minute < held then
                seen[id][key] = minute
                dirty[id] = true
            end
        end
        if not fighting and #keys > 0 then notePugs(id, keys, info) end
        if dirty[id] and not fighting and (force or now - (lastSent[id] or 0) >= Raid.SEND_EVERY) then
            local news, any = {}, false
            for key, at in pairs(seen[id]) do
                local held = item.run.seen[key]
                if not held or at < held then
                    news[key] = at
                    any = true
                end
            end
            if not any or Ledger:Add("run.seen", { ev = id, seen = news }) then
                dirty[id] = nil
                lastSent[id] = now
            end
        end
    end
end

function Raid:Begin(ev)
    if not ns.Ledger:Add("run.start", { ev = ev.id }) then return false end
    C_Timer.After(1, function()
        Raid:Look(true)
        Raid:CheckCombatLog()
    end)
    return true
end

function Raid:Start(ev)
    if not self:Begin(ev) then return false end
    Raid:Invite(ev)
    return true
end

function Raid:Expected(ev)
    local Ledger = ns.Ledger
    local out = {}
    local team = ev.team and Ledger:State().teams[ev.team]
    for key in pairs(team and team.members or {}) do out[key] = true end
    for key in pairs(Ledger:State().answers[ev.id] or {}) do
        local ans = Ledger:AnswerFor(ev, key)
        if ans == "going" or ans == "late" then out[key] = true end
    end
    return out
end

function Raid:AutoStart(keys)
    local Ledger = ns.Ledger
    if #self:Active() > 0 then return nil end
    local me, best, most = ns:PlayerKey(), nil, 0
    for _, ev in ipairs(Ledger:Events(math.floor(Ledger:Now() / Ledger.DAY) - 1, 2)) do
        if Ledger:CanStart(ev) then
            local want, count = self:Expected(ev), 0
            for _, key in ipairs(keys) do
                if key ~= me and want[key] then count = count + 1 end
            end
            if count >= Raid.AUTO_MIN and count > most then best, most = ev, count end
        end
    end
    if best and self:Begin(best) then
        ns:Print("Raid formed, attendance on for " .. (ns.UI and ns.UI.EventTitle and ns.UI.EventTitle(best)
            or best.name or best.raid or "tonight"))
        return best
    end
    return nil
end

function Raid:InviteGoing(ev)
    return self:Invite(ev)
end

function Raid:Invite(ev, all)
    local Ledger = ns.Ledger
    local inGroup = {}
    for _, key in ipairs(groupKeys()) do inGroup[key] = true end
    local online, offline = {}, {}
    local keys = {}
    local team = ev.team and Ledger:State().teams[ev.team]
    for key in pairs(team and team.members or {}) do keys[key] = true end
    for key in pairs(Ledger:State().answers[ev.id] or {}) do keys[key] = true end
    if all and not team and ns.Roster then
        for _, m in ipairs(ns.Roster:GetMembers()) do
            if m.online then keys[m.key] = true end
        end
    end
    for key in pairs(keys) do
        local ans = Ledger:AnswerFor(ev, key)
        local wanted = ans == "going" or ans == "late" or (all and ans ~= "absent" and ans ~= "notgoing")
        if wanted and key ~= ns:PlayerKey() and not inGroup[key] then
            local m = ns.Roster and ns.Roster:Get(key)
            if m and m.online then
                online[#online + 1] = m.name or key
            elseif not all then
                offline[#offline + 1] = nameOf(key)
            end
        end
    end
    for _, pug in ipairs(Ledger:SignedPugs(ev.id)) do
        if not inGroup[pug.key] and pug.key ~= ns:PlayerKey() then online[#online + 1] = nameOf(pug.key) end
    end
    pendingInvites = {}
    Raid.inviteAt = GetTime and GetTime() or 0
    local room = (IsInRaid and IsInRaid()) and 40 or 4 - math.max(0, (GetNumGroupMembers() or 0) - 1)
    for i, name in ipairs(online) do
        if i <= room then
            C_PartyInfo.InviteUnit(name)
        else
            pendingInvites[#pendingInvites + 1] = name
        end
    end
    if #offline > 0 then
        table.sort(offline)
        ns:Print("Going but offline, " .. table.concat(offline, ", "))
    end
    ns:Print("Invited " .. math.min(#online, room) .. (#pendingInvites > 0 and (", " .. #pendingInvites ..
        " more once the raid forms") or ""))
    self.leader = team and team.leader or (ev.by ~= ns:PlayerKey() and ev.by or nil)
end

Raid.INVITE_KEEP = 600

local function dropStale()
    if Raid.inviteAt and (GetTime and GetTime() or 0) - Raid.inviteAt > Raid.INVITE_KEEP then
        pendingInvites, Raid.leader, Raid.inviteAt = nil, nil, nil
    end
end

local function onGroupChanged()
    dropStale()
    if pendingInvites and #pendingInvites > 0 and UnitIsGroupLeader("player") then
        if not IsInRaid() and GetNumGroupMembers() > 1 then C_PartyInfo.ConvertToRaid() end
        if IsInRaid() then
            for _, name in ipairs(pendingInvites) do C_PartyInfo.InviteUnit(name) end
            pendingInvites = nil
        end
    end
    if Raid.leader and UnitIsGroupLeader("player") and Raid.leader ~= ns:PlayerKey() then
        for _, key in ipairs(groupKeys()) do
            if key == Raid.leader and PromoteToLeader then
                PromoteToLeader(nameOf(key))
                Raid.leader = nil
            end
        end
    end
    if not Raid.lookPending and C_Timer then
        Raid.lookPending = true
        C_Timer.After(Raid.LOOK_DELAY, function()
            Raid.lookPending = false
            Raid:Look(false)
        end)
    end
end

function Raid:Tonight()
    local Ledger = ns.Ledger
    local st, now, me = Ledger:State(), Ledger:Now(), ns:PlayerKey()
    for evId, run in pairs(st.runs) do
        if run.start > now - Ledger.DAY then
            for _, ev in ipairs(Ledger:Events(math.floor(run.start / Ledger.DAY), 1)) do
                if ev.id == evId and now < ev.at + (ev.len or 180) * 60 then
                    local ans = Ledger:AnswerFor(ev, me)
                    if (ev.team and Ledger:TeamRole(ev.team)) or ans == "going" or ans == "late" then return ev end
                end
            end
        end
    end
    return nil
end

local loggingByUs = false
function Raid:CheckCombatLog()
    if not LoggingCombat or not IsInInstance then return end
    local inside, kind = IsInInstance()
    local wanted = inside and kind == "raid" and (ns.Ledger:State().combatLog or 1) == 1 and Raid:Tonight() ~= nil
    if wanted and not LoggingCombat() then
        LoggingCombat(true)
        loggingByUs = true
        ns:Print("Combat log on, Warcraft Logs")
    elseif not (inside and kind == "raid") and loggingByUs then
        LoggingCombat(false)
        loggingByUs = false
        ns:Print("Combat log off")
    end
end

function Raid:OnInit()
    ns.Comm:Register("PUG_INFO", onReport)
    ns:On("GROUP_ROSTER_UPDATE", onGroupChanged)
    ns:On("GROUP_LEFT", function() pendingInvites, Raid.leader, Raid.inviteAt = nil, nil, nil end)
    ns:On("PLAYER_REGEN_ENABLED", function() if next(dirty) then Raid:Look(false) end end)
    ns:On("PLAYER_ENTERING_WORLD", function() C_Timer.After(2, function() Raid:CheckCombatLog() end) end)
    ns:On("ZONE_CHANGED_NEW_AREA", function() C_Timer.After(2, function() Raid:CheckCombatLog() end) end)
end

function Raid:OnLogin()
    C_Timer.NewTicker(Raid.LOOK_EVERY, function() Raid:Look(false) end)
    ns:On("PLAYER_LEAVING_WORLD", function() Raid:Look(true) end)
end
