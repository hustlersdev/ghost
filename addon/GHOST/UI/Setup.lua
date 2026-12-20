local ADDON, ns = ...
local UI = ns.UI

local WIDTH = 400
local PANEL_WIDTH = WIDTH - 28
local FIELD = 170

local function char()
    ns.char = ns.char or {}
    return ns.char
end

local function me() return ns:PlayerKey() end

local function isGuildMaster()
    local key = me()
    local m = key and ns.Roster and ns.Roster:Get(key)
    return m ~= nil and m.rankIndex == 0
end

local function guildDone()
    return ns.Ledger and ns.Ledger:State().guildSetup ~= nil
end

local function dim(text) return UI.Hex("muted") .. text .. "|r" end

local function choiceName(list, value, default)
    for _, v in ipairs(type(list) == "function" and list() or list) do
        if v[1] == (value or default) then return v[2] end
    end
    return tostring(value or default)
end

local function rankNames()
    local names = {}
    for _, m in ipairs(ns.Roster and ns.Roster:GetMembers() or {}) do
        if m.rankIndex and m.rank then names[m.rankIndex] = m.rank end
    end
    return names
end

local function playerSummary()
    local c = char()
    local look = c.look or {}
    local rows = {}
    local main = ns.db and ns.db.main and ns.db.characters and ns.db.characters[ns.db.main]
    local role = UI.RoleOf and UI.RoleOf(me()) or nil
    local mainText = main and (main.name or ns.db.main) or dim("Not picked")
    local mainRole = role and role.main and UI.MainRole and UI.MainRole(me())
    rows[#rows + 1] = { "Main", mainText }
    if mainRole then rows[#rows + 1] = { "Main role", UI.ROLE_TEXT[mainRole] or mainRole } end
    rows[#rows + 1] = { "Gear", "Shared" }
    rows[#rows + 1] = { "Professions", "Shared" }
    rows[#rows + 1] = { "Alts", "Shared" }
    rows[#rows + 1] = { "Location", (ns.Location and ns.Location.Sharing()) and "Guild maps" or dim("Off") }
    local layers = ns.Layers and ns.Layers.Settings and ns.Layers.Settings()
    rows[#rows + 1] = { "Layer swaps", (layers and layers.host) and "Helping guildmates" or dim("Off") }
    rows[#rows + 1] = { "Theme", choiceName(UI.THEMES or {}, look.theme, "classic") }
    rows[#rows + 1] = { "3D portraits", look.portrait == false and dim("Off") or "On" }
    local lead = c.remind or 0
    rows[#rows + 1] = { "Reminders", lead > 0 and (choiceName({ { 15, "15 minutes" }, { 30, "30 minutes" },
        { 60, "1 hour" } }, lead) .. " before") or dim("Off") }
    local start = c.startPage or "overview"
    rows[#rows + 1] = { "Start page", (start:gsub("^%l", string.upper)) }
    local ev = UI.NextRaid and UI.NextRaid()
    if ev then
        local ans = ns.Ledger:AnswerFor(ev)
        local text = ans and (UI.ANSWER_TEXT and UI.ANSWER_TEXT[ans] or ans) or "No answer"
        if ans == "going" then text = UI.Good() .. text .. "|r" end
        local open = UI.OpenNight(ev) and UI.OpenNightState(ev)
        if open then text = UI.Mid() .. open .. "|r" end
        rows[#rows + 1] = { "Next raid", UI.RaidText(ev) }
        rows[#rows + 1] = { "Answer", text }
    else
        rows[#rows + 1] = { "Next raid", dim("None planned") }
    end
    return rows
end

local function foundRows()
    local members, running = 0, 0
    local comm = ns.Comm
    local gm
    for _, m in ipairs(ns.Roster and ns.Roster:GetMembers() or {}) do
        members = members + 1
        if m.rankIndex == 0 then gm = m end
        if m.hasGhost or (comm and comm.versions and comm.versions[m.key]) or m.key == me() then
            running = running + 1
        end
    end
    local teams = 0
    for _ in pairs(ns.Ledger and ns.Ledger:State().teams or {}) do teams = teams + 1 end
    local ranks = 0
    for _ in pairs(rankNames()) do ranks = ranks + 1 end
    return {
        { "Guild Master", gm and UI.ColoredName(gm.key) or dim("Not seen") },
        { "Members", tostring(members) },
        { "With GHOST", tostring(running) },
        { "Ranks", ranks > 0 and (ranks .. " from the game") or "From the game" },
        { "Teams", teams > 0 and tostring(teams) or dim("None yet on the Teams page") },
    }
end

local function guildSummary()
    local st = ns.Ledger and ns.Ledger:State() or {}
    local rank = st.officerRank or (ns.Ledger and ns.Ledger.DEFAULT_OFFICER_RANK) or 1
    local quality = st.lootRule and st.lootRule.quality or 4
    local qualities = { [2] = "Uncommon and up", [3] = "Rare and up", [4] = "Epic and up", [5] = "Legendary only" }
    local trials = ns.Ledger and ns.Ledger:TrialsOnJoin() or false
    return {
        { "Officers", "Guild Master to " .. (rankNames()[rank] or ("rank " .. rank)) },
        { "Loot recorded", qualities[quality] or "Epic and up" },
        { "Trials", trials and ((st.trialDays or 14) .. " days") or dim("Off") },
    }
end

local function guildReady() return IsInGuild and IsInGuild() and ns.Ledger ~= nil end

local function rolePanel(parent)
    if not guildReady() then return nil end
    local key = me()
    local m = key and ns.Roster and ns.Roster:Get(key)
    local class = m and m.class or (UnitClass and select(2, UnitClass("player")))
    local choices = {}
    for _, role in ipairs(UI.CLASS_ROLES[class or ""] or UI.ALL_ROLES) do
        choices[#choices + 1] = { role, UI.ROLE_TEXT[role] }
    end
    local panel = UI:Panel(parent, "Role", PANEL_WIDTH)
    local d = UI:Dropdown(nil, FIELD, choices, function(v) ns.Ledger:Add("role.set", { m = key, main = v }) end)
    d:SetValue(UI.MainRole and UI.MainRole(key) or nil)
    panel:AddRow("Main role", d, "Read by teams, raid buffs and recruiting")
    return panel
end

local function layerPanel(parent)
    local L = ns.Layers
    if not (guildReady() and L and L.Settings) then return nil end
    local cfg = L.Settings()
    local panel = UI:Panel(parent, "Layers", PANEL_WIDTH)
    local cb = UI.Adopt(CreateFrame("CheckButton", nil, nil, "UICheckButtonTemplate"))
    cb:SetSize(24, 24)
    cb:SetChecked(cfg.host and cfg.accept)
    cb:SetScript("OnClick", function(self)
        local on = self:GetChecked() and true or false
        cfg.host, cfg.accept = on, on
        if L.Reshare then L:Reshare() end
        ns:Fire("LAYERS_CHANGED")
    end)
    panel:AddRow("Help guildmates swap layers", cb, "Invite guildmates to this layer and accept their invites")
    return panel
end

local PLAYER_STEPS = {
    { title = "Welcome to GHOST", intro = function()
        return "Everything for " .. (GetGuildInfo and GetGuildInfo("player") or "the guild") .. " in one window"
    end, panels = { { "profile", "Characters" }, { make = rolePanel }, { make = layerPanel } },
        note = "Gear and professions are shared with the guild|nAlts and the map dot are too" },
    { title = "Look", panels = { { "appearance", "Theme", only = { "Theme" } },
        { "appearance", "Size", only = { "Window scale" } }, { "appearance", "3D models", only = { "3D portraits" } } },
        note = "More in Settings > Appearance" },
    { title = "Reminders", panels = { { "general", "Reminders" }, { "general", "Window" } } },
    { title = "Ready", panels = { { title = "Summary", rows = playerSummary } }, note = "All changeable in Settings" },
}

local GUILD_STEPS = {
    { title = "Guild setup", intro = function()
        return "First GHOST install for " .. (GetGuildInfo and GetGuildInfo("player") or "the guild")
    end, panels = { { title = "Guild", rows = foundRows } },
        note = "Guild Master only|nAll of it changes later in Settings" },
    { title = "Officers", panels = { { "guild", "Officer ranks" }, { "guild", "Time" } } },
    { title = "Guild rules", panels = { { "guild", "Loot" }, { "guild", "Members" } } },
    { title = "Ready", panels = { { title = "Summary", rows = guildSummary } } },
}

local function factsPanel(parent, def)
    local panel = UI:Panel(parent, def.title, PANEL_WIDTH)
    for _, r in ipairs(def.rows()) do
        panel:AddRow(r[1], UI:Text(panel, "GameFontHighlight", r[2]))
    end
    return panel
end

local run

local function showStep(steps, i, onDone)
    local step = steps[i]
    local dlg = UI:Dialog(step.title .. "  " .. UI.Hex("dim") .. i .. " / " .. #steps .. "|r", WIDTH, 200)
    local body = dlg.body
    local y = 0
    if step.intro then
        local t = UI:Text(body, "GameFontHighlight", step.intro())
        t:SetPoint("TOPLEFT", 1, -2)
        t:SetPoint("RIGHT", -1, 0)
        t:SetJustifyH("LEFT")
        y = 24
    end
    for _, p in ipairs(step.panels) do
        local panel
        if p.make then
            panel = p.make(body)
        elseif p.rows then
            panel = factsPanel(body, p)
        else
            panel = UI:SettingsPanel(body, p[1], p[2], PANEL_WIDTH, p.only)
        end
        if panel then
            panel:SetFieldWidth(FIELD)
            panel:SetPoint("TOPLEFT", 0, -y)
            y = y + panel:GetHeight() + UI.SECTION_GAP
        end
    end
    if step.note then
        local t = UI:Text(body, "GameFontDisableSmall", step.note)
        t:SetPoint("TOPLEFT", 1, -y)
        t:SetPoint("RIGHT", -1, 0)
        t:SetJustifyH("LEFT")
        y = y + math.max(14, math.ceil(t:GetStringHeight() or 14))
    else
        y = y - UI.SECTION_GAP
    end
    UI:FitDialogHeight(dlg, y)
    local last = i == #steps
    UI:DialogButton(dlg, last and "Finish" or "Next", function()
        if last then
            UI:CloseDialog()
            onDone(true)
        else
            showStep(steps, i + 1, onDone)
        end
    end)
    if i > 1 then
        UI:DialogButton(dlg, "Back", function() showStep(steps, i - 1, onDone) end)
    else
        UI:DialogButton(dlg, "Later", function()
            UI:CloseDialog()
            onDone(false)
        end)
    end
end

function UI.SetupSkipped()
    return char().setup == "skipped"
end

function UI:RunSetup()
    showStep(PLAYER_STEPS, 1, function(done)
        char().setup = done and "done" or "skipped"
    end)
end

function UI:RunGuildSetup()
    if not isGuildMaster() then
        ns:Print("Guild Master only")
        return
    end
    showStep(GUILD_STEPS, 1, function(done)
        if done then ns.Ledger:Add("guild.set", { setup = true }) end
        if not char().setup then run() end
    end)
end

local checked = false
local loggedInAt
ns:On("PLAYER_LOGIN", function() loggedInAt = GetTime() end)
local GUILD_SETTLE = 40

run = function()
    local inGuild = IsInGuild and IsInGuild()
    if inGuild and ns.Ledger and not guildDone() and isGuildMaster() then
        local left = loggedInAt and (GUILD_SETTLE - (GetTime() - loggedInAt)) or 0
        local _, online = GetNumGuildMembers()
        if left > 0 and type(online) == "number" and online > 1 then
            C_Timer.After(left, function()
                if UI.frame and UI.frame:IsShown() then run() else checked = false end
            end)
            return
        end
        return UI:RunGuildSetup()
    end
    if not char().setup then UI:RunSetup() end
end

hooksecurefunc(UI, "ShowPage", function()
    if checked then return end
    checked = true
    C_Timer.After(0.5, run)
end)

UI:AddSetting("guild", "Setup", { kind = "button", label = "Guild setup", text = "Run again", show = isGuildMaster,
    tip = "Pick the Guild Master, officer ranks and rules again", run = function() UI:RunGuildSetup() end })
