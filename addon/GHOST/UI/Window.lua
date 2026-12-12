-- The main window is one frame with a row of page tabs hanging under it, built from the game's own templates so
-- that it looks like the character sheet or the guild window. Pages register themselves here and are built the
-- first time they are shown, and the window itself is built the first time it opens.

local ADDON, ns = ...
local SetPortraitToTexture = ns.SetPortraitToTexture

local UI = ns:NewModule("UI")

local ICON = "Interface\\AddOns\\GHOST\\Media\\GHOST"
local MIN_W, MIN_H = 1000, 560
local DEFAULT_W, DEFAULT_H = 1080, 700

local pages, order = {}, {}
local frame, current
local fitTabs
local tabCount = 0

-- C_XMLUtil can say whether a template exists, which lets the window fall back instead of raising when the client
-- lacks one. A client without C_XMLUtil is trusted to have the template.
local function hasTemplate(name)
    if not (C_XMLUtil and C_XMLUtil.GetTemplateInfo) then return true end
    local ok, info = pcall(C_XMLUtil.GetTemplateInfo, name)
    return ok and info ~= nil
end
UI.HasTemplate = hasTemplate

local function playSound(name)
    if SOUNDKIT and SOUNDKIT[name] then PlaySound(SOUNDKIT[name]) end
end

------------------------------------------------------------------------------------------------------------
-- Pages
------------------------------------------------------------------------------------------------------------

-- A page is { key, label, order, build = function(page, toolbar), officer = bool }. Two optional fields go with
-- it: outsideGuild puts the page in the row for a player in no guild, and right moves its tab to the right end.
function UI:RegisterPage(def)
    assert(type(def) == "table" and def.key and not pages[def.key], "page key missing or already taken")
    pages[def.key] = def
    order[#order + 1] = def
    table.sort(order, function(a, b) return (a.order or 0) < (b.order or 0) end)
    if frame then self:LayoutTabs() end
end

-- GetPages lists every registered page in tab order.
function UI:GetPages()
    return order
end

function UI:IsPageVisible(def)
    if not IsInGuild() then return def.outsideGuild and true or false end
    if def.officer then
        -- The same test the actions on the page use: the guild's officer ranks, as the Guild Master set them.
        local L, me = ns.Ledger, ns.PlayerKey and ns:PlayerKey()
        if L and L.IsOfficerKey and me then return L:IsOfficerKey(me) and true or false end
        local roster = ns.Roster
        return roster ~= nil and roster.IsOfficer ~= nil and roster:IsOfficer() and true or false
    end
    -- The Guild Master's Page access table can hide a page from some members.
    if ns.Ledger and ns.Ledger.MaySeePage and not ns.Ledger:MaySeePage(def.key) then return false end
    return true
end

local function firstVisible()
    for _, def in ipairs(order) do
        if UI:IsPageVisible(def) then return def end
    end
end

-- Each page gets an area inside the window's inset and a strip in the toolbar above it. The area clips its
-- children, which is what keeps a sliding drawer inside the window's edges.
-- Pages sit inside the window's inset by the width of its border art (the calm fill starts there too), so a
-- column or drawer at a page's edge meets the frame with no gap.
UI.PAGE_INSET = 2

local function buildPage(def)
    local page = CreateFrame("Frame", nil, frame.body)
    page:SetPoint("TOPLEFT", UI.PAGE_INSET, -UI.PAGE_INSET)
    page:SetPoint("BOTTOMRIGHT", -UI.PAGE_INSET, UI.PAGE_INSET)
    page:SetClipsChildren(true)
    page.key = def.key
    page.toolbar = CreateFrame("Frame", nil, frame.toolbar)
    page.toolbar:SetAllPoints()
    def.page = page
    local ok, err = pcall(def.build, page, page.toolbar)
    if not ok then geterrorhandler()(err) end
end

function UI:ShowPage(key)
    if not frame then self:Build() end
    local def = pages[key]
    if not def or not self:IsPageVisible(def) then def = firstVisible() end
    if not def then return end
    if not def.page then buildPage(def) end
    for _, other in ipairs(order) do
        if other ~= def and other.page then
            other.page:Hide()
            other.page.toolbar:Hide()
        end
    end
    def.page:Show()
    def.page.toolbar:Show()
    current = def.key
    UI:ApplyFonts(def.page)
    UI:ApplyFonts(def.page.toolbar)
    UI:QueueFonts()
    self:LayoutTabs()
    if not frame:IsShown() then frame:Show() end
end

function UI:GetCurrentPage()
    return current
end

-- Without a page name the window opens on the page it last showed, or on the start page the first time after a
-- login or reload, or closes. With one it opens on that page, and naming
-- the page already in front closes the window, so a key binding per page works as a toggle.
function UI:Toggle(key)
    if key and not pages[key] then
        ns:Print("Unknown page", key)
        return
    end
    if frame and frame:IsShown() and (not key or key == current) then
        frame:Hide()
        return
    end
    local last = current and pages[current] and self:IsPageVisible(pages[current]) and current
    self:ShowPage(key or last or (ns.char and ns.char.startPage) or "overview")
end

------------------------------------------------------------------------------------------------------------
-- Tabs
------------------------------------------------------------------------------------------------------------

local function selectTab(tab, selected)
    if selected and PanelTemplates_SelectTab then
        PanelTemplates_SelectTab(tab)
    elseif not selected and PanelTemplates_DeselectTab then
        PanelTemplates_DeselectTab(tab)
    end
    if PanelTemplates_TabResize then PanelTemplates_TabResize(tab, 0) end
end

local function createTab(def)
    tabCount = tabCount + 1
    local tab = CreateFrame("Button", "GHOSTMainFrameTab" .. tabCount, frame, "PanelTabButtonTemplate")
    tab:SetText(def.label)
    tab:SetScript("OnClick", function()
        playSound("IG_CHARACTER_INFO_TAB")
        UI:ShowPage(def.key)
    end)
    def.tab = tab
end

-- The window is never narrower than its row of tabs: the shown tabs, their gaps, the corners and a gap between the
-- pages and Settings. A larger font widens the tabs, and the minimum with them.
fitTabs = function()
    local total = 11 + 11 + 24
    for _, def in ipairs(order) do
        if def.tab and def.tab:IsShown() then total = total + (def.tab:GetWidth() or 0) + 3 end
    end
    local minW = math.max(MIN_W, math.ceil(total))
    if frame.SetResizeBounds then
        frame:SetResizeBounds(minW, MIN_H)
    elseif frame.SetMinResize then
        frame:SetMinResize(minW, MIN_H)
    end
    if (frame:GetWidth() or 0) < minW then frame:SetWidth(minW) end
end

-- Tabs on the left run from the window's bottom-left corner, and a tab marked right runs leftwards from the
-- bottom-right corner, which is how Settings stays apart from the pages.
function UI:LayoutTabs()
    if not frame then return end
    local prevLeft, prevRight
    for _, def in ipairs(order) do
        if not def.tab then
            createTab(def)
            -- A new tab takes the chosen font before it is sized to its label.
            UI:ApplyFonts(def.tab)
        end
        local tab = def.tab
        local shown = self:IsPageVisible(def)
        tab:SetShown(shown)
        tab:ClearAllPoints()
        if shown then
            if def.right then
                if prevRight then
                    tab:SetPoint("TOPRIGHT", prevRight, "TOPLEFT", -3, 0)
                else
                    tab:SetPoint("TOPRIGHT", frame, "BOTTOMRIGHT", -11, 2)
                end
                prevRight = tab
            else
                if prevLeft then
                    tab:SetPoint("TOPLEFT", prevLeft, "TOPRIGHT", 3, 0)
                else
                    tab:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 11, 2)
                end
                prevLeft = tab
            end
            selectTab(tab, def.key == current)
        end
    end
    fitTabs()
end

------------------------------------------------------------------------------------------------------------
-- The frame
------------------------------------------------------------------------------------------------------------

local function updateTitle()
    local guild = IsInGuild() and GetGuildInfo("player")
    -- The window's title reads "Guild Hub: <guild name>". Parker, 2026-12-10.
    local title = guild and ("Guild Hub: " .. guild) or "Guild Hub"
    if frame.SetTitle then
        frame:SetTitle(title)
    elseif frame.TitleText then
        frame.TitleText:SetText(title)
    end
end

local function saveGeometry()
    local point, _, relPoint, x, y = frame:GetPoint(1)
    ns.char.window = {
        point = point, relPoint = relPoint, x = x, y = y,
        w = math.floor(frame:GetWidth() + 0.5), h = math.floor(frame:GetHeight() + 0.5),
    }
end

-- A saved size never exceeds the screen and never goes under the minimum, and the clamp keeps the frame and its
-- tabs on screen wherever it was left.
local function restoreGeometry()
    local saved = ns.char.window or {}
    local w = math.max(MIN_W, math.min(saved.w or DEFAULT_W, UIParent:GetWidth()))
    local h = math.max(MIN_H, math.min(saved.h or DEFAULT_H, UIParent:GetHeight() - 40))
    frame:SetSize(w, h)
    frame:ClearAllPoints()
    if saved.point then
        frame:SetPoint(saved.point, UIParent, saved.relPoint or saved.point, saved.x or 0, saved.y or 0)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    end
end

local function createResizeGrip()
    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -3, 3)
    grip:SetFrameLevel(frame:GetFrameLevel() + 10)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
        frame:StopMovingOrSizing()
        saveGeometry()
    end)
end

-- The title bar is the only handle for moving the window, as on the game's own frames. It stops short of the
-- portrait on the left and the close button on the right.
local function createTitleDrag()
    local drag = CreateFrame("Frame", nil, frame)
    drag:SetPoint("TOPLEFT", 58, 0)
    drag:SetPoint("TOPRIGHT", -28, 0)
    drag:SetHeight(22)
    drag:EnableMouse(true)
    drag:RegisterForDrag("LeftButton")
    drag:SetScript("OnDragStart", function() frame:StartMoving() end)
    drag:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        saveGeometry()
    end)
end

-- The Appearance choices, as the design lists them. Each list maps a saved value to what it draws, the first entry
-- of each being the default. Themes are palettes: the window fill, the page, section bars, table headers, cards and
-- headed boxes, each a pair of colours for its gradient, and the metal of bevels.
local function hex(s)
    return { tonumber(s:sub(1, 2), 16) / 255, tonumber(s:sub(3, 4), 16) / 255, tonumber(s:sub(5, 6), 16) / 255 }
end
local function palette(t)
    local p = {}
    for k, v in pairs(t) do p[k] = type(v) == "string" and hex(v) or v end
    return p
end
UI.PALETTES = {
    classic = palette({ frame = "1a1814", bg = "0f0e0c", bar1 = "34302a", bar2 = "1f1c18", th1 = "3b362d",
        th2 = "211e19", card1 = "24211c", card2 = "161411", hd1 = "2c2822", hd2 = "151310", gold = "ecc440" }),
    slate = palette({ frame = "1b1f26", bg = "11141a", bar1 = "2c333f", bar2 = "1a1f27", th1 = "323a47",
        th2 = "1d232c", card1 = "212833", card2 = "151a22", hd1 = "262d38", hd2 = "141820", gold = "ecc440" }),
    midnight = palette({ frame = "12121c", bg = "0b0b12", bar1 = "25233a", bar2 = "16152a", th1 = "2a2840",
        th2 = "18172a", card1 = "1c1b2e", card2 = "12111f", hd1 = "1f1d33", hd2 = "0f0e1c", gold = "ecc440" }),
    contrast = palette({ frame = "000000", bg = "000000", bar1 = "2a2a2a", bar2 = "161616", th1 = "2e2e2e",
        th2 = "1a1a1a", card1 = "1c1c1c", card2 = "101010", hd1 = "222222", hd2 = "0a0a0a", gold = "ffd100" }),
    ellesmere = palette({ frame = "121212", bg = "0e0e0e", bar1 = "1d1d1d", bar2 = "171717", th1 = "1f1f1f",
        th2 = "191919", card1 = "181818", card2 = "151515", hd1 = "181818", hd2 = "141414", gold = "0cd29d" }),
}
UI.THEMES = { { "classic", "Classic" }, { "slate", "Slate" }, { "midnight", "Midnight" },
    { "contrast", "High contrast" } }
UI.BORDERS = { { "default", "Default" }, { "thin", "Thin" }, { "gold", "Gold" }, { "none", "None" },
    { "custom", "Custom" } }
UI.BORDER_COLOURS = { "6b6659", "8a6a22", "3d8bff", "b3261a", "2a2a2a" }
UI.TEXTURES = {
    { "parchment", "Parchment", "Interface\\AddOns\\GHOST\\Media\\Parchment" },
    { "marble", "Marble", "Interface\\AddOns\\GHOST\\Media\\Marble" },
    { "rock", "Rock", "Interface\\AddOns\\GHOST\\Media\\Rock" },
    { "linen", "Linen", "Interface\\AddOns\\GHOST\\Media\\Linen" },
    { "slate", "Slate", "Interface\\AddOns\\GHOST\\Media\\Slate" },
    { "none", "None" },
}
-- Expressway is the design's font: a narrow, plain face. GHOST cannot ship it, so it is the one SharedMedia has,
-- which ElvUI, EllesmereUI and other packs register. When nothing installed brings it, GHOST's own copy of EUI
-- Highway, a free face that matches it, stands in.
local NARROW = "Fonts\\ARIALN.TTF"
local HIGHWAY = "Interface\\AddOns\\GHOST\\Media\\Fonts\\Highway.ttf"
local function expressway()
    local lsm = LibStub and LibStub("LibSharedMedia-3.0", true)
    return lsm and lsm:Fetch("font", "Expressway", true) or HIGHWAY
end
UI.FONTS = {
    { "expressway", "Expressway" },
    { "friz", "Friz Quadrata", "Fonts\\FRIZQT__.TTF" },
    { "arialn", "Arial Narrow", "Fonts\\ARIALN.TTF" },
    { "morpheus", "Morpheus", "Fonts\\MORPHEUS.TTF" },
    { "skurri", "Skurri", "Fonts\\SKURRI.TTF" },
}
UI.EFFECTS = { { "shadow", "Shadow" }, { "none", "None" }, { "outline", "Outline", "OUTLINE" },
    { "thick", "Thick outline", "THICKOUTLINE" }, { "both", "Shadow and outline", "OUTLINE" } }
UI.SPEEDS = { { "normal", "Normal", 0.15 }, { "fast", "Fast", 0.08 }, { "slow", "Slow", 0.3 } }

-- SharedMedia, when another addon brought it, adds its fonts and backgrounds to the lists.
local function sharedMedia(kind, list)
    local lsm = LibStub and LibStub("LibSharedMedia-3.0", true)
    if not lsm then return list end
    local out = {}
    for i, v in ipairs(list) do out[i] = v end
    for _, name in ipairs(lsm:List(kind) or {}) do
        local path = lsm:Fetch(kind, name, true)
        if path and name ~= "Expressway" then out[#out + 1] = { "lsm:" .. name, name .. ", SharedMedia", path } end
    end
    return out
end
function UI.FontChoices()
    local list = sharedMedia("font", UI.FONTS)
    if UI.Synced() then
        list = { { "eui", "From EllesmereUI" } }
    end
    return list
end
function UI.TextureChoices() return sharedMedia("background", UI.TEXTURES) end

local function pick(list, value)
    for _, v in ipairs(list) do
        if v[1] == value then return v end
    end
    return list[1]
end

------------------------------------------------------------------------------------------------------------
-- EllesmereUI
------------------------------------------------------------------------------------------------------------

-- EUI gives EllesmereUI's public table when it is loaded with the functions GHOST reads. GHOST only reads its
-- settings and never writes them.
function UI.EUI()
    local eui = rawget(_G, "EllesmereUI")
    if type(eui) == "table" and type(eui.GetFontPath) == "function" then return eui end
    return nil
end

-- With EllesmereUI installed, one switch hands GHOST's look to it: its colours, accent, font and text effect, a thin
-- dark edge and no texture. The player's own choices stay saved underneath and come back when it is turned off.
function UI.Synced()
    local saved = ns.char and ns.char.look
    return saved ~= nil and saved.euiSync == true and UI.EUI() ~= nil
end

local function euiLook(saved)
    local eui = UI.EUI()
    local look = {}
    for k, v in pairs(saved) do look[k] = v end
    look.theme, look.font, look.fontHead, look.fontBody = "ellesmere", "eui", nil, nil
    look.border, look.tex, look.bg = "thin", "none", 85
    local ok, flags = pcall(eui.GetFontOutlineFlag)
    flags = ok and type(flags) == "string" and flags or ""
    local shadowOk, shadow = pcall(eui.GetFontUseShadow)
    if flags:find("THICK") then look.fx = "thick"
    elseif flags:find("OUTLINE") then look.fx = (shadowOk and shadow) and "both" or "outline"
    else look.fx = (shadowOk and shadow == false) and "none" or "shadow" end
    return look
end

-- SavedLook is what the player picked; Look is what is drawn, which EllesmereUI's style replaces while synced.
function UI.SavedLook()
    ns.char = ns.char or {}
    ns.char.look = ns.char.look or {}
    return ns.char.look
end

function UI.Look()
    local saved = ns.char and ns.char.look or {}
    if UI.Synced() then return euiLook(saved) end
    return saved
end

function UI.Palette()
    local p = UI.PALETTES[UI.Look().theme or "classic"] or UI.PALETTES.classic
    if UI.Synced() then
        local eui = UI.EUI()
        local get = eui.GetAccentColor or eui.ResolveActiveAccent
        local ok, r, g, b = pcall(get)
        if ok and r then
            local q = {}
            for k, v in pairs(p) do q[k] = v end
            q.gold = { r, g, b }
            p = q
        end
    end
    return p
end

function UI.ThemeColor() return UI.Palette().bg end

-- Paint colours a texture from the palette and keeps it, so a theme change repaints it. bar, th, card and hd are
-- the darker-below gradients of the design; frame and bg are flat.
local painted = setmetatable({}, { __mode = "k" })
local function paint(tex, key, alpha)
    local p = UI.Palette()
    local a = alpha or 1
    if key == "frame" or key == "bg" then
        local c = p[key]
        tex:SetColorTexture(c[1], c[2], c[3], a)
    else
        local top, bottom = p[key .. "1"], p[key .. "2"]
        UI.Gradient(tex, "VERTICAL", bottom[1], bottom[2], bottom[3], a, top[1], top[2], top[3], a)
    end
end
function UI.Paint(tex, key, alpha)
    painted[tex] = { key, alpha }
    paint(tex, key, alpha)
end

-- Accent colours a gold heading with the theme's accent, which EllesmereUI's style replaces with its own.
local accented = setmetatable({}, { __mode = "k" })
function UI.Accent(fs)
    accented[fs] = true
    local c = UI.Palette().gold
    fs:SetTextColor(c[1], c[2], c[3])
end

------------------------------------------------------------------------------------------------------------
-- Colours for yes and no
------------------------------------------------------------------------------------------------------------

-- Good and Bad are the colour words for yes and no. Colour-blind safe swaps green and red for blue and orange.
function UI.Good() return UI.Look().cb and "|cff56b4e9" or "|cff5ccf5c" end
function UI.Bad() return UI.Look().cb and "|cffe69f00" or "|cffe5584d" end
function UI.Mid() return UI.Look().cb and "|cfff0e442" or "|cffe8c33a" end
local function answerColours()
    local c = UI.ANSWER_COLOR
    if not c then return end
    local cb = UI.Look().cb
    c.going = cb and { 0.34, 0.71, 0.91 } or { 0.36, 0.81, 0.36 }
    c.late = cb and { 0.94, 0.89, 0.26 } or { 0.91, 0.76, 0.23 }
    c.absent = cb and { 0.9, 0.62, 0 } or { 0.9, 0.35, 0.3 }
    c.notgoing = c.absent
end

------------------------------------------------------------------------------------------------------------
-- Fonts
------------------------------------------------------------------------------------------------------------

local function fontPath(key)
    if key == "eui" then
        local eui = UI.EUI()
        local ok, path = pcall(eui and eui.GetFontPath)
        return ok and path or nil
    end
    if key == "expressway" or key == nil then return expressway() end
    return pick(UI.FontChoices(), key)[3]
end

-- The fonts are set on every piece of text under a frame, remembering each one's own font first so the game's
-- font comes back when a choice is undone. Headings, in the game's gold templates, can have a font of their own.
local function fontPlan()
    local look = UI.Look()
    local global = fontPath(look.font)
    local head = look.fontHead and fontPath(look.fontHead) or global
    local body = look.fontBody and fontPath(look.fontBody) or global
    local fx = pick(UI.EFFECTS, look.fx or "shadow")
    -- Sizes are the pixel size of plain text, 12 by default, and every text keeps its place above or below it.
    -- An older percentage reads as the pixels it gave.
    local old = look.size and math.floor(12 * look.size / 100 + 0.5) or nil
    local plan = { head = head, body = body, headSize = (look.headPx or old or 12) / 12,
        bodySize = (look.bodyPx or old or 12) / 12, headTint = look.headCol and hex(look.headCol),
        bodyTint = look.bodyCol and hex(look.bodyCol), flags = fx[3] or "",
        shadow = fx[1] == "shadow" or fx[1] == "both" }
    plan.key = table.concat({ tostring(head), tostring(body), plan.headSize, plan.bodySize, look.headCol or "",
        look.bodyCol or "", plan.flags, tostring(plan.shadow) }, "|")
    return plan
end

-- Font colours tint only text still in its template's own colour (gold headings, white text), so names in class
-- colour, statuses and greyed text keep theirs. A tint is undone by putting the template's colour back.
local TEMPLATE_COLOUR = { head = { 1, 0.82, 0 }, body = { 1, 1, 1 } }
local function near(r, g, b, c)
    return r and math.abs(r - c[1]) < 0.02 and math.abs(g - c[2]) < 0.02 and math.abs(b - c[3]) < 0.02
end
local function tint(region, heading, plan)
    if not region.GetTextColor or not region.SetTextColor then return end
    local want = heading and plan.headTint or (not heading and plan.bodyTint) or nil
    local own = TEMPLATE_COLOUR[heading and "head" or "body"]
    local r, g, b = region:GetTextColor()
    if not r then return end
    local prev = region.ghostTint
    if prev and not near(r, g, b, prev) then
        region.ghostTint = nil
        prev = nil
    end
    if not prev and not near(r, g, b, own) then return end
    local c = want or own
    region:SetTextColor(c[1], c[2], c[3])
    region.ghostTint = want
end

local function isHeading(region)
    local obj = region.GetFontObject and region:GetFontObject()
    local name = obj and obj.GetName and obj:GetName() or ""
    return name:find("Normal") ~= nil
end

local function setFont(region, plan)
    if not region.GetFont or not region.SetFont then return end
    if not region.ghostFont then
        local path, size, flags = region:GetFont()
        if not path then return end
        region.ghostFont = { path, size, flags, isHeading(region) }
    end
    if region.ghostPlan == plan.key then return end
    region.ghostPlan = plan.key
    local base = region.ghostFont
    local path = (base[4] and plan.head or plan.body) or base[1]
    -- Text is never drawn under 12, as the design asks, and a narrow face reads a size larger than the game's.
    local size = math.max(12, base[2] + (path == NARROW and 1 or 0))
    local scale = base[4] and plan.headSize or plan.bodySize
    region:SetFont(path, math.floor(size * scale + 0.5), plan.flags ~= "" and plan.flags or base[3])
    tint(region, base[4], plan)
    if region.SetShadowOffset then
        if plan.shadow then region:SetShadowOffset(1, -1) else region:SetShadowOffset(0, 0) end
    end
end

function UI:ApplyFonts(root)
    local plan = fontPlan()
    local function walk(f)
        if not f or type(f) ~= "table" then return end
        if f.GetObjectType and f:GetObjectType() == "EditBox" then setFont(f, plan) end
        if f.GetRegions then
            for _, r in ipairs({ f:GetRegions() }) do
                if r.GetObjectType and r:GetObjectType() == "FontString" then setFont(r, plan) end
            end
        end
        if f.GetChildren then
            for _, child in ipairs({ f:GetChildren() }) do walk(child) end
        end
        -- A button sized to its label, and a strip of them, take the new font's width.
        if f.ghostFit then f:ghostFit() end
        if f.ghostPlace then f:ghostPlace() end
    end
    walk(root)
end

------------------------------------------------------------------------------------------------------------
-- The window
------------------------------------------------------------------------------------------------------------

-- The border is the game's frame, or the game's is hidden and GHOST draws a thin grey, gold or custom edge, or none.
local function applyBorder(look)
    local kind = look.border or "default"
    local nine = type(frame.NineSlice) == "table" and frame.NineSlice or nil
    if nine and nine.SetShown then nine:SetShown(kind == "default") end
    if not frame.edges then
        frame.edges = {}
        for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
            { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }) do
            local t = frame:CreateTexture(nil, "OVERLAY")
            t:SetPoint(side[1])
            t:SetPoint(side[2])
            t.horizontal = side[3]
            frame.edges[#frame.edges + 1] = t
        end
    end
    local c = kind == "gold" and { 0.84, 0.71, 0.38 } or (kind == "custom" and hex(look.bcol or UI.BORDER_COLOURS[1]))
        or (UI.Synced() and { 0, 0, 0 } or { 0.34, 0.32, 0.29 })
    for _, t in ipairs(frame.edges) do
        local width = (kind == "gold" or kind == "custom") and 2 or 1
        if t.horizontal then t:SetHeight(width) else t:SetWidth(width) end
        t:SetColorTexture(c[1], c[2], c[3], 1)
        t:SetShown(kind ~= "default" and kind ~= "none")
    end
end

-- Background opacity makes the window's own fills see-through and leaves text and icons solid; dialogs keep theirs.
local function applyFill(look)
    local a = (look.bg or 100) / 100
    if frame.calm then
        local c = UI.Palette().bg
        frame.calm:SetColorTexture(c[1], c[2], c[3], a)
    end
    local inset = type(frame.Inset) == "table" and frame.Inset or nil
    for _, region in ipairs({ frame.Bg, frame.TitleBg, inset and inset.Bg, frame.TopTileStreaks }) do
        if type(region) == "table" and type(region.SetAlpha) == "function" then region:SetAlpha(a) end
    end
    if frame.calm and not frame.grain then
        frame.grain = frame.body:CreateTexture(nil, "BACKGROUND", nil, 7)
        frame.grain:SetAllPoints(frame.calm)
    end
    -- The texture runs across the whole window under the title, toolbar strip included, as the design has it.
    local tex = pick(UI.TextureChoices(), look.tex or "parchment")[3]
    for _, grain in ipairs({ frame.grain, frame.grainAll }) do
        if tex then
            grain:SetTexture(tex, "REPEAT", "REPEAT")
            if grain.SetHorizTile then
                grain:SetHorizTile(true)
                grain:SetVertTile(true)
            end
            grain:SetAlpha(a)
        end
        grain:SetShown(tex ~= nil)
    end
    if frame.header then frame.header:SetAlpha(a) end
end

-- Every drawer made, so a change of drawer background reaches them all.
local drawers = {}

-- ApplyLook puts the Appearance choices on the window: the theme's colours on every painted surface, the fill's
-- opacity and texture, the border, the scale, the colours for yes and no, the accent and the fonts.
function UI:ApplyLook()
    if UI.Synced() then UI:WatchEllesmere() end
    answerColours()
    for tex, how in pairs(painted) do paint(tex, how[1], how[2]) end
    local gold = UI.Palette().gold
    for fs in pairs(accented) do fs:SetTextColor(gold[1], gold[2], gold[3]) end
    if not frame then return end
    local look = UI.Look()
    applyFill(look)
    applyBorder(look)
    frame:SetScale((look.scale or 100) / 100)
    if UI.ApplyDialogLook then UI:ApplyDialogLook() end
    for drawer in pairs(drawers) do UI.ApplyDrawerLook(drawer) end
    UI:ApplyFonts(frame)
end

-- Pages make rows as data arrives and as lists scroll, after the page had its fonts. So the open page is walked
-- again a moment after anything changes, and once a second while the window shows; text already in the chosen
-- font is passed over, so a walk with nothing new costs little.
function UI:QueueFonts()
    if UI.fontsQueued then return end
    UI.fontsQueued = true
    C_Timer.After(0.1, function()
        UI.fontsQueued = false
        local def = current and pages[current]
        if frame and frame:IsShown() and def and def.page then
            UI:ApplyFonts(def.page)
            UI:ApplyFonts(def.page.toolbar)
        end
    end)
end
hooksecurefunc(ns, "Fire", function() if frame and frame:IsShown() then UI:QueueFonts() end end)
C_Timer.NewTicker(1, function() if frame and frame:IsShown() then UI:QueueFonts() end end)

-- Drawers slide at the chosen speed unless Animations is off.
function UI.Animate() return UI.Look().anim ~= false end
function UI.SlideTime() return pick(UI.SPEEDS, UI.Look().speed or "normal")[3] end

-- EllesmereUI tells its plugins when the accent changes, and GHOST repaints then.
function UI:WatchEllesmere()
    local eui = UI.EUI()
    if not eui or UI.euiWatched or type(eui.RegAccent) ~= "function" then return end
    UI.euiWatched = true
    pcall(eui.RegAccent, { type = "callback", fn = function() if UI.Synced() then UI:ApplyLook() end end })
end

-- When the guild has an emblem set at a tabard vendor, the portrait shows it over the GHOST icon, drawn with the
-- game's own tabard textures and cut round like the portrait. A guild without one keeps the icon.
-- GuildColour reads one colour from GetGuildLogoInfo's results, which may come as a colour object, a table of
-- r, g and b, or three numbers on a 0 to 255 or a 0 to 1 scale. It returns the colour and the next unread result.
local function guildColour(results, i)
    local v = results[i]
    if type(v) == "table" then
        if v.GetRGB then return { v:GetRGB() }, i + 1 end
        return { v.r or v[1] or 0, v.g or v[2] or 0, v.b or v[3] or 0 }, i + 1
    end
    if type(v) ~= "number" then return nil, i end
    local c = { results[i], results[i + 1] or 0, results[i + 2] or 0 }
    if c[1] > 1 or c[2] > 1 or c[3] > 1 then c = { c[1] / 255, c[2] / 255, c[3] / 255 } end
    return c, i + 3
end

-- The portrait shows the guild's badge: a disc in the guild's border colour, the background colour inside it, and
-- the emblem on top. Forever's tabard function draws only the emblem, leaving its background and border without a
-- texture, so GHOST paints those two itself from the guild's logo colours.
-- How much of the emblem's tile the badge shows, and where the art's middle sits down the tile.
local EMBLEM_CROP, EMBLEM_MIDDLE = 0.66, 0.56

local function showEmblem()
    local container = type(frame.PortraitContainer) == "table" and frame.PortraitContainer or nil
    local portrait = container and container.portrait or frame.portrait
    if type(portrait) ~= "table" or not portrait.GetObjectType then return end
    local setTabard = SetLargeGuildTabardTextures or SetSmallGuildTabardTextures
    if not setTabard then return end
    if not frame.emblem then
        local holder = CreateFrame("Frame", nil, portrait:GetParent())
        holder:SetAllPoints(portrait)
        holder:SetFrameLevel((portrait:GetParent():GetFrameLevel() or 0) + 1)
        local function disc(inset, sublevel)
            local mask = holder:CreateMaskTexture()
            mask:SetPoint("TOPLEFT", inset, -inset)
            mask:SetPoint("BOTTOMRIGHT", -inset, inset)
            mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE",
                "CLAMPTOBLACKADDITIVE")
            local tex = holder:CreateTexture(nil, "ARTWORK", nil, sublevel)
            tex:SetAllPoints(mask)
            tex:AddMaskTexture(mask)
            return tex
        end
        local size = math.min(portrait:GetWidth(), portrait:GetHeight())
        local emblem = holder:CreateTexture(nil, "ARTWORK", nil, 3)
        emblem:SetPoint("CENTER")
        emblem:SetSize(size * 0.8, size * 0.8)
        frame.emblem = {
            holder = holder, border = disc(0, 1), bg = disc(3, 2), emblem = emblem,
            -- The tabard function also writes a background and a border, which GHOST draws itself instead.
            spareBg = holder:CreateTexture(nil, "BACKGROUND"), spareBorder = holder:CreateTexture(nil, "BACKGROUND"),
        }
        frame.emblem.spareBg:Hide()
        frame.emblem.spareBorder:Hide()
    end
    local e = frame.emblem
    local designed = IsInGuild() and GetGuildTabardFiles and select(3, GetGuildTabardFiles())
    if designed and designed ~= 0 then
        setTabard("player", e.emblem, e.spareBg, e.spareBorder)
        -- The emblem's tile is cut for a tabard, with a wide margin and the art below the middle, so the badge
        -- shows the centre of the tile, moved down to the art.
        local l, t, _, b, r = e.emblem:GetTexCoord()
        if type(l) == "number" and type(r) == "number" and type(t) == "number" and type(b) == "number" then
            local w, h = (r - l) * EMBLEM_CROP, (b - t) * EMBLEM_CROP
            local cx, cy = (l + r) / 2, t + (b - t) * EMBLEM_MIDDLE
            e.emblem:SetTexCoord(cx - w / 2, cx + w / 2, cy - h / 2, cy + h / 2)
        end
        local bg, border = { 0.14, 0.14, 0.14 }, { 0.06, 0.08, 0.08 }
        if GetGuildLogoInfo then
            local results = { GetGuildLogoInfo() }
            local i = 1
            while i <= #results and type(results[i]) ~= "table" and type(results[i]) ~= "number" do i = i + 1 end
            local c1, c2
            c1, i = guildColour(results, i)
            c2 = guildColour(results, i)
            bg, border = c1 or bg, c2 or border
        end
        e.bg:SetColorTexture(bg[1], bg[2], bg[3], 1)
        e.border:SetColorTexture(border[1], border[2], border[3], 1)
        e.holder:Show()
        portrait:SetAlpha(0)
    else
        e.holder:Hide()
        portrait:SetAlpha(1)
    end
end

local function createFooter()
    -- The footer is the strip between the inset and the frame's bottom border, and both its items sit on its middle.
    local footer = CreateFrame("Frame", nil, frame)
    footer:SetPoint("TOPLEFT", frame.body, "BOTTOMLEFT")
    footer:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 4)
    frame.footer = footer
    -- The footer reads the sync status beside a bauble, green while nothing waits to go out and amber while
    -- messages are held or queued, then the clock guild times are on, then the version.
    local bauble = footer:CreateTexture(nil, "ARTWORK")
    bauble:SetSize(14, 14)
    bauble:SetPoint("LEFT", 10, 0)
    local version = footer:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    version:SetPoint("LEFT", bauble, "RIGHT", 4, 0)
    frame.version = version
    local function showStatus()
        local comm = ns.Comm
        local held = comm and comm.IsHeld and comm:IsHeld()
        local waiting = comm and comm.QueueSize and comm:QueueSize() or 0
        local newer = comm and comm.newestVersion
        local L, last = ns.Ledger, comm and comm.lastSync
        local guild = IsInGuild and IsInGuild()
        local light, status
        if newer then
            light, status = "Red", UI.Bad() .. "Update to " .. newer .. "|r"
        elseif not guild then
            light = nil
        elseif held or waiting > 0 then
            light, status = "Yellow", held and "Sync paused" or ("Sending " .. waiting)
        elseif not last then
            -- Nothing has come in from the guild yet, so it is not called synced.
            light, status = "Yellow", UI.Mid() .. "Not synced yet|r"
        else
            light, status = "Green", UI.Good() .. "Synced|r"
        end
        bauble:SetShown(light ~= nil)
        if light then bauble:SetTexture("Interface\\COMMON\\Indicator-" .. light) end
        footer.tip = newer and ("A guildmate runs " .. newer .. ", this copy " .. tostring(ns.version))
            or (held and "Held during boss fights and chat lockdown, sent after")
            or (waiting > 0 and "Messages waiting to go out")
            or nil
        -- After the status: when GHOST last synced with the guild, in the guild's time, then whether this copy is
        -- current. Outside a guild only the version's state shows. The footer is the one place short labels are
        -- joined with a dot.
        local when
        if L and last and guild then
            local at = L:GuildTime(last + (L:Now() - GetServerTime()))
            when = "Last sync " .. UI.Clock((at % L.DAY) / 60)
        end
        local upToDate = (newer or (comm and comm.updateNeeded)) and UI.Bad() .. "Outdated version|r" or "Up-to-date"
        local parts = {}
        for _, part in ipairs({ status or false, when or false, upToDate }) do
            if part then parts[#parts + 1] = part end
        end
        version:ClearAllPoints()
        if light then version:SetPoint("LEFT", bauble, "RIGHT", 4, 0) else version:SetPoint("LEFT", 10, 0) end
        version:SetText(table.concat(parts, " · ")) -- guardrails-allow: spacer-dot by Parker: footer
        footer.when = when
        footer.outdated = (newer or (comm and comm.updateNeeded)) and true or false
    end
    local since = 0
    footer:EnableMouse(true)
    footer:SetScript("OnEnter", function(self)
        ns.TipOwner(self)
        -- Parker's layout: the heading, when sync last ran, then the version and whether it is current.
        GameTooltip:AddLine("Sync status")
        -- Each value sits right after its gold label, so the tooltip is only as wide as its longest line.
        local gold = UI.Hex("gold")
        local when = self.when and self.when:gsub("^Last sync ", "") or "Not yet"
        GameTooltip:AddLine(gold .. "Last sync:|r " .. when, 1, 1, 1)
        if self.tip then GameTooltip:AddLine(self.tip, 0.7, 0.7, 0.7, true) end
        GameTooltip:AddLine(gold .. "Addon version:|r " .. tostring(ns.version), 1, 1, 1)
        GameTooltip:AddLine(gold .. "Addon status:|r " .. (self.outdated and (UI.Bad() .. "Outdated|r")
            or (UI.Good() .. "Up-to-date|r")), 1, 1, 1)
        GameTooltip:Show()
    end)
    footer:SetScript("OnLeave", GameTooltip_Hide)
    footer:SetScript("OnUpdate", function(_, elapsed)
        since = since + elapsed
        if since < 1 then return end
        since = 0
        showStatus()
    end)
    showStatus()
    -- No Close button in the footer: Escape and the title bar's X close the window.
end

-- The guild key opens GHOST, so a button beside the close button opens the game's own guild window for anything
-- GHOST does not cover. It is the only way back to that window for a player without the micro menu.
local function openGameGuildWindow()
    if ToggleGuildFrame then
        ToggleGuildFrame()
    elseif ToggleCommunitiesFrame then
        ToggleCommunitiesFrame()
    end
end
UI.OpenGameGuildWindow = openGameGuildWindow

local function createGuildButton()
    -- A quiet button: the design keeps red for actions, and this one only opens the game's own window.
    local button = UI:FlatButton(frame, "Guild", 50)
    button:SetHeight(18)
    if frame.CloseButton then
        button:SetPoint("RIGHT", frame.CloseButton, "LEFT", -2, 0)
    else
        button:SetPoint("TOPRIGHT", -30, -2)
    end
    -- The retail frame draws its border on a NineSlice child several hundred levels above the frame, so a button
    -- placed only a little above the frame sits underneath that border and never shows.
    local level = frame:GetFrameLevel()
    for _, child in ipairs({ frame.NineSlice, frame.CloseButton, frame.TitleContainer }) do
        if type(child) == "table" and child.GetFrameLevel then level = math.max(level, child:GetFrameLevel()) end
    end
    button:SetFrameLevel(level + 1)
    button:SetScript("OnClick", openGameGuildWindow)
    button:SetScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:SetText("Game guild window")
        GameTooltip:AddLine("Shift and the guild key open it too", 1, 1, 1)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
end

-- ButtonFrameTemplate is the retail frame with the round portrait, the gold title and an inset for content, the
-- same one the game's collections and guild windows use. BasicFrameTemplateWithInset is a plainer stand-in in
-- case Forever lacks it.
function UI:Build()
    if frame then return frame end
    local template = hasTemplate("ButtonFrameTemplate") and "ButtonFrameTemplate" or "BasicFrameTemplateWithInset"
    frame = CreateFrame("Frame", "GHOSTMainFrame", UIParent, template)
    frame:Hide()
    frame:SetToplevel(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:SetResizable(true)
    if frame.SetResizeBounds then
        frame:SetResizeBounds(MIN_W, MIN_H)
    elseif frame.SetMinResize then
        frame:SetMinResize(MIN_W, MIN_H)
    end
    frame:SetClampedToScreen(true)
    frame:SetClampRectInsets(0, 0, 0, -32)
    if frame.SetDontSavePosition then frame:SetDontSavePosition(true) end

    if frame.SetPortraitToAsset then
        frame:SetPortraitToAsset(ICON)
    elseif frame.portrait and SetPortraitToTexture then
        SetPortraitToTexture(frame.portrait, ICON)
    elseif frame.portrait then
        frame.portrait:SetTexture(ICON)
    end

    showEmblem()

    frame.body = frame.Inset or frame
    -- The inset's rock texture fights small text, so a near-solid dark fill calms it and leaves the frame itself
    -- as the game draws it.
    if type(frame.body) == "table" and frame.body.CreateTexture then
        frame.calm = frame.body:CreateTexture(nil, "BACKGROUND", nil, 6)
        frame.calm:SetPoint("TOPLEFT", 2, -2)
        frame.calm:SetPoint("BOTTOMRIGHT", -2, 2)
    end
    frame.grainAll = frame:CreateTexture(nil, "BACKGROUND", nil, 6)
    frame.grainAll:SetPoint("TOPLEFT", 2, -22)
    frame.grainAll:SetPoint("BOTTOMRIGHT", -2, 2)
    -- The title bar is the design's raised strip: the theme's header shade over the game's title art, with a light
    -- line along its top and a black one under it.
    frame.header = frame:CreateTexture(nil, "BORDER", nil, 1)
    frame.header:SetPoint("TOPLEFT", 2, -2)
    frame.header:SetPoint("TOPRIGHT", -2, -2)
    frame.header:SetHeight(20)
    UI.Paint(frame.header, "hd")
    local lip = frame:CreateTexture(nil, "BORDER", nil, 2)
    lip:SetPoint("TOPLEFT", frame.header)
    lip:SetPoint("TOPRIGHT", frame.header)
    lip:SetHeight(1)
    lip:SetColorTexture(1, 1, 1, 0.1)
    local rule = frame:CreateTexture(nil, "BORDER", nil, 2)
    rule:SetPoint("TOPLEFT", frame.header, "BOTTOMLEFT")
    rule:SetPoint("TOPRIGHT", frame.header, "BOTTOMRIGHT")
    rule:SetHeight(1)
    rule:SetColorTexture(0, 0, 0, 1)
    UI:ApplyLook()
    frame.toolbar = CreateFrame("Frame", nil, frame)
    frame.toolbar:SetPoint("TOPLEFT", 62, -28)
    frame.toolbar:SetPoint("TOPRIGHT", -10, -28)
    frame.toolbar:SetHeight(28)

    createTitleDrag()
    createGuildButton()
    createResizeGrip()
    createFooter()
    restoreGeometry()
    -- The look went on before the title bar's button and the footer were made, so they take the fonts now.
    UI:ApplyFonts(frame)

    frame:SetScript("OnShow", function()
        playSound("IG_CHARACTER_INFO_OPEN")
        updateTitle()
        UI:LayoutTabs()
    end)
    frame:SetScript("OnHide", function() playSound("IG_CHARACTER_INFO_CLOSE") end)

    -- The game closes every frame named in UISpecialFrames when Escape is pressed.
    tinsert(UISpecialFrames, frame:GetName())

    self.frame = frame
    self:LayoutTabs()
    return frame
end

-- Joining or leaving a guild, or a change of rank, can add or remove tabs. When the page in front disappears
-- the window falls back to the first page still in the row.
local function refreshAccess()
    if not (frame and frame:IsShown()) then return end
    updateTitle()
    showEmblem()
    local def = current and pages[current]
    if def and UI:IsPageVisible(def) then
        UI:LayoutTabs()
    else
        UI:ShowPage((ns.char and ns.char.startPage) or "overview")
    end
end

function UI:OnInit()
    ns:On("PLAYER_GUILD_UPDATE", refreshAccess)
    ns.RegisterCallback(self, "ROSTER_UPDATED", refreshAccess)
    ns.RegisterCallback(self, "LEDGER_UPDATED", refreshAccess)
end

------------------------------------------------------------------------------------------------------------
-- The drawer
------------------------------------------------------------------------------------------------------------

-- A drawer lies over the right side of a page and slides in from the page's edge. Because the page clips its
-- children, the part still outside is never drawn, and nothing under the drawer changes width.
-- A drawer meets its page's top, right and bottom edges, which meet the window's inner frame (STYLE.md L14).
local function placeDrawer(drawer)
    local x = (1 - drawer.progress) * drawer:GetWidth()
    drawer:ClearAllPoints()
    drawer:SetPoint("TOPRIGHT", drawer:GetParent(), "TOPRIGHT", x, 0)
    drawer:SetPoint("BOTTOMRIGHT", drawer:GetParent(), "BOTTOMRIGHT", x, 0)
end

local function slideDrawer(drawer, elapsed)
    local step = UI.Animate() and elapsed / UI.SlideTime() or 1
    if drawer.target > drawer.progress then
        drawer.progress = math.min(drawer.target, drawer.progress + step)
    else
        drawer.progress = math.max(drawer.target, drawer.progress - step)
    end
    placeDrawer(drawer)
    if drawer.progress == drawer.target then
        drawer:SetScript("OnUpdate", nil)
        if drawer.target == 0 then drawer:Hide() end
    end
end

local Drawer = {}

-- The scroll list builds its rows after the drawer exists and raising the window renumbers frame levels, so a
-- level fixed when the drawer was made ended up below the Roster's rows in game. Each opening therefore lifts the
-- drawer above whatever is highest on the page at that moment.
local function highestLevel(parent, skip, top)
    top = math.max(top or 0, parent:GetFrameLevel())
    for _, child in ipairs({ parent:GetChildren() }) do
        if child ~= skip then top = highestLevel(child, skip, top) end
    end
    return top
end

-- Frame levels alone did not keep the drawer above the scroll list in game, so it also sits one stratum above
-- the page. A stratum outranks every frame level below it, whatever order the list built its rows in.
local STRATA = { "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG", "TOOLTIP" }

local function strataAbove(region)
    local strata = region:GetFrameStrata()
    for i, name in ipairs(STRATA) do
        if name == strata then return STRATA[math.min(i + 1, #STRATA)] end
    end
    return "HIGH"
end

function Drawer:Open()
    self.target = 1
    self:SetFrameStrata(strataAbove(self:GetParent()))
    self:SetFrameLevel(highestLevel(self:GetParent(), self) + 5)
    self:Show()
    placeDrawer(self)
    self:SetScript("OnUpdate", slideDrawer)
end

function Drawer:Close()
    if self.target == 0 then return end
    self.target = 0
    self:SetScript("OnUpdate", slideDrawer)
    if self.onClose then self.onClose(self) end
end

function Drawer:IsOpen()
    return self.target == 1
end

-- The drawer's content goes in drawer.content, and drawer.onClose runs whenever it starts to close, from its
-- close button or from the page.
-- Drawers' backgrounds: a texture from GHOST's own media over a dark fill, or a plain fill. Parchment is the
-- default. Parker, 2026-12-10.
UI.DRAWER_STYLES = {
    { "parchment", "Parchment", "Interface\\AddOns\\GHOST\\Media\\Parchment", 1, { 0.19, 0.15, 0.10 } },
    { "stone", "Stone", "Interface\\AddOns\\GHOST\\Media\\Rock", 1, { 0.11, 0.11, 0.11 } },
    { "marble", "Marble", "Interface\\AddOns\\GHOST\\Media\\Marble", 1, { 0.13, 0.13, 0.14 } },
    { "flat", "Flat", nil, nil, { 0.06, 0.06, 0.07 } },
    { "dark", "Dark", nil, nil, { 0.02, 0.02, 0.02 } },
}

function UI.ApplyDrawerLook(drawer)
    local key = UI.Look().drawer or "parchment"
    local style = UI.DRAWER_STYLES[1]
    for _, s in ipairs(UI.DRAWER_STYLES) do
        if s[1] == key then style = s end
    end
    -- The media are faint grain, mostly see-through, so each style's fill gives the colour (parchment a warm dark
    -- tan) and the grain lies over it at full strength. At 45% the grain had vanished on the dark fill in game.
    local fill = style[5]
    drawer.bg:SetColorTexture(fill[1], fill[2], fill[3], 1)
    local tex = style[3]
    if tex then
        drawer.grain:SetTexture(tex, "REPEAT", "REPEAT")
        if drawer.grain.SetHorizTile then
            drawer.grain:SetHorizTile(true)
            drawer.grain:SetVertTile(true)
        end
        drawer.grain:SetAlpha(style[4])
    end
    drawer.grain:SetShown(tex ~= nil)
end

function UI:CreateDrawer(page, width)
    local drawer = CreateFrame("Frame", nil, page)
    for name, fn in pairs(Drawer) do drawer[name] = fn end
    drawer:SetWidth(width or 320)
    drawer:EnableMouse(true)

    -- The first build used the game's inset template with a dark layer under it, and in game the Roster's rows
    -- still showed straight through. The drawer now paints its own solid background and a thin edge, with no
    -- template that could draw over or hide them.
    local bg = drawer:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    drawer.bg = bg
    -- Over the solid fill lies the drawer's grain, the texture picked in Settings > Appearance > Drawers, faint
    -- enough that text stays as readable as on the plain fill.
    drawer.grain = drawer:CreateTexture(nil, "BACKGROUND", nil, 1)
    drawer.grain:SetAllPoints()
    drawers[drawer] = true
    UI.ApplyDrawerLook(drawer)
    local edge = drawer:CreateTexture(nil, "BORDER")
    edge:SetPoint("TOPLEFT")
    edge:SetPoint("BOTTOMLEFT")
    edge:SetWidth(2)
    edge:SetColorTexture(0.45, 0.36, 0.16, 1)

    local close = CreateFrame("Button", nil, drawer, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function() drawer:Close() end)
    drawer.close = close

    drawer.content = CreateFrame("Frame", nil, drawer)
    drawer.content:SetPoint("TOPLEFT", 12, -12)
    drawer.content:SetPoint("BOTTOMRIGHT", -12, 12)

    drawer.progress, drawer.target = 0, 0
    drawer:Hide()
    placeDrawer(drawer)
    return drawer
end

------------------------------------------------------------------------------------------------------------
-- Shared page parts
------------------------------------------------------------------------------------------------------------

-- Every page's search box sits at the left of its toolbar, so it is in the same spot whichever page is open.
-- onChange receives the trimmed text in lower case.
function UI:CreateSearchBox(page, hint, onChange)
    local box = CreateFrame("EditBox", nil, page.toolbar, "SearchBoxTemplate")
    box:SetSize(230, 20)
    box:SetPoint("LEFT", 8, 0)
    if type(box.Instructions) == "table" then box.Instructions:SetText(hint) end
    box:HookScript("OnTextChanged", function(self)
        onChange(strtrim(self:GetText() or ""):lower())
    end)
    return box
end
