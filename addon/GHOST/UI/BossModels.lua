local ADDON, ns = ...
local UI = ns.UI

UI.BOSS_MODELS_LIVE = 4
UI.BOSS_MODEL_DISTANCE = 1.2

local pool, failed = {}, {}
local LOAD_WAIT = 1.5
local TURN_RATE = 0.012
local ZOOM_STEP = 1.15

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
local LOAD_POLL = 0.05

UI.BOSS_MODEL_FOV = 0.8
local FIT_MARGIN = 1.12
UI.BOSS_MODEL_FILL = 2.5
UI.BOSS_MODEL_FAR = 3
local heights = {}

local function measure(probe)
    if not probe.display then return nil end
    local ok, lo, hi = pcall(probe.actor.GetActiveBoundingBox, probe.actor)
    if not (ok and type(lo) == "table" and type(hi) == "table") then return nil end
    local tall = (hi.z or 0) - (lo.z or 0)
    if tall <= 0 then return nil end
    heights[probe.display] = tall
    return tall
end

local reaches = {}
local reveal

function UI.BossModelFill()
    local saved = ns.char and tonumber(ns.char.bossSize)
    return saved or UI.BOSS_MODEL_FILL
end
local FIT_SETTLE = 0.05

local function fitReady(m)
    local d = m.display
    if not d then return true end
    if d < 0 or m.ghostNoProbe then return true end
    return heights[d] ~= nil and reaches[d] ~= nil
end

reveal = function(m)
    m:SetAlpha((m.ghostLoaded and not m.ghostCovered and fitReady(m)) and 1 or 0)
end

local function fitModel(m)
    if not m.SetCamDistanceScale then return end
    local d = m.display
    local tall, reach = d and heights[d], d and reaches[d]
    local drop = 0
    if tall and reach then
        local span = 2 * reach * math.tan(UI.BOSS_MODEL_FOV / 2)
        m.ghostScale = math.max(0.4, math.min(UI.BOSS_MODEL_FAR, tall * FIT_MARGIN / (span * UI.BossModelFill())))
        m.ghostReach = reach
        drop = math.max(0, (tall * FIT_MARGIN - span * m.ghostScale) / 2)
    else
        local guess = UI.BOSS_MODEL_DISTANCE * UI.BOSS_MODEL_FILL / UI.BossModelFill()
        m.ghostScale, m.ghostReach = math.max(0.4, math.min(UI.BOSS_MODEL_FAR, guess)), nil
    end
    m.ghostDrop = drop
    m:SetCamDistanceScale(m.ghostScale)
    if m.SetPosition then m:SetPosition(0, 0, -drop) end
    reveal(m)
end

local function readReach(m)
    local d = m.display
    if not (d and d > 0 and m.ghostLoaded) or reaches[d] then return fitModel(m) end
    if not (m.SetCamDistanceScale and m.GetCameraDistance) then
        m.ghostNoProbe = true
        return fitModel(m)
    end
    m:SetAlpha(0)
    m:SetCamDistanceScale(1)
    m.ghostReading = (m.ghostReading or 0) + 1
    local token = m.ghostReading
    C_Timer.After(FIT_SETTLE, function()
        if m.ghostReading ~= token or m.display ~= d or not m.ghostLoaded then return end
        m:SetCamDistanceScale(1)
        local reach = m:GetCameraDistance()
        if type(reach) == "number" and reach > 0 then
            reaches[d] = reach
        else
            m.ghostNoProbe = true
        end
        fitModel(m)
        if m.ghostCard then m.ghostCard:Settle() end
    end)
end

local function rest(scene)
    scene:Hide()
    scene.display = nil
    if scene.actor.ClearModel then pcall(scene.actor.ClearModel, scene.actor) end
end

local function newProbe(card)
    local ok, scene = pcall(CreateFrame, "ModelScene", nil, card)
    if not (ok and scene and scene.CreateActor) then
        if ok and scene and scene.Hide then scene:Hide() end
        return nil
    end
    local made, actor = pcall(scene.CreateActor, scene)
    if not (made and actor and actor.SetModelByCreatureDisplayID and actor.GetActiveBoundingBox) then
        scene:Hide()
        return nil
    end
    scene.actor = actor
    scene:SetSize(4, 4)
    scene:SetPoint("BOTTOMLEFT")
    scene:SetAlpha(0)
    scene:EnableMouse(false)
    local function done()
        if not measure(scene) then return end
        local display = scene.display
        rest(scene)
        local m = card.model
        if m and m.display == display then
            readReach(m)
            card:Settle()
        end
    end
    if actor.SetScript then actor:SetScript("OnModelLoaded", done) end
    scene.done = done
    scene:Hide()
    return scene
end

local function probe(card, display)
    if not display or display <= 0 or heights[display] then return end
    if card.probe == nil then card.probe = newProbe(card) or false end
    local scene = card.probe
    if not scene then
        if card.model then card.model.ghostNoProbe = true end
        return
    end
    scene.display = display
    scene:Show()
    scene.actor:SetModelByCreatureDisplayID(display)
    scene.done()
    if heights[display] then return end
    local start = GetTime()
    local function again()
        if scene.display ~= display or heights[display] then return end
        if GetTime() - start > LOAD_WAIT * LOAD_TRIES then
            rest(scene)
            local m = card.model
            if m and m.display == display then
                m.ghostNoProbe = true
                fitModel(m)
                card:Settle()
            end
            return
        end
        scene.done()
        if not heights[display] then C_Timer.After(LOAD_POLL, again) end
    end
    C_Timer.After(LOAD_POLL, again)
end

local function frame(m)
    if m.SetPortraitZoom then m:SetPortraitZoom(0) end
    readReach(m)
    m:SetFacing(m.ghostFacing or 0)
end

local function turn(self)
    local x = GetCursorPosition()
    local scale = self:GetEffectiveScale() or 1
    self.ghostFacing = (self.ghostFacing or 0) + ((x - (self.dragX or x)) / scale) * TURN_RATE
    self.dragX = x
    self:SetFacing(self.ghostFacing)
end

local function zoom(_, delta)
    UI.BossModelResize(UI.BossModelFill() * (delta > 0 and ZOOM_STEP or 1 / ZOOM_STEP))
end

local function handle(m)
    m:EnableMouse(true)
    m:SetScript("OnMouseDown", function(self)
        self.dragX = GetCursorPosition()
        self:SetScript("OnUpdate", turn)
    end)
    m:SetScript("OnMouseUp", function(self) self:SetScript("OnUpdate", nil) end)
    m:EnableMouseWheel(true)
    m:SetScript("OnMouseWheel", zoom)
    m:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
end

local function newModel()
    local m = CreateFrame("PlayerModel", nil, UIParent)
    m:Hide()
    handle(m)
    m:SetScript("OnModelLoaded", function(self)
        self.ghostLoads = (self.ghostLoads or 0) + 1
        if self.ghostLoaded then return fitModel(self) end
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

local COMPACT = 300
local NOTE_ROW = 20
local NAME_ROW = 32

function Card:Stage()
    local tall = self:GetHeight() or 0
    if self.notes then
        if tall < COMPACT then return NAME_ROW end
        local want = 34 + math.max(1, #(self.abilities or {})) * NOTE_ROW
        tall = tall - math.min(want, math.floor(tall * 0.55))
    end
    return tall
end

function Card:Frame(m)
    local tall = self:Stage()
    local w = math.max(40, (self:GetWidth() or 0) - 8)
    local short = (self:GetHeight() or 0) < COMPACT
    local top = short and 4 or NAME_ROW
    local h = math.max(40, tall - top - (short and 4 or 20))
    local spot = w .. "x" .. h .. "@" .. top
    if m.ghostSpot ~= spot or m:GetParent() ~= self then
        m.ghostSpot = spot
        m:ClearAllPoints()
        m:SetPoint("TOP", self, "TOP", 0, -top)
        m:SetSize(w, h)
    end
    m.ghostCovered = tall <= NAME_ROW
    reveal(m)
end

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
    if self.settling then return end
    self.settling = true
    self.settles = (self.settles or 0) + 1
    self:Place()
    self.settling = nil
end

function Card:Place()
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
    self.hint:SetShown(live and self:Stage() > NAME_ROW)
end

function Card:Attach()
    if not self.display or self.model then return self.model ~= nil end
    local m = acquire()
    if not m then return false end
    self.model, m.ghostCard = m, self
    m.ghostLoaded, m.ghostName, m.ghostFacing, m.ghostNoProbe = nil, self.label, 0, nil
    m.ghostReading = (m.ghostReading or 0) + 1
    m:SetParent(self)
    self:Frame(m)
    m:SetFrameLevel((self:GetFrameLevel() or 1) + 2)
    m:ClearModel()
    m:Show()
    m.display = self.display
    showModel(m, self.display)
    probe(self, self.display)
    frame(m)
    self.waiting = true
    local display = self.display
    m.ghostToken = (m.ghostToken or 0) + 1
    local token = m.ghostToken
    local start = GetTime()
    local function check()
        if m.ghostCard ~= self or m.ghostToken ~= token then return end
        if not hasModel(m) and GetTime() - start < LOAD_WAIT * LOAD_TRIES then
            C_Timer.After(LOAD_POLL, check)
            return
        end
        self.waiting = nil
        if hasModel(m) and not m.ghostLoaded then
            m.ghostLoaded = true
            frame(m)
        end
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
    C_Timer.After(LOAD_POLL, check)
    self:Settle()
    return true
end

function Card:Detach()
    local m = self.model
    self.waiting = nil
    if self.probe then rest(self.probe) end
    if not m then return end
    self.model, m.ghostCard, m.display, m.ghostLoaded, m.ghostSpot = nil, nil, nil, nil, nil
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
    card.hint = UI:Text(card, "GameFontDisableSmall", "Drag to turn or scroll to zoom")
    card.hint:Hide()
    card.name:SetWordWrap(false)
    UI.Accent(card.name)
    card:SetScript("OnHide", function(self) self:Detach() end)
    card:EnableMouseWheel(true)
    card:SetScript("OnMouseWheel", zoom)
    UI:ApplyFonts(card)
    return card
end

function UI.BossModelSizes()
    local lines = {}
    for _, m in ipairs(pool) do
        if m.ghostCard and m.display then
            local tall = heights[m.display]
            lines[#lines + 1] = (m.ghostName or "?") .. ": model " .. m.display .. " height "
                .. (tall and string.format("%.2f", tall) or "unknown") .. " camera "
                .. (m.ghostReach and string.format("%.2f", m.ghostReach) or "unknown") .. " zoom "
                .. string.format("%.2f", m.ghostScale or 0) .. " lowered "
                .. string.format("%.2f", m.ghostDrop or 0) .. " loads " .. (m.ghostLoads or 0)
                .. " redraws " .. (m.ghostCard.settles or 0)
        end
    end
    return lines
end

function UI.BossModelResize(fill)
    if type(fill) ~= "number" or fill <= 0 then return false end
    ns.char = ns.char or {}
    ns.char.bossSize = math.min(10, math.max(0.3, fill))
    for _, m in ipairs(pool) do
        if m.ghostCard and m.ghostLoaded then fitModel(m) end
    end
    return true
end

function UI.BossModelReport()
    local bad = {}
    for display in pairs(failed) do bad[#bad + 1] = display > 0 and tostring(display) or ("NPC " .. -display) end
    table.sort(bad)
    if #bad == 0 then return "Boss models: " .. UI.BossModelsInUse() .. " showing, none failed to load" end
    return "Boss models that failed to load: " .. table.concat(bad, ", ")
end
