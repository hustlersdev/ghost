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
    panel.note = UI:Text(panel, "GameFontDisableSmall")
    panel.note:SetPoint("TOPLEFT", panel.line, "BOTTOMLEFT", 0, -6)
    panel.note:SetPoint("RIGHT", -10, 0)
    panel.note:SetJustifyH("LEFT")
    local check = UI.Adopt(CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate"))
    check:SetSize(22, 22)
    check:SetPoint("TOPLEFT", panel.line, "BOTTOMLEFT", -4, -4)
    check:SetScript("OnClick", function(self) ns.Deathroll.settleTrade = self:GetChecked() and true or false end)
    panel.checkLabel = UI:Text(panel, "GameFontHighlightSmall", "Settle debt")
    panel.checkLabel:SetPoint("LEFT", check, "RIGHT", 2, 0)
    UI.LineTip(check, "Gold from this trade pays the oldest Deathroll debts first|nLess than a debt lowers it"
        .. "|nOff: this trade is not a debt payment")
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
    local me = ns:PlayerKey()
    local theyOwe, n1 = DR:Between(partner, me)
    local iOwe, n2 = DR:Between(me, partner)
    if n1 == 0 and n2 == 0 then
        if panel then panel:Hide() end
        return false
    end
    if not panel then build(host) end
    local name = UI.MemberName(partner)
    if n1 > 0 then
        panel.line:SetText(name .. " owes " .. UI.Hex("gold") .. gold(theyOwe) .. "|r")
        panel.check:SetChecked(DR.settleTrade ~= false)
        panel.check:Show()
        panel.checkLabel:Show()
        panel.note:SetText("")
        panel:SetHeight(84)
    else
        panel.line:SetText("Owed to " .. name .. ": " .. UI.Hex("gold") .. gold(iOwe) .. "|r")
        panel.check:Hide()
        panel.checkLabel:Hide()
        panel.note:SetText(name .. "'s GHOST records the payment")
        panel:SetHeight(72)
    end
    panel:Show()
    return true
end

ns:On("TRADE_SHOW", function() UI:ShowTradeDebt() end)
