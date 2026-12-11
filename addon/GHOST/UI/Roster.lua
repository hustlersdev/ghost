-- The Roster page lists the guild's members from ns.Roster in a table whose header stays put while the rows
-- scroll. Sorts stack the way the design describes, hovering a row shows a tooltip shaped like the game's
-- player tooltip, and clicking one opens the member in a drawer.

local ADDON, ns = ...
local GuildUninvite = ns.GuildUninvite
local ChatFrame_SendTell = ns.ChatFrame_SendTell
local GetItemInfo = ns.GetItemInfo
local UI = ns.UI

local ROW_HEIGHT = 22
local HEADER_HEIGHT = 22
local DRAWER_WIDTH = 300
local DASH = "–"

-- The columns follow the game's own guild roster, Level, Class, Name, Zone, Rank and Note, with GHOST's own columns
-- after them. Note has no width and takes whatever the others leave. The columns before it are placed from the left
-- edge and those after it from the right, so no column moves when a sort changes.
-- TeamText names the raid teams a member is on, worked out once per ledger state.
local teamCache = setmetatable({}, { __mode = "k" })
local function teamText(key)
    local st = ns.Ledger:State()
    local held = teamCache[st]
    if not held then
        held = {}
        for _, t in pairs(st.teams or {}) do
            for k in pairs(t.members) do
                held[k] = held[k] or {}
                table.insert(held[k], t.name)
            end
        end
        for k, names in pairs(held) do
            table.sort(names)
            held[k] = table.concat(names, ", ")
        end
        teamCache[st] = held
    end
    return held[key] or ""
end

local COLUMNS = {
    { key = "name",  label = "Name",        tip = "Character name",         width = 128 },
    { key = "class", label = "Class",       tip = "Character class",        width = 62 },
    { key = "role",  label = "Main role",   tip = "Tank, healer, melee or ranged", width = 78 },
    { key = "off",   label = "Off spec",    tip = "Second role the class can fill", width = 70 },
    { key = "rank",  label = "Rank",        tip = "Guild rank",             width = 92 },
    { key = "level", label = "Level",       tip = "Character level",        width = 42,  center = true },
    { key = "gear",  label = "Gear",        tip = "Average item level",     width = 42,  center = true },
    { key = "team",  label = "Teams",       tip = "Raid teams the member is on" },
    { key = "att",   label = "Att.",        tip = "Attendance over every recorded night", width = 46, center = true },
    { key = "pts",   label = "Pts",         tip = "DKP, kills and attendance less loot, DKP rule only", width = 42,
      center = true },
    { key = "dc",    label = "Discord",     tip = "Discord account link",   width = 76,  center = true },
    { key = "ghost", label = "GHOST",       tip = "GHOST installed",        width = 54,  center = true },
    { key = "last",  label = "Last online", tip = "Last time online",       width = 92 },
}

do
    local flex
    local left = 0
    for i, col in ipairs(COLUMNS) do
        if not col.width then
            flex = i
            break
        end
        col.left = left
        left = left + col.width
    end
    local right = 0
    for i = #COLUMNS, flex + 1, -1 do
        COLUMNS[i].right = right
        right = right + COLUMNS[i].width
    end
    COLUMNS[flex].left, COLUMNS[flex].right = left, right
end

-- Edges anchors a region across one column of parent, inset by the given amounts.
local function edges(region, parent, col, leftInset, rightInset)
    if col.right then
        if col.width then
            region:SetPoint("LEFT", parent, "RIGHT", -(col.right + col.width) + leftInset, 0)
        else
            region:SetPoint("LEFT", parent, "LEFT", col.left + leftInset, 0)
        end
        region:SetPoint("RIGHT", parent, "RIGHT", -col.right - rightInset, 0)
    else
        region:SetPoint("LEFT", parent, "LEFT", col.left + leftInset, 0)
        region:SetPoint("RIGHT", parent, "LEFT", col.left + col.width - rightInset, 0)
    end
end

-- A header's text and a cell's text share the same box, so a centred value sits under its centred title. The
-- sort arrow follows the header's label.
local function placeInColumn(region, parent, col, rightInset)
    edges(region, parent, col, 4, rightInset)
end

------------------------------------------------------------------------------------------------------------
-- How a member reads
------------------------------------------------------------------------------------------------------------

local function className(token)
    return (token and LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token]) or token or "?"
end

local function classColor(token)
    local c = token and RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
end

local function ilvlText(m)
    return m.ilvl and tostring(math.floor(m.ilvl + 0.5)) or DASH
end

-- lastOnline counts seconds since the member was last seen, and the roster shows it in the largest whole unit.
local function lastText(m)
    if m.online then return "Online" end
    local s = m.lastOnline
    if not s then return DASH end
    local function ago(n, unit) return n .. " " .. unit .. (n == 1 and "" or "s") .. " ago" end
    if s < 3600 then return ago(math.max(1, math.floor(s / 60)), "minute") end
    if s < 86400 then return ago(math.floor(s / 3600), "hour") end
    return ago(math.floor(s / 86400), "day")
end

------------------------------------------------------------------------------------------------------------
-- Sorting and search
------------------------------------------------------------------------------------------------------------

-- Each column sorts by a plain value. Rank uses the guild's rank order, and Last online puts members who are
-- online first and then the most recently seen, with members never seen at the end.
local SORT_VALUE = {
    name  = function(m) return (m.name or m.key or ""):lower() end,
    class = function(m) return className(m.class):lower() end,
    role  = function(m) local r = UI.RoleOf(m.key) return r and r.main or "zz" end,
    off   = function(m) local r = UI.RoleOf(m.key) return r and r.off or "zz" end,
    rank  = function(m) return m.rankIndex or 99 end,
    level = function(m) return m.level or 0 end,
    gear  = function(m) return m.ilvl or -1 end,
    ghost = function(m) return m.hasGhost and 0 or 1 end,
    last  = function(m) if m.online then return -1 end return m.lastOnline or math.huge end,
    team  = function(m) return teamText(m.key):lower() end,
    dc    = function(m) return m.discord and m.discord:lower() or "~" end,
    att   = function(m)
        local a, n = ns.Ledger:Attendance(m.key)
        return n > 0 and a / n or -1
    end,
    pts   = function(m) return -(ns.Ledger:DKP()[m.key] or 0) end,
}

-- The first entry leads and each later one only breaks the ties left by those before it. The member's key
-- settles any tie that remains, so the order never shuffles between refreshes.
local sorts = {}

-- Members online always come before those offline, whatever the sort. Within each, the columns picked lead, and
-- rank from the top and then name settle the rest, which is the order the roster opens in.
local function compare(a, b)
    if a.online ~= b.online then return a.online end
    for _, s in ipairs(sorts) do
        local va, vb = SORT_VALUE[s.key](a), SORT_VALUE[s.key](b)
        if va ~= vb then
            if s.dir > 0 then return va < vb end
            return va > vb
        end
    end
    local ra, rb = a.rankIndex or 99, b.rankIndex or 99
    if ra ~= rb then return ra < rb end
    local na, nb = SORT_VALUE.name(a), SORT_VALUE.name(b)
    if na ~= nb then return na < nb end
    return (a.key or "") < (b.key or "")
end

local ARROW = " |TInterface\\ChatFrame\\ChatFrameExpandArrow:10:10:0:-1|t"

-- A role picker lists the roles the member's class can fill. Off spec also offers None, and only roles other than
-- the main one.
local function canSetRoles(m)
    return m.key == ns:PlayerKey() or (ns.Ledger and ns.Ledger:IsOfficerKey(ns:PlayerKey()))
end

local function rolePicker(owner, m, field)
    local roles = UI.RoleOf(m.key) or {}
    local items = { { field == "main" and "Main role" or "Off spec", nil, title = true } }
    for _, role in ipairs(UI.CLASS_ROLES[m.class or ""] or UI.ALL_ROLES) do
        if field == "main" or role ~= roles.main then
            items[#items + 1] = { UI.RoleIcon(role) .. " " .. UI.ROLE_TEXT[role], function()
                ns.Ledger:Add("role.set", { m = m.key, [field] = role })
            end, checked = roles[field] == role }
        end
    end
    if field == "off" then
        items[#items + 1] = { "None", function() ns.Ledger:Add("role.set", { m = m.key, off = "none" }) end,
            checked = roles.off == nil }
    end
    UI:Menu(owner, items)
end

-- A click adds the column ascending, a second click turns it descending, and a third takes it out. Adding a
-- column or changing its direction moves it to the front, so the column clicked last always leads.
local function cycleSort(key)
    for i, s in ipairs(sorts) do
        if s.key == key then
            table.remove(sorts, i)
            if s.dir > 0 then
                s.dir = -1
                table.insert(sorts, 1, s)
            end
            return
        end
    end
    table.insert(sorts, 1, { key = key, dir = 1 })
end

local query = ""
-- The toolbar narrows the list to one team, and officers can list only the members gone a month or more.
local teamFilter
local inactiveOnly = false
-- Inactive is offline for the guild's number of days, thirty unless the Guild Master set another.
local function inactiveAfter()
    return (ns.Ledger and ns.Ledger:InactiveDays() or 30) * 86400
end

local function onTeam(m)
    if not teamFilter then return true end
    local t = (ns.Ledger:State().teams or {})[teamFilter]
    return t ~= nil and t.members[m.key] ~= nil
end

local function matches(m)
    if query == "" then return true end
    local fields = { m.name, className(m.class), m.rank, m.zone, m.note }
    for _, field in ipairs(fields) do
        if type(field) == "string" and field:lower():find(query, 1, true) then return true end
    end
    return false
end

------------------------------------------------------------------------------------------------------------
-- The page
------------------------------------------------------------------------------------------------------------

local page, scrollBox, drawer, emptyText, showCoveredHeaders
local headers = {}
local selected
local dirty = true
local owner = {}

local function tooltip(row)
    local m = row.member
    if not m then return end
    GameTooltip:SetOwner(row, "ANCHOR_CURSOR_RIGHT", 16, 0)
    GameTooltip:AddLine(m.name or m.key, classColor(m.class))
    local guild = GetGuildInfo("player")
    if guild then GameTooltip:AddLine("<" .. guild .. "> " .. (m.rank or ""), 1, 1, 1) end
    GameTooltip:AddLine("Level " .. tostring(m.level or "?") .. " " .. className(m.class), 1, 1, 1)
    local gold = NORMAL_FONT_COLOR or { r = 1, g = 0.82, b = 0 }
    GameTooltip:AddDoubleLine("Item level", ilvlText(m), gold.r, gold.g, gold.b, 1, 1, 1)
    if m.note and m.note ~= "" then GameTooltip:AddLine(m.note, 0.8, 0.8, 0.8, true) end
    if m.officerNote and m.officerNote ~= "" and ns.Ledger:Allowed("readnotes") then
        GameTooltip:AddLine(m.officerNote, 1, 0.6, 0.2, true)
    end
    GameTooltip:Show()
end

------------------------------------------------------------------------------------------------------------
-- The drawer
------------------------------------------------------------------------------------------------------------

local function updateSelection()
    if scrollBox and scrollBox.ForEachFrame then
        scrollBox:ForEachFrame(function(row)
            row.selected:SetShown(row.member ~= nil and row.member.key == selected)
        end)
    end
end

-- The drawer holds the member's facts at the top, then folding sections: Gear slot by slot with missing enchants,
-- Raids with attendance and the latest nights, Loot won, and Officer for officers. Each section is a bar and one
-- block of text, so the drawer scrolls as one list. A fact the guild has no record of is left out, not dashed.
local SLOT_NAMES = { [1] = "Head", [2] = "Neck", [3] = "Shoulder", [5] = "Chest", [6] = "Waist", [7] = "Legs",
    [8] = "Feet", [9] = "Wrist", [10] = "Hands", [11] = "Finger", [12] = "Finger", [13] = "Trinket", [14] = "Trinket",
    [15] = "Back", [16] = "Main hand", [17] = "Off hand", [18] = "Ranged" }
local SLOT_ORDER = { 1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12, 13, 14, 16, 17, 18 }
local ENCHANTABLE = { [1] = true, [3] = true, [5] = true, [7] = true, [8] = true, [9] = true, [10] = true,
    [15] = true, [16] = true }
local SECTIONS = { { "general" }, { "gear", "Gear" }, { "raids", "Raids" }, { "loot", "Loot won" },
    { "officer", "Officer" } }
local PICKS = 5

-- The drawer covers the right-hand columns, and a header whose left edge sits under it or just outside it would
-- peek out as a stray letter beside the drawer's edge, so those headers hide while it is open. The header bar ends
-- 16 short of the page for the scroll bar, which is why that is added to each column's distance from the right.
function showCoveredHeaders(show)
    for _, h in ipairs(headers) do
        local col = h.col
        if col.width and col.right and col.right + col.width + 16 < DRAWER_WIDTH + 24 then
            h:SetShown(show)
        end
    end
end

local layoutDrawer, fillDrawer

local CLASS_ICONS = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"
-- Section content sits on a card, with each row's label in a column of its own so the values line up.
local BOX_WIDTH = DRAWER_WIDTH - 52
local LABEL_WIDTH = 84
local INSET = 10

local function buildDrawer()
    drawer = UI:CreateDrawer(page, DRAWER_WIDTH)
    local c = drawer.content

    -- The header: the class icon beside the name in its class colour, then level, class and rank, then when the
    -- member was last seen, over a faint rule.
    drawer.icon = c:CreateTexture(nil, "ARTWORK")
    drawer.icon:SetSize(36, 36)
    drawer.icon:SetPoint("TOPLEFT", 0, -2)
    drawer.icon:SetTexture(CLASS_ICONS)

    drawer.name = c:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    drawer.name:SetPoint("TOPLEFT", drawer.icon, "TOPRIGHT", 8, 0)
    drawer.name:SetPoint("RIGHT", -24, 0)
    drawer.name:SetJustifyH("LEFT")
    drawer.name:SetWordWrap(false)

    drawer.sub = c:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    drawer.sub:SetPoint("TOPLEFT", drawer.name, "BOTTOMLEFT", 0, -4)
    drawer.sub:SetPoint("RIGHT")
    drawer.sub:SetJustifyH("LEFT")

    drawer.status = c:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    drawer.status:SetPoint("TOPLEFT", drawer.sub, "BOTTOMLEFT", 0, -3)
    drawer.status:SetPoint("RIGHT")
    drawer.status:SetJustifyH("LEFT")

    drawer.rule = c:CreateTexture(nil, "ARTWORK")
    drawer.rule:SetHeight(1)
    drawer.rule:SetPoint("TOPLEFT", drawer.icon, "BOTTOMLEFT", 0, -14)
    drawer.rule:SetPoint("RIGHT", -20, 0)
    drawer.rule:SetColorTexture(1, 1, 1, 0.08)

    drawer.scroll = UI:Scroll(c, DRAWER_WIDTH - 50)
    drawer.scroll:SetPoint("TOPLEFT", drawer.rule, "BOTTOMLEFT", 0, -10)
    drawer.scroll:SetPoint("BOTTOMRIGHT", -20, 0)
    local body = drawer.scroll.content
    drawer.sections = {}
    for _, sec in ipairs(SECTIONS) do
        local bar
        if sec[2] then
            bar = UI:SectionBar(body, sec[2], "roster.drawer." .. sec[1], function() layoutDrawer() end)
            bar:SetWidth(BOX_WIDTH)
        end
        local box = CreateFrame("Frame", nil, body)
        box:SetWidth(BOX_WIDTH)
        UI.Card(box)
        drawer.sections[sec[1]] = { bar = bar, box = box, rows = {}, data = {}, striped = sec[1] ~= "general"
            and sec[1] ~= "officer" }
    end

    -- The officer section's controls sit in its card: the Alt character tick, which opens a name box for picking
    -- the main with up to five matching members under it, a one-line note, and Remove from guild. A character
    -- with alts of its own shows a ticked, greyed Main line instead, since a main can't be an alt.
    local off = drawer.sections.officer
    off.controls = CreateFrame("Frame", nil, off.box)
    off.controls:SetWidth(BOX_WIDTH - 2 * INSET)
    local ctl = off.controls

    off.altCheck = CreateFrame("CheckButton", nil, ctl, "UICheckButtonTemplate")
    off.altCheck:SetSize(24, 24)
    off.altCheck:SetPoint("TOPLEFT", -4, 0)
    off.altLabel = UI:Text(ctl, "GameFontHighlight", "Alt character")
    off.altLabel:SetPoint("LEFT", off.altCheck, "RIGHT", 2, 0)

    off.mainLabel = UI:Text(ctl, "GameFontNormalSmall", "Main")
    off.mainBox = UI:EditBox(ctl, nil, 160)
    off.mainBox:SetPoint("LEFT", off.mainLabel, "RIGHT", 12, 0)
    off.hint = UI:Text(off.mainBox, "GameFontDisableSmall", "Type a name")
    off.hint:SetPoint("LEFT", 2, 0)
    off.picks = {}
    for i = 1, PICKS do
        local b = UI:FlatButton(ctl, "", 160)
        b:SetHeight(20)
        b:SetPoint("TOPLEFT", off.mainBox, "BOTTOMLEFT", -4, -4 - (i - 1) * 21)
        b:Hide()
        off.picks[i] = b
    end

    -- The note is one line; the steps for linking Discord are in its tooltip.
    off.noteFrame = CreateFrame("Frame", nil, ctl)
    off.noteFrame:SetSize(BOX_WIDTH - 2 * INSET, 14)
    off.note = off.noteFrame:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    off.note:SetPoint("TOPLEFT")
    off.note:SetPoint("RIGHT")
    off.note:SetJustifyH("LEFT")
    off.noteFrame:EnableMouse(true)
    off.noteFrame:SetScript("OnEnter", function(self)
        if not off.noteTip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(off.noteTip, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    off.noteFrame:SetScript("OnLeave", function() GameTooltip:Hide() end)

    off.remove = UI:Button(ctl, "Remove from guild", 150, function()
        local m = drawer.member
        if not m then return end
        UI:Confirm("Remove from guild", "Remove " .. (m.name or m.key) .. " from the guild?", "Remove", function()
            local name = m.name or m.key
            if C_GuildInfo and C_GuildInfo.RemoveFromGuild then
                C_GuildInfo.RemoveFromGuild(name)
            elseif GuildUninvite then
                GuildUninvite(name)
            end
        end)
    end)

    -- Candidates are members who are not alts themselves, matching the typed name.
    local function candidates(q)
        local key = drawer.member and drawer.member.key
        local found = {}
        for _, m in ipairs(ns.Roster:GetMembers()) do
            local name = m.name or m.key
            if m.key ~= key and not ns.Ledger:MainOf(m.key) and name:lower():find(q, 1, true) then
                found[#found + 1] = m
            end
        end
        table.sort(found, function(a, b) return (a.name or a.key) < (b.name or b.key) end)
        return found
    end

    function off:Place()
        local m = drawer.member
        local main = m and ns.Ledger:MainOf(m.key)
        local y = 28
        local open = self.altCheck:GetChecked() and true or false
        if self.isMain then open = false end
        self.mainLabel:SetShown(open)
        self.mainBox:SetShown(open)
        local q = open and strtrim(self.mainBox:GetText() or ""):lower() or ""
        self.hint:SetShown(open and q == "")
        local found = {}
        if open and q ~= "" and not (main and q == UI.MemberName(main):lower()) then found = candidates(q) end
        if open then
            self.mainLabel:ClearAllPoints()
            self.mainLabel:SetPoint("TOPLEFT", 2, -(y + 4))
            y = y + 26
        end
        for i, b in ipairs(self.picks) do
            local p = found[i]
            b:SetShown(p ~= nil)
            if p then
                b:SetText((p.name or p.key) .. (p.rank and (", " .. p.rank) or ""))
                b:SetScript("OnClick", function()
                    if ns.Ledger:Add("alt.set", { m = m.key, main = p.key }) then
                        self.error = nil
                        self.mainBox:SetText(p.name or p.key)
                        self.mainBox:ClearFocus()
                    else
                        self.error = "Not saved, " .. (p.name or p.key) .. " can't be a main here"
                    end
                    fillDrawer(drawer.member)
                end)
                y = y + 21
            end
        end
        if #found > 0 then y = y + 6 end
        self.note:SetText(self.error and (UI.Bad() .. self.error .. "|r") or (self.noteText or ""))
        local hasNote = (self.note:GetText() or "") ~= ""
        self.noteFrame:SetShown(hasNote)
        if hasNote then
            self.noteFrame:ClearAllPoints()
            self.noteFrame:SetPoint("TOPLEFT", 2, -(y + 2))
            y = y + 22
        end
        self.remove:ClearAllPoints()
        self.remove:SetPoint("TOPLEFT", 0, -(y + 2))
        y = y + 26
        self.controls:SetHeight(y)
        return y
    end

    off.altCheck:SetScript("OnClick", function(self)
        local m = drawer.member
        if not m then return end
        off.error = nil
        if self:GetChecked() then
            off.mainBox:SetText("")
            off.mainBox:SetFocus()
        else
            off.mainBox:SetText("")
            off.mainBox:ClearFocus()
            if ns.Ledger:MainOf(m.key) then ns.Ledger:Add("alt.set", { m = m.key }) end
        end
        layoutDrawer()
    end)
    off.mainBox:SetScript("OnTextChanged", function(_, user)
        if user then off.error = nil end
        layoutDrawer()
    end)

    drawer.onClose = function()
        selected = nil
        updateSelection()
        showCoveredHeaders(true)
    end
end

-- A section's rows are { label, value } pairs, or { nil, text } for a line across the card. A row may carry note,
-- a short marker at its right end such as the enchant tick, and link, an item shown in the game's tooltip on hover.
-- Sections marked striped light every other row, so a long list reads line by line.
local function rowTip(self)
    if not self.link then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetHyperlink(self.link)
    GameTooltip:Show()
end

local function placeRows(s)
    local box, y = s.box, s.striped and 4 or 8
    for i, row in ipairs(s.data) do
        local r = s.rows[i]
        if not r then
            r = { label = box:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall"),
                value = box:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall"),
                note = box:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall"),
                hit = CreateFrame("Button", nil, box) }
            r.stripe = r.hit:CreateTexture(nil, "BACKGROUND")
            r.stripe:SetAllPoints()
            r.stripe:SetColorTexture(1, 1, 1, 0.04)
            local hover = r.hit:CreateTexture(nil, "HIGHLIGHT")
            hover:SetAllPoints()
            hover:SetColorTexture(1, 1, 1, 0.06)
            r.hit:SetScript("OnEnter", rowTip)
            r.hit:SetScript("OnLeave", GameTooltip_Hide)
            r.label:SetJustifyH("LEFT")
            r.label:SetJustifyV("TOP")
            r.label:SetWidth(LABEL_WIDTH)
            r.value:SetJustifyH("LEFT")
            r.value:SetJustifyV("TOP")
            r.note:SetJustifyH("RIGHT")
            UI:ApplyFonts(box)
            s.rows[i] = r
        end
        r.label:SetShown(row[1] ~= nil)
        r.value:Show()
        r.value:ClearAllPoints()
        local noteWidth = 0
        r.note:SetText(row.note or "")
        r.note:SetShown(row.note ~= nil)
        if row.note then
            r.note:ClearAllPoints()
            r.note:SetPoint("TOPRIGHT", -INSET, -y)
            noteWidth = (r.note:GetStringWidth() or 0) + 6
        end
        -- A row with a marker stays on one line, the item name cut short before it.
        r.value:SetWordWrap(row.note == nil)
        if row[1] then
            r.label:SetText(UI.Hex("dim") .. row[1] .. "|r")
            r.label:ClearAllPoints()
            r.label:SetPoint("TOPLEFT", INSET, -y)
            r.value:SetPoint("TOPLEFT", INSET + LABEL_WIDTH + 6, -y)
            r.value:SetWidth(BOX_WIDTH - 2 * INSET - LABEL_WIDTH - 6 - noteWidth)
        else
            r.value:SetPoint("TOPLEFT", INSET, -y)
            r.value:SetWidth(BOX_WIDTH - 2 * INSET - noteWidth)
        end
        r.value:SetText(row[2])
        local h = math.max(row[1] and (r.label:GetStringHeight() or 0) or 0, r.value:GetStringHeight() or 0)
        h = math.max(h, 12)
        local pad = s.striped and 4 or 0
        r.hit:ClearAllPoints()
        r.hit:SetPoint("TOPLEFT", 2, -(y - pad))
        r.hit:SetPoint("RIGHT", -2, 0)
        r.hit:SetHeight(h + 2 * pad)
        r.hit.link = row.link
        r.hit:EnableMouse(row.link ~= nil)
        r.stripe:SetShown(s.striped and i % 2 == 1 or false)
        r.hit:Show()
        y = y + h + (s.striped and 10 or 5)
    end
    for i = #s.data + 1, #s.rows do
        s.rows[i].label:Hide()
        s.rows[i].value:Hide()
        s.rows[i].note:Hide()
        s.rows[i].hit:Hide()
    end
    return y + (s.striped and 0 or 3)
end

layoutDrawer = function()
    local y = 0
    for _, sec in ipairs(SECTIONS) do
        local s = drawer.sections[sec[1]]
        local shown = s.shown ~= false
        if s.bar then s.bar:SetShown(shown) end
        local open = shown and not (s.bar and s.bar:IsFolded())
        s.box:SetShown(open)
        if shown then
            if s.bar then
                s.bar:ClearAllPoints()
                s.bar:SetPoint("TOPLEFT", 0, -y)
                y = y + 22
            end
            if open then
                s.box:ClearAllPoints()
                s.box:SetPoint("TOPLEFT", 0, -y)
                local h = placeRows(s)
                if s.controls then
                    s.controls:ClearAllPoints()
                    s.controls:SetPoint("TOPLEFT", INSET, -(#s.data > 0 and h or 8))
                    h = (#s.data > 0 and h or 8) + s:Place() + 6
                end
                s.box:SetHeight(h)
                y = y + h
            end
            y = y + 8
        end
    end
    drawer.scroll:Fit(y)
end

local function dateText(at)
    local L = ns.Ledger
    local _, mo, d = L._civil(math.floor(at / L.DAY))
    return UI.MONTHS[mo]:sub(1, 3) .. " " .. d
end

local function dim(text) return { nil, UI.Hex("dim") .. text .. "|r" } end

local function generalRows(m)
    local L = ns.Ledger
    local rows = {}
    local teams = teamText(m.key)
    if teams ~= "" then rows[#rows + 1] = { "Teams", teams } end
    if m.ilvl then rows[#rows + 1] = { "Item level", string.format("%.1f", m.ilvl) } end
    local main = L:MainOf(m.key)
    if main then
        rows[#rows + 1] = { "Alt of", UI.MemberName(main) }
    else
        local names = {}
        for i, k in ipairs(L:AltsOf(m.key)) do names[i] = UI.MemberName(k) end
        if #names > 0 then rows[#rows + 1] = { "Alts", table.concat(names, ", ") } end
    end
    -- One profession a line, each with its icon, under one Professions label.
    for i, p in ipairs(m.professions or {}) do
        rows[#rows + 1] = { i == 1 and "Professions" or "", UI.ProfessionText(p.name, p.skill) }
    end
    local crafts = L:CraftPoints()[m.key] or 0
    if crafts > 0 then rows[#rows + 1] = { "Crafts received", tostring(crafts) } end
    if m.joinedAt then rows[#rows + 1] = { "Joined", dateText(m.joinedAt) } end
    local linked = ns.Bridge and ns.Bridge:DiscordName(m.key)
    if linked then rows[#rows + 1] = { "Discord", linked } end
    return rows
end

local function gearRows(m)
    local gear = m.gear
    if not gear or not next(gear) then return { dim("No report yet, needs GHOST on that character") } end
    local rows = {}
    for _, slot in ipairs(SLOT_ORDER) do
        local link = gear[slot]
        if link then
            local enchant = tonumber(link:match("item:%d+:(%d*)") or "") or 0
            -- An enchantable slot ends in a green tick when enchanted and a red cross when not, which leaves the
            -- item name room. Parker, 2026-12-10.
            local mark = ENCHANTABLE[slot] and ("|T" .. (enchant > 0 and UI.ICON_YES or UI.ICON_NO) .. ":14:14|t")
                or nil
            rows[#rows + 1] = { SLOT_NAMES[slot], link, note = mark, link = link }
        end
    end
    return rows
end

local function raidRows(m)
    local L = ns.Ledger
    local got, counted = L:Attendance(m.key)
    if counted == 0 then return { dim("No raid nights yet") } end
    local rows = { { "Attendance", math.floor(got / counted * 100 + 0.5) .. "%, " .. got .. " of " .. counted } }
    local runs = {}
    for evId, run in pairs(L:State().runs) do runs[#runs + 1] = { id = evId, at = run.start } end
    table.sort(runs, function(a, b) return a.at > b.at end)
    local shown = 0
    for _, r in ipairs(runs) do
        local mark = (L:Marks(r.id) or {})[m.key]
        if mark then
            shown = shown + 1
            local text = mark.mark == "absent" and (mark.excused and "Excused" or UI.Bad() .. "Absent|r")
                or (mark.mark == "late" and "|cffffd100Late|r" or (mark.mark == "bench" and "Bench" or "Present"))
            rows[#rows + 1] = { dateText(r.at), text }
            if shown >= 6 then break end
        end
    end
    return rows
end

local function lootRows(m)
    local rows = {}
    for _, item in ipairs(ns.Ledger:Loot()) do
        if item.to == m.key then
            local name, link = GetItemInfo(item.item)
            rows[#rows + 1] = { dateText(item.at), (link or name or ("Item " .. item.item)) ..
                (item.how == "won" and item.roll and (", " .. item.roll) or ""), link = "item:" .. item.item }
            if #rows >= 8 then break end
        end
    end
    if #rows == 0 then rows[1] = dim("Nothing won yet") end
    return rows
end

fillDrawer = function(m)
    local changed = drawer.member == nil or drawer.member.key ~= m.key
    drawer.member = m
    drawer.name:SetText(m.name or m.key)
    drawer.name:SetTextColor(classColor(m.class))
    local coords = CLASS_ICON_TCOORDS and m.class and CLASS_ICON_TCOORDS[m.class]
    drawer.icon:SetShown(coords ~= nil)
    if coords then drawer.icon:SetTexCoord(coords[1], coords[2], coords[3], coords[4]) end
    drawer.sub:SetText("Level " .. tostring(m.level or "?") .. " " .. className(m.class) .. ", " .. (m.rank or DASH))
    if m.online then
        drawer.status:SetText(m.zone and ("Online, " .. m.zone) or "Online")
    else
        drawer.status:SetText("Last online, " .. lastText(m))
    end
    local S = drawer.sections
    S.general.data = generalRows(m)
    S.gear.data = gearRows(m)
    S.raids.data = raidRows(m)
    S.loot.data = lootRows(m)
    local officer = ns.Ledger:IsOfficerKey(ns:PlayerKey())
    local off = S.officer
    off.shown = officer
    off.data = {}
    if officer then
        local main = ns.Ledger:MainOf(m.key)
        off.isMain = #ns.Ledger:AltsOf(m.key) > 0
        if off.isMain then
            off.altCheck:SetChecked(true)
            off.altCheck:Disable()
            off.altLabel:SetText(UI.Hex("dim") .. "Main|r")
        else
            off.altCheck:Enable()
            off.altLabel:SetText("Alt character")
            if changed then
                off.error = nil
                off.altCheck:SetChecked(main ~= nil)
            elseif main then
                off.altCheck:SetChecked(true)
            end
        end
        if changed or not off.mainBox:HasFocus() then
            off.mainBox:SetText(main and UI.MemberName(main) or "")
        end
        local linked = ns.Bridge and ns.Bridge:DiscordName(m.key)
        off.noteText = not linked and "Discord not linked yet" or nil
        off.noteTip = not linked and "To link, the member types /link in the guild's Discord, then enters the "
            .. "code it gives with /ghost link in game." or nil
    end
    layoutDrawer()
end

------------------------------------------------------------------------------------------------------------
-- Rows
------------------------------------------------------------------------------------------------------------

-- Clicking a member opens the drawer on them, and clicking the same member again closes it.
-- The game's own guild member menu, the one its guild roster opens on a right click, needs the member's club
-- record, so the record is looked up by name among the guild's club members. When the client has no such menu
-- the older guild menu is tried, and failing that a short menu of Whisper and Invite.
local function clubMember(m)
    local clubId = C_Club and C_Club.GetGuildClubId and C_Club.GetGuildClubId()
    if not clubId or not C_Club.GetClubMembers then return nil end
    for _, id in ipairs(C_Club.GetClubMembers(clubId) or {}) do
        local info = C_Club.GetMemberInfo(clubId, id)
        if info and info.name and (info.name == m.name or info.name:gsub("%-.*$", "") == m.name) then
            return info, clubId
        end
    end
end

-- Rank changes go through the game's own promote and demote, one step at a time, so the game's permissions hold:
-- only ranks below the player's own are offered, and only the directions the player's rank allows. The game's
-- guild event log records each change, which the Officers page shows. Parker, 2026-12-10.
local function rankName(index)
    local name = ns.GuildControlGetRankName and ns.GuildControlGetRankName(index + 1)
    if name and name ~= "" then return name end
    for _, other in ipairs(ns.Roster:GetMembers() or {}) do
        if other.rankIndex == index and other.rank then return other.rank end
    end
    return "Rank " .. (index + 1)
end

local function setRank(m, to)
    local step = to < m.rankIndex and ns.GuildPromote or ns.GuildDemote
    if not step then return end
    for _ = 1, math.abs(to - m.rankIndex) do step(m.name or m.key) end
    ns:Print((to < m.rankIndex and "Promoted " or "Demoted ") .. (m.name or m.key) .. " to " .. rankName(to))
    if ns.Roster.RequestRoster then ns.Roster:RequestRoster() end
end

function UI._rankItems(m)
    local canUp = ns.CanGuildPromote and ns.CanGuildPromote() and ns.GuildPromote and true
    local canDown = ns.CanGuildDemote and ns.CanGuildDemote() and ns.GuildDemote and true
    if not (canUp or canDown) or not m or not m.rankIndex then return nil end
    local me = ns.Roster:Get(ns:PlayerKey())
    local mine = me and me.rankIndex
    if not mine or m.rankIndex <= mine then return nil end
    local last = ns.GuildControlGetNumRanks and (ns.GuildControlGetNumRanks() - 1) or 0
    for _, other in ipairs(ns.Roster:GetMembers() or {}) do
        if other.rankIndex and other.rankIndex > last then last = other.rankIndex end
    end
    local items = {}
    for index = mine + 1, last do
        local up = index < m.rankIndex
        if index == m.rankIndex or (up and canUp) or (not up and canDown) then
            items[#items + 1] = { rankName(index), function()
                if index ~= m.rankIndex then setRank(m, index) end
            end, checked = index == m.rankIndex }
        end
    end
    return #items > 1 and items or nil
end

-- One right-click shows everything: the game's own player menu (whisper, invite, target and the rest), with an
-- officer's GHOST choices added at its foot through the menu system's ModifyMenu. A client without that gets
-- GHOST's choices with Whisper and Invite, and the game's menu one click away. Parker, 2026-12-10.
local GAME_MENUS = { "MENU_UNIT_COMMUNITIES_GUILD_MEMBER", "MENU_UNIT_GUILD" }
local extra, hooked

local function hookGameMenu()
    if hooked then return true end
    if not (Menu and Menu.ModifyMenu) then return false end
    hooked = true
    for _, tag in ipairs(GAME_MENUS) do
        Menu.ModifyMenu(tag, function(_, root)
            local items = extra
            extra = nil
            if not items then return end
            if root.CreateDivider then root:CreateDivider() end
            UI.BuildMenu(root, items)
        end)
    end
    return true
end

local function officerItems(m)
    if not ns.Ledger:IsOfficerKey(ns:PlayerKey()) then return nil end
    local main = ns.Ledger:MainOf(m.key)
    local items = { { "GHOST", nil, title = true },
        { main and ("Change main, " .. UI.MemberName(main)) or "Set as alt of…",
            function() UI:PickMain(m.key) end } }
    if main then
        items[#items + 1] = { "Clear main", function() ns.Ledger:Add("alt.set", { m = m.key }) end }
    end
    local trial = ns.Ledger:State().trials[m.key]
    if not trial or trial.st == "approved" or trial.st == "kept" then
        items[#items + 1] = { "Start trial", function()
            ns.Ledger:Add("trial", { m = m.key, op = "start" })
        end }
    end
    local ranks = UI._rankItems(m)
    if ranks then items[#items + 1] = { "Rank", sub = ranks } end
    return items
end

-- The game's player menu for a member, true when it opened.
local function gameMenu(row)
    if not UnitPopup_OpenMenu then return false end
    local m = row.member
    local info, clubId = clubMember(m)
    if info then
        local ok = pcall(UnitPopup_OpenMenu, "COMMUNITIES_GUILD_MEMBER", {
            clubMemberInfo = info, clubInfo = C_Club.GetClubInfo(clubId), clubId = clubId,
            guid = info.guid, name = info.name, isMobile = info.isRemoteChat, owner = row,
        })
        if ok then return true end
    end
    return pcall(UnitPopup_OpenMenu, "GUILD", { name = m.name or m.key, owner = row }) and true or false
end

local function memberMenu(row)
    local m = row.member
    local name = m.name or m.key
    local items = officerItems(m)
    if hookGameMenu() then
        extra = items
        local opened = gameMenu(row)
        extra = nil
        if opened then return end
    elseif not items and gameMenu(row) then
        return
    end
    items = items or { { name, nil, title = true } }
    items[#items + 1] = { "Whisper", function() if ChatFrame_SendTell then ChatFrame_SendTell(name) end end }
    items[#items + 1] = { "Invite", function()
        if C_PartyInfo and C_PartyInfo.InviteUnit then C_PartyInfo.InviteUnit(name) end
    end }
    if UnitPopup_OpenMenu and not hookGameMenu() then
        items[#items + 1] = { "Guild menu", function() gameMenu(row) end }
    end
    UI:Menu(row, items)
end
UI._memberMenu = memberMenu

local function onRowClick(row, button)
    local m = row.member
    if not m then return end
    if button == "RightButton" then return memberMenu(row) end
    if selected == m.key and drawer:IsOpen() then
        drawer:Close()
        return
    end
    selected = m.key
    fillDrawer(m)
    drawer:Open()
    showCoveredHeaders(false)
    updateSelection()
end

local function setupRow(row)
    row.cells = {}
    for _, col in ipairs(COLUMNS) do
        local fs = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        fs:SetWordWrap(false)
        fs:SetJustifyH(col.center and "CENTER" or "LEFT")
        placeInColumn(fs, row, col, 4)
        row.cells[col.key] = fs
    end

    -- The blue bar is the friends list's own hover highlight, and a selected row takes a faint gold tint.
    local hover = row:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetTexture("Interface\\FriendsFrame\\UI-FriendsFrame-HighlightBar-Blue")
    hover:SetBlendMode("ADD")

    -- Every other row is a shade lighter, as in the mockup, so a long line is easy to follow across.
    row.stripe = row:CreateTexture(nil, "BACKGROUND", nil, -1)
    row.stripe:SetAllPoints()
    row.stripe:SetColorTexture(1, 1, 1, 0.05)

    row.selected = row:CreateTexture(nil, "BACKGROUND")
    row.selected:SetAllPoints()
    row.selected:SetColorTexture(1, 0.82, 0, 0.15)
    row.selected:Hide()

    row:SetScript("OnEnter", tooltip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- Clicking a role cell opens its picker for the member themself or an officer, and passes any other click on.
    for _, field in ipairs({ "main", "off" }) do
        local cell = row.cells[field == "main" and "role" or "off"]
        local pick = CreateFrame("Button", nil, row)
        pick:SetPoint("TOPLEFT", cell, "TOPLEFT", -4, 0)
        pick:SetPoint("BOTTOMRIGHT", cell, "BOTTOMRIGHT", 0, 0)
        pick:SetHeight(ROW_HEIGHT)
        pick:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        pick:SetScript("OnClick", function(self, button)
            local m = row.member
            if m and button == "LeftButton" and canSetRoles(m) then
                rolePicker(self, m, field)
            else
                onRowClick(row, button)
            end
        end)
        pick:SetScript("OnEnter", function()
            local m = row.member
            if m and canSetRoles(m) and m.key ~= ns:PlayerKey() then
                cell:SetText((field == "main" and row.roleText or row.offText) .. ARROW)
            end
            tooltip(row)
        end)
        pick:SetScript("OnLeave", function()
            local m = row.member
            if m and m.key ~= ns:PlayerKey() then
                cell:SetText(field == "main" and row.roleText or row.offText)
            end
            GameTooltip:Hide()
        end)
    end
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", onRowClick)

end

local function fillRow(row, m)
    row.member = m
    local stripes = not (ns.char and ns.char.look and ns.char.look.stripes == false)
    row.stripe:SetShown(stripes and (m.rowIndex or 0) % 2 == 0)
    local c = row.cells
    c.name:SetText((m.name or m.key) .. (ns.Ledger:MainOf(m.key) and " |cff808080Alt|r" or ""))
    c.name:SetTextColor(classColor(m.class))
    c.class:SetText(className(m.class))
    -- Roles show with the group finder's mark. A member's own row carries an arrow to pick, and officers get the
    -- arrow on any row the mouse is over.
    local roles = UI.RoleOf(m.key) or {}
    local function roleText(role, empty)
        if not role then return empty end
        return UI.RoleIcon(role, 12) .. " " .. UI.ROLE_TEXT[role]
    end
    row.roleText = roleText(roles.main, "?")
    row.offText = roleText(roles.off, "N/A")
    -- Offline members read fainter, as the design shows them.
    row:SetAlpha(m.online and 1 or 0.6)
    local mine = m.key == ns:PlayerKey()
    local arrow = mine and ARROW or ""
    c.role:SetText(row.roleText .. arrow)
    c.off:SetText(row.offText .. arrow)
    if roles.main then c.role:SetTextColor(1, 1, 1) else c.role:SetTextColor(0.6, 0.6, 0.6) end
    if roles.off then c.off:SetTextColor(1, 1, 1) else c.off:SetTextColor(0.6, 0.6, 0.6) end
    c.rank:SetText(m.rank or DASH)
    c.level:SetText(m.level and tostring(m.level) or DASH)
    c.gear:SetText(ilvlText(m))
    if m.hasGhost then
        -- Good when the member's copy is as new as any the guild has heard of, Old when a guildmate runs a newer one.
        local comm = ns.Comm
        local av = m.key == ns:PlayerKey() and ns.version or (comm and comm.versions[m.key]) or m.ghostVersion
        local newest = (comm and comm.newestVersion) or ns.version
        if comm and av and comm.CompareVersions(av, newest) < 0 then
            c.ghost:SetText("Old")
            c.ghost:SetTextColor(1, 0.55, 0.1)
        else
            c.ghost:SetText("Yes")
            c.ghost:SetTextColor(0.25, 1, 0.25)
        end
    else
        c.ghost:SetText("No")
        c.ghost:SetTextColor(0.6, 0.6, 0.6)
    end
    local attended, counted = ns.Ledger:Attendance(m.key)
    c.att:SetText(counted > 0 and (math.floor(attended * 100 / counted + 0.5) .. "%") or DASH)
    -- A guild on any other loot rule sees no points at all.
    c.pts:SetText(ns.Ledger:UsesDKP() and tostring(ns.Ledger:DKP()[m.key] or 0) or DASH)
    c.team:SetText(teamText(m.key))
    c.dc:SetText(m.discord and "Linked" or "Not linked")
    if m.discord then c.dc:SetTextColor(0.25, 1, 0.25) else c.dc:SetTextColor(0.6, 0.6, 0.6) end
    c.last:SetText(lastText(m))
    if m.online then c.last:SetTextColor(0.25, 1, 0.25) else c.last:SetTextColor(0.6, 0.6, 0.6) end
    -- Offline members fade a little, the way the game's own guild list greys them.
    row:SetAlpha(m.online and 1 or 0.7)
    row.selected:SetShown(m.key == selected)
end

------------------------------------------------------------------------------------------------------------
-- Header
------------------------------------------------------------------------------------------------------------

local function updateHeaders()
    for _, h in ipairs(headers) do
        local place, dir
        for i, s in ipairs(sorts) do
            if s.key == h.key then place, dir = i, s.dir end
        end
        h.arrow:SetShown(place ~= nil)
        -- The arrow sits just after the label, which in a centred column is half the spare room in.
        local tw = h.text:GetStringWidth() or 0
        local bw = h.text:GetWidth() or tw
        local x = h.col.center and (bw + tw) / 2 or tw
        h.arrow:ClearAllPoints()
        h.arrow:SetPoint("LEFT", h.text, "LEFT", math.min(x, bw - 6) + 2, 0)
        if dir then
            -- The texture's arrow points down, so an ascending sort flips it to point up.
            if dir > 0 then h.arrow:SetTexCoord(0, 0.5625, 1, 0) else h.arrow:SetTexCoord(0, 0.5625, 0, 1) end
        end
        h.order:SetShown(place ~= nil and #sorts > 1)
        h.order:SetText(place or "")
    end
end

local refresh

local function headerTooltip(h)
    GameTooltip:SetOwner(h, "ANCHOR_BOTTOM")
    GameTooltip:AddLine(h.col.label)
    local state = "Click, sort"
    for i, s in ipairs(sorts) do
        if s.key == h.key then
            state = (s.dir > 0 and "Ascending" or "Descending") .. (#sorts > 1 and (", sort " .. i) or "")
        end
    end
    GameTooltip:AddLine(h.col.tip .. ", " .. state, 1, 1, 1)
    GameTooltip:Show()
end

local function buildHeader()
    local bar = CreateFrame("Frame", nil, page)
    bar:SetPoint("TOPLEFT", 0, 0)
    bar:SetPoint("TOPRIGHT", -16, 0)
    bar:SetHeight(HEADER_HEIGHT)
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(1, 1, 1, 0.06)

    for _, col in ipairs(COLUMNS) do
        local h = CreateFrame("Button", nil, bar)
        h:SetHeight(HEADER_HEIGHT)
        edges(h, bar, col, 0, 0)
        h.key, h.col = col.key, col

        h.text = h:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        h.text:SetWordWrap(false)
        h.text:SetJustifyH(col.center and "CENTER" or "LEFT")
        h.text:SetPoint("LEFT", 4, 0)
        h.text:SetPoint("RIGHT", -2, 0)
        h.text:SetText(col.label)

        h.arrow = h:CreateTexture(nil, "ARTWORK")
        h.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
        h.arrow:SetSize(9, 8)
        h.arrow:SetPoint("LEFT", h.text, "LEFT", 0, 0)
        h.arrow:Hide()

        h.order = h:CreateFontString(nil, "ARTWORK", "GameFontNormalSmall")
        h.order:SetPoint("LEFT", h.arrow, "RIGHT", 1, -3)
        h.order:Hide()

        local hl = h:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.08)

        h:SetScript("OnClick", function()
            cycleSort(col.key)
            refresh()
            headerTooltip(h)
        end)
        h:SetScript("OnEnter", headerTooltip)
        h:SetScript("OnLeave", function() GameTooltip:Hide() end)
        headers[#headers + 1] = h
    end
    return bar
end

------------------------------------------------------------------------------------------------------------
-- Refresh
------------------------------------------------------------------------------------------------------------

refresh = function()
    if not page then return end
    if not page:IsVisible() then
        dirty = true
        return
    end
    dirty = false

    local roster = ns.Roster
    local members = roster and roster.GetMembers and roster:GetMembers() or {}
    local list, online = {}, 0
    for _, m in ipairs(members) do
        if m.online then online = online + 1 end
        if matches(m) and onTeam(m) and (m.online or not (ns.char and ns.char.hideOffline))
            and (not inactiveOnly or (not m.online and (m.lastOnline or 0) >= inactiveAfter())) then
            list[#list + 1] = m
        end
    end
    table.sort(list, compare)
    for i, m in ipairs(list) do m.rowIndex = i end

    scrollBox:SetDataProvider(CreateDataProvider(list), ScrollBoxConstants.RetainScrollPosition)
    page.online:SetText(online .. " online")
    emptyText:SetShown(#list == 0)
    emptyText:SetText(inactiveOnly and "No inactive members" or query ~= "" and "No matches" or "No members")
    if page.recs then page.recs:Refresh() end
    updateHeaders()

    -- A member who left while the drawer showed them closes it, and one who changed is shown again.
    if selected and drawer:IsOpen() then
        local m = roster and roster.Get and roster:Get(selected)
        if m then fillDrawer(m) else drawer:Close() end
    end
end

local function closeDrawer()
    if drawer and drawer:IsOpen() then drawer:Close() end
end

local function build(container, toolbar)
    page = container

    local search = UI:CreateSearchBox(page, "Search members", function(text)
        query = text
        refresh()
    end)

    -- Online only and the team pick sit beside the search, as in the design; officers' buttons sit on the right.
    local hide = CreateFrame("CheckButton", nil, toolbar, "UICheckButtonTemplate")
    hide:SetSize(24, 24)
    hide:SetPoint("LEFT", search, "RIGHT", 10, 0)
    hide:SetChecked(ns.char and ns.char.hideOffline or false)
    local hideLabel = UI:Text(toolbar, "GameFontHighlight", "Online only")
    hideLabel:SetPoint("LEFT", hide, "RIGHT", 2, 0)
    hide:SetScript("OnClick", function(self)
        if ns.char then ns.char.hideOffline = self:GetChecked() and true or nil end
        refresh()
    end)
    local teams = UI:Dropdown(toolbar, 140, function()
        local list = { { false, "All teams" } }
        local named = {}
        for id, t in pairs(ns.Ledger:State().teams or {}) do named[#named + 1] = { id, t.name } end
        table.sort(named, function(a, b) return a[2] < b[2] end)
        for _, t in ipairs(named) do list[#list + 1] = t end
        return list
    end, function(id)
        teamFilter = id or nil
        refresh()
    end)
    teams:SetPoint("LEFT", hideLabel, "RIGHT", 12, 0)
    teams:SetValue(false)

    local inactive = UI:Button(toolbar, "Inactive members", 130, function(self)
        inactiveOnly = not inactiveOnly
        self:SetText(inactiveOnly and "All members" or "Inactive members")
        refresh()
    end)
    inactive:SetPoint("RIGHT", -8, 0)
    inactive:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Offline " .. (ns.Ledger and ns.Ledger:InactiveDays() or 30) .. " days or more", 1, 1, 1)
        GameTooltip:Show()
    end)
    inactive:SetScript("OnLeave", GameTooltip_Hide)
    local invite = UI:Button(toolbar, "Invite a player", 120, function() UI:InvitePlayer() end)
    invite:SetPoint("RIGHT", inactive, "LEFT", -6, 0)
    local recommend = UI.AddRecommendButton(toolbar, inactive)
    recommend:ClearAllPoints()
    recommend:SetPoint("RIGHT", -8, 0)
    page.online = UI:Text(toolbar, "GameFontDisable")
    local function officerTools()
        local officer = ns.Ledger:IsOfficerKey(ns:PlayerKey())
        inactive:SetShown(officer)
        invite:SetShown(officer)
        recommend:SetShown(not officer)
        page.online:ClearAllPoints()
        page.online:SetPoint("RIGHT", officer and invite or recommend, "LEFT", -12, 0)
    end
    page:HookScript("OnShow", officerTools)
    officerTools()

    local header = buildHeader()

    scrollBox = CreateFrame("Frame", nil, page, "WowScrollBoxList")
    scrollBox:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -2)
    scrollBox:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -16, 0)
    page.recs = UI.RosterRecommendations(page, function(height)
        scrollBox:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -16, height > 0 and height + 6 or 0)
    end)

    local barTemplate = UI.HasTemplate("MinimalScrollBar") and "MinimalScrollBar" or "WowTrimScrollBar"
    local bar = CreateFrame("EventFrame", nil, page, barTemplate)
    bar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 6, 0)
    bar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 6, 0)

    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(ROW_HEIGHT)
    view:SetElementInitializer("Button", function(row, member)
        if not row.cells then setupRow(row) end
        fillRow(row, member)
    end)
    ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, bar, view)

    emptyText = page:CreateFontString(nil, "ARTWORK", "GameFontDisableLarge")
    emptyText:SetPoint("CENTER")
    emptyText:Hide()

    buildDrawer()

    -- Clicking empty space in the list closes the drawer. The rows, headers and drawer take their own clicks
    -- first, so only a click on nothing reaches the page.
    page:EnableMouse(true)
    page:SetScript("OnMouseDown", closeDrawer)
    scrollBox:HookScript("OnMouseDown", closeDrawer)

    page:HookScript("OnShow", function()
        if dirty then refresh() end
    end)
    ns.RegisterCallback(owner, "ROSTER_UPDATED", refresh)
    ns.RegisterCallback(owner, "LEDGER_UPDATED", refresh)
    ns.RegisterCallback(owner, "LOOK_CHANGED", refresh)
    refresh()
end

UI:RegisterPage({ key = "roster", label = "Roster", order = 20, build = build })

-- ShowMember opens the Roster with one member in the drawer, for links from other pages.
function UI:ShowMember(key)
    UI:ShowPage("roster")
    local m = ns.Roster:Get(key)
    if not m or not drawer then return end
    selected = key
    fillDrawer(m)
    drawer:Open()
    showCoveredHeaders(false)
    updateSelection()
end

-- PickMain asks an officer which member an alt belongs to: a name box, and up to eight members matching it.
-- Members already tied as alts aren't offered, since a main is never itself an alt.
function UI:PickMain(altKey)
    local dlg = UI:Dialog("Main for " .. UI.MemberName(altKey), 320, 280)
    local box = UI:EditBox(dlg.body, nil, 200)
    box:SetPoint("TOPLEFT", 4, -4)
    box:SetFocus()
    local rows = {}
    local function fill()
        local q = strtrim(box:GetText() or ""):lower()
        local found = {}
        for _, m in ipairs(ns.Roster:GetMembers()) do
            local name = (m.name or m.key)
            if m.key ~= altKey and not ns.Ledger:MainOf(m.key) and (q == "" or name:lower():find(q, 1, true)) then
                found[#found + 1] = m
            end
        end
        table.sort(found, function(a, b) return (a.name or a.key) < (b.name or b.key) end)
        for i = 1, 8 do
            local m = found[i]
            local r = rows[i]
            if not r then
                r = UI:Button(dlg.body, "", 280)
                r:SetHeight(20)
                r:SetPoint("TOPLEFT", box, "BOTTOMLEFT", -4, -6 - (i - 1) * 22)
                rows[i] = r
            end
            r:SetShown(m ~= nil)
            if m then
                r:SetText((m.name or m.key) .. ", " .. (m.rank or ""))
                r:SetScript("OnClick", function()
                    if ns.Ledger:Add("alt.set", { m = altKey, main = m.key }) then
                        UI:CloseDialog()
                    else
                        UI:DialogError(dlg, "Not saved, has alts of its own")
                    end
                end)
            end
        end
    end
    box:SetScript("OnTextChanged", fill)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
    fill()
end
