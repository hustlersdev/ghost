local ADDON, ns = ...
local UI = ns.UI
local Parts = UI.GameParts
local tip = Parts.Tip

local ART = "Interface\\AddOns\\GHOST\\Media\\Crypt\\Stone"
local GHOST_ART = "Interface\\AddOns\\GHOST\\Media\\Mines\\Ghost"
local CELL, MINI = 24, 16
local PAD, GAP = 12, 12
local INFO_W = 104
local SLOT_H = 48
local POP_SCALE = 0.85
local MAX_SCALE = 1.4
local HOLD_FIRST, HOLD_NEXT = 0.17, 0.045
local LONGEST = 0.25
local FLASH = 0.25
local HINT = 0.25
local KEYS = { LEFT = "left", RIGHT = "right", DOWN = "down", UP = "turn", X = "turn", Z = "back", SPACE = "drop",
    C = "keep", P = "pause" }
local HELP = { { "Left, Right", "Move" }, { "Up", "Turn right" }, { "Z", "Turn left" }, { "Down", "Fall faster" },
    { "Space", "Drop" }, { "C", "Keep for later" }, { "P", "Pause" } }
local HELP_ROW = 20

local function C() return ns.Crypt end

local function typing() return GetCurrentKeyBoardFocus ~= nil and GetCurrentKeyBoardFocus() ~= nil end

local function stone(tex, id)
    tex:SetTexture(id == C().GHOST and GHOST_ART or (ART .. id))
end

local function newPage(area, bar, opts)
    opts = opts or {}
    local P = { area = area, cells = {}, piece = {}, hint = {}, flash = {}, held = {} }
    Parts.Side(P, area, { compact = opts.compact, title = "Cryptfall", sideKey = "cfPopBoard",
        cols = { { label = "#", width = 30 }, { label = "Name" }, { label = "Rows", width = 50, justify = "RIGHT" },
            { label = "Score", width = 72, justify = "RIGHT" } },
        mineTitle = "Personal record", mineRows = 5,
        mineCols = { { label = "All time", width = 140 }, { label = "", justify = "RIGHT" } } })
    local body = P.board.body
    local gridW, gridH = C().W * CELL, C().H * CELL
    local fullW, fullH = PAD + gridW + GAP + INFO_W + PAD, PAD + gridH + PAD

    P.play = CreateFrame("Frame", nil, body)
    P.play:SetSize(fullW, fullH)
    P.play:SetPoint("TOP")

    local function box(w, h)
        local f = CreateFrame("Frame", nil, P.play)
        f:SetSize(w, h)
        local edge = f:CreateTexture(nil, "BACKGROUND", nil, 1)
        edge:SetPoint("TOPLEFT", -1, 1)
        edge:SetPoint("BOTTOMRIGHT", 1, -1)
        UI.WordPaint(edge, "edge")
        local fill = f:CreateTexture(nil, "BACKGROUND", nil, 2)
        fill:SetAllPoints()
        UI.WordPaint(fill, "empty")
        return f
    end

    P.grid = box(gridW, gridH)
    P.grid:SetPoint("TOPLEFT", PAD, -PAD)
    for x = 2, C().W, 2 do
        local lane = P.grid:CreateTexture(nil, "BACKGROUND", nil, 3)
        lane:SetSize(CELL, gridH)
        lane:SetPoint("TOPLEFT", (x - 1) * CELL, 0)
        UI.Shade(lane, "lit")
    end
    local function place(tex, x, y)
        tex:ClearAllPoints()
        tex:SetPoint("TOPLEFT", P.grid, "TOPLEFT", (x - 1) * CELL, -(y - 1) * CELL)
    end
    for i = 1, C().W * C().H do
        local t = P.grid:CreateTexture(nil, "BORDER")
        t:SetSize(CELL, CELL)
        place(t, (i - 1) % C().W + 1, math.floor((i - 1) / C().W) + 1)
        t:Hide()
        P.cells[i] = t
    end
    for i = 1, 4 do
        P.hint[i] = P.grid:CreateTexture(nil, "ARTWORK")
        P.hint[i]:SetSize(CELL, CELL)
        P.hint[i]:SetAlpha(HINT)
        P.piece[i] = P.grid:CreateTexture(nil, "ARTWORK", nil, 2)
        P.piece[i]:SetSize(CELL, CELL)
        P.flash[i] = P.grid:CreateTexture(nil, "OVERLAY")
        P.flash[i]:SetSize(gridW, CELL)
        UI.WordPaint(P.flash[i], "active")
        P.flash[i]:Hide()
    end

    local function slot(parent, y)
        local s = CreateFrame("Frame", nil, parent)
        s:SetSize(INFO_W, SLOT_H)
        s:SetPoint("TOPLEFT", 0, -y)
        s.cells = {}
        for i = 1, 4 do
            s.cells[i] = s:CreateTexture(nil, "ARTWORK")
            s.cells[i]:SetSize(MINI, MINI)
        end
        function s:Set(id)
            local cells = id and C().Cells(id) or {}
            local left, right, top, low = 9, 0, 9, 0
            for _, c in ipairs(cells) do
                left, right = math.min(left, c[1]), math.max(right, c[1] + 1)
                top, low = math.min(top, c[2]), math.max(low, c[2] + 1)
            end
            for i, tex in ipairs(self.cells) do
                local c = cells[i]
                tex:SetShown(c ~= nil)
                if c then
                    stone(tex, id)
                    tex:ClearAllPoints()
                    tex:SetPoint("TOPLEFT", self, "CENTER", (c[1] - (left + right) / 2) * MINI,
                        ((top + low) / 2 - c[2]) * MINI)
                end
            end
        end
        return s
    end
    local function heading(text, above, gap)
        local fs = UI:Text(P.play, "GameFontNormal", text)
        if above then
            fs:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -gap)
        else
            fs:SetPoint("TOPLEFT", P.grid, "TOPRIGHT", GAP, 0)
        end
        UI.Accent(fs)
        return fs
    end
    local nextHead = heading("Next")
    P.nextBox = box(INFO_W, C().NEXT * SLOT_H)
    P.nextBox:SetPoint("TOPLEFT", nextHead, "BOTTOMLEFT", 0, -5)
    P.nexts = {}
    for i = 1, C().NEXT do P.nexts[i] = slot(P.nextBox, (i - 1) * SLOT_H) end
    local keepHead = heading("Kept", P.nextBox, 12)
    P.keepBox = box(INFO_W, SLOT_H)
    P.keepBox:SetPoint("TOPLEFT", keepHead, "BOTTOMLEFT", 0, -5)
    P.kept = slot(P.keepBox, 0)
    P.nums = {}
    local above = P.keepBox
    for _, n in ipairs({ { "score", "Score" }, { "rows", "Rows" }, { "level", "Level" } }) do
        local head = heading(n[2], above, 12)
        local value = UI:Text(P.play, "GameFontHighlightLarge", "0")
        value:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -3)
        P.nums[n[1]], above = value, value
    end

    P.cover = CreateFrame("Frame", nil, P.grid)
    P.cover:SetAllPoints()
    P.cover:SetFrameLevel((P.grid:GetFrameLevel() or 1) + 5)
    local shade = P.cover:CreateTexture(nil, "BACKGROUND")
    shade:SetAllPoints()
    UI.WordPaint(shade, "empty")
    shade:SetAlpha(0.86)
    P.head = UI:Text(P.cover, "GameFontNormalHuge")
    P.head:SetPoint("TOP", 0, -34)
    P.head:SetWidth(gridW - 12)
    P.head:SetJustifyH("CENTER")
    UI.Accent(P.head)
    P.note = UI:Text(P.cover, "GameFontHighlightMedium")
    P.note:SetPoint("TOP", P.head, "BOTTOM", 0, -10)
    P.note:SetWidth(gridW - 20)
    P.note:SetJustifyH("CENTER")
    P.go = UI:Button(P.cover, "Play", 120, function() P:Play() end)
    P.go:SetHeight(28)
    P.go:SetPoint("TOP", P.note, "BOTTOM", 0, -14)
    P.help = CreateFrame("Frame", nil, P.cover)
    P.help:SetSize(gridW - 24, #HELP * HELP_ROW)
    P.help:SetPoint("BOTTOM", 0, 70)
    for i, h in ipairs(HELP) do
        local key = UI:Text(P.help, "GameFontNormal", h[1])
        key:SetPoint("TOPLEFT", 0, -(i - 1) * HELP_ROW)
        UI.Tint(key, "gold")
        local what = UI:Text(P.help, "GameFontHighlight", h[2])
        what:SetPoint("TOPRIGHT", 0, -(i - 1) * HELP_ROW)
        what:SetJustifyH("RIGHT")
    end
    P.ghost = P.cover:CreateTexture(nil, "ARTWORK")
    P.ghost:SetSize(30, 30)
    P.ghost:SetPoint("BOTTOMLEFT", 12, 20)
    P.ghost:SetTexture(GHOST_ART)
    P.ghostText = UI:Text(P.cover, "GameFontHighlightSmall", "A ghost comes every 10 rows and fills a buried gap")
    P.ghostText:SetPoint("LEFT", P.ghost, "RIGHT", 8, 0)
    P.ghostText:SetWidth(gridW - 12 - 30 - 8 - 8)
    P.ghostText:SetJustifyH("LEFT")

    P.keys = CreateFrame("Frame", nil, P.play)
    P.keys:SetSize(1, 1)
    P.keys:SetPoint("TOPLEFT")
    P.keys:Hide()
    P.keys:EnableKeyboard(true)

    function P:Driving()
        return C().driver == self and C():Game().state == "playing"
    end

    function P:Play()
        if InCombatLockdown() then
            self.trouble = true
            return self:Paint()
        end
        self.trouble = nil
        if C().driver and C().driver ~= self then C().driver:Stop() end
        C().driver = self
        C():Start()
        self:Listen()
    end

    function P:NewGame()
        if InCombatLockdown() then
            self.trouble = true
            return self:Paint()
        end
        self:Stop()
        C():Fresh()
        self:Play()
    end

    function P:Listen()
        wipe(self.held)
        self.dir, self.flashed = nil, nil
        for _, t in ipairs(self.flash) do t:Hide() end
        self.keys:Show()
        self:Paint()
    end

    function P:Quiet()
        wipe(self.held)
        self.dir, self.flashed = nil, nil
        for _, t in ipairs(self.flash) do t:Hide() end
        self.keys:Hide()
    end

    function P:Stop()
        if C().driver ~= self then return end
        C().driver = nil
        C():Pause()
        self:Quiet()
        self:Paint()
    end

    function P:Settled(gone)
        for i, t in ipairs(self.flash) do
            t:SetShown(gone[i] ~= nil)
            if gone[i] then place(t, 1, gone[i]) end
        end
        self.flashed = #gone > 0 and FLASH or nil
        local g = C():Game()
        if g.state == "over" then
            C().driver = nil
            self:Quiet()
            C():Finished(g)
        end
        self:Paint()
    end

    function P:Do(action)
        local g = C():Game()
        if action == "left" or action == "right" then
            self.dir, self.hold = action == "left" and -1 or 1, -HOLD_FIRST
            if C().Move(g, self.dir) then self:PaintPiece() end
        elseif action == "turn" or action == "back" then
            if C().Turn(g, action == "turn" and 1 or -1) then self:PaintPiece() end
        elseif action == "drop" then
            self:Settled(C().Drop(g) or {})
        elseif action == "keep" then
            if C().Keep(g) then self:Settled({}) end
        elseif action == "pause" then
            self:Stop()
        end
    end

    local function pass(frame, on)
        if not InCombatLockdown() and frame.SetPropagateKeyboardInput then frame:SetPropagateKeyboardInput(on) end
    end
    P.keys:SetScript("OnKeyDown", function(self, key)
        local action = KEYS[key]
        if not action or not P:Driving() or typing() then return pass(self, true) end
        pass(self, false)
        if P.held[action] then return end
        P.held[action] = true
        P:Do(action)
    end)
    P.keys:SetScript("OnKeyUp", function(self, key)
        local action = KEYS[key]
        if not action or not P.held[action] then return pass(self, true) end
        pass(self, false)
        P.held[action] = nil
        if action == "left" or action == "right" then
            P.dir = P.held.left and -1 or (P.held.right and 1) or nil
            P.hold = -HOLD_FIRST
        end
    end)
    P.keys:SetScript("OnUpdate", function(_, elapsed)
        if not P:Driving() then return P:Quiet() end
        if typing() then return P:Stop() end
        elapsed = math.min(elapsed, LONGEST)
        if P.flashed then
            P.flashed = P.flashed - elapsed
            for _, t in ipairs(P.flash) do
                t:SetAlpha(math.max(0, P.flashed / FLASH))
                if P.flashed <= 0 then t:Hide() end
            end
            if P.flashed <= 0 then P.flashed = nil end
        end
        local g, moved = C():Game(), false
        if P.dir then
            P.hold = P.hold + elapsed
            while P.hold >= HOLD_NEXT do
                P.hold = P.hold - HOLD_NEXT
                moved = C().Move(g, P.dir) or moved
            end
        end
        local changed, gone = C().Step(g, elapsed, P.held.down)
        if gone then
            P:Settled(gone)
        elseif changed or moved then
            P:PaintPiece()
        end
    end)

    function P:PaintPiece()
        local g = C():Game()
        local cells = g.state == "ready" and {} or C().Cells(g.id, g.turn)
        local low = C().Landing(g)
        for i = 1, 4 do
            local c, t, h = cells[i], self.piece[i], self.hint[i]
            local y = c and g.y + c[2] or 0
            t:SetShown(y >= 1)
            h:SetShown(c ~= nil and low > g.y and low + c[2] >= 1)
            if y >= 1 then
                stone(t, g.id)
                place(t, g.x + c[1], y)
            end
            if h:IsShown() then
                stone(h, g.id)
                place(h, g.x + c[1], low + c[2])
            end
        end
    end

    function P:Paint()
        local g = C():Game()
        for i, t in ipairs(self.cells) do
            local id = g.grid[i]
            if t.id ~= id then
                t.id = id
                t:SetShown(id ~= 0)
                if id ~= 0 then stone(t, id) end
            end
        end
        self:PaintPiece()
        for i, s in ipairs(self.nexts) do s:Set(g.queue[i]) end
        self.kept:Set(g.kept)
        self.keepBox:SetAlpha(g.swapped and 0.5 or 1)
        self.nums.score:SetText(C().Format(g.score))
        self.nums.rows:SetText(C().Format(g.rows))
        self.nums.level:SetText(tostring(C().Level(g)))
        self:PaintCover(g)
    end

    function P:PaintCover(g)
        local driving = self:Driving()
        self.cover:SetShown(not driving)
        if driving then return end
        local head, note, go = "Cryptfall", "Fill a row to clear it", "Play"
        if g.state == "paused" or g.state == "playing" then
            head, note, go = "Paused", "The game waits here", "Resume"
        elseif g.state == "over" then
            head, go = "Game over", "Play again"
            note = (g.best and "New best: " or "Score: ") .. C().Format(g.score)
        end
        if self.trouble then note = UI.Hex("warn") .. "Not during combat|r" end
        self.head:SetText(head)
        self.note:SetText(note)
        self.go:SetText(go)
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

    function P:FillSide()
        local rows = {}
        for _, e in ipairs(C():Board()) do
            rows[#rows + 1] = { tostring(e.place), UI.BoardName(e.key), C().Format(e.l), C().Format(e.s),
                key = e.key, on = Parts.Mine(e.key) }
        end
        self.lbList:Fill(rows, "No scores yet")
        local best, bestRows, when = C():Best()
        local s = C():Stats()
        local none = UI.Hex("dim") .. "None|r"
        self.mineList:Fill({ { "Best score", best and C().Format(best) or none, tip = when and function(tt)
            tt:SetText("Best score", 1, 1, 1)
            tt:AddLine(UI.Hex("dim") .. "Set " .. UI.LogTime(when) .. "|r")
        end or nil }, { "Rows that game", bestRows and C().Format(bestRows) or none },
            { "Most rows", C().Format(s.deepest) }, { "All rows", C().Format(s.rows) },
            { "Played", C().Format(s.played) } }, "")
    end

    P.newBtn = UI:Button(bar, "New game", 80, function() P:NewGame() end)
    UI.FitButton(P.newBtn)
    tip(P.newBtn, "New game", "An unfinished game still counts its score")
    P.newBtn:SetPoint("LEFT", opts.compact and 0 or 8, 0)
    if opts.compact then
        Parts.SideButton(P, bar, { sideKey = "cfPopBoard" }):SetPoint("LEFT", P.newBtn, "RIGHT", 6, 0)
    else
        body:SetScript("OnSizeChanged", function() P:Fit() end)
    end

    local function refresh()
        if not area:IsVisible() then return end
        P:Paint()
        P:FillSide()
    end
    ns.RegisterCallback(P, "CRYPT_CHANGED", refresh)
    ns.RegisterCallback(P, "ROSTER_UPDATED", function() if area:IsVisible() then P:FillSide() end end)
    area:HookScript("OnShow", function()
        P.trouble = nil
        P:Fit()
        refresh()
    end)
    area:HookScript("OnHide", function() P:Stop() end)
    ns:On("PLAYER_REGEN_DISABLED", function() P:Stop() end)
    P:Fit()
    P:Paint()
    P:FillSide()
    return P
end

function UI.CryptPage(area, bar)
    UI.cryptPage = newPage(area, bar)
    return UI.cryptPage
end

function UI:ToggleCrypt(show)
    return Parts.Window({ name = "GHOSTCryptFrame", title = "Cryptfall", game = "crypt", place = "cfPlace",
        minWidth = 320, page = newPage }, show)
end

SLASH_GHOSTCRYPT1 = "/cryptfall"
SlashCmdList.GHOSTCRYPT = function() UI:ToggleCrypt() end
