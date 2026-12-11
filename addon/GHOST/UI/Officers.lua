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
-- The whole log's other filters: who did it, what kind of action, and how far back.
local logWho, logKind, logSince = "all", "all", "all"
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
    scroll:EdgeToEdge(24, 0, true)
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
                r.stripe = r:CreateTexture(nil, "BACKGROUND")
                r.stripe:SetAllPoints()
                UI.Shade(r.stripe, "stripe")
                r.stripe:SetShown(i % 2 == 0)
                r.value = UI:Text(r, "GameFontNormal")
                r.value:SetPoint("RIGHT", -8, 0)
                r.text = UI:Text(r, "GameFontHighlightSmall")
                r.text:SetPoint("LEFT", 6, 0)
                r.text:SetPoint("RIGHT", r.value, "LEFT", -12, 0)
                r.text:SetJustifyH("LEFT")
                r.text:SetWordWrap(false)
                self.rows[i] = r
            end
            r.text:SetText(line.text)
            r.value:SetText(line.value or "")
            r:SetScript("OnClick", line.click)
            UI.LineTip(r, line.tip)
            r:EnableMouse(line.click ~= nil or line.tip ~= nil)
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

-- Waiting gathers what officers have to act on, in the design's order, each with its count and the page or tab
-- that handles it.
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
    local fills = 0
    for _, asks in pairs(st.fills or {}) do
        for _, f in pairs(asks) do
            if f.st == "asked" then fills = fills + 1 end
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
    local otab = function(key) return function() UI:ShowOfficersTab(key) end end
    return {
        { text = "Trials to review", n = ns.Trials:Due(), click = otab("trials") },
        { text = "Recommended recruits", n = UI.WaitingRecommendations(), click = otab("recommended") },
        { text = "Absences", n = excuses, click = go("calendar") },
        { text = "Fill-in requests", n = fills, click = go("calendar") },
        { text = "Bank requests", n = bankWaiting, click = go("bank") },
        { text = "Bank withdrawals", n = bankApproved, click = go("bank") },
        { text = "Craft requests", n = crafts, click = go("crafting") },
        -- Entries made since the companion last read the save, which go out at an officer's next reload.
        { text = "Changes for Discord", n = ns.Bridge and ns.Bridge:LastSeen() and ns.Bridge:PendingCount() or 0 },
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

-- Each log line's action, by the ledger entry behind it, for the whole log's Action filter.
local LOG_KINDS = {
    { "teams", "Teams", { "^team%." } },
    { "raids", "Raids and events", { "^night", "^event%.", "^answer$", "^review$", "^run%.", "^fill$" } },
    { "loot", "Loot", { "^loot%.", "^reserve$" } },
    { "members", "Members", { "^alt%.", "^role", "^away%.", "^rank$" } },
    { "recruiting", "Recruiting", { "^trial", "^rec", "^recruit" } },
    { "guild", "Guild settings", { "^orole$", "^page%.", "^perm%.", "^guild", "^invite", "^pub%." } },
    { "bank", "Bank", { "^bank" } },
    { "crafting", "Crafting", { "^craft" } },
    { "notes", "Notes", { "^note" } },
}
local function logKindOf(k)
    for _, kind in ipairs(LOG_KINDS) do
        for _, pattern in ipairs(kind[3]) do
            if tostring(k or ""):find(pattern) then return kind[1] end
        end
    end
    return "other"
end
UI.LogKindOf = logKindOf

local LOG_SINCE = { { "all", "Any time" }, { "1", "Today" }, { "7", "Last 7 days" }, { "30", "Last 30 days" },
    { "90", "Last 90 days" } }

local function logLines()
    local st = Ledger():State()
    local out = {}
    local since = logSince ~= "all" and (Ledger():Now() - tonumber(logSince) * Ledger().DAY) or nil
    for i = #st.log, 1, -1 do
        local line = st.log[i]
        if line.text and (logTeam == "all" or (logTeam == "guild" and not line.team) or line.team == logTeam)
            and (logWho == "all" or line.a == logWho) and (logKind == "all" or logKindOf(line.k) == logKind)
            and (not since or line.t >= since) then
            local plain = UI.LogSentence(line, true)
            if query == "" or plain:lower():find(query, 1, true) then
                local when = UI.LogTime(line.t)
                out[#out + 1] = { text = UI.LogSentence(line), value = UI.Hex("dim") .. when .. "|r",
                    plain = when .. "  " .. plain, tip = plain }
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
    UI.AutoBar(scroll)
    box:HighlightText()
    box:SetFocus()
    UI:DialogButton(dlg, "Close", function() UI:CloseDialog() end)
end

-- Panel is a titled card whose rows size it: each row has text on the left and a value on the right, and an
-- optional button sits under the rows.
local PANEL_ROW = 24
local function panel(parent, title, buttonText, onButton)
    local p = CreateFrame("Frame", nil, parent)
    UI.Card(p)
    p.bar = UI:SectionBar(p, title)
    p.bar:SetPoint("TOPLEFT")
    p.bar:SetPoint("TOPRIGHT")
    p.rows = {}
    if buttonText then
        -- These open another tab, so they are quiet buttons: the design keeps red for actions.
        p.button = UI:FlatButton(p, buttonText, 90, onButton)
        p.button:SetHeight(20)
    end
    function p:Fill(lines, status, empty)
        self.bar.right:SetText(status or "")
        if #lines == 0 and empty then lines = { { text = "|cff808080" .. empty .. "|r" } } end
        for i, line in ipairs(lines) do
            local r = self.rows[i]
            if not r then
                r = CreateFrame("Button", nil, self)
                r:SetHeight(PANEL_ROW)
                r:SetPoint("TOPLEFT", self.bar, "BOTTOMLEFT", 0, -(i - 1) * PANEL_ROW)
                r:SetPoint("RIGHT")
                r.stripe = r:CreateTexture(nil, "BACKGROUND", nil, 1)
                r.stripe:SetAllPoints()
                r.stripe:SetColorTexture(1, 1, 1, 0.03)
                r.stripe:SetShown(i % 2 == 0)
                local hl = r:CreateTexture(nil, "HIGHLIGHT")
                hl:SetAllPoints()
                hl:SetColorTexture(1, 1, 1, 0.05)
                r.value = UI:Text(r, "GameFontHighlight")
                r.value:SetPoint("RIGHT", -10, 0)
                r.value:SetJustifyH("RIGHT")
                r.text = UI:Text(r, "GameFontHighlight")
                r.text:SetPoint("LEFT", 10, 0)
                r.text:SetPoint("RIGHT", r.value, "LEFT", -12, 0)
                r.text:SetJustifyH("LEFT")
                r.text:SetWordWrap(false)
                self.rows[i] = r
            end
            r.text:SetText(line.text)
            r.value:SetText(line.value or "")
            r:SetScript("OnClick", line.click)
            UI.LineTip(r, line.tip)
            r:EnableMouse(line.click ~= nil or line.tip ~= nil)
            r:Show()
        end
        for i = #lines + 1, #self.rows do self.rows[i]:Hide() end
        local h = 22 + #lines * PANEL_ROW + 4
        if self.button and self.button:IsShown() then
            self.button:ClearAllPoints()
            self.button:SetPoint("TOPLEFT", self.bar, "BOTTOMLEFT", 8, -(#lines * PANEL_ROW) - 4)
            h = h + 26
        end
        self:SetHeight(h)
    end
    return p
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

    -- Dashboard, as the design lays it out: what waits, the latest membership and the latest log lines down the
    -- left, and recruiting, Discord sync and the companion's setup down the right. Each is a titled panel with its
    -- status on the right of the title and its lines as rows, the name left and the value right.
    local dash = CreateFrame("Frame", nil, body)
    dash:SetAllPoints()
    views.dash = dash
    local left = CreateFrame("Frame", nil, dash)
    left:SetPoint("TOPLEFT")
    left:SetPoint("BOTTOMRIGHT", dash, "BOTTOM", -5, 0)
    local right = CreateFrame("Frame", nil, dash)
    right:SetPoint("TOPLEFT", dash, "TOP", 5, 0)
    right:SetPoint("BOTTOMRIGHT")
    dash.waiting = panel(left, "Waiting")
    dash.waiting:SetPoint("TOPLEFT")
    dash.waiting:SetPoint("RIGHT")
    dash.members = panel(left, "Membership", "Full record", function() UI:ShowOfficersTab("members") end)
    dash.members:SetPoint("TOPLEFT", dash.waiting, "BOTTOMLEFT", 0, -10)
    dash.members:SetPoint("RIGHT")
    dash.log = panel(left, "Guild log")
    dash.log:SetPoint("TOPLEFT", dash.members, "BOTTOMLEFT", 0, -10)
    dash.log:SetPoint("RIGHT")
    -- The header's expand control opens the whole log over the page, with its filters.
    dash.log.expand = UI:IconButton(dash.log.bar, "Interface\\ChatFrame\\UI-ChatIcon-Maximize-Up", 16,
        "Open the whole log", function() UI:ShowOfficersTab("log") end)
    dash.log.expand:SetPoint("RIGHT", -6, 0)
    dash.log.bar.right:ClearAllPoints()
    dash.log.bar.right:SetPoint("RIGHT", dash.log.expand, "LEFT", -6, 0)
    dash.recruit = panel(right, "Recruiting", "Edit", function() UI:ShowOfficersTab("recruit") end)
    dash.recruit:SetPoint("TOPLEFT")
    dash.recruit:SetPoint("RIGHT")
    -- The companion and bot are their own build, so every officer reads Not set up until then.
    dash.sync = panel(right, "Discord sync")
    dash.sync:SetPoint("TOPLEFT", dash.recruit, "BOTTOMLEFT", 0, -10)
    dash.sync:SetPoint("RIGHT")
    dash.companion = panel(right, "Companion setup")
    -- Only one companion posts for the guild. Choosing this PC's is an action, so it is a red button.
    dash.companion.button = UI:Button(dash.companion, "Publish from this PC", 150, function()
        if ns.Bridge and ns.Bridge:Publish() then refresh() end
    end)
    UI.FitButton(dash.companion.button)
    dash.companion.button:Hide()
    dash.companion:SetPoint("TOPLEFT", dash.sync, "BOTTOMLEFT", 0, -10)
    dash.companion:SetPoint("RIGHT")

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
    -- Who did it: everyone with a line in the log, by name.
    log.who = UI:Dropdown(log, 160, function()
        local out, seen = { { "all", "Anyone" } }, {}
        for _, line in ipairs(Ledger():State().log) do
            if line.a and not seen[line.a] then
                seen[line.a] = true
                out[#out + 1] = { line.a, UI.MemberName(line.a) }
            end
        end
        table.sort(out, function(a, b) return a[1] == "all" or (b[1] ~= "all" and a[2] < b[2]) end)
        return out
    end, function(v)
        logWho = v
        refresh()
    end)
    log.who:SetPoint("LEFT", log.team, "RIGHT", 8, 0)
    log.who:SetValue("all")
    log.kind = UI:Dropdown(log, 150, function()
        local out = { { "all", "Every action" } }
        for _, kind in ipairs(LOG_KINDS) do out[#out + 1] = { kind[1], kind[2] } end
        return out
    end, function(v)
        logKind = v
        refresh()
    end)
    log.kind:SetPoint("LEFT", log.who, "RIGHT", 8, 0)
    log.kind:SetValue("all")
    log.since = UI:Dropdown(log, 120, function() return LOG_SINCE end, function(v)
        logSince = v
        refresh()
    end)
    log.since:SetPoint("LEFT", log.kind, "RIGHT", 8, 0)
    log.since:SetValue("all")
    log.copy = UI:Button(log, "Copy as text", 110, function() copyDialog(logLines()) end)
    log.copy:SetPoint("TOPRIGHT", -6, -1)
    log.back = UI:FlatButton(log, "Dashboard", 90, function() UI:ShowOfficersTab("dash") end)
    UI.FitButton(log.back)
    log.back:SetPoint("RIGHT", log.copy, "LEFT", -8, 0)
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
    lfgBar.right:SetText("Players on this realm, last week")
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
            out[#out + 1] = { text = string.format("|cffaaaaaa%s|r  |cff%02x%02x%02x%s|r%s, %s%s", dateText(m.at),
                cr * 255, cg * 255, cb * 255, m.name, m.cls ~= "" and (", " .. m.cls) or "",
                m.kind == "joined" and UI.Good() .. "Joined|r" or UI.Bad() .. "Left|r",
                m.gone and ", |cff808080Gone|r" or "") }
            if limit and #out >= limit then break end
        end
    end
    return out
end

refresh = function()
    if not page or not page:IsVisible() then return end
    tabSeg:SetSelected(tab)
    for key, v in pairs(views) do v:SetShown(key == tab) end
    local waitLines, waitTotal = {}, 0
    for i, w in ipairs(waiting()) do
        waitTotal = waitTotal + w.n
        waitLines[i] = { text = w.text, click = w.click,
            value = w.n > 0 and ("|cffffd100" .. w.n .. "|r") or "|cff808080None|r" }
    end
    -- Each tab carries its count beside its name, as the design's do.
    local counts = { dash = waitTotal, log = #logLines(), members = #membership(), trials = #ns.Trials:List(),
        recommended = UI.WaitingRecommendations(), lfg = #UI.PlayerListingLines("") }
    for i, b in ipairs(tabSeg.buttons) do
        local n = counts[b.value]
        b:SetText(TABS[i][2] .. ((n and n > 0) and ("  |cff999999" .. n .. "|r") or ""))
    end
    tabSeg:Place()
    if tab == "dash" then
        local d = views.dash
        d.waiting:Fill(waitLines, waitTotal > 0 and ("|cffffd100" .. waitTotal .. "|r") or "|cff808080Nothing|r")
        local mem = {}
        for _, m in ipairs(membership()) do
            if #mem >= 4 then break end
            local cr, cg, cb = UI.ClassColor(m.key)
            mem[#mem + 1] = { text = string.format("|cff%02x%02x%02x%s|r |cff999999%s|r", cr * 255, cg * 255,
                cb * 255, m.name, m.kind), value = "|cff999999" .. dateText(m.at) .. "|r" }
        end
        d.members:Fill(mem, tostring(#membership()), "Nothing yet")
        local logs = {}
        local st = Ledger():State()
        for i = #st.log, 1, -1 do
            local line = st.log[i]
            if line.text then
                logs[#logs + 1] = { text = UI.LogSentence(line), tip = UI.LogSentence(line, true),
                    value = UI.Hex("dim") .. UI.LogTime(line.t) .. "|r" }
                if #logs >= 6 then break end
            end
        end
        d.log:Fill(logs, "|cff999999Latest|r", "Nothing yet")
        local rec = {}
        for i, l in ipairs(UI.RecruitingLines()) do rec[i] = { text = l[1], value = l[2] } end
        rec[#rec + 1] = { text = "|cff808080Shown on Overview, all members|r" }
        d.recruit:Fill(rec, UI.RecruitingStatus())
        local sync = {}
        for _, m in ipairs(ns.Roster and ns.Roster:GetMembers() or {}) do
            if Ledger():IsOfficerKey(m.key) then
                local cr, cg, cb = UI.ClassColor(m.key)
                sync[#sync + 1] = { text = string.format("|cff%02x%02x%02x%s|r", cr * 255, cg * 255, cb * 255,
                    UI.MemberName(m.key)), value = "|cff808080Not set up|r" }
            end
        end
        -- The companion's last inbox is the only word the game gets from Discord, so its time is the health line.
        local Bridge = ns.Bridge
        local seen = Bridge and Bridge:LastSeen()
        local stale = seen and (GetServerTime() - seen) > 86400
        sync[#sync + 1] = { text = "|cffa0a0a0Companion|r",
            value = seen and ((stale and UI.Bad() or UI.Good()) .. "Last inbox, " .. dateText(seen) .. "|r")
                or UI.Hex("muted") .. "No companion|r" }
        d.sync:Fill(sync, seen and (stale and UI.Bad() .. "Silent a day|r" or UI.Good() .. "Running|r")
            or UI.Bad() .. "Not running|r")
        local steps = {}
        if Bridge and Bridge:Problem() == "version" then
            steps[#steps + 1] = { text = UI.Bad() .. "Companion inbox is newer, update GHOST|r" }
        end
        local mine = Bridge and Bridge:Companion()
        local pub = Ledger():Publisher()
        if seen then
            steps[#steps + 1] = { text = "This PC's companion",
                value = mine and mine.cid or UI.Hex("muted") .. "Unnamed|r" }
            if pub then
                local here = (mine and mine.cid == pub.cid) and ", this PC" or ""
                steps[#steps + 1] = { text = "Posting, " .. pub.cid .. here,
                    value = UI.Hex("muted") .. UI.MemberName(pub.by) .. ", " .. dateText(pub.at) .. "|r" }
            else
                steps[#steps + 1] = { text = "Posting", value = UI.Bad() .. "No companion chosen|r" }
            end
            steps[#steps + 1] = { text = "Changes for Discord", value = tostring(Bridge:PendingCount()) }
            steps[#steps + 1] = { text = UI.Hex("muted") .. "Sent at this officer's next reload or logout|r" }
        else
            -- The companion's own first-time setup asks for the webhook and finds the WoW folder itself.
            steps[#steps + 1] = { text = "1, Download", value = "github.com/hustlersdev/ghost/releases" }
            steps[#steps + 1] = { text = "2, Run", value = "GHOST Companion, tray icon" }
            steps[#steps + 1] = { text = "3, Webhook", value = "Discord channel, Integrations" }
            steps[#steps + 1] = { text = "4, WoW folder", value = "Found on first run" }
            steps[#steps + 1] = { text = "5, Reload here", value = "The companion reads the save" }
        end
        local me = ns:PlayerKey()
        d.companion.button:SetShown(mine ~= nil and mine.hook ~= nil and Ledger():IsOfficerKey(me)
            and not (pub and pub.cid == mine.cid and pub.hook == mine.hook))
        d.companion:Fill(steps, seen and (UI.Good() .. "Paired|r") or UI.Hex("muted") .. "Not set up|r")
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
