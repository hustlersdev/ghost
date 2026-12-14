local ADDON, ns = ...
local UI = ns.UI
local GameOptions = ns:NewModule("GameOptions")

local ICON = "Interface\\AddOns\\GHOST\\Media\\GHOST"
local WIDTH = 430
local SHOWN = {
    { "general", "Window" },
    { "general", "Reminders" },
    { "general", "Calendar" },
}

local canvas, body, panels

local function closeGameOptions()
    if SettingsPanel and SettingsPanel:IsShown() and HideUIPanel then HideUIPanel(SettingsPanel) end
end

local function openGhost(category)
    if InCombatLockdown() then return end
    closeGameOptions()
    if category then
        UI:ShowPage("settings")
        if UI.ShowSettings then UI:ShowSettings(category) end
    else
        UI:Toggle()
    end
end

local function buildBody()
    body = CreateFrame("Frame", nil, canvas)
    body:SetPoint("TOPLEFT", 16, -16)
    body:SetPoint("BOTTOMRIGHT", -16, 16)

    local icon = body:CreateTexture(nil, "ARTWORK")
    icon:SetSize(40, 40)
    icon:SetPoint("TOPLEFT")
    icon:SetTexture(ICON)

    local title = UI:Text(body, "GameFontNormalLarge", "GHOST")
    title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -2)
    local version = UI:Text(body, "GameFontDisableSmall", "v" .. tostring(ns.version))
    version:SetPoint("LEFT", title, "RIGHT", 8, 0)
    local notes = UI:Text(body, "GameFontHighlightSmall", "Guild Hub: Organize, Schedule, Track")
    notes:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -4)

    local open = UI:Button(body, "Open GHOST", 120, function() openGhost() end)
    open:SetPoint("TOPLEFT", icon, "BOTTOMLEFT", 0, -12)
    local all = UI:Button(body, "All settings", 120, function() openGhost("general") end)
    all:SetPoint("LEFT", open, "RIGHT", 8, 0)

    panels = {}
    local y = 40 + 12 + 22 + 16
    for _, spec in ipairs(SHOWN) do
        local panel = UI:SettingsPanel(body, spec[1], spec[2], WIDTH)
        if panel then
            panel:SetPoint("TOPLEFT", 0, -y)
            y = y + panel:GetHeight() + 8
            panels[#panels + 1] = panel
        end
    end

    local more = UI:Text(body, "GameFontDisableSmall",
        "Profile, appearance, widgets, key bindings and guild options live in GHOST's Settings page.")
    more:SetPoint("TOPLEFT", 2, -y - 2)
    more:SetWidth(WIDTH)
    more:SetJustifyH("LEFT")
end

local function onShow()
    if not ns.char then return end
    if not body then
        buildBody()
        return
    end
    for _, panel in ipairs(panels) do UI.RefreshSettingsPanel(panel) end
end

function GameOptions:OnLogin()
    if canvas then return end
    canvas = CreateFrame("Frame")
    canvas.name = "GHOST"
    canvas:Hide()
    canvas:SetScript("OnShow", onShow)
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then return end
    local ok, category = pcall(Settings.RegisterCanvasLayoutCategory, canvas, "GHOST")
    if ok and category then
        pcall(Settings.RegisterAddOnCategory, category)
        GameOptions.category = category
    end
end
