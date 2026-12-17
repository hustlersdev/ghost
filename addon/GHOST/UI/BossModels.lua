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

local function showModel(m, spec)
    if spec > 0 then
        m:SetDisplayInfo(spec)
    elseif m.SetCreature then
        m:SetCreature(-spec)
    end
end

local function modelFor(raid, names)
    local Art = ns.Art
    if not (Art and UI.BossModelsOn()) then return nil end
    local display = Art.Model(raid, names)
    if display and not failed[display] then return display end
    local creature = Art.Creature and Art.Creature(raid, names)
    if creature and not failed[-creature] then return -creature end
    return nil
end

function UI.BossHasViewer(raid, bossName)
    local Art = ns.Art
    if not (Art and bossName) then return false end
    local names = UI.BossNames(raid, bossName)
    if modelFor(raid, names) then return true end
    if Art.Boss(raid, names) then return true end
    return Art.Abilities(raid, names) ~= nil
end

local function hasModel(m)
    if m.ghostLoaded then return true end
    local ok, id = pcall(m.GetModelFileID, m)
    return ok and type(id) == "number" and id > 0
end

local LOAD_TRIES = 2

local FOV = 0.6
local FIT_MARGIN = 1.06

local function fitScene(scene)
    local actor = scene.actor
    local ok, lo, hi = pcall(actor.GetActiveBoundingBox, actor)
    if not (ok and type(lo) == "table" and type(hi) == "table") then return false end
    local tall = (hi.z or 0) - (lo.z or 0)
    if tall <= 0 then return false end
    local deep = math.max((hi.x or 0) - (lo.x or 0), (hi.y or 0) - (lo.y or 0))
    if actor.SetUseCenterForOrigin then
        actor:SetUseCenterForOrigin(true, true, true)
        actor:SetPosition(0, 0, 0)
    else
        actor:SetPosition(-((lo.x or 0) + (hi.x or 0)) / 2, -((lo.y or 0) + (hi.y or 0)) / 2,
            -((lo.z or 0) + (hi.z or 0)) / 2)
    end
    local w, h = scene:GetSize()
    local ratio = (w and h and w > 0) and math.min(1, h / w) or 1
    local reach = (tall / 2) * FIT_MARGIN / (math.tan(FOV / 2) * ratio)
    if scene.ClearFog then scene:ClearFog() end
    scene:SetCameraPosition(reach + deep / 2, 0, 0)
    scene:SetCameraOrientationByYawPitchRoll(math.pi, 0, 0)
    scene.ghostFitted = true
    return true
end

local function newScene(card)
    local ok, scene = pcall(CreateFrame, "ModelScene", nil, card)
    if not (ok and scene and scene.CreateActor and scene.SetCameraPosition) then
        if ok and scene and scene.Hide then scene:Hide() end
        return nil
    end
    local made, actor = pcall(scene.CreateActor, scene)
    if not (made and actor and actor.SetModelByCreatureDisplayID and actor.GetActiveBoundingBox) then
        scene:Hide()
        return nil
    end
    scene.actor = actor
    scene.ghostScene = true
    scene:Hide()
    scene:SetCameraFieldOfView(FOV)
    if scene.ClearFog then scene:ClearFog() end
    if scene.SetCameraNearClip then scene:SetCameraNearClip(0.1) end
    if scene.SetCameraFarClip then scene:SetCameraFarClip(500) end
    if scene.SetLightVisible then
        scene:SetLightVisible(true)
        if scene.SetLightType then scene:SetLightType(1) end
        if scene.SetLightPosition then scene:SetLightPosition(0, 0, 0) end
        if scene.SetLightDirection then scene:SetLightDirection(-0.5, 0.4, -0.75) end
        if scene.SetLightAmbientColor then scene:SetLightAmbientColor(0.8, 0.8, 0.8) end
        if scene.SetLightDiffuseColor then scene:SetLightDiffuseColor(0.8, 0.8, 0.8) end
    end
    function scene:SetDisplayInfo(id)
        self.ghostFitted = nil
        self.actor:SetModelByCreatureDisplayID(id)
        fitScene(self)
    end
    function scene:ClearModel()
        self.ghostFitted = nil
        if self.actor.ClearModel then self.actor:ClearModel() end
    end
    function scene:SetFacing(yaw)
        if self.actor.SetYaw then self.actor:SetYaw(yaw) end
    end
    function scene:GetModelFileID()
        if not self.ghostFitted then fitScene(self) end
        if self.ghostFitted then return 1 end
        local loaded = self.actor.IsLoaded and self.actor:IsLoaded()
        return loaded and 1 or 0
    end
    if actor.SetScript then
        actor:SetScript("OnModelLoaded", function()
            scene.ghostLoaded = true
            fitScene(scene)
            if scene.ghostCard then scene.ghostCard:Settle() end
        end)
    end
    scene:SetScript("OnSizeChanged", function(self)
        if self.ghostFitted then fitScene(self) end
    end)
    return scene
end

local function frame(m)
    if m.ghostScene then
        m:SetFacing(m.ghostFacing or 0)
        return
    end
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

local function handle(m)
    m:EnableMouse(true)
    m:SetScript("OnMouseDown", function(self)
        self.dragX = GetCursorPosition()
        self:SetScript("OnUpdate", turn)
    end)
    m:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)
    m:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
end

local function newModel()
    local m = CreateFrame("PlayerModel", nil, UIParent)
    m:Hide()
    handle(m)
    m:SetScript("OnModelLoaded", function(self)
        self.ghostLoaded = true
        frame(self)
        if self.ghostCard then self.ghostCard:Settle() end
    end)
    m:SetScript("OnShow", function(self)
        if self.display then
            showModel(self, self.display)
            frame(self)
        end
    end)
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
    self.real = bossName ~= nil
    self.abilities = self.real and ns.Art and ns.Art.Abilities and ns.Art.Abilities(raid, names) or nil
    self:ShowNotes()
    local banner, region
    if ns.Art then banner, region = ns.Art.Banner(raid) end
    self.fade:SetShown(UI.CoverArt(self.art, banner, region, 0.4))
    local display = bossName and modelFor(raid, names) or nil
    if display ~= self.display then self:Detach() end
    self.display = display
    if self.model then self.model.ghostName = self.label end
    self.portrait = bossName and ns.Art and ns.Art.Boss(raid, names) or nil
    self:Settle()
end

local function notesWanted()
    ns.char = ns.char or {}
    return ns.char.bossNotes == true
end

function Card:ShowNotes()
    local any = self.real and self.abilities ~= nil
    self.notes = any and notesWanted()
    self.toggle:SetShown(any and true or false)
    self.name:ClearAllPoints()
    self.name:SetPoint("TOPLEFT", 10, -8)
    if any then
        self.name:SetPoint("RIGHT", self.toggle, "LEFT", -6, 0)
    else
        self.name:SetPoint("RIGHT", -10, 0)
    end
    self.toggle:SetOn(self.notes)
end

function Card:Stage()
    local tall = self:GetHeight() or 0
    if self.notes then tall = math.max(150, math.floor(tall * 0.45)) end
    return tall
end

function Card:Frame(m)
    local tall = self:Stage()
    local w = math.max(40, (self:GetWidth() or 0) - 8)
    local h = math.max(40, tall - 52)
    m:ClearAllPoints()
    m:SetPoint("TOP", self, "TOP", 0, -32)
    m:SetSize(w, h)
end

local NOTE_ROW = 20

local function noteTip(self)
    local a = self.ability
    if not a then return end
    ns.TipOwner(self)
    GameTooltip:SetText(a.title, 1, 0.82, 0)
    local text = a.text
    if (not text or text == "") and a.spell and ns.Art.SpellText then text = ns.Art.SpellText(a.spell) end
    if text and text ~= "" then GameTooltip:AddLine(text, 1, 1, 1, true) end
    GameTooltip:Show()
end

function Card:Notes()
    local box = self.noteBox
    if not box then
        box = CreateFrame("Frame", nil, self)
        box.bar = UI:SectionBar(box, "Abilities")
        box.bar:SetPoint("TOPLEFT")
        box.bar:SetPoint("TOPRIGHT")
        box.scroll = UI:Scroll(box, 200)
        box.scroll:SetPoint("TOPLEFT", box.bar, "BOTTOMLEFT", 0, -4)
        box.scroll:SetPoint("BOTTOMRIGHT")
        box.scroll:EdgeToEdge(20, 0)
        box.empty = UI:Text(box.scroll.content, "GameFontDisable", "The game's journal has no abilities for this boss")
        box.empty:SetPoint("TOPLEFT", 10, -6)
        box.empty:SetPoint("RIGHT", -10, 0)
        box.empty:SetJustifyH("LEFT")
        box.rows = {}
        self.noteBox = box
    end
    return box
end

local function noteRow(box, i)
    local r = box.rows[i]
    if r then return r end
    r = CreateFrame("Button", nil, box.scroll.content)
    r:SetHeight(NOTE_ROW)
    r.stripe = r:CreateTexture(nil, "BACKGROUND")
    r.stripe:SetAllPoints()
    UI.Shade(r.stripe, "stripe")
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetAllPoints()
    UI.Shade(r.hl, "hover")
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(16, 16)
    r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    r.title = UI:Text(r, "GameFontHighlight")
    r.title:SetJustifyH("LEFT")
    r.title:SetWordWrap(false)
    r:SetScript("OnEnter", noteTip)
    r:SetScript("OnLeave", GameTooltip_Hide)
    UI:ApplyFonts(r)
    box.rows[i] = r
    return r
end

function Card:FillNotes()
    if not self.notes then
        if self.noteBox then self.noteBox:Hide() end
        return
    end
    local box = self:Notes()
    box:ClearAllPoints()
    box:SetPoint("TOPLEFT", 0, -self:Stage())
    box:SetPoint("BOTTOMRIGHT")
    box:Show()
    local list = self.abilities or {}
    for i, a in ipairs(list) do
        local r = noteRow(box, i)
        local indent = 8 + math.min(a.depth or 0, 3) * 12
        r.ability = a
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -(i - 1) * NOTE_ROW)
        r:SetPoint("RIGHT")
        r.stripe:SetShown(i % 2 == 0)
        r.icon:ClearAllPoints()
        r.icon:SetPoint("LEFT", indent, 0)
        r.icon:SetTexture(a.icon)
        r.icon:SetShown(a.icon ~= nil)
        r.title:ClearAllPoints()
        r.title:SetPoint("LEFT", indent + (a.icon and 20 or 0), 0)
        r.title:SetPoint("RIGHT", -8, 0)
        r.title:SetText(a.title)
        if (a.depth or 0) == 0 then UI.Accent(r.title) else UI.Tint(r.title, "body") end
        r:Show()
    end
    for i = #list + 1, #box.rows do box.rows[i]:Hide() end
    box.empty:SetShown(#list == 0)
    box.bar.right:SetText(#list > 0 and tostring(#list) or "")
    box.scroll:Fit(#list == 0 and 30 or #list * NOTE_ROW)
end

function Card:Settle()
    local m = self.model
    if m then self:Frame(m) end
    local live = m ~= nil and m.ghostLoaded == true
    local face = not (self.display and (live or self.waiting)) and self.portrait
    self.face:SetShown(UI.CoverArt(self.face, face or nil, ns.Art and ns.Art.PORTRAIT) and true or false)
    local h = math.max(32, math.min(self:Stage() - 40, 110, ((self:GetWidth() or 0) - 20) / 2))
    self.face:SetSize(h * 2, h)
    self.face:ClearAllPoints()
    self.face:SetPoint("CENTER", self, "TOP", 0, -(self:Stage() + 28) / 2)
    self:FillNotes()
    self.name:SetText(self.label or self.raid or "")
    self.hint:ClearAllPoints()
    self.hint:SetPoint("BOTTOM", self, "TOP", 0, -self:Stage() + 6)
    self.hint:SetShown(live)
end

function Card:Attach()
    if not self.display or self.model then return self.model ~= nil end
    local m
    if self.display > 0 then
        if self.sceneFrame == nil then
            self.sceneFrame = newScene(self) or false
            if self.sceneFrame then handle(self.sceneFrame) end
        end
        m = self.sceneFrame or nil
    end
    m = m or acquire()
    if not m then return false end
    self.model, m.ghostCard = m, self
    m.ghostLoaded, m.ghostName, m.ghostFacing = nil, self.label, 0
    m:SetParent(self)
    self:Frame(m)
    m:SetFrameLevel((self:GetFrameLevel() or 1) + 2)
    m:ClearModel()
    m:Show()
    m.display = self.display
    showModel(m, self.display)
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
        if hasModel(m) then m.ghostLoaded = true end
        if not hasModel(m) then
            failed[display] = true
            self:Detach()
            self.display = self.real and modelFor(self.raid, UI.BossNames(self.raid, self.boss)) or nil
            if self.display then
                self:Attach()
                return
            end
            if not self.portrait and not self.abilities and self.onEmpty then
                self:Settle()
                self.onEmpty()
                return
            end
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
    if not m.ghostScene then
        m:SetParent(UIParent)
        m:ClearAllPoints()
    end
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
    card.toggle = UI:FlatButton(card, "Abilities", 80, function()
        ns.char = ns.char or {}
        ns.char.bossNotes = not notesWanted() or nil
        card:ShowNotes()
        card:Settle()
    end)
    card.toggle:SetPoint("TOPRIGHT", -6, -6)
    card.toggle:Hide()
    card.name:SetPoint("RIGHT", -10, 0)
    card.name:SetJustifyH("LEFT")
    card.hint = UI:Text(card, "GameFontDisableSmall", "Drag to turn")
    card.hint:Hide()
    card.name:SetWordWrap(false)
    UI.Accent(card.name)
    card:SetScript("OnHide", function(self) self:Detach() end)
    UI:ApplyFonts(card)
    return card
end

function UI.BossModelReport()
    local bad = {}
    for display in pairs(failed) do bad[#bad + 1] = display > 0 and tostring(display) or ("NPC " .. -display) end
    table.sort(bad)
    if #bad == 0 then return "Boss models: " .. UI.BossModelsInUse() .. " showing, none failed to load" end
    return "Boss models that failed to load: " .. table.concat(bad, ", ")
end
