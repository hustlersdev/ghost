-- The Overview answers what is going on in the guild at a glance. The left half holds the guild's message of the
-- day and its information text, which officers edit in place, and the right half the player's coming events and
-- the guild's recent activity. Each section scrolls on its own, so the page itself never does.

local ADDON, ns = ...
local UI = ns.UI

local LINE_HEIGHT = 18
local EVENT_DAYS = 28
local ACTIVITY_DAYS = 30
local ACTIVITY_MAX = 60
local HOVER = "Interface\\FriendsFrame\\UI-FriendsFrame-HighlightBar-Blue"

local page
local refresh

local function Ledger() return ns.Ledger end
local function todayDays() return math.floor(Ledger():Now() / Ledger().DAY) end

local function canEditMotd() return CanEditMOTD and CanEditMOTD() end
local function canEditInfo() return CanEditGuildInfo and CanEditGuildInfo() end

local function dayText(days)
    local _, m, d = Ledger()._civil(days)
    return UI.WEEKDAYS_SHORT[Ledger()._weekday(days)] .. " " .. d .. " " .. UI.MONTHS[m]:sub(1, 3)
end

local function shortDate(seconds)
    local _, m, d = Ledger()._civil(math.floor(seconds / Ledger().DAY))
    return UI.MONTHS[m]:sub(1, 3) .. " " .. d
end

------------------------------------------------------------------------------------------------------------
-- Sections
------------------------------------------------------------------------------------------------------------

-- A section is a header bar over a body. Sections in one column share its height: a folded one shrinks to its
-- bar, and the rest split what is left.
local function section(parent, title, foldKey)
    local s = CreateFrame("Frame", nil, parent)
    s.bar = UI:SectionBar(s, title, foldKey, function() refresh() end)
    s.bar:SetPoint("TOPLEFT")
    s.bar:SetPoint("TOPRIGHT")
    s.body = CreateFrame("Frame", nil, s)
    s.body:SetPoint("TOPLEFT", s.bar, "BOTTOMLEFT", 0, -4)
    s.body:SetPoint("BOTTOMRIGHT")
    return s
end

-- Stack lays sections down a column. fixed gives a section a set body height; the rest share what is left.
local function stack(column, sections, fixed)
    local height = column:GetHeight() or 0
    local free, flexible = height, 0
    for _, s in ipairs(sections) do
        local folded = s.bar:IsFolded()
        s.body:SetShown(not folded)
        free = free - 22 - 6
        if not folded then
            if fixed[s] then free = free - fixed[s] - 4 else flexible = flexible + 1 end
        end
    end
    local share = flexible > 0 and math.max(40, free / flexible) or 0
    local y = 0
    for _, s in ipairs(sections) do
        local h = 22
        if not s.bar:IsFolded() then h = h + 4 + (fixed[s] or share) end
        s:ClearAllPoints()
        s:SetPoint("TOPLEFT", column, "TOPLEFT", 0, -y)
        s:SetPoint("RIGHT", column, "RIGHT")
        s:SetHeight(h)
        y = y + h + 6
    end
end

------------------------------------------------------------------------------------------------------------
-- Lines in the right column
------------------------------------------------------------------------------------------------------------

local function lineButton(list, i)
    list.lines = list.lines or {}
    local line = list.lines[i]
    if line then return line end
    line = CreateFrame("Button", nil, list)
    line:SetHeight(LINE_HEIGHT)
    line:SetPoint("TOPLEFT", 0, -(i - 1) * LINE_HEIGHT)
    line:SetPoint("RIGHT")
    local hover = line:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetTexture(HOVER)
    hover:SetBlendMode("ADD")
    line.when = UI:Text(line, "GameFontNormalSmall")
    line.when:SetPoint("LEFT", 4, 0)
    line.when:SetWidth(118)
    line.what = UI:Text(line, "GameFontHighlightSmall")
    line.what:SetPoint("LEFT", line.when, "RIGHT", 6, 0)
    line.what:SetPoint("RIGHT", -96, 0)
    line.what:SetWordWrap(false)
    line.state = UI:Text(line, "GameFontHighlightSmall")
    line.state:SetPoint("RIGHT", -6, 0)
    line.state:SetJustifyH("RIGHT")
    line:SetScript("OnEnter", function(self)
        if not self.tip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        for n, text in ipairs(self.tip) do
            if n == 1 then GameTooltip:SetText(text) else GameTooltip:AddLine(text, 1, 1, 1) end
        end
        GameTooltip:Show()
    end)
    line:SetScript("OnLeave", GameTooltip_Hide)
    list.lines[i] = line
    return line
end

local function showList(scroll, rows, empty)
    local list = scroll.content
    list:SetWidth(math.max(1, scroll:GetWidth() - 4))
    for i, row in ipairs(rows) do
        local line = lineButton(list, i)
        line.when:SetText(row.when)
        line.what:SetText(row.what)
        line.state:SetText(row.state or "")
        local c = row.color or { 1, 1, 1 }
        line.state:SetTextColor(c[1], c[2], c[3])
        line.tip = row.tip
        line:SetScript("OnClick", row.click)
        line:Show()
    end
    for i = #rows + 1, #(list.lines or {}) do list.lines[i]:Hide() end
    scroll.empty:SetShown(#rows == 0)
    scroll.empty:SetText(empty)
    scroll:Fit(#rows * LINE_HEIGHT)
end

-- Coming events are the player's own teams' nights and the guild-wide events, over the next four weeks.
local function comingRows()
    local L = Ledger()
    local rows = {}
    local now = L:Now()
    for _, ev in ipairs(L:Events(todayDays(), EVENT_DAYS)) do
        local mine = not ev.team or L:TeamRole(ev.team) ~= nil
        if mine and not ev.cancelled and ev.at + (ev.len or 180) * 60 > now then
            local days = math.floor(ev.at / L.DAY)
            local team = ev.team and L:State().teams[ev.team]
            local name = ev.night and (ev.raid or "Raid night") or ev.name
            local ans = L:AnswerFor(ev)
            rows[#rows + 1] = {
                when = dayText(days) .. " · " .. UI.Clock((ev.at % L.DAY) / 60),
                what = name .. (team and (" · " .. team.name) or ""),
                state = ans and UI.ANSWER_TEXT and UI.ANSWER_TEXT[ans] or (ev.team and "" or "Open"),
                color = ans and UI.ANSWER_COLOR and UI.ANSWER_COLOR[ans] or { 0.6, 0.6, 0.6 },
                tip = { name, team and team.name or "Whole guild" },
                click = function() if UI.OpenEvent then UI:OpenEvent(ev) end end,
            }
        end
    end
    return rows
end

-- Recent activity keeps to members joining and leaving and raid nights held, newest first. Loot joins it once
-- loot history is recorded.
local function activityRows()
    local L = Ledger()
    local since = L:Now() - ACTIVITY_DAYS * L.DAY
    local items = {}
    if ns.Roster then
        for _, m in ipairs(ns.Roster:GetMembers(true)) do
            if m.left and m.leftAt and m.leftAt >= since then
                items[#items + 1] = { at = m.leftAt, what = (m.name or m.key) .. " left", key = m.key }
            elseif m.joinedAt and m.joinedAt >= since then
                items[#items + 1] = { at = m.joinedAt, what = (m.name or m.key) .. " joined", key = m.key }
            end
        end
    end
    local st = L:State()
    for evId, run in pairs(st.runs) do
        if run.start and run.start >= since then
            local teamId = evId:match("^(.-)@")
            local team = teamId and st.teams[teamId]
            local ev = st.events[evId]
            local name = (ev and ev.name) or (team and (team.name .. " raid night")) or "Raid night"
            local count = 0
            for _ in pairs(run.seen or {}) do count = count + 1 end
            items[#items + 1] = { at = run.start, what = name .. " held", state = count > 0 and (count .. " seen") }
        end
    end
    for _, item in ipairs(ns.Loot and ns.Loot.Recent and ns.Loot:Recent(since) or {}) do items[#items + 1] = item end
    table.sort(items, function(x, y) return x.at > y.at end)
    local rows = {}
    for i = 1, math.min(#items, ACTIVITY_MAX) do
        local item = items[i]
        rows[i] = { when = shortDate(item.at), what = item.what, state = item.state, color = { 0.6, 0.6, 0.6 },
            click = item.click }
    end
    return rows
end

------------------------------------------------------------------------------------------------------------
-- The message of the day and the guild information
------------------------------------------------------------------------------------------------------------

-- Each text shows as plain text, and for an officer the text is a box to type into: Enter saves, Escape puts the
-- guild's text back, and Shift+Enter starts a new line in the information. The message of the day is one line in
-- the game, but its box wraps so the whole message shows, and Enter there always saves.
local function textBox(parent, multi, onSave)
    local box = CreateFrame("EditBox", nil, parent)
    box:SetFontObject("GameFontHighlight")
    box:SetAutoFocus(false)
    box:SetMultiLine(true)
    box:SetTextInsets(6, 6, 4, 4)
    box:SetMaxLetters(multi and 500 or 128)
    local bg = box:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(1, 1, 1, 0)
    box.bg = bg
    box:SetScript("OnEditFocusGained", function(self) self.bg:SetColorTexture(0, 0, 0, 0.4) end)
    box:SetScript("OnEditFocusLost", function(self)
        self.bg:SetColorTexture(1, 1, 1, 0)
        refresh()
    end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEnterPressed", function(self)
        if multi and IsShiftKeyDown() then
            self:Insert("\n")
            return
        end
        local text = self:GetText() or ""
        if not multi then text = text:gsub("\n", " ") end
        onSave(text)
        self:ClearFocus()
    end)
    return box
end

local function fillTexts()
    local motd = (GetGuildRosterMOTD and GetGuildRosterMOTD()) or ""
    local info = (GetGuildInfoText and GetGuildInfoText()) or ""
    local m = page.motd
    if not m.box:HasFocus() then m.box:SetText(motd) end
    m.box:EnableMouse(canEditMotd() and true or false)
    m.empty:SetShown(motd == "" and not m.box:HasFocus())
    m.empty:SetText(canEditMotd() and "Click to write" or "None")
    local i = page.info
    if not i.box:HasFocus() then i.box:SetText(info) end
    i.box:EnableMouse(canEditInfo() and true or false)
    i.empty:SetShown(info == "" and not i.box:HasFocus())
    i.empty:SetText(canEditInfo() and "Click to write" or "None")
end

------------------------------------------------------------------------------------------------------------
-- Building and refreshing
------------------------------------------------------------------------------------------------------------

refresh = function()
    if not page or not page:IsVisible() then return end
    local inGuild = IsInGuild()
    page.left:SetShown(inGuild)
    page.right:SetShown(inGuild)
    page.outside:SetShown(not inGuild)
    if not inGuild then
        -- A pick-up player sees the run through its roll: the loot master and the rule, and the item while open.
        local s = ns.Roll and ns.Roll.session
        if s then
            page.run:SetText("Loot master · " .. UI.MemberName(s.lm) .. "\nRule · " ..
                (s.rule == "msos" and "MS > OS" or s.rule) .. (s.plusOne and " +1" or "") ..
                (s.award and "" or ("\nRolling · " .. (s.link or ""))))
        else
            page.run:SetText("|cff808080None · a guild's loot rolls show here in its runs|r")
        end
        local l = ns.Lfg and ns.Lfg:Listing()
        page.lfgStatus:SetText(l and l.on and ("Listed · " .. UI.ListingText({ role = l.role, spec = l.spec,
            nights = table.concat(l.nights, ","), pace = l.pace }, "")) or "Not listed")
        local guilds = UI.GuildListingLines()
        for i, b in ipairs(page.guilds) do
            local g = guilds[i]
            b:SetShown(g ~= nil)
            if g then
                b.text:SetText(g.text)
                b:SetScript("OnClick", function()
                    if ChatFrame_SendTell and g.from then ChatFrame_SendTell((g.from:gsub("%-.*$", ""))) end
                end)
            end
        end
        page.guildsNone:SetShown(#guilds == 0)
        return
    end

    fillTexts()
    -- The message section is as tall as its wrapped text, and the information takes the rest of the column. A
    -- hidden line in the same font and width measures the text.
    local measure = page.motd.measure
    measure:SetWidth(math.max(60, (page.left:GetWidth() or 300) - 14))
    measure:SetText(page.motd.box:GetText() or "")
    local motdHeight = math.max(24, math.min(160, (measure:GetStringHeight() or 14) + 12))
    page.motd.box:SetHeight(motdHeight)
    page.recruit.text:SetText(UI.RecruitingText())
    page.recruit.edit:SetShown(ns.Ledger:IsOfficerKey(ns:PlayerKey()))
    local recruitHeight = math.max(20, (page.recruit.text:GetStringHeight() or 14) + 8)
    stack(page.left, { page.motd, page.info, page.recruit },
        { [page.motd] = motdHeight, [page.recruit] = recruitHeight })
    -- Coming up keeps a height the player dragged its grip to, and Recent activity takes the rest.
    local comingFixed = {}
    local both = not page.coming.bar:IsFolded() and not page.activity.bar:IsFolded()
    if both and UI.Size("overview.coming") then
        comingFixed[page.coming] = math.max(40, math.min(UI.Size("overview.coming"),
            (page.right:GetHeight() or 400) - 120))
    end
    stack(page.right, { page.coming, page.activity }, comingFixed)
    page.comingGrip:ClearAllPoints()
    page.comingGrip:SetPoint("TOPLEFT", page.coming, "BOTTOMLEFT", 0, -1)
    page.comingGrip:SetPoint("RIGHT", page.coming, "RIGHT")
    page.comingGrip:SetShown(both)

    local coming = page.filter(comingRows())
    page.coming.bar.right:SetText(#coming > 0 and tostring(#coming) or "")
    showList(page.coming.scroll, coming, "Nothing planned")
    showList(page.activity.scroll, page.filter(activityRows()), "Nothing recent")
    local w = page.info.scroll:GetWidth() - 4
    page.info.box:SetWidth(math.max(1, w))
    page.info.scroll:Fit(math.max(page.info.scroll:GetHeight() or 0, (page.info.box:GetHeight() or 0)))
end

local function scrollSection(s)
    s.scroll = UI:Scroll(s.body, 300)
    s.scroll:SetPoint("TOPLEFT")
    s.scroll:SetPoint("BOTTOMRIGHT", -24, 0)
    s.scroll.empty = UI:Text(s.body, "GameFontDisable")
    s.scroll.empty:SetPoint("TOPLEFT", 6, -4)
end

local function build(container)
    page = container
    page.query = ""
    page.filter = function(rows)
        if page.query == "" then return rows end
        local out = {}
        for _, r in ipairs(rows) do
            if ((r.what or "") .. " " .. (r.when or "")):lower():find(page.query, 1, true) then out[#out + 1] = r end
        end
        return out
    end
    page.search = UI:CreateSearchBox(page, "Search events and activity", function(text)
        page.query = text
        refresh()
    end)
    page.left = CreateFrame("Frame", nil, page)
    page.left:SetPoint("TOPLEFT", 6, -6)
    page.left:SetPoint("BOTTOMRIGHT", page, "BOTTOM", -6, 6)
    page.right = CreateFrame("Frame", nil, page)
    page.right:SetPoint("TOPLEFT", page, "TOP", 6, -6)
    page.right:SetPoint("BOTTOMRIGHT", -6, 6)

    page.motd = section(page.left, "Message of the day", "overview.motd")
    page.motd.box = textBox(page.motd.body, false, function(text)
        if canEditMotd() and GuildSetMOTD then GuildSetMOTD(text) end
    end)
    page.motd.box:SetPoint("TOPLEFT")
    page.motd.box:SetPoint("RIGHT")
    page.motd.measure = UI:Text(page.motd.body, "GameFontHighlight")
    page.motd.measure:SetJustifyH("LEFT")
    page.motd.measure:SetWordWrap(true)
    page.motd.measure:SetAlpha(0)
    page.motd.empty = UI:Text(page.motd.body, "GameFontDisable")
    page.motd.empty:SetPoint("TOPLEFT", 6, -4)

    page.info = section(page.left, "Guild information", "overview.info")
    scrollSection(page.info)
    page.info.box = textBox(page.info.scroll.content, true, function(text)
        if canEditInfo() and SetGuildInfoText then SetGuildInfoText(text) end
    end)
    page.info.box:SetPoint("TOPLEFT")
    page.info.box:SetHeight(400)
    page.info.box:SetScript("OnTextChanged", function(self)
        local lines = self:GetNumLines() or 1
        self:SetHeight(math.max(page.info.scroll:GetHeight() or 0, lines * 14 + 12))
    end)
    page.info.scroll.empty:Hide()
    page.info.empty = UI:Text(page.info.body, "GameFontDisable")
    page.info.empty:SetPoint("TOPLEFT", 6, -4)

    -- The recruiting status every member reads, with Edit for officers.
    page.recruit = section(page.left, "Recruiting", "overview.recruit")
    page.recruit.text = UI:Text(page.recruit.body, "GameFontHighlight")
    page.recruit.text:SetPoint("TOPLEFT", 6, -2)
    page.recruit.text:SetPoint("RIGHT", -70, 0)
    page.recruit.text:SetJustifyH("LEFT")
    page.recruit.text:SetSpacing(3)
    page.recruit.edit = UI:Button(page.recruit.body, "Edit", 60, function() UI:ShowOfficersTab("recruit") end)
    page.recruit.edit:SetPoint("TOPRIGHT", -2, 0)

    page.coming = section(page.right, "Coming up", "overview.coming")
    scrollSection(page.coming)
    page.activity = section(page.right, "Recent activity", "overview.activity")
    page.comingGrip = UI:Grip(page.right, "y", function() return page.coming.body:GetHeight() end, function(v)
        if v ~= UI.Size("overview.coming") then
            UI.Size("overview.coming", v)
            refresh()
        end
    end, function()
        UI.ClearSize("overview.coming")
        refresh()
    end)
    ns.RegisterCallback(page, "LAYOUT_RESET", function() refresh() end)
    scrollSection(page.activity)

    -- A player in no guild sees what GHOST does once a guild runs it, the games, and any guild run they are in.
    local outside = CreateFrame("Frame", nil, page)
    outside:SetPoint("TOPLEFT", 6, -6)
    outside:SetPoint("BOTTOMRIGHT", -6, 6)
    page.outside = outside
    local whatBar = UI:SectionBar(outside, "With a guild")
    whatBar:SetPoint("TOPLEFT")
    whatBar:SetPoint("RIGHT", outside, "CENTER", -6, 0)
    local what = UI:Text(outside, "GameFontHighlight", table.concat({
        "Roster · gear · professions · alts",
        "Teams · raid nights · attendance",
        "Calendar · events · answers",
        "Loot history · roll window · +1",
        "Crafting · requests",
        "Guild bank · requests",
        "Layers · swaps",
    }, "\n"))
    what:SetPoint("TOPLEFT", whatBar, "BOTTOMLEFT", 10, -10)
    what:SetJustifyH("LEFT")
    what:SetSpacing(6)
    local whatNote = UI:Text(outside, "GameFontDisableSmall", "Once a guild runs GHOST · its members sync in game")
    whatNote:SetPoint("TOPLEFT", what, "BOTTOMLEFT", 0, -12)

    -- The player's own listing and the guilds recruiting publicly on this realm.
    local lfgBar = UI:SectionBar(outside, "Looking for guild")
    lfgBar:SetPoint("TOPLEFT", whatNote, "BOTTOMLEFT", -10, -20)
    lfgBar:SetPoint("RIGHT", outside, "CENTER", -6, 0)
    page.lfgStatus = UI:Text(outside, "GameFontHighlight")
    page.lfgStatus:SetPoint("TOPLEFT", lfgBar, "BOTTOMLEFT", 10, -10)
    page.lfgStatus:SetPoint("RIGHT", outside, "CENTER", -16, 0)
    page.lfgStatus:SetJustifyH("LEFT")
    local lfgEdit = UI:Button(outside, "Edit listing", 110, function() UI:ListingDialog() end)
    lfgEdit:SetPoint("TOPLEFT", page.lfgStatus, "BOTTOMLEFT", 0, -8)
    local guildsBar = UI:SectionBar(outside, "Guilds recruiting")
    guildsBar:SetPoint("TOPLEFT", lfgEdit, "BOTTOMLEFT", -10, -20)
    guildsBar:SetPoint("RIGHT", outside, "CENTER", -6, 0)
    page.guilds = {}
    for i = 1, 6 do
        local b = CreateFrame("Button", nil, outside)
        b:SetHeight(18)
        b:SetPoint("TOPLEFT", guildsBar, "BOTTOMLEFT", 10, -6 - (i - 1) * 19)
        b:SetPoint("RIGHT", outside, "CENTER", -16, 0)
        b.text = UI:Text(b, "GameFontHighlightSmall")
        b.text:SetAllPoints()
        b.text:SetJustifyH("LEFT")
        b.text:SetWordWrap(false)
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.05)
        page.guilds[i] = b
    end
    page.guildsNone = UI:Text(outside, "GameFontDisable", "None heard yet")
    page.guildsNone:SetPoint("TOPLEFT", guildsBar, "BOTTOMLEFT", 10, -6)
    ns.RegisterCallback(page, "LFG_UPDATED", function() refresh() end)

    local gamesBar = UI:SectionBar(outside, "Games")
    gamesBar:SetPoint("TOPLEFT", outside, "TOP", 6, 0)
    gamesBar:SetPoint("RIGHT")
    local gamesText = UI:Text(outside, "GameFontHighlight", "Deathroll · pots · 1v1 · no-risk · open to all")
    gamesText:SetPoint("TOPLEFT", gamesBar, "BOTTOMLEFT", 10, -10)
    local gamesButton = UI:Button(outside, "Open Games", 120, function() UI:ShowPage("games") end)
    gamesButton:SetPoint("TOPLEFT", gamesText, "BOTTOMLEFT", 0, -8)

    local runBar = UI:SectionBar(outside, "Guild run")
    runBar:SetPoint("TOPLEFT", gamesButton, "BOTTOMLEFT", -10, -20)
    runBar:SetPoint("RIGHT")
    page.run = UI:Text(outside, "GameFontHighlight")
    page.run:SetPoint("TOPLEFT", runBar, "BOTTOMLEFT", 10, -10)
    page.run:SetPoint("RIGHT", -10, 0)
    page.run:SetJustifyH("LEFT")
    page.run:SetSpacing(4)

    page:HookScript("OnShow", refresh)
    page:SetScript("OnSizeChanged", function() refresh() end)
    ns.RegisterCallback(page, "LEDGER_UPDATED", refresh)
    ns.RegisterCallback(page, "ROSTER_UPDATED", refresh)
    ns.RegisterCallback(page, "LOOT_UPDATED", refresh)
    ns.RegisterCallback(page, "ROLL_CHANGED", refresh)
    ns:On("GUILD_MOTD", function() refresh() end)
    refresh()
end

UI:RegisterPage({ key = "overview", label = "Overview", order = 10, outsideGuild = true, build = build })
