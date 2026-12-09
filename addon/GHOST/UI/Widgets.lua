-- Small parts the pages share: buttons, text boxes, pop-up menus and the dialog that team settings and new
-- events open in. Each is built from the game's own templates so GHOST looks like the rest of the interface.

local ADDON, ns = ...
local UI = ns.UI

UI.WEEKDAYS = { "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }
UI.WEEKDAYS_SHORT = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }
UI.MONTHS = { "January", "February", "March", "April", "May", "June", "July", "August", "September", "October",
    "November", "December" }

function UI:Button(parent, text, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width or 100, 22)
    b:SetText(text)
    if onClick then b:SetScript("OnClick", onClick) end
    return b
end

-- A text box with a small label above it. numeric boxes accept digits only.
function UI:EditBox(parent, label, width, numeric)
    local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    box:SetSize(width or 120, 20)
    box:SetAutoFocus(false)
    box:SetFontObject("ChatFontNormal")
    if numeric then box:SetNumeric(true) end
    box:SetScript("OnEscapePressed", box.ClearFocus)
    box:SetScript("OnEnterPressed", box.ClearFocus)
    if label then
        box.label = box:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
        box.label:SetPoint("BOTTOMLEFT", box, "TOPLEFT", -4, 2)
        box.label:SetText(label)
    end
    return box
end

function UI:Text(parent, template, text)
    local fs = parent:CreateFontString(nil, "ARTWORK", template or "GameFontHighlight")
    fs:SetJustifyH("LEFT")
    if text then fs:SetText(text) end
    return fs
end

-- Menu opens a list of choices beside owner. Each item is { text, fn } or { text, fn, checked = true }. The
-- retail menu system is used when the client has it, and the older drop-down menu otherwise.
local legacyMenu
function UI:Menu(owner, items)
    if MenuUtil and MenuUtil.CreateContextMenu then
        MenuUtil.CreateContextMenu(owner, function(_, root)
            for _, item in ipairs(items) do
                if item.title then
                    root:CreateTitle(item[1])
                elseif item.checked ~= nil then
                    root:CreateRadio(item[1], function() return item.checked end, item[2])
                else
                    root:CreateButton(item[1], item[2])
                end
            end
        end)
        return
    end
    if not legacyMenu then
        legacyMenu = CreateFrame("Frame", "GHOSTMenu", UIParent, "UIDropDownMenuTemplate")
    end
    UIDropDownMenu_Initialize(legacyMenu, function()
        for _, item in ipairs(items) do
            local info = UIDropDownMenu_CreateInfo()
            info.text = item[1]
            info.isTitle = item.title
            info.notCheckable = item.checked == nil
            info.checked = item.checked
            info.func = item[2]
            UIDropDownMenu_AddButton(info)
        end
    end, "MENU")
    ToggleDropDownMenu(1, nil, legacyMenu, owner, 0, 0)
end

-- A dialog floats over the GHOST window with a title, a body for its fields and a row of buttons along the
-- bottom. Only one is open at a time, and Escape closes it.
local dialog
function UI:Dialog(title, width, height)
    if not dialog then
        dialog = CreateFrame("Frame", "GHOSTDialog", UIParent, "BasicFrameTemplateWithInset")
        dialog:SetFrameStrata("DIALOG")
        dialog:SetToplevel(true)
        dialog:EnableMouse(true)
        dialog:SetMovable(true)
        dialog:RegisterForDrag("LeftButton")
        dialog:SetScript("OnDragStart", dialog.StartMoving)
        dialog:SetScript("OnDragStop", dialog.StopMovingOrSizing)
        dialog.title = dialog:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        dialog.title:SetPoint("TOP", 0, -5)
        tinsert(UISpecialFrames, "GHOSTDialog")
    end
    if dialog.body then dialog.body:Hide() end
    dialog.body = CreateFrame("Frame", nil, dialog)
    dialog.body:SetPoint("TOPLEFT", 14, -34)
    dialog.body:SetPoint("BOTTOMRIGHT", -14, 40)
    dialog.buttons = {}
    dialog:SetSize(width, height)
    dialog:ClearAllPoints()
    dialog:SetPoint("CENTER", UI.frame or UIParent, "CENTER")
    dialog.title:SetText(title)
    dialog:Show()
    return dialog
end

-- AddButton puts a button on the dialog's bottom row, filling from the right.
function UI:DialogButton(dlg, text, onClick)
    local b = self:Button(dlg.body, text, 90, onClick)
    b:ClearAllPoints()
    local last = dlg.buttons[#dlg.buttons]
    if last then
        b:SetPoint("RIGHT", last, "LEFT", -6, 0)
    else
        b:SetPoint("BOTTOMRIGHT", dlg, "BOTTOMRIGHT", -12, 10)
    end
    dlg.buttons[#dlg.buttons + 1] = b
    return b
end

function UI:CloseDialog()
    if dialog then dialog:Hide() end
end

-- A short status line under the dialog's fields says why a change was refused.
function UI:DialogError(dlg, text)
    if not dlg.error then
        dlg.error = dlg:CreateFontString(nil, "OVERLAY", "GameFontRedSmall")
        dlg.error:SetPoint("BOTTOMLEFT", 16, 16)
    end
    dlg.error:SetText(text or "")
end

-- Clock turns minutes after midnight into "8:00 PM", the way the game's own calendar writes times.
function UI.Clock(minutes)
    local h, m = math.floor(minutes / 60) % 24, minutes % 60
    local suffix = h < 12 and "AM" or "PM"
    local h12 = h % 12
    if h12 == 0 then h12 = 12 end
    return string.format("%d:%02d %s", h12, m, suffix)
end

-- ParseClock reads "20:00", "8:00 pm", "8pm" or "8" and returns minutes after midnight, or nil.
function UI.ParseClock(text)
    if type(text) ~= "string" then return nil end
    text = text:lower():gsub("%s", "")
    local h, m, ampm = text:match("^(%d+):?(%d*)([ap]?)m?$")
    h, m = tonumber(h), tonumber(m ~= "" and m or "0")
    if not h or not m or m > 59 then return nil end
    if ampm == "p" and h < 12 then h = h + 12 end
    if ampm == "a" and h == 12 then h = 0 end
    if h > 23 then return nil end
    return h * 60 + m
end

-- FindMember matches typed text to a guild member by name or full key, ignoring case.
function UI.FindMember(text)
    text = strtrim(text or ""):lower()
    if text == "" or not ns.Roster then return nil end
    for _, m in ipairs(ns.Roster:GetMembers()) do
        if m.key:lower() == text or (m.name and m.name:lower() == text) then return m.key end
    end
    return nil
end

function UI.MemberName(key)
    local m = key and ns.Roster and ns.Roster:Get(key)
    return (m and m.name) or (key and key:gsub("%-.*$", "")) or "?"
end

function UI.ClassColor(key)
    local m = key and ns.Roster and ns.Roster:Get(key)
    local c = m and m.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[m.class]
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
end
