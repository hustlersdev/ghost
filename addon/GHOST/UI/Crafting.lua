-- The Crafting page finds who in the guild can make something. The recipe table lists everything the guild's
-- crafters with GHOST reported, with the profession and the crafters, online ones first, and a row of buttons
-- narrows it to one profession. Clicking a row opens the recipe's details: the item, its materials and its crafters,
-- each online one with a whisper. Beside the table, the Craft requests column holds the guild's requests as cards,
-- with the top crafters under them.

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

-- Recipe columns keep fixed widths, so narrowing the list never shifts them.
local COLUMNS = {
    { key = "item", label = "Item", left = 6, width = 226, pad = 20 },
    { key = "ilvl", label = "iLvl", left = 236, width = 48 },
    { key = "slot", label = "Slot or type", left = 288, width = 94 },
    { key = "prof", label = "Profession", left = 386, width = 100 },
    { key = "crafters", label = "Crafters", left = 490 },
}

local page, list, scroll, headerCount, profBar, withoutText, reqScroll, reqFilter, topText
local rows, cards = {}, {}
local query, profFilter, requestFilter = "", nil, "moving"
local confirmCancel, selected, drawer, openRequest
local refresh

local function Ledger() return ns.Ledger end
local function me() return ns:PlayerKey() end

-- ThingInfo gives the name, colour and icon of what a recipe makes: an item, or an enchant's spell.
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

-- An enchant is named after what it goes on ("Enchant Bracer - Minor Health"), which gives its slot.
local ENCHANT_SLOT = {
    bracer = { "INVTYPE_WRIST", "Wrist" }, bracers = { "INVTYPE_WRIST", "Wrist" },
    boots = { "INVTYPE_FEET", "Feet" }, gloves = { "INVTYPE_HAND", "Hands" }, cloak = { "INVTYPE_CLOAK", "Back" },
    chest = { "INVTYPE_CHEST", "Chest" }, ring = { "INVTYPE_FINGER", "Finger" }, shield = { nil, "Shield" },
    weapon = { nil, "Weapon" }, ["2h weapon"] = { "INVTYPE_2HWEAPON", "Two-Hand" },
}
-- What a thing that is not worn is, by the game's item class. Trade goods also hold engineering's bombs and devices.
local CLASS_TYPE = { [0] = "Consumable", [1] = "Bag", [5] = "Reagent", [6] = "Ammo", [7] = "Material", [9] = "Recipe" }
local GOODS_TYPE = { [2] = "Explosive", [3] = "Device" }

local function slotName(global)
    local text = global and _G[global]
    return type(text) == "string" and text ~= "" and text or nil
end

-- SlotOf says where a crafted thing goes: the slot gear is worn in or an enchant is put on, or else what it is, such
-- as Consumable or Material. The second value is its armour or weapon type, for the search. Both are empty while the
-- game has not loaded the item. The third is true for gear, which is what has an item level worth showing.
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
    -- "Held In Off-hand" is wider than the column, and off hand says the same.
    if loc == "INVTYPE_HOLDABLE" then loc = "INVTYPE_WEAPONOFFHAND" end
    local slot = loc and loc ~= "" and not loc:find("NON_EQUIP", 1, true) and slotName(loc)
    if slot then return slot, sub or "", loc ~= "INVTYPE_BAG" end
    return class == 7 and GOODS_TYPE[subclass] or CLASS_TYPE[class] or kind or "", sub or ""
end

-- LevelOf is the item level of crafted gear, or nothing for an enchant, a consumable or a material.
local function levelOf(id)
    local _, _, gear = slotOf(id)
    return gear and select(4, GetItemInfo(id)) or nil
end

-- Matches says whether every word of the search is somewhere in the text.
local function matches(hay, text)
    for word in text:gmatch("%S+") do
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

-- CrafterName is a crafter's name in their class colour, mixed with grey while they are offline. Mixing keeps the
-- dark class colours readable where dimming would not.
local function crafterName(key)
    local r, g, b = UI.ClassColor(key)
    if not online(key) then r, g, b = (r + 0.6) / 2, (g + 0.6) / 2, (b + 0.6) / 2 end
    return string.format("|cff%02x%02x%02x%s|r", r * 255, g * 255, b * 255, UI.MemberName(key))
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

------------------------------------------------------------------------------------------------------------
-- What a recipe makes and takes
------------------------------------------------------------------------------------------------------------

local NO_MATS = "Not shared yet, a crafter's materials arrive once they open the profession"
local MAT_ROW = 20
local showThing

-- ThingTip gives a frame the item tooltip the recipe rows show, for the thing in its entry.
local function thingTip(frame)
    frame:SetScript("OnEnter", function(self) showThing(self) end)
    frame:SetScript("OnLeave", GameTooltip_Hide)
end

local function madeText(id)
    local mats = ns.Crafting:Mats(id)
    if not mats or not (mats.n or mats.x) then return nil end
    return "makes " .. (mats.n or 1) .. (mats.x and (" to " .. mats.x) or "")
end

-- TipMaterials adds a recipe's materials under the item's own tooltip lines.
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

-- ThingHead is the block at the top of a recipe's details: the icon, the name in its quality's colour, and the slot
-- or type, the profession and how many one craft makes. Hovering it shows the item.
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
    thingTip(f)
    function f:Fill(entry)
        self.entry = entry
        local name, r, g, b, icon = thingInfo(entry.id)
        self.icon:SetTexture(icon)
        self.name:SetText(name)
        self.name:SetTextColor(r, g, b)
        local made = madeText(entry.id)
        local slot = slotOf(entry.id)
        self.sub:SetText((slot ~= "" and (slot .. ", ") or "") .. entry.prof .. (made and (", " .. made) or ""))
    end
    return f
end

-- MaterialList is the list of what a recipe takes, each an icon, a name and a count, as tall as its rows.
local function materialList(parent)
    local f = CreateFrame("Frame", nil, parent)
    f.rows = {}
    f.none = UI:Text(f, "GameFontDisableSmall", NO_MATS)
    f.none:SetPoint("TOPLEFT", 8, -6)
    f.none:SetPoint("RIGHT", -8, 0)
    f.none:SetWordWrap(true)
    function f:Fill(id)
        local mats = ns.Crafting:Mats(id)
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

------------------------------------------------------------------------------------------------------------
-- The request form
------------------------------------------------------------------------------------------------------------

local requestDialog

-- The picker lists the guild's recipes by name under a search box, for a request that did not start from a recipe.
local function pickDialog()
    local WIDTH, LINE = 400, 20
    local dlg = UI:Dialog("New craft request", WIDTH, 420)
    local box = UI:EditBox(dlg.body, nil, WIDTH - 40)
    box:SetPoint("TOPLEFT", 6, -4)
    box:SetMaxLetters(64)
    box.ghostTarget = true
    UI.Hint(box, "Search recipes, or shift-click an item")
    local found = UI:Scroll(dlg.body, WIDTH - 54)
    found:SetPoint("TOPLEFT", 0, -32)
    found:SetPoint("BOTTOMRIGHT", 0, 4)
    UI.UnderBar(found, 24, true)
    found.none = UI:Text(found.content, "GameFontDisable", "No known recipe matches")
    found.none:SetPoint("TOPLEFT", 6, -4)
    local lines, all = {}, {}
    for _, entry in ipairs((ns.Crafting:Index())) do
        local name, r, g, b, icon = thingInfo(entry.id)
        local slot = slotOf(entry.id)
        all[#all + 1] = { id = entry.id, name = name, color = { r, g, b }, icon = icon, hay = searchText(entry.id),
            prof = (slot ~= "" and (slot .. ", ") or "") .. entry.prof }
    end
    table.sort(all, function(x, y)
        if x.name ~= y.name then return x.name < y.name end
        return x.id < y.id
    end)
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
        l.icon:SetPoint("LEFT", 6, 0)
        l.prof = UI:Text(l, "GameFontDisableSmall")
        l.prof:SetPoint("RIGHT", -6, 0)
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
        UI:ApplyFonts(found.content)
    end
    box:HookScript("OnTextChanged", fill)
    fill()
    -- As tall as the guild's recipes need, up to fourteen lines, so a short list leaves no empty well.
    UI:FitDialogHeight(dlg, 32 + math.max(1, math.min(#all, 14)) * LINE + 4)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
end

-- RequestDialog opens the request with its recipe filled in: what it makes, who can make it and what it takes. Only
-- who brings the materials and a note are left to say. Without a recipe the picker comes first.
requestDialog = function(id)
    local _, byId = ns.Crafting:Index()
    local entry = id and byId[id]
    if not entry then return pickDialog() end
    local WIDTH, PAD = 400, 28
    local dlg = UI:Dialog("New craft request", WIDTH, 300)
    local body = dlg.body

    local thing = thingHead(body)
    thing:SetPoint("TOPLEFT", 4, -2)
    thing:SetPoint("RIGHT", -70, 0)
    local change = UI:FlatButton(body, "Change", 60, pickDialog)
    change:SetHeight(20)
    change:SetPoint("TOPRIGHT", 0, -8)

    local matBar = UI:SectionBar(body, "Materials")
    matBar:SetPoint("TOPLEFT", 0, -46)
    matBar:SetPoint("RIGHT")
    local matList = materialList(body)
    matList:SetPoint("TOPLEFT", matBar, "BOTTOMLEFT", 0, -2)
    matList:SetPoint("RIGHT")

    local form = UI:Panel(body, "Request", WIDTH - PAD)
    form:SetPoint("TOPLEFT", matList, "BOTTOMLEFT", 0, -10)
    local who = UI:Text(form, "GameFontHighlightSmall", "")
    who:SetWidth(240)
    who:SetJustifyH("RIGHT")
    who:SetWordWrap(false)
    form:AddRow("Crafters", who)
    local mats = "req"
    local matsPick = UI:Dropdown(nil, 220, function()
        return { { "req", MATS.req }, { "crafter", MATS.crafter }, { "talk", MATS.talk } }
    end, function(v) mats = v end)
    matsPick:SetValue(mats)
    form:AddRow("Provided by", matsPick, "Who brings the materials")
    -- The request is whispered to the crafter picked here, or to every online crafter who knows it. A crafter who is
    -- offline hears about it from their own copy at their next login.
    local ask = ""
    local askPick = UI:Dropdown(nil, 220, function()
        local out = { { "", "Any crafter" } }
        for _, k in ipairs(sortedCrafters(entry.crafters)) do
            local name = UI.MemberName(k)
            if k ~= me() then out[#out + 1] = { k, online(k) and name or (name .. " (offline)") } end
        end
        return out
    end, function(v) ask = v end)
    askPick:SetValue(ask)
    form:AddRow("Ask", askPick, "Online crafters get a whisper, offline ones a notice at login")
    local note = UI:EditBox(nil, nil, 214)
    note:SetMaxLetters(120)
    UI.Hint(note, "A tip or how many")
    form:AddRow("Note", note)

    -- Names and icons the game had not loaded yet arrive a moment later, and the dialog fills them in then.
    dlg.craftBody = body
    dlg.fillCraft = function()
        thing:Fill(entry)
        local names = {}
        for _, k in ipairs(sortedCrafters(entry.crafters)) do names[#names + 1] = crafterName(k) end
        who:SetText(table.concat(names, ", "))
        matList:Fill(id)
        dlg:SetSize(WIDTH, 34 + 46 + 24 + matList:GetHeight() + 10 + form:GetHeight() + 52)
        UI:ApplyFonts(matList)
    end
    openRequest = dlg
    dlg.fillCraft()

    UI:DialogButton(dlg, "Post", function()
        local text = strtrim(note:GetText() or "")
        if Ledger():Add("craft.add", { id = Ledger():NewId("c"), item = id, name = (thingInfo(id)), prof = entry.prof,
            mats = mats, note = text ~= "" and text or nil, to = ask ~= "" and ask or nil }) then
            ns.Crafting:WhisperRequest(id, (thingInfo(id)), mats, text, ask ~= "" and ask or nil)
            UI:CloseDialog()
        end
    end)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
end
UI._craftRequest = function(id) return requestDialog(id) end

-- A shift-clicked link goes into whichever GHOST box has the focus, as the game's own search boxes take it.
if hooksecurefunc and ChatEdit_InsertLink then
    hooksecurefunc("ChatEdit_InsertLink", function(link)
        local focus = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()
        if not focus or not focus.ghostTarget or type(link) ~= "string" then return end
        focus.ghostLink = link
        local name = link:match("%[(.-)%]")
        if name then focus:SetText(name) end
    end)
end

------------------------------------------------------------------------------------------------------------
-- Recipe rows
------------------------------------------------------------------------------------------------------------

local function row(i)
    if rows[i] then return rows[i] end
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
    r.icon:SetPoint("LEFT", COLUMNS[1].left, 0)
    r.cells = {}
    for _, col in ipairs(COLUMNS) do
        local fs = UI:Text(r, "GameFontHighlight")
        fs:SetWordWrap(false)
        fs:SetJustifyH("LEFT")
        fs:SetPoint("LEFT", col.left + (col.key == "item" and 20 or 0), 0)
        if col.width then fs:SetWidth(col.width - (col.key == "item" and 22 or 4)) else fs:SetPoint("RIGHT", -82, 0) end
        r.cells[col.key] = fs
    end
    r:SetScript("OnEnter", function(self)
        if not self.entry then return end
        ns.TipOwner(self)
        local id = self.entry.id
        if id > 0 then GameTooltip:SetHyperlink("item:" .. id) else GameTooltip:SetHyperlink("spell:" .. -id) end
        tipMaterials(id)
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", GameTooltip_Hide)
    r.selected = r:CreateTexture(nil, "BORDER")
    r.selected:SetAllPoints()
    UI.Shade(r.selected, "selected")
    UI.RowFill(r.selected)
    -- Each recipe has its own Request button, as the design has it; a click on the row opens its details.
    r.request = UI:FlatButton(r, "Request", 70, function(self)
        local entry = self:GetParent().entry
        if entry then requestDialog(entry.id) end
    end)
    r.request:SetHeight(18)
    r.request:SetPoint("RIGHT", -4, 0)
    r:SetScript("OnClick", function(self)
        local entry = self.entry
        if not entry then return end
        if selected == entry.id and drawer:IsOpen() then return drawer:Close() end
        selected = entry.id
        drawer:Open()
        refresh()
    end)
    rows[i] = r
    return r
end

------------------------------------------------------------------------------------------------------------
-- Request cards
------------------------------------------------------------------------------------------------------------

local CARD_LINES = { "Status", "Asked by", "Crafter", "Materials", "Note" }

local function card(i)
    if cards[i] then return cards[i] end
    local c = CreateFrame("Frame", nil, reqScroll.content)
    c:SetWidth(REQUESTS_WIDTH - 30)
    local bg = c:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.35)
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
    head:SetScript("OnEnter", function(self)
        local id = c.craft and c.craft.item
        if not id then return end
        ns.TipOwner(self)
        if id > 0 then GameTooltip:SetHyperlink("item:" .. id) else GameTooltip:SetHyperlink("spell:" .. -id) end
        tipMaterials(id)
        GameTooltip:Show()
    end)
    head:SetScript("OnLeave", GameTooltip_Hide)
    c.lines = {}
    local above = head
    for _, label in ipairs(CARD_LINES) do
        local l = UI:Text(c, "GameFontDisableSmall", label)
        l:SetPoint("TOPLEFT", above, "BOTTOMLEFT", above == head and 6 or 0, -3)
        l:SetWidth(68)
        local v = UI:Text(c, "GameFontHighlightSmall")
        v:SetPoint("LEFT", l, "RIGHT", 4, 0)
        v:SetPoint("RIGHT", c, "RIGHT", -6, 0)
        v:SetWordWrap(false)
        c.lines[label] = v
        above = l
    end
    c.buttons = {}
    for j = 1, 2 do
        local b = UI:Button(c, "", 80)
        b:SetHeight(20)
        if j == 1 then b:SetPoint("BOTTOMRIGHT", -6, 6) else b:SetPoint("RIGHT", c.buttons[1], "LEFT", -4, 0) end
        c.buttons[j] = b
    end
    c:SetHeight(20 + #CARD_LINES * 15 + 34)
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

-- Actions gives the buttons a card shows the player, right to left.
local function actions(c)
    local out = {}
    local mine, claimed = c.by == me(), c.crafter == me()
    if c.status == "open" and not mine and ns.Crafting:CanCraft(me(), c.item) then
        out[#out + 1] = { "Claim", "claim" }
    end
    -- A request that names the player can be turned down, which opens it to every crafter.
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
        f.craft, f.id = c, c.id
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", 0, -y)
        y = y + f:GetHeight() + 6
        f.number:SetText("#" .. c.n)
        local name, r, g, b = thingInfo(c.item)
        f.item:SetText(c.name or name)
        f.item:SetTextColor(r, g, b)
        local col = STATUS_COLOR[c.status] or { 1, 1, 1 }
        f.lines.Status:SetText(STATUS[c.status] or c.status)
        f.lines.Status:SetTextColor(col[1], col[2], col[3])
        f.lines["Asked by"]:SetText(UI.ColoredName(c.by) .. ", " .. dateText(c.at))
        if c.crafter then
            f.lines.Crafter:SetText(UI.MemberName(c.crafter))
            f.lines.Crafter:SetTextColor(UI.ClassColor(c.crafter))
        elseif c.to then
            f.lines.Crafter:SetText("Asked " .. UI.MemberName(c.to))
            f.lines.Crafter:SetTextColor(UI.ClassColor(c.to))
        elseif c.declined and c.status == "open" then
            f.lines.Crafter:SetText(UI.MemberName(c.declined) .. " declined, open to all")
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
    -- The list takes what its cards need, up to the column's height less the bars above and Top crafters below.
    local room = (reqScroll.side:GetHeight() or 0) - 70 - 130
    reqScroll:SetHeight(math.max(24, math.min(y, math.max(24, room))))
    reqScroll:Fit(y)

    local points, top = Ledger():CraftPoints(), {}
    for key, n in pairs(points) do top[#top + 1] = { key, n } end
    table.sort(top, function(x, y2)
        if x[2] ~= y2[2] then return x[2] > y2[2] end
        return x[1] < y2[1]
    end)
    local lines = {}
    for i = 1, math.min(5, #top) do lines[#lines + 1] = UI.ColoredName(top[i][1]) .. ", " .. top[i][2] end
    topText:SetText(#lines > 0 and table.concat(lines, "\n") or "No crafts confirmed yet")
    UI.Tint(topText, #lines > 0 and "body" or "dim")
end

------------------------------------------------------------------------------------------------------------
-- Building and refreshing
------------------------------------------------------------------------------------------------------------

-- The profession row is flat buttons in a dark well, All first, rebuilt only when the set of professions changes.
local profKey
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
    local key = table.concat(profs, "|")
    if key ~= profKey then
        profKey = key
        if profBar.seg then profBar.seg:Hide() end
        local choices = { { "", "All" } }
        for _, prof in ipairs(profs) do choices[#choices + 1] = { prof, prof } end
        profBar.seg = UI:Segment(profBar, 60, choices, function(v)
            profFilter = v ~= "" and v or nil
            refresh()
        end)
        profBar.seg:SetPoint("LEFT")
        if UI.ApplyFonts then UI:ApplyFonts(profBar.seg) end
        profBar.seg:Place()
    end
    profBar.seg:SetSelected(profFilter or "")
end

-- Each column sorts by what it shows, and crafters by the name listed first. A row with nothing in the column
-- comes last, whichever way it sorts.
local SORT_VALUE = {
    item = function(entry) return entry.name:lower() end,
    slot = function(entry)
        local slot = slotOf(entry.id)
        return slot ~= "" and slot:lower() or nil
    end,
    ilvl = function(entry) return levelOf(entry.id) end,
    prof = function(entry) return entry.prof:lower() end,
    crafters = function(entry)
        local first = sortedCrafters(entry.crafters)[1]
        return first and UI.MemberName(first):lower() or nil
    end,
}
local sorts, headers = {}, {}

-- Sorts stack as they do on the Roster: a click sorts up, a second down and a third takes the column out, and the
-- column clicked last leads. The item's name settles what is left.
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
        -- The texture's arrow points down, so an ascending sort flips it to point up.
        if dir == 1 then h.arrow:SetTexCoord(0, 0.5625, 1, 0) else h.arrow:SetTexCoord(0, 0.5625, 0, 1) end
        h.order:SetShown(place ~= nil and #sorts > 1)
        h.order:SetText(place or "")
    end
end

local function headerTooltip(h)
    if not ns.TipOwner then return end
    ns.TipOwner(h)
    GameTooltip:AddLine(h.label)
    local state = "Click, sort"
    for i, s in ipairs(sorts) do
        if s.key == h.key then
            state = (s.dir > 0 and "Ascending" or "Descending") .. (#sorts > 1 and (", sort " .. i) or "")
        end
    end
    GameTooltip:AddLine(state, 1, 1, 1)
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

refresh = function()
    if not page or not page:IsVisible() then return end
    updateHeaders()
    local index, byId, without = ns.Crafting:Index()
    fillProfessions(index)
    local shown = {}
    for _, entry in ipairs(index) do
        if not profFilter or entry.prof == profFilter then
            local name = thingInfo(entry.id)
            local hay = ""
            if query ~= "" then
                hay = searchText(entry.id)
                for _, k in ipairs(entry.crafters) do hay = hay .. " " .. UI.MemberName(k):lower() end
            end
            if matches(hay, query) then
                entry.name = name
                shown[#shown + 1] = entry
            end
        end
    end
    sortEntries(shown)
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
        for _, k in ipairs(sortedCrafters(entry.crafters)) do names[#names + 1] = crafterName(k) end
        r.cells.crafters:SetText(table.concat(names, ", "))
        r.stripe:SetShown(i % 2 == 0)
        r.selected:SetShown(entry.id == selected)
        r:Show()
    end
    for i = #shown + 1, #rows do rows[i]:Hide() end
    scroll:Fit(#shown * ROW_HEIGHT)
    scroll.none:SetShown(#shown == 0)
    scroll.none:SetText(#index == 0
        and "No recipes shared yet, a crafter's recipes arrive once they open the profession" or "No matches")
    headerCount:SetText(#shown .. (#shown == 1 and " recipe" or " recipes"))
    withoutText:SetText(#without > 0 and (#without .. " without GHOST") or "")
    withoutText.names = without
    fillRequests(byId)
    if drawer:IsOpen() then
        if selected and byId[selected] then drawer:Fill(byId[selected]) else drawer:Close() end
    end
    if openRequest and openRequest:IsShown() and openRequest.body == openRequest.craftBody then
        openRequest.fillCraft()
    end
    ns.Crafting:AskMats(index)
end

-- The drawer holds one recipe's details: what it makes, what it takes and who can make it.
local CRAFTER_LINES = 12
local function buildDrawer()
    drawer = UI:CreateDrawer(page, REQUESTS_WIDTH)
    local c = drawer.content
    drawer.thing = thingHead(c)
    drawer.thing:SetPoint("TOPLEFT", 0, -2)
    drawer.thing:SetPoint("RIGHT", -24, 0)
    local matBar = UI:SectionBar(c, "Materials")
    matBar:SetPoint("TOPLEFT", 0, -50)
    matBar:SetPoint("RIGHT")
    drawer.mats = materialList(c)
    drawer.mats:SetPoint("TOPLEFT", matBar, "BOTTOMLEFT", 0, -2)
    drawer.mats:SetPoint("RIGHT")
    drawer.whoBar = UI:SectionBar(c, "Crafters")
    drawer.whoBar:SetPoint("TOPLEFT", drawer.mats, "BOTTOMLEFT", 0, -12)
    drawer.whoBar:SetPoint("RIGHT")
    drawer.more = UI:Text(c, "GameFontDisableSmall")
    drawer.who = {}
    drawer.request = UI:Button(c, "Request", 90, function() if selected then requestDialog(selected) end end)
    drawer.request:SetPoint("BOTTOMLEFT")
    function drawer:Fill(entry)
        self.thing:Fill(entry)
        self.mats:Fill(entry.id)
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
                l.whisper = UI:FlatButton(l, "Whisper", 70, function(b)
                    if ChatFrame_SendTell then ChatFrame_SendTell(UI.MemberName(b:GetParent().key)) end
                end)
                l.whisper:SetHeight(18)
                l.whisper:SetPoint("RIGHT", -4, 0)
                self.who[i] = l
            end
            local key = keys[i]
            l.key = key
            l.name:SetText(crafterName(key) .. (online(key) and "" or "|cff999999, offline|r"))
            l.whisper:SetShown(online(key) and key ~= me() or false)
            l:Show()
        end
        for i = shown + 1, #self.who do self.who[i]:Hide() end
        self.more:SetShown(#keys > shown)
        self.more:SetText("And " .. (#keys - shown) .. " more")
        self.more:SetPoint("TOPLEFT", self.whoBar, "BOTTOMLEFT", 8, -6 - shown * 22)
        UI:ApplyFonts(c)
    end
    drawer.onClose = function()
        selected = nil
        refresh()
    end
end

local function build(container)
    page = container
    local search = UI:CreateSearchBox(page, "Search items and crafters", function(text)
        query = text
        refresh()
    end)
    search.ghostTarget = true
    profBar = CreateFrame("Frame", nil, page.toolbar)
    profBar:SetHeight(24)
    profBar:SetPoint("LEFT", search, "RIGHT", 12, 0)
    profBar:SetPoint("RIGHT", -140, 0)
    withoutText = page.toolbar:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    withoutText:SetPoint("RIGHT", -10, 0)
    local tip = CreateFrame("Frame", nil, page.toolbar)
    tip:SetAllPoints(withoutText)
    tip:SetScript("OnEnter", function(self)
        local names = withoutText.names or {}
        if #names == 0 then return end
        ns.TipOwner(self)
        GameTooltip:AddLine("Members without GHOST share no recipes")
        local shown = {}
        for i = 1, math.min(20, #names) do shown[i] = UI.ColoredName(names[i]) end
        GameTooltip:AddLine(table.concat(shown, ", ") .. (#names > 20 and " and more" or ""), 1, 1, 1, true)
        GameTooltip:Show()
    end)
    tip:SetScript("OnLeave", GameTooltip_Hide)

    -- The Craft requests column on the right.
    local side = CreateFrame("Frame", nil, page)
    side:SetPoint("TOPRIGHT", -4, -4)
    side:SetPoint("BOTTOMRIGHT", -4, 4)
    side:SetWidth(REQUESTS_WIDTH)
    local sideBg = side:CreateTexture(nil, "BACKGROUND")
    sideBg:SetAllPoints()
    sideBg:SetColorTexture(0, 0, 0, 0.3)
    local reqBar = UI:SectionBar(side, "Craft requests")
    reqBar:SetPoint("TOPLEFT")
    reqBar:SetPoint("TOPRIGHT")
    local newButton = UI:Button(reqBar, "New request", 100, function() requestDialog(nil) end)
    newButton:SetHeight(18)
    newButton:SetPoint("RIGHT", -3, 0)
    reqFilter = UI:Dropdown(side, REQUESTS_WIDTH - 12, function()
        return { { "moving", "Open" }, { "mine", "Mine" }, { "can", "Can craft now" },
            { "done", "Completed" } }
    end, function(v)
        requestFilter = v
        refresh()
    end)
    reqFilter:SetPoint("TOPLEFT", reqBar, "BOTTOMLEFT", 6, -6)
    reqFilter:SetValue(requestFilter)

    local topBar = UI:SectionBar(side, "Top crafters")
    topBar:SetPoint("RIGHT")
    topText = UI:Text(side, "GameFontHighlightSmall")
    topText:SetPoint("TOPLEFT", topBar, "BOTTOMLEFT", 8, -6)
    topText:SetJustifyH("LEFT")
    topText:SetSpacing(2)

    reqScroll = UI:Scroll(side, REQUESTS_WIDTH - 30)
    reqScroll:SetPoint("TOPLEFT", reqFilter, "BOTTOMLEFT", -2, -8)
    reqScroll:SetPoint("RIGHT", side, "RIGHT", -24, 0)
    reqScroll:SetHeight(24)
    reqScroll.none = UI:Text(reqScroll.content, "GameFontDisable", "No requests")
    reqScroll.none:SetPoint("TOPLEFT", 4, -2)
    UI.Tint(reqScroll.none, "dim")
    reqBar:SetPoint("TOPLEFT", 15, 0)
    -- Top crafters sits straight under the requests, which grow to their cards and scroll past the room left.
    topBar:SetPoint("TOPLEFT", reqScroll, "BOTTOMLEFT", -4, -8)
    reqScroll.side = side
    UI:FoldColumn(side, { key = "crafting.requests", label = "Requests", width = REQUESTS_WIDTH, side = "right",
        hide = { reqBar, reqFilter, topBar, topText, reqScroll } })

    -- The recipe table fills the rest.
    local head = CreateFrame("Frame", nil, page)
    head:SetHeight(20)
    head:SetPoint("TOPLEFT", 4, -4)
    head:SetPoint("RIGHT", side, "LEFT", -8, 0)
    local headBg = head:CreateTexture(nil, "BACKGROUND")
    headBg:SetAllPoints()
    headBg:SetColorTexture(1, 1, 1, 0.06)
    for _, col in ipairs(COLUMNS) do columnHeader(head, col) end
    headerCount = UI:Text(head, "GameFontDisableSmall")
    headerCount:SetPoint("RIGHT", -24, 0)
    scroll = UI:Scroll(page, 400)
    scroll:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -2)
    scroll:SetPoint("BOTTOMRIGHT", side, "BOTTOMLEFT", -8, 0)
    UI.UnderBar(scroll, 22, true)
    list = scroll.content
    scroll.none = UI:Text(list, "GameFontDisable", "")
    scroll.none:SetPoint("TOPLEFT", 8, -6)
    UI.Tint(scroll.none, "dim")

    buildDrawer()
    showThing = row(1):GetScript("OnEnter")
    -- Items the game had not loaded yet arrive a moment later, and the names fill in then.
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
