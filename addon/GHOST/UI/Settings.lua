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

local function onUnlessOff(v)
    if v then return nil end
    return false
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

local CATEGORIES = {
    { key = "profile",     label = "Profile",      show = inGuild, panels = {} },
    { key = "general",     label = "General",      panels = {} },
    { key = "appearance",  label = "Appearance",   panels = {} },
    { key = "widgets",     label = "Widgets",      panels = {} },
    { key = "bindings",    label = "Key bindings", panels = {} },
    { key = "games",       label = "Games",        panels = {} },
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

function UI:AddSetting(catKey, panelTitle, row)
    local p = panelOf(catKey, panelTitle)
    p.rows[#p.rows + 1] = row
    built[catKey] = nil
end

local function pageChoices()
    local out = {}
    for _, def in ipairs(UI:GetPages()) do
        if def.key ~= "settings" and UI:IsPageVisible(def) then out[#out + 1] = { def.key, def.label } end
    end
    return out
end

UI:AddSetting("general", "Window", { kind = "choice", label = "Start page", tip = "Shown on opening",
    choices = pageChoices, get = function() return char().startPage or "overview" end,
    set = function(v) char().startPage = v end })
UI:AddSetting("general", "Window", { kind = "choice", label = "Clock", tip = "Times across GHOST",
    choices = function() return { { false, "12-hour" }, { true, "24-hour" } } end,
    get = function() return char().clock24 == true end, set = function(v) char().clock24 = v or nil end })
UI:AddSetting("general", "Window", { kind = "check", label = "Vault window",
    tip = "Bank page opens with the guild vault",
    get = function() return char().vaultWindow ~= false end,
    set = function(v) char().vaultWindow = onUnlessOff(v) end })
UI:AddSetting("general", "Window", { kind = "check", label = "Game guild window first",
    tip = "Guild key opens the game window|nGHOST opens from its tab",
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
    tip = "Chat line with the next raid and what changed since last login",
    get = function() return char().loginSummary == true end,
    set = function(v) char().loginSummary = v or nil end })
UI:AddSetting("general", "Reminders", { kind = "choice", label = "Before raids",
    tip = "Chat and screen reminder before a night marked Going or Late",
    choices = function() return { { 0, "Off" }, { 15, "15 minutes" }, { 30, "30 minutes" }, { 60, "1 hour" } } end,
    get = function() return char().remind or 0 end, set = function(v) char().remind = v end })
local function charCheck(cat, panel, label, field, tip, onByDefault)
    UI:AddSetting(cat, panel, { kind = "check", label = label, tip = tip,
        get = function()
            if onByDefault then return char()[field] ~= false end
            return char()[field] == true
        end,
        set = function(v)
            if onByDefault then
                if v then char()[field] = nil else char()[field] = false end
            else
                char()[field] = v or nil
            end
        end })
end
charCheck("general", "Calendar", "Show all teams", "calAll", "Every team's nights|nOpens on All teams")
UI:AddSetting("general", "Calendar", { kind = "choice", label = "Week starts on",
    tip = "First column of the month|nTuesday is raid reset day",
    choices = function()
        local out = {}
        for i, name in ipairs(UI.WEEKDAYS) do out[i] = { i, name } end
        return out
    end,
    get = function() return UI.WeekStart() end,
    set = function(v) char().weekStart, char().weekMon = v, nil end })
charCheck("general", "Scratchpad", "Pins at login", "pinsLogin", "Pinned notes shown at login", true)
UI:AddSetting("general", "Price check", { kind = "check", label = "Answer price checks",
    tip = "Guild chat ?[item] gets a whispered price|nGuildmates can whisper ?[item] too"
        .. "|nOne GHOST user answers each ask",
    get = function() return ns.PriceCheck:Enabled() end,
    set = function(v) ns.PriceCheck:SetEnabled(v) end })
UI:AddSetting("general", "Price check", { kind = "choice", label = "Price source",
    tip = "Auction prices come from this addon|nThe other one fills in when this one is missing",
    choices = function() return ns.PriceCheck.SOURCES end,
    get = function() return ns.PriceCheck:Source() end,
    set = function(v) ns.PriceCheck:SetSource(v) end })
UI:AddSetting("general", "Price check", { kind = "check", label = "Hide sent prices",
    tip = "Price whispers GHOST sends stay out of chat",
    get = function() return ns.PriceCheck:HideReplies() end,
    set = function(v) ns.PriceCheck:SetHideReplies(v) end })
UI:AddSetting("general", "Price check", { kind = "text", label = "Prices",
    value = function()
        if ns.PriceCheck.Deferred() then return "GuildPriceCheck answers guild chat here" end
        return ns.PriceCheck:Status()
    end })
charCheck("general", "Scratchpad", "Pushed note alert", "pushAlert", "Chat line when a note reaches a team")
charCheck("general", "Loot", "Post boss loot", "handPost",
    "Master loot: opening a boss's loot for the first time lists it all in raid chat", true)
charCheck("general", "Loot", "Hand out on award", "handGive",
    "Master loot: an awarded item goes from the corpse to the winner", true)
charCheck("general", "Loot", "Fill trades", "handFill",
    "Trading a winner puts the items they won from these bags in the trade", true)
charCheck("general", "Loot", "Announce trades", "handAnnounce",
    "Raid items traded away get a raid chat line naming who got them", true)
local function holderChoices(field)
    return function()
        local out = { { false, "Loot master" } }
        local seen = {}
        local held = char()[field]
        local keys = {}
        for key in pairs(ns.Roll and ns.Roll:Group() or {}) do keys[#keys + 1] = key end
        if held then keys[#keys + 1] = held end
        table.sort(keys, function(a, b) return UI.MemberName(a) < UI.MemberName(b) end)
        for _, key in ipairs(keys) do
            if not seen[key] then
                seen[key] = true
                out[#out + 1] = { key, UI.MemberName(key) }
            end
        end
        return out
    end
end
UI:AddSetting("general", "Loot", { kind = "choice", label = "Disenchanter",
    tip = "Disenchant awards and rules go to this raider", choices = holderChoices("handDE"),
    get = function() return char().handDE or false end, set = function(v) char().handDE = v or nil end })
UI:AddSetting("general", "Loot", { kind = "choice", label = "Bank holder",
    tip = "Bank awards and rules go to this raider", choices = holderChoices("handBank"),
    get = function() return char().handBank or false end, set = function(v) char().handBank = v or nil end })
local function ruleChoices()
    return { { false, "Roll or award" }, { "de", "Disenchanter" }, { "bank", "Bank holder" },
        { "me", "Loot master" } }
end
UI:AddSetting("general", "Loot", { kind = "choice", label = "Under loot history quality",
    tip = "Master loot items below the quality the guild records|nHanded out when the corpse opens",
    choices = ruleChoices, get = function() return char().handLow or false end,
    set = function(v) char().handLow = v or nil end })
UI:AddSetting("general", "Loot", { kind = "choice", label = "Trade goods and gems",
    tip = "Shards, crystals and other trade goods on master loot|nHanded out when the corpse opens",
    choices = ruleChoices, get = function() return char().handGoods or false end,
    set = function(v) char().handGoods = v or nil end })
UI:AddSetting("general", "Loot", { kind = "button", label = "Item rules", text = "Clear",
    show = function() return ns.Handout and ns.Handout:RuleCount() > 0 end,
    tip = function()
        return (ns.Handout and ns.Handout:RuleCount() or 0) .. " items always go to the same raider"
            .. "|nSet from the Loot to roll menu"
    end,
    run = function()
        char().handItems = nil
        UI:ShowSettings("general")
    end })
charCheck("general", "Crafting", "Craft requests", "craftNotice",
    "Chat line for new and missed requests for recipes this character knows", true)
charCheck("general", "Crafting", "Recipe reminder", "recipeHintOn",
    "Chat line once when a profession's recipes are unshared", true)

local function applyLook()
    if UI.ApplyLook then UI:ApplyLook() end
    ns:Fire("LOOK_CHANGED")
end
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
    tip = "Theme, fonts, border and texture from EllesmereUI|nOff keeps the GHOST style",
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
    value = function() return UI.Synced() and "Style synced" or "Detected but not synced" end })

UI:AddSetting("appearance", "Layout", { kind = "button", label = "Section sizes",
    tip = "Dragged sizes back to default", text = "Reset", run = function() UI:RestoreColumns() end })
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
for _, r in ipairs(UI.BUTTON_ROLES) do
    local role, field = r[1], "btn_" .. r[1]
    UI:AddSetting("appearance", "Buttons", { kind = "choice", label = r[2],
        tip = "Square, Blizzard rounded, or EllesmereUI when it is installed",
        choices = function() return UI.ButtonSkins() end,
        get = function() return UI.ButtonSkinFor(role) end,
        set = function(v)
            look()[field] = v ~= UI.ButtonSkinDefault(role) and v or nil
            applyLook()
        end })
end
UI:AddSetting("appearance", "Theme", { kind = "check", label = "Row stripes", tip = "Every other row lighter",
    get = function() return look().stripes ~= false end,
    set = function(v) look().stripes = onUnlessOff(v); applyLook() end })

UI:AddSetting("appearance", "Motion", { kind = "check", label = "Animations", tip = "Drawers and panels slide",
    get = function() return look().anim ~= false end,
    set = function(v)
        look().anim = onUnlessOff(v)
        redraw()
    end })
UI:AddSetting("appearance", "3D models", { kind = "check", label = "3D portraits",
    tip = "Animated character model behind the character drawer's title|nOff saves some performance",
    get = function() return look().portrait ~= false end,
    set = function(v)
        look().portrait = onUnlessOff(v)
        ns:Fire("LOOK_CHANGED")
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

UI:AddSetting("appearance", "3D models", { kind = "check", label = "Boss models",
    tip = "Animated 3D bosses in the Journal|nOff saves some performance",
    get = function() return look().bossModels ~= false end,
    set = function(v)
        look().bossModels = onUnlessOff(v)
        if UI.RefreshLootPage then UI.RefreshLootPage() end
    end })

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
lookChoice("Window", "Texture", "tex", UI.TextureChoices, "Game art and SharedMedia|nDetected at login", "parchment",
    true)

lookChoice("Font", "Global font", "font", UI.FontChoices,
    "GHOST only|nExpressway when installed, else EUI Highway|nSharedMedia fonts listed too", "expressway", true)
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
sizeChoice("Header size", "headPx", "Gold headings and titles|nLarger ones keep their place")
sizeChoice("Text size", "bodyPx", "Everything else|nSmaller text keeps its place")
local FONT_COLOURS = { { "theme", "Theme" } }
for _, c in ipairs({ { "ffd100", "Gold" }, { "ffffff", "White" }, { "e6d5ac", "Parchment" }, { "8fd3ff", "Ice" },
    { "9be37a", "Green" }, { "ff9f40", "Orange" }, { "e88cff", "Violet" } }) do
    FONT_COLOURS[#FONT_COLOURS + 1] = { c[1], "|cff" .. c[1] .. c[2] .. "|r" }
end
lookChoice("Font", "Header colour", "headCol", FONT_COLOURS, "Theme keeps the gold|nClass and status colours stay",
    "theme")
lookChoice("Font", "Text colour", "bodyCol", FONT_COLOURS, "Theme keeps the white|nClass and status colours stay",
    "theme")
lookChoice("Font", "Effect", "fx", UI.EFFECTS, "Shadow or border", "shadow", true)

lookChoice("Size", "Window scale", "scale", { { 70, "70%" }, { 80, "80%" }, { 90, "90%" }, { 100, "100%" },
    { 110, "110%" }, { 125, "125%" } }, "Size of the whole window", 100)

UI:AddSetting("appearance", "Colour", { kind = "check", label = "Colour-blind safe",
    tip = "Blue, yellow and orange|nNo red-green",
    get = function() return look().cb == true end,
    set = function(v) look().cb = v or nil; applyLook() end })

UI:AddSetting("appearance", "Defaults", { kind = "button", label = "Appearance", tip = "Every option back to default",
    text = "Reset", run = function()
        local sync = look().euiSync
        char().look = { euiSync = sync }
        applyLook()
        redraw()
    end })

local function openGameBindings()
    local G = _G
    if G.KeyBindingFrame_LoadUI then G.KeyBindingFrame_LoadUI() end
    local frame, game = G.KeyBindingFrame, G.Settings
    if frame and G.ShowUIPanel then
        G.ShowUIPanel(frame)
    elseif game and game.OpenToCategory and game.KEYBINDINGS_CATEGORY_ID then
        game.OpenToCategory(game.KEYBINDINGS_CATEGORY_ID)
    else
        ns:Print("Game menu > Key Bindings > GHOST")
    end
end
UI:AddSetting("bindings", "Key bindings", { kind = "button", label = "Game key bindings",
    tip = "Opens the game's Key Bindings at the GHOST heading", text = "Open", run = openGameBindings })
UI:AddSetting("bindings", "Key bindings", { kind = "text", label = "Open GHOST", tip = "Game's Key Bindings > GHOST",
    value = function()
        local ownKey = GetBindingKey and GetBindingKey("GHOST_TOGGLE")
        if ownKey then return ownKey end
        local key = GetBindingKey and GetBindingKey("TOGGLEGUILDTAB")
        return char().gameGuildFirst and "From the guild window" or (key or "J")
    end })
for _, b in ipairs({ { "GHOST_SCRATCHPAD", "Open Scratchpad" }, { "GHOST_PINNED", "Pinned notes and widgets" } }) do
    UI:AddSetting("bindings", "Key bindings", { kind = "text", label = b[2], tip = "Game's Key Bindings > GHOST",
        value = function()
            return GetBindingKey and GetBindingKey(b[1]) or "|cff777777Not set|r"
        end })
end

UI:AddSetting("profile", "Characters", { kind = "frame", label = nil, make = function(parent)
    local holder = CreateFrame("Frame", nil, parent)
    local keys = {}
    for key in pairs(ns.db and ns.db.characters or {}) do keys[#keys + 1] = key end
    table.sort(keys)
    for i, key in ipairs(keys) do
        local c = ns.db.characters[key]
        local line = UI:Text(holder, "GameFontHighlight")
        line:SetPoint("TOPLEFT", 10, -(i - 1) * 20)
        local cls = UI.ClassIcon(c.class)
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
        local span = day(a.from) == day(a.to) and day(a.from) or (day(a.from) .. " to " .. day(a.to))
        local line = UI:Text(holder, "GameFontHighlight", span ..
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
UI:AddSetting("profile", "Discord", { kind = "control", label = "Discord name",
    tip = "Shown to guildmates on the Roster|nSame on every character", make = function()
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
local COMPANION_RELEASED = false
UI:AddSetting("profile", "Discord", { kind = "control", label = "Discord user id",
    show = function() return COMPANION_RELEASED end,
    tip = "For mentions in posts|nDiscord Developer Mode > Copy User ID", make = function()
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

UI:AddSetting("profile", "Map", { kind = "check", label = "Share location",
    tip = "Dot on guildmates' world maps|nHidden in instances and combat",
    get = function() return ns.Location and ns.Location.Sharing() end,
    set = function(v) if ns.Location then ns.Location.SetSharing(v) end end })

local function ownWaiting()
    return ns.Ledger and ns.Ledger:OwnWaiting() or {}
end
UI:AddSetting("profile", "Sync", { kind = "button", label = "Waiting entries", text = "Keep",
    show = function() return #ownWaiting() > 0 end,
    tip = function()
        return #ownWaiting() .. " entries under this character's name wait for their author"
            .. "|nKeep them only if this character made them on another PC or before a crash"
    end,
    run = function()
        local n = #ownWaiting()
        if n == 0 then return end
        UI:Confirm("Keep waiting entries", n .. " entries under this character's name wait for their author."
            .. "|nKeep them only if this character made them on another PC or before a crash.", "Keep", function()
                ns.Ledger:KeepOwn()
                UI:ShowSettings("profile")
            end, "Cancel")
    end })

UI:AddSetting("profile", "Sync", { kind = "button", label = "Rebuild from guild", text = "Resync",
    tip = "Drops every guild entry except this character's own|nOnline guildmates send them again",
    run = function()
        UI:Confirm("Resync", "Rebuild this character's guild data from online guildmates?"
            .. "|nIts own entries stay. Everything else is fetched again.", "Resync", function()
                ns:Resync(true)
                UI:ShowSettings("profile")
            end)
    end })

local function rankNames()
    local names = {}
    for _, m in ipairs(ns.Roster and ns.Roster:GetMembers() or {}) do
        if m.rankIndex and m.rank then names[m.rankIndex] = m.rank end
    end
    return names
end
UI:AddSetting("guild", "Officer ranks", { kind = "choice", label = "Officers down to",
    tip = "Every rank from Guild Master to this one|nGuild Master sets",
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
UI:AddSetting("guild", "Time", { kind = "choice", label = "Guild time zone",
    tip = "For the Calendar, events and raid hours",
    choices = function()
        local out = {}
        for _, z in ipairs(ns.Ledger.ZONES) do out[#out + 1] = { z[1], z[2] } end
        return out
    end,
    get = function() return ns.Ledger and ns.Ledger:State().tz or "server" end,
    set = function(v)
        if not ns.Ledger:Add("guild.set", { tz = v }) then ns:Print("Guild Master only") end
    end, enabled = isGuildMaster })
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
            local who = UI:Text(holder, "GameFontHighlight", r.holder and UI.ColoredName(r.holder) or "–")
            UI.NameLinks(holder)
            who:SetPoint("TOPRIGHT", -10, -y - 3)
            y = y + 22
        end
    end
    if #roles == 0 then
        local none = UI:Text(holder, "GameFontDisable", "None yet (for example raid lead or banker)")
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
    get = function() return ns.Ledger and ns.Ledger:TrialsOnJoin() or false end,
    set = function(v)
        if not ns.Ledger:Add("guild.set", { trialJoin = v and 1 or 0 }) then ns:Print("Guild Master only") end
    end })
UI:AddSetting("guild", "Members", { kind = "choice", label = "Trial length", tip = "Days until the review",
    choices = function() return { { 7, "1 week" }, { 14, "2 weeks" }, { 21, "3 weeks" }, { 30, "30 days" } } end,
    get = function() return ns.Ledger and ns.Ledger:State().trialDays or 14 end,
    set = function(v)
        if not ns.Ledger:Add("guild.set", { trialDays = v }) then ns:Print("Guild Master only") end
    end })
local function guildChoice(panel, label, tip, field, choices, default)
    UI:AddSetting("guild", panel, { kind = "choice", label = label, tip = tip,
        choices = function() return choices end,
        get = function() return ns.Ledger and ns.Ledger:State()[field] or default end,
        set = function(v)
            if not ns.Ledger:Add("guild.set", { [field] = v }) then ns:Print("Guild Master only") end
        end, enabled = isGuildMaster })
end
guildChoice("Members", "Inactive after", "Offline this long goes on the Roster's inactive list", "inactiveDays",
    { { 14, "2 weeks" }, { 30, "30 days" }, { 60, "60 days" }, { 90, "90 days" } }, 30)
guildChoice("Events", "Start window", "Groups fill this long before the start", "startWindow",
    { { 15, "15 minutes" }, { 30, "30 minutes" }, { 60, "1 hour" }, { 120, "2 hours" } }, 60)
guildChoice("Events", "Master loot reminder", "Chat line to the raid leader until set", "mlRemind",
    { { 0, "Off" }, { 1, "Every minute" }, { 2, "Every 2 minutes" }, { 5, "Every 5 minutes" } }, 2)
guildChoice("Team logs", "Default visibility", "For teams that never chose|nTeam leaders can change it", "teamLogs",
    { { "leaders", "Leadership" }, { "team", "Whole team" } }, "leaders")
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
local function gameSwitch(panel, label, tip, field)
    UI:AddSetting("games", panel, { kind = "check", label = label, tip = tip .. "|nOfficers set",
        get = function() return not (ns.Ledger and (ns.Ledger:State().gamesOff or {})[field]) end,
        set = function(v)
            if not ns.Ledger:Add("games.set", { [field] = v and 1 or 0 }) then ns:Print("Officers only") end
        end, enabled = isOfficer })
end
UI:AddSetting("games", "Flight paths", { kind = "check", label = "Offer games on flights",
    tip = "A small window asks to open Games when a flight starts|nApplies to every character on this account",
    get = function() return UI.FlightOffer() end,
    set = function(v) UI.SetFlightOffer(v) end })
gameSwitch("Guild games", "Games page", "Off hides the Games tab for the whole guild", "page")
gameSwitch("Guild games", "Deathroll", "Off removes Deathroll from the Games list", "deathroll")
gameSwitch("Guild games", "Poker", "Off removes Poker from the Games list", "poker")
gameSwitch("Guild games", "Minesweeper", "Off removes Minesweeper from the Games list", "mines")
gameSwitch("Guild games", "Solitaire", "Off removes Solitaire from the Games list", "solitaire")
gameSwitch("Guild games", "FreeCell", "Off removes FreeCell from the Games list", "freecell")
gameSwitch("Guild games", "Daily Word", "Off removes Daily Word from the Games list", "words")
gameSwitch("Guild games", "Cryptfall", "Off removes Cryptfall from the Games list", "crypt")
gameSwitch("Guild games", "Pinball", "Off removes Pinball from the Games list", "pinball")
gameSwitch("Guild games", "Sudoku", "Off removes Sudoku from the Games list", "sudoku")
gameSwitch("Poker", "Points won from AI count",
    "On: points won from AI players count at Ranked (Points) tables|nOff: hands with AI are free play", "ai")
UI:AddSetting("games", "Poker", { kind = "check", label = "Chip and card animations",
    tip = "Chips slide to the pot and cards fly from the dealer",
    get = function() return not (ns.char and ns.char.pkCalm) end,
    set = function(v)
        ns.char = ns.char or {}
        ns.char.pkCalm = not v or nil
    end })
UI:AddSetting("games", "Poker", { kind = "check", label = "Table sounds",
    tip = "Game sounds for chips, cards, wins and the turn to act",
    get = function() return not (ns.char and ns.char.pkQuiet) end,
    set = function(v)
        ns.char = ns.char or {}
        ns.char.pkQuiet = not v or nil
    end })
UI:AddSetting("games", "Poker", { kind = "check", label = "Announce tables in guild chat",
    tip = "Guild tables post a line when they open|nThe host posts the results when the table closes",
    get = function() return not (ns.char and ns.char.pkNoAnnounce) end,
    set = function(v)
        ns.char = ns.char or {}
        ns.char.pkNoAnnounce = not v or nil
    end })
UI:AddSetting("games", "Minesweeper", { kind = "check", label = "Question marks",
    tip = "Right-click cycles flag, question mark, then clear|nOff skips the question mark",
    get = function() return not (ns.char and ns.char.msNoMarks) end,
    set = function(v)
        ns.char = ns.char or {}
        ns.char.msNoMarks = not v or nil
    end })
UI:AddSetting("games", "Pinball", { kind = "check", label = "Pinball sounds",
    tip = "Game sounds for bumpers, targets and jackpots",
    get = function() return not (ns.char and ns.char.pbQuiet) end,
    set = function(v)
        ns.char = ns.char or {}
        ns.char.pbQuiet = not v or nil
    end })
local function devSwitch(label, tip, field)
    UI:AddSetting("guild", "In dev", { kind = "check", label = label .. " (WIP)", tip = tip .. "|nOfficers set",
        get = function() return ns.Ledger ~= nil and ns.Ledger:PageOn(field) end,
        set = function(v)
            if not ns.Ledger:Add("pages.set", { [field] = v and 1 or 0 }) then ns:Print("Officers only") end
        end, enabled = isOfficer })
end
devSwitch("Layers page", "Adds Layers to the Tools folder for the whole guild", "layers")
devSwitch("LFG page", "Adds LFG to the Tools folder for the whole guild|nRecruiting stays on either way", "lfg")
devSwitch("Sims page", "Adds Sims to the Tools folder for the whole guild", "sims")
UI:AddSetting("guild", "Warcraft Logs", { kind = "check", label = "Combat log on raid nights",
    tip = "On inside the raid|nOff on leaving|nGuild Master sets",
    get = function() return ns.Ledger and (ns.Ledger:State().combatLog or 1) == 1 end,
    set = function(v)
        if not ns.Ledger:Add("guild.set", { combatLog = v and 1 or 0 }) then ns:Print("Guild Master only") end
    end })
local function inviteSetting(label, tip, field, kind)
    UI:AddSetting("guild", "Discord", { kind = "control", label = label, tip = tip, make = function()
        local box = UI:EditBox(nil, nil, 200)
        box:SetMaxLetters(120)
        local function current()
            local invite = ns.Ledger:State()[field]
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
                UI.Write(kind, { url = "none" })
            elseif not (ns.Ledger._discordInvite(v) and ns.Ledger:Add(kind, { url = v })) then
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
end
inviteSetting("Invite link", "discord.gg link|nShown on the Overview to copy", "discordInvite", "invite.set")
inviteSetting("Pug raid invite", "Second server for pug raids|nShown on the Overview", "pugInvite", "invite.pug")
local PAGE_COLUMN_NAMES = { lead = "Team leader", raider = "Raider", member = "Member", trial = "Trial" }

local function accessColumns()
    local cols = {}
    for _, r in ipairs(ns.Ledger:OfficerRoles()) do cols[#cols + 1] = { r.id, r.name, "Officer role: " .. r.name } end
    for _, c in ipairs(ns.Ledger.PAGE_COLUMNS) do
        cols[#cols + 1] = { c, PAGE_COLUMN_NAMES[c], c == "lead" and "Leads a team|nOwn team only" or
            c == "raider" and "On a team" or c == "trial" and "On trial" or "Every other member" }
    end
    return cols
end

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
            local cb = UI.Adopt(CreateFrame("CheckButton", nil, holder, "UICheckButtonTemplate"))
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
                GameTooltip:AddLine(r[2], 1, 1, 1)
                GameTooltip:AddLine("For: " .. c[2], 1, 0.82, 0)
                GameTooltip:AddLine(r.fixed or (c[3] .. (gm and "" or "|nGuild Master edits")), nil, nil, nil, true)
                GameTooltip:Show()
            end)
            cb:SetScript("OnLeave", GameTooltip_Hide)
        end
    end
    local lines = { gm and "Changes logged" or "Read only: Guild Master edits" }
    for _, l in ipairs(footText) do lines[#lines + 1] = l end
    local foot = UI:Text(holder, "GameFontDisable", table.concat(lines, "\n"))
    foot:SetPoint("TOPLEFT", 10, -(#rows + 1) * ROW_H - 4)
    foot:SetPoint("RIGHT", -10, 0)
    foot:SetJustifyH("LEFT")
    holder:SetHeight((#rows + 1) * ROW_H + 12 + #lines * 14)
    holder:SetWidth(cellX(#cols + 1) + 10)
    return holder
end

UI:AddSetting("permissions", "Page access", { kind = "frame", sig = function()
    return ns.Ledger and ns.Ledger:PageOn("layers") and "layers" or ""
end, make = function(parent)
    local Ledger = ns.Ledger
    local labels = {}
    for _, def in ipairs(UI:GetPages()) do labels[def.key] = def.label end
    local rows = {}
    for _, pg in ipairs(Ledger.PAGES) do
        if Ledger:PageOn(pg) then rows[#rows + 1] = { pg, labels[pg] or pg } end
    end
    return accessTable(parent, rows,
        function(pg, col) return Ledger:PageAllowed(pg, col) end,
        function(pg, col, on) return Ledger:Add("page.set", { page = pg, col = col, on = on and 1 or 0 }) end,
        { "Guild Master and officers without a role see every page", "Overview and Settings always show" })
end })

UI:AddSetting("permissions", "Actions", { kind = "frame", make = function(parent)
    local Ledger = ns.Ledger
    local rows = {
        { "teams", "Create teams", fixed = "Guild Master and officer roles|nFixed" },
        { "events", "Create events", fixed = "Guild Master, officer roles and team leaders|nFixed" },
    }
    for _, a in ipairs(Ledger.ACTIONS) do rows[#rows + 1] = { a[1], a[2] } end
    local FIXED = { teams = { lead = false }, events = { lead = true } }
    return accessTable(parent, rows,
        function(act, col)
            local f = FIXED[act]
            if f then return not PAGE_COLUMN_NAMES[col] or f[col] == true end
            return Ledger:ActAllowed(act, col)
        end,
        function(act, col, on) return Ledger:Add("perm.set", { act = act, col = col, on = on and 1 or 0 }) end,
        { "Guild Master may do everything", "Officers without a role keep every officer row",
            "Team leaders run their own team whatever the table says" })
end })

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
UI:AddSetting("about", "Source", { kind = "control", label = "Source", tip = "Select, then Ctrl+C",
    make = copyBox("https://github.com/hustlersdev/ghost") })
UI:AddSetting("about", "Source", { kind = "text", label = "Bug reports", value = "GitHub issues" })
UI:AddSetting("about", "Credits", { kind = "text", label = "Testing", value = "Hostiles guild" })
UI:AddSetting("about", "Credits", { kind = "text", label = "Contributors", value = "Approved on GitHub" })
UI:AddSetting("about", "Credits", { kind = "text", label = "Font", value = "EUI Highway (EllesmereUI)" })
UI:AddSetting("about", "AI use", { kind = "text", label = "Built with", value = "Claude by Anthropic" })
UI:AddSetting("about", "Origin", { kind = "text", label = "Made by", value = "@Vegas on Discord" })
UI:AddSetting("about", "Origin", { kind = "text", label = "For", value = "Hostiles |cffff2020(H)|r on WoW: Forever" })
UI:AddSetting("about", "Origin", { kind = "text", label = "Hostiles", value = "Founded 2026" })
UI:AddSetting("about", "Origin", { kind = "text", label = "Hustlers community", value = "Founded 2019" })

local CHANGE_TYPES = { { "Added", "Good" }, { "Changed", "faire" }, { "Fixed", "Mid" }, { "Removed", "Bad" } }
local CHANGE_AREAS = { "Overview", "Roster", "Teams", "Calendar", "Raids", "Loot", "Crafting", "Bank", "Scratchpad",
    "Layers", "LFG", "Sims", "Games", "Officers", "Settings", "Sync", "Chat", "General" }
local CHANGES = {
    { v = "0.29.0",
        { "Added", "Games", "Four Pinball machines: Graveyard, Dragon's Lair, Moonwell and Clockwork" },
        { "Added", "Games", "A guild leaderboard for each Pinball machine, with earlier scores kept under Graveyard" },
        { "Added", "Games", "Pinball jackpots bring a second ball, and points double while both are in play" },
        { "Changed", "Games", "Wrong Sudoku numbers show in red as soon as they are placed" },
        { "Fixed", "Games", "The Minesweeper timer stops while the game is closed, minimized or on another page" },
    },
    { v = "0.28.1",
        { "Fixed", "Games", "Escape deselects a game pop-out and leaves it open instead of closing it" },
        { "Fixed", "Games", "Escape on a selected pop-out pauses Pinball and Cryptfall" },
    },
    { v = "0.28.0",
        { "Added", "Games", "Minimize button on every game pop-out, shrinking it to a small movable ghost" },
        { "Added", "Games", "Minimized ghosts bounce when a Poker or Deathroll turn is waiting" },
        { "Changed", "Games", "Daily Word tiles are green for the right spot and yellow for the wrong spot" },
        { "Changed", "Loot", "The roll window has the same clearer minimize button" },
    },
    { v = "0.27.0",
        { "Added", "Games", "Cryptfall, a falling-stone game that speeds up and sends a ghost every 10 rows" },
        { "Added", "Games", "Pinball, a three-ball arcade table with a jackpot to light by spelling GHOST" },
        { "Added", "Games", "Sudoku in Easy, Medium and Hard, with three undos per puzzle" },
        { "Added", "Games", "Guild leaderboards and pop-out windows for all three new games" },
        { "Added", "Settings", "Officer switches for Cryptfall, Pinball and Sudoku under Games" },
    },
    { v = "0.26.0",
        { "Added", "Games", "Solitaire with Draw 1 and Draw 3, each ranked by best time" },
        { "Added", "Games", "FreeCell with the classic numbered deals" },
        { "Added", "Games", "Daily Word, one five-letter word a day with six tries, the same for the whole guild" },
        { "Added", "Games", "Endless Warcraft words in Daily Word, just for fun and not ranked" },
        { "Added", "Games", "Guild leaderboards and pop-out windows for all three new games" },
        { "Added", "Games", "A small window offers GHOST Games when a flight path starts" },
        { "Added", "Settings", "Officer switches for Solitaire, FreeCell and Daily Word under Games" },
        { "Added", "Settings", "Offer games on flights under Games turns the flight window on or off" },
        { "Added", "Loot", "With master loot on, a boss's loot is listed once in raid chat" },
        { "Added", "Loot", "Post boss loot under General turns the boss loot list on or off" },
        { "Added", "Loot", "Request Roll results are posted in raid chat, and the loot master confirms the winner" },
        { "Added", "Loot", "A tied Request Roll offers a 15-second tiebreaker" },
        { "Changed", "Games", "New cards with painted faces and aces, shared by Poker, Solitaire and FreeCell" },
    },
    { v = "0.25.0",
        { "Added", "Overview", "A guild banner with the emblem, members online and a link to the next raid" },
        { "Added", "Raids", "Only show wearable hides loot the character's class cannot equip" },
        { "Added", "Raids", "A gear dropdown filters loot by armor type, weapon type and slot" },
        { "Added", "Raids", "Clicking a tier token lists the set pieces it turns into for each class and spec" },
        { "Added", "Raids", "Missing raid recipes, dungeon recipes and dungeon trash drops" },
        { "Added", "Settings", "A Fine grain texture under Appearance" },
        { "Changed", "Calendar", "Weeks start on Tuesday, raid reset day, and Settings can pick any other day" },
        { "Changed", "Calendar", "Event names lead each line in white, with the time and team dimmed" },
        { "Changed", "Calendar", "Absences show as Away at the bottom of the day, with the names on hover" },
        { "Changed", "Calendar", "Upcoming days in the next month stay bright, and only past days dim" },
        { "Changed", "Calendar", "Delete event sits apart from Edit, and deleting a night from every week asks twice" },
        { "Changed", "Overview", "The message of the day reads as an announcement" },
        { "Changed", "Overview", "The Discord links moved up to the toolbar" },
        { "Changed", "Roster", "The selected member has a gold row and stays bright when offline" },
        { "Changed", "Teams", "Larger team names and clearer section headings" },
        { "Changed", "Raids", "Journal search shows up to 200 results" },
        { "Changed", "General", "A finer background on the Bank, Calendar and Teams pages" },
        { "Changed", "General", "Empty Bank, Loot history, Crafting and Teams lists say how to fill them" },
        { "Fixed", "Raids", "Grand Crusader Dathrohan's drops are listed under the boss instead of Stratholme trash" },
    },
    { v = "0.24.0",
        { "Added", "Settings", "In dev switches for officers turn on the Layers, LFG and Sims pages for the guild" },
        { "Added", "Raids", "Strategy & Assignments and the boss model sit in drawers that fold and resize" },
        { "Added", "Roster", "Items come off a wishlist from the character drawer with an X or a right-click" },
        { "Added", "LFG", "Right-click a wished item to remove it from the wishlist" },
        { "Changed", "General", "Every page has its own tab in one row, and the raised tab slides between pages" },
        { "Changed", "General", "The Layers, LFG and Sims pages are off until an officer turns them on" },
        { "Changed", "Officers", "Invite opens the /ginvite command ready to copy, as the game blocks addon invites" },
        { "Changed", "Officers", "A recruit is marked Invited once the game confirms the invite" },
        { "Changed", "Loot", "Loot to roll moved to the Loot history tab and lists up to 12 items" },
        { "Changed", "Loot", "A minimized or closed roll shows as one line on the Journal, with a Show roll button" },
        { "Changed", "Loot", "Owns it shows beside each roll in the roll window" },
        { "Changed", "Roster", "The character drawer's wishlist is one column with a header for each raid or dungeon" },
        { "Changed", "Scratchpad", "A shorter Erase all confirmation" },
        { "Fixed", "Sync", "An updated GHOST no longer stays on Receive only until GHOST updates" },
        { "Fixed", "Officers", "Remove from guild stays ready while the mouse rests on it" },
        { "Fixed", "Roster", "Recommendations no longer show on top of the Pugs view" },
        { "Fixed", "Roster", "The character drawer's portrait is no longer cut off" },
    },
    { v = "0.23.0",
        { "Added", "Sims", "A Sims page copies WoWSims links and imports results from the sim's Upgrades tab" },
        { "Added", "Sims", "The guild's sim results in one list, with a switch to stop sharing" },
        { "Added", "Loot", "The loot master confirms the winner before an item is awarded" },
        { "Added", "Loot", "A tiebreaker roll for tied players" },
        { "Added", "Loot", "The game's Request Roll ends with an award prompt for the loot master" },
        { "Added", "Loot", "Repeat rolls show in the roll window, and only the first counts" },
        { "Added", "Calendar", "Event times in six US time zones, and a Time zones clock drawer" },
        { "Added", "Raids", "New Barrow Deeps, Hyjal Summit and dungeon drops in the Journal" },
        { "Changed", "Calendar", "Everyone sees an event's composition and the roles still needed" },
        { "Changed", "Raids", "Drops listed as Boss unknown now sit under their boss" },
        { "Changed", "General", "Screen widgets share one layout across characters, with an Own layout setting" },
        { "Changed", "General", "Next raid and Next raid counts are one widget" },
        { "Changed", "General", "Widget rows open their event, member, loot or page" },
        { "Changed", "General", "Empty widgets hide while widgets are locked" },
        { "Changed", "General", "The addon list shows GHOST with Guild Hub beside it" },
        { "Fixed", "Calendar", "Event times stay right across a daylight saving change" },
        { "Fixed", "General", "The Next raid widget counts members who are going by default" },
        { "Fixed", "General", "Widgets fill as soon as they are shown, and scale with the text size" },
    },
    { v = "0.22.0",
        { "Added", "General", "Every player name is a class-coloured link to that player's profile and name menu" },
        { "Added", "General", "The name menu opens the player's loot history" },
        { "Added", "Calendar", "Sign up a pug searches known pugs and recent allies, or adds a new pug" },
        { "Added", "Games", "A poker host can hand the table to another player" },
        { "Changed", "Loot", "The loot history drawer lists each roll on one line with class colours" },
        { "Changed", "Loot", "Rolls say MS and OS" },
        { "Changed", "Games", "Poker seats sit in fixed places and a click on an open seat takes it" },
        { "Changed", "Games", "Poker controls stay in the side panel and the table scales to fit" },
        { "Changed", "Games", "A player away at their turn acts at once and stands up after two misses" },
        { "Changed", "Games", "A stood-up player keeps their chips and an AI takes the seat" },
        { "Fixed", "Loot", "Buttons in the loot history drawer no longer cover the rolls" },
        { "Fixed", "Games", "Poker turns no longer wait behind guild sync" },
        { "Removed", "Games", "The AI style tooltip on poker seats" },
    },
    { v = "0.21.0",
        { "Added", "Loot", "Awarded master loot goes from the corpse straight to the winner" },
        { "Added", "Loot", "Items awarded from the loot master's bags show the winner and the trade time left" },
        { "Added", "Loot", "Trading a winner fills the trade window with the items they won" },
        { "Added", "Loot", "Raid items traded away get a raid chat line naming who got them" },
        { "Added", "Loot", "Hand-out rules send chosen items to a disenchanter, a bank holder or the loot master" },
        { "Added", "Loot", "The Loot to roll menu gains Give to, Hand-out rule, Disenchant and Bank" },
        { "Added", "Loot", "Loot recording carries on when the loot master disconnects" },
        { "Added", "Loot", "Group soft reserve buttons on the Reserves tab" },
        { "Added", "Loot", "The Loot to roll right-click menu works outside a raid" },
        { "Added", "Games", "Deathroll debts can be paid in part by trade" },
        { "Added", "Games", "A debt panel beside the trade window for the player who is owed" },
        { "Added", "Officers", "Officers can undo a ledger entry" },
        { "Added", "Sync", "/ghost resync rebuilds the local copy from the guild" },
        { "Added", "Sync", "A clear update warning when a newer GHOST changes what is shared, and sharing pauses" },
        { "Added", "Roster", "Membership history keeps left members' attendance, loot, rank and scores" },
        { "Added", "Bank", "Members see an officer's public bank tabs" },
        { "Added", "Settings", "Open GHOST has its own key binding in a GHOST section" },
        { "Changed", "Calendar", "Members on no team see the guild's team raid nights" },
        { "Changed", "Roster", "Player tooltips show only over the player's name" },
        { "Changed", "General", "Buttons that save, close or move to another page are red" },
        { "Changed", "Loot", "Winner calls name the spec and roll, or the DKP paid" },
        { "Changed", "Loot", "Reserve boxes find a drop from part of its name" },
        { "Changed", "Loot", "The roll window is wider and closes a few seconds after the award" },
        { "Changed", "Sync", "Syncing sends less and applies new entries without a full rebuild" },
        { "Changed", "Sync", "Demoted officers' later entries no longer count as officer entries" },
        { "Fixed", "Sync", "Own entries made just before a crash are recovered" },
        { "Fixed", "Sync", "Names with Forever surnames match in rolls, loot, reserves, trades and games" },
        { "Fixed", "Games", "Poker seat taking, Remove AI and the table fit" },
        { "Fixed", "Games", "Poker turns reach their player in time when the game limits addon messages" },
        { "Fixed", "Games", "The poker results line no longer gets blocked when a table closes" },
        { "Fixed", "Bank", "The bank log keeps the game's order for changes in the same hour" },
        { "Fixed", "Raids", "Journal search keeps its matches while item info loads" },
        { "Fixed", "Settings", "Switches that start on can be turned off" } },
    { v = "0.20.0",
        { "Added", "Calendar", "Raid nights and events can be marked optional for attendance" },
        { "Added", "Calendar", "No-shows on optional nights keep their attendance and take no DKP absence penalty" },
        { "Added", "Calendar", "Sign pugs up for an upcoming raid from the event drawer with class, spec and role" },
        { "Added", "Calendar", "Invite all also invites signed pugs" },
        { "Added", "Roster", "The Pugs list shows each pug's next signup and missed nights" },
        { "Added", "Chat", "Guild price check: ?[item] in guild chat gets a whispered TSM or Auctionator price" },
        { "Added", "Settings", "Price check settings under General, off by default" },
        { "Added", "Scratchpad", "Text on the board drags to a new spot and edits in place with a click" },
        { "Added", "Scratchpad", "Tank, Healer, Melee, Ranged, Boss and Add stickers" },
        { "Added", "Scratchpad", "Circle, Cone and Square outline tools" },
        { "Added", "Scratchpad", "A See-through box clears the window and board backgrounds" },
        { "Added", "Scratchpad", "Strategy, Assignments and Notes edit in the plan panel" },
        { "Added", "General", "Screen widgets snap together into groups that move and scale as one" },
        { "Added", "General", "Widget edge dots change only the width or the height" },
        { "Added", "General", "Shift-drag or the chain-link button pulls a widget out of its group" },
        { "Added", "General", "A snapped widget's title bar tooltip explains group and Shift dragging" },
        { "Added", "Raids", "The Recent loot widget shows an item's rolls and winner on mouseover" },
        { "Added", "Raids", "Loot to roll lists master loot items left on a corpse until they are rolled out" },
        { "Added", "Raids", "Plain /roll results after the loot master links an item are saved with that loot" },
        { "Added", "Raids", "Not rolling in a Loot to roll item's right-click menu takes it off the list" },
        { "Changed", "Overview", "Recent activity shows only epic and better drops" },
        { "Changed", "Calendar", "Past days are dimmed like days from other months" },
        { "Fixed", "Calendar", "Benched team members no longer count toward an event's composition" },
        { "Fixed", "Raids", "The Journal's Drops header sits centred in its column" } },
    { v = "0.19.0",
        { "Added", "Games", "Minesweeper with Beginner, Intermediate, Expert and Custom boards" },
        { "Added", "Games", "Minesweeper leaderboards for each board, shared with the guild" },
        { "Added", "Games", "Minesweeper pops out into a small window with /mines" },
        { "Added", "Games", "Officers can turn Minesweeper off in Settings under Games" },
        { "Added", "Games", "A note in chat when a lobby's host runs a newer GHOST" },
        { "Added", "Games", "A Check/fold box beside Call any at the poker table" },
        { "Fixed", "Games", "The poker hand panel felt fills its rim with no dark strip at the top" },
        { "Fixed", "Games", "The poker bet amount sits centred in its box" } },
    { v = "0.18.0",
        { "Added", "Games", "Poker and deathroll results count once every player at the table has signed them" },
        { "Added", "Games", "The poker turn clock sounds a raid warning for the last ten seconds" },
        { "Added", "Raids", "Journal loot adds drops recorded on Forever since the last update" },
        { "Changed", "Games", "The winning hand is named in full with its deciding kicker" },
        { "Changed", "Games", "Cards outside the made hand dim instead of a gold box around it" },
        { "Changed", "Games", "AI players bluff more often" },
        { "Changed", "Games", "Host a table has a new layout" },
        { "Changed", "Calendar", "Officers only absence notes travel only to officers" },
        { "Changed", "Bank", "Vault tabs limited to officers are shared only with officers" },
        { "Changed", "Scratchpad", "Team only notes are shared only with the team and officers" },
        { "Changed", "Sync", "GHOST checks who sent each message more strictly" },
        { "Changed", "Sync", "Fewer ledger replays per message for a smoother game in busy guilds" },
        { "Changed", "Raids", "Stratholme wings show as Live and Undead" },
        { "Fixed", "Games", "A poker turn survives a host reload or an AI seat swap" },
        { "Fixed", "Games", "Poker tables survive a double reload" },
        { "Fixed", "Games", "Face-up cards no longer go blank after a flip" },
        { "Fixed", "Games", "The poker hand panel stays still when the turn moves" },
        { "Fixed", "Loot", "Each raid drop is recorded once" },
        { "Fixed", "Loot", "Rolls close at the deadline for everyone" },
        { "Fixed", "Loot", "The soft reserve list stays when the loot master changes" },
        { "Fixed", "Sync", "Raid messages held during a busy moment are no longer lost" },
        { "Fixed", "LFG", "Recruiting posts cannot carry chat codes or replace another guild's listing" } },
    { v = "0.17.3",
        { "Added", "Games", "Poker court cards show Arthas, Sylvanas and Illidan, and aces show one large pip" },
        { "Added", "Games", "Poker sounds for board cards, checks, raises, wins and losing at showdown" },
        { "Added", "Games", "A mute button sits beside Hand rankings at the poker table" },
        { "Added", "Games", "Poker hand history stays after a reload, with the board and each shown hand" },
        { "Added", "Games", "Officers can reset a member's poker points wallet from the Leaderboard" },
        { "Added", "Roster", "Guildmates out of range show a stock face of their race in their helm and shoulders" },
        { "Changed", "Games", "Poker seats show portraits for players in sight and round class icons for the rest" },
        { "Changed", "Games", "Card backs fill with the guild tabard colour" },
        { "Fixed", "Games", "Folded face cards fade like the other cards" },
        { "Fixed", "Games", "The pot total sits in the centre of the table" },
        { "Fixed", "Games", "The bottom corner of each card is turned upside down like a real card" },
        { "Fixed", "Games", "The dealer's plate fits its name" },
        { "Fixed", "Games", "The poker Leaderboard no longer shows a Lua error" } },
    { v = "0.17.2",
        { "Fixed", "Games", "Players can take an AI player's seat at a full poker table" } },
    { v = "0.17.1",
        { "Added", "Games", "AI players each play their own style and slip up like people do" },
        { "Added", "Games", "AI players take random seats when a table opens" },
        { "Added", "Games", "Table sounds for chips, cards, wins and the player's turn" },
        { "Added", "Games", "Guild chat line when a table opens, and the host posts results when it closes" },
        { "Added", "Games", "Leaderboard in the pop-out table window" },
        { "Changed", "Games", "Winning hands name the category first, such as Full house" },
        { "Fixed", "Games", "Ranked (Points) buy-ins and winnings now move the points wallet" } },
    { v = "0.17.0",
        { "Added", "Games", "Poker tables: Texas Hold'em, Omaha and five-card draw with a checked shuffle" },
        { "Added", "Games", "Ranked (Points), Ranked (Gold) and Casual tables with a points wallet" },
        { "Added", "Games", "AI players with lore names fill open seats, each with its own betting style" },
        { "Added", "Games", "Hand rankings chart, Call any, early fold and a pop-out table window" },
        { "Added", "Games", "Games and lobbies survive a host reload, and pause while the host is away" },
        { "Added", "Settings", "Games settings: officers turn the Games page or single games on and off" },
        { "Added", "LFG", "LFG bulletin board with a loot library for every Forever dungeon" },
        { "Added", "Raids", "Journal boss viewer with 3D boss models and the encounter's abilities" },
        { "Added", "Raids", "Journal Misc section with reputation rewards and Pix Xizzix's wares" },
        { "Added", "Raids", "Wishlist and Reserves tab for wishlists, soft reserves and team hard reserves" },
        { "Added", "Roster", "Animated 3D character portrait in the Roster drawer, with Show model" },
        { "Added", "Loot", "Ctrl-click any item in GHOST for the dressing room preview" },
        { "Added", "Calendar", "Day cells show the art of that day's biggest raid" },
        { "Added", "Officers", "Officers set time off for other members, and keep notes on past members" },
        { "Added", "Settings", "Bloodmoon, Greenhouse and Ocean themes" },
        { "Changed", "General", "Tabs sorted into Guild Hub, Organize, Share and Tools folders" },
        { "Changed", "General", "Every dialog rebuilt on shared section panels with one footer style" },
        { "Changed", "General", "Dropdowns open GHOST's own list with keys and scrolling" },
        { "Changed", "General", "Fold strips double as drag handles for resizing side lists and drawers" },
        { "Changed", "General", "Facts sit on their own lines instead of comma-joined lists" },
        { "Changed", "Games", "Deathroll settles debts by trade and keeps a lobby history" },
        { "Changed", "Calendar", "Event drawer rebuilt with section cards and field rows" },
        { "Changed", "Roster", "Rows hover in the player's class colour, with a gold line between online and offline" },
        { "Fixed", "Calendar", "Clicking an event shows it on the first click" },
        { "Fixed", "Teams", "Teams drawer resizing in a loop when opened" } },
    { v = "0.16.0",
        { "Added", "Crafting", "Craft requests open to the guild or to one picked crafter, in a new request window" },
        { "Added", "Crafting", "Crafters hear of requests as a GHOST whisper in their whisper colour, never a pop-up" },
        { "Added", "Crafting", "Crafting tab flashes while a request waits that the player can make or was asked for" },
        { "Added", "Crafting", "Recipe library: where to learn each recipe, and Find sets a map waypoint" },
        { "Added", "Crafting", "Comma-separated search terms, and Roster professions open their recipes" },
        { "Added", "Roster", "Main spec per character from each player's own talents, with class and spec icons" },
        { "Added", "Roster", "Wider character drawer: Gear, General, Attendance, Loot and a shared wishlist" },
        { "Added", "Roster", "Right-click any member name for Go to profile, Whisper and Invite" },
        { "Added", "Officers", "Who invited each member, shown on the Members tab" },
        { "Added", "Officers", "Pugs who run GHOST report their spec and professions to the raid" },
        { "Added", "Calendar", "Warcraft Logs link on events and raid nights" },
        { "Added", "Calendar", "Add attendees missed on a past night from Edit attendance" },
        { "Added", "Raids", "Official raid and boss art on the Raids page and raid nights" },
        { "Added", "Raids", "Plan link beside each boss, Slot and Type filters, and more Hyjal drops" },
        { "Added", "Scratchpad", "Copy boss plans to a team or to My notes" },
        { "Added", "Loot", "Need and Greed group loot wins recorded in Loot history" },
        { "Added", "Loot", "Shift-click links items to chat from Crafting, the Journal and loot histories" },
        { "Added", "Bank", "Bank log shows who and takes notes; requests drawer and tab alert for officers" },
        { "Added", "Overview", "Pug raid Discord invite, and a (?) explaining the message of the day layout" },
        { "Added", "Overview", "One Recent activity row per night for loot awarded to pugs" },
        { "Added", "Settings", "Button styles by role: Square, Blizzard or EllesmereUI, in Appearance" },
        { "Added", "Settings", "GHOST in the game's Options > AddOns" },
        { "Changed", "General", "Scroll bars sit on their own track; resize grips always show a dotted handle" },
        { "Changed", "General", "Resizable side lists open at the narrowest width that clips nothing" },
        { "Changed", "General", "Tooltips show only over item and player names, not whole rows" },
        { "Changed", "Teams", "Members sort tanks, healers, melee, ranged, with Status and Gear centred" },
        { "Changed", "Chat", "GHOST's LFG channel is joined only when needed and never takes /1" },
        { "Changed", "Officers", "Trial reasons and pug officer notes stay among officers" },
        { "Fixed", "General", "Text appearing in the game font before GHOST's own" },
        { "Fixed", "Teams", "Loot history columns jumping while the list is resized" } },
    { v = "0.15.0",
        { "Added", "Calendar", "Officers mark a member's known absence on a night, excused or not excused" },
        { "Added", "Officers", "Pugs tab: every pug in guild raids with raids, roles filled and an officer note" },
        { "Added", "Calendar", "Nights start by themselves when the raid forms, so attendance is always kept" },
        { "Added", "Calendar", "Record attendance on past nights that never started, from that night's loot" },
        { "Added", "Scratchpad", "Move boss plans to another team, one plan or a whole raid at once" },
        { "Added", "Crafting", "Recipe library: where to get every recipe and who knows it" },
        { "Added", "Settings", "Type and category columns in the changelog, with filters" },
        { "Added", "Raids", "16 more Hyjal Summit and Barrow Deeps drops" },
        { "Changed", "Calendar", "Excuse verdicts read Not excused instead of Declined" },
        { "Changed", "Scratchpad", "Empty boss plans hidden from Team plans" },
        { "Fixed", "General", "Text flickering into a new font the first time the window opens" } },
    { v = "0.14.0",
        { "Added", "Roster", "Set rank in a member's Roster drawer changes their guild rank in one click" },
        { "Added", "Roster", "Change rank in the Roster right-click menu, opening the drawer at the Rank line" },
        { "Changed", "Calendar", "Clearer undo buttons: Remove from bench and Cancel request" },
        { "Fixed", "Roster", "Roster drawer cards running short of the right edge" } },
    { v = "0.13.0",
        { "Added", "Loot", "Loot roll countdown, with the last 5 seconds in raid warning" },
        { "Added", "Loot", "Clear top roll awarded when the countdown ends" },
        { "Added", "Loot", "Minimize button on the roll window" },
        { "Added", "Loot", "Loot roll lines go out as a raid warning when the loot master leads or assists" },
        { "Added", "Calendar", "Invite all on events, skipping members marked Absent or Not going" },
        { "Added", "Calendar", "Start invites everyone going and turns on the combat log" },
        { "Added", "Teams", "Roster tooltip on Teams members" },
        { "Fixed", "Calendar", "Weekly team nights filling weeks from before they were set" },
        { "Fixed", "Loot", "Roll window opening again after an award or a second close" },
        { "Fixed", "Teams", "Offline members on Teams hard to tell apart" } },
    { v = "0.12.0",
        { "Added", "Loot", "Practice loot roll with /ghost roll test, seen by nobody else" },
        { "Added", "Roster", "Zone column on the Roster" },
        { "Added", "Crafting", "Offline crafters' recipes in the craft request list" },
        { "Added", "Crafting", "Crafters hear about requests made while they were away, and can decline one" },
        { "Added", "Raids", "Loot to roll and live rolls on every Raids tab" },
        { "Added", "Loot", "Wishlist stars and a Soft reserves list across raids" },
        { "Added", "Loot", "Roll window folds to its title bar" },
        { "Added", "Calendar", "Answer the next raid from its widget" },
        { "Added", "General", "Sortable tables on Teams, Officers, the Bank and Loot history" },
        { "Added", "Teams", "Pass team lead to any member" },
        { "Added", "Calendar", "Guild time zone on the Calendar, Teams and reminders" },
        { "Added", "Calendar", "Event spots with automatic Standby" },
        { "Added", "Loot", "Soft reserves survive the host's reload and pass to a new leader" },
        { "Added", "Loot", "Backup loot recorder when the loot master has no GHOST" },
        { "Added", "Sync", "/ghost status for sync details" },
        { "Added", "Overview", "Finish setup line on the Overview" },
        { "Added", "Settings", "Main role and layer hosting asked in setup" },
        { "Fixed", "Raids", "Raid buffs: druid auras by role, Forever's paladins and shamans for both factions,"
            .. " Curse of the Elements" },
        { "Fixed", "Sync", "Sync gaps between copies, duplicate entries after a reinstall, and slow login catch-up" },
        { "Fixed", "Bank", "Guild bank tabs wiped when one could not be read" },
        { "Fixed", "Loot", "Two awards of the same item overwriting each other" },
        { "Fixed", "Calendar", "Absences and time off on team nights" },
        { "Fixed", "General", "All 12 tabs fit the window" },
        { "Fixed", "Settings", "Font and colour-blind settings in the roll window, widgets and notes" },
        { "Removed", "Chat", "Update notice in chat (the window footer shows it)" },
        { "Removed", "Settings", "Unreleased Discord and companion rows" },
        { "Removed", "Settings", "Privacy settings (Share location is on Profile)" },
        { "Removed", "Officers", "Free-text raid nights in Recruiting" } },
    { v = "0.11.1",
        { "Added", "Crafting", "Craft requests whisper the chosen crafter, or every online crafter who can make it" },
        { "Added", "Teams", "Member picker sorts by level, name, role or rank" },
        { "Added", "Teams", "Active, Standby and Bench counts on a team's Members bar" } },
    { v = "0.11.0",
        { "Added", "Raids", "Raids page with a loot journal by raid and boss" },
        { "Added", "Scratchpad", "Boss plans per team, with a drawing board in the Scratchpad" },
        { "Added", "Crafting", "Recipe materials, item levels and sorting on the Crafting page" },
        { "Added", "Crafting", "Craft requests filled in from the recipe" },
        { "Added", "Calendar", "Darkmoon Faire and weekly raid reset in the Calendar" },
        { "Added", "Teams", "Member picker that adds several at once" },
        { "Added", "Raids", "Item type in loot searches" },
        { "Added", "Raids", "34 more raid drops" },
        { "Changed", "Overview", "Message of the day and guild information in readable lines, with links to copy" },
        { "Fixed", "Sync", "Calendar and teams missing for members who logged in alone" },
        { "Fixed", "Crafting", "Recipes not read on Forever" },
        { "Fixed", "General", "Tooltip placement" },
        { "Fixed", "General", "Row stripes stopping short of the scroll bar" },
        { "Removed", "Roster", "Off spec on the Roster" },
        { "Removed", "Roster", "Pts on the Roster unless the guild uses DKP" },
        { "Removed", "Settings", "Discord step in first-time setup" } },
    { v = "0.10.1",
        { "Added", "Raids", "Full raid loot tables for Forever's raids" } },
    { v = "0.10.0",
        { "Added", "Teams", "Team officers, loot master and disenchanter per team" },
        { "Added", "Teams", "Team inbox and combined team log" },
        { "Added", "Roster", "Member status and role menus" },
        { "Added", "Roster", "Roster drawer with alts and a Main line" },
        { "Added", "Roster", "Drawer backgrounds" },
        { "Added", "Roster", "Enchant marks on gear" },
        { "Added", "Games", "Deathroll pop-out" },
        { "Added", "General", "Game player menu and GHOST choices on one right-click" },
        { "Added", "Officers", "Logs button (coming soon)" },
        { "Added", "Loot", "Soft reserves tab with a wishlist" },
        { "Added", "Overview", "Guild joins and leaves in Recent activity" },
        { "Added", "Officers", "Full guild log with filters" },
        { "Added", "Overview", "Hide a pinned note's title" },
        { "Fixed", "General", "Menu font error" },
        { "Fixed", "General", "Scroll bars shown with nothing to scroll" },
        { "Fixed", "General", "Folded columns" },
        { "Fixed", "Calendar", "Calendar side panel leftovers" },
        { "Fixed", "General", "Dialog sizes" },
        { "Fixed", "Settings", "Setup shown to members" },
        { "Fixed", "Layers", "Layer reading" },
        { "Fixed", "Sync", "Relayed officer entries judged by the author's rank" },
        { "Fixed", "Chat", "Login summary and raid reminders kept out of chat until turned on" },
        { "Removed", "Roster", "Rank menu on the Roster, which the game blocks" } },
    { v = "0.9.0",
        { "Added", "General", "First release on CurseForge, with updates through the CurseForge app" } },
    { v = "0.1.0-alpha.7",
        { "Added", "Sync", "Companion bridge for Discord" },
        { "Added", "Settings", "Permissions for actions" },
        { "Added", "Loot", "DKP, points and bids" },
        { "Added", "Calendar", "Confirm attendance" },
        { "Added", "Loot", "Soft reserve for nights and pickup runs" },
        { "Added", "Settings", "Discord user id on the Profile" },
        { "Added", "Raids", "Barrow Deeps" },
        { "Added", "Raids", "Hyjal Summit" },
        { "Added", "Raids", "Onyxia's Lair" },
        { "Added", "Overview", "Discord invite on the Overview" },
        { "Fixed", "General", "Window failing to open" },
        { "Fixed", "Bank", "Bank page on Forever" },
        { "Fixed", "Chat", "Chat and invite calls on Forever" } },
    { v = "0.1.0-alpha.6",
        { "Added", "Sync", "Version check with guildmates" },
        { "Added", "Calendar", "Mark away and New event forms" },
        { "Added", "Settings", "Settings categories" },
        { "Added", "Overview", "Overview page" },
        { "Added", "Loot", "Loot history and the Loot page" },
        { "Added", "Loot", "Roll window" },
        { "Added", "Teams", "Team loot, classes and buffs" },
        { "Added", "Crafting", "Crafting page and craft requests" },
        { "Added", "Bank", "Bank page and bank requests" },
        { "Fixed", "General", "Footer sync light" },
        { "Fixed", "General", "Guild badge colours" } },
    { v = "0.1.0-alpha.5",
        { "Added", "Teams", "Roles and night composition" },
        { "Added", "Calendar", "Start event" },
        { "Added", "Calendar", "Invite Going" },

        { "Added", "Calendar", "Attendance" },
        { "Changed", "Teams", "Teams page restyle" },
        { "Fixed", "Roster", "Roster columns" },
        { "Fixed", "General", "Footer alignment" } },
}
local changeFilter = { type = "", area = "" }
local CHANGE_ROW, CHANGE_TAG, CHANGE_AREA = 20, 80, 90

local function typeColour(name)
    for _, t in ipairs(CHANGE_TYPES) do
        if t[1] == name then return UI[t[2]] and UI[t[2]]() or UI.Hex(t[2]) end
    end
    return UI.Hex("body")
end

local function shownChanges(c)
    local out = {}
    for _, line in ipairs(c) do
        if (changeFilter.type == "" or line[1] == changeFilter.type)
            and (changeFilter.area == "" or line[2] == changeFilter.area) then
            out[#out + 1] = line
        end
    end
    return out
end

local function changeCount()
    local n = 0
    for _, c in ipairs(CHANGES) do n = n + #shownChanges(c) end
    return n
end

local function refilter(key, value)
    changeFilter[key] = value
    if built.changelog then
        built.changelog:Hide()
        built.changelog = nil
    end
    UI:ShowSettings("changelog")
end

local function filterChoices(items, all)
    local out = { { "", all } }
    for _, item in ipairs(items) do
        local name = type(item) == "table" and item[1] or item
        out[#out + 1] = { name, name }
    end
    return out
end

UI:AddSetting("changelog", "Filter", { kind = "frame", make = function()
    local f = CreateFrame("Frame")
    f:SetHeight(30)
    local kind = UI:Dropdown(f, CHANGE_TAG + CHANGE_AREA - 4, filterChoices(CHANGE_TYPES, "All types"),
        function(v) refilter("type", v) end)
    kind:SetPoint("LEFT", 6, 0)
    kind:SetValue(changeFilter.type)
    local area = UI:Dropdown(f, 130, filterChoices(CHANGE_AREAS, "All categories"),
        function(v) refilter("area", v) end)
    area:SetPoint("LEFT", kind, "RIGHT", 8, 0)
    area:SetValue(changeFilter.area)
    local n = changeCount()
    local count = UI:Text(f, "GameFontDisable", n == 0 and "No changes match" or (n == 1 and "1 change")
        or (n .. " changes"))
    count:SetPoint("LEFT", area, "RIGHT", 12, 0)
    if changeFilter.type ~= "" or changeFilter.area ~= "" then
        local clear = UI:FlatButton(f, "Clear", 60, function()
            changeFilter.type = ""
            refilter("area", "")
        end)
        clear:SetPoint("RIGHT", -10, 0)
    end
    return f
end })

for _, c in ipairs(CHANGES) do
    UI:AddSetting("changelog", c.v, { kind = "frame", show = function() return #shownChanges(c) > 0 end,
        make = function()
            local lines = shownChanges(c)
            local f = CreateFrame("Frame")
            f:SetHeight(#lines * CHANGE_ROW + 4)
            for i, l in ipairs(lines) do
                local y = -2 - (i - 1) * CHANGE_ROW
                local tag = UI:Text(f, "GameFontHighlight", typeColour(l[1]) .. l[1] .. "|r")
                tag:SetPoint("TOPLEFT", 10, y - 3)
                tag:SetWidth(CHANGE_TAG - 10)
                tag:SetJustifyH("LEFT")
                local area = UI:Text(f, "GameFontHighlight", UI.Hex("dim") .. l[2] .. "|r")
                area:SetPoint("TOPLEFT", CHANGE_TAG, y - 3)
                area:SetWidth(CHANGE_AREA)
                area:SetJustifyH("LEFT")
                local text = UI:Text(f, "GameFontHighlight", l[3])
                text:SetPoint("TOPLEFT", CHANGE_TAG + CHANGE_AREA + 6, y - 3)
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
        local cb = UI.Adopt(CreateFrame("CheckButton", nil, nil, "UICheckButtonTemplate"))
        cb:SetSize(24, 24)
        cb:SetChecked(row.get())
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
            panel.live = {}
            for _, row in ipairs(p.rows) do
                if (row.show and not row.show()) or (keep and not keep[row.label]) then -- luacheck: ignore 542
                elseif row.kind == "frame" then
                    local f = row.make(panel)
                    panel:AddFrame(f, f:GetHeight())
                else
                    local ctrl = control(row, panel)
                    panel.live[#panel.live + 1] = { row, ctrl }
                    panel:AddRow(row.label, ctrl, tipOf(row))
                end
            end
            return panel
        end
    end
    return nil
end

UI.RefreshSettingsPanel = refreshValues

local function layout(holder)
    local width = scroll:GetWidth() or 0
    if width <= 0 then width = 2 * PANEL_WIDTH + GAP end
    local columns = math.max(1, math.floor((width - 4 + GAP) / (PANEL_WIDTH + GAP)))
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
    local fresh = cat.key == "profile" or cat.key == "guild" or cat.key == "bindings" or cat.key == "permissions"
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
    if page.who then
        if WHO_GUILD[selected] then
            page.who:SetText("Guild-wide")
        elseif WHO_NONE[selected] then
            page.who:SetText("")
        else
            page.who:SetText("This character: " .. (ns:PlayerKey() or ""))
        end
    end
end

function UI.BuildSettings(container, toolbar)
    page = container
    if toolbar then
        page.heading = UI:Text(toolbar, "GameFontNormalLarge", "Settings")
        page.heading:SetPoint("LEFT", 10, 0)
        UI.Accent(page.heading)
        page.who = UI:Text(toolbar, "GameFontDisable", "This character: " .. (ns:PlayerKey() or ""))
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
