local ADDON, ns = ...
local UI = ns.UI

local ART = "Interface\\AddOns\\GHOST\\Media\\Mines\\"
local SKULL = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8"
local CROSS = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_7"
local SIDE_W = 250
local HEAD = 20
local ROW = 22
local STRIP = 52
local FACE = 36
local LCD_W = 64
local MIN_CELL = 16
local MAX_CELL = 30
local PAD = 12
local POP_PAD = 6
local POP_MAX_CELL = 32
local POP_MIN_W = 330
local GAP = 16
local SECTION_GAP = 12
local FACES = { ready = "Ghost", playing = "Ghost", oh = "GhostOh", lost = "GhostDead", won = "GhostWin" }

local function M() return ns.Mines end
local function me() return ns:PlayerKey() end
local function clock() return GetTime() end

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

local function section(parent, title)
    local s = CreateFrame("Frame", nil, parent)
    s.bar = UI:SectionBar(s, title)
    s.bar:SetPoint("TOPLEFT")
    s.bar:SetPoint("TOPRIGHT")
    s.body = CreateFrame("Frame", nil, s)
    s.body:SetPoint("TOPLEFT", s.bar, "BOTTOMLEFT", 0, -2)
    s.body:SetPoint("BOTTOMRIGHT")
    well(s.body)
    return s
end

local function bevel(frame)
    local t = {}
    t.base = frame:CreateTexture(nil, "BACKGROUND")
    t.base:SetAllPoints()
    UI.MinePaint(t.base, "tile")
    t.top = frame:CreateTexture(nil, "BORDER")
    t.top:SetPoint("TOPLEFT")
    t.top:SetPoint("TOPRIGHT")
    t.top:SetHeight(2)
    UI.MinePaint(t.top, "light")
    t.left = frame:CreateTexture(nil, "BORDER")
    t.left:SetPoint("TOPLEFT")
    t.left:SetPoint("BOTTOMLEFT")
    t.left:SetWidth(2)
    UI.MinePaint(t.left, "light")
    t.bottom = frame:CreateTexture(nil, "BORDER", nil, 1)
    t.bottom:SetPoint("BOTTOMLEFT")
    t.bottom:SetPoint("BOTTOMRIGHT")
    t.bottom:SetHeight(2)
    UI.MinePaint(t.bottom, "dark")
    t.right = frame:CreateTexture(nil, "BORDER", nil, 1)
    t.right:SetPoint("TOPRIGHT")
    t.right:SetPoint("BOTTOMRIGHT")
    t.right:SetWidth(2)
    UI.MinePaint(t.right, "dark")
    function t:Raised(up)
        for _, k in ipairs({ "top", "left", "bottom", "right" }) do self[k]:SetShown(up) end
    end
    return t
end

local function lcd(parent)
    local f = CreateFrame("Frame", nil, parent)
    f:SetSize(LCD_W, 32)
    local bg = f:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    UI.MinePaint(bg, "lcd")
    local edge = f:CreateTexture(nil, "BACKGROUND", nil, -1)
    edge:SetPoint("TOPLEFT", -1, 1)
    edge:SetPoint("BOTTOMRIGHT", 1, -1)
    UI.MinePaint(edge, "dark")
    f.text = UI:Text(f, "GameFontNormalHuge", "000")
    f.text:SetPoint("CENTER", 0, 0)
    f.text:SetJustifyH("CENTER")
    UI.MineText(f.text, "lcdText")
    function f:Set(n)
        n = math.max(-99, math.min(999, n or 0))
        self.text:SetText(n < 0 and string.format("-%02d", -n) or string.format("%03d", n))
    end
    return f
end

local function levelLabel(level)
    local spec = M().LEVELS[level]
    return spec and spec.label or "Custom"
end

local function customDialog(P)
    local WIDTH = 300
    local dlg = UI:Dialog("Custom board", WIDTH, 200)
    local form = UI:Panel(dlg.body, "Board", WIDTH - 28)
    form:SetPoint("TOPLEFT")
    local c = M().CUSTOM
    local boxes = {}
    local saved = ns.char and ns.char.msCustom or {}
    for _, f in ipairs({ { "w", "Width", c.minW .. " to " .. c.maxW .. " squares", saved.w or 20 },
        { "h", "Height", c.minH .. " to " .. c.maxH .. " squares", saved.h or 16 },
        { "n", "Mines", "At least " .. c.minN, saved.n or 50 } }) do
        local box = UI:EditBox(nil, nil, 60, true)
        box:SetMaxLetters(3)
        box:SetText(tostring(f[4]))
        form:AddRow(f[2], box, f[3])
        boxes[f[1]] = box
    end
    UI:FitDialog(dlg, form)
    UI:DialogError(dlg, "")
    UI:DialogButton(dlg, "Play", function()
        local w, h, n = M().Custom(boxes.w:GetText(), boxes.h:GetText(), boxes.n:GetText())
        ns.char = ns.char or {}
        ns.char.msCustom = { w = w, h = h, n = n }
        UI:CloseDialog()
        P:SetLevel("c")
    end)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
    return dlg
end

local function newList(parent, cols)
    local t = CreateFrame("Frame", nil, parent)
    t.cols = cols
    local head = CreateFrame("Frame", nil, t)
    head:SetHeight(HEAD)
    head:SetPoint("TOPLEFT")
    head:SetPoint("TOPRIGHT")
    local band = head:CreateTexture(nil, "BACKGROUND")
    band:SetAllPoints()
    UI.Paint(band, "th")
    local function place(region, i, owner)
        local c = cols[i]
        region:ClearAllPoints()
        if c.width then
            local x = 0
            for j = i + 1, #cols do x = x + (cols[j].width or 0) end
            if i == 1 then
                region:SetPoint("LEFT", owner, "LEFT", 6, 0)
            else
                region:SetPoint("RIGHT", owner, "RIGHT", -(x + 6), 0)
            end
            region:SetWidth(c.width - 8)
        else
            region:SetPoint("LEFT", owner, "LEFT", cols[1].width + 6, 0)
            local x = 0
            for j = i + 1, #cols do x = x + (cols[j].width or 0) end
            region:SetPoint("RIGHT", owner, "RIGHT", -(x + 6), 0)
        end
        region:SetJustifyH(c.justify or "LEFT")
    end
    for i, c in ipairs(cols) do
        local fs = UI:Text(head, "GameFontHighlightSmall", c.label)
        fs:SetWordWrap(false)
        place(fs, i, head)
    end
    t.scroll = UI:Scroll(t, 200)
    t.scroll:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -2)
    t.scroll:SetPoint("BOTTOMRIGHT")
    UI.UnderBar(t.scroll, 16)
    t.none = UI:Text(t.scroll.content, "GameFontDisable")
    t.none:SetPoint("TOPLEFT", 6, -6)
    t.none:SetPoint("RIGHT", -6, 0)
    t.none:SetJustifyH("LEFT")
    t.rows = {}
    function t:Fill(data, empty)
        local content = self.scroll.content
        for i, d in ipairs(data) do
            local r = self.rows[i]
            if not r then
                r = CreateFrame("Frame", nil, content)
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
                UI.RowFill(r.hl)
                r.cells = {}
                for j in ipairs(self.cols) do
                    local fs = UI:Text(r, "GameFontHighlight")
                    fs:SetWordWrap(false)
                    place(fs, j, r)
                    r.cells[j] = fs
                end
                r:EnableMouse(true)
                r:SetScript("OnEnter", function(self)
                    if not self.tip then return end
                    ns.TipOwner(self)
                    self.tip(GameTooltip)
                    GameTooltip:Show()
                end)
                r:SetScript("OnLeave", GameTooltip_Hide)
                self.rows[i] = r
            end
            for j, fs in ipairs(r.cells) do fs:SetText(d[j] or "") end
            if d.key then UI.HoverTint(r.hl, d.key) else UI.Shade(r.hl, "hover") end
            r.stripe:SetShown(i % 2 == 0)
            r.sel:SetShown(d.on == true)
            r.tip = d.tip
            r:Show()
        end
        for i = #data + 1, #self.rows do self.rows[i]:Hide() end
        self.none:SetText(empty or "")
        self.none:SetShown(#data == 0)
        self.scroll:Fit(math.max(#data * ROW, #data == 0 and 30 or 0))
    end
    return t
end

local function newPage(area, bar, opts)
    opts = opts or {}
    local P = { area = area, cells = {}, pressed = {}, compact = opts.compact }
    local pad = opts.compact and POP_PAD or PAD
    ns.char = ns.char or {}
    P.level = ns.char.msLevel or "b"
    if P.level ~= "c" and not M().LEVELS[P.level] then P.level = "b" end

    P.board = section(area, "Beginner")
    P.side = CreateFrame("Frame", nil, area)
    P.side:SetPoint("TOPRIGHT", 0, -4)
    P.side:SetPoint("BOTTOMRIGHT", 0, 4)
    P.side:SetWidth(SIDE_W)
    P.board:SetPoint("TOPLEFT", 0, -4)
    if P.compact then
        P.showSide = ns.char.msPopBoard and true or false
        function P:PlaceSide()
            self.side:SetShown(self.showSide)
            self.board:ClearAllPoints()
            self.board:SetPoint("TOPLEFT", 0, -4)
            if self.showSide then
                self.board:SetPoint("BOTTOMRIGHT", self.side, "BOTTOMLEFT", -GAP, 0)
            else
                self.board:SetPoint("BOTTOMRIGHT", 0, 4)
            end
        end
        P:PlaceSide()
    else
        P.board:SetPoint("BOTTOMRIGHT", P.side, "BOTTOMLEFT", -GAP, 0)
    end

    local body = P.board.body
    P.frame = CreateFrame("Frame", nil, body)
    local frameBg = P.frame:CreateTexture(nil, "BACKGROUND", nil, -4)
    frameBg:SetAllPoints()
    UI.MinePaint(frameBg, "board")
    P.frameBevel = bevel(P.frame)
    P.strip = CreateFrame("Frame", nil, P.frame)
    P.strip:SetPoint("TOPLEFT", 8, -8)
    P.strip:SetPoint("TOPRIGHT", -8, -8)
    P.strip:SetHeight(STRIP - 8)
    local stripBg = P.strip:CreateTexture(nil, "BACKGROUND", nil, 1)
    stripBg:SetAllPoints()
    UI.MinePaint(stripBg, "tile")
    P.left = lcd(P.strip)
    P.left:SetPoint("LEFT", 6, 0)
    tip(P.left, "Mines left", "Mines minus flags placed")
    P.timer = lcd(P.strip)
    P.timer:SetPoint("RIGHT", -6, 0)
    tip(P.timer, "Time", "Starts with the first square opened")
    P.face = CreateFrame("Button", nil, P.strip)
    P.face:SetSize(FACE, FACE)
    P.face:SetPoint("CENTER")
    P.faceBevel = bevel(P.face)
    P.face.icon = P.face:CreateTexture(nil, "ARTWORK")
    P.face.icon:SetPoint("TOPLEFT", 4, -4)
    P.face.icon:SetPoint("BOTTOMRIGHT", -4, 4)
    P.face:SetScript("OnMouseDown", function() P.faceBevel:Raised(false) end)
    P.face:SetScript("OnMouseUp", function() P.faceBevel:Raised(true) end)
    P.face:SetScript("OnClick", function() P:NewGame() end)
    tip(P.face, "New game", "Same board size")
    P.grid = CreateFrame("Frame", nil, P.frame)
    P.grid:SetPoint("TOP", P.strip, "BOTTOM", 0, -8)
    local gridBg = P.grid:CreateTexture(nil, "BACKGROUND", nil, -2)
    gridBg:SetAllPoints()
    UI.MinePaint(gridBg, "grid")

    P.lb = section(P.side, "Leaderboard")
    P.lb:SetPoint("TOPLEFT")
    P.lb:SetPoint("TOPRIGHT")
    P.lbList = newList(P.lb.body, { { label = "#", width = 30 }, { label = "Name" },
        { label = "Time", width = 64, justify = "RIGHT" } })
    P.lbList:SetAllPoints()
    P.mine = section(P.side, "Best times")
    P.mine:SetPoint("BOTTOMLEFT")
    P.mine:SetPoint("BOTTOMRIGHT")
    P.mine:SetHeight(22 + 2 + HEAD + 2 + #M().ORDER * ROW + 6)
    P.lb:SetPoint("BOTTOMRIGHT", P.mine, "TOPRIGHT", 0, SECTION_GAP)
    P.mineList = newList(P.mine.body, { { label = "Board", width = 100 }, { label = "Best", justify = "RIGHT" },
        { label = "Won", width = 74, justify = "RIGHT" } })
    P.mineList:SetAllPoints()

    local choices = {}
    for _, level in ipairs(M().ORDER) do choices[#choices + 1] = { level, M().LEVELS[level].label } end
    choices[#choices + 1] = { "c", "Custom" }
    local function choose(v)
        if v == "c" then
            customDialog(P)
        else
            P:SetLevel(v)
        end
    end
    if P.compact then
        P.seg = UI:Dropdown(bar, 110, function()
            local list = {}
            for _, c in ipairs(choices) do list[#list + 1] = { c[1], c[2] } end
            list[#list][2] = "Custom..."
            return list
        end, choose)
        function P.seg:SetSelected(v) self:SetValue(v) end
        P.seg:SetPoint("LEFT", 0, 0)
        P.boardBtn = UI:FlatButton(bar, "Leaderboard", 90, function()
            P.showSide = not P.showSide
            ns.char.msPopBoard = P.showSide or nil
            P:PlaceSide()
            P.boardBtn:SetOn(P.showSide)
            P:FillSide()
            P:Fit()
        end)
        UI.FitButton(P.boardBtn)
        P.boardBtn:SetPoint("LEFT", P.seg, "RIGHT", 8, 0)
        P.boardBtn:SetOn(P.showSide)
        tip(P.boardBtn, "Leaderboard", "Guild best times beside the board")
    else
        P.seg = UI:Segment(bar, 360, choices, choose)
        P.seg:SetPoint("LEFT", 8, 0)
        P.newBtn = UI:FlatButton(bar, "New game", 90, function() P:NewGame() end)
        UI.FitButton(P.newBtn)
        P.newBtn:SetPoint("LEFT", P.seg, "RIGHT", 8, 0)
        tip(P.newBtn, "New game", "Also the ghost above the board")
    end

    function P:Spec()
        local spec = M().LEVELS[self.level]
        if spec then return spec.w, spec.h, spec.n end
        local c = ns.char.msCustom or {}
        return M().Custom(c.w or 20, c.h or 16, c.n or 50)
    end

    function P:SetLevel(level)
        self.level = level
        ns.char.msLevel = level
        self.seg:SetSelected(level)
        self:NewGame()
    end

    function P:NewGame()
        local w, h, n = self:Spec()
        self.game = M().New(w, h, n, self.level)
        self.down, self.chord, self.hover = false, false, nil
        self.result = nil
        self:Layout()
        self:Paint()
        self:FillSide()
    end

    function P:Fit()
        if not opts.onFit or not self.size then return end
        local g = self.game
        local w = g.w * self.size + 16 + 2 * pad
        local h = 22 + 2 + g.h * self.size + STRIP + 16 + 2 * pad + 4
        opts.onFit(w + (self.showSide and (GAP + SIDE_W) or 0), math.max(h, self.showSide and 300 or 0))
    end

    function P:CellSize()
        local g = self.game
        if self.compact then
            local room = math.floor((POP_MIN_W - 16 - 2 * pad - 16) / g.w)
            return math.max(20, math.min(POP_MAX_CELL, room))
        end
        local w = (body:GetWidth() or 0) - 2 * PAD - 16
        local h = (body:GetHeight() or 0) - 2 * PAD - STRIP - 16
        local size = math.floor(math.min(w / g.w, h / g.h))
        if size ~= size then size = MIN_CELL end
        return math.max(MIN_CELL, math.min(MAX_CELL, size))
    end

    function P:Cell(i)
        local c = self.cells[i]
        if c then return c end
        c = CreateFrame("Button", nil, self.grid)
        c.i = i
        c.tile = bevel(c)
        c.icon = c:CreateTexture(nil, "ARTWORK")
        c.icon:SetPoint("CENTER")
        c.cross = c:CreateTexture(nil, "OVERLAY")
        c.cross:SetPoint("CENTER")
        c.cross:SetTexture(CROSS)
        c.text = UI:Text(c, "GameFontNormalLarge")
        c.text:SetPoint("CENTER", 1, 0)
        c.text:SetJustifyH("CENTER")
        c:RegisterForClicks("AnyUp")
        c:SetScript("OnMouseDown", function(btn, button) P:Down(btn.i, button) end)
        c:SetScript("OnMouseUp", function(btn, button) P:Up(btn.i, button) end)
        c:SetScript("OnEnter", function(btn) P:Hover(btn.i) end)
        c:SetScript("OnLeave", function(btn) P:Hover(nil, btn.i) end)
        self.cells[i] = c
        return c
    end

    function P:Layout()
        local g = self.game
        if not g then return end
        local size = self:CellSize()
        self.size = size
        local gw, gh = g.w * size, g.h * size
        self.grid:SetSize(gw, gh)
        self.frame:SetSize(gw + 16, gh + STRIP + 16)
        self.frame:ClearAllPoints()
        self.frame:SetPoint("TOP", body, "TOP", 0, -pad)
        local big = size >= 22
        for i = 1, g.cells do
            local c = self:Cell(i)
            local x, y = M().XY(g, i)
            c:ClearAllPoints()
            c:SetPoint("TOPLEFT", self.grid, "TOPLEFT", (x - 1) * size, -(y - 1) * size)
            c:SetSize(size, size)
            c.icon:SetSize(size - 6, size - 6)
            c.cross:SetSize(size - 4, size - 4)
            c.text:SetFontObject(UI.Font(big and "GameFontNormalLarge" or "GameFontNormal"))
            c:Show()
        end
        for i = g.cells + 1, #self.cells do self.cells[i]:Hide() end
        self:Fit()
    end

    function P:PaintCell(i)
        local g, c = self.game, self.cells[i]
        if not c then return end
        local mark, open, mine = g.mark[i], g.open[i], g.mine[i]
        local over = M().Over(g)
        local pressed = self.pressed[i] and not open and mark ~= "flag"
        local flat = open or pressed or (g.state == "lost" and mine and mark ~= "flag")
        c.tile:Raised(not flat)
        c.tile.base:ClearAllPoints()
        if flat then
            c.tile.base:SetPoint("TOPLEFT")
            c.tile.base:SetPoint("BOTTOMRIGHT", -1, 1)
            UI.MinePaint(c.tile.base, (g.hit == i or (open and mine)) and "boom" or "open")
        else
            c.tile.base:SetAllPoints()
            UI.MinePaint(c.tile.base, "tile")
        end
        c.icon:Hide()
        c.cross:Hide()
        c.text:SetText("")
        if open and not mine then
            local n = M().Count(g, i)
            if n > 0 then
                c.text:SetText(tostring(n))
                UI.MineText(c.text, n)
            end
        elseif (open or over) and mine and mark ~= "flag" and g.state == "lost" then
            c.icon:SetTexture(SKULL)
            c.icon:Show()
        elseif mark == "flag" then
            c.icon:SetTexture(ART .. "Flag")
            c.icon:Show()
            if g.state == "lost" and not mine then c.cross:Show() end
        elseif mark == "?" and not pressed then
            c.text:SetText("?")
            UI.MineText(c.text, 7)
        end
    end

    function P:Paint()
        local g = self.game
        if not g then return end
        for i = 1, g.cells do self:PaintCell(i) end
        self:PaintHead()
    end

    function P:PaintHead()
        local g = self.game
        self.left:Set(M().Left(g))
        self.timer:Set(M().Seconds(g, clock()))
        local face = g.state
        if self.down and not M().Over(g) then face = "oh" end
        self.face.icon:SetTexture(ART .. (FACES[face] or "Ghost"))
        local title = levelLabel(self.level)
        if self.level == "c" then title = title .. " " .. g.w .. " x " .. g.h end
        self.board.bar.title:SetText(title)
        local right = g.n .. " mines"
        if g.state == "won" then
            local t = M().Format(M().Tenths(g))
            right = (self.result == "best" and "New best " or "Cleared in ") .. t
        elseif g.state == "lost" then
            right = "Hit a mine"
        end
        self.board.bar.right:SetText(right)
    end

    function P:Press()
        local g = self.game
        local want = {}
        if self.down and self.hover and not M().Over(g) then
            want[self.hover] = true
            if self.chord then
                for _, j in ipairs(M().Around(g, self.hover)) do want[j] = true end
            end
        end
        local old = self.pressed
        self.pressed = want
        for i in pairs(old) do
            if not want[i] then self:PaintCell(i) end
        end
        for i in pairs(want) do
            if not old[i] then self:PaintCell(i) end
        end
    end

    function P:Hover(i, from)
        if i then
            self.hover = i
        elseif self.hover == from then
            self.hover = nil
        end
        if self.down then self:Press() end
    end

    local function held(button)
        return IsMouseButtonDown ~= nil and IsMouseButtonDown(button) and true or false
    end

    function P:Down(i, button)
        local g = self.game
        if M().Over(g) then return end
        self.hover = self.hover or i
        if button == "MiddleButton" then
            self.down, self.chord = true, true
        elseif self.down and (button == "LeftButton" or button == "RightButton") then
            self.chord = true
        elseif button == "RightButton" and held("LeftButton") then
            self.down, self.chord = true, true
        elseif button == "RightButton" then
            if M().Toggle(g, i, not ns.char.msNoMarks) then
                self:PaintCell(i)
                self:PaintHead()
            end
            return
        elseif button == "LeftButton" then
            self.down, self.chord = true, held("RightButton")
        else
            return
        end
        self:Press()
        self:PaintHead()
    end

    function P:Up(_, button)
        if not self.down then return end
        if button ~= "LeftButton" and button ~= "RightButton" and button ~= "MiddleButton" then return end
        if not self.chord and button ~= "LeftButton" then return end
        local g, i, chord = self.game, self.hover, self.chord
        self.down, self.chord = false, false
        self:Press()
        if i then
            local before = g.state
            local result
            if chord or g.open[i] then
                result = M().Chord(g, i, clock())
            else
                result = M().Reveal(g, i, clock())
            end
            if before == "ready" and g.state ~= "ready" then M():Started(g) end
            if result == "won" then
                self.result = M():Finished(g, clock()) and "best" or "won"
                self:FillSide()
            end
            if result then
                self:Paint()
                return
            end
        end
        self:PaintHead()
    end

    function P:FillSide()
        local level = self.level
        local ranked = M().LEVELS[level] ~= nil
        self.lb.bar.right:SetText(ranked and levelLabel(level) or "")
        local rows = {}
        if ranked then
            local mine = me()
            for n, e in ipairs(M():Board(level)) do
                local key = e.key
                rows[#rows + 1] = { tostring(n), UI.ColoredName(key), M().Format(e.t), key = key,
                    on = key == mine or (ns.Roster and ns.Roster:Get(mine) and ns.Roster:Get(mine).main == key) }
            end
        end
        self.lbList:Fill(rows, ranked and "No times yet" or "Custom boards are not ranked")
        local mineRows = {}
        for _, l in ipairs(M().ORDER) do
            local best, at = M():Best(l)
            local played, won = M():Stats(l)
            mineRows[#mineRows + 1] = { M().LEVELS[l].label, best and M().Format(best) or UI.Hex("dim") .. "None|r",
                played > 0 and (won .. " of " .. played) or "", on = l == level,
                tip = at and function(tt)
                    tt:SetText(M().LEVELS[l].label, 1, 1, 1)
                    tt:AddLine(UI.Hex("dim") .. "Set " .. UI.LogTime(at) .. "|r")
                end or nil }
        end
        self.mineList:Fill(mineRows, "")
    end

    function P:Tick()
        local g = self.game
        if not g or g.state ~= "playing" then return end
        local s = M().Seconds(g, clock())
        if s ~= self.shownSecond then
            self.shownSecond = s
            self.timer:Set(s)
        end
    end

    if not P.compact then
        body:SetScript("OnSizeChanged", function() if P.game then P:Layout() end end)
    end
    area:SetScript("OnUpdate", function(_, elapsed)
        P.acc = (P.acc or 0) + elapsed
        if P.acc < 0.1 then return end
        P.acc = 0
        P:Tick()
    end)
    ns.RegisterCallback(P, "ROSTER_UPDATED", function() if area:IsVisible() then P:FillSide() end end)
    area:HookScript("OnShow", function() P:FillSide() end)
    P.seg:SetSelected(P.level)
    P:NewGame()
    return P
end

function UI.MinesPage(area, bar)
    UI.minesPage = newPage(area, bar)
    return UI.minesPage
end

local window
local TOP = 30
function UI:ToggleMines(show)
    if not window then
        window = UI.Adopt(CreateFrame("Frame", "GHOSTMinesFrame", UIParent, "BasicFrameTemplateWithInset"))
        window:SetSize(360, 360)
        window:SetFrameStrata("HIGH")
        window:SetToplevel(true)
        window:SetClampedToScreen(true)
        window:EnableMouse(true)
        window:SetMovable(true)
        window:RegisterForDrag("LeftButton")
        window:SetScript("OnDragStart", window.StartMoving)
        window:SetScript("OnDragStop", function(self)
            self:StopMovingOrSizing()
            local point, _, rel, x, y = self:GetPoint()
            ns.char = ns.char or {}
            ns.char.msPlace = { point, rel, x, y }
        end)
        local place = ns.char and ns.char.msPlace
        if place then
            window:SetPoint(place[1], UIParent, place[2], place[3], place[4])
        else
            window:SetPoint("CENTER", 0, 80)
        end
        local title = window:CreateFontString(nil, "OVERLAY", UI.Font("GameFontHighlight"))
        title:SetPoint("TOP", 0, -5)
        title:SetText("Minesweeper")
        local fill = window:CreateTexture(nil, "BACKGROUND", nil, 7)
        fill:SetPoint("TOPLEFT", 4, -24)
        fill:SetPoint("BOTTOMRIGHT", -4, 4)
        UI.Paint(fill, "bg")
        local top = CreateFrame("Frame", nil, window)
        top:SetPoint("TOPLEFT", 10, -28)
        top:SetPoint("TOPRIGHT", -10, -28)
        top:SetHeight(24)
        local body = CreateFrame("Frame", nil, window)
        body:SetPoint("TOPLEFT", 8, -(24 + TOP))
        body:SetPoint("BOTTOMRIGHT", -8, 4)
        local hub = UI:FlatButton(top, "Guild Hub", 80, function()
            window:Hide()
            ns.char = ns.char or {}
            ns.char.game = "mines"
            UI:ShowPage("games")
        end)
        UI.FitButton(hub)
        hub:SetPoint("RIGHT", 0, 0)
        tip(hub, "Guild Hub", "Minesweeper on the Games page")
        window.page = newPage(body, top, { compact = true, onFit = function(w, h)
            window:SetSize(math.max(w + 16, POP_MIN_W), h + 24 + TOP + 4)
        end })
        tinsert(UISpecialFrames, "GHOSTMinesFrame")
        window:Hide()
    end
    window:SetShown(show or not window:IsShown())
    if window:IsShown() then window.page:FillSide() end
end

SLASH_GHOSTMINES1 = "/mines"
SLASH_GHOSTMINES2 = "/minesweeper"
SlashCmdList.GHOSTMINES = function() UI:ToggleMines() end
