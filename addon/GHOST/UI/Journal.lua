-- Journal is the Loot page's first tab: a loot journal for raid planning and checking drops on the fly. Instances sit
-- in a fold column on the left (Raids, then Dungeons), the picked instance's bosses in a column beside it, and the
-- drops on the right, all bosses at once or one boss. The page's search box searches every instance, boss and item,
-- and short names ("ony", "bd", "hyjal") find an instance. On entering an instance GHOST knows, the tab opens on it
-- and its row says Here. Raid drops can go on the Soft reserves wishlist from here. Parker, 2026-12-11.

local ADDON, ns = ...
local UI = ns.UI

local ROW_HEIGHT = 22
local INSTANCE_WIDTH = 180
local BOSS_WIDTH = 190
local SLOT_WIDTH = 110
local TYPE_WIDTH = 100
local WISH_WIDTH = 80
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
    local sideScroll = UI:Scroll(side, INSTANCE_WIDTH - 16)
    sideScroll:SetPoint("TOPLEFT")
    sideScroll:SetPoint("BOTTOMRIGHT", -16, 0)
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
    UI:FoldColumn(side, { key = "loot.journal", label = "Instances", width = INSTANCE_WIDTH, hide = { sideScroll } })

    -- The boss column.
    local bosses = CreateFrame("Frame", nil, view)
    bosses:SetPoint("TOPLEFT", side, "TOPRIGHT", 10, 0)
    bosses:SetPoint("BOTTOMLEFT", side, "BOTTOMRIGHT", 10, 0)
    bosses:SetWidth(BOSS_WIDTH)
    local bossBg = bosses:CreateTexture(nil, "BACKGROUND")
    bossBg:SetAllPoints()
    UI.Shade(bossBg, "well")
    local bossBar = UI:SectionBar(bosses, "Bosses")
    bossBar:SetPoint("TOPLEFT")
    bossBar:SetPoint("TOPRIGHT")
    local bossScroll = UI:Scroll(bosses, BOSS_WIDTH)
    bossScroll:SetPoint("TOPLEFT", bossBar, "BOTTOMLEFT", 0, -4)
    bossScroll:SetPoint("BOTTOMRIGHT")
    bossScroll:EdgeToEdge(20, 0)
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
    view.sub:SetPoint("RIGHT", -4, 0)
    view.sub:SetJustifyH("LEFT")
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
    view.empty = UI:Text(main, "GameFontDisableLarge")
    view.empty:SetPoint("CENTER", scroll, "CENTER")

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
        r.want = UI:FlatButton(r, "Wishlist", WISH_WIDTH)
        r.want:SetHeight(18)
        r.want:SetPoint("RIGHT", -4, 0)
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
        r:SetScript("OnClick", itemClick)
        UI:ApplyFonts(r)
        view.rows[i] = r
        return r
    end

    -- The slot and type columns sit right of the item, before the Wishlist button when the instance is a raid.
    local function placeColumns(r, wish)
        local right = wish and (WISH_WIDTH + 8) or 4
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

    local function headingRow(n, text)
        local h = row(n)
        h.head:Show()
        h.stripe:Hide()
        h.icon:Hide()
        h.want:Hide()
        h.slot:SetText("")
        h.typeText:SetText("")
        h.itemId = nil
        h.text:ClearAllPoints()
        h.text:SetPoint("LEFT", 8, 0)
        h.text:SetPoint("RIGHT", -8, 0)
        h.text:SetText(UI.Hex("gold") .. text .. "|r")
        h:Show()
    end

    local function itemRow(n, k, it, raid)
        local r = row(n)
        r.head:Hide()
        r.stripe:SetShown(k % 2 == 0)
        local text, icon, slot, itemType = itemParts(it)
        r.itemId = it.id
        r.icon:SetTexture(icon)
        r.icon:Show()
        r.text:SetText(text .. (it.unconfirmed and (UI.Hex("dim") .. ", unconfirmed|r") or ""))
        r.slot:SetText(slot)
        r.typeText:SetText(itemType)
        local wish = raid ~= nil
        placeColumns(r, wish)
        r.want:SetShown(wish)
        if wish then
            r.want:SetOn(UI.Wished and UI.Wished(raid, it.id) ~= nil)
            r.want:SetScript("OnClick", function()
                UI.ToggleWish(raid, it.id)
                view:Refresh()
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

    function view:SetQuery(text)
        self.query = text or ""
        self:Refresh()
    end

    function view:Refresh()
        here = J().Current()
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
            groups = J().Search(self.query, UI.ItemWords)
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
            b.count:SetText(entry[2] > 0 and tostring(entry[2]) or "")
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

        -- The drops.
        local raid = not searching and isRaid(picked) or nil
        for _, g in ipairs(groups) do
            if searching or boss == nil or g.boss == boss then
                local items = g.items
                n = n + 1
                headingRow(n, searching and (g.boss .. ", " .. g.instance) or g.boss)
                for k, it in ipairs(items) do
                    n = n + 1
                    total = total + 1
                    itemRow(n, k, it, searching and isRaid(g.instance) or raid)
                end
            end
        end
        for i = n + 1, #self.rows do self.rows[i]:Hide() end
        scroll:Fit(n * ROW_HEIGHT)
        local wish = raid ~= nil or searching
        self.hType:ClearAllPoints()
        self.hType:SetPoint("LEFT", head, "RIGHT", -((wish and WISH_WIDTH + 8 or 4) + TYPE_WIDTH), 0)
        self.hSlot:ClearAllPoints()
        self.hSlot:SetPoint("LEFT", head, "RIGHT", -((wish and WISH_WIDTH + 8 or 4) + TYPE_WIDTH + SLOT_WIDTH), 0)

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
            self.title:SetText(picked or "")
            self.here:SetText(picked == here and (UI.Good() .. "Here|r") or "")
            self.sub:SetText(inst and ((inst.size and (inst.size .. " players, ") or "") .. #inst.bosses ..
                " bosses, " .. total .. (boss and (" drops from " .. boss) or " drops known")) or "")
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
    UI:ApplyFonts(view)
    return view
end
