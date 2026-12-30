local ADDON, ns = ...
local ChatFrame_SendTell = ns.ChatFrame_SendTell
local GetItemInfo = ns.GetItemInfo
local GetItemIcon = ns.GetItemIcon
local GetItemQualityColor = ns.GetItemQualityColor
local UI = ns.UI

local ROW_HEIGHT = 20
local REQUESTS_WIDTH = 330
local HOVER = "Interface\\FriendsFrame\\UI-FriendsFrame-HighlightBar-Blue"
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local MATS = { req = "Requester's Materials", crafter = "Crafter's Materials", talk = "Materials Discussion Needed" }
local STATUS = { open = "Open", claimed = "Claimed", crafted = "Crafted", received = "Received",
    cancelled = "Cancelled" }
local STATUS_COLOR = { open = { 1, 0.82, 0 }, claimed = { 0.4, 0.75, 1 }, crafted = { 0.25, 0.85, 0.25 },
    received = { 0.6, 0.6, 0.6 }, cancelled = { 0.6, 0.6, 0.6 } }

local COLUMNS = {
    { key = "item", label = "Item", left = 6, width = 226, pad = 20 },
    { key = "ilvl", label = "iLvl", left = 236, width = 48 },
    { key = "slot", label = "Slot or type", left = 288, width = 94 },
    { key = "prof", label = "Profession", left = 386, width = 100 },
    { key = "crafters", label = "Crafters", left = 490 },
}
local LIB_COLUMNS = {
    { key = "item", label = "Item", left = 6, width = 196, pad = 20 },
    { key = "skill", label = "Skill", left = 206, width = 40 },
    { key = "slot", label = "Slot or type", left = 250, width = 84 },
    { key = "prof", label = "Profession", left = 338, width = 90 },
    { key = "source", label = "Source", left = 432, width = 76 },
    { key = "from", label = "Where", left = 512, width = 236 },
    { key = "crafters", label = "Crafters", left = 752 },
}
local FIND_WIDTH = 40

local page, list, scroll, headerCount, profBar, withoutText, reqScroll, reqFilter, topText
local rows, cards, libRows = {}, {}, {}
local library, libProf, libSelected, libShown = false, nil, nil, {}
local libButton, craftHead, libHead, search
local NONE = {}
local query, profFilter, requestFilter = "", nil, "moving"
local confirmCancel, selected, drawer, openRequest, reqFold, lastMine
local refresh

local function Ledger() return ns.Ledger end
local function me() return ns:PlayerKey() end

local function thingInfo(id)
    if id > 0 then
        local name, link, quality, _, _, _, _, _, _, icon = GetItemInfo(id)
        local r, g, b = 1, 1, 1
        if quality and GetItemQualityColor then r, g, b = GetItemQualityColor(quality) end
        return name or ("Item " .. id), r, g, b, icon or (GetItemIcon and GetItemIcon(id)) or QUESTION, link
    end
    local name, icon
    if C_Spell and C_Spell.GetSpellInfo then
        local info = C_Spell.GetSpellInfo(-id)
        if info then name, icon = info.name, info.iconID end
    elseif GetSpellInfo then
        local n, _, ic = GetSpellInfo(-id)
        name, icon = n, ic
    end
    return name or ("Spell " .. -id), 1, 1, 1, icon or QUESTION, nil
end

local ENCHANT_SLOT = {
    bracer = { "INVTYPE_WRIST", "Wrist" }, bracers = { "INVTYPE_WRIST", "Wrist" },
    boots = { "INVTYPE_FEET", "Feet" }, gloves = { "INVTYPE_HAND", "Hands" }, cloak = { "INVTYPE_CLOAK", "Back" },
    chest = { "INVTYPE_CHEST", "Chest" }, ring = { "INVTYPE_FINGER", "Finger" }, shield = { nil, "Shield" },
    weapon = { nil, "Weapon" }, ["2h weapon"] = { "INVTYPE_2HWEAPON", "Two-Hand" },
}
local CLASS_TYPE = { [0] = "Consumable", [1] = "Bag", [5] = "Reagent", [6] = "Ammo", [7] = "Material", [9] = "Recipe" }
local GOODS_TYPE = { [2] = "Explosive", [3] = "Device" }

local function slotName(global)
    local text = global and _G[global]
    return type(text) == "string" and text ~= "" and text or nil
end

local function slotOf(id)
    local on = (thingInfo(id)):lower():match("^enchant%s+([%w%s]-)%s*[%-:]")
    if on then
        local slot = ENCHANT_SLOT[on]
        return slot and (slotName(slot[1]) or slot[2]) or "Enchant", ""
    end
    if id < 0 then return "Enchant", "" end
    local kind, sub, loc, class, subclass, _
    if ns.GetItemInfoInstant then _, kind, sub, loc, _, class, subclass = ns.GetItemInfoInstant(id) end
    if not kind then _, _, _, _, _, kind, sub, _, loc, _, _, class, subclass = GetItemInfo(id) end
    if loc == "INVTYPE_HOLDABLE" then loc = "INVTYPE_WEAPONOFFHAND" end
    local slot = loc and loc ~= "" and not loc:find("NON_EQUIP", 1, true) and slotName(loc)
    if slot then return slot, sub or "", loc ~= "INVTYPE_BAG" end
    return class == 7 and GOODS_TYPE[subclass] or CLASS_TYPE[class] or kind or "", sub or ""
end

local function levelOf(id)
    local _, _, gear = slotOf(id)
    return gear and select(4, GetItemInfo(id)) or nil
end

local function matches(hay, text)
    for word in text:gmatch("[^,%s]+") do
        if not hay:find(word, 1, true) then return false end
    end
    return true
end

local function searchText(id)
    local slot, sub = slotOf(id)
    return ((thingInfo(id)) .. " " .. slot .. " " .. sub):lower()
end

local function online(key)
    local m = ns.Roster and ns.Roster:Get(key)
    return m and m.online
end

local function crafterName(key)
    local r, g, b = UI.ClassColor(key)
    if not online(key) then r, g, b = 0.5, 0.5, 0.5 end
    return UI.NameLink(key, string.format("|cff%02x%02x%02x%s|r", r * 255, g * 255, b * 255, UI.MemberName(key)))
end

local function sortedCrafters(keys)
    local out = {}
    for _, k in ipairs(keys) do out[#out + 1] = k end
    table.sort(out, function(a, b)
        local x, y = online(a) and 1 or 0, online(b) and 1 or 0
        if x ~= y then return x > y end
        return UI.MemberName(a) < UI.MemberName(b)
    end)
    return out
end

local function dateText(at)
    local _, m, d = Ledger()._civil(math.floor(at / Ledger().DAY))
    return UI.MONTHS[m]:sub(1, 3) .. " " .. d
end

local NO_MATS = "Not shared yet|nA crafter's materials arrive once they open the profession"
local MAT_ROW = 20
local showThing

local function thingTip(frame)
    frame:SetScript("OnEnter", function(self) showThing(self) end)
    frame:SetScript("OnLeave", GameTooltip_Hide)
end

local function madeText(id)
    local mats = ns.Crafting:Mats(id)
    if not mats or not (mats.n or mats.x) then return nil end
    return "makes " .. (mats.n or 1) .. (mats.x and (" to " .. mats.x) or "")
end

local function tipMaterials(id)
    local mats = ns.Crafting:Mats(id)
    if not mats then return end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Materials")
    for i = 1, #mats, 2 do
        local name, r, g, b = thingInfo(mats[i])
        GameTooltip:AddLine(mats[i + 1] .. " " .. name, r, g, b)
    end
end

local function shownName(entry)
    local name, r, g, b, icon = thingInfo(entry.id)
    if entry.spell and (name:match("^Item %d+$") or name:match("^Spell %d+$")) then name = entry.name or name end
    return name, r, g, b, icon
end

local function thingHead(parent)
    local f = CreateFrame("Frame", nil, parent)
    f:SetHeight(36)
    f:EnableMouse(true)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(36, 36)
    f.icon:SetPoint("TOPLEFT")
    f.name = UI:Text(f, "GameFontNormalLarge")
    f.name:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", 8, -2)
    f.name:SetPoint("RIGHT")
    f.name:SetWordWrap(false)
    f.sub = UI:Text(f, "GameFontHighlightSmall")
    f.sub:SetPoint("TOPLEFT", f.name, "BOTTOMLEFT", 0, -3)
    f.slot = UI:Text(f, "GameFontDisableSmall")
    f.slot:SetPoint("TOP", f.sub, "TOP")
    f.slot:SetPoint("RIGHT")
    thingTip(f)
    function f:Fill(entry)
        self.entry = entry
        local name, r, g, b, icon = shownName(entry)
        self.icon:SetTexture(icon)
        self.name:SetText(name)
        self.name:SetTextColor(r, g, b)
        local made = madeText(entry.id)
        local slot = slotOf(entry.id)
        self.sub:SetText(entry.prof .. (made and (" " .. made) or ""))
        self.slot:SetText(slot)
    end
    return f
end

local function materialList(parent)
    local f = CreateFrame("Frame", nil, parent)
    f.rows = {}
    f.none = UI:Text(f, "GameFontDisableSmall", NO_MATS)
    f.none:SetPoint("TOPLEFT", 8, -6)
    f.none:SetPoint("RIGHT", -8, 0)
    f.none:SetWordWrap(true)
    function f:Fill(id, spell)
        local mats = ns.Crafting:Mats(id) or (spell and ns.Crafting:SchematicMats(spell))
        local n = mats and #mats / 2 or 0
        for i = 1, n do
            local r = self.rows[i]
            if not r then
                r = CreateFrame("Frame", nil, self)
                r:SetHeight(MAT_ROW)
                r:SetPoint("TOPLEFT", 0, -(i - 1) * MAT_ROW)
                r:SetPoint("RIGHT")
                r:EnableMouse(true)
                if i % 2 == 0 then
                    local stripe = r:CreateTexture(nil, "BACKGROUND")
                    stripe:SetAllPoints()
                    UI.Shade(stripe, "stripe")
                end
                r.icon = r:CreateTexture(nil, "ARTWORK")
                r.icon:SetSize(16, 16)
                r.icon:SetPoint("LEFT", 8, 0)
                r.count = UI:Text(r, "GameFontHighlight")
                r.count:SetPoint("RIGHT", -10, 0)
                r.name = UI:Text(r, "GameFontHighlight")
                r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
                r.name:SetPoint("RIGHT", r.count, "LEFT", -8, 0)
                r.name:SetWordWrap(false)
                thingTip(r)
                self.rows[i] = r
            end
            local item = mats[i * 2 - 1]
            local name, cr, cg, cb, icon = thingInfo(item)
            r.entry = { id = item }
            r.icon:SetTexture(icon)
            r.name:SetText(name)
            r.name:SetTextColor(cr, cg, cb)
            r.count:SetText(mats[i * 2])
            r:Show()
        end
        for i = n + 1, #self.rows do self.rows[i]:Hide() end
        self.none:SetShown(n == 0)
        self:SetHeight(n > 0 and n * MAT_ROW or 34)
    end
    return f
end

local requestDialog

local function pickDialog()
    local COL, LINE, ROWS = 420, 20, 14
    local dlg = UI:Dialog("New craft request", COL + 2 * (UI.DIALOG_PAD + 2), 420)
    local panel = UI:Panel(dlg.body, "Recipes", COL)
    panel:SetPoint("TOPLEFT")
    local count = UI:Text(panel, "GameFontHighlightSmall")
    count:SetPoint("RIGHT", panel.head, "RIGHT", -8, 0)
    local strip = CreateFrame("Frame")
    panel:AddFrame(strip, 34)
    local box = UI:EditBox(strip, nil, COL - 20)
    box:SetPoint("LEFT", 9, 0)
    box:SetPoint("RIGHT", -9, 0)
    box:SetMaxLetters(64)
    box.ghostTarget = true
    UI.Hint(box, "Search recipes, or shift-click an item")
    local lines, all = {}, {}
    for _, entry in ipairs((ns.Crafting:Index())) do
        local name, r, g, b, icon = thingInfo(entry.id)
        all[#all + 1] = { id = entry.id, name = name, color = { r, g, b }, icon = icon, hay = searchText(entry.id),
            prof = entry.prof }
    end
    table.sort(all, function(x, y)
        if x.name ~= y.name then return x.name < y.name end
        return x.id < y.id
    end)
    local holder = CreateFrame("Frame")
    panel:AddFrame(holder, math.max(1, math.min(#all, ROWS)) * LINE)
    local found = UI:Scroll(holder, COL - 2)
    found:SetPoint("TOPLEFT")
    found:SetPoint("BOTTOMRIGHT")
    UI.UnderBar(found, 24)
    found.none = UI:Text(found.content, "GameFontDisable", "No known recipe matches")
    found.none:SetPoint("LEFT", found.content, "TOPLEFT", 9, -LINE / 2)
    local function line(i)
        if lines[i] then return lines[i] end
        local l = CreateFrame("Button", nil, found.content)
        l:SetHeight(LINE)
        l:SetPoint("TOPLEFT", 0, -(i - 1) * LINE)
        l:SetPoint("RIGHT")
        if i % 2 == 0 then
            local stripe = l:CreateTexture(nil, "BACKGROUND")
            stripe:SetAllPoints()
            UI.Shade(stripe, "stripe")
        end
        local hl = l:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        UI.Shade(hl, "hover")
        l.icon = l:CreateTexture(nil, "ARTWORK")
        l.icon:SetSize(16, 16)
        l.icon:SetPoint("LEFT", 9, 0)
        l.prof = UI:Text(l, "GameFontDisableSmall")
        l.prof:SetPoint("RIGHT", -9, 0)
        l.name = UI:Text(l, "GameFontHighlight")
        l.name:SetPoint("LEFT", l.icon, "RIGHT", 6, 0)
        l.name:SetPoint("RIGHT", l.prof, "LEFT", -8, 0)
        l.name:SetWordWrap(false)
        l:SetScript("OnClick", function(self) requestDialog(self.id) end)
        lines[i] = l
        return l
    end
    local function fill()
        local text, n = strtrim(box:GetText() or ""):lower(), 0
        for _, one in ipairs(all) do
            if matches(one.hay, text) then
                n = n + 1
                local l = line(n)
                l.id = one.id
                l.icon:SetTexture(one.icon)
                l.name:SetText(one.name)
                l.name:SetTextColor(one.color[1], one.color[2], one.color[3])
                l.prof:SetText(one.prof)
                l:Show()
            end
        end
        for i = n + 1, #lines do lines[i]:Hide() end
        found.none:SetShown(n == 0)
        found:Fit(n * LINE)
        count:SetText(n < #all and (n .. " of " .. #all) or (#all .. " recipes"))
        UI:ApplyFonts(found.content)
    end
    box:HookScript("OnTextChanged", fill)
    fill()
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
    UI:FitDialog(dlg, panel)
end

requestDialog = function(id, keep)
    local _, byId = ns.Crafting:Index()
    local entry = id and byId[id]
    if not entry then return pickDialog() end
    keep = keep or {}
    local COL, FIELD, GAP = 400, 220, UI.SECTION_GAP
    local dlg = UI:Dialog("New craft request", COL + 2 * (UI.DIALOG_PAD + 2), 300)
    local body = dlg.body

    local craft = UI:Panel(body, "Craft", COL)
    craft:SetPoint("TOPLEFT")
    UI.PanelButton(craft, "Change", pickDialog)
    local top = CreateFrame("Frame")
    craft:AddFrame(top, 48)
    local thing = thingHead(top)
    thing:SetPoint("LEFT", 9, 0)
    thing:SetPoint("RIGHT", -9, 0)

    local mats = keep.mats or "req"
    local ask = keep.ask or ""
    local knows = {}
    for _, k in ipairs(entry.crafters) do knows[k] = true end
    local note = UI:EditBox(nil, nil, FIELD)

    local send = UI:Panel(body, "Send to", COL)
    send:SetPoint("TOPLEFT", craft, "BOTTOMLEFT", 0, -GAP)
    send:SetFieldWidth(FIELD)
    local crafter = UI:FlatButton(nil, "", FIELD, nil)
    local function pick()
        local state = { mats = mats, ask = ask, note = note:GetText() or "", direct = true }
        UI:PickMembers({ title = "Ask a crafter", single = true, action = "Ask",
            exclude = function(m) return not knows[m.key] or m.key == me() end,
            onPick = function(keys)
                state.ask = keys[1] or state.ask
                requestDialog(id, state)
            end,
            onCancel = function() requestDialog(id, state) end })
    end
    local direct = keep.direct or ask ~= ""
    local seg
    local function showMode()
        seg:SetSelected(direct and "direct" or "open")
        if not direct then
            crafter:SetText("Every crafter who knows it")
            crafter.label:SetTextColor(0.75, 0.75, 0.75)
        elseif ask ~= "" then
            local label = UI.MemberName(ask)
            crafter:SetText(label .. (online(ask) and "" or " (offline)"))
            crafter.label:SetTextColor(UI.ClassColor(ask))
        else
            crafter:SetText("Pick a crafter")
            crafter.label:SetTextColor(1, 0.82, 0)
        end
    end
    seg = UI:Segment(body, FIELD, { { "open", "Open to the guild" }, { "direct", "One crafter" } }, function(v)
        direct = v == "direct"
        if not direct then ask = "" end
        showMode()
        if direct and ask == "" then pick() end
    end)
    crafter:SetScript("OnClick", function()
        direct = true
        pick()
    end)
    send:AddRow("Request", seg, "Open requests reach every crafter who knows it; a direct one reaches one crafter")
    send:AddRow("Crafter", crafter, "Pick a crafter by name")
    showMode()

    local matPanel = UI:Panel(body, "Materials", COL)
    matPanel:SetPoint("TOPLEFT", send, "BOTTOMLEFT", 0, -GAP)
    local matList = materialList(body)

    local form = UI:Panel(body, "Details", COL)
    form:SetPoint("TOPLEFT", matPanel, "BOTTOMLEFT", 0, -GAP)
    form:SetFieldWidth(FIELD)
    local who = UI:Text(form, "GameFontHighlightSmall", "")
    form:AddRow("Crafters", who)
    local matsPick = UI:Dropdown(nil, FIELD, function()
        return { { "req", MATS.req }, { "crafter", MATS.crafter }, { "talk", MATS.talk } }
    end, function(v) mats = v end)
    matsPick:SetValue(mats)
    form:AddRow("Provided by", matsPick, "Who brings the materials")
    note:SetMaxLetters(120)
    UI.Hint(note, "A tip or how many")
    if keep.note and keep.note ~= "" then note:SetText(keep.note) end
    form:AddRow("Note", note)

    dlg.craftBody = body
    dlg.fillCraft = function()
        thing:Fill(entry)
        local names = {}
        for _, k in ipairs(sortedCrafters(entry.crafters)) do names[#names + 1] = crafterName(k) end
        who:SetText((names[1] or "") .. (#names > 1 and (UI.Hex("dim") .. "  +" .. (#names - 1) .. "|r") or ""))
        matList:Fill(id)
        matPanel:Reset()
        matPanel:AddFrame(matList, matList:GetHeight())
        matList:Show()
        UI:FitDialogHeight(dlg, craft:GetHeight() + send:GetHeight() + matPanel:GetHeight() + form:GetHeight()
            + 3 * GAP)
        UI:ApplyFonts(matList)
    end
    openRequest = dlg
    dlg.fillCraft()

    UI:DialogButton(dlg, "Post", function()
        if direct and ask == "" then return UI:DialogError(dlg, "Pick a crafter, or send it open to the guild") end
        local text = strtrim(note:GetText() or "")
        if Ledger():Add("craft.add", { id = Ledger():NewId("c"), item = id, name = (thingInfo(id)), prof = entry.prof,
            mats = mats, note = text ~= "" and text or nil, to = direct and ask ~= "" and ask or nil }) then
            UI:CloseDialog()
        end
    end)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
end
UI._craftRequest = function(id) return requestDialog(id) end

if hooksecurefunc and ChatEdit_InsertLink then
    hooksecurefunc("ChatEdit_InsertLink", function(link)
        local focus = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
        if not focus or not focus.ghostTarget or type(link) ~= "string" then return end
        focus.ghostLink = link
        local name = link:match("%[(.-)%]")
        if name then focus:SetText(name) end
    end)
end

local function tipWhere(entry)
    if not (entry and entry.spell and ns.RecipeBook) then return end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Where to get it")
    local where = ns.RecipeBook:Where(entry)
    for i = 1, math.min(#where, 5) do
        GameTooltip:AddLine(where[i].kind .. ": " .. where[i].text, 1, 1, 1, true)
    end
    if #where > 5 then GameTooltip:AddLine("And " .. (#where - 5) .. " more in the details", 0.6, 0.6, 0.6) end
end

local function entryTip(self)
    if not self.entry then return end
    ns.TipOwner(self)
    local id = self.entry.id
    if id > 0 then GameTooltip:SetHyperlink("item:" .. id) else GameTooltip:SetHyperlink("spell:" .. -id) end
    tipMaterials(id)
    tipWhere(self.entry)
    GameTooltip:Show()
end

local function row(i, lib)
    local pool, columns = lib and libRows or rows, lib and LIB_COLUMNS or COLUMNS
    if pool[i] then return pool[i] end
    local r = CreateFrame("Button", nil, list)
    r:SetHeight(ROW_HEIGHT)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
    r:SetPoint("RIGHT")
    r.stripe = r:CreateTexture(nil, "BACKGROUND")
    r.stripe:SetAllPoints()
    r.stripe:SetColorTexture(1, 1, 1, 0.05)
    UI.RowFill(r.stripe)
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture(HOVER)
    UI.RowFill(hl)
    hl:SetBlendMode("ADD")
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(16, 16)
    r.icon:SetPoint("LEFT", columns[1].left, 0)
    UI.NameLinks(r)
    r.cells = {}
    for _, col in ipairs(columns) do
        local fs = UI:Text(r, "GameFontHighlight")
        fs:SetWordWrap(false)
        fs:SetJustifyH("LEFT")
        fs:SetPoint("LEFT", col.left + (col.key == "item" and 20 or 0), 0)
        local trim = col.key == "item" and 22 or col.key == "from" and FIND_WIDTH + 8 or 4
        if col.width then fs:SetWidth(col.width - trim) else fs:SetPoint("RIGHT", -82, 0) end
        r.cells[col.key] = fs
        if col.key == "from" then
            r.find = UI:Button(r, "Find", FIND_WIDTH, function(self) UI.SetWaypoint(self.point) end)
            r.find:SetHeight(18)
            r.find:SetPoint("LEFT", col.left + col.width - FIND_WIDTH - 6, 0)
            r.find:SetScript("OnEnter", function(self)
                ns.TipOwner(self)
                GameTooltip:AddLine("Find")
                local title = self.point and self.point.title or "it"
                GameTooltip:AddLine("Open the map at " .. title .. " and set a waypoint there", 1, 1, 1, true)
                GameTooltip:Show()
            end)
            r.find:HookScript("OnLeave", GameTooltip_Hide)
        end
    end
    UI.ItemHover(r, entryTip, r.icon, r.cells.item)
    r.selected = r:CreateTexture(nil, "BORDER")
    r.selected:SetAllPoints()
    UI.Shade(r.selected, "selected")
    UI.RowFill(r.selected)
    r.request = UI:Button(r, "Request", 70, function(self)
        local entry = self:GetParent().entry
        if entry then requestDialog(entry.id) end
    end)
    r.request:SetHeight(18)
    r.request:SetPoint("RIGHT", -4, 0)
    r:SetScript("OnClick", function(self)
        local entry = self.entry
        if not entry or UI.LinkToChat(entry.id) then return end
        if entry.spell then
            if libSelected == entry.spell and drawer:IsOpen() then return drawer:Close() end
            libSelected = entry.spell
        else
            if selected == entry.id and drawer:IsOpen() then return drawer:Close() end
            selected = entry.id
        end
        drawer:Open()
        refresh()
    end)
    pool[i] = r
    return r
end

local CARD_LINES = { "Status", "Asked by", "Date", "Crafter", "Materials", "Note" }

local function card(i)
    if cards[i] then return cards[i] end
    local c = CreateFrame("Frame", nil, reqScroll.content)
    local bg = c:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.35)
    UI.NameMouse(c, function(self) return self.by end)
    local head = CreateFrame("Button", nil, c)
    head:SetHeight(20)
    head:SetPoint("TOPLEFT")
    head:SetPoint("TOPRIGHT")
    local headBg = head:CreateTexture(nil, "BACKGROUND")
    headBg:SetAllPoints()
    UI.Paint(headBg, "th")
    c.number = UI:Text(head, "GameFontNormalSmall")
    c.number:SetPoint("LEFT", 6, 0)
    c.item = UI:Text(head, "GameFontHighlightSmall")
    c.item:SetPoint("LEFT", c.number, "RIGHT", 6, 0)
    c.item:SetPoint("RIGHT", -6, 0)
    c.item:SetWordWrap(false)
    UI.ItemHover(head, function(self)
        local id = c.craft and c.craft.item
        if not id then return end
        ns.TipOwner(self)
        if id > 0 then GameTooltip:SetHyperlink("item:" .. id) else GameTooltip:SetHyperlink("spell:" .. -id) end
        tipMaterials(id)
        GameTooltip:Show()
    end, c.item)
    head:SetScript("OnClick", function() UI.LinkToChat(c.craft and c.craft.item) end)
    c.lines = {}
    for k, label in ipairs(CARD_LINES) do
        local l = UI:Text(c, "GameFontDisableSmall", label)
        l:SetPoint("TOPLEFT", c, "TOPLEFT", 6, -(23 + (k - 1) * 15))
        l:SetWidth(68)
        local v = UI:Text(c, "GameFontHighlightSmall")
        v:SetPoint("TOPLEFT", l, "TOPRIGHT", 4, 0)
        v:SetWordWrap(false)
        c.lines[label] = v
    end
    c:SetScript("OnSizeChanged", function(self, w)
        for _, v in pairs(self.lines) do v:SetWidth(math.max(20, (w or 0) - 84)) end
    end)
    c.buttons = {}
    for j = 1, 2 do
        local b = UI:Button(c, "", 80)
        b:SetHeight(20)
        if j == 1 then b:SetPoint("BOTTOMRIGHT", -6, 6) else b:SetPoint("RIGHT", c.buttons[1], "LEFT", -4, 0) end
        c.buttons[j] = b
    end
    c:SetHeight(23 + #CARD_LINES * 15 + 32)
    cards[i] = c
    return c
end

local function step(c, op)
    if op == "cancel" and confirmCancel ~= c.id then
        confirmCancel = c.id
        return refresh()
    end
    confirmCancel = nil
    if not Ledger():Add("craft.step", { id = c.id, op = op }) then ns:Print("Not allowed") end
end

local function actions(c)
    local out = {}
    local mine, claimed = c.by == me(), c.crafter == me()
    if c.status == "open" and not mine and ns.Crafting:CanCraft(me(), c.item) then
        out[#out + 1] = { "Claim", "claim" }
    end
    if c.status == "open" and c.to == me() then out[#out + 1] = { "Decline", "decline" } end
    if c.status == "claimed" and claimed then
        out[#out + 1] = { "Crafted", "done" }
        out[#out + 1] = { "Drop", "drop" }
    end
    if c.status == "crafted" and mine then out[#out + 1] = { "Received", "got" } end
    if (c.status == "open" or c.status == "claimed") and mine and #out < 2 then
        out[#out + 1] = { confirmCancel == c.id and "Confirm" or "Cancel", "cancel" }
    end
    return out
end

local function wanted(c)
    if requestFilter == "moving" then return c.status == "open" or c.status == "claimed" or c.status == "crafted" end
    if requestFilter == "mine" then return c.by == me() or c.crafter == me() or c.to == me() end
    if requestFilter == "can" then return c.status == "open" and ns.Crafting:CanCraft(me(), c.item) end
    if requestFilter == "done" then return c.status == "received" end
    return true
end

local function fillRequests(byId)
    local shown = {}
    for _, c in ipairs(Ledger():Crafts()) do
        if wanted(c) then shown[#shown + 1] = c end
    end
    local y = 0
    for i, c in ipairs(shown) do
        local f = card(i)
        f.craft, f.id, f.by = c, c.id, c.by
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", 0, -y)
        f:SetPoint("RIGHT", reqScroll.content, "RIGHT")
        y = y + f:GetHeight() + 6
        f.number:SetText("#" .. c.n)
        local name, r, g, b = thingInfo(c.item)
        f.item:SetText(c.name or name)
        f.item:SetTextColor(r, g, b)
        local col = STATUS_COLOR[c.status] or { 1, 1, 1 }
        f.lines.Status:SetText(STATUS[c.status] or c.status)
        f.lines.Status:SetTextColor(col[1], col[2], col[3])
        f.lines["Asked by"]:SetText(UI.ColoredName(c.by))
        f.lines.Date:SetText(dateText(c.at))
        f.lines.Crafter:SetTextColor(1, 1, 1)
        if c.crafter then
            f.lines.Crafter:SetText(UI.ColoredName(c.crafter))
        elseif c.to then
            f.lines.Crafter:SetText("Asked " .. UI.ColoredName(c.to))
        elseif c.declined and c.status == "open" then
            f.lines.Crafter:SetText(UI.ColoredName(c.declined) .. " declined so it is open to all")
            f.lines.Crafter:SetTextColor(0.7, 0.7, 0.7)
        else
            local entry = byId[c.item]
            local n = entry and #entry.crafters or 0
            f.lines.Crafter:SetText(n .. (n == 1 and " member can craft" or " members can craft"))
            f.lines.Crafter:SetTextColor(0.7, 0.7, 0.7)
        end
        f.lines.Materials:SetText(MATS[c.mats] or "")
        f.lines.Note:SetText(c.note or "–")
        local acts = actions(c)
        for j, button in ipairs(f.buttons) do
            local a = acts[j]
            button:SetShown(a ~= nil)
            if a then
                button:SetText(a[1])
                button:SetScript("OnClick", function() step(c, a[2]) end)
            end
        end
        f:Show()
    end
    for i = #shown + 1, #cards do cards[i]:Hide() end
    reqScroll.none:SetShown(#shown == 0)
    local room = (reqScroll.side:GetHeight() or 0) - 70 - 130
    reqScroll:SetHeight(math.max(24, math.min(y, math.max(24, room))))
    reqScroll:Fit(y)
    if reqFold then reqFold:Fit() end

    local points, top = Ledger():CraftPoints(), {}
    for key, n in pairs(points) do top[#top + 1] = { key, n } end
    table.sort(top, function(x, y2)
        if x[2] ~= y2[2] then return x[2] > y2[2] end
        return x[1] < y2[1]
    end)
    local lines = {}
    for i = 1, math.min(5, #top) do lines[#lines + 1] = UI.ColoredName(top[i][1]) .. " (" .. top[i][2] .. ")" end
    topText:SetText(#lines > 0 and table.concat(lines, "\n") or "No crafts confirmed yet")
    UI.Tint(topText, #lines > 0 and "body" or "dim")
end

local profKey
local function showPicker(profs, current)
    local key = (library and "L|" or "G|") .. table.concat(profs, "|")
    if key ~= profKey then
        profKey = key
        if profBar.seg then profBar.seg:Hide() end
        profBar.seg = UI:ProfessionPicker(profBar, profs, function(v)
            if library then
                libProf = v ~= "" and v or nil
                scroll:SetVerticalScroll(0)
            else
                profFilter = v ~= "" and v or nil
            end
            refresh()
        end)
        profBar.seg:SetPoint("LEFT")
        if UI.ApplyFonts then UI:ApplyFonts(profBar.seg) end
        profBar.seg:Place()
    end
    profBar.seg:SetSelected(current or "")
end

local function fillProfessions(index)
    local profs, seen = {}, {}
    for _, entry in ipairs(index) do
        if not seen[entry.prof] then
            seen[entry.prof] = true
            profs[#profs + 1] = entry.prof
        end
    end
    table.sort(profs)
    if profFilter and not seen[profFilter] then profFilter = nil end
    showPicker(profs, profFilter)
end

local SORT_VALUE = {
    item = function(entry) return entry.name:lower() end,
    slot = function(entry)
        local slot = slotOf(entry.id)
        return slot ~= "" and slot:lower() or nil
    end,
    ilvl = function(entry) return levelOf(entry.id) end,
    prof = function(entry) return entry.prof:lower() end,
    skill = function(entry) return entry.skill end,
    source = function(entry) return ns.RecipeBook.Kinds(entry):lower() end,
    from = function(entry)
        if not entry.fromKey then
            local first = ns.RecipeBook:Where(entry)[1]
            entry.fromKey = first and first.text:lower() or ""
        end
        return entry.fromKey
    end,
    crafters = function(entry)
        local first = sortedCrafters(entry.crafters)[1]
        return first and UI.MemberName(first):lower() or nil
    end,
}
local craftSorts, craftHeaders, libHeaders = {}, {}, {}
local libSorts = { { key = "prof", dir = 1 }, { key = "skill", dir = 1 } }
local sorts, headers = craftSorts, craftHeaders

local function cycleSort(key)
    for i, s in ipairs(sorts) do
        if s.key == key then
            table.remove(sorts, i)
            if s.dir > 0 then
                s.dir = -1
                table.insert(sorts, 1, s)
            end
            return
        end
    end
    table.insert(sorts, 1, { key = key, dir = 1 })
end

local function sortEntries(entries)
    local values = {}
    for _, entry in ipairs(entries) do
        local v = {}
        for i, s in ipairs(sorts) do v[i] = SORT_VALUE[s.key](entry) end
        values[entry] = v
    end
    table.sort(entries, function(x, y)
        local vx, vy = values[x], values[y]
        for i, s in ipairs(sorts) do
            if vx[i] ~= vy[i] then
                if vx[i] == nil or vy[i] == nil then return vy[i] == nil end
                if s.dir > 0 then return vx[i] < vy[i] end
                return vx[i] > vy[i]
            end
        end
        if x.name ~= y.name then return x.name < y.name end
        return x.id < y.id
    end)
end

local function updateHeaders()
    for _, h in ipairs(headers) do
        local place, dir
        for i, s in ipairs(sorts) do
            if s.key == h.key then place, dir = i, s.dir end
        end
        h.arrow:SetShown(place ~= nil)
        if dir == 1 then h.arrow:SetTexCoord(0, 0.5625, 1, 0) else h.arrow:SetTexCoord(0, 0.5625, 0, 1) end
        h.order:SetShown(place ~= nil and #sorts > 1)
        h.order:SetText(place or "")
    end
end

local function headerTooltip(h)
    if not ns.TipOwner then return end
    ns.TipOwner(h)
    GameTooltip:AddLine(h.label)
    local state, order = "Click to sort", nil
    for i, s in ipairs(sorts) do
        if s.key == h.key then
            state = s.dir > 0 and "Ascending" or "Descending"
            order = #sorts > 1 and ("Sort order: " .. i) or nil
        end
    end
    GameTooltip:AddLine(state, 1, 1, 1)
    if order then GameTooltip:AddLine(order, 1, 1, 1) end
    GameTooltip:Show()
end

local function columnHeader(head, col)
    local h = CreateFrame("Button", nil, head)
    h.key, h.label = col.key, col.label
    h:SetPoint("TOP")
    h:SetPoint("BOTTOM")
    h:SetPoint("LEFT", col.left - 4, 0)
    if col.width then h:SetWidth(col.width) else h:SetPoint("RIGHT", -100, 0) end
    h.text = UI:Text(h, "GameFontNormal", col.label)
    h.text:SetPoint("LEFT", 4 + (col.pad or 0), 0)
    h.arrow = h:CreateTexture(nil, "ARTWORK")
    h.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
    h.arrow:SetSize(9, 8)
    h.arrow:SetPoint("LEFT", h.text, "RIGHT", 2, 0)
    h.arrow:Hide()
    h.order = UI:Text(h, "GameFontNormalSmall")
    h.order:SetPoint("LEFT", h.arrow, "RIGHT", 1, -3)
    h.order:Hide()
    local hl = h:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    UI.Shade(hl, "hover")
    h:SetScript("OnClick", function(self)
        cycleSort(self.key)
        refresh()
        headerTooltip(self)
    end)
    h:SetScript("OnEnter", headerTooltip)
    h:SetScript("OnLeave", GameTooltip_Hide)
    headers[#headers + 1] = h
end

local function libraryName(entry)
    entry.name = entry.name or ns.RecipeBook:Name(entry)
    return entry.name
end

local function libraryHay(entry)
    if not entry.hay then
        local parts = { libraryName(entry), searchText(entry.id), entry.prof, ns.RecipeBook.Kinds(entry) }
        for _, w in ipairs(ns.RecipeBook:Where(entry)) do parts[#parts + 1] = w.text end
        entry.hay = table.concat(parts, " "):lower()
    end
    return entry.hay
end

local function renderLibrary()
    if not library then return end
    local top = scroll:GetVerticalScroll() or 0
    local first = math.max(1, math.floor(top / ROW_HEIGHT) + 1)
    local height = scroll:GetHeight() or 0
    local count = math.ceil((height > ROW_HEIGHT and height or 600) / ROW_HEIGHT) + 1
    for n = 1, count do
        local i = first + n - 1
        local entry = libShown[i]
        local r = row(n, true)
        if entry then
            r:ClearAllPoints()
            r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
            r:SetPoint("RIGHT")
            r.entry = entry
            local name, cr, cg, cb, icon = shownName(entry)
            r.icon:SetTexture(icon)
            r.cells.item:SetText(name)
            r.cells.item:SetTextColor(cr, cg, cb)
            r.cells.skill:SetText(entry.skill > 0 and entry.skill or "")
            r.cells.slot:SetText((slotOf(entry.id)))
            r.cells.prof:SetText(entry.prof)
            r.cells.source:SetText(ns.RecipeBook.Kinds(entry))
            local where = ns.RecipeBook:Where(entry)
            local best = where[1]
            for _, w in ipairs(where) do
                if w.point then
                    best = w
                    break
                end
            end
            local more = #where - 1
            r.cells.from:SetText((best and best.text or "")
                .. (more > 0 and (UI.Hex("dim") .. "  +" .. more .. "|r") or ""))
            r.find.point = best and best.point
            r.find:SetShown(best and best.point ~= nil or false)
            local names = {}
            for _, k in ipairs(sortedCrafters(entry.crafters)) do
                names[#names + 1] = crafterName(k)
            end
            r.cells.crafters:SetText((names[1] or "")
                .. (#names > 1 and (UI.Hex("dim") .. "  +" .. (#names - 1) .. "|r") or ""))
            r.request:SetShown(#entry.crafters > 0)
            r.stripe:SetShown(i % 2 == 0)
            r.selected:SetShown(entry.spell == libSelected)
            r:Show()
        else
            r:Hide()
        end
    end
    for n = count + 1, #libRows do libRows[n]:Hide() end
end

local function fillLibrary(byId)
    showPicker(ns.RecipeBook:Professions(), libProf)
    local shown, lit = {}, {}
    for _, entry in ipairs(ns.RecipeBook:Entries()) do
        local held = byId[entry.id]
        entry.crafters = held and held.crafters or NONE
        libraryName(entry)
        local hay = ""
        if query ~= "" then
            hay = libraryHay(entry)
            for _, k in ipairs(entry.crafters) do hay = hay .. " " .. UI.MemberName(k):lower() end
        end
        if matches(hay, query) then
            lit[entry.prof] = true
            if not libProf or entry.prof == libProf then shown[#shown + 1] = entry end
        end
    end
    profBar.seg:SetLit(lit)
    sortEntries(shown)
    libShown = shown
    for _, r in ipairs(rows) do r:Hide() end
    scroll:Fit(#shown * ROW_HEIGHT)
    renderLibrary()
    scroll.none:Say(#shown == 0 and "No recipes match the search" or nil, "Try another word or profession")
    headerCount:SetText(#shown .. (#shown == 1 and " recipe" or " recipes"))
end

local function fillShared(index)
    fillProfessions(index)
    local shown, lit = {}, {}
    for _, entry in ipairs(index) do
        local hay = ""
        if query ~= "" then
            hay = searchText(entry.id) .. " " .. entry.prof:lower()
            for _, k in ipairs(entry.crafters) do hay = hay .. " " .. UI.MemberName(k):lower() end
        end
        if matches(hay, query) then
            lit[entry.prof] = true
            if not profFilter or entry.prof == profFilter then
                entry.name = thingInfo(entry.id)
                shown[#shown + 1] = entry
            end
        end
    end
    profBar.seg:SetLit(lit)
    sortEntries(shown)
    for _, r in ipairs(libRows) do r:Hide() end
    for i, entry in ipairs(shown) do
        local r = row(i)
        r.entry = entry
        local name, cr, cg, cb, icon = thingInfo(entry.id)
        r.icon:SetTexture(icon)
        r.cells.item:SetText(name)
        r.cells.item:SetTextColor(cr, cg, cb)
        r.cells.ilvl:SetText(levelOf(entry.id) or "")
        r.cells.slot:SetText((slotOf(entry.id)))
        r.cells.prof:SetText(entry.prof)
        local names = {}
        for _, k in ipairs(sortedCrafters(entry.crafters)) do
            names[#names + 1] = crafterName(k)
        end
        r.cells.crafters:SetText((names[1] or "")
            .. (#names > 1 and (UI.Hex("dim") .. "  +" .. (#names - 1) .. "|r") or ""))
        r.stripe:SetShown(i % 2 == 0)
        r.selected:SetShown(entry.id == selected)
        r:Show()
    end
    for i = #shown + 1, #rows do rows[i]:Hide() end
    scroll:Fit(#shown * ROW_HEIGHT)
    if #shown > 0 then
        scroll.none:Say(nil)
    elseif #index == 0 then
        scroll.none:Say("No recipes yet", "Open a profession window to share its recipes with the guild")
    else
        scroll.none:Say("No recipes match the search", "Try another word or profession")
    end
    headerCount:SetText(#shown .. (#shown == 1 and " recipe" or " recipes"))
end

local function knowsRecipe(id)
    for _, ids in pairs(ns.char and ns.char.recipes or {}) do
        for _, x in ipairs(ids) do
            if x == id then return true end
        end
    end
    return false
end

local function mineToDo()
    local key, n = me(), 0
    if not (ns.Ledger and Ledger().Crafts and key) then return 0 end
    for _, c in ipairs(Ledger():Crafts()) do
        local forMe = c.to == key or (not c.to and knowsRecipe(c.item))
        if c.status == "open" and c.by ~= key and c.declined ~= key and forMe then
            n = n + 1
        end
    end
    return n
end

local function updateAlert()
    if not UI.SetTabAlert then return end
    UI:SetTabAlert("crafting", mineToDo() > 0)
end

local function foldForMine()
    local n = mineToDo()
    if reqFold and (lastMine == nil or (n > 0) ~= (lastMine > 0)) then reqFold:SetFolded(n == 0) end
    lastMine = n
end

refresh = function()
    updateAlert()
    if not page or not page:IsVisible() then return end
    foldForMine()
    updateHeaders()
    local index, byId, without = ns.Crafting:Index()
    if library then fillLibrary(byId) else fillShared(index) end
    withoutText:SetText(#without > 0 and (#without .. " without GHOST") or "")
    withoutText.names = without
    fillRequests(byId)
    if drawer:IsOpen() then
        local entry
        if library then
            entry = libSelected and ns.RecipeBook:Load().bySpell[libSelected]
        else
            entry = selected and byId[selected]
        end
        if entry then drawer:Fill(entry) else drawer:Close() end
    end
    if openRequest and openRequest:IsShown() and openRequest.body == openRequest.craftBody then
        openRequest.fillCraft()
    end
    ns.Crafting:AskMats(index)
end

local function setLibrary(on)
    library = on
    libButton:SetSelected(on and "library" or "guild")
    craftHead:SetShown(not on)
    libHead:SetShown(on)
    sorts, headers = on and libSorts or craftSorts, on and libHeaders or craftHeaders
    if drawer:IsOpen() then drawer:Close() end
    scroll:SetVerticalScroll(0)
    refresh()
end

local CRAFTER_LINES = 12
local function buildDrawer()
    drawer = UI:CreateDrawer(page, REQUESTS_WIDTH, { key = "crafting.drawer", min = 280, max = 480 })
    local c = drawer.content
    drawer.thing = thingHead(c)
    drawer.thing:SetPoint("TOPLEFT", 0, -2)
    drawer.thing:SetPoint("RIGHT", -24, 0)
    drawer.whereBar = UI:SectionBar(c, "Where to get it")
    drawer.whereBar:SetPoint("TOPLEFT", 0, -50)
    drawer.whereBar:SetPoint("RIGHT")
    drawer.where = UI:Text(c, "GameFontHighlightSmall")
    drawer.where:SetPoint("TOPLEFT", drawer.whereBar, "BOTTOMLEFT", 8, -6)
    drawer.where:SetPoint("RIGHT", -8, 0)
    drawer.where:SetJustifyH("LEFT")
    drawer.where:SetWordWrap(true)
    drawer.where:SetSpacing(3)
    local matBar = UI:SectionBar(c, "Materials")
    drawer.matBar = matBar
    drawer.mats = materialList(c)
    drawer.mats:SetPoint("TOPLEFT", matBar, "BOTTOMLEFT", 0, -2)
    drawer.mats:SetPoint("RIGHT")
    drawer.whoBar = UI:SectionBar(c, "Crafters")
    drawer.whoBar:SetPoint("TOPLEFT", drawer.mats, "BOTTOMLEFT", 0, -12)
    drawer.whoBar:SetPoint("RIGHT")
    drawer.more = UI:Text(c, "GameFontDisableSmall")
    drawer.who = {}
    drawer.request = UI:Button(c, "Request", 90, function()
        local entry = library and libSelected and ns.RecipeBook:Load().bySpell[libSelected]
        if entry then return requestDialog(entry.id) end
        if selected then requestDialog(selected) end
    end)
    drawer.request:SetPoint("BOTTOMLEFT")
    function drawer:Fill(entry)
        self.thing:Fill(entry)
        local lib = entry.spell ~= nil
        self.whereBar:SetShown(lib)
        self.where:SetShown(lib)
        self.matBar:ClearAllPoints()
        if lib then
            local text = {}
            for _, w in ipairs(ns.RecipeBook:Where(entry)) do
                text[#text + 1] = UI.Hex("gold") .. w.kind .. "|r  " .. w.text
            end
            if entry.skill > 0 then text[#text + 1] = UI.Hex("gold") .. "Skill|r  " .. entry.skill end
            self.where:SetText(table.concat(text, "\n"))
            self.matBar:SetPoint("TOPLEFT", self.where, "BOTTOMLEFT", -8, -10)
        else
            self.matBar:SetPoint("TOPLEFT", 0, -50)
        end
        self.matBar:SetPoint("RIGHT")
        self.mats:Fill(entry.id, entry.spell)
        local keys = sortedCrafters(entry.crafters)
        self.whoBar.right:SetText(#keys)
        local shown = math.min(#keys, CRAFTER_LINES)
        for i = 1, shown do
            local l = self.who[i]
            if not l then
                l = CreateFrame("Frame", nil, c)
                l:SetHeight(22)
                l:SetPoint("TOPLEFT", self.whoBar, "BOTTOMLEFT", 0, -2 - (i - 1) * 22)
                l:SetPoint("RIGHT")
                l.name = UI:Text(l, "GameFontHighlight")
                l.name:SetPoint("LEFT", 8, 0)
                l.whisper = UI:Button(l, "Whisper", 70, function(b)
                    if ChatFrame_SendTell then ChatFrame_SendTell(UI.MemberName(b:GetParent().key)) end
                end)
                l.whisper:SetHeight(18)
                l.whisper:SetPoint("RIGHT", -4, 0)
                UI.NameMouse(l, function(self) return self.key end)
                self.who[i] = l
            end
            local key = keys[i]
            l.key = key
            l.name:SetText(crafterName(key) .. (online(key) and "" or "|cff999999 (offline)|r"))
            l.whisper:SetShown(online(key) and key ~= me() or false)
            l:Show()
        end
        for i = shown + 1, #self.who do self.who[i]:Hide() end
        self.more:SetShown(#keys > shown or #keys == 0)
        self.more:SetText(#keys == 0 and "No guild crafter has shared this recipe yet"
            or ("And " .. (#keys - shown) .. " more"))
        self.request:SetShown(#keys > 0)
        self.more:SetPoint("TOPLEFT", self.whoBar, "BOTTOMLEFT", 8, -6 - shown * 22)
        UI:ApplyFonts(c)
    end
    drawer.onClose = function()
        selected, libSelected = nil, nil
        refresh()
    end
end

local function build(container)
    page = container
    search = UI:CreateSearchBox(page, "Search items and crafters", function(text)
        query = text
        refresh()
    end)
    search.ghostTarget = true
    profBar = CreateFrame("Frame", nil, page.toolbar)
    profBar:SetHeight(24)
    profBar:SetPoint("LEFT", search, "RIGHT", 12, 0)
    profBar:SetPoint("RIGHT", -350, 0)
    libButton = UI:Segment(page.toolbar, 210, { { "guild", "Guild recipes" }, { "library", "Recipe library" } },
        function(v) if (v == "library") ~= library then setLibrary(v == "library") end end)
    libButton:SetPoint("RIGHT", -10, 0)
    libButton:SetSelected("guild")
    libButton.buttons[1]:HookScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:AddLine("Guild recipes")
        GameTooltip:AddLine("The recipes guild members have shared", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    libButton.buttons[2]:HookScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:AddLine("Recipe library")
        GameTooltip:AddLine("Every recipe in the game", 1, 1, 1)
        GameTooltip:AddLine("Where to get it", 1, 1, 1)
        GameTooltip:AddLine("Which guild members know it", 1, 1, 1)
        GameTooltip:Show()
    end)
    for _, b in ipairs(libButton.buttons) do b:HookScript("OnLeave", GameTooltip_Hide) end
    withoutText = page.toolbar:CreateFontString(nil, "ARTWORK", UI.Font("GameFontDisable"))
    withoutText:SetPoint("RIGHT", libButton, "LEFT", -12, 0)
    local tip = CreateFrame("Frame", nil, page.toolbar)
    tip:SetAllPoints(withoutText)
    tip:SetScript("OnEnter", function(self)
        local names = withoutText.names or {}
        if #names == 0 then return end
        ns.TipOwner(self)
        GameTooltip:AddLine("Members without GHOST share no recipes")
        local shown = {}
        for i = 1, math.min(20, #names) do shown[i] = UI.ColoredName(names[i]) end
        for _, name in ipairs(shown) do GameTooltip:AddLine(name, 1, 1, 1) end
        if #names > 20 then GameTooltip:AddLine("And " .. (#names - 20) .. " more", 1, 1, 1) end
        GameTooltip:Show()
    end)
    tip:SetScript("OnLeave", GameTooltip_Hide)

    local side = CreateFrame("Frame", nil, page)
    side:SetPoint("TOPRIGHT", -4, -4)
    side:SetPoint("BOTTOMRIGHT", -4, 4)
    side:SetWidth(REQUESTS_WIDTH)
    local sideBg = side:CreateTexture(nil, "BACKGROUND")
    sideBg:SetAllPoints()
    sideBg:SetColorTexture(0, 0, 0, 0.3)
    local reqBar = UI:SectionBar(side, "Requests")
    reqBar:SetPoint("TOPLEFT")
    reqBar:SetPoint("TOPRIGHT")
    local newButton = UI:Button(reqBar, "New request", 100, function() requestDialog(nil) end)
    newButton:SetHeight(18)
    newButton:SetPoint("RIGHT", -3, 0)
    reqFilter = UI:Dropdown(side, REQUESTS_WIDTH - 27, function()
        return { { "moving", "Open" }, { "mine", "Mine" }, { "can", "Can craft now" },
            { "done", "Completed" } }
    end, function(v)
        requestFilter = v
        refresh()
    end)
    reqFilter:SetPoint("TOPLEFT", reqBar, "BOTTOMLEFT", 6, -6)
    reqFilter:SetPoint("RIGHT", side, "RIGHT", -6, 0)
    reqFilter:SetValue(requestFilter)

    local topBar = UI:SectionBar(side, "Top crafters")
    topBar:SetPoint("RIGHT")
    topText = UI:Text(side, "GameFontHighlightSmall")
    UI.NameLinks(side)
    topText:SetPoint("TOPLEFT", topBar, "BOTTOMLEFT", 8, -6)
    topText:SetPoint("RIGHT", side, "RIGHT", -8, 0)
    topText:SetJustifyH("LEFT")
    topText:SetSpacing(2)

    reqScroll = UI:Scroll(side, REQUESTS_WIDTH - 30)
    reqScroll:SetPoint("TOPLEFT", reqFilter, "BOTTOMLEFT", -2, -8)
    reqScroll:SetPoint("RIGHT", side, "RIGHT", -2, 0)
    reqScroll:SetHeight(24)
    UI.UnderBar(reqScroll, 22)
    reqScroll.none = UI:Text(reqScroll.content, "GameFontDisable", "No requests")
    reqScroll.none:SetPoint("TOPLEFT", 4, -2)
    UI.Tint(reqScroll.none, "dim")
    reqBar:SetPoint("TOPLEFT", 15, 0)
    topBar:SetPoint("TOPLEFT", reqScroll, "BOTTOMLEFT", -4, -8)
    reqScroll.side = side
    reqFold = UI:FoldColumn(side, { key = "crafting.requests", label = "Requests", width = REQUESTS_WIDTH,
        side = "right", resizable = true, min = 220, max = 420,
        hide = { reqBar, reqFilter, topBar, topText, reqScroll } })

    local head = CreateFrame("Frame", nil, page)
    head:SetHeight(20)
    head:SetPoint("TOPLEFT", 4, -4)
    head:SetPoint("RIGHT", side, "LEFT", -8, 0)
    local headBg = head:CreateTexture(nil, "BACKGROUND")
    headBg:SetAllPoints()
    headBg:SetColorTexture(1, 1, 1, 0.06)
    for _, col in ipairs(COLUMNS) do columnHeader(head, col) end
    craftHead = head
    libHead = CreateFrame("Frame", nil, page)
    libHead:SetAllPoints(head)
    headers = libHeaders
    for _, col in ipairs(LIB_COLUMNS) do columnHeader(libHead, col) end
    headers = craftHeaders
    libHead:Hide()
    local countFrame = CreateFrame("Frame", nil, page)
    countFrame:SetAllPoints(head)
    countFrame:SetFrameLevel(head:GetFrameLevel() + 3)
    headerCount = UI:Text(countFrame, "GameFontDisableSmall")
    headerCount:SetPoint("CENTER", countFrame, "RIGHT", -63, 0)
    scroll = UI:Scroll(page, 400)
    scroll:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -2)
    scroll:SetPoint("BOTTOMRIGHT", side, "BOTTOMLEFT", -8, 0)
    UI.UnderBar(scroll, 22, true)
    list = scroll.content
    scroll.none = UI:EmptyState(page)
    scroll.none:SetPoint("CENTER", scroll, "CENTER", 0, 20)
    scroll:HookScript("OnVerticalScroll", renderLibrary)
    scroll:HookScript("OnSizeChanged", renderLibrary)

    buildDrawer()
    showThing = entryTip
    local waiting = false
    ns:On("GET_ITEM_INFO_RECEIVED", function()
        if waiting then return end
        waiting = true
        C_Timer.After(0.5, function()
            waiting = false
            refresh()
        end)
    end)

    page:HookScript("OnShow", refresh)
    ns.RegisterCallback(page, "LEDGER_UPDATED", refresh)
    ns.RegisterCallback(page, "ROSTER_UPDATED", refresh)
    ns.RegisterCallback(page, "RECIPES_CHANGED", refresh)
    refresh()
end

UI:RegisterPage({ key = "crafting", label = "Crafting", order = 60, build = build })

local alertOwner = {}
ns.RegisterCallback(alertOwner, "LEDGER_UPDATED", updateAlert)
ns.RegisterCallback(alertOwner, "RECIPES_CHANGED", updateAlert)

function UI:OpenCrafts(key, prof)
    self:ShowPage("crafting")
    if not search then return end
    if library then setLibrary(false) end
    profFilter = nil
    local text = UI.MemberName(key) .. (prof and (" " .. prof) or "")
    query = text:lower()
    search:SetText(text)
    scroll:SetVerticalScroll(0)
    refresh()
end
