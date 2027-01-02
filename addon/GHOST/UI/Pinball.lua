local ADDON, ns = ...
local UI = ns.UI
local Parts = UI.GameParts

local ART = "Interface\\AddOns\\GHOST\\Media\\Pinball\\"
local STRIP = 34
local PAD = 4
local POP_SCALE = 0.85
local MIN_SCALE, MAX_SCALE = 0.6, 1.5
local PICK_W, PICK_GAP = 150, 6
local LIT = 40
local BALL = 18
local FLIPPER = 104
local PULL = 34
local FLASH = 0.12
local NOTE_TIME = 2
local SOUND_GAP = 0.05
local CARD_W = 236
local BLADE = 14
local TRAIL = 5
local POPS, POP_TIME, POP_RISE, POP_LEAST = 8, 0.9, 26, 100
local GLOWS, GLOW_TIME = 6, 0.3
local PARTY_TIME = 2.5
local CELL = { letter = 0, lane = 5, lamp = 9, bumper = 13, well = 18, arrow = 19, sling = 20, drop = 22, blade = 23,
    glow = 24 }
local KEYS = { A = 1, LEFT = 1, D = 2, RIGHT = 2 }
local HELP = { { "Left flipper", "A or left click" }, { "Right flipper", "D or right click" },
    { "Launch", "Hold Space or left click" }, { "Pause", "Escape" } }
local NOTES = { spell = "Jackpot lit", jackpot = "Jackpot", saved = "Ball saved", mult = "Multiplier up",
    drain = "Ball lost", multi = "Double points" }
local GLOWING = { bumper = 52, boss = 80, slain = 150, target = 46, lane = 40, jackpot = 170, spell = 150, multi = 120,
    gear = 36, well = 60, sling = 44 }
local PARTY = { jackpot = true, spell = true, slain = true, multi = true }
local SOUNDS = {
    flip = { 1115, "U_CHAT_SCROLL_BUTTON" },
    bumper = { 1159, 978 },
    sling = { 235, 7080 },
    target = { 856, "IG_MAINMENU_OPTION_CHECKBOX_ON" },
    lane = { 836, "IG_ABILITY_PAGE_TURN" },
    well = { 120, "LOOT_WINDOW_COIN_SOUND" },
    spell = { 2562 },
    spin = { 1115, "U_CHAT_SCROLL_BUTTON" },
    jackpot = { 888, 124 },
    launch = { 2562 },
    best = { 888, 124 },
}
SOUNDS.mult, SOUNDS.saved, SOUNDS.multi = SOUNDS.spell, SOUNDS.spell, SOUNDS.spell
SOUNDS.boss, SOUNDS.gear, SOUNDS.slain = SOUNDS.bumper, SOUNDS.sling, SOUNDS.jackpot

local function PB() return ns.Pinball end

local games, runner = {}, nil

local function picked()
    ns.char = ns.char or {}
    return PB().Machine(ns.char.pbMachine)
end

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
    local P = { area = area, flash = {}, keyed = {}, pops = {}, glows = {}, trails = {}, angle = {}, blade = {} }
    Parts.Side(P, area, { compact = opts.compact, title = "Pinball", sideKey = "pbPopBoard",
        cols = { { label = "#", width = 30 }, { label = "Name" }, { label = "Score", width = 96, justify = "RIGHT" } },
        mineTitle = "Personal record", mineRows = 3,
        mineCols = { { label = "All time", width = 110 }, { label = "", justify = "RIGHT" } } })
    local body = P.board.body
    local W, H = PB().W, PB().H


    P.play = CreateFrame("Frame", nil, body)
    P.play:SetSize(W, STRIP + H)
    P.play:SetPoint("TOP", opts.compact and 0 or (PICK_W + PAD) / 2, -PAD)
    P.strip = CreateFrame("Frame", nil, P.play)
    P.strip:SetPoint("TOPLEFT")
    P.strip:SetPoint("TOPRIGHT")
    P.strip:SetHeight(STRIP)
    local stripBg = P.strip:CreateTexture(nil, "BACKGROUND")
    stripBg:SetAllPoints()
    UI.MinePaint(stripBg, "lcd")
    P.score = UI:Text(P.strip, "GameFontNormalHuge", "0")
    P.score:SetPoint("LEFT", 10, 0)
    P.note = UI:Text(P.strip, "GameFontNormal")
    P.note:SetPoint("RIGHT", -10, 0)
    P.note:SetJustifyH("RIGHT")
    UI.Tint(P.note, "gold")

    P.field = CreateFrame("Frame", nil, P.play)
    P.field:SetPoint("TOPLEFT", P.strip, "BOTTOMLEFT")
    P.field:SetSize(W, H)
    if P.field.SetClipsChildren then P.field:SetClipsChildren(true) end
    P.sheet = P.field:CreateTexture(nil, "BACKGROUND")
    P.sheet:SetAllPoints()
    P.sheet:SetTexCoord(0, 1, 0, H * 1.6 / 1024)

    local function place(tex, x, y)
        tex:ClearAllPoints()
        tex:SetPoint("CENTER", P.field, "TOPLEFT", x, -y)
    end

    local function spare(list, i, layer, level)
        local tex = list[i]
        if not tex then
            tex = P.field:CreateTexture(nil, layer, nil, level)
            list[i] = tex
        end
        return tex
    end

    local function cut(tex, cell)
        local col, row = cell % 8, math.floor(cell / 8)
        tex:SetTexture(ART .. P.machine.key .. "\\Lit")
        tex:SetTexCoord((col * 64 + 2) / 512, (col * 64 + 62) / 512, (row * 64 + 2) / 256, (row * 64 + 62) / 256)
    end

    local function set(name, cell, spots, draw, layer, level)
        P[name] = P[name] or {}
        for _, tex in ipairs(P[name]) do tex:Hide() end
        for i, spot in ipairs(spots) do
            local tex = spare(P[name], i, layer or "BORDER", level or 0)
            cut(tex, draw and cell or cell + i - 1)
            tex:SetSize(LIT, LIT)
            place(tex, spot.lx or spot.x, spot.ly or spot.y)
            tex:Hide()
            if draw then draw(tex, spot) end
        end
    end

    local function turning(name, file, spots, size, layer, level)
        P[name] = P[name] or {}
        for _, tex in ipairs(P[name]) do tex:Hide() end
        for i, spot in ipairs(spots) do
            local tex = spare(P[name], i, layer, level)
            tex:SetTexture(ART .. P.machine.key .. "\\" .. file)
            tex:SetSize(size(spot), size(spot))
            tex:SetRotation(0)
            smooth(tex)
            place(tex, spot.x, spot.y)
            tex:Show()
        end
    end

    local function light(list, i, layer, level)
        local tex = spare(list, i, layer, level)
        cut(tex, CELL.glow)
        tex:SetBlendMode("ADD")
        UI.PinballTint(tex, P.machine.key)
        return tex
    end

    function P:Load()
        local m = picked()
        if self.machine == m then return end
        self.machine = m
        self.sheet:SetTexture(ART .. m.key .. "\\Table")
        set("letters", CELL.letter, m.targets)
        set("lanes", CELL.lane, m.lanes)
        set("lamps", CELL.lamp, m.lamps)
        set("bumpers", CELL.bumper, m.bumpers)
        set("well", CELL.well, { m.well })
        set("arrow", CELL.arrow, { m.arrow })
        set("slings", CELL.sling, { { x = 71.5, y = 420 }, { x = W - 28 - 71.5, y = 420 } })
        for _, tex in ipairs(self.slings) do tex:SetHeight(72) end
        local drops = {}
        for i, t in ipairs(m.targets) do drops[i] = t.drop and { x = t.x, y = t.y } or nil end
        set("drops", CELL.drop, drops, function(tex) tex:SetSize(26, 26) end, "ARTWORK", -3)
        set("blades", CELL.blade, m.spinners, function(tex, p)
            tex:SetPoint("CENTER", self.field, "TOPLEFT", (p.x1 + p.x2) / 2, -p.y)
            tex:SetSize(p.x2 - p.x1 - 4, BLADE)
            tex:Show()
        end, "ARTWORK", 4)
        turning("pools", "Toy", m.pool and { m.pool } or {}, function(p) return p.r * 2 + 4 end, "BORDER", 1)
        turning("gears", "Toy", m.gears, function(g) return g.r * 2.2 end, "ARTWORK", -2)
        turning("boss", "Toy", m.boss and { m.boss } or {}, function(b) return b.size end,
            "ARTWORK", 1)
        turning("flippers", "Flipper", m.flippers, function(f) return FLIPPER * f.length / 44 end, "ARTWORK", 0)
        self.bulbs = self.bulbs or {}
        for i, b in ipairs(m.bulbs) do
            local tex = light(self.bulbs, i, "BORDER", 2)
            tex:SetSize(22, 22)
            place(tex, b.x, b.y)
        end
        for i = 1, GLOWS do light(self.glows, i, "ARTWORK", 5):Hide() end
        for i = 1, TRAIL * PB().MOST_BALLS do light(self.trails, i, "ARTWORK", 1):Hide() end
        UI.PinballTint(self.wash, m.key, true)
        UI.PinballText(self.score, m.key)
        self.angle, self.blade, self.chase, self.shownCharge = {}, {}, nil, nil
        self.board.bar.title:SetText(m.name)
        self.lb.bar.right:SetText(m.name)
    end

    P.wash = P.field:CreateTexture(nil, "OVERLAY")
    P.wash:SetAllPoints()
    P.wash:SetBlendMode("ADD")
    P.wash:SetAlpha(0)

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

    P.balls = {}
    for i = 1, PB().MOST_BALLS do
        local tex = P.field:CreateTexture(nil, "ARTWORK", nil, 3)
        tex:SetTexture(ART .. "Ball")
        tex:SetSize(BALL, BALL)
        smooth(tex)
        P.balls[i] = tex
    end
    P.ball = P.balls[1]

    P.over = CreateFrame("Frame", nil, P.field)
    P.over:SetAllPoints()
    P.over:SetFrameLevel(P.field:GetFrameLevel() + 2)
    for i = 1, POPS do
        local fs = UI:Text(P.over, "GameFontNormal")
        fs:Hide()
        P.pops[i] = { text = fs, left = 0 }
    end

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
    P.card.line:SetWidth(CARD_W - 24)
    P.card.line:SetJustifyH("CENTER")
    P.card.keys = {}
    for i, h in ipairs(HELP) do
        local left = UI:Text(P.card, "GameFontNormal", h[1])
        left:SetPoint("TOPLEFT", 14, -74 - (i - 1) * 18)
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

    function P:Pick(key)
        if key == picked().key then return end
        if runner then runner:Stop() end
        ns.char.pbMachine = key
        self.noteText, self.noteLeft = nil, nil
        self:Load()
        self:Paint()
        self:FillSide()
    end

    if opts.compact then
        local function step(by)
            local list = PB().MACHINES
            for i, m in ipairs(list) do
                if m == P.machine then return P:Pick(list[(i - 1 + by) % #list + 1].key) end
            end
        end
        P.chooser = {}
        for i, side in ipairs({ "next", "prev" }) do
            local b = UI:FlatButton(P.board.bar, i == 1 and ">" or "<", 26, function() step(i == 1 and 1 or -1) end)
            b:SetHeight(18)
            b:SetPoint("RIGHT", -3 - (i - 1) * 30, 0)
            P.chooser[side] = b
        end
        Parts.Tip(P.chooser.prev, "Previous machine")
        Parts.Tip(P.chooser.next, "Next machine")
    else
        P.picker = CreateFrame("Frame", nil, body)
        P.picker:SetPoint("TOPLEFT", PAD, -PAD)
        P.picker:SetPoint("BOTTOMLEFT", PAD, PAD)
        P.picker:SetWidth(PICK_W)
        P.picks = {}
        for i, m in ipairs(PB().MACHINES) do
            local b = CreateFrame("Button", nil, P.picker)
            b.key = m.key
            b.edge = b:CreateTexture(nil, "BACKGROUND")
            b.edge:SetAllPoints()
            b.face = b:CreateTexture(nil, "BACKGROUND", nil, 1)
            b.face:SetPoint("TOPLEFT", 1, -1)
            b.face:SetPoint("BOTTOMRIGHT", -1, 1)
            UI.MinePaint(b.face, "lcd")
            b.art = b:CreateTexture(nil, "BORDER")
            b.art:SetPoint("TOPLEFT", 1, -1)
            b.art:SetPoint("BOTTOMRIGHT", -1, 38)
            b.art:SetTexture(ART .. m.key .. "\\Table")
            b.name = UI:Text(b, "GameFontNormal", m.name)
            b.name:SetPoint("BOTTOMLEFT", 8, 20)
            b.best = UI:Text(b, "GameFontHighlightSmall")
            b.best:SetPoint("BOTTOMLEFT", 8, 6)
            b.hl = b:CreateTexture(nil, "HIGHLIGHT")
            b.hl:SetAllPoints()
            UI.Shade(b.hl, "hover")
            b:SetScript("OnClick", function() P:Pick(m.key) end)
            P.picks[i] = b
        end
    end

    function P:Picks()
        for _, b in ipairs(self.picks or {}) do
            local on, best, g = b.key == self.machine.key, PB():Record(b.key), games[b.key]
            UI.MinePaint(b.edge, on and "light" or "dark")
            if on then UI.Accent(b.name) else UI.Tint(b.name, "body") end
            if g and g.state == "play" and not (on and self:Running()) then
                b.best:SetText("Paused at " .. PB().Format(g.score))
            else
                b.best:SetText(best and "Best " .. PB().Format(best) or "Not played yet")
            end
        end
    end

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
        local scale = math.min((w - PICK_W - 3 * PAD) / W, h / (STRIP + H + 2 * PAD), MAX_SCALE)
        if scale ~= scale or scale < MIN_SCALE then scale = MIN_SCALE end
        self.play:SetScale(scale)
        self.play:SetPoint("TOP", (PICK_W + PAD) / 2 / scale, -PAD / scale)
        local tall = math.max(72, math.min(150, math.floor((h - 2 * PAD - 3 * PICK_GAP) / #self.picks)))
        local span = (tall - 39) / (PICK_W - 2) * W
        for i, b in ipairs(self.picks) do
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", 0, -(i - 1) * (tall + PICK_GAP))
            b:SetSize(PICK_W, tall)
            b.art:SetTexCoord(0, 1, (210 - span / 2) * 1.6 / 1024, (210 + span / 2) * 1.6 / 1024)
        end
    end

    function P:Running() return runner == self end

    function P:Lamps()
        local g = games[self.machine.key]
        for i in ipairs(self.machine.lanes) do self.lanes[i]:SetShown(g ~= nil and g.lanes[i]) end
        for i, t in ipairs(self.machine.targets) do
            self.letters[i]:SetShown(g ~= nil and g.letters[i])
            if t.drop then self.drops[i]:SetShown(g == nil or not g.letters[i]) end
        end
        for i, tex in ipairs(self.lamps) do tex:SetShown(g ~= nil and g.mult > i) end
        self.well[1]:SetShown(g ~= nil and g.jackpot)
        self.arrow[1]:SetShown(g ~= nil and g.jackpot)
    end

    function P:Chase()
        local g = games[self.machine.key]
        local wild = self.party ~= nil or (g ~= nil and #g.balls > 1)
        local beat = math.floor((g and g.clock or 0) * (wild and 14 or 5))
        if beat == self.chase then return end
        self.chase = beat
        for i in ipairs(self.machine.bulbs) do
            if wild then
                self.bulbs[i]:SetShown((i + beat) % 2 == 0)
            else
                self.bulbs[i]:SetShown((i - beat) % 5 < 2)
            end
        end
        if g and g.jackpot then self.arrow[1]:SetShown(beat % 2 == 0) end
    end

    function P:Head()
        local g = games[self.machine.key]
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
        local g, m = games[self.machine.key], self.machine
        local rest = PB().FLIPPER.rest
        for i, f in ipairs(m.flippers) do
            local a = g and g.flip[i] or rest
            if a ~= self.angle[i] then
                self.angle[i] = a
                self.flippers[i]:SetRotation(f.side == 1 and -a or math.pi + a)
            end
        end
        for i in ipairs(m.spinners) do
            local phase = g and g.phase[i] or 0
            if phase ~= self.blade[i] then
                self.blade[i] = phase
                self.blades[i]:SetHeight(math.max(2, BLADE * math.abs(math.cos(phase * math.pi))))
            end
        end
        if g then
            for i in ipairs(m.gears) do self.gears[i]:SetRotation(-g.gear[i]) end
            if m.pool then self.pools[1]:SetRotation(g.clock * 1.6) end
        end
        if m.boss then
            local b, toy = g and g.boss or m.boss, self.boss[1]
            toy:SetShown(not g or b.away <= 0)
            toy:SetPoint("CENTER", self.field, "TOPLEFT", b.x, -b.y)
            UI.PinballHurt(toy, g and b.hits / m.boss.hits or 0)
        end
        local charge = g and g.charge or 0
        if charge ~= self.shownCharge then
            self.shownCharge = charge
            self.knob:ClearAllPoints()
            self.knob:SetPoint("TOP", self.field, "TOPLEFT", PB().PLUNGER.x, -(PB().PLUNGER.y + PULL * charge))
        end
        for i, tex in ipairs(self.balls) do
            local b = g and g.state == "play" and g.balls[i]
            tex:SetShown(b and true or false)
            if b then tex:SetPoint("CENTER", self.field, "TOPLEFT", b.x, -(b.y + PULL * charge)) end
        end
        self:Chase()
    end

    function P:Trail(g)
        for i = 1, PB().MOST_BALLS do
            local b, first = g.balls[i], (i - 1) * TRAIL
            local fast = b and not b.held and not b.wait and b.vx * b.vx + b.vy * b.vy > 40000
            for k = 1, TRAIL do
                local tex = self.trails[first + k]
                tex:SetShown(fast and true or false)
                if fast then
                    local back = k * 0.011
                    tex:SetPoint("CENTER", self.field, "TOPLEFT", b.x - b.vx * back, -(b.y - b.vy * back))
                    tex:SetSize(24 - 3 * k, 24 - 3 * k)
                    tex:SetAlpha(0.5 - 0.08 * k)
                end
            end
        end
    end

    function P:Pop(x, y, points)
        local pop = self.pops[1]
        for _, p in ipairs(self.pops) do
            if p.left < pop.left then pop = p end
        end
        pop.left, pop.x, pop.y = POP_TIME, math.max(30, math.min(262, x)), y - 10
        pop.text:SetText(PB().Format(points))
        if points >= 2000 then UI.Tint(pop.text, "gold") else UI.Tint(pop.text, "body") end
        pop.text:Show()
    end

    function P:Glow(x, y, size)
        local glow = self.glows[1]
        for _, tex in ipairs(self.glows) do
            if (tex.left or 0) < (glow.left or 0) then glow = tex end
        end
        glow.left, glow.size = GLOW_TIME, size
        place(glow, x, y)
        glow:Show()
    end

    function P:Effects(elapsed)
        local busy = false
        for _, p in ipairs(self.pops) do
            if p.left > 0 then
                busy = true
                p.left = p.left - elapsed
                p.text:SetShown(p.left > 0)
                p.text:SetPoint("CENTER", self.field, "TOPLEFT", p.x, -(p.y - POP_RISE * (1 - p.left / POP_TIME)))
                p.text:SetAlpha(math.max(0, math.min(1, p.left / POP_TIME * 2)))
            end
        end
        for _, tex in ipairs(self.glows) do
            if (tex.left or 0) > 0 then
                busy = true
                tex.left = tex.left - elapsed
                local part = math.max(0, tex.left / GLOW_TIME)
                tex:SetShown(part > 0)
                tex:SetSize(tex.size * (1.3 - part * 0.5), tex.size * (1.3 - part * 0.5))
                tex:SetAlpha(part)
            end
        end
        if self.party then
            busy = true
            self.party = self.party - elapsed
            if self.party <= 0 then self.party = nil end
            self.wash:SetAlpha(self.party and 0.22 * (self.party / PARTY_TIME) ^ 2 or 0)
        end
        return busy
    end

    function P:Calm()
        self.party = nil
        self.wash:SetAlpha(0)
        for _, p in ipairs(self.pops) do
            p.left = 0
            p.text:Hide()
        end
        for _, list in ipairs({ self.glows, self.trails }) do
            for _, tex in ipairs(list) do
                tex.left = 0
                tex:Hide()
            end
        end
    end

    function P:Card()
        local g, card = games[self.machine.key], self.card
        card:SetShown(not self:Running())
        if self:Running() then return end
        local over = g ~= nil and g.state == "over"
        local help = not over
        card.title:SetText(over and "Game over" or (g and "Paused" or self.machine.name))
        card.line:SetText(over and (g.best and "New best " or "Score ") .. PB().Format(g.score) or self.machine.goal)
        for _, row in ipairs(card.keys) do
            row[1]:SetShown(help)
            row[2]:SetShown(help)
        end
        card.button:SetText(over and "Play again" or (g and "Resume" or "Play"))
        UI.FitButton(card.button)
        card:SetSize(CARD_W, help and 74 + #HELP * 18 + 48 or 104)
    end

    function P:Paint()
        self:Lamps()
        self:Head()
        self:Draw()
        self:Card()
        self:Picks()
    end

    function P:Flash(tex)
        self.flash[tex] = FLASH
        tex:Show()
    end

    function P:Events()
        local g = games[self.machine.key]
        local notes = { slain = self.machine.bossNote, well = self.machine.wellNote }
        for i = 1, g.events do
            local kind, n, x, y, points = g.kinds[i], g.which[i], g.atX[i], g.atY[i], g.won[i]
            sound(kind)
            if kind == "bumper" then
                self:Flash(self.bumpers[n])
            elseif kind == "sling" then
                self:Flash(self.slings[n])
            elseif NOTES[kind] or notes[kind] then
                self.noteText, self.noteLeft = NOTES[kind] or notes[kind], NOTE_TIME
            end
            if GLOWING[kind] then self:Glow(x, y, GLOWING[kind]) end
            if points >= POP_LEAST then self:Pop(x, y, points) end
            if PARTY[kind] then self.party = PARTY_TIME end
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
        local g = games[self.machine.key]
        if GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus() then return self:Stop() end
        PB().Advance(g, elapsed)
        if g.events > 0 then self:Events() end
        if not self:Running() then return end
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
        self:Trail(g)
        local busy = self:Effects(elapsed)
        if not busy and not self.noteLeft and not next(self.flash) and PB().Idle(g) then self:Sleep() end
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
        self:Calm()
        local g = games[self.machine.key]
        if g then PB().Release(g) end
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
        local key = self.machine.key
        if not games[key] or games[key].state == "over" then
            games[key], self.noteText, self.noteLeft = PB().New(nil, key), nil, nil
        end
        self:Run()
    end

    function P:NewGame()
        local key = self.machine.key
        local g = games[key]
        if g and g.state ~= "over" and g.score > 0 then
            g.state = "over"
            PB():Finished(g)
        end
        games[key] = nil
        self:Press()
    end

    function P:Input(side, on)
        if not self:Running() then return end
        PB().Flip(games[self.machine.key], side, on)
        self:Wake()
    end

    function P:Launch(on)
        if not self:Running() then return false end
        local took = PB().Charge(games[self.machine.key], on)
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
        for _, e in ipairs(PB():Board(self.machine.key)) do
            rows[#rows + 1] = { tostring(e.place), UI.BoardName(e.key), PB().Format(e.s), key = e.key,
                on = Parts.Mine(e.key) }
        end
        self.lbList:Fill(rows, "No scores yet")
        local best, played, last, at = PB():Record(self.machine.key)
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
        if P:Running() then P:Picks() else P:Paint() end
    end)
    ns.RegisterCallback(P, "ROSTER_UPDATED", function() if area:IsVisible() then P:FillSide() end end)
    area:HookScript("OnShow", function()
        P:Load()
        P:Fit()
        P:Mute()
        P:Paint()
        P:FillSide()
    end)
    ns:On("PLAYER_REGEN_DISABLED", function() P:Stop() end)
    P:Load()
    P:Fit()
    P:Paint()
    P:FillSide()
    return P
end

function UI.PinballGame() return games[picked().key] end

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
