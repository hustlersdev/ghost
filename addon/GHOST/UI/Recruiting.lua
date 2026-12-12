-- Recruiting has three homes. Officers set the guild's recruiting status on the Officers page: on or off, open to
-- anyone or a list of needs, each a count and a role narrowed to a class and spec if they like. The raid nights a
-- recruit should make are the teams' own schedules, never typed apart from them. Every member reads that status on
-- the Overview. Any member can suggest someone with Recommend Invite on the Roster, and officers invite or decline
-- them from the Officers page's Recommended tab.

local ADDON, ns = ...
local GuildInvite = ns.GuildInvite
local ChatFrame_SendTell = ns.ChatFrame_SendTell
local UI = ns.UI

local function Ledger() return ns.Ledger end

UI.CLASS_SPECS = {
    WARRIOR = { "Arms", "Fury", "Protection" }, PALADIN = { "Holy", "Protection", "Retribution" },
    HUNTER = { "Beast Mastery", "Marksmanship", "Survival" }, ROGUE = { "Assassination", "Combat", "Subtlety" },
    PRIEST = { "Discipline", "Holy", "Shadow" }, SHAMAN = { "Elemental", "Enhancement", "Restoration" },
    MAGE = { "Arcane", "Fire", "Frost" }, WARLOCK = { "Affliction", "Demonology", "Destruction" },
    DRUID = { "Balance", "Feral", "Restoration" },
}
local CLASS_ORDER = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
local PROFESSIONS = { "Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Herbalism", "Leatherworking",
    "Mining", "Skinning", "Tailoring" }

local function className(class)
    return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]) or
        (class:sub(1, 1) .. class:sub(2):lower())
end

------------------------------------------------------------------------------------------------------------
-- Needs, kept as "count:role:class:spec" joined by ";", with "any" for a class or spec left open
------------------------------------------------------------------------------------------------------------

-- An old "damage" need reads as melee or ranged (rule 44): by class where the class has one way to deal damage,
-- else by the spec, and melee when neither says.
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

function UI.JoinNeeds(needs)
    local parts = {}
    for _, n in ipairs(needs) do
        parts[#parts + 1] = string.format("%d:%s:%s:%s", n.count or 1, n.role or "damage", n.class or "any",
            n.spec or "any")
    end
    return table.concat(parts, ";")
end

local function needText(n)
    local who = UI.ROLE_TEXT[n.role] or n.role
    if n.class ~= "any" then
        local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[n.class]
        local name = className(n.class)
        if c then name = string.format("|cff%02x%02x%02x%s|r", c.r * 255, c.g * 255, c.b * 255, name) end
        who = who .. ", " .. (n.spec ~= "any" and (n.spec .. " ") or "") .. name
    end
    return n.count .. " " .. who
end

-- RecruitingStatus is the short state for a section's header: Open, how many are wanted, or Closed.
function UI.RecruitingStatus()
    local r = Ledger() and Ledger():State().recruiting
    if not r or not r.on then return "|cff808080Closed|r" end
    local wanted = 0
    if not r.open then
        for _, n in ipairs(UI.ParseNeeds(r.needs)) do wanted = wanted + (n.count or 0) end
    end
    return UI.Good() .. (wanted > 0 and ("Open, " .. wanted .. " wanted") or "Open") .. "|r"
end

-- RaidNightsText gives the guild's raid nights from its teams' schedules, nights at the same hours together, in
-- week order: "Tue, Thu 8:00 PM-11:00 PM". Nil while no team has a night.
function UI.RaidNightsText()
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
        parts[#parts + 1] = table.concat(days, ", ") .. " " .. UI.Clock(slot.start) .. "-" ..
            UI.Clock((slot.start + slot.len) % 1440)
    end
    return table.concat(parts, "; ")
end

-- RecruitingLines lays the status out as the design's rows: each need on its own line, then the raid nights from
-- the teams' schedules as a label and value. A guild not recruiting gets one dim line.
function UI.RecruitingLines()
    local r = Ledger() and Ledger():State().recruiting
    if not r or not r.on then return { { UI.Hex("muted") .. "Not recruiting|r" } } end
    local lines = {}
    local needs = not r.open and UI.ParseNeeds(r.needs) or {}
    if #needs == 0 then
        lines[1] = { UI.Hex("dim") .. "Looking for|r", "Any role, any class" }
    else
        for _, n in ipairs(needs) do lines[#lines + 1] = { needText(n) } end
    end
    local nights = UI.RaidNightsText() or (UI.Hex("muted") .. "No team nights|r")
    lines[#lines + 1] = { UI.Hex("dim") .. "Raid nights|r", nights }
    return lines
end

------------------------------------------------------------------------------------------------------------
-- The officers' editor
------------------------------------------------------------------------------------------------------------

function UI.BuildRecruitEditor(parent)
    local f = CreateFrame("Frame", nil, parent)
    f:SetAllPoints()
    local bar = UI:SectionBar(f, "Recruiting")
    bar:SetPoint("TOPLEFT")
    bar:SetPoint("TOPRIGHT")
    local draft

    local on = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    on:SetSize(24, 24)
    on:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 4, -6)
    UI:Text(f, "GameFontHighlight", "Recruiting"):SetPoint("LEFT", on, "RIGHT", 2, 0)
    local pub = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    pub:SetSize(24, 24)
    pub:SetPoint("LEFT", on, "RIGHT", 120, 0)
    UI:Text(f, "GameFontHighlight", "List publicly"):SetPoint("LEFT", pub, "RIGHT", 2, 0)
    local kind = UI:Segment(f, 260, { { "open", "Open recruitment" }, { "needs", "Specific needs" } }, function(v)
        draft.open = v == "open"
        f:Changed()
        f:Fill()
    end)
    kind:SetPoint("TOPLEFT", on, "BOTTOMLEFT", 0, -8)

    local rows = {}
    local function needRow(i)
        local r = rows[i]
        if r then return r end
        r = CreateFrame("Frame", nil, f)
        r:SetSize(560, 24)
        r:SetPoint("TOPLEFT", kind, "BOTTOMLEFT", 0, -10 - (i - 1) * 28)
        r.count = UI:EditBox(r, nil, 36, true)
        r.count:SetPoint("LEFT")
        r.count:SetScript("OnTextChanged", function(self)
            local n = draft.needs[r.index]
            if n then
                local count = math.max(1, math.min(40, tonumber(self:GetText()) or 1))
                if count ~= n.count then
                    n.count = count
                    f:Changed()
                end
            end
        end)
        r.role = UI:Dropdown(r, 100, function()
            return { { "tank", "Tank" }, { "healer", "Healer" }, { "melee", "Melee" }, { "ranged", "Ranged" } }
        end, function(v)
            local n = draft.needs[r.index]
            n.role = v
            -- A class that cannot play the new role is cleared, and its spec with it.
            local ok = n.class == "any"
            for _, role in ipairs(UI.CLASS_ROLES[n.class] or {}) do if role == v then ok = true end end
            if not ok then n.class, n.spec = "any", "any" end
            f:Changed()
            f:Fill()
        end)
        r.role:SetPoint("LEFT", r.count, "RIGHT", 8, 0)
        r.class = UI:Dropdown(r, 120, function()
            local out = { { "any", "Any class" } }
            local n = draft.needs[r.index]
            for _, class in ipairs(CLASS_ORDER) do
                for _, role in ipairs(UI.CLASS_ROLES[class]) do
                    if role == (n and n.role) then out[#out + 1] = { class, className(class) } end
                end
            end
            return out
        end, function(v)
            local n = draft.needs[r.index]
            n.class, n.spec = v, "any"
            f:Changed()
            f:Fill()
        end)
        r.class:SetPoint("LEFT", r.role, "RIGHT", 8, 0)
        r.spec = UI:Dropdown(r, 130, function()
            local out = { { "any", "Any spec" } }
            local n = draft.needs[r.index]
            for _, s in ipairs(UI.CLASS_SPECS[n and n.class] or {}) do out[#out + 1] = { s, s } end
            return out
        end, function(v)
            draft.needs[r.index].spec = v
            f:Changed()
        end)
        r.spec:SetPoint("LEFT", r.class, "RIGHT", 8, 0)
        r.remove = UI:Button(r, "–", 24, function()
            table.remove(draft.needs, r.index)
            f:Changed()
            f:Fill()
        end)
        r.remove:SetPoint("LEFT", r.spec, "RIGHT", 8, 0)
        rows[i] = r
        return r
    end
    local add = UI:Button(f, "Add need", 90, function()
        if #draft.needs < 8 then
            draft.needs[#draft.needs + 1] = { count = 1, role = "melee", class = "any", spec = "any" }
            f:Changed()
            f:Fill()
        end
    end)
    -- Raid nights are the teams' own schedules, shown here so officers see what recruits will read.
    local nightsLabel = UI:Text(f, "GameFontNormal", "Raid nights")
    local nights = UI:Text(f, "GameFontHighlight")
    nights:SetJustifyH("LEFT")
    local nightsHint = UI:Text(f, "GameFontDisableSmall", "From the teams' schedules")
    local status = UI:Text(f, "GameFontHighlight")
    local opened
    local save = UI:Button(f, "Save", 90, function()
        -- A recruit.set carries every field. What this form left as it found it goes out as the ledger holds it
        -- now, so an officer's change made meanwhile is kept.
        local form = { on = on:GetChecked() and true or false, open = draft.open,
            needs = UI.JoinNeeds(draft.needs), pub = pub:GetChecked() and true or false }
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

    -- Changed marks an edit not yet saved. The draft is kept while the tab is away, so switching tabs never drops
    -- it; Load only reads the saved status again once nothing is waiting to be saved.
    function f:Changed()
        self.dirty = true
        status:SetText(UI.Hex("warn") .. "Not saved|r")
    end
    on:HookScript("OnClick", function() f:Changed() end)
    pub:HookScript("OnClick", function() f:Changed() end)

    function f:Load()
        local r = Ledger():State().recruiting or {}
        draft = { open = r.open ~= false, needs = UI.ParseNeeds(r.needs) }
        on:SetChecked(r.on or false)
        pub:SetChecked(r.pub or false)
        if self.dirty then status:SetText("") end
        self.dirty = false
        self:Fill()
        opened = { on = r.on or false, open = draft.open, needs = UI.JoinNeeds(draft.needs), pub = r.pub or false }
    end

    function f:Fill()
        kind:SetSelected(draft.open and "open" or "needs")
        local shown = draft.open and 0 or #draft.needs
        for i = 1, math.max(#rows, shown) do
            local r = needRow(i)
            local n = draft.needs[i]
            r:SetShown(i <= shown)
            if i <= shown then
                r.index = i
                r.count:SetText(tostring(n.count))
                r.role:SetValue(n.role)
                r.class:SetValue(n.class)
                r.spec:SetValue(n.spec)
            end
        end
        add:SetShown(not draft.open)
        add:ClearAllPoints()
        add:SetPoint("TOPLEFT", kind, "BOTTOMLEFT", 0, -10 - shown * 28)
        nightsLabel:ClearAllPoints()
        nightsLabel:SetPoint("TOPLEFT", kind, "BOTTOMLEFT", 0, -10 - shown * 28 - (draft.open and 0 or 34))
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

------------------------------------------------------------------------------------------------------------
-- Recommend Invite
------------------------------------------------------------------------------------------------------------

function UI:RecommendDialog()
    local dlg = UI:Dialog("Recommend Invite", 360, 300)
    local body = dlg.body
    local pick = { class = nil, spec = nil, p1 = "N/A", p2 = "N/A" }

    -- The character: each answer on its own row, its name on the left and the box or list lined up on the right.
    local who = UI:Panel(body, "Character", 332)
    who:SetPoint("TOPLEFT")
    local first = UI:EditBox(nil, nil, 150)
    who:AddRow("First name", first, "Required")
    local last = UI:EditBox(nil, nil, 150)
    who:AddRow("Last name", last, "Required")
    local spec
    local class = UI:Dropdown(nil, 156, function()
        local out = {}
        for _, c in ipairs(CLASS_ORDER) do out[#out + 1] = { c, className(c) } end
        return out
    end, function(v)
        pick.class, pick.spec = v, nil
        spec:SetValue(nil)
        spec.text:SetText("|cff777777Pick a class first|r")
        local firstSpec = (UI.CLASS_SPECS[v] or {})[1]
        if firstSpec then
            pick.spec = firstSpec
            spec:SetValue(firstSpec)
        end
    end)
    class.text:SetText("|cff777777Pick|r")
    who:AddRow("Class", class)
    spec = UI:Dropdown(nil, 156, function()
        local out = {}
        for _, sp in ipairs(UI.CLASS_SPECS[pick.class] or {}) do out[#out + 1] = { sp, sp } end
        return out
    end, function(v) pick.spec = v end)
    spec.text:SetText("|cff777777Pick a class first|r")
    who:AddRow("Main spec", spec)
    local level = UI:EditBox(nil, nil, 40, true)
    level:SetMaxLetters(2)
    who:AddRow("Level", level, "1 to 60")

    -- What they would come for, the three side by side, and two professions once Crafting is ticked.
    local wants = UI:Panel(body, "Interested in", 332)
    wants:SetPoint("TOPLEFT", who, "BOTTOMLEFT", 0, -8)
    local line = CreateFrame("Frame")
    local checks = {}
    for i, k in ipairs({ { "raid", "Raiding" }, { "pvp", "PvP" }, { "craft", "Crafting" } }) do
        local cb = CreateFrame("CheckButton", nil, line, "UICheckButtonTemplate")
        cb:SetSize(24, 24)
        cb:SetPoint("LEFT", 6 + (i - 1) * 106, 0)
        UI:Text(line, "GameFontHighlight", k[2]):SetPoint("LEFT", cb, "RIGHT", 2, 0)
        checks[k[1]] = cb
    end
    wants:AddFrame(line, 28)
    local function profChoices(other)
        return function()
            local out = { { "N/A", "N/A" } }
            for _, p in ipairs(PROFESSIONS) do
                if p ~= pick[other] then out[#out + 1] = { p, p } end
            end
            return out
        end
    end
    local profs = CreateFrame("Frame")
    local p1 = UI:Dropdown(profs, 150, profChoices("p2"), function(v) pick.p1 = v end)
    p1:SetPoint("LEFT", 10, 0)
    p1:SetValue("N/A")
    local p2 = UI:Dropdown(profs, 150, profChoices("p1"), function(v) pick.p2 = v end)
    p2:SetPoint("RIGHT", -8, 0)
    p2:SetValue("N/A")
    wants:AddFrame(profs, 28)

    local note = UI:Text(body, "GameFontDisableSmall", "Officers review, credited to " ..
        (UnitName and UnitName("player") or "the recommender") .. " if invited")

    -- The dialog is as tall as what it holds, so it grows when the professions show.
    local function fit()
        local crafting = checks.craft:GetChecked() and true or false
        profs:SetShown(crafting)
        wants:SetHeight(crafting and (24 + 28 + 28 + 4) or (24 + 28 + 4))
        note:ClearAllPoints()
        note:SetPoint("TOPLEFT", wants, "BOTTOMLEFT", 2, -8)
        dlg:SetHeight(34 + who:GetHeight() + 8 + wants:GetHeight() + 30 + 44)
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

------------------------------------------------------------------------------------------------------------
-- Recommendations for officers
------------------------------------------------------------------------------------------------------------

-- Recommendations lists the waiting ones first, newest first, then the decided ones.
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

local function invite(r)
    -- The first name is the character's name in the game; the last name is part of how Forever shows them.
    local name = r.name:match("^(%S+)")
    -- GuildInvite is what /ginvite runs, so it works wherever the slash command does.
    if GuildInvite then
        GuildInvite(name)
    elseif C_GuildInfo and C_GuildInfo.Invite then
        C_GuildInfo.Invite(name)
    end
    UI.Write("rec", { id = r.id, op = "invite" })
end

function UI.WaitingRecommendations()
    local n = 0
    for _, r in pairs(Ledger():State().recs) do
        if r.st == "waiting" then n = n + 1 end
    end
    return n
end

-- InvitePlayer asks an officer for a character name and sends the guild invite, as /ginvite would, and says in
-- chat who was invited, since the game itself answers only when the invite fails.
function UI:InvitePlayer()
    local dlg = UI:Dialog("Invite a player", 300, 120)
    local form = UI:Panel(dlg.body, "Character", 272)
    form:SetPoint("TOPLEFT")
    local box = UI:EditBox(nil, nil, 170)
    form:AddRow("Name", box, "The character's first name, as /ginvite takes it")
    box:SetFocus()
    local function send()
        local name = strtrim(box:GetText() or "")
        if name == "" then return UI:DialogError(dlg, "Name needed") end
        name = name:match("^(%S+)")
        if GuildInvite then
            GuildInvite(name)
        elseif C_GuildInfo and C_GuildInfo.Invite then
            C_GuildInfo.Invite(name)
        end
        ns:Print("Guild invite sent to " .. name)
        UI:CloseDialog()
    end
    box:SetScript("OnEnterPressed", send)
    UI:DialogButton(dlg, "Invite", send)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
    UI:FitDialog(dlg, form)
end

-- RosterRecommendations is the section under the Roster's list where officers invite or decline the players
-- members recommended. It shows only while one waits, and tells the list how much room it takes.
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
                    local craft = { "crafting" }
                    if r.p1 then craft[#craft + 1] = r.p1 end
                    if r.p2 then craft[#craft + 1] = r.p2 end
                    wants[#wants + 1] = table.concat(craft, ", ")
                end
                local cls = r.class or "WARRIOR"
                local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls]
                local name = c and string.format("|cff%02x%02x%02x%s|r", c.r * 255, c.g * 255, c.b * 255, r.name)
                    or r.name
                local parts = { (r.lvl or "?") .. " " .. (r.spec and (r.spec .. " ") or "") .. className(cls) }
                for _, w in ipairs(wants) do parts[#parts + 1] = w end
                parts[#parts + 1] = "by " .. UI.MemberName(r.by)
                row.text:SetText(name .. " |cffa0a0a0" .. table.concat(parts, ", ") .. "|r")
                row.invite:SetScript("OnClick", function() invite(r) end)
                row.decline:SetScript("OnClick", function() UI.Write("rec", { id = r.id, op = "decline" }) end)
            end
        end
        bar.right:SetText(#waiting)
        local height = shown > 0 and (22 + 8 + shown * 28) or 0
        box:SetHeight(math.max(1, height))
        box:SetShown(shown > 0)
        onHeight(height)
    end
    -- The Roster page refreshes the strip when it opens, so nothing is drawn while the window is closed.
    ns.RegisterCallback(box, "LEDGER_UPDATED", function()
        if page:IsVisible() then box:Refresh() end
    end)
    return box
end

-- The Roster's toolbar gets the Recommend Invite button once the page is built.
function UI.AddRecommendButton(toolbar, after)
    local b = UI:Button(toolbar, "Recommend Invite", 130, function() UI:RecommendDialog() end)
    b:SetPoint("RIGHT", after, "LEFT", -16, 0)
    return b
end

------------------------------------------------------------------------------------------------------------
-- Trials
------------------------------------------------------------------------------------------------------------

local function dayText(at)
    local _, m, d = Ledger()._civil(math.floor(at / Ledger().DAY))
    return UI.MONTHS[m]:sub(1, 3) .. " " .. d
end

-- ReasonDialog asks for a reason before an extension or a decline saves. Extend picks a length and shows the new
-- review date; Decline offers to whisper the reason to the trial, ticked to begin with.
local function reasonDialog(key, t, op)
    local dlg = UI:Dialog((op == "extend" and "Extend trial, " or "Decline trial, ") .. UI.MemberName(key), 420,
        op == "extend" and 220 or 200)
    local days = 7
    local dateLine
    if op == "extend" then
        local seg
        seg = UI:Segment(dlg.body, 300, { { 7, "1 week" }, { 14, "2 weeks" }, { 30, "30 days" } }, function(v)
            days = v
            seg:SetSelected(v)
            dateLine:SetText("New review, " .. dayText(t.review + days * Ledger().DAY))
        end)
        seg:SetPoint("TOPLEFT", 4, -4)
        seg:SetSelected(days)
        dateLine = UI:Text(dlg.body, "GameFontHighlight", "New review, " .. dayText(t.review + days * Ledger().DAY))
        dateLine:SetPoint("TOPLEFT", seg, "BOTTOMLEFT", 0, -10)
    end
    local why = UI:EditBox(dlg.body, "Reason", 380)
    why:SetMaxLetters(160)
    why:SetPoint("TOPLEFT", 4, op == "extend" and -76 or -18)
    local whisper
    if op == "decline" then
        whisper = CreateFrame("CheckButton", nil, dlg.body, "UICheckButtonTemplate")
        whisper:SetSize(24, 24)
        whisper:SetPoint("TOPLEFT", why, "BOTTOMLEFT", -4, -8)
        whisper:SetChecked(true)
        UI:Text(dlg.body, "GameFontHighlight", "Whisper the reason"):SetPoint("LEFT", whisper, "RIGHT", 2, 0)
    end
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

-- BuildTrials makes the Trials tab: a sortable table of trials with their numbers, sponsor and dates, and Approve,
-- Extend and Decline on each running one's row, or Keep as Member on a declined one.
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
        sponsor = function(x) return x.t.sponsor and UI.MemberName(x.t.sponsor):lower() or nil end,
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
        local note = ""
        if t.st == "declined" then
            note = (t.why or "") .. (t.endBy and (", " .. UI.MemberName(t.endBy)) or "")
        elseif #t.ext > 0 then
            note = "Extended, " .. (t.ext[#t.ext].why or "")
        end
        local buttons
        if t.st == "running" then
            buttons = {
                { "Decline", function() reasonDialog(key, t, "decline") end },
                { "Extend", function() reasonDialog(key, t, "extend") end },
                { "Approve", function()
                    UI.Write("trial", { m = key, op = "approve" })
                    ns:Print("Promote " .. UI.MemberName(key) .. " to Raider in the guild window")
                end },
            }
        else
            buttons = { { "Keep as Member", function() UI.Write("trial", { m = key, op = "keep" }) end } }
        end
        return { tip = note ~= "" and note or nil, buttons = buttons, cells = {
            name = UI.ColoredName and UI.ColoredName(key) or UI.MemberName(key),
            since = dayText(t.start),
            review = t.st == "declined" and (UI.Bad() .. "Declined|r") or
                (due and (UI.Hex("warn") .. "Due " .. dayText(t.review) .. "|r") or dayText(t.review)),
            sponsor = t.sponsor and UI.MemberName(t.sponsor) or (UI.Hex("muted") .. "None|r"),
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

-- BuildRecommended makes the Recommended tab: the players members suggested, as a sortable table, waiting ones
-- with Invite and Decline on their rows.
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

    local function wantsText(r)
        local wants = {}
        if r.raid then wants[#wants + 1] = "Raiding" end
        if r.pvp then wants[#wants + 1] = "PvP" end
        if r.craft then wants[#wants + 1] = (r.p1 or "Crafting") .. (r.p2 and (", " .. r.p2) or "") end
        return table.concat(wants, ", ")
    end
    local function line(r)
        local cls = r.class or "WARRIOR"
        local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[cls]
        local name = c and string.format("|cff%02x%02x%02x%s|r", c.r * 255, c.g * 255, c.b * 255, r.name) or r.name
        return {
            buttons = r.st == "waiting" and {
                { "Decline", function() UI.Write("rec", { id = r.id, op = "decline" }) end },
                { "Invite", function() invite(r) end },
            } or nil,
            cells = {
                name = name, lvl = tostring(r.lvl or "?"),
                class = (r.spec and (r.spec .. " ") or "") .. className(cls),
                by = UI.MemberName(r.by), at = r.at and dayText(r.at) or "",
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
                wantsText(r) .. " " .. UI.MemberName(r.by)):lower()
            if not query or query == "" or hay:find(query, 1, true) then items[#items + 1] = r end
        end
        self.table:Fill(items, line, "No recommendations")
    end
    return f
end

------------------------------------------------------------------------------------------------------------
-- Looking for guild
------------------------------------------------------------------------------------------------------------

-- Weekdays follow the team nights' numbering, 1 for Sunday.
local WEEKDAYS = { "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }
local PACES = { { "casual", "Casual" }, { "steady", "Steady" }, { "hardcore", "Hardcore" } }
local WANTS = { { "raid", "Raiding" }, { "pvp", "PvP" }, { "craft", "Crafting" }, { "social", "Social" } }

local function listText(csv, names)
    local out = {}
    for v in tostring(csv or ""):gmatch("[^,]+") do out[#out + 1] = names[tonumber(v) or v] or v end
    return table.concat(out, ", ")
end

local WANT_NAMES, PACE_NAMES = {}, {}
for _, w in ipairs(WANTS) do WANT_NAMES[w[1]] = w[2] end
for _, p in ipairs(PACES) do PACE_NAMES[p[1]] = p[2] end

-- ListingText is a listing as a recruiter reads it.
function UI.ListingText(d, name)
    local parts = { name or "", (d.cls and className(d.cls) or "") .. (d.lvl and (" " .. d.lvl) or "") }
    if d.role then parts[#parts + 1] = (UI.ROLE_TEXT[d.role] or d.role) .. (d.spec and (", " .. d.spec) or "") end
    if d.nights and d.nights ~= "" then parts[#parts + 1] = listText(d.nights, WEEKDAYS) end
    if d.hours and d.hours ~= "" then parts[#parts + 1] = d.hours end
    if d.pace then parts[#parts + 1] = PACE_NAMES[d.pace] or d.pace end
    if d.wants and d.wants ~= "" then parts[#parts + 1] = listText(d.wants, WANT_NAMES) end
    if d.note and d.note ~= "" then parts[#parts + 1] = "\"" .. d.note .. "\"" end
    local out = {}
    for _, p in ipairs(parts) do if p ~= "" then out[#out + 1] = p end end
    return table.concat(out, ", ")
end

-- ListingParts splits a listing into the rows the Overview shows: role, nights, hours, pace and interests.
function UI.ListingParts(d)
    return {
        role = d.role and ((UI.ROLE_TEXT[d.role] or d.role) .. (d.spec and (", " .. d.spec) or "")) or nil,
        nights = d.nights and d.nights ~= "" and listText(d.nights, WEEKDAYS) or nil,
        hours = d.hours ~= "" and d.hours or nil,
        pace = d.pace and (PACE_NAMES[d.pace] or d.pace) or nil,
        wants = d.wants and d.wants ~= "" and listText(d.wants, WANT_NAMES) or nil,
    }
end

function UI:ListingDialog()
    -- The form edits a copy, so Cancel or Escape leaves the saved listing as it was.
    local saved = ns.Lfg:Listing()
    local l = {}
    for k, v in pairs(saved) do l[k] = v end
    l.nights, l.wants = { unpack(saved.nights or {}) }, { unpack(saved.wants or {}) }
    local class = UnitClass and select(2, UnitClass("player")) or "WARRIOR"
    local dlg = UI:Dialog("Looking for guild", 520, 400)
    local body = dlg.body
    local preview
    local function current()
        return { cls = class, lvl = UnitLevel and UnitLevel("player"), role = l.role, spec = l.spec,
            nights = table.concat(l.nights, ","), hours = l.hours, pace = l.pace, wants = table.concat(l.wants, ","),
            note = l.note }
    end
    local function update() preview:SetText(UI.ListingText(current(), UnitName and UnitName("player") or "")) end

    local on = CreateFrame("CheckButton", nil, body, "UICheckButtonTemplate")
    on:SetSize(24, 24)
    on:SetPoint("TOPLEFT", 0, 0)
    on:SetChecked(l.on)
    UI:Text(body, "GameFontHighlight", "Listed, recruiters on this realm see it"):SetPoint("LEFT", on, "RIGHT", 2, 0)
    local role = UI:Dropdown(body, 120, function()
        local out = {}
        for _, r in ipairs(UI.CLASS_ROLES[class] or {}) do out[#out + 1] = { r, UI.ROLE_TEXT[r] } end
        return out
    end, function(v) l.role = v; update() end)
    role:SetPoint("TOPLEFT", on, "BOTTOMLEFT", 4, -10)
    if l.role then role:SetValue(l.role) else role.text:SetText("Role") end
    local spec = UI:Dropdown(body, 140, function()
        local out = {}
        for _, s in ipairs(UI.CLASS_SPECS[class] or {}) do out[#out + 1] = { s, s } end
        return out
    end, function(v) l.spec = v; update() end)
    spec:SetPoint("LEFT", role, "RIGHT", 10, 0)
    if l.spec then spec:SetValue(l.spec) else spec.text:SetText("Main spec") end

    local nightsLabel = UI:Text(body, "GameFontNormal", "Raid nights")
    nightsLabel:SetPoint("TOPLEFT", role, "BOTTOMLEFT", 0, -12)
    local picked = {}
    for _, n in ipairs(l.nights) do picked[tonumber(n)] = true end
    for i, day in ipairs(WEEKDAYS) do
        local cb = CreateFrame("CheckButton", nil, body, "UICheckButtonTemplate")
        cb:SetSize(22, 22)
        cb:SetPoint("TOPLEFT", nightsLabel, "BOTTOMLEFT", (i - 1) * 66, -2)
        cb:SetChecked(picked[i] or false)
        UI:Text(body, "GameFontHighlightSmall", day):SetPoint("LEFT", cb, "RIGHT", 0, 0)
        cb:SetScript("OnClick", function(self)
            picked[i] = self:GetChecked() or nil
            l.nights = {}
            for d = 1, 7 do if picked[d] then l.nights[#l.nights + 1] = d end end
            update()
        end)
    end
    local hours = UI:EditBox(body, "Raid hours, server time", 200)
    hours:SetPoint("TOPLEFT", nightsLabel, "BOTTOMLEFT", 4, -46)
    hours:SetText(l.hours or "")
    hours:SetScript("OnTextChanged", function(self) l.hours = self:GetText(); update() end)
    local pace = UI:Segment(body, 240, PACES, function(v) l.pace = v; update() end)
    pace:SetPoint("LEFT", hours, "RIGHT", 16, 0)
    pace:SetSelected(l.pace)
    local wanted = {}
    for _, w in ipairs(l.wants) do wanted[w] = true end
    for i, w in ipairs(WANTS) do
        local cb = CreateFrame("CheckButton", nil, body, "UICheckButtonTemplate")
        cb:SetSize(22, 22)
        cb:SetPoint("TOPLEFT", hours, "BOTTOMLEFT", -4 + (i - 1) * 110, -10)
        cb:SetChecked(wanted[w[1]] or false)
        UI:Text(body, "GameFontHighlightSmall", w[2]):SetPoint("LEFT", cb, "RIGHT", 0, 0)
        cb:SetScript("OnClick", function(self)
            wanted[w[1]] = self:GetChecked() or nil
            l.wants = {}
            for _, x in ipairs(WANTS) do if wanted[x[1]] then l.wants[#l.wants + 1] = x[1] end end
            update()
        end)
    end
    local note = UI:EditBox(body, "Note", 460)
    note:SetMaxLetters(100)
    note:SetPoint("TOPLEFT", hours, "BOTTOMLEFT", 0, -52)
    note:SetText(l.note or "")
    note:SetScript("OnTextChanged", function(self) l.note = self:GetText(); update() end)
    preview = UI:Text(body, "GameFontHighlightSmall")
    preview:SetPoint("TOPLEFT", note, "BOTTOMLEFT", 0, -12)
    preview:SetPoint("RIGHT", -4, 0)
    preview:SetJustifyH("LEFT")
    update()
    UI:DialogButton(dlg, "Save", function()
        local was = saved.on
        l.on = on:GetChecked() and true or false
        for k in pairs(saved) do saved[k] = nil end
        for k, v in pairs(l) do saved[k] = v end
        if l.on then
            ns.Lfg:Join()
            C_Timer.After(2, function() ns.Lfg:Announce() end)
        elseif was then
            -- Taking the listing down tells recruiters now, not when it would have aged out.
            ns.Lfg:Retract()
        end
        UI:CloseDialog()
        ns:Fire("LFG_UPDATED")
    end)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
end

-- GuildListingLines lists the guilds recruiting publicly, for a player in no guild, each a click from a whisper.
function UI.GuildListingLines()
    local lines = {}
    for name, g in pairs(ns.Lfg:Guilds()) do
        local d = g.d
        local text = name .. ", " .. (d.open and "any role" or "")
        if not d.open then
            local needs = {}
            for _, n in ipairs(UI.ParseNeeds(d.needs)) do needs[#needs + 1] = needText(n) end
            text = text .. table.concat(needs, ", ")
        end
        if d.nights and d.nights ~= "" then text = text .. ", " .. d.nights .. ", guild's time" end
        lines[#lines + 1] = { text = text, from = g.from, name = name, detail = text:sub(#name + 4) }
    end
    table.sort(lines, function(a, b) return a.text < b.text end)
    return lines
end

-- PlayerListingLines lists the players looking for a guild for officers, those who can make one of the guild's
-- raid nights first, each with which nights they can make.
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
            lines[#lines + 1] = { text = text, fit = #fits,
                value = #fits > 0 and (UI.Good() .. "Fits " .. table.concat(fits, ", ") .. "|r") or "No nights fit",
                click = function(row)
                    local items = { { UI.MemberName(key), nil, title = true },
                        { "Whisper", function()
                            if ChatFrame_SendTell then ChatFrame_SendTell((key:gsub("%-.*$", ""))) end
                        end } }
                    if recent then
                        items[#items + 1] = { "Guild invite", function()
                            if GuildInvite then GuildInvite((key:gsub("%-.*$", ""))) end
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
