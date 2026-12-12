-- Small parts the pages share: buttons, text boxes, pop-up menus and the dialog that team settings and new
-- events open in. Each is built from the game's own templates so GHOST looks like the rest of the interface.

local ADDON, ns = ...
local UI = ns.UI

UI.WEEKDAYS = { "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }
UI.WEEKDAYS_SHORT = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }
UI.MONTHS = { "January", "February", "March", "April", "May", "June", "July", "August", "September", "October",
    "November", "December" }

-- The named text colours, from the design: white for values, body for ordinary text, dim for secondary text,
-- muted for offline and disabled, gold for the accent and warn for late or attention. Pages take colours from here,
-- from UI.Palette, UI.Paint and UI.Accent for surfaces and headings, from UI.Good, UI.Bad and UI.Mid for yes and
-- no, and from the game's class and item quality colours, never from numbers of their own.
UI.TEXT = { white = "ffffff", body = "e8e2d4", dim = "a39e94", muted = "808080", gold = "ffd100", warn = "f0a050",
    faire = "c78cff", reset = "73bfff" }

-- Hex gives a named colour as a chat colour code, and Tint colours a font string with it.
function UI.Hex(name) return "|cff" .. (UI.TEXT[name] or UI.TEXT.body) end
function UI.Tint(fs, name)
    local h = UI.TEXT[name] or UI.TEXT.body
    fs:SetTextColor(tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255)
end

-- A button grows to fit its label, so a longer word or a larger font never runs past its edges. The width given
-- is the least it takes.
local function fitButton(b)
    local fs = b.label or (b.GetFontString and b:GetFontString())
    if type(fs) ~= "table" or not fs.GetStringWidth then return end
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    local need = math.ceil((fs:GetStringWidth() or 0) + 20)
    b:SetWidth(math.max(b.minWidth or 0, need))
end
UI.FitButton = fitButton

-- The short names of the loot rules, as banners, the roll window and the Overview show them.
UI.RULE_NAMES = { msos = "MS > OS", dkp = "DKP", sr = "Soft reserve" }

function UI:Button(parent, text, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width or 100, 22)
    b.minWidth = width or 100
    local setText = b.SetText
    b.SetText = function(self, t)
        setText(self, t)
        fitButton(self)
    end
    b.ghostFit = fitButton
    b:SetText(text)
    if onClick then b:SetScript("OnClick", onClick) end
    return b
end

-- A flat button is the design's dark choice: a bevelled grey-brown face in a black edge, white when chosen and
-- grey otherwise. Segments, page tabs and quiet window buttons use it, so red stays for actions.
function UI:FlatButton(parent, text, width, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width or 80, 22)
    b.minWidth = width or 80
    local edge = b:CreateTexture(nil, "BACKGROUND", nil, 0)
    edge:SetAllPoints()
    edge:SetColorTexture(0, 0, 0, 1)
    b.face = b:CreateTexture(nil, "BACKGROUND", nil, 1)
    b.face:SetPoint("TOPLEFT", 1, -1)
    b.face:SetPoint("BOTTOMRIGHT", -1, 1)
    local shine = b:CreateTexture(nil, "BORDER")
    shine:SetPoint("TOPLEFT", 1, -1)
    shine:SetPoint("TOPRIGHT", -1, -1)
    shine:SetHeight(1)
    shine:SetColorTexture(1, 1, 1, 0.08)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(b.face)
    hl:SetColorTexture(1, 1, 1, 0.06)
    b.label = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    b.label:SetPoint("CENTER")
    if b.SetFontString then b:SetFontString(b.label) end
    function b:GetText() return self.label:GetText() end
    function b:SetOn(on)
        self.on = on and true or false
        if on then
            UI.Gradient(self.face, "VERTICAL", 0.17, 0.15, 0.10, 1, 0.29, 0.25, 0.19, 1)
            self.label:SetTextColor(1, 1, 1)
        else
            UI.Gradient(self.face, "VERTICAL", 0.10, 0.09, 0.08, 1, 0.16, 0.15, 0.13, 1)
            self.label:SetTextColor(0.6, 0.6, 0.6)
        end
    end
    b.SetText = function(self, t)
        self.label:SetText(t)
        fitButton(self)
    end
    b.ghostFit = fitButton
    b:SetText(text)
    b:SetOn(false)
    b:SetScript("OnEnter", function(self) if not self.on then self.label:SetTextColor(1, 1, 1) end end)
    b:SetScript("OnLeave", function(self) self:SetOn(self.on) end)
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

-- Hint writes greyed text inside an empty box, gone while the box has focus or text, so a box says what it is for.
function UI.Hint(box, text)
    local hint = box:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    hint:SetPoint("LEFT", 2, 0)
    hint:SetPoint("RIGHT", -2, 0)
    hint:SetJustifyH("LEFT")
    hint:SetWordWrap(false)
    hint:SetText(text)
    local function update()
        hint:SetShown((box:GetText() or "") == "" and not box:HasFocus())
    end
    box:HookScript("OnTextChanged", update)
    box:HookScript("OnEditFocusGained", update)
    box:HookScript("OnEditFocusLost", update)
    update()
    box.hint = hint
    return hint
end

function UI:Text(parent, template, text)
    local fs = parent:CreateFontString(nil, "ARTWORK", template or "GameFontHighlight")
    fs:SetJustifyH("LEFT")
    if text then fs:SetText(text) end
    return fs
end

-- Menu opens a list of choices beside owner. Each item is { text, fn } or { text, fn, checked = true }, or
-- { text, sub = { items } } for a line that opens a side menu of its own. The retail menu system is used when the
-- client has it, and the older drop-down menu otherwise.
local legacyMenu
-- BuildMenu adds GHOST's items to a menu description of the retail menu system, GHOST's own menus or the game's.
-- The game draws the menu in its own font. Its lines are built by the menu compositor, which refuses SetFont
-- from addons (an error each time a menu opened), so GHOST never restyles them.
function UI.BuildMenu(root, list)
    local build
    build = function(parent, items)
        for _, item in ipairs(items) do
            if item.title then
                parent:CreateTitle(item[1])
            elseif item.sub then
                build(parent:CreateButton(item[1]), item.sub)
            elseif item.toggle ~= nil then
                -- A toggle is a tick box that stays open, for switching several things in one visit.
                parent:CreateCheckbox(item[1], function() return item.toggle() end, item[2])
            elseif item.checked ~= nil then
                parent:CreateRadio(item[1], function() return item.checked end, item[2])
            else
                parent:CreateButton(item[1], item[2])
            end
        end
    end
    build(root, list)
end

function UI:Menu(owner, items)
    if MenuUtil and MenuUtil.CreateContextMenu then
        MenuUtil.CreateContextMenu(owner, function(_, root) UI.BuildMenu(root, items) end)
        return
    end
    if not UIDropDownMenu_Initialize then return end
    if not legacyMenu then
        legacyMenu = CreateFrame("Frame", "GHOSTMenu", UIParent, "UIDropDownMenuTemplate")
    end
    UIDropDownMenu_Initialize(legacyMenu, function(_, level, menuList)
        for _, item in ipairs(level and level > 1 and menuList or items) do
            local info = UIDropDownMenu_CreateInfo()
            info.text = item[1]
            info.isTitle = item.title
            info.notCheckable = item.checked == nil and item.toggle == nil
            if item.sub then
                info.hasArrow = true
                info.menuList = item.sub
            end
            info.checked = item.checked
            if item.toggle ~= nil then
                info.checked = item.toggle()
                info.isNotRadio = true
                info.keepShownOnClick = true
            end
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
        -- A solid fill covers the template's rock texture, as on the window, so small text reads cleanly.
        local inset = type(dialog.Inset) == "table" and dialog.Inset.CreateTexture and dialog.Inset or dialog
        local fill = inset:CreateTexture(nil, "BACKGROUND", nil, 7)
        if inset == dialog then
            fill:SetPoint("TOPLEFT", 4, -24)
            fill:SetPoint("BOTTOMRIGHT", -4, 4)
        else
            fill:SetPoint("TOPLEFT", 2, -2)
            fill:SetPoint("BOTTOMRIGHT", -2, 2)
        end
        dialog.fill = fill
        tinsert(UISpecialFrames, "GHOSTDialog")
    end
    -- The game never frees a frame, so the last dialog's body is cut loose from the dialog: hidden, with no parent,
    -- it is no longer walked each time fonts are set or the dialog is shown.
    if dialog.body then
        dialog.body:Hide()
        dialog.body:SetParent(nil)
    end
    -- The line that said why the last dialog refused something does not belong to this one.
    if dialog.error then dialog.error:SetText("") end
    dialog.body = CreateFrame("Frame", nil, dialog)
    dialog.body:SetPoint("TOPLEFT", 14, -34)
    dialog.body:SetPoint("BOTTOMRIGHT", -14, 40)
    dialog.buttons = {}
    dialog:SetSize(width, height)
    dialog:ClearAllPoints()
    dialog:SetPoint("CENTER", UI.frame or UIParent, "CENTER")
    dialog.title:SetText(title)
    UI:ApplyDialogLook()
    dialog:Show()
    -- The dialog's own text picks up the font choice once the caller has filled it.
    C_Timer.After(0, function() if dialog.body then UI:ApplyFonts(dialog) end end)
    return dialog
end

-- The dialog's fill follows the theme, so dialogs match the window.
function UI:ApplyDialogLook()
    if not dialog or not dialog.fill then return end
    local c = UI.ThemeColor and UI.ThemeColor() or { 0.055, 0.05, 0.045 }
    dialog.fill:SetColorTexture(c[1], c[2], c[3], 1)
end

-- Buttons that only close or step back are quiet flat buttons; red stays for the action (STYLE.md B1).
local QUIET = { Cancel = true, Close = true, Back = true, Keep = true, Later = true, ["Not now"] = true, Skip = true }
function UI.IsQuietLabel(text)
    if type(text) ~= "string" then return false end
    return QUIET[text] or text:find("^Keep ") ~= nil
end

-- DialogButton puts a button on the dialog's bottom row. The row is centred, the first button added on the right,
-- so Cancel sits beside the action whichever order a caller adds them in. quiet forces a flat button; without it
-- the label decides.
function UI:DialogButton(dlg, text, onClick, quiet)
    if quiet == nil then quiet = UI.IsQuietLabel(text) end
    local b = quiet and self:FlatButton(dlg.body, text, 90, onClick) or self:Button(dlg.body, text, 90, onClick)
    dlg.buttons[#dlg.buttons + 1] = b
    local gap, total = 6, 0
    for _, btn in ipairs(dlg.buttons) do total = total + btn:GetWidth() + gap end
    -- The first is placed from the centre and the rest chained to it, so a button that refits its text stays
    -- beside its neighbour.
    for i, btn in ipairs(dlg.buttons) do
        btn:ClearAllPoints()
        if i == 1 then
            btn:SetPoint("BOTTOMRIGHT", dlg, "BOTTOM", (total - gap) / 2, 10)
        else
            btn:SetPoint("RIGHT", dlg.buttons[i - 1], "LEFT", -gap, 0)
        end
    end
    return b
end

-- FitDialog sizes a dialog to its form: as wide as the form needs, the title and a row of buttons, and as tall as
-- the form, its margins and the button row (STYLE.md L8). extra adds height for anything under the form.
function UI:FitDialog(dlg, form, extra)
    local need = form.NeededWidth and form:NeededWidth()
    local width = math.max((need or form:GetWidth()) + 28, (dlg.title:GetStringWidth() or 0) + 70, 280)
    if need then form:SetWidth(width - 28) end
    dlg:SetSize(width, 34 + form:GetHeight() + 52 + (extra or 0))
end

-- FitDialogHeight sizes a dialog that is not one form to what its body holds: bodyHeight of content, the title
-- above and the button row below, with no empty space left under the content (STYLE.md L8).
function UI:FitDialogHeight(dlg, bodyHeight, extra)
    dlg:SetHeight(34 + math.ceil(bodyHeight) + 52 + (extra or 0))
end

-- Confirm asks a plain question, with what happens after it, and two buttons that say what each does: the action
-- and keep, "Keep" unless the caller names it. The dialog is as tall as its text.
function UI:Confirm(title, text, action, onYes, keep)
    local dlg = self:Dialog(title, 340, 120)
    local line = self:Text(dlg.body, "GameFontHighlight", text)
    line:SetPoint("TOP", 0, -4)
    line:SetWidth(300)
    line:SetJustifyH("CENTER")
    line:SetSpacing(3)
    self:DialogButton(dlg, keep or "Keep", function() self:CloseDialog() end, true)
    self:DialogButton(dlg, action, function()
        self:CloseDialog()
        onYes()
    end)
    dlg:SetHeight(34 + (line:GetStringHeight() or 14) + 8 + 52)
    return dlg
end

function UI:CloseDialog()
    if dialog then dialog:Hide() end
end

-- A short status line under the dialog's fields says why a change was refused.
function UI:DialogError(dlg, text)
    if not dlg.error then
        dlg.error = dlg:CreateFontString(nil, "OVERLAY", "GameFontRedSmall")
        dlg.error:SetPoint("BOTTOM", 0, 36)
    end
    dlg.error:SetText(text or "")
end

-- Clock turns minutes after midnight into "8:00 PM", the way the game's own calendar writes times.
function UI.Clock(minutes)
    local h, m = math.floor(minutes / 60) % 24, minutes % 60
    if ns.char and ns.char.clock24 then return string.format("%02d:%02d", h, m) end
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

-- Write makes a change to the guild's record for a click that has no dialog to report into, and says so in chat
-- when the record refuses it, so the click never just does nothing.
function UI.Write(kind, data)
    if ns.Ledger:Add(kind, data) then return true end
    ns:Print("Not allowed")
    return false
end

-- Settled wraps a refresh so that a burst of calls, such as one for every frame of a window being dragged to a new
-- size, runs it once a moment later instead of each time.
function UI.Settled(fn, wait)
    local pending = false
    return function()
        if pending then return end
        pending = true
        C_Timer.After(wait or 0.1, function()
            pending = false
            fn()
        end)
    end
end

local function nameClass(key)
    if key and ns.Roster and ns.Roster.NameClass then return ns.Roster:NameClass(key) end
end

function UI.MemberName(key)
    local name = nameClass(key)
    return name or (key and key:gsub("%-.*$", "")) or "?"
end

-- ColoredName is a member's name in their class colour, or plain when GHOST does not know the class, as for
-- someone who left before their copy was ever seen.
function UI.ColoredName(key)
    local name = UI.MemberName(key)
    local _, class = nameClass(key)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if not c then return name end
    return string.format("|cff%02x%02x%02x%s|r", c.r * 255, c.g * 255, c.b * 255, name)
end

-- LogSentence writes one log line as a sentence: its author in class colour, then what they did, with each
-- {field} filled from the entry ("Vegas linked Stabby as an alt of Ebonguard"). plain leaves the colours out.
function UI.LogSentence(line, plain)
    local name = plain and UI.MemberName or UI.ColoredName
    local d = line.d or {}
    local st = ns.Ledger and ns.Ledger:State()
    local text = (line.text or ""):gsub("{(%w+)}", function(field)
        if field == "team" then
            local team = line.team and st and st.teams[line.team]
            return team and team.name or "the team"
        elseif field == "rule" then
            return (UI.RULE_NAMES[d.rule] or (d.rule == "msos1" and "MS > OS +1") or "the guild's")
                .. (d.plusOne == "on" and " +1" or "")
        end
        local v = d[field]
        return v and name(v) or "?"
    end)
    return name(line.a) .. " " .. text
end

-- LineTip shows a row's whole text in a tooltip, for lines cut short by their column.
function UI.LineTip(row, tip)
    row.ghostTip = tip
    if row.ghostTipHooked then return end
    row.ghostTipHooked = true
    row:HookScript("OnEnter", function(self)
        if not self.ghostTip then return end
        ns.TipOwner(self)
        GameTooltip:SetText(self.ghostTip, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    row:HookScript("OnLeave", GameTooltip_Hide)
end

-- LogTime gives a log line's date and time in the guild's time zone, as "Dec 10, 8:47 PM".
function UI.LogTime(at)
    local L = ns.Ledger
    local t = L.GuildTime and L:GuildTime(at) or at
    local _, m, d = L._civil(math.floor(t / L.DAY))
    return UI.MONTHS[m]:sub(1, 3) .. " " .. d .. ", " .. UI.Clock((t % L.DAY) / 60)
end

function UI.ClassColor(key)
    local _, class = nameClass(key)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
end

-- ColoredName is a member's name in their class colour, or plain when GHOST does not know the class, as for
-- someone who left before their copy was ever seen.
function UI.ColoredName(key)
    local name = UI.MemberName(key)
    local _, class = nameClass(key)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if not c then return name end
    return string.format("|cff%02x%02x%02x%s|r", c.r * 255, c.g * 255, c.b * 255, name)
end

------------------------------------------------------------------------------------------------------------
-- Controls that follow the mockup's settings look
------------------------------------------------------------------------------------------------------------

-- The game's fonts have no tick or cross, which showed as empty boxes in game, so marks are drawn with the
-- ready check's own textures instead.
UI.ICON_YES = "Interface\\RaidFrame\\ReadyCheck-Ready"
UI.ICON_NO = "Interface\\RaidFrame\\ReadyCheck-NotReady"
UI.ICON_WAIT = "Interface\\RaidFrame\\ReadyCheck-Waiting"

-- InfoIcon is a small "i" beside a field that explains it on mouseover: a title, then the steps, one per line.
-- Parker, 2026-12-10.
UI.ICON_INFO = "Interface\\FriendsFrame\\InformationIcon"
function UI:InfoIcon(parent, title, lines)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(16, 16)
    b:SetNormalTexture(UI.ICON_INFO)
    b:SetHighlightTexture(UI.ICON_INFO, "ADD")
    b:SetScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:SetText(title, 1, 1, 1)
        for _, line in ipairs(lines) do GameTooltip:AddLine(line, 0.85, 0.85, 0.85, true) end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    return b
end

function UI:IconButton(parent, texture, size, tip, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(size or 16, size or 16)
    b:SetNormalTexture(texture)
    b:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    if onClick then b:SetScript("OnClick", onClick) end
    if tip then
        b:SetScript("OnEnter", function(self)
            ns.TipOwner(self)
            GameTooltip:SetText(tip)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", GameTooltip_Hide)
    end
    return b
end

-- A dropdown is a dark box with the current choice and a small arrow, and a click opens the choices as a menu.
-- choices() returns the list as { value, label } pairs, and onPick(value) runs when one is picked.
function UI:Dropdown(parent, width, choices, onPick)
    -- A fixed list may be passed as it is; it is read through a function all the same.
    if type(choices) == "table" then
        local list = choices
        choices = function() return list end
    end
    local d = CreateFrame("Button", nil, parent)
    d:SetSize(width or 160, 22)
    local bg = d:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.55)
    local line = d:CreateTexture(nil, "BORDER")
    line:SetPoint("BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT")
    line:SetHeight(1)
    line:SetColorTexture(0.45, 0.36, 0.16, 1)
    d.text = UI:Text(d, "GameFontHighlight")
    d.text:SetPoint("LEFT", 6, 0)
    d.text:SetPoint("RIGHT", -18, 0)
    d.text:SetWordWrap(false)
    local arrow = d:CreateTexture(nil, "ARTWORK")
    arrow:SetSize(12, 12)
    arrow:SetPoint("RIGHT", -4, 0)
    arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
    arrow:SetRotation(-math.pi / 2)
    d:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight2", "ADD")
    function d:SetValue(value)
        self.value = value
        for _, c in ipairs(choices()) do
            if c[1] == value then self.text:SetText(c[2]) end
        end
    end
    d:SetScript("OnClick", function(self)
        local items = {}
        for _, c in ipairs(choices()) do
            items[#items + 1] = { c[2], function()
                self:SetValue(c[1])
                if onPick then onPick(c[1]) end
            end, checked = self.value == c[1] }
        end
        UI:Menu(self, items)
    end)
    return d
end

-- A time picker is a short row of dropdowns, the hour, the minute and, on a 12 hour clock, AM or PM, so no list
-- runs long. Minutes step by a quarter hour; a time on another minute keeps that minute as a choice.
-- onPick(minutes) runs with minutes after midnight whenever any part changes.
function UI:TimePicker(parent, onPick)
    local t = CreateFrame("Frame", nil, parent)
    t:SetHeight(22)
    t.value = 20 * 60
    local function h24() return ns.char and ns.char.clock24 end
    local function set(minutes)
        t.value = minutes % (24 * 60)
        if onPick then onPick(t.value) end
        t:SetValue(t.value)
    end
    t.hour = UI:Dropdown(t, 42, function()
        local out = {}
        if h24() then
            for h = 0, 23 do out[#out + 1] = { h, string.format("%02d", h) } end
        else
            for h = 1, 12 do out[#out + 1] = { h % 12, tostring(h) } end
        end
        return out
    end, function(h)
        local pm = not h24() and t.value >= 12 * 60
        set((h + (pm and 12 or 0)) * 60 + t.value % 60)
    end)
    t.hour:SetPoint("LEFT")
    t.minute = UI:Dropdown(t, 46, function()
        local out, cur = {}, t.value % 60
        for m = 0, 45, 15 do out[#out + 1] = { m, string.format("%02d", m) } end
        if cur % 15 ~= 0 then table.insert(out, math.floor(cur / 15) + 2, { cur, string.format("%02d", cur) }) end
        return out
    end, function(m) set(math.floor(t.value / 60) * 60 + m) end)
    t.minute:SetPoint("LEFT", t.hour, "RIGHT", 3, 0)
    t.half = UI:Dropdown(t, 50, function() return { { 0, "AM" }, { 1, "PM" } } end, function(pm)
        set(t.value % (12 * 60) + pm * 12 * 60)
    end)
    t.half:SetPoint("LEFT", t.minute, "RIGHT", 3, 0)
    function t:SetValue(minutes)
        self.value = (minutes or 0) % (24 * 60)
        local h = math.floor(self.value / 60)
        self.hour:SetValue(h24() and h or h % 12)
        self.minute:SetValue(self.value % 60)
        self.half:SetValue(h >= 12 and 1 or 0)
        self.half:SetShown(not h24())
        self:SetWidth(h24() and 91 or 144)
    end
    t:SetValue(t.value)
    return t
end

-- A date picker looks like a dropdown and opens a small month to pick a day from, with arrows between months.
-- Days are counted as the Ledger counts them. Days outside the range show greyed and cannot be picked. A click
-- anywhere outside the month closes it.
local datePop
local function datePopup()
    if datePop then return datePop end
    local catcher = CreateFrame("Button", nil, UIParent)
    catcher:SetAllPoints(UIParent)
    catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    catcher:Hide()
    local p = CreateFrame("Frame", "GHOSTDatePicker", UIParent)
    p:SetFrameStrata("FULLSCREEN_DIALOG")
    p:SetFrameLevel(catcher:GetFrameLevel() + 5)
    p:SetSize(7 * 26 + 12, 6 * 22 + 56)
    p:EnableMouse(true)
    local bg = p:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.06, 0.05, 0.04, 0.97)
    for _, e in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" }, { "TOPLEFT", "BOTTOMLEFT" },
        { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local t = p:CreateTexture(nil, "BORDER")
        t:SetPoint(e[1])
        t:SetPoint(e[2])
        if e[1] == "TOPLEFT" and e[2] == "BOTTOMLEFT" or e[1] == "TOPRIGHT" then t:SetWidth(1) else t:SetHeight(1) end
        t:SetColorTexture(0.45, 0.36, 0.16, 1)
    end
    p.catcher = catcher
    catcher:SetScript("OnClick", function() p:Hide() end)
    p:SetScript("OnHide", function() catcher:Hide() end)
    p:Hide()
    p.title = UI:Text(p, "GameFontNormal")
    p.title:SetPoint("TOP", 0, -8)
    local function arrow(dir)
        local b = CreateFrame("Button", nil, p)
        b:SetSize(20, 20)
        b:SetPoint(dir < 0 and "TOPLEFT" or "TOPRIGHT", dir < 0 and 6 or -6, -5)
        local t = b:CreateTexture(nil, "ARTWORK")
        t:SetAllPoints()
        t:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
        if dir < 0 then t:SetRotation(math.pi) end
        b:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight2", "ADD")
        b:SetScript("OnClick", function()
            p.month = p.month + dir
            if p.month < 1 then p.month, p.year = 12, p.year - 1 end
            if p.month > 12 then p.month, p.year = 1, p.year + 1 end
            p:Fill()
        end)
        return b
    end
    p.prev, p.next = arrow(-1), arrow(1)
    p.heads, p.cells = {}, {}
    for i = 1, 7 do
        local h = UI:Text(p, "GameFontDisableSmall")
        h:SetPoint("TOPLEFT", 6 + (i - 1) * 26, -30)
        h:SetWidth(26)
        h:SetJustifyH("CENTER")
        p.heads[i] = h
    end
    for i = 1, 42 do
        local c = CreateFrame("Button", nil, p)
        c:SetSize(24, 20)
        c:SetPoint("TOPLEFT", 7 + ((i - 1) % 7) * 26, -44 - math.floor((i - 1) / 7) * 22)
        c.mark = c:CreateTexture(nil, "BACKGROUND")
        c.mark:SetAllPoints()
        c.mark:SetColorTexture(1, 0.82, 0.3, 0.3)
        c.text = UI:Text(c, "GameFontHighlightSmall")
        c.text:SetPoint("CENTER")
        c:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight2", "ADD")
        c:SetScript("OnClick", function(self)
            local owner = p.owner
            p:Hide()
            if owner and self.day then
                owner:SetValue(self.day)
                if owner.onPick then owner.onPick(self.day) end
            end
        end)
        p.cells[i] = c
    end
    function p:Fill()
        local L = ns.Ledger
        local owner = self.owner
        local monFirst = owner.mondayFirst and owner.mondayFirst() or false
        self.title:SetText(UI.MONTHS[self.month] .. " " .. self.year)
        for i = 1, 7 do self.heads[i]:SetText(UI.WEEKDAYS_SHORT[(i - 1 + (monFirst and 1 or 0)) % 7 + 1]:sub(1, 2)) end
        local first = L._days(self.year, self.month, 1)
        local back = L._weekday(first) - 1
        if monFirst then back = (back + 6) % 7 end
        local lo, hi = owner.minDay, owner.maxDay
        self.prev:SetShown(not lo or first > lo)
        local ny, nm = self.year, self.month + 1
        if nm > 12 then ny, nm = ny + 1, 1 end
        self.next:SetShown(not hi or L._days(ny, nm, 1) <= hi)
        for i, c in ipairs(self.cells) do
            local d = first - back + i - 1
            local _, m, dd = L._civil(d)
            local inMonth = m == self.month
            local ok = inMonth and (not lo or d >= lo) and (not hi or d <= hi) and (not owner.allow or owner.allow(d))
            c.day = ok and d or nil
            c:SetShown(inMonth)
            c:SetEnabled(ok)
            c.text:SetText(dd)
            if ok then c.text:SetTextColor(1, 1, 1) else c.text:SetTextColor(0.4, 0.4, 0.4) end
            c.mark:SetShown(d == owner.value)
        end
    end
    datePop = p
    return p
end

function UI:DatePicker(parent, width, label, onPick)
    local d = UI:Dropdown(parent, width or 150, function() return {} end)
    d.onPick = onPick
    d.label = label
    function d:SetValue(day)
        self.value = day
        self.text:SetText(day and self.label(day) or "")
    end
    function d:SetRange(lo, hi)
        self.minDay, self.maxDay = lo, hi
    end
    -- SetAllowed limits the days that can be picked inside the range, such as a team's raid nights.
    function d:SetAllowed(fn)
        self.allow = fn
    end
    d:SetScript("OnClick", function(self)
        local p = datePopup()
        if p:IsShown() and p.owner == self then
            p:Hide()
            return
        end
        p.owner = self
        p.year, p.month = ns.Ledger._civil(self.value or self.minDay or 0)
        p:ClearAllPoints()
        p:SetPoint("TOPLEFT", self, "BOTTOMLEFT", 0, -2)
        p:Fill()
        p.catcher:Show()
        p:Show()
    end)
    d:HookScript("OnHide", function(self)
        if datePop and datePop.owner == self then datePop:Hide() end
    end)
    return d
end

-- A panel is a titled box of rows, each a label on the left and its control on the right, the way the
-- mockup's settings and team settings are laid out. AddRow returns the row so a caller can hide it later.
local Panel = {}

function Panel:AddRow(label, control, tip)
    local row = CreateFrame("Frame", nil, self)
    row:SetHeight(26)
    row:SetPoint("TOPLEFT", 0, -self.used)
    row:SetPoint("RIGHT")
    if #self.rows % 2 == 1 then
        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        stripe:SetColorTexture(1, 1, 1, 0.03)
    end
    row.label = UI:Text(row, "GameFontNormal", label)
    row.label:SetPoint("LEFT", 10, 0)
    row.control = control
    if control then
        control:SetParent(row)
        control:ClearAllPoints()
        control:SetPoint("RIGHT", -8, 0)
    end
    if tip then
        row:EnableMouse(true)
        row:SetScript("OnEnter", function(self)
            ns.TipOwner(self)
            GameTooltip:SetText(tip, 1, 1, 1)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
    end
    self.rows[#self.rows + 1] = row
    self.used = self.used + 26
    self:SetHeight(self.used + 4)
    return row
end

-- NeededWidth is how wide the panel must be for its title and every row's label and control, or nil when a row
-- holds a frame of unknown width, which keeps the width the caller gave.
function Panel:NeededWidth()
    if self.frames and #self.frames > 0 then return nil end
    local need = (self.title:GetStringWidth() or 0) + 16
    for _, row in ipairs(self.rows) do
        local c = row.control
        local cw = 0
        if c then
            cw = c:IsObjectType("FontString") and c:GetStringWidth() or c:GetWidth()
            if not cw or cw <= 0 then return nil end
        end
        need = math.max(need, 10 + (row.label:GetStringWidth() or 0) + 20 + cw + 8)
    end
    return math.ceil(need)
end

-- AddFrame puts a caller's own frame across the panel's width as the next row.
function Panel:AddFrame(frame, height)
    self.frames = self.frames or {}
    self.frames[#self.frames + 1] = frame
    frame:SetParent(self)
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", 0, -self.used)
    frame:SetPoint("RIGHT")
    frame:SetHeight(height)
    self.used = self.used + height
    self:SetHeight(self.used + 4)
    return frame
end

-- Reset forgets the rows so a panel whose rows change can lay them out again.
function Panel:Reset()
    for _, row in ipairs(self.rows) do row:Hide() end
    for _, f in ipairs(self.frames or {}) do f:Hide() end
    self.frames = {}
    self.rows, self.used = {}, 24
    self:SetHeight(28)
end

-- Gradient paints a texture from one colour to another, or the first colour alone on a client without gradients.
function UI.Gradient(tex, dir, r1, g1, b1, a1, r2, g2, b2, a2)
    tex:SetColorTexture(1, 1, 1, 1)
    if CreateColor and tex.SetGradient then
        tex:SetGradient(dir, CreateColor(r1, g1, b1, a1), CreateColor(r2, g2, b2, a2))
    else
        tex:SetColorTexture(r1, g1, b1, a1)
    end
end

-- A section bar is the mockup's headed strip: a dark gradient between black rules, the title in gold on the left
-- and a count or note on the right. Given a fold key it folds its section away when clicked, with the game's plus
-- and minus box, and remembers the fold for the character. onFold runs after each click so the page can lay out.
function UI:SectionBar(parent, title, foldKey, onFold)
    local bar = CreateFrame("Button", nil, parent)
    bar:SetHeight(22)
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    UI.Paint(bg, "bar")
    for _, point in ipairs({ "TOP", "BOTTOM" }) do
        local rule = bar:CreateTexture(nil, "BORDER")
        rule:SetPoint(point .. "LEFT")
        rule:SetPoint(point .. "RIGHT")
        rule:SetHeight(1)
        rule:SetColorTexture(0, 0, 0, 1)
    end
    bar.title = UI:Text(bar, "GameFontNormal", title)
    UI.Accent(bar.title)
    bar.right = UI:Text(bar, "GameFontHighlightSmall")
    bar.right:SetPoint("RIGHT", -8, 0)
    if not foldKey then
        bar.title:SetPoint("LEFT", 8, 0)
        bar:EnableMouse(false)
        function bar:IsFolded() return false end
        return bar
    end
    bar.box = bar:CreateTexture(nil, "ARTWORK")
    bar.box:SetSize(14, 14)
    bar.box:SetPoint("LEFT", 6, 0)
    bar.title:SetPoint("LEFT", bar.box, "RIGHT", 4, 0)
    local hl = bar:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.05)
    local function folds()
        ns.char = ns.char or {}
        ns.char.folds = ns.char.folds or {}
        return ns.char.folds
    end
    function bar:IsFolded() return folds()[foldKey] == true end
    function bar:ShowBox()
        self.box:SetTexture(self:IsFolded() and "Interface\\Buttons\\UI-PlusButton-Up"
            or "Interface\\Buttons\\UI-MinusButton-Up")
    end
    bar:SetScript("OnClick", function(self)
        folds()[foldKey] = not self:IsFolded() or nil
        self:ShowBox()
        if onFold then onFold() end
    end)
    bar:ShowBox()
    return bar
end

function UI:Panel(parent, title, width)
    local p = CreateFrame("Frame", nil, parent)
    for k, v in pairs(Panel) do p[k] = v end
    p:SetWidth(width or 460)
    UI.Card(p)
    local head = p:CreateTexture(nil, "BORDER")
    head:SetPoint("TOPLEFT")
    head:SetPoint("TOPRIGHT")
    head:SetHeight(22)
    UI.Paint(head, "bar")
    p.title = UI:Text(p, "GameFontNormal", title)
    UI.Accent(p.title)
    p.title:SetPoint("TOPLEFT", 8, -5)
    p.rows, p.used = {}, 24
    p:SetHeight(28)
    return p
end

-- A card is a section's block: a slightly lighter fill than the page with a faint edge, so each section reads on
-- its own while the one strong border stays the window's.
function UI.Card(f, inset)
    local d = inset or 0
    local edge = f:CreateTexture(nil, "BACKGROUND", nil, -8)
    edge:SetPoint("TOPLEFT", -d, d)
    edge:SetPoint("BOTTOMRIGHT", d, -d)
    edge:SetColorTexture(1, 1, 1, 0.06)
    local fill = f:CreateTexture(nil, "BACKGROUND", nil, -7)
    fill:SetPoint("TOPLEFT", edge, "TOPLEFT", 1, -1)
    fill:SetPoint("BOTTOMRIGHT", edge, "BOTTOMRIGHT", -1, 1)
    UI.Paint(fill, "card", 0.6)
    f.card = fill
    return fill
end

-- A segment is a row of choices with the one in force lit gold and the others dimmed, like the mockup's answer
-- row. SetSelected lights one by value.
function UI:Segment(parent, width, choices, onPick)
    local seg = CreateFrame("Frame", nil, parent)
    seg:SetSize(width, 24)
    seg.buttons = {}
    -- The design draws a segment as dark options in a sunken strip, with the chosen one lit.
    local well = seg:CreateTexture(nil, "BACKGROUND")
    well:SetAllPoints()
    well:SetColorTexture(0, 0, 0, 0.4)
    local w = (width - 4 - (#choices - 1) * 2) / #choices
    for i, c in ipairs(choices) do
        local b = UI:FlatButton(seg, c[2], w, function() onPick(c[1]) end)
        b:SetHeight(20)
        b.value = c[1]
        seg.buttons[i] = b
    end
    -- Options that grew to fit their labels push the ones after them along, and the strip takes the total.
    function seg:Place()
        local x = 2
        for _, b in ipairs(self.buttons) do
            b:ClearAllPoints()
            b:SetPoint("LEFT", x, 0)
            x = x + b:GetWidth() + 2
        end
        self:SetWidth(math.max(width, x))
    end
    seg:Place()
    seg.ghostPlace = seg.Place
    function seg:SetSelected(value)
        for _, b in ipairs(self.buttons) do b:SetOn(b.value == value) end
    end
    function seg:SetEnabled(enabled)
        for _, b in ipairs(self.buttons) do b:SetEnabled(enabled) end
    end
    return seg
end

-- Shade fills a texture with one of the shared washes: stripe (every other row), hover, selected (a gold tint) or
-- well (a dark recess behind a side list) or rule (a thin gold line under a header).
local SHADES = { stripe = { 1, 1, 1, 0.04 }, hover = { 1, 1, 1, 0.05 }, selected = { 1, 0.82, 0, 0.12 },
    well = { 0, 0, 0, 0.3 }, rule = { 0.45, 0.36, 0.16, 0.8 } }
function UI.Shade(tex, kind)
    local c = SHADES[kind] or SHADES.stripe
    tex:SetColorTexture(c[1], c[2], c[3], c[4])
    if kind == "stripe" or kind == "hover" then UI.RowFill(tex) end
end

-- RowFill makes a row's stripe, hover or heading band fill its whole line. In a list whose bar stands inside it
-- (UI.UnderBar) the band runs on under the bar to the list's right edge; anywhere else it keeps its anchors.
function UI.RowFill(tex)
    local row = tex:GetParent()
    local list = row and row:GetParent()
    local room = list and list.barGutter
    if not room then return end
    tex:ClearAllPoints()
    tex:SetPoint("TOPLEFT")
    tex:SetPoint("BOTTOMRIGHT", room, 0)
end

-- Glow lights a tab or list entry that wants attention with a soft gold wash over it.
function UI.Glow(frame, on)
    if not frame.ghostGlow then
        local g = frame:CreateTexture(nil, "OVERLAY")
        g:SetPoint("TOPLEFT", -2, 2)
        g:SetPoint("BOTTOMRIGHT", 2, -2)
        g:SetTexture("Interface\\Buttons\\UI-Panel-Button-Glow")
        g:SetTexCoord(0, 0.75, 0, 0.609375)
        g:SetBlendMode("ADD")
        g:SetVertexColor(1, 0.82, 0)
        frame.ghostGlow = g
    end
    frame.ghostGlow:SetShown(on and true or false)
end

-- Scroll makes a scroll frame whose bar shows only when its content is taller than the frame, since the
-- template's arrows otherwise sit beside short lists as two empty boxes.
-- AutoBar makes a scroll frame show its bar only while its content overflows (STYLE.md L13). The game's scroll
-- template shows the bar again whenever the scroll range changes, so a bar hidden once does not stay hidden; AutoBar
-- checks again on every range and size change. Every scroll frame in GHOST goes through it (guardrails
-- scroll_bars).
function UI.AutoBar(scroll)
    scroll.scrollBarHideable = true
    local function update(self)
        local bar = self.ScrollBar
        if type(bar) ~= "table" then return end
        local child = self:GetScrollChild()
        local over = child ~= nil and (child:GetHeight() or 0) > (self:GetHeight() or 0) + 0.5
        bar:SetShown(over)
        if not over then self:SetVerticalScroll(0) end
        -- A list given bar room runs to its parent's right edge and steps in for the bar only while it shows.
        if self.barRoom then self:SetPoint("BOTTOMRIGHT", over and -self.barRoom or 0, self.barRoomY or 0) end
        -- A list with its bar inside keeps its size, and its content steps in instead.
        if self.underBar then
            local w = self:GetWidth() or 0
            if w > 0 then child:SetWidth(math.max(1, w - ((over or self.underBarFixed) and self.underBar or 0))) end
        end
    end
    scroll:HookScript("OnScrollRangeChanged", update)
    scroll:HookScript("OnSizeChanged", update)
    scroll.UpdateBar = update
    update(scroll)
    return scroll
end

-- UnderBar stands a scroll frame's bar inside the frame, room wide at its right edge, so the rows' bands can run on
-- under the bar (STYLE.md L22, UI.RowFill). The caller anchors the frame to the list's own right edge and the content
-- stays clear of the bar: only while it shows, or always when fixed is set, for lists whose header keeps the room.
function UI.UnderBar(scroll, room, fixed)
    scroll.underBar, scroll.underBarFixed = room, fixed
    scroll:GetScrollChild().barGutter = room
    local bar = scroll.ScrollBar
    if type(bar) == "table" then
        -- The template's bar is 16 wide with a 16 high arrow above and below it.
        local x = math.max(0, math.min(6, room - 16)) - room
        bar:ClearAllPoints()
        bar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", x, -16)
        bar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", x, 16)
        bar:SetFrameLevel((scroll:GetFrameLevel() or 0) + 10)
    end
    scroll:UpdateBar()
end

-- ListBar does the same for a scroll box list and its bar, which the game's list code keeps shown by default.
function UI.ListBar(box, bar, extent)
    local function update()
        local over
        if box.HasScrollableExtent then over = box:HasScrollableExtent() end
        if over == nil then over = (box.ghostCount or 0) * extent > (box:GetHeight() or 0) + 0.5 end
        bar:SetShown(over and true or false)
    end
    box:HookScript("OnSizeChanged", update)
    -- The list lays its rows out after a new data provider; its OnLayout callback says when.
    if box.RegisterCallback then pcall(box.RegisterCallback, box, "OnLayout", update, bar) end
    box.UpdateBar = update
    return update
end

function UI:Scroll(parent, width)
    local scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(width or 300, 1)
    scroll:SetScrollChild(content)
    scroll.content = content
    -- EdgeToEdge makes a list run to its parent's right edge: the content follows the frame's width, and room for
    -- the bar is kept only while it shows (STYLE.md L12). y is the bottom offset the caller anchored with. With
    -- keepWidth the content keeps its own width, and the frame steps in for the bar instead.
    function scroll:EdgeToEdge(room, y, keepWidth)
        if keepWidth then
            self.barRoom, self.barRoomY = room or 24, y or 0
            return
        end
        self:SetPoint("BOTTOMRIGHT", 0, y or 0)
        UI.UnderBar(self, room or 24)
    end
    function scroll:Fit(height)
        content:SetHeight(math.max(1, height))
        self:UpdateBar()
    end
    return UI.AutoBar(scroll)
end

------------------------------------------------------------------------------------------------------------
-- Roles
------------------------------------------------------------------------------------------------------------

-- Each profession's own icon, by its English name, for lists that show a player's professions.
UI.PROFESSION_ICONS = {
    Alchemy = "Trade_Alchemy", Blacksmithing = "Trade_BlackSmithing", Enchanting = "Trade_Engraving",
    Engineering = "Trade_Engineering", Herbalism = "Spell_Nature_NatureTouchGrow",
    Leatherworking = "INV_Misc_ArmorKit_17", Mining = "Trade_Mining", Skinning = "INV_Misc_Pelt_Wolf_01",
    Tailoring = "Trade_Tailoring", Cooking = "INV_Misc_Food_15", ["First Aid"] = "Spell_Holy_SealOfSacrifice",
    Fishing = "Trade_Fishing",
}

-- ProfessionText puts a profession's icon before its name and skill, as one line of text.
function UI.ProfessionText(name, skill)
    local icon = UI.PROFESSION_ICONS[name] or "INV_Misc_QuestionMark"
    return "|TInterface\\Icons\\" .. icon .. ":14:14:0:0|t " .. tostring(name) .. (skill and (" " .. skill) or "")
end

-- The roles each class can fill, main role first among them as the usual pick.
-- Damage is split into melee and ranged everywhere; "damage" is only an old role a member has yet to re-pick.
UI.CLASS_ROLES = {
    WARRIOR = { "tank", "melee" }, PALADIN = { "healer", "tank", "melee" },
    DRUID = { "healer", "tank", "melee", "ranged" }, PRIEST = { "healer", "ranged" },
    SHAMAN = { "healer", "melee", "ranged" }, HUNTER = { "ranged" }, ROGUE = { "melee" }, MAGE = { "ranged" },
    WARLOCK = { "ranged" },
}
UI.ALL_ROLES = { "tank", "healer", "melee", "ranged" }
UI.ROLE_TEXT = { tank = "Tank", healer = "Healer", melee = "Melee", ranged = "Ranged", damage = "DPS" }
UI.ROLE_PLURAL = { tank = "Tanks", healer = "Healers", melee = "Melee", ranged = "Ranged", damage = "DPS" }
-- The team field each role's target is kept in.
UI.ROLE_FIELD = { tank = "tanks", healer = "healers", melee = "melee", ranged = "ranged", damage = "damage" }
local ROLE_ATLAS = { tank = "TANK", healer = "HEALER", damage = "DAMAGER" }
-- Melee and ranged take a weapon icon, since the group finder has one damage mark for both.
local ROLE_ICON = { melee = "Interface\\Icons\\INV_Sword_04", ranged = "Interface\\Icons\\INV_Weapon_Bow_07" }

-- MainRole gives a member's main role as tank, healer, melee or ranged, an old "damage" read by class.
function UI.MainRole(key)
    local roles = UI.RoleOf(key)
    local m = ns.Roster and ns.Roster:Get(key)
    return roles and roles.main and ns.Ledger._role(roles.main, m and m.class) or nil
end

-- RoleIcon gives the group finder's role mark as inline text, or the role's first letter on a client without it.
function UI.RoleIcon(role, size)
    if not role then return "" end
    size = size or 14
    if ROLE_ICON[role] then
        return string.format("|T%s:%d:%d:0:0:64:64:5:59:5:59|t", ROLE_ICON[role], size, size)
    end
    if GetTexCoordsForRole and ROLE_ATLAS[role] then
        local l, r, t, b = GetTexCoordsForRole(ROLE_ATLAS[role])
        if l then
            return string.format("|TInterface\\LFGFrame\\UI-LFG-ICON-ROLES:%d:%d:0:0:256:256:%d:%d:%d:%d|t", size, size,
                l * 256, r * 256, t * 256, b * 256)
        end
    end
    return (UI.ROLE_TEXT[role] or "?"):sub(1, 1)
end

function UI.RoleOf(key)
    local roles = ns.Ledger and ns.Ledger:State().roles
    return roles and roles[key] or nil
end

------------------------------------------------------------------------------------------------------------
-- Folding and resizing side columns
------------------------------------------------------------------------------------------------------------

-- A column beside a page's main content folds into a thin strip on its inner edge, which then spells out the
-- column's name down its length. A resizable column also has a grip line just past the strip: dragging it sets the
-- width and double-clicking it puts the width back. Folds and widths are kept per character, and Restore under
-- Appearance, Layout puts every column back.
local columns = {}

local function store(name)
    ns.char = ns.char or {}
    ns.char[name] = ns.char[name] or {}
    return ns.char[name]
end

-- FoldColumn takes { key, label, width, side = "left" or "right", hide = { frames }, min, max, resizable,
-- onChange(width, folded) } and returns the column's control with Apply.
function UI:FoldColumn(column, o)
    local inner = o.side == "right" and "LEFT" or "RIGHT"
    local strip = CreateFrame("Button", nil, column)
    strip:SetPoint("TOP" .. inner, inner == "RIGHT" and -1 or 1, 0)
    strip:SetPoint("BOTTOM" .. inner, inner == "RIGHT" and -1 or 1, 0)
    -- The strip is the design's fold edge: a narrow bevelled bar, darker toward the page, with a black rule on its
    -- outer side and a gold arrow in the middle. It carries no title; its tooltip names the column.
    strip:SetWidth(15)
    local bg = strip:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    if inner == "RIGHT" then
        UI.Gradient(bg, "HORIZONTAL", 0.106, 0.098, 0.082, 1, 0.18, 0.165, 0.137, 1)
    else
        UI.Gradient(bg, "HORIZONTAL", 0.18, 0.165, 0.137, 1, 0.106, 0.098, 0.082, 1)
    end
    local rule = strip:CreateTexture(nil, "BORDER")
    rule:SetPoint("TOP" .. inner)
    rule:SetPoint("BOTTOM" .. inner)
    rule:SetWidth(1)
    rule:SetColorTexture(0, 0, 0, 1)
    local bevel = strip:CreateTexture(nil, "BORDER")
    bevel:SetPoint("TOP" .. inner, inner == "RIGHT" and -1 or 1, 0)
    bevel:SetPoint("BOTTOM" .. inner, inner == "RIGHT" and -1 or 1, 0)
    bevel:SetWidth(1)
    bevel:SetColorTexture(1, 1, 1, 0.06)
    local hl = strip:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.07)
    -- The arrow is the game's own page-turn button art, which stays crisp where a "<" in the font looked small
    -- and blurred.
    local arrow = strip:CreateTexture(nil, "ARTWORK")
    arrow:SetSize(22, 22)
    arrow:SetPoint("CENTER", 0, 0)

    local c = { column = column, o = o, strip = strip }
    function c:Width()
        return store("sizes")[o.key] or o.width
    end
    function c:Apply()
        local folded = store("folds")[o.key] == true
        local width = folded and 16 or self:Width()
        self.folded = folded
        column:SetWidth(width)
        for _, f in ipairs(o.hide or {}) do f:SetShown(not folded) end
        -- Everything else in the column hides with it too, so a button the page put there never shows past the
        -- strip; what the fold hid comes back when it opens, and nothing else.
        self.foldHidden = self.foldHidden or {}
        for _, child in ipairs({ column:GetChildren() }) do
            if child ~= strip and child ~= self.grip then
                -- A page that shows one of these again while the column is folded, on a refresh, is overruled.
                if not child.ghostFoldHook then
                    child.ghostFoldHook = true
                    child:HookScript("OnShow", function(f)
                        if c.folded then
                            c.foldHidden[f] = true
                            f:Hide()
                        end
                    end)
                end
                if folded and child:IsShown() then
                    self.foldHidden[child] = true
                    child:Hide()
                elseif not folded and self.foldHidden[child] then
                    child:Show()
                end
            end
        end
        if not folded then self.foldHidden = {} end
        -- The arrow points the way the column will move.
        local outward = (inner == "RIGHT") == folded
        arrow:SetTexture(outward and "Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up"
            or "Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Up")
        if self.grip then self.grip:SetShown(not folded) end
        if o.onChange then o.onChange(width, folded) end
    end
    strip:SetScript("OnClick", function()
        local folds = store("folds")
        folds[o.key] = not folds[o.key] or nil
        c:Apply()
    end)
    strip:SetScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:SetText((store("folds")[o.key] and "Open " or "Fold ") .. (o.label or ""))
        GameTooltip:Show()
    end)
    strip:SetScript("OnLeave", GameTooltip_Hide)

    if o.resizable then
        local grip = CreateFrame("Frame", nil, column)
        grip:SetPoint("TOP" .. (inner == "RIGHT" and "LEFT" or "RIGHT"), column, "TOP" .. inner, 0, 0)
        grip:SetPoint("BOTTOM" .. (inner == "RIGHT" and "LEFT" or "RIGHT"), column, "BOTTOM" .. inner, 0, 0)
        grip:SetWidth(6)
        grip:EnableMouse(true)
        local line = grip:CreateTexture(nil, "OVERLAY")
        line:SetPoint("TOP")
        line:SetPoint("BOTTOM")
        line:SetWidth(2)
        line:SetColorTexture(1, 0.82, 0, 0)
        local lastClick = 0
        grip:SetScript("OnEnter", function() line:SetColorTexture(1, 0.82, 0, 0.5) end)
        grip:SetScript("OnLeave", function() if not grip.dragging then line:SetColorTexture(1, 0.82, 0, 0) end end)
        grip:SetScript("OnMouseDown", function()
            local now = GetTime and GetTime() or 0
            if now - lastClick < 0.35 then
                store("sizes")[o.key] = nil
                c:Apply()
                lastClick = 0
                return
            end
            lastClick = now
            local scale = column:GetEffectiveScale()
            local startX = GetCursorPosition() / scale
            local startW = c:Width()
            grip.dragging = true
            grip:SetScript("OnUpdate", function()
                local x = GetCursorPosition() / scale
                local delta = inner == "RIGHT" and (x - startX) or (startX - x)
                local w = math.floor(math.max(o.min or 100, math.min(o.max or 420, startW + delta)))
                store("sizes")[o.key] = w
                column:SetWidth(w)
                if o.onChange then o.onChange(w, false) end
            end)
        end)
        grip:SetScript("OnMouseUp", function()
            grip.dragging = false
            grip:SetScript("OnUpdate", nil)
            line:SetColorTexture(1, 0.82, 0, 0)
            c:Apply()
        end)
        c.grip = grip
    end
    columns[#columns + 1] = c
    UI.Flush(column, o.side == "right" and "RIGHT" or "LEFT")
    c:Apply()
    return c
end

-- Flush moves a side column to its page's edges on its outer side, top and bottom, which meet the window's inner
-- frame, so the column and its fold strip sit with no gap above, below or beside them (STYLE.md L14). Anchors to
-- anything but the page are kept.
function UI.Flush(frame, outer)
    local parent = frame:GetParent()
    if not parent or not frame.GetNumPoints then return end
    local points = {}
    for i = 1, frame:GetNumPoints() or 0 do points[i] = { frame:GetPoint(i) } end
    if #points == 0 then return end
    frame:ClearAllPoints()
    for _, p in ipairs(points) do
        local point, rel, relPoint, x, y = p[1], p[2], p[3], p[4] or 0, p[5] or 0
        if rel == parent or rel == nil then
            if point:find("TOP") or point:find("BOTTOM") then y = 0 end
            if point:find(outer) then x = 0 end
        end
        frame:SetPoint(point, rel or parent, relPoint or point, x, y)
    end
end

-- Grip is a thin line between two sections that the player drags to resize them. axis "y" sits under a section and
-- dragging it down makes that section taller; axis "x" sits right of one and dragging right makes it wider. get
-- gives the size when the drag starts, set takes the new one, and a double-click calls reset.
function UI:Grip(parent, axis, get, set, reset)
    local grip = CreateFrame("Frame", nil, parent)
    if axis == "y" then grip:SetHeight(6) else grip:SetWidth(6) end
    grip:EnableMouse(true)
    grip:SetFrameLevel((parent:GetFrameLevel() or 0) + 5)
    local line = grip:CreateTexture(nil, "OVERLAY")
    if axis == "y" then
        line:SetPoint("LEFT")
        line:SetPoint("RIGHT")
        line:SetHeight(2)
    else
        line:SetPoint("TOP")
        line:SetPoint("BOTTOM")
        line:SetWidth(2)
    end
    line:SetColorTexture(1, 0.82, 0, 0)
    local lastClick = 0
    grip:SetScript("OnEnter", function() line:SetColorTexture(1, 0.82, 0, 0.5) end)
    grip:SetScript("OnLeave", function() if not grip.dragging then line:SetColorTexture(1, 0.82, 0, 0) end end)
    grip:SetScript("OnMouseDown", function()
        local now = GetTime and GetTime() or 0
        if now - lastClick < 0.35 then
            lastClick = 0
            reset()
            return
        end
        lastClick = now
        local scale = parent:GetEffectiveScale()
        local cx, cy = GetCursorPosition()
        local start, from = get(), (axis == "y" and cy or cx) / scale
        grip.dragging = true
        grip:SetScript("OnUpdate", function()
            local x, y = GetCursorPosition()
            local at = (axis == "y" and y or x) / scale
            set(math.floor(start + (axis == "y" and (from - at) or (at - from))))
        end)
    end)
    grip:SetScript("OnMouseUp", function()
        grip.dragging = false
        grip:SetScript("OnUpdate", nil)
        line:SetColorTexture(1, 0.82, 0, 0)
    end)
    return grip
end

-- Size reads and keeps a section's size by name in the player's own settings.
function UI.Size(key, value)
    ns.char = ns.char or {}
    ns.char.sizes = ns.char.sizes or {}
    if value ~= nil then ns.char.sizes[key] = value end
    return ns.char.sizes[key]
end

function UI.ClearSize(key)
    if ns.char and ns.char.sizes then ns.char.sizes[key] = nil end
end

-- RestoreColumns opens every folded column and puts every width and section size back.
function UI:RestoreColumns()
    store("sizes")
    ns.char.sizes = nil
    ns:Fire("LAYOUT_RESET")
    for _, c in ipairs(columns) do
        store("folds")[c.o.key] = nil
        c:Apply()
    end
end
