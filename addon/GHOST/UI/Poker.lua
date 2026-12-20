local ADDON, ns = ...
local UI = ns.UI

local LIST_WIDTH = 230
local STRIP = 15
local COL_GAP = 10
local CARD_ROW = 60
local BANNER = 64
local ACTION_BAR = 150
local NARROW_CARDS = 0.8
local HISTORY_W = 250
local SIDE_PAD = 12
local SEAT_W, SEAT_H = 116, 84
local DISC = 44
local FELT_W, FELT_H = 680, 420
local ART = "Interface\\AddOns\\GHOST\\Media\\Cards\\"
local BIG_W, BIG_H = 60, 84
local MID_W, MID_H = 52, 72
local MINI_W, MINI_H = 22, 30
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

local DEATHS = { 1310, 1318, 1322, 1356, 1360, 1364 }

local SOUNDS = {
    chips = { 120, "LOOT_WINDOW_COIN_SOUND" },
    cards = { 836, "IG_ABILITY_PAGE_TURN" },
    board = { 235, 7080 },
    check = { 1159, 978 },
    raise = { 2562 },
    win = { 888, 124 },
    turn = { 2694, "READY_CHECK" },
    warn = { 8959, "RAID_WARNING" },
}

local function sound(name)
    if ns.char and ns.char.pkQuiet then return false end
    if not PlaySound then return false end
    if ns.GetCVar("Sound_EnableAllSound") == "0" or ns.GetCVar("Sound_EnableSFX") == "0" then return false end
    local list = SOUNDS[name]
    if name == "death" then list = { DEATHS[math.random(#DEATHS)] } end
    for _, kit in ipairs(list or {}) do
        local id = type(kit) == "number" and kit or (SOUNDKIT and SOUNDKIT[kit])
        if id and pcall(PlaySound, id, "SFX") then return kit end
    end
    return false
end

local function who(key)
    if PK().IsBot(key) then return UI.Hex("body") .. PK().BotName(key) .. "|r" end
    return UI.ColoredName(key)
end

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

local function freeBot(view)
    for _, s in ipairs(view.seats or {}) do
        if PK().IsBot(s.key) and not s.taker then return s end
    end
    return nil
end

local function taking(view)
    for _, s in ipairs(view.seats or {}) do
        if s.taker == me() then return s end
    end
    return nil
end

local PIPS = {
    ["2"] = { { 0.5, 0 }, { 0.5, 1 } },
    ["3"] = { { 0.5, 0 }, { 0.5, 0.5 }, { 0.5, 1 } },
    ["4"] = { { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } },
    ["5"] = { { 0, 0 }, { 1, 0 }, { 0.5, 0.5 }, { 0, 1 }, { 1, 1 } },
    ["6"] = { { 0, 0 }, { 1, 0 }, { 0, 0.5 }, { 1, 0.5 }, { 0, 1 }, { 1, 1 } },
    ["7"] = { { 0, 0 }, { 1, 0 }, { 0.5, 0.25 }, { 0, 0.5 }, { 1, 0.5 }, { 0, 1 }, { 1, 1 } },
    ["8"] = { { 0, 0 }, { 1, 0 }, { 0.5, 0.25 }, { 0, 0.5 }, { 1, 0.5 }, { 0.5, 0.75 }, { 0, 1 }, { 1, 1 } },
    ["9"] = { { 0, 0 }, { 1, 0 }, { 0, 1 / 3 }, { 1, 1 / 3 }, { 0.5, 0.5 }, { 0, 2 / 3 }, { 1, 2 / 3 }, { 0, 1 },
        { 1, 1 } },
    T = { { 0, 0 }, { 1, 0 }, { 0.5, 1 / 6 }, { 0, 1 / 3 }, { 1, 1 / 3 }, { 0, 2 / 3 }, { 1, 2 / 3 }, { 0.5, 5 / 6 },
        { 0, 1 }, { 1, 1 } },
}

local CARD_RANKS = { A = "Ace", K = "King", Q = "Queen", J = "Jack", T = "Ten", ["9"] = "Nine", ["8"] = "Eight",
    ["7"] = "Seven", ["6"] = "Six", ["5"] = "Five", ["4"] = "Four", ["3"] = "Three", ["2"] = "Two" }
local CARD_SUITS = { s = "Spades", h = "Hearts", d = "Diamonds", c = "Clubs" }

local function suitArt(tex, suit, sharp)
    tex:SetTexture(ART .. (UI.SUIT_ART[suit] or "Spade") .. (sharp and "S" or ""))
    UI.CardTint(tex, (suit == "h" or suit == "d") and "red" or "black")
end

local function upright(tex, flip)
    if flip then tex:SetTexCoord(1, 0, 1, 0) else tex:SetTexCoord(0, 1, 0, 1) end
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
    local inset = w < 30 and 2 or 4
    c.inner:SetPoint("TOPLEFT", inset, -inset)
    c.inner:SetPoint("BOTTOMRIGHT", -inset, inset)
    c.inner:SetTexture(ART .. "Back")
    if w < 30 then c.inner:SetTexCoord(0.2, 0.8, 0.2, 0.8) end
    c.dim = c:CreateTexture(nil, "OVERLAY", nil, 3)
    c.dim:SetAllPoints()
    UI.CardPaint(c.dim, "dim")
    c.dim:Hide()
    if w >= 30 then
        local e = math.floor(math.min(w, h) * 0.62)
        c.disc = c:CreateTexture(nil, "ARTWORK", nil, 2)
        c.disc:SetAllPoints(c.inner)
        c.disc:Hide()
        c.emblem = c:CreateTexture(nil, "ARTWORK", nil, 3)
        c.emblem:SetSize(e, e)
        c.emblem:SetPoint("CENTER")
        c.emblem:Hide()
    end
    local small = w < 30
    local pad = math.max(2, math.floor(w * 0.06))
    local si = small and math.floor(w * 0.6) or math.floor(h * 0.15)
    local font = small and "GameFontHighlight" or (w >= 56 and "GameFontNormalHuge" or "GameFontNormalLarge")
    local tenFont = small and font or (w >= 56 and "GameFontNormalLarge" or "GameFontNormal")
    c.ranks, c.suits = {}, {}
    for k = 1, small and 1 or 2 do
        local r = UI:Text(c, font)
        r:SetWordWrap(false)
        r:SetDrawLayer("OVERLAY", 1)
        local sIcon = c:CreateTexture(nil, "ARTWORK", nil, 2)
        sIcon:SetSize(si, si)
        if k == 1 then
            r:SetPoint("TOPLEFT", pad, -pad + 1)
            if small then
                sIcon:SetPoint("BOTTOMRIGHT", -pad, pad)
            else
                sIcon:SetPoint("TOPLEFT", r, "BOTTOMLEFT", 0, -1)
            end
        elseif r.SetRotation and pcall(r.SetRotation, r, math.pi) then
            c.upsideDown = true
            r:SetPoint("TOPLEFT", c, "BOTTOMRIGHT", -pad, pad - 1)
        else
            r:SetPoint("BOTTOMRIGHT", -pad, pad)
            sIcon:SetPoint("BOTTOMRIGHT", r, "TOPRIGHT", 0, 1)
        end
        c.ranks[k], c.suits[k] = r, sIcon
    end
    c.court = c:CreateTexture(nil, "ARTWORK", nil, 1)
    local ch = math.floor(h * 0.74)
    c.court:SetSize(math.floor(ch / 2), ch)
    c.court:SetPoint("CENTER")
    c.pips = {}
    local pip = small and 0 or math.floor(w * 0.18)
    local tenPip = small and 0 or math.floor(w * 0.15)
    local x0, x1 = w * 0.38, w * 0.62
    local y0, y1 = h * 0.26, h * 0.74
    function c:Pips(r, suit)
        local list = PIPS[r] or (r == "A" and { { 0.5, 0.5 } }) or {}
        if small then list = {} end
        for k = 1, math.max(#list, #self.pips) do
            local t = self.pips[k]
            if list[k] and not t then
                t = self:CreateTexture(nil, "ARTWORK", nil, 1)
                self.pips[k] = t
            end
            if t then
                t:SetShown(list[k] ~= nil)
                if list[k] then
                    local size = r == "A" and math.floor(w * 0.64) or (r == "T" and tenPip or pip)
                    t:SetSize(size, size)
                    t:ClearAllPoints()
                    t:SetPoint("CENTER", self, "TOPLEFT", x0 + (x1 - x0) * list[k][1], -(y0 + (y1 - y0) * list[k][2]))
                    suitArt(t, suit, r ~= "A")
                    upright(t, list[k][2] > 0.5)
                end
            end
        end
    end
    if not small or w >= 22 then
        c:EnableMouse(true)
        c:SetScript("OnEnter", function(self)
            local code = self.code
            if not code or code == "back" then return end
            ns.TipOwner(self)
            GameTooltip:SetText((CARD_RANKS[code:sub(1, 1)] or code:sub(1, 1)) .. " of " ..
                (CARD_SUITS[code:sub(2, 2)] or ""), 1, 1, 1)
            GameTooltip:Show()
        end)
        c:SetScript("OnLeave", GameTooltip_Hide)
    end
    c.mark = c:CreateTexture(nil, "OVERLAY")
    c.mark:SetAllPoints()
    UI.Shade(c.mark, "selected")
    c.mark:Hide()
    local function faceShown(self, on)
        for k = 1, #self.ranks do
            self.ranks[k]:SetShown(on)
            self.suits[k]:SetShown(on)
        end
        if not on then
            self.court:Hide()
            self:Pips(nil)
        end
    end
    function c:Set(code)
        if self.flipping and code == self.flipCode then return end
        if not self.flipping and code and code ~= "back" and code == self.code and self:IsShown()
            and self.ranks[1]:IsShown() then return end
        if self.flipping then
            self.flipping = nil
            self:SetScript("OnUpdate", nil)
            self:SetWidth(w)
        end
        self:SetShown(code ~= nil)
        self.code = code
        if not code then return end
        if code == "back" then
            UI.CardPaint(self.edge, "backEdge")
            UI.CardPaint(self.face, "back")
            self.inner:Show()
            self:Lit(nil)
            faceShown(self, false)
            if self.emblem then
                if not self.hasEmblem then
                    self.hasEmblem = UI.GuildEmblem(self.emblem)
                    if self.hasEmblem then
                        if not UI.GuildBackFill(self.disc, self.emblem) then UI.CardPaint(self.disc, "back") end
                    end
                end
                self.emblem:SetShown(self.hasEmblem)
                self.disc:SetShown(self.hasEmblem)
            end
            return
        end
        UI.CardPaint(self.edge, "edge")
        UI.CardPaint(self.face, "face")
        self.inner:Hide()
        if self.emblem then
            self.emblem:Hide()
            self.disc:Hide()
        end
        faceShown(self, true)
        local r, s2 = code:sub(1, 1), code:sub(2, 2)
        for k = 1, #self.ranks do
            local fs = self.ranks[k]
            fs:SetFontObject(UI.Font(r == "T" and tenFont or font))
            fs:SetText(r == "T" and "10" or r)
            UI.SuitText(fs, s2)
            suitArt(self.suits[k], s2, not small)
            upright(self.suits[k], k == 2)
        end
        if self.upsideDown then
            local fs, icon = self.ranks[2], self.suits[2]
            icon:ClearAllPoints()
            icon:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -pad, pad + fs:GetStringHeight())
        end
        local court = not small and (r == "J" or r == "Q" or r == "K")
        self.court:SetShown(court)
        if court then self.court:SetTexture(ART .. "Court" .. r) end
        self:Pips(not court and r or nil, s2)
    end
    function c:Lit(on)
        self.dim:SetShown(on == false)
    end
    function c:Flip(code, delay)
        if ns.char and ns.char.pkCalm then return self:Set(code) end
        if self.flipping and code == self.flipCode then return end
        self:Set("back")
        self.flipping, self.flipCode, self.flipT, self.turned = true, code, -(delay or 0), nil
        local half = 0.12
        self:SetScript("OnUpdate", function(f, dt)
            f.flipT = f.flipT + dt
            local t = f.flipT
            if t < 0 then return end
            if t < half then
                f:SetWidth(math.max(1, w * (1 - t / half)))
            elseif t < 2 * half then
                if not f.turned then
                    f.turned = true
                    f.flipping = nil
                    f:Set(f.flipCode)
                    f.flipping = true
                    faceShown(f, false)
                end
                f:SetWidth(math.max(1, w * (t - half) / half))
            else
                f.flipping = nil
                f:SetScript("OnUpdate", nil)
                f:SetWidth(w)
                f:Set(f.flipCode)
            end
        end)
    end
    function c:Slot()
        if self.flipping then
            self.flipping = nil
            self:SetScript("OnUpdate", nil)
            self:SetWidth(w)
        end
        self:Show()
        self.code = nil
        UI.CardPaint(self.edge, "slot")
        UI.CardPaint(self.face, "feltRim")
        self.inner:Hide()
        self:Lit(nil)
        if self.emblem then
            self.emblem:Hide()
            self.disc:Hide()
        end
        faceShown(self, false)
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
    s.icon:SetSize(DISC - 14, DISC - 14)
    s.icon:SetPoint("CENTER", s.disc, "CENTER")
    local mask = s.CreateMaskTexture and s.icon.AddMaskTexture and s:CreateMaskTexture()
    if mask then
        mask:SetAllPoints(s.icon)
        mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE",
            "CLAMPTOBLACKADDITIVE")
        s.icon:AddMaskTexture(mask)
    end
    s.portrait = s:CreateTexture(nil, "ARTWORK", nil, 2)
    s.portrait:SetSize(DISC - 14, DISC - 14)
    s.portrait:SetPoint("CENTER", s.disc, "CENTER")
    s.portrait:Hide()
    s.faceBox = CreateFrame("Frame", nil, s)
    s.faceBox:SetSize(math.floor((DISC - 14) * 0.72), math.floor((DISC - 14) * 0.72))
    s.faceBox:SetPoint("CENTER", s.disc, "CENTER")
    if s.faceBox.SetClipsChildren then s.faceBox:SetClipsChildren(true) end
    s.faceBox.OnFaceFail = function() s:Class(s.classKey) end
    s.plate = CreateFrame("Frame", nil, s)
    s.plate:SetSize(SEAT_W, 34)
    s.plate:SetPoint("TOP", s.disc, "BOTTOM", 0, 8)
    s.plate:SetFrameLevel(s:GetFrameLevel() + 1)
    s.ring = s.plate:CreateTexture(nil, "BACKGROUND", nil, -2)
    s.ring:SetPoint("TOPLEFT", -3, 3)
    s.ring:SetPoint("BOTTOMRIGHT", 3, -3)
    s.ring:SetTexture(ART .. "Plate")
    UI.CardTint(s.ring, "timer")
    s.ring:Hide()
    s.halo = s:CreateTexture(nil, "ARTWORK", nil, 0)
    s.halo:SetSize(DISC + 10, DISC + 10)
    s.halo:SetPoint("CENTER", s.disc, "CENTER")
    s.halo:SetTexture(ART .. "Seat")
    UI.CardTint(s.halo, "timer")
    s.halo:Hide()
    local art = s.plate:CreateTexture(nil, "BACKGROUND")
    art:SetAllPoints()
    art:SetTexture(ART .. "Plate")
    s.name = UI:Text(s.plate, "GameFontHighlightSmall")
    s.name:SetPoint("TOP", 0, -5)
    s.name:SetWidth(SEAT_W - 16)
    s.name:SetJustifyH("CENTER")
    s.name:SetWordWrap(false)
    s.nameHit = CreateFrame("Frame", nil, s.plate)
    s.nameHit:SetPoint("TOPLEFT", s.name, "TOPLEFT")
    s.nameHit:SetPoint("BOTTOMRIGHT", s.name, "BOTTOMRIGHT")
    s.nameHit:EnableMouse(false)
    s.nameHit:SetScript("OnEnter", function(self)
        local style = s.botKey and PK().BotStyle(s.botKey)
        if not style or not style.label then return end
        ns.TipOwner(self)
        GameTooltip:SetText(PK().BotName(s.botKey), 1, 1, 1)
        GameTooltip:AddDoubleLine("AI style", style.label, nil, nil, nil, 1, 1, 1)
        GameTooltip:AddLine(style.text, nil, nil, nil, true)
        if s.takeBot then GameTooltip:AddLine("Click the seat to take it from the AI", 0.2, 1, 0.2, true) end
        GameTooltip:Show()
    end)
    s.nameHit:SetScript("OnLeave", GameTooltip_Hide)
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
    s.puck = CreateFrame("Frame", nil, s)
    s.puck:SetSize(24, 24)
    s.puck:SetPoint("RIGHT", s.disc, "LEFT", 2, 2)
    s.puck:SetFrameLevel(s:GetFrameLevel() + 9)
    s.puckGlow = s.puck:CreateTexture(nil, "BACKGROUND")
    s.puckGlow:SetPoint("TOPLEFT", -6, 6)
    s.puckGlow:SetPoint("BOTTOMRIGHT", 6, -6)
    s.puckGlow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
    s.puckGlow:SetBlendMode("ADD")
    UI.CardTint(s.puckGlow, "timer")
    s.button = s.puck:CreateTexture(nil, "ARTWORK")
    s.button:SetAllPoints()
    s.button:SetTexture(ART .. "Chip")
    UI.CardTint(s.button, "puck")
    s.dealer = UI:Text(s.puck, "GameFontNormal", "D")
    s.dealer:SetDrawLayer("OVERLAY", 2)
    s.dealer:SetPoint("CENTER", 0, 0)
    UI.SuitText(s.dealer, "s")
    tip(s.puck, "Dealer button", "This seat deals the hand|nBlinds sit to its left")
    s.cards = {}
    for i = 1, 5 do
        local c = newCard(s, MINI_W, MINI_H)
        c:SetFrameLevel(s:GetFrameLevel() + 1)
        s.cards[i] = c
    end
    s.index = index
    s:SetScript("OnClick", function(self)
        if self.sitHere or self.takeBot then PK():Sit(P.view, self.seatNo) end
    end)
    function s:Turn(on)
        self.ring:SetShown(on)
        self.halo:SetShown(on)
        if on and not self.pulsing then
            self.pulsing, self.pulseT = true, 0
            self:SetScript("OnUpdate", function(f, dt)
                f.pulseT = f.pulseT + dt
                local a = 0.55 + 0.45 * math.abs(math.sin(f.pulseT * 2.5))
                f.ring:SetAlpha(a)
                f.halo:SetAlpha(a)
            end)
        elseif not on and self.pulsing then
            self.pulsing = nil
            self:SetScript("OnUpdate", nil)
        end
    end
    function s:Fit()
        local width = math.max(self.name:GetStringWidth() or 0, self.stack:GetStringWidth() or 0) + 26
        width = math.max(72, math.min(SEAT_W, math.ceil(width)))
        self.plate:SetWidth(width)
        self.name:SetWidth(width - 12)
    end
    function s:Fade(a)
        self.name:SetAlpha(a)
        self.stack:SetAlpha(a)
        self.status:SetAlpha(a)
        self.icon:SetAlpha(a)
        self.faceBox:SetAlpha(a)
        self.portrait:SetAlpha(a)
        for _, c in ipairs(self.cards) do c:SetAlpha(a) end
    end
    function s:Dealer(on)
        self.puck:SetShown(on)
    end
    function s:Class(key)
        self.classKey = key
        self.botKey = PK().IsBot(key) and key or nil
        self.nameHit:EnableMouse(self.botKey ~= nil)
        if PK().IsBot(key) or not key then
            UI.Portrait.Seat(self.faceBox, nil)
            self.portrait:Hide()
        end
        if PK().IsBot(key) then
            self.icon:SetShown(true)
            self.icon:SetTexture("Interface\\Icons\\INV_Misc_Gear_01")
            self.icon:SetTexCoord(0.1, 0.9, 0.1, 0.9)
            return
        end
        local unit = key and UI.Portrait and UI.Portrait._unitFor(key)
        if unit and SetPortraitTexture and (unit == "player" or (UnitIsVisible and UnitIsVisible(unit))) then
            if pcall(SetPortraitTexture, self.portrait, unit) then
                UI.Portrait.Seat(self.faceBox, nil)
                self.icon:Hide()
                self.portrait:Show()
                return
            end
        end
        self.portrait:Hide()
        local m = key and ns.Roster and ns.Roster.Get and ns.Roster:Get(key)
        if UI.Portrait.Seat(self.faceBox, m) then
            self.icon:Hide()
            return
        end
        local class = m and m.class
        if not class and key and UnitClass then
            local _, token = UnitClass((key:gsub("[%s%-].*$", "")))
            class = token
        end
        local c = UI.ClassCoords(class)
        self.icon:SetShown(c ~= nil)
        if c then
            self.icon:SetTexture(UI.CLASS_TEXTURE)
            self.icon:SetTexCoord(c[1] + 0.03, c[2] - 0.03, c[3] + 0.03, c[4] - 0.03)
        end
    end
    function s:Cards(list)
        local n = #list
        local step = n > 2 and 8 or 11
        for i, c in ipairs(self.cards) do
            c:ClearAllPoints()
            c:SetPoint("BOTTOMLEFT", self.disc, "BOTTOMRIGHT", -12 + (i - 1) * step, 4 + (i % 2) * 4)
            c:SetFrameLevel(self:GetFrameLevel() + 2 + i)
            c:Set(list[i])
        end
    end
    return s
end

local function hostDialog(P)
    local COL, GAP, FIELD = 300, 16, 150
    local dlg = UI:Dialog("Host a table", COL * 2 + GAP + 2 * (UI.DIALOG_PAD + 2), 300)
    local form = UI:Panel(dlg.body, "Table", COL)
    form:SetPoint("TOPLEFT")
    form:SetFieldWidth(FIELD)
    local stakes = UI:Panel(dlg.body, "Stakes", COL)
    stakes:SetPoint("TOPLEFT", form, "TOPRIGHT", GAP, 0)
    stakes:SetFieldWidth(FIELD)
    local seating = UI:Panel(dlg.body, "Seats", COL)
    seating:SetPoint("TOPLEFT", form, "BOTTOMLEFT", 0, -UI.SECTION_GAP)
    seating:SetFieldWidth(FIELD)
    local sharing = UI:Panel(dlg.body, "Guild", COL)
    sharing:SetPoint("TOPLEFT", stakes, "BOTTOMLEFT", 0, -UI.SECTION_GAP)
    sharing:SetFieldWidth(FIELD)
    local inGuild = IsInGuild and IsInGuild()
    local inGroup = (IsInGroup and IsInGroup()) or (IsInRaid and IsInRaid())
    local opts = { variant = "holdem", limit = "nl", sb = 10, bb = 20, buyin = 2000, max = 9,
        where = inGroup and "group" or "guild", value = 0, turn = 30, every = 0, ai = 0, kind = "ranked" }
    local seats, limitPick, lockRanked, valuePick
    local kindPick
    kindPick = UI:Dropdown(nil, 170, { { "ranked", "Ranked (Points)" }, { "gold", "Ranked (Gold)" },
        { "casual", "Casual" } }, function(v)
        kindPick:SetValue(v)
        opts.kind = v
        opts.value = v == "gold" and valuePick.value or 0
        lockRanked(v ~= "casual")
        if P.SetAiFor then P.SetAiFor(v) end
        valuePick:SetValue(valuePick.value)
        if v == "gold" then valuePick:Enable() else valuePick:Disable() end
        valuePick:SetAlpha(v == "gold" and 1 or 0.5)
        if v ~= "gold" then valuePick.text:SetText(v == "ranked" and "Points" or "Free chips") end
    end)
    kindPick:SetValue("ranked")
    form:AddRow("Type", kindPick, "Ranked: fixed rules for every table|nRanked (Points): chips from the points " ..
        "wallet|nRanked (Gold): the house is the guild bank|nCasual: any rules and free chips")
    valuePick = UI:Dropdown(nil, 170, function()
        local out = {}
        for _, v in ipairs(PK().VALUES) do
            if v > 0 then out[#out + 1] = { v, "1 chip = " .. PK().Coins(v) } end
        end
        return out
    end, function(v)
        valuePick:SetValue(v)
        opts.value = v
    end)
    valuePick:SetValue(PK().VALUES[2])
    form:AddRow("Gold per chip", valuePick, "Only for Ranked (Gold)")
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
    local sb = UI:EditBox(nil, nil, FIELD, true)
    sb:SetMaxLetters(6)
    sb:SetText("10")
    stakes:AddRow("Small blind", sb)
    local bb = UI:EditBox(nil, nil, FIELD, true)
    bb:SetMaxLetters(6)
    bb:SetText("20")
    stakes:AddRow("Big blind", bb)
    local buyin = UI:EditBox(nil, nil, FIELD, true)
    buyin:SetMaxLetters(7)
    buyin:SetText("2000")
    stakes:AddRow("Chips", buyin, "Chips each seat buys in with|nNo-risk chips come from each player's wallet")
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
    seating:AddRow("Seats", seats)
    local turn
    turn = UI:Dropdown(nil, 80, function()
        local out = {}
        for _, n in ipairs({ 15, 20, 30, 45, 60, 90 }) do out[#out + 1] = { n, n .. " s" } end
        return out
    end, function(v)
        opts.turn = v
        turn:SetValue(v)
    end)
    turn:SetValue(30)
    seating:AddRow("Turn timer", turn, "Time each player gets to act|nOn time out the seat checks or folds")
    local every
    every = UI:Dropdown(nil, 170, function()
        local out = { { 0, "Never" } }
        for _, n in ipairs({ 10, 15, 20, 30 }) do out[#out + 1] = { n, "Every " .. n .. " hands" } end
        return out
    end, function(v)
        opts.every = v
        every:SetValue(v)
    end)
    every:SetValue(0)
    function lockRanked(on)
        local R = PK().RANKED
        if on then
            opts.variant, opts.limit, opts.turn, opts.every = R.variant, R.limit, R.turn, R.every
            game:SetValue(R.variant)
            limitPick:SetValue(R.limit)
            sb:SetText(tostring(R.sb))
            bb:SetText(tostring(R.bb))
            buyin:SetText(tostring(R.buyin))
            turn:SetValue(R.turn)
            every:SetValue(R.every)
        end
        for _, c in ipairs({ game, limitPick, sb, bb, buyin, turn, every }) do
            if on then c:Disable() else c:Enable() end
            c:SetAlpha(on and 0.5 or 1)
        end
    end
    lockRanked(true)
    valuePick:Disable()
    valuePick:SetAlpha(0.5)
    valuePick.text:SetText("Points")
    stakes:AddRow("Blinds up", every, "Blinds double on this schedule|nThe host can also call a vote to double them")
    local whereSeg, announce
    local function syncAnnounce()
        if not announce then return end
        local on = opts.where == "guild"
        announce:SetEnabled(on)
        announce:SetAlpha(on and 1 or 0.5)
    end
    if inGuild and inGroup then
        whereSeg = UI:Segment(nil, 170, { { "group", "Group" }, { "guild", "Guild" } }, function(v)
            opts.where = v
            whereSeg:SetSelected(v)
            syncAnnounce()
        end)
        whereSeg:SetSelected(opts.where)
        sharing:AddRow("Open to", whereSeg, "Group: the party or raid sees the table|nGuild: the whole guild sees it")
    end
    opts.announce = PK():Announces()
    if inGuild then
        announce = UI.Adopt(CreateFrame("CheckButton", nil, nil, "UICheckButtonTemplate"))
        announce:SetSize(24, 24)
        announce:SetChecked(opts.announce)
        announce:SetScript("OnClick", function(self)
            opts.announce = self:GetChecked() and true or false
            ns.char = ns.char or {}
            ns.char.pkNoAnnounce = not opts.announce or nil
        end)
        sharing:AddRow("Announce in guild", announce, "Guild tables post a line in guild chat when they open|n" ..
            "The host posts the results when the table closes")
        syncAnnounce()
    end
    local ai
    ai = UI:Dropdown(nil, 170, function()
        if opts.kind == "gold" then return { { 0, "None" } } end
        local out = { { -1, "Fill open seats" }, { 0, "None" } }
        for n = 1, PK().VARIANTS[opts.variant].maxSeats - 1 do out[#out + 1] = { n, tostring(n) } end
        return out
    end, function(v)
        opts.ai = v
        ai:SetValue(v)
    end)
    ai:SetValue(-1)
    opts.ai = -1
    seating:AddRow("AI players", ai, "AI players fill open seats at point and casual tables|n" ..
        "A player who sits takes an AI seat")
    function P.SetAiFor(kind)
        if kind == "gold" then
            opts.ai = 0
            ai:SetValue(0)
            ai:Disable()
            ai:SetAlpha(0.5)
        else
            ai:Enable()
            ai:SetAlpha(1)
            if kind == "ranked" and opts.ai == 0 then
                opts.ai = -1
                ai:SetValue(-1)
            end
        end
    end
    local help = UI.PanelButton(form, "?", function() end)
    help.minWidth = 22
    help:SetWidth(22)
    help:SetScript("OnEnter", function(self)
        ns.TipOwner(self)
        local R = PK().RANKED
        GameTooltip:SetText("Table types", 1, 1, 1)
        local gold = UI.Palette().gold
        local function head(text)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(text, gold[1], gold[2], gold[3])
        end
        local function pair(label, value)
            GameTooltip:AddDoubleLine(label, value, 0.62, 0.62, 0.62, 1, 1, 1)
        end
        head("Ranked (Points)")
        pair("Buy-in", "Points wallet")
        pair("Results", "Points leaderboard")
        head("Ranked (Gold)")
        pair("Buy-in", "Gold per chip")
        pair("House", "Guild bank")
        pair("Books", "Kept by the host")
        pair("AI players", "None")
        head("Casual")
        pair("Rules", "Host picks")
        pair("Chips", "Free")
        pair("Results", "Not tracked")
        head("Ranked rules")
        pair("Game", "No-limit Texas Hold'em")
        pair("Blinds", R.sb .. " and " .. R.bb)
        pair("Blinds up", "Double every " .. R.every .. " hands")
        pair("Chips", number(R.buyin))
        pair("Turn timer", R.turn .. " s")
        GameTooltip:Show()
    end)
    help:SetScript("OnLeave", GameTooltip_Hide)
    local gap = UI.SECTION_GAP
    sharing:SetShown(#sharing.rows > 0)
    local left = form:GetHeight() + gap + seating:GetHeight()
    local right = stakes:GetHeight() + (#sharing.rows > 0 and gap + sharing:GetHeight() or 0)
    local rightLast = #sharing.rows > 0 and sharing or stakes
    if left < right then
        seating:Stretch(seating:GetHeight() + right - left)
    else
        rightLast:Stretch(rightLast:GetHeight() + left - right)
    end
    UI:FitDialogHeight(dlg, math.max(left, right))
    UI:DialogError(dlg, "")
    UI:DialogButton(dlg, "Open table", function()
        if PK():Mine() then return UI:DialogError(dlg, "Already at a table") end
        if not inGuild and not inGroup then return UI:DialogError(dlg, "Join a group or guild first") end
        if opts.ai > 0 and opts.value > 0 then return UI:DialogError(dlg, "AI players sit at chip tables only") end
        opts.sb = tonumber(sb:GetText()) or 0
        opts.bb = tonumber(bb:GetText()) or 0
        opts.buyin = tonumber(buyin:GetText()) or 0
        if opts.bb < 2 then return UI:DialogError(dlg, "Big blind of 2 or more") end
        if opts.sb < 1 or opts.sb > opts.bb then return UI:DialogError(dlg, "Small blind up to the big blind") end
        if opts.buyin < opts.bb * 10 then return UI:DialogError(dlg, "Chips of at least ten big blinds") end
        if opts.kind == "ranked" and PK()._walletKnown(me()) and PK():Live(me()) < opts.buyin then
            return UI:DialogError(dlg, "Wallet holds " .. number(PK():Live(me())) .. " chips")
        end
        local view = PK():Host({ variant = opts.variant, limit = opts.limit, sb = opts.sb, bb = opts.bb,
            buyin = opts.buyin, max = opts.max, where = opts.where, value = opts.value, turn = opts.turn,
            every = opts.every, ranked = opts.kind ~= "casual", announce = opts.announce,
            ai = opts.kind == "gold" and 0 or (opts.ai < 0 and opts.max - 1 or math.min(opts.ai, opts.max - 1)) })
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

local RANKINGS = {
    { 9, "Royal flush", "Ah Kh Qh Jh Th", 5, "Ten to ace in one suit", royal = true },
    { 9, "Straight flush", "9s 8s 7s 6s 5s", 5, "Five in a row in one suit" },
    { 8, "Four of a kind", "Qc Qd Qh Qs 7d", 4, "Four of one rank" },
    { 7, "Full house", "Jh Js Jd 4c 4h", 5, "Three of a kind plus a pair" },
    { 6, "Flush", "Kd Td 8d 5d 2d", 5, "Five of one suit" },
    { 5, "Straight", "9c 8d 7h 6s 5c", 5, "Five in a row" },
    { 4, "Three of a kind", "7s 7h 7d Kc 2h", 3, "Three of one rank" },
    { 3, "Two pair", "As Ad 8c 8h 4s", 4, "Two different pairs" },
    { 2, "One pair", "Tc Th Ks 6d 3c", 2, "Two of one rank" },
    { 1, "High card", "Ah Jd 8s 5c 3h", 1, "None of the above" },
}
local RANK_ROW = 36

local function buildRankings(P)
    local f = CreateFrame("Frame", nil, P.felt)
    f:SetSize(330, 22 + #RANKINGS * RANK_ROW + 8)
    f:SetFrameLevel(P.felt:GetFrameLevel() + 40)
    f:EnableMouse(true)
    UI.Card(f)
    local fill = f:CreateTexture(nil, "BACKGROUND", nil, -6)
    fill:SetPoint("TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMRIGHT", -1, 1)
    UI.Paint(fill, "bg")
    local head = UI:SectionBar(f, "Hand rankings")
    head:SetPoint("TOPLEFT", 1, -1)
    head:SetPoint("TOPRIGHT", -1, -1)
    local close = UI:FlatButton(f, "Close", 50, function() f:Hide() end)
    close:SetHeight(18)
    close:SetPoint("RIGHT", head, "RIGHT", -3, 0)
    close:SetFrameLevel(head:GetFrameLevel() + 2)
    f.rows = {}
    for i, def in ipairs(RANKINGS) do
        local row = CreateFrame("Frame", nil, f)
        row:SetPoint("TOPLEFT", 1, -(23 + (i - 1) * RANK_ROW))
        row:SetPoint("TOPRIGHT", -1, -(23 + (i - 1) * RANK_ROW))
        row:SetHeight(RANK_ROW)
        row.hl = row:CreateTexture(nil, "BACKGROUND")
        row.hl:SetAllPoints()
        UI.Shade(row.hl, "selected")
        row.hl:Hide()
        if i % 2 == 0 then
            local band = row:CreateTexture(nil, "BACKGROUND", nil, -1)
            band:SetAllPoints()
            UI.Shade(band, "band")
        end
        row.name = UI:Text(row, "GameFontHighlight", def[2])
        row.name:SetPoint("TOPLEFT", 10, -5)
        row.note = UI:Text(row, "GameFontDisableSmall", def[5])
        row.note:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -2)
        local n = 0
        for code in def[3]:gmatch("%S+") do
            n = n + 1
            local c = newCard(row, MINI_W, MINI_H)
            c:SetPoint("RIGHT", row, "RIGHT", -10 - (5 - n) * (MINI_W + 3), 0)
            c:Set(code)
            c:SetAlpha(n <= def[4] and 1 or 0.4)
        end
        f.rows[i] = row
    end
    function f:Mark(cat, kick)
        for i, def in ipairs(RANKINGS) do
            local on = cat == def[1]
            if on and def[1] == 9 then on = (kick and kick[1] == 14) == (def.royal == true) end
            local row = self.rows[i]
            row.hl:SetShown(on)
            row.name:SetText(on and (UI.Hex("gold") .. def[2] .. "|r") or def[2])
        end
    end
    f:Hide()
    return f
end

local function buildActions(P, holder)
    local bar = CreateFrame("Frame", nil, holder)
    bar:SetHeight(ACTION_BAR)
    UI.Card(bar)
    UI.Parchment(bar, 0.14)
    for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
        { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local edge = bar:CreateTexture(nil, "BORDER", nil, 3)
        edge:SetPoint(side[1])
        edge:SetPoint(side[2])
        if side[3] then edge:SetHeight(1) else edge:SetWidth(1) end
        UI.Shade(edge, "rule")
    end
    local tray = CreateFrame("Frame", nil, bar)
    local trayRim = tray:CreateTexture(nil, "BACKGROUND", nil, 1)
    trayRim:SetAllPoints()
    UI.CardPaint(trayRim, "feltEdge")
    local trayFelt = tray:CreateTexture(nil, "BACKGROUND", nil, 2)
    trayFelt:SetPoint("TOPLEFT", 2, -2)
    trayFelt:SetPoint("BOTTOMRIGHT", -2, 2)
    UI.CardPaint(trayFelt, "felt")
    tray:Hide()
    P.tray = tray
    local head = UI:SectionBar(bar, "Hand")
    head:SetPoint("TOPLEFT")
    head:SetPoint("TOPRIGHT")
    P.sideHead = head
    P.rankButton = UI:FlatButton(bar, "Hand rankings", 100, function() P:ToggleRankings() end)
    UI.FitButton(P.rankButton)
    P.rankButton:SetHeight(18)
    P.rankButton:SetFrameLevel(head:GetFrameLevel() + 2)
    tip(P.rankButton, "Hand rankings", "What beats what|nThe current hand is marked")
    P.muteButton = UI:FlatButton(bar, "Sound on", 70, function()
        ns.char = ns.char or {}
        ns.char.pkQuiet = not ns.char.pkQuiet or nil
        P:FillMute()
    end)
    P.muteButton:SetHeight(18)
    P.muteButton:SetFrameLevel(head:GetFrameLevel() + 2)
    tip(P.muteButton, "Table sounds", "Click to mute or unmute|nLoudness follows the game's Sound Effects volume")
    function P:FillMute()
        self.muteButton:SetText((ns.char and ns.char.pkQuiet) and "Muted" or "Sound on")
        UI.FitButton(self.muteButton)
        self.muteButton:SetHeight(18)
    end
    P:FillMute()
    local timer = CreateFrame("Frame", nil, bar)
    timer:SetSize(300, 22)
    timer:SetPoint("TOP", 0, -8)
    local timeTrack = timer:CreateTexture(nil, "BACKGROUND")
    timeTrack:SetPoint("BOTTOMLEFT")
    timeTrack:SetPoint("BOTTOMRIGHT")
    timeTrack:SetHeight(4)
    UI.CardPaint(timeTrack, "banner")
    P.timeTrack = timeTrack
    P.timeFill = timer:CreateTexture(nil, "BORDER")
    P.timeFill:SetPoint("BOTTOMLEFT")
    P.timeFill:SetHeight(4)
    UI.CardPaint(P.timeFill, "timer")
    P.prompt = UI:Text(timer, "GameFontHighlight")
    P.prompt:SetPoint("TOP", 0, 0)
    P.prompt:SetWordWrap(false)
    P.clock = P.prompt
    P.timer = timer
    local cardRow = CreateFrame("Frame", nil, bar)
    cardRow:SetSize(BIG_W, BIG_H)
    cardRow:SetPoint("TOP", timer, "BOTTOM", 0, -6)
    P.cardRow = cardRow
    P.mine = {}
    for i = 1, 5 do
        local c = newCard(cardRow, BIG_W, BIG_H)
        c:SetPoint("CENTER", cardRow, "LEFT", (i - 1) * (BIG_W + 6) + BIG_W / 2, 0)
        c:EnableMouse(true)
        c:SetScript("OnMouseUp", function()
            if not P.drawing then return end
            P.discard[i] = not P.discard[i] or nil
            P:Refresh()
        end)
        P.mine[i] = c
    end
    P.handName = UI:Text(tray, "GameFontNormalLarge")
    P.handName:SetDrawLayer("OVERLAY")
    cardRow:SetFrameLevel(tray:GetFrameLevel() + 2)
    P.handName:SetPoint("LEFT", cardRow, "RIGHT", 16, 0)
    P.handName:SetWordWrap(false)
    UI.Accent(P.handName)
    P.handHit = CreateFrame("Frame", nil, tray)
    P.handHit:SetPoint("TOPLEFT", P.handName, "TOPLEFT")
    P.handHit:SetPoint("BOTTOMRIGHT", P.handName, "BOTTOMRIGHT")
    P.handHit:SetScript("OnEnter", function(self)
        if not P.handDetail or P.handDetail == P.handName:GetText() then return end
        ns.TipOwner(self)
        GameTooltip:SetText(P.handName:GetText(), 1, 1, 1)
        GameTooltip:AddLine(P.handDetail, nil, nil, nil, true)
        GameTooltip:Show()
    end)
    P.handHit:SetScript("OnLeave", GameTooltip_Hide)

    local row = CreateFrame("Frame", nil, bar)
    row:SetSize(10, 26)
    row:SetPoint("BOTTOM", 0, 8)
    P.actRow = row
    P.fold = UI:Button(row, "Fold", 80, function()
        local legal = legalFor(P.view)
        PK():Play(P.view, (legal and legal.fold) and "fold" or "prefold")
    end)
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
    P.amount:SetJustifyH("CENTER")
    P.amount:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        P.raise:Click()
    end)
    P.amount:SetScript("OnTextChanged", function()
        P:RaiseLabel()
        local v = tonumber(P.amount:GetText())
        if v and not P.sliding then
            P.syncing = true
            P.slider:SetValue(v)
            P.syncing = nil
        end
    end)
    local slider = CreateFrame("Slider", nil, bar)
    slider:SetSize(240, 16)
    slider:SetSize(150, 16)
    slider:SetPoint("RIGHT", cardRow, "LEFT", -54, 0)
    slider:SetOrientation("HORIZONTAL")
    slider:SetMinMaxValues(0, 1)
    slider:SetValueStep(1)
    if slider.SetObeyStepOnDrag then slider:SetObeyStepOnDrag(true) end
    slider:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    local track = slider:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT")
    track:SetPoint("RIGHT")
    track:SetHeight(4)
    UI.Paint(track, "th")
    slider.low = UI:Text(slider, "GameFontDisableSmall")
    slider.low:SetPoint("RIGHT", slider, "LEFT", -6, 0)
    slider.high = UI:Text(slider, "GameFontDisableSmall")
    slider.high:SetPoint("LEFT", slider, "RIGHT", 6, 0)
    slider:SetScript("OnValueChanged", function(_, v)
        if P.syncing then return end
        local lo, hi = slider:GetMinMaxValues()
        local step = P.view and P.view.sb or 1
        v = math.floor(v / step + 0.5) * step
        v = math.max(lo, math.min(hi, v))
        P.sliding = true
        P.amount:SetText(tostring(math.floor(v)))
        P.sliding = nil
    end)
    tip(slider, "Raise size", "Drag to set the amount|nThe box and the buttons set it too")
    P.slider = slider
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
    local function preBox(label, width)
        local b = CreateFrame("Button", nil, row)
        b:SetSize(width, 22)
        b.box = UI.Adopt(CreateFrame("CheckButton", nil, b, "UICheckButtonTemplate"))
        b.box:SetSize(22, 22)
        b.box:SetPoint("LEFT", 0, 0)
        b.label = UI:Text(b, "GameFontHighlight", label)
        b.label:SetPoint("LEFT", b.box, "RIGHT", 2, 0)
        b.label:SetWordWrap(false)
        b:Hide()
        return b
    end
    local any = preBox("Call any", 96)
    local checkFold = preBox("Check/fold", 110)
    local function setPre(kind)
        P.pre = kind
        P.callAny = kind == "call" or nil
        any.box:SetChecked(kind == "call")
        checkFold.box:SetChecked(kind == "fold")
    end
    local function wire(b, kind)
        b:SetScript("OnClick", function() setPre(P.pre ~= kind and kind or nil) end)
        b.box:SetScript("OnClick", function(self) setPre(self:GetChecked() and kind or nil) end)
    end
    wire(any, "call")
    wire(checkFold, "fold")
    tip(any, "Call any", "Checks or calls any bet the moment the turn arrives|nClears after it acts")
    tip(checkFold, "Check/fold",
        "Checks the moment the turn arrives|nFolds instead if anyone has bet or raised|nClears after it acts")
    P.anyBox, P.foldBox = any, checkFold
    P.SetCallAny = function(_, on) setPre(on and "call" or nil) end
    P.SetPre = function(_, kind) setPre(kind) end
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
    function P:SetSide(side)
        self.side = side
        self.placeSig = nil
        timer:ClearAllPoints()
        cardRow:ClearAllPoints()
        P.handName:ClearAllPoints()
        slider:ClearAllPoints()
        row:ClearAllPoints()
        head:SetShown(side and true or false)
        self.rankButton:ClearAllPoints()
        self.muteButton:ClearAllPoints()
        cardRow:SetScale(side and 1 or NARROW_CARDS)
        if side then
            self.rankButton:SetPoint("RIGHT", head, "RIGHT", -3, 0)
            self.muteButton:SetPoint("RIGHT", self.rankButton, "LEFT", -4, 0)
            self:PlaceSide()
        else
            self.rankButton:SetPoint("TOPLEFT", 8, -8)
            self.muteButton:SetPoint("LEFT", self.rankButton, "RIGHT", 4, 0)
            timer:SetSize(300, 22)
            timer:SetPoint("TOP", 0, -6)
            cardRow:SetPoint("TOP", timer, "BOTTOM", 0, -10 / NARROW_CARDS)
            P.handName:SetPoint("LEFT", cardRow, "RIGHT", 12, 0)
            slider:SetSize(150, 16)
            slider:SetPoint("RIGHT", cardRow, "LEFT", -54, 0)
            self.tray:ClearAllPoints()
            self.tray:SetPoint("TOPLEFT", cardRow, "TOPLEFT", -8, 6)
            self.tray:SetPoint("BOTTOMRIGHT", P.handName, "RIGHT", 12, -(BIG_H * NARROW_CARDS) / 2 - 6)
            row:SetPoint("BOTTOM", 0, 6)
            row:SetHeight(26)
            for _, b in ipairs({ self.fold, self.call, self.raise, self.drawButton, self.sitIn, self.rebuy }) do
                UI.FitButton(b)
            end
            for _, b in ipairs(self.presets) do UI.FitButton(b) end
            self.amount:SetWidth(80)
        end
    end
    function P:PlaceSide()
        local inner, gap = HISTORY_W - 2 * SIDE_PAD, 6
        local y = -(22 + 8)
        timer:ClearAllPoints()
        timer:SetPoint("TOPLEFT", SIDE_PAD, y)
        timer:SetPoint("TOPRIGHT", -SIDE_PAD, y)
        timer:SetHeight(22)
        y = y - 22 - 10
        local dealt = false
        for _, c in ipairs(self.mine) do
            if c:IsShown() then dealt = true end
        end
        cardRow:ClearAllPoints()
        P.handName:ClearAllPoints()
        P.tray:ClearAllPoints()
        P.tray:SetShown(dealt)
        if dealt then
            P.tray:SetPoint("TOPLEFT", SIDE_PAD - 4, y + 2)
            P.tray:SetPoint("TOPRIGHT", -(SIDE_PAD - 4), y + 2)
            y = y - 8
            cardRow:SetPoint("TOP", bar, "TOP", 0, y)
            y = y - BIG_H - 6
            P.handName:SetPoint("TOP", bar, "TOP", 0, y)
            y = y - 16 - 6
            P.tray:SetHeight(BIG_H + 38)
            y = y - 12
        end
        slider:ClearAllPoints()
        if slider:IsShown() then
            slider:SetPoint("TOPLEFT", SIDE_PAD + 46, y)
            slider:SetPoint("TOPRIGHT", -(SIDE_PAD + 46), y)
            y = y - 16 - 12
        end
        local lines = { {}, {}, {}, {} }
        for _, b in ipairs(self.presets) do
            if b:IsShown() and self.raise:IsShown() then lines[1][#lines[1] + 1] = b end
        end
        if self.amount:IsShown() and self.raise:IsShown() then lines[2][#lines[2] + 1] = self.amount end
        if self.raise:IsShown() then lines[2][#lines[2] + 1] = self.raise end
        for _, b in ipairs({ self.anyBox, self.foldBox }) do
            if b:IsShown() then lines[3][#lines[3] + 1] = b end
        end
        for _, b in ipairs({ self.sitIn, self.rebuy, self.drawButton, self.fold, self.call }) do
            if b:IsShown() then lines[4][#lines[4] + 1] = b end
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", SIDE_PAD, y)
        row:SetPoint("TOPRIGHT", -SIDE_PAD, y)
        local ry = 0
        for k = 1, #lines do
            local list = lines[k]
            if #list > 0 then
                local w = math.floor((inner - gap * (#list - 1)) / #list)
                for n, b in ipairs(list) do
                    b.minWidth = 0
                    b:SetSize(w, 22)
                    b:ClearAllPoints()
                    b:SetPoint("TOPLEFT", row, "TOPLEFT", (n - 1) * (w + gap), ry)
                end
                ry = ry - 22 - gap
            end
        end
        row:SetHeight(math.max(1, -ry))
        bar:SetHeight(math.max(22 + 8 + 22 + 8, -(y + ry) + 6))
    end
    function P:PlaceRow(narrow)
        if not narrow then
            local sig = { tostring(self.side), math.floor(bar:GetWidth() or 0) }
            for _, b in ipairs({ self.sitIn, self.rebuy, self.drawButton, self.anyBox, self.foldBox, self.fold,
                self.call, self.raise, self.amount, slider }) do
                sig[#sig + 1] = b:IsShown() and math.floor(b:GetWidth() or 0) or "-"
            end
            for _, b in ipairs(self.presets) do sig[#sig + 1] = b:IsShown() and "p" or "-" end
            for _, c in ipairs(self.mine) do sig[#sig + 1] = c:IsShown() and "c" or "-" end
            sig = table.concat(sig, ":")
            if sig == self.placeSig then return end
            self.placeSig = sig
        end
        if self.side then return self:PlaceSide() end
        local list = {}
        for _, b in ipairs({ self.sitIn, self.rebuy, self.drawButton, self.anyBox, self.foldBox, self.fold,
            self.call }) do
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
        local room = (bar:GetWidth() or 0) - 24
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
    local function at(want)
        want = want % len
        local k = 1
        while k < steps and marks[k + 1] < want do k = k + 1 end
        local a = -math.pi / 2 - (k - 1) * 2 * math.pi / steps
        return { x = cx + math.cos(a) * rx, y = cy + math.sin(a) * ry + sh / 2 - DISC / 2 }
    end
    local d = len / (n + 1)
    local first = math.floor((n + 1) / 2 + 0.5)
    local spots = {}
    for i = 1, n do
        local j = (first + i - 2) % n + 1
        spots[i] = at(len / 2 + j * d)
    end
    return spots, rx, ry, at(len / 2)
end

local CHIP = 18
local BOARD_HALF = (5 * MID_W + 4 * 6) / 2 + 12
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
    st.label:SetPoint("LEFT", st, "BOTTOMLEFT", CHIP + 7, CHIP / 2)
    st.label:SetWordWrap(false)
    st.back = st:CreateTexture(nil, "BACKGROUND")
    st.back:SetPoint("TOPLEFT", st.label, "TOPLEFT", -4, 2)
    st.back:SetPoint("BOTTOMRIGHT", st.label, "BOTTOMRIGHT", 4, -2)
    UI.CardPaint(st.back, "banner")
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
        self.back:SetShown(label and true or false)
        self:SetShown(#list > 0)
    end
    return st
end

local function newFlyers(felt)
    local F = { pool = {}, felt = felt }
    local function step(f, dt)
        f.t = f.t + dt
        if f.t < 0 then return end
        f:SetAlpha(1)
        local k = math.min(1, f.t / FLY_SECONDS)
        local e = 1 - (1 - k) * (1 - k)
        f:ClearAllPoints()
        f:SetPoint("BOTTOMLEFT", F.felt, "BOTTOMLEFT", f.x0 + (f.x1 - f.x0) * e - (f.hw or CHIP / 2),
            f.y0 + (f.y1 - f.y0) * e - (f.hh or CHIP / 2))
        if k >= 1 then
            f:Hide()
            f.busy = nil
            f:SetScript("OnUpdate", nil)
        end
    end
    function F:Fly(x0, y0, x1, y1, amount, unit, delay)
        if not amount or amount <= 0 or (ns.char and ns.char.pkCalm) then return end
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
        f:SetAlpha(0)
        f:Show()
        f:SetScript("OnUpdate", step)
    end
    F.cards = {}
    function F:Card(x0, y0, x1, y1, delay)
        if ns.char and ns.char.pkCalm then return end
        local f
        for _, g in ipairs(self.cards) do
            if not g.busy then f = g end
        end
        if not f then
            f = newCard(self.felt, MINI_W, MINI_H)
            f:EnableMouse(false)
            f:SetFrameLevel(self.felt:GetFrameLevel() + 22)
            f:Set("back")
            f.hw, f.hh = MINI_W / 2, MINI_H / 2
            self.cards[#self.cards + 1] = f
        end
        f.busy = true
        f.x0, f.y0, f.x1, f.y1, f.t = x0, y0, x1, y1, -(delay or 0)
        f:SetAlpha(0)
        f:Show()
        f:SetScript("OnUpdate", step)
    end
    function F:Stop()
        for _, list in ipairs({ self.pool, self.cards }) do
            for _, g in ipairs(list) do
                g.busy = nil
                g:SetScript("OnUpdate", nil)
                g:Hide()
            end
        end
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
    tip(P.host, "Host a table", "Hold'em or Omaha or five-card draw|nPlay chips or gold stakes")
    P.list = UI:Scroll(P.left, LIST_WIDTH)
    P.list:SetPoint("TOPLEFT", P.listBar, "BOTTOMLEFT", 0, -38)
    P.list:SetPoint("BOTTOMRIGHT", -STRIP, 0)
    UI.UnderBar(P.list, 16)
    P.list.none = UI:Text(P.list.content, "GameFontDisable", "No tables open")
    P.list.none:SetPoint("TOPLEFT", 8, -6)
    P.rows = {}
    P.foldColumn = not opts.popped and UI:FoldColumn(P.left, { key = opts.foldKey or "games.poker", label = "Tables",
        width = UI.GamesDrawerWidth or LIST_WIDTH, fit = false,
        resizable = true, min = 130, max = 360, hide = { P.listBar },
        onChange = function() if P.Refresh then P:Refresh() end end })
    if P.foldColumn and UI.gameDrawers then UI.gameDrawers[#UI.gameDrawers + 1] = P.foldColumn end

    P.right = CreateFrame("Frame", nil, area)
    if opts.popped then
        P.left:Hide()
        P.left:SetWidth(1)
        P.right:SetPoint("TOPLEFT", 4, -4)
    else
        P.right:SetPoint("TOPLEFT", P.left, "TOPRIGHT", COL_GAP, 0)
    end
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
    b.sub = UI:Text(b, "GameFontHighlightLarge")
    b.sub:SetPoint("BOTTOMLEFT", b.title, "BOTTOMRIGHT", 10, 1)
    b.sub:SetWordWrap(false)
    b.facts = {}
    for i = 1, 9 do
        local pill = CreateFrame("Frame", nil, b)
        pill:SetHeight(18)
        local edge = pill:CreateTexture(nil, "BACKGROUND")
        edge:SetAllPoints()
        UI.Shade(edge, "well")
        local fill = pill:CreateTexture(nil, "BORDER")
        fill:SetPoint("TOPLEFT", 1, -1)
        fill:SetPoint("BOTTOMRIGHT", -1, 1)
        UI.Shade(fill, "band")
        pill.text = UI:Text(pill, "GameFontHighlightSmall")
        pill.text:SetPoint("CENTER", 0, 0)
        pill.text:SetWordWrap(false)
        if i == 1 then pill:SetPoint("BOTTOMLEFT", 12, 8) else
            pill:SetPoint("LEFT", b.facts[i - 1], "RIGHT", 6, 0)
        end
        b.facts[i] = pill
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
        local used = 0
        for i = #acts, 1, -1 do
            local btn = self.buttons[i]
            btn:ClearAllPoints()
            if prev then btn:SetPoint("RIGHT", prev, "LEFT", -6, 0) else btn:SetPoint("TOPRIGHT", -10, -8) end
            used = used + btn:GetWidth() + 6
            prev = btn
        end
        self.buttonsWidth = used
    end
    P.banner = b

    local hist = CreateFrame("Frame", nil, P.right)
    hist:SetWidth(HISTORY_W)
    hist:SetPoint("TOPRIGHT", b, "BOTTOMRIGHT", 0, -6)
    hist:SetPoint("BOTTOMRIGHT")
    well(hist)
    hist.bar = UI:SectionBar(hist, "Hand history")
    hist.bar:SetPoint("TOPLEFT")
    hist.bar:SetPoint("TOPRIGHT")
    hist.scroll = UI:Scroll(hist, HISTORY_W)
    hist.scroll:SetPoint("TOPLEFT", hist.bar, "BOTTOMLEFT", 0, -4)
    hist.scroll:SetPoint("BOTTOMRIGHT", -16, 4)
    UI.UnderBar(hist.scroll, 16)
    hist.lines = {}
    hist.none = UI:Text(hist.scroll.content, "GameFontDisable", "No hands yet")
    hist.none:SetPoint("TOPLEFT", 8, -4)
    hist:Hide()
    P.history = hist
    P.logs = {}

    local feltBox = CreateFrame("Frame", nil, P.right)
    feltBox:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 0, -6)
    feltBox:SetPoint("BOTTOMRIGHT", 0, ACTION_BAR + 6)
    P.feltBox = feltBox
    local felt = CreateFrame("Frame", nil, feltBox)
    felt:SetPoint("CENTER")
    felt:SetSize(FELT_W, FELT_H)
    well(felt)
    local function fitFelt()
        local w, h = feltBox:GetWidth() or 0, feltBox:GetHeight() or 0
        if w < 1 or h < 1 then return end
        local scale = math.min(1, w / FELT_W, h / FELT_H)
        if math.abs((felt:GetScale() or 1) - scale) > 0.001 then felt:SetScale(scale) end
        local fw, fh = w / scale, h / scale
        if math.abs((felt:GetWidth() or 0) - fw) > 0.5 or math.abs((felt:GetHeight() or 0) - fh) > 0.5 then
            felt:SetSize(fw, fh)
        end
    end
    feltBox:SetScript("OnSizeChanged", fitFelt)
    P.FitFelt = fitFelt
    P.tableArt = felt:CreateTexture(nil, "BACKGROUND", nil, 1)
    P.tableArt:SetTexture(ART .. "Table")
    P.felt = felt
    P.board = {}
    local center = CreateFrame("Frame", nil, felt)
    center:SetSize(5 * MID_W + 4 * 6, MID_H + 44)
    center:SetPoint("CENTER")
    for i = 1, 5 do
        local c = newCard(center, MID_W, MID_H)
        c:SetPoint("CENTER", center, "TOPLEFT", (i - 1) * (MID_W + 6) + MID_W / 2, -MID_H / 2)
        P.board[i] = c
    end
    P.pot = UI:Text(center, "GameFontNormalHuge")
    P.pot:SetPoint("TOP", center, "TOP", 0, -(MID_H + 12))
    UI.Accent(P.pot)
    P.potStack = newStack(felt, 6)
    P.potStack:SetPoint("TOPRIGHT", P.pot, "TOPLEFT", -6, 4)
    P.betStacks = {}
    for i = 1, 9 do
        P.betStacks[i] = newStack(felt, 6)
        P.betStacks[i]:Hide()
    end
    P.flyers = newFlyers(felt)
    P.anim = {}
    P.sidePots = UI:Text(center, "GameFontHighlightSmall")
    P.sidePots:SetPoint("TOP", P.pot, "BOTTOM", 0, -4)
    P.sidePots:SetJustifyH("CENTER")
    P.center = center
    local statusBox = CreateFrame("Frame", nil, felt)
    statusBox:SetHeight(44)
    statusBox:SetFrameLevel(felt:GetFrameLevel() + 30)
    local band = statusBox:CreateTexture(nil, "BACKGROUND")
    band:SetAllPoints()
    UI.CardPaint(band, "banner")
    local bandEdge = statusBox:CreateTexture(nil, "BORDER")
    bandEdge:SetPoint("TOPLEFT")
    bandEdge:SetPoint("TOPRIGHT")
    bandEdge:SetHeight(1)
    UI.CardPaint(bandEdge, "timer")
    local bandEdge2 = statusBox:CreateTexture(nil, "BORDER")
    bandEdge2:SetPoint("BOTTOMLEFT")
    bandEdge2:SetPoint("BOTTOMRIGHT")
    bandEdge2:SetHeight(1)
    UI.CardPaint(bandEdge2, "timer")
    statusBox.text = UI:Text(statusBox, "GameFontNormalHuge")
    statusBox.text:SetPoint("CENTER", 0, 0)
    statusBox.text:SetJustifyH("CENTER")
    UI.Accent(statusBox.text)
    statusBox:Hide()
    P.status = statusBox
    P.result = { SetText = function(_, text)
        statusBox:SetShown(text ~= nil and text ~= "")
        statusBox.text:SetText(text or "")
        local lines = 1
        for _ in (text or ""):gmatch("|n") do lines = lines + 1 end
        statusBox:SetHeight(18 + 26 * lines)
        statusBox:SetWidth(math.max(220, (statusBox.text:GetStringWidth() or 0) + 60))
    end }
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
    local dealer = CreateFrame("Frame", nil, felt)
    dealer:SetSize(SEAT_W, SEAT_H)
    dealer:SetFrameLevel(felt:GetFrameLevel() + 3)
    dealer.disc = dealer:CreateTexture(nil, "ARTWORK", nil, 1)
    dealer.disc:SetSize(DISC, DISC)
    dealer.disc:SetPoint("TOP")
    dealer.disc:SetTexture(ART .. "Seat")
    dealer.deck = {}
    for k = 1, 3 do
        local c = newCard(dealer, 16, 22)
        c:SetPoint("CENTER", dealer.disc, "CENTER", (k - 2) * 2, (k - 2) * 2)
        c:SetFrameLevel(dealer:GetFrameLevel() + k)
        c:Set("back")
        dealer.deck[k] = c
    end
    dealer.plate = CreateFrame("Frame", nil, dealer)
    dealer.plate:SetSize(SEAT_W, 34)
    dealer.plate:SetPoint("TOP", dealer.disc, "BOTTOM", 0, 8)
    dealer.plate:SetFrameLevel(dealer:GetFrameLevel() + 5)
    local dart = dealer.plate:CreateTexture(nil, "BACKGROUND")
    dart:SetAllPoints()
    dart:SetTexture(ART .. "Plate")
    dealer.name = UI:Text(dealer.plate, "GameFontNormalSmall", "Dealer")
    dealer.name:SetPoint("TOP", 0, -5)
    UI.Accent(dealer.name)
    dealer.status = UI:Text(dealer.plate, "GameFontHighlightSmall")
    dealer.status:SetPoint("TOP", dealer.name, "BOTTOM", 0, -2)
    dealer.status:SetWidth(SEAT_W - 12)
    dealer.status:SetJustifyH("CENTER")
    dealer.status:SetWordWrap(false)
    function dealer:Fit()
        self.status:SetWidth(0)
        local width = math.max(self.name:GetStringWidth() or 0, self.status:GetStringWidth() or 0) + 26
        width = math.max(72, math.min(SEAT_W, math.ceil(width)))
        self.plate:SetWidth(width)
        self.status:SetWidth(width - 12)
    end
    dealer:EnableMouse(true)
    tip(dealer, "Dealer", "A standard 52-card deck shuffled fresh each hand|nEvery seat adds to the shuffle and " ..
        "checks the deal after the hand")
    dealer:Hide()
    P.dealer = dealer
    felt:SetScript("OnSizeChanged", function() if P.view then P:Refresh() end end)

    P.actions = buildActions(P, P.right)
    function P:ToggleRankings()
        if not self.rankings then self.rankings = buildRankings(self) end
        local r = self.rankings
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", self.felt, "TOPLEFT", 8, -8)
        r:SetShown(not r:IsShown())
        if r:IsShown() then r:Mark(self.made, self.madeKick) end
    end
    P.actions:SetPoint("BOTTOMLEFT")
    P.actions:SetPoint("BOTTOMRIGHT")

    local function matches(view, q)
        if not q or q == "" then return true end
        local function hit(key) return key and UI.MemberName(key):lower():find(q, 1, true) ~= nil end
        if hit(view.host) then return true end
        for _, st in ipairs(view.seats or {}) do
            if hit(st.key) then return true end
        end
        return false
    end

    function P:Pick()
        local all = PK():List()
        local list = {}
        for _, v in ipairs(all) do
            if matches(v, self.query) then list[#list + 1] = v end
        end
        local mine = PK():Mine()
        if mine and not self.picked then self.pick = mine.id end
        local view = self.pick and PK().tables[self.pick]
        if view and view.state == "closed" then view = nil end
        if not view then view = mine or list[1] or all[1] end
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
                r.blinds:SetPoint("TOPLEFT", 8, -24)
                r.blinds:SetPoint("RIGHT", -8, 0)
                r.blinds:SetJustifyH("LEFT")
                r.blinds:SetWordWrap(false)
                r.host = UI:Text(r, "GameFontHighlightSmall")
                r.host:SetPoint("TOPLEFT", 8, -40)
                r.host:SetPoint("RIGHT", -8, 0)
                r.host:SetJustifyH("LEFT")
                r.host:SetWordWrap(false)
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

    function P:ConfirmLeave(view)
        local seat
        for _, s in ipairs(view.seats or {}) do
            if s.key == me() then seat = s end
        end
        if not seat then return end
        local _, p = PK():MyIndex(view)
        local live = p and not p.folded and view.phase ~= "done"
        local chips = (p and view.phase ~= "done") and p.stack or seat.stack
        local lines = { "Only the chips in front of the seat come back." }
        if live then lines[#lines + 1] = "Chips already in the pot stay in this hand." end
        lines[#lines + 1] = "Paid out: " .. number(chips) .. " chips"
        if view.value then
            lines[#lines + 1] = "Worth " .. PK().Coins(chips * view.value) .. " from the host"
        end
        UI:Confirm("Leave seat", table.concat(lines, "|n"), "Leave seat", function() PK():Stand(view) end)
    end

    function P:FillBanner(view)
        local b2 = self.banner
        local mySeat
        for _, s in ipairs(view.seats or {}) do
            if s.key == me() then mySeat = s end
        end
        local isHost = view.host == me()
        b2.title:SetText(variantLabel(view))
        b2.sub:SetText(dim("Table " .. view.n))
        local check
        local key = view.id .. "#" .. (view.handNo or 0)
        if view.reveal then
            local ok = PK().checked[key]
            if isHost then ok = true end
            check = ok == false and (UI.Bad() .. "Deck check failed|r") or (UI.Good() .. "Deck checked|r")
        end
        local acts = {}
        local canSit = not mySeat and not PK():Mine() and not taking(view) and view.state ~= "closed"
        local pickHint
        if canSit and #(view.seats or {}) < view.max then
            pickHint = "Click an open seat to sit"
        elseif canSit and freeBot(view) then
            pickHint = "Click an AI seat to take it"
        end
        if mySeat then
            if mySeat.sitout then
                acts[#acts + 1] = { "Sit in", function() PK():SitOut(view, false) end }
            else
                acts[#acts + 1] = { "Sit out", function() PK():SitOut(view, true) end }
            end
            if not isHost then acts[#acts + 1] = { "Leave seat", function() P:ConfirmLeave(view) end } end
        end
        if isHost then
            local tbl = PK().hosted[view.id]
            if tbl and tbl.paused then
                acts[#acts + 1] = { "Deal on", function() PK():Pause(view.id, false) end }
            else
                acts[#acts + 1] = { "Pause", function() PK():Pause(view.id, true) end }
            end
            acts[#acts + 1] = { "Close table", function()
                PK():Close(view.id)
                if opts.popped then
                    UI:TogglePoker(false)
                    ns.char = ns.char or {}
                    ns.char.game = "poker"
                    UI:ShowPage("games")
                end
            end }
        end
        local vote = view.vote
        if vote and not vote.passed and mySeat and not (vote.yes[me()] or vote.no[me()]) then
            table.insert(acts, 1, { "Vote no", function() PK():Vote(view, false) end })
            table.insert(acts, 1, { "Vote yes", function() PK():Vote(view, true) end })
        elseif isHost and not vote and not view.ranked then
            table.insert(acts, 1, { "Raise blinds", function() PK():Propose(view) end })
        end
        if (isHost or mySeat) and (view.value or view.flow) then
            table.insert(acts, 1, { isHost and "Bank" or "Money", function() UI:PokerBank(view.id) end })
        end
        if isHost and not view.value then
            local bots = 0
            for _, st in ipairs(view.seats or {}) do
                if PK().IsBot(st.key) then bots = bots + 1 end
            end
            if #(view.seats or {}) < view.max then
                table.insert(acts, 1, { "Add AI", function() PK():AddBots(view.id, 1) end })
            elseif bots > 0 then
                table.insert(acts, 1, { "Remove AI", function() PK():RemoveBots(view.id) end })
            end
        end
        b2:Actions(acts)
        local facts = { PK().LIMITS[view.limit] or "", blindsText(view), "Chips " .. number(view.buyin),
            "Seats " .. #(view.seats or {}) .. " of " .. view.max, "Turn " .. (view.turn or 30) .. " s",
            view.where == "guild" and "Guild table" or (view.where == "solo" and "Practice table" or "Group table") }
        if view.value then
            table.insert(facts, 2, UI.Hex("gold") .. "Ranked (Gold)|r")
            table.insert(facts, 3, UI.Hex("gold") .. "1 chip = " .. PK().Coins(view.value) .. "|r")
            local net = not isHost and view.bank and PK().Balance(view.bank[me()]) or 0
            if net > 0 then table.insert(facts, 2, UI.Good() .. "Guild bank owes " .. PK().Coins(net) .. "|r") end
            if net < 0 then table.insert(facts, 2, UI.Bad() .. "Owe guild bank " .. PK().Coins(-net) .. "|r") end
        else
            table.insert(facts, 2, view.ranked and (UI.Hex("gold") .. "Ranked (Points)|r") or dim("Casual"))
        end
        if view.every then table.insert(facts, 4, "Blinds up every " .. view.every .. " hands") end
        if vote then
            local yes, total = 0, #(view.seats or {})
            for _ in pairs(vote.yes or {}) do yes = yes + 1 end
            if vote.passed then
                table.insert(facts, 1, UI.Good() .. "Blinds " .. number(vote.sb) .. " and " .. number(vote.bb) ..
                    " next hand|r")
            else
                table.insert(facts, 1, UI.Hex("gold") .. "Vote on blinds " .. number(vote.sb) .. " and " ..
                    number(vote.bb) .. "|r")
                table.insert(facts, 2, yes .. " of " .. total .. " yes")
            end
        end
        if check then table.insert(facts, 2, check) end
        if pickHint then table.insert(facts, 1, UI.Hex("gold") .. pickHint .. "|r") end
        local seatFor = not mySeat and taking(view)
        if seatFor then
            table.insert(facts, 1, UI.Hex("gold") .. "Seat " .. seatFor.seat .. " joins from the next hand|r")
        end
        local width = b2:GetWidth() or 0
        local titleRight = 12 + (b2.title:GetStringWidth() or 0)
        b2.sub:SetShown(width < 1 or titleRight + 10 + (b2.sub:GetStringWidth() or 0) + 12 <
            width - (b2.buttonsWidth or 0) - 10)
        local room = width - 24
        local used = 0
        for i, pill in ipairs(b2.facts) do
            local text = facts[i]
            pill.text:SetText(text or "")
            local pw = math.ceil((pill.text:GetStringWidth() or 0) + 16)
            pill:SetWidth(pw)
            used = used + pw + (i > 1 and 6 or 0)
            pill:SetShown(text ~= nil and text ~= "" and (used <= room or i == 1 or width < 1))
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
        local spots, rx, ry, top = seatSpots(view.max, w, h)
        self.dealer:ClearAllPoints()
        self.dealer:SetPoint("TOP", self.felt, "BOTTOMLEFT", top.x, top.y + DISC / 2)
        self.dealer:Show()
        self.dealerX, self.dealerY = top.x, top.y
        local word = ({ starting = "Next hand soon", shuffle = "Shuffling", done = "Hand over" })[view.phase]
        if not word and view.hand then word = "Hand " .. number(view.handNo) end
        self.dealer.status:SetText(dim(word or "Waiting"))
        self.dealer:Fit()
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
                local shift = n - 1
                local spot = spots[shift + 1]
                seat:ClearAllPoints()
                seat:SetPoint("TOP", self.felt, "BOTTOMLEFT", spot.x, spot.y + DISC / 2)
                seat:Show()
                seat.seatNo = n
                local s = bySeat[n]
                local entry = s and players[s.key]
                local p = entry and entry.p
                seat.sitHere = not s and not PK():Mine()
                seat.takeBot = s and not mySeatNo and not PK():Mine() and PK().IsBot(s.key) and not s.taker
                    and not taking(view)
                local acting = view.phase == "bet" or view.phase == "draw"
                seat:Turn(p ~= nil and hand.toAct == entry.i and acting)
                seat:Dealer(view.button == n and hand ~= nil)
                seat:Class(s and s.key)
                if not s then
                    seat.name:SetText(dim("Seat " .. n))
                    seat.stack:SetText(seat.sitHere and (UI.Hex("gold") .. "Sit here|r") or "")
                    seat.status:SetText("")
                    seat:Cards({})
                    seat:Fit()
                    seat:Fade(0.7)
                else
                    seat:Fade((s.sitout or (p and p.folded)) and 0.55 or 1)
                    seat.name:SetText(who(s.key))
                    local stack = p and p.stack or s.stack
                    seat.stack:SetText(number(stack))
                    seat:Fit()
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
                        if s.leaving and not showing then
                            status = dim(s.taker and ("Seat to " .. who(s.taker)) or "Leaving")
                        end
                    elseif s.unpaid then
                        status = UI.Hex("warn") .. "Buy-in due|r"
                    elseif s.sitout then
                        status = dim(s.stack > 0 and "Sitting out" or "Out of chips")
                    elseif s.leaving then
                        status = dim(s.taker and ("Seat to " .. who(s.taker)) or "Leaving")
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
        local seen = self.boardSeen
        local fresh = seen and seen.id == view.id and seen.hand == view.handNo and seen.n or #board
        self.boardSeen = { id = view.id, hand = view.handNo, n = #board }
        for i, c in ipairs(self.board) do
            if not boardGame then
                c:Hide()
            elseif board[i] and i > fresh then
                c:Flip(board[i], FLY_SECONDS + (i - fresh - 1) * 0.1)
            elseif board[i] then
                c:Set(board[i])
            elseif hand then
                c:Set("back")
            else
                c:Slot()
            end
        end
        local pot = potOf(view)
        local done = view.phase == "done"
        self.pot:SetText(hand and not done and ("Pot " .. number(pot)) or "")
        local side = {}
        if hand and not done then
            local caps, capped = {}, {}
            for _, p in ipairs(hand.players) do
                if p.allin and not p.folded and not capped[p.total] then
                    capped[p.total] = true
                    caps[#caps + 1] = p.total
                end
            end
            table.sort(caps)
            local prev, pots = 0, {}
            for _, cap in ipairs(caps) do
                local amount = 0
                for _, p in ipairs(hand.players) do
                    amount = amount + math.max(0, math.min(p.total or 0, cap) - prev)
                end
                if amount > 0 then pots[#pots + 1] = amount end
                prev = cap
            end
            local rest = pot
            for _, a in ipairs(pots) do rest = rest - a end
            if rest > 0 then pots[#pots + 1] = rest end
            if #pots > 1 then
                for k, a in ipairs(pots) do
                    side[#side + 1] = (k == 1 and "Main pot " or (#pots > 2 and ("Side pot " .. (k - 1) .. " ") or
                        "Side pot ")) .. UI.Hex("gold") .. number(a) .. "|r"
                end
            end
        end
        self.sidePots:SetText(table.concat(side, "|n"))
        self:FillChips(view, spots, w, h)
        local lines = {}
        local away = PK().HostAway(view)
        if away then
            lines = { UI.Hex("warn") .. "Host away|r", dim("Table paused"),
                dim("Cancels in " .. math.floor(away / 60) .. ":" .. string.format("%02d", away % 60)) }
        elseif done and view.result then
            for _, r in ipairs(view.result) do
                lines[#lines + 1] = who(r.key) .. " wins " .. number(r.won)
                if r.detail or r.best then lines[#lines + 1] = dim(r.detail or r.best) end
            end
        elseif view.phase == "starting" then
            lines[1] = (view.handNo or 0) > 0 and "Next hand soon" or "First hand soon"
        elseif view.phase == "shuffle" then
            lines[1] = "Shuffling"
        elseif not hand then
            local ready = 0
            for _, s in ipairs(view.seats or {}) do
                if s.stack > 0 and not s.sitout then ready = ready + 1 end
            end
            lines[1] = ready < 2 and "Waiting for players" or "Waiting for the host"
        end
        self.status:ClearAllPoints()
        if done and boardGame then
            self.status:SetPoint("TOP", self.center, "TOP", 0, -(MID_H + 8))
        else
            self.status:SetPoint("CENTER", self.felt, "CENTER", 0, 0)
        end
        self.result:SetText(table.concat(lines, "|n"))
    end

    function P:FillChips(view, spots, w, h)
        local hand = view.hand
        local unit = math.max(1, view.sb or 1)
        local cx, cy = w / 2, h / 2
        local potX, potY = cx - 24, cy - 34
        local where = {}
        local boxes = { { cx - BOARD_HALF, cx + BOARD_HALF, cy - 52, cy + 58 } }
        local erx = math.max(40, w / 2 - SEAT_W / 2 - 6) + 14
        local ery = math.max(30, h / 2 - SEAT_H / 2 - 6) + 16
        for _, sp in ipairs(spots) do
            local sy = sp.y - (SEAT_H / 2 - DISC / 2)
            boxes[#boxes + 1] = { sp.x - SEAT_W / 2 + 4, sp.x + SEAT_W / 2 - 4, sy - SEAT_H / 2, sy + SEAT_H / 2 }
        end
        if self.dealerX then
            local dyy = self.dealerY - (SEAT_H / 2 - DISC / 2)
            boxes[#boxes + 1] = { self.dealerX - SEAT_W / 2, self.dealerX + SEAT_W / 2, dyy - SEAT_H / 2 + 20,
                dyy + SEAT_H / 2 }
        end
        for _, s in ipairs(view.seats or {}) do
            local shift = s.seat - 1
            local spot = spots[shift + 1]
            if spot then
                local ex, ey = spot.x, spot.y - (SEAT_H / 2 - DISC / 2)
                local dir = ex < cx and 1 or -1
                local function cost(x, y)
                    local x0, x1, y0, y1 = x - CHIP / 2, x + 52, y - CHIP / 2 - 2, y + CHIP + 8
                    local c = 0
                    for _, pt in ipairs({ { x0, y0 }, { x1, y0 }, { x0, y1 }, { x1, y1 } }) do
                        if ((pt[1] - cx) / erx) ^ 2 + ((pt[2] - cy) / ery) ^ 2 > 1 then c = c + 2000 end
                    end
                    for _, k in ipairs(boxes) do
                        local ox = math.min(x1, k[2]) - math.max(x0, k[1])
                        local oy = math.min(y1, k[4]) - math.max(y0, k[3])
                        if ox > 0 and oy > 0 then c = c + ox * oy end
                    end
                    return c
                end
                local cands = {}
                for t = 0.22, 0.75, 0.03 do cands[#cands + 1] = { ex + (cx - ex) * t, ey + (cy - ey) * t } end
                for _, dy in ipairs({ -6, -26, 14 }) do
                    cands[#cands + 1] = { ex + dir * (SEAT_W / 2 + 14), ey + dy }
                    cands[#cands + 1] = { ex - dir * (SEAT_W / 2 + 14) - 52, ey + dy }
                end
                local bx, by, best
                for _, c in ipairs(cands) do
                    local v = cost(c[1], c[2])
                    if not best or v < best then
                        bx, by, best = c[1], c[2], v
                        if v == 0 then break end
                    end
                end
                where[s.key] = { x = spot.x, y = spot.y, bx = bx, by = by }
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
        end
        local dx, dy = self.dealerX or cx, self.dealerY or (h - 30)
        if hand and sameHand and prev.street ~= hand.street and PK().VARIANTS[view.variant].board then
            local n = ({ flop = 3, turn = 1, river = 1 })[hand.street] or 0
            for k = 1, n do self.flyers:Card(dx, dy, cx - 40 + k * 20, cy + 20, (k - 1) * 0.08) end
        end
        if hand and not sameHand and prev.id == view.id then
            local k = 0
            local rounds = PK().VARIANTS[view.variant].hole
            local n = #hand.players
            local start = hand.sbIndex or 1
            for r = 1, math.min(rounds, 2) do
                for j = 0, n - 1 do
                    local p = hand.players[(start - 1 + j) % n + 1]
                    local at = p and where[p.key]
                    if at then
                        self.flyers:Card(dx, dy, at.x + 18 + (r - 1) * 11, at.y + 6, k * 0.09)
                        k = k + 1
                    end
                end
                if r == rounds then break end
            end
        end
        if hand and not sameHand and prev.id == view.id then
            for key, amount in pairs(bets) do
                local at = where[key]
                if at and amount > 0 then self.flyers:Fly(at.x, at.y, at.bx, at.by, amount, unit) end
            end
        end
        local sfx
        local log = hand and hand.log or {}
        if hand and sameHand then
            if view.phase == "done" and prev.phase ~= "done" then
                for _, r in ipairs(view.result or {}) do
                    if r.key == me() and (r.won or 0) > 0 then sfx = "win" end
                end
                if not sfx then
                    for _, p in ipairs(hand.players or {}) do
                        if p.key == me() and p.shown and not p.folded then sfx = "death" end
                    end
                end
            end
            if not sfx and prev.street ~= hand.street and PK().VARIANTS[view.variant].board then sfx = "board" end
            if not sfx and #log > (prev.logN or 0) then
                local a = log[#log].a
                sfx = (a == "check" and "check") or ((a == "raise" or a == "bet") and "raise") or nil
            end
            if not sfx then
                for key, amount in pairs(bets) do
                    if amount > (prev.bets and prev.bets[key] or 0) then sfx = "chips" end
                end
            end
        elseif hand and prev.id == view.id then
            sfx = "cards"
        end
        if sfx then self.lastSound = sound(sfx) and sfx or nil end
        self.anim = { id = view.id, hand = view.handNo, street = hand and hand.street, phase = view.phase,
            bets = bets, logN = #log }
    end

    function P:FillActions(view)
        local cards = PK():Hole(view) or {}
        local i, mine = PK():MyIndex(view)
        local folded = mine and mine.folded
        local dealt = view.id .. ":" .. tostring(view.handNo)
        local deal = #cards > 0 and self.mineDealt ~= dealt and self.mineDealt ~= nil
        if #cards > 0 then self.mineDealt = dealt end
        for k, c in ipairs(self.mine) do
            if cards[k] and not folded and deal then
                c:Flip(cards[k], 0.5 + (k - 1) * 0.12)
                c.mark:Hide()
                c:SetAlpha(1)
            elseif cards[k] and not folded then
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
        local best, lit, made = "", {}, nil
        if #cards >= 2 and not folded and view.hand then
            local ok, cat, kick, marks = pcall(PK().Made, view.variant, cards, view.hand.board or {})
            if ok and cat then
                best, lit, made = PK().HandTitle(cat, kick), marks or {}, cat
                self.handDetail = PK().HandName(cat, kick)
            end
        end
        if best == "" then self.handDetail = nil end
        self.handName:SetText(best)
        self.made, self.madeKick = made, made and select(2, PK().Made(view.variant, cards, view.hand.board or {}))
        local any = next(lit) ~= nil
        local function mark(c)
            if not any or not c.code or c.code == "back" then return c:Lit(nil) end
            c:Lit(lit[c.code] and true or false)
        end
        for _, c in ipairs(self.mine) do mark(c) end
        for _, c in ipairs(self.board) do mark(c) end
        if self.rankings and self.rankings:IsShown() then self.rankings:Mark(made, self.madeKick) end
        local away = PK().HostAway(view)
        local myTurn = not away and i and view.hand and view.hand.toAct == i
        local turnKey = myTurn and table.concat({ view.id, view.handNo or 0, view.hand.street or "",
            view.phase or "", #(view.hand.log or {}) }, ":") or nil
        if turnKey and turnKey ~= self.turnKey then sound("turn") end
        self.turnKey = turnKey
        local legal = myTurn and legalFor(view) or nil
        self.drawing = myTurn and view.phase == "draw"
        if not self.drawing then self.discard = {} end
        local seat
        for _, s in ipairs(view.seats or {}) do
            if s.key == me() then seat = s end
        end
        local early = not away and not myTurn and mine and not mine.folded and not mine.allin and view.phase == "bet"
            and #cards > 0
        self.fold:SetShown((legal ~= nil and legal.fold == true) or early and true or false)
        local handKey = view.id .. ":" .. tostring(view.handNo)
        if self.anyHand ~= handKey then
            self.anyHand = handKey
            self:SetPre(nil)
        end
        if mine and mine.folded then self:SetPre(nil) end
        self.anyBox:SetShown(early and true or false)
        self.foldBox:SetShown(early and true or false)
        if myTurn and self.pre and legal and view.phase == "bet" then
            local kind = self.pre
            self:SetPre(nil)
            if legal.check then
                PK():Play(view, "check")
            elseif kind == "call" then
                PK():Play(view, "call")
            else
                PK():Play(view, "fold")
            end
        end
        self.call:SetShown(legal ~= nil)
        if legal then
            self.call:SetText(legal.check and "Check" or ("Call " .. number(legal.call)))
            UI.FitButton(self.call)
        end
        local canRaise = legal ~= nil and legal.raise ~= nil
        local shown = math.min(#cards, 5)
        local step = BIG_W + 6
        if self.side and shown > 1 then step = math.min(step, math.floor((HISTORY_W - 16 - BIG_W) / (shown - 1))) end
        if self.cardSig ~= shown .. ":" .. step then
            self.cardSig = shown .. ":" .. step
            for k, c in ipairs(self.mine) do
                c:ClearAllPoints()
                c:SetPoint("CENTER", self.cardRow, "LEFT", (k - 1) * step + BIG_W / 2, 0)
                c:SetFrameLevel(self.cardRow:GetFrameLevel() + k)
            end
            self.cardRow:SetWidth(math.max(1, (shown - 1) * step + BIG_W))
        end
        if not self.side then self.tray:SetShown(shown > 0) end
        local cardRoom = shown * (BIG_W + 6)
        self.slider:SetShown(canRaise and view.limit ~= "fl" and legal.raise.max > legal.raise.min and
            (self.side or (self.actions:GetWidth() or 0) - cardRoom > 500))
        self.raise:SetShown(canRaise)
        self.amount:SetShown(canRaise)
        for _, b2 in ipairs(self.presets) do b2:SetShown(canRaise and view.limit ~= "fl") end
        if canRaise then
            if self.lastTurn ~= view.handNo .. ":" .. #(view.hand.log or {}) then
                self.lastTurn = view.handNo .. ":" .. #(view.hand.log or {})
                self.amount:SetText(tostring(legal.raise.min))
            end
            self.amount:SetShown(view.limit ~= "fl")
            self.syncing = true
            self.slider:SetMinMaxValues(legal.raise.min, math.max(legal.raise.min + 1, legal.raise.max))
            self.slider:SetValue(tonumber(self.amount:GetText()) or legal.raise.min)
            self.syncing = nil
            self.slider.low:SetText(number(legal.raise.min))
            self.slider.high:SetText(number(legal.raise.max))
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
        if away then
            prompt = UI.Hex("warn") .. "Host away|r"
        elseif self.drawing then
            prompt = "Pick cards to swap"
        elseif myTurn and PK():Waiting(view) then
            prompt = UI.Hex("warn") .. "Waiting on host|r"
        elseif myTurn then
            prompt = UI.Hex("gold") .. "Turn to act|r"
        elseif not seat and taking(view) then
            prompt = UI.Hex("gold") .. "Seat taken: playing from the next hand|r"
        elseif view.hand and view.hand.toAct and (view.phase == "bet" or view.phase == "draw") then
            local p = view.hand.players[view.hand.toAct]
            prompt = dim("Waiting on ") .. who(p.key)
        elseif not seat then
            prompt = dim("Watching")
        end
        self.promptText = prompt
        self.clockLeft = not away and view.left and ((view.leftAt or GetTime()) + view.left) or nil
        self.clockTotal = view.turn or 30
        self:Tick()
    end

    local VERBS = { fold = "folds", check = "checks", call = "calls", raise = "raises to", bet = "bets" }
    local function cardText(code)
        local r, st = code:sub(1, 1), code:sub(2, 2)
        local red = st == "h" or st == "d"
        local c = UI.CARD_PAINT[red and "logRed" or "logBlack"]
        local col = math.floor(c[1] * 255) .. ":" .. math.floor(c[2] * 255) .. ":" .. math.floor(c[3] * 255)
        return (r == "T" and "10" or r) .. "|T" .. ART .. (UI.SUIT_ART[st] or "Spade") ..
            ":12:12:0:0:64:64:0:64:0:64:" .. col .. "|t"
    end

    function P:Record(view)
        local L = self.logs[view.id]
        if not L then
            local saved = ns.char and ns.char.pkLogs and ns.char.pkLogs[view.id]
            L = { lines = {} }
            if type(saved) == "table" and type(saved.lines) == "table" then
                for k, line in ipairs(saved.lines) do L.lines[k] = line end
                L.hand, L.n, L.street, L.done = saved.hand, saved.n, saved.street, saved.done
            end
            self.logs[view.id] = L
        end
        local function add(text) L.lines[#L.lines + 1] = text end
        local hand = view.hand
        if hand and L.hand ~= view.handNo then
            L.hand, L.n, L.street, L.done = view.handNo, 0, nil, nil
            add(UI.Hex("gold") .. "Hand " .. number(view.handNo) .. "|r")
            local sb, bb = hand.players[hand.sbIndex or 0], hand.players[hand.bbIndex or 0]
            if sb then add(who(sb.key) .. dim(" small blind ") .. number(hand.sb)) end
            if bb then add(who(bb.key) .. dim(" big blind ") .. number(hand.bb)) end
        end
        if hand then
            local function street(name)
                if not name or name == L.street then return end
                if L.street then
                    local count = ({ flop = 3, turn = 4, river = 5 })[name]
                    local text = UI.Hex("gold") .. (STREET_NAMES[name] or name) .. "|r"
                    if count then
                        local cards = {}
                        for k = 1, count do
                            if hand.board and hand.board[k] then cards[#cards + 1] = cardText(hand.board[k]) end
                        end
                        text = text .. "  " .. table.concat(cards, " ")
                    end
                    add(text)
                end
                L.street = name
            end
            local log = hand.log or {}
            for k = (L.n or 0) + 1, #log do
                local e = log[k]
                street(e.street)
                if e.a == "draw" then
                    add(who(e.key) .. dim((e.n or 0) > 0 and (" draws " .. e.n) or " stands pat"))
                else
                    local amount = (e.a == "call" or e.a == "raise" or e.a == "bet") and (" " .. number(e.n or 0)) or ""
                    add(who(e.key) .. dim(" " .. (VERBS[e.a] or e.a)) .. amount)
                end
            end
            L.n = #log
            if view.phase ~= "done" then street(hand.street) end
        end
        if view.phase == "done" and view.result and not L.done and L.hand then
            L.done = true
            if hand and hand.board and #hand.board > 0 then
                local cards = {}
                for k, c in ipairs(hand.board) do cards[k] = cardText(c) end
                add(UI.Hex("gold") .. "Board|r  " .. table.concat(cards, " "))
            end
            for _, p in ipairs(hand and hand.players or {}) do
                if p.shown and not p.folded then
                    local cards = {}
                    for c in p.shown:gmatch("%S+") do cards[#cards + 1] = cardText(c) end
                    add(who(p.key) .. dim(" shows ") .. table.concat(cards, " ") ..
                        (p.detail and ("|n" .. dim(p.detail)) or ""))
                end
            end
            for _, r in ipairs(view.result) do
                local detail = r.detail and r.detail ~= r.best and ("|n" .. dim(r.detail)) or ""
                add(UI.Good() .. who(r.key) .. " wins " .. number(r.won) .. "|r" ..
                    (r.best and ("|n" .. r.best) or "") .. detail)
            end
        end
        while #L.lines > 150 do table.remove(L.lines, 1) end
        P.SaveLog(view.id, L)
        return L
    end

    function P.SaveLog(id, L)
        ns.char = ns.char or {}
        ns.char.pkLogs = ns.char.pkLogs or {}
        local logs = ns.char.pkLogs
        logs[id] = { lines = L.lines, hand = L.hand, n = L.n, street = L.street, done = L.done, at = time() }
        local ids = {}
        for k, v in pairs(logs) do
            if type(v) == "table" then ids[#ids + 1] = k else logs[k] = nil end
        end
        table.sort(ids, function(x, y) return (logs[x].at or 0) > (logs[y].at or 0) end)
        for k = 4, #ids do logs[ids[k]] = nil end
    end

    function P:FillHistory(view)
        local box = self.history
        local L = self:Record(view)
        local content = box.scroll.content
        local width = math.max(60, box.scroll:GetWidth() - 12)
        content:SetWidth(width + 8)
        local y = -4
        for k = 1, math.max(#L.lines, #box.lines) do
            local fs = box.lines[k]
            if L.lines[k] and not fs then
                fs = UI:Text(content, "GameFontHighlightSmall")
                fs:SetJustifyH("LEFT")
                box.lines[k] = fs
            end
            if fs then
                fs:SetShown(L.lines[k] ~= nil)
                if L.lines[k] then
                    fs:ClearAllPoints()
                    fs:SetPoint("TOPLEFT", 8, y)
                    fs:SetWidth(width)
                    fs:SetText(L.lines[k])
                    local gap = L.lines[k + 1] and L.lines[k + 1]:find("^|cff%x+Hand ") and 10 or 3
                    y = y - (fs:GetStringHeight() or 12) - gap
                end
            end
        end
        box.none:SetShown(#L.lines == 0)
        content:SetHeight(math.max(1, -y))
        local count = #L.lines
        if count ~= box.count then
            box.count = count
            local max = math.max(0, -y - box.scroll:GetHeight())
            box.scroll:SetVerticalScroll(max)
        end
    end

    function P:Tick()
        local away = self.view and PK().HostAway(self.view)
        if away or self.wasAway then
            self.wasAway = away
            if not self.ticking then
                self.ticking = true
                self:Refresh()
                self.ticking = nil
                return
            end
        end
        local prompt = self.promptText or ""
        self.timer:SetShown(prompt ~= "")
        if not self.clockLeft or not self.view or (self.view.phase ~= "bet" and self.view.phase ~= "draw") then
            self.prompt:SetText(prompt)
            self.timeFill:Hide()
            return
        end
        local left = math.max(0, math.floor(self.clockLeft - GetTime() + 0.5))
        if self.turnKey and left >= 1 and left <= 10 then
            local beat = self.turnKey .. ":" .. left
            if self.warned ~= beat then
                self.warned = beat
                sound("warn")
            end
        end
        self.prompt:SetText(prompt .. "  " .. (left <= 10 and UI.Hex("warn") or UI.Hex("white")) .. left .. " s|r")
        local k = math.max(0, math.min(1, left / math.max(1, self.clockTotal or 30)))
        self.timeFill:SetShown(k > 0)
        self.timeFill:SetWidth(math.max(1, self.timer:GetWidth() * k))
        UI.CardPaint(self.timeFill, left <= 10 and "timerLow" or "timer")
    end

    P.rank = UI:Scroll(P.left, LIST_WIDTH)
    P.rank:SetPoint("TOPLEFT", P.listBar, "BOTTOMLEFT", 0, -2)
    P.rank:SetPoint("BOTTOMRIGHT", -STRIP, 0)
    UI.UnderBar(P.rank, 16)
    P.rank.none = UI:Text(P.rank.content, "GameFontDisable", "No tables played yet")
    P.rank.none:SetPoint("TOPLEFT", 8, -6)
    P.rank.rows = {}
    P.rank:Hide()

    P.recordArea = CreateFrame("Frame", nil, P.right)
    P.recordArea:SetPoint("TOPLEFT", P.banner, "BOTTOMLEFT", 0, -6)
    P.recordArea:SetPoint("BOTTOMRIGHT")
    P.recordArea:Hide()
    local rec = UI:Panel(P.recordArea, "Record", 300)
    rec:SetPoint("TOPLEFT")
    P.recVals = {}
    for _, def in ipairs({ { "wallet", "Points" }, { "chips", "Net points" }, { "claims", "Daily claims" },
        { "tables", "Tables played" }, { "gold", "Net gold" }, { "best", "Best gold table" } }) do
        local v = UI:Text(rec, "GameFontHighlight", "")
        rec:AddRow(def[2], v)
        P.recVals[def[1]] = v
    end
    P.recordArea:SetScript("OnSizeChanged", function(_, w) rec:SetWidth(math.max(200, (w - 16) / 2)) end)
    local recent = UI:Panel(P.recordArea, "Recent tables", 300)
    recent:SetPoint("TOPLEFT", rec, "TOPRIGHT", 16, 0)
    recent:SetPoint("RIGHT")
    P.recentVals = {}
    for i = 1, 8 do
        local v = UI:Text(recent, "GameFontHighlight", "")
        recent:AddRow("", v)
        P.recentVals[i] = v
    end
    P.recentPanel = recent
    P.recentNone = UI:Text(recent, "GameFontDisable", "No tables yet")
    P.recentNone:SetPoint("TOPLEFT", 9, -30)

    local function signed(n, gold)
        local text = gold and PK().Coins(math.abs(n)) or number(math.abs(n))
        if n > 0 then return UI.Good() .. "+" .. text .. "|r" end
        if n < 0 then return UI.Bad() .. "-" .. text .. "|r" end
        return dim(text)
    end

    function P:BoardList()
        local games = PK():Games()
        local standings = PK().Standings(games)
        local byKey = {}
        for _, r in ipairs(standings) do byKey[r.key] = r end
        local list = {}
        if self.boardKind == "gold" then
            for _, r in ipairs(standings) do
                if r.goldTables > 0 then list[#list + 1] = { key = r.key, value = r.gold, r = r } end
            end
        else
            local seen = {}
            local function add(key)
                if not key or seen[key] or PK().IsBot(key) then return end
                seen[key] = true
                list[#list + 1] = { key = key, value = PK():Wallet(key, games), r = byKey[key] }
            end
            for _, r in ipairs(standings) do add(r.key) end
            for _, k in ipairs(PK():Claimers()) do add(k) end
            add(me())
        end
        table.sort(list, function(x, y)
            if x.value ~= y.value then return x.value > y.value end
            return x.key < y.key
        end)
        return list, games
    end

    function P:FillBoard()
        local list, games = self:BoardList()
        local gold = self.boardKind == "gold"
        local q = self.query or ""
        local content = self.rank.content
        content:SetWidth(math.max(1, self.rank:GetWidth()))
        local shown = 0
        local pick = self.boardPick or me()
        local place, picked
        for i, r in ipairs(list) do
            if r.key == pick then place, picked = i, r end
            if q == "" or UI.MemberName(r.key):lower():find(q, 1, true) then
                shown = shown + 1
                local row = self.rank.rows[shown]
                if not row then
                    row = CreateFrame("Button", nil, content)
                    row:SetHeight(26)
                    row:SetPoint("TOPLEFT", 0, -(shown - 1) * 26)
                    row:SetPoint("RIGHT")
                    row.stripe = row:CreateTexture(nil, "BACKGROUND")
                    row.stripe:SetAllPoints()
                    UI.Shade(row.stripe, "stripe")
                    row.sel = row:CreateTexture(nil, "BACKGROUND", nil, 1)
                    row.sel:SetAllPoints()
                    UI.Shade(row.sel, "selected")
                    row.hl = row:CreateTexture(nil, "HIGHLIGHT")
                    row.hl:SetAllPoints()
                    UI.Shade(row.hl, "hover")
                    row.place = UI:Text(row, "GameFontDisableSmall")
                    row.place:SetPoint("LEFT", 8, 0)
                    row.place:SetWidth(26)
                    row.name = UI:Text(row, "GameFontHighlight")
                    row.name:SetPoint("LEFT", 36, 0)
                    row.name:SetWordWrap(false)
                    row.net = UI:Text(row, "GameFontHighlight")
                    row.net:SetPoint("RIGHT", -8, 0)
                    row.net:SetJustifyH("RIGHT")
                    row.name:SetPoint("RIGHT", row.net, "LEFT", -6, 0)
                    row:SetScript("OnClick", function(self2)
                        P.boardPick = self2.key
                        P:Refresh()
                    end)
                    self.rank.rows[shown] = row
                end
                row.key = r.key
                row.place:SetText("#" .. i)
                row.name:SetText(UI.BoardName(r.key, who(r.key)))
                row.net:SetText(gold and signed(r.value, true) or number(r.value))
                row.stripe:SetShown(shown % 2 == 0)
                row.sel:SetShown(r.key == pick)
                row:Show()
            end
        end
        for i = shown + 1, #self.rank.rows do self.rank.rows[i]:Hide() end
        self.rank.none:SetText(q ~= "" and "Nobody found" or (gold and "No gold tables yet" or "No points yet"))
        self.rank.none:SetShown(shown == 0)
        self.rank:Fit(shown * 26)
        local b2 = self.banner
        local acts = {}
        if not gold and ns.Ledger and ns.Ledger.IsOfficerKey and ns.Ledger:IsOfficerKey(me()) then
            acts[1] = { "Reset wallet", function()
                UI:Confirm("Reset wallet", "Reset " .. UI.MemberName(pick) .. "'s points wallet to " ..
                    number(PK().START_CHIPS) .. " chips?|nPast tables stay in the history.", "Reset wallet",
                    function()
                        if not PK():ResetWallet(pick) then ns:Print("Officers only") end
                        P:Refresh()
                    end)
            end }
        end
        b2:Actions(acts)
        b2.title:SetText(UI.ColoredName(pick))
        local facts = { picked and ((gold and "Gold rank " or "Points rank ") .. place .. " of " .. #list) or
            (gold and "No gold tables yet" or "No points yet") }
        for i, pill in ipairs(b2.facts) do
            pill.text:SetText(facts[i] or "")
            pill:SetWidth(math.ceil((pill.text:GetStringWidth() or 0) + 16))
            pill:SetShown(facts[i] ~= nil)
        end
        local r = picked and picked.r or { tables = 0, goldTables = 0, gold = 0, best = 0, chips = 0 }
        self.recVals.wallet:SetText(number(PK():Wallet(pick, games)))
        self.recVals.chips:SetText(signed(r.chips))
        self.recVals.claims:SetText(number((PK():Claims(pick))))
        self.recVals.tables:SetText(number(r.tables))
        self.recVals.gold:SetText(signed(r.gold, true))
        self.recVals.best:SetText(r.best > 0 and PK().Coins(r.best) or dim("None"))
        local n = 0
        for _, g in ipairs(games) do
            if n >= 8 then break end
            local net = PK().NetIn(g, pick)
            if net then
                n = n + 1
                local variant = PK().VARIANTS[g.variant]
                local row = self.recentPanel.rows[n]
                row.label:SetText((variant and variant.short or "Poker") .. dim("  " .. date("!%d %b", g.at or 0)))
                self.recentVals[n]:SetText((g.value or 0) > 0 and signed(net * g.value, true) or signed(net))
                row:Show()
            end
        end
        for i = n + 1, 8 do self.recentPanel.rows[i]:Hide() end
        self.recentPanel:SetHeight(23 + math.max(1, n) * 26 + 4)
        self.recentNone:SetShown(n == 0)
    end

    function P:Refresh()
        if not area:IsVisible() then return end
        local board = self.tab == "board"
        self.list:SetShown(not board)
        self.host:SetShown(not board)
        self.rank:SetShown(board)
        self.recordArea:SetShown(board)
        self.listBar.title:SetText(board and "Leaderboard" or "Tables")
        if self.kindPick then self.kindPick:SetShown(board) end
        if opts.popped then
            self.left:SetShown(board)
            self.left:SetWidth(board and LIST_WIDTH or 1)
            self.right:ClearAllPoints()
            if board then
                self.right:SetPoint("TOPLEFT", self.left, "TOPRIGHT", COL_GAP, 0)
            else
                self.right:SetPoint("TOPLEFT", 4, -4)
            end
            self.right:SetPoint("BOTTOMRIGHT", -4, 4)
        end
        if self.walletText then
            self.walletText:ClearAllPoints()
            self.walletText:SetPoint("LEFT", board and self.kindPick or self.tabSeg, "RIGHT", 16, 0)
            self.walletText:SetText(dim("Points ") .. number(PK():Live(me())))
            self.claim:SetShown(PK():CanClaim())
        end
        if board then
            self.banner:Show()
            self.feltBox:Hide()
            self.actions:Hide()
            self.history:Hide()
            return self:FillBoard()
        end
        self.feltBox:Show()
        local list = self:Pick()
        self:FillList(list)
        local view = self.view
        local has = view ~= nil
        self.banner:SetShown(has)
        self.actions:SetShown(has)
        self.feltBox:ClearAllPoints()
        self.feltBox:SetPoint("TOPLEFT", has and self.banner or self.right, has and "BOTTOMLEFT" or "TOPLEFT", 0,
            has and -6 or 0)
        local rw, rh = self.right:GetWidth() or 0, self.right:GetHeight() or 0
        local feltH = rh - BANNER - 6
        local sideFit = math.min(1, (rw - HISTORY_W - 6) / FELT_W, feltH / FELT_H)
        local barFit = math.min(1, rw / FELT_W, (feltH - ACTION_BAR - 6) / FELT_H)
        local wide = has and rw >= 720 and sideFit >= barFit
        local inset = wide and (HISTORY_W + 6) or 0
        self.history:SetShown(wide)
        self.feltBox:SetPoint("BOTTOMRIGHT", -inset, (has and not wide) and (ACTION_BAR + 6) or 0)
        self.FitFelt()
        self.actions:ClearAllPoints()
        if wide then
            self.actions:SetPoint("TOPRIGHT", self.banner, "BOTTOMRIGHT", 0, -6)
            self.actions:SetWidth(HISTORY_W)
            self.history:ClearAllPoints()
            self.history:SetPoint("TOPLEFT", self.actions, "BOTTOMLEFT", 0, -6)
            self.history:SetPoint("BOTTOMRIGHT")
        else
            self.actions:SetPoint("BOTTOMLEFT")
            self.actions:SetPoint("BOTTOMRIGHT", -inset, 0)
            self.actions:SetHeight(ACTION_BAR)
        end
        if self.side ~= wide then self:SetSide(wide) end
        self.empty:SetShown(not has)
        self.tableArt:SetShown(has)
        self.dealer:SetShown(has)
        self.emptyHost:SetShown(not has)
        if not has then
            self.empty:SetText("No table picked|n" .. dim("Host one or pick one from Tables"))
            for _, c in ipairs(self.board) do c:Hide() end
            for _, s in ipairs(self.seats) do s:Hide() end
            self.potStack:Hide()
            for _, st in ipairs(self.betStacks) do st:Hide() end
            self.flyers:Stop()
            self.sidePots:SetText("")
            self.anim = {}
            self.pot:SetText("")
            self.result:SetText("")
            return
        end
        self:FillBanner(view)
        self:FillFelt(view)
        self:FillActions(view)
        if wide then self:FillHistory(view) else self:Record(view) end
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
    local anchor
    if opts.search ~= false and not opts.popped then
        anchor = UI:CreateSearchBox({ toolbar = bar }, "Search players", function(text)
            P.query = text
            P:Refresh()
        end)
    end
    local seg
    seg = UI:Segment(bar, 180, { { "tables", opts.popped and "Table" or "Tables" }, { "board", "Leaderboard" } },
        function(v)
        P.tab = v
        seg:SetSelected(v)
        P:Refresh()
    end)
    seg:SetSelected("tables")
    if anchor then seg:SetPoint("LEFT", anchor, "RIGHT", 14, 0) else seg:SetPoint("LEFT", 4, 0) end
    P.tabSeg = seg
    P.boardKind = "chips"
    P.kindPick = UI:Dropdown(bar, 100, function()
        return { { "chips", "Points" }, { "gold", "Gold" } }
    end, function(v)
        P.boardKind = v
        P.kindPick:SetValue(v)
        P:Refresh()
    end)
    P.kindPick:SetValue("chips")
    P.kindPick:SetPoint("LEFT", seg, "RIGHT", 8, 0)
    P.kindPick:Hide()
    P.walletText = UI:Text(bar, "GameFontHighlight")
    P.walletText:SetWordWrap(false)
    P.claim = UI:Button(bar, "Claim " .. number(PK().DAILY_CHIPS), 70, function() PK():Claim() end)
    P.claim:SetPoint("LEFT", P.walletText, "RIGHT", 8, 0)
    UI.FitButton(P.claim)
    tip(P.claim, "Daily points", "Adds " .. number(PK().DAILY_CHIPS) .. " points once a day")
    return P
end

local mainPage
local window

local function poppedOut()
    return window ~= nil and window:IsShown()
end

local function coverFor(P, area)
    local cover = CreateFrame("Frame", nil, area)
    cover:SetAllPoints(P.right)
    cover:SetFrameLevel(area:GetFrameLevel() + 60)
    cover:EnableMouse(true)
    local fill = cover:CreateTexture(nil, "BACKGROUND")
    fill:SetAllPoints()
    UI.CardPaint(fill, "banner")
    local line = UI:Text(cover, "GameFontNormalHuge", "Currently popped out.")
    line:SetPoint("CENTER", 0, 18)
    UI.Accent(line)
    local here = UI:Button(cover, "Play here", 140, function()
        UI:TogglePoker(false)
        P:Refresh()
    end)
    here:SetPoint("TOP", line, "BOTTOM", 0, -16)
    cover:Hide()
    return cover
end

function UI.PokerPage(area, bar, opts)
    local P = newPage(area, bar, opts)
    if not (opts and opts.popped) then
        mainPage = P
        P.cover = coverFor(P, area)
        P.cover:SetShown(poppedOut())
    end
    return P
end

local function myTurn()
    local view = PK():Mine()
    local hand = view and view.hand
    if hand and hand.toAct and (view.phase == "bet" or view.phase == "draw") then
        local p = hand.players[hand.toAct]
        if p and p.key == me() then return true end
    end
    local DR = ns.Deathroll
    local lobby = DR and DR.Mine and DR:Mine()
    return lobby ~= nil and DR._current and DR._current(lobby) == me()
end

function UI.PokerLooking()
    if poppedOut() then return true end
    local hub = _G.GHOSTMainFrame
    return hub ~= nil and hub:IsShown() and UI.GetCurrentPage ~= nil and UI:GetCurrentPage() == "games"
        and (ns.char and ns.char.game) == "poker"
end

function UI:PokerWatch()
    local DR = ns.Deathroll
    local seated = PK():Mine() ~= nil or (DR and DR.Mine and DR:Mine() ~= nil) or false
    if UI.SetTabLive then UI:SetTabLive("games", seated) end
    local looking = poppedOut() or (UI.GetCurrentPage and UI:GetCurrentPage() == "games" and
        _G.GHOSTMainFrame and _G.GHOSTMainFrame:IsShown())
    if UI.SetTabAlert then UI:SetTabAlert("games", myTurn() and not looking) end
    if mainPage and mainPage.cover then mainPage.cover:SetShown(poppedOut()) end
end

local FLOW_NAMES = { inn = "Bought in", paid = "Traded in", out = "Cashed out", back = "Paid back",
    deposit = "Paid guild bank" }

function UI:PokerBank(id)
    local book = PK().hosted[id] or (ns.char and ns.char.pkBooks and ns.char.pkBooks[id]) or PK().tables[id]
    if not book then return end
    local isHost = book.host == me()
    local WIDTH = 400
    local dlg = UI:Dialog(isHost and "Table bank" or "Table money", WIDTH, 300)
    local players = UI:Panel(dlg.body, "Balances", WIDTH - 28)
    players:SetPoint("TOPLEFT")
    local keys = {}
    for k in pairs(book.bank or {}) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do
        local net = PK().Balance(book.bank[k])
        local cell = CreateFrame("Frame")
        cell:SetSize(210, 22)
        local text = UI:Text(cell, "GameFontHighlight")
        text:SetPoint("LEFT")
        if net > 0 then
            text:SetText(UI.Good() .. "Guild bank owes " .. PK().Coins(net) .. "|r")
        elseif net < 0 then
            text:SetText(UI.Bad() .. "Owes guild bank " .. PK().Coins(-net) .. "|r")
        else
            text:SetText(dim("Even"))
        end
        if net ~= 0 and isHost then
            local done = UI:Button(cell, "Settled", 64, function()
                PK():SettleUp(id, k)
                UI:CloseDialog()
                UI:PokerBank(id)
            end)
            done:SetHeight(18)
            done:SetPoint("RIGHT")
            tip(done, "Settled", "Marks the balance paid outside a tracked trade")
        end
        players:AddRow(UI.ColoredName(k), cell)
    end
    if #keys == 0 then players:AddNote("No buy-ins at this table") end
    players:AddNote("Gold owed goes into the guild bank")
    players:AddNote("Deposits there settle the debt")
    players:AddNote("Trades between seats show here for every seat")
    local flow = UI:Panel(dlg.body, "Money flow", WIDTH - 28)
    flow:SetPoint("TOPLEFT", players, "BOTTOMLEFT", 0, -UI.SECTION_GAP)
    local list = book.flow or {}
    local shown = 0
    for i = #list, math.max(1, #list - 7), -1 do
        local f = list[i]
        local what = f.what == "trade" and ("Gave " .. who(f.to)) or (FLOW_NAMES[f.what] or f.what)
        local line = UI:Text(flow, "GameFontHighlight", what .. "  " .. PK().Coins(f.c))
        flow:AddRow(who(f.key), line)
        shown = shown + 1
    end
    if shown == 0 then flow:AddNote("No gold has moved yet") end
    UI:FitDialogHeight(dlg, players:GetHeight() + UI.SECTION_GAP + flow:GetHeight() + 4)
    UI:DialogButton(dlg, "Close", function() UI:CloseDialog() end)
    return dlg
end

function UI:TogglePoker(show)
    if not window then
        local template = "BasicFrameTemplateWithInset"
        if UI.HasTemplate("ButtonFrameTemplate") then template = "ButtonFrameTemplate" end
        window = UI.Adopt(CreateFrame("Frame", "GHOSTPokerFrame", UIParent, template))
        window:SetSize(980, 640)
        window:SetFrameStrata("HIGH")
        window:SetToplevel(true)
        window:SetClampedToScreen(true)
        window:EnableMouse(true)
        window:SetMovable(true)
        window:SetResizable(true)
        if window.SetResizeBounds then window:SetResizeBounds(760, 520, 1600, 1000) end
        local function savePlace()
            window:StopMovingOrSizing()
            local point, _, rel, x, y = window:GetPoint()
            ns.char = ns.char or {}
            ns.char.pkPlace = { point, rel, x, y }
        end
        local drag = CreateFrame("Frame", nil, window)
        drag:SetPoint("TOPLEFT", 58, 0)
        drag:SetPoint("TOPRIGHT", -28, 0)
        drag:SetHeight(22)
        drag:EnableMouse(true)
        drag:RegisterForDrag("LeftButton")
        drag:SetScript("OnDragStart", function() window:StartMoving() end)
        drag:SetScript("OnDragStop", savePlace)
        local place = ns.char and ns.char.pkPlace
        if place then
            window:SetPoint(place[1], UIParent, place[2], place[3], place[4])
        else
            window:SetPoint("CENTER", 0, 60)
        end
        UI:DressWindow(window)
        function window:ShowTitle()
            local guild = IsInGuild() and GetGuildInfo("player")
            local title = guild and ("Poker: " .. guild) or "Poker"
            if self.SetTitle then
                self:SetTitle(title)
            elseif self.TitleText then
                self.TitleText:SetText(title)
            end
        end
        window:ShowTitle()
        local top = CreateFrame("Frame", nil, window)
        top:SetPoint("TOPLEFT", 62, -28)
        top:SetPoint("TOPRIGHT", -10, -28)
        top:SetHeight(28)
        local body = CreateFrame("Frame", nil, window.body ~= window and window.body or window)
        if window.body ~= window then
            body:SetPoint("TOPLEFT", UI.PAGE_INSET, -UI.PAGE_INSET)
            body:SetPoint("BOTTOMRIGHT", -UI.PAGE_INSET, UI.PAGE_INSET)
        else
            body:SetPoint("TOPLEFT", 6, -60)
            body:SetPoint("BOTTOMRIGHT", -6, 26)
        end
        local P = newPage(body, top, { foldKey = "games.poker.pop", popped = true })
        window.page = P
        local grip = CreateFrame("Button", nil, window)
        grip:SetSize(14, 14)
        grip:SetFrameLevel(window:GetFrameLevel() + 10)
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
        local hub = UI:Button(window, "Guild Hub", 80, function()
            ns.char = ns.char or {}
            ns.char.game = "poker"
            UI:ShowPage("games")
        end)
        UI.FitButton(hub)
        hub:SetHeight(18)
        if window.CloseButton then
            hub:SetPoint("RIGHT", window.CloseButton, "LEFT", -2, 0)
        else
            hub:SetPoint("TOPRIGHT", -30, -2)
        end
        local level = window:GetFrameLevel()
        for _, child in ipairs({ window.NineSlice, window.CloseButton, window.TitleContainer }) do
            if type(child) == "table" and child.GetFrameLevel then level = math.max(level, child:GetFrameLevel()) end
        end
        hub:SetFrameLevel(level + 1)
        local size = ns.char and ns.char.pkSize
        if size then window:SetSize(size[1], size[2]) end
        window:SetScript("OnShow", function()
            window:ShowTitle()
            UI:DressWindow(window)
            P:Refresh()
            UI:PokerWatch()
        end)
        window:SetScript("OnHide", function()
            UI:PokerWatch()
            if mainPage then mainPage:Refresh() end
        end)
        window:SetScript("OnSizeChanged", function() P:Refresh() end)
        tinsert(UISpecialFrames, "GHOSTPokerFrame")
        window:Hide()
    end
    local open = show or not window:IsShown()
    if open and mainPage and mainPage.pick then
        window.page.pick, window.page.picked = mainPage.pick, true
    end
    window:SetShown(open)
end

local watcher = {}
ns.RegisterCallback(watcher, "POKER_CHANGED", function() UI:PokerWatch() end)
ns.RegisterCallback(watcher, "DEATHROLL_CHANGED", function() UI:PokerWatch() end)
if hooksecurefunc then hooksecurefunc(UI, "ShowPage", function() UI:PokerWatch() end) end
