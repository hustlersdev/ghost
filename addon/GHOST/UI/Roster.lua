-- The Roster page lists the guild's members from ns.Roster in a table whose header stays put while the rows
-- scroll. Sorts stack the way the design describes, hovering a row shows a tooltip shaped like the game's
-- player tooltip, and clicking one opens the member in a drawer.

local ADDON, ns = ...
local UI = ns.UI

local ROW_HEIGHT = 18
local HEADER_HEIGHT = 20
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
    { key = "level", label = "Lvl",         tip = "Character level",        width = 34,  center = true },
    { key = "class", label = "Class",       tip = "Character class",        width = 46,  center = true },
    { key = "name",  label = "Name",        tip = "Character name",         width = 132 },
    { key = "zone",  label = "Zone",        tip = "Where an online member is", width = 110 },
    { key = "rank",  label = "Rank",        tip = "Guild rank",             width = 92 },
    { key = "note",  label = "Note",        tip = "Guild note · officer note in orange for officers" },
    { key = "role",  label = "Main role",   tip = "Tank, healer or damage", width = 76 },
    { key = "off",   label = "Off spec",    tip = "Second role the class can fill", width = 68 },
    { key = "team",  label = "Teams",       tip = "Raid teams the member is on", width = 100 },
    { key = "gear",  label = "Gear",        tip = "Average item level",     width = 44,  center = true },
    { key = "att",   label = "Att.",        tip = "Attendance over every recorded night", width = 40, center = true },
    { key = "ghost", label = "GHOST",       tip = "GHOST installed",        width = 56,  center = true },
    { key = "last",  label = "Last online", tip = "Last time online",       width = 84 },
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
    if s < 3600 then return math.max(1, math.floor(s / 60)) .. " min" end
    if s < 86400 then return math.floor(s / 3600) .. " h" end
    if s < 86400 * 60 then return math.floor(s / 86400) .. " d" end
    return math.floor(s / (86400 * 30)) .. " mo"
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
    note  = function(m) return (m.note or ""):lower() end,
    team  = function(m) return teamText(m.key):lower() end,
    zone  = function(m) return m.online and (m.zone or ""):lower() or "~" end,
    att   = function(m)
        local a, n = ns.Ledger:Attendance(m.key)
        return n > 0 and a / n or -1
    end,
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
    for _, role in ipairs(UI.CLASS_ROLES[m.class or ""] or { "tank", "healer", "damage" }) do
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

-- An officer can hide officer notes on this page, for streaming or sharing the screen.
local function showOfficerNotes()
    return not (ns.char and ns.char.hideOfficerNotes)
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

local page, scrollBox, drawer, countText, emptyText, showCoveredHeaders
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
    if m.officerNote and m.officerNote ~= "" and showOfficerNotes() then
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

local DETAILS = {
    { key = "ilvl",  label = "Item level" },
    { key = "ghost", label = "GHOST" },
    { key = "profs", label = "Professions" },
}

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

local function buildDrawer()
    drawer = UI:CreateDrawer(page, DRAWER_WIDTH)
    local c = drawer.content

    drawer.name = c:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    drawer.name:SetPoint("TOPLEFT", 0, -2)
    drawer.name:SetPoint("RIGHT", -24, 0)
    drawer.name:SetJustifyH("LEFT")
    drawer.name:SetWordWrap(false)

    drawer.sub = c:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    drawer.sub:SetPoint("TOPLEFT", drawer.name, "BOTTOMLEFT", 0, -6)
    drawer.sub:SetPoint("RIGHT")
    drawer.sub:SetJustifyH("LEFT")

    drawer.status = c:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    drawer.status:SetPoint("TOPLEFT", drawer.sub, "BOTTOMLEFT", 0, -4)
    drawer.status:SetPoint("RIGHT")
    drawer.status:SetJustifyH("LEFT")

    -- Each label sits under the value before it, because the professions value can run to several lines.
    drawer.values = {}
    local above, x, gap = drawer.status, 0, -16
    for _, d in ipairs(DETAILS) do
        local label = c:CreateFontString(nil, "ARTWORK", "GameFontNormal")
        label:SetPoint("TOPLEFT", above, "BOTTOMLEFT", x, gap)
        label:SetWidth(96)
        label:SetJustifyH("LEFT")
        label:SetText(d.label)
        local value = c:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        value:SetPoint("TOPLEFT", label, "TOPRIGHT", 8, 0)
        value:SetPoint("RIGHT", c, "RIGHT")
        value:SetJustifyH("LEFT")
        value:SetJustifyV("TOP")
        drawer.values[d.key] = value
        above, x, gap = value, -104, -8
    end

    drawer.onClose = function()
        selected = nil
        updateSelection()
        showCoveredHeaders(true)
    end
end

local function fillDrawer(m)
    drawer.name:SetText(m.name or m.key)
    drawer.name:SetTextColor(classColor(m.class))
    drawer.sub:SetText("Level " .. tostring(m.level or "?") .. " " .. className(m.class) .. " · " .. (m.rank or DASH))
    if m.online then
        drawer.status:SetText(m.zone and ("Online · " .. m.zone) or "Online")
    else
        drawer.status:SetText("Last online · " .. lastText(m))
    end
    drawer.values.ilvl:SetText(m.ilvl and string.format("%.1f", m.ilvl) or DASH)
    drawer.values.ghost:SetText(m.hasGhost and (m.ghostVersion or "Installed") or "Not installed")
    local profs = {}
    for _, p in ipairs(m.professions or {}) do
        profs[#profs + 1] = tostring(p.name) .. (p.skill and (" " .. p.skill) or "")
    end
    drawer.values.profs:SetText(#profs > 0 and table.concat(profs, "\n") or DASH)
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

local function memberMenu(row)
    local m = row.member
    local name = m.name or m.key
    if UnitPopup_OpenMenu then
        local info, clubId = clubMember(m)
        if info then
            local ok = pcall(UnitPopup_OpenMenu, "COMMUNITIES_GUILD_MEMBER", {
                clubMemberInfo = info, clubInfo = C_Club.GetClubInfo(clubId), clubId = clubId,
                guid = info.guid, name = info.name, isMobile = info.isRemoteChat, owner = row,
            })
            if ok then return end
        end
        if pcall(UnitPopup_OpenMenu, "GUILD", { name = name, owner = row }) then return end
    end
    UI:Menu(row, {
        { name, nil, title = true },
        { "Whisper", function() ChatFrame_SendTell(name) end },
        { "Invite", function()
            if C_PartyInfo and C_PartyInfo.InviteUnit then C_PartyInfo.InviteUnit(name) end
        end },
    })
end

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

    -- The class shows as its icon, the way the game's own roster shows it, with the name in the tooltip.
    row.classIcon = row:CreateTexture(nil, "ARTWORK")
    row.classIcon:SetSize(16, 16)
    row.classIcon:SetTexture("Interface\\WorldStateFrame\\Icons-Classes")
    row.classIcon:SetPoint("CENTER", row.cells.class, "CENTER", 0, 0)
end

local function fillRow(row, m)
    row.member = m
    local stripes = not (ns.char and ns.char.look and ns.char.look.stripes == false)
    row.stripe:SetShown(stripes and (m.rowIndex or 0) % 2 == 0)
    local c = row.cells
    c.name:SetText(m.name or m.key)
    c.name:SetTextColor(classColor(m.class))
    local coords = m.class and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[m.class]
    if coords then
        row.classIcon:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
        row.classIcon:Show()
        c.class:SetText("")
    else
        row.classIcon:Hide()
        c.class:SetText(className(m.class))
    end
    -- Roles show with the group finder's mark. A member's own row carries an arrow to pick, and officers get the
    -- arrow on any row the mouse is over.
    local roles = UI.RoleOf(m.key) or {}
    local function roleText(role, empty)
        if not role then return empty end
        return UI.RoleIcon(role, 12) .. " " .. UI.ROLE_TEXT[role]
    end
    row.roleText = roleText(roles.main, "?")
    row.offText = roleText(roles.off, #(UI.CLASS_ROLES[m.class or ""] or {}) > 1 and "?" or "N/A")
    local mine = m.key == ns:PlayerKey()
    local arrow = mine and ARROW or ""
    c.role:SetText(row.roleText .. arrow)
    c.off:SetText(row.offText .. arrow)
    if roles.main then c.role:SetTextColor(1, 1, 1) else c.role:SetTextColor(0.6, 0.6, 0.6) end
    if roles.off then c.off:SetTextColor(1, 1, 1) else c.off:SetTextColor(0.6, 0.6, 0.6) end
    c.rank:SetText(m.rank or DASH)
    c.zone:SetText(m.online and (m.zone or DASH) or "")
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
            c.ghost:SetText("Good")
            c.ghost:SetTextColor(0.25, 1, 0.25)
        end
    else
        c.ghost:SetText("Missing")
        c.ghost:SetTextColor(1, 0.3, 0.3)
    end
    local note = m.note or ""
    if m.officerNote and m.officerNote ~= "" and showOfficerNotes() then
        note = (note ~= "" and (note .. "  ") or "") .. "|cffff9933" .. m.officerNote .. "|r"
    end
    c.note:SetText(note)
    c.note:SetTextColor(0.8, 0.8, 0.8)
    local attended, counted = ns.Ledger:Attendance(m.key)
    c.att:SetText(counted > 0 and (math.floor(attended * 100 / counted + 0.5) .. "%") or DASH)
    c.team:SetText(teamText(m.key))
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
    local state = "Click · sort"
    for i, s in ipairs(sorts) do
        if s.key == h.key then
            state = (s.dir > 0 and "Ascending" or "Descending") .. (#sorts > 1 and (" · sort " .. i) or "")
        end
    end
    GameTooltip:AddLine(h.col.tip .. " · " .. state, 1, 1, 1)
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
        if matches(m) and (m.online or not (ns.char and ns.char.hideOffline)) then list[#list + 1] = m end
    end
    table.sort(list, compare)
    for i, m in ipairs(list) do m.rowIndex = i end

    scrollBox:SetDataProvider(CreateDataProvider(list), ScrollBoxConstants.RetainScrollPosition)
    countText:SetText(#members .. " members · " .. online .. " online")
    emptyText:SetShown(#list == 0)
    emptyText:SetText(query ~= "" and "No matches" or "No members")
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

    UI:CreateSearchBox(page, "Search members", function(text)
        query = text
        refresh()
    end)
    countText = toolbar:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    countText:SetPoint("RIGHT", -8, 0)

    -- Hide offline sits beside the count and is remembered for the character.
    local hide = CreateFrame("CheckButton", nil, toolbar, "UICheckButtonTemplate")
    hide:SetSize(24, 24)
    hide:SetChecked(ns.char and ns.char.hideOffline or false)
    local hideLabel = UI:Text(toolbar, "GameFontNormalSmall", "Hide offline")
    hideLabel:SetPoint("RIGHT", countText, "LEFT", -16, 0)
    hide:SetPoint("RIGHT", hideLabel, "LEFT", -2, 0)
    hide:SetScript("OnClick", function(self)
        if ns.char then ns.char.hideOffline = self:GetChecked() and true or nil end
        refresh()
    end)

    -- Only officers see officer notes, so only they get the box that hides them.
    local hideNotes = CreateFrame("CheckButton", nil, toolbar, "UICheckButtonTemplate")
    hideNotes:SetSize(24, 24)
    hideNotes:SetChecked(ns.char and ns.char.hideOfficerNotes or false)
    local notesLabel = UI:Text(hideNotes, "GameFontNormalSmall", "Hide officer notes")
    notesLabel:SetPoint("RIGHT", hide, "LEFT", -14, 0)
    hideNotes:SetPoint("RIGHT", notesLabel, "LEFT", -2, 0)
    hideNotes:SetScript("OnClick", function(self)
        if ns.char then ns.char.hideOfficerNotes = self:GetChecked() and true or nil end
        refresh()
    end)
    page:HookScript("OnShow", function()
        hideNotes:SetShown(ns.Roster and ns.Roster.IsOfficer and ns.Roster:IsOfficer() or false)
    end)

    local header = buildHeader()

    scrollBox = CreateFrame("Frame", nil, page, "WowScrollBoxList")
    scrollBox:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -2)
    scrollBox:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -16, 0)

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
