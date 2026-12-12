-- A floater is a small frame placed anywhere on the screen, which widgets and pinned notes both use. It starts
-- unlocked, with a dashed outline and a title bar holding small lock and close icons, so it can be dragged straight
-- away. New floaters cascade across the screen instead of stacking in one spot. Locked, it stays put and its icons
-- fade out until the pointer is over it, and clicks on its body pass through to the game. Places, locks and the
-- shared look are saved in the character's settings.

local ADDON, ns = ...
local UI = ns.UI

local floaters = {}
UI.floaters = floaters

local LOCKED = "Interface\\Buttons\\LockButton-Locked-Up"
local UNLOCKED = "Interface\\Buttons\\LockButton-Unlocked-Up"
local RESET = "Interface\\Buttons\\UI-RefreshButton"
local ICON = 14

-- Spot is where the nth floater starts: four across, then the next row down, so widgets turned on together never
-- sit on top of each other.
local function spot(f, n)
    local col, row = n % 4, math.floor(n / 4) % 3
    f:SetPoint("CENTER", UIParent, "CENTER", (col - 1.5) * 230, 160 - row * 150)
end

-- A small icon button in a floater's title bar, with its name on mouseover.
local function iconButton(f, texture, tip, onClick)
    local b = UI:IconButton(f, texture, ICON, nil, onClick)
    b.tip = tip
    b:SetScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:SetText(self.tip)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    return b
end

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
    f.lock:SetNormalTexture(locked and LOCKED or UNLOCKED)
    f.lock.tip = locked and "Unlock" or "Lock"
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
        spot(f, #floaters)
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
    f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    f.close:SetSize(20, 20)
    f.close:SetPoint("TOPRIGHT", 2, 2)
    f.close:SetScript("OnClick", function()
        f.wanted = false
        f:Hide()
        if f.onClose then f.onClose() end
    end)
    f.lock = iconButton(f, UNLOCKED, "Lock", function()
        f.saved.locked = not f.saved.locked
        applyLock(f)
    end)
    f.lock:SetPoint("RIGHT", f.close, "LEFT", 0, 0)
    -- The title stops short of the icons, so a long title is cut rather than drawn under them.
    f.title = UI:Text(f, "GameFontNormalSmall", title)
    f.title:SetPoint("TOPLEFT", 6, -4)
    f.title:SetPoint("RIGHT", f.lock, "LEFT", -20, 0)
    f.title:SetJustifyH("LEFT")
    f.title:SetWordWrap(false)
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
    -- Grip makes the corner grip and the Reset button beside Lock, both shown while the floater is unlocked.
    local function grip(onDown, onUp, onReset)
        local g = CreateFrame("Button", nil, f)
        g:SetSize(16, 16)
        g:SetPoint("BOTTOMRIGHT", -1, 1)
        g:SetFrameLevel(f:GetFrameLevel() + 10)
        g:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
        g:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
        g:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
        g:SetScript("OnMouseDown", function()
            if not f.saved.locked then onDown() end
        end)
        g:SetScript("OnMouseUp", function()
            onUp()
            local point, _, rel, x, y = f:GetPoint(1)
            f.saved.point, f.saved.rel, f.saved.x, f.saved.y = point, rel, x, y
        end)
        f.grip = g
        f.reset = iconButton(f, RESET, "Reset size", onReset)
        f.reset:SetPoint("RIGHT", f.lock, "LEFT", -2, 0)
        f.reset:HookScript("OnEnter", function() hover(true) end)
        f.reset:HookScript("OnLeave", function() hover(f:IsMouseOver()) end)
        applyLock(f)
    end

    -- EnableResize lets the grip drag the floater bigger or smaller, for one whose content fills whatever room it
    -- has, and Reset puts back the size it started at. The size is kept with its place.
    function f:EnableResize(minW, minH, maxW, maxH)
        if self.grip then return end
        self:SetResizable(true)
        if self.SetResizeBounds then
            self:SetResizeBounds(minW, minH, maxW, maxH)
        elseif self.SetMinResize then
            self:SetMinResize(minW, minH)
            if self.SetMaxResize then self:SetMaxResize(maxW, maxH) end
        end
        grip(function() self:StartSizing("BOTTOMRIGHT") end, function()
            self:StopMovingOrSizing()
            self.saved.w, self.saved.h = math.floor(self:GetWidth() + 0.5), math.floor(self:GetHeight() + 0.5)
        end, function()
            self.saved.w, self.saved.h = nil, nil
            self:SetSize(width, height)
        end)
    end

    -- EnableScale lets the grip scale the floater, text and all, for one whose size follows its content, and
    -- Reset puts it back to its own size. The top left corner stays where it is while it scales.
    function f:EnableScale(minScale, maxScale)
        if self.grip then return end
        local startX, startScale, startW
        local function pinTopLeft(scale)
            local left, top = self:GetLeft(), self:GetTop()
            local old = self:GetScale()
            self:SetScale(scale)
            if left and top then
                self:ClearAllPoints()
                self:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left * old / scale, top * old / scale)
            end
        end
        grip(function()
            startX = GetCursorPosition()
            startScale, startW = self:GetScale(), self:GetWidth()
            self:SetScript("OnUpdate", function()
                local x = GetCursorPosition()
                local ui = UIParent:GetEffectiveScale()
                local grown = (startW * startScale + (x - startX) / ui) / (startW * startScale)
                pinTopLeft(math.max(minScale, math.min(maxScale, startScale * grown)))
            end)
        end, function()
            self:SetScript("OnUpdate", nil)
            self.saved.scale = self:GetScale()
        end, function()
            self.saved.scale = nil
            pinTopLeft(1)
            local point, _, rel, x, y = self:GetPoint(1)
            self.saved.point, self.saved.rel, self.saved.x, self.saved.y = point, rel, x, y
        end)
        if self.saved.scale then self:SetScale(self.saved.scale) end
    end
    function f:Want(on)
        self.wanted = on and true or false
        applyLook(self)
        applyLock(self)
    end
    floaters[#floaters + 1] = f
    applyLock(f)
    UI:ApplyFonts(f)
    f:Hide()
    return f
end

function UI:LockFloaters(locked)
    UI.FloatLook().locked = locked and true or false
    for _, f in ipairs(floaters) do
        f.saved.locked = locked and true or false
        applyLock(f)
    end
end

-- FloatersLocked says whether the last Lock all or Unlock all locked them, for the one Lock widgets switch.
function UI:FloatersLocked()
    return UI.FloatLook().locked == true
end

function UI:ResetFloaters()
    for i, f in ipairs(floaters) do
        f.saved.point, f.saved.rel, f.saved.x, f.saved.y = nil, nil, nil, nil
        f:ClearAllPoints()
        spot(f, i - 1)
    end
end

function UI:RefreshFloaters()
    for _, f in ipairs(floaters) do applyLook(f) end
end

-- The font settings reach widgets and pinned notes as they reach the window.
local fontOwner = {}
ns.RegisterCallback(fontOwner, "LOOK_CHANGED", function()
    for _, f in ipairs(floaters) do UI:ApplyFonts(f) end
end)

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
