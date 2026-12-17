local ADDON, ns = ...
local UI = ns.UI

local Portrait = {}
UI.Portrait = Portrait

Portrait.HEIGHT = 64
Portrait.ROTATION = -0.35
Portrait.ALPHA = 0.85

local attached = {}

Portrait.FACES = {
    [1] = { 295, 6740 }, [2] = { 6928, 6929 }, [3] = { 1247, 5111 }, [4] = { 4209, 6735 },
    [5] = { 6741, 5688 }, [6] = { 6747, 6746 }, [7] = { 5152, 5151 }, [8] = { 3188, 3186 },
}
Portrait.FACE_SLOTS = { 1, 3, 15 }

Portrait.missing = {}

function Portrait.Stand(race, sex)
    local pair = Portrait.FACES[tonumber(race) or 0]
    if not pair or (sex ~= 2 and sex ~= 3) then return nil end
    local id = pair[sex - 1]
    if Portrait.missing[id] then return nil end
    return id
end
local HANDS = { [16] = "MAINHANDSLOT", [17] = "SECONDARYHANDSLOT" }
local raceProbe

local function call(obj, method, ...)
    local fn = obj and obj[method]
    if type(fn) ~= "function" then return nil end
    local ok, a = pcall(fn, obj, ...)
    if ok then return a end
    return nil
end

function Portrait.Enabled()
    local look = UI.Look and UI.Look() or {}
    return look.portrait ~= false
end

local function unitKey(unit)
    if not UnitName then return nil end
    local name, realm = UnitName(unit)
    if issecretvalue and issecretvalue(name) then return nil end
    if type(name) ~= "string" or name == "" or name == UNKNOWNOBJECT then return nil end
    if UnitIsPlayer and not UnitIsPlayer(unit) then return nil end
    return ns:NameKey(name, realm ~= "" and realm or nil)
end

function Portrait._unitFor(key)
    if not key then return nil end
    if key == ns:PlayerKey() then return "player" end
    local units = { "target" }
    if IsInRaid and IsInRaid() then
        for i = 1, 40 do units[#units + 1] = "raid" .. i end
    else
        for i = 1, 4 do units[#units + 1] = "party" .. i end
    end
    for _, unit in ipairs(units) do
        if unitKey(unit) == key then return unit end
    end
    return nil
end

local function ready(unit)
    if unit == "player" then return true end
    if UnitIsConnected and not UnitIsConnected(unit) then return false end
    if not UnitIsVisible or not UnitIsVisible(unit) then return false end
    if IsUnitModelReadyForUI and not IsUnitModelReadyForUI(unit) then return false end
    return true
end

local function itemOf(link)
    if type(link) == "number" then return link end
    if type(link) ~= "string" then return nil end
    if link:find("|Hitem:", 1, true) then return link end
    return tonumber(link)
end

function Portrait._plan(m, canRace)
    if not m or not m.key or not Portrait.Enabled() then return nil end
    local unit = Portrait._unitFor(m.key)
    if unit and ready(unit) then return { mode = "live", unit = unit, sig = "live;" .. unit .. ";" .. m.key } end
    local own = m.key == ns:PlayerKey()
    local stand = not own and not canRace and Portrait.Stand(m.race, m.sex)
    if not own and not stand and not (canRace and m.race and m.sex) then return nil end
    local items = {}
    for slot, link in pairs(m.gear or {}) do
        local item = itemOf(link)
        if item and slot ~= 18 then items[#items + 1] = { slot = slot, item = item } end
    end
    table.sort(items, function(a, b) return a.slot < b.slot end)
    local sig = { stand and ("npc" .. stand) or "dress", m.race or "", m.sex or "" }
    for _, it in ipairs(items) do sig[#sig + 1] = it.slot .. "=" .. tostring(it.item) end
    return { mode = "dress", race = m.race, sex = m.sex, own = own, stand = stand or nil, items = items,
        sig = table.concat(sig, ";") }
end

local function frame(holder, kind)
    local key = kind == "live" and "live" or "dress"
    if holder[key] then return holder[key] end
    local ok, model = pcall(CreateFrame, kind == "live" and "PlayerModel" or "DressUpModel", nil, holder)
    if not ok or not model then return nil end
    model:SetAllPoints(holder.view)
    model:SetFrameLevel(holder:GetFrameLevel() + 1)
    call(model, "SetKeepModelOnHide", false)
    model:Hide()
    holder[key] = model
    return model
end

local function camera(model, k)
    k = k or 0
    call(model, "SetPortraitZoom", 1 - k)
    call(model, "SetCamDistanceScale", 1.6 - 0.6 * k)
end

local function frameModel(model, k)
    camera(model, k)
    call(model, "SetPosition", 0, 0, 0)
    call(model, "SetRotation", model.spin or Portrait.ROTATION)
    call(model, "SetModelAlpha", Portrait.ALPHA)
    call(model, "SetAnimation", 0)
    call(model, "SetPaused", false)
end

local function clear(holder)
    for _, key in ipairs({ "live", "dress" }) do
        local model = holder[key]
        if model then
            call(model, "ClearModel")
            model:Hide()
        end
    end
    holder.plan = nil
    holder:Hide()
    if holder.drawer and holder.drawer.OnPortrait then holder.drawer:OnPortrait(false) end
end

local function spin(model, on)
    model:EnableMouse(on)
    if not on then
        model:SetScript("OnMouseDown", nil)
        model:SetScript("OnMouseUp", nil)
        model:SetScript("OnUpdate", nil)
        return
    end
    model:SetScript("OnMouseDown", function(self)
        self.dragX = GetCursorPosition and GetCursorPosition() or nil
    end)
    model:SetScript("OnMouseUp", function(self) self.dragX = nil end)
    model:SetScript("OnUpdate", function(self)
        if not self.dragX or not GetCursorPosition then return end
        local x = GetCursorPosition()
        self.spin = (self.spin or Portrait.ROTATION) + (x - self.dragX) * 0.01
        self.dragX = x
        call(self, "SetRotation", self.spin)
    end)
end

local function apply(holder, plan)
    if not plan then return clear(holder) end
    if holder.plan and holder.plan.sig == plan.sig and holder:IsShown() then return end
    local model = frame(holder, plan.mode)
    if not model then return clear(holder) end
    holder:Show()
    model:Show()
    local other = holder[plan.mode == "live" and "dress" or "live"]
    if other then
        call(other, "ClearModel")
        other:Hide()
    end
    call(model, "ClearModel")
    if plan.mode == "live" then
        call(model, "SetUnit", plan.unit)
    elseif plan.stand then
        Portrait.Dress(model, plan.stand, plan.items)
    else
        call(model, "SetUnit", "player")
        if not plan.own then
            if type(model.SetCustomRace) ~= "function" then return clear(holder) end
            call(model, "SetCustomRace", plan.race, plan.sex - 2)
        end
        call(model, "Undress")
        for _, it in ipairs(plan.items) do call(model, "TryOn", it.item, HANDS[it.slot]) end
    end
    frameModel(model, holder.k)
    spin(model, (holder.k or 0) > 0)
    holder.plan = plan
    if holder.drawer and holder.drawer.OnPortrait then holder.drawer:OnPortrait(true) end
end

function Portrait.Dress(model, stand, items, onFail)
    local sig = stand .. ";" .. #items
    model.standSig = sig
    local function wear()
        if model.standSig ~= sig then return end
        model.standSig = nil
        call(model, "Undress")
        for _, it in ipairs(items) do call(model, "TryOn", it.item, HANDS[it.slot]) end
    end
    local tries = 0
    local function load()
        if model.standSig ~= sig then return end
        call(model, "SetCreature", stand)
        local file = call(model, "GetModelFileID")
        tries = tries + 1
        if (file == nil or file == 0) and model.GetModelFileID then
            if tries < 6 and C_Timer then
                C_Timer.After(1, load)
            else
                Portrait.missing[stand] = true
                model.standSig = nil
                if onFail then onFail() end
            end
            return
        end
        if C_Timer then C_Timer.After(0.5, wear) else wear() end
    end
    if model.HasScript and model:HasScript("OnModelLoaded") then model:SetScript("OnModelLoaded", wear) end
    load()
end

function Portrait.Seat(host, m)
    local stand = m and Portrait.Enabled() and Portrait.Stand(m.race, m.sex)
    local model = host.face
    if not stand then
        if model then
            model.sig = nil
            call(model, "ClearModel")
            model:Hide()
        end
        return false
    end
    if not model then
        local ok, made = pcall(CreateFrame, "DressUpModel", nil, host)
        if not ok or not made then return false end
        model = made
        model:SetAllPoints(host)
        call(model, "SetKeepModelOnHide", false)
        host.face = model
    end
    local items = {}
    for _, slot in ipairs(Portrait.FACE_SLOTS) do
        local item = itemOf(m.gear and m.gear[slot])
        if item then items[#items + 1] = { slot = slot, item = item } end
    end
    local sig = { stand }
    for _, it in ipairs(items) do sig[#sig + 1] = tostring(it.item) end
    sig = table.concat(sig, ";")
    model:Show()
    if model.sig == sig then return true end
    model.sig = sig
    call(model, "ClearModel")
    Portrait.Dress(model, stand, items, function()
        model.sig = nil
        model:Hide()
        if host.OnFaceFail then host:OnFaceFail() end
    end)
    call(model, "SetPortraitZoom", 0.85)
    call(model, "SetCamDistanceScale", 1.5)
    call(model, "SetRotation", 0)
    return true
end

function Portrait.Gallery()
    local f = Portrait.gallery
    if not f then
        f = CreateFrame("Frame", nil, UIParent)
        f:SetFrameStrata("DIALOG")
        f:SetSize(8 * 110, 2 * 150)
        f:SetPoint("CENTER")
        f.cells = {}
        for race = 1, 8 do
            for sex = 2, 3 do
                local cell = CreateFrame("Frame", nil, f)
                cell:SetSize(104, 140)
                cell:SetPoint("TOPLEFT", (race - 1) * 110, -(sex - 2) * 150)
                cell.label = UI:Text(cell, "GameFontHighlightSmall")
                cell.label:SetPoint("BOTTOM")
                cell.label:SetText(race .. (sex == 2 and " male " or " female ") .. tostring(Portrait.Stand(race, sex)))
                f.cells[#f.cells + 1] = { cell = cell, race = race, sex = sex }
            end
        end
        Portrait.gallery = f
    end
    f:Show()
    for _, c in ipairs(f.cells) do
        Portrait.Seat(c.cell, { race = c.race, sex = c.sex, gear = { [1] = GetInventoryItemLink and
            GetInventoryItemLink("player", 1) } })
    end
    if C_Timer then C_Timer.After(20, function() f:Hide() end) end
end

local function canRace(holder)
    if raceProbe == nil then
        local probe = holder.dress or frame(holder, "dress")
        raceProbe = probe ~= nil and type(probe.SetCustomRace) == "function"
    end
    return raceProbe
end

function Portrait._reset() raceProbe = nil end

function Portrait.Update(drawer)
    local holder = attached[drawer]
    if not holder then return end
    if not drawer:IsShown() or drawer.target == 0 or not Portrait.Enabled() or not drawer.member then
        return clear(holder)
    end
    if (drawer.progress or 1) < 1 then
        if not holder.waiting and C_Timer and drawer:IsVisible() then
            holder.waiting = true
            C_Timer.After(0.05, function()
                holder.waiting = nil
                Portrait.Update(drawer)
            end)
        end
        return
    end
    local base = drawer:GetFrameLevel()
    holder:SetFrameLevel(base + 1)
    for _, key in ipairs({ "live", "dress" }) do
        if holder[key] then holder[key]:SetFrameLevel(base + 2) end
    end
    holder.shade:SetFrameLevel(base + 3)
    if drawer.content then drawer.content:SetFrameLevel(base + 6) end
    if drawer.close then drawer.close:SetFrameLevel(base + 8) end
    local m = drawer.member
    apply(holder, Portrait._plan(m, m.key ~= ns:PlayerKey() and canRace(holder)))
end

function Portrait.Shown(drawer)
    local holder = attached[drawer]
    return holder ~= nil and holder:IsShown() and holder.plan ~= nil
end

function Portrait.Reveal(drawer, k, floor)
    local holder = attached[drawer]
    if not holder then return end
    k = math.max(0, math.min(1, k or 0))
    local was = holder.k or 0
    holder.k = k
    holder:ClearAllPoints()
    holder:SetPoint("TOPLEFT", 2, 0)
    holder:SetPoint("RIGHT", 0, 0)
    if k > 0 and floor then
        holder:SetPoint("BOTTOM", floor, "TOP", 0, 0)
    else
        holder:SetHeight(holder.height)
    end
    local half = math.max(0, (holder:GetWidth() or 0) / 2 - 20)
    holder.view:ClearAllPoints()
    holder.view:SetPoint("TOPRIGHT", 0, 0)
    holder.view:SetPoint("BOTTOMRIGHT", 0, 0)
    holder.view:SetPoint("LEFT", holder, "LEFT", half * (1 - k), 0)
    holder.wash:SetAlpha(1 - k)
    for _, key in ipairs({ "live", "dress" }) do
        local model = holder[key]
        if model then
            if (was > 0) ~= (k > 0) then
                if k == 0 then model.spin = nil end
                spin(model, k > 0)
                call(model, "SetRotation", model.spin or Portrait.ROTATION)
            end
            if model:IsShown() and k ~= was then camera(model, k) end
        end
    end
end

function Portrait.Attach(drawer, height)
    if attached[drawer] then return attached[drawer] end
    local holder = CreateFrame("Frame", nil, drawer)
    holder:SetPoint("TOPLEFT", 2, 0)
    holder:SetPoint("TOPRIGHT", 0, 0)
    holder.height = height or Portrait.HEIGHT
    holder:SetHeight(holder.height)
    holder.drawer = drawer
    if holder.SetClipsChildren then holder:SetClipsChildren(true) end
    holder.view = CreateFrame("Frame", nil, holder)
    holder.view:SetPoint("TOPRIGHT", 0, 0)
    holder.view:SetPoint("BOTTOMRIGHT", 0, 0)
    holder.view:SetPoint("LEFT", holder, "CENTER", -20, 0)
    holder.shade = CreateFrame("Frame", nil, holder)
    holder.shade:SetAllPoints()
    holder.shade:SetFrameLevel(holder:GetFrameLevel() + 3)
    local wash = holder.shade:CreateTexture(nil, "ARTWORK")
    wash:SetAllPoints()
    UI.Fade(wash, "HORIZONTAL", 0.85, 0.05)
    holder.wash = wash
    local floor = holder.shade:CreateTexture(nil, "ARTWORK", nil, 1)
    floor:SetPoint("BOTTOMLEFT")
    floor:SetPoint("BOTTOMRIGHT")
    floor:SetHeight(18)
    UI.Fade(floor, "VERTICAL", 0.6, 0)
    holder:Hide()
    attached[drawer] = holder
    drawer:HookScript("OnShow", function() Portrait.Update(drawer) end)
    drawer:HookScript("OnHide", function() clear(holder) end)
    local open = drawer.Open
    if type(open) == "function" then
        drawer.Open = function(self, ...)
            local r = open(self, ...)
            Portrait.Update(self)
            return r
        end
    end
    local close = drawer.Close
    if type(close) == "function" then
        drawer.Close = function(self, ...)
            clear(holder)
            return close(self, ...)
        end
    end
    return holder
end

local function watched(unit)
    return unit == nil or unit == "player" or unit == "target" or unit:find("^party%d") ~= nil
        or unit:find("^raid%d") ~= nil
end

local function refreshAll(_, unit)
    if not watched(unit) then return end
    for drawer, holder in pairs(attached) do
        if drawer:IsShown() and drawer.member then
            local plan = holder.plan
            if not unit or not plan or plan.mode ~= "live" or plan.unit == unit then
                if unit and plan and plan.unit == unit then holder.plan = nil end
                Portrait.Update(drawer)
            end
        end
    end
end

Portrait._refreshAll = refreshAll

ns:On("UNIT_MODEL_CHANGED", refreshAll)
ns:On("UNIT_PORTRAIT_UPDATE", refreshAll)
ns:On("GROUP_ROSTER_UPDATE", function() refreshAll() end)
ns:On("PLAYER_TARGET_CHANGED", function() refreshAll() end)
ns.RegisterCallback(Portrait, "LOOK_CHANGED", function() refreshAll() end)
