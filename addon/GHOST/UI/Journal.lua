-- Journal is the Raids page's first tab: a journal for raid planning and checking drops on the fly, laid out as
-- drawers within drawers. Each raid is a drawer of its bosses, and each boss a drawer holding its Loot and its
-- Strategy & Assignments, the plan of the team picked at the top (UI/Strategy.lua). The page's search box searches
-- every instance, boss and item, and short names ("ony", "bd", "hyjal") find an instance; a search opens the
-- drawers that hold a match and shows only the matching drops. On entering an instance GHOST knows, its drawer
-- opens and says Here. Raid drops can go on the Soft reserves wishlist from here. Parker, 2026-12-11 and 12-12.

local ADDON, ns = ...
local UI = ns.UI

local ROW_HEIGHT = 22
local RAID_HEIGHT = 36
local BOSS_HEIGHT = 26
local SUB_HEIGHT = 22
local TOP_HEIGHT = 28
local INDENT = 14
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

local PLUS = "Interface\\Buttons\\UI-PlusButton-Up"
local MINUS = "Interface\\Buttons\\UI-MinusButton-Up"

-- Which drawers are open is kept per character. Raids start shut, except the one the player is in.
local function opened()
    char().raidsOpen = char().raidsOpen or {}
    return char().raidsOpen
end

local function isOpen(key) return opened()[key] == true end
local function setOpen(key, on) opened()[key] = on or nil end

function UI.BuildJournal(parent)
    local view = CreateFrame("Frame", nil, parent)
    view:SetAllPoints()
    view.query = ""
    view.ghostJournal = true
    local here = J().Current()
    if here then setOpen("r:" .. here, true) end

    -- The strip on top: whose plans the drawers show, and a button that shuts every drawer.
    local top = CreateFrame("Frame", nil, view)
    top:SetPoint("TOPLEFT")
    top:SetPoint("TOPRIGHT")
    top:SetHeight(TOP_HEIGHT)
    local teamLabel = UI:Text(top, "GameFontNormal", "Plans for")
    teamLabel:SetPoint("LEFT", 4, 0)
    view.team = UI:Dropdown(top, 180, UI.StrategyTeams, function(id)
        UI.SetStrategyTeam(id)
        view:Refresh()
    end)
    view.team:SetPoint("LEFT", teamLabel, "RIGHT", 8, 0)
    view.noTeam = UI:Text(top, "GameFontDisable", "No teams yet")
    view.noTeam:SetPoint("LEFT", teamLabel, "RIGHT", 8, 0)
    view.foldAll = UI:FlatButton(top, "Fold all", 80, function()
        local o = opened()
        for k in pairs(o) do o[k] = nil end
        view:Refresh()
    end)
    view.foldAll:SetPoint("RIGHT", -20, 0)
    view.sub = UI:Text(top, "GameFontDisable")
    view.sub:SetPoint("RIGHT", view.foldAll, "LEFT", -12, 0)

    local scroll = UI:Scroll(view, 600)
    scroll:SetPoint("TOPLEFT", 0, -(TOP_HEIGHT + 4))
    scroll:SetPoint("BOTTOMRIGHT")
    scroll:EdgeToEdge(20, 0)
    view.scroll = scroll
    local list = scroll.content
    view.empty = UI:Text(view, "GameFontDisableLarge")
    view.empty:SetPoint("CENTER", scroll, "CENTER")

    -- Rows come from pools, one per kind, and each refresh lays out the ones it needs from the top down.
    local pools = { raid = {}, boss = {}, sub = {}, item = {} }
    view.pools = pools
    local used, y
    local function take(kind, make)
        used[kind] = used[kind] + 1
        local f = pools[kind][used[kind]]
        if not f then
            f = make()
            pools[kind][used[kind]] = f
        end
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", f.indent or 0, -y)
        f:SetPoint("RIGHT", list, "RIGHT", 0, 0)
        y = y + f:GetHeight() + (f.after or 0)
        f:Show()
        return f
    end

    local function drawerButton(height, indent, paint)
        local b = CreateFrame("Button", nil, list)
        b:SetHeight(height)
        b.indent = indent
        b.bg = b:CreateTexture(nil, "BACKGROUND")
        b.bg:SetAllPoints()
        if paint then UI.Paint(b.bg, paint) else UI.Shade(b.bg, "well") end
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        UI.Shade(hl, "hover")
        b.box = b:CreateTexture(nil, "ARTWORK")
        b.box:SetSize(14, 14)
        b.box:SetPoint("LEFT", 6, 0)
        b.right = UI:Text(b, "GameFontHighlightSmall")
        b.right:SetPoint("RIGHT", -8, 0)
        b.name = UI:Text(b, height > BOSS_HEIGHT and "GameFontNormalLarge" or "GameFontNormal")
        b.name:SetPoint("LEFT", b.box, "RIGHT", 6, 0)
        b.name:SetJustifyH("LEFT")
        b.name:SetWordWrap(false)
        UI:ApplyFonts(b)
        return b
    end

    local function raidRow(inst, open, drops)
        local b = take("raid", function()
            local r = drawerButton(RAID_HEIGHT, 0, "bar")
            r.after = 2
            return r
        end)
        b.box:SetTexture(open and MINUS or PLUS)
        b.name:SetText(inst.name)
        local size = inst.size and (inst.size .. " players, ") or ""
        b.right:SetText((inst.name == here and (UI.Good() .. "Here|r, ") or "") .. size .. #inst.bosses ..
            " bosses, " .. drops .. " drops")
        b.inst = inst.name
        b:SetScript("OnClick", function()
            setOpen("r:" .. inst.name, not isOpen("r:" .. inst.name))
            view:Refresh()
        end)
        return b
    end

    local function bossRow(raid, bossName, open, drops, planned)
        local b = take("boss", function()
            local r = drawerButton(BOSS_HEIGHT, INDENT)
            r.after = 2
            return r
        end)
        b.box:SetTexture(open and MINUS or PLUS)
        b.name:SetText(bossName)
        UI.Tint(b.name, drops > 0 and "gold" or "body")
        b.right:SetText((planned and (UI.Hex("gold") .. "Plan|r, ") or "") .. (drops > 0 and (drops .. " drops")
            or UI.Hex("dim") .. "No drops known|r"))
        b.boss = bossName
        b:SetScript("OnClick", function()
            local key = "b:" .. UI.StrategyKey(raid, bossName)
            setOpen(key, not isOpen(key))
            view:Refresh()
        end)
        return b
    end

    local function subRow(text)
        local h = take("sub", function()
            local r = CreateFrame("Frame", nil, list)
            r:SetHeight(SUB_HEIGHT)
            r.indent = INDENT * 2
            r.after = 2
            r.text = UI:Text(r, "GameFontNormalSmall")
            r.text:SetPoint("LEFT", 6, 0)
            UI.Accent(r.text)
            r.rule = r:CreateTexture(nil, "ARTWORK")
            r.rule:SetHeight(1)
            r.rule:SetPoint("LEFT", r.text, "RIGHT", 8, 0)
            r.rule:SetPoint("RIGHT", -4, 0)
            UI.Shade(r.rule, "rule")
            UI:ApplyFonts(r)
            return r
        end)
        h.text:SetText(text)
        return h
    end

    local function itemRow(k, it, raid)
        local r = take("item", function()
            local f = CreateFrame("Button", nil, list)
            f:SetHeight(ROW_HEIGHT)
            f.indent = INDENT * 2
            f.stripe = f:CreateTexture(nil, "BACKGROUND")
            f.stripe:SetAllPoints()
            UI.Shade(f.stripe, "stripe")
            local hl = f:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints()
            UI.Shade(hl, "hover")
            f.icon = f:CreateTexture(nil, "ARTWORK")
            f.icon:SetSize(18, 18)
            f.icon:SetPoint("LEFT", 6, 0)
            f.want = UI:FlatButton(f, "Wishlist", WISH_WIDTH)
            f.want:SetHeight(18)
            f.want:SetPoint("RIGHT", -4, 0)
            f.typeText = UI:Text(f, "GameFontDisable")
            f.typeText:SetJustifyH("LEFT")
            f.typeText:SetWordWrap(false)
            f.typeText:SetWidth(TYPE_WIDTH - 4)
            f.slot = UI:Text(f, "GameFontDisable")
            f.slot:SetJustifyH("LEFT")
            f.slot:SetWordWrap(false)
            f.slot:SetWidth(SLOT_WIDTH - 4)
            f.text = UI:Text(f, "GameFontHighlight")
            f.text:SetJustifyH("LEFT")
            f.text:SetWordWrap(false)
            f:SetScript("OnEnter", showTip)
            f:SetScript("OnLeave", GameTooltip_Hide)
            f:SetScript("OnClick", itemClick)
            UI:ApplyFonts(f)
            return f
        end)
        r.stripe:SetShown(k % 2 == 0)
        local text, icon, slot, itemType = itemParts(it)
        r.itemId = it.id
        r.icon:SetTexture(icon)
        r.text:SetText(text .. (it.unconfirmed and (UI.Hex("dim") .. ", unconfirmed|r") or ""))
        r.slot:SetText(slot)
        r.typeText:SetText(itemType)
        -- The slot and type sit right of the item, before the Wishlist button when the instance is a raid.
        local wish = raid ~= nil
        local right = wish and (WISH_WIDTH + 8) or 4
        r.typeText:ClearAllPoints()
        r.typeText:SetPoint("RIGHT", -right, 0)
        r.slot:ClearAllPoints()
        r.slot:SetPoint("RIGHT", -(right + TYPE_WIDTH), 0)
        r.text:ClearAllPoints()
        r.text:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
        r.text:SetPoint("RIGHT", -(right + TYPE_WIDTH + SLOT_WIDTH), 0)
        r.want:SetShown(wish)
        if wish then
            r.want:SetOn(UI.Wished and UI.Wished(raid, it.id) ~= nil)
            r.want:SetScript("OnClick", function()
                UI.ToggleWish(raid, it.id)
                view:Refresh()
            end)
        end
        return r
    end

    -- A boss's plan keeps its own panel, so an edit in progress survives a refresh from a guildmate's save.
    view.panels = {}
    local function planPanel(key)
        local p = view.panels[key]
        if not p then
            p = UI.NewStrategyPanel(list, function() view:Refresh() end)
            view.panels[key] = p
        end
        return p
    end

    local function isRaid(name)
        local inst = J().Find(name)
        return inst and inst.kind == "raid" and UI.ToggleWish and name or nil
    end

    -- Open opens a raid's drawer, and a boss's within it when given.
    function view:Open(name, bossName)
        if not name then return end
        setOpen("r:" .. name, true)
        if bossName then setOpen("b:" .. UI.StrategyKey(name, bossName), true) end
        char().journal = name
        self:Refresh()
    end

    function view:IsOpen(name, bossName)
        return isOpen(bossName and ("b:" .. UI.StrategyKey(name, bossName)) or ("r:" .. name))
    end

    function view:SetQuery(text)
        self.query = text or ""
        self:Refresh()
    end

    function view:Refresh()
        here = J().Current()
        used, y = { raid = 0, boss = 0, sub = 0, item = 0 }, 0
        local team = UI.StrategyTeam()
        self.team:SetShown(team ~= nil)
        self.noTeam:SetShown(team == nil)
        if team then self.team:SetValue(team) end
        local searching = self.query ~= ""
        local found = {}
        if searching then
            for _, g in ipairs(J().Search(self.query, UI.ItemWords)) do
                found[g.instance] = found[g.instance] or {}
                found[g.instance][g.boss] = g.items
            end
        end
        local shown, total, places = {}, 0, 0
        for _, inst in ipairs(J().Instances()) do
            local drops, byBoss, order = 0, {}, {}
            for _, g in ipairs(J().Drops(inst.name)) do
                byBoss[g[1]] = g[2]
                drops = drops + #g[2]
            end
            for _, name in ipairs(inst.bosses) do order[#order + 1] = name end
            local listed = {}
            for _, name in ipairs(order) do listed[name] = true end
            for _, g in ipairs(J().Drops(inst.name)) do
                if not listed[g[1]] then order[#order + 1] = g[1] end
            end
            local hits = found[inst.name]
            if not searching or hits then
                places = places + 1
                local open = searching or isOpen("r:" .. inst.name)
                raidRow(inst, open, drops)
                if open then
                    local raid = isRaid(inst.name)
                    for _, name in ipairs(order) do
                        local items = searching and hits[name] or (not searching and byBoss[name]) or nil
                        if not searching or items then
                            local key = UI.StrategyKey(inst.name, name)
                            local bossOpen = searching or isOpen("b:" .. key)
                            bossRow(inst.name, name, bossOpen, #(byBoss[name] or {}),
                                inst.kind == "raid" and UI.HasStrategy(team, key))
                            if bossOpen then
                                subRow("Loot")
                                for k, it in ipairs(items or {}) do
                                    itemRow(k, it, raid)
                                    total = total + 1
                                end
                                if not items or #items == 0 then
                                    local none = subRow("")
                                    none.text:SetText(UI.Hex("dim") .. "No drops known yet|r")
                                end
                                -- Plans are for raids, and a search shows drops only.
                                if inst.kind == "raid" and not searching then
                                    subRow("Strategy & Assignments")
                                    if team then
                                        local p = planPanel(key)
                                        p:ClearAllPoints()
                                        p:SetPoint("TOPLEFT", INDENT * 2 + 6, -y)
                                        p:SetPoint("RIGHT", list, "RIGHT", -6, 0)
                                        local h = p:Fill(team, key, name)
                                        p:SetHeight(h)
                                        p:Show()
                                        shown[p] = true
                                        y = y + h + 8
                                    else
                                        local none = subRow("")
                                        none.text:SetText(UI.Hex("dim") ..
                                            "Plans belong to a team; make one on the Teams page|r")
                                    end
                                end
                            end
                        end
                    end
                    y = y + 6
                end
            end
        end
        for kind, pool in pairs(pools) do
            for i = used[kind] + 1, #pool do pool[i]:Hide() end
        end
        for _, p in pairs(self.panels) do
            if not shown[p] then p:Hide() end
        end
        scroll:Fit(y)
        if searching then
            self.sub:SetText(total .. " drops in " .. places .. (places == 1 and " instance" or " instances"))
        else
            self.sub:SetText("")
        end
        self.empty:SetShown(searching and places == 0)
        self.empty:SetText("No matches")
    end

    -- Entering an instance GHOST knows opens its drawer, once per visit, so shutting it inside is not undone.
    local last = here
    local function moved()
        local now = J().Current()
        if now ~= last then
            last = now
            if now then
                setOpen("r:" .. now, true)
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
