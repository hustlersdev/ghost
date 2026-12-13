local ADDON, ns = ...

local MinimapButton = ns:NewModule("MinimapButton")

local ICON = "Interface\\AddOns\\GHOST\\Media\\GHOST"
local DEFAULT_ANGLE = 200

local button

local function settings()
    ns.char.minimap = ns.char.minimap or {}
    return ns.char.minimap
end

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
    ns.TipOwner(self)
    GameTooltip:AddLine("GHOST")
    GameTooltip:AddLine("Click, open or close", 1, 1, 1)
    GameTooltip:AddLine("Drag, move", 1, 1, 1)
    GameTooltip:Show()
end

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

function MinimapButton:Refresh()
    if button then button:SetShown(not settings().hide) end
end

function MinimapButton:OnLogin()
    if Minimap then create() end
end

function MinimapButton:SetShown(shown)
    settings().hide = not shown
    if button then button:SetShown(shown) end
end
