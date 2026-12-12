-- The member picker is the one list GHOST uses wherever someone picks guild members by hand: a search box over the
-- roster in columns of Level, Name, Role and Rank, online members first (Parker, 2026-12-12). Clicking a row ticks it,
-- the search keeps what is ticked, and one button acts on everyone ticked. A call that needs one person, such as an
-- alt's main, sets single and a click picks that one member instead.

local ADDON, ns = ...
local UI = ns.UI

local ROW = 20
-- Each column is { label, left, width, key }, Level before Name as on the roster.
local COLUMNS = { { "Level", 26, 34, "level" }, { "Name", 64, 150, "name" }, { "Role", 220, 82, "role" },
    { "Rank", 308, 96, "rank" } }
local ROLE_ORDER = { tank = 1, healer = 2, melee = 3, ranged = 4, damage = 5 }
local SORT_VALUE = {
    level = function(m) return m.level or 0 end,
    name = function(m) return (m.name or m.key or ""):lower() end,
    role = function(m) return ROLE_ORDER[UI.MainRole(m.key) or ""] or 9 end,
    rank = function(m) return m.rankIndex or 99 end,
}
-- A header click sorts by that column, a second click turns it round and a third takes it out, sorts stacking as on
-- the Roster, and online first then name is the default (Parker, 2026-12-12). The sort lasts for the session, so the
-- next picker opens the same way.
local sort = UI.NewSort(SORT_VALUE, function(x, y)
    local nx, ny = SORT_VALUE.name(x), SORT_VALUE.name(y)
    if nx ~= ny then return nx < ny end
    return x.key < y.key
end)
local onlineOnly = false
local WIDTH = 460

-- The teams a member is on, named in a dim note after the name, so a picker for a team shows who is already placed.
local function teamNote(key)
    local names = {}
    for _, t in pairs(ns.Ledger and ns.Ledger:State().teams or {}) do
        if t.members and t.members[key] then names[#names + 1] = t.name end
    end
    table.sort(names)
    return #names > 0 and ("on " .. table.concat(names, ", ")) or ""
end

-- PickMembers opens the picker. o.title heads the dialog; o.exclude(m) hides a member; o.action labels the button,
-- which counts the picks in a multi picker ("Add 5"); o.status(keys) gives the line under the list; o.single picks one
-- member; o.onPick(keys) acts on the picks in the order they were ticked and returns nothing to close, or an error;
-- o.onCancel runs after Cancel, so a picker opened from another dialog can open that dialog again.
function UI:PickMembers(o)
    local dlg = UI:Dialog(o.title or "Pick members", WIDTH, 460)
    local single = o.single
    local body = dlg.body
    local picked, order = {}, {}

    local search = UI:EditBox(dlg.body, nil, WIDTH - 150)
    search:SetPoint("TOPLEFT", 6, -4)
    local hint = UI:Text(search, "GameFontDisable", "Search names")
    hint:SetPoint("LEFT", 2, 0)
    local online = CreateFrame("CheckButton", nil, dlg.body, "UICheckButtonTemplate")
    online:SetSize(24, 24)
    online:SetPoint("LEFT", search, "RIGHT", 10, 0)
    online:SetChecked(onlineOnly)
    local onlineLabel = UI:Text(dlg.body, "GameFontHighlight", "Online only")
    onlineLabel:SetPoint("LEFT", online, "RIGHT", 2, 0)

    local head = CreateFrame("Frame", nil, dlg.body)
    head:SetHeight(18)
    head:SetPoint("TOPLEFT", 0, -30)
    head:SetPoint("RIGHT", -24, 0)
    -- White headings on the shaded heading band, as every GHOST table has them (STYLE.md D1).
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

    local scroll = UI:Scroll(dlg.body, WIDTH - 54)
    scroll:SetPoint("TOPLEFT", 0, -50)
    scroll:SetPoint("BOTTOMRIGHT", -24, 18)
    -- Where the list can stand its bar inside itself, the rows' bands run on under the bar (STYLE.md L22).
    if UI.UnderBar then
        scroll:SetPoint("BOTTOMRIGHT", 0, 18)
        UI.UnderBar(scroll, 24, true)
    end
    local note = UI:Text(dlg.body, "GameFontHighlightSmall", "")
    note:SetPoint("BOTTOMLEFT", 4, 2)
    note:SetPoint("RIGHT", -4, 0)
    note:SetJustifyH("LEFT")
    note:SetWordWrap(false)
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
        -- A tick box in a multi picker, a round mark in a single one, so the row says how many it takes.
        r.box = r:CreateTexture(nil, "ARTWORK")
        r.box:SetSize(18, 18)
        r.box:SetPoint("LEFT", 2, 0)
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
        r.level = cell(r, 1, "GameFontHighlightSmall")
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
        hint:SetShown(text == "")
        local found = {}
        for _, m in ipairs(ns.Roster and ns.Roster:GetMembers() or {}) do
            if not (o.exclude and o.exclude(m)) and (not onlineOnly or m.online)
                and (text == "" or string.lower(m.name or m.key):find(text, 1, true)) then
                found[#found + 1] = m
            end
        end
        -- Online members come first whatever the sort, as on the roster, each part in the sorted order.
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
            r.level:SetText(m.level or "")
            r.level:SetAlpha(alpha)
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
        -- An onPick that opened another dialog in this frame keeps it open.
        if dlg.body == body then UI:CloseDialog() end
    end)
    UI:DialogButton(dlg, "Cancel", function()
        UI:CloseDialog()
        if o.onCancel then o.onCancel() end
    end)
    fill()
    search:SetFocus()
    return dlg
end
