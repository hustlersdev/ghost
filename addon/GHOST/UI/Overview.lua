local ADDON, ns = ...
local ChatFrame_SendTell = ns.ChatFrame_SendTell
local CanEditMOTD = ns.CanEditMOTD
local UI = ns.UI

local LINE_HEIGHT = 28
local LEFT_WIDTH = 400
local RECRUIT_LABEL = 76
local SECTION_PARCHMENT = 0.42
local NOTICE_LEFT, NOTICE_TOP = 6, 6
local UPCOMING = { { "Date", 96 }, { "Time", 92 }, { "Event", 0 }, { "Team", 120 }, { "Status", 96 } }
local ACTIVITY = { { "Date", 58 }, { "Activity", 0 }, { "Team", 120 } }
local EVENT_DAYS = 28
local HALL_HEIGHT, HALL_LOW, HALL_ROOM = 76, 58, 480
local LINK_LABEL, LINK_GAP = 8, 18
local ACTIVITY_DAYS = 30
local ACTIVITY_MAX = 60
local HOVER = "Interface\\FriendsFrame\\UI-FriendsFrame-HighlightBar-Blue"

local page
local refresh

local function Ledger() return ns.Ledger end
local function GuildText() return ns.GuildText end
local function todayDays() return math.floor(Ledger():Now() / Ledger().DAY) end


local function dayText(days)
    local _, m, d = Ledger()._civil(days)
    return UI.WEEKDAYS_SHORT[Ledger()._weekday(days)] .. " " .. d .. " " .. UI.MONTHS[m]:sub(1, 3)
end

local function shortDate(seconds)
    local _, m, d = Ledger()._civil(math.floor(seconds / Ledger().DAY))
    return UI.MONTHS[m]:sub(1, 3) .. " " .. d
end

local function stripe(tex)
    tex:SetColorTexture(1, 1, 1, 0.03)
end

local function shadowBelow(owner, region)
    local caster = CreateFrame("Frame", nil, owner)
    caster:SetAllPoints(owner)
    caster:SetFrameLevel((owner:GetFrameLevel() or 0) + 20)
    caster:EnableMouse(false)
    local cast = caster:CreateTexture(nil, "OVERLAY")
    cast:SetPoint("TOPLEFT", region, "BOTTOMLEFT")
    cast:SetPoint("TOPRIGHT", region, "BOTTOMRIGHT")
    cast:SetHeight(5)
    UI.Gradient(cast, "VERTICAL", 0, 0, 0, 0, 0, 0, 0, 0.3)
    return caster
end

local function section(parent, title, foldKey)
    local s = CreateFrame("Frame", nil, parent)
    UI.Card(s)
    s.bar = UI:SectionBar(s, title, foldKey, function() refresh() end)
    s.bar:SetPoint("TOPLEFT")
    s.bar:SetPoint("TOPRIGHT")
    s.body = CreateFrame("Frame", nil, s)
    s.body:SetPoint("TOPLEFT", s.bar, "BOTTOMLEFT", 0, -4)
    s.body:SetPoint("BOTTOMRIGHT")
    s.shadow = shadowBelow(s.body, s.bar)
    return s
end

local function quiet(s)
    UI.SubBar(s.bar)
    if s.shadow and not s.cols then s.shadow:Hide() end
    return s
end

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

local SCROLL_ROOM = 24

local function widths(cols, total)
    local fixed = 0
    for _, c in ipairs(cols) do fixed = fixed + c[2] end
    local out, x = {}, 6
    for i, c in ipairs(cols) do
        local w = c[2] > 0 and c[2] or math.max(60, total - fixed - 6)
        out[i] = { x, w }
        x = x + w
    end
    return out
end

local function lineButton(list, i, cols)
    list.lines = list.lines or {}
    local line = list.lines[i]
    if line then return line end
    line = CreateFrame("Button", nil, list)
    line:SetHeight(LINE_HEIGHT)
    line:SetPoint("TOPLEFT", 0, -(i - 1) * LINE_HEIGHT)
    line:SetPoint("RIGHT")
    line.stripe = line:CreateTexture(nil, "BACKGROUND")
    line.stripe:SetAllPoints()
    stripe(line.stripe)
    line.stripe:SetShown(i % 2 == 0)
    UI.RowFill(line.stripe)
    line.hover = line:CreateTexture(nil, "HIGHLIGHT")
    line.hover:SetAllPoints()
    UI.RowFill(line.hover)
    line.hover:SetTexture(HOVER)
    line.hover:SetBlendMode("ADD")
    line.cells = {}
    for n in ipairs(cols) do
        local fs = UI:Text(line, "GameFontHighlight")
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
        line.cells[n] = fs
    end
    UI.NameLinks(line)
    line:SetScript("OnEnter", function(self)
        if not self.tip then return end
        ns.TipOwner(self)
        for n, text in ipairs(self.tip) do
            if n == 1 then GameTooltip:SetText(text) else GameTooltip:AddLine(text, 1, 1, 1) end
        end
        GameTooltip:Show()
    end)
    line:SetScript("OnLeave", GameTooltip_Hide)
    list.lines[i] = line
    return line
end

local function placeCells(cells, w)
    for n, fs in ipairs(cells) do
        fs:ClearAllPoints()
        fs:SetPoint("LEFT", w[n][1], 0)
        fs:SetWidth(w[n][2] - 8)
    end
end

local function showList(s, rows, empty)
    local scroll, cols = s.scroll, s.cols
    local list = scroll.content
    local over = #rows * LINE_HEIGHT > (scroll:GetHeight() or 0) + 1
    local pad = over and -SCROLL_ROOM or 0
    local width = math.max(1, (s.body:GetWidth() or 300) + pad)
    list:SetWidth(width)
    local w = widths(cols, width)
    placeCells(s.heads, w)
    for n, seam in ipairs(s.seams or {}) do
        seam:ClearAllPoints()
        seam:SetPoint("TOP", s.head, "TOPLEFT", w[n + 1][1] - 5, 0)
        seam:SetPoint("BOTTOM", s.head, "BOTTOMLEFT", w[n + 1][1] - 5, 0)
    end
    for i, row in ipairs(rows) do
        local line = lineButton(list, i, cols)
        placeCells(line.cells, w)
        for n, fs in ipairs(line.cells) do
            fs:SetText(row.cells[n] or "")
            local c = row.colors and row.colors[n] or (n == 1 and { 0.75, 0.72, 0.66 }) or { 1, 1, 1 }
            fs:SetTextColor(c[1], c[2], c[3])
        end
        line.tip = row.tip
        UI.HoverTint(line.hover, row.name)
        UI.NameRow(line, row.click, row.name, true)
        line:Show()
    end
    for i = #rows + 1, #(list.lines or {}) do list.lines[i]:Hide() end
    scroll.empty:SetShown(#rows == 0)
    scroll.empty:SetText(empty)
    scroll:Fit(#rows * LINE_HEIGHT)
end

local function comingRows()
    local L = Ledger()
    local rows = {}
    local now = L:Now()
    for _, ev in ipairs(L:Events(todayDays(), EVENT_DAYS)) do
        if UI.SeesNight(ev) and not ev.cancelled and ev.at + (ev.len or 180) * 60 > now then
            local at = L:GuildTime(ev.at)
            local days = math.floor(at / L.DAY)
            local team = ev.team and L:State().teams[ev.team]
            local name = ev.night and (ev.raid or "Raid night") or ev.name
            local ans = L:AnswerFor(ev)
            local open = UI.OpenNight(ev) and UI.OpenNightState(ev)
            local state = open or ans and UI.ANSWER_TEXT and UI.ANSWER_TEXT[ans] or "Not signed up"
            local color = ans and UI.ANSWER_COLOR and UI.ANSWER_COLOR[ans] or { 0.6, 0.6, 0.6 }
            if open then color = UI.Palette().gold end
            rows[#rows + 1] = {
                cells = { dayText(days), UI.Clock((at % L.DAY) / 60), name, team and team.name or "Guild-wide",
                    state },
                colors = { [5] = color },
                tip = { name, team and team.name or "Whole guild" },
                click = function() if UI.OpenEvent then UI:OpenEvent(ev) end end,
            }
        end
    end
    return rows
end

local function activityRows()
    local L = Ledger()
    local since = L:Now() - ACTIVITY_DAYS * L.DAY
    local items = {}
    local logged = ns.Roster and ns.Roster.Events and ns.Roster:Events(since)
    for _, e in ipairs(logged or {}) do
        local by = e.by and ((e.kind == "joined" and " on an invite from " or " by ") .. UI.ColoredName(e.by)) or ""
        items[#items + 1] = { at = e.at, key = e.key, what = UI.ColoredName(e.key) .. " " .. e.kind .. by }
    end
    if ns.Roster and not logged then
        for _, m in ipairs(ns.Roster:GetMembers(true)) do
            if m.left and m.leftAt and m.leftAt >= since then
                items[#items + 1] = { at = m.leftAt, what = UI.ColoredName(m.key) .. " left", key = m.key }
            elseif m.joinedAt and m.joinedAt >= since then
                items[#items + 1] = { at = m.joinedAt, what = UI.ColoredName(m.key) .. " joined", key = m.key }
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
            local killed = 0
            for _ in pairs(run.kills or {}) do killed = killed + 1 end
            local raid = killed > 0 and ns.RaidOf and ns.RaidOf(run.kills)
            local bosses = killed == 0 and "" or raid and (killed .. " of " .. #raid.bosses .. " bosses killed")
                or (killed .. (killed == 1 and " boss killed" or " bosses killed"))
            local with = count > 0 and (" with " .. count .. " present") or ""
            if bosses ~= "" then with = with .. (count > 0 and " and " or " with ") .. bosses end
            items[#items + 1] = { at = run.start, team = team and team.name,
                click = ev and function() UI:OpenEvent(ev) end or nil,
                what = (ev and ev.name or "Raid night") .. " held" .. with }
            if not ev and not team then items[#items].what = name .. " held" end
        end
    end
    for _, item in ipairs(ns.Loot and ns.Loot.Recent and ns.Loot:Recent(since) or {}) do items[#items + 1] = item end
    table.sort(items, function(x, y) return x.at > y.at end)
    local rows = {}
    for i = 1, math.min(#items, ACTIVITY_MAX) do
        local item = items[i]
        rows[i] = { cells = { shortDate(item.at), item.what, item.team or "" },
            colors = { [3] = { 0.85, 0.85, 0.85 } }, name = item.key, tip = item.tip,
            click = item.click or (item.key and function() UI:ShowMember(item.key) end) or nil }
    end
    return rows
end

local function textBox(parent, multi)
    local box = CreateFrame("EditBox", nil, parent)
    box:SetFontObject(UI.Font("GameFontHighlight"))
    box:SetAutoFocus(false)
    box:SetMultiLine(true)
    box:SetTextInsets(8, 8, 6, 6)
    box:SetMaxLetters(multi and 500 or 255)
    box:SetScript("OnTextChanged", function(self, user)
        if user then self:SetText(self.orig or "") end
        if self.onText then self:onText() end
    end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    return box
end

local function linkDialog(url, title)
    local where = url:lower():find("discord") and "Paste in a browser or Discord." or "Paste in a browser."
    UI:CopyLink(url, title, "Ctrl+C copies. " .. where)
end

local EN_DASH = "\226\128\147"

local MOTD_LETTERS = 128
local BULLET = "\226\128\162"
local MIDDOT = "\194\183"
local MACRO_BYTES = 255

function UI._motdText(text)
    return (tostring(text or ""):gsub("[\r\n]+", " "):gsub("||", "|"))
end

function UI._motdMacro(text)
    local line = "/gmotd " .. UI._motdText(text)
    if #line > MACRO_BYTES then line = (line:sub(1, MACRO_BYTES):gsub("[\192-\255][\128-\191]*$", "")) end
    return line
end

local motdSecure
local function motdLetGo()
    if not motdSecure or InCombatLockdown() then return end
    motdSecure:Hide()
    motdSecure:ClearAllPoints()
end

local function motdTip(anchor, text)
    ns.TipOwner(anchor)
    GameTooltip:SetText(text, 1, 1, 1, 1, true)
    GameTooltip:Show()
end

local function motdDialog()
    local dlg = UI:Dialog("Message of the day", 460, 150)
    local form = UI:Panel(dlg.body, "Message", 432)
    form:SetPoint("TOPLEFT")
    local holder = CreateFrame("Frame")
    form:AddFrame(holder, 70)
    local well = UI.Field(CreateFrame("Frame", nil, holder))
    well:SetPoint("TOPLEFT", 9, -9)
    well:SetPoint("BOTTOMRIGHT", -9, 0)
    well:EnableMouse(true)
    local box = CreateFrame("EditBox", nil, well)
    box:SetPoint("TOPLEFT")
    box:SetPoint("BOTTOMRIGHT")
    box:SetWidth(412)
    box:SetMultiLine(true)
    box:SetAutoFocus(false)
    box:SetFontObject(UI.Font("ChatFontNormal"))
    box:SetTextInsets(6, 6, 5, 5)
    box:SetScript("OnEscapePressed", box.ClearFocus)
    box:SetScript("OnEnterPressed", box.ClearFocus)
    box:HookScript("OnEditFocusGained", function() well.ghostField.line:SetColorTexture(1, 0.82, 0, 1) end)
    box:HookScript("OnEditFocusLost", function() well.ghostField.line:SetColorTexture(0.45, 0.36, 0.16, 1) end)
    box:SetScript("OnTextChanged", function(self, user)
        local text = self:GetText() or ""
        if user and text:find("[\r\n]") then self:SetText((text:gsub("[\r\n]+$", ""):gsub("[\r\n]+", " "))) end
    end)
    well:SetScript("OnMouseDown", function() box:SetFocus() end)
    local function rule(example, text) return UI.Hex("gold") .. example .. "|r   " .. text end
    local info = UI:InfoIcon(form, "How the Overview lays out the message", {
        " ",
        rule("||   " .. BULLET .. "   " .. MIDDOT, "start a new row"),
        " ",
        rule("Loot: soft reserve", "a short label (up to 3 words) gets its own column"),
        " ",
        rule("Raids:", "a part that ends in a colon becomes a heading"),
        " ",
        rule("discord.gg/abc", "a link alone shows its site name and a Copy button"),
        " ",
        rule("Sat 6:00p-9:00p Server", "days and times stand out"),
        " ",
        UI.Hex("muted") .. "Original on the bar shows the exact text as the game holds it.|r",
    })
    info:SetPoint("LEFT", form.title, "RIGHT", 6, 0)
    box:SetMaxLetters(MOTD_LETTERS)
    box:SetText(ns.GetGuildMOTD() or "")
    UI.Hint(box, "For example raid times or a Discord link")
    box.hint:ClearAllPoints()
    box.hint:SetPoint("TOPLEFT", 6, -5)
    box.hint:SetPoint("RIGHT", -6, 0)
    local count = UI:Text(form, "GameFontHighlightSmall")
    count:SetPoint("RIGHT", form.head, "RIGHT", -8, 0)
    local line = CreateFrame("Frame")
    form:AddFrame(line, 24)
    UI:Text(line, "GameFontDisableSmall", "Save sets it through the game's /gmotd command"):SetPoint("LEFT", 9, 0)
    UI:FitDialog(dlg, form)
    local save
    local function cover(self)
        if InCombatLockdown() then return motdTip(self, "The message can change once combat ends") end
        if not motdSecure then
            motdSecure = CreateFrame("Button", nil, UIParent, "SecureActionButtonTemplate")
            motdSecure:RegisterForClicks("LeftButtonUp", "LeftButtonDown")
            motdSecure:SetAttribute("useOnKeyDown", false)
            motdSecure:SetAttribute("type", "macro")
            motdSecure:SetScript("OnLeave", function()
                GameTooltip:Hide()
                motdLetGo()
            end)
            motdSecure:SetScript("PostClick", function(_, _, down)
                if down then return end
                GameTooltip:Hide()
                motdLetGo()
                UI:CloseDialog()
                if C_Timer then C_Timer.After(1, function() refresh() end) end
            end)
        end
        motdSecure:SetAttribute("macrotext", UI._motdMacro(box:GetText()))
        motdSecure:SetFrameStrata("FULLSCREEN_DIALOG")
        motdSecure:SetFrameLevel(100)
        local left, bottom, width, height = self:GetRect()
        if not left then return end
        local scale = self:GetEffectiveScale() / motdSecure:GetEffectiveScale()
        motdSecure:ClearAllPoints()
        motdSecure:SetSize(width * scale, height * scale)
        motdSecure:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", left * scale, bottom * scale)
        motdSecure:Show()
        motdTip(motdSecure, "Set the guild's message of the day")
    end
    save = UI:DialogButton(dlg, "Save", function()
        ns:Print("Save missed the click. Move the mouse off it and back on, then click again.")
    end)
    save:SetScript("OnEnter", function(self)
        local ok = pcall(cover, self)
        if not ok then ns:Print("Save could not get ready. Close the window and try again.") end
    end)
    save:SetScript("OnLeave", GameTooltip_Hide)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
    local function update()
        local text = box:GetText() or ""
        local letters = select(2, UI._motdText(text):gsub("[^\128-\191]", ""))
        count:SetText((letters > MOTD_LETTERS and UI.Bad() .. letters .. "|r" or letters) .. " / " .. MOTD_LETTERS)
        if motdSecure and motdSecure:IsShown() and not InCombatLockdown() then
            motdSecure:SetAttribute("macrotext", UI._motdMacro(text))
        end
    end
    box:HookScript("OnTextChanged", update)
    dlg.body:HookScript("OnHide", motdLetGo)
    update()
    box:SetFocus()
    box:HighlightText()
    return box, save
end
UI._motdDialog = motdDialog

local function rawShown(key)
    ns.char = ns.char or {}
    return type(ns.char.guildTextRaw) == "table" and ns.char.guildTextRaw[key] == true
end

local function textRow(holder, i, medium)
    holder.rows = holder.rows or {}
    local r = holder.rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, holder)
    r.label = UI:Text(r, "GameFontHighlight")
    r.label:SetWordWrap(false)
    UI.Tint(r.label, "dim")
    r.value = UI:Text(r, medium and "GameFontHighlightMedium" or "GameFontHighlight")
    r.value:SetJustifyV("TOP")
    r.value:SetWordWrap(true)
    if medium then r.value:SetTextColor(page.motd.box:GetTextColor()) else UI.Tint(r.value, "body") end
    r.head = UI:Text(r, "GameFontNormal")
    UI.Accent(r.head)
    r.copy = UI:FlatButton(r, "Copy", 50, function() if r.url then linkDialog(r.url) end end)
    r.copy:SetHeight(18)
    r.copy:SetPoint("TOPRIGHT", -4, -1)
    UI:ApplyFonts(r)
    holder.rows[i] = r
    return r
end

local function layoutRows(holder, rows, width, medium)
    local labelW = 0
    for i, row in ipairs(rows) do
        local r = textRow(holder, i, medium)
        r.label:SetText(row.label and row.label:gsub("|", "||") or "")
        if row.label then labelW = math.max(labelW, r.label:GetStringWidth() or 0) end
    end
    labelW = math.min(math.ceil(labelW), math.floor(width * 0.35))
    local mark = medium and UI.Hex("white") or UI.Hex("gold")
    local y = 0
    for i, row in ipairs(rows) do
        local r = holder.rows[i]
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -y)
        r:SetWidth(width)
        r.url = row.link
        r.copy:SetShown(row.link ~= nil)
        r.head:SetShown(row.heading ~= nil)
        r.label:SetShown(row.label ~= nil)
        r.value:SetShown(row.text ~= nil)
        local h = 8
        if row.heading then
            r.head:ClearAllPoints()
            r.head:SetPoint("TOPLEFT", 8, i > 1 and -6 or -3)
            r.head:SetWidth(width - 16)
            r.head:SetText((row.heading:gsub("|", "||")))
            h = (r.head:GetStringHeight() or 14) + (i > 1 and 9 or 6)
        elseif row.text then
            local x = 8
            if (row.label or row.cont) and labelW > 0 then x = 18 + labelW end
            local text = GuildText().Mark(row.text, mark, "|r")
            if row.bullet then text = EN_DASH .. " " .. text end
            r.label:ClearAllPoints()
            r.label:SetPoint("TOPLEFT", 8, medium and -4 or -3)
            r.label:SetWidth(labelW)
            r.value:ClearAllPoints()
            r.value:SetPoint("TOPLEFT", x, -3)
            r.value:SetWidth(math.max(40, width - x - (row.link and 62 or 8)))
            r.value:SetText(text)
            h = math.max(row.link and 20 or 0, (r.value:GetStringHeight() or 14) + 6)
        end
        r:SetHeight(h)
        r:Show()
        y = y + h
    end
    for i = #rows + 1, #(holder.rows or {}) do holder.rows[i]:Hide() end
    return y
end

local function rawToggle(s, key)
    local seg
    seg = UI:Segment(s.bar, 140, { { "fmt", "Formatted" }, { "raw", "Original" } }, function(v)
        ns.char.guildTextRaw = type(ns.char.guildTextRaw) == "table" and ns.char.guildTextRaw or {}
        ns.char.guildTextRaw[key] = v == "raw" or nil
        refresh()
    end)
    seg.well:Hide()
    seg.pad, seg.gap = 0, 0
    seg:SetHeight(18)
    for _, b in ipairs(seg.buttons) do
        UI.Quiet(b, true)
        b:SetHeight(18)
    end
    seg:Place()
    seg:SetPoint("RIGHT", -3, 0)
    seg.buttons[2]:HookScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:SetText("Original text")
        GameTooltip:AddLine("The text as the game holds it", 1, 1, 1)
        GameTooltip:AddLine("Select and copy from here", 1, 1, 1)
        GameTooltip:Show()
    end)
    seg.buttons[2]:HookScript("OnLeave", GameTooltip_Hide)
    function seg:SetOn(raw) self:SetSelected(raw and "raw" or "fmt") end
    return seg
end

local function fillTexts()
    local motd = ns.GetGuildMOTD() or ""
    local info = ns.GetGuildInfoText() or ""
    local m = page.motd
    m.text, m.parsed = motd, GuildText().Parse(motd)
    m.box.orig = motd
    m.box:SetText(motd)
    m.empty:SetShown(motd == "")
    m.empty:SetText("No announcement right now")
    local i = page.info
    i.text, i.parsed = info, GuildText().Parse(info)
    i.box.orig = info
    i.box:SetText(info)
    i.empty:SetShown(info == "")
    i.empty:SetText("None")
    local state = ns.Ledger:State()
    local invite, pug = state.discordInvite, state.pugInvite
    local setter = not invite and ns.Ledger:IsOfficerKey(ns:PlayerKey())
    local inMotd = false
    if invite and invite.url then
        local core = invite.url:lower():gsub("^https?://", ""):gsub("^www%.", "")
        inMotd = motd:lower():find(core, 1, true) ~= nil
    end
    local main = page.discord.main
    main.url = invite and invite.url
    main.link:SetText(invite and invite.url or "No invite link yet")
    if invite then main.link:SetTextColor(1, 1, 1) else main.link:SetTextColor(0.5, 0.5, 0.5) end
    main.copy:SetShown(not setter)
    main.set:SetShown(setter)
    main:SetShown((invite ~= nil and not inMotd) or (setter and not pug))
    local p = page.discord.pug
    p.url = pug and pug.url
    p.link:SetText(pug and pug.url or "")
    p:SetShown(pug ~= nil)
    main.label:SetText(p:IsShown() and "Guild" or "")
    p.label:SetText(main:IsShown() and "Pug raids" or "")
    page.discord.rowCount = (main:IsShown() and 1 or 0) + (p:IsShown() and 1 or 0)
    page.discord:SetShown(page.discord.rowCount > 0)
    page.heading:SetShown(page.discord.rowCount == 0)
end

local function fullWidth(fs)
    return fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth() or 0
end

local function placeLinks()
    local d = page.discord
    if not d:IsShown() then return end
    local room = (page.toolbar:GetWidth() or 0) - 20 - (page.finish:IsShown() and 240 or 0)
    local used = (d.title:GetStringWidth() or 0) + LINK_GAP
    local open = {}
    for _, row in ipairs({ d.main, d.pug }) do
        if row:IsShown() then
            open[#open + 1] = row
            local label = row.label:GetStringWidth() or 0
            row.lead = label > 0 and math.ceil(label) + LINK_LABEL or 0
            row.tail = LINK_LABEL + (row.set and row.set:IsShown() and row.set or row.copy):GetWidth()
            used = used + row.lead + row.tail + LINK_GAP
        end
    end
    local most = math.max(60, (room - used) / #open)
    local x = math.ceil(d.title:GetStringWidth() or 0) + LINK_GAP
    for _, row in ipairs(open) do
        local w = math.min(most, math.ceil(fullWidth(row.link)) + 2)
        row.link:ClearAllPoints()
        row.link:SetPoint("LEFT", row.lead, 0)
        row.link:SetWidth(w)
        row:ClearAllPoints()
        row:SetPoint("LEFT", d, "LEFT", x, 0)
        row:SetWidth(row.lead + w + row.tail)
        x = x + row.lead + w + row.tail + LINK_GAP
    end
end

local function nextRaid()
    local L = Ledger()
    local now = L:Now()
    for _, ev in ipairs(L:Events(todayDays(), EVENT_DAYS)) do
        if UI.SeesNight(ev) and not ev.cancelled and ev.at > now then return ev end
    end
end

local function untilText(days)
    local left = days - todayDays()
    return left <= 0 and "Today" or left == 1 and "Tomorrow" or "In " .. left .. " days"
end

local function fillHall(members, online)
    local hall, L = page.hall, Ledger()
    local tall = (page:GetHeight() or 0) >= HALL_ROOM
    local height = tall and HALL_HEIGHT or HALL_LOW
    hall:SetHeight(height)
    hall.crest:SetSize(height - 16, height - 16)
    hall.emblem:SetSize((height - 20) * 0.86, (height - 20) * 0.86)
    local crest = UI.GuildEmblem(hall.emblem)
    if crest and not UI.GuildBackFill(hall.cloth, hall.emblem) then UI.Shade(hall.cloth, "cloth") end
    hall.crest:SetShown(crest)
    hall.name:ClearAllPoints()
    hall.name:SetPoint("LEFT", crest and height or 14, 10)
    hall.name:SetPoint("RIGHT", hall.next, "LEFT", -12, 10)
    local guild = GetGuildInfo and GetGuildInfo("player")
    hall.name:SetText(guild and guild ~= "" and guild or "Guild")
    hall.online:SetText(online .. " online")
    hall.members:SetText(UI.Hex("dim") .. members .. (members == 1 and " member" or " members") .. "|r")

    local ev = nextRaid()
    local up = hall.next
    up.ev = ev
    up.label:SetPoint("BOTTOMLEFT", up.name, "TOPLEFT", 0, tall and 4 or 1)
    up.day:SetPoint("TOPLEFT", up.name, "BOTTOMLEFT", 0, tall and -4 or -1)
    local art, region
    if ev and ev.raid and ev.raid ~= "" and ns.Art then art, region = ns.Art.Banner(ev.raid) end
    local painted = UI.CoverArt(up.art, art, region, 0.4)
    up.fade:SetShown(painted)
    up.day:SetText("")
    up.time:SetText("")
    up.team:SetText("")
    up.status:SetText("")
    if not ev then
        up.label:SetText("Next raid")
        up.name:SetText("No raid planned")
        up.day:SetText(UI.Hex("dim") .. "Open the Calendar|r")
        return
    end
    local at = L:GuildTime(ev.at)
    local days = math.floor(at / L.DAY)
    local team = ev.team and L:State().teams[ev.team]
    up.label:SetText("Next raid  " .. UI.Hex("gold") .. untilText(days) .. "|r")
    up.name:SetText(ev.night and (ev.raid or "Raid night") or ev.name or "Raid night")
    up.day:SetText(dayText(days))
    up.time:SetText(UI.Clock((at % L.DAY) / 60) .. " " .. L:ZoneTag())
    up.team:SetText(team and team.name or "")
    local ans = L:AnswerFor(ev)
    local color = ans and UI.ANSWER_COLOR and UI.ANSWER_COLOR[ans]
    up.status:SetText(ans and UI.ANSWER_TEXT and UI.ANSWER_TEXT[ans] or "")
    if color then up.status:SetTextColor(unpack(color)) end
end

refresh = function()
    if not page or not page:IsVisible() then return end
    local inGuild = IsInGuild()
    page.left:SetShown(inGuild)
    page.right:SetShown(inGuild)
    page.outside:SetShown(not inGuild)
    page.hall:SetShown(inGuild)
    if not inGuild then
        page.discord:Hide()
        page.heading:Show()
        page.fillOutside()
        return
    end

    fillTexts()
    local members, online = 0, 0
    for _, m in ipairs(ns.Roster and ns.Roster:GetMembers() or {}) do
        members = members + 1
        if m.online then online = online + 1 end
    end
    fillHall(members, online)
    page.coming.heads[2]:SetText("Time " .. UI.Hex("dim") .. Ledger():ZoneTag() .. "|r")
    local skipped = ns.char and ns.char.setup == "skipped"
    page.finish:SetShown(skipped)
    page.finishText:SetShown(skipped)
    placeLinks()
    local m = page.motd
    local motdRaw = rawShown("motd")
    m.box:SetShown(motdRaw)
    m.rows:SetShown(not motdRaw)
    m.toggle:SetShown(m.text ~= "")
    m.toggle:SetOn(motdRaw)
    local editable = CanEditMOTD and CanEditMOTD() and true or false
    m.edit:SetShown(editable)
    m.toggle:ClearAllPoints()
    if editable then m.toggle:SetPoint("RIGHT", m.edit, "LEFT", -2, 0) else m.toggle:SetPoint("RIGHT", -3, 0) end
    local motdHeight
    if motdRaw then
        local measure = m.measure
        local font, size, flags = m.box:GetFont()
        if font then measure:SetFont(font, size, flags) end
        measure:SetWidth(math.max(60, (page.left:GetWidth() or 300) - 16 - NOTICE_LEFT))
        measure:SetText(m.box:GetText() or "")
        motdHeight = math.max(28, math.min(260, (measure:GetStringHeight() or 16) + 12 + 2 * NOTICE_TOP))
        m.box:SetHeight(motdHeight)
    else
        local width = math.max(60, (page.left:GetWidth() or 300) - NOTICE_LEFT)
        m.rows:SetWidth(width)
        motdHeight = math.max(28, math.min(260, layoutRows(m.rows, m.parsed, width, true) + 2 * NOTICE_TOP))
        m.rows:SetHeight(motdHeight)
    end
    local recLines = UI.RecruitingLines(true)
    local recWidth = math.max(120, page.left:GetWidth() or LEFT_WIDTH)
    local groups = {}
    for _, l in ipairs(recLines) do
        if (l[1] or "") ~= "" or #groups == 0 then
            groups[#groups + 1] = { label = l[1] or "", values = {} }
        end
        if (l[2] or "") ~= "" then table.insert(groups[#groups].values, l[2]) end
    end
    local recY = 0
    for i, g in ipairs(groups) do
        local row = page.recruit.rows[i]
        if not row then
            row = CreateFrame("Frame", nil, page.recruit.body)
            row.stripe = row:CreateTexture(nil, "BACKGROUND")
            row.stripe:SetAllPoints()
            stripe(row.stripe)
            row.stripe:SetShown(i % 2 == 0)
            row.left = UI:Text(row, "GameFontHighlight")
            row.left:SetPoint("TOPLEFT", 8, -6)
            row.left:SetWidth(RECRUIT_LABEL)
            row.left:SetJustifyH("LEFT")
            row.vals = {}
            page.recruit.rows[i] = row
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -recY)
        row:SetPoint("RIGHT")
        row.left:SetText(g.label)
        local room = recWidth - RECRUIT_LABEL - 22
        local colW = 0
        for j, text in ipairs(g.values) do
            local fs = row.vals[j]
            if not fs then
                fs = UI:Text(row, "GameFontHighlight")
                fs:SetJustifyH("LEFT")
                fs:SetWordWrap(false)
                row.vals[j] = fs
            end
            fs:SetWidth(0)
            fs:SetText(text)
            local w = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth() or 0
            colW = math.max(colW, math.ceil(w) + 16)
        end
        colW = math.min(colW, room)
        local cols = math.max(1, math.floor(room / math.max(colW, 1)))
        for j, fs in ipairs(row.vals) do
            local text = g.values[j]
            fs:SetShown(text ~= nil)
            if text then
                local c, r = (j - 1) % cols, math.floor((j - 1) / cols)
                fs:ClearAllPoints()
                fs:SetPoint("TOPLEFT", 8 + RECRUIT_LABEL + 6 + c * colW, -6 - r * 22)
                fs:SetWidth(colW - 8)
            end
        end
        local lines = math.max(1, math.ceil(#g.values / cols))
        local h = math.max(24, lines * 22 + 6)
        row:SetHeight(h)
        row:Show()
        recY = recY + h
    end
    recLines = groups
    for i = #recLines + 1, #page.recruit.rows do page.recruit.rows[i]:Hide() end
    page.recruit.bar.right:SetText(UI.RecruitingStatus())
    local officer = ns.Ledger:IsOfficerKey(ns:PlayerKey())
    page.recruit.edit:SetShown(officer)
    page.recruit.bar.right:ClearAllPoints()
    if officer then
        page.recruit.bar.right:SetPoint("RIGHT", page.recruit.edit, "LEFT", -4, 0)
    else
        page.recruit.bar.right:SetPoint("RIGHT", -8, 0)
    end
    local recruitHeight = recY + 4
    local left = { page.motd, page.info, page.recruit }
    stack(page.left, left, { [page.motd] = motdHeight, [page.recruit] = recruitHeight })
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

    local coming = comingRows()
    page.coming.bar.right:SetText(#coming > 0 and tostring(#coming) or "")
    showList(page.coming, coming, "Nothing planned in the next four weeks")
    showList(page.activity, activityRows(), "Joins, raids and loot show here")
    local info = page.info
    local infoRaw = rawShown("info")
    info.box:SetShown(infoRaw)
    info.rows:SetShown(not infoRaw)
    info.toggle:SetShown(info.text ~= "")
    info.toggle:SetOn(infoRaw)
    local room = info.scroll:GetHeight() or 0
    local full = info.body:GetWidth() or 300
    local needed, over
    if infoRaw then
        needed = info.needed or 0
        over = needed > room + 1
        info.box:SetWidth(math.max(1, full - (over and 24 or 0)))
        info.box:SetHeight(math.max(room, needed))
    else
        needed = layoutRows(info.rows, info.parsed, full, false)
        over = needed > room + 1
        if over then needed = layoutRows(info.rows, info.parsed, full - 24, false) end
        info.rows:SetWidth(math.max(1, full - (over and 24 or 0)))
        info.rows:SetHeight(math.max(room, needed))
    end
    info.scroll:SetPoint("BOTTOMRIGHT", over and -24 or 0, 0)
    info.scroll:Fit(math.max(room, needed))
end

local function scrollSection(s, cols)
    s.scroll = UI:Scroll(s.body, 300)
    s.scroll:SetPoint("TOPLEFT", 0, cols and -28 or 0)
    s.scroll:SetPoint("BOTTOMRIGHT", -SCROLL_ROOM, 0)
    if cols then
        s.body:SetPoint("TOPLEFT", s.bar, "BOTTOMLEFT", 0, 0)
        s.scroll:SetPoint("BOTTOMRIGHT")
        UI.UnderBar(s.scroll, SCROLL_ROOM)
        s.cols = cols
        s.head = CreateFrame("Frame", nil, s.body)
        s.head:SetPoint("TOPLEFT")
        s.head:SetPoint("RIGHT")
        s.head:SetHeight(26)
        local bg = s.head:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        UI.Paint(bg, "th")
        local lip = s.head:CreateTexture(nil, "BORDER")
        lip:SetPoint("TOPLEFT")
        lip:SetPoint("TOPRIGHT")
        lip:SetHeight(1)
        lip:SetColorTexture(1, 1, 1, 0.07)
        local rule = s.head:CreateTexture(nil, "BORDER")
        rule:SetPoint("BOTTOMLEFT")
        rule:SetPoint("BOTTOMRIGHT")
        rule:SetHeight(1)
        rule:SetColorTexture(0, 0, 0, 1)
        s.shadow:Hide()
        s.shadow = shadowBelow(s.body, s.head)
        s.heads, s.seams = {}, {}
        for n, c in ipairs(cols) do
            s.heads[n] = UI:Text(s.head, "GameFontHighlight", c[1])
            s.heads[n]:SetJustifyH("LEFT")
            if n < #cols then
                local seam = s.head:CreateTexture(nil, "BORDER")
                seam:SetWidth(1)
                seam:SetColorTexture(0, 0, 0, 1)
                s.seams[n] = seam
            end
        end
    end
    s.scroll.empty = UI:Text(s.body, "GameFontDisable")
    s.scroll.empty:SetPoint("TOPLEFT", 6, -4)
end

local function buildHall()
    local hall = CreateFrame("Frame", nil, page)
    page.hall = hall
    hall:SetPoint("TOPLEFT", 6, -6)
    hall:SetPoint("TOPRIGHT", -6, -6)
    hall:SetHeight(HALL_HEIGHT)
    UI.Card(hall)
    UI.Parchment(hall, SECTION_PARCHMENT)
    local warm = hall:CreateTexture(nil, "BORDER", nil, -1)
    warm:SetAllPoints()
    UI.Warm(warm, 0.35, 0)
    local rule = hall:CreateTexture(nil, "ARTWORK")
    rule:SetPoint("BOTTOMLEFT", 1, 1)
    rule:SetPoint("BOTTOMRIGHT", -1, 1)
    rule:SetHeight(1)
    UI.Shade(rule, "rule")

    hall.crest = CreateFrame("Frame", nil, hall)
    hall.crest:SetPoint("LEFT", 8, 0)
    local trim = hall.crest:CreateTexture(nil, "BORDER")
    trim:SetAllPoints()
    UI.Shade(trim, "trim")
    local gap = hall.crest:CreateTexture(nil, "BORDER", nil, 1)
    gap:SetPoint("TOPLEFT", 1, -1)
    gap:SetPoint("BOTTOMRIGHT", -1, 1)
    UI.Shade(gap, "seam")
    hall.cloth = hall.crest:CreateTexture(nil, "BORDER", nil, 2)
    hall.cloth:SetPoint("TOPLEFT", 2, -2)
    hall.cloth:SetPoint("BOTTOMRIGHT", -2, 2)
    hall.emblem = hall.crest:CreateTexture(nil, "ARTWORK")
    hall.emblem:SetPoint("CENTER")

    local up = CreateFrame("Button", nil, hall)
    hall.next = up
    up:SetPoint("TOPLEFT", hall, "TOPLEFT", LEFT_WIDTH + 10, -1)
    up:SetPoint("BOTTOMRIGHT", -1, 2)
    up.art = up:CreateTexture(nil, "BACKGROUND", nil, 2)
    up.art:SetAllPoints()
    up.art:SetAlpha(0.8)
    up.art:Hide()
    up.fade = up:CreateTexture(nil, "BACKGROUND", nil, 3)
    up.fade:SetAllPoints()
    UI.ArtFade(up.fade)
    up.fade:Hide()
    local edge = up:CreateTexture(nil, "BORDER")
    edge:SetPoint("TOPLEFT")
    edge:SetPoint("BOTTOMLEFT")
    edge:SetWidth(1)
    UI.Shade(edge, "seam")
    local lit = up:CreateTexture(nil, "HIGHLIGHT")
    lit:SetAllPoints()
    UI.Shade(lit, "lit")
    up:SetScript("OnClick", function(self)
        if self.ev then UI:OpenEvent(self.ev) else UI:ShowPage("calendar") end
    end)

    hall.name = UI:Text(hall, "GameFontNormalTitle")
    hall.name:SetJustifyH("LEFT")
    hall.name:SetWordWrap(false)
    hall.online = UI:Text(hall, "GameFontHighlight")
    hall.online:SetPoint("TOPLEFT", hall.name, "BOTTOMLEFT", 0, -4)
    hall.members = UI:Text(hall, "GameFontHighlight")
    hall.members:SetPoint("LEFT", hall.online, "RIGHT", 16, 0)

    up.name = UI:Text(up, "GameFontHighlightLarge")
    up.name:SetPoint("LEFT", 14, 0)
    up.name:SetPoint("RIGHT", -110, 0)
    up.name:SetJustifyH("LEFT")
    up.name:SetWordWrap(false)
    up.label = UI:Text(up, "GameFontHighlightSmall")
    up.label:SetPoint("BOTTOMLEFT", up.name, "TOPLEFT", 0, 4)
    UI.Tint(up.label, "dim")
    up.day = UI:Text(up, "GameFontHighlight")
    up.day:SetPoint("TOPLEFT", up.name, "BOTTOMLEFT", 0, -4)
    up.time = UI:Text(up, "GameFontHighlight")
    up.time:SetPoint("LEFT", up.day, "RIGHT", 16, 0)
    up.team = UI:Text(up, "GameFontHighlight")
    up.team:SetPoint("LEFT", up.time, "RIGHT", 16, 0)
    UI.Tint(up.team, "dim")
    up.status = UI:Text(up, "GameFontNormalLarge")
    up.status:SetPoint("RIGHT", -14, 0)
end

local function build(container)
    page = container
    page.heading = UI:Text(page.toolbar, "GameFontNormalLarge", "Overview")
    UI.Accent(page.heading)
    page.heading:SetPoint("LEFT", 10, 0)
    page.finish = UI:Button(page.toolbar, "Finish setup", 100, function() UI:RunSetup() end)
    UI.FitButton(page.finish)
    page.finish:SetHeight(20)
    page.finish:SetPoint("RIGHT", -8, 0)
    page.finishText = UI:Text(page.toolbar, "GameFontDisable", "Setup not finished")
    page.finishText:SetPoint("RIGHT", page.finish, "LEFT", -8, 0)
    page.finish:Hide()
    page.finishText:Hide()
    page.shade = page:CreateTexture(nil, "BACKGROUND", nil, -8)
    page.shade:SetAllPoints()
    page.shade:SetColorTexture(0, 0, 0, 0.3)
    buildHall()
    page.left = CreateFrame("Frame", nil, page)
    page.left:SetPoint("TOPLEFT", page.hall, "BOTTOMLEFT", 0, -6)
    page.left:SetPoint("BOTTOM", 0, 6)
    page.left:SetWidth(LEFT_WIDTH)
    page.right = CreateFrame("Frame", nil, page)
    page.right:SetPoint("TOPLEFT", page.left, "TOPRIGHT", 10, 0)
    page.right:SetPoint("BOTTOMRIGHT", -6, 6)

    page.motd = section(page.left, "Message of the day")
    UI.MainBar(page.motd.bar)
    UI.Parchment(page.motd, SECTION_PARCHMENT)
    local notice = page.motd.body:CreateTexture(nil, "BORDER")
    notice:SetPoint("TOPLEFT", 1, 4)
    notice:SetPoint("BOTTOMRIGHT", -1, 1)
    UI.Warm(notice, 0.3, 0.04)
    local pin = page.motd.body:CreateTexture(nil, "ARTWORK")
    pin:SetPoint("TOPLEFT", 1, 4)
    pin:SetPoint("BOTTOMLEFT", 1, 1)
    pin:SetWidth(3)
    UI.Shade(pin, "pin")
    page.motd.box = textBox(page.motd.body, false)
    page.motd.box:SetFontObject(UI.Font("GameFontHighlightMedium"))
    page.motd.box:SetTextColor(1, 0.91, 0.66)
    page.motd.box:SetPoint("TOPLEFT", NOTICE_LEFT, -NOTICE_TOP)
    page.motd.box:SetPoint("RIGHT")
    page.motd.rows = CreateFrame("Frame", nil, page.motd.body)
    page.motd.rows:SetPoint("TOPLEFT", NOTICE_LEFT, -NOTICE_TOP)
    page.motd.toggle = rawToggle(page.motd, "motd")
    page.motd.edit = UI:Button(page.motd.bar, "Edit", 50, function() motdDialog() end)
    page.motd.edit:SetHeight(18)
    page.motd.edit:SetPoint("RIGHT", -3, 0)
    page.motd.edit:Hide()
    UI._motdEdit = page.motd.edit
    page.motd.measure = UI:Text(page.motd.body, "GameFontHighlightMedium")
    page.motd.measure:SetJustifyH("LEFT")
    page.motd.measure:SetWordWrap(true)
    page.motd.measure:SetAlpha(0)
    page.motd.empty = UI:Text(page.motd.body, "GameFontDisable")
    page.motd.empty:SetPoint("TOPLEFT", 6 + NOTICE_LEFT, -NOTICE_TOP)

    page.discord = CreateFrame("Frame", nil, page.toolbar)
    page.discord:SetPoint("LEFT", 10, 0)
    page.discord:SetPoint("RIGHT", -8, 0)
    page.discord:SetHeight(24)
    page.discord.title = UI:Text(page.discord, "GameFontNormal", "Discord")
    UI.Accent(page.discord.title)
    page.discord.title:SetPoint("LEFT")
    local function inviteRow(title, fallback)
        local row = CreateFrame("Frame", nil, page.discord)
        row:SetHeight(24)
        row.label = UI:Text(row, "GameFontHighlight")
        row.label:SetPoint("LEFT")
        UI.Tint(row.label, "dim")
        row.link = UI:Text(row, "GameFontHighlight")
        row.link:SetJustifyH("LEFT")
        row.link:SetWordWrap(false)
        row.copy = UI:FlatButton(row, "Copy link", 76, function()
            if row.url then
                linkDialog(row.url, title)
            elseif fallback then
                fallback()
            end
        end)
        UI.Quiet(row.copy)
        row.copy:SetHeight(18)
        row.copy:SetPoint("RIGHT")
        if fallback then
            row.set = UI:Button(row, "Set link", 70, fallback)
            row.set:SetHeight(18)
            row.set:SetPoint("RIGHT")
            row.set:Hide()
        end
        return row
    end
    page.discord.main = inviteRow("Discord invite", function()
        UI:ShowPage("settings")
        UI:ShowSettings("guild")
    end)
    page.discord.pug = inviteRow("Pug raid Discord invite")
    page.discord:Hide()

    page.info = quiet(section(page.left, "Guild information"))
    UI.Parchment(page.info, SECTION_PARCHMENT)
    scrollSection(page.info)
    page.info.box = textBox(page.info.scroll.content, true)
    page.info.box:SetPoint("TOPLEFT")
    page.info.box:SetHeight(400)
    page.info.box.onText = function(self)
        page.info.needed = (self:GetNumLines() or 1) * 14 + 12
        self:SetHeight(math.max(page.info.scroll:GetHeight() or 0, page.info.needed))
    end
    page.info.rows = CreateFrame("Frame", nil, page.info.scroll.content)
    page.info.rows:SetPoint("TOPLEFT")
    page.info.toggle = rawToggle(page.info, "info")
    page.info.scroll.empty:Hide()
    page.info.empty = UI:Text(page.info.body, "GameFontDisable")
    page.info.empty:SetPoint("TOPLEFT", 6, -4)

    page.recruit = quiet(section(page.left, "Recruiting"))
    page.recruit.rows = {}
    page.recruit.edit = UI:Button(page.recruit.bar, "Edit", 50, function() UI:ShowOfficersTab("recruit") end)
    page.recruit.edit:SetHeight(18)
    page.recruit.edit:SetPoint("RIGHT", -3, 0)

    page.coming = section(page.right, "Upcoming")
    UI.MainBar(page.coming.bar)
    scrollSection(page.coming, UPCOMING)
    page.activity = quiet(section(page.right, "Recent activity"))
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
    scrollSection(page.activity, ACTIVITY)

    local outside = CreateFrame("Frame", nil, page)
    outside:SetPoint("TOPLEFT", 6, -6)
    outside:SetPoint("BOTTOMRIGHT", -6, 6)
    page.outside = outside
    local function box(title, anchor, side)
        local p = UI:Panel(outside, title)
        if anchor then
            p:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -10)
            p:SetPoint("RIGHT", anchor, "RIGHT")
        elseif side == "left" then
            p:SetPoint("TOPLEFT")
            p:SetPoint("RIGHT", outside, "CENTER", -5, 0)
        else
            p:SetPoint("TOPLEFT", outside, "TOP", 5, 0)
            p:SetPoint("RIGHT")
        end
        p.status = UI:Text(p, "GameFontHighlightSmall")
        p.status:SetPoint("TOPRIGHT", -8, -6)
        return p
    end
    local function value(p, text)
        local fs = UI:Text(p, "GameFontHighlight", text)
        fs:SetJustifyH("RIGHT")
        fs:SetWidth(220)
        fs:SetWordWrap(false)
        return fs
    end
    local function line(p, text, template)
        local f = CreateFrame("Frame")
        local t = UI:Text(f, template or "GameFontDisable", text)
        t:SetPoint("LEFT", 10, 0)
        t:SetPoint("RIGHT", -10, 0)
        t:SetWordWrap(false)
        p:AddFrame(f, 24)
        return f
    end
    local function buttons(p, list)
        local f = CreateFrame("Frame")
        local last
        for _, b in ipairs(list) do
            local btn = b[4] and UI:Button(f, b[1], b[3] or 110, b[2]) or UI:FlatButton(f, b[1], b[3] or 110, b[2])
            btn:SetHeight(22)
            if last then btn:SetPoint("LEFT", last, "RIGHT", 6, 0) else btn:SetPoint("LEFT", 8, 0) end
            last = btn
        end
        p:AddFrame(f, 32)
        return f
    end

    local ghost = box("GHOST", nil, "left")
    ghost.status:SetText("|cff9d9d9dGuild tools|r")
    line(ghost, "No guild yet. Guild pages wait for one.", "GameFontHighlight")
    for _, f in ipairs({ { "Calendar", "Raid nights and signups" }, { "Teams", "Team rosters and roles" },
        { "Journal", "Loot tables and reserves" }, { "Crafting", "Recipes and requests" },
        { "Bank", "Guild bank requests" }, { "Scratchpad", "Raid drawings and notes" },
        { "Games", "Deathroll lobbies" } }) do
        ghost:AddRow(f[1], value(ghost, f[2]))
    end
    line(ghost, "Once a guild runs GHOST, its members sync in game", "GameFontDisableSmall")

    page.lfgBox = box("Looking for guild", ghost)
    page.guildsBox = box("Recruiting guilds", page.lfgBox)
    page.runBox = box("Guild run", nil, "right")
    page.gamesBox = box("Games", page.runBox)
    page.gamesBox:AddRow("Deathroll", value(page.gamesBox, "Party lobbies with bets"))
    buttons(page.gamesBox, { { "Games", function() UI:ShowPage("games") end, 90, true },
        { "Deathroll", function() if UI.ToggleDeathroll then UI:ToggleDeathroll() end end, 90, true } })

    page.fillOutside = function()
        local l = ns.Lfg and ns.Lfg:Listing()
        if ns.Lfg then ns.Lfg:Browse() end
        local guilds = UI.GuildListingLines()
        local s = ns.Roll and ns.Roll.session
        local sig = { l and l.on and table.concat({ l.role or "", l.spec or "", table.concat(l.nights, ","),
            l.hours or "", l.pace or "", table.concat(l.wants or {}, ",") }, "/") or "off" }
        for i = 1, math.min(6, #guilds) do sig[#sig + 1] = guilds[i].text .. (guilds[i].from or "") end
        sig[#sig + 1] = #guilds
        sig[#sig + 1] = s and table.concat({ s.lm or "", s.rule or "", s.plusOne and 1 or 0, s.award and 1 or 0,
            s.link or "" }, "/") or "none"
        sig = table.concat(sig, "\n")
        if sig == page.outsideSig then return end
        page.outsideSig = sig
        local lfg = page.lfgBox
        lfg:Reset()
        local listed = l and l.on
        lfg.status:SetText(listed and UI.Good() .. "Listed|r" or "|cff9d9d9dOff|r")
        if listed then
            local parts = UI.ListingParts({ role = l.role, spec = l.spec, nights = table.concat(l.nights, ","),
                hours = l.hours, pace = l.pace, wants = table.concat(l.wants or {}, ",") })
            for _, r in ipairs({ { "Role", parts.role }, { "Raid nights", parts.nights }, { "Hours", parts.hours },
                { "Pace", parts.pace }, { "Interested in", parts.wants } }) do
                if r[2] then lfg:AddRow(r[1], value(lfg, r[2])) end
            end
        else
            line(lfg, "GHOST guilds on this realm see a listing")
        end
        buttons(lfg, { { listed and "Edit listing" or "Set up listing", function() UI:ListingDialog() end, 120,
            true } })

        local gb = page.guildsBox
        gb:Reset()
        gb.status:SetText(#guilds > 0 and ("|cff9d9d9d" .. #guilds .. " listed|r") or "")
        for i = 1, math.min(6, #guilds) do
            local g = guilds[i]
            local whisper = UI:Button(nil, "Whisper", 80, function()
                if ChatFrame_SendTell and g.from then ChatFrame_SendTell((g.from:gsub("%-.*$", ""))) end
            end)
            whisper:SetHeight(20)
            gb:AddRow(g.name, whisper, g.detail ~= "" and g.detail or nil)
        end
        if #guilds == 0 then line(gb, "None listed") end

        local run = page.runBox
        run:Reset()
        run.status:SetText(s and UI.Good() .. "In raid|r" or "|cff9d9d9dNone|r")
        if s then
            run:AddRow("Loot master", value(run, UI.ColoredName(s.lm)))
            run:AddRow("Rule", value(run, (UI.RULE_NAMES[s.rule] or s.rule) .. (s.plusOne and " +1" or "")))
            run:AddRow("Roll window", value(run, s.award and "Each drop" or (s.link or "Rolling")))
            run:AddRow("Guild data", value(run, UI.Good() .. "None kept|r"))
            line(run, "Rolls only. Dropped on leaving the group."
, "GameFontDisableSmall")
        else
            line(run, "A guild's loot rolls show here in its runs")
        end
    end
    ns.RegisterCallback(page, "LFG_UPDATED", function() refresh() end)

    page:HookScript("OnShow", refresh)
    page:SetScript("OnSizeChanged", UI.Settled(function() refresh() end))
    ns.RegisterCallback(page, "LEDGER_UPDATED", refresh)
    ns.RegisterCallback(page, "ROSTER_UPDATED", refresh)
    ns.RegisterCallback(page, "LOOT_UPDATED", refresh)
    ns.RegisterCallback(page, "ROLL_CHANGED", refresh)
    ns:On("GUILD_MOTD", function() refresh() end)
    local itemWait = false
    ns:On("GET_ITEM_INFO_RECEIVED", function()
        if itemWait or not page:IsVisible() then return end
        itemWait = true
        C_Timer.After(0.5, function()
            itemWait = false
            refresh()
        end)
    end)
    ns:On("PLAYER_REGEN_DISABLED", function()
        if motdSecure then
            motdSecure:Hide()
            motdSecure:ClearAllPoints()
        end
    end)
    refresh()
end

UI:RegisterPage({ key = "overview", label = "Overview", order = 10, outsideGuild = true, build = build })
