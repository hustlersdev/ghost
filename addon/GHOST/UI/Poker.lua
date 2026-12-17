local ADDON, ns = ...
local UI = ns.UI

local LIST_WIDTH = 230
local STRIP = 15
local COL_GAP = 10
local CARD_ROW = 46
local BANNER = 58
local ACTION_BAR = 118
local SEAT_W, SEAT_H = 116, 84
local DISC = 44
local ART = "Interface\\AddOns\\GHOST\\Media\\Cards\\"
local BIG_W, BIG_H = 50, 70
local MID_W, MID_H = 42, 58
local MINI_W, MINI_H = 22, 30
local RANK_TEXT = { T = "10" }
local STREET_NAMES = { preflop = "Pre-flop", flop = "Flop", turn = "Turn", river = "River", before = "Before the draw",
    draw = "Draw", after = "After the draw" }
local ACTION_NAMES = { fold = "Fold", check = "Check", call = "Call", raise = "Raise", bet = "Bet", draw = "Draw" }

local function PK() return ns.Poker end
local function me() return ns:PlayerKey() end

local function number(n)
    local text = tostring(math.floor(n or 0))
    while true do
        local k
        text, k = text:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
        if k == 0 then break end
    end
    return text
end

local function dim(text) return UI.Hex("dim") .. text .. "|r" end

local function well(frame)
    local tex = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    tex:SetAllPoints()
    UI.Shade(tex, "well")
    return tex
end

local function tip(frame, title, line)
    frame:HookScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:SetText(title, 1, 1, 1)
        if line then GameTooltip:AddLine(line, nil, nil, nil, true) end
        GameTooltip:Show()
    end)
    frame:HookScript("OnLeave", GameTooltip_Hide)
end

local function variantLabel(view)
    local v = PK().VARIANTS[view.variant]
    return v and v.label or "Poker"
end

local function blindsText(view)
    return "Blinds " .. number(view.sb) .. " and " .. number(view.bb)
end

local function newCard(parent, w, h)
    local c = CreateFrame("Frame", nil, parent)
    c:SetSize(w, h)
    c.edge = c:CreateTexture(nil, "BACKGROUND", nil, 1)
    c.edge:SetAllPoints()
    c.face = c:CreateTexture(nil, "BACKGROUND", nil, 2)
    c.face:SetPoint("TOPLEFT", 1, -1)
    c.face:SetPoint("BOTTOMRIGHT", -1, 1)
    c.inner = c:CreateTexture(nil, "BORDER")
    c.inner:SetPoint("TOPLEFT", 4, -4)
    c.inner:SetPoint("BOTTOMRIGHT", -4, 4)
    c.rank = UI:Text(c, w >= 40 and "GameFontNormalLarge" or "GameFontNormalSmall")
    c.rank:SetPoint("TOPLEFT", w >= 40 and 5 or 3, w >= 40 and -4 or -2)
    c.suit = c:CreateTexture(nil, "ARTWORK")
    local s = math.floor(w * 0.62)
    c.suit:SetSize(s, s)
    c.suit:SetPoint("BOTTOMRIGHT", -math.floor(w * 0.1), math.floor(w * 0.1))
    c.mark = c:CreateTexture(nil, "OVERLAY")
    c.mark:SetAllPoints()
    UI.Shade(c.mark, "selected")
    c.mark:Hide()
    function c:Set(code)
        self:SetShown(code ~= nil)
        if not code then return end
        if code == "back" then
            UI.CardPaint(self.edge, "backEdge")
            UI.CardPaint(self.face, "back")
            UI.CardPaint(self.inner, "feltRim")
            self.inner:Show()
            self.rank:Hide()
            self.suit:Hide()
            return
        end
        UI.CardPaint(self.edge, "edge")
        UI.CardPaint(self.face, "face")
        self.inner:Hide()
        local r, s2 = code:sub(1, 1), code:sub(2, 2)
        self.rank:SetText(RANK_TEXT[r] or r)
        UI.SuitText(self.rank, s2)
        self.rank:Show()
        UI.SuitArt(self.suit, s2)
        self.suit:Show()
    end
    function c:Slot()
        self:Show()
        UI.CardPaint(self.edge, "slot")
        UI.CardPaint(self.face, "feltRim")
        self.inner:Hide()
        self.rank:Hide()
        self.suit:Hide()
    end
    return c
end

local function newSeat(parent, P, index)
    local s = CreateFrame("Button", nil, parent)
    s:SetSize(SEAT_W, SEAT_H)
    s.disc = s:CreateTexture(nil, "ARTWORK", nil, 1)
    s.disc:SetSize(DISC, DISC)
    s.disc:SetPoint("TOP", 0, 0)
    s.disc:SetTexture(ART .. "Seat")
    s.icon = s:CreateTexture(nil, "ARTWORK", nil, 2)
    s.icon:SetSize(DISC - 18, DISC - 18)
    s.icon:SetPoint("CENTER", s.disc, "CENTER")
    s.plate = CreateFrame("Frame", nil, s)
    s.plate:SetSize(SEAT_W, 34)
    s.plate:SetPoint("TOP", s.disc, "BOTTOM", 0, 8)
    s.plate:SetFrameLevel(s:GetFrameLevel() + 2)
    local art = s.plate:CreateTexture(nil, "BACKGROUND")
    art:SetAllPoints()
    art:SetTexture(ART .. "Plate")
    s.name = UI:Text(s.plate, "GameFontHighlightSmall")
    s.name:SetPoint("TOP", 0, -5)
    s.name:SetWidth(SEAT_W - 16)
    s.name:SetJustifyH("CENTER")
    s.name:SetWordWrap(false)
    s.stack = UI:Text(s.plate, "GameFontNormalSmall")
    s.stack:SetPoint("TOP", s.name, "BOTTOM", 0, -2)
    s.stack:SetJustifyH("CENTER")
    s.stack:SetWordWrap(false)
    UI.Accent(s.stack)
    s.status = UI:Text(s, "GameFontHighlightSmall")
    s.status:SetPoint("TOP", s.plate, "BOTTOM", 0, -1)
    s.status:SetWidth(SEAT_W + 20)
    s.status:SetJustifyH("CENTER")
    s.status:SetWordWrap(false)
    s.button = s:CreateTexture(nil, "OVERLAY", nil, 1)
    s.button:SetSize(18, 18)
    s.button:SetPoint("CENTER", s.disc, "BOTTOMLEFT", 2, 6)
    s.button:SetTexture(ART .. "Seat")
    s.dealer = UI:Text(s, "GameFontNormalSmall", "D")
    s.dealer:SetDrawLayer("OVERLAY", 2)
    s.dealer:SetPoint("CENTER", s.button, "CENTER", 0, 0)
    UI.Accent(s.dealer)
    s.cards = {}
    for i = 1, 5 do
        local c = newCard(s, MINI_W, MINI_H)
        c:SetFrameLevel(s:GetFrameLevel() + 1)
        s.cards[i] = c
    end
    s.index = index
    s:SetScript("OnClick", function(self)
        if self.sitHere then PK():Sit(P.view, self.seatNo) end
    end)
    function s:Dealer(on)
        self.button:SetShown(on)
        self.dealer:SetShown(on)
    end
    function s:Class(key)
        local m = key and ns.Roster and ns.Roster.Get and ns.Roster:Get(key)
        local class = m and m.class
        if not class and key and UnitClass then
            local _, token = UnitClass((key:gsub("[%s%-].*$", "")))
            class = token
        end
        local c = UI.ClassCoords(class)
        self.icon:SetShown(c ~= nil)
        if c then
            self.icon:SetTexture(UI.CLASS_TEXTURE)
            self.icon:SetTexCoord(c[1] + 0.012, c[2] - 0.012, c[3] + 0.012, c[4] - 0.012)
        end
    end
    function s:Cards(list)
        local n = #list
        local step = n > 2 and 9 or (MINI_W - 6)
        for i, c in ipairs(self.cards) do
            c:ClearAllPoints()
            c:SetPoint("BOTTOMLEFT", self.disc, "BOTTOMRIGHT", -10 + (i - 1) * step, 6)
            c:Set(list[i])
        end
    end
    return s
end

local function hostDialog(P)
    local WIDTH = 380
    local dlg = UI:Dialog("Host a table", WIDTH, 300)
    local form = UI:Panel(dlg.body, "Table", WIDTH - 28)
    form:SetPoint("TOPLEFT")
    local inGuild = IsInGuild and IsInGuild()
    local inGroup = (IsInGroup and IsInGroup()) or (IsInRaid and IsInRaid())
    local opts = { variant = "holdem", limit = "nl", sb = 10, bb = 20, buyin = 2000, max = 9,
        where = inGroup and "group" or "guild" }
    local seats, limitPick
    local game = UI:Dropdown(nil, 170, function()
        local out = {}
        for _, k in ipairs(PK().VARIANT_ORDER) do out[#out + 1] = { k, PK().VARIANTS[k].label } end
        return out
    end, function(v)
        opts.variant = v
        local def = PK().VARIANTS[v]
        opts.limit = def.limit
        limitPick:SetValue(opts.limit)
        opts.max = math.min(opts.max, def.maxSeats)
        seats:SetValue(opts.max)
    end)
    game:SetValue("holdem")
    form:AddRow("Game", game, "Hold'em: two cards and five on the board|nOmaha: four cards and exactly two used|n" ..
        "Five-card draw: one draw of up to three cards")
    limitPick = UI:Dropdown(nil, 170, function()
        local out = {}
        for _, k in ipairs(PK().LIMIT_ORDER) do out[#out + 1] = { k, PK().LIMITS[k] } end
        return out
    end, function(v)
        opts.limit = v
        limitPick:SetValue(v)
    end)
    limitPick:SetValue("nl")
    form:AddRow("Betting", limitPick, "No-limit: raise any amount|nPot-limit: raise up to the pot|n" ..
        "Fixed-limit: set bet sizes and four bets a round")
    local sb = UI:EditBox(nil, nil, 80, true)
    sb:SetMaxLetters(6)
    sb:SetText("10")
    form:AddRow("Small blind", sb)
    local bb = UI:EditBox(nil, nil, 80, true)
    bb:SetMaxLetters(6)
    bb:SetText("20")
    form:AddRow("Big blind", bb)
    local buyin = UI:EditBox(nil, nil, 80, true)
    buyin:SetMaxLetters(7)
    buyin:SetText("2000")
    form:AddRow("Chips", buyin, "Play chips each seat starts with|nNo gold changes hands")
    seats = UI:Dropdown(nil, 80, function()
        local out = {}
        local def = PK().VARIANTS[opts.variant]
        for n = def.minSeats, def.maxSeats do out[#out + 1] = { n, tostring(n) } end
        return out
    end, function(v)
        opts.max = v
        seats:SetValue(v)
    end)
    seats:SetValue(9)
    form:AddRow("Seats", seats)
    local whereSeg
    if inGuild and inGroup then
        whereSeg = UI:Segment(nil, 170, { { "group", "Group" }, { "guild", "Guild" } }, function(v)
            opts.where = v
            whereSeg:SetSelected(v)
        end)
        whereSeg:SetSelected(opts.where)
        form:AddRow("Open to", whereSeg, "Group: the party or raid sees the table|nGuild: the whole guild sees it")
    end
    UI:FitDialog(dlg, form)
    UI:DialogError(dlg, "")
    UI:DialogButton(dlg, "Open table", function()
        if PK():Mine() then return UI:DialogError(dlg, "Already at a table") end
        if not inGuild and not inGroup then return UI:DialogError(dlg, "Join a group or guild first") end
        opts.sb = tonumber(sb:GetText()) or 0
        opts.bb = tonumber(bb:GetText()) or 0
        opts.buyin = tonumber(buyin:GetText()) or 0
        if opts.bb < 2 then return UI:DialogError(dlg, "Big blind of 2 or more") end
        if opts.sb < 1 or opts.sb > opts.bb then return UI:DialogError(dlg, "Small blind up to the big blind") end
        if opts.buyin < opts.bb * 10 then return UI:DialogError(dlg, "Chips of at least ten big blinds") end
        local view = PK():Host({ variant = opts.variant, limit = opts.limit, sb = opts.sb, bb = opts.bb,
            buyin = opts.buyin, max = opts.max, where = opts.where })
        if view then
            UI:CloseDialog()
            P.pick = view.id
            P:Refresh()
        end
    end)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
    return dlg
end

local function legalFor(view)
    return PK():MyLegal(view)
end

local function potOf(view)
    local hand = view.hand
    if not hand then return 0 end
    local total = 0
    for _, p in ipairs(hand.players) do total = total + (p.total or 0) end
    return total
end

local function buildActions(P, holder)
    local bar = CreateFrame("Frame", nil, holder)
    bar:SetHeight(ACTION_BAR)
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    UI.Paint(bg, "bar")
    UI.Parchment(bar, 0.08)
    P.mine = {}
    for i = 1, 5 do
        local c = newCard(bar, BIG_W, BIG_H)
        c:SetPoint("TOPLEFT", 10 + (i - 1) * (BIG_W + 6), -8)
        c:EnableMouse(true)
        c:SetScript("OnMouseUp", function()
            if not P.drawing then return end
            P.discard[i] = not P.discard[i] or nil
            P:Refresh()
        end)
        P.mine[i] = c
    end
    P.handName = UI:Text(bar, "GameFontNormal")
    P.handName:SetPoint("TOPLEFT", 10, -(BIG_H + 14))
    P.handName:SetWordWrap(false)
    UI.Accent(P.handName)
    P.clock = UI:Text(bar, "GameFontHighlightSmall")
    P.clock:SetPoint("TOPRIGHT", -10, -6)
    P.clock:SetJustifyH("RIGHT")
    P.prompt = UI:Text(bar, "GameFontHighlight")
    P.prompt:SetPoint("TOPRIGHT", P.clock, "TOPLEFT", -12, 0)
    P.prompt:SetJustifyH("RIGHT")
    P.prompt:SetWordWrap(false)

    local row = CreateFrame("Frame", nil, bar)
    row:SetSize(10, 26)
    row:SetPoint("BOTTOMRIGHT", -10, 8)
    P.actRow = row
    P.fold = UI:Button(row, "Fold", 80, function() PK():Play(P.view, "fold") end)
    P.call = UI:Button(row, "Check", 110, function()
        local legal = legalFor(P.view)
        if not legal then return end
        PK():Play(P.view, legal.check and "check" or "call")
    end)
    P.raise = UI:Button(row, "Raise", 120, function()
        local legal = legalFor(P.view)
        if not legal or not legal.raise then return end
        local amount = tonumber(P.amount:GetText()) or legal.raise.min
        amount = math.max(legal.raise.min, math.min(legal.raise.max, amount))
        PK():Play(P.view, "raise", amount)
    end)
    P.amount = UI:EditBox(row, nil, 80, true)
    P.amount:SetMaxLetters(7)
    P.amount:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        P.raise:Click()
    end)
    P.amount:SetScript("OnTextChanged", function() P:RaiseLabel() end)
    P.presets = {}
    for i, def in ipairs({ { "Min", "min" }, { "Half pot", "half" }, { "Pot", "pot" }, { "All-in", "max" } }) do
        local b = UI:FlatButton(row, def[1], 54, function()
            local legal = legalFor(P.view)
            if not legal or not legal.raise then return end
            local r = legal.raise
            local hand = P.view.hand
            local mine = select(2, PK():MyIndex(P.view))
            local toCall = (hand.current or 0) - (mine and mine.bet or 0)
            local pot = potOf(P.view) + toCall
            local want = r.min
            if def[2] == "half" then want = hand.current + math.floor(pot / 2) end
            if def[2] == "pot" then want = hand.current + pot end
            if def[2] == "max" then want = r.max end
            P.amount:SetText(tostring(math.max(r.min, math.min(r.max, want))))
        end)
        UI.FitButton(b)
        b:SetHeight(20)
        P.presets[i] = b
    end
    P.drawButton = UI:Button(row, "Stand pat", 120, function()
        local list = {}
        for i = 1, 5 do
            if P.discard[i] then list[#list + 1] = i end
        end
        PK():DrawCards(P.view, list)
        P.discard = {}
    end)
    P.sitIn = UI:Button(row, "Sit in", 100, function() PK():SitOut(P.view, false) end)
    P.rebuy = UI:Button(row, "Rebuy", 100, function() PK():Rebuy(P.view) end)
    function P:RaiseLabel()
        local legal = self.view and legalFor(self.view)
        if not legal or not legal.raise then return end
        local amount = tonumber(self.amount:GetText()) or legal.raise.min
        amount = math.max(legal.raise.min, math.min(legal.raise.max, amount))
        local word = legal.raise.bet and "Bet" or "Raise to"
        if amount >= legal.raise.max then word = "All-in" end
        self.raise:SetText(word .. " " .. number(amount))
        UI.FitButton(self.raise)
        self:PlaceRow()
    end
    function P:PlaceRow(narrow)
        local list = {}
        for _, b in ipairs({ self.sitIn, self.rebuy, self.drawButton, self.fold, self.call }) do
            if b:IsShown() then list[#list + 1] = b end
        end
        local x = 0
        local rightmost = {}
        if self.raise:IsShown() then
            rightmost = { self.raise }
            if self.amount:IsShown() then rightmost[#rightmost + 1] = self.amount end
            for i = #self.presets, 1, -1 do
                local b2 = self.presets[i]
                if narrow then b2:Hide() end
                if b2:IsShown() then rightmost[#rightmost + 1] = b2 end
            end
        end
        for i = #list, 1, -1 do rightmost[#rightmost + 1] = list[i] end
        for _, b in ipairs(rightmost) do
            b:ClearAllPoints()
            b:SetPoint("RIGHT", row, "RIGHT", -x, 0)
            x = x + b:GetWidth() + 6
        end
        row:SetWidth(math.max(10, x))
        local room = (bar:GetWidth() or 0) - 20
        if not narrow and room > 0 and x > room then self:PlaceRow(true) end
    end
    return bar
end

local function seatSpots(n, w, h)
    local sw, sh = SEAT_W, SEAT_H
    local cx, cy = w / 2, h / 2
    local rx, ry = math.max(40, w / 2 - sw / 2 - 6), math.max(30, h / 2 - sh / 2 - 6)
    local steps, len, marks = 720, 0, { 0 }
    local px, py = cx, cy - ry
    for k = 1, steps do
        local a = -math.pi / 2 - k * 2 * math.pi / steps
        local x, y = cx + math.cos(a) * rx, cy + math.sin(a) * ry
        len = len + math.sqrt((x - px) ^ 2 + (y - py) ^ 2)
        marks[k + 1] = len
        px, py = x, y
    end
    local spots, k = {}, 1
    for i = 1, n do
        local want = (i - 1) * len / n
        while k < steps and marks[k + 1] < want do k = k + 1 end
        local a = -math.pi / 2 - (k - 1) * 2 * math.pi / steps
        spots[i] = { x = cx + math.cos(a) * rx, y = cy + math.sin(a) * ry + sh / 2 - DISC / 2 }
    end
    return spots, rx, ry
end

local CHIP = 18
local FLY_SECONDS = 0.4

local function newStack(parent, most)
    local st = CreateFrame("Frame", nil, parent)
    st:SetSize(CHIP + 4, CHIP + 3 * (most - 1))
    st.chips = {}
    for i = 1, most do
        local t = st:CreateTexture(nil, "ARTWORK", nil, math.min(7, i - 1))
        t:SetSize(CHIP, CHIP)
        t:SetPoint("BOTTOMLEFT", 0, (i - 1) * 3)
        st.chips[i] = t
    end
    st.label = UI:Text(st, "GameFontHighlightSmall")
    st.label:SetPoint("LEFT", st, "BOTTOMLEFT", CHIP + 4, CHIP / 2)
    st.label:SetWordWrap(false)
    function st:Set(amount, unit, label)
        local list = UI.ChipColumns(amount, unit, #self.chips)
        for i, t in ipairs(self.chips) do
            if list[i] then
                UI.ChipArt(t, list[i])
                t:Show()
            else
                t:Hide()
            end
        end
        self.label:SetText(label and number(amount) or "")
        self:SetShown(#list > 0)
    end
    return st
end

local function newFlyers(felt)
    local F = { pool = {}, felt = felt }
    local function step(f, dt)
        f.t = f.t + dt
        if f.t < 0 then return end
        if not f:IsShown() then f:Show() end
        local k = math.min(1, f.t / FLY_SECONDS)
        local e = 1 - (1 - k) * (1 - k)
        f:ClearAllPoints()
        f:SetPoint("BOTTOMLEFT", F.felt, "BOTTOMLEFT", f.x0 + (f.x1 - f.x0) * e - CHIP / 2,
            f.y0 + (f.y1 - f.y0) * e - CHIP / 2)
        if k >= 1 then
            f:Hide()
            f.busy = nil
            f:SetScript("OnUpdate", nil)
        end
    end
    function F:Fly(x0, y0, x1, y1, amount, unit, delay)
        if not amount or amount <= 0 then return end
        local f
        for _, g in ipairs(self.pool) do
            if not g.busy then f = g end
        end
        if not f then
            f = newStack(self.felt, 4)
            f:SetFrameLevel(self.felt:GetFrameLevel() + 20)
            self.pool[#self.pool + 1] = f
        end
        f.busy = true
        f:Set(amount, unit)
        f.x0, f.y0, f.x1, f.y1, f.t = x0, y0, x1, y1, -(delay or 0)
        f:Hide()
        f:SetScript("OnUpdate", step)
    end
    function F:Busy()
        for _, g in ipairs(self.pool) do
            if g.busy then return true end
        end
        return false
    end
    return F
end

local function newPage(area, bar, opts)
    opts = opts or {}
    local P = { discard = {} }

    P.left = CreateFrame("Frame", nil, area)
    P.left:SetPoint("TOPLEFT", 4, -4)
    P.left:SetPoint("BOTTOMLEFT", 4, 4)
    P.left:SetWidth(LIST_WIDTH)
    well(P.left)
    P.listBar = UI:SectionBar(P.left, "Tables")
    P.listBar:SetPoint("TOPLEFT")
    P.listBar:SetPoint("TOPRIGHT", -STRIP, 0)
    P.host = UI:Button(P.left, "Host a table", 120, function() hostDialog(P) end)
    P.host:SetPoint("TOPLEFT", P.listBar, "BOTTOMLEFT", 8, -8)
    P.host:SetPoint("RIGHT", -(STRIP + 8), 0)
    tip(P.host, "Host a table", "Hold'em or Omaha or five-card draw|nPlay chips only")
    P.list = UI:Scroll(P.left, LIST_WIDTH)
    P.list:SetPoint("TOPLEFT", P.listBar, "BOTTOMLEFT", 0, -38)
    P.list:SetPoint("BOTTOMRIGHT", -STRIP, 0)
    UI.UnderBar(P.list, 16)
    P.list.none = UI:Text(P.list.content, "GameFontDisable", "No tables open")
    P.list.none:SetPoint("TOPLEFT", 8, -6)
    P.rows = {}
    P.foldColumn = UI:FoldColumn(P.left, { key = opts.foldKey or "games.poker", label = "Tables", width = LIST_WIDTH,
        resizable = true, min = 190, max = 360, hide = { P.listBar },
        onChange = function() if P.Refresh then P:Refresh() end end })

    P.right = CreateFrame("Frame", nil, area)
    P.right:SetPoint("TOPLEFT", P.left, "TOPRIGHT", COL_GAP, 0)
    P.right:SetPoint("BOTTOMRIGHT", -4, 4)

    local b = CreateFrame("Frame", nil, P.right)
    b:SetHeight(BANNER)
    b:SetPoint("TOPLEFT")
    b:SetPoint("TOPRIGHT")
    local bbg = b:CreateTexture(nil, "BACKGROUND", nil, -2)
    bbg:SetAllPoints()
    UI.Paint(bbg, "bar")
    UI.Parchment(b, 0.1)
    b.title = UI:Text(b, "GameFontNormalHuge")
    b.title:SetPoint("TOPLEFT", 12, -8)
    b.title:SetWordWrap(false)
    UI.Accent(b.title)
    b.facts = {}
    for i = 1, 6 do
        local fs = UI:Text(b, "GameFontHighlight")
        fs:SetWordWrap(false)
        if i == 1 then fs:SetPoint("TOPLEFT", b.title, "BOTTOMLEFT", 0, -5) else
            fs:SetPoint("LEFT", b.facts[i - 1], "RIGHT", 18, 0)
        end
        b.facts[i] = fs
    end
    b.buttons = {}
    function b:Actions(acts)
        local prev
        for i = 1, math.max(#acts, #self.buttons) do
            local a, btn = acts[i], self.buttons[i]
            if a and not btn then
                btn = UI:Button(self, "", 60)
                self.buttons[i] = btn
            end
            if btn then
                btn:SetShown(a ~= nil)
                if a then
                    btn:SetText(a[1])
                    UI.ButtonStyle(btn, UI.IsDangerLabel(a[1]) and "danger" or "primary")
                    UI.FitButton(btn)
                    btn:SetScript("OnClick", a[2])
                end
            end
        end
        for i = #acts, 1, -1 do
            local btn = self.buttons[i]
            btn:ClearAllPoints()
            if prev then btn:SetPoint("RIGHT", prev, "LEFT", -6, 0) else btn:SetPoint("RIGHT", -10, 0) end
            prev = btn
        end
    end
    P.banner = b

    local felt = CreateFrame("Frame", nil, P.right)
    felt:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 0, -6)
    felt:SetPoint("BOTTOMRIGHT", 0, ACTION_BAR + 6)
    well(felt)
    P.tableArt = felt:CreateTexture(nil, "BACKGROUND", nil, 1)
    P.tableArt:SetTexture(ART .. "Table")
    P.felt = felt
    P.board = {}
    local center = CreateFrame("Frame", nil, felt)
    center:SetSize(5 * MID_W + 4 * 6, MID_H + 44)
    center:SetPoint("CENTER")
    for i = 1, 5 do
        local c = newCard(center, MID_W, MID_H)
        c:SetPoint("TOPLEFT", (i - 1) * (MID_W + 6), 0)
        P.board[i] = c
    end
    P.pot = UI:Text(center, "GameFontNormalLarge")
    P.pot:SetPoint("TOP", center, "TOP", 0, -(MID_H + 6))
    UI.Accent(P.pot)
    P.potStack = newStack(felt, 8)
    P.potStack:SetPoint("BOTTOMRIGHT", P.pot, "BOTTOMLEFT", -8, -2)
    P.betStacks = {}
    for i = 1, 9 do
        P.betStacks[i] = newStack(felt, 6)
        P.betStacks[i]:Hide()
    end
    P.flyers = newFlyers(felt)
    P.anim = {}
    P.result = UI:Text(felt, "GameFontHighlight")
    P.result:SetPoint("TOP", P.pot, "BOTTOM", 0, -4)
    P.result:SetJustifyH("CENTER")
    P.empty = UI:Text(felt, "GameFontHighlightLarge")
    P.empty:SetPoint("CENTER")
    P.empty:SetJustifyH("CENTER")
    P.emptyHost = UI:Button(felt, "Host a table", 140, function() hostDialog(P) end)
    P.emptyHost:SetPoint("TOP", P.empty, "BOTTOM", 0, -12)
    P.seats = {}
    for i = 1, 9 do
        P.seats[i] = newSeat(felt, P, i)
        P.seats[i]:Hide()
    end
    felt:SetScript("OnSizeChanged", function() if P.view then P:Refresh() end end)

    P.actions = buildActions(P, P.right)
    P.actions:SetPoint("BOTTOMLEFT")
    P.actions:SetPoint("BOTTOMRIGHT")

    function P:Pick()
        local list = PK():List()
        local mine = PK():Mine()
        if mine and not self.picked then self.pick = mine.id end
        local view = self.pick and PK().tables[self.pick]
        if view and view.state == "closed" then view = nil end
        if not view then view = mine or list[1] end
        self.view = view
        self.pick = view and view.id or nil
        return list
    end

    function P:FillList(list)
        local content = self.list.content
        content:SetWidth(math.max(1, self.list:GetWidth()))
        for i, view in ipairs(list) do
            local r = self.rows[i]
            if not r then
                r = CreateFrame("Button", nil, content)
                r:SetHeight(CARD_ROW)
                r:SetPoint("TOPLEFT", 0, -(i - 1) * CARD_ROW)
                r:SetPoint("RIGHT")
                r.stripe = r:CreateTexture(nil, "BACKGROUND")
                r.stripe:SetAllPoints()
                UI.Shade(r.stripe, "stripe")
                r.sel = r:CreateTexture(nil, "BACKGROUND", nil, 1)
                r.sel:SetAllPoints()
                UI.Shade(r.sel, "selected")
                r.hl = r:CreateTexture(nil, "HIGHLIGHT")
                r.hl:SetAllPoints()
                UI.Shade(r.hl, "hover")
                r.title = UI:Text(r, "GameFontNormal")
                r.title:SetPoint("TOPLEFT", 8, -6)
                r.title:SetWordWrap(false)
                r.seats = UI:Text(r, "GameFontHighlightSmall")
                r.seats:SetPoint("TOPRIGHT", -8, -7)
                r.seats:SetJustifyH("RIGHT")
                r.title:SetPoint("RIGHT", r.seats, "LEFT", -6, 0)
                r.blinds = UI:Text(r, "GameFontHighlightSmall")
                r.blinds:SetPoint("BOTTOMLEFT", 8, 6)
                r.blinds:SetWordWrap(false)
                r.host = UI:Text(r, "GameFontHighlightSmall")
                r.host:SetPoint("BOTTOMRIGHT", -8, 6)
                r.host:SetJustifyH("RIGHT")
                r.host:SetWordWrap(false)
                r.blinds:SetPoint("RIGHT", r.host, "LEFT", -6, 0)
                r:SetScript("OnClick", function(self)
                    P.pick, P.picked = self.id, true
                    P:Refresh()
                end)
                self.rows[i] = r
            end
            r.id = view.id
            r.title:SetText(PK().VARIANTS[view.variant] and PK().VARIANTS[view.variant].short or "Poker")
            UI.Accent(r.title)
            r.seats:SetText(#(view.seats or {}) .. " of " .. (view.max or 0))
            r.blinds:SetText(dim(blindsText(view)))
            r.host:SetText(UI.ColoredName(view.host))
            r.stripe:SetShown(i % 2 == 0)
            r.sel:SetShown(view.id == self.pick)
            r:Show()
        end
        for i = #list + 1, #self.rows do self.rows[i]:Hide() end
        self.list.none:SetShown(#list == 0)
        self.list:Fit(#list * CARD_ROW)
    end

    function P:FillBanner(view)
        local b2 = self.banner
        local mySeat
        for _, s in ipairs(view.seats or {}) do
            if s.key == me() then mySeat = s end
        end
        local isHost = view.host == me()
        b2.title:SetText(variantLabel(view) .. dim("  Table " .. view.n))
        local check
        local key = view.id .. "#" .. (view.handNo or 0)
        if view.reveal then
            local ok = PK().checked[key]
            if isHost then ok = true end
            check = ok == false and (UI.Bad() .. "Deck check failed|r") or (UI.Good() .. "Deck checked|r")
        end
        local acts = {}
        if not mySeat and not PK():Mine() and #(view.seats or {}) < view.max then
            acts[#acts + 1] = { "Take a seat", function() PK():Sit(view) end }
        end
        if mySeat then
            if mySeat.sitout then
                acts[#acts + 1] = { "Sit in", function() PK():SitOut(view, false) end }
            else
                acts[#acts + 1] = { "Sit out", function() PK():SitOut(view, true) end }
            end
            if not isHost then acts[#acts + 1] = { "Leave seat", function() PK():Stand(view) end } end
        end
        if isHost then
            local tbl = PK().hosted[view.id]
            if tbl and tbl.paused then
                acts[#acts + 1] = { "Deal on", function() PK():Pause(view.id, false) end }
            else
                acts[#acts + 1] = { "Pause", function() PK():Pause(view.id, true) end }
            end
            acts[#acts + 1] = { "Close table", function() PK():Close(view.id) end }
        end
        b2:Actions(acts)
        local facts = { PK().LIMITS[view.limit] or "", blindsText(view), "Chips " .. number(view.buyin),
            "Seats " .. #(view.seats or {}) .. " of " .. view.max,
            view.where == "guild" and "Guild table" or "Group table" }
        if check then table.insert(facts, 2, check) end
        local room = (b2:GetWidth() or 0) - 24
        for _, btn in ipairs(b2.buttons) do
            if btn:IsShown() then room = room - btn:GetWidth() - 6 end
        end
        local used = 0
        for i, fs in ipairs(b2.facts) do
            fs:SetText(facts[i] or "")
            used = used + (fs:GetStringWidth() or 0) + (i > 1 and 18 or 0)
            fs:SetShown(used <= room or i == 1 or (b2:GetWidth() or 0) < 1)
        end
    end

    function P:FillFelt(view)
        local hand = view.hand
        local players = {}
        if hand then
            for i, p in ipairs(hand.players) do players[p.key] = { p = p, i = i } end
        end
        local mySeatNo
        for _, s in ipairs(view.seats or {}) do
            if s.key == me() then mySeatNo = s.seat end
        end
        local w, h = self.felt:GetWidth(), self.felt:GetHeight()
        local spots, rx, ry = seatSpots(view.max, w, h)
        self.tableArt:ClearAllPoints()
        self.tableArt:SetPoint("CENTER", self.felt, "BOTTOMLEFT", w / 2, h / 2)
        self.tableArt:SetSize(2 * rx + 36, 2 * ry + 40)
        local bySeat = {}
        for _, s in ipairs(view.seats or {}) do bySeat[s.seat] = s end
        local showing = view.phase == "done"
        for n = 1, 9 do
            local seat = self.seats[n]
            if n > view.max then
                seat:Hide()
            else
                local shift = mySeatNo and (n - mySeatNo) % view.max or (n - 1)
                local spot = spots[shift + 1]
                seat:ClearAllPoints()
                seat:SetPoint("TOP", self.felt, "BOTTOMLEFT", spot.x, spot.y + DISC / 2)
                seat:Show()
                seat.seatNo = n
                local s = bySeat[n]
                local entry = s and players[s.key]
                local p = entry and entry.p
                seat.sitHere = not s and not PK():Mine()
                local acting = view.phase == "bet" or view.phase == "draw"
                UI.Glow(seat.plate, p ~= nil and hand.toAct == entry.i and acting)
                seat:Dealer(view.button == n and hand ~= nil)
                seat:Class(s and s.key)
                if not s then
                    seat.name:SetText(dim("Seat " .. n))
                    seat.stack:SetText(seat.sitHere and (UI.Hex("gold") .. "Sit here|r") or "")
                    seat.status:SetText("")
                    seat:Cards({})
                    seat:SetAlpha(0.7)
                else
                    seat:SetAlpha((s.sitout or (p and p.folded)) and 0.55 or 1)
                    seat.name:SetText(UI.ColoredName(s.key))
                    local stack = p and p.stack or s.stack
                    seat.stack:SetText(number(stack))
                    local status = ""
                    if p then
                        if p.folded then
                            status = dim("Folded")
                        elseif p.allin then
                            status = UI.Hex("warn") .. "All-in " .. number(p.total) .. "|r"
                        elseif p.won and p.won > 0 then
                            status = UI.Good() .. "Won " .. number(p.won) .. "|r"
                        elseif p.bet and p.bet > 0 and not p.last then
                            status = (entry.i == hand.bbIndex and "Big blind " or "Small blind ") .. number(p.bet)
                        elseif p.bet and p.bet > 0 then
                            status = ((ACTION_NAMES[p.last] or "Bet") .. " " .. number(p.bet))
                        elseif p.last then
                            status = ACTION_NAMES[p.last] or ""
                            if p.last == "draw" then status = "Drew " .. (p.drew or 0) end
                        end
                        if showing and p.won and p.won > 0 then
                            status = UI.Good() .. "Won " .. number(p.won) .. "|r"
                        end
                        if showing and p.best and not (p.won and p.won > 0) then status = dim(p.best) end
                    elseif s.sitout then
                        status = dim(s.stack > 0 and "Sitting out" or "Out of chips")
                    elseif s.leaving then
                        status = dim("Leaving")
                    else
                        status = dim("Next hand")
                    end
                    seat.status:SetText(status)
                    local list = {}
                    if p and not p.folded then
                        if p.shown then
                            for c in p.shown:gmatch("%S+") do list[#list + 1] = c end
                        elseif s.key == me() then
                            list = {}
                        else
                            for k = 1, p.cards or 0 do list[k] = "back" end
                        end
                    end
                    seat:Cards(list)
                end
            end
        end
        local board = hand and hand.board or {}
        local boardGame = PK().VARIANTS[view.variant].board
        for i, c in ipairs(self.board) do
            if not boardGame then
                c:Hide()
            elseif board[i] then
                c:Set(board[i])
            else
                c:Slot()
            end
        end
        local pot = potOf(view)
        self.pot:SetText(hand and ("Pot " .. number(pot)) or "")
        self:FillChips(view, spots, mySeatNo, w, h)
        local lines = {}
        if view.phase == "done" and view.result then
            for _, r in ipairs(view.result) do
                lines[#lines + 1] = UI.ColoredName(r.key) .. " wins " .. number(r.won) ..
                    (r.best and (dim(" with ") .. r.best) or "")
            end
        elseif view.phase == "starting" then
            lines[1] = dim("First hand in a few seconds")
        elseif view.phase == "shuffle" then
            lines[1] = dim("Shuffling")
        elseif not hand then
            local ready = 0
            for _, s in ipairs(view.seats or {}) do
                if s.stack > 0 and not s.sitout then ready = ready + 1 end
            end
            lines[1] = dim(ready < 2 and "Waiting for players" or "Waiting for the host")
        elseif hand.street then
            lines[1] = dim(STREET_NAMES[hand.street] or "")
        end
        self.result:SetText(table.concat(lines, "|n"))
    end

    function P:FillChips(view, spots, mySeatNo, w, h)
        local hand = view.hand
        local unit = math.max(1, view.sb or 1)
        local cx, cy = w / 2, h / 2
        local potX, potY = cx - 50, cy - 21
        local where = {}
        for _, s in ipairs(view.seats or {}) do
            local shift = mySeatNo and (s.seat - mySeatNo) % view.max or (s.seat - 1)
            local spot = spots[shift + 1]
            if spot then
                where[s.key] = { x = spot.x, y = spot.y, bx = spot.x + (cx - spot.x) * 0.45,
                    by = spot.y + (cy - spot.y) * 0.45 }
            end
        end
        local live = hand and view.phase ~= "done"
        local collected = 0
        for i, st in ipairs(self.betStacks) do
            local p = live and hand.players[i]
            local at = p and where[p.key]
            if p and at and (p.bet or 0) > 0 then
                st:ClearAllPoints()
                st:SetPoint("BOTTOMLEFT", self.felt, "BOTTOMLEFT", at.bx - CHIP / 2, at.by - CHIP / 2)
                st:Set(p.bet, unit, true)
            else
                st:Hide()
            end
        end
        if live then
            for _, p in ipairs(hand.players) do collected = collected + (p.total or 0) - (p.bet or 0) end
        end
        self.potStack:Set(collected, unit)
        self.potStack:SetShown(live and collected > 0)

        local prev = self.anim
        local bets = {}
        if hand then
            for _, p in ipairs(hand.players) do bets[p.key] = p.bet or 0 end
        end
        local sameHand = prev.id == view.id and prev.hand == view.handNo
        if hand and sameHand then
            local streetEnd = prev.street ~= hand.street or (view.phase == "done" and prev.phase ~= "done")
            local delay = 0
            if streetEnd then
                for key, amount in pairs(prev.bets or {}) do
                    local at = where[key]
                    if at and amount > 0 then
                        self.flyers:Fly(at.bx, at.by, potX, potY, amount, unit)
                        delay = FLY_SECONDS
                    end
                end
            else
                for key, amount in pairs(bets) do
                    local at = where[key]
                    local was = prev.bets and prev.bets[key] or 0
                    if at and amount > was then self.flyers:Fly(at.x, at.y, at.bx, at.by, amount - was, unit) end
                end
            end
            if view.phase == "done" and prev.phase ~= "done" then
                for _, r in ipairs(view.result or {}) do
                    local at = where[r.key]
                    if at then self.flyers:Fly(potX, potY, at.x, at.y, r.won, unit, delay + 0.1) end
                end
            end
        elseif hand and prev.id == view.id then
            for key, amount in pairs(bets) do
                local at = where[key]
                if at and amount > 0 then self.flyers:Fly(at.x, at.y, at.bx, at.by, amount, unit) end
            end
        end
        self.anim = { id = view.id, hand = view.handNo, street = hand and hand.street, phase = view.phase,
            bets = bets }
    end

    function P:FillActions(view)
        local cards = PK():Hole(view) or {}
        local i, mine = PK():MyIndex(view)
        local folded = mine and mine.folded
        for k, c in ipairs(self.mine) do
            if cards[k] and not folded then
                c:Set(cards[k])
                c.mark:SetShown(self.drawing and self.discard[k] == true)
                c:SetAlpha(1)
            elseif cards[k] then
                c:Set(cards[k])
                c:SetAlpha(0.4)
                c.mark:Hide()
            else
                c:Hide()
            end
        end
        local best = ""
        if #cards >= 2 and not folded then
            local board = view.hand and view.hand.board or {}
            local ok, score, _, cat, kick = pcall(PK().Best, view.variant, cards, board)
            if ok and score then best = PK().HandName(cat, kick) end
        end
        self.handName:SetText(best)
        local myTurn = i and view.hand and view.hand.toAct == i
        local legal = myTurn and legalFor(view) or nil
        self.drawing = myTurn and view.phase == "draw"
        if not self.drawing then self.discard = {} end
        local seat
        for _, s in ipairs(view.seats or {}) do
            if s.key == me() then seat = s end
        end
        self.fold:SetShown(legal ~= nil and legal.fold == true)
        self.call:SetShown(legal ~= nil)
        if legal then
            self.call:SetText(legal.check and "Check" or ("Call " .. number(legal.call)))
            UI.FitButton(self.call)
        end
        local canRaise = legal ~= nil and legal.raise ~= nil
        self.raise:SetShown(canRaise)
        self.amount:SetShown(canRaise)
        for _, b2 in ipairs(self.presets) do b2:SetShown(canRaise and view.limit ~= "fl") end
        if canRaise then
            if self.lastTurn ~= view.handNo .. ":" .. #(view.hand.log or {}) then
                self.lastTurn = view.handNo .. ":" .. #(view.hand.log or {})
                self.amount:SetText(tostring(legal.raise.min))
            end
            self.amount:SetShown(view.limit ~= "fl")
            self:RaiseLabel()
        end
        self.drawButton:SetShown(self.drawing and true or false)
        if self.drawing then
            local n = 0
            for k = 1, 5 do
                if self.discard[k] then n = n + 1 end
            end
            self.drawButton:SetText(n == 0 and "Stand pat" or ("Draw " .. n))
            UI.FitButton(self.drawButton)
        end
        self.sitIn:SetShown(seat ~= nil and seat.sitout == true and seat.stack > 0)
        self.rebuy:SetShown(seat ~= nil and seat.stack <= 0 and not i)
        self:PlaceRow()
        local prompt = ""
        if self.drawing then
            prompt = "Pick cards to swap"
        elseif myTurn then
            prompt = UI.Hex("gold") .. "Turn to act|r"
        elseif view.hand and view.hand.toAct and (view.phase == "bet" or view.phase == "draw") then
            local p = view.hand.players[view.hand.toAct]
            prompt = dim("Waiting on ") .. UI.ColoredName(p.key)
        elseif not seat then
            prompt = dim("Watching")
        end
        self.prompt:SetText(prompt)
        self.clockLeft = view.left and (GetTime() + view.left) or nil
        self:Tick()
    end

    function P:Tick()
        if not self.clockLeft or not self.view or (self.view.phase ~= "bet" and self.view.phase ~= "draw") then
            self.clock:SetText("")
            return
        end
        local left = math.max(0, math.floor(self.clockLeft - GetTime() + 0.5))
        self.clock:SetText((left <= 10 and UI.Hex("warn") or UI.Hex("dim")) .. left .. " s|r")
    end

    function P:Refresh()
        if not area:IsVisible() then return end
        local list = self:Pick()
        self:FillList(list)
        local view = self.view
        local has = view ~= nil
        self.banner:SetShown(has)
        self.actions:SetShown(has)
        self.felt:ClearAllPoints()
        self.felt:SetPoint("TOPLEFT", has and self.banner or self.right, has and "BOTTOMLEFT" or "TOPLEFT", 0,
            has and -6 or 0)
        self.felt:SetPoint("BOTTOMRIGHT", 0, has and (ACTION_BAR + 6) or 0)
        self.empty:SetShown(not has)
        self.tableArt:SetShown(has)
        self.emptyHost:SetShown(not has)
        if not has then
            self.empty:SetText("No table picked|n" .. dim("Host one or pick one from Tables"))
            for _, c in ipairs(self.board) do c:Hide() end
            for _, s in ipairs(self.seats) do s:Hide() end
            self.pot:SetText("")
            self.result:SetText("")
            return
        end
        self:FillBanner(view)
        self:FillFelt(view)
        self:FillActions(view)
    end

    local elapsed = 0
    area:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < 0.5 then return end
        elapsed = 0
        P:Tick()
    end)
    area:HookScript("OnShow", function() P:Refresh() end)
    ns.RegisterCallback(P, "POKER_CHANGED", function() P:Refresh() end)
    P.bar = bar
    return P
end

function UI.PokerPage(area, bar, opts)
    return newPage(area, bar, opts)
end

local window
function UI:TogglePoker(show)
    if not window then
        window = UI.Adopt(CreateFrame("Frame", "GHOSTPokerFrame", UIParent, "BasicFrameTemplateWithInset"))
        window:SetSize(980, 640)
        window:SetFrameStrata("HIGH")
        window:SetClampedToScreen(true)
        window:EnableMouse(true)
        window:SetMovable(true)
        window:SetResizable(true)
        if window.SetResizeBounds then window:SetResizeBounds(760, 520, 1600, 1000) end
        window:RegisterForDrag("LeftButton")
        window:SetScript("OnDragStart", window.StartMoving)
        window:SetScript("OnDragStop", function(self)
            self:StopMovingOrSizing()
            local point, _, rel, x, y = self:GetPoint()
            ns.char = ns.char or {}
            ns.char.pkPlace = { point, rel, x, y }
        end)
        local place = ns.char and ns.char.pkPlace
        if place then
            window:SetPoint(place[1], UIParent, place[2], place[3], place[4])
        else
            window:SetPoint("CENTER", 0, 60)
        end
        local title = window:CreateFontString(nil, "OVERLAY", UI.Font("GameFontHighlight"))
        title:SetPoint("TOP", 0, -5)
        title:SetText("Poker")
        local fill = window:CreateTexture(nil, "BACKGROUND", nil, 7)
        fill:SetPoint("TOPLEFT", 4, -24)
        fill:SetPoint("BOTTOMRIGHT", -4, 4)
        UI.Paint(fill, "bg")
        local top = CreateFrame("Frame", nil, window)
        top:SetPoint("TOPLEFT", 10, -28)
        top:SetPoint("TOPRIGHT", -10, -28)
        top:SetHeight(26)
        local body = CreateFrame("Frame", nil, window)
        body:SetPoint("TOPLEFT", 6, -56)
        body:SetPoint("BOTTOMRIGHT", -6, 16)
        local P = newPage(body, top, { foldKey = "games.poker.pop" })
        local grip = CreateFrame("Button", nil, window)
        grip:SetSize(14, 14)
        grip:SetPoint("BOTTOMRIGHT", -4, 4)
        grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
        grip:SetScript("OnMouseDown", function() window:StartSizing("BOTTOMRIGHT") end)
        grip:SetScript("OnMouseUp", function()
            window:StopMovingOrSizing()
            ns.char = ns.char or {}
            ns.char.pkSize = { window:GetWidth(), window:GetHeight() }
        end)
        grip:SetScript("OnDoubleClick", function()
            window:SetSize(980, 640)
            window:ClearAllPoints()
            window:SetPoint("CENTER", 0, 60)
            if ns.char then ns.char.pkSize, ns.char.pkPlace = nil, nil end
        end)
        tip(grip, "Drag to resize", "Double-click to reset")
        local hub = UI:FlatButton(top, "Guild Hub", 80, function()
            window:Hide()
            ns.char = ns.char or {}
            ns.char.game = "poker"
            UI:ShowPage("games")
        end)
        UI.FitButton(hub)
        hub:SetPoint("RIGHT", 0, 0)
        local size = ns.char and ns.char.pkSize
        if size then window:SetSize(size[1], size[2]) end
        window:SetScript("OnShow", function() P:Refresh() end)
        window:SetScript("OnSizeChanged", function() P:Refresh() end)
        tinsert(UISpecialFrames, "GHOSTPokerFrame")
        window:Hide()
    end
    window:SetShown(show or not window:IsShown())
end
