-- The minimap button opens and closes the window for players who never open the guild window. It sits on the
-- minimap's rim, can be dragged around it, and remembers its angle per character.

local ADDON, ns = ...

local MinimapButton = ns:NewModule("MinimapButton")

local ICON = "Interface\\AddOns\\GHOST\\Media\\GHOST"
local DEFAULT_ANGLE = 200

local button

local function settings()
    ns.char.minimap = ns.char.minimap or {}
    return ns.char.minimap
end

-- The button's centre sits a little outside the minimap's radius, which puts its border on the rim the way the
-- game's own tracking button sits.
local function place()
    local angle = math.rad(settings().angle or DEFAULT_ANGLE)
    local radius = Minimap:GetWidth() / 2 + 10
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function followCursor()
    local mx, my = Minimap:GetCenter()
    local cx, cy = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    settings().angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
    place()
end

local function showTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("GHOST")
    GameTooltip:AddLine("Click · open or close", 1, 1, 1)
    GameTooltip:AddLine("Drag · move", 1, 1, 1)
    GameTooltip:Show()
end

-- The border, background and highlight are the textures the game draws its own minimap buttons with.
local function create()
    button = CreateFrame("Button", "GHOSTMinimapButton", Minimap)
    button:SetSize(31, 31)
    button:SetFrameStrata("MEDIUM")
    button:SetFrameLevel(8)
    button:RegisterForClicks("AnyUp")
    button:RegisterForDrag("LeftButton")
    button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local background = button:CreateTexture(nil, "BACKGROUND")
    background:SetSize(24, 24)
    background:SetPoint("CENTER")
    background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")

    local icon = button:CreateTexture(nil, "ARTWORK")
    icon:SetSize(18, 18)
    icon:SetPoint("CENTER")
    icon:SetTexture(ICON)

    local border = button:CreateTexture(nil, "OVERLAY")
    border:SetSize(50, 50)
    border:SetPoint("TOPLEFT")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

    button:SetScript("OnClick", function()
        GameTooltip:Hide()
        ns.UI:Toggle()
    end)
    button:SetScript("OnDragStart", function(self)
        self:LockHighlight()
        GameTooltip:Hide()
        self:SetScript("OnUpdate", followCursor)
    end)
    button:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
        self:UnlockHighlight()
    end)
    button:SetScript("OnEnter", showTooltip)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)

    place()
    button:SetShown(not settings().hide)
end

-- Refresh shows or hides the button after the Settings choice changes.
function MinimapButton:Refresh()
    if button then button:SetShown(not settings().hide) end
end

function MinimapButton:OnLogin()
    if Minimap then create() end
end

-- Settings will call this once the minimap button option exists.
function MinimapButton:SetShown(shown)
    settings().hide = not shown
    if button then button:SetShown(shown) end
end
