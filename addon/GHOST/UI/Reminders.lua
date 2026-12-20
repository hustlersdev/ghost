local ADDON, ns = ...
local UI = ns.UI

local reminded = {}

local function char()
    ns.char = ns.char or {}
    return ns.char
end

function UI.OnNoTeam()
    local Ledger = ns.Ledger
    if not Ledger or not (IsInGuild and IsInGuild()) then return false end
    for id in pairs(Ledger:State().teams) do
        if Ledger:TeamRole(id) ~= nil then return false end
    end
    return true
end

function UI.OpenNight(ev)
    local Ledger = ns.Ledger
    if not Ledger or not ev or not ev.team or ev.game then return false end
    if not Ledger:State().teams[ev.team] or Ledger:TeamRole(ev.team) ~= nil then return false end
    return UI.OnNoTeam()
end

function UI.SeesNight(ev)
    if not ev.team then return true end
    return ns.Ledger:TeamRole(ev.team) ~= nil or UI.OpenNight(ev)
end

function UI.OpenNightState(ev)
    local fill = ns.Ledger:Fills(ev.id)[ns:PlayerKey()]
    local st = fill and fill.st
    if st == "given" then return nil end
    if st == "asked" then return "Signup requested" end
    if st == "declined" then return "Request declined" end
    return "Open to sign up"
end

function UI.NextRaid()
    local Ledger = ns.Ledger
    if not Ledger then return nil end
    local now = Ledger:Now()
    for _, ev in ipairs(Ledger:Events(math.floor(now / Ledger.DAY), 28)) do
        if ev.team and not ev.cancelled and UI.SeesNight(ev) and ev.at + (ev.len or 180) * 60 > now then
            return ev
        end
    end
    return nil
end

function UI.RaidText(ev)
    local Ledger = ns.Ledger
    local team = Ledger:State().teams[ev.team]
    local at = Ledger:GuildTime(ev.at)
    local days = math.floor(at / Ledger.DAY)
    local _, m, d = Ledger._civil(days)
    return table.concat({ ev.raid or ev.name or "Raid night", team and team.name or nil,
        UI.WEEKDAYS[Ledger._weekday(days)]:sub(1, 3) .. " " .. UI.MONTHS[m]:sub(1, 3) .. " " .. d,
        UI.Clock((at % Ledger.DAY) / 60) }, " ")
end

function UI:CheckReminders()
    local lead = char().remind or 0
    local Ledger = ns.Ledger
    if lead <= 0 or not Ledger or not (IsInGuild and IsInGuild()) then return end
    local now = Ledger:Now()
    for _, ev in ipairs(Ledger:Events(math.floor(now / Ledger.DAY), 2)) do
        local ans = ev.team and not ev.cancelled and Ledger:AnswerFor(ev)
        if (ans == "going" or ans == "late") and not reminded[ev.id] and ev.at > now and ev.at - now <= lead * 60 then
            reminded[ev.id] = true
            local mins = math.max(1, math.floor((ev.at - now) / 60 + 0.5))
            local text = UI.RaidText(ev) .. ", starts in " .. mins .. " min"
            ns:Print(text)
            if RaidNotice_AddMessage and RaidWarningFrame and ChatTypeInfo then
                local shown = "GHOST: " .. UI.RaidText(ev) .. " starts in " .. mins .. " min"
                RaidNotice_AddMessage(RaidWarningFrame, shown, ChatTypeInfo.RAID_WARNING)
            end
            if PlaySound and SOUNDKIT and SOUNDKIT.RAID_WARNING then PlaySound(SOUNDKIT.RAID_WARNING) end
        end
    end
end

local lastLootNag = 0
function UI:CheckMasterLoot()
    local Ledger, Roll = ns.Ledger, ns.Roll
    if not Ledger or not Roll or not (IsInRaid and IsInRaid()) then return end
    if not (UnitIsGroupLeader and UnitIsGroupLeader("player")) then return end
    local every = Ledger:MasterLootRemind()
    local now = Ledger:Now()
    if every <= 0 or now - lastLootNag < every * 60 then return end
    for _, ev in ipairs(Ledger:Events(math.floor(now / Ledger.DAY) - 1, 2)) do
        local team = ev.team and Ledger:State().teams[ev.team]
        if team and Ledger:Run(ev.id) and Ledger:MayRun(ev.id) and now < ev.at + (ev.len or 180) * 60 then
            local lm = Ledger:NightSet(ev.id).lm or team.leader
            local g = lm and Roll:Group()[lm]
            if g and not g.ml then
                lastLootNag = now
                ns:Print("Master loot is off. Set " .. UI.MemberName(lm) .. " as loot master from the night panel.")
            end
            return
        end
    end
end

function UI:LoginSummary()
    local c = char()
    local Ledger = ns.Ledger
    local last = c.lastLogin
    if Ledger then c.lastLogin = Ledger:Now() end
    if c.loginSummary ~= true or not Ledger or not (IsInGuild and IsInGuild()) then return end
    local lines = {}
    local ev = UI.NextRaid()
    if ev then
        local ans = Ledger:AnswerFor(ev)
        local openState = UI.OpenNight(ev) and UI.OpenNightState(ev)
        lines[#lines + 1] = "Next raid: " .. UI.RaidText(ev)
        local said = ans and (UI.ANSWER_TEXT and UI.ANSWER_TEXT[ans] or ans)
        lines[#lines + 1] = "Answer: " .. (openState or said or "None yet")
    end
    local now = Ledger:Now()
    local open = 0
    for _, e in ipairs(Ledger:Events(math.floor(now / Ledger.DAY), 7)) do
        if e.team and not e.cancelled and e.at > now and Ledger:TeamRole(e.team) ~= nil then
            local own = Ledger:State().answers[e.id] and Ledger:State().answers[e.id][ns:PlayerKey()]
            if not own then open = open + 1 end
        end
    end
    if open > 0 then lines[#lines + 1] = "Nights this week with no answer, " .. open end
    if last then
        local loot = 0
        for _, item in ipairs(Ledger:Loot()) do
            if item.at and item.at > last then loot = loot + 1 end
        end
        if loot > 0 then lines[#lines + 1] = "Loot since last login, " .. loot .. " items" end
    end
    for _, line in ipairs(lines) do ns:Print(line) end
end

ns:On("PLAYER_LOGIN", function()
    if not C_Timer then return end
    C_Timer.After(12, function() UI:LoginSummary() end)
    if C_Timer.NewTicker then C_Timer.NewTicker(30, function()
        UI:CheckReminders()
        UI:CheckMasterLoot()
    end) end
end)
