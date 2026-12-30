local ADDON, ns = ...
local ChatFrame_SendTell = ns.ChatFrame_SendTell
local GetItemInfo = ns.GetItemInfo
local UI = ns.UI

local ROW_HEIGHT = 22
local HEADER_HEIGHT = 22
local BAR_ROOM = 16
local DRAWER_WIDTH = 600
local DRAWER_MIN, DRAWER_ONE_COLUMN = 300, 520
local DASH = "–"

local teamCache = setmetatable({}, { __mode = "k" })
local function teamList(key)
    local st = ns.Ledger:State()
    local cached = teamCache[st]
    if not cached or cached.gen ~= st.gen then
        local held = {}
        for _, t in pairs(st.teams or {}) do
            for k in pairs(t.members) do
                held[k] = held[k] or {}
                table.insert(held[k], t.name)
            end
        end
        for _, names in pairs(held) do table.sort(names) end
        cached = { gen = st.gen, held = held }
        teamCache[st] = cached
    end
    local held = cached.held
    return held[key] or {}
end

local function teamText(key)
    return table.concat(teamList(key), "|n")
end

local function teamCell(key)
    local names = teamList(key)
    return #names > 1 and (#names .. " teams") or names[1] or ""
end

local function anyMember(field)
    return function()
        for _, m in ipairs(ns.Roster and ns.Roster.GetMembers and ns.Roster:GetMembers() or {}) do
            if m[field] then return true end
        end
        return false
    end
end

local COLUMNS = {
    { key = "level", label = "Level",       tip = "Character level",        width = 42,  center = true },
    { key = "name",  label = "Name",        tip = "Character name",         width = 128 },
    { key = "class", label = "Class",       tip = "Character class",        width = 40,  center = true, fixed = true },
    { key = "role",  label = "Main role",   tip = "Tank, healer, melee or ranged", width = 78 },
    { key = "spec",  label = "MS",          tip = "Main spec from the class talent trees", width = 100 },
    { key = "rank",  label = "Rank",        tip = "Guild rank",             width = 92 },
    { key = "gear",  label = "Gear",        tip = "Average item level",     width = 42,  center = true,
      shown = anyMember("ilvl") },
    { key = "team",  label = "Teams",       tip = "Raid teams the member is on", width = 96 },
    { key = "zone",  label = "Zone",        tip = "Where the member is now", width = 116,
      shown = anyMember("zone") },
    { key = "att",   label = "Att.",        tip = "Attendance over every recorded night", width = 46, center = true },
    { key = "pts",   label = "Pts",         tip = "DKP: kills and attendance less loot", width = 42,
      center = true, shown = function() return ns.Ledger:GuildUsesDKP() end },
    { key = "dc",    label = "Discord",     tip = "Discord account link",   width = 76,  center = true,
      shown = anyMember("discord") },
    { key = "ghost", label = "GHOST",       tip = "GHOST installed",        width = 54,  center = true },
    { key = "last",  label = "Last online", tip = "Last time online",       width = 92 },
}

local listWidth = 0

local function layoutColumns(avail)
    avail = avail or listWidth
    local sig, total, grow = {}, 0, 0
    for _, col in ipairs(COLUMNS) do
        col.hidden = col.shown ~= nil and not col.shown() or nil
        col.base = col.base or col.width
        if not col.hidden then
            sig[#sig + 1] = col.key
            total = total + col.base
            if not col.fixed then grow = grow + col.base end
        end
    end
    local extra = (avail or 0) > 0 and (avail - total) or 0
    local left = 0
    for _, col in ipairs(COLUMNS) do
        col.left, col.right = nil, nil
        if not col.hidden then
            col.width = col.fixed and col.base or math.max(math.floor(col.base * 0.6),
                col.base + math.floor(extra * col.base / grow))
            col.left = left
            left = left + col.width
        end
    end
    for _, col in ipairs(COLUMNS) do
        if not col.hidden and (avail or 0) > 0 then col.right = math.max(left, avail) - col.left - col.width end
    end
    sig[#sig + 1] = math.floor(extra)
    return table.concat(sig, ",")
end

local function edges(region, parent, col, leftInset, rightInset)
    region:SetPoint("LEFT", parent, "LEFT", col.left + leftInset, 0)
    region:SetPoint("RIGHT", parent, "LEFT", col.left + col.width - rightInset, 0)
end

local function placeInColumn(region, parent, col, rightInset)
    edges(region, parent.inner or parent, col, 4, rightInset)
end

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

local function lastText(m)
    if m.online then return "Online" end
    local s = m.lastOnline
    if not s then return DASH end
    local function ago(n, unit) return n .. " " .. unit .. (n == 1 and "" or "s") .. " ago" end
    if s < 3600 then return ago(math.max(1, math.floor(s / 60)), "minute") end
    if s < 86400 then return ago(math.floor(s / 3600), "hour") end
    return ago(math.floor(s / 86400), "day")
end

local SORT_VALUE = {
    name  = function(m) return (m.name or m.key or ""):lower() end,
    class = function(m) return className(m.class):lower() end,
    role  = function(m) local r = UI.RoleOf(m.key) return r and ns.Ledger._role(r.main, m.class) or "zz" end,
    spec  = function(m) return (UI.SpecOf(m.key) or "~"):lower() end,
    rank  = function(m) return m.rankIndex or 99 end,
    level = function(m) return m.level or 0 end,
    gear  = function(m) return m.ilvl or -1 end,
    ghost = function(m) return m.hasGhost and 0 or 1 end,
    last  = function(m) if m.online then return -1 end return m.lastOnline or math.huge end,
    team  = function(m) return teamText(m.key):lower() end,
    zone  = function(m) return m.zone and m.zone:lower() or "~" end,
    dc    = function(m) return m.discord and m.discord:lower() or "~" end,
    att   = function(m)
        local a, n = ns.Ledger:Attendance(m.key)
        return n > 0 and a / n or -1
    end,
    pts   = function(m) return -(ns.Ledger:DKP()[m.key] or 0) end,
}

local sorts = {}

local sortValues = {}
local function sortValue(key, m)
    local byMember = sortValues[key]
    if not byMember then
        byMember = {}
        sortValues[key] = byMember
    end
    local v = byMember[m]
    if v == nil then
        v = SORT_VALUE[key](m)
        byMember[m] = v
    end
    return v
end

local function compare(a, b)
    if a.online ~= b.online then return a.online end
    for _, s in ipairs(sorts) do
        local va, vb = sortValue(s.key, a), sortValue(s.key, b)
        if va ~= vb then
            if s.dir > 0 then return va < vb end
            return va > vb
        end
    end
    local ra, rb = a.rankIndex or 99, b.rankIndex or 99
    if ra ~= rb then return ra < rb end
    local na, nb = sortValue("name", a), sortValue("name", b)
    if na ~= nb then return na < nb end
    return (a.key or "") < (b.key or "")
end

local ARROW = " |TInterface\\ChatFrame\\ChatFrameExpandArrow:10:10:0:-1|t"

local function canSetRoles(m)
    return m.key == ns:PlayerKey() or (ns.Ledger and ns.Ledger:IsOfficerKey(ns:PlayerKey()))
end

local function rolePicker(owner, m)
    local roles = UI.RoleOf(m.key) or {}
    local items = { { "Main role", nil, title = true } }
    for _, role in ipairs(UI.CLASS_ROLES[m.class or ""] or UI.ALL_ROLES) do
        items[#items + 1] = { UI.RoleIcon(role) .. " " .. UI.ROLE_TEXT[role], function()
            UI.Write("role.set", { m = m.key, main = role })
        end, checked = roles.main == role }
    end
    UI:Menu(owner, items)
end

local function specPicker(owner, m)
    local items = { { "Main spec", nil, title = true } }
    for _, item in ipairs(UI.SpecMenuItems(m.key, m.class, UI.Write)) do items[#items + 1] = item end
    UI:Menu(owner, items)
end

local function specText(m, can)
    local spec = UI.SpecOf(m.key)
    if spec then return UI.SpecText(m.class, spec, 12) end
    return UI.Hex("muted") .. (can and "Pick spec" or DASH) .. "|r"
end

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
local teamFilter
local inactiveOnly = false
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
    local fields = { m.name, className(m.class), m.rank, m.zone, m.note, (UI.SpecOf(m.key)) }
    for _, field in ipairs(fields) do
        if type(field) == "string" and field:lower():find(query, 1, true) then return true end
    end
    return false
end

local page, scrollBox, drawer, emptyText, showCoveredHeaders
local headers = {}
local listRows = {}
local columnsShown
local selected
local dirty = true
local owner = {}

function UI.MemberTooltip(frame, m)
    if not m then return end
    ns.TipOwner(frame)
    GameTooltip:AddLine(m.name or m.key, classColor(m.class))
    local guild = GetGuildInfo("player")
    if guild then GameTooltip:AddLine("<" .. guild .. "> " .. (m.rank or ""), 1, 1, 1) end
    GameTooltip:AddLine("Level " .. tostring(m.level or "?") .. " " .. UI.ClassText(m.class), 1, 1, 1)
    local spec, detected = UI.SpecOf(m.key)
    if spec then
        GameTooltip:AddLine("Main spec: " .. UI.SpecText(m.class, spec) .. (detected and " (detected)" or ""), 1, 1, 1)
    end
    if m.online and m.zone then GameTooltip:AddLine(m.zone, 1, 1, 1) end
    local gold = NORMAL_FONT_COLOR or { r = 1, g = 0.82, b = 0 }
    GameTooltip:AddDoubleLine("Item level", ilvlText(m), gold.r, gold.g, gold.b, 1, 1, 1)
    UI.PlayerTipLines(m.key)
    if m.note and m.note ~= "" then GameTooltip:AddLine(m.note, 0.8, 0.8, 0.8, true) end
    if m.officerNote and m.officerNote ~= "" and ns.Ledger:Allowed("readnotes") then
        GameTooltip:AddLine(m.officerNote, 1, 0.6, 0.2, true)
    end
    GameTooltip:Show()
end

local function tooltip(row)
    UI.MemberTooltip(row, row.member)
end

local function markRow(row)
    local m = row.member
    local on = m ~= nil and m.key == selected
    row.selected:SetShown(on)
    row.picked:SetShown(on)
    row:SetAlpha((on or m and m.online) and 1 or 0.7)
end

local function updateSelection()
    if scrollBox and scrollBox.ForEachFrame then
        scrollBox:ForEachFrame(markRow)
    end
end

local SLOT_NAMES = { [1] = "Head", [2] = "Neck", [3] = "Shoulder", [5] = "Chest", [6] = "Waist", [7] = "Legs",
    [8] = "Feet", [9] = "Wrist", [10] = "Hands", [11] = "Finger", [12] = "Finger", [13] = "Trinket", [14] = "Trinket",
    [15] = "Back", [16] = "Main hand", [17] = "Off hand", [18] = "Ranged" }
local SLOT_ORDER = { 1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12, 13, 14, 16, 17, 18 }
local ENCHANTABLE = { [1] = true, [3] = true, [5] = true, [7] = true, [8] = true, [9] = true, [10] = true,
    [15] = true, [16] = true }
local SECTIONS = { { "gear", "", col = 1, fixed = true }, { "general", view = "general" },
    { "notes", "Notes", view = "general" }, { "raids", "Attendance", view = "general" },
    { "attsum", view = "general", under = "raids" }, { "officer", "Officer", view = "general", closed = true },
    { "onote", "Officer note", view = "general", under = "officer", fixed = true }, { "loot", view = "loot" } }
local ATTENDANCE_LINES = 10
local GEAR_TABS = { { "gear", "Gear" }, { "wish", "Wishlist" } }
local NOTE_TABS = { { "ghost", "GHOST" }, { "blizz", "Blizzard" } }
local gearTab = "gear"
local VIEWS = { { "general", "General" }, { "loot", "Loot" } }
local drawerView = "general"
local PLAIN = { general = true, officer = true, attsum = true, notes = true, onote = true }
local COLUMN_GAP = 4
local drawerWidth = DRAWER_WIDTH
local columns = 2
local PICKS = 5

function showCoveredHeaders(show)
    if page and page.recs then
        page.recs:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", show and 0 or -drawerWidth, 0)
    end
    for _, h in ipairs(headers) do
        local col = h.col
        if col.hidden then
            h:Hide()
        elseif col.right then
            h:SetShown(show or col.right + col.width + 16 >= drawerWidth + 24)
        end
    end
end

local layoutDrawer, fillDrawer, noteEdit, fitWidth

local CLASS_ICONS = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"
local BOX_WIDTH = math.floor((DRAWER_WIDTH - 24 - COLUMN_GAP) / 2) - 20
local BAR_GUTTER = 20
local LABEL_WIDTH = 84
local INSET = 10
local EDGE_RIGHT = 12
local GRIP_X, CONTENT_INSET = -3, 12
local STRIP_ROOM = 15
local TAB_LEFT = 4

local CanGuildPromote = _G.CanGuildPromote or (C_GuildInfo and C_GuildInfo.CanGuildPromote)
local CanGuildDemote = _G.CanGuildDemote or (C_GuildInfo and C_GuildInfo.CanGuildDemote)
local MACRO_BYTES = 255
local fighting = false
local function inCombat() return fighting or InCombatLockdown() end

local function rankName(index)
    local name = GuildControlGetRankName and GuildControlGetRankName(index + 1)
    if name and name ~= "" then return name end
    for _, other in ipairs(ns.Roster:GetMembers() or {}) do
        if other.rankIndex == index and other.rank then return other.rank end
    end
    return "Rank " .. (index + 1)
end

function UI._rankChoices(m)
    if not m or not m.rankIndex then return nil end
    local canUp = not CanGuildPromote or CanGuildPromote() and true or false
    local canDown = not CanGuildDemote or CanGuildDemote() and true or false
    if not (canUp or canDown) then return nil end
    local me = ns.Roster:Get(ns:PlayerKey())
    local mine = me and me.rankIndex
    if not mine or m.rankIndex <= mine then return nil end
    local last = GuildControlGetNumRanks and (GuildControlGetNumRanks() - 1) or 0
    for _, other in ipairs(ns.Roster:GetMembers() or {}) do
        if other.rankIndex and other.rankIndex > last then last = other.rankIndex end
    end
    local out = {}
    for index = mine + 1, last do
        local up = index < m.rankIndex
        if index == m.rankIndex or (up and canUp) or (not up and canDown) then
            out[#out + 1] = { index, rankName(index) }
        end
    end
    return #out > 1 and out or nil
end

function UI._removeMacro(m)
    local name = tostring(m.gameName or m.key or "")
    if name == "" or name:find("[%c;\\/]") then return nil end
    return "/gremove " .. name
end

function UI._rankMacro(m, to)
    local name = m.gameName or m.key
    local line = (to < m.rankIndex and "/gpromote " or "/gdemote ") .. name
    local lines = {}
    for _ = 1, math.abs(to - m.rankIndex) do
        if (#lines + 1) * (#line + 1) - 1 > MACRO_BYTES then break end
        lines[#lines + 1] = line
    end
    return table.concat(lines, "\n"), #lines
end

local quiet
local function rankPattern(text)
    if type(text) ~= "string" then return nil end
    local escaped = text:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0")
    local pattern = escaped:gsub("%%s", "(.+)")
    return "^" .. pattern .. "$"
end

function UI._quietRankSteps(m, to)
    local skip = {}
    local step = to < m.rankIndex and -1 or 1
    for index = m.rankIndex + step, to - step, step do skip[rankName(index)] = true end
    quiet = { target = m.name or m.key, skip = skip, untilAt = GetTime() + 20 }
end

function UI._rankLineHidden(msg)
    if not quiet or type(msg) ~= "string" then return false end
    if GetTime() > quiet.untilAt then
        quiet = nil
        return false
    end
    for _, text in ipairs({ ERR_GUILD_PROMOTE_SSS, ERR_GUILD_DEMOTE_SSS }) do
        local pattern = rankPattern(text)
        local target, rank
        if pattern then target, rank = select(2, msg:match(pattern)) end
        if target and (target == quiet.target or target:match("^([^%-]+)") == quiet.target) then
            return quiet.skip[rank] == true
        end
    end
    return false
end

if ns.AddMessageEventFilter then
    ns.AddMessageEventFilter("CHAT_MSG_SYSTEM", function(_, _, msg) return UI._rankLineHidden(msg) end)
end

local function buildDrawer()
    drawerWidth = UI.Size("roster.drawer") or DRAWER_WIDTH
    drawer = UI:CreateDrawer(page, drawerWidth)
    drawer.grip = UI:FoldStrip(drawer, { axis = "x",
        get = function() return -drawer:GetWidth() end,
        set = function(v) UI._setDrawerWidth(-v, true) end,
        reset = function()
            UI.ClearSize("roster.drawer")
            UI._setDrawerWidth(DRAWER_WIDTH)
        end,
        click = function() drawer:Close() end,
        rotation = function() return 0 end,
        tip = function() return "Close the character" end })
    drawer.grip:SetPoint("TOPLEFT", GRIP_X, 0)
    drawer.grip:SetPoint("BOTTOMLEFT", GRIP_X, 0)
    local c = drawer.content

    drawer.icon = c:CreateTexture(nil, "ARTWORK")
    drawer.icon:SetSize(36, 36)
    drawer.icon:SetPoint("TOPLEFT", TAB_LEFT, -2)
    drawer.icon:SetTexture(CLASS_ICONS)

    drawer.name = c:CreateFontString(nil, "ARTWORK", UI.Font("GameFontNormalLarge"))
    drawer.name:SetPoint("TOPLEFT", drawer.icon, "TOPRIGHT", 8, 0)
    drawer.name:SetPoint("RIGHT", -24, 0)
    drawer.name:SetJustifyH("LEFT")
    drawer.name:SetWordWrap(false)

    drawer.sub = c:CreateFontString(nil, "ARTWORK", UI.Font("GameFontHighlight"))
    drawer.sub:SetPoint("TOPLEFT", drawer.name, "BOTTOMLEFT", 0, -4)
    drawer.sub:SetJustifyH("LEFT")
    drawer.rank = c:CreateFontString(nil, "ARTWORK", UI.Font("GameFontNormal"))
    drawer.rank:SetPoint("LEFT", drawer.sub, "RIGHT", 14, 0)
    drawer.rank:SetJustifyH("LEFT")

    drawer.status = c:CreateFontString(nil, "ARTWORK", UI.Font("GameFontDisableSmall"))
    drawer.status:SetPoint("TOPLEFT", drawer.sub, "BOTTOMLEFT", 0, -3)
    drawer.status:SetPoint("RIGHT")
    drawer.status:SetJustifyH("LEFT")

    drawer.rule = c:CreateTexture(nil, "ARTWORK")
    drawer.rule:SetHeight(1)
    drawer.rule:SetPoint("TOPLEFT", 0, -52)
    drawer.rule:SetPoint("RIGHT")
    drawer.rule:SetColorTexture(1, 1, 1, 0.08)
    UI.Portrait.Attach(drawer)
    drawer.slide = 0
    drawer.lower = CreateFrame("Frame", nil, c)
    drawer.lower:SetPoint("TOPLEFT", drawer.rule, "TOPLEFT", -15, 0)
    drawer.lower:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", EDGE_RIGHT + 2, -12)
    if drawer.lower.SetClipsChildren then drawer.lower:SetClipsChildren(true) end
    local low = drawer.lower
    drawer.modelStrip = UI:FoldStrip(low, {
        get = function() return drawer.slide end,
        set = function(v) UI._slideModel(v) end,
        release = function() UI._revealModel(drawer.slide > UI._slideMax() / 2) end,
        click = function() UI._revealModel(not drawer.reveal) end,
        rotation = function() return drawer.reveal and math.pi / 2 or -math.pi / 2 end,
        tip = function() return drawer.reveal and "Show details" or "Show the character model" end })
    drawer.modelStrip:Hide()
    function drawer:OnPortrait(shown)
        self.modelStrip:SetShown(shown)
        if not shown and (self.reveal or self.slide > 0) then UI._revealModel(false, true) end
        fitWidth()
    end

    drawer.leftCard = CreateFrame("Frame", nil, low)
    UI.Card(drawer.leftCard)
    drawer.left = UI:Scroll(drawer.leftCard, BOX_WIDTH)
    drawer.left:SetPoint("TOPLEFT", 0, -2)
    drawer.left:SetPoint("BOTTOMRIGHT", 0, 2)
    UI.UnderBar(drawer.left, BAR_GUTTER)
    drawer.right = UI:Scroll(low, BOX_WIDTH)
    drawer.right:SetPoint("BOTTOMRIGHT", 0, 0)
    UI.UnderBar(drawer.right, BAR_GUTTER)
    drawer.scroll = drawer.right
    local body = drawer.right.content
    drawer.sections = {}
    ns.char = ns.char or {}
    ns.char.folds = ns.char.folds or {}
    ns.char.foldsSeeded = ns.char.foldsSeeded or {}
    for _, sec in ipairs(SECTIONS) do
        local key = "roster.drawer." .. sec[1]
        if sec.closed and not ns.char.foldsSeeded[key] then
            ns.char.foldsSeeded[key] = true
            ns.char.folds[key] = true
        end
    end
    for _, sec in ipairs(SECTIONS) do
        local bar
        if sec[2] then
            local fold = not sec.fixed and ("roster.drawer." .. sec[1]) or nil
            bar = UI:SectionBar(sec.col == 1 and low or body, sec[2], fold, function() layoutDrawer() end)
            bar:SetWidth(BOX_WIDTH)
        end
        local box = CreateFrame("Frame", nil, sec.col == 1 and drawer.left.content or body)
        box:SetWidth(BOX_WIDTH)
        if not sec.fixed and not sec.under then UI.Card(box) end
        drawer.sections[sec[1]] = { bar = bar, box = box, rows = {}, data = {}, striped = not PLAIN[sec[1]],
            topics = sec[1] == "general",
            col = sec.col or 2, view = sec.view, under = sec.under }
    end
    local nightList = drawer.sections.raids
    nightList.scroll = UI:Scroll(nightList.box, BOX_WIDTH)
    nightList.scroll:SetPoint("TOPLEFT")
    UI.UnderBar(nightList.scroll, BAR_GUTTER)
    nightList.rowParent = nightList.scroll.content
    drawer.viewBar = UI:SectionBar(low, "", nil)
    drawer.viewBar:SetHeight(26)
    drawer.views = UI:Segment(drawer.viewBar, BOX_WIDTH, VIEWS, function(v)
        drawerView = v
        drawer.views:SetSelected(v)
        drawer.right:SetVerticalScroll(0)
        layoutDrawer()
    end)
    drawer.views:SetSelected(drawerView)
    local function flat(seg)
        seg.well:Hide()
        seg.pad, seg.gap = 0, 4
        seg:Place()
    end
    flat(drawer.views)
    drawer.views:SetPoint("LEFT", TAB_LEFT, 0)

    local gear = drawer.sections.gear
    gear.bar:SetHeight(26)
    gear.tabs = UI:Segment(gear.bar, 160, GEAR_TABS, function(v)
        gearTab = v
        gear.tabs:SetSelected(v)
        drawer.left:SetVerticalScroll(0)
        if drawer.member then fillDrawer(drawer.member) end
    end)
    flat(gear.tabs)
    gear.tabs:SetPoint("LEFT", TAB_LEFT, 0)
    gear.tabs:SetSelected(gearTab)

    for _, id in ipairs({ "notes", "onote" }) do
        local s = drawer.sections[id]
        s.tabs = UI:Segment(s.bar, 110, NOTE_TABS, function(v)
            ns.char = ns.char or {}
            ns.char.noteTabs = ns.char.noteTabs or {}
            ns.char.noteTabs[id] = v
            if drawer.member then fillDrawer(drawer.member) end
        end)
        flat(s.tabs)
        s.tabs:SetHeight(20)
        s.tabs:SetPoint("RIGHT", -4, 0)
        s.edit = UI:Button(s.bar, "Edit", 38, function()
            if s.onEdit then s.onEdit() end
        end)
        s.edit:SetHeight(18)
        s.edit:SetPoint("RIGHT", s.tabs, "LEFT", -6, 0)
    end

    local nights = drawer.sections.raids
    nights.controls = CreateFrame("Frame", nil, nights.box)
    nights.controls:SetWidth(BOX_WIDTH - 2 * INSET)
    nights.add = UI:Button(nights.controls, "Add to event", 130, function(self)
        local m = drawer.member
        if not m then return end
        local items = { { "Add " .. (m.name or m.key) .. " to", nil, title = true } }
        for _, n in ipairs(UI._missedNights(m.key)) do
            items[#items + 1] = { n.label, function()
                local err = UI.AddAttendees and UI.AddAttendees(n.ev, { m.key })
                if err then ns:Print(err) end
            end }
        end
        UI:Menu(self, items)
    end)
    nights.add:SetPoint("TOPLEFT", -INSET + 8, 0)
    function nights:Place()
        local m = drawer.member
        local can = m ~= nil and #UI._missedNights(m.key) > 0
        self.add:SetShown(can)
        self.controls:SetShown(can)
        self.controls:SetHeight(can and 24 or 1)
        return can and 24 or 0
    end

    local off = drawer.sections.officer
    off.controls = CreateFrame("Frame", nil, off.box)
    off.controls:SetWidth(BOX_WIDTH - 2 * INSET)
    local ctl = off.controls

    off.altCheck = UI.Adopt(CreateFrame("CheckButton", nil, ctl, "UICheckButtonTemplate"))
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

    off.noteFrame = CreateFrame("Frame", nil, ctl)
    off.noteFrame:SetSize(BOX_WIDTH - 2 * INSET, 14)
    off.note = off.noteFrame:CreateFontString(nil, "ARTWORK", UI.Font("GameFontDisableSmall"))
    off.note:SetPoint("TOPLEFT")
    off.note:SetPoint("RIGHT")
    off.note:SetJustifyH("LEFT")
    off.noteFrame:EnableMouse(true)
    off.noteFrame:SetScript("OnEnter", function(self)
        if not off.noteTip then return end
        ns.TipOwner(self)
        GameTooltip:SetText(off.noteTip, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    off.noteFrame:SetScript("OnLeave", function() GameTooltip:Hide() end)

    off.remove = UI:Button(ctl, "Remove from guild", 150, function()
        local m = drawer.member
        if not m then return end
        local dlg = UI:Confirm("Remove from guild", "Remove " .. (m.name or m.key) .. " from the guild?|n" ..
            "Their GHOST record, alts and log lines stay.", "Remove")
        dlg.yes:SetScript("OnClick", UI.MacroMissed)
        UI.MacroButton(dlg.yes, {
            text = function() return UI._removeMacro(m) end,
            tip = "Remove " .. (m.name or m.key) .. " from the guild",
            combat = "Removing a member waits until combat ends",
            done = function()
                UI:CloseDialog()
                ns.Roster:RequestRoster()
            end,
        })
    end)

    off.rankLabel = UI:Text(ctl, "GameFontNormalSmall", "Rank")
    off.rankDrop = UI:Dropdown(ctl, 130, function() return off.rankList or {} end, function()
        off.rankSent = nil
        layoutDrawer()
    end)
    off.rankDrop:SetPoint("LEFT", off.rankLabel, "RIGHT", 12, 0)
    off.rankSet = UI:Button(ctl, "Set rank", 80)
    off.rankSet:SetPoint("LEFT", off.rankDrop, "RIGHT", 8, 0)
    off.rankSet:SetMotionScriptsWhileDisabled(true)
    local secure
    local function letGo()
        off.rankSet:UnlockHighlight()
        if not secure or InCombatLockdown() then return end
        secure:Hide()
        secure:ClearAllPoints()
    end
    local function rankTip(anchor, text)
        ns.TipOwner(anchor)
        GameTooltip:SetText(text, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end
    local function cover(self)
        local m, to = drawer.member, off.rankDrop.value
        if inCombat() then return rankTip(self, "Rank changes wait until combat ends") end
        if not self:IsEnabled() or not m or not to or to == m.rankIndex then return end
        local text, steps = UI._rankMacro(m, to)
        if not secure then
            secure = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
            secure:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
            secure:SetAttribute("useOnKeyDown", false)
            secure:SetAttribute("type", "macro")
            secure:SetScript("OnLeave", function()
                GameTooltip:Hide()
                letGo()
            end)
            secure:SetScript("PostClick", function(_, _, down)
                if down then return end
                local who, goal = drawer.member, off.rankDrop.value
                if who and goal and who.rankIndex then UI._quietRankSteps(who, goal) end
                off.rankSent = who and who.key
                off.rankSet:Disable()
                GameTooltip:Hide()
                letGo()
                ns.Roster:RequestRoster()
            end)
        end
        secure:SetAttribute("macrotext", text)
        secure:SetFrameStrata(self:GetFrameStrata())
        secure:SetFrameLevel(self:GetFrameLevel() + 10)
        local left, bottom, width, height = self:GetRect()
        if not left then return end
        local scale = self:GetEffectiveScale() / secure:GetEffectiveScale()
        secure:ClearAllPoints()
        secure:SetSize(width * scale, height * scale)
        secure:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left * scale, bottom * scale)
        secure:Show()
        self:LockHighlight()
        local moves = math.abs(to - m.rankIndex)
        rankTip(secure, (to < m.rankIndex and "Promote " or "Demote ") .. (m.name or m.key) .. " to " ..
            rankName(to) .. (steps < moves and ("|n" .. steps .. " of " .. moves .. " steps a click") or ""))
    end
    off.rankSet:SetScript("OnEnter", function(self)
        local ok, err = pcall(cover, self)
        if not ok then ns:Print("Set rank could not get ready: " .. tostring(err)) end
    end)
    off.rankSet:SetScript("OnClick", function(self)
        local function where(f)
            if not f then return "none" end
            return string.format("%s %s level %s at %s,%s", f:IsShown() and "shown" or "hidden",
                tostring(f:GetFrameStrata()), tostring(f:GetFrameLevel()), tostring(f:GetLeft()), tostring(f:GetTop()))
        end
        ns:Print("Set rank missed the click. Move the mouse off it and back on, then click again. Button: " ..
            where(self) .. ". Secure: " .. where(secure) .. ".")
    end)
    off.rankSet:SetScript("OnLeave", GameTooltip_Hide)
    off.rankSet:HookScript("OnHide", letGo)
    ns:On("PLAYER_REGEN_DISABLED", function()
        fighting = true
        if secure then
            secure:Hide()
            secure:ClearAllPoints()
        end
        if drawer:IsOpen() then layoutDrawer() end
    end)
    ns:On("PLAYER_REGEN_ENABLED", function()
        fighting = false
        if drawer:IsOpen() then layoutDrawer() end
    end)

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
                b:SetText((p.name or p.key) .. (p.rank and ("  " .. UI.Hex("dim") .. p.rank .. "|r") or ""))
                b:SetScript("OnClick", function()
                    if ns.Ledger:Add("alt.set", { m = m.key, main = p.key }) then
                        self.error = nil
                        self.mainBox:SetText(p.name or p.key)
                        self.mainBox:ClearFocus()
                    else
                        self.error = "Not saved. " .. (p.name or p.key) .. " can't be a main here."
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
        local ranks = self.rankList ~= nil
        self.rankLabel:SetShown(ranks)
        self.rankDrop:SetShown(ranks)
        self.rankSet:SetShown(ranks)
        if ranks then
            self.rankLabel:ClearAllPoints()
            self.rankLabel:SetPoint("TOPLEFT", 2, -(y + 6))
            local room = BOX_WIDTH - 2 * INSET - 2 - (self.rankLabel:GetStringWidth() or 30) - 12 - 8
                - (self.rankSet:GetWidth() or 80)
            self.rankDrop:SetWidth(math.max(60, math.floor(room)))
            local to = self.rankDrop.value
            self.rankSet:SetEnabled(not inCombat() and to ~= nil and m ~= nil and to ~= m.rankIndex
                and self.rankSent ~= m.key)
            y = y + 28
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

local function rowTip(self)
    if not self.tip then return end
    ns.TipOwner(self)
    GameTooltip:SetText(self.tip, 1, 1, 1, 1, true)
    GameTooltip:Show()
end

local function rowClick(self, button)
    if self.onClick then self.onClick(self, button) end
end

local MARK_COLUMN = 50
local HEADER_GAP = 10
local DROP_COLUMN = 24

local function headerPaint(r, on)
    if on and not r.head then
        r.head = r.hit:CreateTexture(nil, "BACKGROUND", nil, 1)
        r.head:SetAllPoints()
        UI.Paint(r.head, "bar")
    end
    if r.head then r.head:SetShown(on) end
end

local function dropButton(r, onDrop)
    if onDrop and not r.drop then
        r.drop = UI:IconButton(r.hit, UI.ICON_NO, 14, "Remove from wishlist", function(self) self.onDrop() end)
        r.drop:SetPoint("RIGHT", -6, 0)
        r.drop:SetAlpha(0.45)
        r.drop:HookScript("OnEnter", function(self) self:SetAlpha(1) end)
        r.drop:HookScript("OnLeave", function(self) self:SetAlpha(0.45) end)
    end
    if r.drop then
        r.drop.onDrop = onDrop
        r.drop:SetShown(onDrop ~= nil)
    end
end

local function placeRows(s)
    local box, y = s.rowParent or s.box, (s.striped or s.topics) and 4 or 8
    local gap = s.rowGap or (s.striped and 10 or (s.topics and 6 or 5))
    local pad = (s.striped or s.topics) and math.min(4, math.floor(gap / 2)) or 0
    local topic, band = 0, 0
    s.rowTops = {}
    local width = s.width or BOX_WIDTH
    for i, row in ipairs(s.data) do
        local r = s.rows[i]
        if not r then
            r = { label = box:CreateFontString(nil, "ARTWORK", UI.Font("GameFontHighlightSmall")),
                value = box:CreateFontString(nil, "ARTWORK", UI.Font("GameFontHighlightSmall")),
                note = box:CreateFontString(nil, "ARTWORK", UI.Font("GameFontHighlightSmall")),
                mark = box:CreateFontString(nil, "ARTWORK", UI.Font("GameFontHighlightSmall")),
                hit = CreateFrame("Button", nil, box) }
            r.stripe = r.hit:CreateTexture(nil, "BACKGROUND")
            r.stripe:SetAllPoints()
            r.stripe:SetColorTexture(1, 1, 1, 0.04)
            local hover = r.hit:CreateTexture(nil, "HIGHLIGHT")
            hover:SetAllPoints()
            hover:SetColorTexture(1, 1, 1, 0.06)
            r.value:SetParent(r.hit)
            UI.NameLinks(r.hit)
            r.hit:SetScript("OnEnter", rowTip)
            r.hit:SetScript("OnClick", rowClick)
            r.hit:RegisterForClicks("LeftButtonUp", "RightButtonUp")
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
        band = row.header and 0 or band + 1
        if row.header and i > 1 then y = y + HEADER_GAP end
        headerPaint(r, row.header == true)
        dropButton(r, row.onDrop)
        r.label:SetShown(row[1] ~= nil)
        r.value:Show()
        r.value:ClearAllPoints()
        local noteWidth = 0
        r.note:SetText(row.note or "")
        r.note:SetShown(row.note ~= nil)
        r.mark:SetText(row.mark or "")
        r.mark:SetShown(s.markColumn and row.mark ~= nil or false)
        if s.markColumn then
            r.note:ClearAllPoints()
            r.note:SetPoint("TOPRIGHT", -INSET, -y)
            r.note:SetWidth(26)
            r.mark:ClearAllPoints()
            r.mark:SetPoint("TOPRIGHT", -(INSET + 30), -y + 1)
            noteWidth = MARK_COLUMN
        elseif row.note then
            r.note:ClearAllPoints()
            r.note:SetPoint("TOPRIGHT", -INSET, -y)
            r.note:SetWidth(0)
            noteWidth = (r.note:GetStringWidth() or 0) + 6
        elseif row.onDrop then
            noteWidth = DROP_COLUMN
        end
        r.value:SetWordWrap(row.note == nil and not s.markColumn)
        if row[1] then
            r.label:SetText(UI.Hex("dim") .. row[1] .. "|r")
            r.label:ClearAllPoints()
            r.label:SetPoint("TOPLEFT", INSET, -y)
            r.value:SetPoint("TOPLEFT", box, "TOPLEFT", INSET + LABEL_WIDTH + 6, -y)
            r.value:SetWidth(width - 2 * INSET - LABEL_WIDTH - 6 - noteWidth)
        else
            r.value:SetPoint("TOPLEFT", box, "TOPLEFT", INSET, -y)
            r.value:SetWidth(width - 2 * INSET - noteWidth)
        end
        r.value:SetText(row[2])
        local h = math.max(row[1] and (r.label:GetStringHeight() or 0) or 0, r.value:GetStringHeight() or 0)
        h = math.max(h, 12)
        s.rowTops[i] = y - pad
        r.hit:ClearAllPoints()
        r.hit:SetPoint("TOPLEFT", 2, -(y - pad))
        r.hit:SetPoint("RIGHT", -2, 0)
        r.hit:SetHeight(h + 2 * pad)
        r.hit.link = row.link
        r.hit.tip = row.tip
        r.hit.onClick = row.onClick
        r.hit:EnableMouse(row.link ~= nil or row.tip ~= nil or row.onClick ~= nil)
        if row[1] then topic = topic + 1 end
        if s.topics then
            r.stripe:SetShown(topic % 2 == 1)
        else
            r.stripe:SetShown(s.striped and band % 2 == 1 or false)
        end
        r.hit:Show()
        y = y + h + gap
    end
    for i = #s.data + 1, #s.rows do
        s.rows[i].label:Hide()
        s.rows[i].value:Hide()
        s.rows[i].note:Hide()
        s.rows[i].mark:Hide()
        s.rows[i].hit:Hide()
    end
    return y + (s.striped and 0 or 3)
end

fitWidth = function()
    local EDGE_LEFT = CONTENT_INSET - (GRIP_X + (drawer.grip:GetWidth() or 15))
    local inner = drawerWidth - 24 + EDGE_LEFT + EDGE_RIGHT
    columns = drawerWidth >= DRAWER_ONE_COLUMN and 2 or 1
    local outer = columns == 2 and math.floor((inner - COLUMN_GAP) / 2) or inner
    local gearHome = columns == 2 and drawer.left.content or drawer.right.content
    local gear = drawer.sections.gear
    if gear.box:GetParent() ~= gearHome then
        gear.box:SetParent(gearHome)
        gear.bar:SetParent(columns == 2 and drawer.lower or drawer.right.content)
    end
    drawer.icon:SetPoint("TOPLEFT", TAB_LEFT - EDGE_LEFT, -2)
    drawer.leftCard:SetShown(columns == 2)
    drawer.leftCard:ClearAllPoints()
    local strip = drawer.modelStrip
    local top = -10 - drawer.slide
    if strip:IsShown() then
        strip:ClearAllPoints()
        strip:SetPoint("TOPLEFT", drawer.rule, "TOPLEFT", -15, -drawer.slide)
        strip:SetFrameLevel(drawer.grip:GetFrameLevel() + 10)
        strip:SetPoint("RIGHT", drawer.content, "RIGHT", EDGE_RIGHT, 0)
        top = -STRIP_ROOM - drawer.slide + 1
    end
    drawer.rule:SetAlpha(strip:IsShown() and 0 or 1)
    local most = drawer.slide > 0 and UI._slideMax() or 0
    UI.Portrait.Reveal(drawer, most > 0 and drawer.slide / most or 0, strip)
    if columns == 2 then
        gear.bar:ClearAllPoints()
        gear.bar:SetPoint("TOPLEFT", drawer.rule, "BOTTOMLEFT", -EDGE_LEFT, top)
        gear.bar:SetWidth(outer)
        drawer.leftCard:SetPoint("TOPLEFT", gear.bar, "BOTTOMLEFT", 0, 0)
        drawer.leftCard:SetPoint("BOTTOMLEFT", drawer.content, "BOTTOMLEFT", -EDGE_LEFT, -drawer.slide)
        drawer.leftCard:SetWidth(outer)
    end
    drawer.viewBar:ClearAllPoints()
    drawer.viewBar:SetPoint("TOPLEFT", drawer.rule, "BOTTOMLEFT",
        (columns == 2 and (outer + COLUMN_GAP) or 0) - EDGE_LEFT, top)
    drawer.viewBar:SetWidth(outer)
    drawer.right:ClearAllPoints()
    drawer.right:SetPoint("TOPLEFT", drawer.viewBar, "BOTTOMLEFT", 0, 0)
    drawer.right:SetPoint("BOTTOMRIGHT", drawer.content, "BOTTOMRIGHT", EDGE_RIGHT, -drawer.slide)
    drawer.outer = outer
    local inside = outer - 8
    drawer.views:SetWidth(inside)
    local each = (inside - (#drawer.views.buttons - 1) * drawer.views.gap) / #drawer.views.buttons
    for _, b in ipairs(drawer.views.buttons) do
        b.minWidth = each
        b:SetWidth(each)
    end
    drawer.views:Place()
end

local SLIDE_TIME = 0.25

function UI._slideMax()
    local rule, bottom = drawer.rule:GetBottom(), drawer:GetBottom()
    if rule and bottom then return math.max(0, rule + 1 - bottom - STRIP_ROOM) end
    return math.max(0, (drawer.content:GetHeight() or 0) - 70)
end

function UI._slideModel(v)
    if not drawer or not UI.Portrait.Shown(drawer) then return end
    drawer.lower:SetScript("OnUpdate", nil)
    drawer.slide = math.max(0, math.min(UI._slideMax(), v))
    fitWidth()
end

function UI._revealModel(on, instant)
    if not drawer then return end
    on = on and UI.Portrait.Shown(drawer) or false
    drawer.reveal = on
    local from, to = drawer.slide, on and UI._slideMax() or 0
    local function finish()
        drawer.lower:SetScript("OnUpdate", nil)
        drawer.slide = to
        fitWidth()
        drawer.modelStrip:Sync()
    end
    if instant or from == to then return finish() end
    local t = 0
    drawer.lower:SetScript("OnUpdate", function(_, dt)
        t = t + (dt or 0)
        local k = math.min(1, t / SLIDE_TIME)
        k = 1 - (1 - k) * (1 - k)
        drawer.slide = from + (to - from) * k
        fitWidth()
        if k >= 1 then finish() end
    end)
end

local function columnOf(s)
    return columns == 2 and s.col or 2
end

local function setWidths(col, w)
    for _, s in pairs(drawer.sections) do
        if columnOf(s) == col then
            s.width = w
            if s.bar and not (s == drawer.sections.gear and columns == 2) then s.bar:SetWidth(w) end
            s.box:SetWidth(w)
            if s.controls then s.controls:SetWidth(w - 2 * INSET) end
        end
    end
    if col == 2 then
        BOX_WIDTH = w
        drawer.sections.officer.noteFrame:SetWidth(w - 2 * INSET)
    end
end

local function placeBox(s, y)
    s.box:ClearAllPoints()
    s.box:SetPoint("TOPLEFT", 0, -y)
    local h
    if s.scroll then
        local width = s.width
        h = placeRows(s)
        local over = #s.data > ATTENDANCE_LINES
        if over then
            s.width = width - BAR_GUTTER
            h = placeRows(s)
            s.width = width
        end
        local seen = over and s.rowTops[ATTENDANCE_LINES + 1] or h
        s.scroll:SetSize(width, seen)
        s.scroll.content:SetWidth(over and (width - BAR_GUTTER) or width)
        s.scroll:Fit(h)
        h = seen
    else
        h = placeRows(s)
    end
    if s.controls then
        s.controls:ClearAllPoints()
        s.controls:SetPoint("TOPLEFT", INSET, -(#s.data > 0 and h or 8))
        h = (#s.data > 0 and h or 8) + s:Place() + 6
    end
    s.box:SetHeight(h)
    return h
end

local function stack(widths)
    setWidths(1, widths[1])
    setWidths(2, widths[2])
    local ys = { 0, 0 }
    local function visible(s)
        return s.shown ~= false and (not s.view or s.view == drawerView)
    end
    for _, sec in ipairs(SECTIONS) do
        local s = drawer.sections[sec[1]]
        if not s.under then
            local col = columnOf(s)
            local y = ys[col]
            local shown = visible(s)
            local floating = s == drawer.sections.gear and columns == 2
            if s.bar then s.bar:SetShown(shown) end
            local open = shown and not (s.bar and s.bar:IsFolded())
            s.box:SetShown(open)
            for _, sub in ipairs(SECTIONS) do
                local child = drawer.sections[sub[1]]
                if child.under == sec[1] then
                    local on = open and visible(child)
                    if child.bar then child.bar:SetShown(on) end
                    child.box:SetShown(on)
                end
            end
            if shown then
                if s.bar and not floating then
                    s.bar:ClearAllPoints()
                    s.bar:SetPoint("TOPLEFT", 0, -y)
                    y = y + s.bar:GetHeight()
                end
                for _, sub in ipairs(SECTIONS) do
                    local child = drawer.sections[sub[1]]
                    if child.under == sec[1] and open and visible(child) then
                        if child.bar then
                            child.bar:ClearAllPoints()
                            child.bar:SetPoint("TOPLEFT", 0, -y)
                            y = y + child.bar:GetHeight()
                        end
                        y = y + placeBox(child, y)
                    end
                end
                if open then y = y + placeBox(s, y) end
                y = y + (floating and 0 or 8)
            end
            ys[col] = y
        end
    end
    return ys
end

local function overflows(scroll, h)
    local room = scroll:GetHeight() or 0
    return room > 0 and h > room + 0.5
end

layoutDrawer = function()
    fitWidth()
    local outer = drawer.outer
    local gear = drawer.sections.gear
    gear.rowGap = nil
    local ys = stack({ outer, outer })
    if columns == 2 and gearTab == "gear" and overflows(drawer.left, ys[1]) and #gear.data > 0 then
        local room = drawer.left:GetHeight() - 8
        gear.rowGap = math.max(2, math.floor((room - #gear.data * 12) / #gear.data))
        ys = stack({ outer, outer })
    end
    local leftOver = columns == 2 and overflows(drawer.left, ys[1])
    local rightOver = overflows(drawer.right, ys[2])
    if leftOver or rightOver then
        ys = stack({ outer - (leftOver and BAR_GUTTER or 0), outer - (rightOver and BAR_GUTTER or 0) })
    end
    drawer.left.content:SetWidth(drawer.sections.gear.width or outer)
    drawer.right.content:SetWidth(BOX_WIDTH)
    drawer.left:Fit(ys[1])
    drawer.right:Fit(ys[2])
end

function UI._setDrawerWidth(w, save)
    if not drawer then return end
    local room = page:GetWidth() or 0
    local most = room > 0 and math.max(DRAWER_MIN, math.floor(room - 200)) or 2000
    w = math.max(DRAWER_MIN, math.min(most, math.floor(w)))
    if save then UI.Size("roster.drawer", w) end
    drawerWidth = w
    drawer:SetWidth(w)
    if drawer:IsOpen() then
        showCoveredHeaders(false)
        layoutDrawer()
    end
end
UI._drawerLayout = function() return drawerWidth, columns, BOX_WIDTH, drawer.outer end
UI._drawerViews = function() return drawer.views end
UI._drawer = function() return drawer end

local function dateText(at)
    local L = ns.Ledger
    local _, mo, d = L._civil(math.floor(at / L.DAY))
    return UI.MONTHS[mo]:sub(1, 3) .. " " .. d
end

local function dim(text) return { nil, UI.Hex("dim") .. text .. "|r" } end

local MOVES_SHOWN = 6

local function generalRows(m)
    local L = ns.Ledger
    local rows = {}
    if UI.CLASS_SPECS[m.class or ""] then
        local can = canSetRoles(m)
        rows[#rows + 1] = { "Main spec", specText(m, can), tip = can and "Pick the main spec" or nil,
            onClick = can and function(hit) specPicker(hit, m) end or nil }
    end
    local teams = teamText(m.key)
    if teams ~= "" then
        rows[#rows + 1] = { "Teams", teams, tip = "Click to open the team", onClick = function(hit)
            local ids = {}
            for id, t in pairs(ns.Ledger:State().teams or {}) do
                if t.members[m.key] then ids[#ids + 1] = { id, t.name } end
            end
            table.sort(ids, function(a, b) return a[2] < b[2] end)
            if #ids == 1 then return UI:ShowTeam(ids[1][1]) end
            local items = { { "Open team", nil, title = true } }
            for _, t in ipairs(ids) do items[#items + 1] = { t[2], function() UI:ShowTeam(t[1]) end } end
            UI:Menu(hit, items)
        end }
    end
    local main = L:MainOf(m.key)
    if main then
        rows[#rows + 1] = { "Alt of", UI.ColoredName(main) }
    else
        local names = {}
        for i, k in ipairs(L:AltsOf(m.key)) do names[i] = UI.ColoredName(k) end
        if #names > 0 then rows[#rows + 1] = { "Alts", table.concat(names, "|n") } end
    end
    for i, p in ipairs(m.professions or {}) do
        rows[#rows + 1] = { i == 1 and "Professions" or "", UI.ProfessionText(p.name, p.skill),
            tip = "Show these recipes on the Crafting page", onClick = function() UI:OpenCrafts(m.key, p.name) end }
    end
    local crafts = L:CraftPoints()[m.key] or 0
    if crafts > 0 then rows[#rows + 1] = { "Crafts received", tostring(crafts) } end
    local moves = ns.Roster.Moves and ns.Roster:Moves(m.key) or {}
    if #moves == 0 and m.joinedAt then rows[#rows + 1] = { "Joined", dateText(m.joinedAt) } end
    for i = math.max(1, #moves - MOVES_SHOWN + 1), #moves do
        local mv = moves[i]
        local when = mv.log and dateText(mv.at) or UI.LogTime(mv.at)
        if mv.k == "join" then
            rows[#rows + 1] = { "Joined", when }
        else
            rows[#rows + 1] = { mv.by and "Removed" or "Left", when }
            if mv.by then rows[#rows + 1] = { "Removed by", UI.ColoredName(mv.by) } end
            if mv.rank then rows[#rows + 1] = { "Previous rank", mv.rank } end
        end
    end
    local inviter = ns.Roster:InviterOf(m.key)
    if inviter then rows[#rows + 1] = { "Invited by", UI.ColoredName(inviter) } end
    local linked = ns.Bridge and ns.Bridge:DiscordName(m.key)
    if linked then rows[#rows + 1] = { "Discord", linked } end
    return rows
end

local function pieceLevel(link)
    local getLevel = C_Item and C_Item.GetDetailedItemLevelInfo or GetDetailedItemLevelInfo
    if getLevel then
        local ok, level = pcall(getLevel, link)
        if ok and type(level) == "number" and level > 0 then return level end
    end
    local level = select(4, GetItemInfo(link))
    return type(level) == "number" and level > 0 and level or nil
end

local function gearRows(m)
    local gear = m.gear
    if not gear or not next(gear) then return { dim("No report yet. Needs GHOST on that character.") } end
    local rows = {}
    for _, slot in ipairs(SLOT_ORDER) do
        local link = gear[slot]
        if link then
            local enchant = tonumber(link:match("item:%d+:(%d*)") or "") or 0
            local mark = ENCHANTABLE[slot] and ("|T" .. (enchant > 0 and UI.ICON_YES or UI.ICON_NO) .. ":14:14|t")
                or nil
            local level = pieceLevel(link)
            rows[#rows + 1] = { SLOT_NAMES[slot], link, mark = mark, link = link,
                note = UI.Hex("dim") .. (level and tostring(level) or "") .. "|r" }
        end
    end
    return rows
end

local function wishRows(m)
    local own = m.key == ns:PlayerKey()
    local lists = own and ns.char and ns.char.wish or ns.Ledger:Wishes(m.key)
    local order, seen = {}, {}
    for _, raid in ipairs(ns.RAIDS or {}) do
        if lists[raid.name] then
            order[#order + 1] = raid.name
            seen[raid.name] = true
        end
    end
    local rest = {}
    for name in pairs(lists) do
        if not seen[name] then rest[#rest + 1] = name end
    end
    table.sort(rest)
    for _, name in ipairs(rest) do order[#order + 1] = name end
    local rows = {}
    for _, raid in ipairs(order) do
        local place = ns.InstanceName and ns.PlaceLabel(ns.InstanceName(raid)) or raid
        if #lists[raid] > 0 then rows[#rows + 1] = { nil, UI.Hex("gold") .. place .. "|r", header = true } end
        for _, id in ipairs(lists[raid]) do
            local name, link = GetItemInfo(id)
            name = name or (ns.RaidItemName and ns.RaidItemName(id)) or ("Item " .. id)
            local row = { nil, link or UI.ItemLink(id, name), link = "item:" .. id }
            if own then
                local function redraw() if drawer.member then fillDrawer(drawer.member) end end
                row.onDrop = function()
                    UI.DropWish(raid, id)
                    redraw()
                end
                row.onClick = function(hit, button)
                    if button == "RightButton" then UI.WishMenu(hit, raid, id, redraw) end
                end
            end
            rows[#rows + 1] = row
        end
    end
    if #rows == 0 then
        local row = dim("Nothing on the wishlist yet")
        row.tip = own and "Star drops on the Journal to add them" or nil
        rows[1] = row
    end
    return rows
end

local MISSED = 12

local function nightOf(evId)
    local L = ns.Ledger
    local st = L:State()
    if st.events[evId] then return st.events[evId] end
    local at = L:EventAt(evId)
    if not at then return nil end
    for _, ev in ipairs(L:Events(math.floor(at / L.DAY), 1)) do
        if ev.id == evId then return ev end
    end
    return nil
end

UI.NightOf = nightOf

local function nightTitle(ev, evId)
    local teamId = ev and ev.team or evId:match("^(.-)@")
    local team = teamId and ns.Ledger:State().teams[teamId]
    local name = ev and (ev.night and (ev.raid or "Raid night") or ev.name) or "Raid night"
    return name .. (team and (" (" .. team.name .. ")") or "")
end

local function mayFix(evId)
    local L = ns.Ledger
    if L:MayRun(evId) then return true end
    local ev = L:State().events[evId]
    local teamId = ev and ev.team or evId:match("^(.-)@")
    return L:Allowed("fixatt", nil, teamId)
end

local function pastRuns()
    local L = ns.Ledger
    local now = L:Now()
    local runs = {}
    for evId, run in pairs(L:State().runs) do
        if run.start and run.start <= now then runs[#runs + 1] = { id = evId, at = run.start } end
    end
    table.sort(runs, function(a, b) return a.at > b.at end)
    return runs
end

function UI._missedNights(key)
    local L = ns.Ledger
    local out = {}
    for _, r in ipairs(pastRuns()) do
        if not (L:Marks(r.id) or {})[key] and L:MayRun(r.id) then
            local ev = nightOf(r.id)
            if ev then
                out[#out + 1] = { ev = ev, at = r.at, label = nightTitle(ev, r.id) .. " on " .. dateText(r.at) }
                if #out >= MISSED then break end
            end
        end
    end
    return out
end

local MARK_LABEL = { present = "Present", late = "|cffffd100Late|r", bench = "Bench" }

local function markText(mark, optional)
    if mark.mark == "absent" and optional then return "Optional" end
    if mark.mark == "absent" then return mark.excused and "Excused" or (UI.Bad() .. "Absent|r") end
    return MARK_LABEL[mark.mark] or mark.mark
end

local function attSummaryRows(m)
    local L = ns.Ledger
    local got, counted = L:Attendance(m.key)
    if counted == 0 and #pastRuns() == 0 then return { dim("No raid nights yet") } end
    local rows = { { "Attendance", counted > 0 and (math.floor(got / counted * 100 + 0.5) .. "%") or DASH } }
    if counted > 0 then rows[#rows + 1] = { "Nights", got .. " of " .. counted } end
    local tally = { late = 0, bench = 0, absent = 0, excused = 0, optional = 0 }
    local teams = {}
    for _, r in ipairs(pastRuns()) do
        local mark = (L:Marks(r.id) or {})[m.key]
        if mark then
            if mark.mark == "absent" and L:IsOptional(r.id) then
                tally.optional = tally.optional + 1
            elseif mark.mark == "absent" and mark.excused then
                tally.excused = tally.excused + 1
            elseif tally[mark.mark] then
                tally[mark.mark] = tally[mark.mark] + 1
            end
            local ev = L:State().events[r.id]
            local teamId = ev and ev.team or r.id:match("^(.-)@")
            if teamId and L:State().teams[teamId] then teams[teamId] = true end
        end
    end
    if tally.late > 0 then rows[#rows + 1] = { "Late", tostring(tally.late) } end
    if tally.bench > 0 then rows[#rows + 1] = { "Bench", tostring(tally.bench) } end
    if tally.absent + tally.excused > 0 then
        rows[#rows + 1] = { "Absent", tostring(tally.absent) }
        if tally.excused > 0 then rows[#rows + 1] = { "Excused", tostring(tally.excused) } end
    end
    if tally.optional > 0 then rows[#rows + 1] = { "Skipped optional", tostring(tally.optional) } end
    local ids = {}
    for teamId in pairs(teams) do ids[#ids + 1] = teamId end
    if #ids > 1 then
        table.sort(ids, function(a, b) return L:State().teams[a].name < L:State().teams[b].name end)
        for _, teamId in ipairs(ids) do
            local a, n = L:Attendance(m.key, teamId)
            rows[#rows + 1] = { L:State().teams[teamId].name, n > 0 and (math.floor(a / n * 100 + 0.5) .. "% of " ..
                n .. " nights") or DASH }
        end
    end
    return rows
end

local function raidRows(m)
    local L = ns.Ledger
    local rows = {}
    for _, r in ipairs(pastRuns()) do
        local mark = (L:Marks(r.id) or {})[m.key]
        if mark then
            local ev = nightOf(r.id)
            local row = { dateText(r.at), nightTitle(ev, r.id), note = markText(mark, L:IsOptional(r.id)) }
            if ev and mayFix(r.id) and UI.MarkMenu then
                row.tip = "Click to change the mark"
                row.onClick = function(hit) UI.MarkMenu(hit, ev, m.key, mark.mark, mark.excused) end
            elseif ev then
                row.tip = "Click to open the night"
                row.onClick = function() UI:OpenEvent(ev) end
            end
            rows[#rows + 1] = row
        end
    end
    if #rows == 0 then rows[1] = dim("Not on any raid night yet") end
    return rows
end

local HOW_TEXT = { de = "Disenchanted", bank = "Guild bank", lm = "Awarded by LM", hr = "Hard reserve" }

local function lootHow(item)
    if UI.LootReason then return UI.LootReason(item) end
    if item.how == "won" then
        local spec = item.spec == "os" and " (OS)" or (item.spec == "sr" and " (SR)" or "")
        return (item.roll and ("Won with " .. item.roll) or "Won") .. spec
    end
    return HOW_TEXT[item.how] or "Looted"
end

local function lootRows(m)
    local st = ns.Ledger:State()
    local rows = {}
    for _, item in ipairs(ns.Ledger:Loot()) do
        if item.to == m.key then
            local name, link = GetItemInfo(item.item)
            local ev = item.ev and st.events[item.ev]
            local team = item.team and st.teams[item.team]
            local where = item.boss or (ev and ev.name) or (team and team.name) or item.zone
            local shown = link or UI.ItemLink(item.item, name or ("Item " .. item.item))
            rows[#rows + 1] = { dateText(item.at), shown .. "|n" ..
                UI.Hex("dim") .. lootHow(item) .. (where and (" from " .. where) or "") .. "|r",
                link = "item:" .. item.item, tip = "Click to open in loot history",
                onClick = function() UI:OpenLoot(item.id) end }
        end
    end
    if #rows == 0 then rows[1] = dim("Nothing won yet") end
    return rows
end

local GHOST_NOTE_MAX = 200

local function ghostNote(m, officer)
    local n = officer and ns.Ledger:OfficerNote(m.key) or ns.Ledger:MemberNote(m.key)
    return n and n.text and n or nil
end

local function noteDialog(m, officer, ghost)
    local title = (ghost and "GHOST " or "") .. (officer and "officer note: " or "note: ") .. UI.MemberName(m.key)
    title = title:sub(1, 1):upper() .. title:sub(2)
    local most = ghost and GHOST_NOTE_MAX or ns.Roster.NOTE_MAX
    local dlg = UI:Dialog(title, 420, 136)
    local form = UI:Panel(dlg.body, officer and "Officer note" or "Note", 392)
    form:SetPoint("TOPLEFT")
    form:SetFieldWidth(300)
    local box = UI:EditBox(nil, nil, 300)
    box:SetMaxLetters(most)
    form:AddRow("Text", box)
    local held = ghost and ghostNote(m, officer)
    box:SetText((ghost and (held and held.text)) or (not ghost and (officer and m.officerNote or m.note)) or "")
    local where = ghost and ("Shared through GHOST with " .. (officer and "officers" or "the guild"))
        or "Saved to the game's guild roster"
    form:AddNote(where)
    form:AddNote(most .. " letters at most")
    UI:ApplyFonts(dlg.body)
    local function save()
        local text = strtrim(box:GetText() or "")
        local ok
        if ghost then
            ok = ns.Ledger:Add(officer and "onote" or "mnote", { m = m.key, text = text ~= "" and text or nil })
        else
            ok = ns.Roster:SetNote(m.key, officer, text)
        end
        if ok then
            UI:CloseDialog()
        else
            UI:DialogError(dlg, ghost and "The note could not be saved" or "The game did not allow this note change")
        end
    end
    box:SetScript("OnEnterPressed", save)
    UI:DialogButton(dlg, "Save", save)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
    UI:FitDialog(dlg, form)
    box:SetFocus()
    box:HighlightText()
end
UI._noteDialog = noteDialog

local function noteTab(id)
    local tabs = ns.char and ns.char.noteTabs
    return tabs and tabs[id] or "blizz"
end

noteEdit = function(m, officer)
    local id = officer and "onote" or "notes"
    local s = drawer.sections[id]
    local tab = noteTab(id)
    s.tabs:SetSelected(tab)
    local me = ns:PlayerKey()
    local isOfficer = ns.Ledger:IsOfficerKey(me)
    local text, can, tip
    if tab == "ghost" then
        local n = ghostNote(m, officer)
        text = n and n.text
        can = isOfficer or (not officer and m.key == me)
        tip = n and ("Written by " .. UI.MemberName(n.by) .. "|n" .. dateText(n.at)) or nil
    else
        text = officer and m.officerNote or m.note
        can = ns.Roster:CanEditNote(m.key, officer)
    end
    local empty = tab == "ghost" and (officer and "No GHOST officer note" or "No GHOST note")
        or (officer and "No officer note" or "No guild note")
    local row = (text and text ~= "") and { nil, text } or dim(empty)
    local edit = can and function() noteDialog(m, officer, tab == "ghost") end or nil
    row.tip = tip or (can and "Click to edit the note" or nil)
    row.onClick = edit
    s.onEdit = edit
    s.edit:SetShown(can and true or false)
    s.data = { row }
end

fillDrawer = function(m)
    local changed = drawer.member == nil or drawer.member.key ~= m.key
    drawer.member = m
    drawer.name:SetText(m.name or m.key)
    drawer.name:SetTextColor(classColor(m.class))
    local coords = CLASS_ICON_TCOORDS and m.class and CLASS_ICON_TCOORDS[m.class]
    drawer.icon:SetShown(coords ~= nil)
    if coords then drawer.icon:SetTexCoord(coords[1], coords[2], coords[3], coords[4]) end
    drawer.sub:SetText("Level " .. tostring(m.level or "?") .. " " .. className(m.class))
    drawer.rank:SetText(m.rank or "")
    drawer.status:SetText(m.left and "Left the guild" or m.online and (m.zone and ("Online in " .. m.zone) or "Online")
        or ("Last online " .. lastText(m)))
    UI.Portrait.Update(drawer)
    local S = drawer.sections
    S.general.data = generalRows(m)
    S.gear.tabs:SetSelected(gearTab)
    S.gear.markColumn = gearTab == "gear"
    S.gear.data = gearTab == "gear" and gearRows(m) or wishRows(m)
    S.gear.bar.right:SetText(gearTab == "gear" and m.ilvl and ("Item level " .. string.format("%.1f", m.ilvl)) or "")
    S.attsum.data = attSummaryRows(m)
    S.raids.data = raidRows(m)
    local first = S.raids.data[1]
    S.raids.shown = #S.raids.data > 1 or (first ~= nil and (first[1] ~= nil or first.onClick ~= nil))
    S.loot.data = lootRows(m)
    noteEdit(m, false)
    local officer = ns.Ledger:IsOfficerKey(ns:PlayerKey())
    local off = S.officer
    off.shown = officer and not m.left
    off.data = {}
    S.onote.shown = officer and not m.left and ns.Ledger:Allowed("readnotes") and true or false
    if S.onote.shown then noteEdit(m, true) end
    if off.shown then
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
            local typed = main and UI.MemberName(main) or ""
            off.mainBox:SetText(typed)
        end
        off.rankList = UI._rankChoices(m)
        if changed or off.rankAt ~= m.rankIndex then
            off.rankSent = nil
            off.rankAt = m.rankIndex
            off.rankDrop:SetValue(m.rankIndex)
        end
        off.noteText, off.noteTip = nil, nil
    end
    layoutDrawer()
end

local clubIds = {}
local function clubMember(m)
    local clubId = C_Club and C_Club.GetGuildClubId and C_Club.GetGuildClubId()
    if not clubId or not C_Club.GetClubMembers then return nil end
    local key = m.key or ns:NameKey(m.name)
    local known = clubIds[key]
    local info = known and C_Club.GetMemberInfo(clubId, known)
    if info and info.name and ns:NameKey(info.name) == key then
        return info, clubId
    end
    for _, id in ipairs(C_Club.GetClubMembers(clubId) or {}) do
        info = C_Club.GetMemberInfo(clubId, id)
        local name = info and info.name and ns:NameKey(info.name)
        if name then clubIds[name] = id end
        if name and name == key then
            return info, clubId
        end
    end
end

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
        { main and ("Change main from " .. UI.MemberName(main)) or "Set as alt of…",
            function() UI:PickMain(m.key) end } }
    if main then
        items[#items + 1] = { "Clear main", function() UI.Write("alt.set", { m = m.key }) end }
    end
    if UI._rankChoices(m) then
        items[#items + 1] = { "Change rank…", function() UI:ShowMember(m.key, "rank") end }
    end
    local trial = ns.Ledger:State().trials[m.key]
    if not trial or trial.st == "approved" or trial.st == "kept" then
        items[#items + 1] = { "Start trial", function()
            UI.Write("trial", { m = m.key, op = "start", sponsor = ns.Roster:InviterOf(m.key) })
        end }
    end
    return items
end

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
UI._officerControls = function() return drawer and drawer.sections.officer end
UI._drawerSection = function(key) return drawer and drawer.sections[key] end
function UI._rosterColumns()
    layoutColumns()
    local out = {}
    for _, col in ipairs(COLUMNS) do
        if not col.hidden then out[#out + 1] = col.key end
    end
    return out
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

local function placeCells(row)
    for _, col in ipairs(COLUMNS) do
        local fs = row.cells[col.key]
        fs:ClearAllPoints()
        if not col.hidden then placeInColumn(fs, row, col, 4) end
        fs:SetShown(not col.hidden)
    end
end

local function setupRow(row)
    row.inner = CreateFrame("Frame", nil, row)
    row.inner:SetPoint("TOPLEFT")
    row.inner:SetPoint("BOTTOMRIGHT", -BAR_ROOM, 0)
    row.cells = {}
    for _, col in ipairs(COLUMNS) do
        local fs = row:CreateFontString(nil, "ARTWORK", UI.Font("GameFontHighlight"))
        fs:SetWordWrap(false)
        fs:SetJustifyH(col.center and "CENTER" or "LEFT")
        row.cells[col.key] = fs
    end
    placeCells(row)
    listRows[#listRows + 1] = row

    row.hover = row:CreateTexture(nil, "HIGHLIGHT")
    row.hover:SetAllPoints()
    row.hover:SetTexture("Interface\\FriendsFrame\\UI-FriendsFrame-HighlightBar-Blue")
    row.hover:SetBlendMode("ADD")

    row.stripe = row:CreateTexture(nil, "BACKGROUND", nil, -1)
    row.stripe:SetAllPoints()
    row.stripe:SetColorTexture(1, 1, 1, 0.05)

    row.divider = row.inner:CreateTexture(nil, "BORDER")
    row.divider:SetPoint("BOTTOMLEFT", 0, 0)
    row.divider:SetPoint("BOTTOMRIGHT", 0, 0)
    row.divider:SetHeight(1)
    row.divider:SetColorTexture(1, 0.82, 0, 0.45)
    row.divider:Hide()
    row.selected = row:CreateTexture(nil, "BACKGROUND")
    row.selected:SetAllPoints()
    UI.Gradient(row.selected, "HORIZONTAL", 1, 0.82, 0, 0.38, 1, 0.82, 0, 0.16)
    row.selected:Hide()
    row.picked = CreateFrame("Frame", nil, row)
    row.picked:SetAllPoints()
    row.picked:EnableMouse(false)
    row.picked:Hide()
    for _, e in ipairs({ { "TOPLEFT", "BOTTOMLEFT", 3 }, { "TOPLEFT", "TOPRIGHT" },
        { "BOTTOMLEFT", "BOTTOMRIGHT" } }) do
        local line = row.picked:CreateTexture(nil, "BORDER")
        line:SetPoint(e[1])
        line:SetPoint(e[2])
        if e[3] then line:SetWidth(e[3]) else line:SetHeight(1) end
        line:SetColorTexture(1, 0.82, 0, e[3] and 1 or 0.6)
    end

    UI.NameHover(row, tooltip, row.cells.name)
    local function picker(key, open)
        local cell = row.cells[key]
        local pick = CreateFrame("Button", nil, row)
        pick:SetPoint("TOPLEFT", cell, "TOPLEFT", -4, 0)
        pick:SetPoint("BOTTOMRIGHT", cell, "BOTTOMRIGHT", 0, 0)
        pick:SetHeight(ROW_HEIGHT)
        pick:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        pick:SetScript("OnClick", function(self, button)
            local m = row.member
            if m and button == "LeftButton" and canSetRoles(m) then
                open(self, m)
            else
                onRowClick(row, button)
            end
        end)
        pick:SetScript("OnEnter", function()
            local m = row.member
            if m and canSetRoles(m) and m.key ~= ns:PlayerKey() then cell:SetText(row.pickText[key] .. ARROW) end
        end)
        pick:SetScript("OnLeave", function()
            local m = row.member
            if m and m.key ~= ns:PlayerKey() then cell:SetText(row.pickText[key]) end
            GameTooltip:Hide()
        end)
        return pick
    end
    row.pickText = {}
    picker("role", rolePicker)
    picker("spec", specPicker)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnClick", onRowClick)

end

local function fillRow(row, m)
    row.member = m
    local stripes = not (ns.char and ns.char.look and ns.char.look.stripes == false)
    row.stripe:SetShown(stripes and (m.rowIndex or 0) % 2 == 0)
    row.divider:SetShown(m.lastOnlineRow or false)
    UI.HoverTint(row.hover, m.key, m.class)
    local c = row.cells
    c.name:SetText((m.name or m.key) .. (ns.Ledger:MainOf(m.key) and " |cff808080Alt|r" or ""))
    c.name:SetTextColor(classColor(m.class))
    c.class:SetText(UI.ClassIcon(m.class, 16))
    local roles = UI.RoleOf(m.key) or {}
    local main = roles.main and ns.Ledger._role(roles.main, m.class)
    local can = canSetRoles(m)
    if main == "damage" then
        row.roleText = can and (UI.Hex("muted") .. "Pick role|r")
            or (UI.RoleIcon("damage", 12) .. " " .. (UI.ROLE_TEXT.damage or "Damage"))
    else
        row.roleText = main and (UI.RoleIcon(main, 12) .. " " .. UI.ROLE_TEXT[main]) or "?"
    end
    local mine = m.key == ns:PlayerKey()
    local arrow = mine and ARROW or ""
    c.role:SetText(row.roleText .. arrow)
    if roles.main then c.role:SetTextColor(1, 1, 1) else c.role:SetTextColor(0.6, 0.6, 0.6) end
    row.pickText.role = row.roleText
    row.pickText.spec = specText(m, can)
    c.spec:SetText(row.pickText.spec .. arrow)
    c.rank:SetText(m.rank or DASH)
    c.level:SetText(m.level and tostring(m.level) or DASH)
    c.gear:SetText(ilvlText(m))
    if m.hasGhost then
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
    c.pts:SetText(tostring(ns.Ledger:DKP()[m.key] or 0))
    c.team:SetText(teamCell(m.key))
    c.zone:SetText(m.online and m.zone or DASH)
    c.dc:SetText(m.discord and "Linked" or "Not linked")
    if m.discord then c.dc:SetTextColor(0.25, 1, 0.25) else c.dc:SetTextColor(0.6, 0.6, 0.6) end
    c.last:SetText(lastText(m))
    if m.online then c.last:SetTextColor(0.25, 1, 0.25) else c.last:SetTextColor(0.6, 0.6, 0.6) end
    markRow(row)
end

local function updateHeaders()
    for _, h in ipairs(headers) do
        local place, dir
        for i, s in ipairs(sorts) do
            if s.key == h.key then place, dir = i, s.dir end
        end
        h.arrow:SetShown(place ~= nil)
        local tw = h.text:GetStringWidth() or 0
        local bw = h.text:GetWidth() or tw
        local x = h.col.center and (bw + tw) / 2 or tw
        h.arrow:ClearAllPoints()
        h.arrow:SetPoint("LEFT", h.text, "LEFT", math.min(x, bw - 6) + 2, 0)
        if dir then
            if dir > 0 then h.arrow:SetTexCoord(0, 0.5625, 1, 0) else h.arrow:SetTexCoord(0, 0.5625, 0, 1) end
        end
        h.order:SetShown(place ~= nil and #sorts > 1)
        h.order:SetText(place or "")
    end
end

local refresh
local listView = "members"
local pugView, rosterParts, viewTools

local function headerTooltip(h)
    ns.TipOwner(h)
    GameTooltip:AddLine(h.col.label)
    local state, order = "Click to sort", nil
    for i, s in ipairs(sorts) do
        if s.key == h.key then
            state = s.dir > 0 and "Ascending" or "Descending"
            order = #sorts > 1 and ("Sort " .. i) or nil
        end
    end
    GameTooltip:AddLine(h.col.tip, 1, 1, 1)
    GameTooltip:AddLine(state, 0.7, 0.7, 0.7)
    if order then GameTooltip:AddLine(order, 0.7, 0.7, 0.7) end
    GameTooltip:Show()
end

local function buildHeader()
    local bar = CreateFrame("Frame", nil, page)
    bar:SetPoint("TOPLEFT", 0, 0)
    bar:SetPoint("TOPRIGHT", -BAR_ROOM, 0)
    bar:SetHeight(HEADER_HEIGHT)
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetPoint("TOPLEFT")
    bg:SetPoint("BOTTOMRIGHT", BAR_ROOM, 0)
    bg:SetColorTexture(1, 1, 1, 0.06)

    for _, col in ipairs(COLUMNS) do
        local h = CreateFrame("Button", nil, bar)
        h:SetHeight(HEADER_HEIGHT)
        h.bar = bar
        h.key, h.col = col.key, col

        h.text = h:CreateFontString(nil, "ARTWORK", UI.Font("GameFontNormal"))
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

        h.order = h:CreateFontString(nil, "ARTWORK", UI.Font("GameFontNormalSmall"))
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

local function placeColumns()
    local sig = layoutColumns()
    if sig == columnsShown then return end
    columnsShown = sig
    for _, h in ipairs(headers) do
        h:ClearAllPoints()
        h:SetHeight(HEADER_HEIGHT)
        if not h.col.hidden then edges(h, h.bar, h.col, 0, 0) end
        h:SetShown(not h.col.hidden)
    end
    for _, row in ipairs(listRows) do placeCells(row) end
    for i = #sorts, 1, -1 do
        for _, col in ipairs(COLUMNS) do
            if col.key == sorts[i].key and col.hidden then table.remove(sorts, i) break end
        end
    end
    if drawer and drawer:IsOpen() then showCoveredHeaders(false) end
end

refresh = function()
    if not page then return end
    if not page:IsVisible() then
        dirty = true
        return
    end
    dirty = false
    if listView == "pugs" then
        if pugView then pugView:Refresh(query) end
        return
    end
    placeColumns()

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
    sortValues = {}
    table.sort(list, compare)
    sortValues = {}
    for i, m in ipairs(list) do
        m.rowIndex = i
        m.lastOnlineRow = m.online and list[i + 1] ~= nil and not list[i + 1].online or nil
    end

    scrollBox.ghostCount = #list
    scrollBox:SetDataProvider(CreateDataProvider(list), ScrollBoxConstants.RetainScrollPosition)
    scrollBox.UpdateBar()
    page.online:SetText(online .. " online")
    emptyText:SetShown(#list == 0)
    emptyText:SetText(inactiveOnly and ("No one offline " .. (ns.Ledger:InactiveDays() or 30) .. "+ days")
        or query ~= "" and "No matches" or "No members")
    if page.recs then page.recs:Refresh() end
    updateHeaders()

    if selected and drawer:IsOpen() then
        local m = roster and roster.Get and roster:Get(selected)
        if m then fillDrawer(m) else drawer:Close() end
    end
end

local function closeDrawer()
    if drawer and drawer:IsOpen() then drawer:Close() end
end

local function showView(v)
    listView = v
    page.views:SetSelected(v)
    local pugs = v == "pugs"
    if pugs or (drawer and drawer.member and drawer.member.left) then closeDrawer() end
    if pugs then
        if not pugView then
            pugView = UI.BuildPugs(page, UI.OfficerTable, function(key)
                if drawer:IsOpen() and drawer.member and drawer.member.key == key then return drawer:Close() end
                local m = ns.Roster:Get(key)
                if not m then return end
                selected = key
                fillDrawer(m)
                drawer:Open()
            end)
            pugView:ClearAllPoints()
            pugView:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
            pugView:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", -8, 0)
        end
        pugView:Refresh(query)
    end
    if pugView then pugView:SetShown(pugs) end
    for _, f in ipairs(rosterParts) do f:SetShown(not pugs) end
    if page.recs then
        page.recs.away = pugs
        page.recs:SetShown(not pugs)
    end
    emptyText:SetShown(false)
    viewTools()
    if not pugs then refresh() end
end
UI._rosterView = function(v)
    if v then showView(v) end
    return listView, pugView
end

local function build(container, toolbar)
    page = container

    local search = UI:CreateSearchBox(page, "Search members", function(text)
        query = text
        if listView == "pugs" and pugView then return pugView:Refresh(query) end
        refresh()
    end)
    search:SetWidth(200)
    page.search = search

    page.views = UI:Segment(toolbar, 130, { { "members", "Members" }, { "pugs", "Pugs" } }, showView)
    page.views:SetPoint("LEFT", search, "RIGHT", 10, 0)
    page.views:SetSelected(listView)
    page.views.buttons[2]:HookScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:AddLine("Players from outside the guild who joined guild raids, and former members", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    page.views.buttons[2]:HookScript("OnLeave", GameTooltip_Hide)

    local hide = UI.Adopt(CreateFrame("CheckButton", nil, toolbar, "UICheckButtonTemplate"))
    hide:SetSize(24, 24)
    hide:SetPoint("LEFT", page.views, "RIGHT", 10, 0)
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

    local inactive = UI.Adopt(CreateFrame("CheckButton", nil, toolbar, "UICheckButtonTemplate"))
    inactive:SetSize(24, 24)
    inactive:SetPoint("LEFT", hideLabel, "RIGHT", 10, 0)
    inactive:SetChecked(false)
    local inactiveLabel = UI:Text(toolbar, "GameFontHighlight", "Inactive")
    inactiveLabel:SetPoint("LEFT", inactive, "RIGHT", 2, 0)
    inactive:SetScript("OnClick", function(self)
        inactiveOnly = self:GetChecked() and true or false
        refresh()
    end)
    inactive:SetScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:AddLine("Offline " .. (ns.Ledger and ns.Ledger:InactiveDays() or 30) .. " days or more", 1, 1, 1)
        GameTooltip:Show()
    end)
    inactive:SetScript("OnLeave", GameTooltip_Hide)
    local invite = UI:Button(toolbar, "Invite a player", 120, function() UI:InvitePlayer() end)
    invite:SetPoint("RIGHT", -8, 0)
    local recommend = UI.AddRecommendButton(toolbar, invite)
    recommend:ClearAllPoints()
    recommend:SetPoint("RIGHT", -8, 0)
    page.online = UI:Text(toolbar, "GameFontDisable")
    local function officerTools()
        local officer = ns.Ledger:IsOfficerKey(ns:PlayerKey())
        local members = listView == "members"
        hide:SetShown(members)
        hideLabel:SetShown(members)
        teams:SetShown(members)
        page.online:SetShown(members)
        inactive:SetShown(officer and members)
        inactiveLabel:SetShown(officer and members)
        if not officer and inactiveOnly then
            inactiveOnly = false
            inactive:SetChecked(false)
        end
        teams:ClearAllPoints()
        teams:SetPoint("LEFT", officer and inactiveLabel or hideLabel, "RIGHT", 12, 0)
        invite:SetShown(officer)
        recommend:SetShown(not officer)
        page.online:ClearAllPoints()
        page.online:SetPoint("RIGHT", officer and invite or recommend, "LEFT", -12, 0)
    end
    viewTools = officerTools
    page:HookScript("OnShow", officerTools)
    officerTools()

    local header = buildHeader()
    listWidth = header:GetWidth() or 0
    placeColumns()
    header:SetScript("OnSizeChanged", function(_, w)
        listWidth = w or 0
        placeColumns()
    end)

    scrollBox = CreateFrame("Frame", nil, page, "WowScrollBoxList")
    scrollBox:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -2)
    scrollBox:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT")
    page.recs = UI.RosterRecommendations(page, function(height)
        scrollBox:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, height > 0 and height + 6 or 0)
    end)

    local barTemplate = UI.HasTemplate("MinimalScrollBar") and "MinimalScrollBar" or "WowTrimScrollBar"
    local bar = CreateFrame("EventFrame", nil, page, barTemplate)
    bar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 6 - BAR_ROOM, 0)
    bar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 6 - BAR_ROOM, 0)
    bar:SetFrameLevel(scrollBox:GetFrameLevel() + 10)

    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(ROW_HEIGHT)
    view:SetElementInitializer("Button", function(row, member)
        if not row.cells then setupRow(row) end
        fillRow(row, member)
    end)
    ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, bar, view)
    UI.ListBar(scrollBox, bar, ROW_HEIGHT)

    emptyText = page:CreateFontString(nil, "ARTWORK", UI.Font("GameFontDisableLarge"))
    emptyText:SetPoint("CENTER")
    emptyText:Hide()
    rosterParts = { header, scrollBox, bar }

    buildDrawer()

    page:EnableMouse(true)
    page:SetScript("OnMouseDown", closeDrawer)
    scrollBox:HookScript("OnMouseDown", closeDrawer)

    page:HookScript("OnShow", function()
        if dirty then refresh() end
    end)
    ns.RegisterCallback(owner, "ROSTER_UPDATED", refresh)
    ns.RegisterCallback(owner, "LEDGER_UPDATED", refresh)
    ns.RegisterCallback(owner, "LOOK_CHANGED", refresh)
    ns:On("GET_ITEM_INFO_RECEIVED", UI.Settled(function()
        if drawer and drawer:IsOpen() and drawer.member then fillDrawer(drawer.member) end
    end, 0.5))
    refresh()
end

UI:RegisterPage({ key = "roster", label = "Roster", order = 20, build = build })

function UI:ShowMember(key, focus)
    UI:ShowPage("roster")
    local m = ns.Roster:Get(key)
    if not m or not drawer then return end
    if listView ~= "members" then showView("members") end
    selected = key
    local bar = drawer.sections.officer.bar
    if focus == "rank" then
        drawerView = "general"
        drawer.views:SetSelected(drawerView)
    end
    if focus == "rank" and bar:IsFolded() then bar:GetScript("OnClick")(bar) end
    fillDrawer(m)
    drawer:Open()
    showCoveredHeaders(false)
    updateSelection()
    if focus == "rank" then
        local scroll = drawer.scroll
        C_Timer.After(0, function() scroll:SetVerticalScroll(scroll:GetVerticalScrollRange() or 0) end)
    end
end

function UI:ShowPug(key)
    UI:ShowPage("roster")
    if not page then return end
    if listView ~= "pugs" then showView("pugs") end
    if page.search then page.search:SetText((key:gsub("%-.*$", ""))) end
    local m = ns.Roster:Get(key)
    if not (m and m.left and drawer) then return end
    if selected == key and drawer:IsOpen() and drawer.member and drawer.member.key == key then return end
    selected = key
    fillDrawer(m)
    drawer:Open()
end

function UI:PickMain(altKey)
    UI:PickMembers({
        title = "Main for " .. UI.MemberName(altKey),
        action = "Set main",
        single = true,
        exclude = function(m) return m.key == altKey or ns.Ledger:MainOf(m.key) ~= nil end,
        onPick = function(keys)
            if not ns.Ledger:Add("alt.set", { m = altKey, main = keys[1] }) then
                return "Not saved. It has alts of its own."

            end
        end,
    })
end
