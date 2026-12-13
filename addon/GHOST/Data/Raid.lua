-- Raid runs a started night from the game's side. Invite Going invites everyone going or late who is online,
-- turning the party into a raid once someone joins, hands raid lead to the team's leader, and tells the starter
-- who is going but offline. While a started night lasts, the copy of anyone who runs it and is in the raid notes
-- who is in the group, and sends that list to the ledger every few minutes for attendance.

local ADDON, ns = ...
local PromoteToLeader = ns.PromoteToLeader

local Raid = ns:NewModule("Raid")

Raid.LOOK_EVERY = 60
Raid.SEND_EVERY = 600
Raid.LOOK_DELAY = 3

local seen = {}       -- event id to { key = first minute seen }
local dirty = {}      -- event id to true when seen has news the ledger lacks
local lastSent = {}   -- event id to the time it was last sent
local pendingInvites

local function nameOf(key)
    return (ns.UI and ns.UI.MemberName and ns.UI.MemberName(key)) or key
end

local function groupKeys()
    local out = {}
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    if n == 0 then return out end
    if IsInRaid and IsInRaid() then
        for i = 1, n do
            local name = GetRaidRosterInfo(i)
            local key = name and ns:NameKey(name)
            if key then out[#out + 1] = key end
        end
    else
        out[#out + 1] = ns:PlayerKey()
        for i = 1, n - 1 do
            local name, realm = UnitName("party" .. i)
            local key = name and ns:NameKey(name, realm ~= "" and realm or nil)
            if key then out[#out + 1] = key end
        end
    end
    return out
end

-- Active lists the started nights this copy should be watching: started, not yet over, and run by the player.
function Raid:Active()
    local Ledger = ns.Ledger
    local now, out = Ledger:Now(), {}
    for evId, run in pairs(Ledger:State().runs) do
        -- Nights started more than a day ago are long over, so their calendar is never looked up.
        local evs = run.start > now - Ledger.DAY and Ledger:Events(math.floor(run.start / Ledger.DAY), 1) or {}
        for _, ev in ipairs(evs) do
            if ev.id == evId and now < ev.at + (ev.len or 180) * 60 and Ledger:MayRun(evId) then
                out[#out + 1] = { ev = ev, run = run }
            end
        end
    end
    return out
end

-- Look notes who is in the group for every night being watched, and sends the list when it has news and the
-- last send is old enough, or when forced.
function Raid:Look(force)
    local Ledger = ns.Ledger
    -- Outside a group there is nobody to note, and only a forced look, on leaving, has anything left to send.
    local grouped = IsInGroup and IsInGroup()
    if not grouped and not (force and next(dirty)) then return end
    local now = Ledger:Now()
    local keys = grouped and groupKeys() or {}
    -- A write replays the ledger, so it waits for the end of a fight unless the player is leaving.
    local fighting = not force and InCombatLockdown and InCombatLockdown()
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
        if dirty[id] and not fighting and (force or now - (lastSent[id] or 0) >= Raid.SEND_EVERY) then
            -- Only the members the ledger does not yet have, or has at a later minute, are sent.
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

-- Start begins a night: attendance is noted from now, loot is recorded against it, the combat log goes on inside
-- the raid, and everyone going or late who is online is asked to the group.
function Raid:Start(ev)
    if not ns.Ledger:Add("run.start", { ev = ev.id }) then return false end
    C_Timer.After(1, function()
        Raid:Look(true)
        Raid:CheckCombatLog()
    end)
    Raid:Invite(ev)
    return true
end

-- Invite asks everyone going or late who is online and not yet in the group. With all, it asks every online
-- member of the event's team or who answered it, or the whole online guild for a guild event without a team,
-- leaving out only those who said Absent or Not going. A party holds five, so once the first guest joins the
-- group becomes a raid and the rest are asked then.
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

-- When the group changes, a party with a guest becomes a raid, the waiting invites go out, and raid lead passes
-- to the night's leader once they are in.
-- Invites still waiting and a lead still to pass belong to the night they were made for. They are dropped once the
-- player leaves the group, or when the raid has not formed within INVITE_KEEP seconds, so they never fire in a later
-- group that has nothing to do with that night.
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
    -- The game reports every change in a raid here, so one look a few seconds later covers a burst of them.
    if not Raid.lookPending and C_Timer then
        Raid.lookPending = true
        C_Timer.After(Raid.LOOK_DELAY, function()
            Raid.lookPending = false
            Raid:Look(false)
        end)
    end
end

-- Tonight gives a started night the player is part of that has not ended: a night of one of their teams, or an
-- event they answered Going or Late.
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

-- On a raid night the combat log goes on when the player enters a raid instance, for Warcraft Logs, and off again
-- when they leave, unless it was on before GHOST touched it. The guild can switch this off in Settings, Guild.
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
    ns:On("GROUP_ROSTER_UPDATE", onGroupChanged)
    ns:On("GROUP_LEFT", function() pendingInvites, Raid.leader, Raid.inviteAt = nil, nil, nil end)
    -- What a fight held back is written when it ends.
    ns:On("PLAYER_REGEN_ENABLED", function() if next(dirty) then Raid:Look(false) end end)
    ns:On("PLAYER_ENTERING_WORLD", function() C_Timer.After(2, function() Raid:CheckCombatLog() end) end)
    ns:On("ZONE_CHANGED_NEW_AREA", function() C_Timer.After(2, function() Raid:CheckCombatLog() end) end)
end

function Raid:OnLogin()
    C_Timer.NewTicker(Raid.LOOK_EVERY, function() Raid:Look(false) end)
    -- Leaving the game or the group sends whatever is still unsent.
    ns:On("PLAYER_LEAVING_WORLD", function() Raid:Look(true) end)
end
