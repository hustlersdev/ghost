local ADDON, ns = ...
local UI = ns.UI

local ART = "Interface\\AddOns\\GHOST\\Media\\Cards\\"
local SMALL = 30
local HALF_TURN = 0.12
local RANKS = { A = "Ace", K = "King", Q = "Queen", J = "Jack", T = "Ten", ["9"] = "Nine", ["8"] = "Eight",
    ["7"] = "Seven", ["6"] = "Six", ["5"] = "Five", ["4"] = "Four", ["3"] = "Three", ["2"] = "Two" }
local SUITS = { s = "Spades", h = "Hearts", d = "Diamonds", c = "Clubs" }
local COURT = { J = "Jack", Q = "Queen", K = "King" }
local PAINTED = { Js = true, Qs = true, Ks = true, Jh = true, Qh = true, Kh = true, Qd = true, Kd = true }

local function sheet(frame, inset, layer, level)
    local t = frame:CreateTexture(nil, layer or "BACKGROUND", nil, level)
    t:SetTexture(ART .. "Card")
    t:SetTexCoord(4 / 128, 124 / 128, 4 / 256, 172 / 256)
    t:SetPoint("TOPLEFT", inset, -inset)
    t:SetPoint("BOTTOMRIGHT", -inset, inset)
    return t
end

function UI.CardSlot(frame)
    UI.CardTint(sheet(frame, 0, "BACKGROUND", 1), "slot")
    UI.CardTint(sheet(frame, 1, "BACKGROUND", 2), "feltRim")
end

local function build(c, w)
    local small = w < SMALL
    c.edge, c.face = sheet(c, 0, "BACKGROUND", 1), sheet(c, 1, "BACKGROUND", 2)
    c.inner = sheet(c, small and 2 or 3, "BACKGROUND", 3)
    UI.CardTint(c.inner, "back")
    c.rank = UI:Text(c, small and "GameFontHighlight" or (w >= 56 and "GameFontNormalHuge" or "GameFontNormalLarge"))
    c.rank:SetWordWrap(false)
    c.suit = c:CreateTexture(nil, "ARTWORK", nil, 2)
    if small then
        c.rank:SetPoint("TOPLEFT", 2, -1)
        c.suit:SetSize(math.floor(w * 0.6), math.floor(w * 0.6))
        c.suit:SetPoint("BOTTOMRIGHT", -2, 2)
    else
        c.big = c:CreateTexture(nil, "ARTWORK", nil, 1)
        c.emblem = c:CreateTexture(nil, "ARTWORK", nil, 3)
        c.emblem:SetSize(math.floor(w * 0.62), math.floor(w * 0.62))
        c.emblem:SetPoint("CENTER")
        c.emblem:Hide()
    end
    c.dim = sheet(c, 0, "OVERLAY", 3)
    UI.CardTint(c.dim, "dim")
    c.dim:Hide()
    c.mark = sheet(c, 0, "OVERLAY", 2)
    UI.CardTint(c.mark, "picked")
    c.mark:Hide()
end

local function index(c, w, h, beside)
    if c.beside == beside then return end
    c.beside = beside
    local size = math.floor(w * (beside and 0.24 or 0.2) + 0.5)
    c.suit:SetSize(size, size)
    c.rank:ClearAllPoints()
    c.suit:ClearAllPoints()
    if beside then
        c.rank:SetPoint("LEFT", c, "TOPLEFT", 5, -math.floor(h / 7))
        c.suit:SetPoint("LEFT", c.rank, "RIGHT", 3, 0)
    else
        c.rank:SetPoint("CENTER", c, "TOPLEFT", math.floor(w * 0.21), -math.floor(h / 7))
        c.suit:SetPoint("CENTER", c, "TOPLEFT", math.floor(w * 0.21), -math.floor(h * 0.31))
    end
end

local function faceShown(c, on)
    c.rank:SetShown(on)
    c.suit:SetShown(on)
    if c.big then c.big:SetShown(on and not c.covered) end
end

local function backShown(c, on)
    c.inner:SetShown(on)
    if not c.emblem then return end
    if on and not c.hasEmblem then
        c.hasEmblem = UI.GuildEmblem(c.emblem)
        if c.hasEmblem then UI.GuildBackFill(c.inner, c.emblem, true) end
    end
    c.emblem:SetShown(on and c.hasEmblem == true)
end

local function figure(c, w, r, s)
    local red = s == "h" or s == "d"
    c.big:ClearAllPoints()
    if PAINTED[r .. s] then
        c.big:SetTexture(ART .. COURT[r] .. UI.SUIT_ART[s])
        c.big:SetSize(w - 2, w - 2)
        c.big:SetPoint("BOTTOM", 0, 1)
        return UI.CardTint(c.big, "plain")
    end
    local size = math.floor(w * (COURT[r] and 0.68 or 0.6))
    c.big:SetTexture(ART .. (COURT[r] or UI.SUIT_ART[s]))
    c.big:SetSize(size, size)
    c.big:SetPoint("BOTTOM", 0, math.floor(w * (COURT[r] and 0.12 or 0.16)))
    UI.CardTint(c.big, red and "red" or "black")
end

function UI.NewCard(parent, w, h)
    local c = CreateFrame("Frame", nil, parent)
    c:SetSize(w, h)
    build(c, w)
    if w >= 22 then
        c:EnableMouse(true)
        c:SetScript("OnEnter", function(self)
            local code = self.code
            if not code or code == "back" then return end
            ns.TipOwner(self)
            GameTooltip:SetText(RANKS[code:sub(1, 1)] .. " of " .. SUITS[code:sub(2, 2)], 1, 1, 1)
            GameTooltip:Show()
        end)
        c:SetScript("OnLeave", GameTooltip_Hide)
    end
    local function still(self)
        if not self.flipping then return end
        self.flipping = nil
        self:SetScript("OnUpdate", nil)
        self:SetWidth(w)
    end
    if w >= SMALL then index(c, w, h, false) end
    function c:Beside(on) index(self, w, h, on) end
    function c:Covered(on)
        self.covered = on
        if self.big then self.big:SetShown(self.rank:IsShown() and not on) end
    end
    function c:ghostPlace() self.rank:SetShadowOffset(0, 0) end
    function c:Set(code)
        if self.flipping and code == self.flipCode then return end
        if not self.flipping and code and code ~= "back" and code == self.code and self:IsShown()
            and self.rank:IsShown() then return end
        still(self)
        self:SetShown(code ~= nil)
        self.code = code
        if not code then return end
        local back = code == "back"
        UI.CardTint(self.edge, back and "edge" or "faceEdge")
        UI.CardTint(self.face, back and "backEdge" or "face")
        faceShown(self, not back)
        backShown(self, back)
        if back then return self:Lit(nil) end
        local r, s = code:sub(1, 1), code:sub(2, 2)
        local red = s == "h" or s == "d"
        self.rank:SetText(r == "T" and "10" or r)
        UI.SuitText(self.rank, s)
        self:ghostPlace()
        self.suit:SetTexture(ART .. UI.SUIT_ART[s] .. "M")
        UI.CardTint(self.suit, red and "red" or "black")
        if self.big then figure(self, w, r, s) end
    end
    function c:Lit(on)
        self.dim:SetShown(on == false)
    end
    function c:Flip(code, delay)
        if ns.char and ns.char.pkCalm then return self:Set(code) end
        if self.flipping and code == self.flipCode then return end
        self:Set("back")
        self.flipping, self.flipCode, self.flipT, self.turned = true, code, -(delay or 0), nil
        self:SetScript("OnUpdate", function(f, dt)
            f.flipT = f.flipT + dt
            local t = f.flipT
            if t < 0 then return end
            if t < HALF_TURN then
                f:SetWidth(math.max(1, w * (1 - t / HALF_TURN)))
            elseif t < 2 * HALF_TURN then
                if not f.turned then
                    f.turned = true
                    f.flipping = nil
                    f:Set(f.flipCode)
                    f.flipping = true
                    faceShown(f, false)
                end
                f:SetWidth(math.max(1, w * (t - HALF_TURN) / HALF_TURN))
            else
                still(f)
                f:Set(f.flipCode)
            end
        end)
    end
    function c:Slot()
        still(self)
        self:Show()
        self.code = nil
        UI.CardTint(self.edge, "slot")
        UI.CardTint(self.face, "feltRim")
        self:Lit(nil)
        faceShown(self, false)
        backShown(self, false)
    end
    return c
end
