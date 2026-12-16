local ADDON, ns = ...
local UI = ns.UI

local ROW_HEIGHT = 22
local SEARCH_ROWS = 150
local INSTANCE_WIDTH = 180
local BOSS_WIDTH = 206
local SLOT_WIDTH = 80
local TYPE_WIDTH = 106
local DROPS_WIDTH = 42
local ITEM_MIN = 160
local ITEM_WIDTH = 250
local ITEM_MAX = 330
local GAP = 10
local CARD_MIN_W = 150
local CARD_MAX_W = 440
local CARD_MIN_H = 7 * 22
local CARD_MAX_H = 13 * 22
local STAR = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1"
local STAR_ROOM = 26
local RESERVE_WIDTH = 72
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

local function J() return ns.Journal end

local function char()
    ns.char = ns.char or {}
    return ns.char
end

local partsOf = {}
local function itemParts(it)
    local hit = partsOf[it.id]
    if hit then return hit[1], hit[2], hit[3], hit[4] end
    local name, link, quality, _, _, _, subType, _, equipLoc, icon = ns.GetItemInfo(it.id)
    if not icon and ns.GetItemIcon then icon = ns.GetItemIcon(it.id) end
    local slot = type(equipLoc) == "string" and equipLoc ~= "" and _G[equipLoc] or ""
    local text = link or name or it.name or ns.RaidItemName(it.id) or ("Item " .. it.id)
    if not link and quality == nil then text = UI.Hex("body") .. text .. "|r" end
    if link and icon then partsOf[it.id] = { text, icon, slot, subType or "" } end
    return text, icon or QUESTION, slot, subType or ""
end

local held = {}
local function reserveInfo(raid)
    local hit = held[raid]
    if not hit then
        hit = { {}, 0, {} }
        if UI.HeldReserves then hit = { UI.HeldReserves(raid) } end
        held[raid] = hit
    end
    return hit[1], hit[2], hit[3]
end

function UI.ItemWords(id)
    local name, _, _, _, _, class, subType, _, equipLoc = ns.GetItemInfo(id)
    local slot = type(equipLoc) == "string" and equipLoc ~= "" and _G[equipLoc] or ""
    return table.concat({ name or "", class or "", subType or "", slot }, " ")
end

local function showTip(self)
    if not self.itemId then return end
    ns.TipOwner(self)
    GameTooltip:SetHyperlink("item:" .. self.itemId)
    GameTooltip:Show()
end

local function itemClick(self)
    UI.LinkToChat(self.itemId)
end

local function actionRoom(raid)
    if not raid then return 4 end
    local reserving = UI.HeldReserves and #select(3, reserveInfo(raid)) > 0
    return STAR_ROOM + (reserving and (RESERVE_WIDTH + 4) or 0)
end

local function starButton(parent)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(16, 16)
    b.tex = b:CreateTexture(nil, "ARTWORK")
    b.tex:SetAllPoints()
    b.tex:SetTexture(STAR)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    function b:SetOn(on)
        self.on = on and true or false
        self.tex:SetDesaturated(not self.on)
        self.tex:SetAlpha(self.on and 1 or 0.35)
    end
    b:SetScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:SetText(self.on and "On the wishlist" or "Wishlist")
        if self.on then GameTooltip:AddLine("Click to take off", 1, 1, 1) end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:SetOn(false)
    return b
end

local function foldBody(column)
    local body = CreateFrame("Frame", nil, column)
    body:SetPoint("TOPLEFT")
    body:SetPoint("BOTTOMRIGHT", -16, 0)
    return body
end

local function foldKey(instance, bossName) return "journal." .. instance .. "." .. bossName end

local function isFolded(instance, bossName)
    local folds = char().folds
    return folds ~= nil and folds[foldKey(instance, bossName)] == true
end

local function setFolded(instance, bossName, on)
    char().folds = char().folds or {}
    char().folds[foldKey(instance, bossName)] = on or nil
end

local function listButton(parent, height)
    local b = CreateFrame("Button", nil, parent)
    b:SetHeight(height)
    b.sel = b:CreateTexture(nil, "BACKGROUND")
    b.sel:SetAllPoints()
    UI.Shade(b.sel, "selected")
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    UI.Shade(hl, "hover")
    return b
end

function UI.BuildJournal(parent)
    local view = CreateFrame("Frame", nil, parent)
    view:SetAllPoints()
    view.query = ""
    view.ghostJournal = true
    local picked = char().journal or (J().Instances()[1] or {}).name
    local boss
    local here = J().Current()
    if here then picked = here end

    local side = CreateFrame("Frame", nil, view)
    side:SetPoint("TOPLEFT")
    side:SetPoint("BOTTOMLEFT")
    side:SetWidth(INSTANCE_WIDTH)
    local sideBg = side:CreateTexture(nil, "BACKGROUND")
    sideBg:SetAllPoints()
    UI.Shade(sideBg, "well")
    local sideBody = foldBody(side)
    local sideScroll = UI:Scroll(sideBody, INSTANCE_WIDTH - 16)
    sideScroll:SetPoint("TOPLEFT")
    sideScroll:SetPoint("BOTTOMRIGHT")
    sideScroll:EdgeToEdge(20, 0)
    local list = sideScroll.content
    view.instanceButtons = {}
    local y = 0
    local function bar(title)
        local b = UI:SectionBar(list, title)
        b:SetPoint("TOPLEFT", 0, -y)
        b:SetPoint("RIGHT")
        y = y + 26
        return b
    end
    local raids, dungeons = {}, {}
    for _, inst in ipairs(J().Instances()) do
        if inst.kind == "raid" then raids[#raids + 1] = inst else dungeons[#dungeons + 1] = inst end
    end
    local function instanceButtons(group)
        for _, inst in ipairs(group) do
            local b = listButton(list, 38)
            b:SetPoint("TOPLEFT", 0, -y)
            b:SetPoint("RIGHT")
            y = y + 40
            b.art = b:CreateTexture(nil, "BACKGROUND", nil, -2)
            b.art:SetAllPoints()
            b.art:SetAlpha(0.75)
            b.fade = b:CreateTexture(nil, "BACKGROUND", nil, -1)
            b.fade:SetAllPoints()
            UI.ArtFade(b.fade)
            local thumb, region
            if ns.Art then thumb, region = ns.Art.Thumb(inst.name) end
            b.fade:SetShown(UI.CoverArt(b.art, thumb, region, 0.4))
            b.name = UI:Text(b, "GameFontNormal", inst.name)
            b.name:SetPoint("TOPLEFT", 8, -5)
            b.name:SetPoint("RIGHT", -4, 0)
            b.name:SetJustifyH("LEFT")
            b.name:SetWordWrap(false)
            b.sub = UI:Text(b, "GameFontDisableSmall")
            b.sub:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -3)
            b.inst = inst
            b:SetScript("OnClick", function() view:Open(inst.name) end)
            view.instanceButtons[#view.instanceButtons + 1] = b
        end
    end
    bar("Raids")
    instanceButtons(raids)
    y = y + 8
    bar("Dungeons")
    instanceButtons(dungeons)
    if #dungeons == 0 then
        local none = UI:Text(list, "GameFontDisableSmall", "None listed yet")
        none:SetPoint("TOPLEFT", 8, -y - 2)
        y = y + 20
    end
    sideScroll:Fit(y)
    UI:FoldColumn(side, { key = "loot.journal", label = "Instances", width = INSTANCE_WIDTH, resizable = true,
        min = 130, max = 300, hide = { sideBody } })

    local bosses = CreateFrame("Frame", nil, view)
    bosses:SetPoint("TOPLEFT", side, "TOPRIGHT", 10, 0)
    bosses:SetPoint("BOTTOMLEFT", side, "BOTTOMRIGHT", 10, 0)
    bosses:SetWidth(BOSS_WIDTH)
    local bossBg = bosses:CreateTexture(nil, "BACKGROUND")
    bossBg:SetAllPoints()
    UI.Shade(bossBg, "well")
    local bossBody = foldBody(bosses)
    local bossBar = UI:SectionBar(bossBody, "Bosses")
    bossBar:SetPoint("TOPLEFT")
    bossBar:SetPoint("TOPRIGHT")
    local bossScroll = UI:Scroll(bossBody, BOSS_WIDTH - 16)
    bossScroll:SetPoint("TOPLEFT", bossBar, "BOTTOMLEFT", 0, -4)
    bossScroll:SetPoint("BOTTOMRIGHT")
    bossScroll:EdgeToEdge(20, 0)
    UI:FoldColumn(bosses, { key = "loot.journal.bosses", label = "Bosses", width = BOSS_WIDTH,
        resizable = true, min = 140, max = 320, hide = { bossBody } })
    view.bossButtons = {}
    local function bossButton(i)
        local b = view.bossButtons[i]
        if b then return b end
        b = listButton(bossScroll.content, ROW_HEIGHT)
        b:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
        b:SetPoint("RIGHT")
        b.count = UI:Text(b, "GameFontDisableSmall")
        b.count:SetPoint("RIGHT", -8, 0)
        b.name = UI:Text(b, "GameFontHighlight")
        b.name:SetPoint("LEFT", 8, 0)
        b.name:SetPoint("RIGHT", b.count, "LEFT", -6, 0)
        b.name:SetJustifyH("LEFT")
        b.name:SetWordWrap(false)
        view.bossButtons[i] = b
        return b
    end

    local main = CreateFrame("Frame", nil, view)
    main:SetPoint("TOPLEFT", bosses, "TOPRIGHT", 10, 0)
    main:SetPoint("BOTTOMRIGHT")
    view.banner = main:CreateTexture(nil, "BACKGROUND", nil, -2)
    view.banner:SetPoint("TOPLEFT")
    view.banner:SetPoint("TOPRIGHT")
    view.banner:SetHeight(44)
    view.banner:SetAlpha(0.8)
    view.bannerFade = main:CreateTexture(nil, "BACKGROUND", nil, -1)
    view.bannerFade:SetAllPoints(view.banner)
    UI.ArtFade(view.bannerFade)
    view.bannerFade:Hide()
    view.banner:Hide()
    view.title = UI:Text(main, "GameFontNormalLarge")
    view.title:SetPoint("TOPLEFT", 4, -4)
    view.here = UI:Text(main, "GameFontHighlight")
    view.here:SetPoint("LEFT", view.title, "RIGHT", 10, 0)
    view.sub = UI:Text(main, "GameFontHighlightSmall")
    view.sub:SetPoint("TOPLEFT", view.title, "BOTTOMLEFT", 0, -4)
    view.sub:SetPoint("RIGHT", -100, 0)
    view.sub:SetJustifyH("LEFT")
    view.foldAll = UI:FlatButton(main, "Fold all", 80)
    view.foldAll:SetPoint("TOPRIGHT", -4, -14)
    view.team = UI:Dropdown(main, 160, function() return UI.StrategyTeams(view.size) end, function(id)
        UI.SetStrategyTeam(id)
        view:Refresh()
    end)
    view.team:SetPoint("TOPRIGHT", -4, -14)
    view.teamLabel = UI:Text(main, "GameFontNormal", "Plans for")
    view.teamLabel:SetPoint("RIGHT", view.team, "LEFT", -8, 0)
    local head = CreateFrame("Frame", nil, main)
    head:SetPoint("TOPLEFT", 0, -46)
    head:SetPoint("TOPRIGHT", 0, -46)
    head:SetHeight(20)
    local headBg = head:CreateTexture(nil, "BACKGROUND")
    headBg:SetAllPoints()
    UI.Paint(headBg, "th")
    local hItem = UI:Text(head, "GameFontNormal", "Item")
    hItem:SetPoint("LEFT", 8, 0)
    view.hSlot = UI:Text(head, "GameFontNormal", "Slot")
    view.hType = UI:Text(head, "GameFontNormal", "Type")
    view.hDrops = UI:Text(head, "GameFontNormal", "Drops")
    view.hDrops:SetWidth(DROPS_WIDTH - 4)
    view.hDrops:SetJustifyH("CENTER")
    local dropsTip = CreateFrame("Frame", nil, head)
    dropsTip:SetAllPoints(view.hDrops)
    dropsTip:EnableMouse(true)
    dropsTip:SetScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:SetText("Drops")
        GameTooltip:AddLine("Times it dropped for the guild", 1, 1, 1)
        GameTooltip:Show()
    end)
    dropsTip:SetScript("OnLeave", GameTooltip_Hide)
    view.only = {}
    local function filterButton(label, field, col)
        local b = CreateFrame("Button", nil, head)
        b:SetPoint("TOPLEFT", label, "TOPLEFT", -4, 2)
        b:SetPoint("BOTTOM", head, "BOTTOM")
        b:SetWidth(col - 4)
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        UI.Shade(hl, "hover")
        b:SetScript("OnClick", function(self)
            local items = { { "All", function()
                view.only[field] = nil
                view:Refresh()
            end, checked = view.only[field] == nil } }
            for _, v in ipairs(view.values and view.values[field] or {}) do
                items[#items + 1] = { v, function()
                    view.only[field] = v
                    view:Refresh()
                end, checked = view.only[field] == v }
            end
            UI:Menu(self, items)
        end)
        return b
    end
    view.slotFilter = filterButton(view.hSlot, "slot", SLOT_WIDTH)
    view.typeFilter = filterButton(view.hType, "type", TYPE_WIDTH)
    local scroll = UI:Scroll(main, 400)
    scroll:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -2)
    scroll:SetPoint("BOTTOMRIGHT")
    scroll:EdgeToEdge(20, 0)
    view.scroll = scroll
    view.rows = {}
    view.cards = {}
    local pageHead = CreateFrame("Frame", nil, scroll.content)
    pageHead:SetHeight(20)
    local pageHeadBg = pageHead:CreateTexture(nil, "BACKGROUND")
    pageHeadBg:SetAllPoints()
    UI.Paint(pageHeadBg, "th")
    local pageItem = UI:Text(pageHead, "GameFontNormal", "Item")
    pageItem:SetPoint("LEFT", 8, 0)
    pageHead.labels = { pageHead, UI:Text(pageHead, "GameFontNormal", "Slot"),
        UI:Text(pageHead, "GameFontNormal", "Type"), UI:Text(pageHead, "GameFontNormal", "Drops") }
    pageHead.labels[4]:SetWidth(DROPS_WIDTH - 4)
    pageHead.labels[4]:SetJustifyH("CENTER")
    pageHead:Hide()
    local function card(i)
        local c = view.cards[i]
        if not c then
            c = UI:BossCard(scroll.content)
            view.cards[i] = c
        end
        c:Show()
        return c
    end
    ns:On("GET_ITEM_INFO_RECEIVED", function() view.searched = nil end)
    view.empty = UI:Text(main, "GameFontDisableLarge")
    view.empty:SetPoint("CENTER", scroll, "CENTER")

    view.planBar = UI:SectionBar(scroll.content, "Strategy & Assignments")
    view.planBar:SetPoint("RIGHT")
    view.planNone = UI:Text(scroll.content, "GameFontDisable",
        "Plans show for the teams this character raids with or fills in for")
    view.panels = {}
    local function planPanel(key)
        local p = view.panels[key]
        if not p then
            p = UI.NewStrategyPanel(scroll.content, function() view:Refresh() end)
            view.panels[key] = p
        end
        return p
    end

    local function row(i)
        local r = view.rows[i]
        if r then return r end
        r = CreateFrame("Button", nil, scroll.content)
        r:SetHeight(ROW_HEIGHT)
        r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
        r:SetPoint("RIGHT")
        r.stripe = r:CreateTexture(nil, "BACKGROUND")
        r.stripe:SetAllPoints()
        UI.Shade(r.stripe, "stripe")
        r.head = r:CreateTexture(nil, "BACKGROUND")
        r.head:SetAllPoints()
        UI.Paint(r.head, "bar")
        r.hl = r:CreateTexture(nil, "HIGHLIGHT")
        r.hl:SetAllPoints()
        UI.Shade(r.hl, "hover")
        UI.RowFill(r.head)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(18, 18)
        r.icon:SetPoint("LEFT", 6, 0)
        r.box = r:CreateTexture(nil, "ARTWORK")
        r.box:SetSize(14, 14)
        r.box:SetPoint("LEFT", 6, 0)
        r.want = starButton(r)
        r.want:SetPoint("RIGHT", -6, 0)
        r.reserve = UI:FlatButton(r, "Reserve", RESERVE_WIDTH)
        UI.ButtonStyle(r.reserve, nil)
        r.reserve:SetHeight(18)
        r.reserve:SetPoint("RIGHT", -STAR_ROOM, 0)
        r.plan = CreateFrame("Button", nil, r)
        r.plan:SetHeight(ROW_HEIGHT)
        r.plan.label = UI:Text(r.plan, "GameFontHighlightSmall")
        r.plan.label:SetPoint("LEFT")
        r.plan:SetScript("OnEnter", function(self) self.label:SetAlpha(0.7) end)
        r.plan:SetScript("OnLeave", function(self) self.label:SetAlpha(1) end)
        r.typeText = UI:Text(r, "GameFontDisable")
        r.typeText:SetJustifyH("LEFT")
        r.typeText:SetWordWrap(false)
        r.slot = UI:Text(r, "GameFontDisable")
        r.slot:SetJustifyH("LEFT")
        r.slot:SetWordWrap(false)
        r.drops = UI:Text(r, "GameFontHighlight")
        r.drops:SetJustifyH("CENTER")
        r.drops:SetWordWrap(false)
        r.text = UI:Text(r, "GameFontHighlight")
        r.text:SetJustifyH("LEFT")
        r.text:SetWordWrap(false)
        UI.ItemHover(r, showTip, r.icon, r.text)
        UI:ApplyFonts(r)
        view.rows[i] = r
        return r
    end

    local function placeColumns(r, raid)
        local right = actionRoom(raid)
        r.drops:ClearAllPoints()
        r.drops:SetPoint("RIGHT", -right, 0)
        r.drops:SetWidth(DROPS_WIDTH - 4)
        r.typeText:ClearAllPoints()
        r.typeText:SetPoint("RIGHT", -(right + DROPS_WIDTH), 0)
        r.typeText:SetWidth(TYPE_WIDTH - 4)
        r.slot:ClearAllPoints()
        r.slot:SetPoint("RIGHT", -(right + DROPS_WIDTH + TYPE_WIDTH), 0)
        r.slot:SetWidth(SLOT_WIDTH - 4)
        r.text:ClearAllPoints()
        r.text:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
        r.text:SetPoint("RIGHT", -(right + DROPS_WIDTH + TYPE_WIDTH + SLOT_WIDTH), 0)
    end

    local function headingRow(n, text, count, folded, onFold)
        local h = row(n)
        h.head:Show()
        h.stripe:Hide()
        h.icon:Hide()
        h.want:Hide()
        h.reserve:Hide()
        h.slot:SetText("")
        h.typeText:SetText("")
        h.drops:SetText("")
        h.itemId = nil
        h.plan:Hide()
        h.box:SetShown(onFold ~= nil)
        h.box:SetTexture(folded and "Interface\\Buttons\\UI-PlusButton-Up"
            or "Interface\\Buttons\\UI-MinusButton-Up")
        h.text:ClearAllPoints()
        h.text:SetPoint("LEFT", onFold and 24 or 8, 0)
        h.text:SetPoint("RIGHT", -8, 0)
        h.text:SetText(UI.Hex("gold") .. text .. "|r" .. UI.Hex("dim") .. " (" .. count .. ")|r")
        h:SetScript("OnClick", onFold)
        h:Show()
        return h
    end

    local function planLink(h, team, raid, bossName)
        local key = UI.StrategyKey(raid, bossName)
        local has = UI.HasStrategy(team, key)
        if not has and not ns.Ledger:MayEditStrategy(team) then return end
        h.plan.label:SetText(has and (UI.Hex("gold") .. "Plan|r") or (UI.Hex("dim") .. "+ Plan|r"))
        h.plan:SetWidth((h.plan.label:GetStringWidth() or 30) + 4)
        h.plan:ClearAllPoints()
        h.plan:SetPoint("LEFT", h.text, "LEFT", math.ceil(h.text:GetStringWidth() or 0) + 10, 0)
        h.plan:SetScript("OnClick", function()
            local note = ns.Scratchpad:Plan(team, key, true)
            if note and UI.OpenNote then UI:OpenNote(note.id) end
        end)
        h.plan:Show()
    end

    local function itemRow(n, k, it, raid)
        local r = row(n)
        r.head:Hide()
        r.box:Hide()
        r.plan:Hide()
        r:SetScript("OnClick", itemClick)
        r.stripe:SetShown(k % 2 == 0)
        local text, icon, slot, itemType = itemParts(it)
        r.itemId = it.id
        r.icon:SetTexture(icon)
        r.icon:Show()
        r.text:SetText(text .. (it.unconfirmed and (UI.Hex("dim") .. " · unconfirmed|r") or ""))
        r.slot:SetText(slot)
        r.typeText:SetText(itemType)
        local dropped = ns.Loot and ns.Loot:DropCount(it.id) or 0
        r.drops:SetText(dropped > 0 and tostring(dropped) or "")
        local wish = raid ~= nil
        placeColumns(r, raid)
        r.want:SetShown(wish)
        if wish then
            r.want:SetOn(UI.Wished and UI.Wished(raid, it.id) ~= nil)
            r.want:SetScript("OnClick", function()
                UI.ToggleWish(raid, it.id)
                view:Refresh()
            end)
        end
        local mine, allowed, nights = {}, 0, {}
        if wish then mine, allowed, nights = reserveInfo(raid) end
        r.reserve:SetShown(#nights > 0)
        if #nights > 0 then
            local isHeld = false
            for _, id in ipairs(mine) do
                if id == it.id then isHeld = true end
            end
            r.reserve:SetOn(isHeld)
            r.reserve:SetEnabled(isHeld or #mine < allowed)
            r.reserve:SetScript("OnClick", function()
                UI.ToggleReserve(raid, it.id)
                view:Refresh()
                if UI.RefreshLootPage then UI.RefreshLootPage() end
            end)
        end
        r:Show()
    end

    local function isRaid(name)
        local inst = J().Find(name)
        return inst and inst.kind == "raid" and UI.ToggleWish and name or nil
    end

    function view:Open(name, keepBoss)
        if not name then return end
        picked = name
        char().journal = name
        if not keepBoss then boss = nil end
        self:Refresh()
    end

    function view:Picked() return picked, boss end

    function view:OpenBoss(name, bossName)
        picked, boss = name, bossName
        char().journal = name
        self:Refresh()
    end

    function view:SetQuery(text)
        self.query = text or ""
        self:Refresh()
    end

    function view:Refresh()
        held = {}
        here = J().Current()
        local shown = picked and J().Find(picked)
        self.size = shown and shown.kind == "raid" and shown.size or nil
        local team = UI.StrategyTeam(self.size)
        for _, b in ipairs(self.instanceButtons) do
            local inst = b.inst
            b.sel:SetShown(inst.name == picked and self.query == "")
            local parts = { inst.name == here and (UI.Good() .. "Here|r") or nil }
            if inst.size then parts[#parts + 1] = inst.size .. " players" end
            if inst.name ~= here then parts[#parts + 1] = #inst.bosses .. " bosses" end
            b.sub:SetText(table.concat(parts, " · "))
        end

        local groups, n, total = {}, 0, 0
        local searching = self.query ~= ""
        if searching then
            if not self.searched or self.searched.query ~= self.query then
                self.searched = { query = self.query, groups = J().Search(self.query, UI.ItemWords) }
            end
            groups = self.searched.groups
        elseif picked then
            for _, g in ipairs(J().Drops(picked)) do groups[#groups + 1] = { boss = g[1], items = g[2] } end
        end

        local bossList = {}
        if not searching and picked then
            local known = {}
            for _, g in ipairs(groups) do known[g.boss] = #g.items end
            local inst = J().Find(picked)
            local seen = {}
            for _, name in ipairs(inst and inst.bosses or {}) do
                bossList[#bossList + 1] = { name, known[name] or 0 }
                seen[name] = true
            end
            for _, g in ipairs(groups) do
                if not seen[g.boss] then bossList[#bossList + 1] = { g.boss, #g.items } end
            end
            table.insert(bossList, 1, { nil, 0 })
            for _, g in ipairs(groups) do bossList[1][2] = bossList[1][2] + #g.items end
        end
        for i, entry in ipairs(bossList) do
            local b = bossButton(i)
            b.name:SetText(entry[1] or "All bosses")
            local planned = entry[1] and isRaid(picked) and UI.HasStrategy(team, UI.StrategyKey(picked, entry[1]))
            b.count:SetText((planned and (UI.Hex("gold") .. "Plan|r  ") or "") ..
                (entry[2] > 0 and tostring(entry[2]) or ""))
            if entry[2] == 0 and entry[1] then UI.Tint(b.name, "dim") else UI.Tint(b.name, "body") end
            b.sel:SetShown(entry[1] == boss)
            b:SetScript("OnClick", function()
                boss = entry[1]
                view:Refresh()
            end)
            b:Show()
        end
        for i = #bossList + 1, #self.bossButtons do self.bossButtons[i]:Hide() end
        bossScroll:Fit(#bossList * ROW_HEIGHT)
        bossBar.right:SetText(searching and "" or tostring(math.max(0, #bossList - 1)))

        local raid = not searching and isRaid(picked) or nil
        local page = not searching and boss ~= nil and raid ~= nil
        local key = page and UI.StrategyKey(picked, boss)
        self.planBar:SetShown(page)
        self.planNone:SetShown(page and team == nil)
        for k, p in pairs(self.panels) do
            if k ~= key or not team then p:Hide() end
        end
        local values, seenValue = { slot = {}, type = {} }, { slot = {}, type = {} }
        local only = self.only
        local filtered = {}
        for _, g in ipairs(groups) do
            local keep = {}
            for _, it in ipairs(g.items) do
                local _, _, slot, itemType = itemParts(it)
                for field, v in pairs({ slot = slot, type = itemType }) do
                    if v ~= "" and not seenValue[field][v] then
                        seenValue[field][v] = true
                        values[field][#values[field] + 1] = v
                    end
                end
                if (not only.slot or only.slot == slot) and (not only.type or only.type == itemType) then
                    keep[#keep + 1] = it
                end
            end
            if #keep > 0 or not (only.slot or only.type) then
                filtered[#filtered + 1] = { boss = g.boss, instance = g.instance, items = keep }
            end
        end
        table.sort(values.slot)
        table.sort(values.type)
        self.values = values
        self.hSlot:SetText(only.slot and (UI.Hex("body") .. only.slot .. "|r") or "Slot")
        self.hType:SetText(only.type and (UI.Hex("body") .. only.type .. "|r") or "Type")
        groups = filtered
        local folding, allFolded = not searching and boss == nil and #groups > 0, true
        local cut = 0
        local sections = {}
        local cardsUsed = 0
        for _, g in ipairs(groups) do
            if (searching and n < SEARCH_ROWS) or (not searching and (boss == nil or g.boss == boss)) then
                local folded = folding and isFolded(picked, g.boss)
                if not folded then allFolded = false end
                n = n + 1
                local h = headingRow(n, page and "Loot" or searching and (g.boss .. " · " .. g.instance) or g.boss,
                    #g.items, folded,
                    folding and function()
                        setFolded(picked, g.boss, not folded)
                        view:Refresh()
                    end or nil)
                if folding and team and raid then planLink(h, team, picked, g.boss) end
                total = total + #g.items
                local section = { head = n, first = n + 1, last = n }
                for k, it in ipairs(folded and {} or g.items) do
                    if searching and n >= SEARCH_ROWS then
                        cut = cut + 1
                    else
                        n = n + 1
                        itemRow(n, k, it, searching and isRaid(g.instance) or raid)
                    end
                end
                section.last = n
                if not searching and not folded and picked then
                    cardsUsed = cardsUsed + 1
                    section.card = card(cardsUsed)
                    section.card:Fill(picked, g.boss ~= "Trash" and g.boss ~= "Boss unknown" and g.boss or nil,
                        (g.boss == "Trash" or g.boss == "Boss unknown") and picked or page and boss or g.boss)
                end
                sections[#sections + 1] = section
            elseif searching then
                cut = cut + #g.items
            end
        end
        if cut > 0 then
            n = n + 1
            headingRow(n, "More matches · a longer search narrows them", cut)
            sections[#sections + 1] = { head = n, first = n + 1, last = n }
        end
        for i = cardsUsed + 1, #self.cards do self.cards[i]:Hide() end
        self.foldAll:SetShown(folding)
        self.foldAll:SetText(allFolded and "Open all" or "Fold all")
        self.foldAll:SetScript("OnClick", function()
            for _, g in ipairs(groups) do setFolded(picked, g.boss, not allFolded) end
            view:Refresh()
        end)
        for i = n + 1, #self.rows do self.rows[i]:Hide() end
        local top = 0
        if page then
            if n == 0 then
                n = 1
                headingRow(n, "Loot", 0)
                sections[1] = { head = 1, first = 2, last = 1 }
            end
            top = 6
            self.planBar:SetPoint("TOPLEFT", 0, -top)
            top = top + 22 + 6
            if team then
                local p = planPanel(key)
                p:ClearAllPoints()
                p:SetPoint("TOPLEFT", 6, -top)
                p:SetPoint("RIGHT", scroll.content, "RIGHT", -6, 0)
                local h = p:Fill(team, key, boss)
                p:SetHeight(h)
                p:Show()
                top = top + h + 12
            else
                self.planNone:SetPoint("TOPLEFT", 8, -top)
                top = top + 30
            end
        end
        head:SetShown(not page)
        scroll:ClearAllPoints()
        scroll:SetPoint("TOPLEFT", main, "TOPLEFT", 0, page and -46 or -68)
        scroll:SetPoint("BOTTOMRIGHT")
        self.team:SetShown(page and team ~= nil)
        self.teamLabel:SetShown(page and team ~= nil)
        if page and team then self.team:SetValue(team) end
        self.sub:SetPoint("RIGHT", page and -260 or -100, 0)
        local room = actionRoom(raid)
        if searching then
            for _, g in ipairs(groups) do room = math.max(room, actionRoom(isRaid(g.instance))) end
        end
        self.layout = { top = top, room = room, sections = sections, page = page, cards = cardsUsed > 0 }
        self:Place()

        if searching then
            local places = {}
            for _, g in ipairs(groups) do places[g.instance] = true end
            local count = 0
            for _ in pairs(places) do count = count + 1 end
            self.title:SetText("Search")
            self.here:SetText("")
            self.sub:SetText(total .. " drops in " .. count .. (count == 1 and " instance" or " instances"))
        else
            local inst = J().Find(picked)
            self.title:SetText(boss or picked or "")
            self.here:SetText(picked == here and (UI.Good() .. "Here|r") or "")
            if boss then
                self.sub:SetText((picked or "") .. (inst and inst.size and (" · " .. inst.size .. " players") or "") ..
                    " · " .. total .. (total == 1 and " drop" or " drops"))
            else
                self.sub:SetText(inst and ((inst.size and (inst.size .. " players · ") or "") .. #inst.bosses ..
                    " bosses · " .. total .. " drops known") or "")
            end
        end
        self.empty:SetShown(n == 0)
        self.empty:SetText(searching and "No matches" or "No drops known yet")
        self:ShowArt(not searching and picked or nil, not searching and boss or nil)
    end

    local function band(r, full)
        for _, tex in ipairs({ r.stripe, r.hl }) do
            if full then
                UI.RowFill(tex)
            else
                tex:ClearAllPoints()
                tex:SetAllPoints()
            end
        end
    end

    function view:Place()
        local L = self.layout
        if not L then return end
        local width = scroll.content:GetWidth() or 0
        if width < 10 then width = 600 end
        local listW = 30 + ITEM_MIN + SLOT_WIDTH + TYPE_WIDTH + DROPS_WIDTH + L.room
        local spare = width - listW - GAP
        local withCards = L.cards and spare >= CARD_MIN_W
        if withCards then
            local grow = math.min(ITEM_WIDTH - ITEM_MIN, spare - CARD_MIN_W)
            spare = spare - grow
            if spare > CARD_MAX_W then grow = grow + math.min(ITEM_MAX - ITEM_WIDTH, spare - CARD_MAX_W) end
            listW = listW + grow
        end
        local listRight = withCards and listW or width
        self.withCards = withCards
        local bottom = L.top
        for _, sec in ipairs(L.sections) do
            local h = self.rows[sec.head]
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", 0, -bottom)
            h:SetWidth(width)
            band(h, true)
            bottom = bottom + ROW_HEIGHT
            if L.page then
                pageHead:ClearAllPoints()
                pageHead:SetPoint("TOPLEFT", 0, -bottom)
                pageHead:SetWidth(listRight)
                pageHead:Show()
                bottom = bottom + 20
            end
            local top = bottom
            for i = sec.first, sec.last do
                local r = self.rows[i]
                r:ClearAllPoints()
                r:SetPoint("TOPLEFT", 0, -bottom)
                r:SetWidth(listRight)
                band(r, not withCards)
                bottom = bottom + ROW_HEIGHT
            end
            local c = sec.card
            if c and withCards then
                local cap = math.max(CARD_MIN_H, math.min(CARD_MAX_H, (width - listRight - GAP) * 1.2))
                local tall = math.max(CARD_MIN_H, math.min(bottom - top, cap))
                if L.page then tall = math.max(tall, math.min(CARD_MAX_H, bottom - top)) end
                c:ClearAllPoints()
                c:SetPoint("TOPLEFT", listRight + GAP, -top)
                c:SetPoint("RIGHT", scroll.content, "RIGHT")
                c:SetHeight(tall)
                c:Show()
                c:Settle()
                sec.cardTop, sec.cardHeight = top, tall
                bottom = math.max(bottom, top + tall)
            elseif c then
                c:Hide()
                sec.cardTop = nil
            end
        end
        if not L.page then pageHead:Hide() end
        local room = L.room
        for _, set in ipairs({ { head, self.hSlot, self.hType, self.hDrops }, pageHead.labels }) do
            local function put(label, offset)
                label:ClearAllPoints()
                label:SetPoint("LEFT", set[1], "LEFT", listRight - offset + 4, 0)
            end
            put(set[4], room + DROPS_WIDTH)
            put(set[3], room + DROPS_WIDTH + TYPE_WIDTH)
            put(set[2], room + DROPS_WIDTH + TYPE_WIDTH + SLOT_WIDTH)
        end
        scroll:Fit(bottom)
        self:Live()
    end

    function view:Live()
        local L = self.layout
        if not L then return end
        local top = scroll:GetVerticalScroll() or 0
        local tall = scroll:GetHeight() or 0
        if tall <= 0 then tall = 600 end
        local wanted = {}
        for _, sec in ipairs(L.sections) do
            local c = sec.card
            if c and sec.cardTop and c:IsShown() then
                if sec.cardTop >= top - 1 and sec.cardTop + sec.cardHeight <= top + tall + 1 then
                    wanted[#wanted + 1] = c
                else
                    c:Detach()
                end
            end
        end
        for _, c in ipairs(wanted) do c:Attach() end
    end

    scroll:HookScript("OnVerticalScroll", function() view:Live() end)
    local placing = false
    local function replace()
        if placing or not view.layout then return end
        placing = true
        C_Timer.After(0, function()
            placing = false
            if view:IsVisible() then view:Place() end
        end)
    end
    scroll:HookScript("OnSizeChanged", replace)
    local lastWidth
    scroll.content:HookScript("OnSizeChanged", function(_, w)
        if w ~= lastWidth then
            lastWidth = w
            replace()
        end
    end)

    function view:ShowArt(name)
        local banner, region
        if name and ns.Art then banner, region = ns.Art.Banner(name) end
        local shown = UI.CoverArt(self.banner, banner, region, 0.4)
        self.bannerFade:SetShown(shown)
        self.title:ClearAllPoints()
        self.title:SetPoint("TOPLEFT", 4, -4)
    end

    local last = here
    local function moved()
        local now = J().Current()
        if now ~= last then
            last = now
            if now then
                picked, boss = now, nil
                char().journal = now
            end
        end
        if view:IsVisible() then view:Refresh() end
    end
    ns:On("PLAYER_ENTERING_WORLD", moved)
    ns:On("ZONE_CHANGED_NEW_AREA", moved)
    view:HookScript("OnShow", moved)
    ns.RegisterCallback(view, "SCRATCH_CHANGED", function()
        if view:IsVisible() then view:Refresh() end
    end)
    UI:ApplyFonts(view)
    return view
end
