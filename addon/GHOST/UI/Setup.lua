-- The first time a player opens GHOST a small setup dialog sits over the window and walks through their own choices:
-- their Discord name and characters, what they share, the look, and reminders and the window, then sums it up with
-- their next raid. When the Guild Master opens GHOST and the guild has no setup yet, a guild setup walks through
-- what GHOST found, the officer ranks, the guild rules and Discord first. Anyone else who comes before the Guild
-- Master is told so once, and can still do their own setup.
--
-- Every step shows the same options the Settings page holds, so an answer here and in Settings is the same answer,
-- and Settings can run either setup again at any time.

local ADDON, ns = ...
local UI = ns.UI

local WIDTH, HEIGHT = 620, 440
local PANEL_WIDTH = 286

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

------------------------------------------------------------------------------------------------------------
-- What the summary says
------------------------------------------------------------------------------------------------------------

local function nextRaid()
    local Ledger = ns.Ledger
    if not Ledger then return nil end
    local today = math.floor(Ledger:Now() / Ledger.DAY)
    for _, ev in ipairs(Ledger:Events(today, 28)) do
        if ev.at >= Ledger:Now() and not ev.cancelled and ev.team and Ledger:TeamRole(ev.team) then
            local team = Ledger:State().teams[ev.team]
            local _, m, d = Ledger._civil(math.floor(ev.at / Ledger.DAY))
            return (team and team.name or "Raid") .. " · " .. UI.MONTHS[m]:sub(1, 3) .. " " .. d .. " · " ..
                UI.Clock(ev.at)
        end
    end
    return nil
end

local function playerSummary()
    local c = char()
    local role = UI.RoleOf and UI.RoleOf(me()) or nil
    local lines = {
        "Main role · " .. ((role and role.main) and (role.main:gsub("^%l", string.upper)) or "Not picked"),
        "Location on the map · " .. ((ns.Location and ns.Location.Sharing()) and "Shared" or "Not shared"),
        "Window opens on · " .. (c.startPage or "overview"):gsub("^%l", string.upper),
        "Minimap button · " .. ((c.minimap and c.minimap.hide) and "Hidden" or "Shown"),
        "Next raid · " .. (nextRaid() or "None planned"),
    }
    return table.concat(lines, "\n")
end

local function guildSummary()
    local st = ns.Ledger and ns.Ledger:State() or {}
    local rank = st.officerRank or (ns.Ledger and ns.Ledger.DEFAULT_OFFICER_RANK) or 1
    local names = {}
    for _, m in ipairs(ns.Roster and ns.Roster:GetMembers() or {}) do
        if m.rankIndex and m.rank then names[m.rankIndex] = m.rank end
    end
    local quality = st.lootRule and st.lootRule.quality or 4
    local qualities = { [2] = "Uncommon and up", [3] = "Rare and up", [4] = "Epic and up", [5] = "Legendary only" }
    return table.concat({
        "Officers · Guild Master down to " .. (names[rank] or ("rank " .. rank)),
        "Loot recorded · " .. (qualities[quality] or "Epic and up"),
        "Discord · Set up later from Settings",
    }, "\n")
end

local function foundText()
    local members, running = 0, 0
    local comm = ns.Comm
    for _, m in ipairs(ns.Roster and ns.Roster:GetMembers() or {}) do
        members = members + 1
        if m.hasGhost or (comm and comm.versions and comm.versions[m.key]) or m.key == me() then
            running = running + 1
        end
    end
    local guild = GetGuildInfo and GetGuildInfo("player") or "The guild"
    return table.concat({
        guild,
        members .. " members · " .. running .. " running GHOST",
        "Teams · " .. (function()
            local n = 0
            for _ in pairs(ns.Ledger and ns.Ledger:State().teams or {}) do n = n + 1 end
            return n
        end)(),
    }, "\n")
end

------------------------------------------------------------------------------------------------------------
-- The steps
------------------------------------------------------------------------------------------------------------

-- A step is a title and either panels from Settings, { category, panel } pairs, or a text function.
local PLAYER_STEPS = {
    { title = "Discord and characters", panels = { { "profile", "Discord" }, { "profile", "Characters" } } },
    { title = "Sharing", panels = { { "privacy", "Guild shared" }, { "privacy", "Map" } } },
    { title = "Look", panels = { { "appearance", "Window" }, { "appearance", "Theme" } } },
    { title = "Reminders and window", panels = { { "general", "Reminders" }, { "general", "Window" } } },
    { title = "Summary", text = playerSummary },
}

local GUILD_STEPS = {
    { title = "What GHOST found", text = foundText },
    { title = "Officers", panels = { { "guild", "Officer ranks" }, { "guild", "Officer roles" } } },
    { title = "Guild rules", panels = { { "guild", "Loot" }, { "guild", "Members" } } },
    { title = "Discord", panels = { { "guild", "Discord" } },
        note = "The bot and the companion key can wait until later" },
    { title = "Summary", text = guildSummary },
}

local run

local function showStep(steps, i, title, onDone)
    local step = steps[i]
    local dlg = UI:Dialog(title .. " · " .. i .. " of " .. #steps .. " · " .. step.title, WIDTH, HEIGHT)
    local body = dlg.body
    if step.text then
        local t = UI:Text(body, "GameFontHighlight", step.text())
        t:SetPoint("TOPLEFT", 6, -6)
        t:SetPoint("RIGHT", -6, 0)
        t:SetJustifyH("LEFT")
        t:SetSpacing(6)
    else
        for n, p in ipairs(step.panels) do
            local panel = UI:SettingsPanel(body, p[1], p[2], PANEL_WIDTH)
            if panel then
                panel:SetPoint("TOPLEFT", (n - 1) * (PANEL_WIDTH + 10), 0)
            end
        end
        if step.note then
            local t = UI:Text(body, "GameFontDisableSmall", step.note)
            t:SetPoint("BOTTOMLEFT", 2, 8)
        end
    end
    local last = i == #steps
    UI:DialogButton(dlg, last and "Done" or "Next", function()
        if last then
            UI:CloseDialog()
            onDone(true)
        else
            showStep(steps, i + 1, title, onDone)
        end
    end)
    if i > 1 then
        UI:DialogButton(dlg, "Back", function() showStep(steps, i - 1, title, onDone) end)
    end
    local skip = UI:Button(body, "Skip", 70, function()
        UI:CloseDialog()
        onDone(false)
    end)
    skip:ClearAllPoints()
    skip:SetPoint("BOTTOMLEFT", dlg, "BOTTOMLEFT", 12, 10)
end

-- RunSetup opens the player's own setup, and RunGuildSetup the Guild Master's.
function UI:RunSetup()
    showStep(PLAYER_STEPS, 1, "Setup", function(done)
        char().setup = done and "done" or "skipped"
    end)
end

function UI:RunGuildSetup()
    if not isGuildMaster() then
        ns:Print("Guild Master only")
        return
    end
    showStep(GUILD_STEPS, 1, "Guild setup", function(done)
        if done then ns.Ledger:Add("guild.set", { setup = true }) end
        if not char().setup then run() end
    end)
end

local function waitNotice()
    local dlg = UI:Dialog("Guild setup", 420, 170)
    local gm
    for _, m in ipairs(ns.Roster and ns.Roster:GetMembers() or {}) do
        if m.rankIndex == 0 then gm = m end
    end
    local seen = "Not seen yet"
    if gm and gm.online then
        seen = "Online now"
    elseif gm and gm.lastOnlineAt then
        local days = math.floor((ns.Ledger:Now() - gm.lastOnlineAt) / 86400)
        seen = days < 1 and "Online today" or ("Last online " .. days .. " days ago")
    end
    local t = UI:Text(dlg.body, "GameFontHighlight", "The Guild Master sets the guild up first · " ..
        (gm and UI.MemberName(gm.key) or "Guild Master") .. " · " .. seen ..
        "\nGuild settings use the defaults until then")
    t:SetPoint("TOPLEFT", 4, -4)
    t:SetPoint("RIGHT", -4, 0)
    t:SetJustifyH("LEFT")
    t:SetSpacing(4)
    UI:DialogButton(dlg, "Own setup", function() UI:RunSetup() end)
    UI:DialogButton(dlg, "Later", function() UI:CloseDialog() end)
end

-- Run picks what to show the first time the window opens in a session.
run = function()
    local inGuild = IsInGuild and IsInGuild()
    if inGuild and ns.Ledger and not guildDone() then
        if isGuildMaster() then return UI:RunGuildSetup() end
        if not UI.setupNoticeShown then
            UI.setupNoticeShown = true
            if not char().setup then return waitNotice() end
        end
    end
    if not char().setup then UI:RunSetup() end
end

local checked = false
hooksecurefunc(UI, "ShowPage", function()
    if checked then return end
    checked = true
    -- The roster and ledger settle a moment after the window first opens.
    C_Timer.After(0.5, run)
end)

UI:AddSetting("general", "Setup", { kind = "button", label = "Setup", text = "Run again", tip = "First-launch setup",
    run = function() UI:RunSetup() end })
UI:AddSetting("guild", "Setup", { kind = "button", label = "Guild setup", text = "Run again",
    tip = "Guild Master · officer ranks · rules · Discord", run = function() UI:RunGuildSetup() end })
