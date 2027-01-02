local ADDON, ns = ...
local UI = ns.UI
local Parts = UI.GameParts
local tip = Parts.Tip

local CELL, THIN, THICK = 38, 1, 3
local GRID = 2 * THICK + 9 * CELL + 6 * THIN + 2 * THICK
local PAD, NOTE_H, KEY_H, TOOL_H = 10, 30, 44, 28
local FULL_W, FULL_H = GRID + 2 * PAD, PAD + GRID + NOTE_H + KEY_H + 8 + TOOL_H + PAD
local STRIP = 30
local POP_SCALE = 0.84
local MAX_SCALE = 1.35
local BLANK = " "
local MARK = 11
local ARROWS = { LEFT = { -1, 0 }, RIGHT = { 1, 0 }, UP = { 0, -1 }, DOWN = { 0, 1 } }
local TROUBLE = { undos = "No undos left", seen = "Already in this row, column or box" }

local function S() return ns.Sudoku end

local function offset(n)
    return THICK + (n - 1) * (CELL + THIN) + math.floor((n - 1) / 3) * (THICK - THIN)
end

local function fillOf(frame, key, layer)
    local tex = frame:CreateTexture(nil, "BACKGROUND", nil, layer)
    tex:SetAllPoints()
    UI.SudokuPaint(tex, key)
    return tex
end

local function newPage(area, bar, opts)
    opts = opts or {}
    local P = { area = area, cells = {}, keys = {}, pick = nil }
    ns.char = ns.char or {}
    P.level = S().LEVELS[ns.char.suLevel or ""] and ns.char.suLevel or "e"
    Parts.Side(P, area, { compact = opts.compact, title = "Sudoku", sideKey = "suPopBoard",
        cols = { { label = "#", width = 30 }, { label = "Name" }, { label = "Time", width = 56, justify = "RIGHT" },
            { label = "Wins", width = 48, justify = "RIGHT" } },
        mineTitle = "Best times", mineRows = #S().ORDER,
        mineCols = { { label = "Level", width = 90 }, { label = "Best", justify = "RIGHT" },
            { label = "Won", width = 84, justify = "RIGHT" } } })
    local body = P.board.body

    local function careful(title, text, action, run)
        local g = S():Game(P.level)
        if g.state ~= "playing" or #g.order == 0 then return run() end
        P.input:ClearFocus()
        UI:Confirm(title, text, action, run)
    end

    P.strip = CreateFrame("Frame", nil, body)
    P.strip:SetPoint("TOPLEFT")
    P.strip:SetPoint("TOPRIGHT")
    P.strip:SetHeight(STRIP)
    P.time = UI:Text(P.strip, "GameFontHighlight")
    P.time:SetPoint("LEFT", 8, 0)
    P.newBtn = UI:Button(P.strip, "New puzzle", 80, function()
        careful("New puzzle", "Start a new puzzle?|nThe unfinished one is lost.", "New puzzle", function()
            P.trouble = nil
            S():Deal(P.level)
            P:Focus()
        end)
    end)
    UI.FitButton(P.newBtn)
    P.newBtn:SetPoint("RIGHT", -6, 0)
    P.againBtn = UI:FlatButton(P.strip, "Restart", 60, function()
        careful("Restart", "Clear every number and start this puzzle again?|nThe clock and used undos stay.",
            "Restart", function()
                P.trouble = nil
                S():Play(P.level, "Restart")
                P:Focus()
            end)
    end)
    UI.FitButton(P.againBtn)
    P.againBtn:SetPoint("RIGHT", P.newBtn, "LEFT", -6, 0)
    tip(P.againBtn, "Restart", "Same puzzle from the start|nThe clock and used undos stay")

    P.room = CreateFrame("Frame", nil, body)
    P.room:SetPoint("TOPLEFT", P.strip, "BOTTOMLEFT")
    P.room:SetPoint("BOTTOMRIGHT")
    P.play = CreateFrame("Frame", nil, P.room)
    P.play:SetSize(FULL_W, FULL_H)
    P.play:SetPoint("TOP")

    P.input = CreateFrame("EditBox", nil, P.play)
    P.input:SetSize(GRID, 1)
    P.input:SetPoint("TOP", 0, -PAD)
    P.input:SetFontObject(UI.Font("GameFontHighlight"))
    P.input:SetAutoFocus(false)
    P.input:SetMaxLetters(2)
    P.input:SetAlpha(0)
    P.input:EnableMouse(false)
    if P.input.SetAltArrowKeyMode then P.input:SetAltArrowKeyMode(false) end

    P.grid = CreateFrame("Frame", nil, P.play)
    P.grid:SetSize(GRID, GRID)
    P.grid:SetPoint("TOP", 0, -PAD)
    fillOf(P.grid, "thick", 0)
    for b = 0, 8 do
        local block = P.grid:CreateTexture(nil, "BACKGROUND", nil, 1)
        block:SetSize(3 * CELL + 2 * THIN, 3 * CELL + 2 * THIN)
        block:SetPoint("TOPLEFT", offset(b % 3 * 3 + 1), -offset(math.floor(b / 3) * 3 + 1))
        UI.SudokuPaint(block, "thin")
    end
    for i = 1, 81 do
        local c = CreateFrame("Button", nil, P.grid)
        c:SetSize(CELL, CELL)
        c:SetPoint("TOPLEFT", offset((i - 1) % 9 + 1), -offset(math.floor((i - 1) / 9) + 1))
        c.rim = fillOf(c, "active", 2)
        c.rim:Hide()
        c.fill = c:CreateTexture(nil, "BACKGROUND", nil, 3)
        c.text = UI:Text(c, "GameFontNormalTitle")
        c.text:SetPoint("CENTER")
        c.text:SetJustifyH("CENTER")
        local hl = c:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        UI.Shade(hl, "hover")
        c:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        c:SetScript("OnClick", function(_, button)
            if S():Game(P.level).state ~= "playing" then return end
            P.pick, P.trouble = i, nil
            if button == "RightButton" then P.noting = not P.noting end
            P:Paint()
            P:Focus()
        end)
        P.cells[i] = c
    end

    P.cover = CreateFrame("Frame", nil, P.grid)
    P.cover:SetAllPoints()
    P.cover:SetFrameLevel(P.grid:GetFrameLevel() + 20)
    P.cover:EnableMouse(true)
    P.start = UI:Button(P.cover, "Start", 110, function()
        S():Start(P.level)
        P:Focus()
    end)
    P.start:SetSize(110, 30)
    P.start:SetPoint("CENTER")

    P.note = UI:Text(P.play, "GameFontHighlightLarge")
    P.note:SetPoint("CENTER", P.grid, "BOTTOM", 0, -NOTE_H / 2)
    P.note:SetWidth(FULL_W)
    P.note:SetJustifyH("CENTER")
    P.note:SetWordWrap(false)

    for d = 1, 9 do
        local k = CreateFrame("Button", nil, P.play)
        k:SetSize(CELL, KEY_H)
        k:SetPoint("TOPLEFT", P.grid, "BOTTOMLEFT", offset(d), -NOTE_H)
        fillOf(k, "thin", 1)
        k.fill = k:CreateTexture(nil, "BACKGROUND", nil, 2)
        k.fill:SetPoint("TOPLEFT", 1, -1)
        k.fill:SetPoint("BOTTOMRIGHT", -1, 1)
        k.text = UI:Text(k, "GameFontNormalHuge", tostring(d))
        k.text:SetPoint("TOP", 0, -5)
        k.left = UI:Text(k, "GameFontHighlightSmall")
        k.left:SetPoint("BOTTOM", 0, 4)
        local hl = k:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        UI.Shade(hl, "hover")
        k:SetScript("OnClick", function()
            P:Digit(d)
            P:Focus()
        end)
        P.keys[d] = k
    end

    local toolW = math.floor((GRID - 2 * THICK - 16) / 3)
    local function tool(n, label, title, line, run)
        local b = UI:FlatButton(P.play, label, toolW, function()
            run()
            P:Focus()
        end)
        b:SetSize(toolW, TOOL_H)
        b:SetPoint("TOPLEFT", P.grid, "BOTTOMLEFT", THICK + (n - 1) * (toolW + 8), -(NOTE_H + KEY_H + 8))
        tip(b, title, line)
        return b
    end
    P.noteBtn = tool(1, "Notes", "Notes",
        "Small numbers as reminders, free to change|nAlso N or a right-click on a square", function() P:Flip() end)
    P.undoBtn = tool(2, "Undo", "Undo", "Takes back the last number|nThree per puzzle",
        function() P:Act("Undo") end)
    P.eraseBtn = tool(3, "Erase", "Erase", "Taking a number off the square uses an undo|nNotes erase for free",
        function() P:Erase() end)

    function P:Fit()
        if self.compact then
            self.play:SetScale(POP_SCALE)
            if opts.onFit then
                opts.onFit(math.ceil(FULL_W * POP_SCALE) + (self.showSide and (Parts.GAP + Parts.SIDE_W) or 0),
                    math.ceil(FULL_H * POP_SCALE) + STRIP + 24 + 8)
            end
            return
        end
        local w, h = self.room:GetWidth() or 0, self.room:GetHeight() or 0
        local scale = math.min(w / FULL_W, h / FULL_H, MAX_SCALE)
        if scale ~= scale or scale < 0.5 then scale = 0.5 end
        self.play:SetScale(scale)
    end

    function P:Focus()
        local g = S():Game(self.level)
        if g.state ~= "playing" then return end
        if not self.pick then
            for i = 1, 81 do
                if not S().Value(g, i) then
                    self.pick = i
                    break
                end
            end
        end
        self.input:SetFocus()
        self:Paint()
    end

    function P:Act(action, ...)
        local level = self.level
        local ok, what = S():Play(level, action, ...)
        self.trouble = not ok and TROUBLE[what] or nil
        if ok and action == "Undo" then self.pick = what end
        self:Paint()
        return ok
    end

    function P:Digit(d)
        if not self.pick then return end
        if self.noting then
            self:Act("Note", self.pick, d)
        else
            self:Act("Place", self.pick, d)
        end
    end

    function P:Erase()
        if self.pick then self:Act("Clear", self.pick) end
    end

    function P:Flip()
        self.noting, self.trouble = not self.noting, nil
        self:Paint()
    end

    function P:Step(dx, dy)
        local i = self.pick or 41
        local col, row = ((i - 1) % 9 + dx) % 9, (math.floor((i - 1) / 9) + dy) % 9
        self.pick, self.trouble = row * 9 + col + 1, nil
        self:Paint()
    end

    function P:Marks(c, g, i)
        if not c.marks then
            if not g.notes[i] then return end
            c.marks = {}
            for d = 1, 9 do
                local fs = UI:Text(c, "GameFontHighlightSmall", tostring(d))
                fs:SetPoint("CENTER", ((d - 1) % 3 - 1) * MARK, (1 - math.floor((d - 1) / 3)) * MARK)
                c.marks[d] = fs
            end
        end
        for d, fs in ipairs(c.marks) do
            fs:SetShown(g.state ~= "ready" and S().HasNote(g, i, d))
            UI.Tint(fs, self.same == d and "gold" or "body")
        end
    end

    function P:PaintCell(g, i, near)
        local c = self.cells[i]
        local value = g.state ~= "ready" and S().Value(g, i) or nil
        local given = S().Given(g, i)
        local clash = value and S().Clash(g, i)
        local look = value and given and "given" or "empty"
        if near[i] then look = "near" end
        if value and value == self.same then look = "same" end
        if clash then look = "clash" end
        local wrong = value and S().Wrong(g, i)
        if wrong then look = "wrong" end
        c.look = look
        UI.SudokuPaint(c.fill, look)
        local on = i == self.pick and g.state == "playing"
        c.rim:SetShown(on)
        c.fill:ClearAllPoints()
        c.fill:SetPoint("TOPLEFT", on and 2 or 0, on and -2 or 0)
        c.fill:SetPoint("BOTTOMRIGHT", on and -2 or 0, on and 2 or 0)
        c.text:SetText(value and tostring(value) or "")
        if wrong then
            UI.SudokuText(c.text, "bad")
        else
            UI.Tint(c.text, (given or clash) and "white" or "reset")
        end
        self:Marks(c, g, i)
    end

    function P:Hint(g)
        if self.trouble then return UI.Hex("warn") .. self.trouble .. "|r" end
        if g.state == "ready" then return UI.Hex("body") .. "The clock starts with the puzzle|r" end
        if g.state == "won" then
            local best = S().best == self.level and "New best, " or "Solved in "
            return UI.Good() .. best .. S().Format(S().Tenths(g)) .. "|r"
        end
        if S().Empty(g) == 0 then
            return UI.Hex("warn") .. (g.undos > 0 and "Red numbers are wrong" or "No undos left, try Restart") .. "|r"
        end
        if not self.input:HasFocus() then return UI.Hex("body") .. "Click a square to type|r" end
        return UI.Hex("body") .. (self.noting and "Typing notes" or "Type 1 to 9, Escape stops typing") .. "|r"
    end

    function P:Paint()
        local g = S():Game(self.level)
        local playing = g.state == "playing"
        if self.game ~= g then
            if self.game then self.pick = nil end
            self.game, self.noting = g, false
        end
        self.same = playing and self.pick and S().Value(g, self.pick) or nil
        local near = {}
        if playing and self.pick then
            for _, j in ipairs(S().Peers(self.pick)) do near[j] = true end
        end
        for i = 1, 81 do self:PaintCell(g, i, near) end
        self.cover:SetShown(g.state == "ready")
        for d, k in ipairs(self.keys) do
            local left = S().Left(g, d)
            k.left:SetText(playing and left > 0 and tostring(left) or "")
            UI.SudokuPaint(k.fill, self.same == d and "same" or "key")
            UI.Tint(k.text, (left == 0 or not playing) and "muted" or (self.noting and "gold" or "white"))
            UI.Tint(k.left, "dim")
            k:SetEnabled(playing)
        end
        self.noteBtn:SetText(self.noting and "Notes on" or "Notes off")
        self.noteBtn:SetOn(self.noting == true)
        self.noteBtn:SetEnabled(playing)
        self.undoBtn:SetText("Undo (" .. g.undos .. " left)")
        self.undoBtn:SetEnabled(playing and g.undos > 0 and #g.order > 0)
        self.eraseBtn:SetEnabled(playing and self.pick ~= nil and ((g.put[self.pick] and g.undos > 0)
            or (not g.put[self.pick] and g.notes[self.pick] ~= nil)))
        self.againBtn:SetEnabled(playing)
        self.board.bar.title:SetText("Sudoku " .. S().LEVELS[self.level].label)
        self.note:SetText(self:Hint(g))
        self:PaintTime()
    end

    function P:PaintTime()
        local g = S():Game(self.level)
        local tenths = S().Tenths(g)
        self.shown = math.floor(tenths / 10)
        self.time:SetText(UI.Hex("dim") .. "Time|r " .. S().Format(tenths))
        local empty = S().Empty(g)
        self.board.bar.right:SetText(g.state == "playing" and empty > 0 and (empty .. " to fill") or "")
    end

    function P:SetLevel(level)
        self.level, self.trouble = level, nil
        ns.char.suLevel = level
        if self.seg then self.seg:SetSelected(level) end
        if self.drop then self.drop:SetValue(level) end
        self:Paint()
        self:FillSide()
    end

    function P:FillSide()
        self.lb.bar.right:SetText(S().LEVELS[self.level].label)
        local rows = {}
        for _, e in ipairs(S():Board(self.level)) do
            rows[#rows + 1] = { tostring(e.place), UI.BoardName(e.key), S().Format(e.t), tostring(e.w), key = e.key,
                on = Parts.Mine(e.key) }
        end
        self.lbList:Fill(rows, "No puzzles solved yet")
        local own = {}
        for _, level in ipairs(S().ORDER) do
            local best, won, played, at = S():Record(level)
            local label = S().LEVELS[level].label
            own[#own + 1] = { label, best and S().Format(best) or UI.Hex("dim") .. "None|r",
                played > 0 and (won .. " of " .. played) or "", on = level == self.level,
                tip = at and function(tt)
                    tt:SetText(label, 1, 1, 1)
                    tt:AddLine(UI.Hex("dim") .. "Set " .. UI.LogTime(at) .. "|r")
                end or nil }
        end
        self.mineList:Fill(own, "")
    end

    local function arm(self)
        self:SetText(BLANK)
        self:SetCursorPosition(#BLANK)
    end
    P.input:SetScript("OnTextChanged", function(self)
        local raw = self:GetText() or ""
        if raw == BLANK then return end
        arm(self)
        local digit = raw:match("[1-9]")
        if digit then
            P:Digit(tonumber(digit))
        elseif raw == "" or raw:find("0", 1, true) then
            P:Erase()
        elseif raw:find("[nN]") then
            P:Flip()
        end
    end)
    P.input:SetScript("OnArrowPressed", function(_, key)
        local step = ARROWS[key]
        if step then P:Step(step[1], step[2]) end
    end)
    P.input:SetScript("OnEscapePressed", P.input.ClearFocus)
    P.input:SetScript("OnEditFocusGained", function(self)
        arm(self)
        P.note:SetText(P:Hint(S():Game(P.level)))
    end)
    P.input:SetScript("OnEditFocusLost", function() P.note:SetText(P:Hint(S():Game(P.level))) end)

    local choices = {}
    for _, level in ipairs(S().ORDER) do choices[#choices + 1] = { level, S().LEVELS[level].label } end
    local function choose(level)
        P:SetLevel(level)
        P:Focus()
    end
    if opts.compact then
        P.drop = UI:Dropdown(bar, 84, choices, choose)
        P.drop:SetPoint("LEFT", 0, 0)
        Parts.SideButton(P, bar, { sideKey = "suPopBoard" }):SetPoint("LEFT", P.drop, "RIGHT", 8, 0)
    else
        P.seg = UI:Segment(bar, 210, choices, choose)
        P.seg:SetPoint("LEFT", 8, 0)
        P.room:SetScript("OnSizeChanged", function() P:Fit() end)
    end

    P.play:SetScript("OnUpdate", function()
        if P.input:HasFocus() and (IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton"))
            and not area:IsMouseOver() then
            P.input:ClearFocus()
        end
        local g = S():Tick(P.level, GetTime())
        if g.state == "playing" and math.floor(S().Tenths(g) / 10) ~= P.shown then P:PaintTime() end
    end)
    P.play:SetScript("OnHide", function() P.input:ClearFocus() end)
    ns.RegisterCallback(P, "SUDOKU_CHANGED", function(_, level)
        if level ~= P.level or not area:IsVisible() then return end
        P:Paint()
        if P.game.state == "won" then
            P.input:ClearFocus()
            P:FillSide()
        end
    end)
    ns.RegisterCallback(P, "ROSTER_UPDATED", function() if area:IsVisible() then P:FillSide() end end)
    area:HookScript("OnShow", function()
        P:Fit()
        P:SetLevel(S().LEVELS[ns.char.suLevel or ""] and ns.char.suLevel or P.level)
    end)
    ns:On("PLAYER_REGEN_DISABLED", function() P.input:ClearFocus() end)
    P:Fit()
    P:SetLevel(P.level)
    return P
end

function UI.SudokuPage(area, bar)
    UI.sudokuPage = newPage(area, bar)
    return UI.sudokuPage
end

function UI:ToggleSudoku(show)
    local window = Parts.Window({ name = "GHOSTSudokuFrame", title = "Sudoku", game = "sudoku", place = "suPlace",
        minWidth = 330, page = newPage }, show)
    if window:IsShown() then window.page:Focus() end
end

SLASH_GHOSTSUDOKU1 = "/sudoku"
SlashCmdList.GHOSTSUDOKU = function() UI:ToggleSudoku() end
