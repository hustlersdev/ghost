local ADDON, ns = ...
local GetItemInfo = ns.GetItemInfo
local GetItemIcon = ns.GetItemIcon
local GetItemQualityColor = ns.GetItemQualityColor
local UI = ns.UI

local ROW_HEIGHT = 22
local HEADER_HEIGHT = 20
local BAR_ROOM = 16
local DRAWER_WIDTH = 300
local DETAIL_ROW = 20
local HOVER = "Interface\\FriendsFrame\\UI-FriendsFrame-HighlightBar-Blue"
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"

local COLUMNS = {
    { key = "date",   label = "Date",   width = 64 },
    { key = "item",   label = "Item" },
    { key = "drop",   label = "Drop",   width = 50, center = true },
    { key = "to",     label = "Received", width = 130 },
    { key = "reason", label = "Reason", width = 130 },
    { key = "rolls",  label = "Rolls",  width = 50 },
    { key = "team",   label = "Team",   width = 100 },
    { key = "boss",   label = "Boss",   width = 120 },
    { key = "raid",   label = "Raid",   width = 110 },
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

local page, scrollBox, drawer, countText, emptyText, filterButton, sorter, session
local query, filter, selected = "", "all", nil
local refresh
local owner = {}

local function Ledger() return ns.Ledger end
local function me() return ns:PlayerKey() end

local function itemInfo(id)
    local name, link, quality, _, _, _, _, _, _, icon = GetItemInfo(id)
    local r, g, b = 1, 1, 1
    if quality and GetItemQualityColor then r, g, b = GetItemQualityColor(quality) end
    if not icon and GetItemIcon then icon = GetItemIcon(id) end
    return name or ("Item " .. id), link, r, g, b, icon or QUESTION
end

local function reasonText(item)
    if item.how == "won" then
        local spec = item.spec == "os" and " on OS" or (item.spec == "sr" and " on soft reserve" or "")
        return item.roll and ("Won with " .. item.roll .. spec) or ("Won" .. spec)
    end
    if item.how == "group" then
        if not item.spec then return "Won on a group roll" end
        local kind = item.spec == "os" and "Greed" or "Need"
        return item.roll and (kind .. " roll " .. item.roll) or (kind .. " roll")
    end
    if item.how == "de" then return "Disenchanted" end
    if item.how == "bank" then return "Guild bank" end
    if item.how == "lm" then return "Awarded by LM" end
    if item.how == "hr" then return "Hard reserve" end
    return "Looted"
end

UI.LootReason = reasonText

function UI.DropText(item)
    local nth = ns.Loot:DropNumber(item.id)
    if not nth then return "–" end
    local total = ns.Loot:DropCount(item.item)
    return "#" .. nth .. " of " .. total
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
    drop = function(item) return ns.Loot:DropNumber(item.id) end,
    to = function(item) return UI.MemberName(item.to):lower() end,
    reason = function(item) return reasonText(item):lower() end,
    team = function(item)
        local team = item.team and Ledger():State().teams[item.team]
        return team and team.name:lower() or nil
    end,
    boss = function(item) return item.boss and item.boss:lower() or nil end,
    raid = function(item)
        local raid = item.zone or eventName(item)
        return raid and raid:lower() or nil
    end,
}

local function rolledOn(item, key)
    return item.rolls and item.rolls:find(key .. ",", 1, true) ~= nil
end

local function isMonth(short)
    for _, m in ipairs(UI.MONTHS) do
        if m:sub(1, 3):lower() == short then return true end
    end
    return false
end

local BUILT_IN = { all = true, mine = true, events = true, pugs = true }

local function lostToPugs()
    local n = 0
    for _, item in pairs(Ledger():State().loot) do
        if ns.Loot.IsPugAward(item) then n = n + 1 end
    end
    return n
end

local function matches(item)
    if filter == "mine" and item.to ~= me() and not rolledOn(item, me()) then return false end
    if filter == "events" and (item.team or not item.ev) then return false end
    if filter == "pugs" and not ns.Loot.IsPugAward(item) then return false end
    if not BUILT_IN[filter] and item.team ~= filter then return false end
    if query == "" then return true end
    local day = dateText((item.ev and Ledger():EventAt(item.ev)) or item.at):lower()
    local rest = query
    for month, d in query:gmatch("(%a+) (%d+)") do
        local short = month:sub(1, 3)
        if isMonth(short) then
            if day ~= short .. " " .. tonumber(d) then return false end
            rest = rest:gsub(month .. " " .. d, " ", 1)
        end
    end
    local name = itemInfo(item.item)
    local rollers = {}
    for _, r in ipairs(Ledger()._rollsOf(item.rolls)) do rollers[#rollers + 1] = UI.MemberName(r.key) end
    local hay = table.concat({ name, UI.ItemWords(item.item), UI.MemberName(item.to), item.boss or "",
        item.zone or "", table.concat(rollers, " "), day }, " "):lower()
    for word in rest:gmatch("%S+") do
        if not hay:find(word, 1, true) then return false end
    end
    return true
end

local function filterChoices()
    local out = { { "all", "All loot" }, { "mine", "Mine" }, { "events", "Guild events" } }
    local pugs = lostToPugs()
    if pugs > 0 or filter == "pugs" then out[#out + 1] = { "pugs", "Lost to pugs (" .. pugs .. ")" } end
    local teams = {}
    for id, team in pairs(Ledger():State().teams) do teams[#teams + 1] = { id, team.name } end
    table.sort(teams, function(a, b) return a[2] < b[2] end)
    for _, t in ipairs(teams) do out[#out + 1] = t end
    return out
end

local function teamChoices(item)
    local st = Ledger():State()
    local officer = Ledger():IsOfficerKey(me())
    if not officer and item.team and not Ledger():RunsTeam(item.team) then return {} end
    local out = {}
    for id, team in pairs(st.teams) do
        if officer or Ledger():RunsTeam(id) then out[#out + 1] = { id, team.name } end
    end
    table.sort(out, function(a, b) return a[2] < b[2] end)
    return out
end

local function sameRaid(item)
    local day = math.floor(Ledger():GuildTime(item.at) / Ledger().DAY)
    local out = {}
    for _, other in pairs(Ledger():State().loot) do
        if other.zone == item.zone and math.floor(Ledger():GuildTime(other.at) / Ledger().DAY) == day then
            out[#out + 1] = other
        end
    end
    return out
end

local function setTeam(items, teamId)
    local list = {}
    for _, it in ipairs(items) do
        if it.team ~= teamId then list[#list + 1] = { "loot.team", { id = it.id, team = teamId } } end
    end
    if #list > 0 and Ledger():AddMany(list) < #list then ns:Print("Not allowed") end
end

local function teamMenu(anchor, item)
    local choices = teamChoices(item)
    local items = { { "Team for this award", nil, title = true } }
    for _, t in ipairs(choices) do
        items[#items + 1] = { t[2], function() setTeam({ item }, t[1]) end, checked = item.team == t[1] }
    end
    if item.team then items[#items + 1] = { "No team", function() setTeam({ item }, nil) end } end
    local raid = item.zone and sameRaid(item) or {}
    if #raid > 1 then
        local sub = {}
        for _, t in ipairs(choices) do
            sub[#sub + 1] = { t[2], function() setTeam(raid, t[1]) end }
        end
        items[#items + 1] = { "Whole raid that day (" .. #raid .. " awards)", sub = sub }
    end
    UI:Menu(anchor, items)
end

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
    row.inner = CreateFrame("Frame", nil, row)
    row.inner:SetPoint("TOPLEFT")
    row.inner:SetPoint("BOTTOMRIGHT", -BAR_ROOM, 0)
    row.cells = {}
    for _, col in ipairs(COLUMNS) do
        local fs = UI:Text(row, "GameFontHighlight")
        fs:SetWordWrap(false)
        edges(fs, row.inner, col, col.key == "item" and 22 or 4)
        if col.center then fs:SetJustifyH("CENTER") end
        row.cells[col.key] = fs
    end
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16)
    row.icon:SetPoint("LEFT", row, "LEFT", COLUMNS[2].left + 2, 0)
    UI.NameLinks(row)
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
    UI.NameClick(row, function(self) return self.item and self.item.to end)
end

local function fillRow(row, item)
    row.item = item
    local name, _, r, g, b, icon = itemInfo(item.item)
    local c = row.cells
    c.date:SetText(dateText(item.at))
    c.item:SetText(UI.ItemLink(item.item, name))
    c.item:SetTextColor(r, g, b)
    local nth = ns.Loot:DropNumber(item.id)
    c.drop:SetText(nth and ("#" .. nth) or "–")
    UI.Tint(c.drop, "body")
    row.icon:SetTexture(icon)
    c.to:SetText(UI.PugTag(item.to) .. UI.NameLink(item.to))
    c.to:SetTextColor(1, 1, 1)
    c.reason:SetText(reasonText(item))
    local rolls = type(item.rolls) == "string" and #Ledger()._rollsOf(item.rolls) or 0
    c.rolls:SetText(rolls > 0 and tostring(rolls) or "–")
    local team = item.team and Ledger():State().teams[item.team]
    c.team:SetText(team and UI.TeamLink(item.team, team.name) or "–")
    c.boss:SetText(item.boss or "–")
    c.raid:SetText(item.zone or eventName(item) or "–")
    row.stripe:SetShown(item.rowIndex % 2 == 0 and not (ns.char and ns.char.look and ns.char.look.stripes == false))
    row.selected:SetShown(selected == item.id)
end

local editAwardDialog
local RESULTS = { { "player", "A player" }, { "de", "Disenchanted" }, { "bank", "Guild bank" } }

editAwardDialog = function(item, state)
    state = state or { to = item.to, why = "", how = "player" }
    local FIELD = 200
    local dlg = UI:Dialog("Edit award", 400, 220)
    local form = UI:Panel(dlg.body, "Award", 372)
    form:SetPoint("TOPLEFT")
    form:SetFieldWidth(FIELD)
    local name, _, r, g, b = itemInfo(item.item)
    local itemText = UI:Text(form, "GameFontHighlight", name)
    itemText:SetTextColor(r, g, b)
    form:AddRow("Item", itemText)
    local now = UI:Text(form, "GameFontHighlight", UI.ColoredName(item.to))
    form:AddRow("Now", now)
    form:AddRow("Reason", UI:Text(form, "GameFontHighlight", reasonText(item)))

    local why = UI:EditBox(nil, nil, FIELD)
    local save
    local function reopen()
        state.why = why:GetText() or ""
        editAwardDialog(item, state)
    end
    local takesResult = Ledger().LOOT_EDIT_HOW
    if takesResult then
        local result = UI:Dropdown(nil, FIELD, RESULTS, function(v)
            state.how = v
            reopen()
        end)
        result:SetValue(state.how)
        form:AddRow("Result", result)
    end
    if state.how == "player" then
        local who = UI:FlatButton(nil, UI.MemberName(state.to), FIELD, function()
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
    UI.Hint(why, "Why it changed")
    form:AddRow("Reason", why, "Needed to save")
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
    UI:FitDialog(dlg, form)
    save = function()
        local changed = state.to ~= item.to or (takesResult and state.how ~= "player")
            or (takesResult and item.how ~= "won" and state.how == "player")
        saveButton:SetEnabled(changed and strtrim(why:GetText() or "") ~= "")
    end
    why:SetScript("OnTextChanged", save)
    save()
end

local function buildDrawer()
    drawer = UI:CreateDrawer(page, DRAWER_WIDTH, { key = "loot.drawer", min = 260, max = 460,
        onResize = function(w)
            if session and session:IsShown() and drawer:IsOpen() then session:SetPoint("TOPRIGHT", -(w + 6), 0) end
        end })
    local c = drawer.content
    local iconButton = CreateFrame("Button", nil, c)
    iconButton:SetSize(36, 36)
    iconButton:SetPoint("TOPLEFT", 0, -2)
    iconButton:SetScript("OnEnter", function(self)
        local item = selected and Ledger():State().loot[selected]
        if not item then return end
        ns.TipOwner(self)
        GameTooltip:SetHyperlink("item:" .. item.item)
        GameTooltip:Show()
    end)
    iconButton:SetScript("OnLeave", GameTooltip_Hide)
    iconButton:SetScript("OnClick", function()
        local item = selected and Ledger():State().loot[selected]
        if item then UI.LinkToChat(item.item) end
    end)
    drawer.icon = iconButton:CreateTexture(nil, "ARTWORK")
    drawer.icon:SetAllPoints()
    drawer.name = UI:Text(c, "GameFontNormalLarge")
    drawer.name:SetPoint("TOPLEFT", iconButton, "TOPRIGHT", 8, 0)
    drawer.name:SetPoint("RIGHT", -24, 0)
    drawer.name:SetWordWrap(true)
    drawer.sub = UI:Text(c, "GameFontHighlightSmall")
    drawer.sub:SetPoint("TOPLEFT", drawer.name, "BOTTOMLEFT", 0, -4)
    drawer.sub:SetPoint("RIGHT")

    local details = CreateFrame("Frame", nil, c)
    details:SetPoint("TOPLEFT", iconButton, "BOTTOMLEFT", -10, -12)
    details:SetPoint("RIGHT", drawer, "RIGHT")
    local well = details:CreateTexture(nil, "BACKGROUND")
    well:SetAllPoints()
    UI.Shade(well, "well")
    drawer.rows = {}
    local labels = { "Winner", "Reason", "Drop", "Boss", "Raid", "Night", "Team", "Loot master", "Rule" }
    for i, label in ipairs(labels) do
        local row = CreateFrame("Frame", nil, details)
        row:SetHeight(DETAIL_ROW)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * DETAIL_ROW)
        row:SetPoint("RIGHT")
        if i % 2 == 0 then
            local stripe = row:CreateTexture(nil, "BACKGROUND", nil, 1)
            stripe:SetAllPoints()
            UI.Shade(stripe, "stripe")
        end
        local l = UI:Text(row, "GameFontNormal", label)
        l:SetPoint("LEFT", 10, 0)
        l:SetWidth(96)
        l:SetJustifyH("LEFT")
        local v = UI:Text(row, "GameFontHighlight")
        v:SetPoint("LEFT", l, "RIGHT", 4, 0)
        v:SetPoint("RIGHT", -12, 0)
        v:SetJustifyH("LEFT")
        v:SetWordWrap(false)
        UI.NameLinks(row)
        drawer.rows[label] = v
    end
    details:SetHeight(#labels * DETAIL_ROW)
    UI.NameLinks(c)

    drawer.rollsBar = UI:SectionBar(c, "Rolls")
    drawer.rollsBar:SetPoint("TOPLEFT", details, "BOTTOMLEFT", 0, -12)
    drawer.rollsBar:SetPoint("RIGHT", drawer, "RIGHT")

    drawer.foot = CreateFrame("Frame", nil, c)
    drawer.foot:SetPoint("BOTTOMLEFT")
    drawer.foot:SetPoint("BOTTOMRIGHT")
    drawer.foot:SetHeight(1)

    local list = UI:Scroll(c, DRAWER_WIDTH - 24)
    list:SetPoint("TOPLEFT", drawer.rollsBar, "BOTTOMLEFT", 10, -4)
    list:SetPoint("BOTTOMRIGHT", drawer.foot, "TOPRIGHT", 0, 8)
    UI.UnderBar(list, 20)
    UI.NameLinks(list.content)
    drawer.list = list
    drawer.rollRows = {}
    drawer.none = UI:Text(list.content, "GameFontDisable", "No rolls")
    drawer.none:SetPoint("TOPLEFT", 4, -4)
    UI.Tint(drawer.none, "dim")
    drawer.editsBar = UI:SectionBar(list.content, "Edits")
    drawer.editsBar:SetPoint("LEFT", list.content, "LEFT", -10, 0)
    drawer.editsBar:SetPoint("RIGHT", list.content, "RIGHT")
    drawer.edits = UI:Text(list.content, "GameFontHighlightSmall")
    drawer.edits:SetPoint("TOPLEFT", drawer.editsBar, "BOTTOMLEFT", 10, -6)
    drawer.edits:SetPoint("RIGHT", list.content, "RIGHT", -4, 0)
    drawer.edits:SetJustifyH("LEFT")
    drawer.edits:SetJustifyV("TOP")
    drawer.edits:SetSpacing(3)

    drawer.edit = UI:Button(drawer.foot, "Edit award", 110, function()
        local item = selected and Ledger():State().loot[selected]
        if item then editAwardDialog(item) end
    end)
    drawer.team = UI:Button(drawer.foot, "Set team", 110, function(self)
        local item = selected and Ledger():State().loot[selected]
        if item then teamMenu(self, item) end
    end)
    drawer.undo = UI:Button(drawer.foot, "Undo award", 110, function()
        local item = selected and Ledger():State().loot[selected]
        if item and item.src then
            local what = itemInfo(item.item) or "loot"
            UI:ConfirmVoid(Ledger()._id(item.src),
                UI.MemberName(item.by) .. " recorded " .. what .. " for " .. UI.MemberName(item.to))
        end
    end)
    drawer.copy = UI:FlatButton(drawer.foot, "Copy as text", 110, function()
        local item = selected and Ledger():State().loot[selected]
        if item then UI:CopyText("Copy item history", UI.LootText(item)) end
    end)
    drawer.buttons = { drawer.edit, drawer.team, drawer.undo, drawer.copy }
    drawer.foot:SetScript("OnSizeChanged", function() UI._placeLootButtons() end)

    drawer.onClose = function()
        selected = nil
        refresh()
    end
end

function UI.RollLines(item)
    local out = {}
    for i, r in ipairs(Ledger()._rollsOf(item.rolls)) do
        out[#out + 1] = string.format("%d. %s%s rolled %d for %s%s", i, UI.MemberName(r.key),
            r.key == item.to and " |cff40d040+|r" or "", r.roll, r.spec == "os" and "OS" or "MS",
            r.count > 0 and (" (+" .. r.count .. ")") or "")
    end
    return out
end

function UI.LootText(item)
    local lines = { (itemInfo(item.item)), "Date: " .. dateText(item.at), "Night: " .. (eventName(item) or "None"),
        "Boss: " .. (item.boss or "–"), "Raid: " .. (item.zone or "–"), "Winner: " .. UI.MemberName(item.to),
        "Reason: " .. reasonText(item), "Loot master: " .. UI.MemberName(item.by) }
    for _, l in ipairs(UI.RollLines(item)) do lines[#lines + 1] = (l:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
    for _, e in ipairs(item.edits or {}) do
        lines[#lines + 1] = "Edit: " .. UI.MemberName(e.from) .. " to " .. UI.MemberName(e.to)
        lines[#lines + 1] = "Why: " .. e.why
    end
    return table.concat(lines, "\n")
end

local ROLL_ROW = 20

local function rollRow(i)
    local row = drawer.rollRows[i]
    if row then return row end
    local content = drawer.list.content
    row = CreateFrame("Frame", nil, content)
    row:SetHeight(ROLL_ROW)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROLL_ROW)
    row:SetPoint("RIGHT", content, "RIGHT")
    row.stripe = row:CreateTexture(nil, "BACKGROUND")
    row.stripe:SetAllPoints()
    row.won = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    row.won:SetAllPoints()
    row.won:SetColorTexture(1, 0.82, 0, 0.12)
    row.rank = UI:Text(row, "GameFontDisableSmall")
    row.rank:SetPoint("LEFT", 2, 0)
    row.rank:SetWidth(16)
    row.rank:SetJustifyH("RIGHT")
    row.check = row:CreateTexture(nil, "ARTWORK")
    row.check:SetSize(14, 14)
    row.check:SetPoint("CENTER", row.rank, "CENTER", 1, 0)
    row.check:SetTexture(UI.ICON_YES)
    row.spec = UI:Text(row, "GameFontHighlightSmall")
    row.spec:SetPoint("RIGHT", -4, 0)
    row.spec:SetWidth(40)
    row.spec:SetJustifyH("LEFT")
    row.roll = UI:Text(row, "GameFontHighlight")
    row.roll:SetPoint("RIGHT", row.spec, "LEFT", -6, 0)
    row.roll:SetWidth(28)
    row.roll:SetJustifyH("RIGHT")
    row.name = UI:Text(row, "GameFontHighlight")
    row.name:SetPoint("LEFT", row.rank, "RIGHT", 8, 0)
    row.name:SetPoint("RIGHT", row.roll, "LEFT", -6, 0)
    row.name:SetJustifyH("LEFT")
    row.name:SetWordWrap(false)
    UI.NameLinks(row)
    drawer.rollRows[i] = row
    return row
end

local function fillRolls(item)
    local rolls = Ledger()._rollsOf(item.rolls)
    drawer.rollsBar.title:SetText(#rolls > 0 and ("Rolls (" .. #rolls .. ")") or "Rolls")
    for i, r in ipairs(rolls) do
        local row = rollRow(i)
        local won = r.key == item.to
        row.rank:SetText(won and "" or tostring(i))
        row.check:SetShown(won)
        row.won:SetShown(won)
        UI.Shade(row.stripe, "stripe")
        row.stripe:SetShown(i % 2 == 0 and not won)
        row.name:SetText(UI.PugTag(r.key) .. UI.NameLink(r.key))
        row.roll:SetText(tostring(r.roll))
        row.spec:SetText(UI.Hex("dim") .. (r.spec == "os" and "OS" or "MS") .. "|r"
            .. (r.count > 0 and (" +" .. r.count) or ""))
        row:Show()
    end
    for i = #rolls + 1, #drawer.rollRows do drawer.rollRows[i]:Hide() end
    drawer.none:SetShown(#rolls == 0)
    local y = math.max(1, #rolls) * ROLL_ROW
    local lines = {}
    for _, e in ipairs(item.edits or {}) do
        lines[#lines + 1] = UI.NameLink(e.from) .. " to " .. UI.NameLink(e.to)
        lines[#lines + 1] = UI.Hex("dim") .. "By|r " .. UI.NameLink(e.by)
        lines[#lines + 1] = UI.Hex("dim") .. "When: " .. dateText(e.at) .. "|r"
        lines[#lines + 1] = UI.Hex("dim") .. "Why: " .. e.why .. "|r"
    end
    drawer.editsBar:SetShown(#lines > 0)
    drawer.edits:SetShown(#lines > 0)
    if #lines > 0 then
        drawer.editsBar:SetPoint("TOP", drawer.list.content, "TOP", 0, -(y + 10))
        drawer.edits:SetText(table.concat(lines, "\n"))
        y = y + 10 + 22 + 6 + math.ceil(drawer.edits:GetStringHeight() or 0) + 4
    end
    drawer.list:Fit(y)
end

function UI._placeLootButtons()
    if not drawer then return end
    local shown = {}
    for _, b in ipairs(drawer.buttons) do
        if b:IsShown() then shown[#shown + 1] = b end
    end
    local w = drawer.foot:GetWidth() or 0
    if w <= 0 then w = drawer:GetWidth() - 24 end
    local bw = math.floor((w - 6) / 2)
    local lines = math.ceil(#shown / 2)
    for i, b in ipairs(shown) do
        local col, line = (i - 1) % 2, math.floor((i - 1) / 2)
        b:ClearAllPoints()
        b:SetWidth(bw)
        b:SetPoint("BOTTOMLEFT", drawer.foot, "BOTTOMLEFT", col * (bw + 6), (lines - 1 - line) * 28)
    end
    drawer.foot:SetHeight(lines > 0 and (lines * 28 - 6) or 1)
end

function UI.FillLootDrawer(item)
    local name, _, r, g, b, icon = itemInfo(item.item)
    drawer.icon:SetTexture(icon)
    drawer.name:SetText(name)
    drawer.name:SetTextColor(r, g, b)
    drawer.sub:SetText(dateText(item.at))
    local rows = drawer.rows
    rows.Winner:SetText(UI.PugTag(item.to) .. UI.NameLink(item.to))
    rows.Reason:SetText(reasonText(item))
    rows.Drop:SetText(UI.DropText(item))
    rows.Boss:SetText(item.boss or "–")
    rows.Raid:SetText(item.zone or "–")
    local night = eventName(item)
    rows.Night:SetText(night and UI.EventLink(item.ev, night) or (UI.Hex("dim") .. "None recorded|r"))
    local team = item.team and Ledger():State().teams[item.team]
    rows.Team:SetText(team and UI.TeamLink(item.team, team.name) or (UI.Hex("dim") .. "None|r"))
    rows["Loot master"]:SetText(item.by and UI.NameLink(item.by) or (UI.Hex("dim") .. "None|r"))
    rows.Rule:SetText(ruleText(item.team))
    drawer.edit:SetShown(Ledger():MayRecordLoot(item.ev))
    drawer.copy:SetShown(Ledger():IsOfficerKey(me()))
    drawer.team:SetShown(#teamChoices(item) > 0)
    drawer.undo:SetShown(item.src ~= nil and Ledger():MayVoid(Ledger()._id(item.src)))
    UI._placeLootButtons()
    fillRolls(item)
end

local QUALITY_CHOICES = { { 2, "Uncommon and up" }, { 3, "Rare and up" }, { 4, "Epic and up" },
    { 5, "Legendary only" } }

local RULE_TEXT = {
    msos = "MS rolls first|nOS rolls after",
    msos1 = "MS rolls first|nEach MS win adds 1 and the fewest wins go first|nOS never counts",
    sr = "Reservers roll on their item|nNobody reserved it: MS over OS",
    dkp = "Highest bid wins|nEach new bid puts the clock back to 15 seconds|nThe price comes off the winner's points",
}
local RULE_SHORT = { msos = "MS > OS", msos1 = "MS > OS +1", sr = "Soft reserve", dkp = "DKP" }

local function ruleDialog()
    local COL, FIELD, GAP = 372, 190, UI.SECTION_GAP
    local dlg = UI:Dialog("Guild loot rule", COL + 2 * (UI.DIALOG_PAD + 2), 260)
    local form = UI:Panel(dlg.body, "Guild rule", COL)
    form:SetPoint("TOPLEFT")
    form:SetFieldWidth(FIELD)
    local st = Ledger():State().lootRule
    local rule, quality = st.rule, st.quality
    if rule == "msos" and st.plusOne == "on" then rule = "msos1" end
    local inUseName = RULE_SHORT[rule] or "MS > OS"
    local explain
    local rulePick = UI:Dropdown(nil, FIELD, function()
        return { { "msos", "MS > OS" }, { "msos1", "MS > OS +1" }, { "sr", "Soft reserve" },
            { "dkp", "DKP" } }
    end,
        function(v)
            rule = v
            explain()
        end)
    rulePick:SetValue(rule)
    form:AddRow("Loot system", rulePick)
    local qPick = UI:Dropdown(nil, FIELD, function() return QUALITY_CHOICES end, function(v) quality = v end)
    qPick:SetValue(quality)
    form:AddRow("Record loot", qPick, "Lowest quality kept in loot history")
    form:AddRow("In use", UI:Text(form, "GameFontHighlight", inUseName), "Teams may set their own")

    local how = UI:Panel(dlg.body, "How it works", COL)
    how:SetPoint("TOPLEFT", form, "BOTTOMLEFT", 0, -GAP)
    local box = CreateFrame("Frame")
    local text = UI:Text(box, "GameFontHighlight")
    text:SetPoint("TOPLEFT", 9, -8)
    text:SetWidth(COL - 20)
    text:SetJustifyH("LEFT")
    text:SetSpacing(4)
    explain = function()
        text:SetText(RULE_TEXT[rule] or RULE_TEXT.msos)
        how:Reset()
        how:AddFrame(box, 16 + math.max(1, math.ceil((text:GetStringHeight() or 14) / 18)) * 18)
        box:Show()
        UI:FitDialogHeight(dlg, form:GetHeight() + GAP + how:GetHeight())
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

local WAIT_ROWS = 12
local WAIT_ROW_HEIGHT = 21
local TWO_COLUMNS = 720

local function sessionRow(parent)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(20)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.text = UI:Text(row, "GameFontHighlight")
    row.text:SetPoint("LEFT", 4, 0)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    row.right = UI:Text(row, "GameFontHighlightSmall")
    row.right:SetPoint("RIGHT", -4, 0)
    row.spec = UI:Text(row, "GameFontDisableSmall")
    row.spec:SetPoint("RIGHT", row.right, "LEFT", -8, 0)
    row.text:SetPoint("RIGHT", row.spec, "LEFT", -6, 0)
    row.button = UI:Button(row, "Award", 64, function() end)
    row.button:SetPoint("RIGHT", -2, 0)
    row.button:SetHeight(18)
    UI.NameLinks(row)
    return row
end

local function buildSession()
    session = CreateFrame("Frame", nil, page)
    session:SetPoint("TOPLEFT")
    session:SetPoint("TOPRIGHT", -16, 0)
    session:SetHeight(26)
    session.rollBar = UI:SectionBar(session, "Rolling")
    session.rollBar:SetPoint("TOPLEFT")
    session.rollBar:SetPoint("RIGHT")
    session.rollBar:SetHeight(26)
    UI.NameLinks(session.rollBar)
    session.show = UI:Button(session.rollBar, "Show roll", 80, function() UI.ShowRoll() end)
    session.show:SetPoint("RIGHT", -4, 0)
    session.show:SetHeight(20)
    session.rollBar.right:ClearAllPoints()
    session.rollBar.right:SetPoint("RIGHT", session.show, "LEFT", -10, 0)
    session.rollBar.title:SetPoint("RIGHT", session.rollBar.right, "LEFT", -10, 0)
    session.rollBar.title:SetJustifyH("LEFT")
    session.rollBar.title:SetWordWrap(false)
    session.listBar = UI:SectionBar(session, "Loot to roll")
    session.items = {}
end

local function fillWaitRow(row, it, o, isLm, rolling)
    if o then
        local text, right = UI.OwedLine(o)
        row.text:SetText(text)
        row.right:SetText(right)
        row.right:SetPoint("RIGHT", -74, 0)
        row.spec:SetText("")
        row.button:Show()
        row.button:SetText("Trade")
        row.button:SetScript("OnClick", function() ns.Handout:Trade(o.to) end)
        row:SetScript("OnClick", function(self) UI.OwedMenu(self, o) end)
        return
    end
    local canRoll = isLm and not rolling
    local run = ns.Loot.RunNow and ns.Loot:RunNow()
    local held = run and Ledger():HardReserve(run.team, it.item)
    row.text:SetText(it.link or itemInfo(it.item))
    row.right:SetText(UI.ToRollWhen(it, Ledger():Now()))
    row.right:SetPoint("RIGHT", canRoll and -74 or -4, 0)
    row.button:SetShown(canRoll or false)
    row.button:SetText(held and "Award" or "Roll off")
    row.spec:SetText(held and (UI.Hex("gold") .. "Hard reserve|r " ..
        (held.to and UI.ColoredName(held.to) or "Guild bank")) or "")
    row.button:SetScript("OnClick", function() ns.Roll:Start(it.link) end)
    row:SetScript("OnClick", isLm and function(self) UI.ToRollMenu(self, it) end or nil)
end

local function waitingLoot()
    return ns.Loot and ns.Loot:ToRoll() or {}, ns.Handout and ns.Handout:Owed() or {}
end

local function fillSession()
    local Roll = ns.Roll
    local s = Roll and Roll.session
    local rolling = s and not s.award
    local waiting, owed = waitingLoot()
    local total = #waiting + #owed
    local strip = rolling and UI.RollHidden()
    local list = page.tab == "history" and total > 0
    if not strip and not list then
        session:Hide()
        return 0
    end
    local inset = drawer:IsOpen() and drawer:GetWidth() + 6 or 16
    session:SetPoint("TOPRIGHT", -inset, 0)
    session:Show()
    local height = 0
    session.rollBar:SetShown(strip or false)
    if strip then
        local ranked = Roll:Ranked()
        session.rollBar.title:SetText("Rolling " .. (s.link or ""))
        session.rollBar.right:SetText(#ranked .. " rolled" .. (s.ended and " and waiting for the award"
            or (" with " .. math.ceil(Roll:TimeLeft()) .. "s left")))
        height = 26 + 6
    end
    session.listBar:SetShown(list)
    local shown = list and math.min(total, WAIT_ROWS) or 0
    if list then
        session.listBar:SetPoint("TOPLEFT", 0, -height)
        session.listBar:SetPoint("TOPRIGHT", 0, -height)
        session.listBar.right:SetText(shown < total and (shown .. " of " .. total) or tostring(total))
        local width = (page:GetWidth() or 0) - inset
        local columns = shown > 1 and width >= TWO_COLUMNS and 2 or 1
        local each = columns == 2 and (width - 12) / 2 or width
        local isLm = Roll and Roll:MayRun(me())
        for i = 1, shown do
            local row = session.items[i] or sessionRow(session)
            session.items[i] = row
            local line = math.floor((i - 1) / columns)
            row:SetPoint("TOPLEFT", (i - 1) % columns * (each + 12), -(height + 24 + line * WAIT_ROW_HEIGHT))
            row:SetWidth(math.max(1, each))
            fillWaitRow(row, waiting[i], owed[i - #waiting], isLm, rolling)
            row:Show()
        end
        height = height + 24 + math.ceil(shown / columns) * WAIT_ROW_HEIGHT + 6
    end
    for i = shown + 1, #session.items do session.items[i]:Hide() end
    session:SetHeight(height)
    return height
end

local function below(f, top)
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", 0, -top)
    f:SetPoint("BOTTOMRIGHT")
end

refresh = function()
    if not page or not page:IsVisible() then return end
    page.rule:SetShown(Ledger():IsOfficerKey(me()))
    if page.tabs and UI.Glow then UI.Glow(page.tabs.buttons[3], UI.NeedsReserves() or UI.GroupReserveWaiting()) end
    local top = fillSession()
    local toRoll, owed = waitingLoot()
    local waiting = #toRoll + #owed
    local historyTab = page.tabs.buttons[2]
    local label = waiting > 0 and ("Loot history " .. waiting) or "Loot history"
    if historyTab:GetText() ~= label then
        historyTab:SetText(label)
        page.tabs:Place()
    end
    page.fitBar()
    if page.tab == "reserves" then
        if page.reserves then
            below(page.reserves, top)
            page.reserves:Refresh(query)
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
    countText:SetText(#all .. " items")
    page.ruleText:SetText("Rule: " .. ruleText(nil))
    if #list > 0 then
        emptyText:Say(nil)
    elseif #all == 0 then
        emptyText:Say("No loot recorded", "Drops from guild raids show here once they are handed out")
    else
        emptyText:Say("No matches", nil, "Show all loot", function()
            filter = "all"
            page.searchBox:SetText("")
            query = ""
            refresh()
        end)
    end
    filterButton:SetValue(filter)
    if selected then
        local item = Ledger():State().loot[selected]
        if item and drawer:IsOpen() then UI.FillLootDrawer(item) elseif drawer:IsOpen() then drawer:Close() end
    end
end

local SEARCH_WIDTH, SEARCH_MIN, GEAR_WIDTH = 230, 120, 110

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
    page.tab = "journal"
    local history = {}
    local function fitBar()
        local room = toolbar:GetWidth() or 0
        local width = SEARCH_WIDTH
        if page.tab == "journal" and room > 10 then
            local used = 8 + 12 + page.tabs:GetWidth() + 10 + 24 + 2 + (page.wearableLabel:GetStringWidth() or 0)
                + 10 + GEAR_WIDTH + (page.rule:IsShown() and 12 + page.rule:GetWidth() + 8 or 8)
            width = math.max(SEARCH_MIN, math.min(SEARCH_WIDTH, room - used))
        end
        page.searchBox:SetWidth(width)
    end
    page.fitBar = fitBar
    toolbar:HookScript("OnSizeChanged", fitBar)
    local function showTab(v)
        page.tab = v
        page.tabs:SetSelected(v)
        if v == "reserves" and not page.reserves then page.reserves = UI.BuildReserves(page) end
        for _, f in ipairs(history) do f:SetShown(v == "history") end
        page.searchBox:Show()
        if page.reserves then page.reserves:SetShown(v == "reserves") end
        if page.journal then page.journal:SetShown(v == "journal") end
        page.wearable:SetShown(v == "journal")
        page.wearableLabel:SetShown(v == "journal")
        page.gear:SetShown(v == "journal")
        fitBar()
        page.tabs:ClearAllPoints()
        page.tabs:SetPoint("LEFT", page.searchBox, "RIGHT", 12, 0)
        refresh()
    end
    page.showTab = showTab
    page.tabs = UI:Segment(toolbar, 360, { { "journal", "Loot table" }, { "history", "Loot history" },
        { "reserves", "Wishlist / Reserves" } }, showTab)
    page.wearable = UI.Adopt(CreateFrame("CheckButton", nil, toolbar, "UICheckButtonTemplate"))
    page.wearable:SetSize(24, 24)
    page.wearable:SetPoint("LEFT", page.tabs, "RIGHT", 10, 0)
    page.wearable:SetChecked(ns.char and ns.char.journalWearable or false)
    page.wearable:SetScript("OnClick", function(self)
        page.journal:SetWearableOnly(self:GetChecked())
    end)
    page.wearable:SetScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:SetText("Only show wearable")
        GameTooltip:AddLine("Gear and tier tokens for this character's class, at any level", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    page.wearable:SetScript("OnLeave", GameTooltip_Hide)
    page.wearableLabel = UI:Text(toolbar, "GameFontHighlight", "Only show wearable")
    page.wearableLabel:SetPoint("LEFT", page.wearable, "RIGHT", 2, 0)
    page.gear = UI:MultiDropdown(toolbar, GEAR_WIDTH, ns.Journal.GEAR, "All gear", function(picks)
        page.journal:SetGear(picks)
    end)
    page.gear:SetPicks(ns.char and ns.char.journalGear)
    page.gear:SetPoint("LEFT", page.wearableLabel, "RIGHT", 10, 0)
    page.gear:SetScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:SetText("Gear type and slot")
        for _, name in ipairs(self:Names()) do GameTooltip:AddLine(name, 1, 1, 1) end
        GameTooltip:Show()
    end)
    page.gear:SetScript("OnLeave", GameTooltip_Hide)
    page.rule = UI:Button(toolbar, "Loot rule", 100, ruleDialog)
    page.rule:SetPoint("RIGHT", -8, 0)
    countText = toolbar:CreateFontString(nil, "ARTWORK", UI.Font("GameFontDisable"))
    filterButton:SetPoint("LEFT", page.tabs, "RIGHT", 12, 0)
    countText:SetPoint("LEFT", filterButton, "RIGHT", 12, 0)
    page.ruleText = UI:Text(toolbar, "GameFontDisable")
    page.ruleText:SetPoint("RIGHT", page.rule, "LEFT", -12, 0)
    countText:SetPoint("RIGHT", page.ruleText, "LEFT", -16, 0)
    countText:SetJustifyH("RIGHT")
    countText:SetWordWrap(false)

    local header = CreateFrame("Frame", nil, page)
    header:SetPoint("TOPLEFT")
    header:SetPoint("TOPRIGHT", -BAR_ROOM, 0)
    page.header = header
    header:SetHeight(HEADER_HEIGHT)
    local bg = header:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT")
    bg:SetPoint("BOTTOMRIGHT", BAR_ROOM, 0)
    UI.Paint(bg, "th")
    sorter = UI.NewSort(SORT_VALUE, function(x, y)
        if x.at ~= y.at then return x.at > y.at end
        return tostring(x.id) < tostring(y.id)
    end)
    for _, col in ipairs(COLUMNS) do
        if SORT_VALUE[col.key] then
            local h = sorter:Header(header, { key = col.key, label = col.label, left = 0, width = 10,
                justify = col.center and "CENTER" or nil }, refresh)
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

    emptyText = UI:EmptyState(page)
    emptyText:SetPoint("CENTER")
    for _, f in ipairs({ header, scrollBox, bar, emptyText, filterButton, countText, page.ruleText }) do
        history[#history + 1] = f
    end
    buildDrawer()
    buildSession()
    page.journal = UI.BuildJournal(page)
    showTab("journal")
    ns.RegisterCallback(owner, "LOOT_UPDATED", refresh)
    ns.RegisterCallback(owner, "ROLL_CHANGED", refresh)
    local beats = 0
    C_Timer.NewTicker(1, function()
        if not (session:IsShown() and page:IsVisible()) then return end
        beats = beats + 1
        local roll = ns.Roll and ns.Roll.session
        if (roll and not roll.award) or beats % 30 == 0 then fillSession() end
    end)

    page:HookScript("OnShow", refresh)
    page:HookScript("OnSizeChanged", function()
        if page.tab == "history" and session:IsShown() then fillSession() end
    end)
    ns.RegisterCallback(owner, "LEDGER_UPDATED", refresh)
    ns.RegisterCallback(owner, "LOOK_CHANGED", refresh)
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

function UI.RefreshLootPage()
    if refresh then refresh() end
end

function UI:OpenPlan(teamId, key)
    local raid, bossName = key:match("^(.-)|(.*)$")
    if not raid then return end
    if teamId then UI.SetStrategyTeam(teamId) end
    self:ShowPage("loot")
    if page and page.showTab then page.showTab("journal") end
    if page and page.journal then page.journal:OpenBoss(raid, bossName) end
end

function UI:OpenRaidPlans(teamId, raid)
    if teamId then UI.SetStrategyTeam(teamId) end
    self:ShowPage("loot")
    if page and page.showTab then page.showTab("journal") end
    if page and page.journal then page.journal:OpenBoss(raid, nil) end
end

function UI:OpenNightLoot(evId)
    local st = Ledger():State()
    local ev = st.events[evId]
    local teamId = ev and ev.team or evId:match("^(.-)@")
    filter = (teamId and st.teams[teamId]) and teamId or "events"
    self:ShowPage("loot")
    if page and page.showTab then page.showTab("history") end
    local at = Ledger():EventAt(evId)
    if at then
        query = dateText(at):lower()
        if page and page.searchBox then page.searchBox:SetText(dateText(at)) end
    end
    if refresh then refresh() end
end

function UI:OpenPugLoot(at)
    filter = "pugs"
    self:ShowPage("loot")
    if page and page.showTab then page.showTab("history") end
    if at then
        query = dateText(at):lower()
        if page and page.searchBox then page.searchBox:SetText(dateText(at)) end
    end
    if refresh then refresh() end
end

function UI:OpenPlayerLoot(key)
    filter = "all"
    self:ShowPage("loot")
    if page and page.showTab then page.showTab("history") end
    local name = UI.MemberName(key)
    query = name:lower()
    if page and page.searchBox then page.searchBox:SetText(name) end
    if refresh then refresh() end
end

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

UI:RegisterPage({ key = "loot", label = "Journal", order = 50, build = build })
