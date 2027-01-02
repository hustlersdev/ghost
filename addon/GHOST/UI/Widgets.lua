local ADDON, ns = ...
local UI = ns.UI

UI.WEEKDAYS = { "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }
UI.WEEKDAYS_SHORT = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }
UI.MONTHS = { "January", "February", "March", "April", "May", "June", "July", "August", "September", "October",
    "November", "December" }

UI.TEXT = { white = "ffffff", body = "e8e2d4", dim = "a39e94", muted = "808080", gold = "ffd100", warn = "f0a050",
    faire = "c78cff", reset = "73bfff" }

function UI.Hex(name) return "|cff" .. (UI.TEXT[name] or UI.TEXT.body) end
function UI.Tint(fs, name)
    local h = UI.TEXT[name] or UI.TEXT.body
    fs:SetTextColor(tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255)
end

local function fitButton(b)
    local fs = b.label or (b.GetFontString and b:GetFontString())
    if type(fs) ~= "table" or not fs.GetStringWidth then return end
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    local need = math.ceil((fs:GetStringWidth() or 0) + 20)
    b:SetWidth(math.max(b.minWidth or 0, need))
end
UI.FitButton = fitButton

UI.RULE_NAMES = { msos = "MS > OS", dkp = "DKP", sr = "Soft reserve" }

UI.BUTTON_STYLES = {
    primary = { edge = { 0.42, 0.32, 0.10 }, top = { 0.30, 0.22, 0.07 }, bottom = { 0.18, 0.13, 0.04 },
        text = { 1, 0.82, 0 } },
    secondary = { edge = { 0, 0, 0 }, top = { 0.16, 0.15, 0.13 }, bottom = { 0.10, 0.09, 0.08 },
        text = { 0.86, 0.84, 0.8 } },
    danger = { edge = { 0.42, 0.12, 0.08 }, top = { 0.30, 0.08, 0.05 }, bottom = { 0.18, 0.04, 0.03 },
        text = { 1, 0.88, 0.8 } },
}

UI.BUTTON_ROLES = { { "primary", "Main actions" }, { "secondary", "Other actions" }, { "danger", "Destructive" },
    { "toggle", "Toggles and tabs" } }
local SKIN_DEFAULT = { primary = "blizzard", secondary = "blizzard", danger = "blizzard", toggle = "square" }
local BLIZZ = "Interface\\Buttons\\UI-Panel-Button-"
local BLIZZ_TEXT = { primary = { 1, 0.82, 0 }, secondary = { 0.92, 0.92, 0.92 }, danger = { 1, 0.9, 0.82 } }
local BLIZZ_TINT = { primary = { 1, 1, 1 }, secondary = { 0.75, 0.75, 0.75 }, danger = { 0.75, 0.42, 0.36 } }

function UI.ButtonSkins()
    local out = { { "square", "Square" }, { "blizzard", "Blizzard" } }
    if UI.EUI() then out[#out + 1] = { "eui", "EllesmereUI" } end
    return out
end

function UI.ButtonSkinDefault(role)
    if UI.Synced and UI.Synced() then return "eui" end
    return SKIN_DEFAULT[role] or "square"
end

function UI.ButtonSkinFor(role)
    local saved = ns.char and ns.char.look and ns.char.look["btn_" .. role]
    if saved == "eui" and not UI.EUI() then saved = nil end
    return saved or UI.ButtonSkinDefault(role)
end

local DANGER = { "^Delete", "^Remove", "^Cancel event", "^Kick", "^Disband", "^Reset", "^Clear", "^Leave" }
function UI.IsDangerLabel(text)
    if type(text) ~= "string" then return false end
    for _, pattern in ipairs(DANGER) do
        if text:find(pattern) then return true end
    end
    return false
end

local skinned = setmetatable({}, { __mode = "k" })

local function slices(b)
    if b.slices then return b.slices end
    local l = b:CreateTexture(nil, "BACKGROUND", nil, 2)
    local m = b:CreateTexture(nil, "BACKGROUND", nil, 2)
    local r = b:CreateTexture(nil, "BACKGROUND", nil, 2)
    l:SetPoint("TOPLEFT")
    l:SetPoint("BOTTOMLEFT")
    l:SetWidth(12)
    r:SetPoint("TOPRIGHT")
    r:SetPoint("BOTTOMRIGHT")
    r:SetWidth(12)
    m:SetPoint("TOPLEFT", l, "TOPRIGHT")
    m:SetPoint("BOTTOMRIGHT", r, "BOTTOMLEFT")
    l:SetTexCoord(0, 0.09375, 0, 0.6875)
    m:SetTexCoord(0.09375, 0.53125, 0, 0.6875)
    r:SetTexCoord(0.53125, 0.625, 0, 0.6875)
    b.slices = { l, m, r }
    return b.slices
end

local function blizzState(b)
    if not b.slices then return end
    local state = not b:IsEnabled() and "Disabled" or ((b.down or b.on) and "Down" or "Up")
    for _, t in ipairs(b.slices) do t:SetTexture(BLIZZ .. state) end
end

local function paintFace(b)
    if b.quiet then
        if b.on then b.label:SetTextColor(1, 0.82, 0) else b.label:SetTextColor(0.62, 0.6, 0.56) end
        if b.underline then b.underline:SetShown(b.on) end
        return
    end
    local role = b.kind or "toggle"
    local skin = UI.ButtonSkinFor(role)
    b.skin = skin
    local blizz = skin == "blizzard"
    b.edge:SetShown(not blizz)
    b.face:SetShown(not blizz)
    b.shine:SetShown(not blizz)
    if blizz then
        for _, t in ipairs(slices(b)) do t:Show() end
        blizzState(b)
        local tint = BLIZZ_TINT[role] or BLIZZ_TINT.secondary
        for _, t in ipairs(b.slices) do
            t:SetDesaturated(role == "secondary" or (role == "toggle" and not b.on))
            t:SetVertexColor(tint[1], tint[2], tint[3])
        end
        b.hl:ClearAllPoints()
        b.hl:SetAllPoints()
        b.hl:SetTexture(BLIZZ .. "Highlight")
        b.hl:SetTexCoord(0, 0.625, 0, 0.6875)
        b.hl:SetBlendMode("ADD")
        local c = role == "toggle" and (b.on and { 1, 1, 1 } or { 0.7, 0.7, 0.7 }) or BLIZZ_TEXT[role]
        b.label:SetTextColor(c[1], c[2], c[3])
        return
    end
    if b.slices then for _, t in ipairs(b.slices) do t:Hide() end end
    b.hl:ClearAllPoints()
    b.hl:SetAllPoints(b.face)
    b.hl:SetTexCoord(0, 1, 0, 1)
    b.hl:SetColorTexture(1, 1, 1, 0.06)
    local accent = UI.Palette().gold
    if skin == "eui" then
        local edge = role == "danger" and { 0.8, 0.25, 0.2 } or accent
        b.edge:SetColorTexture(edge[1], edge[2], edge[3], role == "secondary" and 0.5 or 1)
        if b.on or role == "primary" then
            UI.Gradient(b.face, "VERTICAL", accent[1] * 0.18, accent[2] * 0.18, accent[3] * 0.18, 1,
                accent[1] * 0.3, accent[2] * 0.3, accent[3] * 0.3, 1)
        else
            UI.Gradient(b.face, "VERTICAL", 0.05, 0.05, 0.05, 1, 0.09, 0.09, 0.09, 1)
        end
        local c = role == "danger" and { 1, 0.45, 0.4 } or ((role == "primary" or b.on) and accent)
            or (role == "toggle" and { 0.6, 0.6, 0.6 }) or { 0.9, 0.9, 0.9 }
        b.label:SetTextColor(c[1], c[2], c[3])
        return
    end
    local style = UI.BUTTON_STYLES[role]
    if style then
        local e, t, d, c = style.edge, style.top, style.bottom, style.text
        b.edge:SetColorTexture(e[1], e[2], e[3], 1)
        UI.Gradient(b.face, "VERTICAL", d[1], d[2], d[3], 1, t[1], t[2], t[3], 1)
        b.label:SetTextColor(c[1], c[2], c[3])
        return
    end
    b.edge:SetColorTexture(0, 0, 0, 1)
    if b.on then
        UI.Gradient(b.face, "VERTICAL", 0.17, 0.15, 0.10, 1, 0.29, 0.25, 0.19, 1)
        b.label:SetTextColor(1, 1, 1)
    else
        UI.Gradient(b.face, "VERTICAL", 0.10, 0.09, 0.08, 1, 0.16, 0.15, 0.13, 1)
        b.label:SetTextColor(0.6, 0.6, 0.6)
    end
end

local function paintButton(b)
    paintFace(b)
    if b.ink then b:ink() end
end

function UI.ButtonStyle(b, kind)
    b.kind = kind
    paintButton(b)
    return b
end

function UI.RestyleButtons()
    for b in pairs(skinned) do paintButton(b) end
end

function UI:Button(parent, text, width, onClick)
    local b = UI:FlatButton(parent, text, width or 100, onClick)
    b:SetHeight(22)
    return UI.ButtonStyle(b, UI.IsDangerLabel(text) and "danger" or "primary")
end

function UI:FlatButton(parent, text, width, onClick)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(width or 80, 22)
    b.minWidth = width or 80
    b.edge = b:CreateTexture(nil, "BACKGROUND", nil, 0)
    b.edge:SetAllPoints()
    b.face = b:CreateTexture(nil, "BACKGROUND", nil, 1)
    b.face:SetPoint("TOPLEFT", 1, -1)
    b.face:SetPoint("BOTTOMRIGHT", -1, 1)
    b.shine = b:CreateTexture(nil, "BORDER")
    b.shine:SetPoint("TOPLEFT", 1, -1)
    b.shine:SetPoint("TOPRIGHT", -1, -1)
    b.shine:SetHeight(1)
    b.shine:SetColorTexture(1, 1, 1, 0.08)
    b.hl = b:CreateTexture(nil, "HIGHLIGHT")
    b.label = b:CreateFontString(nil, "OVERLAY", UI.Font("GameFontHighlight"))
    b.label:SetPoint("CENTER")
    if b.SetFontString then b:SetFontString(b.label) end
    function b:GetText() return self.label:GetText() end
    function b:SetOn(on)
        self.on = on and true or false
        paintButton(self)
    end
    b.SetText = function(self, t)
        self.label:SetText(t)
        fitButton(self)
    end
    b.ghostFit = fitButton
    b.kind = UI.IsDangerLabel(text) and "danger" or "secondary"
    skinned[b] = true
    b:SetText(text)
    b:SetOn(false)
    b:SetScript("OnEnable", function(self)
        self.label:SetAlpha(1)
        self.face:SetAlpha(1)
        blizzState(self)
    end)
    b:SetScript("OnDisable", function(self)
        self.label:SetAlpha(0.4)
        self.face:SetAlpha(0.5)
        blizzState(self)
    end)
    b:SetScript("OnMouseDown", function(self)
        if not self:IsEnabled() then return end
        self.down = true
        blizzState(self)
    end)
    b:SetScript("OnMouseUp", function(self)
        self.down = nil
        blizzState(self)
    end)
    b:SetScript("OnEnter", function(self)
        if not self.on and self:IsEnabled() and self.skin ~= "blizzard" and not self.kind then
            self.label:SetTextColor(1, 1, 1)
        end
    end)
    b:SetScript("OnLeave", function(self) paintButton(self) end)
    if onClick then b:SetScript("OnClick", onClick) end
    return b
end

function UI.Quiet(b, toggle)
    b.quiet = true
    b.kind = nil
    b.edge:Hide()
    b.face:Hide()
    b.shine:Hide()
    if b.slices then for _, t in ipairs(b.slices) do t:Hide() end end
    b.hl:SetColorTexture(1, 1, 1, 0)
    b.label:SetFontObject(UI.Font("GameFontHighlightSmall"))
    if toggle then
        b.underline = b:CreateTexture(nil, "ARTWORK")
        b.underline:SetHeight(1)
        b.underline:SetPoint("TOPLEFT", b.label, "BOTTOMLEFT", 0, -1)
        b.underline:SetPoint("TOPRIGHT", b.label, "BOTTOMRIGHT", 0, -1)
        b.underline:SetColorTexture(1, 0.82, 0, 0.7)
    end
    b.minWidth = 0
    b:SetText(b:GetText())
    b:SetOn(b.on)
    return b
end

function UI.Field(f)
    if f.ghostField then return f end
    local fill = f:CreateTexture(nil, "BACKGROUND", nil, -8)
    fill:SetAllPoints()
    fill:SetColorTexture(0, 0, 0, 0.5)
    local edge = f:CreateTexture(nil, "BACKGROUND", nil, -7)
    edge:SetPoint("TOPLEFT")
    edge:SetPoint("TOPRIGHT")
    edge:SetHeight(1)
    edge:SetColorTexture(0, 0, 0, 0.9)
    local line = f:CreateTexture(nil, "BORDER")
    line:SetPoint("BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT")
    line:SetHeight(1)
    line:SetColorTexture(0.45, 0.36, 0.16, 1)
    f.ghostField = { fill = fill, edge = edge, line = line }
    return f
end

function UI:EditBox(parent, label, width, numeric)
    local box = UI.Adopt(CreateFrame("EditBox", nil, parent, "InputBoxTemplate"))
    for _, key in ipairs({ "Left", "Middle", "Right" }) do
        local art = box[key]
        if type(art) == "table" and art.Hide then art:Hide() end
    end
    UI.Field(box)
    box:SetSize(width or 120, 22)
    box:SetAutoFocus(false)
    box:SetFontObject(UI.Font("GameFontHighlight"))
    if box.SetTextInsets then box:SetTextInsets(6, 6, 0, 0) end
    if numeric then
        box:SetNumeric(true)
        box.ghostNumber = true
    end
    box:SetScript("OnEscapePressed", box.ClearFocus)
    box:SetScript("OnEnterPressed", box.ClearFocus)
    box:HookScript("OnEditFocusGained", function(self) self.ghostField.line:SetColorTexture(1, 0.82, 0, 1) end)
    box:HookScript("OnEditFocusLost", function(self)
        self.ghostField.line:SetColorTexture(0.45, 0.36, 0.16, 1)
    end)
    if label then
        box.label = box:CreateFontString(nil, "ARTWORK", UI.Font("GameFontNormalSmall"))
        box.label:SetPoint("BOTTOMLEFT", box, "TOPLEFT", 0, 3)
        box.label:SetText(label)
    end
    return box
end

function UI.Hint(box, text)
    local hint = box:CreateFontString(nil, "ARTWORK", UI.Font("GameFontDisableSmall"))
    hint:SetPoint("LEFT", 6, 0)
    hint:SetPoint("RIGHT", -6, 0)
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
    local fs = parent:CreateFontString(nil, "ARTWORK", UI.Font(template))
    fs:SetJustifyH("LEFT")
    if text then fs:SetText(text) end
    return fs
end

local legacyMenu
function UI.BuildMenu(root, list)
    local build
    build = function(parent, items)
        for _, item in ipairs(items) do
            if item.title then
                parent:CreateTitle(item[1])
            elseif item.sub then
                build(parent:CreateButton(item[1]), item.sub)
            elseif item.toggle ~= nil then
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

UI.DIALOG_PAD, UI.DIALOG_HEAD, UI.DIALOG_FOOT, UI.SECTION_GAP = 12, 34, 52, 12

local dialog
function UI.DialogChrome(d)
    local inset = type(d.Inset) == "table" and d.Inset.CreateTexture and d.Inset or d
    local fill = inset:CreateTexture(nil, "BACKGROUND", nil, 6)
    if inset == d then
        fill:SetPoint("TOPLEFT", 4, -24)
        fill:SetPoint("BOTTOMRIGHT", -4, 4)
    else
        fill:SetPoint("TOPLEFT", 2, -2)
        fill:SetPoint("BOTTOMRIGHT", -2, 2)
    end
    d.fill = fill
    d.grain = inset:CreateTexture(nil, "BACKGROUND", nil, 7)
    d.grain:SetAllPoints(fill)
    d.foot = inset:CreateTexture(nil, "BORDER", nil, 1)
    d.foot:SetPoint("BOTTOMLEFT", fill, "BOTTOMLEFT")
    d.foot:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT")
    d.foot:SetHeight(UI.DIALOG_FOOT - 12)
    UI.Paint(d.foot, "bar", 0.55)
    local rule = inset:CreateTexture(nil, "BORDER", nil, 2)
    rule:SetPoint("BOTTOMLEFT", d.foot, "TOPLEFT")
    rule:SetPoint("BOTTOMRIGHT", d.foot, "TOPRIGHT")
    rule:SetHeight(1)
    rule:SetColorTexture(0, 0, 0, 1)
    local lip = inset:CreateTexture(nil, "BORDER", nil, 2)
    lip:SetPoint("TOPLEFT", d.foot, "TOPLEFT")
    lip:SetPoint("TOPRIGHT", d.foot, "TOPRIGHT")
    lip:SetHeight(1)
    lip:SetColorTexture(1, 1, 1, 0.06)
end

function UI.DialogLook(d)
    local c = UI.ThemeColor and UI.ThemeColor() or { 0.055, 0.05, 0.045 }
    d.fill:SetColorTexture(c[1], c[2], c[3], 1)
    local tex = UI.PageTexture(UI:GetCurrentPage())
    if tex then
        d.grain:SetTexture(tex, "REPEAT", "REPEAT")
        if d.grain.SetHorizTile then
            d.grain:SetHorizTile(true)
            d.grain:SetVertTile(true)
        end
    end
    d.grain:SetShown(tex ~= nil)
end

function UI:Dialog(title, width, height)
    if not dialog then
        dialog = UI.Adopt(CreateFrame("Frame", "GHOSTDialog", UIParent, "BasicFrameTemplateWithInset"))
        dialog:SetFrameStrata("DIALOG")
        dialog:SetToplevel(true)
        dialog:EnableMouse(true)
        dialog:SetMovable(true)
        dialog:SetClampedToScreen(true)
        dialog:RegisterForDrag("LeftButton")
        dialog:SetScript("OnDragStart", dialog.StartMoving)
        dialog:SetScript("OnDragStop", dialog.StopMovingOrSizing)
        dialog.title = dialog:CreateFontString(nil, "OVERLAY", UI.Font("GameFontNormal"))
        dialog.title:SetPoint("TOP", 0, -5)
        UI.Accent(dialog.title)
        UI.DialogChrome(dialog)
        tinsert(UISpecialFrames, "GHOSTDialog")
    end
    if dialog.body then
        dialog.body:Hide()
        dialog.body:SetParent(nil)
    end
    if dialog.error then dialog.error:SetText("") end
    local pad = UI.DIALOG_PAD
    dialog.body = CreateFrame("Frame", nil, dialog)
    dialog.body:SetPoint("TOPLEFT", pad + 2, -UI.DIALOG_HEAD)
    dialog.body:SetPoint("BOTTOMRIGHT", -(pad + 2), 40)
    dialog.buttons = {}
    dialog.left = nil
    dialog.errorRoom = nil
    dialog:SetSize(width, height)
    dialog:ClearAllPoints()
    dialog:SetPoint("CENTER", UI.frame or UIParent, "CENTER")
    dialog.title:SetText(title)
    UI:ApplyDialogLook()
    dialog:Show()
    C_Timer.After(0, function() if dialog.body then UI:ApplyFonts(dialog) end end)
    return dialog
end

function UI:ApplyDialogLook()
    if not dialog or not dialog.fill then return end
    UI.DialogLook(dialog)
end

local QUIET = { Cancel = true, Close = true, Back = true, Keep = true, Later = true, ["Not now"] = true, Skip = true }
function UI.IsQuietLabel(text)
    if type(text) ~= "string" then return false end
    return QUIET[text] or text:find("^Keep ") ~= nil
end

local function placeDialogButtons(dlg)
    local gap, width = 8, 96
    for _, btn in ipairs(dlg.buttons) do
        btn.minWidth = 0
        UI.FitButton(btn)
        width = math.max(width, btn:GetWidth())
    end
    local total = #dlg.buttons * (width + gap) - gap
    for i, btn in ipairs(dlg.buttons) do
        btn:SetWidth(width)
        btn.minWidth = width
        btn:ClearAllPoints()
        if i == 1 then
            btn:SetPoint("BOTTOMRIGHT", dlg, "BOTTOM", total / 2, 13)
        else
            btn:SetPoint("RIGHT", dlg.buttons[i - 1], "LEFT", -gap, 0)
        end
    end
    if dlg.left then
        dlg.left:ClearAllPoints()
        dlg.left:SetPoint("BOTTOMLEFT", dlg, "BOTTOMLEFT", UI.DIALOG_PAD + 2, 13)
    end
end

function UI:DialogButton(dlg, text, onClick, quiet)
    if quiet == nil then quiet = UI.IsQuietLabel(text) end
    local b = quiet and self:FlatButton(dlg.body, text, 96, onClick) or self:Button(dlg.body, text, 96, onClick)
    dlg.buttons[#dlg.buttons + 1] = b
    placeDialogButtons(dlg)
    return b
end

function UI:DialogDanger(dlg, text, onClick)
    local b = self:FlatButton(dlg.body, text, 96, onClick)
    UI.ButtonStyle(b, "danger")
    dlg.left = b
    placeDialogButtons(dlg)
    return b
end

function UI:FitDialog(dlg, form, extra)
    local need = form.NeededWidth and form:NeededWidth()
    local buttons = 0
    for _, b in ipairs(dlg.buttons or {}) do buttons = buttons + b:GetWidth() + 8 end
    if dlg.left then buttons = buttons + 2 * (dlg.left:GetWidth() + 12) end
    local side = 2 * (UI.DIALOG_PAD + 2)
    local width = math.max((need or form:GetWidth()) + side, (dlg.title:GetStringWidth() or 0) + 70,
        buttons + side, 300)
    if need then form:SetWidth(width - side) end
    dlg:SetSize(width, UI.DIALOG_HEAD + form:GetHeight() + UI.DIALOG_FOOT + (extra or 0) + (dlg.errorRoom and 14 or 0))
end

function UI:FitDialogHeight(dlg, bodyHeight, extra)
    dlg:SetHeight(UI.DIALOG_HEAD + math.ceil(bodyHeight) + UI.DIALOG_FOOT + (extra or 0) + (dlg.errorRoom and 14 or 0))
end

function UI:Confirm(title, text, action, onYes, keep, fit)
    local dlg = self:Dialog(title, 360, 120)
    local line = self:Text(dlg.body, "GameFontHighlight", text)
    line:SetPoint("TOP", 0, -6)
    line:SetWidth(320)
    line:SetJustifyH("CENTER")
    line:SetSpacing(3)
    self:DialogButton(dlg, keep or "Keep", function() self:CloseDialog() end, true)
    dlg.yes = self:DialogButton(dlg, action, function()
        self:CloseDialog()
        onYes()
    end)
    if fit then
        UI:ApplyFonts(dlg.body)
        local buttons = 0
        for _, b in ipairs(dlg.buttons) do buttons = buttons + b:GetWidth() + 8 end
        dlg:SetWidth(math.ceil(math.max(line:GetStringWidth() or 0, buttons)) + 40)
    end
    dlg:SetHeight(UI.DIALOG_HEAD + (line:GetStringHeight() or 14) + 14 + UI.DIALOG_FOOT)
    return dlg
end

function UI:DialogOpen()
    return dialog ~= nil and dialog:IsShown()
end

function UI:CloseDialog()
    if dialog then dialog:Hide() end
end

function UI:DialogError(dlg, text)
    if not dlg.error then
        dlg.error = dlg:CreateFontString(nil, "OVERLAY", UI.Font("GameFontRedSmall"))
    end
    dlg.error:ClearAllPoints()
    dlg.error:SetPoint("BOTTOM", dlg, "BOTTOM", 0, UI.DIALOG_FOOT - 6)
    if text and text ~= "" and not dlg.errorRoom then
        dlg.errorRoom = true
        dlg:SetHeight(dlg:GetHeight() + 14)
    end
    dlg.error:SetText(text or "")
end

function UI:CopyLink(url, title, hint)
    local dlg = UI:Dialog(title or "Copy link", 380, 136)
    local form = UI:Panel(dlg.body, "Link", 352)
    form:SetPoint("TOPLEFT")
    form:SetFieldWidth(260)
    local box = UI:EditBox(nil, nil, 260)
    box:SetMaxLetters(0)
    form:AddRow("Address", box)
    form:AddNote(hint or "Ctrl+C copies it for a browser")
    box:SetText(url)
    box:SetCursorPosition(0)
    box:SetScript("OnTextChanged", function(self, user) if user then self:SetText(url) end end)
    box:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    box:SetScript("OnEscapePressed", function() UI:CloseDialog() end)
    box:SetScript("OnEnterPressed", function() UI:CloseDialog() end)
    box:SetFocus()
    box:HighlightText()
    UI:ApplyFonts(dlg.body)
    UI:DialogButton(dlg, "Close", function() UI:CloseDialog() end)
    UI:FitDialog(dlg, form)
    return dlg
end

function UI.Clock(minutes)
    local h, m = math.floor(minutes / 60) % 24, minutes % 60
    if ns.char and ns.char.clock24 then return string.format("%02d:%02d", h, m) end
    local suffix = h < 12 and "AM" or "PM"
    local h12 = h % 12
    if h12 == 0 then h12 = 12 end
    return string.format("%d:%02d %s", h12, m, suffix)
end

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

function UI.FindMember(text)
    text = strtrim(text or ""):lower()
    if text == "" or not ns.Roster then return nil end
    for _, m in ipairs(ns.Roster:GetMembers()) do
        if m.key:lower() == text or (m.name and m.name:lower() == text) then return m.key end
    end
    return nil
end

function UI.Write(kind, data)
    if ns.Ledger:Add(kind, data) then return true end
    ns:Print("Not allowed")
    return false
end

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
    if not key then return nil end
    local name, class
    if ns.Roster and ns.Roster.NameClass then name, class = ns.Roster:NameClass(key) end
    if not class and ns.Ledger and ns.Ledger.State then
        local pug = ns.Ledger:State().pugs[key]
        class = pug and pug.class
    end
    return name, class
end

local function classOf(key)
    local _, class = nameClass(key)
    if class or not key or not (IsInGroup and IsInGroup() and UnitClass) then return class end
    local raid = IsInRaid and IsInRaid()
    for i = 0, raid and 40 or 4 do
        local unit = i == 0 and "player" or ((raid and "raid" or "party") .. i)
        if ns:UnitKey(unit) == key then return select(2, UnitClass(unit)) end
    end
end
UI.ClassOf = classOf

function UI.PugTag(key)
    if key and ns.Ledger and ns.Ledger.IsPug and ns.Ledger:IsPug(key) then return UI.Hex("muted") .. "(PuG)|r " end
    return ""
end

function UI.MemberName(key)
    local name = nameClass(key)
    return name or (key and key:gsub("%-.*$", "")) or "?"
end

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

function UI.LogTime(at)
    local L = ns.Ledger
    local t = L.GuildTime and L:GuildTime(at) or at
    local _, m, d = L._civil(math.floor(t / L.DAY))
    return UI.MONTHS[m]:sub(1, 3) .. " " .. d .. " " .. UI.Clock((t % L.DAY) / 60)
end

function UI.ClassColor(key)
    local class = classOf(key)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
end

local BLUE_HOVER = "Interface\\FriendsFrame\\UI-FriendsFrame-HighlightBar-Blue"

function UI.HoverTint(tex, key, class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if not c and key then
        local token = classOf(key)
        c = token and RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
    end
    if c then
        tex:SetColorTexture(c.r, c.g, c.b, 0.2)
        tex:SetBlendMode("BLEND")
    else
        tex:SetTexture(BLUE_HOVER)
        tex:SetBlendMode("ADD")
    end
end

local function classText(key)
    local name = UI.MemberName(key)
    local class = classOf(key)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if not c then return name end
    return string.format("|cff%02x%02x%02x%s|r", c.r * 255, c.g * 255, c.b * 255, name)
end

function UI.ColoredName(key)
    if not key then return UI.MemberName(key) end
    return UI.NameLink(key)
end

function UI.BoardName(key, text)
    if ns.Roster and ns.Roster.HasLeft and ns.Roster:HasLeft(key) then
        return UI.Hex("muted") .. UI.MemberName(key) .. " (left)|r"
    end
    return text or UI.ColoredName(key)
end

function UI.NameItems(key)
    if type(key) ~= "string" or key == "" then return {} end
    local items = {}
    local m = ns.Roster and ns.Roster:Get(key)
    local st = ns.Ledger and ns.Ledger:State()
    if m and not m.left then
        items[#items + 1] = { "Go to profile", function() UI:ShowMember(key) end }
    elseif m or (st and st.pugs and st.pugs[key]) then
        items[#items + 1] = { "Show in pugs", function() UI:ShowPug(key) end }
    end
    if UI.OpenPlayerLoot and ns.Ledger and ns.Ledger.Loot then
        for _, item in ipairs(ns.Ledger:Loot()) do
            if item.to == key then
                items[#items + 1] = { "Loot history", function() UI:OpenPlayerLoot(key) end }
                break
            end
        end
    end
    if key ~= ns:PlayerKey() then
        local name = UI.MemberName(key)
        items[#items + 1] = { "Whisper", function() if ns.ChatFrame_SendTell then ns.ChatFrame_SendTell(name) end end }
        items[#items + 1] = { "Invite to group", function()
            if C_PartyInfo and C_PartyInfo.InviteUnit then C_PartyInfo.InviteUnit(name) end
        end }
    end
    return items
end

function UI:NameMenu(owner, key, extra)
    local items = { { UI.MemberName(key), nil, title = true } }
    for _, item in ipairs(extra or {}) do items[#items + 1] = item end
    for _, item in ipairs(UI.NameItems(key)) do items[#items + 1] = item end
    if #items > 1 then UI:Menu(owner, items) end
end

function UI.NameClick(frame, keyOf)
    UI.NameLinks(frame)
    frame:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    frame.ghostNameKey = keyOf
    if frame.ghostNameHooked then return end
    frame.ghostNameHooked = true
    local click = frame:GetScript("OnClick")
    frame:SetScript("OnClick", function(self, button, ...)
        local key = button == "RightButton" and self.ghostNameKey and self.ghostNameKey(self)
        if key then return UI:NameMenu(self, key) end
        if click then return click(self, button, ...) end
    end)
end

local function nameRowClick(self, button)
    if button == "RightButton" then
        if self.nameKey then UI:NameMenu(self, self.nameKey) end
        return
    end
    if self.click then self.click(self, button) end
end

function UI.NameRow(r, click, key, hasTip)
    UI.NameLinks(r)
    r.click, r.nameKey = click, key
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r:SetScript("OnClick", nameRowClick)
    r:EnableMouse(click ~= nil or key ~= nil or hasTip and true or false)
end

function UI.NameMouse(frame, keyOf)
    UI.NameLinks(frame)
    frame:EnableMouse(true)
    frame:HookScript("OnMouseUp", function(self, button)
        local key = button == "RightButton" and keyOf(self)
        if key then UI:NameMenu(self, key) end
    end)
end

function UI.NameLink(key, text)
    if not key then return text or "" end
    return "|Hghostname:" .. key .. "|h" .. (text or classText(key)) .. "|h"
end

function UI.TeamLink(id, text)
    if not id then return text or "" end
    return "|Hghostteam:" .. id .. "|h" .. text .. "|h"
end

function UI.EventLink(evId, text)
    if not evId then return text or "" end
    return "|Hghostevent:" .. evId .. "|h" .. text .. "|h"
end

function UI.ItemLink(id, text)
    if not id then return text or "" end
    text = text or ("Item " .. id)
    if not text:find("[", 1, true) then text = "[" .. text .. "]" end
    return "|Hitem:" .. id .. "|h" .. text .. "|h"
end

local function spellLink(id)
    if C_Spell and C_Spell.GetSpellLink then return C_Spell.GetSpellLink(id) end
    if GetSpellLink then return GetSpellLink(id) end
end

local function rectHas(region, x, y, textOnly)
    if type(region) ~= "table" or not region.GetRect or not region:IsShown() then return false end
    local l, b, w, h = region:GetRect()
    if not l then return false end
    if textOnly then
        local sw = math.min(region:GetStringWidth() or 0, w)
        local just = region.GetJustifyH and region:GetJustifyH()
        if just == "RIGHT" then l = l + w - sw elseif just == "CENTER" then l = l + (w - sw) / 2 end
        w = sw
    end
    return x >= l and x <= l + w and y >= b and y <= b + h
end

local function hoverZones(row)
    if row.ghostZones then return row.ghostZones end
    local zones = {}
    row.ghostZones = zones
    local on
    local function check(self)
        if not GetCursorPosition then return end
        local scale = self:GetEffectiveScale() or 1
        local x, y = GetCursorPosition()
        x, y = x / scale, y / scale
        local over
        for _, zone in ipairs(zones) do
            for _, part in ipairs(zone.parts) do
                if rectHas(part, x, y, part.GetStringWidth ~= nil) then
                    over = zone
                    break
                end
            end
            if over then break end
        end
        if over ~= on then
            on = over
            if over then over.show(self) else GameTooltip_Hide() end
        end
    end
    row:HookScript("OnEnter", function(self)
        on = nil
        self:SetScript("OnUpdate", check)
        check(self)
    end)
    row:HookScript("OnLeave", function(self)
        self:SetScript("OnUpdate", nil)
        if on then
            on = nil
            GameTooltip_Hide()
        end
    end)
    return zones
end

function UI.ItemHover(row, show, ...)
    local zones = hoverZones(row)
    zones[#zones + 1] = { show = show, parts = { ... } }
end

function UI.NameHover(row, show, ...)
    UI.ItemHover(row, show, ...)
end

function UI.LinkToChat(id)
    local shift = IsShiftKeyDown and IsShiftKeyDown()
    local ctrl = IsControlKeyDown and IsControlKeyDown()
    if not id or id == 0 or not (shift or ctrl) then return false end
    if id < 0 then
        if not shift then return false end
        local link = spellLink(-id)
        if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
        return true
    end
    local _, link = ns.GetItemInfo(id)
    if link then
        if HandleModifiedItemClick then HandleModifiedItemClick(link) end
    elseif C_Timer then
        C_Timer.After(0.2, function()
            local _, later = ns.GetItemInfo(id)
            if later and HandleModifiedItemClick then HandleModifiedItemClick(later) end
        end)
    end
    return true
end

function UI.PlayerTipLines(key)
    local L = ns.Ledger
    if not L or not key then return end
    local gold = NORMAL_FONT_COLOR or { r = 1, g = 0.82, b = 0 }
    local got, counted = L:Attendance(key)
    if counted > 0 then
        GameTooltip:AddDoubleLine("Attendance", math.floor(got / counted * 100 + 0.5) .. "% (" .. got .. " of " ..
            counted .. ")", gold.r, gold.g, gold.b, 1, 1, 1)
    end
    local names = {}
    for _, team in pairs(L:State().teams or {}) do
        local role = team.members and team.members[key]
        if role then
            names[#names + 1] = team.name .. ((role == "bench" or role == "reserve") and
                (UI.Hex("dim") .. " (" .. role .. ")|r") or "")
        end
    end
    table.sort(names)
    for i, name in ipairs(names) do
        local label = i > 1 and " " or (#names == 1 and "Team" or "Teams")
        GameTooltip:AddDoubleLine(label, name, gold.r, gold.g, gold.b, 1, 1, 1)
    end
end

function UI.NameTooltip(frame, key)
    local m = ns.Roster and ns.Roster:Get(key)
    if m and not m.left and UI.MemberTooltip then return UI.MemberTooltip(frame, m) end
    ns.TipOwner(frame)
    GameTooltip:AddLine(classText(key))
    local pug = ns.Ledger and ns.Ledger:State().pugs[key]
    if pug then
        local class = pug.class and UI.ClassText and UI.ClassText(pug.class) or nil
        local spec = pug.spec or pug.auto
        if spec and pug.class and UI.SpecText then class = UI.SpecText(pug.class, spec) end
        GameTooltip:AddLine("Pug", 1, 1, 1)
        if class then GameTooltip:AddLine(class, 1, 1, 1) end
        local runs = 0
        for _ in pairs(pug.runs or {}) do runs = runs + 1 end
        if runs > 0 then
            GameTooltip:AddLine(runs .. (runs == 1 and " run" or " runs") .. " with the guild", 1, 1, 1)
        end
        UI.PlayerTipLines(key)
        if pug.note and pug.note ~= "" then GameTooltip:AddLine(pug.note, 0.8, 0.8, 0.8, true) end
    elseif m then
        GameTooltip:AddLine("Left the guild", 0.6, 0.6, 0.6)
    else
        GameTooltip:AddLine("Not in the guild", 0.6, 0.6, 0.6)
    end
    GameTooltip:Show()
end

local function linkEnter(self, link)
    if type(link) ~= "string" then return end
    local key = link:match("^ghostname:(.+)$")
    if key then return UI.NameTooltip(self, key) end
    if link:match("^item:%d+") then
        ns.TipOwner(self)
        GameTooltip:SetHyperlink(link)
        GameTooltip:Show()
    end
end

local function linkLeave(self)
    local enter = self:GetScript("OnEnter")
    if enter and self:IsMouseOver() then return enter(self) end
    GameTooltip_Hide()
end

local function nameLinkClick(self, link, _, button)
    if type(link) ~= "string" then return end
    if link:match("^item:%d+") then
        if UI.LinkToChat(tonumber(link:match("^item:(%d+)"))) then return end
        local click = self:GetScript("OnClick")
        if click then return click(self, button) end
        return
    end
    local team = link:match("^ghostteam:(.+)$")
    if team then return UI:ShowTeam(team) end
    local evId = link:match("^ghostevent:(.+)$")
    if evId then
        local ev = UI.NightOf and UI.NightOf(evId)
        if ev then UI:OpenEvent(ev) end
        return
    end
    local key = link:match("^ghostname:(.+)$")
    if not key then return end
    if self.linkClick and self.linkClick(self, button, key) then return end
    if button ~= "RightButton" and self.click and self.nameKey == key then return self.click(self, button) end
    if button == "RightButton" then return UI:NameMenu(self, key) end
    local m = ns.Roster and ns.Roster:Get(key)
    if m and not m.left then
        UI:ShowMember(key)
    elseif m then
        UI:ShowPug(key)
    else
        UI:NameMenu(self, key)
    end
end

function UI.NameLinks(frame)
    if frame.ghostNameLinks or not frame.SetHyperlinksEnabled then return end
    frame.ghostNameLinks = true
    frame:SetHyperlinksEnabled(true)
    if frame.IsMouseEnabled and frame.EnableMouse and not frame:IsMouseEnabled() then frame:EnableMouse(true) end
    frame:SetScript("OnHyperlinkClick", nameLinkClick)
    frame:SetScript("OnHyperlinkEnter", linkEnter)
    frame:SetScript("OnHyperlinkLeave", linkLeave)
end
UI._nameLinkClick = nameLinkClick

UI.ICON_YES = "Interface\\RaidFrame\\ReadyCheck-Ready"
UI.ICON_NO = "Interface\\RaidFrame\\ReadyCheck-NotReady"
UI.ICON_WAIT = "Interface\\RaidFrame\\ReadyCheck-Waiting"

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

local DROP_ROW, DROP_MAX = 20, 12
local drop

local function dropClose()
    if not drop or not drop:IsShown() then return end
    drop:Hide()
    drop.catcher:Hide()
end
UI.CloseDropList = dropClose

local function dropPaint()
    local items = drop.items
    for i, row in ipairs(drop.rows) do
        local index = drop.offset + i
        local item = items[index]
        row:SetShown(item ~= nil and i <= drop.visible)
        if item then
            row.index = index
            row.label:SetText(item[2])
            local current = not item.title and drop.owner:IsPicked(item[1])
            if current or item.title then UI.Accent(row.label) else row.label:SetTextColor(1, 1, 1) end
            local ticks = drop.owner.multi and not item.title
            row.box:SetShown(ticks)
            row.tick:SetShown(ticks and current)
            row.label:SetPoint("LEFT", ticks and 24 or 6, 0)
            row.pick:SetShown(current)
            row.focus:SetShown(index == drop.focus and not item.title)
        end
    end
    drop.thumb:SetShown(#items > drop.visible)
    if #items > drop.visible then
        local track = drop.visible * DROP_ROW
        local size = math.max(12, track * drop.visible / #items)
        drop.thumb:SetHeight(size)
        drop.thumb:SetPoint("TOPRIGHT", -2, -2 - (track - size) * drop.offset / (#items - drop.visible))
    end
end

local function dropScroll(delta)
    local most = math.max(0, #drop.items - drop.visible)
    drop.offset = math.max(0, math.min(most, drop.offset - delta))
    dropPaint()
end

local function dropChoose(index)
    local item = drop.items[index]
    local owner = drop.owner
    if owner.multi then
        if not item or item.title then return end
        owner:Toggle(item[1])
        dropPaint()
        return
    end
    dropClose()
    if not item then return end
    owner:SetValue(item[1])
    if owner.onPick then owner.onPick(item[1]) end
end

local function dropFocus(index)
    drop.focus = math.max(1, math.min(#drop.items, index))
    if drop.focus <= drop.offset then
        drop.offset = drop.focus - 1
    elseif drop.focus > drop.offset + drop.visible then
        drop.offset = drop.focus - drop.visible
    end
    dropPaint()
end

local function dropRow(i)
    if drop.rows[i] then return drop.rows[i] end
    local row = CreateFrame("Button", nil, drop)
    row:SetHeight(DROP_ROW)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * DROP_ROW)
    row:SetPoint("RIGHT", -6, 0)
    row.pick = row:CreateTexture(nil, "BACKGROUND")
    row.pick:SetAllPoints()
    row.pick:SetColorTexture(1, 0.82, 0, 0.12)
    row.focus = row:CreateTexture(nil, "BORDER")
    row.focus:SetAllPoints()
    row.focus:SetColorTexture(1, 1, 1, 0.08)
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.1)
    row.box = row:CreateTexture(nil, "ARTWORK")
    row.box:SetSize(18, 18)
    row.box:SetPoint("LEFT", 3, 0)
    row.box:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
    row.tick = row:CreateTexture(nil, "OVERLAY")
    row.tick:SetAllPoints(row.box)
    row.tick:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    row.label = UI:Text(row, "GameFontHighlight")
    row.label:SetPoint("LEFT", 6, 0)
    row.label:SetPoint("RIGHT", -4, 0)
    row.label:SetJustifyH("LEFT")
    row.label:SetWordWrap(false)
    row:SetScript("OnClick", function(self) dropChoose(self.index) end)
    row:SetScript("OnEnter", function(self)
        drop.focus = self.index
        dropPaint()
    end)
    drop.rows[i] = row
    return row
end

local function dropBuild()
    drop = CreateFrame("Frame", nil, UIParent)
    drop:SetFrameStrata("FULLSCREEN_DIALOG")
    drop:SetClampedToScreen(true)
    drop:EnableMouse(true)
    drop:EnableMouseWheel(true)
    drop:Hide()
    local edge = drop:CreateTexture(nil, "BACKGROUND", nil, -8)
    edge:SetPoint("TOPLEFT", -1, 1)
    edge:SetPoint("BOTTOMRIGHT", 1, -1)
    edge:SetColorTexture(0.45, 0.36, 0.16, 1)
    local fill = drop:CreateTexture(nil, "BACKGROUND", nil, -7)
    fill:SetAllPoints()
    fill:SetColorTexture(0.06, 0.055, 0.05, 0.97)
    drop.thumb = drop:CreateTexture(nil, "ARTWORK")
    drop.thumb:SetWidth(3)
    drop.thumb:SetColorTexture(1, 0.82, 0, 0.5)
    drop.rows = {}
    drop:SetScript("OnMouseWheel", function(_, delta) dropScroll(delta) end)
    drop:EnableKeyboard(true)
    drop:SetScript("OnKeyDown", function(self, key)
        local handled = true
        if key == "ESCAPE" then
            dropClose()
        elseif key == "UP" then
            dropFocus((drop.focus or 1) - 1)
        elseif key == "DOWN" then
            dropFocus((drop.focus or 0) + 1)
        elseif key == "ENTER" or key == "SPACE" then
            dropChoose(drop.focus)
        elseif key == "PAGEUP" then
            dropFocus((drop.focus or 1) - drop.visible)
        elseif key == "PAGEDOWN" then
            dropFocus((drop.focus or 0) + drop.visible)
        else
            handled = false
        end
        if self.SetPropagateKeyboardInput then self:SetPropagateKeyboardInput(not handled) end
    end)
    drop:SetScript("OnHide", function() if drop.catcher then drop.catcher:Hide() end end)
    drop.catcher = CreateFrame("Button", nil, UIParent)
    drop.catcher:SetFrameStrata("FULLSCREEN_DIALOG")
    drop.catcher:SetAllPoints(UIParent)
    drop.catcher:RegisterForClicks("AnyDown")
    drop.catcher:SetScript("OnClick", dropClose)
    drop.catcher:Hide()
end

local function dropOpen(owner)
    if not drop then dropBuild() end
    if drop:IsShown() and drop.owner == owner then return dropClose() end
    drop.owner = owner
    drop.items = owner.choices()
    drop.visible = math.min(owner.tall or DROP_MAX, #drop.items)
    for i = 1, drop.visible do dropRow(i) end
    drop.focus = nil
    drop.offset = 0
    for i, item in ipairs(drop.items) do
        if not owner.multi and item[1] == owner.value then drop.focus = i end
    end
    if drop.focus and drop.focus > drop.visible then
        drop.offset = math.min(drop.focus - 1, #drop.items - drop.visible)
    end
    local scale = (owner:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
    drop:SetScale(scale)
    drop:ClearAllPoints()
    drop:SetPoint("TOPLEFT", owner, "BOTTOMLEFT", 0, -1)
    local width = owner:GetWidth() or 100
    for _, item in ipairs(drop.items) do
        drop.rows[1].label:SetText(item[2])
        width = math.max(width, (drop.rows[1].label:GetStringWidth() or 0) + (owner.multi and 44 or 22))
    end
    drop:SetSize(width, math.max(1, drop.visible) * DROP_ROW)
    drop.catcher:SetFrameLevel(math.max(0, (owner:GetFrameLevel() or 1) + 50))
    drop:SetFrameLevel(drop.catcher:GetFrameLevel() + 5)
    drop.catcher:Show()
    drop:Show()
    dropPaint()
end

function UI:Dropdown(parent, width, choices, onPick)
    if type(choices) == "table" then
        local list = choices
        choices = function() return list end
    end
    local d = CreateFrame("Button", nil, parent)
    d:SetSize(width or 160, 22)
    UI.Field(d)
    d.choices, d.onPick = choices, onPick
    d.text = UI:Text(d, "GameFontHighlight")
    d.text:SetPoint("LEFT", 6, 0)
    d.text:SetPoint("RIGHT", -20, 0)
    d.text:SetWordWrap(false)
    local arrow = d:CreateTexture(nil, "ARTWORK")
    arrow:SetSize(12, 12)
    arrow:SetPoint("RIGHT", -5, 0)
    arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
    arrow:SetRotation(-math.pi / 2)
    d:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight2", "ADD")
    function d:IsPicked(value) return value == self.value end
    function d:SetValue(value)
        self.value = value
        for _, c in ipairs(choices()) do
            if c[1] == value then self.text:SetText(c[2]) end
        end
    end
    d:SetScript("OnClick", function(self) dropOpen(self) end)
    d:HookScript("OnHide", function(self) if drop and drop.owner == self then dropClose() end end)
    return d
end

function UI:MultiDropdown(parent, width, choices, any, onPick)
    local list = { { false, any } }
    for _, c in ipairs(choices) do list[#list + 1] = c end
    local d = UI:Dropdown(parent, width, list, onPick)
    d.multi, d.tall, d.picks = true, #list, {}
    function d:Names()
        local out = {}
        for _, c in ipairs(list) do
            if c[1] and self.picks[c[1]] then out[#out + 1] = c[2] end
        end
        return out
    end
    function d:IsPicked(value)
        if not value then return next(self.picks) == nil end
        return self.picks[value] == true
    end
    function d:SetPicks(picks)
        self.picks = {}
        for key in pairs(picks or {}) do self.picks[key] = true end
        local names = self:Names()
        self.text:SetText(#names == 0 and any or #names == 1 and names[1] or (#names .. " picked"))
    end
    function d:Toggle(value)
        local picks = value and self.picks or {}
        if value then picks[value] = not picks[value] or nil end
        self:SetPicks(picks)
        if self.onPick then self.onPick(self.picks) end
    end
    d:SetPicks()
    return d
end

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
        self.title:SetText(UI.MONTHS[self.month] .. " " .. self.year)
        for i = 1, 7 do self.heads[i]:SetText(UI.WEEKDAYS_SHORT[UI.WeekdayAt(i)]:sub(1, 2)) end
        local first = L._days(self.year, self.month, 1)
        local back = UI.WeekColumn(L._weekday(first))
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

local Panel = {}
local ROW, HEAD = 26, 23

local function isField(c)
    if type(c) ~= "table" or not c.GetObjectType then return false end
    if c.ghostNumber or c.quiet then return false end
    return c.ghostField ~= nil or c.kind ~= nil
end

local function sizeField(panel, c)
    if panel.fieldWidth and isField(c) then
        c.minWidth = panel.fieldWidth
        c:SetWidth(panel.fieldWidth)
    end
end

function Panel:SetFieldWidth(w)
    self.fieldWidth = w
    for _, row in ipairs(self.rows) do
        if row.control then sizeField(self, row.control) end
    end
end

function Panel:AddRow(label, control, tip)
    local row = CreateFrame("Frame", nil, self)
    row:SetHeight(ROW)
    row:SetPoint("TOPLEFT", 1, -self.used)
    row:SetPoint("RIGHT", -1, 0)
    if #self.rows % 2 == 1 then
        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        UI.Shade(stripe, "band")
    end
    row.label = UI:Text(row, "GameFontNormal", label)
    row.label:SetPoint("LEFT", 9, 0)
    row.label:SetWordWrap(false)
    row.control = control
    UI.NameLinks(row)
    if control then
        control:SetParent(row)
        control:ClearAllPoints()
        local text = control.IsObjectType and control:IsObjectType("FontString")
        if self.fieldWidth then
            local wide
            if text then
                wide = ((control.GetUnboundedStringWidth and control:GetUnboundedStringWidth()
                    or control:GetStringWidth() or 0) + 6) > self.fieldWidth
            else
                wide = not isField(control) and (control:GetWidth() or 0) > self.fieldWidth
            end
            if wide and text then
                control:SetPoint("LEFT", row.label, "RIGHT", 20, 0)
            elseif wide then
                control:SetPoint("RIGHT", -9, 0)
            else
                control:SetPoint("LEFT", row, "RIGHT", -(9 + self.fieldWidth) + (text and 6 or 0), 0)
            end
            if text then
                control:SetPoint("RIGHT", -9, 0)
                control:SetJustifyH("LEFT")
                control:SetWordWrap(false)
            end
        else
            control:SetPoint("RIGHT", -9, 0)
            if text then
                control:SetJustifyH("RIGHT")
                control:SetWordWrap(false)
                control:SetPoint("LEFT", row.label, "RIGHT", 12, 0)
            end
        end
        sizeField(self, control)
    end
    if tip then
        row:EnableMouse(true)
        row:SetScript("OnEnter", function(self)
            ns.TipOwner(self)
            GameTooltip:SetText(label, 1, 1, 1)
            GameTooltip:AddLine(tip, 1, 0.82, 0, true)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
    end
    self.rows[#self.rows + 1] = row
    self.used = self.used + ROW
    self:SetHeight(self.used + 4)
    return row
end

function Panel:NeededWidth()
    if self.frames and #self.frames > 0 then return nil end
    local need = (self.title:GetStringWidth() or 0) + 16
    for _, row in ipairs(self.rows) do
        local c = row.control
        local cw = 0
        if c then
            if c:IsObjectType("FontString") then
                cw = c.GetUnboundedStringWidth and c:GetUnboundedStringWidth() or c:GetStringWidth()
            else
                cw = c:GetWidth()
            end
            if self.fieldWidth and cw and cw > 0 then
                cw = math.max(cw + (c:IsObjectType("FontString") and 6 or 0), self.fieldWidth)
            end
            if not cw or cw <= 0 then return nil end
        end
        need = math.max(need, 10 + (row.label:GetStringWidth() or 0) + 20 + cw + 10)
    end
    return math.ceil(need)
end

function Panel:AddFrame(frame, height)
    self.frames = self.frames or {}
    self.frames[#self.frames + 1] = frame
    frame:SetParent(self)
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", 1, -self.used)
    frame:SetPoint("RIGHT", -1, 0)
    frame:SetHeight(height)
    self.used = self.used + height
    self:SetHeight(self.used + 4)
    return frame
end

function Panel:AddNote(text)
    local f = CreateFrame("Frame")
    f.text = UI:Text(f, "GameFontDisableSmall", text)
    f.text:SetPoint("LEFT", 9, 0)
    f.text:SetPoint("RIGHT", -9, 0)
    f.text:SetWordWrap(false)
    return self:AddFrame(f, 22)
end

function Panel:Stretch(height)
    self:SetHeight(math.max(self.used + 4, math.floor(height)))
end

function Panel:Reset()
    for _, row in ipairs(self.rows) do row:Hide() end
    for _, f in ipairs(self.frames or {}) do f:Hide() end
    self.frames = {}
    self.rows, self.used = {}, HEAD
    self:SetHeight(HEAD + 4)
end

function UI.Gradient(tex, dir, r1, g1, b1, a1, r2, g2, b2, a2)
    tex:SetColorTexture(1, 1, 1, 1)
    if CreateColor and tex.SetGradient then
        tex:SetGradient(dir, CreateColor(r1, g1, b1, a1), CreateColor(r2, g2, b2, a2))
    else
        tex:SetColorTexture(r1, g1, b1, a1)
    end
end

local function cropArt(tex)
    local r = tex.artRegion
    local w, h = tex:GetWidth(), tex:GetHeight()
    if not r or not w or not h or w <= 0 or h <= 0 then return end
    local left, right, top, bottom, have = r[1], r[2], r[3], r[4], r[5]
    local want = w / h
    if want >= have then
        local full = bottom - top
        local span = full * have / want
        top = top + (full - span) * tex.artFocus
        tex:SetTexCoord(left, right, top, top + span)
    else
        local full = right - left
        local span = full * want / have
        left = left + (full - span) / 2
        tex:SetTexCoord(left, left + span, top, bottom)
    end
end

function UI.ArtFade(tex)
    UI.Gradient(tex, "HORIZONTAL", 0, 0, 0, 0.9, 0, 0, 0, 0.2)
end

function UI.ArtMelt(tex, most)
    if CreateColor and tex.SetGradient then
        tex:SetGradient("HORIZONTAL", CreateColor(1, 1, 1, 0), CreateColor(1, 1, 1, most))
    end
end

function UI.CoverArt(tex, art, region, focus)
    tex.artRegion, tex.artFocus = region, focus or 0.5
    if not tex.artHooked then
        tex.artHooked = true
        local owner = tex:GetParent()
        if owner and owner.HookScript then
            owner:HookScript("OnSizeChanged", function()
                if tex:IsShown() then cropArt(tex) end
            end)
        end
    end
    if not art or tex:SetTexture(art) == false then
        tex:Hide()
        return false
    end
    cropArt(tex)
    tex:Show()
    return true
end

function UI:SectionBar(parent, title, foldKey, onFold)
    local bar = CreateFrame("Button", nil, parent)
    bar:SetHeight(22)
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    UI.Paint(bg, "bar")
    bar.bg, bar.rules = bg, {}
    for _, point in ipairs({ "TOP", "BOTTOM" }) do
        local rule = bar:CreateTexture(nil, "BORDER")
        bar.rules[#bar.rules + 1] = rule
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

function UI.MainBar(bar)
    bar.title:SetFontObject(UI.Font("GameFontNormalSection"))
    UI.Accent(bar.title)
    return bar
end

function UI.SubBar(bar)
    bar.bg:Hide()
    for _, rule in ipairs(bar.rules) do rule:Hide() end
    local line = bar:CreateTexture(nil, "BORDER")
    line:SetPoint("BOTTOMLEFT")
    line:SetPoint("BOTTOMRIGHT")
    line:SetHeight(1)
    UI.Shade(line, "rule")
    bar.title:SetFontObject(UI.Font("GameFontHighlight"))
    UI.PlainText(bar.title, "body")
    return bar
end

function UI:Panel(parent, title, width)
    local p = CreateFrame("Frame", nil, parent)
    for k, v in pairs(Panel) do p[k] = v end
    p:SetWidth(width or 460)
    UI.Card(p)
    UI.Parchment(p, 0.1)
    local head = p:CreateTexture(nil, "BORDER")
    head:SetPoint("TOPLEFT", 1, -1)
    head:SetPoint("TOPRIGHT", -1, -1)
    head:SetHeight(HEAD - 2)
    UI.Paint(head, "bar")
    local rule = p:CreateTexture(nil, "BORDER", nil, 1)
    rule:SetPoint("TOPLEFT", head, "BOTTOMLEFT")
    rule:SetPoint("TOPRIGHT", head, "BOTTOMRIGHT")
    rule:SetHeight(1)
    rule:SetColorTexture(0, 0, 0, 1)
    p.head = head
    p.title = UI:Text(p, "GameFontNormal", title)
    UI.Accent(p.title)
    p.title:SetPoint("LEFT", head, "LEFT", 8, 0)
    p.rows, p.used = {}, HEAD
    p:SetHeight(HEAD + 4)
    return p
end

function UI:EmptyState(parent)
    local e = CreateFrame("Frame", nil, parent)
    e:SetSize(340, 80)
    e.title = UI:Text(e, "GameFontNormalLarge")
    e.title:SetPoint("TOP")
    e.title:SetWidth(340)
    e.title:SetJustifyH("CENTER")
    UI.PlainText(e.title, "body")
    e.text = UI:Text(e, "GameFontHighlight")
    e.text:SetPoint("TOP", e.title, "BOTTOM", 0, -6)
    e.text:SetWidth(340)
    e.text:SetJustifyH("CENTER")
    e.text:SetWordWrap(true)
    UI.Tint(e.text, "dim")
    e.button = UI:Button(e, "", 110, function() if e.action then e.action() end end)
    e.button:SetHeight(20)
    e.button:SetPoint("BOTTOM")
    e:Hide()
    function e:Say(title, text, label, action)
        self:SetShown(title ~= nil)
        if not title then return end
        self.title:SetText(title)
        self.text:SetText(text or "")
        self.action = action
        self.button:SetShown(label ~= nil)
        if label then
            self.button:SetText(label)
            UI.FitButton(self.button)
            self.button:SetHeight(20)
        end
        local h = (self.title:GetStringHeight() or 16) + (text and 6 + (self.text:GetStringHeight() or 14) or 0)
        self:SetHeight(h + (label and 32 or 0))
    end
    return e
end

function UI.PanelButton(panel, text, onClick)
    local b = UI:FlatButton(panel, text, 60, onClick)
    b:SetHeight(18)
    b:SetPoint("RIGHT", panel.head, "RIGHT", -3, 0)
    return b
end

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

function UI.Parchment(f, alpha, path)
    local tex = f:CreateTexture(nil, "BACKGROUND", nil, -6)
    tex:SetPoint("TOPLEFT", 1, -1)
    tex:SetPoint("BOTTOMRIGHT", -1, 1)
    tex:SetTexture(path or "Interface\\AddOns\\GHOST\\Media\\Parchment", "REPEAT", "REPEAT")
    if tex.SetHorizTile then
        tex:SetHorizTile(true)
        tex:SetVertTile(true)
    end
    tex:SetVertexColor(1, 0.86, 0.62)
    tex:SetAlpha(alpha or 0.16)
    f.parchment = tex
    return tex
end

function UI.WeekStart()
    local char = ns.char
    if not char then return 3 end
    return char.weekStart or (char.weekMon and 2) or 3
end

function UI.WeekColumn(weekday) return (weekday - UI.WeekStart()) % 7 end

function UI.WeekdayAt(column) return (UI.WeekStart() + column - 2) % 7 + 1 end

function UI:Segment(parent, width, choices, onPick)
    local seg = CreateFrame("Frame", nil, parent)
    seg:SetSize(width, 24)
    seg.buttons = {}
    local well = seg:CreateTexture(nil, "BACKGROUND")
    well:SetAllPoints()
    well:SetColorTexture(0, 0, 0, 0.4)
    well:Hide()
    seg.well = well
    local w = (width - 4 - (#choices - 1) * 2) / #choices
    for i, c in ipairs(choices) do
        local b = UI:FlatButton(seg, c[2], w, function() onPick(c[1]) end)
        UI.ButtonStyle(b, nil)
        b:SetHeight(20)
        b.value = c[1]
        seg.buttons[i] = b
    end
    function seg:Place()
        local pad, gap = self.pad or 2, self.gap or 2
        local x = pad
        for _, b in ipairs(self.buttons) do
            b:ClearAllPoints()
            b:SetPoint("LEFT", x, 0)
            x = x + b:GetWidth() + gap
        end
        local fit = x - gap + pad
        self:SetWidth(self.pad and fit or math.max(width, fit))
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

local SHADES = { stripe = { 1, 1, 1, 0.04 }, band = { 1, 0.95, 0.85, 0.09 },
    hover = { 1, 0.9, 0.65, 0.13 }, selected = { 1, 0.82, 0, 0.12 },
    well = { 0, 0, 0, 0.3 }, rule = { 0.45, 0.36, 0.16, 0.8 }, edge = { 1, 0.82, 0, 0.9 },
    trim = { 0.62, 0.48, 0.2, 1 }, pin = { 0.85, 0.65, 0.2, 0.9 }, cloth = { 0.14, 0.14, 0.14, 1 },
    seam = { 0, 0, 0, 1 }, lit = { 1, 1, 1, 0.05 } }
function UI.Shade(tex, kind)
    local c = SHADES[kind] or SHADES.stripe
    tex:SetColorTexture(c[1], c[2], c[3], c[4])
    if kind == "stripe" or kind == "hover" then UI.RowFill(tex) end
end

function UI.Warm(tex, from, to)
    UI.Gradient(tex, "HORIZONTAL", 0.46, 0.33, 0.11, from, 0.46, 0.33, 0.11, to)
end

function UI.Fade(tex, dir, from, to)
    UI.Gradient(tex, dir, 0, 0, 0, from, 0, 0, 0, to)
end

function UI.RowFill(tex)
    local row = tex:GetParent()
    local list = row and row:GetParent()
    local room = list and list.barGutter
    if not room then return end
    tex:ClearAllPoints()
    tex:SetPoint("TOPLEFT")
    tex:SetPoint("BOTTOMRIGHT", room, 0)
end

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

function UI.BarTrack(bar, from, x1, y1, to, x2, y2)
    local t = bar.ghostTrack
    if not t then
        t = bar:CreateTexture(nil, "BACKGROUND", nil, -8)
        t:SetColorTexture(0.16, 0.13, 0.09, 0.55)
        local edge = bar:CreateTexture(nil, "BACKGROUND", nil, -7)
        edge:SetColorTexture(0.45, 0.36, 0.16, 0.5)
        edge:SetWidth(1)
        edge:SetPoint("TOPLEFT", t)
        edge:SetPoint("BOTTOMLEFT", t)
        bar.ghostTrack = t
    end
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", from, from == bar and "TOPLEFT" or "TOPRIGHT", x1, y1)
    t:SetPoint("BOTTOMRIGHT", to, "BOTTOMRIGHT", x2, y2)
    return t
end

function UI.AutoBar(scroll)
    scroll.scrollBarHideable = true
    if type(scroll.ScrollBar) == "table" then
        local bar = scroll.ScrollBar
        UI.BarTrack(bar, bar, -4, 16, bar, 4, -16)
    end
    local function update(self)
        local bar = self.ScrollBar
        if type(bar) ~= "table" then return end
        local child = self:GetScrollChild()
        local over = child ~= nil and (child:GetHeight() or 0) > (self:GetHeight() or 0) + 0.5
        bar:SetShown(over)
        if not over then self:SetVerticalScroll(0) end
        if self.barRoom then self:SetPoint("BOTTOMRIGHT", over and -self.barRoom or 0, self.barRoomY or 0) end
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

function UI.UnderBar(scroll, room, fixed)
    scroll.underBar, scroll.underBarFixed = room, fixed
    scroll:GetScrollChild().barGutter = room
    local bar = scroll.ScrollBar
    if type(bar) == "table" then
        local x = math.max(0, math.min(6, room - 16)) - room
        bar:ClearAllPoints()
        bar:SetPoint("TOPLEFT", scroll, "TOPRIGHT", x, -16)
        bar:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", x, 16)
        bar:SetFrameLevel((scroll:GetFrameLevel() or 0) + 10)
        UI.BarTrack(bar, scroll, -room, 0, scroll, 0, 0)
    end
    scroll:UpdateBar()
end

function UI.ListBar(box, bar, extent)
    UI.BarTrack(bar, bar, -6, 0, box, 0, 0)
    local function update()
        local over
        if box.HasScrollableExtent then over = box:HasScrollableExtent() end
        if over == nil then over = (box.ghostCount or 0) * extent > (box:GetHeight() or 0) + 0.5 end
        bar:SetShown(over and true or false)
    end
    box:HookScript("OnSizeChanged", update)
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

UI.PROFESSION_ICONS = {
    Alchemy = "Trade_Alchemy", Blacksmithing = "Trade_BlackSmithing", Enchanting = "Trade_Engraving",
    Engineering = "Trade_Engineering", Herbalism = "Spell_Nature_NatureTouchGrow",
    Leatherworking = "INV_Misc_ArmorKit_17", Mining = "Trade_Mining", Skinning = "INV_Misc_Pelt_Wolf_01",
    Tailoring = "Trade_Tailoring", Cooking = "INV_Misc_Food_15", ["First Aid"] = "Spell_Holy_SealOfSacrifice",
    Fishing = "Trade_Fishing", Poisons = "Trade_BrewPoison",
}

function UI:ProfessionPicker(parent, profs, onPick)
    local seg = CreateFrame("Frame", nil, parent)
    seg:SetHeight(24)
    seg.buttons = {}
    local all = UI:FlatButton(seg, "All", 40, function() onPick("") end)
    all:SetHeight(20)
    all.value = ""
    seg.buttons[1] = all
    for _, prof in ipairs(profs) do
        local b = UI:FlatButton(seg, "", 22, function() onPick(prof) end)
        b:SetSize(22, 20)
        b.value = prof
        b.icon = b:CreateTexture(nil, "ARTWORK")
        b.icon:SetPoint("TOPLEFT", 2, -2)
        b.icon:SetPoint("BOTTOMRIGHT", -2, 2)
        b.icon:SetTexture("Interface\\Icons\\" .. (UI.PROFESSION_ICONS[prof] or "INV_Misc_QuestionMark"))
        b.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        local setOn = b.SetOn
        function b:SetOn(on)
            setOn(self, on)
            local bright = on or self.lit
            self.icon:SetDesaturated(not bright)
            self.icon:SetAlpha(on and 1 or (self.lit and 0.85 or 0.45))
        end
        b:SetOn(false)
        b:SetScript("OnEnter", function(self)
            self.icon:SetAlpha(1)
            ns.TipOwner(self)
            GameTooltip:SetText(prof)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function(self)
            GameTooltip_Hide()
            self:SetOn(self.on)
        end)
        seg.buttons[#seg.buttons + 1] = b
    end
    function seg:Place()
        local x = 2
        for _, b in ipairs(self.buttons) do
            b:ClearAllPoints()
            b:SetPoint("LEFT", x, 0)
            x = x + b:GetWidth() + 2
        end
        self:SetWidth(x)
    end
    seg:Place()
    seg.ghostPlace = seg.Place
    function seg:SetSelected(value)
        for _, b in ipairs(self.buttons) do b:SetOn(b.value == value) end
    end
    function seg:SetLit(lit)
        for _, b in ipairs(self.buttons) do
            if b.icon then
                b.lit = lit[b.value] and true or false
                b:SetOn(b.on)
            end
        end
    end
    return seg
end

function UI.SetWaypoint(point)
    if not point then return end
    if InCombatLockdown and InCombatLockdown() then
        ns:Print("Waypoints wait until combat ends")
        return
    end
    local set = false
    if C_Map and C_Map.CanSetUserWaypointOnMap and C_Map.SetUserWaypoint and UiMapPoint then
        local ok, can = pcall(C_Map.CanSetUserWaypointOnMap, point.map)
        if ok and can then
            set = pcall(C_Map.SetUserWaypoint, UiMapPoint.CreateFromCoordinates(point.map, point.x, point.y))
            if set and C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
                pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true)
            end
        end
    end
    if TomTom and TomTom.AddWaypoint then
        local ok = pcall(TomTom.AddWaypoint, TomTom, point.map, point.x, point.y,
            { title = point.title, from = "GHOST" })
        set = set or ok
    end
    if set then
        ns:Print("Map waypoint set on " .. (point.title or "the map"))
    else
        ns:Print("No waypoint on that map")
    end
    UI.ShowOnMap(point)
end

function UI.ShowOnMap(point)
    if not point or (InCombatLockdown and InCombatLockdown()) then return end
    local map = WorldMapFrame
    if C_Map and C_Map.OpenWorldMap then
        pcall(C_Map.OpenWorldMap, point.map)
    elseif ToggleWorldMap and not (map and map:IsShown()) then
        pcall(ToggleWorldMap)
    end
    local api = OpenMapAPI
    if not (api and api.WorldFromMap and api.ShowWorld and api.Showing and C_Timer) then return end
    C_Timer.After(0.1, function()
        if api.Showing() ~= "stitched" then return end
        local ok, u, v = pcall(api.WorldFromMap, point.map, point.x, point.y)
        if ok and u and v then pcall(api.ShowWorld, u, v) end
    end)
end

function UI.ProfessionText(name, skill)
    local icon = UI.PROFESSION_ICONS[name] or "INV_Misc_QuestionMark"
    return "|TInterface\\Icons\\" .. icon .. ":14:14:0:0|t " .. tostring(name) .. (skill and (" " .. skill) or "")
end

UI.CLASS_ROLES = {
    WARRIOR = { "tank", "melee" }, PALADIN = { "healer", "tank", "melee" },
    DRUID = { "healer", "tank", "melee", "ranged" }, PRIEST = { "healer", "ranged" },
    SHAMAN = { "healer", "melee", "ranged" }, HUNTER = { "ranged" }, ROGUE = { "melee" }, MAGE = { "ranged" },
    WARLOCK = { "ranged" },
}
UI.ALL_ROLES = { "tank", "healer", "melee", "ranged" }
UI.ROLE_TEXT = { tank = "Tank", healer = "Healer", melee = "Melee", ranged = "Ranged", damage = "DPS" }
UI.ROLE_PLURAL = { tank = "Tanks", healer = "Healers", melee = "Melee", ranged = "Ranged", damage = "DPS" }
UI.ROLE_FIELD = { tank = "tanks", healer = "healers", melee = "melee", ranged = "ranged", damage = "damage" }
local ROLE_ATLAS = { tank = "TANK", healer = "HEALER", damage = "DAMAGER" }
local ROLE_ICON = { melee = "Interface\\Icons\\INV_Sword_04", ranged = "Interface\\Icons\\INV_Weapon_Bow_07" }

function UI.MainRole(key)
    local roles = UI.RoleOf(key)
    local m = ns.Roster and ns.Roster:Get(key)
    return roles and roles.main and ns.Ledger._role(roles.main, m and m.class) or nil
end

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

UI.CLASS_SPECS = ns.Ledger.CLASS_SPECS
UI.CLASS_ORDER = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
local CLASS_TEXTURE = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"
UI.CLASS_TEXTURE = CLASS_TEXTURE
local CLASS_COORDS = {
    WARRIOR = { 0, 0.25, 0, 0.25 }, MAGE = { 0.25, 0.49609375, 0, 0.25 }, ROGUE = { 0.49609375, 0.7421875, 0, 0.25 },
    DRUID = { 0.7421875, 0.98828125, 0, 0.25 }, HUNTER = { 0, 0.25, 0.25, 0.5 },
    SHAMAN = { 0.25, 0.49609375, 0.25, 0.5 }, PRIEST = { 0.49609375, 0.7421875, 0.25, 0.5 },
    WARLOCK = { 0.7421875, 0.98828125, 0.25, 0.5 }, PALADIN = { 0, 0.25, 0.5, 0.75 },
}
local SPEC_ICONS = {
    WARRIOR = { Arms = "Ability_Warrior_SavageBlow", Fury = "Ability_Warrior_InnerRage",
        Protection = "INV_Shield_06" },
    PALADIN = { Holy = "Spell_Holy_HolyBolt", Protection = "Spell_Holy_DevotionAura",
        Retribution = "Spell_Holy_AuraOfLight" },
    HUNTER = { ["Beast Mastery"] = "Ability_Hunter_BeastTaming", Marksmanship = "Ability_Marksmanship",
        Survival = "Ability_Hunter_SwiftStrike" },
    ROGUE = { Assassination = "Ability_Rogue_Eviscerate", Combat = "Ability_BackStab", Subtlety = "Ability_Stealth" },
    PRIEST = { Discipline = "Spell_Holy_WordFortitude", Holy = "Spell_Holy_HolyBolt",
        Shadow = "Spell_Shadow_ShadowWordPain" },
    SHAMAN = { Elemental = "Spell_Nature_Lightning", Enhancement = "Spell_Nature_LightningShield",
        Restoration = "Spell_Nature_MagicImmunity" },
    MAGE = { Arcane = "Spell_Holy_MagicalSentry", Fire = "Spell_Fire_FireBolt02", Frost = "Spell_Frost_FrostBolt02" },
    WARLOCK = { Affliction = "Spell_Shadow_DeathCoil", Demonology = "Spell_Shadow_Metamorphosis",
        Destruction = "Spell_Shadow_RainOfFire" },
    DRUID = { Balance = "Spell_Nature_StarFall", Feral = "Ability_Racial_BearForm",
        Restoration = "Spell_Nature_HealingTouch" },
}

function UI.ClassName(class)
    if not class then return "" end
    return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]) or
        (class:sub(1, 1) .. class:sub(2):lower())
end

function UI.ClassCoords(class)
    return class and (CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[class] or CLASS_COORDS[class]) or nil
end

function UI.ClassIcon(class, size)
    local c = UI.ClassCoords(class)
    if not c then return "" end
    size = size or 14
    local function px(v) return math.floor(v * 256 + 0.5) end
    return string.format("|T%s:%d:%d:0:0:256:256:%d:%d:%d:%d|t", CLASS_TEXTURE, size, size,
        px(c[1]) + 3, px(c[2]) - 3, px(c[3]) + 3, px(c[4]) - 3)
end

function UI.ClassText(class, size)
    if not class then return "" end
    return UI.ClassIcon(class, size) .. " " .. UI.ClassName(class)
end

function UI.SpecTexture(class, spec)
    local icon = class and spec and SPEC_ICONS[class] and SPEC_ICONS[class][spec]
    return icon and ("Interface\\Icons\\" .. icon) or nil
end

function UI.SpecIcon(class, spec, size)
    local tex = UI.SpecTexture(class, spec)
    if not tex then return "" end
    size = size or 14
    return string.format("|T%s:%d:%d:0:0:64:64:5:59:5:59|t", tex, size, size)
end

function UI.SpecText(class, spec, size)
    if not spec then return "" end
    local icon = UI.SpecIcon(class, spec, size)
    return icon ~= "" and (icon .. " " .. spec) or spec
end

function UI.SpecOf(key)
    local roles = UI.RoleOf(key)
    if not roles then return nil end
    if roles.spec then return roles.spec, false end
    if roles.auto then return roles.auto, true end
    return nil
end

function UI.SpecMenu(class, current, detected, pick)
    local items = {}
    for _, spec in ipairs(UI.CLASS_SPECS[class or ""] or {}) do
        local label = UI.SpecText(class, spec)
        if spec == detected then label = label .. " " .. UI.Hex("muted") .. "(detected)|r" end
        items[#items + 1] = { label, function() pick(spec) end, checked = current == spec }
    end
    if current and #items > 0 then
        items[#items + 1] = { detected and ("Use detected (" .. detected .. ")") or "Use detected", function()
            pick(ns.Ledger.DETECTED)
        end }
    end
    return items
end

function UI.SpecMenuItems(key, class, write)
    local roles = UI.RoleOf(key) or {}
    return UI.SpecMenu(class, roles.spec, roles.auto, function(spec)
        write("spec.set", { m = key, spec = spec })
        local role = not roles.main and ns.Ledger.SpecRole(class, spec)
        if role then write("role.set", { m = key, main = role }) end
    end)
end

local columns = {}

local function store(name)
    ns.char = ns.char or {}
    ns.char[name] = ns.char[name] or {}
    return ns.char[name]
end

local GRIP_DOTS, GRIP_STEP = 5, 4

local function screenPixel(region)
    local h = GetPhysicalScreenSize and select(2, GetPhysicalScreenSize())
    local scale = region.GetEffectiveScale and region:GetEffectiveScale()
    if type(h) ~= "number" or h <= 0 or type(scale) ~= "number" or scale <= 0 then return nil end
    return 768 / h / scale
end
UI.ScreenPixel = screenPixel

local function gripDots(grip, axis, shift)
    local dots = {}
    shift = shift or 0
    for i = 1, GRIP_DOTS do
        dots[i] = grip:CreateTexture(nil, "OVERLAY")
    end
    local function place()
        local px = screenPixel(grip)
        local size, step, base = 2, GRIP_STEP, shift
        if px then
            size = 2 * px
            step = math.max(2, math.floor(GRIP_STEP / px + 0.5)) * px
            base = math.floor(shift / px + 0.5) * px
        end
        for i, d in ipairs(dots) do
            d:SetSize(size, size)
            d:ClearAllPoints()
            local off = (i - (GRIP_DOTS + 1) / 2) * step + base
            if axis == "y" then d:SetPoint("CENTER", off, 0) else d:SetPoint("CENTER", 0, off) end
        end
    end
    place()
    if grip.HookScript then grip:HookScript("OnShow", place) end
    local function lit(on)
        for _, d in ipairs(dots) do
            if on then d:SetColorTexture(1, 0.82, 0, 1) else d:SetColorTexture(0.85, 0.75, 0.55, 0.7) end
        end
    end
    lit(false)
    return lit
end
UI.GripDots = gripDots

local function spansWidth(region)
    if not region.GetNumPoints then return false end
    local left, right = false, false
    for i = 1, region:GetNumPoints() or 0 do
        local point = region:GetPoint(i)
        if type(point) == "string" then
            if point:find("LEFT") then left = true end
            if point:find("RIGHT") then right = true end
        end
    end
    return left and right
end

local function textWidth(fs)
    if fs.GetUnboundedStringWidth then return fs:GetUnboundedStringWidth() or 0 end
    return fs:GetStringWidth() or 0
end

function UI.FitWidth(frame)
    local width = frame:GetWidth()
    if not width or width <= 0 then return nil end
    local slack
    local function note(s) if not slack or s < slack then slack = s end end
    local function visit(f)
        for _, r in ipairs({ f:GetRegions() }) do
            if type(r) == "table" and r.GetStringWidth and r:IsShown() and (r:GetText() or "") ~= "" and r.CanWordWrap
                and not r:CanWordWrap() and spansWidth(r) then
                note((r:GetWidth() or 0) - textWidth(r))
            end
        end
        for _, child in ipairs({ f:GetChildren() }) do
            if type(child) == "table" and child:IsShown() then
                local fs = child.GetFontString and child:GetFontString()
                if type(fs) == "table" and fs.GetStringWidth and (fs:GetText() or "") ~= "" and spansWidth(child) then
                    note((child:GetWidth() or 0) - textWidth(fs) - 20)
                end
                visit(child)
            end
        end
    end
    visit(frame)
    if not slack then return nil end
    return math.ceil(width - slack)
end

function UI.TextSig(frame)
    local parts = {}
    local function visit(f)
        for _, r in ipairs({ f:GetRegions() }) do
            if type(r) == "table" and r.GetText and r:IsShown() then parts[#parts + 1] = r:GetText() or "" end
        end
        for _, child in ipairs({ f:GetChildren() }) do
            if type(child) == "table" and child:IsShown() then
                local fs = child.GetFontString and child:GetFontString()
                if type(fs) == "table" and fs.GetText then parts[#parts + 1] = fs:GetText() or "" end
                visit(child)
            end
        end
    end
    visit(frame)
    return table.concat(parts, "\n")
end

local function stripLook(strip, inner, outer)
    local across = inner == "TOP" or inner == "BOTTOM"
    local function line(edge, inset, r, g, b, a)
        local t = strip:CreateTexture(nil, "BORDER")
        local dx = (edge == "RIGHT" and -inset) or (edge == "LEFT" and inset) or 0
        local dy = (edge == "TOP" and -inset) or (edge == "BOTTOM" and inset) or 0
        if across then
            t:SetPoint(edge .. "LEFT", 0, dy)
            t:SetPoint(edge .. "RIGHT", 0, dy)
            t:SetHeight(1)
        else
            t:SetPoint("TOP" .. edge, dx, 0)
            t:SetPoint("BOTTOM" .. edge, dx, 0)
            t:SetWidth(1)
        end
        t:SetColorTexture(r, g, b, a)
    end
    local stripBg = strip:CreateTexture(nil, "BACKGROUND")
    stripBg:SetAllPoints()
    UI.Paint(stripBg, "bar")
    line(inner, 0, 0, 0, 0, 1)
    line(inner, 1, 1, 1, 1, 0.06)
    line(outer, 0, 0, 0, 0, 1)
    line(outer, 1, 1, 1, 1, 0.06)
    local caster = CreateFrame("Frame", nil, strip)
    caster:SetAllPoints()
    caster:SetFrameLevel((strip:GetFrameLevel() or 0) + 60)
    caster:EnableMouse(false)
    local cast = caster:CreateTexture(nil, "OVERLAY")
    if across then
        local away = inner == "BOTTOM" and "TOP" or "BOTTOM"
        cast:SetPoint(away .. "LEFT", strip, inner .. "LEFT")
        cast:SetPoint(away .. "RIGHT", strip, inner .. "RIGHT")
        cast:SetHeight(7)
        if inner == "BOTTOM" then
            UI.Gradient(cast, "VERTICAL", 0, 0, 0, 0, 0, 0, 0, 0.35)
        else
            UI.Gradient(cast, "VERTICAL", 0, 0, 0, 0.35, 0, 0, 0, 0)
        end
    else
        cast:SetPoint("TOP" .. outer, strip, "TOP" .. inner)
        cast:SetPoint("BOTTOM" .. outer, strip, "BOTTOM" .. inner)
        cast:SetWidth(7)
        if inner == "RIGHT" then
            UI.Gradient(cast, "HORIZONTAL", 0, 0, 0, 0.35, 0, 0, 0, 0)
        else
            UI.Gradient(cast, "HORIZONTAL", 0, 0, 0, 0, 0, 0, 0, 0.35)
        end
    end
    local hl = strip:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 0.82, 0, 0.06)
    local arrow = strip:CreateTexture(nil, "ARTWORK")
    arrow:SetSize(12, 12)
    arrow:SetPoint("CENTER", 0, 0)
    arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
    local function tint(on)
        if on then arrow:SetVertexColor(1, 0.82, 0, 1) else arrow:SetVertexColor(0.85, 0.75, 0.55, 0.8) end
    end
    tint(false)
    return arrow, tint
end

function UI:FoldStrip(parent, o)
    local strip = CreateFrame("Button", nil, parent)
    local vertical = o.axis == "x"
    if vertical then strip:SetWidth(15) else strip:SetHeight(15) end
    local arrow, tint = stripLook(strip, o.inner or (vertical and "RIGHT" or "BOTTOM"),
        o.outer or (vertical and "LEFT" or "TOP"))
    local reach = (GRIP_DOTS - 1) * GRIP_STEP / 2 + 12
    local dots = CreateFrame("Frame", nil, strip)
    dots:SetAllPoints()
    local dotAxis = vertical and "x" or "y"
    local litA = gripDots(dots, dotAxis, -reach)
    local litB = gripDots(dots, dotAxis, reach)
    local function lit(on)
        litA(on)
        litB(on)
    end
    function strip:Sync()
        arrow:SetRotation(o.rotation())
    end
    strip:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    strip:SetScript("OnEnter", function(self)
        tint(true)
        lit(true)
        ns.TipOwner(self)
        GameTooltip:SetText(o.tip())
        GameTooltip:AddLine("Click or drag", 1, 1, 1)
        if o.reset then
            GameTooltip:AddLine("Right-click to reset the " .. (vertical and "width" or "height"), 1, 1, 1)
        end
        GameTooltip:Show()
    end)
    strip:SetScript("OnLeave", function()
        if strip.pressed then return end
        tint(false)
        lit(false)
        GameTooltip_Hide()
    end)
    strip:SetScript("OnMouseDown", function(_, button)
        if button == "RightButton" then return end
        local scale = parent:GetEffectiveScale()
        local x, y = GetCursorPosition()
        local from, fromV = (vertical and x or y) / scale, o.get()
        strip.pressed, strip.moved = true, false
        strip:SetScript("OnUpdate", function()
            local cx, cy = GetCursorPosition()
            local at = (vertical and cx or cy) / scale
            local d = vertical and (at - from) or (from - at)
            if math.abs(d) > 3 then strip.moved = true end
            if strip.moved then o.set(fromV + d) end
        end)
    end)
    strip:SetScript("OnMouseUp", function(_, button)
        strip:SetScript("OnUpdate", nil)
        strip.pressed = false
        if button == "RightButton" then
            if o.reset then o.reset() end
        elseif strip.moved then
            if o.release then o.release() end
        else
            o.click()
        end
        strip.moved = false
        strip:Sync()
        if not strip:IsMouseOver() then
            tint(false)
            lit(false)
        end
    end)
    strip:Sync()
    return strip
end

function UI:FoldColumn(column, o)
    local inner = o.side == "right" and "LEFT" or "RIGHT"
    local strip = CreateFrame("Button", nil, column)
    strip:SetPoint("TOP" .. inner, inner == "RIGHT" and -1 or 1, 0)
    strip:SetPoint("BOTTOM" .. inner, inner == "RIGHT" and -1 or 1, 0)
    strip:SetWidth(15)
    local arrow, tint = stripLook(strip, inner, inner == "RIGHT" and "LEFT" or "RIGHT")
    tint(false)

    local c = { column = column, o = o, strip = strip }
    function c:Width()
        local base = type(o.width) == "function" and o.width() or o.width
        return store("sizes")[o.key] or self.fitWidth or base
    end
    function c:Fit()
        if not o.resizable or o.fit == false or store("sizes")[o.key] or self.folded or not column:IsVisible() then
            return
        end
        local sig = UI.TextSig(column)
        if sig == self.fitSig then return end
        local w = UI.FitWidth(column)
        if not w then return end
        self.fitSig = sig
        w = math.max(o.min or 100, math.min(o.max or 420, w))
        if w == self.fitWidth and (column:GetWidth() or 0) == w then return end
        self.fitWidth = w
        column:SetWidth(w)
        if o.onChange then o.onChange(w, false) end
        if C_Timer and not self.settling then
            self.settling = true
            C_Timer.After(0, function()
                self.fitSig = nil
                self:Fit()
                self.settling = false
            end)
        end
    end
    function c:Apply()
        local folded = store("folds")[o.key] == true
        self.fitSig = nil
        local width = folded and 16 or self:Width()
        self.folded = folded
        column:SetWidth(width)
        for _, f in ipairs(o.hide or {}) do f:SetShown(not folded) end
        self.foldHidden = self.foldHidden or {}
        for _, child in ipairs({ column:GetChildren() }) do
            if child ~= strip then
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
        local outward = (inner == "RIGHT") == folded
        arrow:SetRotation(outward and 0 or math.pi)
        if self.dots then self.dots:SetShown(not folded) end
        if o.onChange then o.onChange(width, folded) end
    end
    function c:SetFolded(on)
        store("folds")[o.key] = on and true or nil
        self:Apply()
        self:Fit()
    end
    local function toggle()
        local folds = store("folds")
        folds[o.key] = not folds[o.key] or nil
        c:Apply()
        c:Fit()
    end
    local litAbove, litBelow
    local function lit(on)
        if litAbove then
            litAbove(on)
            litBelow(on)
        end
    end
    if o.resizable then
        local reach = (GRIP_DOTS - 1) * GRIP_STEP / 2 + 12
        c.dots = CreateFrame("Frame", nil, strip)
        c.dots:SetAllPoints()
        litAbove = gripDots(c.dots, "x", reach)
        litBelow = gripDots(c.dots, "x", -reach)
    end
    local function canDrag() return o.resizable and not c.folded end
    strip:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    strip:SetScript("OnEnter", function(self)
        tint(true)
        if canDrag() then lit(true) end
        ns.TipOwner(self)
        GameTooltip:SetText((store("folds")[o.key] and "Open " or "Fold ") .. (o.label or ""))
        if canDrag() then
            GameTooltip:AddLine("Drag to resize", 1, 1, 1)
            GameTooltip:AddLine("Right-click to reset the width", 1, 1, 1)
        end
        GameTooltip:Show()
    end)
    strip:SetScript("OnLeave", function()
        if strip.pressed then return end
        tint(false)
        lit(false)
        GameTooltip_Hide()
    end)
    strip:SetScript("OnMouseDown", function(_, button)
        if button == "RightButton" then return end
        local scale = column:GetEffectiveScale()
        local startX = GetCursorPosition() / scale
        local startW = column:GetWidth() or c:Width()
        strip.pressed, strip.moved = true, false
        strip:SetScript("OnUpdate", function()
            if not canDrag() then return end
            local x = GetCursorPosition() / scale
            local delta = inner == "RIGHT" and (x - startX) or (startX - x)
            if not strip.moved and math.abs(delta) < 4 then return end
            strip.moved = true
            local w = math.floor(math.max(o.min or 100, math.min(o.max or 420, startW + delta)))
            store("sizes")[o.key] = w
            column:SetWidth(w)
            if o.onChange then o.onChange(w, false) end
        end)
    end)
    strip:SetScript("OnMouseUp", function()
        strip:SetScript("OnUpdate", nil)
        strip.pressed = false
        if strip.moved then c:Apply() end
        local over = strip:IsMouseOver()
        tint(over)
        lit(over and canDrag())
    end)
    strip:SetScript("OnClick", function(_, button)
        if strip.moved then
            strip.moved = false
            return
        end
        if button == "RightButton" then
            if canDrag() then
                store("sizes")[o.key] = nil
                c:Apply()
                c:Fit()
            end
            return
        end
        toggle()
    end)

    function c:SetFolded(folded)
        store("folds")[o.key] = folded and true or nil
        self:Apply()
        self:Fit()
    end
    columns[#columns + 1] = c
    UI.Flush(column, o.side == "right" and "RIGHT" or "LEFT")
    c:Apply()
    if o.resizable then
        column:HookScript("OnShow", function()
            if C_Timer then C_Timer.After(0, function() c:Fit() end) else c:Fit() end
        end)
    end
    return c
end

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

function UI:Grip(parent, axis, get, set, reset)
    local grip = CreateFrame("Frame", nil, parent)
    if axis == "y" then grip:SetHeight(6) else grip:SetWidth(6) end
    grip:EnableMouse(true)
    grip:SetFrameLevel((parent:GetFrameLevel() or 0) + 5)
    grip:HookScript("OnShow", function(self)
        if UI.HighestLevel then self:SetFrameLevel(math.min(UI.HighestLevel(parent, self) + 2, 9000)) end
    end)
    local lit = gripDots(grip, axis)
    local lastClick = 0
    grip:SetScript("OnEnter", function(self)
        lit(true)
        ns.TipOwner(self)
        GameTooltip:AddLine("Drag to resize", 1, 1, 1)
        GameTooltip:AddLine("Double-click to reset", 1, 1, 1)
        GameTooltip:Show()
    end)
    grip:SetScript("OnLeave", function()
        GameTooltip_Hide()
        if not grip.dragging then lit(false) end
    end)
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
        lit(grip:IsMouseOver())
    end)
    return grip
end

function UI.Size(key, value)
    ns.char = ns.char or {}
    ns.char.sizes = ns.char.sizes or {}
    if value ~= nil then ns.char.sizes[key] = value end
    return ns.char.sizes[key]
end

function UI.ClearSize(key)
    if ns.char and ns.char.sizes then ns.char.sizes[key] = nil end
end

function UI.Folded(key, on)
    if on ~= nil then store("folds")[key] = on or nil end
    return store("folds")[key] == true
end

function UI:RestoreColumns()
    store("sizes")
    ns.char.sizes = nil
    ns:Fire("LAYOUT_RESET")
    for _, c in ipairs(columns) do
        store("folds")[c.o.key] = nil
        c:Apply()
    end
end

UI.CARD_PAINT = { face = { 0.98, 0.97, 0.94, 1 }, edge = { 0.12, 0.11, 0.10, 1 }, back = { 0.42, 0.08, 0.10, 1 },
    backEdge = { 0.80, 0.64, 0.22, 1 }, felt = { 0.07, 0.30, 0.16, 1 }, feltEdge = { 0.30, 0.19, 0.08, 1 },
    feltRim = { 0, 0, 0, 0.45 }, seat = { 0, 0, 0, 0.55 }, red = { 0.80, 0.10, 0.12, 1 },
    black = { 0.08, 0.08, 0.10, 1 }, slot = { 1, 1, 1, 0.08 }, puck = { 0.97, 0.95, 0.88, 1 },
    timer = { 0.85, 0.66, 0.18, 1 }, timerLow = { 0.60, 0.18, 0.12, 0.9 }, logRed = { 0.92, 0.31, 0.31, 1 },
    logBlack = { 0.88, 0.88, 0.88, 1 }, banner = { 0.04, 0.03, 0.02, 0.82 },
    timerDim = { 0.55, 0.42, 0.10, 0.85 }, dim = { 0.04, 0.04, 0.06, 0.45 },
    picked = { 1, 0.82, 0, 0.30 }, faceEdge = { 0.24, 0.22, 0.20, 1 }, plain = { 1, 1, 1, 1 } }
UI.SUIT_ART = { s = "Spade", h = "Heart", d = "Diamond", c = "Club" }

function UI.CardTint(tex, key)
    local c = UI.CARD_PAINT[key] or UI.CARD_PAINT.face
    tex:SetVertexColor(c[1], c[2], c[3], c[4])
end

function UI.CardPaint(tex, key)
    local c = UI.CARD_PAINT[key] or UI.CARD_PAINT.face
    tex:SetColorTexture(c[1], c[2], c[3], c[4])
end

function UI.SuitArt(tex, suit, accent)
    tex:SetTexture("Interface\\AddOns\\GHOST\\Media\\Cards\\" .. (UI.SUIT_ART[suit] or "Spade"))
    local c = UI.CARD_PAINT[(suit == "h" or suit == "d") and "red" or "black"]
    if accent then c = UI.Palette().gold end
    tex:SetVertexColor(c[1], c[2], c[3], 1)
end

function UI.SuitText(fs, suit)
    local c = UI.CARD_PAINT[(suit == "h" or suit == "d") and "red" or "black"]
    fs:SetTextColor(c[1], c[2], c[3])
end

UI.MINE_PAINT = { tile = { 0.40, 0.35, 0.27, 1 }, light = { 0.70, 0.62, 0.46, 1 }, dark = { 0.12, 0.10, 0.07, 1 },
    open = { 0.80, 0.76, 0.66, 1 }, grid = { 0.47, 0.43, 0.35, 1 }, boom = { 0.78, 0.12, 0.10, 1 },
    lcd = { 0.05, 0.03, 0.02, 1 }, lcdText = { 0.95, 0.20, 0.12, 1 }, board = { 0.12, 0.10, 0.07, 1 },
    { 0.05, 0.20, 0.85 }, { 0.05, 0.48, 0.10 }, { 0.80, 0.08, 0.06 }, { 0.10, 0.05, 0.50 },
    { 0.50, 0.05, 0.05 }, { 0.02, 0.45, 0.48 }, { 0.10, 0.08, 0.06 }, { 0.40, 0.38, 0.34 } }

UI.WORD_PAINT = { hit = { 0.18, 0.50, 0.18, 1 }, near = { 0.64, 0.47, 0.04, 1 }, miss = { 0.22, 0.22, 0.22, 1 },
    empty = { 0.07, 0.06, 0.05, 1 }, key = { 0.40, 0.37, 0.32, 1 }, gone = { 0.11, 0.11, 0.11, 1 },
    edge = { 0.30, 0.26, 0.18, 1 }, ready = { 0.50, 0.42, 0.24, 1 }, active = { 1, 0.82, 0, 1 } }

UI.SUDOKU_PAINT = { thick = { 0.62, 0.48, 0.20, 1 }, thin = { 0.30, 0.26, 0.18, 1 }, empty = { 0.09, 0.08, 0.07, 1 },
    given = { 0.16, 0.15, 0.13, 1 }, near = { 0.23, 0.20, 0.14, 1 }, same = { 0.44, 0.34, 0.08, 1 },
    clash = { 0.55, 0.12, 0.10, 1 }, key = { 0.25, 0.22, 0.17, 1 }, active = { 1, 0.82, 0, 1 },
    wrong = { 0.20, 0.05, 0.04, 1 }, bad = { 1, 0.30, 0.25, 1 } }

function UI.SudokuPaint(tex, key)
    local c = UI.SUDOKU_PAINT[key] or UI.SUDOKU_PAINT.empty
    tex:SetColorTexture(c[1], c[2], c[3], c[4])
end

function UI.SudokuText(fs, key)
    local c = UI.SUDOKU_PAINT[key]
    fs:SetTextColor(c[1], c[2], c[3])
end

function UI.WordPaint(tex, key)
    local c = UI.WORD_PAINT[key] or UI.WORD_PAINT.empty
    tex:SetColorTexture(c[1], c[2], c[3], c[4])
end

function UI.MinePaint(tex, key)
    local c = UI.MINE_PAINT[key] or UI.MINE_PAINT.tile
    tex:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
end

UI.PINBALL_PAINT = { grave = { 0.48, 1, 0.62 }, dragon = { 1, 0.55, 0.16 }, moon = { 0.45, 0.88, 1 },
    works = { 1, 0.76, 0.34 } }

function UI.PinballTint(tex, key, fill)
    local c = UI.PINBALL_PAINT[key] or UI.PINBALL_PAINT.grave
    if fill then tex:SetColorTexture(c[1], c[2], c[3], 1) else tex:SetVertexColor(c[1], c[2], c[3]) end
end

function UI.PinballHurt(tex, part)
    tex:SetVertexColor(1, 1 - part * 0.55, 1 - part * 0.55)
end

function UI.PinballText(fs, key)
    local c = UI.PINBALL_PAINT[key] or UI.PINBALL_PAINT.grave
    fs:SetTextColor(c[1], c[2], c[3])
end

function UI.MineText(fs, key)
    local c = UI.MINE_PAINT[key] or UI.MINE_PAINT[1]
    fs:SetTextColor(c[1], c[2], c[3])
end

UI.CHIP_PAINT = { { 1000, { 0.85, 0.66, 0.18 } }, { 500, { 0.52, 0.28, 0.70 } }, { 100, { 0.22, 0.22, 0.26 } },
    { 25, { 0.20, 0.38, 0.78 } }, { 5, { 0.80, 0.16, 0.16 } }, { 1, { 0.92, 0.92, 0.90 } } }

function UI.ChipArt(tex, denom)
    tex:SetTexture("Interface\\AddOns\\GHOST\\Media\\Cards\\Chip")
    local c = UI.CHIP_PAINT[#UI.CHIP_PAINT][2]
    for _, d in ipairs(UI.CHIP_PAINT) do
        if denom >= d[1] then
            c = d[2]
            break
        end
    end
    tex:SetVertexColor(c[1], c[2], c[3], 1)
end

function UI.ChipColumns(amount, unit, most)
    local out = {}
    local left = math.floor((amount or 0) / math.max(1, unit or 1))
    for _, d in ipairs(UI.CHIP_PAINT) do
        while left >= d[1] and #out < (most or 8) do
            out[#out + 1] = d[1]
            left = left - d[1]
        end
    end
    if #out == 0 and (amount or 0) > 0 then out[1] = 1 end
    return out
end

local macroCover, macroOwner, macroSpec, macroText, macroHover, macroWatch
local macroPlace = {}
local function macroLetGo()
    if macroOwner then macroOwner:UnlockHighlight() end
    macroOwner, macroSpec, macroText = nil, nil, nil
    if not macroCover or InCombatLockdown() then return end
    macroCover:Hide()
    macroCover:ClearAllPoints()
end

local function macroTip(anchor, text)
    if not text then return end
    ns.TipOwner(anchor)
    GameTooltip:SetText(text, 1, 1, 1, 1, true)
    GameTooltip:Show()
end

local function macroCombatTip(button)
    macroTip(button, button.ghostMacro.combat or "Waits until combat ends")
end

local function buildMacroCover()
    macroCover = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
    macroCover:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
    macroCover:SetAttribute("useOnKeyDown", false)
    macroCover:SetAttribute("type", "macro")
    macroCover:SetFrameStrata("FULLSCREEN_DIALOG")
    macroCover:SetFrameLevel(100)
    macroCover:SetScript("OnLeave", function()
        GameTooltip:Hide()
        macroHover = nil
        macroLetGo()
    end)
    macroCover:SetScript("PostClick", function(_, _, down)
        if down then return end
        local done = macroSpec and macroSpec.done
        GameTooltip:Hide()
        macroLetGo()
        if done then done() end
    end)
    ns:On("PLAYER_REGEN_DISABLED", function()
        if macroOwner then macroOwner:UnlockHighlight() end
        macroOwner, macroSpec, macroText = nil, nil, nil
        macroCover:Hide()
        macroCover:ClearAllPoints()
    end)
end

local function macroArm(self)
    local spec = self.ghostMacro
    if not spec or InCombatLockdown() then return false end
    local text = self:IsVisible() and self:IsEnabled() and spec.text()
    local left, bottom, width, height = self:GetRect()
    if not text or text == "" or not left then
        if macroOwner == self then macroLetGo() end
        return false
    end
    if not macroCover then buildMacroCover() end
    local scale = self:GetEffectiveScale() / macroCover:GetEffectiveScale()
    local at = macroPlace
    if macroOwner == self and macroSpec == spec and macroText == text and at[1] == left and at[2] == bottom
        and at[3] == width and at[4] == height and at[5] == scale then
        return true
    end
    at[1], at[2], at[3], at[4], at[5] = left, bottom, width, height, scale
    if macroOwner and macroOwner ~= self then macroOwner:UnlockHighlight() end
    macroCover:SetAttribute("macrotext", text)
    macroCover:ClearAllPoints()
    macroCover:SetSize(width * scale, height * scale)
    macroCover:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left * scale, bottom * scale)
    macroCover:Show()
    macroOwner, macroSpec, macroText = self, spec, text
    self:LockHighlight()
    macroTip(macroCover, spec.tip)
    return true
end

local function macroTry(self)
    local ok, ready = pcall(macroArm, self)
    if ok then return ready end
    macroHover = nil
    ns:Print("This button could not get ready: " .. tostring(ready))
    return false
end

local function macroEnter(self)
    if not self.ghostMacro then return end
    macroHover = self
    if not macroWatch then
        macroWatch = CreateFrame("Frame")
        macroWatch:SetScript("OnUpdate", function(watch)
            if not macroHover then return watch:Hide() end
            if not InCombatLockdown() then macroTry(macroHover) end
        end)
    end
    macroWatch:Show()
    if InCombatLockdown() then
        if self:IsEnabled() then macroCombatTip(self) end
        return
    end
    return macroTry(self)
end

function UI.MacroButton(button, spec)
    button.ghostMacro = spec
    if button.ghostMacroHooked then return button end
    button.ghostMacroHooked = true
    button:SetMotionScriptsWhileDisabled(true)
    button:HookScript("OnEnter", macroEnter)
    button:HookScript("OnLeave", function(self)
        if macroOwner == self then return end
        if macroHover == self then macroHover = nil end
        GameTooltip:Hide()
    end)
    button:HookScript("OnHide", function(self)
        if macroHover == self then macroHover = nil end
        if macroOwner == self then macroLetGo() end
    end)
    return button
end

function UI.MacroMissed(button)
    local spec = button.ghostMacro
    if InCombatLockdown() then
        return ns:Print((spec and spec.combat or "This button waits until combat ends") .. ".")
    end
    if macroEnter(button) then
        ns:Print("The button is ready now. Click " .. (button:GetText() or "it") .. " again.")
    else
        ns:Print("The click missed. Move the mouse off the button and back on, then click again.")
    end
end

function UI.InviteName(name)
    local first = tostring(name or ""):match("^[^%s%-/;\\]+")
    if first and not first:find("[%c]") then return first end
end

function UI.InviteCommand(name)
    local first = UI.InviteName(name)
    return first and ("/ginvite " .. first) or nil
end

function UI:MiniButton(frame, onClick, line)
    local art = "Interface\\AddOns\\GHOST\\Media\\Minimize"
    local mini = CreateFrame("Button", nil, frame)
    mini:SetSize(24, 24)
    if type(frame.CloseButton) == "table" then
        mini:SetPoint("RIGHT", frame.CloseButton, "LEFT", 0, 0)
        mini:SetFrameLevel(frame.CloseButton:GetFrameLevel())
    else
        mini:SetPoint("TOPRIGHT", -24, 0)
    end
    local face = mini:CreateTexture(nil, "ARTWORK")
    face:SetAllPoints()
    face:SetTexture(art)
    local hl = mini:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture(art)
    hl:SetBlendMode("ADD")
    hl:SetAlpha(0.45)
    mini:SetScript("OnMouseDown", function() face:SetVertexColor(0.7, 0.7, 0.7) end)
    mini:SetScript("OnMouseUp", function() face:SetVertexColor(1, 1, 1) end)
    mini:SetScript("OnHide", function() face:SetVertexColor(1, 1, 1) end)
    mini:SetScript("OnClick", onClick)
    mini:SetScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:SetText("Minimize", 1, 1, 1)
        if line then GameTooltip:AddLine(line, nil, nil, nil, true) end
        GameTooltip:Show()
    end)
    mini:SetScript("OnLeave", GameTooltip_Hide)
    return mini
end
