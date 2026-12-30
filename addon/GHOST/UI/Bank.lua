local ADDON, ns = ...
local GetItemInfo = ns.GetItemInfo
local GetItemIcon = ns.GetItemIcon
local GetItemQualityColor = ns.GetItemQualityColor
local UI = ns.UI

local ROW_HEIGHT = 20
local REQUESTS_WIDTH = 350
local HOVER = "Interface\\FriendsFrame\\UI-FriendsFrame-HighlightBar-Blue"
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local COIN = "Interface\\Icons\\INV_Misc_Coin_01"
local REQ_W, TAB_W, COUNT_W, GAP = 80, 130, 70, 4
local TAB_RIGHT = REQ_W + GAP
local COUNT_RIGHT = TAB_RIGHT + TAB_W + GAP
local ITEM_RIGHT = COUNT_RIGHT + COUNT_W + GAP
local BAR_ROOM = 22
local STATUS = { waiting = "Waiting", approved = "Approved", declined = "Declined", cancelled = "Cancelled",
    filled = "Filled" }
local function statusColour(status)
    if status == "filled" then return UI.Good() end
    if status == "declined" then return UI.Bad() end
    if status == "waiting" then return UI.Mid() end
    if status == "approved" then return UI.Hex("gold") end
    return UI.Hex("muted")
end

local page, scroll, list, headCount, source, goldText, viewSeg, logFilter, reqScroll, cols, sortHead
local drawer, reqButton, lastOpen
local rows, cards = {}, {}
local view, query, logKind = "contents", "", "all"
local refresh

local function Ledger() return ns.Ledger end
local function me() return ns:PlayerKey() end

local function itemInfo(id)
    local name, _, quality, _, _, _, _, _, _, icon = GetItemInfo(id)
    local r, g, b = 1, 1, 1
    if quality and GetItemQualityColor then r, g, b = GetItemQualityColor(quality) end
    return name or ("Item " .. id), r, g, b, icon or (GetItemIcon and GetItemIcon(id)) or QUESTION
end

local function tabOf(bank, id)
    local found
    for tab, items in pairs(bank.tabs or {}) do
        if items[id] and (not found or tab < found) then found = tab end
    end
    if not found then return "" end
    local name = GetGuildBankTabInfo and GetGuildBankTabInfo(found)
    return (type(name) == "string" and name ~= "") and name or ("Tab " .. found)
end

local function money(copper)
    copper = math.floor(math.abs(copper or 0))
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    return string.format("%d|cffffd700g|r %d|cffc7c7cfs|r %d|cffeda55fc|r", g, s, c)
end

local function dateText(at)
    local _, m, d = Ledger()._civil(math.floor(at / Ledger().DAY))
    return UI.MONTHS[m]:sub(1, 3) .. " " .. d
end

local function itemsText(items, stock)
    local parts = {}
    for _, it in ipairs(items) do
        local name, r, g, b = itemInfo(it.id)
        local line = string.format("|cff%02x%02x%02x%s|r x%d", r * 255, g * 255, b * 255, name, it.n)
        local held = stock and (stock[it.id] or 0)
        if held and held < it.n then line = line .. " " .. UI.Bad() .. "(" .. held .. " in bank)|r" end
        parts[#parts + 1] = line
    end
    return table.concat(parts, "\n")
end

local contentSort = UI.NewSort({
    item = function(it) return it.name:lower() end,
    count = function(it) return it.n end,
    tab = function(it) return it.tab ~= "" and it.tab:lower() or nil end,
}, function(x, y)
    if x.name ~= y.name then return x.name < y.name end
    return x.id < y.id
end)

local function requestDialog(firstId)
    local COL, FIELD, COUNT, SPACE = 340, 190, 40, UI.SECTION_GAP
    local LINE = FIELD + 8 + COUNT
    local dlg = UI:Dialog("Bank request", COL + 2 * (UI.DIALOG_PAD + 2), 260)
    local form = UI:Panel(dlg.body, "Items", COL)
    form:SetPoint("TOPLEFT")
    local details = UI:Panel(dlg.body, "Details", COL)
    details:SetPoint("TOPLEFT", form, "BOTTOMLEFT", 0, -SPACE)
    details:SetFieldWidth(LINE)
    local picks = {}
    local postButton, more
    local function bankChoices()
        local out = {}
        for id, n in pairs(ns.Bank:Contents().items or {}) do
            out[#out + 1] = { id, (itemInfo(id)) .. " (" .. n .. ")" }
        end
        table.sort(out, function(x, y) return x[2] < y[2] end)
        return out
    end
    local function check()
        local any = false
        for _, p in ipairs(picks) do any = any or (p.id and (tonumber(p.box:GetText()) or 0) > 0) end
        if postButton then postButton:SetEnabled(any) end
    end
    local function fit()
        if more then more:SetShown(#picks < 6) end
        UI:FitDialogHeight(dlg, form:GetHeight() + SPACE + details:GetHeight())
    end
    local note = UI:EditBox(nil, nil, LINE)
    note:SetMaxLetters(120)
    UI.Hint(note, "What it is for")
    local function addPick(id)
        if #picks >= 6 then return end
        local line = CreateFrame("Frame")
        line:SetSize(LINE, 22)
        local p = { id = id }
        local d = UI:Dropdown(line, FIELD, bankChoices, function(v)
            p.id = v
            check()
        end)
        d:SetPoint("LEFT")
        if id then d:SetValue(id) else d.text:SetText("Pick an item") end
        p.box = UI:EditBox(line, nil, COUNT, true)
        p.box:SetMaxLetters(4)
        p.box:SetText("1")
        p.box:SetPoint("RIGHT")
        p.box:SetScript("OnTextChanged", check)
        picks[#picks + 1] = p
        form:AddRow("Item " .. #picks, line)
    end
    addPick(firstId)
    more = UI.PanelButton(form, "Add item", function()
        addPick(nil)
        fit()
        check()
    end)
    details:AddRow("Note", note, "What it is for")
    fit()
    postButton = UI:DialogButton(dlg, "Post", function()
        local parts = {}
        for _, p in ipairs(picks) do
            local n = tonumber(p.box:GetText()) or 0
            if p.id and n > 0 then parts[#parts + 1] = p.id .. ":" .. math.floor(n) end
        end
        local text = strtrim(note:GetText() or "")
        if #parts > 0 and Ledger():Add("bank.req", { id = Ledger():NewId("b"), items = table.concat(parts, ","),
            note = text ~= "" and text or nil }) then
            UI:CloseDialog()
        end
    end)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
    check()
end

local function mayNote()
    return Ledger():Allowed("bank")
end

local function whoText(who)
    if not who then return "–" end
    return UI.ColoredName(ns:NameKey(who) or who)
end

local function noteDialog(l, current)
    local FIELD = 240
    local dlg = UI:Dialog("Bank log note", 400, 170)
    local form = UI:Panel(dlg.body, "Log line", 372)
    form:SetPoint("TOPLEFT")
    form:SetFieldWidth(FIELD)
    form:AddRow("Date", UI:Text(form, "GameFontHighlight", dateText(l.at)))
    form:AddRow("By", UI:Text(form, "GameFontHighlight", whoText(l.who)))
    local itemText = UI:Text(form, "GameFontHighlight", "Gold")
    if l.id then
        local name, r, g, b = itemInfo(l.id)
        itemText:SetText(name)
        itemText:SetTextColor(r, g, b)
    end
    form:AddRow("Item", itemText)
    local value = l.id and l.n or l.gold
    local change = l.id and ((l.n > 0 and "+" or "") .. l.n) or ((l.gold > 0 and "+" or "-") .. money(l.gold))
    form:AddRow("Change", UI:Text(form, "GameFontHighlight",
        (value > 0 and UI.Good() or UI.Bad()) .. change .. "|r"))
    local box = UI:EditBox(nil, nil, FIELD)
    box:SetMaxLetters(120)
    box:SetText(current and current.text or "")
    UI.Hint(box, "Shown to the guild")
    form:AddRow("Note", box)
    box:SetFocus()
    local function send(text)
        local item, n = ns.Bank._lineValue(l)
        local data = current and { id = current.id, text = text }
            or { id = Ledger():NewId("bn"), at = math.floor(l.at), who = l.who, item = item, n = n, text = text }
        if not Ledger():Add("bank.note", data) then return UI:DialogError(dlg, "Not saved") end
        UI:CloseDialog()
    end
    local function save()
        local text = strtrim(box:GetText() or "")
        if text == "" then
            if current then return send(nil) end
            return UI:CloseDialog()
        end
        if current and text == current.text then return UI:CloseDialog() end
        send(text)
    end
    box:SetScript("OnEnterPressed", save)
    UI:DialogButton(dlg, "Save", save)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
    if current then UI:DialogDanger(dlg, "Remove", function() send(nil) end) end
    UI:FitDialog(dlg, form)
end

local function showTip(self)
    if not self.itemId and not self.note then return end
    ns.TipOwner(self)
    if self.itemId then
        GameTooltip:SetHyperlink("item:" .. self.itemId)
    else
        GameTooltip:SetText("Gold")
    end
    if self.note then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(self.note.text, 1, 1, 1, true)
        GameTooltip:AddLine("Note by " .. UI.MemberName(self.note.by), 0.6, 0.6, 0.6)
        GameTooltip:AddLine("Date: " .. dateText(self.note.t), 0.6, 0.6, 0.6)
    end
    GameTooltip:Show()
end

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
    r.a = UI:Text(r, "GameFontHighlight")
    r.a:SetWordWrap(false)
    r.b = UI:Text(r, "GameFontHighlight")
    r.c = UI:Text(r, "GameFontHighlight")
    r.c:SetWordWrap(false)
    r.d = UI:Text(r, "GameFontDisable")
    r.d:SetWordWrap(false)
    r.e = UI:Text(r, "GameFontHighlightSmall")
    r.e:SetWordWrap(false)
    r.e:SetJustifyH("LEFT")
    r.request = UI:Button(r, "Request", 70, function(self) requestDialog(self:GetParent().itemId) end)
    r.request:SetHeight(18)
    r.request:SetPoint("RIGHT", -4, 0)
    r.noteButton = UI:Button(r, "Note", 54, function(self)
        local p = self:GetParent()
        noteDialog(p.line, p.note)
    end)
    r.noteButton:SetHeight(18)
    r.noteButton:SetPoint("RIGHT", -4, 0)
    UI.ItemHover(r, showTip, r.icon, r.a)
    r:SetScript("OnClick", function(self) UI.LinkToChat(self.itemId) end)
    UI.NameClick(r, function(self) return self.who end)
    rows[i] = r
    return r
end

local function layout(r)
    r.icon:ClearAllPoints()
    r.a:ClearAllPoints()
    r.b:ClearAllPoints()
    r.c:ClearAllPoints()
    r.d:ClearAllPoints()
    r.e:ClearAllPoints()
    if view == "contents" then
        r.icon:SetPoint("LEFT", 6, 0)
        r.a:SetPoint("LEFT", 26, 0)
        r.a:SetPoint("RIGHT", r, "RIGHT", -ITEM_RIGHT, 0)
        r.b:SetPoint("RIGHT", r, "RIGHT", -COUNT_RIGHT, 0)
        r.b:SetWidth(COUNT_W)
        r.b:SetJustifyH("CENTER")
        r.c:SetPoint("LEFT", 6, 0)
        r.c:SetWidth(1)
        r.d:SetPoint("RIGHT", r, "RIGHT", -TAB_RIGHT, 0)
        r.d:SetWidth(TAB_W)
        r.d:SetJustifyH("CENTER")
        r.e:Hide()
        r.noteButton:Hide()
    else
        r.c:SetPoint("LEFT", 6, 0)
        r.c:SetWidth(48)
        r.d:SetPoint("LEFT", 58, 0)
        r.d:SetWidth(100)
        r.d:SetJustifyH("LEFT")
        r.icon:SetPoint("LEFT", 162, 0)
        r.a:SetPoint("LEFT", 182, 0)
        r.a:SetWidth(190)
        r.b:SetPoint("LEFT", 376, 0)
        r.b:SetWidth(90)
        r.b:SetJustifyH("RIGHT")
        r.e:SetPoint("LEFT", 480, 0)
        r.e:SetPoint("RIGHT", r, "RIGHT", mayNote() and -62 or -6, 0)
        r.e:Show()
    end
end

local function fillContents(bank)
    local shown = {}
    for id, n in pairs(bank.items or {}) do
        local name = itemInfo(id)
        if query == "" or name:lower():find(query, 1, true) then
            shown[#shown + 1] = { id = id, n = n, name = name, tab = tabOf(bank, id) }
        end
    end
    contentSort:Apply(shown)
    for i, it in ipairs(shown) do
        local r = row(i)
        layout(r)
        r.itemId, r.note, r.line, r.who = it.id, nil, nil, nil
        local name, cr, cg, cb, icon = itemInfo(it.id)
        r.icon:SetTexture(icon)
        r.icon:Show()
        r.a:SetText(name)
        r.a:SetTextColor(cr, cg, cb)
        r.b:SetText(tostring(it.n))
        r.b:SetTextColor(1, 1, 1)
        r.c:SetText("")
        r.d:SetText(it.tab)
        r.d:SetTextColor(0.5, 0.5, 0.5)
        r.request:Show()
        r.stripe:SetShown(i % 2 == 0)
        r:Show()
    end
    return #shown, #shown == 0 and (next(bank.items or {}) and "search" or bank.at and "empty" or "unshared") or nil
end

local function matches(l, note)
    if query == "" then return true end
    local name = l.id and itemInfo(l.id) or "Gold"
    for _, text in ipairs({ name, l.who or "", note and note.text or "" }) do
        if text:lower():find(query, 1, true) then return true end
    end
    return false
end

local function fillLog(bank)
    local shown = {}
    local notes = ns.Bank._matchNotes(bank.log, Ledger():BankNotes())
    for i = #(bank.log or {}), 1, -1 do
        local l = bank.log[i]
        local kind = (l.n or l.gold or 0) > 0 and "in" or "out"
        if (logKind == "all" or logKind == kind) and matches(l, notes[l]) then shown[#shown + 1] = l end
    end
    local canNote = mayNote()
    for i, l in ipairs(shown) do
        local r = row(i)
        layout(r)
        r.itemId, r.line, r.note = l.id, l, notes[l]
        r.who = l.who and (ns:NameKey(l.who) or l.who) or nil
        r.request:Hide()
        r.noteButton:SetShown(canNote)
        r.noteButton:SetText(r.note and "Edit" or "Note")
        r.c:SetTextColor(0.67, 0.67, 0.67)
        r.c:SetText(dateText(l.at))
        r.d:SetTextColor(1, 1, 1)
        r.d:SetText(whoText(l.who))
        r.e:SetText(r.note and r.note.text or "")
        if l.id then
            local name, cr, cg, cb, icon = itemInfo(l.id)
            r.icon:SetTexture(icon)
            r.icon:Show()
            r.a:SetText(name)
            r.a:SetTextColor(cr, cg, cb)
            r.b:SetText((l.n > 0 and "+" or "") .. l.n)
        else
            r.icon:SetTexture(COIN)
            r.icon:Show()
            r.a:SetText("Gold")
            r.a:SetTextColor(1, 0.82, 0)
            r.b:SetText((l.gold > 0 and "+" or "-") .. money(l.gold))
        end
        local value = l.n or l.gold or 0
        r.b:SetTextColor(1, 1, 1)
        r.b:SetText((value > 0 and UI.Good() or UI.Bad()) .. r.b:GetText() .. "|r")
        r.stripe:SetShown(i % 2 == 0)
        r:Show()
    end
    return #shown, #shown == 0 and ((#(bank.log or {}) > 0) and "search" or "log") or nil
end

local CLOSED_SHOWN = 20
local MORE_ROOM = 150
local CARD_LINES = { "Status", "Asked by", "Date", "Items", "Note", "Officer" }

local function card(i)
    if cards[i] then return cards[i] end
    local c = CreateFrame("Frame", nil, reqScroll.content)
    local bg = c:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.35)
    UI.NameMouse(c, function(self) return self.by end)
    local head = CreateFrame("Frame", nil, c)
    head:SetHeight(20)
    head:SetPoint("TOPLEFT")
    head:SetPoint("TOPRIGHT")
    local headBg = head:CreateTexture(nil, "BACKGROUND")
    headBg:SetAllPoints()
    UI.Paint(headBg, "th")
    c.number = UI:Text(head, "GameFontNormalSmall")
    c.number:SetPoint("LEFT", 6, 0)
    c.lines, c.labels = {}, {}
    for _, label in ipairs(CARD_LINES) do
        local l = UI:Text(c, "GameFontDisableSmall", label)
        l:SetWidth(60)
        local v = UI:Text(c, "GameFontHighlightSmall")
        v:SetPoint("TOPLEFT", l, "TOPRIGHT", 4, 0)
        v:SetWordWrap(false)
        c.lines[label], c.labels[label] = v, l
    end
    c:SetScript("OnSizeChanged", function(self, w)
        for _, v in pairs(self.lines) do v:SetWidth(math.max(20, (w or 0) - 76)) end
    end)
    c.buttons = {}
    for j = 1, 2 do
        local b = UI:Button(c, "", 80)
        b:SetHeight(20)
        if j == 1 then b:SetPoint("BOTTOMRIGHT", -6, 6) else b:SetPoint("RIGHT", c.buttons[1], "LEFT", -4, 0) end
        c.buttons[j] = b
    end
    cards[i] = c
    return c
end

local LINE = 15
local function place(c, itemCount)
    local y = 23
    for _, label in ipairs(CARD_LINES) do
        local l = c.labels[label]
        l:ClearAllPoints()
        l:SetPoint("TOPLEFT", c, "TOPLEFT", 6, -y)
        y = y + LINE * (label == "Items" and math.max(1, itemCount) or 1)
    end
    c:SetHeight(y + 34)
end

local function send(r, op)
    if not Ledger():Add("bank.step", { id = r.id, op = op }) then ns:Print("Not allowed") end
end

local function step(r, op)
    if op ~= "cancel" then return send(r, op) end
    UI:Confirm("Cancel request", "Cancel request #" .. r.n .. "?\nOfficers no longer see it.", "Cancel request",
        function() send(r, op) end)
end

local function actions(r)
    local out = {}
    local officer = Ledger():Allowed("bank")
    if r.status == "waiting" and officer and r.by ~= me() then
        out[#out + 1] = { "Approve", "approve" }
        out[#out + 1] = { "Decline", "decline" }
    elseif r.status == "approved" and officer then
        out[#out + 1] = { "Mark filled", "fill" }
    elseif r.status == "waiting" and r.by == me() then
        out[#out + 1] = { "Cancel", "cancel" }
    end
    return out
end

local function openRequests()
    local n, waiting = 0, 0
    for _, r in pairs(Ledger():State().bankReqs) do
        if r.status == "waiting" or r.status == "approved" then n = n + 1 end
        if r.status == "waiting" then waiting = waiting + 1 end
    end
    return n, waiting
end

local function updateAlert()
    if not ns.Ledger or not UI.SetTabAlert then return end
    local n = openRequests()
    UI:SetTabAlert("bank", n > 0 and Ledger():Allowed("bank"))
end

local function fillRequests()
    local y = 0
    local shown, closed = {}, 0
    for _, r in ipairs(Ledger():BankRequests()) do
        local open = r.status == "waiting" or r.status == "approved"
        if not open then closed = closed + 1 end
        if open or closed <= CLOSED_SHOWN then shown[#shown + 1] = r end
    end
    local bank = ns.Bank:Contents()
    local stock = bank.at and bank.items or nil
    for i, r in ipairs(shown) do
        local f = card(i)
        place(f, #r.items)
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", 0, -y)
        f:SetPoint("RIGHT", reqScroll.content, "RIGHT")
        y = y + f:GetHeight() + 6
        f.number:SetText("#" .. r.n)
        f.by = r.by
        f.lines.Status:SetText(statusColour(r.status) .. (STATUS[r.status] or r.status) .. "|r")
        f.lines["Asked by"]:SetText(UI.ColoredName(r.by))
        f.lines.Date:SetText(dateText(r.at))
        f.lines.Items:SetText(itemsText(r.items, (r.status == "waiting" or r.status == "approved") and stock))
        f.lines.Note:SetText(r.note or "–")
        f.lines.Officer:SetText(r.officer and UI.ColoredName(r.officer) or "–")
        local acts = actions(r)
        for j, button in ipairs(f.buttons) do
            local a = acts[j]
            button:SetShown(a ~= nil)
            if a then
                button:SetText(a[1])
                button:SetScript("OnClick", function() step(r, a[2]) end)
            end
        end
        f:Show()
    end
    for i = #shown + 1, #cards do cards[i]:Hide() end
    reqScroll.none:SetShown(#shown == 0)
    reqScroll:Fit(y)
    local open = openRequests()
    reqButton:SetText(open > 0 and ("Requests (" .. open .. ")") or "Requests")
    if lastOpen == nil or (open > 0) ~= (lastOpen > 0) then
        if open > 0 then drawer:Open() else drawer:Close() end
    end
    lastOpen = open
end

local function clearSearch()
    logKind = "all"
    logFilter:SetValue(logKind)
    page.search:SetText("")
    query = ""
    refresh()
end

local EMPTY = {
    search = { "No matches", nil, "Clear search", clearSearch },
    empty = { "The guild bank is empty", "Items show here after the next deposit" },
    unshared = { "Guild bank not shared yet", "Opening the guild bank in game shares its contents with the guild" },
    log = { "No deposits or withdrawals yet", "Changes show here after the guild bank is opened in game" },
    more = { "Several items at once", "One request holds up to six items from this list", "New request",
        function() requestDialog(nil) end },
}

local emptyKind, emptyCount = nil, 0
local function showEmpty(kind, count)
    emptyKind, emptyCount = kind, count
    local e = scroll.none
    local room = (scroll:GetHeight() or 0) - count * ROW_HEIGHT
    if not kind and view == "contents" and query == "" and room >= MORE_ROOM and not drawer:IsOpen() then
        kind = "more"
    end
    local text = EMPTY[kind] or {}
    e:Say(text[1], text[2], text[3], text[4])
    e:ClearAllPoints()
    if kind == "more" then
        e:SetPoint("BOTTOM", scroll, "BOTTOM", 0, math.floor((room - e:GetHeight()) / 2))
    else
        e:SetPoint("CENTER", scroll, "CENTER", 0, 20)
    end
end

refresh = function()
    if not page or not page:IsVisible() then return end
    local bank = ns.Bank:Contents()
    local count, empty
    sortHead:SetShown(view == "contents")
    contentSort:Update()
    if view == "contents" then
        count, empty = fillContents(bank)
        for i = 1, #cols do cols[i]:SetText("") end
    else
        count, empty = fillLog(bank)
        local labels = { "Date", "Who", "Item", "Change", "Note" }
        for i = 1, #cols do cols[i]:SetText(labels[i]) end
    end
    local lefts = view == "contents" and { 26, 346, 404, 404, 404 } or { 6, 58, 182, 424, 480 }
    for i = 1, #cols do
        cols[i]:ClearAllPoints()
        cols[i]:SetPoint("LEFT", lefts[i], 0)
    end
    for i = count + 1, #rows do rows[i]:Hide() end
    scroll:Fit(count * ROW_HEIGHT)
    headCount:SetText(view == "contents" and (count .. (count == 1 and " item" or " items")) or
        (count .. (count == 1 and " change" or " changes")))
    goldText:SetText(bank.gold and money(bank.gold) or "")
    if bank.at then
        source:SetText((bank.src == "vault" and "Guild vault updated " or ("Shared by " .. UI.ColoredName(bank.by) ..
            " on ")) .. dateText(bank.at))
    else
        source:SetText("Not shared yet")
    end
    viewSeg:SetSelected(view)
    logFilter:SetShown(view == "log" and Ledger():IsOfficerKey(me()))
    fillRequests()
    showEmpty(empty, count)
    updateAlert()
end

local function build(container)
    page = container
    page.search = UI:CreateSearchBox(page, "Search items", function(text)
        query = text
        refresh()
    end)
    viewSeg = UI:Segment(page.toolbar, 160, { { "contents", "Contents" }, { "log", "Log" } }, function(v)
        view = v
        refresh()
    end)
    viewSeg:SetPoint("LEFT", 250, 0)
    logFilter = UI:Dropdown(page.toolbar, 120, function()
        return { { "all", "All changes" }, { "in", "Deposits" }, { "out", "Withdrawals" } }
    end, function(v)
        logKind = v
        refresh()
    end)
    logFilter:SetPoint("LEFT", viewSeg, "RIGHT", 10, 0)
    logFilter:SetValue(logKind)
    goldText = page.toolbar:CreateFontString(nil, "ARTWORK", UI.Font("GameFontHighlight"))
    goldText:SetPoint("RIGHT", -10, 0)
    reqButton = UI:FlatButton(page.toolbar, "Requests", 110, function()
        if drawer:IsOpen() then drawer:Close() else drawer:Open() end
    end)
    reqButton:SetHeight(20)
    reqButton:SetPoint("RIGHT", goldText, "LEFT", -14, 0)
    source = page.toolbar:CreateFontString(nil, "ARTWORK", UI.Font("GameFontDisable"))
    UI.NameLinks(page.toolbar)
    source:SetPoint("RIGHT", reqButton, "LEFT", -14, 0)

    drawer = UI:CreateDrawer(page, REQUESTS_WIDTH, { key = "bank.requests", min = 260, max = 480 })
    local side = drawer.content
    local reqBar = UI:SectionBar(side, "Requests")
    reqBar:SetPoint("TOPLEFT")
    reqBar:SetPoint("TOPRIGHT", -24, 0)
    local newButton = UI:Button(reqBar, "New request", 100, function() requestDialog(nil) end)
    newButton:SetHeight(18)
    newButton:SetPoint("RIGHT", -3, 0)
    reqScroll = UI:Scroll(side, REQUESTS_WIDTH - 54)
    reqScroll:SetPoint("TOPLEFT", reqBar, "BOTTOMLEFT", 4, -6)
    reqScroll:SetPoint("BOTTOMRIGHT", -24, 6)
    reqScroll:EdgeToEdge(24, 6)
    reqScroll.none = UI:Text(reqScroll.content, "GameFontDisable",
        "No requests|nNew request asks the officers for items")
    reqScroll.none:SetPoint("TOPLEFT", 4, -2)
    reqScroll.none:SetJustifyH("LEFT")
    UI.Tint(reqScroll.none, "dim")

    local head = CreateFrame("Frame", nil, page)
    head:SetHeight(20)
    head:SetPoint("TOPLEFT", 4, -4)
    head:SetPoint("RIGHT", drawer, "LEFT", -8, 0)
    local headBg = head:CreateTexture(nil, "BACKGROUND")
    headBg:SetAllPoints()
    UI.Paint(headBg, "th")
    cols = {}
    for i = 1, 5 do cols[i] = UI:Text(head, "GameFontHighlightSmall") end
    sortHead = CreateFrame("Frame", nil, head)
    sortHead:SetAllPoints()
    contentSort:Header(sortHead, { key = "item", label = "Item", left = 26, right = ITEM_RIGHT + BAR_ROOM }, refresh)
    local function rightHeader(key, label, right, width)
        local h = contentSort:Header(sortHead, { key = key, label = label, left = 0, width = width }, refresh)
        h:ClearAllPoints()
        h:SetPoint("TOP")
        h:SetPoint("BOTTOM")
        h:SetPoint("RIGHT", sortHead, "RIGHT", -(right + BAR_ROOM), 0)
        h.text:ClearAllPoints()
        h.text:SetPoint("CENTER", -5, 0)
    end
    rightHeader("count", "Count", COUNT_RIGHT, COUNT_W)
    rightHeader("tab", "Bank tab", TAB_RIGHT, TAB_W)
    headCount = UI:Text(head, "GameFontDisableSmall")
    headCount:SetPoint("CENTER", head, "RIGHT", -(REQ_W / 2 + BAR_ROOM), 0)
    scroll = UI:Scroll(page, 400)
    scroll:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -2)
    scroll:SetPoint("BOTTOMRIGHT", drawer, "BOTTOMLEFT", -8, 4)
    UI.UnderBar(scroll, 22, true)
    list = scroll.content
    scroll.none = UI:EmptyState(page)
    local function again() showEmpty(emptyKind, emptyCount) end
    drawer:HookScript("OnShow", again)
    drawer:HookScript("OnHide", again)
    scroll:HookScript("OnSizeChanged", again)

    page:HookScript("OnShow", function()
        lastOpen = nil
        refresh()
    end)
    ns.RegisterCallback(page, "LEDGER_UPDATED", refresh)
    ns.RegisterCallback(page, "BANK_UPDATED", refresh)
    ns:On("GET_ITEM_INFO_RECEIVED", UI.Settled(function() refresh() end, 0.5))
    refresh()
end

UI:RegisterPage({ key = "bank", label = "Bank", order = 70, build = build })

local alertOwner = {}
ns.RegisterCallback(alertOwner, "LEDGER_UPDATED", updateAlert)
ns.RegisterCallback(alertOwner, "ROSTER_UPDATED", updateAlert)

function UI:ShowBankRequests()
    self:ShowPage("bank")
    if drawer and not drawer:IsOpen() then drawer:Open() end
end
