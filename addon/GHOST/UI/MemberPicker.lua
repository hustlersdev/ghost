local ADDON, ns = ...
local UI = ns.UI

local ROW = 20
local COLUMNS = { { "Level", 33, 34, "level" }, { "Name", 71, 150, "name" }, { "Role", 227, 82, "role" },
    { "Rank", 315, 96, "rank" } }
local ROLE_ORDER = { tank = 1, healer = 2, melee = 3, ranged = 4, damage = 5 }
local SORT_VALUE = {
    level = function(m) return m.level or 0 end,
    name = function(m) return (m.name or m.key or ""):lower() end,
    role = function(m) return ROLE_ORDER[UI.MainRole(m.key) or ""] or 9 end,
    rank = function(m) return m.rankIndex or 99 end,
}
local sort = UI.NewSort(SORT_VALUE, function(x, y)
    local nx, ny = SORT_VALUE.name(x), SORT_VALUE.name(y)
    if nx ~= ny then return nx < ny end
    return x.key < y.key
end)
local onlineOnly = false
local WIDTH, VISIBLE = 480, 14

local function teamNote(key)
    local names = {}
    for _, t in pairs(ns.Ledger and ns.Ledger:State().teams or {}) do
        if t.members and t.members[key] then names[#names + 1] = t.name end
    end
    table.sort(names)
    return #names > 0 and ("on " .. names[1] .. (#names > 1 and (" +" .. (#names - 1)) or "")) or ""
end

function UI:PickMembers(o)
    local dlg = UI:Dialog(o.title or "Pick members", WIDTH, 460)
    local single = o.single
    local body = dlg.body
    local picked, order = {}, {}

    local panel = UI:Panel(body, "Members", WIDTH - 2 * (UI.DIALOG_PAD + 2))
    panel:SetPoint("TOPLEFT")
    local note = UI:Text(panel, "GameFontHighlightSmall", "")
    note:SetPoint("LEFT", panel.title, "RIGHT", 12, 0)
    note:SetPoint("RIGHT", panel.head, "RIGHT", -8, 0)
    note:SetJustifyH("RIGHT")
    note:SetWordWrap(false)

    local strip = CreateFrame("Frame")
    panel:AddFrame(strip, 34)
    local onlineLabel = UI:Text(strip, "GameFontHighlight", "Online only")
    onlineLabel:SetPoint("RIGHT", -9, 0)
    local online = UI.Adopt(CreateFrame("CheckButton", nil, strip, "UICheckButtonTemplate"))
    online:SetSize(24, 24)
    online:SetPoint("RIGHT", onlineLabel, "LEFT", -2, 0)
    online:SetChecked(onlineOnly)
    local search = UI:EditBox(strip, nil, 200)
    search:SetPoint("LEFT", 9, 0)
    search:SetPoint("RIGHT", online, "LEFT", -12, 0)
    UI.Hint(search, "Search names")

    local head = CreateFrame("Frame")
    panel:AddFrame(head, 18)
    local band = head:CreateTexture(nil, "BACKGROUND")
    band:SetAllPoints()
    UI.Paint(band, "th")
    local fill
    sort.headers = {}
    for _, c in ipairs(COLUMNS) do
        sort:Header(head, { key = c[4], label = c[1], left = c[2], width = c[3] }, function() fill() end)
    end
    sort:Update()
    local rule = head:CreateTexture(nil, "BORDER")
    rule:SetPoint("BOTTOMLEFT")
    rule:SetPoint("BOTTOMRIGHT")
    rule:SetHeight(1)
    UI.Shade(rule, "rule")

    local total = 0
    for _, m in ipairs(ns.Roster and ns.Roster:GetMembers() or {}) do
        if not (o.exclude and o.exclude(m)) then total = total + 1 end
    end
    local holder = CreateFrame("Frame")
    panel:AddFrame(holder, math.max(6, math.min(VISIBLE, total)) * ROW)
    local scroll = UI:Scroll(holder, panel:GetWidth() - 2)
    scroll:SetPoint("TOPLEFT")
    scroll:SetPoint("BOTTOMRIGHT")
    UI.UnderBar(scroll, 24)
    local empty = UI:Text(scroll.content, "GameFontDisable", "No members match")
    empty:SetPoint("LEFT", scroll.content, "TOPLEFT", 9, -ROW / 2)
    local rows = {}

    local function cell(r, i, font)
        local t = UI:Text(r, font)
        t:SetPoint("LEFT", COLUMNS[i][2], 0)
        t:SetWidth(COLUMNS[i][3])
        t:SetJustifyH("LEFT")
        t:SetWordWrap(false)
        return t
    end

    local function row(i)
        if rows[i] then return rows[i] end
        local r = CreateFrame("Button", nil, scroll.content)
        r:SetHeight(ROW)
        r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW)
        r:SetPoint("RIGHT")
        if i % 2 == 0 then
            r.stripe = r:CreateTexture(nil, "BACKGROUND")
            r.stripe:SetAllPoints()
            UI.Shade(r.stripe, "stripe")
        end
        r.sel = r:CreateTexture(nil, "BORDER")
        r.sel:SetAllPoints()
        UI.Shade(r.sel, "selected")
        local hl = r:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        UI.Shade(hl, "hover")
        if UI.RowFill then
            for _, t in ipairs({ r.sel, hl, r.stripe }) do UI.RowFill(t) end
        end
        r.box = r:CreateTexture(nil, "ARTWORK")
        r.box:SetSize(18, 18)
        r.box:SetPoint("LEFT", 9, 0)
        r.tick = r:CreateTexture(nil, "OVERLAY")
        r.tick:SetAllPoints(r.box)
        if single then
            r.box:SetTexture("Interface\\Buttons\\UI-RadioButton")
            r.box:SetTexCoord(0, 0.25, 0, 1)
            r.tick:SetTexture("Interface\\Buttons\\UI-RadioButton")
            r.tick:SetTexCoord(0.25, 0.5, 0, 1)
        else
            r.box:SetTexture("Interface\\Buttons\\UI-CheckBox-Up")
            r.tick:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
        end
        r.lvl = cell(r, 1, "GameFontHighlightSmall")
        r.name = cell(r, 2, "GameFontHighlight")
        r.note = UI:Text(r, "GameFontDisableSmall")
        r.note:SetPoint("RIGHT", r, "LEFT", COLUMNS[3][2] - 4, 0)
        r.note:SetJustifyH("LEFT")
        r.note:SetWordWrap(false)
        r.role = cell(r, 3, "GameFontHighlightSmall")
        r.rank = cell(r, 4, "GameFontDisableSmall")
        rows[i] = r
        return r
    end

    local button
    local function summary()
        local n = #order
        if button then
            button:SetText((not single and n > 0) and ((o.action or "Add") .. " " .. n) or (o.action or "Add"))
        end
        local text = o.status and o.status(order)
        if not text and not single and n > 0 then text = n .. " picked" end
        note:SetText(text or "")
    end

    local function toggle(key)
        UI:DialogError(dlg, "")
        if picked[key] then
            picked[key] = nil
            for i, k in ipairs(order) do
                if k == key then
                    table.remove(order, i)
                    break
                end
            end
            return
        end
        if single then
            for _, k in ipairs(order) do picked[k] = nil end
            order = {}
        end
        picked[key] = true
        order[#order + 1] = key
    end

    fill = function()
        local text = string.lower(strtrim(search:GetText() or ""))
        local found = {}
        for _, m in ipairs(ns.Roster and ns.Roster:GetMembers() or {}) do
            if not (o.exclude and o.exclude(m)) and (not onlineOnly or m.online)
                and (text == "" or string.lower(m.name or m.key):find(text, 1, true)) then
                found[#found + 1] = m
            end
        end
        sort:Apply(found)
        local on, off = {}, {}
        for _, m in ipairs(found) do
            if m.online then on[#on + 1] = m else off[#off + 1] = m end
        end
        for _, m in ipairs(off) do on[#on + 1] = m end
        found = on
        for i, m in ipairs(found) do
            local r = row(i)
            local alpha = m.online and 1 or 0.6
            r.lvl:SetText(m.level or "")
            r.lvl:SetAlpha(alpha)
            r.name:SetText(m.name or m.key)
            r.note:SetText(teamNote(m.key))
            r.note:SetPoint("LEFT", r.name, "LEFT", math.min(r.name:GetStringWidth() or 0, COLUMNS[2][3]) + 6, 0)
            r.name:SetTextColor(UI.ClassColor(m.key))
            r.name:SetAlpha(alpha)
            local role = UI.MainRole(m.key)
            r.role:SetText(role and (UI.RoleIcon(role, 12) .. " " .. (UI.ROLE_TEXT[role] or role)) or "")
            r.role:SetAlpha(alpha)
            r.rank:SetText(m.rank or "")
            r.sel:SetShown(picked[m.key] or false)
            r.tick:SetShown(picked[m.key] or false)
            r:SetScript("OnClick", function()
                toggle(m.key)
                fill()
            end)
            r:Show()
        end
        for i = #found + 1, #rows do rows[i]:Hide() end
        empty:SetShown(#found == 0)
        scroll:Fit(#found * ROW)
        sort:Update()
        summary()
    end
    search:HookScript("OnTextChanged", fill)
    online:SetScript("OnClick", function(self)
        onlineOnly = self:GetChecked() and true or false
        fill()
    end)

    UI:DialogError(dlg, "")
    button = UI:DialogButton(dlg, o.action or "Add", function()
        if #order == 0 then return UI:DialogError(dlg, single and "Pick a member" or "Pick at least one member") end
        local err = o.onPick(order)
        if err then return UI:DialogError(dlg, err) end
        if dlg.body == body then UI:CloseDialog() end
    end)
    UI:DialogButton(dlg, "Cancel", function()
        UI:CloseDialog()
        if o.onCancel then o.onCancel() end
    end)
    fill()
    UI:FitDialog(dlg, panel)
    search:SetFocus()
    return dlg
end
