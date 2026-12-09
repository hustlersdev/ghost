-- The Officers page is the officers' own. It opens on a dashboard of everything waiting on officers, each line
-- with its count and a click to where it is handled, beside the latest membership changes and guild log lines.
-- Its other tabs hold the guild log, which joins every team's log with the guild's own lines, and the membership
-- record of joins and departures, the recruiting status and the recruits members have recommended. Trials and the
-- Looking for guild list hold their places until their own build steps.

local ADDON, ns = ...
local UI = ns.UI

local ROW_HEIGHT = 18
local TABS = { { "dash", "Dashboard" }, { "log", "Guild log" }, { "members", "Membership" }, { "trials", "Trials" },
    { "recruit", "Recruitment" }, { "recommended", "Recommended" }, { "lfg", "Looking for guild" } }

local page, tabSeg, views = nil, nil, {}
local tab, query, logTeam, memberKind = "dash", "", "all", "all"
local refresh

local function Ledger() return ns.Ledger end

local function dateText(at)
    local _, m, d = Ledger()._civil(math.floor(at / Ledger().DAY))
    return UI.MONTHS[m]:sub(1, 3) .. " " .. d
end

-- Lines makes a scrolling list of text lines, made on first use.
local function lineList(parent)
    local scroll = UI:Scroll(parent, 400)
    scroll.rows = {}
    scroll:SetScript("OnSizeChanged", function(self, w) self.content:SetWidth(w) end)
    function scroll:Fill(lines, empty)
        for i, line in ipairs(lines) do
            local r = self.rows[i]
            if not r then
                r = CreateFrame("Button", nil, self.content)
                r:SetHeight(ROW_HEIGHT)
                r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
                r:SetPoint("RIGHT")
                local hl = r:CreateTexture(nil, "HIGHLIGHT")
                hl:SetAllPoints()
                hl:SetColorTexture(1, 1, 1, 0.05)
                r.text = UI:Text(r, "GameFontHighlightSmall")
                r.text:SetPoint("LEFT", 6, 0)
                r.text:SetPoint("RIGHT", -60, 0)
                r.text:SetJustifyH("LEFT")
                r.text:SetWordWrap(false)
                r.value = UI:Text(r, "GameFontNormal")
                r.value:SetPoint("RIGHT", -8, 0)
                self.rows[i] = r
            end
            r.text:SetText(line.text)
            r.value:SetText(line.value or "")
            r:SetScript("OnClick", line.click)
            r:EnableMouse(line.click ~= nil)
            r:Show()
        end
        for i = #lines + 1, #self.rows do self.rows[i]:Hide() end
        self:Fit(#lines * ROW_HEIGHT)
        if not self.empty then
            self.empty = UI:Text(self.content, "GameFontDisable")
            self.empty:SetPoint("TOPLEFT", 6, -4)
        end
        self.empty:SetText(empty or "")
        self.empty:SetShown(#lines == 0)
    end
    return scroll
end

------------------------------------------------------------------------------------------------------------
-- What the tabs read
------------------------------------------------------------------------------------------------------------

-- Waiting gathers what officers have to act on, each with its count and the page that handles it.
local function waiting()
    local L = Ledger()
    local st = L:State()
    local now = L:Now()
    local excuses = 0
    for evId, answers in pairs(st.answers) do
        local at = L:EventAt(evId)
        if not at or at >= now - L.DAY then
            for key, a in pairs(answers) do
                if (a.ans == "absent" or a.ans == "late") and not (st.reviews[evId] and st.reviews[evId][key]) then
                    excuses = excuses + 1
                end
            end
        end
    end
    local bankWaiting, bankApproved = 0, 0
    for _, r in pairs(st.bankReqs) do
        if r.status == "waiting" then bankWaiting = bankWaiting + 1 end
        if r.status == "approved" then bankApproved = bankApproved + 1 end
    end
    local crafts = 0
    for _, c in pairs(st.crafts) do
        if c.status == "open" then crafts = crafts + 1 end
    end
    local go = function(key) return function() UI:ShowPage(key) end end
    return {
        { text = "Absences and late answers to review", value = tostring(excuses), click = go("calendar") },
        { text = "Bank requests to approve", value = tostring(bankWaiting), click = go("bank") },
        { text = "Bank requests approved · not filled", value = tostring(bankApproved), click = go("bank") },
        { text = "Craft requests open", value = tostring(crafts), click = go("crafting") },
        { text = "Trials due for review", value = tostring(ns.Trials:Due()),
            click = function() UI:ShowOfficersTab("trials") end },
        { text = "Recommended recruits", value = tostring(UI.WaitingRecommendations()),
            click = function() UI:ShowOfficersTab("recommended") end },
        { text = "|cff808080Changes waiting for Discord|r", value = "–" },
    }
end

local function membership()
    local out = {}
    for _, m in ipairs(ns.Roster and ns.Roster:GetMembers(true) or {}) do
        local cls = m.class and LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[m.class] or ""
        local name = m.name or m.key
        if m.joinedAt then
            out[#out + 1] = { at = m.joinedAt, kind = "joined", key = m.key, name = name, cls = cls, gone = m.left }
        end
        if m.left and m.leftAt then
            out[#out + 1] = { at = m.leftAt, kind = "left", key = m.key, name = name, cls = cls, gone = true }
        end
    end
    table.sort(out, function(a, b) return a.at > b.at end)
    return out
end

local function logLines()
    local st = Ledger():State()
    local out = {}
    for i = #st.log, 1, -1 do
        local line = st.log[i]
        if line.text and (logTeam == "all" or (logTeam == "guild" and not line.team) or line.team == logTeam) then
            local team = line.team and st.teams[line.team]
            local who = line.d and line.d.m and (" · " .. UI.MemberName(line.d.m)) or ""
            local text = dateText(line.t) .. "  " .. (team and ("|cffffd100" .. team.name .. "|r · ") or "") ..
                line.text .. who .. " · " .. UI.MemberName(line.a)
            if query == "" or text:lower():find(query, 1, true) then
                local n = #dateText(line.t)
                out[#out + 1] = { text = "|cffaaaaaa" .. text:sub(1, n) .. "|r" .. text:sub(n + 1), plain = text }
            end
        end
    end
    return out
end

------------------------------------------------------------------------------------------------------------
-- Building
------------------------------------------------------------------------------------------------------------

local function copyDialog(lines)
    local plain = {}
    for i, l in ipairs(lines) do plain[i] = l.plain end
    UI:CopyText("Copy guild log", table.concat(plain, "\n"))
end

-- CopyText opens a dialog with the text selected, ready to copy out of the game.
function UI:CopyText(title, text)
    local dlg = UI:Dialog(title, 560, 380)
    local scroll = CreateFrame("ScrollFrame", nil, dlg.body, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT")
    scroll:SetPoint("BOTTOMRIGHT", -24, 0)
    local box = CreateFrame("EditBox", nil, scroll)
    box:SetMultiLine(true)
    box:SetFontObject("GameFontHighlightSmall")
    box:SetWidth(500)
    box:SetAutoFocus(false)
    box:SetText(text)
    box:SetScript("OnEscapePressed", function() UI:CloseDialog() end)
    scroll:SetScrollChild(box)
    box:HighlightText()
    box:SetFocus()
    UI:DialogButton(dlg, "Close", function() UI:CloseDialog() end)
end

local function build(container)
    page = container
    local search = UI:CreateSearchBox(page, "Search log and members", function(text)
        query = text
        refresh()
    end)
    search:SetWidth(180)
    tabSeg = UI:Segment(page.toolbar, 700, TABS, function(v)
        tab = v
        refresh()
    end)
    tabSeg:SetPoint("LEFT", search, "RIGHT", 10, 0)

    local body = CreateFrame("Frame", nil, page)
    body:SetPoint("TOPLEFT", 4, -4)
    body:SetPoint("BOTTOMRIGHT", -4, 4)

    -- Dashboard: what waits on the left, the latest membership changes and log lines on the right.
    local dash = CreateFrame("Frame", nil, body)
    dash:SetAllPoints()
    views.dash = dash
    local waitBar = UI:SectionBar(dash, "Waiting on officers")
    waitBar:SetPoint("TOPLEFT")
    waitBar:SetPoint("RIGHT", dash, "CENTER", -6, 0)
    dash.waiting = lineList(dash)
    dash.waiting:SetPoint("TOPLEFT", waitBar, "BOTTOMLEFT", 0, -2)
    dash.waiting:SetPoint("BOTTOMRIGHT", dash, "BOTTOM", -30, 150)
    -- Discord sync lists each officer with their companion's state. The companion and bot are their own build,
    -- so every officer reads Not set up until then.
    local syncBar = UI:SectionBar(dash, "Discord sync")
    syncBar:SetPoint("TOPLEFT", dash.waiting, "BOTTOMLEFT", 0, -8)
    syncBar:SetPoint("RIGHT", dash, "CENTER", -6, 0)
    syncBar.right:SetText("Bot · not connected")
    dash.sync = lineList(dash)
    dash.sync:SetPoint("TOPLEFT", syncBar, "BOTTOMLEFT", 0, -2)
    dash.sync:SetPoint("BOTTOMRIGHT", dash, "BOTTOM", -30, 0)
    local memBar = UI:SectionBar(dash, "Latest membership")
    memBar:SetPoint("TOPLEFT", dash, "TOP", 6, 0)
    memBar:SetPoint("RIGHT")
    dash.members = lineList(dash)
    dash.members:SetPoint("TOPLEFT", memBar, "BOTTOMLEFT", 0, -2)
    dash.members:SetPoint("RIGHT", -24, 0)
    dash.members:SetHeight(UI.Size("officers.members") or 140)
    -- Latest membership resizes from the grip under it, and the guild log takes what is left.
    local memGrip = UI:Grip(dash, "y", function() return dash.members:GetHeight() end, function(v)
        v = math.max(60, math.min(v, (dash:GetHeight() or 400) - 120))
        UI.Size("officers.members", v)
        dash.members:SetHeight(v)
    end, function()
        UI.ClearSize("officers.members")
        dash.members:SetHeight(140)
    end)
    memGrip:SetPoint("TOPLEFT", dash.members, "BOTTOMLEFT", 0, -1)
    memGrip:SetPoint("RIGHT")
    ns.RegisterCallback(dash, "LAYOUT_RESET", function() dash.members:SetHeight(140) end)
    local logBar = UI:SectionBar(dash, "Guild log")
    logBar:SetPoint("TOPLEFT", dash.members, "BOTTOMLEFT", 0, -8)
    logBar:SetPoint("RIGHT")
    dash.log = lineList(dash)
    dash.log:SetPoint("TOPLEFT", logBar, "BOTTOMLEFT", 0, -2)
    dash.log:SetPoint("BOTTOMRIGHT", -24, 0)

    -- Guild log: every line, filtered by team, searched, and copied out as text.
    local log = CreateFrame("Frame", nil, body)
    log:SetAllPoints()
    views.log = log
    log.team = UI:Dropdown(log, 160, function()
        local out = { { "all", "Every line" }, { "guild", "Guild only" } }
        for id, team in pairs(Ledger():State().teams) do out[#out + 1] = { id, team.name } end
        return out
    end, function(v)
        logTeam = v
        refresh()
    end)
    log.team:SetPoint("TOPLEFT", 6, -2)
    log.team:SetValue("all")
    log.copy = UI:Button(log, "Copy as text", 110, function() copyDialog(logLines()) end)
    log.copy:SetPoint("TOPRIGHT", -6, -1)
    log.list = lineList(log)
    log.list:SetPoint("TOPLEFT", 0, -28)
    log.list:SetPoint("BOTTOMRIGHT", -24, 0)

    -- Membership: every join and departure, newest first, with those gone marked.
    local members = CreateFrame("Frame", nil, body)
    members:SetAllPoints()
    views.members = members
    members.kind = UI:Dropdown(members, 140, function()
        return { { "all", "All changes" }, { "joined", "Joined" }, { "left", "Left" } }
    end, function(v)
        memberKind = v
        refresh()
    end)
    members.kind:SetPoint("TOPLEFT", 6, -2)
    members.kind:SetValue("all")
    members.list = lineList(members)
    members.list:SetPoint("TOPLEFT", 0, -28)
    members.list:SetPoint("BOTTOMRIGHT", -24, 0)

    views.trials = UI.BuildTrials(body, lineList)
    views.recruit = UI.BuildRecruitEditor(body)
    local rec = CreateFrame("Frame", nil, body)
    rec:SetAllPoints()
    local recBar = UI:SectionBar(rec, "Recommended")
    recBar:SetPoint("TOPLEFT")
    recBar:SetPoint("TOPRIGHT")
    rec.list = lineList(rec)
    rec.list:SetPoint("TOPLEFT", recBar, "BOTTOMLEFT", 0, -2)
    rec.list:SetPoint("BOTTOMRIGHT", -24, 0)
    views.recommended = rec
    local lfg = CreateFrame("Frame", nil, body)
    lfg:SetAllPoints()
    local lfgBar = UI:SectionBar(lfg, "Looking for guild")
    lfgBar:SetPoint("TOPLEFT")
    lfgBar:SetPoint("TOPRIGHT")
    lfgBar.right:SetText("Players on this realm · last week")
    lfg.list = lineList(lfg)
    lfg.list:SetPoint("TOPLEFT", lfgBar, "BOTTOMLEFT", 0, -2)
    lfg.list:SetPoint("BOTTOMRIGHT", -24, 0)
    views.lfg = lfg
    ns.RegisterCallback(lfg, "LFG_UPDATED", function() refresh() end)

    page:HookScript("OnShow", refresh)
    ns.RegisterCallback(page, "LEDGER_UPDATED", refresh)
    ns.RegisterCallback(page, "ROSTER_UPDATED", refresh)
    refresh()
end

local function memberLines(kind, limit)
    local out = {}
    for _, m in ipairs(membership()) do
        if (kind == "all" or kind == m.kind) and (query == "" or m.name:lower():find(query, 1, true)) then
            local cr, cg, cb = UI.ClassColor(m.key)
            out[#out + 1] = { text = string.format("|cffaaaaaa%s|r  |cff%02x%02x%02x%s|r%s · %s%s", dateText(m.at),
                cr * 255, cg * 255, cb * 255, m.name, m.cls ~= "" and (" · " .. m.cls) or "",
                m.kind == "joined" and UI.Good() .. "Joined|r" or UI.Bad() .. "Left|r",
                m.gone and " · |cff808080Gone|r" or "") }
            if limit and #out >= limit then break end
        end
    end
    return out
end

refresh = function()
    if not page or not page:IsVisible() then return end
    tabSeg:SetSelected(tab)
    for key, v in pairs(views) do v:SetShown(key == tab) end
    if tab == "dash" then
        views.dash.waiting:Fill(waiting())
        views.dash.members:Fill(memberLines("all", 8), "Nothing yet")
        local sync = {}
        for _, m in ipairs(ns.Roster and ns.Roster:GetMembers() or {}) do
            if Ledger():IsOfficerKey(m.key) then
                sync[#sync + 1] = { text = UI.MemberName(m.key) .. " · companion", value = "|cff808080Not set up|r" }
            end
        end
        views.dash.sync:Fill(sync, "No officers seen")
        local lines = logLines()
        while #lines > 30 do table.remove(lines) end
        views.dash.log:Fill(lines, "Nothing yet")
    elseif tab == "log" then
        views.log.list:Fill(logLines(), "Nothing yet")
    elseif tab == "members" then
        views.members.list:Fill(memberLines(memberKind), "Nothing yet")
    elseif tab == "lfg" then
        views.lfg.list:Fill(UI.PlayerListingLines(query), "Nobody listed yet")
    elseif tab == "trials" then
        views.trials:Refresh(query)
    elseif tab == "recommended" then
        views.recommended.list:Fill(UI.RecommendLines(query), "No recommendations")
    end
end

-- ShowOfficersTab opens the page on one tab, and "copy" opens the guild log as text to copy.
function UI:ShowOfficersTab(key)
    if key == "copy" then return copyDialog(logLines()) end
    tab = key
    UI:ShowPage("officers")
    refresh()
end

UI:RegisterPage({ key = "officers", label = "Officers", order = 110, officer = true, build = build })
