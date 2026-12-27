local ADDON, ns = ...
local UI = ns.UI

local SIDE_WIDTH = 220
local DRAWER_WIDTH = 340
local ROW_HEIGHT = 24
local ITEM_ROW = 22
local ICON = 18
local ICONS_MAX = 10
local NAME_WIDTH = 150
local LEVEL_WIDTH = 34
local TAG_WIDTH = 64
local STAR = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1"
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local CHECK = "Interface\\RaidFrame\\ReadyCheck-Ready"

local page, side, sideScroll, board, drawer, empty, mineOnly, noteBox
local picked
local listButtons, cards, lootRows = {}, {}, {}
local refresh

local function B() return ns.Board end
local function me() return ns:PlayerKey() end

local function places()
    local out = {}
    for _, r in ipairs(ns.RAIDS or {}) do
        local n = #(r.bosses or {})
        out[#out + 1] = { key = r.name, name = r.name, label = r.name .. " (" .. r.size .. ")", kind = "raid",
            sub = n .. (n == 1 and " boss" or " bosses") }
    end
    local dungeons = {}
    for i, d in ipairs(ns.DUNGEONS or {}) do dungeons[i] = d end
    table.sort(dungeons, ns.Journal.Deeper)
    for _, d in ipairs(dungeons) do
        out[#out + 1] = { key = d.key, name = d.name, label = ns.PlaceLabel(d.name) .. " (" .. d.size .. ")",
            kind = "dungeon", sub = "Level " .. d.level, dungeon = d }
    end
    return out
end
UI._boardPlaces = places

local function itemMemo()
    if not ns.db then return {} end
    ns.db.itemMemo = ns.db.itemMemo or {}
    return ns.db.itemMemo
end

local function itemInfo(id, guess)
    local name, link, quality, _, _, _, _, _, _, icon = ns.GetItemInfo(id)
    if not icon and ns.GetItemIcon then icon = ns.GetItemIcon(id) end
    local memo = itemMemo()
    if name and quality then memo[id] = quality .. "|" .. name end
    if link then return link, icon or QUESTION end
    local q, known = tostring(memo[id] or ""):match("^(%d+)|(.+)$")
    name = known or name or (ns.RaidItemName and ns.RaidItemName(id)) or ("Item " .. id)
    q = tonumber(q) or quality or guess or 3
    local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    return (color and color.hex or "") .. "[" .. name .. "]" .. (color and color.hex and "|r" or ""), icon or QUESTION
end
UI._boardItemInfo = itemInfo
UI._boardHeads = function() return sideScroll and sideScroll.heads end

local function listButton(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(36)
    b.sel = b:CreateTexture(nil, "BACKGROUND")
    b.sel:SetAllPoints()
    UI.Shade(b.sel, "selected")
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    UI.Shade(hl, "hover")
    b.art = b:CreateTexture(nil, "BACKGROUND", nil, -2)
    b.art:SetAllPoints()
    b.art:SetAlpha(0.6)
    b.fade = b:CreateTexture(nil, "BACKGROUND", nil, -1)
    b.fade:SetAllPoints()
    UI.ArtFade(b.fade)
    b.mine = b:CreateTexture(nil, "ARTWORK")
    b.mine:SetSize(14, 14)
    b.mine:SetPoint("TOPRIGHT", -6, -4)
    b.mine:SetTexture(CHECK)
    b.count = UI:Text(b, "GameFontHighlight")
    b.count:SetPoint("BOTTOMRIGHT", -8, 5)
    b.name = UI:Text(b, "GameFontNormal")
    b.name:SetPoint("TOPLEFT", 8, -4)
    b.name:SetPoint("RIGHT", b.mine, "LEFT", -4, 0)
    b.name:SetWordWrap(false)
    b.sub = UI:Text(b, "GameFontDisableSmall")
    b.sub:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -3)
    b:SetScript("OnClick", function(self)
        picked = self.place.key
        drawer:Open()
        refresh()
    end)
    return b
end

local function itemClick(self, button)
    if UI.LinkToChat(self.itemId) then return end
    if button == "RightButton" and self.itemId and self.wishKey then
        UI.WishMenu(self, self.wishKey, self.itemId, refresh)
    end
end

local function itemTip(self)
    if not self.itemId then return end
    ns.TipOwner(self)
    GameTooltip:SetHyperlink("item:" .. self.itemId)
    if self.wishKey and UI.Wished(self.wishKey, self.itemId) then
        GameTooltip:AddLine("Right-click to remove from the wishlist", 0.6, 0.6, 0.6)
    end
    GameTooltip:Show()
end

local function iconButton(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(ICON, ICON)
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetAllPoints()
    b.tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    b:SetScript("OnEnter", itemTip)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", itemClick)
    return b
end

local function entryRow(card, i)
    card.rows = card.rows or {}
    local r = card.rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, card)
    r:SetHeight(ROW_HEIGHT)
    r.stripe = r:CreateTexture(nil, "BACKGROUND")
    r.stripe:SetAllPoints()
    UI.Shade(r.stripe, "stripe")
    r.role = UI:Text(r, "GameFontHighlight")
    r.role:SetPoint("LEFT", 6, 0)
    r.role:SetWidth(16)
    r.name = UI:Text(r, "GameFontHighlight")
    r.name:SetPoint("LEFT", r.role, "RIGHT", 4, 0)
    r.name:SetWidth(NAME_WIDTH)
    r.name:SetWordWrap(false)
    r.lvl = UI:Text(r, "GameFontHighlightSmall")
    r.lvl:SetPoint("LEFT", r.name, "RIGHT", 4, 0)
    r.lvl:SetWidth(LEVEL_WIDTH)
    r.lvl:SetJustifyH("CENTER")
    r.tag = UI:Text(r, "GameFontNormalSmall")
    r.tag:SetPoint("LEFT", r.lvl, "RIGHT", 4, 0)
    r.tag:SetWidth(TAG_WIDTH)
    r.icons = {}
    for k = 1, ICONS_MAX do
        local b = iconButton(r)
        b:SetPoint("LEFT", r.tag, "RIGHT", 4 + (k - 1) * (ICON + 3), 0)
        r.icons[k] = b
    end
    r.more = UI:Text(r, "GameFontDisableSmall")
    r.note = UI:Text(r, "GameFontDisableSmall")
    r.note:SetPoint("RIGHT", -8, 0)
    r.note:SetJustifyH("RIGHT")
    r.note:SetWordWrap(false)
    UI.NameRow(r, nil, nil)
    card.rows[i] = r
    return r
end

local function fillRow(r, e, k, place)
    local m = ns.Roster and ns.Roster:Get(e.key)
    local role = UI.MainRole and UI.MainRole(e.key)
    r.stripe:SetShown(k % 2 == 0)
    r.role:SetText(role and UI.RoleIcon(role, 14) or "")
    r.name:SetText(UI.ColoredName(e.key))
    r.lvl:SetText(m and m.level and tostring(m.level) or "")
    r.tag:SetText(e.needs and "Needs run" or (UI.Hex("dim") .. "Farming|r"))
    local shown = math.min(#e.items, ICONS_MAX)
    for i, b in ipairs(r.icons) do
        local id = e.items[i]
        b.itemId = id
        b.wishKey = e.key == me() and place.key or nil
        if id then
            local _, icon = itemInfo(id)
            b.tex:SetTexture(icon)
        end
        b:SetShown(id ~= nil)
    end
    r.more:ClearAllPoints()
    r.more:SetPoint("LEFT", r.tag, "RIGHT", 6 + shown * (ICON + 3), 0)
    r.more:SetText(#e.items > ICONS_MAX and ("+" .. (#e.items - ICONS_MAX)) or "")
    r.note:ClearAllPoints()
    r.note:SetPoint("RIGHT", -8, 0)
    r.note:SetPoint("LEFT", r.more, "RIGHT", 8, 0)
    r.note:SetText(e.note or "")
    UI.NameRow(r, nil, e.key)
    r:Show()
end

local function card(i)
    local c = cards[i]
    if c then return c end
    c = CreateFrame("Frame", nil, board.content)
    c.bar = UI:SectionBar(c, "")
    c.bar:SetPoint("TOPLEFT")
    c.bar:SetPoint("TOPRIGHT")
    c.bar:EnableMouse(true)
    local hl = c.bar:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    UI.Shade(hl, "hover")
    c.bar:SetScript("OnClick", function()
        picked = c.place.key
        drawer:Open()
        refresh()
    end)
    c.lvl = UI:Text(c.bar, "GameFontDisableSmall")
    cards[i] = c
    return c
end

local function fillCard(c, place, entries)
    c.place = place
    c.bar.title:SetText(ns.PlaceLabel(place.name))
    c.lvl:ClearAllPoints()
    c.lvl:SetPoint("LEFT", c.bar.title, "RIGHT", 8, 0)
    c.lvl:SetText(place.sub)
    local needs = 0
    for _, e in ipairs(entries) do
        if e.needs then needs = needs + 1 end
    end
    c.bar.right:SetText(needs > 0 and (needs .. (needs == 1 and " needs a run" or " need a run")) or
        (#entries .. " farming"))
    for k, e in ipairs(entries) do
        local r = entryRow(c, k)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -22 - (k - 1) * ROW_HEIGHT)
        r:SetPoint("RIGHT")
        fillRow(r, e, k, place)
    end
    for k = #entries + 1, #(c.rows or {}) do c.rows[k]:Hide() end
    c:SetHeight(22 + #entries * ROW_HEIGHT)
    c:Show()
end

local function lootRow(i)
    local r = lootRows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, drawer.scroll.content)
    r:SetHeight(ITEM_ROW)
    r.bar = UI:SectionBar(r, "")
    r.bar:SetAllPoints()
    r.stripe = r:CreateTexture(nil, "BACKGROUND")
    r.stripe:SetAllPoints()
    UI.Shade(r.stripe, "stripe")
    r.icon = iconButton(r)
    r.icon:SetPoint("LEFT", 4, 0)
    r.star = CreateFrame("Button", nil, r)
    r.star:SetSize(16, 16)
    r.star:SetPoint("RIGHT", -4, 0)
    r.star.tex = r.star:CreateTexture(nil, "ARTWORK")
    r.star.tex:SetAllPoints()
    r.star.tex:SetTexture(STAR)
    r.star:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    r.star:SetScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:SetText(self.on and "On the wishlist, click to take off" or "Wishlist")
        GameTooltip:Show()
    end)
    r.star:SetScript("OnLeave", GameTooltip_Hide)
    r.star:SetScript("OnClick", function(self)
        UI.ToggleWish(picked, self.itemId)
        refresh()
    end)
    r.text = UI:Text(r, "GameFontHighlight")
    r.text:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
    r.text:SetPoint("RIGHT", r.star, "LEFT", -6, 0)
    r.text:SetWordWrap(false)
    r:EnableMouse(true)
    UI.ItemHover(r, itemTip, r.text)
    r:SetScript("OnMouseUp", itemClick)
    lootRows[i] = r
    return r
end

local function fillDrawer()
    local place
    for _, p in ipairs(places()) do
        if p.key == picked then place = p end
    end
    if not place then
        drawer:Close()
        return
    end
    drawer.title:SetText(ns.PlaceLabel(place.name))
    local d = place.dungeon
    drawer.lvl:SetText(place.sub)
    drawer.zone:SetText(d and d.zone or "")
    local mine = d and B().Needs(d.key)
    drawer.need:SetShown(d ~= nil)
    drawer.need:SetText(mine and "Remove my request" or "Need a run")
    UI.ButtonStyle(drawer.need, mine and "danger" or "primary")
    local n, y = 0, 0
    local groups = ns.Journal and ns.Journal.Drops(place.name) or {}
    for _, g in ipairs(groups) do
        n = n + 1
        local h = lootRow(n)
        h:ClearAllPoints()
        h:SetPoint("TOPLEFT", 0, -y)
        h:SetPoint("RIGHT")
        h.bar:Show()
        h.bar.title:SetText(ns.BossName and ns.BossName(place.name, g[1]) or g[1])
        h.bar.right:SetText(#g[2] .. (#g[2] == 1 and " item" or " items"))
        h.stripe:Hide()
        h.icon:Hide()
        h.star:Hide()
        h.text:SetText("")
        h.itemId = nil
        h:Show()
        y = y + ITEM_ROW + 2
        for k, it in ipairs(g[2]) do
            n = n + 1
            local r = lootRow(n)
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", 0, -y)
            r:SetPoint("RIGHT")
            r.bar:Hide()
            r.stripe:SetShown(k % 2 == 0)
            local text, icon = itemInfo(it.id, place.kind == "raid" and 4 or 3)
            r.icon.itemId = it.id
            r.itemId = it.id
            r.wishKey, r.icon.wishKey = place.key, place.key
            r.icon.tex:SetTexture(icon)
            r.icon:Show()
            r.text:SetText(text)
            r.star.itemId = it.id
            r.star.on = UI.Wished(place.key, it.id) ~= nil
            r.star.tex:SetDesaturated(not r.star.on)
            r.star.tex:SetAlpha(r.star.on and 1 or 0.35)
            r.star:Show()
            r:Show()
            y = y + ITEM_ROW
        end
        y = y + 6
    end
    for i = n + 1, #lootRows do lootRows[i]:Hide() end
    drawer.none:SetShown(#groups == 0)
    drawer.scroll:Fit(y)
end

refresh = function()
    if not page or not page:IsVisible() then return end
    local mineSet = {}
    for _, k in ipairs(B().Mine()) do mineSet[k] = true end
    local shown = 0
    local lines, y = {}, 0
    local heads = sideScroll.heads
    for _, h in pairs(heads) do h:Hide() end
    local lastKind
    for _, place in ipairs(places()) do
        local entries = B().Entries(place.key)
        if not mineOnly or mineSet[place.key] or #B().WishesOf(me(), place.key) > 0 then
            if place.kind ~= lastKind then
                if lastKind then y = y + 8 end
                lastKind = place.kind
                local h = heads[place.kind]
                if not h then
                    h = UI:SectionBar(sideScroll.content, place.kind == "raid" and "Raids" or "Dungeons")
                    heads[place.kind] = h
                end
                h:ClearAllPoints()
                h:SetPoint("TOPLEFT", 0, -y)
                h:SetPoint("RIGHT")
                h.top = y
                h:Show()
                y = y + 26
            end
            shown = shown + 1
            local b = listButtons[shown]
            if not b then
                b = listButton(sideScroll.content)
                listButtons[shown] = b
            end
            b.place = place
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", 0, -y)
            b:SetPoint("RIGHT")
            y = y + 38
            b.name:SetText(place.label or place.name)
            b.sub:SetText(place.sub)
            b.count:SetText(#entries > 0 and tostring(#entries) or "")
            b.mine:SetShown(mineSet[place.key] or false)
            b.sel:SetShown(drawer:IsOpen() and picked == place.key)
            local thumb, region
            if ns.Art then thumb, region = ns.Art.Thumb(place.name) end
            b.fade:SetShown(UI.CoverArt(b.art, thumb, region, 0.4))
            b:Show()
        end
        if #entries > 0 then lines[#lines + 1] = { place, entries } end
    end
    for i = shown + 1, #listButtons do listButtons[i]:Hide() end
    sideScroll:Fit(y)
    local cy = 0
    for i, line in ipairs(lines) do
        local c = card(i)
        c:ClearAllPoints()
        c:SetPoint("TOPLEFT", 0, -cy)
        c:SetPoint("RIGHT")
        fillCard(c, line[1], line[2])
        cy = cy + c:GetHeight() + 12
    end
    for i = #lines + 1, #cards do cards[i]:Hide() end
    board:Fit(cy)
    empty:SetShown(#lines == 0)
    if drawer:IsOpen() then fillDrawer() end
end
UI.RefreshBoard = function() refresh() end

local function build(container)
    page = container
    local filter = UI:Segment(page.toolbar, 200, { { "all", "All places" }, { "mine", "Mine" } }, function(v)
        mineOnly = v == "mine"
        refresh()
    end)
    filter:SetPoint("LEFT", 8, 0)
    filter:SetSelected("all")
    noteBox = UI:EditBox(page.toolbar, nil, 260)
    noteBox:SetPoint("RIGHT", -10, 0)
    noteBox:SetMaxLetters(120)
    noteBox:SetText(B().Note() or "")
    UI.Hint(noteBox, "Roles, times, anything for the board")
    noteBox:SetScript("OnEnterPressed", function(self)
        B().SetNote(self:GetText())
        self:ClearFocus()
        refresh()
    end)
    noteBox:SetScript("OnEditFocusLost", function(self)
        if (self:GetText() or "") ~= (B().Note() or "") then
            B().SetNote(self:GetText())
            refresh()
        end
    end)
    local noteLabel = UI:Text(page.toolbar, "GameFontNormal", "My note")
    noteLabel:SetPoint("RIGHT", noteBox, "LEFT", -8, 0)

    side = CreateFrame("Frame", nil, page)
    side:SetPoint("TOPLEFT", 4, -4)
    side:SetPoint("BOTTOMLEFT", 4, 4)
    side:SetWidth(SIDE_WIDTH)
    local sideBg = side:CreateTexture(nil, "BACKGROUND")
    sideBg:SetAllPoints()
    UI.Shade(sideBg, "well")
    local sideBody = CreateFrame("Frame", nil, side)
    sideBody:SetPoint("TOPLEFT")
    sideBody:SetPoint("BOTTOMRIGHT", -16, 0)
    sideScroll = UI:Scroll(sideBody, SIDE_WIDTH - 16)
    sideScroll.heads = {}
    sideScroll:SetPoint("TOPLEFT")
    sideScroll.barless = true
    local sideBar = sideScroll.ScrollBar
    if type(sideBar) == "table" then
        sideBar:HookScript("OnShow", sideBar.Hide)
        sideBar:Hide()
    end
    sideScroll:EnableMouseWheel(true)
    sideScroll:SetScript("OnMouseWheel", function(self, delta)
        local most = self:GetVerticalScrollRange() or 0
        self:SetVerticalScroll(math.max(0, math.min(most, (self:GetVerticalScroll() or 0) - delta * 40)))
    end)
    sideScroll:EdgeToEdge(0, 0)
    UI:FoldColumn(side, { key = "lfg.places", label = "Places", width = SIDE_WIDTH, resizable = true,
        min = 170, max = 320, hide = { sideBody } })

    drawer = UI:CreateDrawer(page, DRAWER_WIDTH, { key = "lfg.drawer", min = 300, max = 520 })
    local dc = drawer.content
    drawer.title = UI:Text(dc, "GameFontNormalLarge")
    drawer.title:SetPoint("TOPLEFT", 2, -2)
    drawer.title:SetPoint("RIGHT", -28, 0)
    drawer.title:SetWordWrap(false)
    drawer.lvl = UI:Text(dc, "GameFontHighlight")
    drawer.lvl:SetPoint("TOPLEFT", drawer.title, "BOTTOMLEFT", 0, -6)
    drawer.zone = UI:Text(dc, "GameFontDisable")
    drawer.zone:SetPoint("TOPLEFT", drawer.lvl, "BOTTOMLEFT", 0, -4)
    drawer.need = UI:Button(dc, "Need a run", 150, function()
        if picked then B().ToggleNeed(picked) end
        refresh()
    end)
    drawer.need:SetPoint("TOPRIGHT", -28, -26)
    local lootBar = UI:SectionBar(dc, "Loot")
    lootBar:SetPoint("TOPLEFT", 0, -66)
    lootBar:SetPoint("TOPRIGHT", 0, -66)
    lootBar.right:SetText("Wishlist")
    drawer.scroll = UI:Scroll(dc, DRAWER_WIDTH - 50)
    drawer.scroll:SetPoint("TOPLEFT", lootBar, "BOTTOMLEFT", 0, -4)
    drawer.scroll:SetPoint("BOTTOMRIGHT")
    drawer.scroll:EdgeToEdge(20, 0)
    drawer.none = UI:Text(drawer.scroll.content, "GameFontDisable", "No loot listed yet")
    drawer.none:SetPoint("TOPLEFT", 6, -4)
    drawer:HookScript("OnHide", function() refresh() end)

    board = UI:Scroll(page, 500)
    board:SetPoint("TOPLEFT", side, "TOPRIGHT", 0, 0)
    board:SetPoint("BOTTOMRIGHT", drawer, "BOTTOMLEFT", 0, 4)
    UI.UnderBar(board, 22)
    empty = CreateFrame("Frame", nil, page)
    empty:SetPoint("TOPLEFT", board, "TOPLEFT", 0, -40)
    empty:SetPoint("RIGHT", board, "RIGHT")
    empty:SetHeight(60)
    local e1 = UI:Text(empty, "GameFontNormalLarge", "The board is empty")
    e1:SetPoint("TOP")
    local e2 = UI:Text(empty, "GameFontDisable", "Pick a dungeon on the left to ask for a run")
    e2:SetPoint("TOP", e1, "BOTTOM", 0, -8)
    local e3 = UI:Text(empty, "GameFontDisable", "Star its drops to show what to farm")
    e3:SetPoint("TOP", e2, "BOTTOM", 0, -4)

    page:HookScript("OnShow", refresh)
    ns.RegisterCallback(page, "LEDGER_UPDATED", refresh)
    ns:On("GET_ITEM_INFO_RECEIVED", UI.Settled(function() refresh() end, 0.5))
    refresh()
end

function UI:ShowBoard(key)
    picked = key
    UI:ShowPage("lfg")
    if key and drawer then drawer:Open() end
    refresh()
end

UI:RegisterPage({ key = "lfg", label = "LFG", order = 75, build = build })
