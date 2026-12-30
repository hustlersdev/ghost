local ADDON, ns = ...
local SetLootMethod = ns.SetLootMethod
local GetItemInfo = ns.GetItemInfo
local UI = ns.UI
local Ledger

local PANEL_WIDTH = 360
local HEADER_HEIGHT = 18
local LINE_HEIGHT = 13
local MAX_LINES = 3
local DOT = "Interface\\Buttons\\WHITE8X8"
local ANSWER_TEXT = { going = "Going", late = "Late", absent = "Absent", notgoing = "Not going",
    reserve = "Standby", bench = "Bench" }
local ANSWER_COLOR = { going = { 0.2, 0.9, 0.2 }, late = { 1, 0.82, 0 }, absent = { 0.9, 0.2, 0.2 },
    notgoing = { 0.9, 0.2, 0.2 }, reserve = { 0.6, 0.6, 0.6 }, bench = { 0.6, 0.6, 0.6 } }

UI.ANSWER_TEXT, UI.ANSWER_COLOR = ANSWER_TEXT, ANSWER_COLOR

local GAME_COLOR = { faire = { 0.78, 0.55, 1 }, reset = { 0.45, 0.75, 1 } }

local MARK_TEXT = { present = "Present", late = "Late", bench = "Bench", absent = "Absent" }
local MARK_DOT = { present = "going", late = "late", bench = "bench", absent = "absent" }
local editing

local page, grid, panel
local cells = {}
local view = { year = nil, month = nil, team = "mine", picked = nil, event = nil }
local refresh

local function me() return ns:PlayerKey() end
local function todayDays() return Ledger:GuildDay(Ledger:Now()) end
local function dayOf(at) return Ledger:GuildDay(at) end
local memo = {}
local function forget() memo = {} end

local function add(kind, data)
    forget()
    if Ledger:Add(kind, data) then return true end
    ns:Print("Not allowed")
    return false
end

local SMALL_WORDS = { of = true, the = true }
function UI.RaidShort(name)
    if type(name) ~= "string" or name == "" then return "Raid" end
    for _, r in ipairs(UI.RAIDS or {}) do
        if r.name == name then return r.short end
    end
    if #name <= 12 then return name end
    local letters = {}
    for word in name:gmatch("[%a']+") do
        if not SMALL_WORDS[word:lower()] then letters[#letters + 1] = word:sub(1, 1):upper() end
    end
    return #letters >= 2 and table.concat(letters) or name
end

local function shortName(ev)
    if ev.game == "faire" then return ev.short end
    if ev.night then return UI.RaidShort(ev.raid) end
    return ev.short or ev.name
end

local function cellClock(at)
    local text = UI.Clock((Ledger:GuildTime(at) % Ledger.DAY) / 60)
    if not text:find("M$") then return text end
    text = text:gsub(":00 ", " "):gsub(" PM$", "p"):gsub(" AM$", "a")
    return text
end

local function teamName(teamId)
    local team = teamId and Ledger:State().teams[teamId]
    return team and team.name or nil
end

local function lineTitle(ev)
    local name, team = shortName(ev) or "", not ev.game and teamName(ev.team)
    if not team then return name end
    if ev.night and (ev.raid or "") == "" then return team end
    local n, t = name:lower(), team:lower()
    if #n >= 3 and t:find(n, 1, true) then return team end
    if n:sub(1, #t) == t then return name end
    return name, team
end
UI._eventLineTitle = lineTitle

local function visible(ev)
    if view.query and view.query ~= "" then
        local team = ev.team and Ledger:State().teams[ev.team]
        local text = ((ev.name or ev.raid or "") .. " " .. (team and team.name or "")):lower()
        if not text:find(view.query, 1, true) then return false end
    end
    if view.team == "all" or not ev.team then return true end
    if view.team == "mine" then return UI.SeesNight(ev) end
    return ev.team == view.team
end

local function awayCovers(a, days) return Ledger._awayCovers(a, days) end

local function awayOn(days)
    memo.away = memo.away or {}
    if memo.away[days] then return memo.away[days] end
    local out = {}
    memo.away[days] = out
    for key, entries in pairs(Ledger:State().away) do
        for _, a in pairs(entries) do
            if awayCovers(a, days) then
                out[#out + 1] = { key = key, entry = a }
                break
            end
        end
    end
    table.sort(out, function(x, y) return UI.MemberName(x.key) < UI.MemberName(y.key) end)
    return out
end

local function noteVisible(key, entry)
    return not entry.officers or key == me() or Ledger:IsOfficerKey(me())
end

local function dayLabel(d)
    local _, m, day = Ledger._civil(d)
    return UI.WEEKDAYS_SHORT[Ledger._weekday(d)] .. " " .. day .. " " .. UI.MONTHS[m]:sub(1, 3)
end

local function dayTitle(days)
    local y, m, d = Ledger._civil(days)
    local year = y ~= view.year and (" " .. y) or ""
    return UI.WEEKDAYS[Ledger._weekday(days)] .. " " .. d .. " " .. UI.MONTHS[m] .. year
end

local function eventTitle(ev)
    if ev.game == "faire" then return ev.name .. " in " .. ev.place end
    local team = teamName(ev.team)
    if ev.night then return (ev.raid or "Raid night") .. (team and (" (" .. team .. ")") or "") end
    return ev.name .. (team and (" (" .. team .. ")") or "")
end
UI.EventTitle = eventTitle

local function clockOf(at)
    local t = Ledger:GuildTime(at)
    return UI.Clock((t % Ledger.DAY) / 60)
end

local function gameEvents(fromDays, count)
    return ns.GameEvents and ns.GameEvents:Between(fromDays, count) or {}
end

local RESET_RAIDS = { "Barrow Deeps", "Hyjal Summit", "Onyxia's Lair" }

local function gameFacts(ev)
    if ev.game == "faire" then
        local closes = ev.at + ev.len * 60
        local day = UI.WEEKDAYS_SHORT[Ledger._weekday(math.floor(closes / Ledger.DAY))]
        return { { "Where", "Near " .. ev.where }, { "Closes", day .. " " .. clockOf(closes) } }
    end
    local out = {}
    for i, raid in ipairs(RESET_RAIDS) do out[#out + 1] = { i == 1 and "Raids" or "", raid } end
    return out
end

local function canCreate()
    if Ledger:IsOfficerKey(me()) then return true end
    for id in pairs(Ledger:State().teams) do
        if Ledger:RunsTeam(id) then return true end
    end
    return false
end

local function buttonTip(b, text)
    b:SetScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:SetText(text, 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function checkBox(checked, onClick)
    local cb = UI.Adopt(CreateFrame("CheckButton", nil, nil, "UICheckButtonTemplate"))
    cb:SetSize(24, 24)
    cb:SetChecked(checked)
    if onClick then cb:SetScript("OnClick", onClick) end
    return cb
end

local function eventDialog(days, ev)
    local FIELD = 190
    local night = ev and ev.night
    local dlg = UI:Dialog(not ev and "New event" or night and ("Change night: " .. teamName(ev.team))
        or "Edit event", 360, 300)
    local form = UI:Panel(dlg.body, night and "Raid night" or "Event", 300)
    form:SetPoint("TOPLEFT")
    form:SetFieldWidth(FIELD)

    local name, short
    if not night then
        name = UI:EditBox(nil, nil, FIELD)
        name:SetMaxLetters(32)
        name:SetText(ev and ev.name or "")
        UI.Hint(name, "Shown on the calendar")
        form:AddRow("Name", name)
        short = UI:EditBox(nil, nil, FIELD)
        short:SetMaxLetters(6)
        short:SetText(ev and ev.short or "")
        UI.Hint(short, "Six letters at most")
        form:AddRow("Short name", short, "Calendar cells, six letters at most")
    end

    local day = ev and dayOf(ev.at) or math.max(days, todayDays())
    if night then
        form:AddRow("Day", UI:Text(form, "GameFontHighlight", dayTitle(day)),
            "Same day, weekly nights in Team settings")
    else
        local dayPick = UI:DatePicker(nil, FIELD, dayLabel, function(v) day = v end)
        dayPick:SetRange(math.min(day, todayDays()), todayDays() + 90)
        dayPick:SetValue(day)
        form:AddRow("Day", dayPick)
    end

    local start = ev and math.floor((Ledger:GuildTime(ev.at) % Ledger.DAY) / 60) or 20 * 60
    local startPick = UI:TimePicker(nil, function(v) start = v end)
    startPick:SetValue(start)
    form:AddRow("Starts", startPick)

    local length = ev and ev.len or 180
    local lengthPick = UI:Dropdown(nil, FIELD, function()
        local out, seen = {}, false
        for m = 30, 6 * 60, 30 do
            if m == length then seen = true end
            local h, rest = math.floor(m / 60), m % 60
            local text = h == 0 and (rest .. " minutes") or (h == 1 and "1 hour" or (h .. " hours"))
            if h > 0 and rest > 0 then text = h .. "h " .. rest .. "m" end
            out[#out + 1] = { m, text }
        end
        if not seen then table.insert(out, 1, { length, length .. " minutes" }) end
        return out
    end, function(v) length = v end)
    lengthPick:SetValue(length)
    form:AddRow("Length", lengthPick)

    local raid
    if night then
        raid = UI.RaidBox(nil, FIELD, ev.raid or "", function() end)
        UI.Hint(raid, "Any raid")
        form:AddRow("Raid", raid, "Blank for any raid")
    end

    local teamId = ev and ev.team or ""
    local cap = ev and ev.cap or 0
    if not night then
        if ev then
            form:AddRow("For", UI:Text(form, "GameFontHighlight", ev.team and teamName(ev.team) or "Whole guild"))
        else
            local forPick = UI:Dropdown(nil, FIELD, function()
                local out = { { "", "Whole guild" } }
                local officer = Ledger:IsOfficerKey(me())
                for id, team in pairs(Ledger:State().teams) do
                    if officer or Ledger:RunsTeam(id) then out[#out + 1] = { id, team.name } end
                end
                return out
            end, function(v) teamId = v end)
            forPick:SetValue(teamId)
            form:AddRow("For", forPick, "A team's event starts its members as Going")
        end
        local capPick = UI:Dropdown(nil, FIELD, function()
            local out = { { 0, "No limit" } }
            for _, n in ipairs({ 5, 10, 15, 20, 25, 40 }) do out[#out + 1] = { n, n .. " spots" } end
            return out
        end, function(v) cap = v end)
        capPick:SetValue(cap)
        form:AddRow("Spots", capPick, "Later answers wait on Standby when full")
    end

    local wasOptional = ev and Ledger:IsOptional(ev.id) or false
    local optional = checkBox(wasOptional)
    form:AddRow("Optional", optional, "No-shows don't count against attendance")
    local function saveOptional(id)
        local on = optional:GetChecked() and true or false
        if on ~= wasOptional then add("event.opt", { ev = id, on = on or nil }) end
    end

    UI:FitDialog(dlg, form)
    UI:DialogError(dlg, "")
    UI:DialogButton(dlg, ev and "Save" or "Create", function()
        local at = Ledger:FromGuildTime(day * Ledger.DAY + start * 60)
        if night then
            local r = strtrim(raid:GetText() or "")
            if add("night.change", { id = ev.id, to = at, len = length, raid = r }) then
                saveOptional(ev.id)
                UI:CloseDialog()
                refresh()
            else
                UI:DialogError(dlg, "Team leaders and officers only")
            end
            return
        end
        local n = strtrim(name:GetText() or "")
        if n == "" then return UI:DialogError(dlg, "Name needed") end
        local sh = strtrim(short:GetText() or "")
        if ev then
            if add("event.set", { id = ev.id, name = n, short = sh ~= "" and sh or nil, at = at, len = length,
                cap = cap > 0 and cap or nil, nocap = (cap == 0 and ev.cap) and true or nil,
                noshort = (sh == "" and ev.short) and true or nil }) then
                saveOptional(ev.id)
                view.picked, view.event = day, ev.id
                UI:CloseDialog()
                if panel and not panel:IsOpen() then panel:Open() end
                refresh()
            else
                UI:DialogError(dlg, "Not saved")
            end
            return
        end
        local data = { id = Ledger:NewId("e"), name = n, at = at, len = length,
            team = teamId ~= "" and teamId or nil, cap = cap > 0 and cap or nil }
        if sh ~= "" then data.short = sh end
        if add("event.create", data) then
            saveOptional(data.id)
            view.picked, view.event = day, data.id
            UI:CloseDialog()
            if panel and not panel:IsOpen() then panel:Open() end
            refresh()
        else
            UI:DialogError(dlg, "Officers and team leaders only")
        end
    end)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
    if name then name:SetFocus() end
end

local function teamNightsFrom(ev, count)
    local out, from = {}, math.floor(ev.at / Ledger.DAY)
    for _, x in ipairs(Ledger:Events(from, 63)) do
        if x.team == ev.team and x.at >= ev.at and not x.cancelled and #out < count then out[#out + 1] = x end
    end
    return out
end

local function reserveDialog(ev)
    local team = ev.team and Ledger:State().teams[ev.team]
    UI.ReserveDialog("Reserve: " .. eventTitle(ev), team and team.srMax or 1, Ledger:Reserves(ev.id)[me()] or {},
        function(ids) return add("reserve", { ev = ev.id, items = table.concat(ids, ",") }) end, ev.raid)
end

local function sourceOf(answer, key)
    for evId, byMember in pairs(Ledger:State().answers) do
        if byMember[key] == answer then return evId end
    end
end

local function reasonDialog(ev, ans, member, excused)
    local late = ans == "late"
    local other = member and member ~= me()
    local FIELD = 220
    local dlg = UI:Dialog((late and "Late, " or "Absent, ") .. (other and UI.MemberName(member) or eventTitle(ev)),
        360, 230)
    local form = UI:Panel(dlg.body, dayTitle(dayOf(ev.at)) .. " at " .. clockOf(ev.at), 300)
    form:SetPoint("TOPLEFT")
    form:SetFieldWidth(FIELD)
    local ok = excused and true or false
    if other then
        local verdict = UI:Dropdown(nil, FIELD, { { true, "Excused" }, { false, "Not excused" } },
            function(v) ok = v end)
        verdict:SetValue(ok)
        form:AddRow("Excuse", verdict, "Counts toward attendance and DKP")
    end
    local why = UI:EditBox(nil, nil, FIELD)
    why:SetMaxLetters(120)
    UI.Hint(why, other and "Optional" or "Seen by leaders and officers")
    form:AddRow("Reason", why, other and "Optional, seen by the team's leader and officers"
        or "Seen by the team's leader and officers")

    local pick
    if late then
        local start = math.floor((Ledger:GuildTime(ev.at) % Ledger.DAY) / 60)
        pick = (start + 30) % 1440
        local arrive = UI:Dropdown(nil, FIELD, function()
            local out = {}
            for _, m in ipairs({ 15, 30, 45, 60, 90, 120 }) do
                local at = (start + m) % 1440
                out[#out + 1] = { at, UI.Clock(at) }
            end
            return out
        end, function(v) pick = v end)
        arrive:SetValue(pick)
        form:AddRow("Arriving", arrive)
    else
        local nights = teamNightsFrom(ev, 26)
        local index, first = {}, dayOf(ev.at)
        for i, x in ipairs(nights) do index[dayOf(x.at)] = { i, x.at } end
        pick = ev.at
        local through = UI:DatePicker(nil, FIELD, function(d)
            local n = index[d] and index[d][1] or 1
            return n == 1 and "This night only" or (n .. " nights through " .. dayTitle(d))
        end, function(d) pick = index[d] and index[d][2] or ev.at end)
        through:SetRange(first, nights[#nights] and dayOf(nights[#nights].at) or first)
        through:SetAllowed(function(d) return index[d] ~= nil end)
        through:SetValue(first)
        form:AddRow("Out through", through, "Team nights up to the one picked, longer breaks in Set time off")
    end

    UI:FitDialog(dlg, form)
    UI:DialogError(dlg, "")
    UI:DialogButton(dlg, "Post", function()
        local reason = strtrim(why:GetText() or "")
        if reason == "" and not other then return UI:DialogError(dlg, "Reason needed") end
        local data = { ev = ev.id, m = member or me(), ans = ans, why = reason ~= "" and reason or nil }
        if late then
            data.eta = pick
        elseif pick > ev.at then
            data.thru = math.floor(pick / Ledger.DAY) * Ledger.DAY + Ledger.DAY - 1
        end
        local posted
        if other then
            forget()
            local review = { ev = ev.id, m = member, ok = ok or nil }
            posted = Ledger:AddMany({ { "answer", data }, { "review", review } }) == 2
            if not posted then ns:Print("Not allowed") end
        else
            posted = add("answer", data)
        end
        if posted then
            UI:CloseDialog()
            refresh()
        else
            UI:DialogError(dlg, "Locked")
        end
    end)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
    why:SetFocus()
end

local WCL_SITE = "Warcraft Logs"

local function logLabel(url)
    local code = url:match("/reports/([%w]+)")
    if code then return "report " .. code end
    return (url:gsub("^%a+://", ""))
end

local function logDialog(ev)
    local link = Ledger:LogLink(ev.id)
    local FIELD = 280
    local dlg = UI:Dialog(link and "Change " .. WCL_SITE .. " link" or "Add " .. WCL_SITE .. " link", 360, 150)
    local form = UI:Panel(dlg.body, "Report", 300)
    form:SetPoint("TOPLEFT")
    form:SetFieldWidth(FIELD)
    local box = UI:EditBox(nil, nil, FIELD)
    box:SetMaxLetters(160)
    box:SetText(link and link.url or "")
    UI.Hint(box, "warcraftlogs.com/reports/...")
    form:AddRow("Link", box, "The report's address on the site")
    form:SetWidth(form:NeededWidth() or 300)
    local foot = CreateFrame("Frame")
    form:AddFrame(foot, 24)
    local note = UI:Text(foot, "GameFontDisableSmall", "Ctrl+V pastes a report link from the site")
    note:SetPoint("LEFT", 9, 0)
    UI:FitDialog(dlg, form)
    UI:ApplyFonts(dlg.body)
    UI:DialogError(dlg, "")
    local function save()
        local text = strtrim(box:GetText() or "")
        if text == "" then return UI:DialogError(dlg, "Link needed") end
        local url = Ledger._logUrl(text)
        if not url then return UI:DialogError(dlg, "Needs a warcraftlogs.com link") end
        if add("wcl.set", { ev = ev.id, url = url }) then
            UI:CloseDialog()
            refresh()
        else
            UI:DialogError(dlg, "Not saved")
        end
    end
    box:SetScript("OnEnterPressed", save)
    UI:DialogButton(dlg, "Save", save)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
    box:SetFocus()
end

local function copyLog(url)
    UI:CopyLink(url, "Copy " .. WCL_SITE .. " link")
end

local function logLine(ev)
    if ev.game then return nil end
    local link = Ledger:LogLink(ev.id)
    local may = Ledger:MaySetLogs(ev.id)
    if not link and not may then return nil end
    local text = link and logLabel(link.url) or "–"
    if not may then
        return { text, "Copy", field = WCL_SITE, onClick = function() copyLog(link.url) end,
            tip = { WCL_SITE, "Shows the link to copy into a browser" } }
    end
    return { text, link and "Copy" or "Add", field = WCL_SITE, onClick = function(line)
        if not link then return logDialog(ev) end
        UI:Menu(line, { { WCL_SITE, nil, title = true },
            { "Copy link", function() copyLog(link.url) end },
            { "Change link", function() logDialog(ev) end },
            { "Remove link", function()
                add("wcl.set", { ev = ev.id })
                refresh()
            end } })
    end }
end

local function raidLinks(ev)
    local out = {}
    if ev.game then return out end
    if ev.team and ev.raid and ev.raid ~= "" then
        out[#out + 1] = { ev.raid, "Open", field = "Plans",
            onClick = function() UI:OpenRaidPlans(ev.team, ev.raid) end,
            tip = { "Plans", "Opens the team's boss plans for this raid" } }
    end
    local n = 0
    for _, item in pairs(Ledger:State().loot) do
        if item.ev == ev.id then n = n + 1 end
    end
    if n > 0 then
        out[#out + 1] = { n .. (n == 1 and " item" or " items"), "Open", field = "Loot",
            onClick = function() UI:OpenNightLoot(ev.id) end,
            tip = { "Loot", "Shows the loot awarded this night" } }
    end
    return out
end

local function forTitle(who)
    return (who and who ~= me()) and ("Set time off for " .. UI.MemberName(who)) or "Set time off"
end

local awayDialog
awayDialog = function(days, who)
    local DAY, GAP = 24, 2
    local FIELD = 7 * DAY + 6 * GAP
    local dlg = UI:Dialog(forTitle(who), 360, 260)
    local first = math.max(days, todayDays())
    local fromValue, toValue = first, first
    local form = UI:Panel(dlg.body, "Time off", 300)
    form:SetPoint("TOPLEFT")
    form:SetFieldWidth(FIELD)

    local toPick = UI:DatePicker(nil, FIELD, function(d)
        return d == fromValue and "Same day" or ((d - fromValue + 1) .. " days through " .. dayLabel(d))
    end, function(v) toValue = v end)
    local fromPick = UI:DatePicker(nil, FIELD, dayLabel, function(v)
        fromValue = v
        if toValue < v or toValue > v + Ledger.MAX_AWAY_DAYS then toValue = v end
        toPick:SetRange(v, v + Ledger.MAX_AWAY_DAYS)
        toPick:SetValue(toValue)
    end)
    fromPick:SetRange(todayDays(), todayDays() + 90)
    fromPick:SetValue(fromValue)
    toPick:SetRange(fromValue, fromValue + Ledger.MAX_AWAY_DAYS)
    toPick:SetValue(toValue)

    local note = UI:EditBox(nil, nil, FIELD)
    note:SetMaxLetters(120)
    UI.Hint(note, "Reason on the Absent posts")
    local officersOnly = checkBox(false)
    local forKey = who or me()
    local forPick
    if Ledger:IsOfficerKey(me()) then
        forPick = UI:FlatButton(nil, UI.MemberName(forKey), FIELD, function()
            UI:PickMembers({
                title = "Set time off for",
                action = "Pick",
                single = true,
                onPick = function(keys) awayDialog(days, keys[1] or forKey) end,
                onCancel = function() awayDialog(days, forKey) end,
            })
        end)
    end

    local picked = {}
    local week = CreateFrame("Frame")
    week:SetSize(FIELD, 22)
    for i, label in ipairs(UI.WEEKDAYS_SHORT) do
        local b = UI:Button(week, label:sub(1, 2), DAY)
        b:SetHeight(20)
        b:SetPoint("LEFT", (i - 1) * (DAY + GAP), 0)
        UI.ButtonStyle(b, nil)
        local function show()
            b:SetOn(picked[i])
        end
        b:SetScript("OnClick", function()
            picked[i] = not picked[i] or nil
            show()
        end)
        show()
    end
    local every = 1
    local everyPick = UI:Dropdown(nil, FIELD, function()
        return { { 1, "Every week" }, { 2, "Every other week" } }
    end, function(v) every = v end)
    everyPick:SetValue(every)

    local repeating = false
    local layout
    local repeatBox = checkBox(false, function(self)
        repeating = self:GetChecked() and true or false
        layout()
    end)

    layout = function()
        form:Reset()
        if forPick then form:AddRow("For", forPick, "Officers can set time off for any member") end
        form:AddRow("From", fromPick)
        form:AddRow("To", toPick, "Three months at most")
        form:AddRow("Note", note, "Also the reason on the Absent posts")
        form:AddRow("Officers only", officersOnly, "The note stays hidden from everyone but officers")
        form:AddRow("Repeating", repeatBox, "Only some weekdays in the stretch")
        if repeating then
            form:AddRow("On", week)
            form:AddRow("Every", everyPick)
        end
        UI:FitDialog(dlg, form)
    end
    layout()

    UI:DialogError(dlg, "")
    UI:DialogButton(dlg, "Save", function()
        local f, t = fromValue, toValue
        local wds = {}
        if repeating then
            for i = 1, 7 do
                if picked[i] then wds[#wds + 1] = i end
            end
            if #wds == 0 then return UI:DialogError(dlg, "Pick a day") end
        end
        local text = strtrim(note:GetText() or "")
        local data = { id = Ledger:NewId("a"), from = f * Ledger.DAY, to = t * Ledger.DAY + Ledger.DAY - 1,
            note = text ~= "" and text or nil, officers = officersOnly:GetChecked() or nil,
            days = #wds > 0 and wds or nil, every = #wds > 0 and every or nil, post = true }
        local kind = "away.set"
        if forKey ~= me() then
            kind, data.m = "away.for", forKey
        end
        if not add(kind, data) then return UI:DialogError(dlg, "Not saved") end
        UI:CloseDialog()
        refresh()
    end)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
end

local function reviewable()
    local state, out = Ledger:State(), {}
    local from = todayDays() - 14
    local events = {}
    for _, ev in ipairs(Ledger:Events(from, 60)) do events[ev.id] = ev end
    for evId, byMember in pairs(state.answers) do
        local ev = events[evId] or state.events[evId]
        if ev and ev.at >= from * Ledger.DAY then
            local mayReview = Ledger:IsOfficerKey(me()) or (ev.team and Ledger:RunsTeam(ev.team))
            if mayReview then
                for key, a in pairs(byMember) do
                    if a.ans == "absent" or a.ans == "late" then
                        local review = state.reviews[evId] and state.reviews[evId][key]
                        out[#out + 1] = { ev = ev, key = key, answer = a, review = review }
                    end
                end
            end
        end
    end
    if next(state.away) then
        for _, ev in pairs(events) do
            if ev.team and (Ledger:IsOfficerKey(me()) or Ledger:RunsTeam(ev.team)) then
                for key in pairs(state.away) do
                    local ans, a = Ledger:AnswerFor(ev, key)
                    if ans == "absent" and a and a.away then
                        local review = state.reviews[ev.id] and state.reviews[ev.id][key]
                        out[#out + 1] = { ev = ev, key = key, answer = a, review = review }
                    end
                end
            end
        end
    end
    table.sort(out, function(x, y)
        if (x.review == nil) ~= (y.review == nil) then return x.review == nil end
        if x.ev.at == y.ev.at then return x.key < y.key end
        return x.ev.at < y.ev.at
    end)
    return out
end

local function pendingCount()
    if memo.pending then return memo.pending end
    local n = 0
    for _, item in ipairs(reviewable()) do
        if not item.review then n = n + 1 end
    end
    memo.pending = n
    return n
end

local function queueDialog()
    local items = reviewable()
    local CARD, GAP, COL = 58, 2, 460
    local listHeight = math.max(1, math.min(#items, 7)) * (CARD + GAP)
    local dlg = UI:Dialog("Absences", COL + 2 * (UI.DIALOG_PAD + 2), 300)
    local list = UI:Panel(dlg.body, "Late and absent", COL)
    list:SetPoint("TOPLEFT")
    local holder = CreateFrame("Frame")
    list:AddFrame(holder, listHeight + GAP)
    UI:FitDialogHeight(dlg, list:GetHeight())
    local scroll = UI:Scroll(holder, COL - 2)
    scroll:SetPoint("TOPLEFT", 0, -GAP)
    scroll:EdgeToEdge(24, 0)
    local content = scroll.content
    local none = UI:Text(content, "GameFontDisable", "Nothing to review")
    UI.Tint(none, "dim")
    none:SetPoint("TOPLEFT", 9, -(CARD - 14) / 2)
    local cards = {}
    local fill
    local function card(i)
        if cards[i] then return cards[i] end
        local c = CreateFrame("Frame", nil, content)
        c:SetHeight(CARD)
        c:SetPoint("TOPLEFT", 0, -(i - 1) * (CARD + GAP))
        c:SetPoint("RIGHT")
        c.bg = c:CreateTexture(nil, "BACKGROUND")
        c.bg:SetAllPoints()
        c.who = UI:Text(c, "GameFontHighlight")
        c.who:SetPoint("TOPLEFT", 9, -5)
        c.by = UI:Text(c, "GameFontDisableSmall")
        c.by:SetPoint("LEFT", c.who, "RIGHT", 8, 0)
        c.what = UI:Text(c, "GameFontHighlightSmall")
        c.what:SetPoint("TOPLEFT", c.who, "BOTTOMLEFT", 0, -4)
        c.what:SetPoint("RIGHT", -140, 0)
        c.what:SetWordWrap(false)
        c.why = UI:Text(c, "GameFontDisableSmall")
        c.why:SetPoint("TOPLEFT", c.what, "BOTTOMLEFT", 0, -3)
        c.why:SetPoint("RIGHT", -140, 0)
        c.why:SetWordWrap(false)
        UI.NameMouse(c, function(self) return self.item and self.item.key end)
        c.remove = UI:Button(c, "Remove", 56, function()
            local item = c.item
            UI:Confirm("Remove absence", "Remove " .. UI.MemberName(item.key) .. "'s " ..
                ANSWER_TEXT[item.answer.ans] .. "?|nThey count as Going again.", "Remove", function()
                if item.answer.away then
                    add("answer", { ev = item.ev.id, m = item.key, ans = "going" })
                else
                    add("answer", { ev = sourceOf(item.answer, item.key) or item.ev.id, m = item.key,
                        ans = "clear" })
                end
                queueDialog()
            end)
        end)
        c.remove:SetPoint("RIGHT", -70, 0)
        c.state = UI:Text(c, "GameFontDisableSmall")
        c.state:SetPoint("RIGHT", -9, 0)
        c.yes = UI:IconButton(c, UI.ICON_YES, 20, "Mark excused", function()
            add("review", { ev = c.item.ev.id, m = c.item.key, ok = true })
            fill()
        end)
        c.yes:SetPoint("RIGHT", -36, 0)
        c.no = UI:IconButton(c, UI.ICON_NO, 20, "Mark not excused", function()
            add("review", { ev = c.item.ev.id, m = c.item.key })
            fill()
        end)
        c.no:SetPoint("RIGHT", -9, 0)
        cards[i] = c
        return c
    end
    fill = function()
        items = reviewable()
        scroll:Fit(#items * (CARD + GAP))
        for i, item in ipairs(items) do
            local c = card(i)
            c.item = item
            c.bg:SetColorTexture(1, 1, 1, item.review and 0.03 or 0.07)
            c.who:SetText(UI.ColoredName(item.key))
            c.what:SetText(ANSWER_TEXT[item.answer.ans] .. " for " .. shortName(item.ev) .. " on "
                .. dayTitle(dayOf(item.ev.at)))
            local by = item.answer.by and item.answer.by ~= item.key and not item.answer.away
                and ("Marked by " .. UI.ColoredName(item.answer.by)) or nil
            c.by:SetText(by or "")
            c.why:SetText(item.answer.why or "")
            c.state:SetText(item.review and (item.review.ok and "Excused" or "Not excused") or "")
            c.state:SetShown(item.review ~= nil)
            c.yes:SetShown(item.review == nil)
            c.no:SetShown(item.review == nil)
            c:Show()
        end
        for i = #items + 1, #cards do cards[i]:Hide() end
        none:SetShown(#items == 0)
        refresh()
    end
    fill()
    UI:DialogButton(dlg, "Close", function() UI:CloseDialog() end)
end

local panelLines, panelSections = {}, {}
local FIELD_LABEL = 96
local ROW, HEAD_ROW, SUB_ROW, WRAP_ROW = 22, 24, 16, 34

local function panelSection(i)
    local s = panelSections[i]
    if s then return s end
    s = CreateFrame("Frame", nil, panel.list)
    s:SetFrameLevel(panel.list:GetFrameLevel() + 1)
    UI.Card(s)
    UI.Parchment(s, 0.1)
    panelSections[i] = s
    return s
end

local function panelLine(i)
    local line = panelLines[i]
    if line then return line end
    line = CreateFrame("Button", nil, panel.list)
    line:SetFrameLevel(panel.list:GetFrameLevel() + 3)
    line:SetHeight(ROW)
    line.bar = line:CreateTexture(nil, "BACKGROUND")
    line.bar:SetAllPoints()
    UI.Paint(line.bar, "bar")
    line.stripe = line:CreateTexture(nil, "BACKGROUND")
    line.stripe:SetAllPoints()
    UI.Shade(line.stripe, "band")
    line.rule = line:CreateTexture(nil, "BORDER")
    line.rule:SetPoint("BOTTOMLEFT")
    line.rule:SetPoint("BOTTOMRIGHT")
    line.rule:SetHeight(1)
    line.rule:SetColorTexture(0, 0, 0, 1)
    line.field = UI:Text(line, "GameFontNormal")
    line.field:SetPoint("LEFT", 8, 0)
    line.field:SetWidth(FIELD_LABEL)
    line.field:SetJustifyH("LEFT")
    line.field:SetWordWrap(false)
    line.dot = line:CreateTexture(nil, "ARTWORK")
    line.dot:SetSize(8, 8)
    line.dot:SetPoint("LEFT", 6, 0)
    line.dot:SetTexture(DOT)
    line.text = UI:Text(line, "GameFontHighlight")
    line.text:SetPoint("LEFT", 18, 0)
    line.text:SetPoint("RIGHT", -64, 0)
    line.text:SetWordWrap(false)
    line.right = UI:Text(line, "GameFontHighlightSmall")
    line.right:SetPoint("RIGHT", -8, 0)
    line.zones = UI:ZoneMark(line)
    line.count = UI:Text(line, "GameFontHighlightSmall")
    line.yes = UI:IconButton(line, UI.ICON_YES, 16, "Mark excused")
    line.yes:SetPoint("RIGHT", -26, 0)
    line.no = UI:IconButton(line, UI.ICON_NO, 16, "Mark not excused")
    line.no:SetPoint("RIGHT", -4, 0)
    line.hl = line:CreateTexture(nil, "HIGHLIGHT")
    line.hl:SetAllPoints()
    line.hl:SetTexture("Interface\\FriendsFrame\\UI-FriendsFrame-HighlightBar-Blue")
    line.hl:SetBlendMode("ADD")
    line:SetScript("OnEnter", function(self)
        if not self.tip then return end
        ns.TipOwner(self)
        GameTooltip:AddLine(self.tip[1])
        if self.tip[2] then GameTooltip:AddLine(self.tip[2], 1, 1, 1) end
        GameTooltip:Show()
    end)
    line:SetScript("OnLeave", GameTooltip_Hide)
    panelLines[i] = line
    return line
end

local function setDot(texture, ans, color)
    local c = color or ANSWER_COLOR[ans]
    if c then texture:SetVertexColor(c[1], c[2], c[3]) else texture:SetVertexColor(0.5, 0.5, 0.5) end
end

local function showLines(lines)
    local y, row, count = 0, 0, 0
    local sec, top
    local function close()
        if not sec then return end
        y = y + 4
        sec:SetHeight(y - top)
        sec = nil
    end
    for i, l in ipairs(lines) do
        if l.heading or not sec then
            close()
            if count > 0 then y = y + UI.SECTION_GAP end
            count = count + 1
            sec = panelSection(count)
            sec:ClearAllPoints()
            sec:SetPoint("TOPLEFT", 0, -y)
            sec:SetPoint("RIGHT")
            sec:Show()
            top = y
            y = y + 1
            row = 0
        end
        local line = panelLine(i)
        if not l.heading and not l.sub then row = row + 1 end
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", 1, -y)
        line:SetPoint("RIGHT", -1, 0)
        local tall = l.heading and HEAD_ROW or l.sub and SUB_ROW or l.wrap and WRAP_ROW or ROW
        line:SetHeight(tall)
        line.text:SetWordWrap(l.wrap or false)
        line.text:SetJustifyH("LEFT")
        line.bar:SetShown(l.heading or false)
        line.rule:SetShown(l.heading or false)
        line.stripe:SetShown(not l.heading and row % 2 == 0)
        line.field:SetShown(l.field ~= nil)
        line.field:SetText(l.field or "")
        line.text:ClearAllPoints()
        line.right:ClearAllPoints()
        line.zones:ClearAllPoints()
        line.zones.at = l.at
        line.zones:SetShown(l.at ~= nil)
        line.right:SetPoint("RIGHT", (l.at and not l.field) and -28 or -8, 0)
        if l.at and l.field then
            line.zones:SetPoint("LEFT", line.text, "RIGHT", 6, 0)
        elseif l.at then
            line.zones:SetPoint("RIGHT", -6, 0)
            line.text:SetPoint("RIGHT", line.right, "LEFT", -8, 0)
        else
            line.text:SetPoint("RIGHT", (l[2] or l.review) and -64 or -8, 0)
        end
        line.text:SetText(l[1])
        line.text:SetFontObject(UI.Font(l.heading and "GameFontNormal" or l.sub and "GameFontDisableSmall"
            or "GameFontHighlight"))
        if l.heading then
            UI.Accent(line.text)
        elseif l.color then
            line.text:SetTextColor(l.color[1], l.color[2], l.color[3])
        elseif l.sub then
            UI.Tint(line.text, "dim")
        else
            line.text:SetTextColor(1, 1, 1)
        end
        line.right:SetText(l[2] or "")
        line.count:SetShown(l.count ~= nil)
        line.count:SetText(l.count or "")
        line.count:ClearAllPoints()
        if l[2] then
            line.count:SetPoint("RIGHT", line.right, "LEFT", -12, 0)
        else
            line.count:SetPoint("RIGHT", -8, 0)
        end
        line.right:SetFontObject(UI.Font(l.onClick and "GameFontNormalSmall" or "GameFontHighlightSmall"))
        local dotted = not l.nodot and (l.ans ~= nil or l.dot ~= nil)
        line.dot:SetShown(dotted)
        local left = 8
        if l.field then
            left = 8 + FIELD_LABEL + 6
        elseif l.sub then
            left = 26
        elseif dotted then
            left = 20
        end
        line.text:SetPoint("LEFT", left, 0)
        setDot(line.dot, l.ans, l.dot)
        line.tip = l.tip
        UI.HoverTint(line.hl, l.name)
        UI.NameRow(line, l.onClick, l.name, l.tip ~= nil)
        line.yes:SetShown(l.review ~= nil)
        line.no:SetShown(l.review ~= nil)
        line.right:SetShown(l.review == nil)
        if l.review then
            line.yes:SetScript("OnClick", function()
                add("review", { ev = l.review.ev, m = l.review.key, ok = true })
            end)
            line.no:SetScript("OnClick", function() add("review", { ev = l.review.ev, m = l.review.key }) end)
        end
        line:Show()
        y = y + tall
    end
    close()
    for i = #lines + 1, #panelLines do panelLines[i]:Hide() end
    for i = count + 1, #panelSections do panelSections[i]:Hide() end
    panel.scroll:Fit(y)
end
local FOOT_GAP, FOOT_ROW = 8, 30

local function placeFoot()
    local shown = {}
    for _, b in ipairs(panel.footButtons) do
        if b:IsShown() then shown[#shown + 1] = b end
    end
    local width = 96
    for _, b in ipairs(shown) do
        b.minWidth = 0
        UI.FitButton(b)
        width = math.max(width, b:GetWidth())
    end
    local full = panel.content:GetWidth() or 0
    local avail = math.max(full, width)
    local per = math.max(1, math.floor((avail + FOOT_GAP) / (width + FOOT_GAP)))
    local rows = math.ceil(#shown / per)
    per = rows > 0 and math.ceil(#shown / rows) or per
    for i, b in ipairs(shown) do
        local r, col = math.floor((i - 1) / per), (i - 1) % per
        local inRow = math.min(per, #shown - r * per)
        local total = inRow * (width + FOOT_GAP) - FOOT_GAP
        b:SetSize(width, 22)
        b.minWidth = width
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", panel.foot, "TOP", -total / 2 + col * (width + FOOT_GAP), -12 - r * FOOT_ROW)
    end
    local manage, used = {}, 0
    for _, b in ipairs({ panel.editEvent, panel.cancelEvent, panel.deleteEvent }) do
        if b:IsShown() then
            manage[#manage + 1] = b
            b.minWidth = 70
            UI.FitButton(b)
            used = used + b:GetWidth() + FOOT_GAP
        end
    end
    local split = #shown > 0 and #manage > 0
    local y = 12 + rows * FOOT_ROW + (split and 8 or 0)
    panel.manageRule:SetShown(split)
    panel.manageRule:ClearAllPoints()
    panel.manageRule:SetPoint("TOPLEFT", panel.foot, "TOPLEFT", 10, 8 - y)
    panel.manageRule:SetPoint("TOPRIGHT", panel.foot, "TOPRIGHT", -12, 8 - y)
    local last
    for _, b in ipairs(manage) do
        b:ClearAllPoints()
        if b == panel.deleteEvent then
            if used - FOOT_GAP > full and last then
                y = y + FOOT_ROW
                rows = rows + 1
            end
            b:SetPoint("TOPRIGHT", panel.foot, "TOPRIGHT", -12, -y)
        elseif last then
            b:SetPoint("LEFT", last, "RIGHT", FOOT_GAP, 0)
        else
            b:SetPoint("TOPLEFT", panel.foot, "TOPLEFT", 10, -y)
        end
        last = b
    end
    if #manage > 0 then rows = rows + 1 end
    local any = rows > 0
    local height = any and (rows * FOOT_ROW + 16 + (split and 8 or 0)) or 0
    panel.foot:SetHeight(math.max(1, height))
    panel.foot:SetShown(any)
    panel.footRule:SetShown(any)
    panel.scroll:SetPoint("BOTTOMRIGHT", panel.content, "BOTTOMRIGHT", 0, any and (height - 4) or 0)
end

local function placeAnswers()
    local shown = {}
    for _, b in ipairs(panel.answerButtons) do
        if b:IsShown() then shown[#shown + 1] = b end
    end
    local avail = panel.content:GetWidth() or 0
    local width = #shown > 1 and math.floor((avail - (#shown - 1) * 6) / #shown) or nil
    for i, b in ipairs(shown) do
        if width and width > 40 then
            b.minWidth = width
            b:SetWidth(width)
        end
        b:ClearAllPoints()
        if i == 1 then
            b:SetPoint("TOPLEFT", panel.content, "TOPLEFT", 0, -32)
        else
            b:SetPoint("LEFT", shown[i - 1], "RIGHT", 6, 0)
        end
    end
    panel.scroll:SetPoint("TOPLEFT", panel.content, "TOPLEFT", 0, #shown > 0 and -68 or -34)
end

local function fillDay(days)
    panel.title:SetPoint("RIGHT", -28, 0)
    panel.title:SetText(dayTitle(days))
    local lines = {}
    lines[#lines + 1] = { "Events", heading = true }
    local any = false
    for _, ev in ipairs(Ledger:GuildEvents(days, 1)) do
        if visible(ev) then
            any = true
            local ans = Ledger:AnswerFor(ev)
            local open = UI.OpenNight(ev) and UI.OpenNightState(ev)
            lines[#lines + 1] = { eventTitle(ev), ev.cancelled and "Cancelled" or clockOf(ev.at), ans = ans or "none",
                at = not ev.cancelled and ev.at or nil,
                tip = { eventTitle(ev), open or ("Own answer: " .. (ANSWER_TEXT[ans] or "not signed up")) },
                onClick = function()
                    view.event = ev.id
                    refresh()
                end }
        end
    end
    if not any then lines[#lines + 1] = { "Nothing planned", color = { 0.6, 0.6, 0.6 } } end
    local game = {}
    local fair = ns.GameEvents and ns.GameEvents:FaireOn(days)
    if fair then
        local opens = math.floor(fair.at / Ledger.DAY) == days
        game[#game + 1] = { eventTitle(fair), opens and ("Opens " .. clockOf(fair.at)) or "All day",
            dot = GAME_COLOR.faire, at = opens and fair.at or nil }
        for _, f in ipairs(gameFacts(fair)) do game[#game + 1] = { f[2], field = f[1] } end
    end
    for _, ev in ipairs(gameEvents(days, 1)) do
        if ev.game == "reset" then
            game[#game + 1] = { "Weekly raid reset", clockOf(ev.at), dot = GAME_COLOR.reset, at = ev.at }
            for _, f in ipairs(gameFacts(ev)) do game[#game + 1] = { f[2], field = f[1] } end
        end
    end
    if #game > 0 then
        lines[#lines + 1] = { "Game events", heading = true }
        for _, l in ipairs(game) do lines[#lines + 1] = l end
    end
    local away = awayOn(days)
    if #away > 0 then
        lines[#lines + 1] = { "Time off", count = tostring(#away), heading = true }
        for _, a in ipairs(away) do
            local note = noteVisible(a.key, a.entry) and a.entry.note or nil
            local mayRemove = a.key == me() or Ledger:IsOfficerKey(me())
            lines[#lines + 1] = { UI.ColoredName(a.key),
                mayRemove and "Remove" or nil, color = { UI.ClassColor(a.key) }, name = a.key,
                onClick = mayRemove and function()
                    add("away.remove", { id = a.entry.id, m = a.key ~= me() and a.key or nil })
                end or nil }
            if note then lines[#lines + 1] = { note, sub = true } end
        end
    end
    showLines(lines)
    for _, b in ipairs(panel.eventOnly) do b:Hide() end
    panel.dayEvent:SetShown(canCreate())
    panel.dayAway:Show()
    placeAnswers()
    placeFoot()
end

local function markMenu(line, ev, key, mark, excused)
    local items = { { UI.MemberName(key), nil, title = true } }
    for _, m in ipairs({ "present", "late", "bench" }) do
        items[#items + 1] = { MARK_TEXT[m], function()
            add("run.mark", { ev = ev.id, m = key, mark = m })
        end, checked = m == mark }
    end
    for _, ok in ipairs({ true, false }) do
        items[#items + 1] = { ok and "Absent, excused" or "Absent, not excused", function()
            local list = { { "run.mark", { ev = ev.id, m = key, mark = "absent" } } }
            local ans, a, src = Ledger:AnswerFor(ev, key)
            local hasExcuse = a and (ans == "absent" or ans == "late")
            if ok and not hasExcuse then
                list[#list + 1] = { "answer", { ev = ev.id, m = key, ans = "absent" } }
            end
            if hasExcuse or ok then
                list[#list + 1] = { "review", { ev = hasExcuse and src or ev.id, m = key, ok = ok or nil } }
            end
            forget()
            if Ledger:AddMany(list) < #list then ns:Print("Not allowed") end
        end, checked = mark == "absent" and (excused and true or false) == ok }
    end
    items[#items + 1] = { "Remove from this night", function()
        add("run.mark", { ev = ev.id, m = key, mark = "out" })
    end }
    UI:Menu(line, items)
end
UI.MarkMenu = function(...)
    Ledger = Ledger or ns.Ledger
    return markMenu(...)
end

local function addAttendees(ev, keys)
    local seen = {}
    for _, key in ipairs(keys) do seen[key] = 0 end
    if not add("run.seen", { ev = ev.id, seen = seen }) then return "Not allowed" end
    for _, key in ipairs(keys) do
        local fixed = Ledger:State().marks[ev.id] and Ledger:State().marks[ev.id][key]
        if fixed then add("run.mark", { ev = ev.id, m = key, mark = "present" }) end
    end
    if ns.Raid then ns.Raid:NotePugs(ev.id, keys) end
end
UI.AddAttendees = function(...)
    Ledger = Ledger or ns.Ledger
    return addAttendees(...)
end

local function pugDialog(ev, marks)
    local FIELD = 200
    local dlg = UI:Dialog("Add a pug: " .. eventTitle(ev), 360, 150)
    local form = UI:Panel(dlg.body, dayTitle(dayOf(ev.at)) .. " at " .. clockOf(ev.at), 300)
    form:SetPoint("TOPLEFT")
    form:SetFieldWidth(FIELD)
    local name = UI:EditBox(nil, nil, FIELD)
    name:SetMaxLetters(48)
    UI.Hint(name, "Name or Name-Realm")
    form:AddRow("Name", name, "As it shows in game. Marked Present until changed")
    UI:FitDialog(dlg, form)
    UI:DialogError(dlg, "")
    local function save()
        local key = ns:NameKey(strtrim(name:GetText() or ""))
        if not key or #key < 2 then return UI:DialogError(dlg, "Name needed") end
        if marks[key] then return UI:DialogError(dlg, "Already listed") end
        local err = addAttendees(ev, { key })
        if err then return UI:DialogError(dlg, err) end
        UI:CloseDialog()
    end
    name:SetScript("OnEnterPressed", save)
    UI:DialogButton(dlg, "Add", save)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
    name:SetFocus()
end

local function signPugDialog(ev, pug, fresh)
    local FIELD = 200
    local muted = UI.Hex("muted")
    local pick = { class = pug and pug.class, spec = pug and pug.spec, role = pug and pug.role }
    local dlg = UI:Dialog((pug and not fresh and "Pug: " or "Sign up a pug: ") .. eventTitle(ev), 360, 220)
    local form = UI:Panel(dlg.body, dayTitle(dayOf(ev.at)) .. " at " .. clockOf(ev.at), 300)
    form:SetPoint("TOPLEFT")
    form:SetFieldWidth(FIELD)
    local name = UI:EditBox(nil, nil, FIELD)
    name:SetMaxLetters(48)
    if pug and pug.key then
        form:AddRow("Name", UI:Text(form, "GameFontHighlight", UI.ColoredName(pug.key)))
    else
        if pug and pug.typed then name:SetText(pug.typed) end
        UI.Hint(name, "First Surname")
        form:AddRow("Name", name, "As it shows in game")
    end
    local spec, role
    local function specChoices()
        local out = {}
        for _, sp in ipairs(UI.CLASS_SPECS[pick.class] or {}) do out[#out + 1] = { sp, UI.SpecText(pick.class, sp) } end
        return out
    end
    local class = UI:Dropdown(nil, FIELD, function()
        local out = {}
        for _, c in ipairs(UI.CLASS_ORDER) do out[#out + 1] = { c, UI.ClassText(c) } end
        return out
    end, function(v)
        if v == pick.class then return end
        pick.class, pick.spec = v, nil
        spec:SetValue(nil)
        spec.text:SetText(muted .. "Pick|r")
    end)
    if pick.class then class:SetValue(pick.class) else class.text:SetText(muted .. "Pick|r") end
    form:AddRow("Class", class)
    spec = UI:Dropdown(nil, FIELD, specChoices, function(v)
        pick.spec = v
        local r = Ledger.SpecRole(pick.class, v)
        if r then
            pick.role = r
            role:SetValue(r)
        end
    end)
    if pick.spec then spec:SetValue(pick.spec) else spec.text:SetText(muted .. "Pick a class first|r") end
    form:AddRow("Main spec", spec)
    role = UI:Dropdown(nil, FIELD, function()
        local out = {}
        for _, r in ipairs({ "tank", "healer", "melee", "ranged" }) do out[#out + 1] = { r, UI.ROLE_TEXT[r] } end
        return out
    end, function(v) pick.role = v end)
    if pick.role then role:SetValue(pick.role) else role.text:SetText(muted .. "Pick|r") end
    form:AddRow("Role", role, "Counts toward the composition")
    UI:FitDialog(dlg, form)
    UI:DialogError(dlg, "")
    local function save()
        local key = pug and pug.key or ns:NameKey(strtrim(name:GetText() or ""))
        if not key or #key < 2 then return UI:DialogError(dlg, "Name needed") end
        if not (pug and pug.key) and Ledger.InGuild(key) then return UI:DialogError(dlg, "In the guild already") end
        if not pick.class then return UI:DialogError(dlg, "Class needed") end
        if not Ledger:Add("pug", { op = "sign", ev = ev.id, m = key, class = pick.class, spec = pick.spec,
            role = pick.role }) then
            return UI:DialogError(dlg, "Not allowed")
        end
        forget()
        UI:CloseDialog()
    end
    name:SetScript("OnEnterPressed", save)
    UI:DialogButton(dlg, pug and not fresh and "Save" or "Sign up", save)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
    if not (pug and pug.key) then name:SetFocus() end
end

local PICK_ROWS = 8

local function recentAllies()
    local out = {}
    if not (C_RecentAllies and C_RecentAllies.GetRecentAllies) then return out end
    local ok, list = pcall(C_RecentAllies.GetRecentAllies)
    if not ok or type(list) ~= "table" then return out end
    for _, ally in ipairs(list) do
        local data = type(ally) == "table" and (ally.characterData or ally) or {}
        local key = ns:NameKey(data.fullName or data.name)
        local class = data.classID and GetClassInfo and select(2, GetClassInfo(data.classID))
        if key then out[#out + 1] = { key = key, class = class } end
    end
    return out
end
UI._recentAllies = recentAllies

local function pugChoices(ev, query)
    local signed, seen, out = {}, {}, {}
    for _, p in ipairs(Ledger:SignedPugs(ev.id)) do signed[p.key] = true end
    local q = (query or ""):lower()
    local function fits(key)
        if signed[key] or seen[key] or Ledger.InGuild(key) then return false end
        return q == "" or UI.MemberName(key):lower():find(q, 1, true) ~= nil or key:lower():find(q, 1, true) ~= nil
    end
    local pugs = Ledger:Pugs()
    table.sort(pugs, function(a, b) return (a.last or 0) > (b.last or 0) end)
    for _, p in ipairs(pugs) do
        if fits(p.key) then
            seen[p.key] = true
            local runs = #p.runs
            out[#out + 1] = { key = p.key, class = p.class, spec = p.spec,
                role = p.runs[1] and p.runs[1].role or nil,
                info = runs > 0 and (runs .. (runs == 1 and " run" or " runs")) or "Pug" }
        end
    end
    for _, a in ipairs(recentAllies()) do
        if fits(a.key) then
            seen[a.key] = true
            out[#out + 1] = { key = a.key, class = a.class, info = "Recent ally" }
        end
    end
    return out
end
UI._pugChoices = function(ev, query)
    Ledger = Ledger or ns.Ledger
    return pugChoices(ev, query)
end

local function pickPugDialog(ev)
    local COL = 320
    local dlg = UI:Dialog("Sign up a pug: " .. eventTitle(ev), COL + 2 * (UI.DIALOG_PAD + 2), 320)
    local form = UI:Panel(dlg.body, "Pugs and recent allies", COL)
    form:SetPoint("TOPLEFT")
    local search = UI:EditBox(nil, nil, COL - 20)
    search:SetMaxLetters(48)
    UI.Hint(search, "Search or type a new name")
    local strip = CreateFrame("Frame")
    search:SetParent(strip)
    search:SetPoint("LEFT", 9, 0)
    search:SetPoint("RIGHT", -9, 0)
    form:AddFrame(strip, 30)
    local list = CreateFrame("Frame")
    form:AddFrame(list, PICK_ROWS * 22 + 4)
    local rows, choices = {}, {}
    local none = UI:Text(list, "GameFontDisable", "")
    none:SetPoint("TOPLEFT", 9, -6)
    none:SetPoint("RIGHT", -9, 0)
    none:SetJustifyH("LEFT")
    UI.Tint(none, "dim")
    local function choose(c)
        UI:CloseDialog()
        signPugDialog(ev, { key = c.key, class = c.class, spec = c.spec, role = c.role }, true)
    end
    local function addNew()
        local typed = strtrim(search:GetText() or "")
        UI:CloseDialog()
        signPugDialog(ev, { typed = typed }, true)
    end
    for i = 1, PICK_ROWS do
        local r = CreateFrame("Button", nil, list)
        r:SetHeight(22)
        r:SetPoint("TOPLEFT", 1, -2 - (i - 1) * 22)
        r:SetPoint("RIGHT", -1, 0)
        local hl = r:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        hl:SetColorTexture(1, 1, 1, 0.08)
        if i % 2 == 0 then
            local stripe = r:CreateTexture(nil, "BACKGROUND")
            stripe:SetAllPoints()
            UI.Shade(stripe, "stripe")
        end
        r.name = UI:Text(r, "GameFontHighlight")
        r.name:SetPoint("LEFT", 9, 0)
        r.info = UI:Text(r, "GameFontDisableSmall")
        r.info:SetPoint("RIGHT", -9, 0)
        r.name:SetPoint("RIGHT", r.info, "LEFT", -6, 0)
        r.name:SetJustifyH("LEFT")
        r.name:SetWordWrap(false)
        r:SetScript("OnClick", function(self) if self.choice then choose(self.choice) end end)
        rows[i] = r
    end
    local function fill()
        local q = strtrim(search:GetText() or "")
        choices = pugChoices(ev, q)
        for i, r in ipairs(rows) do
            local c = choices[i]
            r.choice = c
            r:SetShown(c ~= nil)
            if c then
                r.name:SetText((c.class and (UI.ClassIcon(c.class, 14) .. " ") or "") .. UI.ColoredName(c.key))
                r.info:SetText(c.info)
            end
        end
        none:SetShown(#choices == 0)
        none:SetText(q == "" and "No pugs yet" or ("No pug named " .. q))
    end
    search:SetScript("OnTextChanged", fill)
    search:SetScript("OnEnterPressed", function()
        if #choices == 1 then return choose(choices[1]) end
        addNew()
    end)
    UI:FitDialog(dlg, form)
    UI:DialogButton(dlg, "Add new pug", addNew)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
    fill()
    search:SetFocus()
end

local function signedPugMenu(line, ev, pug)
    local items = { { UI.MemberName(pug.key), nil, title = true },
        { "Edit class, spec and role", function() signPugDialog(ev, pug) end },
        { "Invite to group", function()
            if C_PartyInfo and C_PartyInfo.InviteUnit then C_PartyInfo.InviteUnit(UI.MemberName(pug.key)) end
        end },
        { "Whisper", function()
            if ns.ChatFrame_SendTell then ns.ChatFrame_SendTell(UI.MemberName(pug.key)) end
        end },
        { "Remove from this event", function() add("pug", { op = "unsign", ev = ev.id, m = pug.key }) end } }
    UI:Menu(line, items)
end

local function attendeeMenu(line, ev, marks)
    UI:Menu(line, {
        { "Add attendees", nil, title = true },
        { "Guild members", function()
            UI:PickMembers({ title = "Add attendees: " .. eventTitle(ev), action = "Add",
                exclude = function(m) return marks[m.key] ~= nil end,
                status = function(order)
                    return #order > 0 and (#order .. " picked and marked Present") or nil
                end,
                onPick = function(keys) return addAttendees(ev, keys) end })
        end },
        { "Pug by name", function() pugDialog(ev, marks) end },
    })
end

local function fillEvent(ev)
    panel.shownEvent = ev
    local days = dayOf(ev.at)
    panel.dayEvent:Hide()
    panel.dayAway:Hide()
    panel.title:SetPoint("RIGHT", panel.back, "LEFT", -8, 0)
    local titleTeam = not ev.game and teamName(ev.team)
    panel.title:SetText(titleTeam and (ev.night and (ev.raid or "Raid night") or ev.name) or eventTitle(ev))
    local details = {}
    if titleTeam then
        details[#details + 1] = { titleTeam, "Open", field = "Team",
            onClick = function() UI:ShowTeam(ev.team) end }
    end
    details[#details + 1] = { dayTitle(days), field = "Date" }
    details[#details + 1] = { clockOf(ev.at) .. " to " .. clockOf(ev.at + (ev.len or 180) * 60), field = "Time",
        at = ev.at }
    if ev.cap then details[#details + 1] = { tostring(ev.cap), field = "Spots" } end
    local optional = not ev.game and Ledger:IsOptional(ev.id)
    local mayOpt = not ev.game and not ev.cancelled and Ledger:MayMarkOptional(ev.id)
    if optional or mayOpt then
        details[#details + 1] = { optional and UI.Mid() .. "Optional|r" or "Tracked",
            mayOpt and (optional and "Make tracked" or "Make optional") or nil, field = "Attendance",
            tip = { "Attendance", optional and "No-shows don't count against anyone's attendance"
                or "No-shows count against attendance" },
            onClick = mayOpt and function() add("event.opt", { ev = ev.id, on = not optional or nil }) end or nil }
    end
    local status = {}
    if ev.cancelled then status[#status + 1] = UI.Bad() .. "Cancelled|r" end
    local locked = Ledger:Now() >= ev.at
    if locked and not ev.cancelled then status[#status + 1] = "Signups locked" end
    local open = not ev.cancelled and not locked and UI.OpenNight(ev) and UI.OpenNightState(ev)
    if open then status[#status + 1] = UI.Mid() .. open .. "|r" end
    local held = (Ledger:State().answers[ev.id] or {})[me()]
    if held and held.by and held.by ~= me() and held.ans == "absent" then
        status[#status + 1] = UI.Bad() .. "Marked absent by|r " .. UI.ColoredName(held.by)
    end
    local where = held and held.by == me() and held.seq and ns.Bridge and ns.Bridge:Status({ a = me(), s = held.seq })
    if where == "discord" then
        status[#status + 1] = UI.Good() .. "On Discord|r"
    elseif where == "waiting" then
        status[#status + 1] = UI.Mid() .. "Waiting for Discord|r"
    end

    local runs = Ledger:IsOfficerKey(me()) or (ev.team and Ledger:RunsTeam(ev.team)) or ev.by == me()
    local mine, own = Ledger:AnswerFor(ev)
    local waiting = mine == "reserve" and own and own.ans == "going"
    if waiting then mine = "going" end
    if own and own.away then own = nil end
    local choices = ev.team and { "going", "late", "absent" } or { "going", "notgoing" }
    local evTeam = ev.team and Ledger:State().teams[ev.team]
    local fill = evTeam and Ledger:Fills(ev.id)[me()]
    local outsider = evTeam and not evTeam.members[me()] and not (fill and fill.st == "given")
    for i, b in ipairs(panel.answerButtons) do
        local ans = choices[i]
        if outsider then
            local st = fill and fill.st
            b:SetShown(i == 1 and not ev.cancelled)
            if i == 1 then
                UI.ButtonStyle(b, st == "asked" and "danger" or "primary")
                b:SetText(st == "asked" and "Cancel request" or (st == "declined" and "Request declined")
                    or "Request signup")
                UI.FitButton(b)
                b:SetEnabled(not locked and st ~= "declined")
                b:SetScript("OnClick", function()
                    add("fill", { ev = ev.id, op = st == "asked" and "cancel" or "ask", m = me() })
                end)
            end
        elseif ans and not ev.cancelled then
            b:SetText((ans == "going" and waiting) and ANSWER_TEXT.reserve or ANSWER_TEXT[ans])
            UI.ButtonStyle(b, nil)
            b:SetOn(mine == ans)
            b:SetEnabled(not locked)
            b:SetScript("OnClick", function()
                if mine == ans and own then
                    add("answer", { ev = sourceOf(own, me()) or ev.id, m = me(), ans = "clear" })
                elseif ans == "late" or ans == "absent" then
                    reasonDialog(ev, ans)
                else
                    add("answer", { ev = ev.id, m = me(), ans = ans })
                end
            end)
            b.tip = (mine == ans and own) and ("Clear " .. ANSWER_TEXT[ans]) or nil
            b:SetScript("OnEnter", function(self)
                if not self.tip then return end
                ns.TipOwner(self)
                GameTooltip:SetText(self.tip)
                GameTooltip:Show()
            end)
            b:SetScript("OnLeave", GameTooltip_Hide)
            b:SetWidth(90)
            b:Show()
        else
            b:Hide()
        end
    end
    local over = Ledger:Now() >= ev.at + (ev.len or 180) * 60
    panel.cancelEvent:SetShown(runs and not ev.cancelled and not over and not Ledger:Run(ev.id))
    panel.editEvent:SetShown(runs and not ev.cancelled and not Ledger:Run(ev.id))
    panel.deleteEvent:SetShown(runs and not Ledger:Run(ev.id))

    local run = Ledger:Run(ev.id)
    local mayRun = Ledger:MayRun(ev.id)
    local ended = Ledger:Now() >= ev.at + (ev.len or 180) * 60
    panel.startEvent:SetShown(Ledger:CanStart(ev))
    panel.recordMarks:SetShown(Ledger:CanRecord(ev))
    panel.invite:SetShown(mayRun and run ~= nil and not ended)
    panel.inviteAll:SetShown(mayRun and not ended and not ev.cancelled and (run ~= nil or Ledger:CanStart(ev)))
    panel.editMarks:SetShown(mayRun and run ~= nil and ended)
    panel.confirmMarks:SetShown(mayRun and run ~= nil and ended and not run.done)
    local srTeam = ev.team and Ledger:State().teams[ev.team]
    local sr = srTeam and Ledger:RuleFor(ev.team) == "sr" and srTeam.members[me()] and not run and not locked
    panel.reserve:SetShown(sr and true or false)
    if sr then
        local reserved = #(Ledger:Reserves(ev.id)[me()] or {})
        panel.reserve:SetText("Reserve " .. reserved .. "/" .. (srTeam.srMax or 1))
    end
    panel.editMarks:SetText(editing == ev.id and "Done" or "Edit attendance")
    if run then
        status[#status + 1] = run.late and "Recorded afterwards" or
            ((ended and "Started " or "In progress since ") .. clockOf(run.at))
        if run.done then status[#status + 1] = "Attendance confirmed" end
    end
    for i, text in ipairs(status) do details[#details + 1] = { text, field = i == 1 and "Status" or "" } end
    panel.back:Show()
    placeAnswers()
    placeFoot()

    local keys, seen = {}, {}
    if ev.team then
        local team = Ledger:State().teams[ev.team]
        for key in pairs(team and team.members or {}) do
            keys[#keys + 1] = key
            seen[key] = true
        end
    end
    for key in pairs(Ledger:State().answers[ev.id] or {}) do
        if not seen[key] then keys[#keys + 1] = key end
    end
    local groups = { going = {}, late = {}, absent = {}, notgoing = {}, reserve = {}, bench = {} }
    for _, key in ipairs(keys) do
        local ans, a, src = Ledger:AnswerFor(ev, key)
        if ans and groups[ans] then
            table.insert(groups[ans], { key = key, a = a, src = src })
        end
    end
    local reviews = Ledger:State().reviews[ev.id] or {}
    local lines = {}
    local night = raidLinks(ev)
    local logs = logLine(ev)
    if logs then night[#night + 1] = logs end
    lines[#lines + 1] = { ev.team and "Night" or "Event", heading = true }
    for _, line in ipairs(details) do lines[#lines + 1] = line end
    for _, line in ipairs(night) do lines[#lines + 1] = line end

    local team = ev.team and Ledger:State().teams[ev.team]
    local signed = Ledger:SignedPugs(ev.id)
    if team or not ev.team then
        local count = { tank = 0, healer = 0, melee = 0, ranged = 0, damage = 0 }
        local unknown = 0
        local filled = #signed
        for _, ans in ipairs({ "going", "late" }) do
            for _, item in ipairs(groups[ans]) do
                if not team or team.members[item.key] ~= "bench" then
                    filled = filled + 1
                    local role = UI.MainRole(item.key)
                    if role then count[role] = count[role] + 1 else unknown = unknown + 1 end
                end
            end
        end
        for _, pug in ipairs(signed) do
            if pug.role then count[pug.role] = count[pug.role] + 1 else unknown = unknown + 1 end
        end
        local size = team and team.size or ev.cap or 0
        lines[#lines + 1] = { "Composition", count = filled .. (size > 0 and (" of " .. size) or ""), heading = true }
        local wants = team or {}
        local shown = { "tank", "healer", "melee", "ranged" }
        if count.damage > 0 or (wants.damage or 0) > 0 then shown[#shown + 1] = "damage" end
        for _, role in ipairs(shown) do
            local want = wants[UI.ROLE_FIELD[role]] or 0
            local text = count[role] .. (want > 0 and (" of " .. want) or "")
            local short = not over and not ev.cancelled and want - count[role] or 0
            if short > 0 then text = UI.Bad() .. text .. "|r" end
            lines[#lines + 1] = { text, short > 0 and (UI.Bad() .. short .. " needed|r") or nil,
                field = UI.ROLE_PLURAL[role] }
        end
        if unknown > 0 then lines[#lines + 1] = { tostring(unknown), field = "No role" } end
    end
    local marks = Ledger:Marks(ev.id)
    if marks and over then
        local adding = editing == ev.id and function(line) attendeeMenu(line, ev, marks) end or nil
        local byMark = { present = {}, late = {}, bench = {}, absent = {} }
        for key, m in pairs(marks) do table.insert(byMark[m.mark], { key = key, excused = m.excused }) end
        for _, mark in ipairs({ "present", "late", "bench", "absent" }) do
            local list = byMark[mark]
            if #list > 0 then
                table.sort(list, function(x, y) return UI.MemberName(x.key) < UI.MemberName(y.key) end)
                lines[#lines + 1] = { MARK_TEXT[mark], adding and "+ Add attendees", count = tostring(#list),
                    heading = true, onClick = adding }
                adding = nil
                for _, item in ipairs(list) do
                    local key = item.key
                    lines[#lines + 1] = {
                        UI.RoleIcon((UI.RoleOf(key) or {}).main, 12) .. " " .. UI.ColoredName(key),
                        mark == "absent" and (item.excused and "Excused" or "Not excused") or nil,
                        ans = MARK_DOT[mark], nodot = true, color = { UI.ClassColor(key) }, name = key,
                        onClick = (editing == ev.id) and function(line)
                            markMenu(line, ev, key, mark, item.excused)
                        end or nil,
                    }
                end
            end
        end
        if adding then
            lines[#lines + 1] = { "Nobody marked", "+ Add attendees", heading = true, onClick = adding }
        end
        showLines(lines)
        return
    end
    local nightSet = Ledger:NightSet(ev.id)
    local function roleLine(who)
        return who and UI.ColoredName(who) or "–"
    end
    local function leadership()
        local pool = { team.leader }
        for k in pairs(team.officers) do pool[#pool + 1] = k end
        table.sort(pool, function(a, b) return UI.MemberName(a) < UI.MemberName(b) end)
        return pool
    end
    if team then
        lines[#lines + 1] = { "Roles", heading = true }
        local rl = nightSet.rl or team.leader
        lines[#lines + 1] = { roleLine(rl), runs and "Change" or nil, name = rl,
            field = "Raid leader", onClick = runs and function(line)
                local items = { { "Raid leader", nil, title = true } }
                for _, k in ipairs(leadership()) do
                    items[#items + 1] = { UI.MemberName(k), function()
                        add("night.set", { ev = ev.id, op = "rl", m = k })
                    end, checked = k == rl }
                end
                UI:Menu(line, items)
            end or nil }
        local lm = nightSet.lm or team.lm or team.leader
        lines[#lines + 1] = { roleLine(lm), runs and "Change" or nil, name = lm,
            field = "Loot master", onClick = runs and function(line)
                local items = { { "Loot master", nil, title = true } }
                local seated = {}
                for k, standing in pairs(team.members) do
                    if standing == "active" then seated[#seated + 1] = k end
                end
                table.sort(seated, function(a, b) return UI.MemberName(a) < UI.MemberName(b) end)
                for _, k in ipairs(seated) do
                    items[#items + 1] = { UI.MemberName(k), function()
                        add("night.set", { ev = ev.id, op = "lm", m = k })
                    end, checked = k == lm }
                end
                if IsInRaid and IsInRaid() and UnitIsGroupLeader and UnitIsGroupLeader("player") and SetLootMethod then
                    items[#items + 1] = { "Set master loot", function()
                        SetLootMethod("master", (lm or ""):gsub("%-.*$", ""))
                    end }
                end
                UI:Menu(line, items)
            end or nil }
        local de = nightSet.de
        if de == nil then de = team.de end
        de = de or nil
        lines[#lines + 1] = { roleLine(de), runs and "Change" or nil, name = de,
            field = "Disenchanter", onClick = runs and function(line)
                local items = { { "Disenchanter", nil, title = true } }
                local pool = {}
                for k, standing in pairs(team.members) do
                    if standing == "active" or k == de then pool[#pool + 1] = k end
                end
                table.sort(pool, function(a, b) return UI.MemberName(a) < UI.MemberName(b) end)
                for _, k in ipairs(pool) do
                    items[#items + 1] = { UI.MemberName(k), function()
                        add("night.set", { ev = ev.id, op = "de", m = k })
                    end, checked = k == de }
                end
                if de then
                    items[#items + 1] = { "Nobody", function()
                        add("night.set", { ev = ev.id, op = "unde", m = de })
                    end }
                end
                UI:Menu(line, items)
            end or nil }
    end
    local fills = Ledger:Fills(ev.id)
    if team then
        local asked = {}
        for key, f in pairs(fills) do
            if f.st == "asked" then asked[#asked + 1] = key end
        end
        table.sort(asked)
        if runs and #asked > 0 then
            lines[#lines + 1] = { "Signup requests", count = tostring(#asked), heading = true }
            for _, key in ipairs(asked) do
                lines[#lines + 1] = { UI.ColoredName(key),
                    "Approve or decline", color = { UI.ClassColor(key) }, name = key, onClick = function(line)
                        UI:Menu(line, { { UI.MemberName(key), nil, title = true },
                            { "Approve", function() add("fill", { ev = ev.id, op = "give", m = key }) end },
                            { "Decline", function() add("fill", { ev = ev.id, op = "decline", m = key }) end } })
                    end }
                if fills[key].note then lines[#lines + 1] = { fills[key].note, sub = true } end
            end
        end
    end
    local function absenceItems(items, key, ans, item)
        if ans == "absent" and item.a then
            local review = reviews[key] or Ledger._reviewFor(Ledger:State(), ev.id, key, item.src)
            local reviewEv = item.src or ev.id
            if not (review and review.ok) then
                items[#items + 1] = { "Mark excused", function()
                    add("review", { ev = reviewEv, m = key, ok = true })
                end }
            end
            if not (review and not review.ok) then
                items[#items + 1] = { "Mark not excused", function() add("review", { ev = reviewEv, m = key }) end }
            end
            items[#items + 1] = { "Remove absence", function()
                if item.a.away then
                    add("answer", { ev = ev.id, m = key, ans = "going" })
                else
                    add("answer", { ev = item.src or ev.id, m = key, ans = "clear" })
                end
            end }
        elseif ans ~= "absent" then
            items[#items + 1] = { "Absent, excused", function() reasonDialog(ev, "absent", key, true) end }
            items[#items + 1] = { "Absent, not excused", function() reasonDialog(ev, "absent", key, false) end }
        end
    end
    local function nightMenu(key, ans, item)
        if not runs or not team or over or ev.cancelled then return nil end
        return function(line)
            local items = { { UI.MemberName(key), nil, title = true } }
            absenceItems(items, key, ans, item)
            if locked then
                for _, extra in ipairs(UI.NameItems(key)) do items[#items + 1] = extra end
                if #items > 1 then UI:Menu(line, items) end
                return
            end
            if ans == "bench" and nightSet.bench[key] then
                items[#items + 1] = { "Remove from bench", function()
                    add("night.set", { ev = ev.id, op = "unbench", m = key })
                end }
            elseif ans == "going" or ans == "late" then
                items[#items + 1] = { "Bench for this night", function()
                    add("night.set", { ev = ev.id, op = "bench", m = key })
                end }
            end
            if ans == "reserve" then
                items[#items + 1] = { "Pull in", function() add("night.set", { ev = ev.id, op = "pull", m = key }) end }
            elseif nightSet.pull[key] then
                items[#items + 1] = { "Send back to Standby", function()
                    add("night.set", { ev = ev.id, op = "unpull", m = key })
                end }
            end
            for _, extra in ipairs(UI.NameItems(key)) do items[#items + 1] = extra end
            if #items > 1 then UI:Menu(line, items) end
        end
    end
    for _, ans in ipairs({ "going", "late", "absent", "notgoing", "reserve", "bench" }) do
        local list = groups[ans]
        if #list > 0 then
            table.sort(list, function(x, y) return UI.MemberName(x.key) < UI.MemberName(y.key) end)
            local count = tostring(#list)
            if ans == "going" and runs and team then count = #list .. " of " .. (team.size or 0) end
            lines[#lines + 1] = { ANSWER_TEXT[ans], count = count, heading = true }
            for _, item in ipairs(list) do
                local right
                if ans == "late" and item.a and item.a.eta then right = UI.Clock(item.a.eta) end
                local review = reviews[item.key] or Ledger._reviewFor(Ledger:State(), ev.id, item.key, item.src)
                local pending = (ans == "absent" or ans == "late") and item.a and not review
                if (ans == "absent" or ans == "late") and item.a then
                    right = review and (review.ok and "Excused" or "Not excused") or "Excuse pending"
                end
                local text = UI.RoleIcon((UI.RoleOf(item.key) or {}).main, 12) .. " " .. UI.ColoredName(item.key)
                local subs = {}
                if item.a and item.a.why and (item.key == me() or Ledger:Allowed("reasons", nil, ev.team)) then
                    subs[#subs + 1] = { item.a.why, sub = true }
                end
                local reserves = Ledger:Reserves(ev.id)[item.key]
                if reserves and (item.key == me() or runs or Ledger:State().srSee ~= "lm") then
                    for _, id in ipairs(reserves) do
                        local itemName = (GetItemInfo and GetItemInfo(id)) or ("#" .. id)
                        subs[#subs + 1] = { "Reserve: " .. itemName, sub = true }
                    end
                end
                if ans == "bench" and nightSet.bench[item.key] then right = right or "Tonight" end
                lines[#lines + 1] = { text, right, ans = ans, nodot = true, color = { UI.ClassColor(item.key) },
                    name = item.key,
                    review = (runs and pending) and { ev = item.src or ev.id, key = item.key } or nil,
                    tip = item.a and item.a.by and item.a.by ~= item.key and ans == "absent"
                        and { "Marked absent by " .. UI.MemberName(item.a.by), item.a.why } or nil,
                    onClick = nightMenu(item.key, ans, item) }
                for _, sub in ipairs(subs) do lines[#lines + 1] = sub end
            end
        end
    end
    local signing = runs and not ev.cancelled and not over
    if #signed > 0 or signing then
        lines[#lines + 1] = { "Pugs", signing and "+ Sign up a pug" or nil, count = tostring(#signed),
            heading = true, onClick = signing and function() pickPugDialog(ev) end or nil }
        for _, pug in ipairs(signed) do
            lines[#lines + 1] = { UI.RoleIcon(pug.role, 12) .. " " .. UI.ColoredName(pug.key),
                pug.spec and UI.SpecText(pug.class, pug.spec, 12) or (pug.class and UI.ClassName(pug.class)) or nil,
                nodot = true, color = { UI.ClassColor(pug.key) }, name = pug.key,
                onClick = runs and function(line) signedPugMenu(line, ev, pug) end or nil }
        end
    end
    showLines(lines)
end

local function headArt(raid)
    local banner, region
    if raid and raid ~= "" and ns.Art then banner, region = ns.Art.Banner(raid) end
    local shown = UI.CoverArt(panel.art, banner, region, 0.4)
    panel.artFade:SetShown(shown)
end

local function fillPanel()
    if not view.picked then
        panel:Close()
        return
    end
    if view.event then
        local found
        for _, ev in ipairs(Ledger:Events(view.picked - 1, 3)) do
            if ev.id == view.event then found = ev end
        end
        if found then
            fillEvent(found)
            return headArt(found.raid)
        end
        view.event = nil
    end
    fillDay(view.picked)
    headArt(nil)
end

local function firstShownDay()
    local first = Ledger._days(view.year, view.month, 1)
    return first - UI.WeekColumn(Ledger._weekday(first))
end

local function cellLine(cell, i)
    local line = cell.lines[i]
    if line then return line end
    line = CreateFrame("Button", nil, cell)
    line:SetHeight(LINE_HEIGHT)
    line:SetPoint("TOPLEFT", 4, -HEADER_HEIGHT - (i - 1) * LINE_HEIGHT)
    line:SetPoint("RIGHT", -2, 0)
    line.strip = line:CreateTexture(nil, "BACKGROUND")
    line.strip:SetPoint("TOPLEFT", -2, 0)
    line.strip:SetPoint("BOTTOMRIGHT", 0, 1)
    line.strip:SetColorTexture(0, 0, 0, 0.55)
    line.dot = line:CreateTexture(nil, "ARTWORK")
    line.dot:SetSize(7, 7)
    line.dot:SetPoint("LEFT", 0, 0)
    line.dot:SetTexture(DOT)
    line.text = UI:Text(line, "GameFontHighlightSmall")
    line.text:SetPoint("LEFT", 11, 0)
    line.text:SetPoint("RIGHT")
    line.text:SetWordWrap(false)
    local lit = line:CreateTexture(nil, "HIGHLIGHT")
    lit:SetPoint("TOPLEFT", -2, 0)
    lit:SetPoint("BOTTOMRIGHT")
    lit:SetTexture("Interface\\FriendsFrame\\UI-FriendsFrame-HighlightBar-Blue")
    lit:SetBlendMode("ADD")
    line:SetScript("OnEnter", function(self)
        cell.hover:Hide()
        if not self.ev then return end
        ns.TipOwner(self)
        local ev = self.ev
        local tipTeam = not ev.game and teamName(ev.team)
        GameTooltip:AddLine(tipTeam and (ev.night and (ev.raid or "Raid night") or ev.name) or eventTitle(ev))
        if tipTeam then GameTooltip:AddLine("Team: " .. tipTeam, 1, 1, 1) end
        GameTooltip:AddLine("Day: " .. dayTitle(dayOf(ev.at)), 1, 1, 1)
        GameTooltip:AddLine("Starts: " .. clockOf(ev.at), 1, 1, 1)
        if self.ev.game then
            for _, f in ipairs(gameFacts(self.ev)) do
                GameTooltip:AddLine((f[1] ~= "" and (f[1] .. ": ") or "") .. f[2], 0.7, 0.7, 0.7)
            end
            UI.ZoneTipLines(ev.at)
            GameTooltip:Show()
            return
        end
        local ans = Ledger:AnswerFor(self.ev)
        local open = UI.OpenNight(self.ev) and UI.OpenNightState(self.ev)
        local c = open and UI.Palette().gold or ANSWER_COLOR[ans] or { 0.6, 0.6, 0.6 }
        GameTooltip:AddLine(open or ANSWER_TEXT[ans] or "Not signed up", c[1], c[2], c[3])
        UI.ZoneTipLines(ev.at)
        GameTooltip:Show()
    end)
    line:SetScript("OnLeave", function()
        GameTooltip_Hide()
        cell.hover:SetShown(cell:IsMouseOver())
    end)
    line:SetScript("OnClick", function(self)
        view.picked = cell.days
        view.event = self.ev and not self.ev.game and self.ev.id or nil
        panel:Open()
        refresh()
    end)
    cell.lines[i] = line
    return line
end

local function onCellClick(cell)
    if view.picked == cell.days and not view.event and panel:IsOpen() then
        view.picked = nil
        panel:Close()
    else
        view.picked, view.event = cell.days, nil
        panel:Open()
    end
    refresh()
end

local function buildCell(i)
    local cell = CreateFrame("Button", nil, grid)
    cell.lines = {}
    local bg = cell:CreateTexture(nil, "BACKGROUND", nil, -7)
    bg:SetAllPoints()
    UI.Paint(bg, "card")
    cell.bg = bg
    UI.Parchment(cell, 1, UI.GRAIN)
    cell.art = cell:CreateTexture(nil, "BACKGROUND", nil, -5)
    cell.art:SetPoint("TOPLEFT", 1, -1)
    cell.art:SetPoint("BOTTOMRIGHT", -1, 1)
    cell.art:SetAlpha(0.3)
    cell.art:Hide()
    cell.today = cell:CreateTexture(nil, "BACKGROUND", nil, 1)
    cell.today:SetAllPoints()
    UI.Gradient(cell.today, "VERTICAL", 1, 0.82, 0.3, 0.04, 1, 0.82, 0.3, 0.16)
    for _, e in ipairs({ { "TOPLEFT", "TOPRIGHT", 1, 1, 0.07 }, { "TOPLEFT", "BOTTOMLEFT", 1, 1, 0.05 },
        { "BOTTOMLEFT", "BOTTOMRIGHT", 0, 0, 0.8 }, { "TOPRIGHT", "BOTTOMRIGHT", 0, 0, 0.8 } }) do
        local t = cell:CreateTexture(nil, "BORDER")
        t:SetPoint(e[1])
        t:SetPoint(e[2])
        if e[1]:find("LEFT") and e[2]:find("LEFT") or e[1]:find("RIGHT") and e[2]:find("RIGHT") then
            t:SetWidth(1)
        else
            t:SetHeight(1)
        end
        t:SetColorTexture(e[3], e[3], e[3], e[5])
    end
    cell.hover = cell:CreateTexture(nil, "ARTWORK", nil, -1)
    cell.hover:SetAllPoints()
    cell.hover:SetColorTexture(1, 1, 1, 0.05)
    cell.hover:Hide()
    cell:SetScript("OnEnter", function(self) self.hover:Show() end)
    cell:SetScript("OnLeave", function(self)
        self.hover:Hide()
    end)
    cell.mark = cell:CreateTexture(nil, "BORDER")
    cell.mark:SetAllPoints()
    cell.mark:SetColorTexture(1, 1, 1, 0.12)
    cell.num = UI:Text(cell, "GameFontNormalSmall")
    cell.num:SetPoint("TOPLEFT", 4, -3)
    cell.fair = UI:Text(cell, "GameFontHighlightSmall")
    cell.fair:SetPoint("TOPRIGHT", -4, -3)
    UI.Tint(cell.fair, "faire")
    cell.fairBand = cell:CreateTexture(nil, "ARTWORK")
    cell.fairBand:SetPoint("TOPLEFT", 2, -1)
    cell.fairBand:SetPoint("TOPRIGHT", -2, -1)
    cell.fairBand:SetHeight(2)
    cell.fairBand:SetColorTexture(GAME_COLOR.faire[1], GAME_COLOR.faire[2], GAME_COLOR.faire[3], 0.6)
    cell.awayBand = cell:CreateTexture(nil, "ARTWORK")
    cell.awayBand:SetPoint("BOTTOMLEFT", 2, 2)
    cell.awayBand:SetPoint("BOTTOMRIGHT", -2, 2)
    cell.awayBand:SetHeight(16)
    cell.awayBand:SetColorTexture(0, 0, 0, 0.45)
    cell.away = UI:Text(cell, "GameFontHighlightSmall")
    cell.away:SetPoint("BOTTOMLEFT", 6, 4)
    cell.away:SetPoint("RIGHT", -4, 0)
    cell.away:SetJustifyH("LEFT")
    cell.away:SetWordWrap(false)
    cell.awayHit = CreateFrame("Button", nil, cell)
    cell.awayHit:SetAllPoints(cell.awayBand)
    cell.awayHit:SetScript("OnClick", function() onCellClick(cell) end)
    cell.awayHit:SetScript("OnEnter", function(self)
        cell.hover:Show()
        ns.TipOwner(self)
        GameTooltip:SetText("Away")
        for _, key in ipairs(cell.awayKeys or {}) do GameTooltip:AddLine(UI.MemberName(key), 1, 1, 1) end
        GameTooltip:Show()
    end)
    cell.awayHit:SetScript("OnLeave", function()
        cell.hover:Hide()
        GameTooltip:Hide()
    end)
    cell.awayHit:Hide()
    cell:SetScript("OnClick", onCellClick)
    cells[i] = cell
    page.cells = cells
    return cell
end

local function layoutGrid()
    local w, h = grid:GetWidth(), grid:GetHeight()
    if not w or w <= 0 then return end
    local cw, ch = w / 7, (h - 16) / 6
    for i = 1, 42 do
        local cell = cells[i]
        local col, row = (i - 1) % 7, math.floor((i - 1) / 7)
        cell:ClearAllPoints()
        cell:SetPoint("TOPLEFT", grid, "TOPLEFT", col * cw + 1, -16 - row * ch - 1)
        cell:SetSize(cw - 2, ch - 2)
        cell.maxLines = math.max(1, math.min(MAX_LINES, math.floor((ch - HEADER_HEIGHT - 16) / LINE_HEIGHT)))
    end
end

local function fillGrid()
    local first, today = firstShownDay(), todayDays()
    local events = Ledger:GuildEvents(first, 42)
    local byDay = {}
    for _, ev in ipairs(events) do
        if visible(ev) then
            local d = dayOf(ev.at)
            byDay[d] = byDay[d] or {}
            table.insert(byDay[d], ev)
        end
    end
    for _, ev in ipairs(gameEvents(first, 42)) do
        if visible(ev) then
            local d = dayOf(ev.at)
            byDay[d] = byDay[d] or {}
            table.insert(byDay[d], ev)
            table.sort(byDay[d], function(x, y) return x.at < y.at end)
        end
    end
    for i = 1, 42 do
        local cell = cells[i]
        local days = first + i - 1
        cell.days = days
        local _, m, d = Ledger._civil(days)
        local inMonth = m == view.month
        cell:SetAlpha(days >= today and 1 or 0.6)
        UI.Paint(cell.bg, "card", inMonth and 1 or 0.4)
        cell.mark:SetShown(days == view.picked)
        cell.today:SetShown(days == today)
        cell.num:SetText(days == today and (d .. " Today") or d)
        UI.Tint(cell.num, days == today and "gold" or inMonth and "white" or "dim")
        local fair = ns.GameEvents and ns.GameEvents:FaireOn(days)
        local opening = fair and math.floor(fair.at / Ledger.DAY) == days
        local rowStart = (i - 1) % 7 == 0 or not ns.GameEvents:FaireOn(days - 1)
        cell.fair:SetText((fair and rowStart and not opening) and fair.short or "")
        cell.fairBand:SetShown(fair ~= nil)

        local list = byDay[days] or {}
        local best, bestSize
        for _, ev in ipairs(list) do
            if ev.raid and ev.raid ~= "" and not ev.game and not ev.cancelled then
                local team = ev.team and Ledger:State().teams[ev.team]
                local size = team and team.size or ev.cap or 0
                if not best or size > bestSize then best, bestSize = ev, size end
            end
        end
        local art, region
        if best and ns.Art then art, region = ns.Art.Banner(best.raid) end
        UI.CoverArt(cell.art, art, region, 0.4)
        local room = cell.maxLines or MAX_LINES
        local shown = #list <= room and #list or room - 1
        for j = 1, shown do
            local ev = list[j]
            local line = cellLine(cell, j)
            line.ev = ev
            local title, team = lineTitle(ev)
            line.text:SetText(UI.Hex("dim") .. cellClock(ev.at) .. "|r " .. UI.Hex(ev.game or "white") .. title ..
                "|r" .. (team and (" " .. UI.Hex("dim") .. team .. "|r") or ""))
            line.text:SetAlpha(ev.cancelled and 0.4 or (UI.OpenNight(ev) and 0.7) or 1)
            if ev.game then setDot(line.dot, nil, GAME_COLOR[ev.game]) else setDot(line.dot, (Ledger:AnswerFor(ev))) end
            line.strip:Show()
            line:Show()
        end
        if shown < #list then
            local line = cellLine(cell, shown + 1)
            line.ev = nil
            line.text:SetText((#list - shown) .. " more")
            line.text:SetAlpha(0.7)
            line.dot:SetVertexColor(0, 0, 0, 0)
            line.strip:Hide()
            line:Show()
            shown = shown + 1
        end
        for j = shown + 1, #cell.lines do cell.lines[j]:Hide() end

        local out, names = {}, {}
        for _, a in ipairs(awayOn(days)) do
            if not out[a.key] then out[a.key] = true; names[#names + 1] = a.key end
        end
        local answers = Ledger:State().answers or {}
        for _, ev in ipairs(list) do
            for key, a in pairs(answers[ev.id] or {}) do
                if a.ans == "absent" and not out[key] then out[key] = true; names[#names + 1] = key end
            end
        end
        table.sort(names)
        cell.awayKeys = names
        local who = #names == 1 and UI.MemberName(names[1]) or #names .. " members"
        cell.away:SetText(#names > 0 and (UI.Hex("dim") .. "Away|r " .. who) or "")
        cell.awayBand:SetShown(#names > 0)
        cell.awayHit:SetShown(#names > 0)
    end
end

local function fillToolbar()
    page.month:SetText(UI.MONTHS[view.month] .. " " .. view.year)
    local label = view.team == "mine" and "My teams" or (view.team == "all" and "All teams" or teamName(view.team))
    page.teamButton.text:SetText(label or "All teams")
    page.teamButton.value = view.team
    local pending = pendingCount()
    page.queue:SetShown(Ledger:IsOfficerKey(me()) or pending > 0 or (function()
        for id in pairs(Ledger:State().teams) do
            if Ledger:RunsTeam(id) then return true end
        end
        return false
    end)())
    page.queue:SetText(pending > 0 and (UI.Hex("gold") .. "Absences (" .. pending .. ")|r") or "Absences")
    page.newEvent:SetShown(canCreate())
    page.groupRight:SetShown(page.newEvent:IsShown())
    local last = page.newEvent:IsShown() and page.groupRight or nil
    for _, b in ipairs({ page.queue, page.timeOff, page.reload }) do
        if b ~= page.queue or b:IsShown() then
            b:ClearAllPoints()
            if last then
                b:SetPoint("RIGHT", last, "LEFT", (last == page.groupRight or b == page.reload) and -10 or -4, 0)
            else
                b:SetPoint("RIGHT", -8, 0)
            end
            last = b
        end
    end

    local Bridge = ns.Bridge
    local waiting = Bridge and Bridge:LastSeen() and Ledger:IsOfficerKey(me()) and Bridge:PendingCount() or 0
    page.reload:SetShown(waiting > 0)
    page.reload:SetText("Reload (" .. waiting .. " for Discord)")
end

refresh = function()
    if not page or not page:IsVisible() then return end
    for i = 1, 7 do
        local head = grid["head" .. i]
        if head then head:SetText(UI.WEEKDAYS_SHORT[UI.WeekdayAt(i)]) end
    end
    fillToolbar()
    layoutGrid()
    fillGrid()
    if panel:IsOpen() then fillPanel() end
end

local function step(delta)
    view.month = view.month + delta
    if view.month < 1 then view.month, view.year = 12, view.year - 1 end
    if view.month > 12 then view.month, view.year = 1, view.year + 1 end
    refresh()
end

local function monthPicker(owner)
    local items = {}
    for m, name in ipairs(UI.MONTHS) do
        items[#items + 1] = { name, function()
            view.month = m
            refresh()
        end, checked = m == view.month }
    end
    items[#items + 1] = { "Next year", function() view.year = view.year + 1; refresh() end }
    items[#items + 1] = { "Previous year", function() view.year = view.year - 1; refresh() end }
    UI:Menu(owner, items)
end

local function build(container, toolbar)
    page = container
    Ledger = ns.Ledger
    local y, m = Ledger._civil(todayDays())
    view.year, view.month = y, m
    view.team = ((ns.char and ns.char.calAll) or UI.OnNoTeam()) and "all" or "mine"

    local prev = UI:FlatButton(toolbar, "<", 26, function() step(-1) end)
    prev:SetPoint("LEFT", 8, 0)
    page.month = CreateFrame("Button", nil, toolbar)
    page.month:SetSize(150, 22)
    page.month.label = UI:Text(page.month, "GameFontNormalLarge")
    page.month.label:SetPoint("CENTER")
    UI.Accent(page.month.label)
    function page.month:SetText(t) self.label:SetText(t) end
    page.month:SetScript("OnClick", function(self) monthPicker(self) end)
    page.month:SetPoint("LEFT", prev, "RIGHT", 4, 0)
    local nextB = UI:FlatButton(toolbar, ">", 26, function() step(1) end)
    nextB:SetPoint("LEFT", page.month, "RIGHT", 4, 0)
    local todayB = UI:FlatButton(toolbar, "Today", 60, function()
        view.year, view.month = Ledger._civil(todayDays())
        refresh()
    end)
    todayB:SetPoint("LEFT", nextB, "RIGHT", 4, 0)
    local function divider(point, rel, relPoint, x)
        local host = CreateFrame("Frame", nil, toolbar)
        host:SetSize(2, 18)
        host:SetPoint(point, rel, relPoint, x, 0)
        for i, c in ipairs({ { 0, 0.8 }, { 1, 0.12 } }) do
            local line = host:CreateTexture(nil, "ARTWORK")
            line:SetPoint("TOPLEFT", i - 1, 0)
            line:SetPoint("BOTTOMLEFT", i - 1, 0)
            line:SetWidth(1)
            line:SetColorTexture(c[1], c[1], c[1], c[2])
        end
        return host
    end
    page.groupLeft = divider("LEFT", todayB, "RIGHT", 10)
    page.teamButton = UI:Dropdown(toolbar, 140, function()
        local items = { { "mine", "My teams" }, { "all", "All teams" } }
        for id, team in pairs(Ledger:State().teams) do items[#items + 1] = { id, team.name } end
        return items
    end, function(v)
        view.team = v
        refresh()
    end)
    page.teamButton:SetPoint("LEFT", page.groupLeft, "RIGHT", 10, 0)
    page.zones = UI:ZoneClock(page, toolbar)
    page.zones:SetPoint("LEFT", page.teamButton, "RIGHT", 4, 0)
    local newEvent = UI:Button(toolbar, "New event", 96, function() eventDialog(view.picked or todayDays()) end)
    newEvent:SetPoint("RIGHT", -8, 0)
    page.newEvent = newEvent
    page.queue = UI:FlatButton(toolbar, "Absences", 110, queueDialog)
    page.groupRight = divider("RIGHT", newEvent, "LEFT", -10)
    page.timeOff = UI:FlatButton(toolbar, "Set time off", 100, function() awayDialog(view.picked or todayDays()) end)
    page.reload = UI:Button(toolbar, "Reload", 70, function() ns.ReloadUI() end)
    page.reload:Hide()

    grid = CreateFrame("Frame", nil, page)
    grid:SetPoint("TOPLEFT", 4, -4)
    grid:SetPoint("BOTTOMRIGHT", -4, 4)
    for i, label in ipairs(UI.WEEKDAYS_SHORT) do
        local head = UI:Text(grid, "GameFontNormalSmall", label)
        head:SetJustifyH("CENTER")
        head.col = i
        grid["head" .. i] = head
    end
    for i = 1, 42 do buildCell(i) end
    grid:SetScript("OnSizeChanged", function(self, w)
        for i = 1, 7 do
            local head = self["head" .. i]
            head:ClearAllPoints()
            head:SetPoint("TOPLEFT", (i - 1) * w / 7, -2)
            head:SetWidth(w / 7)
        end
        refresh()
    end)

    panel = UI:CreateDrawer(page, PANEL_WIDTH, { key = "calendar.panel", min = 340, max = 460 })
    local c = panel.content
    UI.NameLinks(c)
    panel.title = UI:Text(c, "GameFontNormalLarge")
    panel.title:SetPoint("TOPLEFT", 0, -2)
    panel.title:SetPoint("RIGHT", -28, 0)
    panel.title:SetWordWrap(false)
    panel.head = panel:CreateTexture(nil, "BACKGROUND", nil, 2)
    panel.head:SetPoint("TOPLEFT", 2, 0)
    panel.head:SetPoint("TOPRIGHT")
    UI.Paint(panel.head, "hd", 0.85)
    panel.art = panel:CreateTexture(nil, "BACKGROUND", nil, 3)
    panel.art:SetAllPoints(panel.head)
    panel.art:SetAlpha(0.7)
    panel.art:Hide()
    panel.artFade = panel:CreateTexture(nil, "BACKGROUND", nil, 4)
    panel.artFade:SetAllPoints(panel.head)
    UI.ArtFade(panel.artFade)
    panel.artFade:Hide()
    panel.headRule = panel:CreateTexture(nil, "BORDER")
    panel.headRule:SetPoint("TOPLEFT", panel.head, "BOTTOMLEFT")
    panel.headRule:SetPoint("TOPRIGHT", panel.head, "BOTTOMRIGHT")
    panel.headRule:SetHeight(1)
    UI.Shade(panel.headRule, "rule")
    panel.back = UI:FlatButton(c, "Back", 48, function()
        view.event = nil
        refresh()
    end)
    panel.back:SetHeight(20)
    panel.back:SetPoint("TOPRIGHT", -30, 0)
    panel.answerButtons = {}
    for i = 1, 3 do
        local b = UI:Button(c, "", 90)
        b:SetPoint("TOPLEFT", panel.title, "BOTTOMLEFT", (i - 1) * 96, -10)
        b:Hide()
        panel.answerButtons[i] = b
    end
    local function current()
        for _, ev in ipairs(Ledger:Events((view.picked or todayDays()) - 1, 3)) do
            if ev.id == view.event then return ev end
        end
    end
    local function named(ev)
        return (ev.night and (ev.raid or "raid night") or ev.name) .. " on " .. dayTitle(dayOf(ev.at))
    end
    panel.cancelEvent = UI:Button(c, "Cancel event", 100, function()
        local ev = panel.shownEvent
        if not ev then return end
        UI:Confirm("Cancel event", "Cancel " .. named(ev)
            .. "?|nIt stays on the calendar marked cancelled, answers kept.", "Cancel event", function()
            if ev.night then
                add("night.change", { id = ev.id, cancel = true })
            else
                add("event.cancel", { id = ev.id })
            end
        end)
    end)
    UI.ButtonStyle(panel.cancelEvent, "primary")
    buttonTip(panel.cancelEvent, "Stays on the calendar marked cancelled, answers kept")
    panel.deleteEvent = UI:Button(c, "Delete event", 100, function()
        local ev = panel.shownEvent
        if not ev then return end
        local evId = ev.id
        local function gone()
            view.event = nil
            refresh()
        end
        local teamId = evId:match("^(.-)@")
        if not teamId then
            UI:Confirm("Delete event", "Delete " .. named(ev)
                .. "?|nIt leaves the calendar for everyone, answers too.", "Delete event", function()
                if add("event.delete", { id = evId }) then gone() end
            end)
            return
        end
        local team = Ledger:State().teams[teamId]
        local start = tonumber(evId:match("@(%d+)$"))
        local _, dayKey = evId:match("^(.-)@(.-)@")
        local yy, mm, dd = tostring(dayKey):match("(%d+)-(%d+)-(%d+)")
        local wd = yy and Ledger._weekday(Ledger._days(tonumber(yy), tonumber(mm), tonumber(dd)))
        local dlg = UI:Dialog("Delete raid night", 360, 120)
        local msg = CreateFrame("Frame", nil, dlg.body)
        msg:SetPoint("TOPLEFT")
        local line = UI:Text(msg, "GameFontHighlight", "Delete " .. named(ev)
            .. "?|nIt leaves the calendar for everyone, answers too.")
        line:SetPoint("TOP", 0, -6)
        line:SetJustifyH("CENTER")
        line:SetSpacing(3)
        msg:SetSize(math.ceil(line:GetStringWidth() or 0), math.ceil(line:GetStringHeight() or 14) + 14)
        UI:DialogButton(dlg, "Delete this night", function()
            UI:CloseDialog()
            if add("night.change", { id = evId, del = true }) then gone() end
        end)
        UI:DialogButton(dlg, "Keep", function() UI:CloseDialog() end)
        if team and wd and Ledger:RunsTeam(teamId) then
            UI:DialogDanger(dlg, "Every week", function()
                UI:Confirm("Delete every week", "Delete this night from " .. team.name
                    .. "'s weekly schedule?|nEvery coming " .. UI.WEEKDAYS[wd] .. " of it leaves the calendar.",
                    "Delete every week", function()
                    local keep = {}
                    for _, n in ipairs(team.nights or {}) do
                        if not (n.wd == wd and n.start == start) then keep[#keep + 1] = n end
                    end
                    if add("team.set", { id = teamId, nights = keep }) then gone() end
                end)
            end)
        end
        UI:FitDialog(dlg, msg)
        msg:SetPoint("TOPRIGHT")
    end)
    buttonTip(panel.deleteEvent, "Removes it for everyone, answers too")
    panel.editEvent = UI:FlatButton(c, "Edit", 70, function()
        for _, ev in ipairs(Ledger:Events((view.picked or todayDays()) - 1, 3)) do
            if ev.id == view.event then return eventDialog(dayOf(ev.at), ev) end
        end
    end)
    panel.startEvent = UI:Button(c, "Start event", 110, function()
        local ev = current()
        if ev and ns.Raid:Start(ev) then refresh() end
    end)
    buttonTip(panel.startEvent, "Notes attendance and records loot for this event, turns the combat log on in "
        .. "the raid and invites those going")
    panel.recordMarks = UI:Button(c, "Record attendance", 140, function()
        local ev = current()
        if not ev or not add("run.start", { ev = ev.id, late = true }) then return end
        local seen = Ledger:LootSeen(ev)
        local n = 0
        for _ in pairs(seen) do n = n + 1 end
        if n > 0 then
            add("run.seen", { ev = ev.id, seen = seen })
            local keys = {}
            for key in pairs(seen) do keys[#keys + 1] = key end
            table.sort(keys)
            if ns.Raid then ns.Raid:NotePugs(ev.id, keys) end
        end
        ns:Print("Attendance recorded. " .. n .. " found in the loot of " .. eventTitle(ev)
            .. ". The rest are marked Absent until changed.")
        editing = ev.id
        refresh()
    end)
    buttonTip(panel.recordMarks, "For a night that was never started: marks Present everyone who rolled, won or "
        .. "recorded loot during it, and opens Edit attendance for the rest")
    panel.invite = UI:Button(c, "Invite Going", 110, function()
        local ev = current()
        if ev then ns.Raid:InviteGoing(ev) end
    end)
    panel.inviteAll = UI:Button(c, "Invite all", 90, function()
        local ev = current()
        if ev then ns.Raid:Invite(ev, true) end
    end)
    buttonTip(panel.inviteAll, "Invites every online member of the team, or of the guild for a guild event, "
        .. "except those who posted Absent")
    panel.editMarks = UI:Button(c, "Edit attendance", 130, function()
        editing = editing ~= view.event and view.event or nil
        refresh()
    end)
    panel.confirmMarks = UI:Button(c, "Confirm attendance", 140, function()
        local ev = current()
        if ev then add("run.done", { ev = ev.id }) end
    end)
    panel.reserve = UI:Button(c, "Reserve", 100, function()
        local ev = current()
        if ev then reserveDialog(ev) end
    end)
    panel.eventOnly = { panel.back, panel.cancelEvent, panel.deleteEvent, panel.editEvent, panel.startEvent,
        panel.recordMarks, panel.invite, panel.inviteAll, panel.editMarks, panel.confirmMarks, panel.reserve }
    for _, b in ipairs(panel.answerButtons) do panel.eventOnly[#panel.eventOnly + 1] = b end
    panel.dayEvent = UI:Button(c, "New event", 96, function() eventDialog(view.picked or todayDays()) end)
    panel.dayAway = UI:Button(c, "Set time off", 96, function() awayDialog(view.picked or todayDays()) end)
    panel.dayEvent:Hide()
    panel.dayAway:Hide()
    panel.footButtons = { panel.dayEvent, panel.dayAway, panel.startEvent, panel.recordMarks, panel.invite,
        panel.inviteAll, panel.editMarks, panel.confirmMarks, panel.reserve }

    panel.scroll = UI:Scroll(c, PANEL_WIDTH - 50)
    panel.scroll:SetPoint("TOPLEFT", c, "TOPLEFT", 0, -34)
    panel.head:SetPoint("BOTTOM", panel.scroll, "TOP", 0, 8)
    panel.scroll:EdgeToEdge(18, 46)
    panel.foot = panel:CreateTexture(nil, "BACKGROUND", nil, 2)
    panel.foot:SetPoint("BOTTOMLEFT", 2, 0)
    panel.foot:SetPoint("BOTTOMRIGHT")
    panel.foot:SetHeight(46)
    UI.Paint(panel.foot, "hd", 0.85)
    panel.footRule = panel:CreateTexture(nil, "BORDER")
    panel.footRule:SetPoint("BOTTOMLEFT", panel.foot, "TOPLEFT")
    panel.footRule:SetPoint("BOTTOMRIGHT", panel.foot, "TOPRIGHT")
    panel.footRule:SetHeight(1)
    UI.Shade(panel.footRule, "rule")
    panel.manageRule = panel:CreateTexture(nil, "BORDER")
    panel.manageRule:SetHeight(1)
    UI.Shade(panel.manageRule, "rule")
    panel.manageRule:Hide()
    panel.list = panel.scroll.content
    c:HookScript("OnSizeChanged", function()
        placeAnswers()
        placeFoot()
    end)

    panel.onClose = function()
        view.picked, view.event = nil, nil
        if grid then fillGrid() end
    end

    page:HookScript("OnShow", refresh)
    ns.RegisterCallback(page, "LEDGER_UPDATED", function()
        forget()
        refresh()
    end)
    ns.RegisterCallback(memo, "ROSTER_UPDATED", forget)
    ns.RegisterCallback(page, "BRIDGE_UPDATED", refresh)
    refresh()
end

function UI:OpenEventId(evId)
    local at = evId and ns.Ledger:EventAt(evId)
    if at then self:OpenEvent({ id = evId, at = at }) end
end

function UI:OpenEvent(ev)
    self:ShowPage("calendar")
    local days = dayOf(ev.at)
    view.year, view.month = Ledger._civil(days)
    view.picked, view.event = days, ev.id
    if panel and not panel:IsOpen() then panel:Open() end
    if refresh and grid then refresh() end
end

UI:RegisterPage({ key = "calendar", label = "Calendar", order = 40, build = build })
