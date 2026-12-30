local ADDON, ns = ...
local UI = ns.UI
local Parts = UI.GameParts

local TILE, TILE_GAP = 50, 5
local KEY_W, KEY_H, KEY_GAP = 32, 34, 4
local KEYS = { "qwertyuiop", "asdfghjkl", "zxcvbnm" }
local WIDE = 52
local PAD = 12
local NOTE_H, LEGEND_H = 22, 20
local BLANK = " "
local TRY_W = 46
local MODE_H, TAB_H, TAB_GAP = 54, 44, 8
local BLINK = 0.5
local POP_SCALE = 0.8
local MAX_SCALE = 1.3
local LEGEND = { { "hit", "Correct" }, { "near", "Wrong spot" }, { "miss", "Not used" } }
local TROUBLE = { short = "Five letters needed", unknown = "Not in the word list", again = "Already tried" }

local function W() return ns.Words end
local function endless() return ns.char ~= nil and ns.char.wdEndless == true end
local function game() return W():Game(endless()) end

local function box(parent, w, h, font)
    local t = CreateFrame("Button", nil, parent)
    t:SetSize(w, h)
    t.edge = t:CreateTexture(nil, "BACKGROUND", nil, 1)
    t.edge:SetAllPoints()
    t.fill = t:CreateTexture(nil, "BACKGROUND", nil, 2)
    t.fill:SetPoint("TOPLEFT", 1, -1)
    t.fill:SetPoint("BOTTOMRIGHT", -1, 1)
    if font then
        t.text = UI:Text(t, font)
        t.text:SetPoint("CENTER", 0, 0)
        t.text:SetJustifyH("CENTER")
    end
    function t:Look(mark, edge)
        UI.WordPaint(self.fill, mark)
        UI.WordPaint(self.edge, edge or "edge")
    end
    return t
end

local function dailyState()
    local t = W():Today()
    if t.done then return t.done <= W().TRIES and "Solved today" or "Missed today" end
    return #t.tries > 0 and (#t.tries .. " of " .. W().TRIES .. " tries") or "New word today"
end

local function newTabs(parent, width, onPick)
    local tabs = CreateFrame("Frame", nil, parent)
    tabs:SetSize(width, TAB_H)
    tabs.buttons = {}
    for i, c in ipairs({ { "daily", "Daily word" }, { "endless", "Warcraft words" } }) do
        local b = box(tabs, (width - TAB_GAP) / 2, TAB_H, "GameFontNormalLarge")
        b:SetPoint("LEFT", (i - 1) * (width + TAB_GAP) / 2, 0)
        b.text:SetText(c[2])
        b.text:ClearAllPoints()
        b.text:SetPoint("TOP", 0, -6)
        b.fill:SetPoint("TOPLEFT", 2, -2)
        b.fill:SetPoint("BOTTOMRIGHT", -2, 2)
        b.sub = UI:Text(b, "GameFontHighlightSmall")
        b.sub:SetPoint("BOTTOM", 0, 6)
        b.sub:SetJustifyH("CENTER")
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        UI.Shade(hl, "hover")
        b.value = c[1]
        b:SetScript("OnClick", function() onPick(c[1]) end)
        tabs.buttons[i] = b
    end
    function tabs:SetSelected(value)
        for _, b in ipairs(self.buttons) do
            local on = b.value == value
            b:Look(on and "key" or "empty", on and "active" or "ready")
            if on then UI.Accent(b.text) else UI.Tint(b.text, "body") end
            b.sub:SetText(b.value == "daily" and dailyState() or "Endless play")
            UI.Tint(b.sub, on and "body" or "dim")
        end
    end
    return tabs
end

local function newPage(area, bar, opts)
    opts = opts or {}
    local P = { area = area, tiles = {}, keys = {}, slots = {}, which = "today" }
    Parts.Side(P, area, { compact = opts.compact, title = "Daily Word", sideKey = "wdPopBoard",
        cols = { { label = "#", width = 30 }, { label = "Name" }, { label = "Tries", width = 56, justify = "RIGHT" },
            { label = "Streak", width = 56, justify = "RIGHT" } },
        mineTitle = "Personal record", mineRows = 5,
        mineCols = { { label = "All time", width = 140 }, { label = "", justify = "RIGHT" } } })
    P.tabs = UI:Segment(P.lb, 140, { { "today", "Today" }, { "all", "Streaks" } }, function(v)
        P.which = v
        P:FillSide()
    end)
    P.tabs:SetPoint("TOPLEFT", P.lb.bar, "BOTTOMLEFT", 2, -3)
    P.lb.body:ClearAllPoints()
    P.lb.body:SetPoint("TOPLEFT", P.lb.bar, "BOTTOMLEFT", 0, -30)
    P.lb.body:SetPoint("BOTTOMRIGHT")
    local body = P.board.body

    local gridW = W().LETTERS * TILE + (W().LETTERS - 1) * TILE_GAP
    local gridH = W().TRIES * TILE + (W().TRIES - 1) * TILE_GAP
    local keysW = 10 * KEY_W + 9 * KEY_GAP
    local keysH = 3 * KEY_H + 2 * KEY_GAP
    local fullW, fullH = keysW + 2 * PAD, PAD + MODE_H + gridH + NOTE_H + keysH + 8 + LEGEND_H + PAD

    P.play = CreateFrame("Frame", nil, body)
    P.play:SetSize(fullW, fullH)
    P.play:SetPoint("TOP", 0, 0)

    P.modes = newTabs(P.play, keysW, function(v)
        ns.char = ns.char or {}
        ns.char.wdEndless = v == "endless" or nil
        ns:Fire("WORDS_CHANGED")
        P:Focus()
    end)
    P.modes:SetPoint("TOP", 0, -PAD)

    P.input = CreateFrame("EditBox", nil, P.play)
    P.input:SetSize(gridW, 1)
    P.input:SetPoint("TOP", 0, -PAD - MODE_H)
    P.input:SetFontObject(UI.Font("GameFontHighlight"))
    P.input:SetAutoFocus(false)
    P.input:SetMaxLetters(W().LETTERS + 1)
    P.input:SetAlpha(0)
    P.input:EnableMouse(false)

    P.grid = CreateFrame("Button", nil, P.play)
    P.grid:SetSize(gridW, gridH)
    P.grid:SetPoint("TOP", 0, -PAD - MODE_H)
    function P:Focus()
        if endless() or not W():Today().done then self.input:SetFocus() end
    end
    P.grid:SetScript("OnClick", function() P:Focus() end)
    for row = 1, W().TRIES do
        P.tiles[row] = {}
        for i = 1, W().LETTERS do
            local t = box(P.grid, TILE, TILE, "GameFontNormalHuge")
            t:SetPoint("TOPLEFT", (i - 1) * (TILE + TILE_GAP), -(row - 1) * (TILE + TILE_GAP))
            t:RegisterForClicks("LeftButtonUp", "RightButtonUp")
            t:SetScript("OnClick", function()
                if row == #game().tries + 1 then P:Remove(i) end
                P:Focus()
            end)
            P.tiles[row][i] = t
        end
    end

    P.try = UI:Button(P.play, "Try?", TRY_W, function() P:Submit() end)
    P.try:SetSize(TRY_W, 28)
    P.try:Hide()

    P.note = UI:Text(P.play, "GameFontHighlight")
    P.note:SetPoint("TOP", P.grid, "BOTTOM", 0, -4)
    P.note:SetWidth(keysW)
    P.note:SetJustifyH("CENTER")
    P.note:SetWordWrap(false)

    P.board3 = CreateFrame("Frame", nil, P.play)
    P.board3:SetSize(keysW, keysH)
    P.board3:SetPoint("TOP", P.grid, "BOTTOM", 0, -NOTE_H)
    local function press(letter)
        if game().done and (letter ~= "enter" or not endless()) then return end
        if letter == "back" then
            P:Back()
        elseif letter == "enter" then
            P:Submit()
        else
            P:Add(letter)
        end
        P:Focus()
    end
    for r, letters in ipairs(KEYS) do
        local wide = r == 3
        local rowW = #letters * KEY_W + (#letters - 1) * KEY_GAP + (wide and 2 * (WIDE + KEY_GAP) or 0)
        local x = (keysW - rowW) / 2
        local function add(key, w, label)
            local k = box(P.board3, w, KEY_H, #key == 1 and "GameFontNormal" or "GameFontNormalSmall")
            k:SetPoint("TOPLEFT", x, -(r - 1) * (KEY_H + KEY_GAP))
            k.text:SetText(label)
            k:SetScript("OnClick", function() press(key) end)
            local hl = k:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints()
            UI.Shade(hl, "hover")
            P.keys[key] = k
            x = x + w + KEY_GAP
        end
        if wide then add("enter", WIDE, "Enter") end
        for letter in letters:gmatch(".") do add(letter, KEY_W, letter:upper()) end
        if wide then add("back", WIDE, "Delete") end
    end

    P.legend = CreateFrame("Frame", nil, P.play)
    P.legend:SetHeight(LEGEND_H)
    P.legend:SetPoint("TOP", P.board3, "BOTTOM", 0, -8)
    P.legend.items = {}
    for i, l in ipairs(LEGEND) do
        local swatch = box(P.legend, 12, 12)
        swatch:Look(l[1])
        swatch:EnableMouse(false)
        local text = UI:Text(P.legend, "GameFontHighlightSmall", l[2])
        text:SetPoint("LEFT", swatch, "RIGHT", 5, 0)
        P.legend.items[i] = { swatch, text }
    end
    function P.legend:Place()
        local x = 0
        for _, it in ipairs(self.items) do
            it[1]:ClearAllPoints()
            it[1]:SetPoint("LEFT", x, 0)
            x = x + 17 + math.ceil(it[2]:GetStringWidth() or 0) + 16
        end
        self:SetWidth(math.max(1, x - 16))
    end

    function P:Fit()
        if self.compact then
            self.play:SetScale(POP_SCALE)
            if opts.onFit then
                opts.onFit(math.ceil(fullW * POP_SCALE) + (self.showSide and (Parts.GAP + Parts.SIDE_W) or 0),
                    math.ceil(fullH * POP_SCALE) + 24 + 8)
            end
            return
        end
        local w, h = body:GetWidth() or 0, body:GetHeight() or 0
        local scale = math.min(w / fullW, h / fullH, MAX_SCALE)
        if scale ~= scale or scale < 0.5 then scale = 0.5 end
        self.play:SetScale(scale)
    end

    function P:Next()
        for i = 1, W().LETTERS do
            if not self.slots[i] then return i end
        end
    end

    function P:Add(letter)
        local i = self:Next()
        if not i or game().done then return end
        self.slots[i], self.trouble = letter, nil
        self:Paint()
    end

    function P:Remove(i)
        if not self.slots[i] then return end
        self.slots[i], self.trouble = nil, nil
        self:Paint()
    end

    function P:Back()
        for i = W().LETTERS, 1, -1 do
            if self.slots[i] then return self:Remove(i) end
        end
    end

    function P:Submit()
        if endless() and game().done then
            W():NextEndless()
            return self:Focus()
        end
        local word = ""
        for i = 1, W().LETTERS do word = word .. (self.slots[i] or "") end
        local result, why = W():Guess(word, endless())
        if not result then
            self.trouble = TROUBLE[why]
            self:Paint()
            return
        end
        self.slots, self.trouble = {}, nil
        self:Paint()
        if result == "next" or endless() then self:Focus() else self.input:ClearFocus() end
    end

    function P:Note(t)
        if self.trouble then return UI.Hex("warn") .. self.trouble .. "|r" end
        if t.done then
            local word = t.done <= W().TRIES and (UI.Good() .. "Solved|r")
                or ("The word was " .. UI.Hex("gold") .. W():AnswerTo(t):upper() .. "|r")
            if endless() then return word .. UI.Hex("dim") .. "   Enter for the next word|r" end
            local left = W():Left()
            local wait = string.format("%d:%02d", math.floor(left / 3600), math.floor(left % 3600 / 60))
            return word .. UI.Hex("dim") .. "   Next word in " .. wait .. "|r"
        end
        if self.input:HasFocus() then return UI.Hex("dim") .. "Type a word, Escape stops typing|r" end
        return UI.Hex("gold") .. "Click the board to type|r"
    end

    function P:Paint()
        local t = game()
        local turn = t.day or (t.seed .. ":" .. t.at)
        if self.turn and self.turn ~= turn then self.slots, self.trouble = {}, nil end
        self.turn = turn
        self.modes:SetSelected(endless() and "endless" or "daily")
        local answer = W():AnswerTo(t)
        local typing = self.input:HasFocus()
        local spot = self:Next()
        self.cursor = nil
        self.try:Hide()
        for row = 1, W().TRIES do
            local guess = t.tries[row]
            local score = guess and W().Score(guess, answer)
            local current = not t.done and row == #t.tries + 1
            for i = 1, W().LETTERS do
                local tile = self.tiles[row][i]
                local letter = guess and guess:sub(i, i) or (current and self.slots[i]) or ""
                tile.text:SetText(letter:upper())
                UI.Tint(tile.text, "body")
                tile.mark = score and score[i] or nil
                tile:Look(tile.mark or "empty", current and (typing and "active" or "ready") or "edge")
                if current and typing and i == spot then
                    self.cursor = tile
                    tile.text:SetText(self.blink and "" or "_")
                end
            end
            local over = t.done and endless() and row == #t.tries
            if over or (current and not spot) then
                self.try:SetText(over and "Next" or "Try?")
                self.try:ClearAllPoints()
                self.try:SetPoint("LEFT", self.tiles[row][W().LETTERS], "RIGHT", 6, 0)
                self.try:Show()
            end
        end
        local marks = W().Keys(t.tries, answer)
        for key, k in pairs(self.keys) do
            k.mark = marks[key]
            k:Look(marks[key] or "key")
            UI.Tint(k.text, marks[key] == "miss" and "dim" or "body")
        end
        self.board.bar.right:SetText(t.day and ("Word " .. W().Number(t.day)) or "Unranked")
        self.note:SetText(self:Note(t))
        self.legend:Place()
    end

    function P:FillSide()
        self.tabs:SetSelected(self.which)
        local rows, today = {}, self.which == "today"
        self.lbList.labels[3]:SetText(today and "Tries" or "Solved")
        for _, e in ipairs(W():Board(self.which)) do
            local tries = e.n <= W().TRIES and (e.n .. " of " .. W().TRIES) or "Missed"
            rows[#rows + 1] = { tostring(e.place), UI.BoardName(e.key), today and tries or tostring(e.w),
                tostring(e.s), key = e.key, on = Parts.Mine(e.key) }
        end
        self.lbList:Fill(rows, today and "Nobody has finished today's word" or "No words solved yet")
        local s = W():Stats()
        self.mineList:Fill({ { "Streak", tostring(s.streak) }, { "Best streak", tostring(s.best) },
            { "Solved", tostring(s.won) }, { "Played", tostring(s.played) },
            { "Warcraft words", tostring(W():Endless().won or 0) } }, "")
    end

    local function arm(self)
        self:SetText(BLANK)
        self:SetCursorPosition(#BLANK)
    end
    P.input:SetScript("OnTextChanged", function(self)
        local raw = self:GetText() or ""
        if raw == BLANK then return end
        arm(self)
        if raw == "" then return P:Back() end
        for letter in raw:lower():gmatch("%l") do P:Add(letter) end
    end)
    P.input:SetScript("OnEnterPressed", function() P:Submit() end)
    P.input:SetScript("OnEscapePressed", P.input.ClearFocus)
    P.input:SetScript("OnEditFocusGained", function(self)
        arm(self)
        P:Paint()
    end)
    P.input:SetScript("OnEditFocusLost", function() P:Paint() end)

    if opts.compact then
        Parts.SideButton(P, bar, { sideKey = "wdPopBoard" }):SetPoint("LEFT", 0, 0)
    else
        body:SetScript("OnSizeChanged", function() P:Fit() end)
    end
    P.play:SetScript("OnUpdate", function(_, elapsed)
        local typing = P.input:HasFocus()
        if typing and (IsMouseButtonDown("LeftButton") or IsMouseButtonDown("RightButton"))
            and not area:IsMouseOver() then
            P.input:ClearFocus()
        end
        P.acc = (P.acc or 0) + elapsed
        if P.acc < BLINK then return end
        P.acc = 0
        P.blink = not P.blink
        if typing and P.cursor then P.cursor.text:SetText(P.blink and "" or "_") end
        local t = game()
        if t.day and t.day ~= P.turn then
            P:Paint()
            P:FillSide()
        elseif t.done and t.day then
            P.note:SetText(P:Note(t))
        end
    end)
    P.play:SetScript("OnHide", function() P.input:ClearFocus() end)
    local function refresh()
        if not area:IsVisible() then return end
        P:Paint()
        P:FillSide()
    end
    ns.RegisterCallback(P, "WORDS_CHANGED", refresh)
    ns.RegisterCallback(P, "ROSTER_UPDATED", function() if area:IsVisible() then P:FillSide() end end)
    area:HookScript("OnShow", function()
        P:Fit()
        refresh()
    end)
    ns:On("PLAYER_REGEN_DISABLED", function() P.input:ClearFocus() end)
    P:Fit()
    P:Paint()
    P:FillSide()
    return P
end

function UI.WordsPage(area, bar)
    UI.wordsPage = newPage(area, bar)
    return UI.wordsPage
end

function UI:ToggleWords(show)
    local window = Parts.Window({ name = "GHOSTWordFrame", title = "Daily Word", game = "words", place = "wdPlace",
        minWidth = 300, page = newPage }, show)
    if window:IsShown() then window.page:Focus() end
end

SLASH_GHOSTWORD1 = "/dailyword"
SlashCmdList.GHOSTWORD = function() UI:ToggleWords() end
