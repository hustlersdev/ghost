local ADDON, ns = ...
local GetItemInfo = ns.GetItemInfo
local GetItemIcon = ns.GetItemIcon
local GetItemQualityColor = ns.GetItemQualityColor
local UI = ns.UI

local SIDE_WIDTH = 290
local ROW = 22
local ITEM_ROW = 20
local BAR_ROOM = 22
local GAP = 8
local DASH = "–"
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local COLUMNS = {
    { key = "spec", label = "Spec", right = 354, width = 116 },
    { key = "now", label = "DPS now", right = 280, width = 70, center = true },
    { key = "best", label = "Potential", right = 206, width = 70, center = true },
    { key = "gain", label = "Gain", right = 136, width = 66, center = true },
    { key = "gear", label = "Gear", right = 62, width = 70, center = true },
    { key = "at", label = "Simmed", right = 0, width = 58, center = true },
}
local NAME_RIGHT = 474
local TIPS = {
    ["DPS now"] = "Simmed DPS in the gear worn at the time",
    Potential = "Best DPS among the gear sets simmed",
    Gear = "Whether the gear has changed since the sim",
}

local page, scroll, list, side, card, countText, viewSeg, refresh
local rows = {}
local query, view, selected = "", nil, nil

local function S() return ns.Sims end
local function me() return ns:PlayerKey() end

local function whole(n)
    local text = tostring(math.floor(n + 0.5))
    return (text:gsub("^(%d+)(%d%d%d)$", "%1,%2"))
end

local function percent(sim)
    return string.format("+%.1f%%", (sim.b - sim.d) / sim.d * 100)
end

local function dateText(at)
    local L = ns.Ledger
    local t = L.GuildTime and L:GuildTime(at) or at
    local _, m, d = L._civil(math.floor(t / L.DAY))
    return UI.MONTHS[m]:sub(1, 3) .. " " .. d
end

local function lengthText(seconds)
    if not seconds then return DASH end
    return string.format("%d:%02d", math.floor(seconds / 60), seconds % 60)
end

local function itemInfo(id)
    local name, _, quality, _, _, _, _, _, _, icon = GetItemInfo(id)
    local r, g, b = 1, 1, 1
    if quality and GetItemQualityColor then r, g, b = GetItemQualityColor(quality) end
    return name or ("Item " .. id), r, g, b, icon or (GetItemIcon and GetItemIcon(id)) or QUESTION
end

local function tip(frame, title, line)
    frame:HookScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:SetText(type(title) == "function" and title() or title, 1, 1, 1)
        local text = type(line) == "function" and line() or line
        if text then GameTooltip:AddLine(text, nil, nil, nil, true) end
        GameTooltip:Show()
    end)
    frame:HookScript("OnLeave", GameTooltip_Hide)
end

local function record(key, class, online)
    local sim = S():Of(key)
    return { key = key, name = UI.MemberName(key), class = class, online = online, sim = sim,
        spec = (UI.SpecOf(key)), changed = sim and S():GearChanged(key, sim) }
end

local function gather()
    local out, mine = {}, false
    for _, m in ipairs(ns.Roster and ns.Roster:GetMembers() or {}) do
        if m.key == me() then mine = true end
        out[#out + 1] = record(m.key, m.class, m.online)
    end
    if not mine and me() then out[#out + 1] = record(me(), select(2, UnitClass("player")), true) end
    return out
end

local sorter = UI.NewSort({
    name = function(r) return r.name:lower() end,
    spec = function(r) return r.spec end,
    now = function(r) return r.sim and r.sim.d end,
    best = function(r) return r.sim and r.sim.b end,
    gain = function(r) return r.sim and (r.sim.b - r.sim.d) / r.sim.d end,
    gear = function(r) return r.sim and (r.changed and 1 or 0) or nil end,
    at = function(r) return r.sim and r.sim.at end,
}, function(a, b)
    local x, y = a.sim and a.sim.d or 0, b.sim and b.sim.d or 0
    if x ~= y then return x > y end
    return a.name < b.name
end)

local function matches(r)
    if query == "" then return true end
    local text = (r.name .. " " .. (r.spec or "") .. " " .. UI.ClassName(r.class)):lower()
    return text:find(query, 1, true) ~= nil
end

local function row(i)
    if rows[i] then return rows[i] end
    local r = CreateFrame("Button", nil, list)
    r:SetHeight(ROW)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW)
    r:SetPoint("RIGHT")
    r.stripe = r:CreateTexture(nil, "BACKGROUND")
    r.stripe:SetAllPoints()
    UI.Shade(r.stripe, "stripe")
    r.pick = r:CreateTexture(nil, "BACKGROUND", nil, 1)
    r.pick:SetAllPoints()
    UI.Shade(r.pick, "selected")
    UI.RowFill(r.pick)
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetAllPoints()
    UI.RowFill(r.hl)
    r.name = UI:Text(r, "GameFontHighlight")
    r.name:SetPoint("LEFT", 8, 0)
    r.name:SetPoint("RIGHT", -NAME_RIGHT, 0)
    r.name:SetWordWrap(false)
    r.cells = {}
    for _, c in ipairs(COLUMNS) do
        local fs = UI:Text(r, "GameFontHighlight")
        fs:SetPoint("RIGHT", -c.right, 0)
        fs:SetWidth(c.width)
        fs:SetWordWrap(false)
        if c.center then fs:SetJustifyH("CENTER") end
        r.cells[c.key] = fs
    end
    r:SetScript("OnClick", function(self)
        selected = self.key
        refresh()
    end)
    UI.NameClick(r, function(self) return self.key end)
    rows[i] = r
    return r
end

local function fillRow(r, item, i)
    r.key = item.key
    r.stripe:SetShown(i % 2 == 0)
    r.pick:SetShown(item.key == selected)
    UI.HoverTint(r.hl, item.key, item.class)
    r.name:SetText(UI.ClassIcon(item.class, 14) .. " " .. UI.ColoredName(item.key))
    r.name:SetAlpha(item.online and 1 or 0.6)
    local c, sim = r.cells, item.sim
    c.spec:SetText(UI.SpecText(item.class, item.spec))
    c.now:SetText(sim and whole(sim.d) or DASH)
    c.best:SetText(sim and whole(sim.b) or DASH)
    c.gain:SetText(sim and sim.b > sim.d and (UI.Good() .. percent(sim) .. "|r") or DASH)
    c.gear:SetText(sim and (item.changed and (UI.Mid() .. "Changed|r") or "Same") or DASH)
    c.at:SetText(sim and dateText(sim.at) or DASH)
    for _, fs in pairs(c) do UI.Tint(fs, sim and "white" or "dim") end
    UI.Tint(c.spec, "body")
    r:Show()
end

local function importDialog()
    local WIDTH = 440
    local dlg = UI:Dialog("Import sim results", WIDTH + 2 * (UI.DIALOG_PAD + 2), 300)
    local form = UI:Panel(dlg.body, "Results file", WIDTH)
    form:SetPoint("TOPLEFT")
    local info = UI:InfoIcon(form, "Results from WoWSims", {
        "1. Open the character's WoWSims link",
        "2. Open the Upgrades tab, pick gear and run it",
        "3. Export the results as CSV",
        "4. Open the file in Notepad",
        "5. Ctrl+A, Ctrl+C, then paste here",
    })
    info:SetPoint("RIGHT", form.head, "RIGHT", -6, 0)
    form:AddNote("Ctrl+V pastes the CSV from the sim's Upgrades tab")
    local well = UI.Field(CreateFrame("Frame"))
    form:AddFrame(well, 150)
    local area = CreateFrame("ScrollFrame", nil, well, "UIPanelScrollFrameTemplate")
    area:SetPoint("TOPLEFT", 9, -6)
    area:SetPoint("BOTTOMRIGHT", 0, 6)
    local box = CreateFrame("EditBox", nil, area)
    box:SetMultiLine(true)
    box:SetFontObject(UI.Font("GameFontHighlightSmall"))
    box:SetWidth(WIDTH - 44)
    box:SetMaxLetters(S().MAX_TEXT)
    box:SetAutoFocus(false)
    box:SetScript("OnEscapePressed", function() UI:CloseDialog() end)
    area:SetScrollChild(box)
    UI.AutoBar(area)
    UI.UnderBar(area, 24)
    well:EnableMouse(true)
    well:SetScript("OnMouseDown", function() box:SetFocus() end)
    form:AddNote("For " .. UI.MemberName(me()) .. " only")
    UI:ApplyFonts(dlg.body)
    UI:DialogButton(dlg, "Import", function()
        local sim, why = S():Import(box:GetText())
        if not sim then return UI:DialogError(dlg, why) end
        selected = me()
        UI:CloseDialog()
        refresh()
    end)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
    UI:FitDialog(dlg, form)
    box:SetFocus()
    dlg.paste = box
    return dlg
end
UI._simImport = importDialog

local function itemTip(self)
    ns.TipOwner(self)
    GameTooltip:SetHyperlink("item:" .. self.itemId)
    GameTooltip:Show()
end

local function upgradeRow(i)
    local r = card.lines[i]
    if r then return r end
    r = CreateFrame("Button", nil, card.scroll.content)
    r:SetHeight(ITEM_ROW)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * ITEM_ROW)
    r:SetPoint("RIGHT")
    r.stripe = r:CreateTexture(nil, "BACKGROUND")
    r.stripe:SetAllPoints()
    UI.Shade(r.stripe, "stripe")
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(16, 16)
    r.icon:SetPoint("LEFT", 8, 0)
    r.gain = UI:Text(r, "GameFontHighlight")
    r.gain:SetPoint("RIGHT", -6, 0)
    r.gain:SetJustifyH("RIGHT")
    r.item = UI:Text(r, "GameFontHighlight")
    r.item:SetPoint("LEFT", 28, 0)
    r.item:SetPoint("RIGHT", r.gain, "LEFT", -6, 0)
    r.item:SetWordWrap(false)
    UI.ItemHover(r, function(self) if self.itemId then itemTip(self) end end, r.icon, r.item)
    r:SetScript("OnClick", function(self) UI.LinkToChat(self.itemId) end)
    card.lines[i] = r
    return r
end

local function fillUpgrades(sim)
    local n = 0
    for set, u in ipairs(sim and sim.u or {}) do
        local ids = #u.i > 0 and u.i or { false }
        for i, id in ipairs(ids) do
            n = n + 1
            local r = upgradeRow(n)
            r.itemId = id or nil
            r.stripe:SetShown(set % 2 == 0)
            if id then
                local name, cr, cg, cb, icon = itemInfo(id)
                r.icon:SetTexture(icon)
                r.item:SetText(name)
                r.item:SetTextColor(cr, cg, cb)
            else
                r.item:SetText("Same gear, other setup")
                UI.Tint(r.item, "dim")
            end
            r.icon:SetShown(id and true or false)
            r.gain:SetText(i == 1 and (UI.Good() .. "+" .. whole(u.g) .. " DPS|r") or "")
            r:Show()
        end
    end
    for i = n + 1, #card.lines do card.lines[i]:Hide() end
    card.none:SetText(sim and "Nothing simmed beats the current gear" or "Not simmed yet")
    card.none:SetShown(n == 0)
    card.scroll:Fit(n * ITEM_ROW)
end

local function fillCard()
    local key = selected or me()
    local m = ns.Roster and ns.Roster:Get(key)
    local class = m and m.class or (key == me() and select(2, UnitClass("player"))) or nil
    local own = key == me()
    local item = record(key, class, true)
    local sim = item.sim
    card.bar.title:SetText(UI.ColoredName(key))
    card.values.now:SetText(sim and whole(sim.d) or DASH)
    card.values.best:SetText(sim and (whole(sim.b) .. (sim.b > sim.d and
        (" " .. UI.Good() .. percent(sim) .. "|r") or "")) or DASH)
    card.values.fight:SetText(sim and lengthText(sim.t) or DASH)
    card.values.at:SetText(sim and dateText(sim.at) or DASH)
    card.values.gear:SetText(sim and (item.changed and (UI.Mid() .. "Changed since|r") or "Same as simmed") or DASH)
    card.url = S():LinkFor(key)
    card.link:SetEnabled(card.url ~= nil)
    card.export:SetShown(own)
    card.export:SetEnabled(S():Exporter() ~= nil)
    card.own:SetShown(own)
    card.share:SetChecked(S():Sharing())
    card.clear:SetEnabled(own and sim ~= nil)
    local role = UI.MainRole(key)
    card.healer:SetShown(class ~= nil and not S().CanSim(class, item.spec, role))
    card.body:ClearAllPoints()
    card.body:SetPoint("TOPLEFT", card.facts, "BOTTOMLEFT", 0, own and -64 or -36)
    card.body:SetPoint("BOTTOMRIGHT")
    fillUpgrades(sim)
end

refresh = function()
    if not page or not page:IsVisible() then return end
    local all, simmed = gather(), 0
    for _, r in ipairs(all) do if r.sim then simmed = simmed + 1 end end
    local shownView = view or (simmed > 0 and "simmed" or "all")
    local shown = {}
    for _, r in ipairs(all) do
        if (shownView == "all" or r.sim) and matches(r) then shown[#shown + 1] = r end
    end
    sorter:Apply(shown)
    for i, item in ipairs(shown) do fillRow(row(i), item, i) end
    for i = #shown + 1, #rows do rows[i]:Hide() end
    scroll:Fit(#shown * ROW)
    page.empty:SetText(shownView == "simmed" and simmed == 0 and "No sim results shared yet" or "No matches")
    page.empty:SetShown(#shown == 0)
    viewSeg:SetSelected(shownView)
    countText:SetText(simmed .. " simmed")
    fillCard()
end

local function fact(key, label, y)
    local l = UI:Text(card.facts, "GameFontNormal", label)
    l:SetPoint("TOPLEFT", 8, -y)
    local v = UI:Text(card.facts, "GameFontHighlight")
    v:SetPoint("TOPLEFT", 92, -y)
    v:SetPoint("RIGHT", -6, 0)
    v:SetWordWrap(false)
    card.values[key] = v
end

local function buildCard(parent)
    card = CreateFrame("Frame", nil, parent)
    card:SetPoint("TOPLEFT", 16, 0)
    card:SetPoint("BOTTOMRIGHT")
    card.lines, card.values = {}, {}
    card.bar = UI:SectionBar(card, "")
    card.bar:SetPoint("TOPLEFT")
    card.bar:SetPoint("TOPRIGHT")
    card.facts = CreateFrame("Frame", nil, card)
    card.facts:SetPoint("TOPLEFT", card.bar, "BOTTOMLEFT")
    card.facts:SetPoint("RIGHT")
    card.facts:SetHeight(106)
    local well = card.facts:CreateTexture(nil, "BACKGROUND")
    well:SetAllPoints()
    UI.Shade(well, "well")
    fact("now", "DPS now", 6)
    fact("best", "Potential", 26)
    fact("fight", "Fight length", 46)
    fact("at", "Simmed", 66)
    fact("gear", "Gear", 86)

    card.link = UI:FlatButton(card, "WoWSims link", 100, function()
        if card.url then UI:CopyLink(card.url, "WoWSims link", "Loads the gear and talents from the last logout") end
    end)
    card.link:SetPoint("TOPLEFT", card.facts, "BOTTOMLEFT", 6, -8)
    tip(card.link, "WoWSims link", function()
        return card.healer:IsShown() and "WoWSims plans healer gear but cannot sim healing yet"
            or "Opens this character on wowsims.com"
    end)
    card.export = UI:FlatButton(card, "Export gear", 90, function() S():OpenExporter() end)
    card.export:SetPoint("LEFT", card.link, "RIGHT", 6, 0)
    if card.export.SetMotionScriptsWhileDisabled then card.export:SetMotionScriptsWhileDisabled(true) end
    tip(card.export, "Export gear", function()
        return S():Exporter() and "Opens WowSims Exporter with the gear worn right now"
            or "Needs the WowSims Exporter addon"
    end)

    card.own = CreateFrame("Frame", nil, card)
    card.own:SetPoint("TOPLEFT", card.facts, "BOTTOMLEFT", 0, -36)
    card.own:SetPoint("RIGHT")
    card.own:SetHeight(24)
    card.share = UI.Adopt(CreateFrame("CheckButton", nil, card.own, "UICheckButtonTemplate"))
    card.share:SetSize(22, 22)
    card.share:SetPoint("LEFT", 4, 0)
    card.share:SetScript("OnClick", function(self) S():SetSharing(self:GetChecked() and true or false) end)
    local shareText = UI:Text(card.own, "GameFontHighlight", "Share with the guild")
    shareText:SetPoint("LEFT", card.share, "RIGHT", 2, 0)
    tip(card.share, "Share with the guild", "Off keeps these results on this character only")
    card.clear = UI:FlatButton(card.own, "Clear", 50, function() S():Clear() end)
    card.clear:SetPoint("RIGHT", -6, 0)

    card.body = CreateFrame("Frame", nil, card)
    local bar = UI:SectionBar(card.body, "Upgrades")
    bar:SetPoint("TOPLEFT")
    bar:SetPoint("TOPRIGHT")
    card.scroll = UI:Scroll(card.body, 200)
    card.scroll:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, 0)
    card.scroll:SetPoint("BOTTOMRIGHT", 0, 20)
    UI.UnderBar(card.scroll, BAR_ROOM)
    card.none = UI:Text(card.scroll.content, "GameFontDisable")
    card.none:SetPoint("TOPLEFT", 8, -6)
    UI.Tint(card.none, "dim")
    card.healer = UI:Text(card.body, "GameFontDisableSmall", "WoWSims cannot sim healing yet")
    card.healer:SetPoint("BOTTOMLEFT", 8, 5)
end

local function header(head, col)
    local h = sorter:Header(head, { key = col.key, label = col.label, width = col.width,
        justify = col.center and "CENTER" or nil }, refresh)
    h:ClearAllPoints()
    h:SetPoint("TOP")
    h:SetPoint("BOTTOM")
    h:SetPoint("RIGHT", head, "RIGHT", -(col.right + BAR_ROOM), 0)
    if TIPS[col.label] then
        h:HookScript("OnEnter", function()
            GameTooltip:AddLine(TIPS[col.label], nil, nil, nil, true)
            GameTooltip:Show()
        end)
    end
end

local function build(container)
    page = container
    local search = UI:CreateSearchBox(page, "Search members and specs", function(text)
        query = text
        refresh()
    end)
    viewSeg = UI:Segment(page.toolbar, 190, { { "simmed", "Simmed" }, { "all", "All members" } }, function(v)
        view = v
        refresh()
    end)
    viewSeg:SetPoint("LEFT", search, "RIGHT", 12, 0)
    local import = UI:Button(page.toolbar, "Import results", 110, importDialog)
    import:SetPoint("RIGHT", -8, 0)
    countText = UI:Text(page.toolbar, "GameFontDisable")
    countText:SetPoint("RIGHT", import, "LEFT", -12, 0)

    side = CreateFrame("Frame", nil, page)
    side:SetPoint("TOPRIGHT")
    side:SetPoint("BOTTOMRIGHT")
    side:SetWidth(SIDE_WIDTH)
    local bg = side:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    UI.Shade(bg, "well")
    buildCard(side)
    UI:FoldColumn(side, { key = "sims.side", label = "Sim results", width = SIDE_WIDTH, side = "right",
        resizable = true, fit = false, min = 260, max = 420, hide = { card } })

    local head = CreateFrame("Frame", nil, page)
    head:SetHeight(ROW)
    head:SetPoint("TOPLEFT", 4, -4)
    head:SetPoint("RIGHT", side, "LEFT", -GAP, 0)
    local headBg = head:CreateTexture(nil, "BACKGROUND")
    headBg:SetAllPoints()
    UI.Paint(headBg, "th")
    sorter:Header(head, { key = "name", label = "Name", left = 8, right = NAME_RIGHT + BAR_ROOM }, refresh)
    for _, col in ipairs(COLUMNS) do header(head, col) end

    scroll = UI:Scroll(page, 400)
    scroll:SetPoint("TOPLEFT", head, "BOTTOMLEFT")
    scroll:SetPoint("BOTTOMRIGHT", side, "BOTTOMLEFT", -GAP, 4)
    UI.UnderBar(scroll, BAR_ROOM, true)
    list = scroll.content
    page.empty = UI:Text(list, "GameFontDisable")
    page.empty:SetPoint("TOPLEFT", 8, -6)
    UI.Tint(page.empty, "dim")

    page:HookScript("OnShow", refresh)
    local soon = UI.Settled(function() refresh() end, 0.3)
    ns.RegisterCallback(page, "SIMS_CHANGED", refresh)
    ns.RegisterCallback(page, "ROSTER_UPDATED", soon)
    ns.RegisterCallback(page, "LEDGER_UPDATED", soon)
    ns:On("GET_ITEM_INFO_RECEIVED", UI.Settled(function() refresh() end, 0.5))
    refresh()
end

UI:RegisterPage({ key = "sims", label = "Sims", order = 95, build = build })
