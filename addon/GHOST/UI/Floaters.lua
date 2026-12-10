-- A floater is a small frame placed anywhere on the screen, which widgets and pinned notes both use. It starts
-- unlocked, with a dashed outline and a title bar holding a lock and a close button, so it can be dragged straight
-- away. Locked, it stays put and its buttons fade out until the pointer is over it, and clicks on its body pass
-- through to the game. Places, locks and the shared look are saved in the character's settings.

local ADDON, ns = ...
local UI = ns.UI

local floaters = {}
UI.floaters = floaters

local function store()
    ns.char = ns.char or {}
    ns.char.floats = ns.char.floats or {}
    return ns.char.floats
end

-- Look holds the shared choices: background opacity, what happens in combat, and whether floaters are shown.
function UI.FloatLook()
    ns.char = ns.char or {}
    ns.char.floatLook = ns.char.floatLook or { bg = 0.6, combat = "show", shown = true }
    return ns.char.floatLook
end

-- The combat events arrive just before the game's own lockdown starts, so the floaters keep their own flag.
local fighting = false
local function inCombat()
    return fighting or (InCombatLockdown and InCombatLockdown()) or false
end

local function applyLock(f)
    local locked = f.saved.locked and true or false
    f.outline:SetShown(not locked)
    if f.grip then
        f.grip:SetShown(not locked)
        f.reset:SetShown(not locked)
    end
    f.lock:SetText(locked and "Unlock" or "Lock")
    f:SetMovable(not locked)
    local alpha = locked and (f:IsMouseOver() and 1 or 0) or 1
    f.lock:SetAlpha(alpha)
    f.close:SetAlpha(alpha)
    -- A locked floater still notices the pointer for its buttons, but lets clicks through where the client allows.
    if f.SetMouseClickEnabled then
        f:SetMouseClickEnabled(not locked)
        f:SetMouseMotionEnabled(true)
    else
        f:EnableMouse(not locked)
    end
end

local function applyLook(f)
    local look = UI.FloatLook()
    local alpha = (f.opacity or look.bg or 0.6)
    f.bg:SetColorTexture(0.04, 0.035, 0.03, alpha)
    local shown = look.shown and f.wanted
    if shown and inCombat() then
        if look.combat == "hide" then shown = false end
        f:SetAlpha(look.combat == "fade" and 0.35 or 1)
    else
        f:SetAlpha(1)
    end
    f:SetShown(shown and true or false)
end

function UI:Floater(id, title, width, height, onClose)
    local f = CreateFrame("Frame", "GHOSTFloat_" .. id:gsub("[^%w]", ""), UIParent)
    f.id, f.wanted, f.onClose = id, false, onClose
    f.saved = store()[id] or {}
    store()[id] = f.saved
    f:SetSize(f.saved.w or width, f.saved.h or height)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function(self) if not self.saved.locked then self:StartMoving() end end)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, rel, x, y = self:GetPoint(1)
        self.saved.point, self.saved.rel, self.saved.x, self.saved.y = point, rel, x, y
    end)
    if f.saved.point then
        f:SetPoint(f.saved.point, UIParent, f.saved.rel or f.saved.point, f.saved.x or 0, f.saved.y or 0)
    else
        f:SetPoint("CENTER", (#floaters % 4) * 40, -(#floaters % 4) * 40)
    end
    f.bg = f:CreateTexture(nil, "BACKGROUND")
    f.bg:SetAllPoints()
    -- The dashed outline is four lines of a repeating texture, shown while unlocked.
    f.outline = CreateFrame("Frame", nil, f)
    f.outline:SetAllPoints()
    for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
        { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }) do
        local t = f.outline:CreateTexture(nil, "BORDER")
        t:SetColorTexture(1, 0.82, 0, 0.6)
        t:SetPoint(side[1])
        t:SetPoint(side[2])
        if side[3] then t:SetHeight(1) else t:SetWidth(1) end
    end
    f.title = UI:Text(f, "GameFontNormalSmall", title)
    f.title:SetPoint("TOPLEFT", 6, -4)
    f.close = UI:Button(f, "Close", 44, function()
        f.wanted = false
        f:Hide()
        if f.onClose then f.onClose() end
    end)
    f.close:SetHeight(16)
    f.close:SetPoint("TOPRIGHT", -2, -2)
    f.lock = UI:Button(f, "Lock", 50, function()
        f.saved.locked = not f.saved.locked
        applyLock(f)
    end)
    f.lock:SetHeight(16)
    f.lock:SetPoint("RIGHT", f.close, "LEFT", -2, 0)
    f.body = CreateFrame("Frame", nil, f)
    f.body:SetPoint("TOPLEFT", 4, -20)
    f.body:SetPoint("BOTTOMRIGHT", -4, 4)
    -- Hover fades a locked floater's buttons in. Leaving onto one of its own buttons still counts as over it.
    local function hover(on)
        if not f.saved.locked then return end
        f.lock:SetAlpha(on and 1 or 0)
        f.close:SetAlpha(on and 1 or 0)
        if f.reset then f.reset:SetAlpha(on and 1 or 0) end
    end
    for _, w in ipairs({ f, f.lock, f.close }) do
        w:HookScript("OnEnter", function() hover(true) end)
        w:HookScript("OnLeave", function() hover(f:IsMouseOver()) end)
    end
    -- EnableResize gives a floater a corner grip to drag it bigger or smaller, shown while it is unlocked, and a
    -- Reset button that puts back the size it started at. The size is kept with its place.
    function f:EnableResize(minW, minH, maxW, maxH)
        if self.grip then return end
        self:SetResizable(true)
        if self.SetResizeBounds then
            self:SetResizeBounds(minW, minH, maxW, maxH)
        elseif self.SetMinResize then
            self:SetMinResize(minW, minH)
            if self.SetMaxResize then self:SetMaxResize(maxW, maxH) end
        end
        local grip = CreateFrame("Button", nil, self)
        grip:SetSize(16, 16)
        grip:SetPoint("BOTTOMRIGHT", -1, 1)
        grip:SetFrameLevel(self:GetFrameLevel() + 10)
        grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
        grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
        grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
        grip:SetScript("OnMouseDown", function()
            if not self.saved.locked then self:StartSizing("BOTTOMRIGHT") end
        end)
        grip:SetScript("OnMouseUp", function()
            self:StopMovingOrSizing()
            self.saved.w, self.saved.h = math.floor(self:GetWidth() + 0.5), math.floor(self:GetHeight() + 0.5)
            local point, _, rel, x, y = self:GetPoint(1)
            self.saved.point, self.saved.rel, self.saved.x, self.saved.y = point, rel, x, y
        end)
        self.grip = grip
        self.reset = UI:Button(self, "Reset", 50, function()
            self.saved.w, self.saved.h = nil, nil
            self:SetSize(width, height)
        end)
        self.reset:SetHeight(16)
        self.reset:SetPoint("RIGHT", self.lock, "LEFT", -2, 0)
        self.reset:HookScript("OnEnter", function() hover(true) end)
        self.reset:HookScript("OnLeave", function() hover(self:IsMouseOver()) end)
        applyLock(self)
    end
    function f:Want(on)
        self.wanted = on and true or false
        applyLook(self)
        applyLock(self)
    end
    floaters[#floaters + 1] = f
    applyLock(f)
    f:Hide()
    return f
end

function UI:LockFloaters(locked)
    for _, f in ipairs(floaters) do
        f.saved.locked = locked and true or false
        applyLock(f)
    end
end

function UI:ResetFloaters()
    for i, f in ipairs(floaters) do
        f.saved.point, f.saved.rel, f.saved.x, f.saved.y = nil, nil, nil, nil
        f:ClearAllPoints()
        f:SetPoint("CENTER", ((i - 1) % 4) * 40, -((i - 1) % 4) * 40)
    end
end

function UI:RefreshFloaters()
    for _, f in ipairs(floaters) do applyLook(f) end
end

-- ToggleFloaters shows or hides every widget and pinned note together, for the key binding.
function UI:ToggleFloaters()
    local look = UI.FloatLook()
    look.shown = not look.shown
    UI:RefreshFloaters()
end

ns:On("PLAYER_REGEN_DISABLED", function()
    fighting = true
    UI:RefreshFloaters()
end)
ns:On("PLAYER_REGEN_ENABLED", function()
    fighting = false
    UI:RefreshFloaters()
end)
