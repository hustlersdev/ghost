local ADDON, ns = ...
local UI = ns.UI

local function clock(at)
    local L = ns.Ledger
    return UI.WEEKDAYS_SHORT[L._weekday(math.floor(at / L.DAY))] .. " " .. UI.Clock(math.floor(at % L.DAY / 60))
end

local function localTime(utc)
    local L = ns.Ledger
    local t = date and date("*t", utc)
    if type(t) ~= "table" then return nil end
    return L._days(t.year, t.month, t.day) * L.DAY + t.hour * 3600 + t.min * 60 + (t.sec or 0)
end

function UI.ZoneRows(at)
    local rows, utc = ns.Ledger:ZoneTimes(at)
    local own = localTime(utc)
    for _, row in ipairs(rows) do
        row.clock = clock(row.at)
        row.own = own == row.at
    end
    return rows
end

function UI.ZoneTipLines(at)
    GameTooltip:AddLine(" ")
    for _, row in ipairs(UI.ZoneRows(at)) do
        local color = UI.Hex(row.own and "gold" or "white")
        local name = row.name .. (row.own and " (local)" or "")
        GameTooltip:AddDoubleLine(color .. name .. "|r", color .. row.clock .. "|r")
    end
end

function UI:ZoneMark(parent)
    local b = CreateFrame("Button", nil, parent)
    b.label = UI:Text(b, "GameFontHighlightSmall", "(?)")
    b.label:SetPoint("CENTER")
    UI.Tint(b.label, "dim")
    b:SetSize(18, 16)
    b:SetScript("OnEnter", function(self)
        UI.Tint(self.label, "gold")
        ns.TipOwner(self)
        GameTooltip:SetText("Starts")
        UI.ZoneTipLines(self.at)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function(self)
        UI.Tint(self.label, "dim")
        GameTooltip_Hide()
    end)
    b:SetScript("OnClick", function(self, button)
        local click = parent:GetScript("OnClick")
        if click then click(parent, button) end
    end)
    b:Hide()
    return b
end

local WIDTH, PAD = 210, 8

function UI:ZoneClock(page, toolbar)
    local drawer
    local button = UI:FlatButton(toolbar, "Time zones", 84, function()
        if drawer:IsOpen() then drawer:Close() else drawer:Open() end
    end)
    local rows = {}
    drawer = UI:CreateDropDrawer(page, button, WIDTH + 2 * PAD, 100)
    local panel = UI:Panel(drawer, "Current time", WIDTH)
    panel:SetPoint("TOPLEFT", PAD, -PAD)
    for i, zone in ipairs(ns.Ledger.US_ZONES) do
        rows[i] = panel:AddRow(zone[2], UI:Text(panel, "GameFontHighlight", ""))
    end
    drawer:SetHeight(panel:GetHeight() + 2 * PAD)
    local function fill()
        for i, zone in ipairs(UI.ZoneRows(ns.Ledger:Now())) do
            local row = rows[i]
            row.label:SetText(zone.name .. (zone.own and " (local)" or ""))
            row.control:SetText(zone.clock)
            UI.Tint(row.control, zone.own and "gold" or "white")
        end
    end
    local wait = 0
    panel:SetScript("OnUpdate", function(_, elapsed)
        wait = wait + elapsed
        if wait < 1 then return end
        wait = 0
        fill()
    end)
    button.drawer, button.rows = drawer, rows
    drawer:HookScript("OnShow", function()
        button:SetOn(true)
        fill()
    end)
    drawer.onClose = function() button:SetOn(false) end
    return button
end
