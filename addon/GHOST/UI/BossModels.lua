local ADDON, ns = ...
local UI = ns.UI

UI.BOSS_MODELS_LIVE = 4
UI.BOSS_MODEL_DISTANCE = 2

local pool, failed = {}, {}
local LOAD_WAIT = 1.5
local TURN_RATE = 0.012

function UI.BossModelsOn()
    return UI.Look().bossModels ~= false
end

function UI.BossNames(raid, bossName)
    for _, r in ipairs(bossName and ns.RAIDS or {}) do
        for _, entry in ipairs(r.name == raid and r.bosses or {}) do
            if type(entry) == "table" and entry[1] == bossName then return entry end
        end
    end
    return { bossName }
end

function UI.BossModelFailed(display)
    return failed[display] == true
end

local function hasModel(m)
    if m.ghostLoaded then return true end
    local ok, id = pcall(m.GetModelFileID, m)
    return ok and type(id) == "number" and id > 0
end

local LOAD_TRIES = 2

local function frame(m)
    if m.SetPortraitZoom then m:SetPortraitZoom(0) end
    if m.SetCamDistanceScale then m:SetCamDistanceScale(UI.BOSS_MODEL_DISTANCE) end
    if m.SetPosition then m:SetPosition(0, 0, 0) end
    m:SetFacing(m.ghostFacing or 0)
end

local function turn(self)
    local x = GetCursorPosition()
    local scale = self:GetEffectiveScale() or 1
    self.ghostFacing = (self.ghostFacing or 0) + ((x - (self.dragX or x)) / scale) * TURN_RATE
    self.dragX = x
    self:SetFacing(self.ghostFacing)
end

local function newModel()
    local m = CreateFrame("PlayerModel", nil, UIParent)
    m:Hide()
    m:EnableMouse(true)
    m:SetScript("OnModelLoaded", function(self)
        self.ghostLoaded = true
        frame(self)
        if self.ghostCard then self.ghostCard:Settle() end
    end)
    m:SetScript("OnShow", function(self)
        if self.display then
            self:SetDisplayInfo(self.display)
            frame(self)
        end
    end)
    m:SetScript("OnMouseDown", function(self)
        self.dragX = GetCursorPosition()
        self:SetScript("OnUpdate", turn)
    end)
    m:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)
    m:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
    m:SetScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:SetText(self.ghostName or "")
        GameTooltip:AddLine("Drag to turn", 1, 1, 1)
        GameTooltip:Show()
    end)
    m:SetScript("OnLeave", GameTooltip_Hide)
    return m
end

local function acquire()
    for _, m in ipairs(pool) do
        if not m.ghostCard then return m end
    end
    if #pool >= UI.BOSS_MODELS_LIVE then return nil end
    local m = newModel()
    pool[#pool + 1] = m
    return m
end

function UI.BossModelsInUse()
    local n = 0
    for _, m in ipairs(pool) do
        if m.ghostCard then n = n + 1 end
    end
    return n
end

local Card = {}

function Card:Fill(raid, bossName, label)
    self.raid, self.boss, self.label = raid, bossName, label or bossName
    local names = UI.BossNames(raid, bossName)
    local banner, region
    if ns.Art then banner, region = ns.Art.Banner(raid) end
    self.fade:SetShown(UI.CoverArt(self.art, banner, region, 0.4))
    local display = bossName and UI.BossModelsOn() and ns.Art and ns.Art.Model(raid, names) or nil
    if display and failed[display] then display = nil end
    if display ~= self.display then self:Detach() end
    self.display = display
    if self.model then self.model.ghostName = self.label end
    self.portrait = bossName and ns.Art and ns.Art.Boss(raid, names) or nil
    self:Settle()
end

function Card:Frame(m)
    local w = math.max(40, (self:GetWidth() or 0) - 8)
    local h = math.max(40, (self:GetHeight() or 0) - 36)
    local side = math.min(w, h)
    m:ClearAllPoints()
    m:SetPoint("CENTER", self, "CENTER", 0, -14)
    m:SetSize(side, math.min(h, side * 1.35))
end

function Card:Settle()
    local m = self.model
    if m then self:Frame(m) end
    local live = m ~= nil and m.ghostLoaded == true
    local face = not (self.display and (live or self.waiting)) and self.portrait
    self.face:SetShown(UI.CoverArt(self.face, face or nil, ns.Art and ns.Art.PORTRAIT) and true or false)
    local h = math.max(32, math.min((self:GetHeight() or 0) - 20, 110, ((self:GetWidth() or 0) - 20) / 2))
    self.face:SetSize(h * 2, h)
    self.name:SetText(self.label or self.raid or "")
end

function Card:Attach()
    if not self.display or self.model then return self.model ~= nil end
    local m = acquire()
    if not m then return false end
    self.model, m.ghostCard = m, self
    m.ghostLoaded, m.ghostName, m.ghostFacing = nil, self.label, 0
    m:SetParent(self)
    self:Frame(m)
    m:SetFrameLevel((self:GetFrameLevel() or 1) + 2)
    m:ClearModel()
    m:Show()
    m.display = self.display
    m:SetDisplayInfo(self.display)
    frame(m)
    self.waiting = true
    local display = self.display
    m.ghostToken = (m.ghostToken or 0) + 1
    local token = m.ghostToken
    local tries = 0
    local function check()
        if m.ghostCard ~= self or m.ghostToken ~= token then return end
        tries = tries + 1
        if not hasModel(m) and tries < LOAD_TRIES then
            C_Timer.After(LOAD_WAIT, check)
            return
        end
        self.waiting = nil
        if not hasModel(m) then
            failed[display] = true
            self.display = nil
            self:Detach()
        end
        self:Settle()
    end
    C_Timer.After(LOAD_WAIT, check)
    self:Settle()
    return true
end

function Card:Detach()
    local m = self.model
    self.waiting = nil
    if not m then return end
    self.model, m.ghostCard, m.display, m.ghostLoaded = nil, nil, nil, nil
    m:ClearModel()
    m:Hide()
    m:SetParent(UIParent)
    m:ClearAllPoints()
    self:Settle()
end

function UI:BossCard(parent)
    local card = CreateFrame("Frame", nil, parent)
    for k, fn in pairs(Card) do card[k] = fn end
    local bg = card:CreateTexture(nil, "BACKGROUND", nil, -4)
    bg:SetAllPoints()
    UI.Shade(bg, "well")
    card.art = card:CreateTexture(nil, "BACKGROUND", nil, -3)
    card.art:SetAllPoints()
    card.art:SetAlpha(0.4)
    card.fade = card:CreateTexture(nil, "BACKGROUND", nil, -2)
    card.fade:SetAllPoints()
    UI.ArtFade(card.fade)
    UI.Card(card)
    card.face = card:CreateTexture(nil, "ARTWORK")
    card.face:SetPoint("CENTER", 0, -10)
    card.face:Hide()
    card.name = UI:Text(card, "GameFontNormalLarge")
    card.name:SetPoint("TOPLEFT", 10, -8)
    card.name:SetPoint("RIGHT", -10, 0)
    card.name:SetJustifyH("LEFT")
    card.name:SetWordWrap(false)
    UI.Accent(card.name)
    card:SetScript("OnHide", function(self) self:Detach() end)
    UI:ApplyFonts(card)
    return card
end

function UI.BossModelReport()
    local bad = {}
    for display in pairs(failed) do bad[#bad + 1] = tostring(display) end
    table.sort(bad)
    if #bad == 0 then return "Boss models: " .. UI.BossModelsInUse() .. " showing, none failed to load" end
    return "Boss models that failed to load: " .. table.concat(bad, ", ")
end
