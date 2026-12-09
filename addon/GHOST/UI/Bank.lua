-- The Bank page shows what the guild bank holds, in two views. Contents lists the items with a Request button on
-- each row, and Log lists every deposit and withdrawal worked out from one look at the bank to the next. Beside
-- both, the Requests column holds the members' requests as cards that officers approve, decline and fill.

local ADDON, ns = ...
local GetItemInfo = ns.GetItemInfo
local GetItemIcon = ns.GetItemIcon
local GetItemQualityColor = ns.GetItemQualityColor
local UI = ns.UI

local ROW_HEIGHT = 20
local REQUESTS_WIDTH = 330
local HOVER = "Interface\\FriendsFrame\\UI-FriendsFrame-HighlightBar-Blue"
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local STATUS = { waiting = "Waiting", approved = "Approved", declined = "Declined", cancelled = "Cancelled",
    filled = "Filled" }
local STATUS_COLOR = { waiting = { 1, 0.82, 0 }, approved = { 0.4, 0.75, 1 }, filled = { 0.25, 0.85, 0.25 },
    declined = { 0.9, 0.3, 0.3 }, cancelled = { 0.6, 0.6, 0.6 } }

local page, scroll, list, headCount, source, goldText, viewSeg, logFilter, reqScroll, cols
local rows, cards = {}, {}
local view, query, logKind = "contents", "", "all"
local confirmCancel
local refresh

local function Ledger() return ns.Ledger end
local function me() return ns:PlayerKey() end

local function itemInfo(id)
    local name, _, quality, _, _, _, _, _, _, icon = GetItemInfo(id)
    local r, g, b = 1, 1, 1
    if quality and GetItemQualityColor then r, g, b = GetItemQualityColor(quality) end
    return name or ("Item " .. id), r, g, b, icon or (GetItemIcon and GetItemIcon(id)) or QUESTION
end

-- Kind is the item's type as the game names it, such as Consumable or Trade Goods.
local function kindOf(id)
    local _, _, _, _, _, kind = GetItemInfo(id)
    return kind or ""
end

-- TabOf names the first vault tab holding an item, by the tab's own name when the game gives it.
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

local function itemsText(items)
    local parts = {}
    for _, it in ipairs(items) do
        local name, r, g, b = itemInfo(it.id)
        parts[#parts + 1] = string.format("|cff%02x%02x%02x%s|r x%d", r * 255, g * 255, b * 255, name, it.n)
    end
    return table.concat(parts, ", ")
end

------------------------------------------------------------------------------------------------------------
-- The request form
------------------------------------------------------------------------------------------------------------

-- A request carries one item or several, each with a count, and a note on what it is for.
local function requestDialog(firstId)
    local WIDTH = 440
    local dlg = UI:Dialog("Bank request", WIDTH, 260)
    local form = UI:Panel(dlg.body, "Request", WIDTH - 28)
    form:SetPoint("TOPLEFT")
    local picks = {}
    local postButton
    local function bankChoices()
        local out = {}
        for id, n in pairs(ns.Bank:Contents().items or {}) do
            out[#out + 1] = { id, (itemInfo(id)) .. " · " .. n }
        end
        table.sort(out, function(x, y) return x[2] < y[2] end)
        return out
    end
    local function check()
        local any = false
        for _, p in ipairs(picks) do any = any or (p.id and (tonumber(p.box:GetText()) or 0) > 0) end
        if postButton then postButton:SetEnabled(any) end
    end
    local note = UI:EditBox(nil, nil, 260)
    note:SetMaxLetters(120)
    local function addPick(id)
        if #picks >= 6 then return end
        local line = CreateFrame("Frame")
        line:SetSize(320, 24)
        local p = { id = id }
        local d = UI:Dropdown(line, 230, bankChoices, function(v)
            p.id = v
            check()
        end)
        d:SetPoint("LEFT")
        if id then d:SetValue(id) else d.text:SetText("Pick an item") end
        p.box = UI:EditBox(line, nil, 40, true)
        p.box:SetMaxLetters(4)
        p.box:SetText("1")
        p.box:SetPoint("LEFT", d, "RIGHT", 10, 0)
        p.box:SetScript("OnTextChanged", check)
        picks[#picks + 1] = p
        form:AddRow(#picks == 1 and "Items" or "", line)
    end
    addPick(firstId)
    local more = UI:Button(nil, "Add item", 90, function()
        addPick(nil)
        dlg:SetHeight(34 + form:GetHeight() + 56)
        check()
    end)
    form:AddRow("Note", note, "What it is for")
    form:AddRow("", more)
    dlg:SetHeight(34 + form:GetHeight() + 56)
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

------------------------------------------------------------------------------------------------------------
-- Rows, shared by both views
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
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture(HOVER)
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
    r.request = UI:Button(r, "Request", 70, function(self) requestDialog(self:GetParent().itemId) end)
    r.request:SetHeight(18)
    r.request:SetPoint("RIGHT", -4, 0)
    r:SetScript("OnEnter", function(self)
        if not self.itemId then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink("item:" .. self.itemId)
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", GameTooltip_Hide)
    rows[i] = r
    return r
end

-- Layout puts a row's cells where the current view wants them.
local function layout(r)
    r.icon:ClearAllPoints()
    r.a:ClearAllPoints()
    r.b:ClearAllPoints()
    r.c:ClearAllPoints()
    if view == "contents" then
        r.icon:SetPoint("LEFT", 6, 0)
        r.a:SetPoint("LEFT", 26, 0)
        r.a:SetWidth(300)
        r.b:SetPoint("LEFT", 330, 0)
        r.b:SetWidth(60)
        r.b:SetJustifyH("RIGHT")
        r.c:SetPoint("LEFT", 404, 0)
        r.c:SetWidth(120)
        r.d:ClearAllPoints()
        r.d:SetPoint("LEFT", 530, 0)
        r.d:SetPoint("RIGHT", -80, 0)
        r.d:Show()
    else
        r.c:SetPoint("LEFT", 6, 0)
        r.c:SetWidth(60)
        r.icon:SetPoint("LEFT", 70, 0)
        r.a:SetPoint("LEFT", 90, 0)
        r.a:SetWidth(260)
        r.b:SetPoint("LEFT", 356, 0)
        r.b:SetWidth(90)
        r.b:SetJustifyH("RIGHT")
        r.d:Hide()
    end
end

local function fillContents(bank)
    local shown = {}
    for id, n in pairs(bank.items or {}) do
        local name = itemInfo(id)
        if query == "" or name:lower():find(query, 1, true) then shown[#shown + 1] = { id = id, n = n, name = name } end
    end
    table.sort(shown, function(x, y)
        if x.name ~= y.name then return x.name < y.name end
        return x.id < y.id
    end)
    for i, it in ipairs(shown) do
        local r = row(i)
        layout(r)
        r.itemId = it.id
        local name, cr, cg, cb, icon = itemInfo(it.id)
        r.icon:SetTexture(icon)
        r.icon:Show()
        r.a:SetText(name)
        r.a:SetTextColor(cr, cg, cb)
        r.b:SetText(tostring(it.n))
        r.b:SetTextColor(1, 1, 1)
        r.c:SetText(kindOf(it.id))
        r.c:SetTextColor(0.75, 0.75, 0.75)
        r.d:SetText(tabOf(bank, it.id))
        r.request:Show()
        r.stripe:SetShown(i % 2 == 0)
        r:Show()
    end
    return #shown, #shown == 0 and (next(bank.items or {}) and "No matches" or bank.at and "The guild bank is empty"
        or "Nothing shared yet · open the guild bank") or nil
end

local function fillLog(bank)
    local shown = {}
    for i = #(bank.log or {}), 1, -1 do
        local l = bank.log[i]
        local kind = (l.n or l.gold or 0) > 0 and "in" or "out"
        if logKind == "all" or logKind == kind then
            local name = l.id and itemInfo(l.id) or "Gold"
            if query == "" or name:lower():find(query, 1, true) then shown[#shown + 1] = l end
        end
    end
    for i, l in ipairs(shown) do
        local r = row(i)
        layout(r)
        r.itemId = l.id
        r.request:Hide()
        r.c:SetTextColor(1, 1, 1)
        r.c:SetText("|cffaaaaaa" .. dateText(l.at) .. (l.who and (" · " .. l.who) or "") .. "|r")
        if l.id then
            local name, cr, cg, cb, icon = itemInfo(l.id)
            r.icon:SetTexture(icon)
            r.icon:Show()
            r.a:SetText(name)
            r.a:SetTextColor(cr, cg, cb)
            r.b:SetText((l.n > 0 and "+" or "") .. l.n)
        else
            r.icon:Hide()
            r.a:SetText("Gold")
            r.a:SetTextColor(1, 0.82, 0)
            r.b:SetText((l.gold > 0 and "+" or "-") .. money(l.gold))
        end
        local value = l.n or l.gold or 0
        if value > 0 then r.b:SetTextColor(0.3, 0.9, 0.3) else r.b:SetTextColor(1, 0.4, 0.4) end
        r.stripe:SetShown(i % 2 == 0)
        r:Show()
    end
    return #shown, #shown == 0 and "No deposits or withdrawals yet" or nil
end

------------------------------------------------------------------------------------------------------------
-- Request cards
------------------------------------------------------------------------------------------------------------

local CARD_LINES = { "Status", "Asked by", "Items", "Note", "Officer" }

local function card(i)
    if cards[i] then return cards[i] end
    local c = CreateFrame("Frame", nil, reqScroll.content)
    c:SetWidth(REQUESTS_WIDTH - 30)
    local bg = c:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.35)
    local head = CreateFrame("Frame", nil, c)
    head:SetHeight(20)
    head:SetPoint("TOPLEFT")
    head:SetPoint("TOPRIGHT")
    local headBg = head:CreateTexture(nil, "BACKGROUND")
    headBg:SetAllPoints()
    UI.Paint(headBg, "th")
    c.number = UI:Text(head, "GameFontNormalSmall")
    c.number:SetPoint("LEFT", 6, 0)
    c.lines = {}
    local above = head
    for _, label in ipairs(CARD_LINES) do
        local l = UI:Text(c, "GameFontDisableSmall", label)
        l:SetPoint("TOPLEFT", above, "BOTTOMLEFT", above == head and 6 or 0, -3)
        l:SetWidth(60)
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

local function step(r, op)
    if op == "cancel" and confirmCancel ~= r.id then
        confirmCancel = r.id
        return refresh()
    end
    confirmCancel = nil
    if not Ledger():Add("bank.step", { id = r.id, op = op }) then ns:Print("Not allowed") end
end

local function actions(r)
    local out = {}
    local officer = Ledger():IsOfficerKey(me())
    if r.status == "waiting" and officer and r.by ~= me() then
        out[#out + 1] = { "Approve", "approve" }
        out[#out + 1] = { "Decline", "decline" }
    elseif r.status == "approved" and officer then
        out[#out + 1] = { "Filled", "fill" }
    elseif r.status == "waiting" and r.by == me() then
        out[#out + 1] = { confirmCancel == r.id and "Confirm" or "Cancel", "cancel" }
    end
    return out
end

local function fillRequests()
    local y = 0
    local shown = Ledger():BankRequests()
    for i, r in ipairs(shown) do
        local f = card(i)
        f:ClearAllPoints()
        f:SetPoint("TOPLEFT", 0, -y)
        y = y + f:GetHeight() + 6
        f.number:SetText("#" .. r.n)
        local col = STATUS_COLOR[r.status] or { 1, 1, 1 }
        f.lines.Status:SetText(STATUS[r.status] or r.status)
        f.lines.Status:SetTextColor(col[1], col[2], col[3])
        f.lines["Asked by"]:SetText(UI.MemberName(r.by) .. " · " .. dateText(r.at))
        f.lines.Items:SetText(itemsText(r.items))
        f.lines.Note:SetText(r.note or "–")
        f.lines.Officer:SetText(r.officer and UI.MemberName(r.officer) or "–")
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
end

------------------------------------------------------------------------------------------------------------
-- Building and refreshing
------------------------------------------------------------------------------------------------------------

refresh = function()
    if not page or not page:IsVisible() then return end
    local bank = ns.Bank:Contents()
    local count, empty
    if view == "contents" then
        count, empty = fillContents(bank)
        cols[1]:SetText("Item")
        cols[2]:SetText("Count")
        cols[3]:SetText("Kind")
        cols[4]:SetText("Bank tab")
    else
        cols[4]:SetText("")
        count, empty = fillLog(bank)
        cols[1]:SetText("Date")
        cols[2]:SetText("Item")
        cols[3]:SetText("Change")
    end
    cols[1]:ClearAllPoints()
    cols[2]:ClearAllPoints()
    cols[3]:ClearAllPoints()
    cols[4]:ClearAllPoints()
    if view == "contents" then
        cols[1]:SetPoint("LEFT", 26, 0)
        cols[2]:SetPoint("LEFT", 346, 0)
        cols[3]:SetPoint("LEFT", 404, 0)
        cols[4]:SetPoint("LEFT", 530, 0)
    else
        cols[1]:SetPoint("LEFT", 6, 0)
        cols[2]:SetPoint("LEFT", 90, 0)
        cols[3]:SetPoint("LEFT", 396, 0)
    end
    for i = count + 1, #rows do rows[i]:Hide() end
    scroll:Fit(count * ROW_HEIGHT)
    scroll.none:SetText(empty or "")
    scroll.none:SetShown(empty ~= nil)
    headCount:SetText(view == "contents" and (count .. (count == 1 and " item" or " items")) or
        (count .. (count == 1 and " change" or " changes")))
    goldText:SetText(bank.gold and money(bank.gold) or "")
    local st = Ledger():State()
    if bank.at then
        source:SetText((bank.src == "vault" and "Guild vault" or ("Bank · " .. UI.MemberName(bank.by))) ..
            " · updated " .. dateText(bank.at))
    elseif ns.Bank.HasVault() then
        source:SetText("Open the guild bank to share it")
    elseif st.bankChar then
        source:SetText("Bank · " .. UI.MemberName(st.bankChar) .. " · not shared yet")
    else
        source:SetText("No bank character named")
    end
    viewSeg:SetSelected(view)
    logFilter:SetShown(view == "log" and Ledger():IsOfficerKey(me()))
    fillRequests()
end

local function build(container)
    page = container
    UI:CreateSearchBox(page, "Search items", function(text)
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
    goldText = page.toolbar:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    goldText:SetPoint("RIGHT", -10, 0)
    source = page.toolbar:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    source:SetPoint("RIGHT", goldText, "LEFT", -14, 0)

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
    reqScroll = UI:Scroll(side, REQUESTS_WIDTH - 30)
    reqScroll:SetPoint("TOPLEFT", reqBar, "BOTTOMLEFT", 4, -6)
    reqScroll:SetPoint("BOTTOMRIGHT", -24, 6)
    reqScroll.none = UI:Text(reqScroll.content, "GameFontDisable", "No requests")
    reqScroll.none:SetPoint("TOPLEFT", 4, -2)

    local head = CreateFrame("Frame", nil, page)
    head:SetHeight(20)
    head:SetPoint("TOPLEFT", 4, -4)
    head:SetPoint("RIGHT", side, "LEFT", -8, 0)
    local headBg = head:CreateTexture(nil, "BACKGROUND")
    headBg:SetAllPoints()
    UI.Paint(headBg, "th")
    cols = {}
    for i = 1, 4 do cols[i] = UI:Text(head, "GameFontHighlightSmall") end
    headCount = UI:Text(head, "GameFontDisableSmall")
    headCount:SetPoint("RIGHT", -24, 0)
    scroll = UI:Scroll(page, 400)
    scroll:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -2)
    scroll:SetPoint("BOTTOMRIGHT", side, "BOTTOMLEFT", -30, 0)
    scroll:SetScript("OnSizeChanged", function(_, w) scroll.content:SetWidth(w) end)
    list = scroll.content
    scroll.none = UI:Text(list, "GameFontDisable", "")
    scroll.none:SetPoint("TOPLEFT", 8, -6)

    page:HookScript("OnShow", refresh)
    ns.RegisterCallback(page, "LEDGER_UPDATED", refresh)
    ns.RegisterCallback(page, "BANK_UPDATED", refresh)
    refresh()
end

UI:RegisterPage({ key = "bank", label = "Bank", order = 70, build = build })

-- On a client without the game's guild bank, officers name a bank character in the Guild settings.
if ns.Bank.HasVault() then return end
UI:AddSetting("guild", "Bank", { kind = "choice", label = "Bank character",
    tip = "Its bags · bank and gold fill the Bank page",
    choices = function()
        local out = { { false, "None" } }
        local members = ns.Roster and ns.Roster:GetMembers() or {}
        table.sort(members, function(x, y) return (x.name or x.key) < (y.name or y.key) end)
        for _, m in ipairs(members) do out[#out + 1] = { m.key, m.name or m.key } end
        return out
    end,
    get = function() return ns.Ledger and ns.Ledger:State().bankChar or false end,
    set = function(v)
        if not ns.Ledger:Add("bank.char", { m = v or nil }) then ns:Print("Officers only") end
    end })
