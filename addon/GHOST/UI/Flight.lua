local ADDON, ns = ...
local UI = ns.UI

local WIDTH = 300
local CHECKS = { 0.5, 1.5, 3 }
local POPOUTS = { "GHOSTDeathrollFrame", "GHOSTPokerFrame", "GHOSTMinesFrame" }

local window
local flight = 0

function UI.FlightOffer()
    return not (ns.db and ns.db.flightGames == false)
end

function UI.SetFlightOffer(on)
    if not ns.db then return end
    if on then ns.db.flightGames = nil else ns.db.flightGames = false end
    if window then window.never:SetChecked(not on) end
end

local function gamesOpen()
    if UI.frame and UI.frame:IsShown() and UI:GetCurrentPage() == "games" then return true end
    for _, name in ipairs(POPOUTS) do
        local f = _G[name]
        if f and f:IsShown() then return true end
    end
    return false
end

local function gamesAllowed()
    for _, def in ipairs(UI:GetPages()) do
        if def.key == "games" then return UI:IsPageVisible(def) end
    end
    return false
end

local function build()
    local f = UI.Adopt(CreateFrame("Frame", "GHOSTFlightFrame", UIParent, "BasicFrameTemplateWithInset"))
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, rel, x, y = self:GetPoint()
        ns.char = ns.char or {}
        ns.char.flightPlace = { point, rel, x, y }
    end)
    local place = ns.char and ns.char.flightPlace
    if place then
        f:SetPoint(place[1], UIParent, place[2], place[3], place[4])
    else
        f:SetPoint("TOP", 0, -160)
    end
    f.title = f:CreateFontString(nil, "OVERLAY", UI.Font("GameFontNormal"))
    f.title:SetPoint("TOP", 0, -5)
    f.title:SetText("GHOST Games")
    UI.Accent(f.title)
    UI.DialogChrome(f)
    f.body = CreateFrame("Frame", nil, f)
    f.body:SetPoint("TOPLEFT", UI.DIALOG_PAD + 2, -UI.DIALOG_HEAD)
    f.body:SetPoint("BOTTOMRIGHT", -(UI.DIALOG_PAD + 2), 40)
    f.buttons = {}

    f.ask = UI:Text(f.body, "GameFontHighlight", "Play a game during the flight?")
    f.ask:SetPoint("TOP", 0, -4)
    f.never = UI.Adopt(CreateFrame("CheckButton", nil, f.body, "UICheckButtonTemplate"))
    f.never:SetSize(22, 22)
    f.never:SetScript("OnClick", function(self) UI.SetFlightOffer(not self:GetChecked()) end)
    f.neverText = UI:Text(f.body, "GameFontHighlightSmall", "Don't show this again")
    f.neverText:SetPoint("LEFT", f.never, "RIGHT", 2, 0)
    f.where = UI:Text(f.body, "GameFontDisableSmall", "Settings > Games turns it back on")
    f.where:SetPoint("TOP", 0, -50)

    UI:DialogButton(f, "Open Games", function()
        f:Hide()
        UI:ShowPage("games")
    end)
    UI:DialogButton(f, "Not now", function() f:Hide() end)
    tinsert(UISpecialFrames, "GHOSTFlightFrame")
    f:Hide()
    return f
end

local function fit(f)
    local tick = 24 + math.ceil(f.neverText:GetStringWidth() or 0)
    f.never:ClearAllPoints()
    f.never:SetPoint("TOPLEFT", f.body, "TOP", -math.floor(tick / 2), -24)
    local widest = math.max(f.ask:GetStringWidth() or 0, f.where:GetStringWidth() or 0, tick)
    f:SetWidth(math.max(WIDTH, math.ceil(widest) + 2 * (UI.DIALOG_PAD + 2)))
    UI:FitDialogHeight(f, 50 + (f.where:GetStringHeight() or 12))
end

function UI:OfferFlightGames()
    if not UI.FlightOffer() or not gamesAllowed() or gamesOpen() then return false end
    window = window or build()
    window.never:SetChecked(false)
    UI.DialogLook(window)
    UI:ApplyFonts(window)
    fit(window)
    window:Show()
    return true
end

ns:On("PLAYER_CONTROL_LOST", function()
    flight = flight + 1
    local this, offered = flight, false
    for _, wait in ipairs(CHECKS) do
        C_Timer.After(wait, function()
            if offered or this ~= flight or not UnitOnTaxi or not UnitOnTaxi("player") then return end
            offered = true
            UI:OfferFlightGames()
        end)
    end
end)

ns:On("PLAYER_CONTROL_GAINED", function()
    flight = flight + 1
    if window then window:Hide() end
end)
