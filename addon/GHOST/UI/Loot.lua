-- The Raids page (key "loot") opens on the Journal (UI/Journal.lua), its raid and boss drawers with each team's
-- plans. Its Loot history tab lists every item the guild recorded, newest first, with who received it and why, the
-- boss and the raid. A filter narrows it to the player's own loot, guild events or one team, and the search box
-- finds a player or an item. Clicking a row opens the item in a drawer, where officers and the night's leadership
-- can correct the award. Officers also choose the guild's loot rule from the toolbar.

local ADDON, ns = ...
local GetItemInfo = ns.GetItemInfo
local GetItemIcon = ns.GetItemIcon
local GetItemQualityColor = ns.GetItemQualityColor
local UI = ns.UI

local ROW_HEIGHT = 22
local HEADER_HEIGHT = 20
local BAR_ROOM = 16 -- kept at the right edge for the scroll bar, which the rows' stripes run under
local DRAWER_WIDTH = 300
local HOVER = "Interface\\FriendsFrame\\UI-FriendsFrame-HighlightBar-Blue"
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

local COLUMNS = {
    { key = "date",   label = "Date",   width = 64 },
    { key = "item",   label = "Item" },
    { key = "to",     label = "Received", width = 130 },
    { key = "reason", label = "Reason", width = 130 },
    { key = "rolls",  label = "Rolls",  width = 50 },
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

local page, scrollBox, drawer, countText, emptyText, filterButton, sorter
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
        local spec = item.spec == "os" and ", OS" or (item.spec == "sr" and ", SR" or "")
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
    local name = ({ msos = "MS > OS", dkp = "DKP" })[rule] or rule
    return name .. (plusOne and " +1" or "")
end

local SORT_VALUE = {
    date = function(item) return item.at end,
    item = function(item) return (itemInfo(item.item)):lower() end,
    to = function(item) return UI.MemberName(item.to):lower() end,
    reason = function(item) return reasonText(item):lower() end,
    boss = function(item) return item.boss and item.boss:lower() or nil end,
    raid = function(item)
        local raid = item.zone or eventName(item)
        return raid and raid:lower() or nil
    end,
}

------------------------------------------------------------------------------------------------------------
-- Filtering
------------------------------------------------------------------------------------------------------------

local function rolledOn(item, key)
    return item.rolls and item.rolls:find(key .. ",", 1, true) ~= nil
end

local function matches(item)
    if filter == "mine" and item.to ~= me() and not rolledOn(item, me()) then return false end
    if filter == "events" and (item.team or not item.ev) then return false end
    if filter ~= "all" and filter ~= "mine" and filter ~= "events" and item.team ~= filter then return false end
    if query == "" then return true end
    local name = itemInfo(item.item)
    local rollers = {}
    for _, r in ipairs(Ledger()._rollsOf(item.rolls)) do rollers[#rollers + 1] = UI.MemberName(r.key) end
    local hay = table.concat({ name, UI.ItemWords(item.item), UI.MemberName(item.to), item.boss or "",
        item.zone or "", table.concat(rollers, " ") }, " "):lower()
    -- Every word has to be there, so "plate legs" finds legs that are plate.
    for word in query:gmatch("%S+") do
        if not hay:find(word, 1, true) then return false end
    end
    return true
end

-- The filter is a view choice, so it is a dropdown as the design has it, not a red action button.
local function filterChoices()
    local out = { { "all", "All loot" }, { "mine", "Mine" }, { "events", "Guild events" } }
    local teams = {}
    for id, team in pairs(Ledger():State().teams) do teams[#teams + 1] = { id, team.name } end
    table.sort(teams, function(a, b) return a[2] < b[2] end)
    for _, t in ipairs(teams) do out[#out + 1] = t end
    return out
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
    -- The row runs under the scroll bar to the page's edge; its cells stay clear of the bar.
    row.inner = CreateFrame("Frame", nil, row)
    row.inner:SetPoint("TOPLEFT")
    row.inner:SetPoint("BOTTOMRIGHT", -BAR_ROOM, 0)
    row.cells = {}
    for _, col in ipairs(COLUMNS) do
        local fs = UI:Text(row, "GameFontHighlight")
        fs:SetWordWrap(false)
        edges(fs, row.inner, col, col.key == "item" and 22 or 4)
        row.cells[col.key] = fs
    end
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16)
    row.icon:SetPoint("LEFT", row, "LEFT", COLUMNS[2].left + 2, 0)
    row:SetScript("OnEnter", function(self)
        if not self.item then return end
        ns.TipOwner(self)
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
    -- The rolls are kept as one text with the award; the column counts them.
    local rolls = type(item.rolls) == "string" and #Ledger()._rollsOf(item.rolls) or 0
    c.rolls:SetText(rolls > 0 and tostring(rolls) or "–")
    c.boss:SetText(item.boss or "–")
    c.raid:SetText(item.zone or eventName(item) or "–")
    row.stripe:SetShown(item.rowIndex % 2 == 0 and not (ns.char and ns.char.look and ns.char.look.stripes == false))
    row.selected:SetShown(selected == item.id)
end

------------------------------------------------------------------------------------------------------------
-- The item drawer and the award correction
------------------------------------------------------------------------------------------------------------

-- Edit award moves an item to another player, picked in the shared member picker, with a reason that is kept in
-- the item's edits. Where the ledger takes a result too, the item can also be marked Disenchanted or Guild bank.
local editAwardDialog
local RESULTS = { { "player", "A player" }, { "de", "Disenchanted" }, { "bank", "Guild bank" } }

editAwardDialog = function(item, state)
    state = state or { to = item.to, why = "", how = "player" }
    local WIDTH = 400
    local dlg = UI:Dialog("Edit award", WIDTH, 220)
    local form = UI:Panel(dlg.body, "Award", WIDTH - 28)
    form:SetPoint("TOPLEFT")
    local name, _, r, g, b = itemInfo(item.item)
    local itemText = UI:Text(form, "GameFontHighlight", name)
    itemText:SetTextColor(r, g, b)
    form:AddRow("Item", itemText)
    local now = UI:Text(form, "GameFontHighlight", UI.MemberName(item.to) .. UI.Hex("dim") .. ", " ..
        reasonText(item) .. "|r")
    now:SetTextColor(UI.ClassColor(item.to))
    form:AddRow("Now", now)

    local why = UI:EditBox(nil, nil, 200)
    local save
    local function reopen()
        state.why = why:GetText() or ""
        editAwardDialog(item, state)
    end
    local takesResult = Ledger().LOOT_EDIT_HOW
    if takesResult then
        local result = UI:Dropdown(nil, 200, RESULTS, function(v)
            state.how = v
            reopen()
        end)
        result:SetValue(state.how)
        form:AddRow("Result", result)
    end
    if state.how == "player" then
        local who = UI:FlatButton(nil, UI.MemberName(state.to), 200, function()
            state.why = why:GetText() or ""
            UI:PickMembers({ title = "Award to", single = true,
                onPick = function(keys)
                    if keys[1] then state.to = keys[1] end
                    editAwardDialog(item, state)
                end,
                onCancel = function() editAwardDialog(item, state) end })
        end)
        who.label:SetTextColor(UI.ClassColor(state.to))
        form:AddRow("Award to", who, "Click to pick a member")
    end
    why:SetMaxLetters(120)
    why:SetText(state.why or "")
    form:AddRow("Reason", why, "Needed to save")
    UI:FitDialog(dlg, form)
    UI:DialogError(dlg, "")
    local saveButton = UI:DialogButton(dlg, "Save", function()
        local data = { id = item.id, to = state.to, why = strtrim(why:GetText() or "") }
        if takesResult then data.how = state.how ~= "player" and state.how or "won" end
        if Ledger():Add("loot.edit", data) then
            UI:CloseDialog()
        else
            UI:DialogError(dlg, "Not allowed")
        end
    end)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
    -- Save stays off until something changes and a reason is written.
    save = function()
        local changed = state.to ~= item.to or (takesResult and state.how ~= "player")
            or (takesResult and item.how ~= "won" and state.how == "player")
        saveButton:SetEnabled(changed and strtrim(why:GetText() or "") ~= "")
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

    drawer.rollsBar = UI:SectionBar(c, "Rolls")
    drawer.rollsBar:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -16)
    drawer.rollsBar:SetPoint("RIGHT", c, "RIGHT")
    drawer.rolls = UI:Text(c, "GameFontHighlightSmall")
    drawer.rolls:SetPoint("TOPLEFT", drawer.rollsBar, "BOTTOMLEFT", 4, -6)
    drawer.rolls:SetPoint("RIGHT", c, "RIGHT")
    drawer.rolls:SetJustifyH("LEFT")
    drawer.rolls:SetJustifyV("TOP")
    drawer.rolls:SetSpacing(3)

    drawer.editsBar = UI:SectionBar(c, "Edits")
    drawer.editsBar:SetPoint("TOPLEFT", drawer.rolls, "BOTTOMLEFT", -4, -12)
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
    drawer.copy = UI:Button(c, "Copy as text", 110, function()
        local item = selected and Ledger():State().loot[selected]
        if item then UI:CopyText("Copy item history", UI.LootText(item)) end
    end)
    drawer.copy:SetPoint("LEFT", drawer.edit, "RIGHT", 6, 0)

    drawer.onClose = function()
        selected = nil
        refresh()
    end
end

-- RollLines gives an item's ranked rolls as text lines, the winner ticked.
function UI.RollLines(item)
    local out = {}
    for i, r in ipairs(Ledger()._rollsOf(item.rolls)) do
        out[#out + 1] = string.format("%d. %s%s, %s, %d%s", i, UI.MemberName(r.key),
            r.key == item.to and " |cff40d040+|r" or "", r.spec == "os" and "Off spec" or "Main spec", r.roll,
            r.count > 0 and (", +" .. r.count) or "")
    end
    return out
end

-- LootText is an item's history as plain text for officers to copy out.
function UI.LootText(item)
    local lines = { (itemInfo(item.item)), dateText(item.at) .. ", " .. (eventName(item) or "No night") ..
        ", " .. (item.boss or "") .. ", " .. (item.zone or ""), "Winner, " .. UI.MemberName(item.to) .. ", " ..
        reasonText(item), "Loot master, " .. UI.MemberName(item.by) }
    for _, l in ipairs(UI.RollLines(item)) do lines[#lines + 1] = (l:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
    for _, e in ipairs(item.edits or {}) do
        lines[#lines + 1] = "Edit, " .. UI.MemberName(e.from) .. " to " .. UI.MemberName(e.to) .. ", " .. e.why
    end
    return table.concat(lines, "\n")
end

function UI.FillLootDrawer(item)
    local name, _, r, g, b, icon = itemInfo(item.item)
    drawer.icon:SetTexture(icon)
    drawer.name:SetText(name)
    drawer.name:SetTextColor(r, g, b)
    drawer.sub:SetText(dateText(item.at) .. (item.zone and (", " .. item.zone) or ""))
    local rows = drawer.rows
    rows.Winner:SetText(UI.MemberName(item.to))
    rows.Winner:SetTextColor(UI.ClassColor(item.to))
    rows.Reason:SetText(reasonText(item) .. (item.n and item.n > 0 and (", " .. item.n .. " rolled") or ""))
    rows.Boss:SetText(item.boss or "–")
    rows.Raid:SetText(item.zone or "–")
    rows.Night:SetText(eventName(item) or (UI.Hex("dim") .. "None recorded|r"))
    rows["Loot master"]:SetText(UI.MemberName(item.by))
    rows.Rule:SetText(ruleText(item.team))
    local lines = {}
    for _, e in ipairs(item.edits or {}) do
        lines[#lines + 1] = dateText(e.at) .. ", " .. UI.MemberName(e.from) .. " to " .. UI.MemberName(e.to) ..
            ", " .. e.why .. ", " .. UI.MemberName(e.by)
    end
    drawer.edits:SetText(#lines > 0 and table.concat(lines, "\n") or (UI.Hex("dim") .. "None|r"))
    drawer.edit:SetShown(Ledger():MayRecordLoot(item.ev))
    drawer.copy:SetShown(Ledger():IsOfficerKey(me()))
    -- The ranked rolls with the winner ticked. An item handed out without a roll names the loot master instead.
    local rolls = {}
    for _, line in ipairs(UI.RollLines(item)) do rolls[#rolls + 1] = line end
    if #rolls == 0 then
        drawer.rollsBar.title:SetText("In the run")
        drawer.rolls:SetText("Loot master, " .. UI.MemberName(item.by))
    else
        drawer.rollsBar.title:SetText("Rolls, " .. #rolls)
        drawer.rolls:SetText(table.concat(rolls, "\n"))
    end
end

------------------------------------------------------------------------------------------------------------
-- The loot rule
------------------------------------------------------------------------------------------------------------

local QUALITY_CHOICES = { { 2, "Uncommon and up" }, { 3, "Rare and up" }, { 4, "Epic and up" },
    { 5, "Legendary only" } }

-- What each rule means, shown under the choices so nobody has to guess from a name.
local RULE_TEXT = {
    msos = "Main spec rolls first, off spec rolls after",
    msos1 = "Main spec rolls first, each main spec win adds 1 and the fewest wins go first, off spec never counts",
    sr = "Reservers roll on their item, nobody reserved it, main spec over off spec",
    dkp = "Highest bid wins, each new bid puts the clock back to 15 seconds, the price comes off the winner's points",
}
local RULE_SHORT = { msos = "MS > OS", msos1 = "MS > OS +1", sr = "Soft reserve", dkp = "DKP" }

-- The loot rule window follows the design's Loot rules panel: the rule, +1 per win and what is recorded, each on
-- its own row, then a box that says in plain words how the picked rule hands out loot, and what is in use now.
local function ruleDialog()
    local WIDTH = 400
    local dlg = UI:Dialog("Guild loot rule", WIDTH, 260)
    local form = UI:Panel(dlg.body, "Guild rule", WIDTH - 28)
    form:SetPoint("TOPLEFT")
    local st = Ledger():State().lootRule
    -- +1 is a loot system of its own, MS > OS +1, kept in the ledger as MS > OS with +1 on.
    local rule, quality = st.rule, st.quality
    if rule == "msos" and st.plusOne == "on" then rule = "msos1" end
    local inUseName = RULE_SHORT[rule] or "MS > OS"
    local explain
    local rulePick = UI:Dropdown(nil, 190, function()
        return { { "msos", "MS > OS" }, { "msos1", "MS > OS +1" }, { "sr", "Soft reserve" },
            { "dkp", "DKP, bids spend points" } }
    end,
        function(v)
            rule = v
            explain()
        end)
    rulePick:SetValue(rule)
    form:AddRow("Loot system", rulePick)
    local qPick = UI:Dropdown(nil, 190, function() return QUALITY_CHOICES end, function(v) quality = v end)
    qPick:SetValue(quality)
    form:AddRow("Record loot", qPick, "Lowest quality kept in loot history")

    -- The box under the rows reads the picked rule back in plain words.
    local box = CreateFrame("Frame", nil, dlg.body)
    box:SetPoint("TOPLEFT", form, "BOTTOMLEFT", 0, -8)
    box:SetPoint("RIGHT", form, "RIGHT")
    local bg = box:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.3)
    local text = UI:Text(box, "GameFontHighlight")
    text:SetPoint("TOPLEFT", 10, -8)
    text:SetPoint("RIGHT", -10, 0)
    text:SetSpacing(4)
    local inUse = UI:Text(dlg.body, "GameFontDisableSmall", "In use, " .. inUseName .. ", teams may set their own")
    inUse:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 2, -8)
    explain = function()
        text:SetText(RULE_TEXT[rule] or RULE_TEXT.msos)
        box:SetHeight(16 + math.max(1, math.ceil((text:GetStringHeight() or 14) / 18)) * 18)
        dlg:SetHeight(34 + form:GetHeight() + 8 + box:GetHeight() + 26 + 46)
    end
    explain()
    UI:DialogError(dlg, "")
    UI:DialogButton(dlg, "Save", function()
        local plus = rule == "msos1" and "on" or "off"
        if Ledger():Add("loot.rule", { rule = rule == "msos1" and "msos" or rule, plusOne = plus, quality = quality })
        then
            UI:CloseDialog()
        else
            UI:DialogError(dlg, "Officers only")
        end
    end)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
end

------------------------------------------------------------------------------------------------------------
-- The loot session
------------------------------------------------------------------------------------------------------------

-- The session sits above the history during a raid: the loot master's items waiting to be rolled on the left, and
-- the roll in progress on the right, ranked by the rule with an Award on every row. Anyone else sees it read only.
local SESSION_ROWS = 6
local session

local function owns(key, itemId)
    for _, item in pairs(Ledger():State().loot) do
        if item.to == key and item.item == itemId then return true end
    end
    return false
end


local function sessionRow(parent, i)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(20)
    row:SetPoint("TOPLEFT", 0, -24 - (i - 1) * 21)
    row:SetPoint("RIGHT")
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.text = UI:Text(row, "GameFontHighlight")
    row.text:SetPoint("LEFT", 4, 0)
    row.text:SetPoint("RIGHT", -84, 0)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    row.right = UI:Text(row, "GameFontHighlightSmall")
    row.right:SetPoint("RIGHT", -4, 0)
    row.button = UI:Button(row, "Award", 64, function() end)
    row.button:SetPoint("RIGHT", -2, 0)
    row.button:SetHeight(18)
    return row
end

local function buildSession()
    session = CreateFrame("Frame", nil, page)
    session:SetPoint("TOPLEFT")
    session:SetPoint("TOPRIGHT", -16, 0)
    session:SetHeight(80)
    session.listBar = UI:SectionBar(session, "Loot to roll")
    session.listBar:SetPoint("TOPLEFT")
    session.listBar:SetPoint("RIGHT", session, "CENTER", -6, 0)
    session.rollBar = UI:SectionBar(session, "Rolling")
    session.rollBar:SetPoint("TOPLEFT", session, "TOP", 6, 0)
    session.rollBar:SetPoint("RIGHT")
    local left = CreateFrame("Frame", nil, session)
    left:SetPoint("TOPLEFT")
    left:SetPoint("BOTTOMRIGHT", session, "BOTTOM", -6, 0)
    local right = CreateFrame("Frame", nil, session)
    right:SetPoint("TOPLEFT", session, "TOP", 6, 0)
    right:SetPoint("BOTTOMRIGHT")
    session.items, session.rolls = {}, {}
    for i = 1, SESSION_ROWS do
        session.items[i] = sessionRow(left, i)
        session.rolls[i] = sessionRow(right, i)
    end
    session.empty = UI:Text(right, "GameFontDisable", "No roll open")
    session.empty:SetPoint("TOPLEFT", 6, -30)
    session.listEmpty = UI:Text(left, "GameFontDisable", "Nothing waiting")
    session.listEmpty:SetPoint("TOPLEFT", 6, -30)
    local function settle(how) return function() ns.Roll:Settle(how) end end
    session.de = UI:Button(right, "Disenchant", 90, settle("de"))
    session.de:SetPoint("BOTTOMLEFT", 0, 2)
    session.bank = UI:Button(right, "Bank", 60, settle("bank"))
    session.bank:SetPoint("LEFT", session.de, "RIGHT", 4, 0)
    session.cancel = UI:Button(right, "Cancel roll", 90, function() ns.Roll:Cancel() end)
    session.cancel:SetPoint("LEFT", session.bank, "RIGHT", 4, 0)
end

-- FillSession shows or hides the session and returns how much room it takes. It shows on every tab of the page
-- while a roll is open or loot waits, so a loot master never has to find it. A new roll closes the item drawer, and
-- while the drawer is open the session stops at its edge, so the drawer never covers Award, Bank or Cancel roll.
local lastRoll
local function fillSession()
    local Roll, Loot = ns.Roll, ns.Loot
    local s = Roll and Roll.session
    local waiting = Loot and Loot:ToRoll() or {}
    local isLm = Roll and Roll:MayRun(me())
    if s and s.id ~= lastRoll and drawer:IsOpen() then drawer:Close() end
    lastRoll = s and s.id
    if not s and #waiting == 0 then
        session:Hide()
        return 0
    end
    session:SetPoint("TOPRIGHT", drawer:IsOpen() and -(DRAWER_WIDTH + 6) or -16, 0)
    session:Show()
    local now = Ledger():Now()
    session.listBar.right:SetText(#waiting > 0 and tostring(#waiting) or "")
    session.listEmpty:SetShown(#waiting == 0)
    for i, row in ipairs(session.items) do
        local it = waiting[i]
        row:SetShown(it ~= nil)
        if it then
            row.text:SetText(it.link or itemInfo(it.item))
            row.right:SetText(UI.TimeLeft(Loot.TRADE_WINDOW - (now - it.at)))
            row.right:SetPoint("RIGHT", isLm and -70 or -4, 0)
            row.button:SetShown(isLm and not s)
            row.button:SetText("Roll off")
            row.button:SetScript("OnClick", function() Roll:Start(it.link) end)
            row:SetScript("OnClick", isLm and function(self)
                UI:Menu(self, {
                    { it.link or "", nil, title = true },
                    { "Roll off", function() Roll:Start(it.link) end },
                    { "Disenchant", function() Loot:Settle(Loot:IndexOf(it.item), nil, { how = "de" }) end },
                    { "Bank", function() Loot:Settle(Loot:IndexOf(it.item), nil, { how = "bank" }) end },
                })
            end or nil)
        end
    end

    local mine = s and s.lm == me() and not s.award
    session.de:SetShown(mine or false)
    session.bank:SetShown(mine or false)
    session.cancel:SetShown(mine or false)
    session.empty:SetShown(not s)
    session.rollBar.title:SetText(s and ("Rolling, " .. (s.link or "")) or "Rolling")
    local ranked = s and Roll:Ranked() or {}
    session.rollBar.right:SetText(s and (s.award and ("Won by " .. UI.MemberName(s.award.to))
        or (#ranked .. " rolled, " .. math.ceil(Roll:TimeLeft()) .. "s")) or "")
    for i, row in ipairs(session.rolls) do
        local r = ranked[i]
        row:SetShown(r ~= nil)
        if r then
            local owned = s.item and owns(r.key, s.item)
            row.text:SetText(i .. ". " .. UI.MemberName(r.key) .. (owned and ", owned" or ""))
            row.text:SetTextColor(UI.ClassColor(r.key))
            row.right:SetText((r.spec == "os" and "OS" or (r.spec == "sr" and "SR" or "MS")) .. ", " .. r.roll ..
                ((r.count or 0) > 0 and (", +" .. r.count) or ""))
            row.right:SetPoint("RIGHT", mine and -70 or -4, 0)
            row.button:SetShown(mine or false)
            row.button:SetText("Award")
            row.button:SetScript("OnClick", function() Roll:Award(r.key) end)
            row:SetScript("OnClick", nil)
        end
    end
    -- The session is as tall as its longest list, so a short wait takes little of the page.
    local shown = math.min(SESSION_ROWS, math.max(2, #waiting, #ranked))
    local height = 24 + shown * 21 + (mine and 28 or 6)
    session:SetHeight(height)
    return height + 6
end

------------------------------------------------------------------------------------------------------------
-- Building and refreshing
------------------------------------------------------------------------------------------------------------

-- Below puts a tab's view under the loot session when it shows.
local function below(f, top)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", 0, -top)
    f:SetPoint("BOTTOMRIGHT")
end

refresh = function()
    if not page or not page:IsVisible() then return end
    -- Officers alone choose the guild's loot rule, so nobody else is shown the button on any tab.
    page.rule:SetShown(Ledger():IsOfficerKey(me()))
    -- The Soft reserves tab glows while a soft reserve night the player is on still has no picks.
    if page.tabs and UI.Glow then UI.Glow(page.tabs.buttons[3], UI.NeedsReserves()) end
    local top = fillSession()
    -- Loot history carries the count of items waiting, as the Officers tabs carry theirs.
    local waiting = ns.Loot and #ns.Loot:ToRoll() or 0
    local historyTab = page.tabs.buttons[2]
    local label = waiting > 0 and ("Loot history " .. waiting) or "Loot history"
    if historyTab:GetText() ~= label then
        historyTab:SetText(label)
        page.tabs:Place()
    end
    if page.tab == "reserves" then
        if page.reserves then
            below(page.reserves, top)
            page.reserves:Refresh()
        end
        return
    end
    if page.tab == "journal" then
        if page.journal then
            below(page.journal, top)
            page.journal:SetQuery(query)
        end
        return
    end
    local all = Ledger():Loot()
    local list = {}
    for _, item in ipairs(all) do
        if matches(item) then list[#list + 1] = item end
    end
    sorter:Apply(list)
    for i, item in ipairs(list) do item.rowIndex = i end
    page.header:SetPoint("TOPLEFT", 0, -top)
    page.header:SetPoint("TOPRIGHT", -16, -top)
    scrollBox.ghostCount = #list
    scrollBox:SetDataProvider(CreateDataProvider(list), ScrollBoxConstants.RetainScrollPosition)
    scrollBox.UpdateBar()
    countText:SetText(#all .. " items, " .. ruleText(nil))
    emptyText:SetShown(#list == 0)
    emptyText:SetText(#all == 0 and "No loot recorded" or "No matches")
    filterButton:SetValue(filter)
    if selected then
        local item = Ledger():State().loot[selected]
        if item and drawer:IsOpen() then UI.FillLootDrawer(item) elseif drawer:IsOpen() then drawer:Close() end
    end
end

local function build(container, toolbar)
    page = container
    page.searchBox = UI:CreateSearchBox(page, "Search items, bosses, players", function(text)
        query = text
        refresh()
    end)
    filterButton = UI:Dropdown(toolbar, 150, filterChoices, function(v)
        filter = v
        refresh()
    end)
    -- Journal, Loot history and Soft reserves are three tabs of the page, like the Games page's Lobbies and
    -- Leaderboard. Journal opens first (Parker, 2026-12-11); the search box serves the Journal and the history.
    page.tab = "journal"
    local history = {}
    local function showTab(v)
        page.tab = v
        page.tabs:SetSelected(v)
        if v == "reserves" and not page.reserves then page.reserves = UI.BuildReserves(page) end
        for _, f in ipairs(history) do f:SetShown(v == "history") end
        page.searchBox:SetShown(v ~= "reserves")
        if page.reserves then page.reserves:SetShown(v == "reserves") end
        if page.journal then page.journal:SetShown(v == "journal") end
        -- The tabs stay put whichever is open; the history's filter sits on the right (Parker, 2026-12-12).
        page.tabs:ClearAllPoints()
        page.tabs:SetPoint("LEFT", page.searchBox, "RIGHT", 12, 0)
        refresh()
    end
    page.showTab = showTab
    page.tabs = UI:Segment(toolbar, 300, { { "journal", "Journal" }, { "history", "Loot history" },
        { "reserves", "Soft reserves" } }, showTab)
    page.rule = UI:Button(toolbar, "Loot rule", 100, ruleDialog)
    page.rule:SetPoint("RIGHT", -8, 0)
    countText = toolbar:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    countText:SetPoint("RIGHT", page.rule, "LEFT", -12, 0)
    filterButton:SetPoint("RIGHT", countText, "LEFT", -12, 0)

    local header = CreateFrame("Frame", nil, page)
    header:SetPoint("TOPLEFT")
    header:SetPoint("TOPRIGHT", -BAR_ROOM, 0)
    page.header = header
    header:SetHeight(HEADER_HEIGHT)
    local bg = header:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT")
    bg:SetPoint("BOTTOMRIGHT", BAR_ROOM, 0)
    UI.Paint(bg, "th")
    -- Every heading but Rolls sorts the list, the way the Roster's do; newest first until one is clicked.
    sorter = UI.NewSort(SORT_VALUE, function(x, y)
        if x.at ~= y.at then return x.at > y.at end
        return tostring(x.id) < tostring(y.id)
    end)
    for _, col in ipairs(COLUMNS) do
        if SORT_VALUE[col.key] then
            local h = sorter:Header(header, { key = col.key, label = col.label, left = 0, width = 10 }, refresh)
            h:ClearAllPoints()
            h:SetHeight(HEADER_HEIGHT)
            edges(h, header, col, 0)
        else
            local fs = UI:Text(header, "GameFontHighlight", col.label)
            edges(fs, header, col, 4)
        end
    end

    scrollBox = CreateFrame("Frame", nil, page, "WowScrollBoxList")
    scrollBox:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -2)
    scrollBox:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT")
    local barTemplate = UI.HasTemplate("MinimalScrollBar") and "MinimalScrollBar" or "WowTrimScrollBar"
    local bar = CreateFrame("EventFrame", nil, page, barTemplate)
    bar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 6 - BAR_ROOM, 0)
    bar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 6 - BAR_ROOM, 0)
    bar:SetFrameLevel(scrollBox:GetFrameLevel() + 10)
    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(ROW_HEIGHT)
    view:SetElementInitializer("Button", function(row, item)
        if not row.cells then setupRow(row) end
        fillRow(row, item)
    end)
    ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, bar, view)
    UI.ListBar(scrollBox, bar, ROW_HEIGHT)

    emptyText = page:CreateFontString(nil, "ARTWORK", "GameFontDisableLarge")
    emptyText:SetPoint("CENTER")
    for _, f in ipairs({ header, scrollBox, bar, emptyText, filterButton, countText }) do
        history[#history + 1] = f
    end
    buildDrawer()
    buildSession()
    page.journal = UI.BuildJournal(page)
    showTab("journal")
    ns.RegisterCallback(owner, "LOOT_UPDATED", refresh)
    ns.RegisterCallback(owner, "ROLL_CHANGED", refresh)
    -- The timers tick while the session shows.
    -- Only an open roll counts down by the second. The trade timers read in minutes, so without a roll the
    -- session is drawn again twice a minute.
    local beats = 0
    C_Timer.NewTicker(1, function()
        if not (session:IsShown() and page:IsVisible()) then return end
        beats = beats + 1
        local roll = ns.Roll and ns.Roll.session
        if (roll and not roll.award) or beats % 30 == 0 then fillSession() end
    end)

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

-- RefreshLootPage redraws the Raids page, for the Journal's Reserve, which changes the Soft reserves tab's glow.
function UI.RefreshLootPage()
    if refresh then refresh() end
end

-- OpenPlan shows a team's plan for a boss ("Raid|Boss") on the Raids page's Journal.
function UI:OpenPlan(teamId, key)
    local raid, bossName = key:match("^(.-)|(.*)$")
    if not raid then return end
    if teamId then UI.SetStrategyTeam(teamId) end
    self:ShowPage("loot")
    if page and page.showTab then page.showTab("journal") end
    if page and page.journal then page.journal:OpenBoss(raid, bossName) end
end

-- OpenLoot shows the Loot page with one item open in the drawer, for pages that list loot elsewhere.
function UI:OpenLoot(id)
    self:ShowPage("loot")
    if page and page.showTab then page.showTab("history") end
    local item = drawer and Ledger():State().loot[id]
    if not item then return end
    selected = id
    UI.FillLootDrawer(item)
    drawer:Open()
    refresh()
end

-- The page is Raids to players (Parker, 2026-12-12); its key stays "loot", so page access set before carries over.
UI:RegisterPage({ key = "loot", label = "Raids", order = 50, build = build })
