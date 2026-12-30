local ADDON, ns = ...
local UI = ns.UI
local Parts = UI.GameParts
local tip = Parts.Tip

local CARD_W, CARD_H = 60, 84
local ART = "Interface\\AddOns\\GHOST\\Media\\Cards\\"
local INDEX, BIG, BUST = 14, 36, 54
local GAP_X, GAP_Y = 8, 14
local EDGE = 10
local COLUMN_H, POP_COLUMN_H = 330, 280
local OPEN_STEP, SHUT_STEP, FAN = 26, 10, 36
local STRIP = 30
local POP_SCALE = 0.82
local MAX_SCALE = 1.35
local FINISH_STEP = 0.07
local LIFT = 200
local DOUBLE = 0.4
local REDEAL = "Interface\\Buttons\\UI-RefreshButton"
local GAMES = {
    solitaire = { title = "Solitaire", modes = { "k1", "k3" }, frame = "GHOSTSolitaireFrame", place = "solPlace",
        side = "solPopBoard", none = "No wins yet" },
    freecell = { title = "FreeCell", modes = { "fc" }, frame = "GHOSTFreeCellFrame", place = "fcPlace",
        side = "fcPopBoard", none = "No wins yet" },
}

local function PT() return ns.Patience end

local function spot(mode, pile)
    local k, n = pile:sub(1, 1), tonumber(pile:sub(2)) or 1
    local col, row = n, 1
    if k == "w" then
        col = 2
    elseif k == "f" then
        col = PT().MODES[mode].columns - 4 + n
    elseif k == "t" then
        row = 2
    end
    return EDGE + (col - 1) * (CARD_W + GAP_X), row == 1 and EDGE or EDGE + CARD_H + GAP_Y
end

local function sheet(frame, level, inset)
    local t = frame:CreateTexture(nil, "BACKGROUND", nil, level)
    t:SetTexture(ART .. "Card")
    t:SetTexCoord(4 / 128, 124 / 128, 4 / 256, 172 / 256)
    t:SetPoint("TOPLEFT", inset, -inset)
    t:SetPoint("BOTTOMRIGHT", -inset, inset)
    return t
end

local function newCard(parent)
    local c = CreateFrame("Frame", nil, parent)
    c:SetSize(CARD_W, CARD_H)
    c.edge, c.face, c.inner = sheet(c, 1, 0), sheet(c, 2, 1), sheet(c, 3, 3)
    c.disc = c:CreateTexture(nil, "ARTWORK", nil, 1)
    c.disc:SetPoint("TOPLEFT", 8, -8)
    c.disc:SetPoint("BOTTOMRIGHT", -8, 8)
    c.emblem = c:CreateTexture(nil, "ARTWORK", nil, 2)
    c.emblem:SetSize(38, 38)
    c.emblem:SetPoint("CENTER")
    c.rank = UI:Text(c, "GameFontNormalHuge")
    c.rank:SetWordWrap(false)
    c.rank:SetPoint("LEFT", c, "TOPLEFT", 5, -14)
    c.suit = c:CreateTexture(nil, "ARTWORK", nil, 2)
    c.suit:SetSize(INDEX, INDEX)
    c.suit:SetPoint("LEFT", c.rank, "RIGHT", 3, 0)
    c.big = c:CreateTexture(nil, "ARTWORK", nil, 1)
    function c:Set(code)
        if code == self.code then return end
        self.code = code
        local back = code == "back"
        UI.CardTint(self.edge, back and "edge" or "soloEdge")
        UI.CardTint(self.face, back and "backEdge" or "soloFace")
        UI.CardTint(self.inner, "back")
        self.inner:SetShown(back)
        self.rank:SetShown(not back)
        self.suit:SetShown(not back)
        self.big:SetShown(not back)
        self.disc:Hide()
        self.emblem:Hide()
        if back then
            if UI.GuildEmblem(self.emblem) then
                self.disc:SetShown(UI.GuildBackFill(self.disc, self.emblem))
                self.emblem:Show()
            end
            return
        end
        local r, s = code:sub(1, 1), code:sub(2, 2)
        local tint = (s == "h" or s == "d") and "red" or "black"
        self.rank:SetText(r == "T" and "10" or r)
        self.rank:SetShadowOffset(0, 0)
        UI.SuitText(self.rank, s)
        self.suit:SetTexture(ART .. UI.SUIT_ART[s] .. "M")
        UI.CardTint(self.suit, tint)
        self.big:ClearAllPoints()
        if r == "J" or r == "Q" or r == "K" then
            self.big:SetTexture(ART .. "Bust" .. r)
            UI.CardTint(self.big, "plain")
            self.big:SetSize(BUST, BUST)
            self.big:SetPoint("BOTTOM", 0, 2)
        else
            self.big:SetTexture(ART .. UI.SUIT_ART[s])
            UI.CardTint(self.big, tint)
            self.big:SetSize(BIG, BIG)
            self.big:SetPoint("BOTTOM", 0, 10)
        end
    end
    return c
end

local function newPage(area, bar, opts)
    local spec = GAMES[opts.game]
    local P = { area = area, cards = {}, slots = {}, at = {}, tall = opts.compact and POP_COLUMN_H or COLUMN_H }
    ns.char = ns.char or {}
    P.mode = spec.modes[1]
    if #spec.modes > 1 and ns.char.solMode == "k3" then P.mode = "k3" end
    Parts.Side(P, area, { compact = opts.compact, title = spec.title, sideKey = spec.side,
        cols = { { label = "#", width = 30 }, { label = "Name" }, { label = "Time", width = 56, justify = "RIGHT" },
            { label = "Wins", width = 48, justify = "RIGHT" } },
        mineTitle = "Best times", mineRows = #spec.modes,
        mineCols = { { label = "Game", width = 90 }, { label = "Best", justify = "RIGHT" },
            { label = "Won", width = 84, justify = "RIGHT" } } })
    local body = P.board.body

    P.strip = CreateFrame("Frame", nil, body)
    P.strip:SetPoint("TOPLEFT")
    P.strip:SetPoint("TOPRIGHT")
    P.strip:SetHeight(STRIP)
    P.time = UI:Text(P.strip, "GameFontHighlight")
    P.time:SetPoint("LEFT", 8, 0)
    P.count = UI:Text(P.strip, "GameFontHighlight")
    P.count:SetPoint("LEFT", 88, 0)
    P.newBtn = UI:Button(P.strip, "New game", 80, function() PT():Deal(P.mode) end)
    UI.FitButton(P.newBtn)
    P.newBtn:SetPoint("RIGHT", -6, 0)
    P.againBtn = UI:FlatButton(P.strip, "Restart", 60, function() PT():Play(P.mode, "Restart") end)
    UI.FitButton(P.againBtn)
    P.againBtn:SetPoint("RIGHT", P.newBtn, "LEFT", -6, 0)
    tip(P.againBtn, "Restart", "Same cards from the start|nThe clock keeps running")
    P.undoBtn = UI:FlatButton(P.strip, "Undo", 50, function() PT():Play(P.mode, "Undo") end)
    UI.FitButton(P.undoBtn)
    P.undoBtn:SetPoint("RIGHT", P.againBtn, "LEFT", -6, 0)

    P.felt = CreateFrame("Frame", nil, body)
    P.felt:SetPoint("TOPLEFT", P.strip, "BOTTOMLEFT", 0, 0)
    P.felt:SetPoint("BOTTOMRIGHT")
    local rim = P.felt:CreateTexture(nil, "BACKGROUND", nil, -3)
    rim:SetAllPoints()
    UI.CardPaint(rim, "feltEdge")
    local cloth = P.felt:CreateTexture(nil, "BACKGROUND", nil, -2)
    cloth:SetPoint("TOPLEFT", 2, -2)
    cloth:SetPoint("BOTTOMRIGHT", -2, 2)
    UI.CardPaint(cloth, "felt")
    P.table = CreateFrame("Frame", nil, P.felt)
    P.table:SetPoint("TOP", 0, -2)

    function P:Size()
        local cols = PT().MODES[self.mode].columns
        return 2 * EDGE + cols * CARD_W + (cols - 1) * GAP_X, 2 * EDGE + CARD_H + GAP_Y + self.tall
    end

    function P:Fit()
        local w, h = self:Size()
        self.table:SetSize(w, h)
        if self.compact then
            self.table:SetScale(POP_SCALE)
            if opts.onFit then
                opts.onFit(math.ceil(w * POP_SCALE) + 4 + (self.showSide and (Parts.GAP + Parts.SIDE_W) or 0),
                    math.ceil(h * POP_SCALE) + 4 + STRIP + 24 + 8)
            end
            return
        end
        local fw, fh = self.felt:GetWidth() or 0, self.felt:GetHeight() or 0
        local scale = math.min((fw - 4) / w, (fh - 4) / h, MAX_SCALE)
        if scale ~= scale or scale < 0.5 then scale = 0.5 end
        self.table:SetScale(scale)
    end

    local function mine(frame, button)
        if P.drag or P.dropped == GetTime() then return end
        P:Click(frame.pile, frame.i, button)
    end

    local function mouse(frame)
        frame:EnableMouse(true)
        frame:SetScript("OnMouseUp", mine)
        frame:RegisterForDrag("LeftButton")
        frame:SetScript("OnDragStart", function(self) P:Lift(self.pile, self.i) end)
        frame:SetScript("OnDragStop", function() P:Drop() end)
    end

    function P:Slot(pile)
        local s = self.slots[pile]
        if s then return s end
        s = CreateFrame("Frame", nil, self.table)
        s:SetSize(CARD_W, CARD_H)
        s.pile, s.i = pile, 0
        UI.CardTint(sheet(s, 1, 0), "slot")
        UI.CardTint(sheet(s, 2, 1), "feltRim")
        if pile == "s" then
            local icon = s:CreateTexture(nil, "ARTWORK")
            icon:SetSize(26, 26)
            icon:SetPoint("CENTER")
            icon:SetTexture(REDEAL)
        elseif pile:sub(1, 1) == "f" then
            local ace = UI:Text(s, "GameFontNormalHuge", "A")
            ace:SetPoint("CENTER")
            ace:SetAlpha(0.35)
        end
        mouse(s)
        self.slots[pile] = s
        return s
    end

    function P:Card(code)
        local c = self.cards[code]
        if c then return c end
        c = newCard(self.table)
        mouse(c)
        self.cards[code] = c
        return c
    end

    function P:Put(code, pile, i, x, y, level, back)
        local c = self:Card(code)
        c.pile, c.i, c.x, c.y = pile, i, x, y
        c:ClearAllPoints()
        c:SetPoint("TOPLEFT", self.table, "TOPLEFT", x, -y)
        c:SetFrameLevel(self.table:GetFrameLevel() + level)
        c:Set(back and "back" or code)
        c:Show()
        self.seen[code] = true
    end

    function P:PaintPile(g, pile)
        local list, x, y = g.piles[pile], spot(self.mode, pile)
        local k, n = pile:sub(1, 1), #list
        local s = self:Slot(pile)
        s:ClearAllPoints()
        s:SetPoint("TOPLEFT", self.table, "TOPLEFT", x, -y)
        s:SetFrameLevel(self.table:GetFrameLevel() + 1)
        s:Show()
        self.at[pile] = { x = x, y = y }
        if k == "t" then
            local down = g.down[pile] or 0
            local tall = down * SHUT_STEP + math.max(0, n - down - 1) * OPEN_STEP
            local squeeze = math.min(1, (self.tall - CARD_H) / math.max(1, tall))
            local cy = y
            for i, code in ipairs(list) do
                self:Put(code, pile, i, x, cy, 3 + i, i <= down)
                self.at[pile] = { x = x, y = cy }
                cy = cy + (i <= down and SHUT_STEP or OPEN_STEP) * squeeze
            end
        elseif k == "w" then
            local fan = PT().MODES[self.mode].draw == 3 and math.min(3, n) or math.min(1, n)
            for j = 1, fan do
                local i = n - fan + j
                self:Put(list[i], pile, i, x + (j - 1) * FAN, y, 3 + j)
            end
        else
            for i = math.max(1, n - 1), n do self:Put(list[i], pile, i, x, y, 1 + i - n + 3, k == "s") end
        end
    end

    function P:Paint()
        local g = PT():Game(self.mode)
        self.game, self.seen = g, {}
        for pile, s in pairs(self.slots) do
            if not g.piles[pile] then s:Hide() end
        end
        for _, pile in ipairs(PT().Piles(self.mode)) do self:PaintPile(g, pile) end
        for code, c in pairs(self.cards) do
            if not self.seen[code] then c:Hide() end
        end
        self.finish = PT().CanFinish(g)
        self.undoBtn:SetEnabled(#g.log > 0 and g.state == "playing")
        self.againBtn:SetEnabled(g.state == "playing")
        self:PaintHead()
    end

    function P:PaintHead()
        local g = self.game
        local tenths = PT().Tenths(g)
        self.time:SetText(UI.Hex("dim") .. "Time|r " .. PT().Format(tenths))
        self.count:SetText(UI.Hex("dim") .. "Moves|r " .. g.moves)
        self.shown = math.floor(tenths / 10)
        local spec2 = PT().MODES[self.mode]
        self.board.bar.title:SetText(#spec.modes > 1 and (spec2.title .. " " .. spec2.label) or spec2.title)
        local right = g.deal and ("Deal " .. g.deal) or ""
        if g.state == "won" then
            right = UI.Good() .. (PT().best == self.mode and "New best " or "Won in ") .. PT().Format(tenths) .. "|r"
        elseif g.state == "playing" and PT().Stuck(g) then
            right = UI.Hex("warn") .. "No moves left|r"
        end
        self.board.bar.right:SetText(right)
    end

    function P:Click(pile, i, button)
        if button == "RightButton" then
            repeat until not PT():Play(self.mode, "Home")
            return
        end
        if button ~= "LeftButton" then return end
        if pile == "s" then
            PT():Play(self.mode, "Draw")
            return
        end
        local code, last, clock = self.game.piles[pile][i], self.last, GetTime()
        self.last = code and { code = code, clock = clock } or nil
        if not last or last.code ~= code or clock - last.clock > DOUBLE then return end
        self.last = nil
        PT():Play(self.mode, "Auto", pile, i)
    end

    function P:Cursor()
        local x, y = GetCursorPosition()
        local scale = self.table:GetEffectiveScale()
        return x / scale - (self.table:GetLeft() or 0), (self.table:GetTop() or 0) - y / scale
    end

    function P:Lift(pile, i)
        if not PT().Movable(self.game, pile, i) then return end
        self.last = nil
        local list, held = self.game.piles[pile], {}
        for k = i, #list do held[#held + 1] = self.cards[list[k]] end
        local x, y = self:Cursor()
        self.drag = { pile = pile, i = i, cards = held, dx = x - held[1].x, dy = y - held[1].y }
        for k, c in ipairs(held) do c:SetFrameLevel(self.table:GetFrameLevel() + LIFT + k) end
        self:Follow()
    end

    function P:Follow()
        local d = self.drag
        local x, y = self:Cursor()
        d.x, d.y = x - d.dx, y - d.dy
        for k, c in ipairs(d.cards) do
            c:ClearAllPoints()
            c:SetPoint("TOPLEFT", self.table, "TOPLEFT", d.x, -(d.y + (k - 1) * OPEN_STEP))
        end
    end

    function P:Target(d)
        local best, most
        for _, pile in ipairs(PT().Piles(self.mode)) do
            local at = self.at[pile]
            local w = CARD_W - math.abs(d.x - at.x)
            local h = CARD_H - math.abs(d.y - at.y)
            if pile:sub(1, 1) == "t" and d.y > at.y then h = CARD_H end
            if w > 0 and h > 0 and (not most or w * h > most) and PT().CanDrop(self.game, d.pile, d.i, pile) then
                best, most = pile, w * h
            end
        end
        return best
    end

    function P:Drop()
        local d = self.drag
        if not d then return end
        self:Follow()
        self.drag, self.dropped = nil, GetTime()
        local to = self:Target(d)
        if not to or not PT():Play(self.mode, "Move", d.pile, d.i, to) then self:Paint() end
    end

    function P:SetMode(mode)
        self.mode = mode
        self.drag = nil
        if #spec.modes > 1 then ns.char.solMode = mode end
        if self.seg then self.seg:SetSelected(mode) end
        self:Fit()
        self:Paint()
        self:FillSide()
    end

    function P:FillSide()
        self.lb.bar.right:SetText(#spec.modes > 1 and PT().MODES[self.mode].label or "")
        local rows = {}
        for _, e in ipairs(PT():Board(self.mode)) do
            rows[#rows + 1] = { tostring(e.place), UI.BoardName(e.key), PT().Format(e.t), tostring(e.w), key = e.key,
                on = Parts.Mine(e.key) }
        end
        self.lbList:Fill(rows, spec.none)
        local own = {}
        for _, mode in ipairs(spec.modes) do
            local best, won, played, at = PT():Record(mode)
            own[#own + 1] = { PT().MODES[mode].label, best and PT().Format(best) or UI.Hex("dim") .. "None|r",
                played > 0 and (won .. " of " .. played) or "", on = #spec.modes > 1 and mode == self.mode,
                tip = at and function(tt)
                    tt:SetText(PT().MODES[mode].label, 1, 1, 1)
                    tt:AddLine(UI.Hex("dim") .. "Set " .. UI.LogTime(at) .. "|r")
                end or nil }
        end
        self.mineList:Fill(own, "")
    end

    if #spec.modes > 1 then
        local choices = {}
        for _, mode in ipairs(spec.modes) do choices[#choices + 1] = { mode, PT().MODES[mode].label } end
        P.seg = UI:Segment(bar, 150, choices, function(v) P:SetMode(v) end)
        P.seg:SetPoint("LEFT", opts.compact and 0 or 8, 0)
    end
    if opts.compact then
        local toggle = Parts.SideButton(P, bar, { sideKey = spec.side })
        if P.seg then toggle:SetPoint("LEFT", P.seg, "RIGHT", 8, 0) else toggle:SetPoint("LEFT", 0, 0) end
    else
        P.felt:SetScript("OnSizeChanged", function() P:Fit() end)
    end

    P.table:SetScript("OnUpdate", function(_, elapsed)
        if P.drag then P:Follow() end
        P.acc = (P.acc or 0) + elapsed
        if P.acc < FINISH_STEP then return end
        P.acc = 0
        local g = PT():Tick(P.mode, GetTime())
        if P.finish and not P.drag then
            PT():Play(P.mode, "Home")
        elseif math.floor(PT().Tenths(g) / 10) ~= P.shown and g.state == "playing" then
            P:PaintHead()
        end
    end)
    P.table:SetScript("OnHide", function() P.drag = nil end)
    ns.RegisterCallback(P, "PATIENCE_CHANGED", function(_, mode)
        if mode ~= P.mode or not area:IsVisible() then return end
        P.drag = nil
        P:Paint()
        if P.game.state == "won" then P:FillSide() end
    end)
    ns.RegisterCallback(P, "ROSTER_UPDATED", function() if area:IsVisible() then P:FillSide() end end)
    area:HookScript("OnShow", function() P:SetMode(P.mode) end)
    P:SetMode(P.mode)
    return P
end

function UI.PatiencePage(game, area, bar)
    UI.patiencePages = UI.patiencePages or {}
    UI.patiencePages[game] = newPage(area, bar, { game = game })
    return UI.patiencePages[game]
end

local function toggle(game, show)
    local spec = GAMES[game]
    return Parts.Window({ name = spec.frame, title = spec.title, game = game, place = spec.place, minWidth = 330,
        page = function(area, bar, opts)
            opts.game = game
            return newPage(area, bar, opts)
        end }, show)
end

function UI:ToggleSolitaire(show) toggle("solitaire", show) end
function UI:ToggleFreeCell(show) toggle("freecell", show) end

SLASH_GHOSTSOLITAIRE1 = "/solitaire"
SlashCmdList.GHOSTSOLITAIRE = function() UI:ToggleSolitaire() end
SLASH_GHOSTFREECELL1 = "/freecell"
SlashCmdList.GHOSTFREECELL = function() UI:ToggleFreeCell() end
