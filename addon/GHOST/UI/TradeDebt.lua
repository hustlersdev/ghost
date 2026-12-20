local ADDON, ns = ...
local UI = ns.UI

local WIDTH = 210
local panel

local function gold(copper)
    return math.floor((copper or 0) / 10000) .. "g"
end

local function build(host)
    panel = UI:Panel(host, "Deathroll debt", WIDTH)
    panel:SetFrameStrata(host:GetFrameStrata())
    panel:SetPoint("TOPLEFT", host, "TOPRIGHT", 6, 0)
    panel.line = UI:Text(panel, "GameFontHighlightSmall")
    panel.line:SetPoint("TOPLEFT", 10, -30)
    panel.line:SetPoint("RIGHT", -10, 0)
    panel.line:SetJustifyH("LEFT")
    local check = UI.Adopt(CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate"))
    check:SetSize(22, 22)
    check:SetPoint("TOPLEFT", panel.line, "BOTTOMLEFT", -4, -4)
    check:SetScript("OnClick", function(self) ns.Deathroll.settleTrade = self:GetChecked() and true or false end)
    panel.checkLabel = UI:Text(panel, "GameFontHighlightSmall", "Settle debt")
    panel.checkLabel:SetPoint("LEFT", check, "RIGHT", 2, 0)
    UI.LineTip(check, "Gold received in this trade pays the oldest Deathroll debts first"
        .. "|nLess than a debt lowers it|nOff: this trade is not a debt payment")
    panel.check = check
    return panel
end

function UI:ShowTradeDebt()
    local host = _G.TradeFrame
    local DR = ns.Deathroll
    if not (host and DR and IsInGuild and IsInGuild()) then return false end
    local partner = ns:UnitKey("NPC")
    if not partner then
        if panel then panel:Hide() end
        return false
    end
    local owed, n = DR:Between(partner, ns:PlayerKey())
    if n == 0 then
        if panel then panel:Hide() end
        return false
    end
    if not panel then build(host) end
    panel.line:SetText(UI.ColoredName(partner) .. " owes " .. UI.Hex("gold") .. gold(owed) .. "|r")
    panel.check:SetChecked(DR.settleTrade ~= false)
    panel:SetHeight(84)
    panel:Show()
    return true
end

ns:On("TRADE_SHOW", function() UI:ShowTradeDebt() end)
