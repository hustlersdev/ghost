local ADDON, ns = ...
local UI = ns.UI

local ROW_HEIGHT = 22
local SEARCH_ROWS = 200
local INSTANCE_WIDTH = 180
local BOSS_WIDTH = 206
local SLOT_WIDTH = 86
local TYPE_WIDTH = 120
local DROPS_WIDTH = 56
local ITEM_MIN = 150
local ITEM_MAX = 330
local GAP = 10
local VIEWER_MIN = 200
local VIEWER_NARROW = 180
local STRIP = 16
local PLAN_STRIP = 15
local TOP = 54
local PLAN_KEY = "loot.journal.plan"
local PLAN_BAR = 22
local PLAN_MIN = 60
local PLAN_FOLD = 36
local LIST_KEEP = 110
local STAR = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1"
local STAR_ROOM = 58
local RESERVE_WIDTH = 72
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

local function J() return ns.Journal end

local function char()
    ns.char = ns.char or {}
    return ns.char
end

local partsOf = {}
function UI.QualityName(id, text, guess)
    local cache
    if ns.db then
        ns.db.itemQuality = ns.db.itemQuality or {}
        cache = ns.db.itemQuality
    end
    local _, _, quality = ns.GetItemInfo(id)
    if quality and cache then
        cache[id] = quality
    elseif cache then
        quality = cache[id] or guess
    end
    local c = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    if not c then return UI.Hex("body") .. text .. "|r" end
    return string.format("|cff%02x%02x%02x", c.r * 255, c.g * 255, c.b * 255) .. text .. "|r"
end

local guessQuality = 4

local STANDING = { Neutral = 3, Friendly = 4, Honored = 5, Revered = 6, Exalted = 7 }

local TOKEN_SLOTS = { head = "INVTYPE_HEAD", shoulder = "INVTYPE_SHOULDER", chest = "INVTYPE_CHEST",
    hands = "INVTYPE_HAND", legs = "INVTYPE_LEGS", feet = "INVTYPE_FEET" }
local function tokenSlot(id) return _G[TOKEN_SLOTS[ns.TIER_TOKENS[id][1]]] or "" end

local function sortValue(it, key)
    if key == "drops" and it.need then return STANDING[it.need] or tonumber(it.need) or 0 end
    if key == "drops" then return ns.Loot and ns.Loot:DropCount(it.id) or 0 end
    local name, _, _, _, _, _, subType, _, equipLoc = ns.GetItemInfo(it.id)
    if ns.TIER_TOKENS[it.id] then
        if key == "slot" then return tokenSlot(it.id) end
        if key == "type" then return "Tier token" end
    end
    if key == "slot" then return type(equipLoc) == "string" and equipLoc ~= "" and _G[equipLoc] or "" end
    if key == "type" then return subType or "" end
    return string.lower(name or it.name or ns.RaidItemName(it.id) or "")
end

local function sortItems(list, sort)
    if not sort.key then return end
    local keyed = {}
    for i, it in ipairs(list) do keyed[i] = { it = it, v = sortValue(it, sort.key), i = i } end
    table.sort(keyed, function(a, b)
        if a.v == b.v then return a.i < b.i end
        if a.v == "" or b.v == "" then return b.v == "" end
        if sort.desc then return a.v > b.v end
        return a.v < b.v
    end)
    for i, k in ipairs(keyed) do list[i] = k.it end
end

local function itemParts(it)
    local hit = partsOf[it.id]
    if hit then return hit[1], hit[2], hit[3], hit[4] end
    local name, link, _, _, _, _, subType, _, equipLoc, icon = ns.GetItemInfo(it.id)
    if not icon and ns.GetItemIcon then icon = ns.GetItemIcon(it.id) end
    local slot = type(equipLoc) == "string" and equipLoc ~= "" and _G[equipLoc] or ""
    if ns.TIER_TOKENS[it.id] then slot, subType = tokenSlot(it.id), "Tier token" end
    local text = link
    if not text then
        local plain = name or it.name or ns.RaidItemName(it.id) or ("Item " .. it.id)
        text = UI.QualityName(it.id, "[" .. plain .. "]", guessQuality)
    elseif ns.db then
        UI.QualityName(it.id, "")
    end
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

local wordsOf = {}

function UI.ItemWords(id)
    local hit = wordsOf[id]
    if hit then return hit end
    local name, _, _, _, _, class, subType, _, equipLoc = ns.GetItemInfo(id)
    local slot = type(equipLoc) == "string" and equipLoc ~= "" and _G[equipLoc] or ""
    local words = table.concat({ name or "", class or "", subType or "", slot }, " ")
    if name then wordsOf[id] = words end
    return words
end

local function showTip(self)
    if not self.itemId then return end
    ns.TipOwner(self)
    GameTooltip:SetHyperlink("item:" .. self.itemId)
    if self.token then
        GameTooltip:AddLine(self.tokenOpen and "Click to hide the pieces" or "Click to see what it turns into", 1, 1, 1)
    end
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

local OPEN_FIRST = { "loot.journal", "loot.journal.bosses", "journal.raids", "journal.dungeons" }

local function openFirstTime()
    ns.char = ns.char or {}
    ns.char.folds = ns.char.folds or {}
    ns.char.foldsSeeded = ns.char.foldsSeeded or {}
    for _, key in ipairs(OPEN_FIRST) do
        if not ns.char.foldsSeeded[key] then
            ns.char.foldsSeeded[key] = true
            ns.char.folds[key] = nil
        end
    end
end

function UI.BuildJournal(parent)
    openFirstTime()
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
    sideScroll:EdgeToEdge(0, 0)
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
    local list = sideScroll.content
    view.instanceButtons = {}
    local raids, dungeons, misc = {}, {}, {}
    for _, inst in ipairs(J().Instances()) do
        if inst.kind == "raid" then
            raids[#raids + 1] = inst
        elseif inst.kind == "misc" then
            misc[#misc + 1] = inst
        else
            dungeons[#dungeons + 1] = inst
        end
    end
    local function instanceButton(inst)
        local b = listButton(list, 38)
        b.art = b:CreateTexture(nil, "BACKGROUND", nil, -2)
        b.art:SetAllPoints()
        b.art:SetAlpha(0.75)
        b.fade = b:CreateTexture(nil, "BACKGROUND", nil, -1)
        b.fade:SetAllPoints()
        UI.ArtFade(b.fade)
        local thumb, region
        if ns.Art then thumb, region = ns.Art.Thumb(inst.name) end
        b.fade:SetShown(UI.CoverArt(b.art, thumb, region, 0.4))
        b.name = UI:Text(b, "GameFontNormal", ns.PlaceLabel(inst.name))
        b.name:SetPoint("TOPLEFT", 8, -5)
        b.name:SetJustifyH("LEFT")
        b.name:SetWordWrap(false)
        b.size = UI:Text(b, "GameFontNormal", inst.size and ("(" .. inst.size .. ")") or "")
        b.size:SetPoint("LEFT", b.name, "RIGHT", 4, 0)
        local function fitName()
            local full = b.name.GetUnboundedStringWidth and b.name:GetUnboundedStringWidth()
                or b.name:GetStringWidth() or 0
            local room = (b:GetWidth() or 0) - 16 - (b.size:GetStringWidth() or 0)
            b.name:SetWidth(math.max(1, math.min(full, room)))
        end
        b:HookScript("OnSizeChanged", fitName)
        fitName()
        b.sub = UI:Text(b, "GameFontDisableSmall")
        b.sub:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -3)
        b.inst = inst
        b:SetScript("OnClick", function() view:Open(inst.name) end)
        view.instanceButtons[#view.instanceButtons + 1] = b
        return b
    end
    local placeSide
    local sideGroups = {}
    for _, g in ipairs({ { "Raids", "journal.raids", raids }, { "Dungeons", "journal.dungeons", dungeons },
        { "Misc", "journal.misc", misc } }) do
        local group = { bar = UI.SubBar(UI:SectionBar(list, g[1], g[2], function() placeSide() end)), buttons = {},
            total = #g[3] }
        group.bar.right:SetText(#g[3] > 0 and tostring(#g[3]) or "")
        for _, inst in ipairs(g[3]) do group.buttons[#group.buttons + 1] = instanceButton(inst) end
        if #g[3] == 0 then
            group.none = UI:Text(list, "GameFontDisableSmall", "None listed yet")
        end
        sideGroups[#sideGroups + 1] = group
    end
    view.sideBars = { sideGroups[1].bar, sideGroups[2].bar, sideGroups[3].bar }
    placeSide = function()
        local y = 0
        for i, group in ipairs(sideGroups) do
            if i > 1 then y = y + 8 end
            group.bar:ClearAllPoints()
            group.bar:SetPoint("TOPLEFT", 0, -y)
            group.bar:SetPoint("RIGHT")
            y = y + 26
            local open = not group.bar:IsFolded()
            local match, count = view.sideMatch, 0
            for _, b in ipairs(group.buttons) do
                local hit = not match or match[b.inst.name] ~= nil
                if hit then count = count + 1 end
                b:SetShown(open and hit)
                if open and hit then
                    b:ClearAllPoints()
                    b:SetPoint("TOPLEFT", 0, -y)
                    b:SetPoint("RIGHT")
                    y = y + 40
                end
            end
            group.bar.right:SetText(match and tostring(count) or (group.total > 0 and tostring(group.total) or ""))
            if group.none then
                group.none:SetShown(open and not match)
                group.none:ClearAllPoints()
                group.none:SetPoint("TOPLEFT", 8, -y - 2)
                if open then y = y + 20 end
            end
        end
        sideScroll:Fit(y)
    end
    placeSide()
    view.sideFold = UI:FoldColumn(side, { key = "loot.journal", label = "Instances", width = INSTANCE_WIDTH,
        resizable = true, min = 130, max = 300, hide = { sideBody } })

    local bosses = CreateFrame("Frame", nil, view)
    bosses:SetPoint("TOPLEFT", side, "TOPRIGHT", 10, 0)
    bosses:SetPoint("BOTTOMLEFT", side, "BOTTOMRIGHT", 10, 0)
    bosses:SetWidth(BOSS_WIDTH)
    local bossBg = bosses:CreateTexture(nil, "BACKGROUND")
    bossBg:SetAllPoints()
    UI.Shade(bossBg, "well")
    local bossBody = foldBody(bosses)
    local bossBar = UI.SubBar(UI:SectionBar(bossBody, "Bosses"))
    bossBar:SetPoint("TOPLEFT")
    bossBar:SetPoint("TOPRIGHT")
    local bossScroll = UI:Scroll(bossBody, BOSS_WIDTH - 16)
    bossScroll:SetPoint("TOPLEFT", bossBar, "BOTTOMLEFT", 0, -4)
    bossScroll:SetPoint("BOTTOMRIGHT")
    bossScroll:EdgeToEdge(20, 0)
    view.bossFold = UI:FoldColumn(bosses, { key = "loot.journal.bosses", label = "Bosses", width = BOSS_WIDTH,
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
    view.banner:SetHeight(TOP - 2)
    view.banner:SetAlpha(0.8)
    view.bannerFade = main:CreateTexture(nil, "BACKGROUND", nil, -1)
    view.bannerFade:SetAllPoints(view.banner)
    UI.ArtFade(view.bannerFade)
    view.bannerFade:Hide()
    view.banner:Hide()
    view.title = UI:Text(main, "GameFontNormalTitle")
    view.title:SetPoint("TOPLEFT", 8, -5)
    view.title:SetJustifyH("LEFT")
    view.title:SetWordWrap(false)
    view.here = UI:Text(main, "GameFontHighlight")
    view.here:SetPoint("LEFT", view.title, "RIGHT", 10, 0)
    view.sub = UI:Text(main, "GameFontHighlightSmall")
    view.sub:SetPoint("TOPLEFT", view.title, "BOTTOMLEFT", 0, -3)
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
    head:SetPoint("TOPLEFT", 0, -TOP)
    head:SetPoint("TOPRIGHT", 0, -TOP)
    head:SetHeight(20)
    local headBg = head:CreateTexture(nil, "BACKGROUND")
    headBg:SetAllPoints()
    UI.Paint(headBg, "th")
    local hItem = UI:Text(head, "GameFontNormal", "Item")
    hItem:SetPoint("LEFT", 8, 0)
    view.hSlot = UI:Text(head, "GameFontNormal", "Slot")
    view.hType = UI:Text(head, "GameFontNormal", "Type")
    view.hDrops = UI:Text(head, "GameFontNormal", "Drops")
    view.hDrops:SetWidth(DROPS_WIDTH - 8)
    view.hDrops:SetJustifyH("CENTER")
    view.only, view.sort, view.sortHeads = {}, {}, {}
    local function filterMenu(owner, field)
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
        UI:Menu(owner, items)
    end
    local function sortHead(host, label, key, col, field, tip)
        local b = CreateFrame("Button", nil, host)
        b:SetPoint("TOPLEFT", label, "TOPLEFT", -4, 2)
        b:SetPoint("BOTTOM", host, "BOTTOM")
        if key == "drops" then
            b:SetPoint("RIGHT", label, "RIGHT", 4, 0)
        else
            b:SetWidth(col - 4)
        end
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        UI.Shade(hl, "hover")
        b.arrow = b:CreateTexture(nil, "OVERLAY")
        b.arrow:SetSize(12, 12)
        b.arrow:SetPoint("RIGHT", -2, 0)
        b.arrow:Hide()
        b.key = key
        b:SetScript("OnClick", function(self, button)
            if button == "RightButton" and field then return filterMenu(self, field) end
            local sort, first = view.sort, key == "drops"
            if sort.key ~= key then
                sort.key, sort.desc = key, first
            elseif sort.desc ~= first then
                sort.key, sort.desc = nil, nil
            else
                sort.desc = not first
            end
            view:Refresh()
        end)
        b:SetScript("OnEnter", function(self)
            ns.TipOwner(self)
            GameTooltip:SetText(key == "drops" and view.dropsTip or tip)
            GameTooltip:AddLine("Click to sort", 1, 1, 1)
            if field then GameTooltip:AddLine("Right-click to filter", 1, 1, 1) end
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", GameTooltip_Hide)
        view.sortHeads[#view.sortHeads + 1] = b
        return b
    end
    local DROPS_TIP = "Times it dropped for the guild"
    sortHead(head, hItem, "item", 200, nil, "Item")
    view.slotFilter = sortHead(head, view.hSlot, "slot", SLOT_WIDTH, "slot", "Slot")
    view.typeFilter = sortHead(head, view.hType, "type", TYPE_WIDTH, "type", "Type")
    sortHead(head, view.hDrops, "drops", DROPS_WIDTH, nil, DROPS_TIP)
    view.hWish = UI:Text(head, "GameFontNormal", "Wishlist")
    view.hHold = UI:Text(head, "GameFontNormal", "Reserve")
    local scroll = UI:Scroll(main, 400)
    scroll:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -2)
    scroll:SetPoint("BOTTOMRIGHT")
    scroll:EdgeToEdge(20, 0)
    view.scroll = scroll
    view.rows = {}
    view.viewerSide = CreateFrame("Frame", nil, main)
    view.viewer = UI:BossCard(view.viewerSide)
    UI.journalView = view
    view.viewer.onEmpty = function()
        C_Timer.After(0, function() if view:IsVisible() then view:Refresh() end end)
    end
    view.viewer:Hide()
    view.viewerSide:Hide()
    view.viewerFold = UI:FoldColumn(view.viewerSide, { key = "loot.journal.viewer", label = "Boss model",
        side = "right", resizable = true, fit = false, min = VIEWER_NARROW + STRIP, max = 900,
        width = function() return view.viewerAuto or VIEWER_MIN + STRIP end,
        onChange = function() if view.layout then view:Place() end end })
    ns:On("GET_ITEM_INFO_RECEIVED", function(_, id, ok)
        if ok == false or (id and wordsOf[id]) then return end
        view.searched = nil
    end)
    view.empty = UI:Text(main, "GameFontDisableLarge")
    view.empty:SetPoint("CENTER", scroll, "CENTER")

    local planBox = CreateFrame("Frame", nil, main)
    planBox:Hide()
    view.planBox = planBox
    function view:PlanFolded() return UI.Folded(PLAN_KEY) end
    view.planBar = UI.MainBar(UI:SectionBar(planBox, "Strategy & Assignments"))
    view.planBar:SetPoint("TOPLEFT")
    view.planBar:SetPoint("TOPRIGHT")
    view.planStrip = UI:FoldStrip(planBox, {
        get = function() return view:PlanFolded() and 0 or view.planBody or 0 end,
        set = function(v)
            UI.Folded(PLAN_KEY, v < PLAN_FOLD)
            if v >= (view.planFull or 0) then
                UI.ClearSize(PLAN_KEY)
            elseif v >= PLAN_FOLD then
                UI.Size(PLAN_KEY, math.floor(math.max(PLAN_MIN, v)))
            end
            view:Place()
        end,
        reset = function()
            UI.ClearSize(PLAN_KEY)
            UI.Folded(PLAN_KEY, false)
            view:Place()
        end,
        click = function()
            UI.Folded(PLAN_KEY, not view:PlanFolded())
            view:Place()
        end,
        rotation = function() return view:PlanFolded() and -math.pi / 2 or math.pi / 2 end,
        tip = function() return (view:PlanFolded() and "Open" or "Fold") .. " Strategy & Assignments" end })
    view.planStrip:SetPoint("BOTTOMLEFT")
    view.planStrip:SetPoint("BOTTOMRIGHT")
    local planScroll = UI:Scroll(planBox, 400)
    planScroll:SetPoint("TOPLEFT", view.planBar, "BOTTOMLEFT")
    planScroll:SetPoint("BOTTOMRIGHT", view.planStrip, "TOPRIGHT")
    UI.UnderBar(planScroll, 20, true)
    view.planScroll = planScroll
    view.planNone = UI:Text(planScroll.content, "GameFontDisable",
        "Plans show for the teams this character raids with or fills in for")
    view.planNone:SetPoint("TOPLEFT", 8, -8)
    view.panels = {}
    local function planPanel(key)
        local p = view.panels[key]
        if not p then
            p = UI.NewStrategyPanel(planScroll.content, function() view:RefreshSoon() end)
            p:SetPoint("TOPLEFT", 6, -6)
            p:SetPoint("RIGHT", -6, 0)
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
        r.edge = r:CreateTexture(nil, "HIGHLIGHT")
        r.edge:SetPoint("TOPLEFT")
        r.edge:SetPoint("BOTTOMLEFT")
        r.edge:SetWidth(2)
        UI.Shade(r.edge, "edge")
        UI.RowFill(r.head)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(18, 18)
        r.icon:SetPoint("LEFT", 6, 0)
        r.box = r:CreateTexture(nil, "ARTWORK")
        r.box:SetSize(14, 14)
        r.box:SetPoint("LEFT", 6, 0)
        r.want = starButton(r)
        r.want:SetPoint("CENTER", r, "RIGHT", -STAR_ROOM / 2, 0)
        r.reserve = UI:Button(r, "Reserve", RESERVE_WIDTH)
        if r.reserve.SetMotionScriptsWhileDisabled then r.reserve:SetMotionScriptsWhileDisabled(true) end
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
        r.drops:SetPoint("RIGHT", -(right + 4), 0)
        r.drops:SetWidth(DROPS_WIDTH - 8)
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
        h.itemId, h.token = nil, nil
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

    view.openTokens = {}
    local function tokenClick(self)
        if UI.LinkToChat(self.itemId) then return end
        view.openTokens[self.itemId] = not view.openTokens[self.itemId] or nil
        view:Refresh()
        if self:IsMouseOver() and GameTooltip:IsOwned(self) then showTip(self) end
    end

    local function itemRow(n, k, it, raid)
        local r = row(n)
        r.head:Hide()
        r.plan:Hide()
        r.token = ns.TIER_TOKENS[it.id] ~= nil
        r.tokenOpen = r.token and view.openTokens[it.id] == true
        r.box:SetShown(r.token)
        r.box:SetTexture(r.tokenOpen and "Interface\\Buttons\\UI-MinusButton-Up"
            or "Interface\\Buttons\\UI-PlusButton-Up")
        r.icon:SetPoint("LEFT", it.piece and 48 or r.token and 24 or 6, 0)
        r:SetScript("OnClick", r.token and tokenClick or itemClick)
        r.stripe:SetShown(k % 2 == 0)
        local text, icon, slot, itemType = itemParts(it)
        r.itemId = it.id
        r.icon:SetTexture(icon)
        r.icon:Show()
        r.text:SetText(text .. (it.unconfirmed and (UI.Hex("dim") .. " (unconfirmed)|r") or ""))
        r.slot:SetText(it.piece and UI.ClassText(it.class) or slot)
        r.typeText:SetText(it.piece and it.spec or itemType)
        local dropped = ns.Loot and ns.Loot:DropCount(it.id) or 0
        r.drops:SetText(it.need or (dropped > 0 and tostring(dropped) or ""))
        placeColumns(r, raid)
        if it.piece then raid = nil end
        local wish = raid ~= nil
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
            local locked = UI.HardHeldFor and UI.HardHeldFor(raid, it.id)
            r.reserve:SetText(locked and "Locked" or "Reserve")
            r.reserve:SetOn(isHeld)
            r.reserve:SetEnabled(not locked and (isHeld or #mine < allowed))
            UI.LineTip(r.reserve, locked and ("Hard reserve\n" .. UI.HardText(locked)) or nil)
            r.reserve:SetScript("OnClick", function()
                UI.ToggleReserve(raid, it.id)
                view:Refresh()
                if UI.RefreshLootPage then UI.RefreshLootPage() end
            end)
        end
        r:Show()
    end

    local function plannable(name)
        local inst = name and J().Find(name)
        return inst and inst.kind == "raid" and name or nil
    end

    local function isRaid(name)
        local inst = J().Find(name)
        return inst and UI.ToggleWish and name or nil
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

    function view:WearableOnly() return char().journalWearable == true end

    function view:SetWearableOnly(on)
        char().journalWearable = on and true or nil
        self:Refresh()
    end

    function view:Gear() return char().journalGear or {} end

    function view:SetGear(picks)
        char().journalGear = next(picks) and picks or nil
        self:Refresh()
    end

    function view:Refresh()
        held = {}
        here = J().Current()
        local shown = picked and J().Find(picked)
        self.size = shown and shown.kind == "raid" and shown.size or nil
        guessQuality = shown and shown.kind ~= "raid" and 3 or 4
        local team = UI.StrategyTeam(self.size)
        for _, b in ipairs(self.instanceButtons) do
            local inst = b.inst
            b.sel:SetShown(inst.name == picked and self.query == "")
            b.sub:SetText(inst.name == here and (UI.Good() .. "Here|r")
                or J().Count(inst, #inst.bosses))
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
        local wearable, gear = self:WearableOnly(), self:Gear()
        local picky = wearable or next(gear) ~= nil
        if picky then
            groups = J().Keep(groups, function(id)
                return J().IsGear(id, gear) and (not wearable or J().CanWear(id))
            end, not searching)
        end

        local bossList = {}
        local match = searching and {} or nil
        for i, g in ipairs(searching and groups or {}) do
            match[g.instance] = true
            bossList[#bossList + 1] = { g.boss, #g.items, group = i }
        end
        if (match == nil) ~= (self.sideMatch == nil) or searching then
            self.sideMatch = match
            placeSide()
        end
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
        local pickedInst = not searching and picked and J().Find(picked) or nil
        local single = not searching and #bossList == 2
        local needs = pickedInst and pickedInst.needs or "Drops"
        self.dropsTip = pickedInst and pickedInst.tip or DROPS_TIP
        self.hDrops:SetText(needs)
        if single then boss = bossList[2][1] end
        bosses:SetShown(not single)
        main:ClearAllPoints()
        main:SetPoint("TOPLEFT", single and side or bosses, "TOPRIGHT", 10, 0)
        main:SetPoint("BOTTOMRIGHT")
        for i, entry in ipairs(bossList) do
            local b = bossButton(i)
            b.name:SetText(entry[1] or ("All " .. ((pickedInst and pickedInst.unit or {})[2] or "bosses")))
            local planned = not searching and entry[1] and plannable(picked)
                and UI.HasStrategy(team, UI.StrategyKey(picked, entry[1]))
            b.count:SetText((planned and (UI.Hex("gold") .. "Plan|r  ") or "") ..
                (entry[2] > 0 and tostring(entry[2]) or ""))
            if entry[2] == 0 and entry[1] then UI.Tint(b.name, "dim") else UI.Tint(b.name, "body") end
            b.sel:SetShown(not searching and entry[1] == boss)
            b:SetScript("OnClick", function()
                if entry.group then return view:ScrollToGroup(entry.group) end
                boss = entry[1]
                if (boss ~= nil) ~= view.sideFold.folded then view.sideFold:SetFolded(boss ~= nil) end
                view:Refresh()
            end)
            b:Show()
        end
        for i = #bossList + 1, #self.bossButtons do self.bossButtons[i]:Hide() end
        bossScroll:Fit(#bossList * ROW_HEIGHT)
        bossBar.right:SetText(tostring(searching and #bossList or math.max(0, #bossList - 1)))

        local raid = not searching and isRaid(picked) or nil
        local page = not searching and boss ~= nil and plannable(picked) ~= nil
        local key = page and UI.StrategyKey(picked, boss)
        self.planBox:SetShown(page)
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
            sortItems(keep, self.sort)
            if #keep > 0 or not (only.slot or only.type or picky) then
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
        for gi, g in ipairs(groups) do
            if (searching and n < SEARCH_ROWS) or (not searching and (boss == nil or g.boss == boss)) then
                local folded = folding and isFolded(picked, g.boss)
                if not folded then allFolded = false end
                local bare = not searching and boss ~= nil and not page
                local section = { first = n + 1, last = n }
                if not bare then
                    n = n + 1
                    local h = headingRow(n, page and "Loot" or searching and (g.boss .. " in " .. g.instance) or g.boss,
                        #g.items, folded,
                        folding and function()
                            setFolded(picked, g.boss, not folded)
                            view:Refresh()
                        end or nil)
                    if folding and team and plannable(picked) then planLink(h, team, picked, g.boss) end
                    section = { head = n, first = n + 1, last = n }
                end
                total = total + #g.items
                for k, it in ipairs(folded and {} or g.items) do
                    if searching and n >= SEARCH_ROWS then
                        cut = cut + 1
                    else
                        n = n + 1
                        local place = searching and isRaid(g.instance) or raid
                        itemRow(n, k, it, place)
                        for _, p in ipairs(self.openTokens[it.id] and J().TierPieces(it.id, wearable) or {}) do
                            n = n + 1
                            itemRow(n, k, { id = p.id, class = p.class, spec = p.spec, piece = true }, place)
                        end
                    end
                end
                section.last = n
                section.boss = g.boss
                section.group = gi
                sections[#sections + 1] = section
            elseif searching then
                cut = cut + #g.items
            end
        end
        if cut > 0 then
            n = n + 1
            headingRow(n, "More matches: a longer search narrows them", cut)
            sections[#sections + 1] = { head = n, first = n + 1, last = n }
        end
        self.foldAll:SetShown(folding)
        self.foldAll:SetText(allFolded and "Open all" or "Fold all")
        self.foldAll:SetScript("OnClick", function()
            for _, g in ipairs(groups) do setFolded(picked, g.boss, not allFolded) end
            view:Refresh()
        end)
        for i = n + 1, #self.rows do self.rows[i]:Hide() end
        if page then
            if n == 0 then
                n = 1
                headingRow(n, "Loot", 0)
                sections[1] = { head = 1, first = 2, last = 1 }
            end
            self.plan = { team = team, key = key, boss = boss }
        else
            self.plan = nil
        end
        self.team:SetShown(page and team ~= nil)
        self.teamLabel:SetShown(page and team ~= nil)
        if page and team then self.team:SetValue(team) end
        self.sub:SetPoint("RIGHT", page and -260 or -100, 0)
        local room = actionRoom(raid)
        if searching then
            for _, g in ipairs(groups) do room = math.max(room, actionRoom(isRaid(g.instance))) end
        end
        self.layout = { room = room, sections = sections, page = page,
            viewer = not searching and picked ~= nil and boss ~= nil and #sections > 0
                and UI.BossHasViewer(picked, boss) }
        self:Place()

        if searching then
            local places = {}
            for _, g in ipairs(groups) do places[g.instance] = true end
            local count = 0
            for _ in pairs(places) do count = count + 1 end
            self.title:SetText("Search")
            self.here:SetText("")
            self.sub:SetText(total .. (total == 1 and " drop in " or " drops in ") .. count ..
                (count == 1 and " instance" or " instances"))
        else
            local inst = J().Find(picked)
            self.title:SetText(boss or ns.PlaceLabel(picked) or "")
            self.here:SetText(picked == here and (UI.Good() .. "Here|r") or "")
            if inst and inst.items then
                self.sub:SetText(total .. " " .. (total == 1 and inst.items[1] or inst.items[2]) ..
                    (boss and "" or (" from " .. J().Count(inst, #inst.bosses))))
            elseif boss then
                self.sub:SetText(total .. (total == 1 and " drop in " or " drops in ") ..
                    (ns.PlaceLabel(picked) or "") .. (inst and inst.size and (" (" .. inst.size .. " players)") or ""))
            else
                self.sub:SetText(inst and (total .. " known drops from " .. J().Count(inst, #inst.bosses) ..
                    (inst.size and (" (" .. inst.size .. " players)") or "")) or "")
            end
        end
        self:FitTitle()
        self.empty:SetShown(n == 0 or (picky and total == 0))
        self.empty:SetText(next(gear) and "No matches" or wearable and "Nothing wearable here"
            or searching and "No matches" or "No drops known yet")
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

    function view:PlacePlan(edge)
        local plan = self.plan
        if not plan then return 0 end
        local p = plan.team and planPanel(plan.key)
        if not plan.full then
            plan.full = 30
            if p then
                local h = p:Fill(plan.team, plan.key, plan.boss)
                p:SetHeight(h)
                p:Show()
                plan.full = h + 12
            end
        end
        local body = plan.full
        if self:PlanFolded() then
            body = 0
        else
            if not (p and p.editing) then body = math.min(body, UI.Size(PLAN_KEY) or body) end
            local tall = main:GetHeight() or 0
            if tall > 10 then
                body = math.min(body, math.max(PLAN_MIN, tall - TOP - PLAN_BAR - PLAN_STRIP - LIST_KEEP))
            end
        end
        self.planFull, self.planBody = plan.full, body
        if self.planKey ~= plan.key then
            self.planKey = plan.key
            planScroll:SetVerticalScroll(0)
        end
        planBox:ClearAllPoints()
        planBox:SetPoint("TOPLEFT", 0, -TOP)
        planBox:SetPoint("TOPRIGHT", edge, -TOP)
        planBox:SetHeight(PLAN_BAR + body + PLAN_STRIP)
        planScroll:SetShown(body > 0)
        planScroll:Fit(plan.full)
        self.planStrip:Sync()
        return PLAN_BAR + body + PLAN_STRIP
    end

    function view:ViewerWidth(room, listMin)
        local fold = self.viewerFold
        local narrow = VIEWER_NARROW + STRIP
        local most = math.max(narrow, room - listMin)
        self.viewerAuto = math.min(most, math.max(VIEWER_MIN + STRIP, room - listMin - (ITEM_MAX - ITEM_MIN)))
        if fold.folded then return STRIP end
        return math.max(narrow, math.min(most, fold:Width()))
    end

    function view:FitTitle()
        local wide = main:GetWidth() or 0
        if wide < 10 then return end
        local title, mark = self.title, self.here
        title:SetWidth(0)
        local full = title.GetUnboundedStringWidth and title:GetUnboundedStringWidth() or title:GetStringWidth() or 0
        local taken = self.team:IsShown() and 264 or self.foldAll:IsShown() and 100 or 12
        local tag = (mark:GetText() or "") ~= "" and (mark:GetStringWidth() or 0) + 10 or 0
        title:SetWidth(math.max(60, math.min(math.ceil(full) + 2, wide - taken - tag)))
    end

    function view:Place()
        local L = self.layout
        if not L then return end
        self:FitTitle()
        local full = main:GetWidth() or 0
        if full < 10 then full = 640 end
        local beside = L.viewer
        local listW = full - 20
        local panel = 0
        if beside then
            local listMin = 30 + ITEM_MIN + SLOT_WIDTH + TYPE_WIDTH + DROPS_WIDTH + L.room
            panel = self:ViewerWidth(full - 20 - GAP, listMin)
            listW = full - 20 - GAP - panel
        end
        self.withViewer = L.viewer and true or false
        local edge = beside and -(panel + GAP) or 0
        local top = TOP + self:PlacePlan(edge)
        head:ClearAllPoints()
        head:SetPoint("TOPLEFT", 0, -top)
        head:SetPoint("TOPRIGHT", edge, -top)
        scroll:ClearAllPoints()
        scroll:SetPoint("TOPLEFT", main, "TOPLEFT", 0, -top - 22)
        scroll:SetPoint("BOTTOMRIGHT", main, "BOTTOMRIGHT", edge, 0)
        local viewer, viewerSide = self.viewer, self.viewerSide
        viewerSide:SetShown(self.withViewer)
        if beside then
            viewerSide:ClearAllPoints()
            viewerSide:SetPoint("TOPRIGHT", main, "TOPRIGHT", 0, -TOP)
            viewerSide:SetPoint("BOTTOMRIGHT")
            viewerSide:SetWidth(panel)
            viewer:ClearAllPoints()
            viewer:SetPoint("TOPRIGHT")
            viewer:SetPoint("BOTTOMRIGHT")
            viewer:SetWidth(math.max(1, panel - STRIP))
        else
            viewer:Hide()
        end
        local width = scroll.content:GetWidth() or 0
        if width < 10 then width = listW end
        local bottom = 0
        for _, sec in ipairs(L.sections) do
            sec.top = bottom
            local h = sec.head and self.rows[sec.head]
            if h and L.page then h:Hide() end
            if h and not L.page then
                h:ClearAllPoints()
                h:SetPoint("TOPLEFT", 0, -bottom)
                h:SetWidth(width)
                band(h, true)
                bottom = bottom + ROW_HEIGHT
            end
            for i = sec.first, sec.last do
                local r = self.rows[i]
                r:ClearAllPoints()
                r:SetPoint("TOPLEFT", 0, -bottom)
                r:SetWidth(width)
                band(r, true)
                bottom = bottom + ROW_HEIGHT
            end
        end
        local room = L.room
        local function put(label, point, offset)
            label:ClearAllPoints()
            label:SetPoint(point, head, "LEFT", width - offset, 0)
        end
        put(self.hDrops, "LEFT", room + DROPS_WIDTH - 4)
        put(self.hType, "LEFT", room + DROPS_WIDTH + TYPE_WIDTH - 4)
        put(self.hSlot, "LEFT", room + DROPS_WIDTH + TYPE_WIDTH + SLOT_WIDTH - 4)
        put(self.hWish, "CENTER", STAR_ROOM / 2)
        self.hWish:SetShown(room >= STAR_ROOM)
        put(self.hHold, "CENTER", STAR_ROOM + RESERVE_WIDTH / 2)
        self.hHold:SetShown(room > STAR_ROOM)
        for _, b in ipairs(self.sortHeads) do
            local on = self.sort.key == b.key
            b.arrow:SetShown(on)
            if on then
                b.arrow:SetTexture(self.sort.desc and "Interface\\Buttons\\Arrow-Down-Up"
                    or "Interface\\Buttons\\Arrow-Up-Up")
            end
        end
        scroll:Fit(bottom)
        self:LiveSoon()
    end

    function view:RefreshSoon()
        if self.refreshSoon then return end
        self.refreshSoon = true
        C_Timer.After(0, function()
            view.refreshSoon = nil
            if view:IsVisible() then view:Refresh() end
        end)
    end

    function view:LiveSoon()
        if self.liveSoon then return end
        self.liveSoon = true
        C_Timer.After(0, function()
            view.liveSoon = nil
            if view:IsVisible() then view:Live() end
        end)
    end

    function view:ScrollToGroup(gi)
        for _, sec in ipairs(self.layout and self.layout.sections or {}) do
            if sec.group == gi and sec.top then
                local most = math.max(0, (scroll.content:GetHeight() or 0) - (scroll:GetHeight() or 0))
                scroll:SetVerticalScroll(math.min(most, sec.top))
                return
            end
        end
    end

    function view:Live()
        local L = self.layout
        local viewer = self.viewer
        if not (L and self.withViewer) or self.viewerFold.folded then
            viewer:Hide()
            return
        end
        local at = scroll:GetVerticalScroll() or 0
        local now = L.sections[1]
        for _, sec in ipairs(L.sections) do
            if sec.top and sec.top <= at + ROW_HEIGHT then now = sec end
        end
        local name = now and now.boss
        local key = tostring(picked) .. "|" .. tostring(name) .. "|" .. tostring(L.page) .. "|" ..
            tostring(UI.BossModelsOn())
        local size = math.floor(viewer:GetWidth() or 0) .. "x" .. math.floor(viewer:GetHeight() or 0)
        local fresh = key ~= viewer.key
        if fresh then
            viewer.key = key
            local real = name ~= "Trash" and name ~= "Boss unknown" and name or nil
            viewer:Fill(picked, real, name or picked)
        end
        viewer:Show()
        if not viewer.model and viewer.display and not viewer.attaching then
            viewer.attaching = true
            C_Timer.After(0, function()
                viewer.attaching = nil
                if viewer:IsVisible() and viewer.key == key then
                    viewer:Attach()
                    viewer:Settle()
                end
            end)
        end
        if fresh or size ~= viewer.lastSize then
            viewer.lastSize = size
            viewer:Settle()
        end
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
    ns.RegisterCallback(view, "LAYOUT_RESET", function()
        UI.Folded(PLAN_KEY, false)
        view:Place()
    end)
    ns.RegisterCallback(view, "SCRATCH_CHANGED", function()
        if view:IsVisible() then view:Refresh() end
    end)
    UI:ApplyFonts(view)
    return view
end
