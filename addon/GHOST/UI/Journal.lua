-- Journal is the Loot page's first tab: a loot journal for raid planning and checking drops on the fly. Instances sit
-- in a fold column on the left (Raids, then Dungeons), the picked instance's bosses in a column beside it, and the
-- drops on the right, all bosses at once or one boss. The boss column folds like the instances, and each boss's
-- drops fold under its heading. The page's search box searches every instance, boss and item,
-- and short names ("ony", "bd", "hyjal") find an instance. On entering an instance GHOST knows, the tab opens on it
-- and its row says Here. Raid drops go on the wishlist with the star on their row, and on a raid with a soft reserve
-- night the player is on, Reserve takes them as reserves; the Soft reserves tab lists both. Parker, 2026-12-11.
-- Picking one boss of a raid makes the right side that boss's page: its drops, then the Strategy & Assignments of
-- the team picked beside the title (UI/Strategy.lua). Parker, 2026-12-12.

local ADDON, ns = ...
local UI = ns.UI

local ROW_HEIGHT = 22
-- A search can match most of the item list; only this many rows are drawn, with a count of the rest.
local SEARCH_ROWS = 150
local INSTANCE_WIDTH = 180
local BOSS_WIDTH = 206
local SLOT_WIDTH = 110
local TYPE_WIDTH = 100
local STAR = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1"
local STAR_ROOM = 26
local RESERVE_WIDTH = 72
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

local function J() return ns.Journal end

local function char()
    ns.char = ns.char or {}
    return ns.char
end

-- What a drop reads as: its link (or name), icon, slot and type, from the client once it has the item.
local function itemParts(it)
    local name, link, quality, _, _, _, subType, _, equipLoc, icon = ns.GetItemInfo(it.id)
    if not icon and ns.GetItemIcon then icon = ns.GetItemIcon(it.id) end
    local slot = type(equipLoc) == "string" and equipLoc ~= "" and _G[equipLoc] or ""
    local text = link or name or it.name or ns.RaidItemName(it.id) or ("Item " .. it.id)
    if not link and quality == nil then text = UI.Hex("body") .. text .. "|r" end
    return text, icon or QUESTION, slot, subType or ""
end

-- ItemWords is what the search matches an item by: its name, class, armour or weapon type and slot.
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

-- A shift-click links the item in chat and a ctrl-click tries it on, as anywhere else in the game.
local function itemClick(self)
    if not self.itemId then return end
    local _, link = ns.GetItemInfo(self.itemId)
    if link and HandleModifiedItemClick then HandleModifiedItemClick(link) end
end

-- ActionRoom is how much of a row's right end its buttons take: the wishlist star on a raid's drops, and Reserve
-- beside it while the player has a soft reserve night for that raid.
local function actionRoom(raid)
    if not raid then return 4 end
    local reserving = UI.ReserveNights and #UI.ReserveNights(raid) > 0
    return STAR_ROOM + (reserving and (RESERVE_WIDTH + 4) or 0)
end

-- A star button: gold while the item is on the wishlist, a grey outline of itself while it is not.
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
        GameTooltip:SetText(self.on and "On the wishlist, click to take off" or "Wishlist")
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:SetOn(false)
    return b
end

-- A fold column keeps its right edge for the strip, so what it holds sits in a frame that stops short of it.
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
    local boss -- nil shows every boss
    local here = J().Current()
    if here then picked = here end

    -- The instance column.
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
    UI:FoldColumn(side, { key = "loot.journal", label = "Instances", width = INSTANCE_WIDTH, hide = { sideBody } })

    -- The boss column.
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
    UI:FoldColumn(bosses, { key = "loot.journal.bosses", label = "Bosses", width = BOSS_WIDTH, hide = { bossBody } })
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

    -- The drops.
    local main = CreateFrame("Frame", nil, view)
    main:SetPoint("TOPLEFT", bosses, "TOPRIGHT", 10, 0)
    main:SetPoint("BOTTOMRIGHT")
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
    -- A boss's page names the team whose plan it shows, where Fold all sits on the full list.
    view.team = UI:Dropdown(main, 160, UI.StrategyTeams, function(id)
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
    local scroll = UI:Scroll(main, 400)
    scroll:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -2)
    scroll:SetPoint("BOTTOMRIGHT")
    scroll:EdgeToEdge(20, 0)
    view.scroll = scroll
    view.rows = {}
    ns:On("GET_ITEM_INFO_RECEIVED", function() view.searched = nil end)
    view.empty = UI:Text(main, "GameFontDisableLarge")
    view.empty:SetPoint("CENTER", scroll, "CENTER")

    -- Under a boss's drops: its plan, one panel per boss, kept so an edit survives a guildmate's save.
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
        local hl = r:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        UI.Shade(hl, "hover")
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(18, 18)
        r.icon:SetPoint("LEFT", 6, 0)
        r.box = r:CreateTexture(nil, "ARTWORK")
        r.box:SetSize(14, 14)
        r.box:SetPoint("LEFT", 6, 0)
        r.want = starButton(r)
        r.want:SetPoint("RIGHT", -6, 0)
        r.reserve = UI:FlatButton(r, "Reserve", RESERVE_WIDTH)
        r.reserve:SetHeight(18)
        r.reserve:SetPoint("RIGHT", -STAR_ROOM, 0)
        r.typeText = UI:Text(r, "GameFontDisable")
        r.typeText:SetJustifyH("LEFT")
        r.typeText:SetWordWrap(false)
        r.slot = UI:Text(r, "GameFontDisable")
        r.slot:SetJustifyH("LEFT")
        r.slot:SetWordWrap(false)
        r.text = UI:Text(r, "GameFontHighlight")
        r.text:SetJustifyH("LEFT")
        r.text:SetWordWrap(false)
        r:SetScript("OnEnter", showTip)
        r:SetScript("OnLeave", GameTooltip_Hide)
        UI:ApplyFonts(r)
        view.rows[i] = r
        return r
    end

    -- The slot and type columns sit right of the item, before the star and Reserve when the instance is a raid.
    local function placeColumns(r, raid)
        local right = actionRoom(raid)
        r.typeText:ClearAllPoints()
        r.typeText:SetPoint("RIGHT", -right, 0)
        r.typeText:SetWidth(TYPE_WIDTH - 4)
        r.slot:ClearAllPoints()
        r.slot:SetPoint("RIGHT", -(right + TYPE_WIDTH), 0)
        r.slot:SetWidth(SLOT_WIDTH - 4)
        r.text:ClearAllPoints()
        r.text:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
        r.text:SetPoint("RIGHT", -(right + TYPE_WIDTH + SLOT_WIDTH), 0)
    end

    -- A boss's heading: with onFold it carries the fold box, and clicking it folds or opens the boss's drops.
    local function headingRow(n, text, count, folded, onFold)
        local h = row(n)
        h.head:Show()
        h.stripe:Hide()
        h.icon:Hide()
        h.want:Hide()
        h.reserve:Hide()
        h.slot:SetText("")
        h.typeText:SetText("")
        h.itemId = nil
        h.box:SetShown(onFold ~= nil)
        h.box:SetTexture(folded and "Interface\\Buttons\\UI-PlusButton-Up"
            or "Interface\\Buttons\\UI-MinusButton-Up")
        h.text:ClearAllPoints()
        h.text:SetPoint("LEFT", onFold and 24 or 8, 0)
        h.text:SetPoint("RIGHT", -8, 0)
        h.text:SetText(UI.Hex("gold") .. text .. "|r" .. UI.Hex("dim") .. " (" .. count .. ")|r")
        h:SetScript("OnClick", onFold)
        h:Show()
    end

    local function itemRow(n, k, it, raid)
        local r = row(n)
        r.head:Hide()
        r.box:Hide()
        r:SetScript("OnClick", itemClick)
        r.stripe:SetShown(k % 2 == 0)
        local text, icon, slot, itemType = itemParts(it)
        r.itemId = it.id
        r.icon:SetTexture(icon)
        r.icon:Show()
        r.text:SetText(text .. (it.unconfirmed and (UI.Hex("dim") .. ", unconfirmed|r") or ""))
        r.slot:SetText(slot)
        r.typeText:SetText(itemType)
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
        -- Reserve shows while the player has a soft reserve night for this raid; it goes grey once the reserves
        -- are full, except on the items already held.
        local held, allowed, nights = {}, 0, {}
        if wish and UI.HeldReserves then held, allowed, nights = UI.HeldReserves(raid) end
        r.reserve:SetShown(#nights > 0)
        if #nights > 0 then
            local isHeld = false
            for _, id in ipairs(held) do
                if id == it.id then isHeld = true end
            end
            r.reserve:SetOn(isHeld)
            r.reserve:SetEnabled(isHeld or #held < allowed)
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

    -- OpenBoss shows one boss's page, as the Scratchpad does to edit a team's plan.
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
        here = J().Current()
        local team = UI.StrategyTeam()
        for _, b in ipairs(self.instanceButtons) do
            local inst = b.inst
            b.sel:SetShown(inst.name == picked and self.query == "")
            local size = inst.size and (inst.size .. " players") or ""
            b.sub:SetText(inst.name == here and (UI.Good() .. "Here|r, " .. size)
                or (size .. ", " .. #inst.bosses .. " bosses"))
        end

        local groups, n, total = {}, 0, 0
        local searching = self.query ~= ""
        if searching then
            -- The page refreshes on every ledger and loot change; the search itself only runs again when the
            -- words change or the game loads more item names.
            if not self.searched or self.searched.query ~= self.query then
                self.searched = { query = self.query, groups = J().Search(self.query, UI.ItemWords) }
            end
            groups = self.searched.groups
        elseif picked then
            for _, g in ipairs(J().Drops(picked)) do groups[#groups + 1] = { boss = g[1], items = g[2] } end
        end

        -- The boss column: every boss of the instance, with how many drops are known for each.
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

        -- The drops. One boss of a raid is that boss's page: its plan on top, then its drops under Loot.
        local raid = not searching and isRaid(picked) or nil
        local page = not searching and boss ~= nil and raid ~= nil
        local key = page and UI.StrategyKey(picked, boss)
        self.planBar:SetShown(page)
        self.planNone:SetShown(page and team == nil)
        for k, p in pairs(self.panels) do
            if k ~= key or not team then p:Hide() end
        end
        -- Headings fold only in the full list: a search or a single boss always shows its drops.
        local folding, allFolded = not searching and boss == nil and #groups > 0, true
        local cut = 0
        for _, g in ipairs(groups) do
            if (searching and n < SEARCH_ROWS) or (not searching and (boss == nil or g.boss == boss)) then
                local folded = folding and isFolded(picked, g.boss)
                if not folded then allFolded = false end
                n = n + 1
                headingRow(n, page and "Loot" or searching and (g.boss .. ", " .. g.instance) or g.boss, #g.items,
                    folded,
                    folding and function()
                        setFolded(picked, g.boss, not folded)
                        view:Refresh()
                    end or nil)
                total = total + #g.items
                for k, it in ipairs(folded and {} or g.items) do
                    if searching and n >= SEARCH_ROWS then
                        cut = cut + 1
                    else
                        n = n + 1
                        itemRow(n, k, it, searching and isRaid(g.instance) or raid)
                    end
                end
            elseif searching then
                cut = cut + #g.items
            end
        end
        if cut > 0 then
            n = n + 1
            headingRow(n, "More matches, narrowed by a longer search", cut)
        end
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
        -- The drops sit under the plan on a boss's page, and from the top otherwise.
        for i = 1, n do
            self.rows[i]:ClearAllPoints()
            self.rows[i]:SetPoint("TOPLEFT", 0, -(top + (i - 1) * ROW_HEIGHT))
            self.rows[i]:SetPoint("RIGHT")
        end
        head:SetShown(not page)
        scroll:ClearAllPoints()
        scroll:SetPoint("TOPLEFT", main, "TOPLEFT", 0, page and -46 or -68)
        scroll:SetPoint("BOTTOMRIGHT")
        self.team:SetShown(page and team ~= nil)
        self.teamLabel:SetShown(page and team ~= nil)
        if page and team then self.team:SetValue(team) end
        self.sub:SetPoint("RIGHT", page and -260 or -100, 0)
        scroll:Fit(top + n * ROW_HEIGHT)
        -- The headings sit over the columns as the rows place them; a search takes the widest row's room.
        local room = actionRoom(raid)
        if searching then
            for _, g in ipairs(groups) do room = math.max(room, actionRoom(isRaid(g.instance))) end
        end
        self.hType:ClearAllPoints()
        self.hType:SetPoint("LEFT", head, "RIGHT", -(room + TYPE_WIDTH), 0)
        self.hSlot:ClearAllPoints()
        self.hSlot:SetPoint("LEFT", head, "RIGHT", -(room + TYPE_WIDTH + SLOT_WIDTH), 0)

        if searching then
            local places = {}
            for _, g in ipairs(groups) do places[g.instance] = true end
            local count = 0
            for _ in pairs(places) do count = count + 1 end
            self.title:SetText("Search")
            self.here:SetText("")
            self.sub:SetText(total .. " drops in " .. count .. (count == 1 and " instance" or " instances"))
        else
            -- A boss's page is titled with the boss, its raid, size and drops underneath.
            local inst = J().Find(picked)
            self.title:SetText(boss or picked or "")
            self.here:SetText(picked == here and (UI.Good() .. "Here|r") or "")
            if boss then
                self.sub:SetText((picked or "") .. (inst and inst.size and (", " .. inst.size .. " players") or "") ..
                    ", " .. total .. (total == 1 and " drop" or " drops"))
            else
                self.sub:SetText(inst and ((inst.size and (inst.size .. " players, ") or "") .. #inst.bosses ..
                    " bosses, " .. total .. " drops known") or "")
            end
        end
        self.empty:SetShown(n == 0)
        self.empty:SetText(searching and "No matches" or "No drops known yet")
    end

    -- Entering an instance GHOST knows opens it, once per visit, so browsing elsewhere inside is not undone.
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
    -- A plan saved anywhere, here, in the Scratchpad or by a guildmate, shows at once.
    ns.RegisterCallback(view, "SCRATCH_CHANGED", function()
        if view:IsVisible() then view:Refresh() end
    end)
    UI:ApplyFonts(view)
    return view
end
