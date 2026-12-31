local ADDON, ns = ...
local UI = ns.UI

local CARD_HEIGHT = 104
local ROW = 22
local HEAD = 20
local BAR = 22
local LIST_WIDTH = 230
local STRIP = 15
local BANNER = 64
local ROUND = 66
local GAP = 12
local COL_GAP = 10
local SIDE_GAP = 16
local SPLIT = 760
local DEBT_WIDTH = 340
local SKULL = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8"
local STATE = { open = "Open", playing = "Playing", done = "Done", closed = "Closed" }
local MAX_ROLL = ns.Deathroll and ns.Deathroll.MAX_ROLL or 1000000

local panels = {}
local refreshAll

local function DR() return ns.Deathroll end
local function me() return ns:PlayerKey() end

local function gold(copper)
    local c = copper or 0
    local g = c < 0 and -math.floor(-c / 10000) or math.floor(c / 10000)
    local text = tostring(g)
    while true do
        local n
        text, n = text:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
        if n == 0 then break end
    end
    return text .. "g"
end

local function number(n)
    local text = tostring(n or 0)
    while true do
        local k
        text, k = text:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
        if k == 0 then break end
    end
    return text
end

local function stateText(lobby)
    local s = lobby.state
    local text = STATE[s] or s
    if s == "playing" then text = "Round " .. (lobby.round or 1) end
    if s == "open" and lobby.locked then text = "Locked" end
    if s == "open" or s == "playing" then
        return (s == "open" and not lobby.locked and UI.Good() or UI.Mid()) .. text .. "|r"
    end
    if s == "done" then return UI.Hex("gold") .. text .. "|r" end
    return UI.Hex("muted") .. text .. "|r"
end

local function stakeText(lobby)
    if lobby.norisk then return "No gold" end
    if lobby.kind == "duel" then return gold(lobby.bet) .. " bet" end
    return gold(DR()._pot(lobby)) .. " pot"
end

local function nameOf(key)
    return UI.MemberName(key)
end

local function colorName(key)
    if not key then return "?" end
    if ns.Roster and ns.Roster:Get(key) then return UI.ColoredName(key) end
    local token = UnitClass and select(2, UnitClass((key:gsub("%-.*$", ""))))
    local c = token and RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
    if c and c.colorStr then return "|c" .. c.colorStr .. nameOf(key) .. "|r" end
    return UI.ColoredName(key)
end

local function count(t)
    local n = 0
    for _ in pairs(t or {}) do n = n + 1 end
    return n
end

local function dim(text) return UI.Hex("dim") .. text .. "|r" end

local function people(names)
    if #names <= 1 then return names[1] or "" end
    if #names == 2 then return names[1] .. dim(" and ") .. names[2] end
    return names[1] .. dim(" and " .. (#names - 1) .. " more")
end

local function well(frame)
    local tex = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    tex:SetAllPoints()
    UI.Shade(tex, "well")
    return tex
end

local function tip(frame, title, line)
    frame:SetScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:SetText(title, 1, 1, 1)
        if line then GameTooltip:AddLine(line, nil, nil, nil, true) end
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", GameTooltip_Hide)
end

local function newTable(parent, cols)
    local t = CreateFrame("Frame", nil, parent)
    well(t)
    t.cols = cols
    local head = CreateFrame("Frame", nil, t)
    head:SetHeight(HEAD)
    head:SetPoint("TOPLEFT")
    head:SetPoint("TOPRIGHT")
    local band = head:CreateTexture(nil, "BACKGROUND")
    band:SetAllPoints()
    UI.Paint(band, "th")
    t.head = head
    local flex = #cols
    for i, c in ipairs(cols) do
        if not c.width then flex = i end
    end
    t.flex = flex
    function t:Place(region, i, owner)
        local c = self.cols[i]
        local before, after = 0, 0
        for j = 1, i - 1 do before = before + (self.cols[j].width or 0) end
        for j = i + 1, #self.cols do after = after + (self.cols[j].width or 0) end
        region:ClearAllPoints()
        if i < self.flex then
            region:SetPoint("LEFT", owner, "LEFT", before + 6, 0)
            region:SetWidth(c.width - 8)
        elseif i > self.flex then
            region:SetPoint("RIGHT", owner, "RIGHT", -(after + 6), 0)
            region:SetWidth(c.width - 8)
        else
            region:SetPoint("LEFT", owner, "LEFT", before + 6, 0)
            region:SetPoint("RIGHT", owner, "RIGHT", -(after + 6), 0)
        end
        region:SetJustifyH(c.justify or "LEFT")
    end
    t.labels = {}
    for i, c in ipairs(cols) do
        local fs = UI:Text(head, "GameFontHighlightSmall", c.label)
        fs:SetWordWrap(false)
        t:Place(fs, i, head)
        t.labels[i] = fs
    end
    t.scroll = UI:Scroll(t, 200)
    t.scroll:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -2)
    t.scroll:SetPoint("BOTTOMRIGHT")
    UI.UnderBar(t.scroll, 16)
    head:SetPoint("TOPRIGHT", 0, 0)
    t.none = UI:Text(t.scroll.content, "GameFontDisable")
    t.none:SetPoint("TOPLEFT", 6, -6)
    t.rows = {}
    function t:Fill(data, empty)
        local content = self.scroll.content
        for i, d in ipairs(data) do
            local r = self.rows[i]
            if not r then
                r = CreateFrame("Button", nil, content)
                r:SetHeight(ROW)
                r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW)
                r:SetPoint("RIGHT")
                r.stripe = r:CreateTexture(nil, "BACKGROUND")
                r.stripe:SetAllPoints()
                UI.Shade(r.stripe, "stripe")
                r.sel = r:CreateTexture(nil, "BACKGROUND", nil, 1)
                r.sel:SetAllPoints()
                UI.Shade(r.sel, "selected")
                UI.RowFill(r.sel)
                r.hl = r:CreateTexture(nil, "HIGHLIGHT")
                r.hl:SetAllPoints()
                UI.Shade(r.hl, "hover")
                r.cells, r.buttons = {}, {}
                for j, c in ipairs(self.cols) do
                    local fs = UI:Text(r, "GameFontHighlight")
                    fs:SetWordWrap(false)
                    self:Place(fs, j, r)
                    r.cells[j] = fs
                    if c.button then
                        local b = UI:Button(r, "", c.width - 8, function(btn)
                            if btn.run then btn.run() end
                        end)
                        b:SetHeight(ROW - 4)
                        b:SetPoint("RIGHT", r, "RIGHT", -4, 0)
                        r.buttons[j] = b
                    end
                end
                r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
                r:SetScript("OnClick", function(self, button)
                    if self.click then self.click(self, button) end
                end)
                r:SetScript("OnEnter", function(self)
                    if not self.tip then return end
                    ns.TipOwner(self)
                    self.tip(GameTooltip)
                    GameTooltip:Show()
                end)
                r:SetScript("OnLeave", GameTooltip_Hide)
                UI.NameHover(r, function(self)
                    if not self.nameTip then return end
                    ns.TipOwner(self)
                    self.nameTip(GameTooltip)
                    GameTooltip:Show()
                end, r.cells[1])
                self.rows[i] = r
            end
            for j, fs in ipairs(r.cells) do
                local b = r.buttons[j]
                if b then
                    local act = type(d[j]) == "table" and d[j] or nil
                    b:SetText(act and act[1] or "")
                    b.run = act and act[2]
                    b:SetShown(act ~= nil)
                    fs:SetText("")
                else
                    fs:SetText(d[j] or "")
                end
            end
            r.stripe:SetShown(i % 2 == 0)
            r.sel:SetShown(d.on == true)
            r.click, r.tip, r.nameTip = d.click, d.tip, d.nameTip
            r:EnableMouse(d.click ~= nil or d.tip ~= nil or d.nameTip ~= nil)
            r:Show()
        end
        for i = #data + 1, #self.rows do self.rows[i]:Hide() end
        self.none:SetText(empty or "")
        self.none:SetShown(#data == 0)
        self.scroll:Fit(#data * ROW)
    end
    function t:Height(rows)
        return HEAD + 2 + math.max(1, rows) * ROW + 4
    end
    return t
end

local function historyTip(tt, g, players, key, kind)
    tt:SetText("Deathroll #" .. (g.n or "?"))
    local n = #players
    tt:AddLine(dim(kind .. " with " .. n .. " players"))
    if g.norisk then
        tt:AddLine(dim("No-risk with no gold at stake"))
    else
        local stake = g.kind == "duel" and (g.pot or 0) or math.floor((g.pot or 0) / math.max(1, n))
        tt:AddDoubleLine(dim("Stake each"), gold(stake))
        if g.kind ~= "duel" then tt:AddDoubleLine(dim("Pot"), gold(g.pot)) end
        if players[1] == key then
            tt:AddDoubleLine(dim("Winnings"), UI.Good() .. "+" .. gold(stake * (n - 1)) .. "|r")
        else
            tt:AddDoubleLine(dim("Lost"), UI.Bad() .. "-" .. gold(stake) .. "|r")
        end
    end
    tt:AddLine(" ")
    tt:AddLine("Winner " .. colorName(players[1] or "?"))
    for i = 2, n do tt:AddLine(dim(i .. ". ") .. colorName(players[i])) end
    local i, gap = 0, false
    for from, to, amount in tostring(g.owe or ""):gmatch("([^,>]+)>([^,:]+):(%d+)") do
        i = i + 1
        if from == key or to == key then
            if not gap then tt:AddLine(" ") gap = true end
            local done = g.paid and g.paid[i]
            tt:AddDoubleLine(colorName(from) .. dim(" owes ") .. colorName(to) .. " " .. gold(tonumber(amount)),
                done and (UI.Good() .. "Settled|r") or (UI.Mid() .. "Open|r"))
        end
    end
end

local function section(parent, title)
    local s = CreateFrame("Frame", nil, parent)
    s.bar = UI:SectionBar(s, title)
    s.bar:SetPoint("TOPLEFT")
    s.bar:SetPoint("TOPRIGHT")
    s.body = CreateFrame("Frame", nil, s)
    s.body:SetPoint("TOPLEFT", s.bar, "BOTTOMLEFT", 0, -2)
    s.body:SetPoint("BOTTOMRIGHT")
    return s
end

local function banner(parent)
    local b = CreateFrame("Frame", nil, parent)
    b:SetHeight(BANNER)
    b:SetPoint("TOPLEFT")
    b:SetPoint("TOPRIGHT")
    local bg = b:CreateTexture(nil, "BACKGROUND", nil, -2)
    bg:SetAllPoints()
    UI.Paint(bg, "bar")
    UI.Parchment(b, 0.1)
    local edge = b:CreateTexture(nil, "BORDER")
    edge:SetPoint("BOTTOMLEFT")
    edge:SetPoint("BOTTOMRIGHT")
    edge:SetHeight(1)
    UI.Shade(edge, "rule")
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(36, 36)
    b.icon:SetPoint("LEFT", 12, 0)
    b.icon:SetTexture(SKULL)
    b.title = UI:Text(b, "GameFontNormalHuge")
    b.title:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", 10, 2)
    UI.Accent(b.title)
    b.title:SetWordWrap(false)
    b.facts = UI:Text(b, "GameFontHighlight")
    b.facts:SetPoint("TOPLEFT", b.title, "BOTTOMLEFT", 0, -5)
    b.facts:SetWordWrap(false)
    b.facts:SetJustifyH("LEFT")
    b.buttons = {}
    function b:Actions(acts)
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
                    UI.ButtonStyle(btn, a.kind or (UI.IsDangerLabel(a[1]) and "danger" or "primary"))
                    btn:SetScript("OnClick", a[2])
                    btn:SetEnabled(a[3] ~= false)
                    btn.tipText = a.tip
                    if not btn.ghostTipped then
                        btn.ghostTipped = true
                        btn:HookScript("OnEnter", function(s)
                            if not s.tipText then return end
                            ns.TipOwner(s)
                            GameTooltip:SetText(s.tipText, 1, 1, 1)
                            GameTooltip:Show()
                        end)
                        btn:HookScript("OnLeave", GameTooltip_Hide)
                    end
                end
            end
        end
        self.count = #acts
        self:Place()
    end
    function b:Place()
        local prev
        for i = self.count or 0, 1, -1 do
            local btn = self.buttons[i]
            btn:ClearAllPoints()
            if prev then btn:SetPoint("RIGHT", prev, "LEFT", -6, 0) else btn:SetPoint("RIGHT", -10, 0) end
            prev = btn
        end
        local stop = prev and prev or self
        local point = prev and "LEFT" or "RIGHT"
        self.facts:SetPoint("RIGHT", stop, point, prev and -12 or -10, 0)
        self.title:SetPoint("RIGHT", stop, point, prev and -12 or -10, 0)
    end
    return b
end

local function newLobbyDialog(P)
    local WIDTH = 360
    local dlg = UI:Dialog("New lobby", WIDTH, 260)
    local form = UI:Panel(dlg.body, "Terms", WIDTH - 28)
    form:SetPoint("TOPLEFT")
    local opts = { kind = "pot", norisk = false, bet = 5, mult = 1000, open = 1000, check = true, announce = true }
    local where = (IsInRaid and IsInRaid() and "raid") or (IsInGroup and IsInGroup() and "party") or nil
    local kindSeg
    kindSeg = UI:Segment(nil, 180, { { "pot", "Deathpot" }, { "duel", "1v1" } }, function(v)
        opts.kind = v
        kindSeg:SetSelected(v)
        P.applyForm()
    end)
    kindSeg:SetSelected("pot")
    form:AddRow("Game", kindSeg, "Deathpot: everyone buys in to one pot|n1v1: two players and the loser pays the bet")
    local norisk = UI.Adopt(CreateFrame("CheckButton", nil, nil, "UICheckButtonTemplate"))
    norisk:SetSize(24, 24)
    form:AddRow("No-risk", norisk, "No gold changes hands|nOnly the winner is recorded")
    local bet = UI:EditBox(nil, nil, 70, true)
    bet:SetMaxLetters(5)
    bet:SetText("5")
    local betRow = form:AddRow("Buy-in", bet, "Gold each player puts in")
    local mult = UI:EditBox(nil, nil, 70, true)
    mult:SetMaxLetters(5)
    mult:SetText("1000")
    local multRow = form:AddRow("Multiplier", mult, "Gold times the multiplier is the opening roll")
    local open = UI:EditBox(nil, nil, 70, true)
    open:SetMaxLetters(6)
    open:SetText("1000")
    local openRow = form:AddRow("Opening roll", open, "The first roll is 1 to this number")
    local check = UI.Adopt(CreateFrame("CheckButton", nil, nil, "UICheckButtonTemplate"))
    check:SetSize(24, 24)
    check:SetChecked(true)
    local checkRow = form:AddRow("Trade check", check, "Off lets players away from the host buy in without a trade")
    local announce = UI.Adopt(CreateFrame("CheckButton", nil, nil, "UICheckButtonTemplate"))
    announce:SetSize(24, 24)
    announce:SetChecked(where ~= nil)
    opts.announce = where ~= nil
    local announceRow
    if where then
        announceRow = form:AddRow("Announce", announce, "Posts the lobby in " .. where .. " chat with !drjoin")
    end
    local opening = UI:Text(form, "GameFontHighlight")
    form:AddRow("Opens at", opening)
    local function usable(row, box, on)
        row:SetAlpha(on and 1 or 0.4)
        box:EnableMouse(on)
        if box.EnableKeyboard then box:EnableKeyboard(on) end
        if not on and box.ClearFocus then box:ClearFocus() end
    end
    function P.applyForm()
        opts.bet = tonumber(bet:GetText()) or 0
        opts.mult = tonumber(mult:GetText()) or 1000
        opts.open = tonumber(open:GetText()) or 1000
        usable(betRow, bet, not opts.norisk)
        usable(multRow, mult, not opts.norisk)
        usable(openRow, open, opts.norisk)
        usable(checkRow, check, opts.kind == "pot" and not opts.norisk)
        betRow.label:SetText(opts.kind == "duel" and "Bet" or "Buy-in")
        local first = opts.norisk and opts.open or math.max(2, math.floor(opts.bet) * opts.mult)
        P.firstRoll = first
        opening:SetText(first > MAX_ROLL and (UI.Hex("warn") .. "Over 1-" .. number(MAX_ROLL) .. "|r")
            or ("1-" .. number(first)))
    end
    for _, box in ipairs({ bet, mult, open }) do box:SetScript("OnTextChanged", function() P.applyForm() end) end
    norisk:SetScript("OnClick", function(self)
        opts.norisk = self:GetChecked() and true or false
        P.applyForm()
    end)
    check:SetScript("OnClick", function(self) opts.check = self:GetChecked() and true or false end)
    announce:SetScript("OnClick", function(self) opts.announce = self:GetChecked() and true or false end)
    if announceRow then announceRow.label:SetText("Announce in " .. where) end
    P.applyForm()
    UI:FitDialog(dlg, form)
    UI:DialogError(dlg, "")
    UI:DialogButton(dlg, "Open lobby", function()
        if DR():Mine() then return UI:DialogError(dlg, "Already in a lobby") end
        if not opts.norisk and opts.bet < 1 then return UI:DialogError(dlg, "Gold needed") end
        if (P.firstRoll or 0) > MAX_ROLL then return UI:DialogError(dlg, "Opening roll too high") end
        if (P.firstRoll or 0) < 2 then return UI:DialogError(dlg, "Opening roll too low") end
        local lobby = DR():Open(opts.kind, { norisk = opts.norisk, bet = math.floor(opts.bet * 10000),
            mult = opts.mult, open = opts.open, announce = opts.announce,
            tradeCheck = not (opts.kind == "pot" and not opts.norisk and not opts.check) })
        if lobby then
            UI:CloseDialog()
            P.pick = lobby.id
            refreshAll()
        end
    end)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
    P.dialog = dlg
    return dlg
end

local function newPanel(parent, compact)
    local P = { tab = "lobbies", pick = nil, cards = {}, compact = compact, sortBy = "net" }
    panels[#panels + 1] = P
    local fold = not compact
    local edge = fold and STRIP or 0

    P.left = CreateFrame("Frame", nil, parent)
    P.left:SetPoint("TOPLEFT", 4, -4)
    P.left:SetPoint("BOTTOMLEFT", 4, 4)
    P.left:SetWidth(compact and 196 or LIST_WIDTH)
    well(P.left)
    P.listBar = UI:SectionBar(P.left, "Lobbies")
    P.listBar:SetPoint("TOPLEFT")
    P.listBar:SetPoint("TOPRIGHT", -edge, 0)
    P.newButton = UI:Button(P.left, "New lobby", 120, function() newLobbyDialog(P) end)
    P.newButton:SetPoint("TOPLEFT", P.listBar, "BOTTOMLEFT", 8, -8)
    P.newButton:SetPoint("RIGHT", -(edge + 8), 0)
    tip(P.newButton, "New lobby", "A Deathpot or a 1v1|nFor gold or no-risk")
    P.list = UI:Scroll(P.left, LIST_WIDTH)
    P.list:SetPoint("TOPLEFT", P.listBar, "BOTTOMLEFT", 0, -38)
    P.list:SetPoint("BOTTOMRIGHT", -edge, 0)
    UI.UnderBar(P.list, 16)
    P.list.none = UI:Text(P.list.content, "GameFontDisable", "No lobbies open")
    P.list.none:SetPoint("TOPLEFT", 8, -6)
    P.ranking = newTable(P.left, { { label = "#", width = 30 }, { label = "Name" },
        { label = "W-L", width = 46, justify = "RIGHT" }, { label = "Net", width = 56, justify = "RIGHT" } })
    P.ranking:SetPoint("TOPLEFT", P.listBar, "BOTTOMLEFT", 0, -2)
    P.ranking:SetPoint("BOTTOMRIGHT", -edge, 0)
    P.ranking:Hide()
    if fold then
        P.fold = UI:FoldColumn(P.left, { key = "games.lobbies", label = "Lobbies", width = UI.GamesDrawerWidth,
            resizable = true, fit = false, min = 130, max = 360, hide = { P.listBar },
            onChange = function(_, folded)
                if P.Refresh and P.folded ~= folded then
                    P.folded = folded
                    P:Refresh()
                end
            end })
        P.folded = P.fold.folded
        UI.gameDrawers[#UI.gameDrawers + 1] = P.fold
    end

    P.right = CreateFrame("Frame", nil, parent)
    P.right:SetPoint("TOPLEFT", P.left, "TOPRIGHT", COL_GAP, 0)
    P.right:SetPoint("BOTTOMRIGHT", -4, 4)

    local lv = CreateFrame("Frame", nil, P.right)
    lv:SetAllPoints()
    P.lv = lv
    lv.banner = banner(lv)
    lv.round = section(lv, "Round")
    lv.round.text = UI:Text(lv.round.body, "GameFontNormalLarge")
    lv.round.text:SetPoint("TOPLEFT", 12, -10)
    lv.round.text:SetWordWrap(false)
    lv.round.sub = UI:Text(lv.round.body, "GameFontHighlightSmall")
    lv.round.sub:SetPoint("TOPLEFT", lv.round.text, "BOTTOMLEFT", 0, -4)
    lv.round.sub:SetWordWrap(false)
    lv.round.roll = UI:Button(lv.round.body, "Roll", 110)
    lv.round.roll:SetHeight(28)
    lv.round.roll:SetPoint("RIGHT", -10, 0)
    lv.round.text:SetPoint("RIGHT", lv.round.roll, "LEFT", -10, 0)
    lv.round.sub:SetPoint("RIGHT", lv.round.roll, "LEFT", -10, 0)
    well(lv.round.body)
    lv.players = section(lv, "Players")
    well(lv.players.body)
    lv.seats = newTable(lv.players.body, { { label = "Name" }, { label = "Stake", width = 70, justify = "RIGHT" },
        { label = "Status", width = 84, justify = "RIGHT" } })
    lv.seats:SetPoint("TOPLEFT")
    lv.seats:SetPoint("TOPRIGHT")
    lv.watchers = UI:Text(lv.players.body, "GameFontDisableSmall")
    lv.watchers:SetPoint("TOPLEFT", lv.seats, "BOTTOMLEFT", 8, -4)
    lv.watchers:SetPoint("RIGHT", -8, 0)
    lv.watchers:SetWordWrap(false)
    lv.watchers:SetJustifyH("LEFT")
    lv.terms = section(lv, "Terms")
    well(lv.terms.body)
    if lv.terms.body.SetClipsChildren then lv.terms.body:SetClipsChildren(true) end
    lv.termRows = {}
    for i = 1, 8 do
        local r = CreateFrame("Frame", nil, lv.terms.body)
        r:SetHeight(ROW)
        r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW - 2)
        r:SetPoint("RIGHT")
        r.stripe = r:CreateTexture(nil, "BACKGROUND")
        r.stripe:SetAllPoints()
        UI.Shade(r.stripe, "stripe")
        r.stripe:SetShown(i % 2 == 0)
        r.label = UI:Text(r, "GameFontNormal")
        r.label:SetPoint("LEFT", 10, 0)
        r.value = UI:Text(r, "GameFontHighlight")
        r.value:SetPoint("RIGHT", -10, 0)
        r.value:SetPoint("LEFT", r.label, "RIGHT", 10, 0)
        r.value:SetJustifyH("RIGHT")
        r.value:SetWordWrap(false)
        lv.termRows[i] = r
    end
    lv.rolls = section(lv, "Rolls")
    lv.rollList = newTable(lv.rolls.body, { { label = "Round", width = 54 }, { label = "Player" },
        { label = "Range", width = 80, justify = "RIGHT" }, { label = "Roll", width = 62, justify = "RIGHT" } })
    lv.rollList:SetAllPoints()

    local rv = CreateFrame("Frame", nil, P.right)
    rv:SetAllPoints()
    P.rv = rv
    rv.banner = banner(rv)
    rv.record = section(rv, "Record")
    well(rv.record.body)
    rv.tiles = {}
    local TILES = { { "games", "Games" }, { "wins", "Wins" }, { "losses", "Losses" }, { "net", "Net" },
        { "won", "Gold won" }, { "lost", "Gold lost" }, { "best", "Biggest win" }, { "debt", "Owes" } }
    for i, t in ipairs(TILES) do
        local tile = CreateFrame("Frame", nil, rv.record.body)
        tile.key = t[1]
        tile.value = UI:Text(tile, "GameFontHighlightLarge")
        tile.value:SetPoint("TOPLEFT", 10, -6)
        tile.label = UI:Text(tile, "GameFontDisableSmall", t[2])
        tile.label:SetPoint("TOPLEFT", tile.value, "BOTTOMLEFT", 0, -3)
        rv.tiles[i] = tile
    end
    rv.debts = section(rv, "Open debts")
    rv.debtList = newTable(rv.debts.body, { { label = "Debt" }, { label = "Game", width = 54 },
        { label = "Amount", width = 70, justify = "RIGHT" }, { label = "", width = 100, button = true } })
    rv.debtList:SetAllPoints()
    rv.games = section(rv, "Lobby history")
    rv.gameList = newTable(rv.games.body, { { label = "When", width = 112 }, { label = "Lobby" },
        { label = "Stake", width = 70, justify = "RIGHT" }, { label = "Result", width = 60, justify = "RIGHT" } })
    rv.gameList:SetAllPoints()

    function P:Layout()
        local w = self.right:GetWidth() or 0
        if w <= 0 then return end
        local narrow = compact or w < 560
        local lvb = lv.banner
        for _, s in ipairs({ lv.round, lv.players, lv.terms, lv.rolls }) do s:ClearAllPoints() end
        lvb:Place()
        rv.banner:Place()
        local seats = #(self.lobby and self.lobby.seats or {})
        local stacked = w < 520
        local left = stacked and w or math.floor((w - SIDE_GAP) * 0.55)
        lv.round:SetPoint("TOPLEFT", lvb, "BOTTOMLEFT", 0, -GAP)
        lv.round:SetSize(left, ROUND)
        local room = (lv:GetHeight() or 0) - lvb:GetHeight() - ROUND - 3 * GAP - BAR - 2
        local want = lv.seats:Height(seats) + 24
        local minTerms = BAR + 2 + 3 * ROW + 6
        local cap = stacked and (room - BAR - 2 - HEAD - 3 * ROW - GAP) or (room - minTerms - GAP)
        local h = math.max(HEAD + 2 + 2 * ROW + 24, math.min(want, cap))
        local showTerms = not stacked and room - h - GAP >= minTerms
        lv.seats:SetHeight(h - 24)
        lv.players:SetPoint("TOPLEFT", lv.round, "BOTTOMLEFT", 0, -GAP)
        lv.players:SetSize(left, BAR + 2 + h)
        if stacked or not showTerms then
            lv.terms:Hide()
            if stacked then
                lv.rolls:SetPoint("TOPLEFT", lv.players, "BOTTOMLEFT", 0, -GAP)
            else
                lv.rolls:SetPoint("TOPLEFT", lvb, "BOTTOMLEFT", left + SIDE_GAP, -GAP)
            end
        else
            lv.terms:Show()
            lv.terms:SetPoint("TOPLEFT", lv.players, "BOTTOMLEFT", 0, -GAP)
            lv.terms:SetPoint("BOTTOMLEFT", lv, "BOTTOMLEFT")
            lv.terms:SetWidth(left)
            lv.rolls:SetPoint("TOPLEFT", lvb, "BOTTOMLEFT", left + SIDE_GAP, -GAP)
        end
        lv.rolls:SetPoint("BOTTOMRIGHT")
        local cols = w >= 580 and 8 or 4
        local tw = math.floor(w / cols)
        for i, tile in ipairs(rv.tiles) do
            local row, col = math.floor((i - 1) / cols), (i - 1) % cols
            tile:ClearAllPoints()
            tile:SetPoint("TOPLEFT", col * tw, -row * 42 - 2)
            tile:SetSize(tw, 42)
        end
        local rows = math.ceil(#rv.tiles / cols)
        rv.record:ClearAllPoints()
        rv.record:SetPoint("TOPLEFT", rv.banner, "BOTTOMLEFT", 0, -GAP)
        rv.record:SetPoint("RIGHT")
        rv.record:SetHeight(BAR + 2 + rows * 42 + 6)
        local debts = self.debtCount or 0
        rv.debts:ClearAllPoints()
        rv.games:ClearAllPoints()
        rv.debts:SetPoint("TOPLEFT", rv.record, "BOTTOMLEFT", 0, -GAP)
        if w >= SPLIT then
            local dw = math.max(DEBT_WIDTH, math.floor((w - SIDE_GAP) * 0.42))
            rv.debts:SetWidth(dw)
            rv.debts:SetPoint("BOTTOMLEFT", rv, "BOTTOMLEFT")
            rv.games:SetPoint("TOPLEFT", rv.debts, "TOPRIGHT", SIDE_GAP, 0)
        else
            rv.debts:SetPoint("RIGHT")
            rv.debts:SetHeight(BAR + 2 + rv.debtList:Height(math.min(narrow and 2 or 4, debts)))
            rv.games:SetPoint("TOPLEFT", rv.debts, "BOTTOMLEFT", 0, -GAP)
        end
        rv.games:SetPoint("BOTTOMRIGHT")
    end
    P.right:SetScript("OnSizeChanged", function() P:Layout() end)

    function P:Matches(lobby)
        local q = self.query or ""
        if q == "" then return true end
        for _, k in ipairs(lobby.seats) do
            if nameOf(k):lower():find(q, 1, true) then return true end
        end
        return nameOf(lobby.host):lower():find(q, 1, true) ~= nil
    end

    function P:Refresh()
        if not parent:IsVisible() then return end
        local board = self.tab == "board"
        self.listBar.title:SetText(board and "Ranking" or "Lobbies")
        local folded = self.fold and self.fold.folded
        self.list:SetShown(not board and not folded)
        self.newButton:SetShown(not board and not folded)
        self.ranking:SetShown(board and not folded)
        if board then
            self.lv:Hide()
            self.lobby = nil
            return self:FillBoard()
        end
        local lobbies = {}
        for _, lobby in ipairs(DR():List()) do
            if lobby.state ~= "closed" and self:Matches(lobby) then lobbies[#lobbies + 1] = lobby end
        end
        local lobby = DR().lobbies[self.pick or ""]
        if not lobby or lobby.state == "closed" then
            local mine = DR():Mine()
            lobby = mine or lobbies[1]
            self.pick = lobby and lobby.id
        end
        self.lobby = lobby
        self:FillCards(lobbies)
        self.listBar.right:SetText(#lobbies > 0 and tostring(#lobbies) or "")
        self.lv:SetShown(lobby ~= nil)
        self.rv:SetShown(lobby == nil)
        if lobby then
            self:FillLobby(lobby)
        else
            self:FillRecord(me(), true)
        end
        self:Layout()
    end
    function P:Shown() return parent:IsVisible() end

    function P:FillCards(lobbies)
        local y = 4
        for i, lobby in ipairs(lobbies) do
            local c = self.cards[i]
            if not c then
                c = CreateFrame("Button", nil, self.list.content)
                c:SetHeight(CARD_HEIGHT)
                UI.Card(c)
                c.sel = c:CreateTexture(nil, "BACKGROUND", nil, -6)
                c.sel:SetAllPoints()
                UI.Shade(c.sel, "selected")
                c.hl = c:CreateTexture(nil, "HIGHLIGHT")
                c.hl:SetAllPoints()
                UI.Shade(c.hl, "hover")
                c.num = UI:Text(c, "GameFontNormalHuge")
                c.num:SetPoint("TOPLEFT", 8, -8)
                UI.Accent(c.num)
                c.state = UI:Text(c, "GameFontHighlightSmall")
                c.state:SetPoint("TOPRIGHT", -8, -10)
                c.kind = UI:Text(c, "GameFontNormal")
                c.kind:SetPoint("LEFT", c.num, "RIGHT", 6, 0)
                c.kind:SetPoint("RIGHT", c.state, "LEFT", -6, 0)
                c.host = UI:Text(c, "GameFontHighlightSmall")
                c.host:SetPoint("TOPLEFT", 8, -36)
                c.host:SetPoint("RIGHT", -8, 0)
                c.stake = UI:Text(c, "GameFontNormalSmall")
                c.stake:SetPoint("TOPLEFT", 8, -52)
                c.stake:SetPoint("RIGHT", -8, 0)
                c.who = UI:Text(c, "GameFontHighlightSmall")
                c.who:SetPoint("TOPLEFT", 8, -68)
                c.who:SetPoint("RIGHT", -8, 0)
                c.foot = UI:Text(c, "GameFontDisableSmall")
                c.foot:SetPoint("BOTTOMLEFT", 8, 8)
                c.tag = UI:Text(c, "GameFontNormalSmall")
                c.tag:SetPoint("BOTTOMRIGHT", -8, 8)
                c.foot:SetPoint("RIGHT", c.tag, "LEFT", -6, 0)
                for _, fs in ipairs({ c.kind, c.host, c.stake, c.who, c.foot }) do
                    fs:SetWordWrap(false)
                    fs:SetJustifyH("LEFT")
                end
                c:SetScript("OnClick", function(btn)
                    self.pick = btn.id
                    refreshAll()
                end)
                self.cards[i] = c
            end
            c.id = lobby.id
            c:ClearAllPoints()
            c:SetPoint("TOPLEFT", 6, -y)
            c:SetPoint("RIGHT", -6, 0)
            y = y + CARD_HEIGHT + 6
            c.num:SetText("#" .. lobby.n)
            c.kind:SetText(DR().KindText(lobby))
            c.state:SetText(stateText(lobby))
            c.host:SetText(dim("Host ") .. colorName(lobby.host))
            c.stake:SetText(stakeText(lobby))
            local names = {}
            for _, k in ipairs(lobby.seats) do
                if k ~= lobby.host then names[#names + 1] = colorName(k) end
            end
            c.who:SetText(#names > 0 and people(names) or dim("Waiting for players"))
            local watching = count(lobby.watchers)
            c.foot:SetText(#lobby.seats .. " seated" .. (watching > 0 and (" and " .. watching .. " watching") or ""))
            local mine = DR()._seated(lobby, me())
            c.tag:SetText(mine and "Playing" or ((lobby.watchers or {})[me()] and dim("Watching") or ""))
            c.sel:SetShown(self.pick == lobby.id)
            c:Show()
        end
        for i = #lobbies + 1, #self.cards do self.cards[i]:Hide() end
        self.list.none:SetShown(#lobbies == 0)
        self.list:Fit(y)
    end

    function P:Actions(lobby)
        local D = DR()
        local acts = {}
        local host = lobby.host == me()
        local seated = D._seated(lobby, me())
        if host then
            if lobby.state == "open" then
                acts[#acts + 1] = { "Start", function() D:Start(lobby.id) end, D._ready(lobby),
                    tip = D._ready(lobby) and "First roll goes to " .. nameOf(lobby.seats[1])
                        or (lobby.kind == "pot" and not lobby.norisk and "Every player buys in first"
                        or "Two players needed") }
                if lobby.kind ~= "duel" then
                    acts[#acts + 1] = { lobby.locked and "Unlock" or "Lock", function() D:Lock(lobby.id) end,
                        tip = lobby.locked and "Open to new players" or "No new players" }
                end
            elseif lobby.state == "done" then
                acts[#acts + 1] = { "Play again", function() D:Again(lobby.id) end }
            end
            acts[#acts + 1] = { "Close", function()
                UI:Confirm("Close lobby", "Close Deathroll #" .. lobby.n ..
                    "?|nPlayers who bought in are owed their gold back.", "Close lobby",
                    function() D:Close(lobby.id) end)
            end, kind = "danger" }
        elseif lobby.state == "open" and not seated then
            local busy = D:Mine()
            acts[#acts + 1] = { "Join", function() D:Join(lobby) end, busy == nil and not lobby.locked,
                tip = lobby.locked and "Locked" or (busy and ("Playing in #" .. busy.n)) or nil }
        elseif lobby.state == "open" and seated and not (lobby.paid or {})[me()] then
            acts[#acts + 1] = { "Leave", function() D:Leave(lobby) end }
        end
        return acts
    end

    function P:FillLobby(lobby)
        local D = DR()
        local host = lobby.host == me()
        local b = lv.banner
        b.title:SetText("Deathroll #" .. lobby.n)
        b.facts:SetText(stateText(lobby))
        b:Actions(self:Actions(lobby))
        local terms = {}
        if lobby.state == "done" then
            for _, d in ipairs(D._debts(lobby)) do
                terms[#terms + 1] = { "Payout", nameOf(d.from) .. " pays " .. colorName(d.to) .. " " .. gold(d.amount) }
            end
        end
        terms[#terms + 1] = { "Game", D.KindText(lobby) }
        terms[#terms + 1] = { "Host", colorName(lobby.host) }
        if not lobby.norisk then
            terms[#terms + 1] = { lobby.kind == "duel" and "Bet" or "Buy-in", gold(lobby.bet) }
        end
        if lobby.kind == "pot" and not lobby.norisk then terms[#terms + 1] = { "Pot", gold(D._pot(lobby)) } end
        terms[#terms + 1] = { "Opening roll", "1-" .. number(lobby.open) }
        if lobby.kind == "pot" and not lobby.norisk then
            terms[#terms + 1] = { "Trade check", lobby.tradeCheck and "On" or (UI.Hex("warn") .. "Off|r") }
        end
        terms[#terms + 1] = { "Joining", lobby.locked and "Locked" or ("Open with !drjoin " .. lobby.n) }
        for i, r in ipairs(lv.termRows) do
            local t = terms[i]
            r:SetShown(t ~= nil)
            if t then
                r.label:SetText(t[1])
                r.value:SetText(t[2])
            end
        end
        self.termCount = math.min(#terms, #lv.termRows)

        local current = D._current(lobby)
        local r = lv.round
        r.roll:Hide()
        local away = D.HostAway(lobby)
        if away then
            r.bar.title:SetText("Paused")
            r.bar.right:SetText("")
            r.text:SetText(UI.Hex("warn") .. "Host away|r")
            r.sub:SetText(dim("Cancels in " .. math.floor(away / 60) .. ":" .. string.format("%02d", away % 60)))
        elseif lobby.state == "playing" then
            r.bar.title:SetText("Turn")
            r.bar.right:SetText(#(lobby.alive or {}) .. " left")
            if current == me() then
                r.text:SetText("Roll 1-" .. number(lobby.max))
                r.sub:SetText("Rolls through the game's /roll")
                r.roll:SetText("Roll")
                r.roll:SetScript("OnClick", function() D:Roll(lobby) end)
                r.roll:Show()
            else
                r.text:SetText(colorName(current) .. " rolls 1-" .. number(lobby.max))
                r.sub:SetText(dim("Waiting on the roll"))
            end
        elseif lobby.state == "done" then
            r.bar.title:SetText("Result")
            r.bar.right:SetText("")
            r.text:SetText("Won by " .. colorName(lobby.winner))
            local pays = {}
            for _, d in ipairs(D._debts(lobby)) do
                pays[#pays + 1] = nameOf(d.from) .. " pays " .. nameOf(d.to) .. " " .. gold(d.amount)
            end
            r.sub:SetText(#pays == 1 and pays[1] or (#pays > 1 and (#pays .. " payouts under Terms"))
                or dim(lobby.norisk and "No gold" or "Nothing owed"))
        else
            r.bar.title:SetText("Turn")
            r.bar.right:SetText("")
            local ready = D._ready(lobby)
            local short = #lobby.seats < 2 and "Waiting for players" or "Waiting for buy-ins"
            r.text:SetText(ready and "Ready to start" or short)
            if lobby.kind == "pot" and not lobby.norisk then
                local paid = count(lobby.paid)
                r.sub:SetText(host and (paid .. " of " .. #lobby.seats .. " bought in") or
                    ("Trade " .. gold(lobby.bet) .. " to " .. nameOf(lobby.host) .. " to buy in"))
            elseif lobby.kind == "duel" then
                r.sub:SetText(#lobby.seats .. " of 2 seats taken")
            else
                r.sub:SetText(host and "Start when ready" or "The host starts the game")
            end
        end

        local alive = {}
        for _, k in ipairs(lobby.alive or {}) do alive[k] = true end
        local rows = {}
        for _, key in ipairs(lobby.seats) do
            local s
            if lobby.state == "playing" or lobby.state == "done" then
                s = lobby.winner == key and (UI.Good() .. "Won|r") or (alive[key] and "In" or dim("Out"))
                if current == key then s = UI.Hex("gold") .. "Rolling|r" end
            elseif lobby.kind == "pot" and not lobby.norisk then
                s = (lobby.paid or {})[key] and (UI.Good() .. "Bought in|r") or
                    ((lobby.trading or {})[key] and UI.Mid() .. "Trading|r" or dim("Not in yet"))
            else
                s = "Seated"
            end
            local stake = lobby.norisk and dim("None") or (lobby.kind == "duel" and gold(lobby.bet)
                or ((lobby.paid or {})[key] and gold(lobby.paid[key]) or dim("0g")))
            local row = { colorName(key) .. (key == lobby.host and (" " .. dim("host")) or ""), stake, s,
                on = current == key }
            if host and key ~= lobby.host and (lobby.state == "open" or lobby.state == "playing") then
                row.click = function(btn, button)
                    if button ~= "RightButton" then return end
                    local items = { { nameOf(key), nil, title = true } }
                    local paid = (lobby.paid or {})[key]
                    if lobby.state == "open" and lobby.kind == "pot" and not lobby.norisk and not paid then
                        items[#items + 1] = { "Mark in", function() D:MarkPaid(lobby.id, key) end }
                    end
                    items[#items + 1] = { "Remove", function()
                        UI:Confirm("Remove player", "Remove " .. nameOf(key) .. " from the lobby?" ..
                            (paid and "|nTheir buy-in is owed back." or ""),
                            "Remove", function() D:Remove(lobby.id, key) end)
                    end }
                    UI:Menu(btn, items)
                end
                row.nameTip = function(tt)
                    tt:SetText(nameOf(key), 1, 1, 1)
                    tt:AddLine("Right-click to mark in or remove", nil, nil, nil, true)
                end
            end
            rows[#rows + 1] = row
        end
        lv.seats:Fill(rows, "Nobody seated")
        lv.players.bar.right:SetText(#lobby.seats .. (lobby.kind == "duel" and " of 2" or " seated"))
        local watching = {}
        for k in pairs(lobby.watchers or {}) do
            if not D._seated(lobby, k) then watching[#watching + 1] = colorName(k) end
        end
        table.sort(watching)
        lv.watchers:SetText(#watching > 0 and (dim("Watching: ") .. people(watching))
            or dim("Nobody watching"))
        lv.watchers:SetPoint("TOPLEFT", lv.seats, "BOTTOMLEFT", 8, -4)

        local rolls = lobby.rolls or {}
        local list = {}
        for i = #rolls, 1, -1 do
            local roll = rolls[i]
            local out = roll.roll == 1
            list[#list + 1] = { dim(roll.round or "?"), colorName(roll.key), dim("1-" .. number(roll.max)),
                out and (UI.Bad() .. "1|r") or number(roll.roll) }
        end
        lv.rollList:Fill(list, lobby.state == "open" and "Rolls show here once the game starts" or "No rolls yet")
        lv.rolls.bar.right:SetText(#rolls > 0 and (#rolls .. " rolls") or "")
    end

    function P:Standings()
        local list = DR()._standings(DR():Games())
        local field = self.sortBy == "wins" and "wins" or (self.sortBy == "won" and "won" or "net")
        table.sort(list, function(a, b)
            if a[field] ~= b[field] then return a[field] > b[field] end
            return a.key < b.key
        end)
        return list, field
    end

    function P:FillBoard()
        local list, field = self:Standings()
        local q = self.query or ""
        local shown = {}
        for i, r in ipairs(list) do
            if q == "" or nameOf(r.key):lower():find(q, 1, true) then shown[#shown + 1] = { i, r } end
        end
        local pick = self.boardPick or me()
        local rows = {}
        for _, item in ipairs(shown) do
            local i, r = item[1], item[2]
            rows[#rows + 1] = { dim("#" .. i), UI.BoardName(r.key, colorName(r.key)),
                r.wins .. "-" .. (r.games - r.wins),
                field == "wins" and tostring(r.wins) or gold(r[field]), on = r.key == pick,
                click = function()
                    self.boardPick = r.key
                    refreshAll()
                end }
        end
        self.ranking.labels[4]:SetText(field == "wins" and "Wins" or (field == "won" and "Won" or "Net"))
        self.ranking:Fill(rows, q ~= "" and "Nobody found" or "No games yet")
        self.listBar.right:SetText(#list > 0 and tostring(#list) or "")
        self.rv:Show()
        self:FillRecord(pick, false)
        self:Layout()
    end

    function P:FillRecord(key, home)
        local list = self:Standings()
        local rec, place
        for i, r in ipairs(list) do
            if r.key == key then rec, place = r, i end
        end
        local b = rv.banner
        b:Actions({})
        if home then
            b.title:SetText("Deathroll")
            local inGroup = IsInGroup and IsInGroup()
            b.facts:SetText(inGroup and "No lobby open in the group" or "Play in a party or raid")
        else
            b.title:SetText(colorName(key))
            b.facts:SetText(rec and ("Rank " .. place .. " of " .. #list) or "No games yet")
        end
        rv.record.bar.title:SetText(home and "Own record" or "Record")
        rv.record.bar.right:SetText(home and place and ("Rank " .. place .. " of " .. #list) or "")
        local values = rec and { games = rec.games, wins = rec.wins, losses = rec.games - rec.wins,
            net = rec.net, won = rec.won, lost = rec.lost, best = rec.best } or {}
        local owed = 0
        local debts = {}
        for _, d in ipairs(DR():Debts()) do
            if d.from == key or d.to == key then
                if d.from == key then owed = owed + (d.amount or 0) end
                local row = { colorName(d.from) .. dim(" owes ") .. colorName(d.to),
                    dim("#" .. (d.game.n or "?")), gold(d.amount) }
                if d.to == me() and IsInGuild and IsInGuild() then
                    row[4] = { "Mark settled", function() UI.Write("dr.paid", { id = d.game.id, i = d.index }) end }
                    row.tip = function(tt)
                        tt:SetText("Owed by " .. nameOf(d.from), 1, 1, 1)
                        tt:AddLine("Settles itself when " .. nameOf(d.from) .. " trades the gold. Paid by mail? "
                            .. "Mark it settled.", nil, nil, nil, true)
                    end
                elseif d.from == me() then
                    row.tip = function(tt)
                        tt:SetText("Owed to " .. nameOf(d.to), 1, 1, 1)
                        tt:AddLine("Trade the gold to settle it.", nil, nil, nil, true)
                    end
                end
                debts[#debts + 1] = row
            end
        end
        values.debt = owed
        for _, tile in ipairs(rv.tiles) do
            local v = values[tile.key] or 0
            local text
            if tile.key == "games" or tile.key == "wins" or tile.key == "losses" then
                text = tostring(v)
            elseif tile.key == "net" then
                text = (v > 0 and UI.Good() or (v < 0 and UI.Bad() or "")) .. gold(v) .. (v ~= 0 and "|r" or "")
            else
                text = gold(v)
            end
            tile.value:SetText(text)
        end
        self.debtCount = #debts
        rv.debtList:Fill(debts, "None")
        rv.debts.bar.right:SetText(#debts > 0 and tostring(#debts) or "")
        local games = {}
        for _, g in ipairs(DR():Games()) do
            local players = {}
            for k in tostring(g.players or ""):gmatch("[^,]+") do players[#players + 1] = k end
            local inIt
            for _, k in ipairs(players) do
                if k == key then inIt = true end
            end
            if inIt then
                local won = players[1] == key
                local result = won and (UI.Good() .. "Win|r") or (UI.Bad() .. "Loss|r")
                local when = g.at and ns.Ledger and ns.Ledger._civil and UI.LogTime(g.at) or ""
                local kind = g.kind == "duel" and "1v1" or "Deathpot"
                games[#games + 1] = { dim(when), "#" .. (g.n or "?") .. " " .. kind,
                    g.norisk and dim("No-risk") or gold(g.pot), result,
                    tip = function(tt) historyTip(tt, g, players, key, kind) end }
            end
        end
        rv.gameList:Fill(games, "No games yet")
        rv.games.bar.right:SetText(#games > 0 and tostring(#games) or "")
    end

    return P
end

refreshAll = function()
    local watch
    for _, P in ipairs(panels) do
        P:Refresh()
        if not watch and P:Shown() and P.tab ~= "board" then watch = P.lobby end
    end
    DR():Watch(watch)
end

local function addTabs(P, holder)
    local seg = UI:Segment(holder, 180, { { "lobbies", "Lobbies" }, { "board", "Leaderboard" } }, function(v)
        P.tab = v
        P.tabSeg:SetSelected(v)
        P.sortPick:SetShown(v == "board")
        refreshAll()
    end)
    seg:SetSelected("lobbies")
    P.tabSeg = seg
    P.sortPick = UI:Dropdown(holder, 110, function()
        return { { "net", "Net gold" }, { "won", "Gold won" }, { "wins", "Games won" } }
    end, function(v)
        P.sortBy = v
        P:Refresh()
    end)
    P.sortPick:SetValue("net")
    P.sortPick:SetPoint("LEFT", seg, "RIGHT", 8, 0)
    P.sortPick:Hide()
    return seg
end

local GAMES_WIDTH = 160
UI.gameDrawers = UI.gameDrawers or {}

function UI.GamesDrawerWidth()
    return UI.gamesWidth or GAMES_WIDTH
end
local GAME_ROW = 40
local GAMES = {
    { key = "deathroll", label = "Deathroll", icon = SKULL },
    { key = "poker", label = "Poker", suit = "s" },
    { key = "mines", label = "Minesweeper", icon = "Interface\\AddOns\\GHOST\\Media\\Mines\\Flag" },
    { key = "solitaire", label = "Solitaire", suit = "h" },
    { key = "freecell", label = "FreeCell", suit = "d" },
    { key = "words", label = "Daily Word", icon = "Interface\\Icons\\INV_Misc_Book_09" },
    { key = "crypt", label = "Cryptfall", icon = "Interface\\AddOns\\GHOST\\Media\\Crypt\\Stone5" },
    { key = "pinball", label = "Pinball", icon = "Interface\\AddOns\\GHOST\\Media\\Pinball\\Ball" },
    { key = "sudoku", label = "Sudoku", icon = "Interface\\AddOns\\GHOST\\Media\\Sudoku" },
}

function UI.GameIcon(texture, key)
    for _, g in ipairs(GAMES) do
        if g.key == key then
            if g.suit then UI.SuitArt(texture, g.suit, true) else texture:SetTexture(g.icon) end
        end
    end
end

local function gameNote(key)
    if key == "deathroll" then
        local n = 0
        for _, lobby in ipairs(DR() and DR():List() or {}) do
            if lobby.state ~= "closed" then n = n + 1 end
        end
        return n == 1 and "1 lobby open" or (n == 0 and "No lobbies open" or (n .. " lobbies open"))
    end
    if key == "words" then
        local t = ns.Words:Today()
        if t.done then return t.done <= ns.Words.TRIES and "Solved today" or "Missed today" end
        return #t.tries > 0 and (#t.tries .. " of " .. ns.Words.TRIES .. " tries") or "New word today"
    end
    if key == "crypt" then
        local g = ns.Crypt:Game()
        return g.state == "paused" and ("Paused at " .. ns.Crypt.Format(g.score)) or "Single player"
    end
    if key == "mines" or key == "solitaire" or key == "freecell" or key == "pinball"
        or key == "sudoku" then return "Single player" end
    local n = ns.Poker and #ns.Poker:List() or 0
    return n == 1 and "1 table open" or (n == 0 and "No tables open" or (n .. " tables open"))
end

local function gamesColumn(container, pick)
    local col = CreateFrame("Frame", nil, container)
    col:SetPoint("TOPLEFT", 4, -4)
    col:SetPoint("BOTTOMLEFT", 4, 4)
    col:SetWidth(GAMES_WIDTH)
    well(col)
    local body = CreateFrame("Frame", nil, col)
    body:SetPoint("TOPLEFT")
    body:SetPoint("BOTTOMRIGHT", -STRIP, 0)
    local bar = UI:SectionBar(body, "Games")
    bar:SetPoint("TOPLEFT")
    bar:SetPoint("TOPRIGHT")
    col.rows = {}
    for i, g in ipairs(GAMES) do
        local r = CreateFrame("Button", nil, body)
        r:SetHeight(GAME_ROW)
        r:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -2 - (i - 1) * GAME_ROW)
        r:SetPoint("RIGHT")
        r.sel = r:CreateTexture(nil, "BACKGROUND")
        r.sel:SetAllPoints()
        UI.Shade(r.sel, "selected")
        r.hl = r:CreateTexture(nil, "HIGHLIGHT")
        r.hl:SetAllPoints()
        UI.Shade(r.hl, "hover")
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(24, 24)
        r.icon:SetPoint("LEFT", 8, 0)
        UI.GameIcon(r.icon, g.key)
        r.name = UI:Text(r, "GameFontNormal", g.label)
        r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, 1)
        r.name:SetPoint("RIGHT", -4, 0)
        r.name:SetWordWrap(false)
        r.note = UI:Text(r, "GameFontDisableSmall")
        r.note:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -3)
        r.note:SetPoint("RIGHT", -4, 0)
        r.note:SetWordWrap(false)
        r.key = g.key
        r:SetScript("OnClick", function() pick(g.key) end)
        col.rows[i] = r
    end
    function col:Mark(current)
        local y = 0
        for _, r in ipairs(self.rows) do
            local on = not ns.Ledger or not ns.Ledger.GameOn or ns.Ledger:GameOn(r.key)
            r:SetShown(on)
            if on then
                r:ClearAllPoints()
                r:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -2 - y * GAME_ROW)
                r:SetPoint("RIGHT")
                y = y + 1
            end
            r.sel:SetShown(r.key == current)
            r.note:SetText(gameNote(r.key))
            if r.key == current then UI.Accent(r.name) else UI.Tint(r.name, "body") end
        end
    end
    col.fold = UI:FoldColumn(col, { key = "games.list", label = "Games", width = GAMES_WIDTH, resizable = true,
        min = 130, max = 260, hide = { body }, onChange = function(w, folded)
            if folded then return end
            UI.gamesWidth = w
            for _, c in ipairs(UI.gameDrawers) do
                if not c.folded and c.column:GetWidth() ~= c:Width() then c:Apply() end
            end
        end })
    UI.gamesWidth = col:GetWidth()
    return col
end

local function build(container)
    local drArea = CreateFrame("Frame", nil, container)
    local drBar = CreateFrame("Frame", nil, container.toolbar)
    drBar:SetAllPoints()
    local pkArea = CreateFrame("Frame", nil, container)
    local pkBar = CreateFrame("Frame", nil, container.toolbar)
    pkBar:SetAllPoints()
    local solo = {}
    for _, key in ipairs({ "mines", "solitaire", "freecell", "words", "crypt", "pinball", "sudoku" }) do
        solo[key] = { area = CreateFrame("Frame", nil, container), bar = CreateFrame("Frame", nil, container.toolbar) }
        solo[key].bar:SetAllPoints()
    end
    local col
    local function pick(v)
        container.game = v
        ns.char = ns.char or {}
        ns.char.game = v
        drArea:SetShown(v == "deathroll")
        drBar:SetShown(v == "deathroll")
        pkArea:SetShown(v == "poker")
        pkBar:SetShown(v == "poker")
        for key, s in pairs(solo) do
            s.area:SetShown(v == key)
            s.bar:SetShown(v == key)
        end
        col:Mark(v)
        refreshAll()
    end
    col = gamesColumn(container, function(v)
        pick(v)
        if v == "words" and UI.wordsPage then UI.wordsPage:Focus() end
        if v == "sudoku" and UI.sudokuPage then UI.sudokuPage:Focus() end
    end)
    for _, area in ipairs({ drArea, pkArea, solo.mines.area, solo.solitaire.area, solo.freecell.area,
        solo.words.area, solo.crypt.area, solo.pinball.area, solo.sudoku.area }) do
        area:SetPoint("TOPLEFT", col, "TOPRIGHT", 0, 0)
        area:SetPoint("BOTTOMRIGHT")
    end
    local P = newPanel(drArea, false)
    local search = UI:CreateSearchBox({ toolbar = drBar }, "Search players", function(text)
        P.query = text
        P:Refresh()
    end)
    local seg = addTabs(P, drBar)
    seg:SetPoint("LEFT", search, "RIGHT", 14, 0)
    local pop = UI:Button(drBar, "Pop out", 80, function()
        local hub = _G.GHOSTMainFrame
        if hub then hub:Hide() end
        UI:ToggleDeathroll(true)
    end)
    UI.FitButton(pop)
    pop:SetPoint("RIGHT", -8, 0)
    tip(pop, "Pop out", "Deathroll in a small window of its own|nAlso /dr or a key binding")
    if UI.PokerPage then UI.PokerPage(pkArea, pkBar) end
    local function popOut(key, label, line, open)
        local b = UI:Button(solo[key].bar, "Pop out", 80, function()
            local hub = _G.GHOSTMainFrame
            if hub then hub:Hide() end
            open()
        end)
        UI.FitButton(b)
        b:SetPoint("RIGHT", -8, 0)
        tip(b, "Pop out", label .. " in a small window of its own|nAlso " .. line)
    end
    UI.MinesPage(solo.mines.area, solo.mines.bar)
    UI.PatiencePage("solitaire", solo.solitaire.area, solo.solitaire.bar)
    UI.PatiencePage("freecell", solo.freecell.area, solo.freecell.bar)
    UI.WordsPage(solo.words.area, solo.words.bar)
    UI.CryptPage(solo.crypt.area, solo.crypt.bar)
    UI.PinballPage(solo.pinball.area, solo.pinball.bar)
    UI.SudokuPage(solo.sudoku.area, solo.sudoku.bar)
    popOut("mines", "Minesweeper", "/mines", function() UI:ToggleMines(true) end)
    popOut("solitaire", "Solitaire", "/solitaire", function() UI:ToggleSolitaire(true) end)
    popOut("freecell", "FreeCell", "/freecell", function() UI:ToggleFreeCell(true) end)
    popOut("words", "Daily Word", "/dailyword", function() UI:ToggleWords(true) end)
    popOut("crypt", "Cryptfall", "/cryptfall", function() UI:ToggleCrypt(true) end)
    popOut("pinball", "Pinball", "/pinball", function() UI:TogglePinball(true) end)
    popOut("sudoku", "Sudoku", "/sudoku", function() UI:ToggleSudoku(true) end)
    local pkPop = UI:Button(pkBar, "Pop out", 80, function()
        local hub = _G.GHOSTMainFrame
        if hub then hub:Hide() end
        UI:TogglePoker(true)
    end)
    UI.FitButton(pkPop)
    pkPop:SetPoint("RIGHT", -8, 0)
    tip(pkPop, "Pop out", "Poker in a window of its own")
    local function allowed(v) return not ns.Ledger or not ns.Ledger.GameOn or ns.Ledger:GameOn(v) end
    local function choose(v)
        if allowed(v) then return v end
        for _, g in ipairs(GAMES) do
            if allowed(g.key) then return g.key end
        end
        return v
    end
    local function mark() col:Mark(container.game) end
    ns.RegisterCallback(col, "POKER_CHANGED", mark)
    ns.RegisterCallback(col, "DEATHROLL_CHANGED", mark)
    ns.RegisterCallback(col, "WORDS_CHANGED", mark)
    ns.RegisterCallback(col, "CRYPT_CHANGED", mark)
    ns.RegisterCallback(container, "LEDGER_UPDATED", function()
        local v = choose(container.game)
        if v ~= container.game then pick(v) else mark() end
    end)
    local last = ns.char and ns.char.game
    pick(choose((last == "poker" or solo[last or ""]) and last or "deathroll"))
    function UI.PickGame(v)
        if allowed(v) then pick(v) end
    end
    container:HookScript("OnShow", function()
        local DRL, PKR = ns.Deathroll, ns.Poker
        local playing = (DRL and DRL.Mine and DRL:Mine()) or (PKR and PKR.Mine and PKR:Mine())
        if not playing and col.fold.folded then col.fold:SetFolded(false) end
        refreshAll()
    end)
    container:HookScript("OnHide", refreshAll)
    P:Refresh()
end

UI:RegisterPage({ key = "games", label = "Games", order = 100, outsideGuild = true, build = build,
    hidden = function() return ns.Ledger ~= nil and ns.Ledger.GameOn ~= nil and not ns.Ledger:GameOn("page") end })

local window
function UI:ToggleDeathroll(show)
    if not window then
        window = UI.Adopt(CreateFrame("Frame", "GHOSTDeathrollFrame", UIParent, "BasicFrameTemplateWithInset"))
        window:SetSize(820, 540)
        window:SetFrameStrata("HIGH")
        window:SetClampedToScreen(true)
        window:EnableMouse(true)
        window:SetMovable(true)
        window:SetResizable(true)
        if window.SetResizeBounds then window:SetResizeBounds(720, 420, 1200, 900) end
        window:RegisterForDrag("LeftButton")
        window:SetScript("OnDragStart", window.StartMoving)
        window:SetScript("OnDragStop", function(self)
            self:StopMovingOrSizing()
            local point, _, rel, x, y = self:GetPoint()
            ns.char = ns.char or {}
            ns.char.drPlace = { point, rel, x, y }
        end)
        local place = ns.char and ns.char.drPlace
        if place then
            window:SetPoint(place[1], UIParent, place[2], place[3], place[4])
        else
            window:SetPoint("CENTER", 0, 80)
        end
        local title = window:CreateFontString(nil, "OVERLAY", UI.Font("GameFontHighlight"))
        title:SetPoint("TOP", 0, -5)
        title:SetText("Deathroll")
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
        local P = newPanel(body, true)
        local seg = addTabs(P, top)
        seg:SetPoint("LEFT", 0, 0)
        local grip = CreateFrame("Button", nil, window)
        grip:SetSize(14, 14)
        grip:SetPoint("BOTTOMRIGHT", -4, 4)
        grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
        grip:SetScript("OnMouseDown", function() window:StartSizing("BOTTOMRIGHT") end)
        grip:SetScript("OnMouseUp", function()
            window:StopMovingOrSizing()
            ns.char = ns.char or {}
            ns.char.drSize = { window:GetWidth(), window:GetHeight() }
        end)
        grip:SetScript("OnDoubleClick", function()
            window:SetSize(820, 540)
            window:ClearAllPoints()
            window:SetPoint("CENTER", 0, 80)
            if ns.char then ns.char.drSize, ns.char.drPlace = nil, nil end
        end)
        tip(grip, "Drag to resize", "Double-click to reset")
        local hub = UI:Button(top, "Guild Hub", 80, function()
            window:Hide()
            UI:ShowPage("games")
        end)
        UI.FitButton(hub)
        hub:SetPoint("RIGHT", 0, 0)
        local size = ns.char and ns.char.drSize
        if size then window:SetSize(size[1], size[2]) end
        window:SetScript("OnShow", refreshAll)
        window:SetScript("OnHide", refreshAll)
        UI.GameParts.Minimizer(window, "deathroll", "Deathroll")
        tinsert(UISpecialFrames, "GHOSTDeathrollFrame")
        window:Hide()
    end
    window:SetShown(show or not window:IsShown())
end

function GHOST_ToggleDeathroll() UI:ToggleDeathroll() end

local owner = {}
ns.RegisterCallback(owner, "DEATHROLL_CHANGED", refreshAll)
ns.RegisterCallback(owner, "LEDGER_UPDATED", refreshAll)

SLASH_GHOSTDR1 = "/dr"
SLASH_GHOSTDR2 = "/deathroll"
SlashCmdList.GHOSTDR = function() UI:ToggleDeathroll() end
