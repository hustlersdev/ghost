local ADDON, ns = ...
local ChatFrame_SendTell = ns.ChatFrame_SendTell
local UI = ns.UI

local function Ledger() return ns.Ledger end

local CLASS_ORDER = UI.CLASS_ORDER
local PROFESSIONS = { "Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Herbalism", "Leatherworking",
    "Mining", "Skinning", "Tailoring" }

local className = UI.ClassName

local RANGED_SPECS = { Balance = true, Elemental = true, Shadow = true }
local function needRole(role, class, spec)
    if role ~= "damage" then return role end
    local r = ns.Ledger and ns.Ledger._role and ns.Ledger._role(role, class ~= "any" and class or nil) or role
    if r ~= "damage" then return r end
    return RANGED_SPECS[spec] and "ranged" or "melee"
end

function UI.ParseNeeds(text)
    local out = {}
    for count, role, class, spec in tostring(text or ""):gmatch("(%d+):(%a+):([%a_]+):([^;]+)") do
        out[#out + 1] = { count = tonumber(count), role = needRole(role, class, spec), class = class, spec = spec }
    end
    return out
end

UI.MAX_SLOTS, UI.MAX_OPTIONS = 40, 10

function UI.ParseRecruit(text)
    local options = UI.ParseNeeds(text)
    local slots = tonumber(tostring(text or ""):match("^slots:(%d+)"))
    if not slots then
        slots = 0
        for _, n in ipairs(options) do slots = slots + (n.count or 1) end
    end
    if #options > 0 then slots = math.max(1, slots) end
    for _, n in ipairs(options) do n.count = 1 end
    return math.min(UI.MAX_SLOTS, slots), options
end

function UI.JoinRecruit(slots, options)
    local parts = { "slots:" .. math.max(1, math.min(UI.MAX_SLOTS, slots or 1)) }
    for _, n in ipairs(options) do
        parts[#parts + 1] = string.format("1:%s:%s:%s", n.role or "damage", n.class or "any", n.spec or "any")
    end
    return table.concat(parts, ";")
end

local function optionText(n, icons)
    local role = UI.ROLE_TEXT[n.role] or n.role
    if n.class == "any" then
        return (icons and (UI.RoleIcon(n.role) .. " ") or "") .. "Any " .. role:lower()
    end
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[n.class]
    local name = className(n.class)
    if c then name = string.format("|cff%02x%02x%02x%s|r", c.r * 255, c.g * 255, c.b * 255, name) end
    local text = (n.spec ~= "any" and n.spec or role) .. " " .. name
    if not icons then return text end
    local icon = n.spec ~= "any" and UI.SpecIcon(n.class, n.spec) or ""
    if icon == "" then icon = UI.ClassIcon(n.class) end
    return icon .. " " .. text
end
UI.RecruitOptionText = optionText

local function slotsText(slots)
    return slots .. (slots == 1 and " slot" or " slots")
end

function UI.RecruitingStatus()
    local r = Ledger() and Ledger():State().recruiting
    if not r or not r.on then return "|cff808080Closed|r" end
    local slots = 0
    if not r.open then slots = UI.ParseRecruit(r.needs) end
    return UI.Good() .. (slots > 0 and (slots .. " open " .. (slots == 1 and "slot" or "slots")) or "Open") .. "|r"
end

function UI.RaidNightsSlots()
    local st = Ledger() and Ledger():State()
    if not st then return nil end
    local slots, order = {}, {}
    for _, team in pairs(st.teams or {}) do
        for _, n in ipairs(team.nights or {}) do
            local start, len = n.start or 0, n.len or 180
            local id = start .. ":" .. len
            if not slots[id] then
                slots[id] = { start = start, len = len, days = {} }
                order[#order + 1] = slots[id]
            end
            slots[id].days[n.wd] = true
        end
    end
    if #order == 0 then return nil end
    table.sort(order, function(a, b) return a.start ~= b.start and a.start < b.start or a.len < b.len end)
    local parts = {}
    for _, slot in ipairs(order) do
        local days = {}
        for wd = 1, 7 do if slot.days[wd] then days[#days + 1] = UI.WEEKDAYS_SHORT[wd] end end
        parts[#parts + 1] = table.concat(days, "/") .. " " .. UI.Clock(slot.start) .. "-" ..
            UI.Clock((slot.start + slot.len) % 1440)
    end
    return parts
end

function UI.RaidNightsText()
    local slots = UI.RaidNightsSlots()
    return slots and table.concat(slots, "\n") or nil
end

function UI.RecruitingLines(joined)
    local r = Ledger() and Ledger():State().recruiting
    if not r or not r.on then return { { UI.Hex("muted") .. "Not recruiting|r" } } end
    local lines = {}
    local slots, options = 0, {}
    if not r.open then slots, options = UI.ParseRecruit(r.needs) end
    if slots > 0 and not joined then lines[1] = { UI.Hex("dim") .. "Open slots|r", tostring(slots) } end
    if #options == 0 then
        lines[#lines + 1] = { UI.Hex("dim") .. "Looking for|r", "Any role and class" }
    else
        local head = #options == 1 and "Looking for" or "Any of"
        for i, n in ipairs(options) do
            lines[#lines + 1] = { i == 1 and (UI.Hex("dim") .. head .. "|r") or "", optionText(n, true) }
        end
    end
    local nights = UI.RaidNightsSlots() or { UI.Hex("muted") .. "No team nights|r" }
    for i, n in ipairs(nights) do
        lines[#lines + 1] = { i == 1 and (UI.Hex("dim") .. "Raid nights|r") or "", n }
    end
    return lines
end

function UI.BuildRecruitEditor(parent)
    local f = CreateFrame("Frame", nil, parent)
    f:SetAllPoints()
    local bar = UI:SectionBar(f, "Recruiting")
    bar:SetPoint("TOPLEFT")
    bar:SetPoint("TOPRIGHT")
    local draft

    local on = UI.Adopt(CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate"))
    on:SetSize(24, 24)
    on:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 4, -6)
    UI:Text(f, "GameFontHighlight", "Recruiting"):SetPoint("LEFT", on, "RIGHT", 2, 0)
    local pub = UI.Adopt(CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate"))
    pub:SetSize(24, 24)
    pub:SetPoint("LEFT", on, "RIGHT", 120, 0)
    UI:Text(f, "GameFontHighlight", "List publicly"):SetPoint("LEFT", pub, "RIGHT", 2, 0)
    local kind = UI:Segment(f, 260, { { "open", "Open recruitment" }, { "needs", "Specific needs" } }, function(v)
        draft.open = v == "open"
        f:Changed()
        f:Fill()
    end)
    kind:SetPoint("TOPLEFT", on, "BOTTOMLEFT", 0, -8)

    local slotsLabel = UI:Text(f, "GameFontNormal", "Open slots")
    slotsLabel:SetPoint("TOPLEFT", kind, "BOTTOMLEFT", 0, -14)
    local slotsBox = UI:EditBox(f, nil, 36, true)
    slotsBox:SetPoint("LEFT", slotsLabel, "RIGHT", 10, 0)
    local slotsHint = UI:Text(f, "GameFontDisableSmall", "Any option below can fill a slot")
    slotsHint:SetPoint("LEFT", slotsBox, "RIGHT", 10, 0)
    slotsBox:SetScript("OnTextChanged", function(self)
        if not draft then return end
        local n = math.max(1, math.min(UI.MAX_SLOTS, tonumber(self:GetText()) or 1))
        if n ~= draft.slots then
            draft.slots = n
            f:Changed()
        end
    end)
    local optionsLabel = UI:Text(f, "GameFontNormal", "Options")
    optionsLabel:SetPoint("TOPLEFT", slotsLabel, "BOTTOMLEFT", 0, -16)
    local optionsHint = UI:Text(f, "GameFontDisableSmall", "None listed takes any role and class")
    optionsHint:SetPoint("LEFT", optionsLabel, "RIGHT", 10, 0)

    local rows = {}
    local function needRow(i)
        local r = rows[i]
        if r then return r end
        r = CreateFrame("Frame", nil, f)
        r:SetSize(560, 24)
        r:SetPoint("TOPLEFT", optionsLabel, "BOTTOMLEFT", 0, -8 - (i - 1) * 28)
        r.role = UI:Dropdown(r, 100, function()
            local out = {}
            for _, role in ipairs(UI.ALL_ROLES) do
                out[#out + 1] = { role, UI.RoleIcon(role) .. " " .. UI.ROLE_TEXT[role] }
            end
            return out
        end, function(v)
            local n = draft.options[r.index]
            n.role = v
            local ok = n.class == "any"
            for _, role in ipairs(UI.CLASS_ROLES[n.class] or {}) do if role == v then ok = true end end
            if not ok then n.class, n.spec = "any", "any" end
            f:Changed()
            f:Fill()
        end)
        r.role:SetPoint("LEFT")
        r.class = UI:Dropdown(r, 120, function()
            local out = { { "any", "Any class" } }
            local n = draft.options[r.index]
            for _, class in ipairs(CLASS_ORDER) do
                for _, role in ipairs(UI.CLASS_ROLES[class]) do
                    if role == (n and n.role) then out[#out + 1] = { class, UI.ClassText(class) } end
                end
            end
            return out
        end, function(v)
            local n = draft.options[r.index]
            n.class, n.spec = v, "any"
            f:Changed()
            f:Fill()
        end)
        r.class:SetPoint("LEFT", r.role, "RIGHT", 8, 0)
        r.spec = UI:Dropdown(r, 130, function()
            local out = { { "any", "Any spec" } }
            local n = draft.options[r.index]
            for _, sp in ipairs(UI.CLASS_SPECS[n and n.class] or {}) do
                out[#out + 1] = { sp, UI.SpecText(n.class, sp) }
            end
            return out
        end, function(v)
            draft.options[r.index].spec = v
            f:Changed()
        end)
        r.spec:SetPoint("LEFT", r.class, "RIGHT", 8, 0)
        r.remove = UI:Button(r, "–", 24, function()
            table.remove(draft.options, r.index)
            f:Changed()
            f:Fill()
        end)
        r.remove:SetPoint("LEFT", r.spec, "RIGHT", 8, 0)
        rows[i] = r
        return r
    end
    local add = UI:Button(f, "Add option", 90, function()
        if #draft.options < UI.MAX_OPTIONS then
            draft.options[#draft.options + 1] = { count = 1, role = "melee", class = "any", spec = "any" }
            f:Changed()
            f:Fill()
        end
    end)
    local nightsLabel = UI:Text(f, "GameFontNormal", "Raid nights")
    local nights = UI:Text(f, "GameFontHighlight")
    nights:SetJustifyH("LEFT")
    local nightsHint = UI:Text(f, "GameFontDisableSmall", "From the teams' schedules")
    local status = UI:Text(f, "GameFontHighlight")
    local opened
    local function needsText()
        return UI.JoinRecruit(draft.slots, draft.options)
    end
    local save = UI:Button(f, "Save", 90, function()
        local form = { on = on:GetChecked() and true or false, open = draft.open,
            needs = needsText(), pub = pub:GetChecked() and true or false }
        local r = Ledger():State().recruiting or {}
        local held = { on = r.on or false, open = r.open ~= false, needs = r.needs or "", pub = r.pub or false }
        local data = {}
        for field, value in pairs(form) do
            data[field] = (opened and value == opened[field]) and held[field] or value
        end
        if not Ledger():Add("recruit.set", data) then
            status:SetText(UI.Bad() .. "Officers only|r")
            return
        end
        opened = form
        f.dirty = false
        status:SetText(UI.Good() .. "Saved|r")
    end)

    function f:Changed()
        self.dirty = true
        status:SetText(UI.Hex("warn") .. "Not saved|r")
    end
    on:HookScript("OnClick", function() f:Changed() end)
    pub:HookScript("OnClick", function() f:Changed() end)

    function f:Load()
        local r = Ledger():State().recruiting or {}
        local slots, options = UI.ParseRecruit(r.needs)
        draft = { open = r.open ~= false, slots = math.max(1, slots), options = options }
        on:SetChecked(r.on or false)
        pub:SetChecked(r.pub or false)
        if self.dirty then status:SetText("") end
        self.dirty = false
        self:Fill()
        opened = { on = r.on or false, open = draft.open, needs = needsText(), pub = r.pub or false }
    end

    function f:Fill()
        kind:SetSelected(draft.open and "open" or "needs")
        local needs = not draft.open
        for _, w in ipairs({ slotsLabel, slotsBox, slotsHint, optionsLabel, optionsHint, add }) do w:SetShown(needs) end
        if needs and tonumber(slotsBox:GetText()) ~= draft.slots then slotsBox:SetText(tostring(draft.slots)) end
        local shown = needs and #draft.options or 0
        optionsHint:SetShown(needs and shown == 0)
        for i = 1, math.max(#rows, shown) do
            local r = needRow(i)
            local n = draft.options[i]
            r:SetShown(i <= shown)
            if i <= shown then
                r.index = i
                r.role:SetValue(n.role)
                r.class:SetValue(n.class)
                r.spec:SetValue(n.spec)
            end
        end
        add:SetEnabled(shown < UI.MAX_OPTIONS)
        add:ClearAllPoints()
        add:SetPoint("TOPLEFT", optionsLabel, "BOTTOMLEFT", 0, -8 - shown * 28)
        nightsLabel:ClearAllPoints()
        if needs then
            nightsLabel:SetPoint("TOPLEFT", add, "BOTTOMLEFT", 0, -14)
        else
            nightsLabel:SetPoint("TOPLEFT", kind, "BOTTOMLEFT", 0, -10)
        end
        nights:ClearAllPoints()
        nights:SetPoint("TOPLEFT", nightsLabel, "BOTTOMLEFT", 0, -6)
        nights:SetText(UI.RaidNightsText() or (UI.Hex("muted") .. "No team nights yet|r"))
        nightsHint:ClearAllPoints()
        nightsHint:SetPoint("TOPLEFT", nights, "BOTTOMLEFT", 0, -4)
        save:ClearAllPoints()
        save:SetPoint("TOPLEFT", nightsHint, "BOTTOMLEFT", 0, -14)
        status:ClearAllPoints()
        status:SetPoint("LEFT", save, "RIGHT", 12, 0)
    end

    f:SetScript("OnShow", function(self)
        if self.dirty then self:Fill() else self:Load() end
    end)
    f:Load()
    return f
end

function UI:RecommendDialog()
    local COL, FIELD = 320, 170
    local dlg = UI:Dialog("Recommend Invite", COL + 2 * (UI.DIALOG_PAD + 2), 300)
    local body = dlg.body
    local pick = { class = nil, spec = nil, p1 = "N/A", p2 = "N/A" }
    local muted = UI.Hex("muted")

    local who = UI:Panel(body, "Character", COL)
    who:SetPoint("TOPLEFT")
    who:SetFieldWidth(FIELD)
    local first = UI:EditBox(nil, nil, FIELD)
    UI.Hint(first, "Required")
    who:AddRow("First name", first, "Required")
    local last = UI:EditBox(nil, nil, FIELD)
    UI.Hint(last, "Required")
    who:AddRow("Last name", last, "Required")
    local spec
    local class = UI:Dropdown(nil, FIELD, function()
        local out = {}
        for _, c in ipairs(CLASS_ORDER) do out[#out + 1] = { c, UI.ClassText(c) } end
        return out
    end, function(v)
        pick.class, pick.spec = v, nil
        spec:SetValue(nil)
        spec.text:SetText(muted .. "Pick a class first|r")
        local firstSpec = (UI.CLASS_SPECS[v] or {})[1]
        if firstSpec then
            pick.spec = firstSpec
            spec:SetValue(firstSpec)
        end
    end)
    class.text:SetText(muted .. "Pick|r")
    who:AddRow("Class", class)
    spec = UI:Dropdown(nil, FIELD, function()
        local out = {}
        for _, sp in ipairs(UI.CLASS_SPECS[pick.class] or {}) do out[#out + 1] = { sp, UI.SpecText(pick.class, sp) } end
        return out
    end, function(v) pick.spec = v end)
    spec.text:SetText(muted .. "Pick a class first|r")
    who:AddRow("Main spec", spec)
    local level = UI:EditBox(nil, nil, 40, true)
    level:SetMaxLetters(2)
    level:SetJustifyH("CENTER")
    who:AddRow("Level", level, "1 to 60")

    local wants = UI:Panel(body, "Interested in", COL)
    wants:SetPoint("TOPLEFT", who, "BOTTOMLEFT", 0, -UI.SECTION_GAP)
    wants:SetFieldWidth(FIELD)
    local line = CreateFrame("Frame")
    local checks = {}
    for i, k in ipairs({ { "raid", "Raiding" }, { "pvp", "PvP" }, { "craft", "Crafting" } }) do
        local cb = UI.Adopt(CreateFrame("CheckButton", nil, line, "UICheckButtonTemplate"))
        cb:SetSize(24, 24)
        cb:SetPoint("LEFT", 5 + (i - 1) * 104, 0)
        UI:Text(line, "GameFontHighlight", k[2]):SetPoint("LEFT", cb, "RIGHT", 2, 0)
        checks[k[1]] = cb
    end
    local function profChoices(other)
        return function()
            local out = { { "N/A", "N/A" } }
            for _, p in ipairs(PROFESSIONS) do
                if p ~= pick[other] then out[#out + 1] = { p, p } end
            end
            return out
        end
    end
    local p1 = UI:Dropdown(nil, FIELD, profChoices("p2"), function(v) pick.p1 = v end)
    p1:SetValue("N/A")
    local p2 = UI:Dropdown(nil, FIELD, profChoices("p1"), function(v) pick.p2 = v end)
    p2:SetValue("N/A")

    local note = UI:Text(body, "GameFontDisableSmall", "Officers review it and credit " ..
        (ns:PlayerKey() or "the recommender") .. " on invite")

    local function fit()
        local crafting = checks.craft:GetChecked() and true or false
        wants:Reset()
        wants:AddFrame(line, 30)
        line:Show()
        if crafting then
            wants:AddRow("Profession 1", p1)
            wants:AddRow("Profession 2", p2)
        end
        p1:SetShown(crafting)
        p2:SetShown(crafting)
        note:ClearAllPoints()
        note:SetPoint("TOPLEFT", wants, "BOTTOMLEFT", 2, -8)
        UI:FitDialogHeight(dlg, who:GetHeight() + UI.SECTION_GAP + wants:GetHeight() + 8 + 12)
    end
    checks.craft:HookScript("OnClick", fit)
    fit()

    UI:DialogButton(dlg, "Send", function()
        local a, b = strtrim(first:GetText() or ""), strtrim(last:GetText() or "")
        local lvl = tonumber(level:GetText())
        if a == "" or b == "" then return UI:DialogError(dlg, "First and last name needed") end
        if not pick.class then return UI:DialogError(dlg, "Class needed") end
        if not lvl or lvl < 1 or lvl > 60 then return UI:DialogError(dlg, "Level 1 to 60") end
        local craft = checks.craft:GetChecked() and true or false
        local ok = Ledger():Add("rec", { id = Ledger():NewId("rc"), op = "add", name = a .. " " .. b,
            class = pick.class, spec = pick.spec, lvl = lvl, raid = checks.raid:GetChecked() and true or false,
            pvp = checks.pvp:GetChecked() and true or false, craft = craft,
            p1 = craft and pick.p1 ~= "N/A" and pick.p1 or nil, p2 = craft and pick.p2 ~= "N/A" and pick.p2 or nil })
        if ok then UI:CloseDialog() else UI:DialogError(dlg, "Not saved") end
    end)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
end

function UI.Recommendations()
    local out = {}
    for id, r in pairs(Ledger():State().recs) do
        r.id = id
        out[#out + 1] = r
    end
    table.sort(out, function(a, b)
        if (a.st == "waiting") ~= (b.st == "waiting") then return a.st == "waiting" end
        if a.at ~= b.at then return (a.at or 0) > (b.at or 0) end
        if a.name ~= b.name then return a.name < b.name end
        return a.id < b.id
    end)
    return out
end

function UI.WaitingRecommendations()
    local n = 0
    for _, r in pairs(Ledger():State().recs) do
        if r.st == "waiting" then n = n + 1 end
    end
    return n
end

local inviting
local function recommendationFor(who)
    local full = tostring(who):gsub("%-", " "):lower()
    local first = (UI.InviteName(who) or ""):lower()
    local named = not full:find(" ", 1, true)
    local found
    for _, r in ipairs(UI.Recommendations()) do
        local name = r.name:gsub("%-", " "):lower()
        if r.st == "waiting" and (name == full or ((named or not name:find(" ", 1, true))
            and UI.InviteName(name) == first)) then
            if inviting and inviting.id == r.id then return r end
            found = found or r
        end
    end
    return found
end

ns:On("CHAT_MSG_SYSTEM", function(_, msg)
    local who = ns.Roster._invitedName(msg)
    if not who then return end
    if inviting and inviting.open() and inviting.typed() == UI.InviteName(who) then UI:CloseDialog() end
    if not Ledger():IsOfficerKey(ns:PlayerKey()) then return end
    local r = recommendationFor(who)
    if r then UI.Write("rec", { id = r.id, op = "invite" }) end
end)

function UI:InvitePlayer(prefill, rec)
    local dlg = UI:Dialog("Invite " .. (prefill or "a player"), 380, 160)
    local body = dlg.body
    local function open() return dlg:IsShown() and dlg.body == body end
    local form = UI:Panel(body, "Guild invite", 352)
    form:SetPoint("TOPLEFT")
    form:SetFieldWidth(240)
    local command = UI:EditBox(nil, nil, 240)
    command:SetMaxLetters(0)
    local name = prefill
    local function typed() return UI.InviteName(strtrim(name or "")) end
    local function show()
        command:SetText(UI.InviteCommand(typed()) or "")
        command:SetCursorPosition(0)
    end
    local box
    if not prefill then
        box = UI:EditBox(nil, nil, 240)
        UI.Hint(box, "Character name")
        form:AddRow("Name", box, "The character's first name as /ginvite takes it")
        box:SetScript("OnTextChanged", function(self)
            name = self:GetText()
            show()
        end)
        box:SetScript("OnEnterPressed", function()
            if not typed() then return UI:DialogError(dlg, "Name needed") end
            command:SetFocus()
        end)
    end
    form:AddRow("Command", command)
    form:AddNote("Ctrl+C copies the command and closes this window.")
    form:AddNote("Enter, Ctrl+V, Enter then sends it from chat.")
    form:AddNote("The game stops addons from sending guild invites.")
    show()
    command:SetScript("OnTextChanged", function(_, user) if user then show() end end)
    command:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    command:SetScript("OnEscapePressed", function() UI:CloseDialog() end)
    command:SetScript("OnEnterPressed", function() UI:CloseDialog() end)
    command:SetScript("OnKeyDown", function(_, key)
        if key ~= "C" or not IsControlKeyDown() or not typed() then return end
        C_Timer.After(0.1, function()
            if open() then UI:CloseDialog() end
        end)
    end)
    inviting = { id = rec and rec.id, open = open, typed = typed }
    if prefill then
        command:SetFocus()
        command:HighlightText()
    else
        box:SetFocus()
    end
    UI:ApplyFonts(dlg.body)
    if rec and rec.st == "waiting" then
        UI:DialogButton(dlg, "Mark invited", function()
            UI:CloseDialog()
            UI.Write("rec", { id = rec.id, op = "invite" })
        end, true)
    end
    UI:DialogButton(dlg, "Close", function() UI:CloseDialog() end)
    UI:FitDialog(dlg, form)
end

function UI.RosterRecommendations(page, onHeight)
    local box = CreateFrame("Frame", nil, page)
    box:SetPoint("BOTTOMLEFT")
    box:SetPoint("BOTTOMRIGHT")
    local bar = UI:SectionBar(box, "Recommendations")
    bar:SetPoint("TOPLEFT")
    bar:SetPoint("TOPRIGHT")
    local rows = {}
    function box:Refresh()
        local waiting = {}
        if Ledger():IsOfficerKey(ns:PlayerKey()) then
            for _, r in ipairs(UI.Recommendations()) do
                if r.st == "waiting" then waiting[#waiting + 1] = r end
            end
        end
        local shown = math.min(#waiting, 4)
        for i = 1, math.max(shown, #rows) do
            local r, row = waiting[i], rows[i]
            if r and not row then
                row = CreateFrame("Frame", nil, box)
                row:SetHeight(26)
                row:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -4 - (i - 1) * 28)
                row:SetPoint("RIGHT")
                row.decline = UI:Button(row, "Decline", 64)
                row.decline:SetPoint("RIGHT", -6, 0)
                row.invite = UI:Button(row, "Invite", 56)
                row.invite:SetPoint("RIGHT", row.decline, "LEFT", -4, 0)
                row.text = UI:Text(row, "GameFontHighlight")
                row.text:SetPoint("LEFT", 8, 0)
                row.text:SetPoint("RIGHT", row.invite, "LEFT", -8, 0)
                row.text:SetJustifyH("LEFT")
                row.text:SetWordWrap(false)
                rows[i] = row
            end
            if row then row:SetShown(r ~= nil) end
            if r and i <= shown then
                local wants = {}
                if r.raid then wants[#wants + 1] = "raiding" end
                if r.pvp then wants[#wants + 1] = "PvP" end
                if r.craft then
                    local craft = {}
                    if r.p1 then craft[#craft + 1] = r.p1 end
                    if r.p2 then craft[#craft + 1] = r.p2 end
                    wants[#wants + 1] = "crafting" .. (#craft > 0 and (" (" .. table.concat(craft, " / ") .. ")") or "")
                end
                local cls = r.class or "WARRIOR"
                local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls]
                local name = c and string.format("|cff%02x%02x%02x%s|r", c.r * 255, c.g * 255, c.b * 255, r.name)
                    or r.name
                row.text:SetText(name .. " |cffa0a0a0" .. (r.lvl or "?") .. " " .. UI.ClassIcon(cls) ..
                    (r.spec and (" " .. UI.SpecText(cls, r.spec)) or "") .. "|r")
                local tip = { r.name, "Recommended by " .. UI.MemberName(r.by) }
                for _, w in ipairs(wants) do tip[#tip + 1] = "Wants " .. w end
                row:EnableMouse(true)
                row.nameTip = table.concat(tip, "\n")
                if not row.nameHover then
                    row.nameHover = true
                    UI.NameHover(row, function(self)
                        ns.TipOwner(self)
                        GameTooltip:SetText(self.nameTip, 1, 1, 1, 1, true)
                        GameTooltip:Show()
                    end, row.text)
                end
                row.invite:SetScript("OnClick", function() UI:InvitePlayer(r.name, r) end)
                row.decline:SetScript("OnClick", function() UI.Write("rec", { id = r.id, op = "decline" }) end)
            end
        end
        bar.right:SetText(#waiting)
        local height = shown > 0 and (22 + 8 + shown * 28) or 0
        box:SetHeight(math.max(1, height))
        box:SetShown(shown > 0 and not box.away)
        onHeight(height)
    end
    ns.RegisterCallback(box, "LEDGER_UPDATED", function()
        if page:IsVisible() then box:Refresh() end
    end)
    return box
end

function UI.AddRecommendButton(toolbar, after)
    local b = UI:Button(toolbar, "Recommend Invite", 130, function() UI:RecommendDialog() end)
    b:SetPoint("RIGHT", after, "LEFT", -16, 0)
    return b
end

local function dayText(at)
    local _, m, d = Ledger()._civil(math.floor(at / Ledger().DAY))
    return UI.MONTHS[m]:sub(1, 3) .. " " .. d
end

local function sponsorOf(x)
    return x.t.sponsor or (ns.Roster and ns.Roster:InviterOf(x.key))
end

local function reasonDialog(key, t, op)
    local FIELD = 240
    local dlg = UI:Dialog((op == "extend" and "Extend trial for " or "Decline trial for ") .. UI.MemberName(key), 420,
        op == "extend" and 220 or 200)
    local form = UI:Panel(dlg.body, "Trial", 392)
    form:SetPoint("TOPLEFT")
    form:SetFieldWidth(FIELD)
    local days = 7
    local dateLine
    if op == "extend" then
        local seg
        seg = UI:Segment(nil, FIELD, { { 7, "1 week" }, { 14, "2 weeks" }, { 30, "30 days" } }, function(v)
            days = v
            seg:SetSelected(v)
            dateLine:SetText(dayText(t.review + days * Ledger().DAY))
        end)
        seg:SetSelected(days)
        form:AddRow("Extend by", seg)
        dateLine = UI:Text(form, "GameFontHighlight", dayText(t.review + days * Ledger().DAY))
        form:AddRow("New review", dateLine)
    end
    local why = UI:EditBox(nil, nil, FIELD)
    why:SetMaxLetters(160)
    UI.Hint(why, "Kept in the trial log")
    form:AddRow("Reason", why, "Required")
    local whisper
    if op == "decline" then
        whisper = UI.Adopt(CreateFrame("CheckButton", nil, nil, "UICheckButtonTemplate"))
        whisper:SetSize(24, 24)
        whisper:SetChecked(true)
        form:AddRow("Whisper the reason", whisper)
    end
    UI:FitDialog(dlg, form)
    UI:DialogButton(dlg, op == "extend" and "Extend" or "Decline", function()
        local text = strtrim(why:GetText() or "")
        if text == "" then return UI:DialogError(dlg, "Reason needed") end
        if not Ledger():Add("trial", { m = key, op = op, days = op == "extend" and days or nil, why = text }) then
            return UI:DialogError(dlg, "Not saved")
        end
        if whisper and whisper:GetChecked() then
            ns.Comm:Say(text, "WHISPER", (key:gsub("%-.*$", "")))
        end
        UI:CloseDialog()
    end)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
end

function UI.BuildTrials(parent, newTable)
    local f = CreateFrame("Frame", nil, parent)
    f:SetAllPoints()
    local bar = UI:SectionBar(f, "Trials")
    bar:SetPoint("TOPLEFT")
    bar:SetPoint("TOPRIGHT")
    local now = function() return Ledger():Now() end
    f.table = newTable(f, {
        { key = "name", label = "Name", width = 150 }, { key = "since", label = "Since", width = 70 },
        { key = "review", label = "Review", width = 100 }, { key = "sponsor", label = "Sponsor", width = 130 },
        { key = "filled", label = "Filled in", width = 76 }, { key = "chat", label = "Chat", width = 56 },
        { key = "note", label = "Note" },
    }, {
        name = function(x) return UI.MemberName(x.key):lower() end,
        since = function(x) return x.t.start end,
        review = function(x) return x.t.st == "declined" and math.huge or x.t.review end,
        sponsor = function(x) return sponsorOf(x) and UI.MemberName(sponsorOf(x)):lower() or nil end,
        filled = function(x) return -ns.Trials:FilledIn(x.key, x.t.start) end,
        chat = function(x) return -ns.Trials:ChatLines(x.key) end,
    }, function(a, b)
        local ra = a.t.st == "declined" and math.huge or a.t.review
        local rb = b.t.st == "declined" and math.huge or b.t.review
        if ra ~= rb then return ra < rb end
        return a.key < b.key
    end, 240)
    f.table:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -2)
    f.table:SetPoint("BOTTOMRIGHT")

    local function line(x)
        local key, t = x.key, x.t
        local due = t.st == "running" and t.review <= now()
        local note, tip = "", nil
        if t.st == "declined" then
            note = t.why or ""
            tip = "Declined: " .. note .. (t.endBy and ("\nBy: " .. UI.MemberName(t.endBy)) or "")
        elseif #t.ext > 0 then
            note = "Extended: " .. (t.ext[#t.ext].why or "")
        end
        local buttons
        local remove = { "Remove", function() UI.Write("trial", { m = key, op = "remove" }) end }
        if t.st == "running" then
            buttons = {
                remove,
                { "Decline", function() reasonDialog(key, t, "decline") end },
                { "Extend", function() reasonDialog(key, t, "extend") end },
                { "Approve", function()
                    UI.Write("trial", { m = key, op = "approve" })
                    ns:Print("Promote " .. UI.MemberName(key) .. " to Raider in the guild window")
                end },
            }
        else
            buttons = { remove, { "Keep as Member", function() UI.Write("trial", { m = key, op = "keep" }) end } }
        end
        return { tip = tip or (note ~= "" and note or nil), buttons = buttons, name = key, cells = {
            name = UI.ColoredName(key),
            since = dayText(t.start),
            review = t.st == "declined" and (UI.Bad() .. "Declined|r") or
                (due and (UI.Hex("warn") .. "Due " .. dayText(t.review) .. "|r") or dayText(t.review)),
            sponsor = sponsorOf(x) and UI.ColoredName(sponsorOf(x)) or (UI.Hex("muted") .. "None|r"),
            filled = tostring(ns.Trials:FilledIn(key, t.start)),
            chat = tostring(ns.Trials:ChatLines(key)),
            note = UI.Hex("dim") .. note .. "|r",
        } }
    end

    function f:Refresh(query)
        local items = {}
        for _, x in ipairs(ns.Trials:List()) do
            local sponsor = x.t.sponsor and UI.MemberName(x.t.sponsor):lower() or ""
            local hay = UI.MemberName(x.key):lower() .. " " .. sponsor
            if not query or query == "" or hay:find(query, 1, true) then items[#items + 1] = x end
        end
        self.table:Fill(items, line, "No trials")
    end
    return f
end

function UI.BuildRecommended(parent, newTable)
    local f = CreateFrame("Frame", nil, parent)
    f:SetAllPoints()
    local bar = UI:SectionBar(f, "Recommended")
    bar:SetPoint("TOPLEFT")
    bar:SetPoint("TOPRIGHT")
    local STATUS = { waiting = 0, invited = 1, declined = 2 }
    f.table = newTable(f, {
        { key = "name", label = "Name", width = 170 }, { key = "lvl", label = "Level", width = 54 },
        { key = "class", label = "Class", width = 150 }, { key = "by", label = "By", width = 120 },
        { key = "at", label = "Date", width = 70 }, { key = "st", label = "Status", width = 80 },
        { key = "wants", label = "Interested in" },
    }, {
        name = function(r) return r.name:lower() end,
        lvl = function(r) return -(r.lvl or 0) end,
        class = function(r) return className(r.class or "WARRIOR"):lower() end,
        by = function(r) return UI.MemberName(r.by):lower() end,
        at = function(r) return -(r.at or 0) end,
        st = function(r) return STATUS[r.st] or 3 end,
    }, function(a, b)
        if (a.st == "waiting") ~= (b.st == "waiting") then return a.st == "waiting" end
        if a.at ~= b.at then return (a.at or 0) > (b.at or 0) end
        return a.name < b.name
    end, 150)
    f.table:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -2)
    f.table:SetPoint("BOTTOMRIGHT")

    local function wantsList(r)
        local wants = {}
        if r.raid then wants[#wants + 1] = "Raiding" end
        if r.pvp then wants[#wants + 1] = "PvP" end
        if r.craft then
            wants[#wants + 1] = r.p1 or "Crafting"
            if r.p2 then wants[#wants + 1] = r.p2 end
        end
        return wants
    end
    local function wantsText(r)
        local wants = wantsList(r)
        if #wants <= 1 then return wants[1] or "" end
        return wants[1] .. UI.Hex("dim") .. " +" .. (#wants - 1) .. "|r"
    end
    local function line(r)
        local cls = r.class or "WARRIOR"
        local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls]
        local name = c and string.format("|cff%02x%02x%02x%s|r", c.r * 255, c.g * 255, c.b * 255, r.name) or r.name
        local wants = wantsList(r)
        return {
            name = r.name,
            tip = #wants > 1 and ("Wants\n" .. table.concat(wants, "\n")) or nil,
            buttons = r.st == "waiting" and {
                { "Decline", function() UI.Write("rec", { id = r.id, op = "decline" }) end },
                { "Invite", function() UI:InvitePlayer(r.name, r) end },
            } or r.st == "invited" and {
                { "Invite again", function() UI:InvitePlayer(r.name, r) end },
            } or nil,
            cells = {
                name = name, lvl = tostring(r.lvl or "?"),
                class = UI.ClassIcon(cls, 16) .. (r.spec and (" " .. UI.SpecText(cls, r.spec)) or ""),
                by = UI.ColoredName(r.by), at = r.at and dayText(r.at) or "",
                st = r.st == "waiting" and "Waiting" or (r.st == "invited" and UI.Good() .. "Invited|r" or
                    UI.Hex("muted") .. "Declined|r"),
                wants = wantsText(r),
            },
        }
    end
    function f:Refresh(query)
        local items = {}
        for _, r in ipairs(UI.Recommendations()) do
            local hay = (r.name .. " " .. className(r.class or "WARRIOR") .. " " .. (r.spec or "") .. " " ..
                table.concat(wantsList(r), " ") .. " " .. UI.MemberName(r.by)):lower()
            if not query or query == "" or hay:find(query, 1, true) then items[#items + 1] = r end
        end
        self.table:Fill(items, line, "No recommendations")
    end
    return f
end

local WEEKDAYS = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }
local PACES = { { "casual", "Casual" }, { "steady", "Steady" }, { "hardcore", "Hardcore" } }
local WANTS = { { "raid", "Raiding" }, { "pvp", "PvP" }, { "craft", "Crafting" }, { "social", "Social" } }

local function listText(csv, names, sep)
    local out = {}
    for v in tostring(csv or ""):gmatch("[^,]+") do out[#out + 1] = names[tonumber(v) or v] or v end
    return table.concat(out, sep or "/")
end

local WANT_NAMES, PACE_NAMES = {}, {}
for _, w in ipairs(WANTS) do WANT_NAMES[w[1]] = w[2] end
for _, p in ipairs(PACES) do PACE_NAMES[p[1]] = p[2] end

function UI.ListingHead(d, name)
    local who = (d.cls and className(d.cls) or "") .. (d.lvl and (" " .. d.lvl) or "")
    return (name or "") .. (who ~= "" and (" " .. UI.Hex("dim") .. who .. "|r") or "")
end

function UI.ListingFacts(d)
    local facts = {}
    if d.role then
        facts[#facts + 1] = "Role: " .. (UI.ROLE_TEXT[d.role] or d.role) .. (d.spec and (" (" .. d.spec .. ")") or "")
    end
    if d.nights and d.nights ~= "" then facts[#facts + 1] = "Nights: " .. listText(d.nights, WEEKDAYS) end
    if d.hours and d.hours ~= "" then facts[#facts + 1] = "Hours: " .. d.hours end
    if d.pace then facts[#facts + 1] = "Pace: " .. (PACE_NAMES[d.pace] or d.pace) end
    if d.wants and d.wants ~= "" then facts[#facts + 1] = "Interested in: " .. listText(d.wants, WANT_NAMES) end
    if d.note and d.note ~= "" then facts[#facts + 1] = "Note: \"" .. d.note .. "\"" end
    return facts
end

function UI.ListingText(d, name)
    local lines = { UI.ListingHead(d, name) }
    for _, f in ipairs(UI.ListingFacts(d)) do lines[#lines + 1] = f end
    return table.concat(lines, "\n")
end

function UI.ListingParts(d)
    return {
        role = d.role and ((UI.ROLE_TEXT[d.role] or d.role) .. (d.spec and (" (" .. d.spec .. ")") or "")) or nil,
        nights = d.nights and d.nights ~= "" and listText(d.nights, WEEKDAYS) or nil,
        hours = d.hours ~= "" and d.hours or nil,
        pace = d.pace and (PACE_NAMES[d.pace] or d.pace) or nil,
        wants = d.wants and d.wants ~= "" and listText(d.wants, WANT_NAMES) or nil,
    }
end

function UI:ListingDialog()
    local saved = ns.Lfg:Listing()
    local l = {}
    for k, v in pairs(saved) do l[k] = v end
    l.nights, l.wants = { unpack(saved.nights or {}) }, { unpack(saved.wants or {}) }
    local class = UnitClass and select(2, UnitClass("player")) or "WARRIOR"
    local COL, FIELD = 440, 240
    local dlg = UI:Dialog("Looking for guild", COL + 2 * (UI.DIALOG_PAD + 2), 400)
    local body = dlg.body
    local preview
    local function current()
        return { cls = class, lvl = UnitLevel and UnitLevel("player"), role = l.role, spec = l.spec,
            nights = table.concat(l.nights, ","), hours = l.hours, pace = l.pace, wants = table.concat(l.wants, ","),
            note = l.note }
    end
    local function update() preview:SetText(UI.ListingText(current(), ns:PlayerKey() or "")) end

    local form = UI:Panel(body, "Listing", COL)
    form:SetPoint("TOPLEFT")
    form:SetFieldWidth(FIELD)
    local on = UI.Adopt(CreateFrame("CheckButton", nil, nil, "UICheckButtonTemplate"))
    on:SetSize(24, 24)
    on:SetChecked(l.on)
    form:AddRow("Listed", on, "Recruiters on this realm see it")
    local muted = UI.Hex("muted")
    local role = UI:Dropdown(nil, FIELD, function()
        local out = {}
        for _, r in ipairs(UI.CLASS_ROLES[class] or {}) do out[#out + 1] = { r, UI.ROLE_TEXT[r] } end
        return out
    end, function(v) l.role = v; update() end)
    if l.role then role:SetValue(l.role) else role.text:SetText(muted .. "Pick|r") end
    form:AddRow("Role", role)
    local spec = UI:Dropdown(nil, FIELD, function()
        local out = {}
        for _, s in ipairs(UI.CLASS_SPECS[class] or {}) do out[#out + 1] = { s, UI.SpecText(class, s) } end
        return out
    end, function(v) l.spec = v; update() end)
    if l.spec then spec:SetValue(l.spec) else spec.text:SetText(muted .. "Pick|r") end
    form:AddRow("Main spec", spec)
    local hours = UI:EditBox(nil, nil, FIELD)
    hours:SetText(l.hours or "")
    hours:SetScript("OnTextChanged", function(self) l.hours = self:GetText(); update() end)
    UI.Hint(hours, "8pm to 11pm server time")
    form:AddRow("Raid hours", hours, "Server time")
    local pace = UI:Segment(nil, FIELD, PACES, function(v) l.pace = v; update() end)
    pace:SetSelected(l.pace)
    form:AddRow("Pace", pace)
    local note = UI:EditBox(nil, nil, FIELD)
    note:SetMaxLetters(100)
    note:SetText(l.note or "")
    note:SetScript("OnTextChanged", function(self) l.note = self:GetText(); update() end)
    UI.Hint(note, "A line for recruiters")
    form:AddRow("Note", note)

    local function checkLine(panel, list, step, isOn, onClick)
        local line = CreateFrame("Frame")
        panel:AddFrame(line, 30)
        for i, item in ipairs(list) do
            local cb = UI.Adopt(CreateFrame("CheckButton", nil, line, "UICheckButtonTemplate"))
            cb:SetSize(22, 22)
            cb:SetPoint("LEFT", 6 + (i - 1) * step, 0)
            cb:SetChecked(isOn(i, item) or false)
            UI:Text(line, "GameFontHighlightSmall", type(item) == "table" and item[2] or item)
                :SetPoint("LEFT", cb, "RIGHT", 0, 0)
            cb:SetScript("OnClick", function(self) onClick(i, item, self:GetChecked()) end)
        end
    end

    local nights = UI:Panel(body, "Raid nights", COL)
    nights:SetPoint("TOPLEFT", form, "BOTTOMLEFT", 0, -UI.SECTION_GAP)
    local picked = {}
    for _, n in ipairs(l.nights) do picked[tonumber(n)] = true end
    checkLine(nights, WEEKDAYS, 61, function(i) return picked[i] end, function(i, _, checked)
        picked[i] = checked or nil
        l.nights = {}
        for d = 1, 7 do if picked[d] then l.nights[#l.nights + 1] = d end end
        update()
    end)

    local wants = UI:Panel(body, "Interested in", COL)
    wants:SetPoint("TOPLEFT", nights, "BOTTOMLEFT", 0, -UI.SECTION_GAP)
    local wanted = {}
    for _, w in ipairs(l.wants) do wanted[w] = true end
    checkLine(wants, WANTS, 107, function(_, w) return wanted[w[1]] end, function(_, w, checked)
        wanted[w[1]] = checked or nil
        l.wants = {}
        for _, x in ipairs(WANTS) do if wanted[x[1]] then l.wants[#l.wants + 1] = x[1] end end
        update()
    end)

    local shown = UI:Panel(body, "Preview", COL)
    shown:SetPoint("TOPLEFT", wants, "BOTTOMLEFT", 0, -UI.SECTION_GAP)
    local holder = CreateFrame("Frame")
    shown:AddFrame(holder, 100)
    preview = UI:Text(holder, "GameFontHighlightSmall")
    preview:SetPoint("TOPLEFT", 9, -7)
    preview:SetPoint("RIGHT", -9, 0)
    preview:SetJustifyH("LEFT")
    update()
    local gap = UI.SECTION_GAP
    UI:FitDialogHeight(dlg, form:GetHeight() + nights:GetHeight() + wants:GetHeight() + shown:GetHeight() + 3 * gap)
    UI:DialogButton(dlg, "Save", function()
        local was = saved.on
        l.on = on:GetChecked() and true or false
        for k in pairs(saved) do saved[k] = nil end
        for k, v in pairs(l) do saved[k] = v end
        if l.on then
            ns.Lfg:Update()
            C_Timer.After(2, function() ns.Lfg:Announce() end)
        elseif was then
            ns.Lfg:Retract()
            C_Timer.After(ns.Lfg.LEAVE_DELAY, function() ns.Lfg:Update() end)
        end
        UI:CloseDialog()
        ns:Fire("LFG_UPDATED")
    end)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
end

function UI.GuildListingLines()
    local lines, seen = {}, {}
    local list = {}
    for key, g in pairs(ns.Lfg:Guilds()) do list[#list + 1] = { key = key, g = g } end
    table.sort(list, function(a, b) return a.g.at > b.g.at end)
    for _, item in ipairs(list) do
        local g = item.g
        local d = g.d
        local name = d.g or item.key
        local facts = { "Any role" }
        if not d.open then
            local slots, options = UI.ParseRecruit(d.needs)
            facts[1] = slotsText(math.max(1, slots)) .. (#options > 1 and " for any of" or "")
            for _, n in ipairs(options) do facts[#facts + 1] = optionText(n) end
            if #options == 0 then facts[#facts + 1] = "Any role" end
        end
        if d.nights and d.nights ~= "" then facts[#facts + 1] = "Raid nights: " .. d.nights .. " (guild's time)" end
        local text = name .. "\n" .. table.concat(facts, "\n")
        if not seen[text] then
            seen[text] = true
            local by = g.from and ("Posted by " .. UI.MemberName(g.from)) or nil
            facts[#facts + 1] = by
            lines[#lines + 1] = { text = text, from = g.from, name = name, detail = table.concat(facts, "|n") }
        end
    end
    table.sort(lines, function(a, b) return a.text < b.text end)
    return lines
end

function UI.PlayerListingLines(query)
    local st = Ledger():State()
    local guildNights = {}
    for _, team in pairs(st.teams) do
        for _, n in ipairs(team.nights or {}) do guildNights[n.wd] = true end
    end
    local lines = {}
    for key, p in pairs(ns.Lfg:Players()) do
        local fits = {}
        for v in tostring(p.d.nights or ""):gmatch("[^,]+") do
            local wd = tonumber(v)
            if wd and guildNights[wd] then fits[#fits + 1] = WEEKDAYS[wd] end
        end
        local text = UI.ListingText(p.d, UI.MemberName(key))
        if not query or query == "" or text:lower():find(query, 1, true) then
            local recent = Ledger():Now() - p.at < 900
            lines[#lines + 1] = { text = UI.ListingHead(p.d, UI.MemberName(key)), fit = #fits, tip = text,
                value = #fits > 0 and (UI.Good() .. "Fits " .. table.concat(fits, "/") .. "|r")
                    or "No nights fit",
                click = function(row)
                    local items = { { UI.MemberName(key), nil, title = true },
                        { "Whisper", function()
                            if ChatFrame_SendTell then ChatFrame_SendTell((key:gsub("%-.*$", ""))) end
                        end } }
                    if recent then
                        items[#items + 1] = { "Guild invite", function()
                            UI:InvitePlayer(UI.InviteName(key))
                        end }
                    end
                    UI:Menu(row, items)
                end }
        end
    end
    table.sort(lines, function(a, b)
        if (a.fit > 0) ~= (b.fit > 0) then return a.fit > 0 end
        return a.text < b.text
    end)
    return lines
end
