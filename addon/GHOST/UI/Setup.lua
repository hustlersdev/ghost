-- The first time a player opens GHOST a small setup dialog sits over the window and walks through their own choices:
-- their characters and main role, whether to help guildmates swap layers, a theme and window size, and reminders
-- and the window, then sums it all up with their next raid. Gear, professions, alts and the map dot are always
-- shared, so there is no step for them. Later closes it; the Overview then offers it again (UI.SetupSkipped).
-- When the Guild Master opens GHOST and the guild has no setup yet, a guild setup walks through what GHOST found,
-- the officer ranks and the guild rules first. Anyone else who comes before the Guild Master is told so once, and
-- can still do their own setup.
--
-- Every step shows the same options the Settings page holds, so an answer here and in Settings is the same answer,
-- and Settings can run either setup again at any time. Each dialog is one column, as tall as its step.

local ADDON, ns = ...
local UI = ns.UI

local WIDTH = 400
local PANEL_WIDTH = WIDTH - 28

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

local function dim(text) return "|cff9d9d9d" .. text .. "|r" end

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

------------------------------------------------------------------------------------------------------------
-- What the summaries say
------------------------------------------------------------------------------------------------------------

-- Each summary gives { label, value } rows for a panel.
local function playerSummary()
    local c = char()
    local look = c.look or {}
    local rows = {}
    local main = ns.db and ns.db.main and ns.db.characters and ns.db.characters[ns.db.main]
    local role = UI.RoleOf and UI.RoleOf(me()) or nil
    local mainText = main and (main.name or ns.db.main) or dim("Not picked")
    local mainRole = role and role.main and UI.MainRole and UI.MainRole(me())
    if mainRole then mainText = mainText .. ", " .. (UI.ROLE_TEXT[mainRole] or mainRole) end
    rows[#rows + 1] = { "Main", mainText }
    rows[#rows + 1] = { "Shared", "Gear, professions, alts" }
    rows[#rows + 1] = { "Location", (ns.Location and ns.Location.Sharing()) and "Guild maps" or dim("Off") }
    local layers = ns.Layers and ns.Layers.Settings and ns.Layers.Settings()
    rows[#rows + 1] = { "Layer swaps", (layers and layers.host) and "Helping guildmates" or dim("Off") }
    rows[#rows + 1] = { "Theme", choiceName(UI.THEMES or {}, look.theme, "classic") }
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
        rows[#rows + 1] = { "Next raid", UI.RaidText(ev), text }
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
        { "Guild Master", gm and UI.MemberName(gm.key) or dim("Not seen") },
        { "Members", members .. ", " .. running .. " with GHOST" },
        { "Ranks", ranks > 0 and (ranks .. ", from the game") or "From the game" },
        { "Teams", teams > 0 and tostring(teams) or dim("None yet, Teams page") },
    }
end

local function guildSummary()
    local st = ns.Ledger and ns.Ledger:State() or {}
    local rank = st.officerRank or (ns.Ledger and ns.Ledger.DEFAULT_OFFICER_RANK) or 1
    local quality = st.lootRule and st.lootRule.quality or 4
    local qualities = { [2] = "Uncommon and up", [3] = "Rare and up", [4] = "Epic and up", [5] = "Legendary only" }
    local trials = (st.trialJoin or 1) == 1
    return {
        { "Officers", "Guild Master to " .. (rankNames()[rank] or ("rank " .. rank)) },
        { "Loot recorded", qualities[quality] or "Epic and up" },
        { "Trials", trials and ((st.trialDays or 14) .. " days") or dim("Off") },
    }
end

------------------------------------------------------------------------------------------------------------
-- Panels setup asks itself
------------------------------------------------------------------------------------------------------------

local function guildReady() return IsInGuild and IsInGuild() and ns.Ledger ~= nil end

-- The player's main role, from the roles their class can fill, as the Roster's role picker sets it.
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
    local d = UI:Dropdown(nil, 150, choices, function(v) ns.Ledger:Add("role.set", { m = key, main = v }) end)
    d:SetValue(UI.MainRole and UI.MainRole(key) or nil)
    panel:AddRow("Main role", d, "Read by teams, raid buffs and recruiting")
    return panel
end

-- Layer hosting invites guildmates onto this player's layer and accepts a host's invite back. It stays off until
-- the player ticks it here or on the Layers page.
local function layerPanel(parent)
    local L = ns.Layers
    if not (guildReady() and L and L.Settings) then return nil end
    local cfg = L.Settings()
    local panel = UI:Panel(parent, "Layers", PANEL_WIDTH)
    local cb = CreateFrame("CheckButton", nil, nil, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb:SetChecked(cfg.host and cfg.accept)
    cb:SetScript("OnClick", function(self)
        local on = self:GetChecked() and true or false
        cfg.host, cfg.accept = on, on
        if L.Reshare then L:Reshare() end
        ns:Fire("LAYERS_CHANGED")
    end)
    panel:AddRow("Help guildmates swap layers", cb, "Invite guildmates to this layer, accept their invites")
    return panel
end

------------------------------------------------------------------------------------------------------------
-- The steps
------------------------------------------------------------------------------------------------------------

-- A step has a title, an optional intro line, and panels: { category, panel } pairs from Settings, or
-- { title = ..., rows = function } for a panel of facts. A note goes under the panels.
local PLAYER_STEPS = {
    { title = "Welcome to GHOST", intro = function()
        return (GetGuildInfo and GetGuildInfo("player") or "Guild") ..
            ", roster, calendar, loot, crafting, bank, scratchpad"
    end, panels = { { "profile", "Characters" }, { make = rolePanel }, { make = layerPanel } },
        note = "Gear, professions, alts, map dot, shared with the guild" },
    { title = "Look", panels = { { "appearance", "Theme", only = { "Theme" } },
        { "appearance", "Size", only = { "Window scale" } } }, note = "More in Settings, Appearance" },
    { title = "Reminders", panels = { { "general", "Reminders" }, { "general", "Window" } } },
    { title = "Ready", panels = { { title = "Summary", rows = playerSummary } }, note = "All changeable in Settings" },
}

local GUILD_STEPS = {
    { title = "Guild setup", intro = function()
        return (GetGuildInfo and GetGuildInfo("player") or "Guild") .. ", first GHOST install"
    end, panels = { { title = "Guild", rows = foundRows } }, note = "Guild Master only, all changeable in Settings" },
    { title = "Officers", panels = { { "guild", "Officer ranks" }, { "guild", "Time" } } },
    { title = "Guild rules", panels = { { "guild", "Loot" }, { "guild", "Members" } } },
    { title = "Ready", panels = { { title = "Summary", rows = guildSummary } } },
}

local function factsPanel(parent, def)
    local panel = UI:Panel(parent, def.title, PANEL_WIDTH)
    for _, r in ipairs(def.rows()) do
        local value = UI:Text(panel, "GameFontHighlight", r[3] and (r[2] .. ", " .. r[3]) or r[2])
        value:SetWordWrap(false)
        value:SetWidth(PANEL_WIDTH - 120)
        value:SetJustifyH("RIGHT")
        panel:AddRow(r[1], value)
    end
    return panel
end

local run

local function showStep(steps, i, onDone)
    local step = steps[i]
    local dlg = UI:Dialog(step.title .. "  |cff9d9d9d" .. i .. " / " .. #steps .. "|r", WIDTH, 200)
    local body = dlg.body
    local y = 0
    if step.intro then
        local t = UI:Text(body, "GameFontHighlight", step.intro())
        t:SetPoint("TOPLEFT", 2, 0)
        t:SetPoint("RIGHT", -2, 0)
        t:SetJustifyH("LEFT")
        y = 22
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
            panel:SetPoint("TOPLEFT", 0, -y)
            y = y + panel:GetHeight() + 8
        end
    end
    if step.note then
        local t = UI:Text(body, "GameFontDisableSmall", step.note)
        t:SetPoint("TOPLEFT", 2, -y)
        t:SetPoint("RIGHT", -2, 0)
        t:SetJustifyH("LEFT")
        y = y + 16
    end
    dlg:SetHeight(34 + y + 44)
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
        local skip = UI:FlatButton(body, "Later", 80, function()
            UI:CloseDialog()
            onDone(false)
        end)
        skip:ClearAllPoints()
        skip:SetPoint("BOTTOMLEFT", dlg, "BOTTOMLEFT", 12, 10)
    end
end

-- SetupSkipped is true when the player closed their setup with Later, so the Overview can offer it again.
function UI.SetupSkipped()
    return char().setup == "skipped"
end

-- RunSetup opens the player's own setup, and RunGuildSetup the Guild Master's.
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

-- Run picks what to show the first time the window opens in a session. The Guild Master is offered the guild's
-- setup; everyone else only ever sees their own. A member was once told the Guild Master had still to set the
-- guild up, which read oddly, and on a fresh install it also showed before the guild's settings had synced.
-- Parker, 2026-12-10.
local checked = false
local loggedInAt
ns:On("PLAYER_LOGIN", function() loggedInAt = GetTime() end)
-- The guild's settings reach a fresh copy within this long of login, when anyone who holds them is online.
local GUILD_SETTLE = 40

run = function()
    local inGuild = IsInGuild and IsInGuild()
    if inGuild and ns.Ledger and not guildDone() and isGuildMaster() then
        -- A Guild Master on a new install is not asked to set up a guild that is already set up: with guildmates
        -- online, the question waits until the ledger has had its chance to arrive.
        local left = loggedInAt and (GUILD_SETTLE - (GetTime() - loggedInAt)) or 0
        local _, online = GetNumGuildMembers()
        if left > 0 and type(online) == "number" and online > 1 then
            C_Timer.After(left, function()
                -- With the window closed by then, the next time it opens asks again.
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
    -- The roster and ledger settle a moment after the window first opens.
    C_Timer.After(0.5, run)
end)

UI:AddSetting("guild", "Setup", { kind = "button", label = "Guild setup", text = "Run again", show = isGuildMaster,
    tip = "Guild Master, officer ranks, rules", run = function() UI:RunGuildSetup() end })
