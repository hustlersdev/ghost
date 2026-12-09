-- The Loot page lists every item the guild recorded, newest first, with who received it and why, the boss and the
-- raid. A filter narrows it to the player's own loot, guild events or one team, and the search box finds a player
-- or an item. Clicking a row opens the item in a drawer, where officers and the night's leadership can correct the
-- award. Officers also choose the guild's loot rule from the toolbar.

local ADDON, ns = ...
local UI = ns.UI

local ROW_HEIGHT = 20
local HEADER_HEIGHT = 20
local DRAWER_WIDTH = 300
local HOVER = "Interface\\FriendsFrame\\UI-FriendsFrame-HighlightBar-Blue"
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

local COLUMNS = {
    { key = "date",   label = "Date",   width = 64 },
    { key = "item",   label = "Item" },
    { key = "to",     label = "Winner", width = 140 },
    { key = "reason", label = "Reason", width = 130 },
    { key = "boss",   label = "Boss",   width = 130 },
    { key = "raid",   label = "Raid",   width = 120 },
}

do
    local left, flex = 0, nil
    for i, col in ipairs(COLUMNS) do
        if not col.width then
            flex = i
            break
        end
        col.left = left
        left = left + col.width
    end
    local right = 0
    for i = #COLUMNS, flex + 1, -1 do
        COLUMNS[i].right = right
        right = right + COLUMNS[i].width
    end
    COLUMNS[flex].left, COLUMNS[flex].right = left, right
end

local function edges(region, parent, col, inset)
    inset = inset or 0
    if col.right and not col.width then
        region:SetPoint("LEFT", parent, "LEFT", col.left + inset, 0)
        region:SetPoint("RIGHT", parent, "RIGHT", -col.right - 2, 0)
    elseif col.right then
        region:SetPoint("LEFT", parent, "RIGHT", -(col.right + col.width) + inset, 0)
        region:SetPoint("RIGHT", parent, "RIGHT", -col.right - 2, 0)
    else
        region:SetPoint("LEFT", parent, "LEFT", col.left + inset, 0)
        region:SetPoint("RIGHT", parent, "LEFT", col.left + col.width - 2, 0)
    end
end

local page, scrollBox, drawer, countText, emptyText, filterButton
local query, filter, selected = "", "all", nil
local refresh
local owner = {}

local function Ledger() return ns.Ledger end
local function me() return ns:PlayerKey() end

------------------------------------------------------------------------------------------------------------
-- How an item reads
------------------------------------------------------------------------------------------------------------

-- ItemInfo gives an item's name, link, quality colour and icon, or a placeholder while the game has not loaded it.
local function itemInfo(id)
    local name, link, quality, _, _, _, _, _, _, icon = GetItemInfo(id)
    local r, g, b = 1, 1, 1
    if quality and GetItemQualityColor then r, g, b = GetItemQualityColor(quality) end
    if not icon and GetItemIcon then icon = GetItemIcon(id) end
    return name or ("Item " .. id), link, r, g, b, icon or QUESTION
end

local function reasonText(item)
    if item.how == "won" then
        local spec = item.spec == "os" and " · OS" or (item.spec == "sr" and " · SR" or "")
        return item.roll and ("Won with " .. item.roll .. spec) or ("Won" .. spec)
    end
    if item.how == "de" then return "Disenchanted" end
    if item.how == "bank" then return "Guild bank" end
    if item.how == "lm" then return "Awarded by LM" end
    return "Looted"
end

local function dateText(at)
    local _, m, d = Ledger()._civil(math.floor(at / Ledger().DAY))
    return UI.MONTHS[m]:sub(1, 3) .. " " .. d
end

local function eventName(item)
    local st = Ledger():State()
    local ev = item.ev and st.events[item.ev]
    if ev then return ev.name end
    local team = item.team and st.teams[item.team]
    if team then return team.name .. " raid night" end
    return nil
end

local function ruleText(teamId)
    local rule, plusOne = Ledger():RuleFor(teamId)
    local name = ({ msos = "MS > OS" })[rule] or rule
    return name .. (plusOne and " +1" or "")
end

------------------------------------------------------------------------------------------------------------
-- Filtering
------------------------------------------------------------------------------------------------------------

local function matches(item)
    if filter == "mine" and item.to ~= me() then return false end
    if filter == "events" and (item.team or not item.ev) then return false end
    if filter ~= "all" and filter ~= "mine" and filter ~= "events" and item.team ~= filter then return false end
    if query == "" then return true end
    local name = itemInfo(item.item)
    local hay = (name .. " " .. UI.MemberName(item.to) .. " " .. (item.boss or "") .. " " .. (item.zone or "")):lower()
    return hay:find(query, 1, true) ~= nil
end

local function filterLabel()
    if filter == "all" then return "All loot" end
    if filter == "mine" then return "Mine" end
    if filter == "events" then return "Guild events" end
    local team = Ledger():State().teams[filter]
    return team and team.name or "All loot"
end

------------------------------------------------------------------------------------------------------------
-- Rows
------------------------------------------------------------------------------------------------------------

local function setupRow(row)
    row:SetHeight(ROW_HEIGHT)
    local hover = row:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetTexture(HOVER)
    hover:SetBlendMode("ADD")
    row.stripe = row:CreateTexture(nil, "BACKGROUND", nil, -1)
    row.stripe:SetAllPoints()
    row.stripe:SetColorTexture(1, 1, 1, 0.05)
    row.selected = row:CreateTexture(nil, "BACKGROUND")
    row.selected:SetAllPoints()
    row.selected:SetColorTexture(1, 0.82, 0, 0.12)
    row.cells = {}
    for _, col in ipairs(COLUMNS) do
        local fs = UI:Text(row, "GameFontHighlight")
        fs:SetWordWrap(false)
        edges(fs, row, col, col.key == "item" and 22 or 4)
        row.cells[col.key] = fs
    end
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16)
    row.icon:SetPoint("LEFT", row, "LEFT", COLUMNS[2].left + 2, 0)
    row:SetScript("OnEnter", function(self)
        if not self.item then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink("item:" .. self.item.item)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
    row:SetScript("OnClick", function(self)
        if not self.item then return end
        if selected == self.item.id and drawer:IsOpen() then
            drawer:Close()
        else
            selected = self.item.id
            UI.FillLootDrawer(self.item)
            drawer:Open()
        end
        refresh()
    end)
end

local function fillRow(row, item)
    row.item = item
    local name, _, r, g, b, icon = itemInfo(item.item)
    local c = row.cells
    c.date:SetText(dateText(item.at))
    c.item:SetText(name)
    c.item:SetTextColor(r, g, b)
    row.icon:SetTexture(icon)
    c.to:SetText(UI.MemberName(item.to))
    c.to:SetTextColor(UI.ClassColor(item.to))
    c.reason:SetText(reasonText(item))
    c.boss:SetText(item.boss or "–")
    c.raid:SetText(item.zone or eventName(item) or "–")
    row.stripe:SetShown(item.rowIndex % 2 == 0 and not (ns.char and ns.char.look and ns.char.look.stripes == false))
    row.selected:SetShown(selected == item.id)
end

------------------------------------------------------------------------------------------------------------
-- The item drawer and the award correction
------------------------------------------------------------------------------------------------------------

local function editAwardDialog(item)
    local WIDTH = 400
    local dlg = UI:Dialog("Edit award", WIDTH, 220)
    local form = UI:Panel(dlg.body, "Award", WIDTH - 28)
    form:SetPoint("TOPLEFT")
    local name, _, r, g, b = itemInfo(item.item)
    local itemText = UI:Text(form, "GameFontHighlight", name)
    itemText:SetTextColor(r, g, b)
    form:AddRow("Item", itemText)
    local now = UI:Text(form, "GameFontHighlight", UI.MemberName(item.to))
    now:SetTextColor(UI.ClassColor(item.to))
    form:AddRow("Now with", now)

    -- Those seen in the night's raid come first, then the rest of the guild by name.
    local to = item.to
    local save
    local pick = UI:Dropdown(nil, 180, function()
        local out, seen = {}, {}
        local run = item.ev and Ledger():Run(item.ev)
        local first = {}
        for key in pairs(run and run.seen or {}) do first[#first + 1] = key end
        table.sort(first, function(x, y) return UI.MemberName(x) < UI.MemberName(y) end)
        for _, key in ipairs(first) do
            out[#out + 1] = { key, UI.MemberName(key) }
            seen[key] = true
        end
        local rest = {}
        for _, m in ipairs(ns.Roster and ns.Roster:GetMembers() or {}) do
            if not seen[m.key] then rest[#rest + 1] = m end
        end
        table.sort(rest, function(x, y) return (x.name or x.key) < (y.name or y.key) end)
        for _, m in ipairs(rest) do out[#out + 1] = { m.key, m.name or m.key } end
        return out
    end, function(v)
        to = v
        save()
    end)
    pick:SetValue(to)
    form:AddRow("Give to", pick, "Raid first · then the guild")
    local why = UI:EditBox(nil, nil, 180)
    why:SetMaxLetters(120)
    form:AddRow("Reason", why, "Needed to save")
    dlg:SetHeight(34 + form:GetHeight() + 56)
    UI:DialogError(dlg, "")
    local saveButton = UI:DialogButton(dlg, "Save", function()
        local reason = strtrim(why:GetText() or "")
        if Ledger():Add("loot.edit", { id = item.id, to = to, why = reason }) then
            UI:CloseDialog()
        else
            UI:DialogError(dlg, "Not allowed")
        end
    end)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
    -- Save stays off until a different player is picked and a reason is written.
    save = function()
        saveButton:SetEnabled(to ~= item.to and strtrim(why:GetText() or "") ~= "")
    end
    why:SetScript("OnTextChanged", save)
    save()
end

local function buildDrawer()
    drawer = UI:CreateDrawer(page, DRAWER_WIDTH)
    local c = drawer.content
    drawer.icon = c:CreateTexture(nil, "ARTWORK")
    drawer.icon:SetSize(36, 36)
    drawer.icon:SetPoint("TOPLEFT", 0, -2)
    drawer.name = UI:Text(c, "GameFontNormalLarge")
    drawer.name:SetPoint("TOPLEFT", drawer.icon, "TOPRIGHT", 8, 0)
    drawer.name:SetPoint("RIGHT", -24, 0)
    drawer.name:SetWordWrap(true)
    drawer.sub = UI:Text(c, "GameFontHighlightSmall")
    drawer.sub:SetPoint("TOPLEFT", drawer.name, "BOTTOMLEFT", 0, -4)
    drawer.sub:SetPoint("RIGHT")

    drawer.rows = {}
    local above = drawer.icon
    for i, label in ipairs({ "Winner", "Reason", "Boss", "Raid", "Night", "Loot master", "Rule" }) do
        local l = UI:Text(c, "GameFontNormal", label)
        l:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, i == 1 and -16 or -6)
        l:SetWidth(96)
        local v = UI:Text(c, "GameFontHighlight")
        v:SetPoint("LEFT", l, "RIGHT", 4, 0)
        v:SetPoint("RIGHT", c, "RIGHT")
        v:SetWordWrap(false)
        drawer.rows[label] = v
        above = l
    end

    drawer.editsBar = UI:SectionBar(c, "Edits")
    drawer.editsBar:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -16)
    drawer.editsBar:SetPoint("RIGHT", c, "RIGHT")
    drawer.edits = UI:Text(c, "GameFontHighlightSmall")
    drawer.edits:SetPoint("TOPLEFT", drawer.editsBar, "BOTTOMLEFT", 4, -6)
    drawer.edits:SetPoint("RIGHT", c, "RIGHT")
    drawer.edits:SetJustifyV("TOP")
    drawer.edits:SetSpacing(3)

    drawer.edit = UI:Button(c, "Edit award", 110, function()
        local item = selected and Ledger():State().loot[selected]
        if item then editAwardDialog(item) end
    end)
    drawer.edit:SetPoint("BOTTOMLEFT", 0, 0)

    drawer.onClose = function()
        selected = nil
        refresh()
    end
end

function UI.FillLootDrawer(item)
    local name, _, r, g, b, icon = itemInfo(item.item)
    drawer.icon:SetTexture(icon)
    drawer.name:SetText(name)
    drawer.name:SetTextColor(r, g, b)
    drawer.sub:SetText(dateText(item.at) .. (item.zone and (" · " .. item.zone) or ""))
    local rows = drawer.rows
    rows.Winner:SetText(UI.MemberName(item.to))
    rows.Winner:SetTextColor(UI.ClassColor(item.to))
    rows.Reason:SetText(reasonText(item) .. (item.n and item.n > 0 and (" · " .. item.n .. " rolled") or ""))
    rows.Boss:SetText(item.boss or "–")
    rows.Raid:SetText(item.zone or "–")
    rows.Night:SetText(eventName(item) or "None recorded")
    rows["Loot master"]:SetText(UI.MemberName(item.by))
    rows.Rule:SetText(ruleText(item.team))
    local lines = {}
    for _, e in ipairs(item.edits or {}) do
        lines[#lines + 1] = dateText(e.at) .. " · " .. UI.MemberName(e.from) .. " to " .. UI.MemberName(e.to) ..
            " · " .. e.why .. " · " .. UI.MemberName(e.by)
    end
    drawer.edits:SetText(#lines > 0 and table.concat(lines, "\n") or "None")
    drawer.edit:SetShown(Ledger():MayRecordLoot(item.ev))
end

------------------------------------------------------------------------------------------------------------
-- The loot rule
------------------------------------------------------------------------------------------------------------

local QUALITY_CHOICES = { { 2, "Uncommon and up" }, { 3, "Rare and up" }, { 4, "Epic and up" },
    { 5, "Legendary only" } }

local function ruleDialog()
    local WIDTH = 400
    local dlg = UI:Dialog("Loot rule · Guild", WIDTH, 220)
    local form = UI:Panel(dlg.body, "Guild loot", WIDTH - 28)
    form:SetPoint("TOPLEFT")
    local st = Ledger():State().lootRule
    local rule, plusOne, quality = st.rule, st.plusOne == "on", st.quality
    local rulePick = UI:Dropdown(nil, 180, function() return { { "msos", "Main spec over off spec" } } end,
        function(v) rule = v end)
    rulePick:SetValue(rule)
    form:AddRow("Rule", rulePick, "Soft reserve and DKP to follow")
    local plus = CreateFrame("CheckButton", nil, nil, "UICheckButtonTemplate")
    plus:SetSize(24, 24)
    plus:SetChecked(plusOne)
    plus:SetScript("OnClick", function(self) plusOne = self:GetChecked() and true or false end)
    form:AddRow("+1", plus, "Each main spec win counts against the next roll · teams may choose their own")
    local qPick = UI:Dropdown(nil, 180, function() return QUALITY_CHOICES end, function(v) quality = v end)
    qPick:SetValue(quality)
    form:AddRow("Record", qPick, "Lowest quality kept in loot history")
    dlg:SetHeight(34 + form:GetHeight() + 56)
    UI:DialogError(dlg, "")
    UI:DialogButton(dlg, "Save", function()
        if Ledger():Add("loot.rule", { rule = rule, plusOne = plusOne and "on" or "off", quality = quality }) then
            UI:CloseDialog()
        else
            UI:DialogError(dlg, "Officers only")
        end
    end)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
end

------------------------------------------------------------------------------------------------------------
-- Building and refreshing
------------------------------------------------------------------------------------------------------------

refresh = function()
    if not page or not page:IsVisible() then return end
    local all = Ledger():Loot()
    local list = {}
    for _, item in ipairs(all) do
        if matches(item) then
            list[#list + 1] = item
            item.rowIndex = #list
        end
    end
    scrollBox:SetDataProvider(CreateDataProvider(list), ScrollBoxConstants.RetainScrollPosition)
    countText:SetText(#all .. " items · " .. ruleText(nil))
    emptyText:SetShown(#list == 0)
    emptyText:SetText(#all == 0 and "No loot recorded" or "No matches")
    filterButton:SetText(filterLabel())
    page.rule:SetShown(Ledger():IsOfficerKey(me()))
    if selected then
        local item = Ledger():State().loot[selected]
        if item and drawer:IsOpen() then UI.FillLootDrawer(item) elseif drawer:IsOpen() then drawer:Close() end
    end
end

local function build(container, toolbar)
    page = container
    UI:CreateSearchBox(page, "Search items and players", function(text)
        query = text
        refresh()
    end)
    filterButton = UI:Button(toolbar, "All loot", 130, function(self)
        local items = {
            { "All loot", function() filter = "all"; refresh() end, checked = filter == "all" },
            { "Mine", function() filter = "mine"; refresh() end, checked = filter == "mine" },
            { "Guild events", function() filter = "events"; refresh() end, checked = filter == "events" },
        }
        for id, team in pairs(Ledger():State().teams) do
            items[#items + 1] = { team.name, function() filter = id; refresh() end, checked = filter == id }
        end
        UI:Menu(self, items)
    end)
    filterButton:SetPoint("LEFT", 250, 0)
    page.rule = UI:Button(toolbar, "Loot rule", 100, ruleDialog)
    page.rule:SetPoint("RIGHT", -8, 0)
    countText = toolbar:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    countText:SetPoint("RIGHT", page.rule, "LEFT", -12, 0)

    local header = CreateFrame("Frame", nil, page)
    header:SetPoint("TOPLEFT")
    header:SetPoint("TOPRIGHT", -16, 0)
    header:SetHeight(HEADER_HEIGHT)
    local bg = header:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(1, 1, 1, 0.06)
    for _, col in ipairs(COLUMNS) do
        local fs = UI:Text(header, "GameFontNormal", col.label)
        edges(fs, header, col, 4)
    end

    scrollBox = CreateFrame("Frame", nil, page, "WowScrollBoxList")
    scrollBox:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -2)
    scrollBox:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -16, 0)
    local barTemplate = UI.HasTemplate("MinimalScrollBar") and "MinimalScrollBar" or "WowTrimScrollBar"
    local bar = CreateFrame("EventFrame", nil, page, barTemplate)
    bar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 6, 0)
    bar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 6, 0)
    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(ROW_HEIGHT)
    view:SetElementInitializer("Button", function(row, item)
        if not row.cells then setupRow(row) end
        fillRow(row, item)
    end)
    ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, bar, view)

    emptyText = page:CreateFontString(nil, "ARTWORK", "GameFontDisableLarge")
    emptyText:SetPoint("CENTER")
    buildDrawer()

    page:HookScript("OnShow", refresh)
    ns.RegisterCallback(owner, "LEDGER_UPDATED", refresh)
    ns.RegisterCallback(owner, "LOOK_CHANGED", refresh)
    -- Items the game had not loaded yet arrive a moment later, and the rows fill in then.
    local waiting = false
    ns:On("GET_ITEM_INFO_RECEIVED", function()
        if waiting then return end
        waiting = true
        C_Timer.After(0.5, function()
            waiting = false
            refresh()
        end)
    end)
    refresh()
end

-- OpenLoot shows the Loot page with one item open in the drawer, for pages that list loot elsewhere.
function UI:OpenLoot(id)
    self:ShowPage("loot")
    local item = drawer and Ledger():State().loot[id]
    if not item then return end
    selected = id
    UI.FillLootDrawer(item)
    drawer:Open()
    refresh()
end

UI:RegisterPage({ key = "loot", label = "Loot", order = 50, build = build })
