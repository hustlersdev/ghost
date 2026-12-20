local ADDON, ns = ...
local UI = ns.UI

local ROW_HEIGHT = 18
local TABS = { { "dash", "Dashboard" }, { "log", "Log" }, { "members", "Members" }, { "trials", "Trials" },
    { "recruit", "Recruiting" }, { "recommended", "Recommended" }, { "pugs", "Pugs" }, { "lfg", "LFG" } }
local SEARCHED = { log = true, members = true, trials = true, recommended = true, pugs = true, lfg = true }

local page, tabSeg, search, views = nil, nil, nil, {}
local tab, query, logTeam, memberKind = "dash", "", "all", "all"
local logWho, logKind, logSince = "all", "all", "all"
local refresh

local function Ledger() return ns.Ledger end

local function dateText(at)
    local _, m, d = Ledger()._civil(math.floor(at / Ledger().DAY))
    return UI.MONTHS[m]:sub(1, 3) .. " " .. d
end

local function nameRow(r, line)
    UI.NameRow(r, line.click, line.name, line.tip ~= nil)
end

local function lineList(parent)
    local scroll = UI:Scroll(parent, 400)
    scroll.rows = {}
    scroll:EdgeToEdge(24, 0)
    function scroll:Fill(lines, empty)
        for i, line in ipairs(lines) do
            local r = self.rows[i]
            if not r then
                r = CreateFrame("Button", nil, self.content)
                r:SetHeight(ROW_HEIGHT)
                r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
                r:SetPoint("RIGHT")
                local hl = r:CreateTexture(nil, "HIGHLIGHT")
                hl:SetAllPoints()
                hl:SetColorTexture(1, 1, 1, 0.05)
                UI.RowFill(hl)
                r.stripe = r:CreateTexture(nil, "BACKGROUND")
                r.stripe:SetAllPoints()
                UI.Shade(r.stripe, "stripe")
                r.stripe:SetShown(i % 2 == 0)
                r.value = UI:Text(r, "GameFontNormal")
                r.value:SetPoint("RIGHT", -8, 0)
                r.undo = UI:Button(r, "Undo", 50, function(b) if b.run then b.run() end end)
                r.undo:SetHeight(ROW_HEIGHT - 2)
                UI.FitButton(r.undo)
                r.undo:SetPoint("RIGHT", r.value, "LEFT", -8, 0)
                r.text = UI:Text(r, "GameFontHighlightSmall")
                r.text:SetPoint("LEFT", 6, 0)
                r.text:SetJustifyH("LEFT")
                r.text:SetWordWrap(false)
                self.rows[i] = r
            end
            r.text:SetText(line.text)
            r.value:SetText(line.value or "")
            r.undo.run = line.undo
            r.undo:SetShown(line.undo ~= nil)
            r.text:SetPoint("RIGHT", line.undo and r.undo or r.value, "LEFT", -12, 0)
            nameRow(r, line)
            UI.LineTip(r, line.tip)
            r:Show()
        end
        for i = #lines + 1, #self.rows do self.rows[i]:Hide() end
        self:Fit(#lines * ROW_HEIGHT)
        if not self.empty then
            self.empty = UI:Text(self.content, "GameFontDisable")
            self.empty:SetPoint("TOPLEFT", 6, -4)
        end
        self.empty:SetText(empty or "")
        self.empty:SetShown(#lines == 0)
    end
    return scroll
end

local TABLE_ROW = 24
local function columnTable(parent, cols, values, settle, buttonRoom)
    local t = CreateFrame("Frame", nil, parent)
    buttonRoom = buttonRoom or 0
    t.head = CreateFrame("Frame", nil, t)
    t.head:SetPoint("TOPLEFT")
    t.head:SetPoint("TOPRIGHT")
    t.head:SetHeight(22)
    local band = t.head:CreateTexture(nil, "BACKGROUND")
    band:SetAllPoints()
    UI.Paint(band, "th")
    local rule = t.head:CreateTexture(nil, "BORDER")
    rule:SetPoint("BOTTOMLEFT")
    rule:SetPoint("BOTTOMRIGHT")
    rule:SetHeight(1)
    rule:SetColorTexture(0, 0, 0, 1)
    t.sort = UI.NewSort(values, settle)
    local x = 6
    for i, col in ipairs(cols) do
        col.x = x
        local last = i == #cols
        if values[col.key] then
            t.sort:Header(t.head, { key = col.key, label = col.label, left = x, width = col.width,
                right = last and buttonRoom or nil }, function() t:Refill() end)
        else
            local fs = UI:Text(t.head, "GameFontHighlight", col.label)
            fs:SetPoint("LEFT", x, 0)
        end
        if not last then
            local seam = t.head:CreateTexture(nil, "BORDER")
            seam:SetWidth(1)
            seam:SetPoint("TOPLEFT", x + col.width - 4, 0)
            seam:SetPoint("BOTTOMLEFT", x + col.width - 4, 0)
            seam:SetColorTexture(0, 0, 0, 1)
            x = x + col.width
        end
    end
    t.list = UI:Scroll(t, 400)
    t.list:SetPoint("TOPLEFT", t.head, "BOTTOMLEFT", 0, -2)
    t.list:EdgeToEdge(24, 0)
    t.rows = {}
    t.empty = UI:Text(t.list.content, "GameFontDisable")
    t.empty:SetPoint("TOPLEFT", 6, -4)

    local function row(i)
        local r = t.rows[i]
        if r then return r end
        r = CreateFrame("Button", nil, t.list.content)
        r:SetHeight(TABLE_ROW)
        r:SetPoint("TOPLEFT", 0, -(i - 1) * TABLE_ROW)
        r:SetPoint("RIGHT")
        r.stripe = r:CreateTexture(nil, "BACKGROUND")
        r.stripe:SetAllPoints()
        UI.Shade(r.stripe, "stripe")
        r.stripe:SetShown(i % 2 == 0)
        local hl = r:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        UI.Shade(hl, "hover")
        r.buttons = {}
        for b = 1, 3 do
            local btn = UI:Button(r, "", 70)
            btn:SetHeight(20)
            if b == 1 then btn:SetPoint("RIGHT", -6, 0) else btn:SetPoint("RIGHT", r.buttons[b - 1], "LEFT", -4, 0) end
            btn:Hide()
            r.buttons[b] = btn
        end
        r.cells = {}
        for n, col in ipairs(cols) do
            local fs = UI:Text(r, "GameFontHighlight")
            fs:SetJustifyH("LEFT")
            fs:SetWordWrap(false)
            fs:SetPoint("LEFT", col.x, 0)
            if n == #cols then fs:SetPoint("RIGHT", -(buttonRoom + 4), 0) else fs:SetWidth(col.width - 10) end
            r.cells[n] = fs
            if col.click then
                local hit = CreateFrame("Button", nil, r)
                hit:SetPoint("TOPLEFT", col.x - 4, 0)
                hit:SetPoint("BOTTOMLEFT", col.x - 4, 0)
                if n == #cols then hit:SetPoint("RIGHT", -buttonRoom, 0) else hit:SetWidth(col.width) end
                local lit = hit:CreateTexture(nil, "HIGHLIGHT")
                lit:SetAllPoints()
                UI.Shade(lit, "hover")
                hit:RegisterForClicks("LeftButtonUp")
                hit:SetScript("OnClick", function(self) if self.item then col.click(self.item) end end)
                hit:SetScript("OnEnter", function(self)
                    local tip = self.item and col.tip and col.tip(self.item)
                    if self.item and col.hover and (fs:GetText() or "") == "" then
                        fs:SetText(col.hover(self.item) or "")
                        self.hovered = true
                    end
                    if not tip then return end
                    ns.TipOwner(self)
                    GameTooltip:SetText(tip, 1, 1, 1, 1, true)
                    GameTooltip:Show()
                end)
                hit:SetScript("OnLeave", function(self)
                    if self.hovered then fs:SetText("") end
                    self.hovered = nil
                    GameTooltip_Hide()
                end)
                r.hits = r.hits or {}
                r.hits[n] = hit
            end
            if col.key == "name" then
                UI.NameHover(r, function(self)
                    if not self.nameTip then return end
                    ns.TipOwner(self)
                    GameTooltip:SetText(self.nameTip, 1, 1, 1, 1, true)
                    GameTooltip:Show()
                end, fs)
            end
        end
        t.rows[i] = r
        return r
    end

    function t:Fill(items, rowFn, empty)
        self.items, self.rowFn, self.emptyText = items, rowFn, empty
        self.sort:Apply(items)
        self.sort:Update()
        for i, item in ipairs(items) do
            local r = row(i)
            local line = rowFn(item)
            for n, col in ipairs(cols) do
                r.cells[n]:SetText(line.cells[col.key] or "")
                local hit = r.hits and r.hits[n]
                if hit then
                    hit.item, hit.hovered = item, nil
                    hit:SetShown(not col.can or col.can(item))
                end
            end
            for b, btn in ipairs(r.buttons) do
                local spec = line.buttons and line.buttons[b]
                btn:SetShown(spec ~= nil)
                if spec then
                    btn:SetText(spec[1])
                    UI.FitButton(btn)
                    btn:SetScript("OnClick", spec[2])
                    if spec.macro then UI.MacroButton(btn, spec.macro) else UI.ClearMacroButton(btn) end
                elseif btn.ghostMacro then
                    UI.ClearMacroButton(btn)
                end
            end
            r.nameTip = line.nameTip
            UI.NameRow(r, line.click, line.name, (line.tip or line.nameTip) ~= nil)
            UI.LineTip(r, line.tip)
            r:Show()
        end
        for i = #items + 1, #self.rows do self.rows[i]:Hide() end
        self.list:Fit(#items * TABLE_ROW)
        self.empty:SetText(empty or "")
        self.empty:SetShown(#items == 0)
    end
    function t:Refill()
        if self.items then self:Fill(self.items, self.rowFn, self.emptyText) end
    end
    return t
end
UI.OfficerTable = columnTable

local function waiting()
    local L = Ledger()
    local st = L:State()
    local now = L:Now()
    local excuses, fills = 0, 0
    local soonest = {}
    local function note(which, evId)
        local at = L:EventAt(evId)
        local held = soonest[which]
        if at and (not held or at < held.at) then soonest[which] = { id = evId, at = at } end
    end
    for evId, answers in pairs(st.answers) do
        local at = L:EventAt(evId)
        if not at or at >= now - L.DAY then
            for key, a in pairs(answers) do
                if (a.ans == "absent" or a.ans == "late") and not (st.reviews[evId] and st.reviews[evId][key]) then
                    excuses = excuses + 1
                    note("excuse", evId)
                end
            end
        end
    end
    for evId, asks in pairs(st.fills or {}) do
        for _, f in pairs(asks) do
            if f.st == "asked" then
                fills = fills + 1
                note("fill", evId)
            end
        end
    end
    local bankWaiting, bankApproved = 0, 0
    for _, r in pairs(st.bankReqs) do
        if r.status == "waiting" then bankWaiting = bankWaiting + 1 end
        if r.status == "approved" then bankApproved = bankApproved + 1 end
    end
    local crafts = 0
    for _, c in pairs(st.crafts) do
        if c.status == "open" then crafts = crafts + 1 end
    end
    local go = function(key) return function() UI:ShowPage(key) end end
    local otab = function(key) return function() UI:ShowOfficersTab(key) end end
    local event = function(which)
        return function()
            local ev = soonest[which]
            if ev then UI:OpenEvent(ev) else UI:ShowPage("calendar") end
        end
    end
    local requests = function() UI:ShowBankRequests() end
    return {
        { text = "Trials to review", n = ns.Trials:Due(), click = otab("trials") },
        { text = "Recommended recruits", n = UI.WaitingRecommendations(), click = otab("recommended") },
        { text = "Absences", n = excuses, click = event("excuse") },
        { text = "Fill-in requests", n = fills, click = event("fill") },
        { text = "Bank requests", n = bankWaiting, click = requests },
        { text = "Bank withdrawals", n = bankApproved, click = requests },
        { text = "Craft requests", n = crafts, click = go("crafting") },
        ns.Bridge and ns.Bridge:LastSeen() and { text = "Changes for Discord", n = ns.Bridge:PendingCount() } or nil,
    }
end

local function noteOf(key)
    local n = ns.Ledger and ns.Ledger:OfficerNote(key)
    return n and n.text and n or nil
end

local function noteText(key)
    local n = noteOf(key)
    return n and n.text
end

local function noteCan()
    return ns.Ledger:IsOfficerKey(ns:PlayerKey()) and ns.Ledger:Allowed("readnotes") and true or false
end

local function noteEdit(m)
    if noteCan() and UI._noteDialog then UI._noteDialog({ key = m.key }, true, true) end
end

local function noteHover()
    return UI.Hex("muted") .. "Add note|r"
end

local function noteTip(m)
    local n = noteOf(m.key)
    if not n then return "Add an officer note|nShared through GHOST with officers" end
    return n.text .. "|n|n" .. UI.Hex("dim") .. "Written by " .. UI.MemberName(n.by) .. "|n" .. dateText(n.at) ..
        "|n|nClick to edit|r"
end

local function membership()
    local out = {}
    for _, m in ipairs(ns.Roster and ns.Roster:GetMembers(true) or {}) do
        local cls = UI.ClassName(m.class)
        local name = m.name or m.key
        local moves = ns.Roster.Moves and ns.Roster:Moves(m.key) or {}
        if #moves == 0 then
            local shift = ns.Roster._shift and ns.Roster._shift() or 0
            if m.joinedAt then moves[#moves + 1] = { k = "join", at = m.joinedAt + shift } end
            if m.left and m.leftAt then moves[#moves + 1] = { k = "left", at = m.leftAt + shift } end
        end
        local inviter = ns.Roster:InviterOf(m.key)
        for _, mv in ipairs(moves) do
            local joined = mv.k == "join"
            out[#out + 1] = { at = mv.at, kind = joined and "joined" or "left", key = m.key, name = name, cls = cls,
                gone = m.left, by = joined and inviter or mv.by, rank = not joined and mv.rank or nil }
        end
    end
    table.sort(out, function(a, b) return a.at > b.at end)
    return out
end

local LOG_KINDS = {
    { "teams", "Teams", { "^team%." } },
    { "raids", "Raids and events", { "^night", "^event%.", "^answer$", "^review$", "^run%.", "^fill$", "^pug$" } },
    { "loot", "Loot", { "^loot%.", "^reserve$" } },
    { "members", "Members", { "^alt%.", "^role", "^away%.", "^rank$" } },
    { "recruiting", "Recruiting", { "^trial", "^rec", "^recruit" } },
    { "guild", "Guild settings", { "^orole$", "^page%.", "^perm%.", "^guild", "^invite", "^pub%." } },
    { "bank", "Bank", { "^bank" } },
    { "crafting", "Crafting", { "^craft" } },
    { "notes", "Notes", { "^note", "^[mo]note$" } },
}
local function logKindOf(k)
    for _, kind in ipairs(LOG_KINDS) do
        for _, pattern in ipairs(kind[3]) do
            if tostring(k or ""):find(pattern) then return kind[1] end
        end
    end
    return "other"
end
UI.LogKindOf = logKindOf

local LOG_SINCE = { { "all", "Any time" }, { "1", "Today" }, { "7", "Last 7 days" }, { "30", "Last 30 days" },
    { "90", "Last 90 days" } }

local LOG_SHOWN = 400
local function logLines(limit)
    local st = Ledger():State()
    local out, more = {}, 0
    local since = logSince ~= "all" and (Ledger():Now() - tonumber(logSince) * Ledger().DAY) or nil
    for i = #st.log, 1, -1 do
        local line = st.log[i]
        if line.text and (logTeam == "all" or (logTeam == "guild" and not line.team) or line.team == logTeam)
            and (logWho == "all" or line.a == logWho) and (logKind == "all" or logKindOf(line.k) == logKind)
            and (not since or line.t >= since) then
            local plain = UI.LogSentence(line, true)
            if query == "" or plain:lower():find(query, 1, true) then
                if limit and #out >= limit then
                    more = more + 1
                else
                    out[#out + 1] = UI.LogRow(line, plain)
                end
            end
        end
    end
    if more > 0 then
        out[#out + 1] = { text = UI.Hex("dim") .. more .. " older lines hidden: narrow the filters or copy as text|r",
            value = "" }
    end
    return out
end

function UI.LogRow(line, plain)
    plain = plain or UI.LogSentence(line, true)
    local when = UI.LogTime(line.t)
    local row = { text = UI.LogSentence(line), value = UI.Hex("dim") .. when .. "|r", plain = when .. "  " .. plain,
        tip = plain, name = line.a }
    if line.voided then
        local by = "Voided by " .. UI.MemberName(line.voided)
        row.text = UI.Hex("muted") .. plain .. "|r"
        row.plain = row.plain .. " (" .. by .. ")"
        row.tip = plain .. "|n" .. by .. (line.why and ("|nReason: " .. line.why) or "")
        return row
    end
    local id = line.src and line.k ~= "void" and Ledger()._id(line.src)
    if id and Ledger():MayVoid(id) then
        row.undo = function() UI:ConfirmVoid(id, plain) end
    end
    return row
end

function UI:ConfirmVoid(id, sentence)
    local dlg = self:Dialog("Undo entry", 420, 200)
    local form = UI:Panel(dlg.body, "Undo this for the whole guild?", 392)
    form:SetPoint("TOPLEFT")
    form:SetFieldWidth(240)
    local what = UI:Text(form, "GameFontHighlight", sentence)
    what:SetWordWrap(false)
    form:AddRow("Line", what)
    local why = UI:EditBox(nil, nil, 240)
    why:SetMaxLetters(120)
    UI.Hint(why, "Optional")
    form:AddRow("Reason", why, "Shown beside the line in the guild log")
    UI:DialogError(dlg, "")
    UI:DialogButton(dlg, "Keep", function() UI:CloseDialog() end, true)
    UI:DialogButton(dlg, "Undo", function()
        if Ledger():Void(id, why:GetText()) then
            UI:CloseDialog()
        else
            UI:DialogError(dlg, "Not allowed")
        end
    end)
    UI:FitDialog(dlg, form)
    return dlg
end

local function copyDialog(lines)
    local plain = {}
    for i, l in ipairs(lines) do plain[i] = l.plain end
    UI:CopyText("Copy guild log", table.concat(plain, "\n"))
end

function UI:CopyText(title, text)
    local dlg = UI:Dialog(title, 560, 380)
    local panel = UI:Panel(dlg.body, "Text", 560 - 2 * (UI.DIALOG_PAD + 2))
    panel:SetPoint("TOPLEFT")
    local _, breaks = (text or ""):gsub("\n", "")
    local count = UI:Text(panel, "GameFontHighlightSmall", "Ctrl+C copies all " .. (breaks + 1) .. " lines")
    count:SetPoint("RIGHT", panel.head, "RIGHT", -8, 0)
    local well = UI.Field(CreateFrame("Frame"))
    panel:AddFrame(well, math.max(60, math.min(290, (breaks + 1) * 16 + 16)))
    local scroll = CreateFrame("ScrollFrame", nil, well, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 9, -6)
    scroll:SetPoint("BOTTOMRIGHT", 0, 6)
    local box = CreateFrame("EditBox", nil, scroll)
    box:SetMultiLine(true)
    box:SetFontObject(UI.Font("GameFontHighlightSmall"))
    box:SetWidth(panel:GetWidth() - 44)
    box:SetAutoFocus(false)
    box:SetText(text)
    box:SetScript("OnEscapePressed", function() UI:CloseDialog() end)
    scroll:SetScrollChild(box)
    UI.AutoBar(scroll)
    UI.UnderBar(scroll, 24)
    box:HighlightText()
    box:SetFocus()
    UI:DialogButton(dlg, "Close", function() UI:CloseDialog() end)
    UI:FitDialog(dlg, panel)
end

local PANEL_ROW = 24
local function panel(parent, title, buttonText, onButton)
    local p = CreateFrame("Frame", nil, parent)
    UI.Card(p)
    p.bar = UI:SectionBar(p, title)
    p.bar:SetPoint("TOPLEFT")
    p.bar:SetPoint("TOPRIGHT")
    p.rows = {}
    if buttonText then
        p.button = UI:Button(p, buttonText, 90, onButton)
        p.button:SetHeight(20)
    end
    function p:Fill(lines, status, empty)
        self.bar.right:SetText(status or "")
        if #lines == 0 and empty then lines = { { text = "|cff808080" .. empty .. "|r" } } end
        for i, line in ipairs(lines) do
            local r = self.rows[i]
            if not r then
                r = CreateFrame("Button", nil, self)
                r:SetHeight(PANEL_ROW)
                r:SetPoint("TOPLEFT", self.bar, "BOTTOMLEFT", 0, -(i - 1) * PANEL_ROW)
                r:SetPoint("RIGHT")
                r.stripe = r:CreateTexture(nil, "BACKGROUND", nil, 1)
                r.stripe:SetAllPoints()
                r.stripe:SetColorTexture(1, 1, 1, 0.03)
                r.stripe:SetShown(i % 2 == 0)
                local hl = r:CreateTexture(nil, "HIGHLIGHT")
                hl:SetAllPoints()
                hl:SetColorTexture(1, 1, 1, 0.05)
                r.value = UI:Text(r, "GameFontHighlight")
                r.value:SetPoint("RIGHT", -10, 0)
                r.value:SetJustifyH("RIGHT")
                r.text = UI:Text(r, "GameFontHighlight")
                r.text:SetPoint("LEFT", 10, 0)
                r.text:SetPoint("RIGHT", r.value, "LEFT", -12, 0)
                r.text:SetJustifyH("LEFT")
                r.text:SetWordWrap(false)
                self.rows[i] = r
            end
            r.text:SetText(line.text)
            r.value:SetText(line.value or "")
            nameRow(r, line)
            UI.LineTip(r, line.tip)
            r:Show()
        end
        for i = #lines + 1, #self.rows do self.rows[i]:Hide() end
        local h = 22 + #lines * PANEL_ROW + 4
        if self.button and self.button:IsShown() then
            self.button:ClearAllPoints()
            self.button:SetPoint("TOPLEFT", self.bar, "BOTTOMLEFT", 8, -(#lines * PANEL_ROW) - 4)
            h = h + 26
        end
        self:SetHeight(h)
    end
    return p
end

local function build(container)
    page = container
    search = UI:CreateSearchBox(page, "Search", function(text)
        query = text
        refresh()
    end)
    search:SetWidth(160)
    tabSeg = UI:Segment(page.toolbar, 640, TABS, function(v)
        tab = v
        refresh()
    end)

    local body = CreateFrame("Frame", nil, page)
    body:SetPoint("TOPLEFT", 4, -4)
    body:SetPoint("BOTTOMRIGHT", -4, 4)

    local dash = CreateFrame("Frame", nil, body)
    dash:SetAllPoints()
    views.dash = dash
    local left = CreateFrame("Frame", nil, dash)
    left:SetPoint("TOPLEFT")
    left:SetPoint("BOTTOMRIGHT", dash, "BOTTOM", -5, 0)
    local right = CreateFrame("Frame", nil, dash)
    right:SetPoint("TOPLEFT", dash, "TOP", 5, 0)
    right:SetPoint("BOTTOMRIGHT")
    dash.waiting = panel(left, "Waiting")
    dash.waiting:SetPoint("TOPLEFT")
    dash.waiting:SetPoint("RIGHT")
    dash.members = panel(left, "Membership", "Full record", function() UI:ShowOfficersTab("members") end)
    dash.members:SetPoint("TOPLEFT", dash.waiting, "BOTTOMLEFT", 0, -10)
    dash.members:SetPoint("RIGHT")
    dash.left, dash.right = left, right
    dash.log = panel(right, "Guild log")
    dash.log.expand = UI:IconButton(dash.log.bar, "Interface\\ChatFrame\\UI-ChatIcon-Maximize-Up", 16,
        "Open the whole log", function() UI:ShowOfficersTab("log") end)
    dash.log.expand:SetPoint("RIGHT", -6, 0)
    dash.log.bar.right:ClearAllPoints()
    dash.log.bar.right:SetPoint("RIGHT", dash.log.expand, "LEFT", -6, 0)
    dash.recruit = panel(right, "Recruiting", "Edit", function() UI:ShowOfficersTab("recruit") end)
    dash.recruit:SetPoint("TOPLEFT")
    dash.recruit:SetPoint("RIGHT")
    dash.sync = panel(right, "Discord sync")
    dash.sync:SetPoint("TOPLEFT", dash.recruit, "BOTTOMLEFT", 0, -10)
    dash.sync:SetPoint("RIGHT")
    dash.companion = panel(right, "Companion setup")
    dash.companion.button = UI:Button(dash.companion, "Publish from this PC", 150, function()
        if ns.Bridge and ns.Bridge:Publish() then refresh() end
    end)
    UI.FitButton(dash.companion.button)
    dash.companion.button:Hide()
    dash.companion:SetPoint("TOPLEFT", dash.sync, "BOTTOMLEFT", 0, -10)
    dash.companion:SetPoint("RIGHT")
    dash.sync:Hide()
    dash.companion:Hide()

    local log = CreateFrame("Frame", nil, body)
    log:SetAllPoints()
    views.log = log
    log.team = UI:Dropdown(log, 160, function()
        local out = { { "all", "Every line" }, { "guild", "Guild only" } }
        for id, team in pairs(Ledger():State().teams) do out[#out + 1] = { id, team.name } end
        return out
    end, function(v)
        logTeam = v
        refresh()
    end)
    log.team:SetPoint("TOPLEFT", 6, -2)
    log.team:SetValue("all")
    log.who = UI:Dropdown(log, 160, function()
        local out, seen = { { "all", "Anyone" } }, {}
        for _, line in ipairs(Ledger():State().log) do
            if line.a and not seen[line.a] then
                seen[line.a] = true
                out[#out + 1] = { line.a, UI.MemberName(line.a) }
            end
        end
        table.sort(out, function(a, b) return a[1] == "all" or (b[1] ~= "all" and a[2] < b[2]) end)
        return out
    end, function(v)
        logWho = v
        refresh()
    end)
    log.who:SetPoint("LEFT", log.team, "RIGHT", 8, 0)
    log.who:SetValue("all")
    log.kind = UI:Dropdown(log, 150, function()
        local out = { { "all", "Every action" } }
        for _, kind in ipairs(LOG_KINDS) do out[#out + 1] = { kind[1], kind[2] } end
        return out
    end, function(v)
        logKind = v
        refresh()
    end)
    log.kind:SetPoint("LEFT", log.who, "RIGHT", 8, 0)
    log.kind:SetValue("all")
    log.since = UI:Dropdown(log, 120, function() return LOG_SINCE end, function(v)
        logSince = v
        refresh()
    end)
    log.since:SetPoint("LEFT", log.kind, "RIGHT", 8, 0)
    log.since:SetValue("all")
    log.copy = UI:FlatButton(log, "Copy as text", 110, function() copyDialog(logLines()) end)
    UI.FitButton(log.copy)
    log.copy:SetHeight(22)
    log.copy:SetPoint("TOPRIGHT", -6, -1)
    log.list = lineList(log)
    log.list:SetPoint("TOPLEFT", 0, -28)
    log.list:SetPoint("BOTTOMRIGHT", -24, 0)

    local members = CreateFrame("Frame", nil, body)
    members:SetAllPoints()
    views.members = members
    members.kind = UI:Dropdown(members, 140, function()
        return { { "all", "All changes" }, { "joined", "Joined" }, { "left", "Left" } }
    end, function(v)
        memberKind = v
        refresh()
    end)
    members.kind:SetPoint("TOPLEFT", 6, -2)
    members.kind:SetValue("all")
    members.table = columnTable(members, {
        { key = "at", label = "Date", width = 110 }, { key = "name", label = "Name", width = 150 },
        { key = "cls", label = "Class", width = 60 }, { key = "kind", label = "Change", width = 80 },
        { key = "by", label = "By", width = 140 }, { key = "rank", label = "Previous rank", width = 110 },
        { key = "now", label = "Status", width = 100 },
        { key = "note", label = "Officer note", click = noteEdit, tip = noteTip, hover = noteHover,
            can = noteCan },
    }, {
        at = function(m) return -m.at end,
        name = function(m) return m.name:lower() end,
        cls = function(m) return m.cls ~= "" and m.cls:lower() or nil end,
        kind = function(m) return m.kind end,
        by = function(m) return m.by and m.by:lower() or nil end,
        rank = function(m) return m.rank and m.rank:lower() or nil end,
        now = function(m) return m.gone and 1 or 0 end,
        note = function(m)
            local text = noteText(m.key)
            return text and text:lower() or nil
        end,
    }, function(a, b)
        if a.at ~= b.at then return a.at > b.at end
        return a.name < b.name
    end)
    members.table:SetPoint("TOPLEFT", 0, -28)
    members.table:SetPoint("BOTTOMRIGHT")

    views.trials = UI.BuildTrials(body, columnTable)
    views.recruit = UI.BuildRecruitEditor(body)
    views.recommended = UI.BuildRecommended(body, columnTable)
    views.pugs = UI.BuildPugs(body, columnTable)
    local lfg = CreateFrame("Frame", nil, body)
    lfg:SetAllPoints()
    local lfgBar = UI:SectionBar(lfg, "Looking for guild")
    lfgBar:SetPoint("TOPLEFT")
    lfgBar:SetPoint("TOPRIGHT")
    lfgBar.right:SetText("Players on this realm last week")
    lfg.list = lineList(lfg)
    lfg.list:SetPoint("TOPLEFT", lfgBar, "BOTTOMLEFT", 0, -2)
    lfg.list:SetPoint("BOTTOMRIGHT", -24, 0)
    views.lfg = lfg
    ns.RegisterCallback(lfg, "LFG_UPDATED", function() refresh() end)

    page:HookScript("OnShow", refresh)
    ns.RegisterCallback(page, "LEDGER_UPDATED", refresh)
    ns.RegisterCallback(page, "ROSTER_UPDATED", refresh)
    refresh()
end

local function memberRows(kind)
    local out = {}
    for _, m in ipairs(membership()) do
        local note = noteText(m.key)
        if (kind == "all" or kind == m.kind) and (query == "" or m.name:lower():find(query, 1, true)
            or (note and note:lower():find(query, 1, true))) then
            out[#out + 1] = m
        end
    end
    return out
end

local function memberLine(m)
    local cr, cg, cb = UI.ClassColor(m.key)
    return { name = m.key, cells = {
        at = UI.Hex("dim") .. UI.LogTime(m.at) .. "|r",
        name = string.format("|cff%02x%02x%02x%s|r", cr * 255, cg * 255, cb * 255, m.name),
        cls = UI.ClassIcon((ns.Roster:Get(m.key) or {}).class, 16),
        kind = m.kind == "joined" and UI.Good() .. "Joined|r" or UI.Bad() .. (m.by and "Removed|r" or "Left|r"),
        by = m.by and UI.ColoredName(m.by) or "",
        rank = m.rank and UI.Hex("dim") .. m.rank .. "|r" or "",
        now = m.gone and UI.Hex("muted") .. "Gone|r" or "In the guild",
        note = noteCan() and noteText(m.key) or "",
    } }
end

local function placeToolbar()
    local on = SEARCHED[tab] == true
    search:Show()
    search:SetAlpha(on and 1 or 0.4)
    search:EnableMouse(on)
    if not on then search:ClearFocus() end
    tabSeg:ClearAllPoints()
    tabSeg:SetPoint("LEFT", search, "RIGHT", 10, 0)
end

local function fits(room)
    return math.max(3, math.floor(((room or 0) - 22 - 4) / PANEL_ROW))
end

refresh = function()
    if not page or not page:IsVisible() then return end
    tabSeg:SetSelected(tab)
    placeToolbar()
    for key, v in pairs(views) do v:SetShown(key == tab) end
    local waitLines, waitTotal = {}, 0
    for i, w in ipairs(waiting()) do
        waitTotal = waitTotal + w.n
        waitLines[i] = { text = w.text, click = w.click,
            value = w.n > 0 and (UI.Hex("gold") .. w.n .. "|r") or UI.Hex("muted") .. "None|r" }
    end
    local counts = { dash = waitTotal, trials = ns.Trials:Due(), recommended = UI.WaitingRecommendations() }
    for i, b in ipairs(tabSeg.buttons) do
        local n = counts[b.value]
        b:SetText(TABS[i][2] .. ((n and n > 0) and (" " .. UI.Hex("gold") .. n .. "|r") or ""))
        UI.FitButton(b)
    end
    tabSeg:Place()
    if tab == "dash" then
        local d = views.dash
        d.waiting:Fill(waitLines, waitTotal > 0 and (UI.Hex("gold") .. waitTotal .. "|r") or
            UI.Hex("muted") .. "Nothing|r")
        local memRoom = (d.left:GetHeight() or 0) - d.waiting:GetHeight() - 10 - 26
        local mem = {}
        for _, m in ipairs(membership()) do
            if #mem >= fits(memRoom) then break end
            local cr, cg, cb = UI.ClassColor(m.key)
            mem[#mem + 1] = { text = string.format("|cff%02x%02x%02x%s|r %s%s|r", cr * 255, cg * 255,
                cb * 255, m.name, UI.Hex("dim"), m.kind), value = UI.Hex("dim") .. dateText(m.at) .. "|r",
                name = m.key }
        end
        d.members:Fill(mem, tostring(#membership()), "Nothing yet")
        local rec = {}
        for i, l in ipairs(UI.RecruitingLines()) do rec[i] = { text = l[1], value = l[2] } end
        rec[#rec + 1] = { text = UI.Hex("muted") .. "Shown to all members on Overview|r" }
        d.recruit:Fill(rec, UI.RecruitingStatus())

        local Bridge = ns.Bridge
        local seen = Bridge and Bridge:LastSeen()
        d.sync:SetShown(seen ~= nil)
        d.companion:SetShown(seen ~= nil)
        local above = d.recruit
        if seen then
            local sync = {}
            for _, m in ipairs(ns.Roster and ns.Roster:GetMembers() or {}) do
                if Ledger():IsOfficerKey(m.key) then
                    local cr, cg, cb = UI.ClassColor(m.key)
                    sync[#sync + 1] = { text = string.format("|cff%02x%02x%02x%s|r", cr * 255, cg * 255, cb * 255,
                        UI.MemberName(m.key)), value = UI.Hex("muted") .. "Not set up|r", name = m.key }
                end
            end
            local stale = (GetServerTime() - seen) > 86400
            sync[#sync + 1] = { text = UI.Hex("dim") .. "Companion|r",
                value = (stale and UI.Bad() or UI.Good()) .. "Last inbox " .. dateText(seen) .. "|r" }
            d.sync:Fill(sync, stale and UI.Bad() .. "Silent a day|r" or UI.Good() .. "Running|r")
            local steps = {}
            if Bridge:Problem() == "version" then
                steps[#steps + 1] = { text = UI.Bad() .. "Update GHOST: the companion inbox is newer|r" }
            end
            local mine = Bridge:Companion()
            local pub = Ledger():Publisher()
            steps[#steps + 1] = { text = "This PC's companion",
                value = mine and mine.cid or UI.Hex("muted") .. "Unnamed|r" }
            if pub then
                local here = (mine and mine.cid == pub.cid) and " (this PC)" or ""
                steps[#steps + 1] = { text = "Posting from " .. pub.cid .. here,
                    value = UI.Hex("muted") .. UI.MemberName(pub.by) .. "|r" }
                steps[#steps + 1] = { text = "Chosen", value = UI.Hex("muted") .. dateText(pub.at) .. "|r" }
            else
                steps[#steps + 1] = { text = "Posting", value = UI.Bad() .. "No companion chosen|r" }
            end
            steps[#steps + 1] = { text = "Changes for Discord", value = tostring(Bridge:PendingCount()) }
            steps[#steps + 1] = { text = UI.Hex("muted") .. "Sent at this officer's next reload or logout|r" }
            local me = ns:PlayerKey()
            d.companion.button:SetShown(mine ~= nil and mine.hook ~= nil and Ledger():IsOfficerKey(me)
                and not (pub and pub.cid == mine.cid and pub.hook == mine.hook))
            d.companion:Fill(steps, UI.Good() .. "Paired|r")
            above = d.companion
        end
        d.log:ClearAllPoints()
        d.log:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -10)
        d.log:SetPoint("RIGHT")
        local used = d.recruit:GetHeight() + 10
        if seen then used = used + d.sync:GetHeight() + d.companion:GetHeight() + 20 end
        local limit = fits((d.right:GetHeight() or 0) - used)
        local logs = {}
        local st = Ledger():State()
        for i = #st.log, 1, -1 do
            local line = st.log[i]
            if line.text then
                local row = UI.LogRow(line)
                logs[#logs + 1] = { text = row.text, tip = row.tip, value = row.value }
                if #logs >= limit then break end
            end
        end
        d.log:Fill(logs, nil, "Nothing yet")
    elseif tab == "log" then
        views.log.list:Fill(logLines(LOG_SHOWN), "Nothing yet")
    elseif tab == "members" then
        views.members.table:Fill(memberRows(memberKind), memberLine, "Nothing yet")
    elseif tab == "lfg" then
        views.lfg.list:Fill(UI.PlayerListingLines(query), "Nobody listed yet")
    elseif tab == "trials" then
        views.trials:Refresh(query)
    elseif tab == "recommended" then
        views.recommended:Refresh(query)
    elseif tab == "pugs" then
        views.pugs:Refresh(query)
    elseif tab == "recruit" then
        if views.recruit.dirty then views.recruit:Fill() else views.recruit:Load() end
    end
end

function UI:ShowOfficersTab(key)
    if key == "copy" then return copyDialog(logLines()) end
    tab = key
    UI:ShowPage("officers")
    refresh()
end

UI:RegisterPage({ key = "officers", label = "Officers", order = 110, officer = true, build = build })
