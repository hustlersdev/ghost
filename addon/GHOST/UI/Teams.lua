-- The Teams page lists the guild's teams down a narrow left column and shows the picked team on the right: a
-- banner with its facts and buttons, the pinned note, the schedule and requirements side by side, the members
-- with their activity lights and standings, and for the team's leadership the open applications and the log.
-- Everything here reads from and writes to the ledger, so a change shows on every member's copy.

local ADDON, ns = ...
local UI = ns.UI
local Ledger

local LIST_WIDTH = 200
local ROW_HEIGHT = 18
local STANDING = { active = "Active", reserve = "Reserve", bench = "Bench" }
local DASH = "–"

local page, list, detail
local listRows, memberRows, requestRows, logRows = {}, {}, {}, {}
local selectedTeam, confirmLeave
local refresh

local function me() return ns:PlayerKey() end

local function today()
    return math.floor(Ledger:Now() / Ledger.DAY)
end

local function sortedTeams(state)
    local teams = {}
    for _, team in pairs(state.teams) do teams[#teams + 1] = team end
    table.sort(teams, function(a, b) return a.name:lower() < b.name:lower() end)
    return teams
end

local function count(t)
    local n = 0
    for _ in pairs(t or {}) do n = n + 1 end
    return n
end

-- The light is green within three days of the member last being online, yellow up to fourteen, red after.
local function light(key)
    local m = ns.Roster and ns.Roster:Get(key)
    if not m then return 0.5, 0.5, 0.5, "Not in the guild" end
    if m.online then return 0.2, 0.9, 0.2, "Online" end
    local days = (m.lastOnline or 0) / 86400
    local seen = m.lastOnline and ("Seen " .. math.floor(days) .. " days ago") or "Last seen unknown"
    if days < 3 then return 0.2, 0.9, 0.2, seen end
    if days <= 14 then return 1, 0.82, 0, seen end
    return 0.9, 0.2, 0.2, seen
end

local function nextNight(teamId)
    local now = Ledger:Now()
    for _, ev in ipairs(Ledger:Events(today(), 28)) do
        if ev.team == teamId and not ev.cancelled and ev.at >= now then return ev end
    end
    return nil
end

local function whenText(at)
    local days = math.floor(at / Ledger.DAY)
    local wd = Ledger._weekday(days)
    local _, m, d = Ledger._civil(days)
    local clock = UI.Clock((at % Ledger.DAY) / 60)
    return UI.WEEKDAYS_SHORT[wd] .. " " .. d .. " " .. UI.MONTHS[m]:sub(1, 3) .. " · " .. clock
end

local function add(kind, data)
    if not Ledger:Add(kind, data) then
        ns:Print("Not allowed")
        return false
    end
    return true
end

------------------------------------------------------------------------------------------------------------
-- Dialogs
------------------------------------------------------------------------------------------------------------

-- The officer who makes a team leads it to begin with, and passes the lead from Team settings once the new
-- leader is on the team as a team officer.
local function newTeamDialog()
    local dlg = UI:Dialog("New team", 320, 170)
    local name = UI:EditBox(dlg.body, "Name", 200)
    name:SetPoint("TOPLEFT", 6, -18)
    local size = UI:EditBox(dlg.body, "Size", 50, true)
    size:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -22)
    size:SetText("20")
    UI:DialogError(dlg, "")
    UI:DialogButton(dlg, "Create", function()
        local n = strtrim(name:GetText() or "")
        if n == "" then return UI:DialogError(dlg, "Name needed") end
        local id = Ledger:NewId("t")
        if add("team.create", { id = id, name = n, size = tonumber(size:GetText()) or 20, leader = me() }) then
            selectedTeam = id
            UI:CloseDialog()
            refresh()
        else
            UI:DialogError(dlg, "Officers only")
        end
    end)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
end

-- The raids a night can be set to, by the names the calendar shortens.
UI.RAIDS = { "Molten Core", "Onyxia's Lair", "Blackwing Lair", "Zul'Gurub", "Ruins of Ahn'Qiraj",
    "Temple of Ahn'Qiraj", "Naxxramas" }

local function raidChoices()
    local out = { { "", "Any raid" } }
    for _, r in ipairs(UI.RAIDS) do out[#out + 1] = { r, r } end
    return out
end

-- Start times run every half hour from noon to midnight, which covers every raid night a guild keeps.
local function startChoices(current)
    local out, have = {}, false
    for m = 12 * 60, 23 * 60 + 30, 30 do
        out[#out + 1] = { m, UI.Clock(m) }
        if m == current then have = true end
    end
    if current and not have then table.insert(out, 1, { current, UI.Clock(current) }) end
    return out
end

local function hourChoices()
    local out = {}
    for h = 1, 6 do out[#out + 1] = { h * 60, h == 1 and "1 hour" or (h .. " hours") } end
    return out
end

-- Raid nights lay out as columns under their own headings: day, start, length and raid, with a remove mark at
-- the end of each line.
local NIGHT_COLUMNS = { { "Day", 10, 110 }, { "Starts", 128, 96 }, { "Length", 232, 80 }, { "Raid", 320, 130 } }

local function nightHeader()
    local head = CreateFrame("Frame")
    for _, col in ipairs(NIGHT_COLUMNS) do
        local label = UI:Text(head, "GameFontDisableSmall", col[1])
        label:SetPoint("LEFT", col[2] + 2, 0)
    end
    return head
end

local function nightRow(night, onRemove)
    local row = CreateFrame("Frame")
    row.night = { wd = night.wd or 7, start = night.start or 20 * 60, len = night.len or 180, raid = night.raid or "" }
    local function weekdays()
        local out = {}
        for i, label in ipairs(UI.WEEKDAYS) do out[#out + 1] = { i, label } end
        return out
    end
    local parts = {
        UI:Dropdown(row, NIGHT_COLUMNS[1][3], weekdays, function(v) row.night.wd = v end),
        UI:Dropdown(row, NIGHT_COLUMNS[2][3], function() return startChoices(row.night.start) end,
            function(v) row.night.start = v end),
        UI:Dropdown(row, NIGHT_COLUMNS[3][3], hourChoices, function(v) row.night.len = v end),
        UI:Dropdown(row, NIGHT_COLUMNS[4][3], raidChoices, function(v) row.night.raid = v end),
    }
    local values = { row.night.wd, row.night.start, row.night.len, row.night.raid }
    for i, d in ipairs(parts) do
        d:SetPoint("LEFT", NIGHT_COLUMNS[i][2], 0)
        d:SetValue(values[i])
    end
    -- A length that is not a whole number of hours still shows, as the nearest hour.
    if not parts[3].text:GetText() or parts[3].text:GetText() == "" then
        parts[3].text:SetText(math.floor(row.night.len / 60 + 0.5) .. " hours")
    end
    local remove = UI:IconButton(row, UI.ICON_NO, 16, "Remove night", onRemove)
    remove:SetPoint("LEFT", 462, 0)
    return row
end

local function numberBox(value)
    local box = UI:EditBox(nil, nil, 40, true)
    box:SetMaxLetters(2)
    box:SetText(tostring(value or 0))
    box:SetJustifyH("CENTER")
    return box
end

-- Team settings is a stack of titled panels, each a list of labelled rows: the team itself, its raid nights and
-- what it asks of its members. The leader alone renames or resizes the team and passes the lead.
local function settingsDialog(team)
    local isLeader = team.leader == me()
    local WIDTH = 520
    local dlg = UI:Dialog("Team settings · " .. team.name, WIDTH, 400)
    local body = dlg.body
    local inner = WIDTH - 28

    local teamPanel = UI:Panel(body, "Team", inner)
    teamPanel:SetPoint("TOPLEFT")
    local name = UI:EditBox(nil, nil, 200)
    name:SetMaxLetters(24)
    name:SetText(team.name)
    local sizeValue = team.size
    local size = UI:Dropdown(nil, 120, function()
        local out = {}
        for _, n in ipairs({ 5, 10, 20, 25, 40 }) do out[#out + 1] = { n, n .. " players" } end
        return out
    end, function(v) sizeValue = v end)
    size:SetValue(team.size)
    if isLeader then
        teamPanel:AddRow("Name", name)
        teamPanel:AddRow("Size", size)
    else
        teamPanel:AddRow("Name", UI:Text(teamPanel, "GameFontHighlight", team.name))
        teamPanel:AddRow("Size", UI:Text(teamPanel, "GameFontHighlight", team.size .. " players"))
    end
    teamPanel:AddRow("Leader", UI:Text(teamPanel, "GameFontHighlight", UI.MemberName(team.leader)))
    if isLeader then
        local officers = {}
        for key in pairs(team.officers or {}) do officers[#officers + 1] = { key, UI.MemberName(key) } end
        if #officers > 0 then
            local pass = UI:Dropdown(nil, 200, function() return officers end, function(key)
                if add("team.lead", { id = team.id, to = key }) then
                    UI:CloseDialog()
                    refresh()
                end
            end)
            pass.text:SetText("Pick a team officer")
            teamPanel:AddRow("Pass lead", pass, "The new leader is a team officer · the old leader stays one")
        else
            teamPanel:AddRow("Pass lead", UI:Text(teamPanel, "GameFontDisable", "Make a team officer first"))
        end
    end

    local nightsPanel = UI:Panel(body, "Raid nights", inner)
    nightsPanel:SetPoint("TOPLEFT", teamPanel, "BOTTOMLEFT", 0, -8)
    local rows = {}
    local addButton = UI:Button(body, "Add night", 100)

    local reqPanel = UI:Panel(body, "Requirements", inner)
    reqPanel:SetPoint("TOPLEFT", nightsPanel, "BOTTOMLEFT", 0, -8)
    local tanks, healers, damage = numberBox(team.tanks), numberBox(team.healers), numberBox(team.damage)
    reqPanel:AddRow("Tanks wanted", tanks)
    reqPanel:AddRow("Healers wanted", healers)
    reqPanel:AddRow("Damage wanted", damage)
    local gear = UI:EditBox(nil, nil, 50, true)
    gear:SetMaxLetters(3)
    gear:SetText(tostring(team.minGear or 0))
    reqPanel:AddRow("Lowest gear", gear, "Lowest gear score · 0 for none")
    local note = UI:EditBox(nil, nil, 300)
    note:SetMaxLetters(200)
    note:SetText(team.note or "")
    reqPanel:AddRow("Pinned note", note, "Shown at the top of the team")

    local function layout()
        nightsPanel:Reset()
        if #rows > 0 then nightsPanel:AddFrame(nightHeader(), 16) end
        for _, r in ipairs(rows) do
            nightsPanel:AddFrame(r, 28)
            r:Show()
        end
        local foot = CreateFrame("Frame")
        nightsPanel:AddFrame(foot, 30)
        addButton:SetParent(foot)
        addButton:ClearAllPoints()
        addButton:SetPoint("LEFT", 10, 0)
        addButton:SetShown(#rows < 7)
        if #rows == 0 then
            local none = UI:Text(foot, "GameFontDisable", "No raid nights")
            none:SetPoint("LEFT", addButton, "RIGHT", 12, 0)
        end
        dlg:SetHeight(34 + teamPanel:GetHeight() + nightsPanel:GetHeight() + reqPanel:GetHeight() + 16 + 46)
    end
    local function addRow(night)
        local r
        r = nightRow(night, function()
            for i, x in ipairs(rows) do
                if x == r then table.remove(rows, i) end
            end
            r:Hide()
            layout()
        end)
        rows[#rows + 1] = r
    end
    addButton:SetScript("OnClick", function()
        if #rows < 7 then addRow({}) end
        layout()
    end)
    for _, n in ipairs(team.nights or {}) do addRow(n) end
    layout()

    UI:DialogError(dlg, "")
    UI:DialogButton(dlg, "Save", function()
        local nights = {}
        for _, r in ipairs(rows) do
            local n = r.night
            nights[#nights + 1] = { wd = n.wd, start = n.start, len = n.len, raid = n.raid ~= "" and n.raid or nil }
        end
        local data = {
            id = team.id, nights = nights, note = note:GetText() or "",
            tanks = tonumber(tanks:GetText()) or 0, healers = tonumber(healers:GetText()) or 0,
            damage = tonumber(damage:GetText()) or 0, minGear = tonumber(gear:GetText()) or 0,
        }
        if isLeader then
            local n = strtrim(name:GetText() or "")
            data.name = n ~= "" and n or nil
            data.size = sizeValue
        end
        if add("team.set", data) then
            UI:CloseDialog()
            refresh()
        else
            UI:DialogError(dlg, "Not saved")
        end
    end)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
    if Ledger:IsOfficerKey(me()) then
        local del = UI:Button(body, "Delete team", 110, function()
            if add("team.delete", { id = team.id }) then
                selectedTeam = nil
                UI:CloseDialog()
                refresh()
            end
        end)
        del:SetPoint("BOTTOMLEFT", dlg, "BOTTOMLEFT", 12, 10)
    end
end

-- Add member picks from the guild's roster: a search box over a list of everyone not yet on the team, online
-- members first, with class colour, level and rank. Clicking a name picks it and Add puts it on the team.
local function addMemberDialog(team)
    local WIDTH = 380
    local dlg = UI:Dialog("Add member · " .. team.name, WIDTH, 420)
    local picked
    local search = UI:EditBox(dlg.body, nil, WIDTH - 40)
    search:SetPoint("TOPLEFT", 6, -4)
    local hint = UI:Text(search, "GameFontDisable", "Search names")
    hint:SetPoint("LEFT", 2, 0)

    local scroll = UI:Scroll(dlg.body, WIDTH - 54)
    scroll:SetPoint("TOPLEFT", 0, -32)
    scroll:SetPoint("BOTTOMRIGHT", -24, 4)
    local rows = {}

    local function row(i)
        if rows[i] then return rows[i] end
        local r = CreateFrame("Button", nil, scroll.content)
        r:SetHeight(20)
        r:SetPoint("TOPLEFT", 0, -(i - 1) * 20)
        r:SetPoint("RIGHT")
        if i % 2 == 0 then
            local stripe = r:CreateTexture(nil, "BACKGROUND")
            stripe:SetAllPoints()
            stripe:SetColorTexture(1, 1, 1, 0.03)
        end
        r.sel = r:CreateTexture(nil, "BORDER")
        r.sel:SetAllPoints()
        r.sel:SetColorTexture(1, 0.82, 0, 0.18)
        local hl = r:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.06)
        r.name = UI:Text(r, "GameFontHighlight")
        r.name:SetPoint("LEFT", 6, 0)
        r.info = UI:Text(r, "GameFontDisableSmall")
        r.info:SetPoint("RIGHT", -6, 0)
        rows[i] = r
        return r
    end

    local fill
    fill = function()
        local text = string.lower(strtrim(search:GetText() or ""))
        hint:SetShown(text == "")
        local found = {}
        for _, m in ipairs(ns.Roster and ns.Roster:GetMembers() or {}) do
            local on = team.members and team.members[m.key]
            if not on and (text == "" or string.lower(m.name or ""):find(text, 1, true)) then found[#found + 1] = m end
        end
        table.sort(found, function(x, y)
            if x.online ~= y.online then return x.online end
            return (x.name or "") < (y.name or "")
        end)
        for i, m in ipairs(found) do
            local r = row(i)
            r.name:SetText(m.name)
            r.name:SetTextColor(UI.ClassColor(m.key))
            r.name:SetAlpha(m.online and 1 or 0.6)
            r.info:SetText((m.level and ("Level " .. m.level) or "") .. (m.rank and (" · " .. m.rank) or ""))
            r.sel:SetShown(picked == m.key)
            r:SetScript("OnClick", function()
                picked = m.key
                fill()
            end)
            r:Show()
        end
        for i = #found + 1, #rows do rows[i]:Hide() end
        scroll:Fit(#found * 20)
    end
    search:HookScript("OnTextChanged", fill)
    fill()

    UI:DialogError(dlg, "")
    UI:DialogButton(dlg, "Add", function()
        if not picked then return UI:DialogError(dlg, "Pick a member") end
        if add("team.member", { id = team.id, m = picked, op = "add" }) then
            UI:CloseDialog()
            refresh()
        else
            UI:DialogError(dlg, "Already on the team")
        end
    end)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
end

------------------------------------------------------------------------------------------------------------
-- The team list
------------------------------------------------------------------------------------------------------------

local function listRow(i)
    local row = listRows[i]
    if row then return row end
    row = CreateFrame("Button", nil, list)
    row:SetSize(LIST_WIDTH - 8, 40)
    row:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 42)
    row.name = UI:Text(row, "GameFontNormal")
    row.name:SetPoint("TOPLEFT", 6, -4)
    row.name:SetPoint("RIGHT", -6, 0)
    row.sub = UI:Text(row, "GameFontHighlightSmall")
    row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
    row.sub:SetPoint("RIGHT", -6, 0)
    row.sub:SetWordWrap(false)
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.06)
    row.sel = row:CreateTexture(nil, "BACKGROUND")
    row.sel:SetAllPoints()
    row.sel:SetColorTexture(1, 0.82, 0, 0.15)
    row:SetScript("OnClick", function(self)
        selectedTeam = self.teamId
        confirmLeave = false
        refresh()
    end)
    listRows[i] = row
    return row
end

local function fillList(state)
    local teams = sortedTeams(state)
    if not selectedTeam or not state.teams[selectedTeam] then
        selectedTeam = nil
        for _, t in ipairs(teams) do
            if t.members[me()] then
                selectedTeam = t.id
                break
            end
        end
        selectedTeam = selectedTeam or (teams[1] and teams[1].id)
    end
    for i, team in ipairs(teams) do
        local row = listRow(i)
        row.teamId = team.id
        local mark = (team.leader == me() or team.officers[me()]) and " ·  yours" or ""
        row.name:SetText(team.name .. mark)
        local sub = UI.MemberName(team.leader) .. " · " .. count(team.members) .. "/" .. team.size
        local standing = team.members[me()]
        if standing and standing ~= "active" then sub = sub .. " · " .. STANDING[standing] end
        row.sub:SetText(sub)
        row.sel:SetShown(team.id == selectedTeam)
        row:Show()
    end
    for i = #teams + 1, #listRows do listRows[i]:Hide() end
    list.empty:SetShown(#teams == 0)
    list.newTeam:SetShown(Ledger:IsOfficerKey(me()))
end

------------------------------------------------------------------------------------------------------------
-- The team's detail
------------------------------------------------------------------------------------------------------------

local function memberRow(i)
    local row = memberRows[i]
    if row then return row end
    row = CreateFrame("Button", nil, detail.members)
    row:SetHeight(ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
    row:SetPoint("RIGHT")
    row.light = row:CreateTexture(nil, "ARTWORK")
    row.light:SetSize(10, 10)
    row.light:SetPoint("LEFT", 4, 0)
    row.light:SetTexture("Interface\\COMMON\\Indicator-Gray")
    row.name = UI:Text(row, "GameFontHighlight")
    row.name:SetPoint("LEFT", 20, 0)
    row.name:SetWidth(180)
    row.class = UI:Text(row, "GameFontHighlight")
    row.class:SetPoint("LEFT", 210, 0)
    row.class:SetWidth(90)
    row.standing = UI:Text(row, "GameFontHighlight")
    row.standing:SetPoint("LEFT", 310, 0)
    row.standing:SetWidth(160)
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.06)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(UI.MemberName(self.key))
        GameTooltip:AddLine(self.seen, 1, 1, 1)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
    row:SetScript("OnClick", function(self)
        local team = Ledger:State().teams[selectedTeam]
        if not team or not Ledger:RunsTeam(team.id) then return end
        local key, items = self.key, { { UI.MemberName(self.key), nil, title = true } }
        for _, s in ipairs({ "active", "reserve", "bench" }) do
            items[#items + 1] = { STANDING[s], function()
                add("team.member", { id = team.id, m = key, op = "status", status = s })
            end, checked = team.members[key] == s }
        end
        if team.leader == me() and key ~= me() then
            local promoted = team.officers[key]
            items[#items + 1] = { promoted and "Remove team officer" or "Make team officer", function()
                add("team.officer", { id = team.id, m = key, on = not promoted })
            end }
            items[#items + 1] = { "Remove from team", function()
                add("team.member", { id = team.id, m = key, op = "remove" })
            end }
        end
        UI:Menu(self, items)
    end)
    memberRows[i] = row
    return row
end

local function requestRow(i)
    local row = requestRows[i]
    if row then return row end
    row = CreateFrame("Frame", nil, detail.requests)
    row:SetHeight(22)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * 22)
    row:SetPoint("RIGHT")
    row.name = UI:Text(row, "GameFontHighlight")
    row.name:SetPoint("LEFT", 2, 0)
    row.accept = UI:Button(row, "Accept", 64)
    row.accept:SetPoint("RIGHT", -70, 0)
    row.decline = UI:Button(row, "Decline", 64)
    row.decline:SetPoint("RIGHT", -2, 0)
    requestRows[i] = row
    return row
end

local function logRow(i)
    local row = logRows[i]
    if row then return row end
    -- A log line wraps onto a second line when it is long, so names are never cut off.
    row = UI:Text(detail.log, "GameFontHighlightSmall")
    if i == 1 then row:SetPoint("TOPLEFT") else row:SetPoint("TOPLEFT", logRows[i - 1], "BOTTOMLEFT", 0, -4) end
    row:SetPoint("RIGHT")
    row:SetWordWrap(true)
    logRows[i] = row
    return row
end

local function fillDetail(state)
    local team = selectedTeam and state.teams[selectedTeam]
    detail:SetShown(team ~= nil)
    page.none:SetShown(team == nil)
    if not team then return end
    local mine = team.members[me()]
    local runs = Ledger:RunsTeam(team.id)

    detail.title:SetText(team.name)
    local facts = { team.size .. " players", "Leader " .. UI.MemberName(team.leader),
        count(team.members) .. "/" .. team.size .. " filled" }
    local nxt = nextNight(team.id)
    facts[#facts + 1] = nxt and ("Next " .. whenText(nxt.at)) or "No raid planned"
    detail.facts:SetText(table.concat(facts, " · "))
    detail.note:SetText(team.note or "")

    detail.settings:SetShown(runs)
    detail.addMember:SetShown(team.leader == me())
    if mine then
        detail.join:SetShown(team.leader ~= me())
        detail.join:SetText(confirmLeave and "Leave" or "Leave team")
        detail.stay:SetShown(confirmLeave)
    else
        detail.join:Show()
        detail.join:SetText(team.applied[me()] and "Withdraw" or "Apply")
        detail.stay:Hide()
    end

    -- The schedule lists the raid nights and the requirements the role targets and gear floor.
    local nights = {}
    for _, n in ipairs(team.nights or {}) do
        nights[#nights + 1] = UI.WEEKDAYS[n.wd] .. " · " .. UI.Clock(n.start) .. " · " .. math.floor(n.len / 60) ..
            "h" .. (n.raid and (" · " .. n.raid) or "")
    end
    detail.schedule:SetText(#nights > 0 and table.concat(nights, "\n") or "No raid nights")
    local req = {}
    for _, r in ipairs({ { "Tanks", team.tanks }, { "Healers", team.healers }, { "Damage", team.damage } }) do
        if r[2] and r[2] > 0 then req[#req + 1] = r[1] .. " · " .. r[2] .. " wanted" end
    end
    if team.minGear and team.minGear > 0 then req[#req + 1] = "Gear · " .. team.minGear .. " or more" end
    detail.req:SetText(#req > 0 and table.concat(req, "\n") or "None set")

    local keys = {}
    for key in pairs(team.members) do keys[#keys + 1] = key end
    local order = { active = 1, reserve = 2, bench = 3 }
    table.sort(keys, function(a, b)
        local x, y = order[team.members[a]], order[team.members[b]]
        if x ~= y then return x < y end
        return UI.MemberName(a) < UI.MemberName(b)
    end)
    for i, key in ipairs(keys) do
        local row = memberRow(i)
        row.key = key
        local r, g, b, seen = light(key)
        row.light:SetVertexColor(r, g, b)
        row.seen = seen
        row.name:SetText(UI.MemberName(key))
        row.name:SetTextColor(UI.ClassColor(key))
        local m = ns.Roster:Get(key)
        local cls = m and m.class and LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[m.class]
        row.class:SetText(cls or DASH)
        local role = key == team.leader and "Leader" or (team.officers[key] and "Team officer" or nil)
        -- The member's attendance on this team's recorded nights follows their standing.
        local attended, counted = Ledger:Attendance(key, team.id)
        local score = counted > 0 and (" · " .. math.floor(attended * 100 / counted + 0.5) .. "%") or ""
        row.standing:SetText(STANDING[team.members[key]] .. (role and (" · " .. role) or "") .. score)
        row:Show()
    end
    for i = #keys + 1, #memberRows do memberRows[i]:Hide() end
    detail.members:SetHeight(math.max(1, #keys * ROW_HEIGHT))
    -- The scroll bar shows only when the members overflow, so a short list carries no stray arrows beside it.
    local bar = detail.membersScroll.ScrollBar
    if type(bar) == "table" then bar:SetShown(#keys * ROW_HEIGHT > (detail.membersScroll:GetHeight() or 0)) end

    -- Applications and the log are for the team's leadership only.
    local applied = {}
    if team.leader == me() then
        for key in pairs(team.applied) do applied[#applied + 1] = key end
        table.sort(applied)
    end
    detail.requestsTitle:SetShown(team.leader == me())
    for i, key in ipairs(applied) do
        local row = requestRow(i)
        row.name:SetText(UI.MemberName(key))
        row.accept:SetScript("OnClick", function() add("team.member", { id = team.id, m = key, op = "add" }) end)
        row.decline:SetScript("OnClick", function() add("team.member", { id = team.id, m = key, op = "decline" }) end)
        row:Show()
    end
    for i = #applied + 1, #requestRows do requestRows[i]:Hide() end
    detail.noRequests:SetShown(team.leader == me() and #applied == 0)

    local lines = {}
    if runs then
        for i = #state.log, 1, -1 do
            local line = state.log[i]
            if line.team == team.id and line.text then
                local who = line.d and line.d.m and (" · " .. UI.MemberName(line.d.m)) or ""
                local _, m, d = Ledger._civil(math.floor(line.t / Ledger.DAY))
                lines[#lines + 1] = UI.MONTHS[m]:sub(1, 3) .. " " .. d .. " · " .. line.text .. who ..
                    " · " .. UI.MemberName(line.a)
                if #lines >= 12 then break end
            end
        end
    end
    detail.logTitle:SetShown(runs)
    for i, text in ipairs(lines) do
        local row = logRow(i)
        row:SetText(text)
        row:Show()
    end
    for i = #lines + 1, #logRows do logRows[i]:Hide() end
end

refresh = function()
    if not page or not page:IsVisible() then return end
    local state = Ledger:State()
    fillList(state)
    fillDetail(state)
end

------------------------------------------------------------------------------------------------------------
-- Building the page
------------------------------------------------------------------------------------------------------------

local function section(parent, title)
    local fs = UI:Text(parent, "GameFontNormal", title)
    return fs
end

local function build(container)
    page = container
    Ledger = ns.Ledger

    list = CreateFrame("Frame", nil, page)
    list:SetPoint("TOPLEFT", 4, -4)
    list:SetPoint("BOTTOMLEFT", 4, 4)
    list:SetWidth(LIST_WIDTH)
    local listBg = list:CreateTexture(nil, "BACKGROUND")
    listBg:SetAllPoints()
    listBg:SetColorTexture(0, 0, 0, 0.25)
    list.empty = UI:Text(list, "GameFontDisable", "No teams yet")
    list.empty:SetPoint("TOP", 0, -16)
    list.newTeam = UI:Button(list, "New team", LIST_WIDTH - 16, newTeamDialog)
    list.newTeam:SetPoint("BOTTOM", 0, 8)

    page.none = UI:Text(page, "GameFontDisableLarge", "No team picked")
    page.none:SetPoint("CENTER", LIST_WIDTH / 2, 0)

    detail = CreateFrame("Frame", nil, page)
    detail:SetPoint("TOPLEFT", list, "TOPRIGHT", 10, 0)
    detail:SetPoint("BOTTOMRIGHT", -6, 4)

    -- The banner is a dark band with the team's name and facts, and its buttons at the right end.
    local banner = CreateFrame("Frame", nil, detail)
    banner:SetPoint("TOPLEFT")
    banner:SetPoint("TOPRIGHT")
    banner:SetHeight(64)
    local wash = banner:CreateTexture(nil, "BACKGROUND")
    wash:SetAllPoints()
    wash:SetColorTexture(0.1, 0.08, 0.05, 0.85)
    local edge = banner:CreateTexture(nil, "BORDER")
    edge:SetPoint("BOTTOMLEFT")
    edge:SetPoint("BOTTOMRIGHT")
    edge:SetHeight(1)
    edge:SetColorTexture(0.45, 0.36, 0.16, 1)
    detail.title = UI:Text(banner, "GameFontNormalLarge")
    detail.title:SetPoint("TOPLEFT", 10, -8)
    detail.facts = UI:Text(banner, "GameFontHighlightSmall")
    detail.facts:SetPoint("TOPLEFT", detail.title, "BOTTOMLEFT", 0, -4)
    detail.note = UI:Text(banner, "GameFontNormalSmall")
    detail.note:SetPoint("TOPLEFT", detail.facts, "BOTTOMLEFT", 0, -4)
    detail.note:SetPoint("RIGHT", -10, 0)
    detail.note:SetWordWrap(false)

    detail.settings = UI:Button(banner, "Team settings", 110, function()
        local team = Ledger:State().teams[selectedTeam]
        if team then settingsDialog(team) end
    end)
    detail.settings:SetPoint("TOPRIGHT", -8, -8)
    detail.join = UI:Button(banner, "Apply", 90, function()
        local team = Ledger:State().teams[selectedTeam]
        if not team then return end
        if team.members[me()] then
            if not confirmLeave then
                confirmLeave = true
                return refresh()
            end
            confirmLeave = false
            add("team.member", { id = team.id, m = me(), op = "remove" })
        elseif team.applied[me()] then
            add("team.member", { id = team.id, m = me(), op = "withdraw" })
        else
            add("team.member", { id = team.id, m = me(), op = "apply" })
        end
        refresh()
    end)
    detail.join:SetPoint("RIGHT", detail.settings, "LEFT", -6, 0)
    detail.stay = UI:Button(banner, "Stay", 60, function()
        confirmLeave = false
        refresh()
    end)
    detail.stay:SetPoint("RIGHT", detail.join, "LEFT", -6, 0)
    -- The join button keeps its place whether or not Team settings shows.
    detail.settings:HookScript("OnHide", function() detail.join:SetPoint("RIGHT", detail.settings, "RIGHT") end)
    detail.settings:HookScript("OnShow", function() detail.join:SetPoint("RIGHT", detail.settings, "LEFT", -6, 0) end)

    local scheduleTitle = section(detail, "Schedule")
    scheduleTitle:SetPoint("TOPLEFT", banner, "BOTTOMLEFT", 6, -10)
    detail.schedule = UI:Text(detail, "GameFontHighlight")
    detail.schedule:SetPoint("TOPLEFT", scheduleTitle, "BOTTOMLEFT", 0, -4)
    local reqTitle = section(detail, "Requirements")
    reqTitle:SetPoint("TOPLEFT", banner, "BOTTOM", 6, -10)
    detail.req = UI:Text(detail, "GameFontHighlight")
    detail.req:SetPoint("TOPLEFT", reqTitle, "BOTTOMLEFT", 0, -4)

    local membersTitle = section(detail, "Members")
    membersTitle:SetPoint("TOPLEFT", banner, "BOTTOMLEFT", 6, -96)
    detail.addMember = UI:Button(detail, "Add member", 100, function()
        local team = Ledger:State().teams[selectedTeam]
        if team then addMemberDialog(team) end
    end)
    detail.addMember:SetPoint("LEFT", membersTitle, "RIGHT", 10, 0)
    -- A team can hold forty members, more than fit, so the members scroll inside their own frame.
    local scroll = CreateFrame("ScrollFrame", nil, detail, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", membersTitle, "BOTTOMLEFT", -6, -6)
    scroll:SetPoint("BOTTOMRIGHT", detail, "BOTTOMLEFT", 480, 4)
    detail.membersScroll = scroll
    detail.members = CreateFrame("Frame", nil, scroll)
    detail.members:SetSize(450, 1)
    scroll:SetScrollChild(detail.members)

    detail.requestsTitle = section(detail, "Applications")
    detail.requestsTitle:SetPoint("TOPLEFT", banner, "BOTTOMLEFT", 510, -96)
    detail.requests = CreateFrame("Frame", nil, detail)
    detail.requests:SetPoint("TOPLEFT", detail.requestsTitle, "BOTTOMLEFT", 0, -6)
    detail.requests:SetPoint("RIGHT", detail, "RIGHT", -4, 0)
    detail.requests:SetHeight(110)
    detail.noRequests = UI:Text(detail.requests, "GameFontDisable", "None waiting")
    detail.noRequests:SetPoint("TOPLEFT")

    detail.logTitle = section(detail, "Log")
    detail.logTitle:SetPoint("TOPLEFT", detail.requests, "BOTTOMLEFT", 0, -10)
    detail.log = CreateFrame("Frame", nil, detail)
    detail.log:SetPoint("TOPLEFT", detail.logTitle, "BOTTOMLEFT", 0, -6)
    detail.log:SetPoint("BOTTOMRIGHT", -4, 4)

    page:HookScript("OnShow", refresh)
    ns.RegisterCallback(page, "LEDGER_UPDATED", refresh)
    ns.RegisterCallback(page, "ROSTER_UPDATED", refresh)
    refresh()
end

UI:RegisterPage({ key = "teams", label = "Teams", order = 30, build = build })
