-- The Settings page lists its categories down a narrow column on the left and shows the picked category's options
-- as small panels side by side, in the manner of the game's own Interface options. Each option has a short name
-- with its control lined up on the right and a tooltip that says what it does.
--
-- Categories and their panels are declared here in the order they show. A feature adds its own options to a panel
-- with UI:AddSetting, so options arrive with the features they belong to. Options for features not yet released
-- are left out until they ship, rather than shown greyed.

local ADDON, ns = ...
local UI = ns.UI

local LIST_WIDTH = 132
local PANEL_WIDTH = 300
local GAP = 10

local page, list, scroll
local categoryButtons = {}
local selected = "general"
local built = {}

local function me() return ns:PlayerKey() end

local function char()
    ns.char = ns.char or {}
    return ns.char
end

local function look()
    local c = char()
    c.look = c.look or {}
    return c.look
end

local function isOfficer()
    local key = me()
    return key and ns.Ledger and ns.Ledger:IsOfficerKey(key)
end

local function isGuildMaster()
    local key = me()
    local m = key and ns.Roster and ns.Roster:Get(key)
    return m ~= nil and m.rankIndex == 0
end

local function inGuild() return IsInGuild and IsInGuild() end

------------------------------------------------------------------------------------------------------------
-- Categories, panels and options
------------------------------------------------------------------------------------------------------------

-- Each category is { key, label, show = function or nil, panels = { { title, rows = {} } } }. A row is
-- { kind, label, tip, ... }: "check" with get and set, "choice" with choices, get and set, "button" with text and
-- run, "text" with value (a string or a function), or "frame" with make, a function that builds the control.
local CATEGORIES = {
    { key = "profile",     label = "Profile",      show = inGuild, panels = {} },
    { key = "general",     label = "General",      panels = {} },
    { key = "appearance",  label = "Appearance",   panels = {} },
    { key = "widgets",     label = "Widgets",      panels = {} },
    { key = "bindings",    label = "Key bindings", panels = {} },
    { key = "guild",       label = "Guild",        show = isOfficer, panels = {} },
    { key = "permissions", label = "Permissions",  show = isOfficer, panels = {}, wide = true },
    { key = "about",       label = "About",        panels = {} },
    { key = "changelog",   label = "Changelog",    panels = {}, wide = true },
}

local function category(key)
    for _, c in ipairs(CATEGORIES) do
        if c.key == key then return c end
    end
    return nil
end

local function panelOf(catKey, title)
    local cat = category(catKey)
    for _, p in ipairs(cat.panels) do
        if p.title == title then return p end
    end
    local p = { title = title, rows = {} }
    cat.panels[#cat.panels + 1] = p
    return p
end

-- AddSetting puts an option in a category's panel, making the panel the first time it is named.
function UI:AddSetting(catKey, panelTitle, row)
    local p = panelOf(catKey, panelTitle)
    p.rows[#p.rows + 1] = row
    built[catKey] = nil
end

------------------------------------------------------------------------------------------------------------
-- The options
------------------------------------------------------------------------------------------------------------

local function pageChoices()
    local out = {}
    for _, def in ipairs(UI:GetPages()) do
        if def.key ~= "settings" and UI:IsPageVisible(def) then out[#out + 1] = { def.key, def.label } end
    end
    return out
end

-- General
UI:AddSetting("general", "Window", { kind = "choice", label = "Start page", tip = "Shown on opening",
    choices = pageChoices, get = function() return char().startPage or "overview" end,
    set = function(v) char().startPage = v end })
UI:AddSetting("general", "Window", { kind = "choice", label = "Clock", tip = "Times across GHOST",
    choices = function() return { { false, "12-hour" }, { true, "24-hour" } } end,
    get = function() return char().clock24 == true end, set = function(v) char().clock24 = v or nil end })
UI:AddSetting("general", "Window", { kind = "check", label = "Vault window",
    tip = "Bank page opens with the guild vault",
    get = function() return char().vaultWindow ~= false end,
    set = function(v) char().vaultWindow = v and nil or false end })
UI:AddSetting("general", "Window", { kind = "check", label = "Game guild window first",
    tip = "Guild key opens the game window, GHOST from its tab",
    get = function() return char().gameGuildFirst == true end,
    set = function(v)
        char().gameGuildFirst = v or nil
        if ns.GuildEntry and ns.GuildEntry.ApplyBindings then ns.GuildEntry:ApplyBindings() end
    end })
UI:AddSetting("general", "Window", { kind = "check", label = "Minimap button", tip = "GHOST button on the minimap",
    get = function() return not (char().minimap and char().minimap.hide) end,
    set = function(v)
        char().minimap = char().minimap or {}
        char().minimap.hide = not v or nil
        if ns.MinimapButton and ns.MinimapButton.Refresh then ns.MinimapButton:Refresh() end
    end })
UI:AddSetting("general", "Window", { kind = "check", label = "Login summary",
    tip = "Next raid and what changed since last login, in chat",
    get = function() return char().loginSummary == true end,
    set = function(v) char().loginSummary = v or nil end })
UI:AddSetting("general", "Reminders", { kind = "choice", label = "Before raids",
    tip = "Chat and screen reminder before a night marked Going or Late",
    choices = function() return { { 0, "Off" }, { 15, "15 minutes" }, { 30, "30 minutes" }, { 60, "1 hour" } } end,
    get = function() return char().remind or 0 end, set = function(v) char().remind = v end })
-- A check saved on the character, on unless the player turned it off, or off unless turned on.
local function charCheck(cat, panel, label, field, tip, onByDefault)
    UI:AddSetting(cat, panel, { kind = "check", label = label, tip = tip,
        get = function()
            if onByDefault then return char()[field] ~= false end
            return char()[field] == true
        end,
        set = function(v)
            if onByDefault then char()[field] = (not v) and false or nil else char()[field] = v or nil end
        end })
end
charCheck("general", "Calendar", "Show all teams", "calAll", "Every team's nights, opens on All teams")
UI:AddSetting("general", "Calendar", { kind = "choice", label = "Week starts on", tip = "First column of the month",
    choices = function() return { { "sun", "Sunday" }, { "mon", "Monday" } } end,
    get = function() return char().weekMon and "mon" or "sun" end,
    set = function(v) char().weekMon = v == "mon" or nil end })
charCheck("general", "Scratchpad", "Pins at login", "pinsLogin", "Pinned notes shown at login", true)
charCheck("general", "Scratchpad", "Pushed note alert", "pushAlert", "Chat line when a note reaches a team")
charCheck("general", "Crafting", "Missed requests", "craftNotice", "Requests posted while offline, in chat at login",
    true)
charCheck("general", "Crafting", "Recipe reminder", "recipeHintOn",
    "Chat line once when a profession's recipes are unshared", true)

-- Appearance, in the design's panels. With EllesmereUI synced, the choices it sets are locked and show its values,
-- and the player's own stay saved underneath.
local function applyLook()
    if UI.ApplyLook then UI:ApplyLook() end
    ns:Fire("LOOK_CHANGED")
end
-- A dragged slider steps many times a second; the window repaints once the drag settles.
local lookQueued
local function applyLookSoon()
    if lookQueued then return end
    lookQueued = true
    C_Timer.After(0.05, function()
        lookQueued = nil
        applyLook()
    end)
end
local function redraw()
    if built.appearance then built.appearance:Hide() end
    built.appearance = nil
    if selected == "appearance" and UI.ShowSettings then UI:ShowSettings("appearance") end
end
local function own() return not UI.Synced() end
local function lookChoice(panel, label, field, options, tip, default, locked)
    UI:AddSetting("appearance", panel, { kind = "choice", label = label, tip = tip,
        enabled = locked and own or nil,
        choices = function()
            local out = {}
            local opts = type(options) == "function" and options() or options
            for _, v in ipairs(opts) do out[#out + 1] = { v[1], v[2] } end
            return out
        end,
        get = function() return UI.Look()[field] or default end,
        set = function(v)
            look()[field] = v ~= default and v or nil
            applyLook()
            if field == "border" or field == "anim" then redraw() end
        end })
end

UI:AddSetting("appearance", "EllesmereUI", { kind = "check", label = "Sync style",
    tip = "Theme, fonts, border and texture from EllesmereUI, off = GHOST style",
    show = function() return UI.EUI() ~= nil end,
    get = function() return UI.Synced() end,
    set = function(v)
        look().euiSync = v or nil
        UI:WatchEllesmere()
        applyLook()
        redraw()
    end })
UI:AddSetting("appearance", "EllesmereUI", { kind = "text", label = "EllesmereUI",
    show = function() return UI.EUI() ~= nil end,
    value = function() return UI.Synced() and "Detected, style synced" or "Detected, not synced" end })

UI:AddSetting("appearance", "Layout", { kind = "button", label = "Section sizes",
    tip = "Dragged sizes, back to default", text = "Reset", run = function() UI:RestoreColumns() end })
UI:AddSetting("appearance", "Layout", { kind = "button", label = "Folded sections", tip = "Unfold every section",
    text = "Reset", run = function()
        char().folds = nil
        applyLook()
    end })

lookChoice("Theme", "Theme", "theme", function()
    if UI.Synced() then return { { "ellesmere", "EllesmereUI" } } end
    return UI.THEMES
end, "Colours of the window, bars and tables", "classic", true)
lookChoice("Theme", "Drawers", "drawer", UI.DRAWER_STYLES, "Background of the side drawers", "parchment")
UI:AddSetting("appearance", "Theme", { kind = "check", label = "Row stripes", tip = "Every other row lighter",
    get = function() return look().stripes ~= false end,
    set = function(v) look().stripes = v and nil or false; applyLook() end })

UI:AddSetting("appearance", "Motion", { kind = "check", label = "Animations", tip = "Drawers and panels slide",
    get = function() return look().anim ~= false end,
    set = function(v)
        look().anim = v and nil or false
        redraw()
    end })
UI:AddSetting("appearance", "Motion", { kind = "choice", label = "Speed", tip = "How fast panels slide and fade",
    show = function() return look().anim ~= false end,
    choices = function()
        local out = {}
        for _, v in ipairs(UI.SPEEDS) do out[#out + 1] = { v[1], v[2] } end
        return out
    end,
    get = function() return look().speed or "normal" end,
    set = function(v) look().speed = v ~= "normal" and v or nil end })

UI:AddSetting("appearance", "Window", { kind = "slider", label = "Background", min = 20, max = 100, step = 5,
    suffix = "%", enabled = own,
    tip = function() return UI.Synced() and "Set by EllesmereUI" or "Text stays solid" end,
    get = function() return UI.Look().bg or 100 end,
    set = function(v)
        look().bg = v ~= 100 and v or nil
        applyLookSoon()
    end })
lookChoice("Window", "Border", "border", function()
    if UI.Synced() then return { { "thin", "From EllesmereUI" } } end
    return UI.BORDERS
end, "Edge around the window", "default", true)
UI:AddSetting("appearance", "Window", { kind = "swatches", label = "Border colour", colours = UI.BORDER_COLOURS,
    tip = "Colour of the custom border",
    show = function() return own() and look().border == "custom" end,
    get = function() return look().bcol or UI.BORDER_COLOURS[1] end,
    set = function(v)
        look().bcol = v
        applyLook()
    end })
lookChoice("Window", "Texture", "tex", UI.TextureChoices, "Game art, SharedMedia, detected at login", "parchment",
    true)

lookChoice("Font", "Global font", "font", UI.FontChoices,
    "GHOST only, Expressway when installed, else EUI Highway, SharedMedia", "expressway", true)
local function fontOr(label)
    return function()
        local out = { { "global", label } }
        for _, v in ipairs(UI.FontChoices()) do out[#out + 1] = v end
        return out
    end
end
lookChoice("Font", "Headers", "fontHead", fontOr("Global font"), "Font of headings and section bars", "global", true)
lookChoice("Font", "Normal text", "fontBody", fontOr("Global font"), "Font of everything else", "global", true)
local function pixels()
    local out = {}
    for px = 10, 18 do out[#out + 1] = { px, px .. " px" .. (px == 12 and ", default" or "") } end
    return out
end
-- An older percentage setting gives way to the two pixel sizes.
local function sizeChoice(label, field, tip)
    UI:AddSetting("appearance", "Font", { kind = "choice", label = label, tip = tip,
        choices = pixels,
        get = function()
            local l = UI.Look()
            return l[field] or (l.size and math.floor(12 * l.size / 100 + 0.5)) or 12
        end,
        set = function(v)
            local l = look()
            if l.size then
                local px = math.floor(12 * l.size / 100 + 0.5)
                l.headPx, l.bodyPx, l.size = l.headPx or px, l.bodyPx or px, nil
            end
            l[field] = v ~= 12 and v or nil
            applyLook()
        end })
end
sizeChoice("Header size", "headPx", "Gold headings and titles, larger ones keep their place")
sizeChoice("Text size", "bodyPx", "Everything else, smaller text keeps its place")
-- Each colour's name is drawn in that colour.
local FONT_COLOURS = { { "theme", "Theme" } }
for _, c in ipairs({ { "ffd100", "Gold" }, { "ffffff", "White" }, { "e6d5ac", "Parchment" }, { "8fd3ff", "Ice" },
    { "9be37a", "Green" }, { "ff9f40", "Orange" }, { "e88cff", "Violet" } }) do
    FONT_COLOURS[#FONT_COLOURS + 1] = { c[1], "|cff" .. c[1] .. c[2] .. "|r" }
end
lookChoice("Font", "Header colour", "headCol", FONT_COLOURS, "Theme keeps the gold, class and status colours stay",
    "theme")
lookChoice("Font", "Text colour", "bodyCol", FONT_COLOURS, "Theme keeps the white, class and status colours stay",
    "theme")
lookChoice("Font", "Effect", "fx", UI.EFFECTS, "Shadow or border", "shadow", true)

lookChoice("Size", "Window scale", "scale", { { 70, "70%" }, { 80, "80%" }, { 90, "90%" }, { 100, "100%" },
    { 110, "110%" }, { 125, "125%" } }, "Size of the whole window", 100)

UI:AddSetting("appearance", "Colour", { kind = "check", label = "Colour-blind safe",
    tip = "Blue, yellow, orange, no red-green",
    get = function() return look().cb == true end,
    set = function(v) look().cb = v or nil; applyLook() end })

UI:AddSetting("appearance", "Defaults", { kind = "button", label = "Appearance", tip = "Every option back to default",
    text = "Reset", run = function()
        local sync = look().euiSync
        char().look = { euiSync = sync }
        applyLook()
        redraw()
    end })

-- Key bindings
-- The game's own Key Bindings window sets GHOST's keys, under its GHOST heading. The window differs between
-- clients, so each way in is tried in turn.
-- They are read through _G because a client may have none of them.
local function openGameBindings()
    local G = _G
    if G.KeyBindingFrame_LoadUI then G.KeyBindingFrame_LoadUI() end
    local frame, game = G.KeyBindingFrame, G.Settings
    if frame and G.ShowUIPanel then
        G.ShowUIPanel(frame)
    elseif game and game.OpenToCategory and game.KEYBINDINGS_CATEGORY_ID then
        game.OpenToCategory(game.KEYBINDINGS_CATEGORY_ID)
    else
        ns:Print("Game menu, Key Bindings, GHOST")
    end
end
UI:AddSetting("bindings", "Key bindings", { kind = "button", label = "Game key bindings", flat = true,
    tip = "Opens the game's Key Bindings, GHOST heading", text = "Open", run = openGameBindings })
UI:AddSetting("bindings", "Key bindings", { kind = "text", label = "Open GHOST", tip = "Game's Key Bindings, GHOST",
    value = function()
        local key = GetBindingKey and GetBindingKey("TOGGLEGUILDTAB")
        return char().gameGuildFirst and "From the guild window" or (key or "J")
    end })
for _, b in ipairs({ { "GHOST_SCRATCHPAD", "Open Scratchpad" }, { "GHOST_PINNED", "Pinned notes and widgets" } }) do
    UI:AddSetting("bindings", "Key bindings", { kind = "text", label = b[2], tip = "Game's Key Bindings, GHOST",
        value = function()
            return GetBindingKey and GetBindingKey(b[1]) or "|cff777777Not set|r"
        end })
end

-- Profile: the account's characters and the stretches marked away.
UI:AddSetting("profile", "Characters", { kind = "frame", label = nil, make = function(parent)
    local holder = CreateFrame("Frame", nil, parent)
    local keys = {}
    for key in pairs(ns.db and ns.db.characters or {}) do keys[#keys + 1] = key end
    table.sort(keys)
    for i, key in ipairs(keys) do
        local c = ns.db.characters[key]
        local line = UI:Text(holder, "GameFontHighlight")
        line:SetPoint("TOPLEFT", 10, -(i - 1) * 20)
        local cls = c.class and LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[c.class] or c.class or ""
        local mainMark = ns.db.main == key and "  |cffffd100Main|r" or ""
        local color = c.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[c.class]
        local name = c.name or key
        if color then
            name = string.format("|cff%02x%02x%02x%s|r", color.r * 255, color.g * 255, color.b * 255, name)
        end
        line:SetText(name .. "  |cffaaaaaa" .. (c.level or "?") .. " " .. cls .. "|r" .. mainMark)
    end
    if #keys == 0 then
        local none = UI:Text(holder, "GameFontDisable", "None yet")
        none:SetPoint("TOPLEFT", 10, 0)
    end
    holder:SetHeight(math.max(1, #keys) * 20 + 4)
    return holder
end })
UI:AddSetting("profile", "Away", { kind = "frame", make = function(parent)
    local holder = CreateFrame("Frame", nil, parent)
    local Ledger = ns.Ledger
    local mine = Ledger and Ledger:State().away[me()] or {}
    local rows = {}
    for _, a in pairs(mine) do rows[#rows + 1] = a end
    table.sort(rows, function(x, y) return x.from < y.from end)
    for i, a in ipairs(rows) do
        local function day(t)
            local d = math.floor(t / Ledger.DAY)
            local _, m, dd = Ledger._civil(d)
            return UI.WEEKDAYS_SHORT[Ledger._weekday(d)] .. " " .. dd .. " " .. UI.MONTHS[m]:sub(1, 3)
        end
        local line = UI:Text(holder, "GameFontHighlight", day(a.from) .. " to " .. day(a.to) ..
            (a.note and ("  |cffaaaaaa" .. a.note .. "|r") or ""))
        line:SetPoint("TOPLEFT", 10, -(i - 1) * 22 - 3)
        line:SetPoint("RIGHT", -34, 0)
        line:SetWordWrap(false)
        local remove = UI:IconButton(holder, UI.ICON_NO, 16, "Remove", function()
            UI.Write("away.remove", { id = a.id })
            if built.profile then built.profile:Hide() end
            built.profile = nil
            UI:ShowSettings("profile")
        end)
        remove:SetPoint("TOPRIGHT", -10, -(i - 1) * 22 - 2)
    end
    if #rows == 0 then
        local none = UI:Text(holder, "GameFontDisable", "None")
        none:SetPoint("TOPLEFT", 10, -3)
    end
    holder:SetHeight(math.max(1, #rows) * 22 + 4)
    return holder
end })
-- The Discord name is kept for the account and travels with the player's report, so the guild's bot can match it
-- once it runs. Enter or leaving the box saves it.
UI:AddSetting("profile", "Discord", { kind = "control", label = "Discord name",
    tip = "Shown to guildmates on the Roster, every character", make = function()
        local box = UI:EditBox(nil, nil, 150)
        box:SetMaxLetters(32)
        box:SetText(ns.db and ns.db.discord or "")
        local function save(self)
            local v = strtrim(self:GetText() or ""):gsub("|", "")
            if ns.db and (ns.db.discord or "") ~= v then
                ns.db.discord = v ~= "" and v or nil
                if ns.Self and ns.Self.Send then ns.Self:Send() end
            end
        end
        box:SetScript("OnEnterPressed", function(self)
            save(self)
            self:ClearFocus()
        end)
        box:SetScript("OnEditFocusLost", save)
        return box
    end })
-- The Discord user id (Developer Mode, then Copy User ID) lets the companion mention the player in a post. The
-- companion is not released yet, so the box stays hidden until it ships.
local COMPANION_RELEASED = false
UI:AddSetting("profile", "Discord", { kind = "control", label = "Discord user id",
    show = function() return COMPANION_RELEASED end,
    tip = "For mentions in posts, Discord Developer Mode, Copy User ID", make = function()
        -- The box carries an info icon with the steps to find the id. Parker, 2026-12-10.
        local holder = CreateFrame("Frame")
        holder:SetSize(176, 22)
        local box = UI:EditBox(holder, nil, 150)
        box:SetPoint("RIGHT")
        local info = UI:InfoIcon(holder, "Finding the Discord user id", {
            "1. In Discord, open User Settings, then Advanced.",
            "2. Turn on Developer Mode.",
            "3. Right-click the account's own name and pick Copy User ID.",
            "4. Paste the number here: 17 to 20 digits.",
            "|cff999999Lets the guild's Discord posts mention this player.|r",
        })
        info:SetPoint("RIGHT", box, "LEFT", -6, 0)
        box:SetMaxLetters(20)
        box:SetNumeric(true)
        box:SetText(ns.db and ns.db.discordId or "")
        local function save(self)
            local v = strtrim(self:GetText() or "")
            if v ~= "" and not ns.Ledger._snowflake(v) then
                self:SetText(ns.db and ns.db.discordId or "")
                return
            end
            if ns.db and (ns.db.discordId or "") ~= v then
                ns.db.discordId = v ~= "" and v or nil
                if ns.Self and ns.Self.Send then ns.Self:Send() end
            end
        end
        box:SetScript("OnEnterPressed", function(self)
            save(self)
            self:ClearFocus()
        end)
        box:SetScript("OnEditFocusLost", save)
        return holder
    end })

-- Location sharing. Gear, professions and alts are always shared, so they take no options.
UI:AddSetting("profile", "Map", { kind = "check", label = "Share location",
    tip = "Dot on guildmates' world maps, not in instances or combat",
    get = function() return ns.Location and ns.Location.Sharing() end,
    set = function(v) if ns.Location then ns.Location.SetSharing(v) end end })

-- Guild: officer ranks are the Guild Master's to set, and every member's copy follows the ledger.
local function rankNames()
    local names = {}
    for _, m in ipairs(ns.Roster and ns.Roster:GetMembers() or {}) do
        if m.rankIndex and m.rank then names[m.rankIndex] = m.rank end
    end
    return names
end
UI:AddSetting("guild", "Officer ranks", { kind = "choice", label = "Officers down to",
    tip = "Every rank from Guild Master to this one, Guild Master sets",
    choices = function()
        local names, out = rankNames(), {}
        for i = 0, 9 do
            if names[i] then out[#out + 1] = { i, names[i] } end
        end
        return out
    end,
    get = function()
        return ns.Ledger and (ns.Ledger:State().officerRank or ns.Ledger.DEFAULT_OFFICER_RANK) or 1
    end,
    set = function(v)
        if not ns.Ledger:Add("guild.set", { officerRank = v }) then ns:Print("Guild Master only") end
    end, enabled = isGuildMaster })
-- The guild's time zone: the Calendar, events and raid hours read in it. Times are still kept in server time.
UI:AddSetting("guild", "Time", { kind = "choice", label = "Guild time zone", tip = "Calendar, events, raid hours",
    choices = function()
        local out = {}
        for _, z in ipairs(ns.Ledger.ZONES) do out[#out + 1] = { z[1], z[2] } end
        return out
    end,
    get = function() return ns.Ledger and ns.Ledger:State().tz or "server" end,
    set = function(v)
        if not ns.Ledger:Add("guild.set", { tz = v }) then ns:Print("Guild Master only") end
    end, enabled = isGuildMaster })
-- Officer roles: the Guild Master names each role and picks the officer who holds it, and everyone else reads them.
local function officerChoices()
    local out = {}
    for _, m in ipairs(ns.Roster and ns.Roster:GetMembers() or {}) do
        if ns.Ledger:IsOfficerKey(m.key) then out[#out + 1] = { m.key, UI.MemberName(m.key) } end
    end
    table.sort(out, function(x, y) return x[2] < y[2] end)
    return out
end
UI:AddSetting("guild", "Officer roles", { kind = "frame", sig = function()
    local parts = { isGuildMaster() and "gm" or "" }
    for _, r in ipairs(ns.Ledger and ns.Ledger:OfficerRoles() or {}) do
        parts[#parts + 1] = r.id .. "=" .. r.name .. "=" .. tostring(r.holder)
    end
    return table.concat(parts, ";")
end, make = function(parent)
    local holder = CreateFrame("Frame", nil, parent)
    local Ledger = ns.Ledger
    local roles = Ledger and Ledger:OfficerRoles() or {}
    local gm = isGuildMaster()
    local y = 0
    for _, r in ipairs(roles) do
        if gm then
            local name = UI:EditBox(holder, nil, 110)
            name:SetPoint("TOPLEFT", 10, -y)
            name:SetMaxLetters(24)
            name:SetText(r.name)
            local function save(self)
                local v = strtrim(self:GetText() or ""):gsub("|", "")
                if v ~= "" and v ~= r.name then Ledger:Add("orole", { id = r.id, op = "set", name = v }) end
            end
            name:SetScript("OnEnterPressed", function(self)
                save(self)
                self:ClearFocus()
            end)
            name:SetScript("OnEditFocusLost", save)
            local who = UI:Dropdown(holder, 120, officerChoices, function(v)
                UI.Write("orole", { id = r.id, op = "set", m = v })
            end)
            who:SetPoint("LEFT", name, "RIGHT", 8, 0)
            who:SetValue(r.holder)
            local remove = UI:IconButton(holder, UI.ICON_NO, 16, "Remove role", function()
                UI.Write("orole", { id = r.id, op = "del" })
            end)
            remove:SetPoint("LEFT", who, "RIGHT", 6, 0)
            y = y + 26
        else
            local line = UI:Text(holder, "GameFontHighlight", r.name)
            line:SetPoint("TOPLEFT", 10, -y - 3)
            local who = UI:Text(holder, "GameFontHighlight", r.holder and UI.MemberName(r.holder) or "–")
            who:SetPoint("TOPRIGHT", -10, -y - 3)
            y = y + 22
        end
    end
    if #roles == 0 then
        local none = UI:Text(holder, "GameFontDisable", "None yet, raid lead, recruiter or banker")
        none:SetPoint("TOPLEFT", 10, -y - 3)
        y = y + 22
    end
    if gm then
        local add = UI:Button(holder, "+ Role", 70, function()
            UI.Write("orole", { id = Ledger:NewId("o"), op = "add", name = "New role", m = me() })
        end)
        add:SetPoint("TOPLEFT", 10, -y - 2)
        y = y + 28
    else
        local note = UI:Text(holder, "GameFontDisable", "Guild Master edits")
        note:SetPoint("TOPLEFT", 10, -y - 3)
        y = y + 22
    end
    -- What roles are for, under the list, wrapped to the panel's width.
    local about = UI:Text(holder, "GameFontDisableSmall",
        "Give officers jobs like Raid lead or Banker, then pick what each job can do in Permissions.")
    about:SetPoint("TOPLEFT", 10, -y)
    about:SetWidth(PANEL_WIDTH - 20)
    about:SetJustifyH("LEFT")
    about:SetWordWrap(true)
    y = y + (about:GetStringHeight() or 24) + 6
    holder:SetHeight(y + 4)
    return holder
end })
UI:AddSetting("guild", "Members", { kind = "check", label = "Join as trial", tip = "New members start a trial",
    get = function() return ns.Ledger and (ns.Ledger:State().trialJoin or 1) == 1 end,
    set = function(v)
        if not ns.Ledger:Add("guild.set", { trialJoin = v and 1 or 0 }) then ns:Print("Guild Master only") end
    end })
UI:AddSetting("guild", "Members", { kind = "choice", label = "Trial length", tip = "Days until the review",
    choices = function() return { { 7, "1 week" }, { 14, "2 weeks" }, { 21, "3 weeks" }, { 30, "30 days" } } end,
    get = function() return ns.Ledger and ns.Ledger:State().trialDays or 14 end,
    set = function(v)
        if not ns.Ledger:Add("guild.set", { trialDays = v }) then ns:Print("Guild Master only") end
    end })
-- A guild-wide choice the Guild Master sets, read back from the ledger with its default.
local function guildChoice(panel, label, tip, field, choices, default)
    UI:AddSetting("guild", panel, { kind = "choice", label = label, tip = tip,
        choices = function() return choices end,
        get = function() return ns.Ledger and ns.Ledger:State()[field] or default end,
        set = function(v)
            if not ns.Ledger:Add("guild.set", { [field] = v }) then ns:Print("Guild Master only") end
        end, enabled = isGuildMaster })
end
guildChoice("Members", "Inactive after", "Offline this long, Roster's inactive list", "inactiveDays",
    { { 14, "2 weeks" }, { 30, "30 days" }, { 60, "60 days" }, { 90, "90 days" } }, 30)
guildChoice("Events", "Start window", "Before start, groups fill", "startWindow",
    { { 15, "15 minutes" }, { 30, "30 minutes" }, { 60, "1 hour" }, { 120, "2 hours" } }, 60)
guildChoice("Events", "Master loot reminder", "Raid leader, chat until set", "mlRemind",
    { { 0, "Off" }, { 1, "Every minute" }, { 2, "Every 2 minutes" }, { 5, "Every 5 minutes" } }, 2)
guildChoice("Team logs", "Default visibility", "Teams that never chose, leader can change", "teamLogs",
    { { "leaders", "Leadership" }, { "team", "Whole team" } }, "leaders")
-- DKP amounts, for a guild or team on the DKP rule: every member in the raid earns the kill amount for each boss,
-- and the attendance amounts on top. Other rules show no points.
local function dkpChoice(label, tip, field, choices)
    UI:AddSetting("guild", "DKP", { kind = "choice", label = label, tip = tip,
        choices = function() return choices end,
        get = function() return ns.Ledger and ns.Ledger:DKPConfig()[field] end,
        set = function(v)
            if not ns.Ledger:Add("guild.set", { [field] = v }) then ns:Print("Guild Master only") end
        end, enabled = isGuildMaster })
end
local function points(amounts)
    local out = {}
    for i, n in ipairs(amounts) do out[i] = { n, (n > 0 and "+" or "") .. n } end
    return out
end
dkpChoice("Each boss", "Points for everyone in the raid", "dkpKill", points({ 0, 5, 10, 15, 20, 25, 50 }))
dkpChoice("Present", "On top of kills", "dkpPresent", points({ 0, 5, 10, 15, 20 }))
dkpChoice("Late", "On top of kills", "dkpLate", points({ 0, 2, 5, 10 }))
dkpChoice("Excused absence", "Posted ahead and approved", "dkpExcused", points({ 0, 2, 5 }))
dkpChoice("Absence", "Not excused", "dkpAbsent", points({ -20, -10, -5, 0 }))
guildChoice("Loot", "Soft reserves seen by", "Who sees each member's reserves before the roll", "srSee",
    { { "raid", "Whole raid" }, { "lm", "Loot master and leaders" } }, "raid")
UI:AddSetting("guild", "Loot", { kind = "choice", label = "Record loot", tip = "Lowest quality kept in loot history",
    choices = function()
        return { { 2, "Uncommon and up" }, { 3, "Rare and up" }, { 4, "Epic and up" }, { 5, "Legendary only" } }
    end,
    get = function() return ns.Ledger and ns.Ledger:State().lootRule.quality or 4 end,
    set = function(v)
        if not ns.Ledger:Add("loot.rule", { quality = v }) then ns:Print("Officers only") end
    end })
UI:AddSetting("guild", "Warcraft Logs", { kind = "check", label = "Combat log on raid nights",
    tip = "On inside the raid, off on leaving, Guild Master sets",
    get = function() return ns.Ledger and (ns.Ledger:State().combatLog or 1) == 1 end,
    set = function(v)
        if not ns.Ledger:Add("guild.set", { combatLog = v and 1 or 0 }) then ns:Print("Guild Master only") end
    end })
-- The guild's Discord invite, shown on every member's Overview with a box to copy it. Officers set it.
UI:AddSetting("guild", "Discord", { kind = "control", label = "Invite link",
    tip = "Shown on the Overview to copy, discord.gg link", make = function()
        local box = UI:EditBox(nil, nil, 200)
        box:SetMaxLetters(120)
        local function current()
            local invite = ns.Ledger:State().discordInvite
            return invite and invite.url or ""
        end
        box:SetText(current())
        if not isOfficer() then
            box:Disable()
            return box
        end
        local function save(self)
            local v = strtrim(self:GetText() or "")
            if v:match("^discord") then v = "https://" .. v end
            if v == current() then return end
            if v == "" then
                UI.Write("invite.set", { url = "none" })
            elseif not (ns.Ledger._discordInvite(v) and ns.Ledger:Add("invite.set", { url = v })) then
                self:SetText(current())
            end
        end
        box:SetScript("OnEnterPressed", function(self)
            save(self)
            self:ClearFocus()
        end)
        box:SetScript("OnEditFocusLost", save)
        return box
    end })
-- Page access and Actions are tables with a row for each page or action and a column for each officer role and
-- kind of member. Only the Guild Master ticks them; everyone else reads them. Overview, Settings and Officers are
-- not in Page access, and the fixed rows of Actions show who GHOST itself allows.
local PAGE_COLUMN_NAMES = { lead = "Team leader", raider = "Raider", member = "Member", trial = "Trial" }

local function accessColumns()
    local cols = {}
    for _, r in ipairs(ns.Ledger:OfficerRoles()) do cols[#cols + 1] = { r.id, r.name, "Officer role, " .. r.name } end
    for _, c in ipairs(ns.Ledger.PAGE_COLUMNS) do
        cols[#cols + 1] = { c, PAGE_COLUMN_NAMES[c], c == "lead" and "Leads a team, own team only" or
            c == "raider" and "On a team" or c == "trial" and "On trial" or "Every other member" }
    end
    return cols
end

-- rows: { key, label, fixed = tip } ; get(key, col) and set(key, col, on) read and write one tick.
local function accessTable(parent, rows, get, set, footText)
    local holder = CreateFrame("Frame", nil, parent)
    local gm = isGuildMaster()
    local cols = accessColumns()
    local NAME_W, COL_W, ROW_H = 130, 84, 24
    local function cellX(i) return 10 + NAME_W + (i - 1) * COL_W end
    for i, c in ipairs(cols) do
        local head = UI:Text(holder, "GameFontNormalSmall", c[2])
        head:SetPoint("TOPLEFT", cellX(i), -2)
        head:SetWidth(COL_W - 4)
        head:SetJustifyH("CENTER")
        head:SetWordWrap(false)
    end
    for row, r in ipairs(rows) do
        local y = -row * ROW_H
        if row % 2 == 0 then
            local stripe = holder:CreateTexture(nil, "BACKGROUND")
            stripe:SetPoint("TOPLEFT", 4, y + 2)
            stripe:SetPoint("RIGHT", -4, 0)
            stripe:SetHeight(ROW_H)
            stripe:SetColorTexture(1, 1, 1, 0.04)
        end
        local name = UI:Text(holder, r.fixed and "GameFontDisable" or "GameFontHighlight", r[2])
        name:SetPoint("TOPLEFT", 10, y - 3)
        name:SetWidth(NAME_W - 6)
        name:SetJustifyH("LEFT")
        name:SetWordWrap(false)
        for i, c in ipairs(cols) do
            local cb = CreateFrame("CheckButton", nil, holder, "UICheckButtonTemplate")
            cb:SetSize(22, 22)
            cb:SetPoint("TOPLEFT", cellX(i) + (COL_W - 4 - 22) / 2, y + 2)
            cb:SetChecked(get(r[1], c[1]))
            if gm and not r.fixed then
                cb:SetScript("OnClick", function(self)
                    if not set(r[1], c[1], self:GetChecked()) then self:SetChecked(not self:GetChecked()) end
                end)
            elseif cb.Disable then
                cb:Disable()
            end
            cb:SetScript("OnEnter", function(self)
                ns.TipOwner(self)
                GameTooltip:AddLine(r[2] .. ", " .. c[2], 1, 1, 1)
                GameTooltip:AddLine(r.fixed or (c[3] .. (gm and "" or ", Guild Master edits")), nil, nil, nil, true)
                GameTooltip:Show()
            end)
            cb:SetScript("OnLeave", GameTooltip_Hide)
        end
    end
    local foot = UI:Text(holder, "GameFontDisable", (gm and "Changes logged" or "Read only, Guild Master edits") ..
        ", " .. footText)
    foot:SetPoint("TOPLEFT", 10, -(#rows + 1) * ROW_H - 4)
    foot:SetPoint("RIGHT", -10, 0)
    foot:SetJustifyH("LEFT")
    holder:SetHeight((#rows + 1) * ROW_H + 26)
    holder:SetWidth(cellX(#cols + 1) + 10)
    return holder
end

UI:AddSetting("permissions", "Page access", { kind = "frame", make = function(parent)
    local Ledger = ns.Ledger
    local labels = {}
    for _, def in ipairs(UI:GetPages()) do labels[def.key] = def.label end
    local rows = {}
    for _, pg in ipairs(Ledger.PAGES) do rows[#rows + 1] = { pg, labels[pg] or pg } end
    return accessTable(parent, rows,
        function(pg, col) return Ledger:PageAllowed(pg, col) end,
        function(pg, col, on) return Ledger:Add("page.set", { page = pg, col = col, on = on and 1 or 0 }) end,
        "Guild Master and officers without a role see every page, Overview and Settings always shown")
end })

UI:AddSetting("permissions", "Actions", { kind = "frame", make = function(parent)
    local Ledger = ns.Ledger
    local rows = {
        { "teams", "Create teams", fixed = "Guild Master and officer roles, fixed" },
        { "events", "Create events", fixed = "Guild Master, officer roles and team leaders, fixed" },
    }
    for _, a in ipairs(Ledger.ACTIONS) do rows[#rows + 1] = { a[1], a[2] } end
    local FIXED = { teams = { lead = false }, events = { lead = true } }
    return accessTable(parent, rows,
        function(act, col)
            local f = FIXED[act]
            -- Officer roles always may; of the member columns only team leaders, and only for events.
            if f then return not PAGE_COLUMN_NAMES[col] or f[col] == true end
            return Ledger:ActAllowed(act, col)
        end,
        function(act, col, on) return Ledger:Add("perm.set", { act = act, col = col, on = on and 1 or 0 }) end,
        "Guild Master may do everything, officers without a role keep every officer row, team leaders run " ..
        "their own team whatever the table says")
end })

-- About is the same for every player, in a guild or not. The game cannot open a browser, so links sit in boxes
-- the player can select and copy.
local function copyBox(text)
    return function(parent)
        local box = UI:EditBox(parent, nil, 170)
        box:SetText(text)
        box:SetCursorPosition(0)
        box:SetScript("OnTextChanged", function(self, user)
            if user then self:SetText(text) end
        end)
        box:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
        return box
    end
end
UI:AddSetting("about", "GHOST", { kind = "text", label = "Name", value = "Guild Hub: Organize, Schedule, Track" })
UI:AddSetting("about", "GHOST", { kind = "text", label = "Version",
    value = function() return tostring(ns.version) end })
UI:AddSetting("about", "GHOST", { kind = "text", label = "Game", value = "WoW: Forever" })
UI:AddSetting("about", "Sync", { kind = "text", label = "In game", value = "Guild addon messages" })
UI:AddSetting("about", "Sync", { kind = "text", label = "Offline", value = "Caught up on return" })
UI:AddSetting("about", "Sync", { kind = "text", label = "Boss fights", value = "Sent after combat" })
UI:AddSetting("about", "Source", { kind = "control", label = "Source", tip = "Select, Ctrl+C",
    make = copyBox("https://github.com/hustlersdev/ghost") })
UI:AddSetting("about", "Source", { kind = "text", label = "Bug reports", value = "GitHub issues" })
UI:AddSetting("about", "Credits", { kind = "text", label = "Testing", value = "Hostiles guild" })
UI:AddSetting("about", "Credits", { kind = "text", label = "Contributors", value = "Approved on GitHub" })
UI:AddSetting("about", "Credits", { kind = "text", label = "Font", value = "EUI Highway, EllesmereUI" })
UI:AddSetting("about", "AI use", { kind = "text", label = "Built with", value = "Claude by Anthropic" })
UI:AddSetting("about", "Origin", { kind = "text", label = "Made by", value = "@Vegas on Discord" })
UI:AddSetting("about", "Origin", { kind = "text", label = "For", value = "Hostiles |cffff2020(H)|r, WoW: Forever" })
UI:AddSetting("about", "Origin", { kind = "text", label = "Hostiles", value = "Founded 2026" })
UI:AddSetting("about", "Origin", { kind = "text", label = "Hustlers community", value = "Founded 2019" })

-- The changelog lists each release newest first, with what it added, fixed and removed.
local CHANGES = {
    { v = "0.13.0", added = { "Loot roll countdown, with the last 5 seconds in raid warning",
        "Clear top roll awarded when the countdown ends", "Minimize button on the roll window",
        "Loot roll lines go out as a raid warning when the loot master leads or assists",
        "Invite all on events, skipping members marked Absent or Not going",
        "Start invites everyone going and turns on the combat log", "Roster tooltip on Teams members" },
        fixed = { "Weekly team nights filling weeks from before they were set",
        "Roll window opening again after an award or a second close", "Offline members on Teams hard to tell apart" } },
    { v = "0.12.0", added = { "Practice loot roll with /ghost roll test, seen by nobody else",
        "Zone column on the Roster", "Offline crafters' recipes in the craft request list",
        "Crafters hear about requests made while they were away, and can decline one",
        "Loot to roll and live rolls on every Raids tab", "Wishlist stars and a Soft reserves list across raids",
        "Roll window folds to its title bar", "Answer the next raid from its widget",
        "Sortable tables on Teams, Officers, the Bank and Loot history", "Pass team lead to any member",
        "Guild time zone on the Calendar, Teams and reminders", "Event spots with automatic Standby",
        "Soft reserves survive the host's reload and pass to a new leader",
        "Backup loot recorder when the loot master has no GHOST", "/ghost status for sync details",
        "Finish setup line on the Overview", "Main role and layer hosting asked in setup" },
        fixed = { "Raid buffs: druid auras by role, Forever's paladins and shamans for both factions,"
            .. " Curse of the Elements",
        "Sync gaps between copies, duplicate entries after a reinstall, and slow login catch-up",
        "Guild bank tabs wiped when one could not be read", "Two awards of the same item overwriting each other",
        "Absences and time off on team nights", "All 12 tabs fit the window",
        "Font and colour-blind settings in the roll window, widgets and notes" },
        removed = { "Update notice in chat (the window footer shows it)", "Unreleased Discord and companion rows",
        "Privacy settings (Share location is on Profile)", "Free-text raid nights in Recruiting" } },
    { v = "0.11.1", added = { "Craft requests whisper the chosen crafter, or every online crafter who can make it",
        "Member picker sorts by level, name, role or rank",
        "Active, Standby and Bench counts on a team's Members bar" } },
    { v = "0.11.0", added = { "Raids page with a loot journal by raid and boss",
        "Boss plans per team, with a drawing board in the Scratchpad",
        "Message of the day and guild information in readable lines, with links to copy",
        "Recipe materials, item levels and sorting on the Crafting page", "Craft requests filled in from the recipe",
        "Darkmoon Faire and weekly raid reset in the Calendar", "Member picker that adds several at once",
        "Item type in loot searches", "34 more raid drops" },
        fixed = { "Calendar and teams missing for members who logged in alone", "Recipes not read on Forever",
        "Tooltip placement", "Row stripes stopping short of the scroll bar" },
        removed = { "Off spec on the Roster", "Pts on the Roster unless the guild uses DKP",
        "Discord step in first-time setup" } },
    { v = "0.10.1", added = { "Full raid loot tables for Forever's raids" } },
    { v = "0.10.0", added = { "Team officers, loot master and disenchanter per team",
        "Team inbox and combined team log", "Member status and role menus",
        "Roster drawer with alts and a Main line", "Drawer backgrounds", "Enchant marks on gear",
        "Deathroll pop-out", "Game player menu and GHOST choices on one right-click", "Logs button (coming soon)",
        "Soft reserves tab with a wishlist", "Guild joins and leaves in Recent activity",
        "Full guild log with filters", "Hide a pinned note's title" },
        fixed = { "Menu font error", "Scroll bars shown with nothing to scroll", "Folded columns",
        "Calendar side panel leftovers", "Dialog sizes", "Setup shown to members", "Layer reading",
        "Relayed officer entries judged by the author's rank",
        "Login summary and raid reminders kept out of chat until turned on" },
        removed = { "Rank menu on the Roster, which the game blocks" } },
    { v = "0.9.0", added = { "First release on CurseForge, with updates through the CurseForge app" } },
    { v = "0.1.0-alpha.7", added = { "Companion bridge for Discord", "Permissions, Actions", "DKP, points and bids",
        "Confirm attendance", "Soft reserve for nights and pickup runs", "Discord user id on the Profile",
        "Forever raids, Barrow Deeps, Hyjal Summit, Onyxia's Lair", "Discord invite on the Overview" },
        fixed = { "Window failing to open", "Bank page on Forever", "Chat and invite calls on Forever" } },
    { v = "0.1.0-alpha.6", added = { "Version check with guildmates", "Mark away and New event forms",
        "Settings categories", "Overview page", "Loot history and the Loot page", "Roll window",
        "Team loot, classes and buffs", "Crafting page and craft requests", "Bank page and bank requests" },
        fixed = { "Footer sync light", "Guild badge colours" } },
    { v = "0.1.0-alpha.5", added = { "Roles and night composition", "Start event, Invite Going", "Attendance",
        "Teams page restyle" }, fixed = { "Roster columns", "Footer alignment" } },
}
-- Each release is one full-width panel, newest at the top: a fixed column for what kind of change it was, then the
-- change itself, read from the left.
local CHANGE_KINDS = { { "added", "Added", "Good" }, { "fixed", "Fixed", "Mid" }, { "removed", "Removed", "Bad" } }
local CHANGE_ROW, CHANGE_TAG = 20, 80
for _, c in ipairs(CHANGES) do
    local lines = {}
    for _, part in ipairs(CHANGE_KINDS) do
        for _, line in ipairs(c[part[1]] or {}) do lines[#lines + 1] = { part, line } end
    end
    UI:AddSetting("changelog", c.v, { kind = "frame", make = function()
        local f = CreateFrame("Frame")
        f:SetHeight(#lines * CHANGE_ROW + 4)
        for i, l in ipairs(lines) do
            local y = -2 - (i - 1) * CHANGE_ROW
            local tag = UI:Text(f, "GameFontHighlight", UI[l[1][3]]() .. l[1][2] .. "|r")
            tag:SetPoint("TOPLEFT", 10, y - 3)
            tag:SetWidth(CHANGE_TAG - 10)
            tag:SetJustifyH("LEFT")
            local text = UI:Text(f, "GameFontHighlight", l[2])
            text:SetPoint("TOPLEFT", CHANGE_TAG + 6, y - 3)
            text:SetPoint("RIGHT", -10, 0)
            text:SetJustifyH("LEFT")
            text:SetWordWrap(false)
            if i % 2 == 0 then
                local stripe = f:CreateTexture(nil, "BACKGROUND")
                stripe:SetPoint("TOPLEFT", 0, y)
                stripe:SetPoint("RIGHT")
                stripe:SetHeight(CHANGE_ROW)
                UI.Shade(stripe, "stripe")
            end
        end
        return f
    end })
end

------------------------------------------------------------------------------------------------------------
-- Drawing a category
------------------------------------------------------------------------------------------------------------

-- A slider shows its value beside it and saves on each step.
local function slider(row)
    local holder = CreateFrame("Frame")
    holder:SetSize(150, 20)
    local s = CreateFrame("Slider", nil, holder)
    s:SetPoint("LEFT")
    s:SetSize(104, 14)
    s:SetOrientation("HORIZONTAL")
    s:SetMinMaxValues(row.min, row.max)
    s:SetValueStep(row.step)
    if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
    s:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    local track = s:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT")
    track:SetPoint("RIGHT")
    track:SetHeight(4)
    track:SetColorTexture(1, 1, 1, 0.2)
    local value = UI:Text(holder, "GameFontHighlight", "")
    value:SetPoint("LEFT", s, "RIGHT", 8, 0)
    local function show(v) value:SetText(math.floor(v + 0.5) .. (row.suffix or "")) end
    s:SetValue(row.get())
    show(row.get())
    s:SetScript("OnValueChanged", function(_, v)
        v = math.floor(v / row.step + 0.5) * row.step
        show(v)
        if v ~= row.get() then row.set(v) end
    end)
    if row.enabled and not row.enabled() then
        s:EnableMouse(false)
        s:SetAlpha(0.4)
    end
    holder.slider = s
    return holder
end

-- Swatches are a row of colour squares with a gold edge on the one picked.
local function swatches(row)
    local holder = CreateFrame("Frame")
    holder:SetSize(#row.colours * 20, 18)
    holder.swatches = {}
    local function mark()
        for _, sw in ipairs(holder.swatches) do sw.edge:SetShown(sw.colour == row.get()) end
    end
    for i, hex in ipairs(row.colours) do
        local sw = CreateFrame("Button", nil, holder)
        sw:SetSize(16, 16)
        sw:SetPoint("LEFT", (i - 1) * 20, 0)
        sw.colour = hex
        sw.edge = sw:CreateTexture(nil, "BACKGROUND")
        sw.edge:SetPoint("TOPLEFT", -2, 2)
        sw.edge:SetPoint("BOTTOMRIGHT", 2, -2)
        sw.edge:SetColorTexture(1, 0.82, 0, 1)
        local fill = sw:CreateTexture(nil, "ARTWORK")
        fill:SetAllPoints()
        fill:SetColorTexture(tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255,
            tonumber(hex:sub(5, 6), 16) / 255, 1)
        sw:SetScript("OnClick", function()
            row.set(hex)
            mark()
        end)
        holder.swatches[i] = sw
    end
    mark()
    return holder
end

local function tipOf(row)
    if type(row.tip) == "function" then return row.tip() end
    return row.tip
end

local function control(row, panel)
    if row.kind == "check" then
        local cb = CreateFrame("CheckButton", nil, nil, "UICheckButtonTemplate")
        cb:SetSize(24, 24)
        cb:SetChecked(row.get())
        -- The box shows what holds after the click, so a change that was refused does not stay ticked.
        cb:SetScript("OnClick", function(self)
            row.set(self:GetChecked() and true or false)
            self:SetChecked(row.get() and true or false)
        end)
        if row.enabled and not row.enabled() and cb.Disable then cb:Disable() end
        return cb
    elseif row.kind == "slider" then
        return slider(row)
    elseif row.kind == "swatches" then
        return swatches(row)
    elseif row.kind == "choice" then
        local d
        d = UI:Dropdown(nil, 150, row.choices, function(v)
            row.set(v)
            local held = row.get()
            if held ~= v then d:SetValue(held) end
        end)
        d:SetValue(row.get())
        if row.enabled and not row.enabled() and d.Disable then d:Disable() end
        return d
    elseif row.kind == "button" then
        if row.flat then return UI:FlatButton(nil, row.text, 90, row.run) end
        return UI:Button(nil, row.text, 90, row.run)
    elseif row.kind == "control" then
        return row.make(nil)
    end
    local value = type(row.value) == "function" and row.value() or row.value
    return UI:Text(panel, "GameFontHighlight", value or "")
end

-- A category's shape is which rows show, which are enabled, and what its frame rows draw from (their sig). While
-- the shape holds, a change in the ledger only sets the controls' values again, so nothing on the page redraws.
local function shapeOf(cat)
    local parts = {}
    for _, p in ipairs(cat.panels) do
        for _, row in ipairs(p.rows) do
            parts[#parts + 1] = (not row.show or row.show()) and "1" or "0"
            if row.enabled then parts[#parts + 1] = row.enabled() and "e" or "d" end
            if row.kind == "frame" then parts[#parts + 1] = row.sig and row.sig() or "" end
        end
    end
    return table.concat(parts, "|")
end

local function refreshValues(holder)
    for _, item in ipairs(holder.live or {}) do
        local row, ctrl = item[1], item[2]
        if row.kind == "choice" then
            ctrl:SetValue(row.get())
        elseif row.kind == "check" then
            ctrl:SetChecked(row.get())
        elseif row.kind == "slider" and ctrl.slider then
            ctrl.slider:SetValue(row.get())
        elseif not row.kind and type(row.value) == "function" and ctrl.SetText then
            ctrl:SetText(row.value() or "")
        end
    end
end

local stale = {}
local function buildCategory(cat)
    local holder = CreateFrame("Frame", nil, scroll.content)
    holder:SetPoint("TOPLEFT")
    holder:SetPoint("RIGHT")
    holder.panels = {}
    holder.live = {}
    holder.shape = shapeOf(cat)
    holder.wide = cat.wide
    for _, p in ipairs(cat.panels) do
        local rows = {}
        for _, row in ipairs(p.rows) do
            if not row.show or row.show() then rows[#rows + 1] = row end
        end
        if #rows > 0 then
            local panel = UI:Panel(holder, p.title, PANEL_WIDTH)
            for _, row in ipairs(rows) do
                if row.kind == "frame" then
                    local f = row.make(panel)
                    panel:AddFrame(f, f:GetHeight())
                else
                    local ctrl = control(row, panel)
                    holder.live[#holder.live + 1] = { row, ctrl }
                    panel:AddRow(row.label, ctrl, tipOf(row))
                end
            end
            holder.panels[#holder.panels + 1] = panel
        end
    end
    return holder
end

-- SettingsPanel builds one panel's options in another frame, such as a setup step, from the same rows the Settings
-- page shows. only, a list of row labels, keeps just those rows. It gives nil for a panel nothing has named.
function UI:SettingsPanel(parent, catKey, panelTitle, width, only)
    local keep
    if only then
        keep = {}
        for _, label in ipairs(only) do keep[label] = true end
    end
    local cat = category(catKey)
    for _, p in ipairs(cat and cat.panels or {}) do
        if p.title == panelTitle then
            local panel = UI:Panel(parent, p.title, width or PANEL_WIDTH)
            for _, row in ipairs(p.rows) do
                if (row.show and not row.show()) or (keep and not keep[row.label]) then -- luacheck: ignore 542
                elseif row.kind == "frame" then
                    local f = row.make(panel)
                    panel:AddFrame(f, f:GetHeight())
                else
                    panel:AddRow(row.label, control(row, panel), tipOf(row))
                end
            end
            return panel
        end
    end
    return nil
end

-- Panels flow into as many columns as fit at their narrowest, then widen to fill the page, each panel going under
-- the shortest column so far.
local function layout(holder)
    local width = scroll:GetWidth() or 0
    if width <= 0 then width = 2 * PANEL_WIDTH + GAP end
    local columns = math.max(1, math.floor((width - 4 + GAP) / (PANEL_WIDTH + GAP)))
    -- A category of tables, such as Permissions, takes the whole width in one column.
    if holder.wide then columns = 1 end
    local panelWidth = math.floor((width - 4 - (columns - 1) * GAP) / columns)
    local heights = {}
    for i = 1, columns do heights[i] = 0 end
    for _, panel in ipairs(holder.panels) do
        local col = 1
        for i = 2, columns do
            if heights[i] < heights[col] then col = i end
        end
        panel:ClearAllPoints()
        panel:SetWidth(panelWidth)
        panel:SetPoint("TOPLEFT", (col - 1) * (panelWidth + GAP), -heights[col])
        heights[col] = heights[col] + panel:GetHeight() + GAP
    end
    local tallest = 0
    for i = 1, columns do tallest = math.max(tallest, heights[i]) end
    holder:SetHeight(math.max(1, tallest))
    scroll.content:SetWidth(width)
    scroll:Fit(tallest)
end

local WHO_GUILD = { guild = true, permissions = true }
local WHO_NONE = { about = true, changelog = true }

local function visibleCategories()
    local out = {}
    for _, c in ipairs(CATEGORIES) do
        if not c.show or c.show() then out[#out + 1] = c end
    end
    return out
end

function UI:ShowSettings(key)
    if not page then return end
    local cats = visibleCategories()
    local cat = category(key or selected)
    if not cat or (cat.show and not cat.show()) then cat = cats[1] end
    selected = cat.key
    for k, holder in pairs(built) do
        if k ~= cat.key then holder:Hide() end
    end
    -- Categories whose options read live data are built afresh each time they open.
    local fresh = cat.key == "profile" or cat.key == "guild" or cat.key == "bindings" or cat.key == "permissions"
    -- A rebuild leaves the old frames behind, so one only happens when something they show has changed.
    if fresh and built[cat.key] and (stale[cat.key] ~= false or built[cat.key].shape ~= shapeOf(cat)) then
        built[cat.key]:Hide()
        built[cat.key] = nil
    end
    stale[cat.key] = false
    built[cat.key] = built[cat.key] or buildCategory(cat)
    built[cat.key]:Show()
    layout(built[cat.key])
    for i, c in ipairs(cats) do
        local b = categoryButtons[i]
        if not b then
            b = CreateFrame("Button", nil, list.items or list)
            b:SetHeight(26)
            b:SetPoint("TOPLEFT", 0, -26 - (i - 1) * 26)
            b:SetPoint("RIGHT", -15, 0)
            b.sel = b:CreateTexture(nil, "BACKGROUND")
            b.sel:SetAllPoints()
            UI.Gradient(b.sel, "HORIZONTAL", 0.93, 0.77, 0.25, 0.22, 0.93, 0.77, 0.25, 0.03)
            local hl = b:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints()
            hl:SetTexture("Interface\\FriendsFrame\\UI-FriendsFrame-HighlightBar-Blue")
            hl:SetBlendMode("ADD")
            b.text = UI:Text(b, "GameFontHighlight")
            b.text:SetPoint("LEFT", 10, 0)
            b:SetScript("OnClick", function(self) UI:ShowSettings(self.key) end)
            categoryButtons[i] = b
        end
        b.key = c.key
        b.text:SetText(c.label)
        b.sel:SetShown(c.key == selected)
        b:Show()
    end
    for i = #cats + 1, #categoryButtons do categoryButtons[i]:Hide() end
    -- The strip says whose settings these are: this character's, the whole guild's, or nobody's for About and
    -- the Changelog.
    if page.who then
        if WHO_GUILD[selected] then
            page.who:SetText("Guild-wide")
        elseif WHO_NONE[selected] then
            page.who:SetText("")
        else
            page.who:SetText((UnitName("player") or "") .. ", this character")
        end
    end
end

function UI.BuildSettings(container, toolbar)
    page = container
    -- The toolbar strip names the page and whose settings these are, with the setup steps again on the right.
    if toolbar then
        page.heading = UI:Text(toolbar, "GameFontNormalLarge", "Settings")
        page.heading:SetPoint("LEFT", 10, 0)
        UI.Accent(page.heading)
        page.who = UI:Text(toolbar, "GameFontDisable", (UnitName("player") or "") .. ", this character")
        page.who:SetPoint("LEFT", page.heading, "RIGHT", 8, -1)
        page.setup = UI:Button(toolbar, "Player setup", 100, function() UI:RunSetup() end)
        page.setup:SetPoint("RIGHT", -4, 0)
    end
    local left = CreateFrame("Frame", nil, page)
    left:SetPoint("TOPLEFT", 4, -4)
    left:SetPoint("BOTTOMLEFT", 4, 4)
    left:SetWidth(LIST_WIDTH)
    local bg = left:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.3)
    local edge = left:CreateTexture(nil, "BORDER")
    edge:SetPoint("TOPRIGHT")
    edge:SetPoint("BOTTOMRIGHT")
    edge:SetWidth(1)
    edge:SetColorTexture(0, 0, 0, 1)
    list = left
    local bar = UI:SectionBar(left, "Settings")
    bar:SetPoint("TOPLEFT")
    bar:SetPoint("TOPRIGHT", -15, 0)
    left.bar = bar
    left.items = CreateFrame("Frame", nil, left)
    left.items:SetAllPoints()
    UI:FoldColumn(left, { key = "settings.list", label = "Settings", width = LIST_WIDTH, resizable = true,
        min = 110, max = 240, hide = { bar, left.items } })

    scroll = UI:Scroll(page, 2 * PANEL_WIDTH + GAP)
    scroll:SetPoint("TOPLEFT", left, "TOPRIGHT", 10, 0)
    scroll:SetPoint("BOTTOMRIGHT", -26, 4)
    scroll:EdgeToEdge(26, 4, true)
    scroll:SetScript("OnSizeChanged", function()
        if built[selected] and built[selected]:IsShown() then layout(built[selected]) end
    end)

    page:HookScript("OnShow", function() UI:ShowSettings(selected) end)
    -- A sync brings ledger changes in bursts; the open category is drawn again once per burst.
    local again = UI.Settled(function()
        if page:IsVisible() and stale[selected] then UI:ShowSettings(selected) end
    end, 0.3)
    local function changed()
        for k in pairs(stale) do stale[k] = true end
        stale.profile, stale.guild, stale.bindings, stale.permissions = true, true, true, true
        if not page:IsVisible() then return end
        local holder, cat = built[selected], category(selected)
        if selected == "guild" and holder and cat and holder.shape == shapeOf(cat) then
            refreshValues(holder)
        elseif selected == "profile" or selected == "guild" or selected == "permissions" then
            again()
        end
    end
    ns.RegisterCallback(page, "LEDGER_UPDATED", changed)
    ns.RegisterCallback(page, "ROSTER_UPDATED", function()
        stale.profile, stale.permissions = true, true
    end)
    ns:On("UPDATE_BINDINGS", function() stale.bindings = true end)
    UI:ShowSettings(selected)
end
