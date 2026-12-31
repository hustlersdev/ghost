local ADDON, ns = ...
local UI = ns.UI
local Parts = UI.GameParts

local ART = "Interface\\AddOns\\GHOST\\Media\\Pinball\\"
local STRIP = 34
local PAD = 4
local POP_SCALE = 0.85
local MIN_SCALE, MAX_SCALE = 0.6, 1.5
local LIT = 40
local BALL = 18
local FLIPPER = 104
local PULL = 34
local FLASH = 0.12
local NOTE_TIME = 2
local SOUND_GAP = 0.05
local CARD_W = 236
local KEYS = { A = 1, LEFT = 1, D = 2, RIGHT = 2 }
local HELP = { { "Left flipper", "A or left click" }, { "Right flipper", "D or right click" },
    { "Launch", "Hold Space or left click" }, { "Pause", "Escape" } }
local NOTES = { ghost = "Jackpot lit", jackpot = "Jackpot", saved = "Ball saved", mult = "Multiplier up",
    drain = "Ball lost" }
local SOUNDS = {
    flip = { 1115, "U_CHAT_SCROLL_BUTTON" },
    bumper = { 1159, 978 },
    sling = { 235, 7080 },
    target = { 856, "IG_MAINMENU_OPTION_CHECKBOX_ON" },
    lane = { 836, "IG_ABILITY_PAGE_TURN" },
    well = { 120, "LOOT_WINDOW_COIN_SOUND" },
    ghost = { 2562 },
    jackpot = { 888, 124 },
    launch = { 2562 },
    best = { 888, 124 },
}
SOUNDS.tap, SOUNDS.mult, SOUNDS.saved = SOUNDS.target, SOUNDS.ghost, SOUNDS.ghost

local function PB() return ns.Pinball end

local game, runner

local heard = {}
local function sound(name)
    local list = SOUNDS[name]
    if not list or not PlaySound or ns.char.pbQuiet then return false end
    local t = GetTime()
    if heard[name] and t - heard[name] < SOUND_GAP then return false end
    heard[name] = t
    if ns.GetCVar("Sound_EnableAllSound") == "0" or ns.GetCVar("Sound_EnableSFX") == "0" then return false end
    for _, kit in ipairs(list) do
        local id = type(kit) == "number" and kit or (SOUNDKIT and SOUNDKIT[kit])
        if id and pcall(PlaySound, id, "SFX") then return true end
    end
    return false
end

local function smooth(tex)
    if tex.SetSnapToPixelGrid then tex:SetSnapToPixelGrid(false) end
    if tex.SetTexelSnappingBias then tex:SetTexelSnappingBias(0) end
end

local function newPage(area, bar, opts)
    opts = opts or {}
    ns.char = ns.char or {}
    local P = { area = area, flash = {}, bumpers = {}, slings = {}, lanes = {}, letters = {}, lamps = {}, flippers = {},
        angle = {}, keyed = {} }
    Parts.Side(P, area, { compact = opts.compact, title = "Pinball", sideKey = "pbPopBoard",
        cols = { { label = "#", width = 30 }, { label = "Name" }, { label = "Score", width = 96, justify = "RIGHT" } },
        mineTitle = "Personal record", mineRows = 3,
        mineCols = { { label = "All time", width = 110 }, { label = "", justify = "RIGHT" } } })
    local body = P.board.body
    local W, H = PB().W, PB().H

    P.play = CreateFrame("Frame", nil, body)
    P.play:SetSize(W, STRIP + H)
    P.play:SetPoint("TOP", 0, -PAD)
    P.strip = CreateFrame("Frame", nil, P.play)
    P.strip:SetPoint("TOPLEFT")
    P.strip:SetPoint("TOPRIGHT")
    P.strip:SetHeight(STRIP)
    local stripBg = P.strip:CreateTexture(nil, "BACKGROUND")
    stripBg:SetAllPoints()
    UI.MinePaint(stripBg, "lcd")
    P.score = UI:Text(P.strip, "GameFontNormalHuge", "0")
    P.score:SetPoint("LEFT", 10, 0)
    UI.MineText(P.score, "lcdText")
    P.note = UI:Text(P.strip, "GameFontNormal")
    P.note:SetPoint("RIGHT", -10, 0)
    P.note:SetJustifyH("RIGHT")
    UI.Tint(P.note, "gold")

    P.field = CreateFrame("Frame", nil, P.play)
    P.field:SetPoint("TOPLEFT", P.strip, "BOTTOMLEFT")
    P.field:SetSize(W, H)
    if P.field.SetClipsChildren then P.field:SetClipsChildren(true) end
    local sheet = P.field:CreateTexture(nil, "BACKGROUND")
    sheet:SetAllPoints()
    sheet:SetTexture(ART .. "Table")
    sheet:SetTexCoord(0, 1, 0, H * 1.6 / 1024)

    local function place(tex, x, y)
        tex:ClearAllPoints()
        tex:SetPoint("CENTER", P.field, "TOPLEFT", x, -y)
    end

    local function lit(cell, x, y, h, flip)
        local tex = P.field:CreateTexture(nil, "BORDER")
        tex:SetTexture(ART .. "Lit")
        local col, row = cell % 4, math.floor(cell / 4)
        local l, r = (col * 64 + 2) / 256, (col * 64 + 62) / 256
        if flip then l, r = r, l end
        tex:SetTexCoord(l, r, (row * 64 + 2) / 256, (row * 64 + 62) / 256)
        tex:SetSize(LIT, h or LIT)
        place(tex, x, y)
        tex:Hide()
        return tex
    end

    for i, b in ipairs(PB().BUMPERS) do P.bumpers[i] = lit(0, b.x, b.y) end
    for i, l in ipairs(PB().LANES) do P.lanes[i] = lit(1, l.x, l.y) end
    P.well = lit(2, PB().WELL.x, PB().WELL.y)
    P.arrow = lit(3, PB().ARROW.x, PB().ARROW.y)
    for i, t in ipairs(PB().TARGETS) do P.letters[i] = lit(3 + i, t.x + 19, t.y) end
    for i, l in ipairs(PB().LAMPS) do P.lamps[i] = lit(8 + i, l.x, l.y) end
    P.slings[1] = lit(14, 71.5, 420, 72)
    P.slings[2] = lit(14, 292 - 71.5, 420, 72, true)

    P.gate = P.field:CreateTexture(nil, "BORDER")
    P.gate:SetSize(3, 14)
    UI.MinePaint(P.gate, "light")
    place(P.gate, 296, 141)
    P.knob = P.field:CreateTexture(nil, "BORDER")
    P.knob:SetSize(18, 6)
    UI.MinePaint(P.knob, "light")
    P.rod = P.field:CreateTexture(nil, "BORDER", nil, -1)
    P.rod:SetWidth(5)
    P.rod:SetPoint("TOP", P.knob, "BOTTOM")
    P.rod:SetPoint("BOTTOM", P.field, "BOTTOMLEFT", PB().PLUNGER.x, 0)
    UI.MinePaint(P.rod, "tile")

    for i, f in ipairs(PB().FLIPPERS) do
        local tex = P.field:CreateTexture(nil, "ARTWORK")
        tex:SetTexture(ART .. "Flipper")
        tex:SetSize(FLIPPER, FLIPPER)
        smooth(tex)
        place(tex, f.x, f.y)
        P.flippers[i] = tex
    end
    P.ball = P.field:CreateTexture(nil, "ARTWORK", nil, 2)
    P.ball:SetTexture(ART .. "Ball")
    P.ball:SetSize(BALL, BALL)
    smooth(P.ball)

    P.card = CreateFrame("Frame", nil, P.field)
    P.card:SetFrameLevel(P.field:GetFrameLevel() + 5)
    P.card:SetPoint("CENTER", P.field, "TOPLEFT", 146, -262)
    P.card:EnableMouse(true)
    local edge = P.card:CreateTexture(nil, "BACKGROUND", nil, -2)
    edge:SetAllPoints()
    UI.MinePaint(edge, "light")
    local face = P.card:CreateTexture(nil, "BACKGROUND", nil, -1)
    face:SetPoint("TOPLEFT", 1, -1)
    face:SetPoint("BOTTOMRIGHT", -1, 1)
    UI.MinePaint(face, "board")
    P.card.title = UI:Text(P.card, "GameFontNormalLarge")
    P.card.title:SetPoint("TOP", 0, -12)
    P.card.line = UI:Text(P.card, "GameFontHighlight")
    P.card.line:SetPoint("TOP", P.card.title, "BOTTOM", 0, -6)
    P.card.keys = {}
    for i, h in ipairs(HELP) do
        local left = UI:Text(P.card, "GameFontNormal", h[1])
        left:SetPoint("TOPLEFT", 14, -40 - (i - 1) * 18)
        local right = UI:Text(P.card, "GameFontHighlight", h[2])
        right:SetPoint("LEFT", left, "LEFT", 82, 0)
        P.card.keys[i] = { left, right }
    end
    P.card.button = UI:Button(P.card, "Play", 90, function() P:Press() end)
    P.card.button:SetPoint("BOTTOM", 0, 12)

    P.keys = CreateFrame("Frame", nil, P.play)
    P.keys:SetSize(1, 1)
    P.keys:SetPoint("TOPLEFT")
    P.keys:EnableKeyboard(false)

    function P:Fit()
        if opts.compact then
            self.play:SetScale(POP_SCALE)
            if opts.onFit then
                opts.onFit(math.ceil(W * POP_SCALE) + (self.showSide and (Parts.GAP + Parts.SIDE_W) or 0),
                    math.ceil((STRIP + H + PAD) * POP_SCALE) + 24 + 8)
            end
            return
        end
        local w, h = body:GetWidth() or 0, body:GetHeight() or 0
        local scale = math.min(w / W, h / (STRIP + H + 2 * PAD), MAX_SCALE)
        if scale ~= scale or scale < MIN_SCALE then scale = MIN_SCALE end
        self.play:SetScale(scale)
    end

    function P:Running() return runner == self end

    function P:Lamps()
        local g = game
        for i, tex in ipairs(self.lanes) do tex:SetShown(g ~= nil and g.lanes[i]) end
        for i, tex in ipairs(self.letters) do tex:SetShown(g ~= nil and g.letters[i]) end
        for i, tex in ipairs(self.lamps) do tex:SetShown(g ~= nil and g.mult > i) end
        self.well:SetShown(g ~= nil and g.jackpot)
        self.arrow:SetShown(g ~= nil and g.jackpot)
    end

    function P:Head()
        local g = game
        local score = g and g.score or 0
        if score ~= self.shownScore then
            self.shownScore = score
            self.score:SetText(PB().Format(score))
        end
        local note = self.noteText or (g and "Ball " .. g.number .. " of " .. PB().BALLS) or ""
        if note ~= self.shownNote then
            self.shownNote = note
            self.note:SetText(note)
        end
    end

    function P:Draw()
        local g = game
        local rest = PB().FLIPPER.rest
        for i, tex in ipairs(self.flippers) do
            local a = g and g.flip[i] or rest
            if a ~= self.angle[i] then
                self.angle[i] = a
                tex:SetRotation(i == 1 and -a or math.pi + a)
            end
        end
        local charge = g and g.charge or 0
        if charge ~= self.shownCharge then
            self.shownCharge = charge
            self.knob:ClearAllPoints()
            self.knob:SetPoint("TOP", self.field, "TOPLEFT", PB().PLUNGER.x, -(PB().PLUNGER.y + PULL * charge))
        end
        self.ball:SetShown(g ~= nil and g.state == "play")
        if g then self.ball:SetPoint("CENTER", self.field, "TOPLEFT", g.ball.x, -(g.ball.y + PULL * charge)) end
    end

    function P:Card()
        local g, card = game, self.card
        card:SetShown(not self:Running())
        if self:Running() then return end
        local over = g ~= nil and g.state == "over"
        local help = not over
        card.title:SetText(over and "Game over" or (g and "Paused" or "Pinball"))
        card.line:SetText(over and (g.best and "New best " or "Score ") .. PB().Format(g.score) or "")
        for _, row in ipairs(card.keys) do
            row[1]:SetShown(help)
            row[2]:SetShown(help)
        end
        card.button:SetText(over and "Play again" or (g and "Resume" or "Play"))
        UI.FitButton(card.button)
        card:SetSize(CARD_W, help and 40 + #HELP * 18 + 48 or 104)
    end

    function P:Paint()
        self:Lamps()
        self:Head()
        self:Draw()
        self:Card()
    end

    function P:Flash(tex)
        self.flash[tex] = FLASH
        tex:Show()
    end

    function P:Events()
        local g = game
        for i = 1, g.events do
            local kind, n = g.kinds[i], g.which[i]
            sound(kind)
            if kind == "bumper" then
                self:Flash(self.bumpers[n])
            elseif kind == "sling" then
                self:Flash(self.slings[n])
            elseif NOTES[kind] then
                self.noteText, self.noteLeft = NOTES[kind], NOTE_TIME
            end
        end
        g.events = 0
        self:Lamps()
        if g.state == "over" then
            g.best = PB():Finished(g)
            if g.best then sound("best") end
            self.noteText = nil
            self:Stop()
        end
    end

    function P:Tick(elapsed)
        local g = game
        if GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus() then return self:Stop() end
        PB().Advance(g, elapsed)
        if g.events > 0 then self:Events() end
        for tex, left in pairs(self.flash) do
            left = left - elapsed
            if left <= 0 then
                self.flash[tex] = nil
                tex:Hide()
            else
                self.flash[tex] = left
            end
        end
        if self.noteLeft then
            self.noteLeft = self.noteLeft - elapsed
            if self.noteLeft <= 0 then self.noteText, self.noteLeft = nil, nil end
        end
        self:Head()
        self:Draw()
        if self:Running() and not self.noteLeft and not next(self.flash) and PB().Idle(g) then self:Sleep() end
    end

    local function loop(_, elapsed) P:Tick(elapsed) end

    function P:Wake()
        if self.awake or not self:Running() then return end
        self.awake = true
        self.play:SetScript("OnUpdate", loop)
    end

    function P:Sleep()
        self.awake = false
        self.play:SetScript("OnUpdate", nil)
    end

    function P:Stop()
        self:Sleep()
        if not self:Running() then return end
        runner = nil
        self.keys:EnableKeyboard(false)
        for key in pairs(self.keyed) do self.keyed[key] = nil end
        for tex in pairs(self.flash) do
            tex:Hide()
            self.flash[tex] = nil
        end
        if game then PB().Release(game) end
        self:Paint()
    end

    function P:Run()
        if runner and runner ~= self then runner:Stop() end
        runner = self
        local keys = self.keys
        if not InCombatLockdown() then
            if keys.SetPropagateKeyboardInput then keys:SetPropagateKeyboardInput(true) end
            keys:EnableKeyboard(true)
        end
        self:Paint()
        self:Wake()
    end

    function P:Press()
        if not game or game.state == "over" then
            game, self.noteText, self.noteLeft = PB().New(), nil, nil
        end
        self:Run()
    end

    function P:NewGame()
        if game and game.state ~= "over" and game.score > 0 then
            game.state = "over"
            PB():Finished(game)
        end
        game = nil
        self:Press()
    end

    function P:Input(side, on)
        if not self:Running() then return end
        PB().Flip(game, side, on)
        self:Wake()
    end

    function P:Launch(on)
        if not self:Running() then return false end
        local took = PB().Charge(game, on)
        self:Wake()
        return took
    end

    P.keys:SetScript("OnKeyDown", function(self, key)
        local side = KEYS[key]
        local ours = P:Running() and (side ~= nil or key == "SPACE" or key == "ESCAPE")
        if self.SetPropagateKeyboardInput and not InCombatLockdown() then self:SetPropagateKeyboardInput(not ours) end
        if not ours or P.keyed[key] then return end
        if key == "ESCAPE" then
            P:Stop()
            return Parts.Deselect()
        end
        P.keyed[key] = true
        if side then P:Input(side, true) else P:Launch(true) end
    end)
    P.keys:SetScript("OnKeyUp", function(_, key)
        if not P.keyed[key] then return end
        P.keyed[key] = nil
        local side = KEYS[key]
        if not side then return P:Launch(false) end
        for other in pairs(P.keyed) do
            if KEYS[other] == side then return end
        end
        P:Input(side, false)
    end)
    P.play:EnableMouse(true)
    P.play:SetScript("OnMouseDown", function(_, button)
        if button == "LeftButton" then
            if not P:Launch(true) then P:Input(1, true) end
        elseif button == "RightButton" then
            P:Input(2, true)
        end
    end)
    P.play:SetScript("OnMouseUp", function(_, button)
        if button == "LeftButton" then
            P:Launch(false)
            P:Input(1, false)
        elseif button == "RightButton" then
            P:Input(2, false)
        end
    end)
    P.play:SetScript("OnHide", function() P:Stop() end)

    function P:FillSide()
        local rows = {}
        for _, e in ipairs(PB():Board()) do
            rows[#rows + 1] = { tostring(e.place), UI.BoardName(e.key), PB().Format(e.s), key = e.key,
                on = Parts.Mine(e.key) }
        end
        self.lbList:Fill(rows, "No scores yet")
        local best, played, last, at = PB():Record()
        local none = UI.Hex("dim") .. "None|r"
        self.mineList:Fill({ { "Best", best and PB().Format(best) or none, tip = at and function(tt)
            tt:SetText("Best", 1, 1, 1)
            tt:AddLine(UI.Hex("dim") .. "Set " .. UI.LogTime(at) .. "|r")
        end or nil }, { "Last game", last and PB().Format(last) or none }, { "Played", tostring(played) } }, "")
    end

    P.muteBtn = UI:FlatButton(bar, "Sound on", 70, function()
        ns.char.pbQuiet = not ns.char.pbQuiet or nil
        P:Mute()
    end)
    function P:Mute()
        self.muteBtn:SetText(ns.char.pbQuiet and "Muted" or "Sound on")
        UI.FitButton(self.muteBtn)
    end
    P:Mute()
    Parts.Tip(P.muteBtn, "Pinball sounds", "Click to mute or unmute|nLoudness follows the game's Sound Effects volume")
    if opts.compact then
        local side = Parts.SideButton(P, bar, { sideKey = "pbPopBoard" })
        side:SetPoint("LEFT", 0, 0)
        P.muteBtn:SetPoint("LEFT", side, "RIGHT", 8, 0)
    else
        P.newBtn = UI:Button(bar, "New game", 90, function() P:NewGame() end)
        UI.FitButton(P.newBtn)
        P.newBtn:SetPoint("LEFT", 8, 0)
        Parts.Tip(P.newBtn, "New game", "Ends the current game and keeps its score")
        P.muteBtn:SetPoint("LEFT", P.newBtn, "RIGHT", 8, 0)
        body:SetScript("OnSizeChanged", function() P:Fit() end)
    end

    ns.RegisterCallback(P, "PINBALL_CHANGED", function()
        if not area:IsVisible() then return end
        P:FillSide()
        if not P:Running() then P:Paint() end
    end)
    ns.RegisterCallback(P, "ROSTER_UPDATED", function() if area:IsVisible() then P:FillSide() end end)
    area:HookScript("OnShow", function()
        P:Fit()
        P:Mute()
        P:Paint()
        P:FillSide()
    end)
    ns:On("PLAYER_REGEN_DISABLED", function() P:Stop() end)
    P:Fit()
    P:Paint()
    P:FillSide()
    return P
end

function UI.PinballGame() return game end

function UI.PinballPage(area, bar)
    UI.pinballPage = newPage(area, bar)
    return UI.pinballPage
end

function UI:TogglePinball(show)
    return Parts.Window({ name = "GHOSTPinballFrame", title = "Pinball", game = "pinball", place = "pbPlace",
        minWidth = 288, page = newPage }, show)
end

SLASH_GHOSTPINBALL1 = "/pinball"
SlashCmdList.GHOSTPINBALL = function() UI:TogglePinball() end
