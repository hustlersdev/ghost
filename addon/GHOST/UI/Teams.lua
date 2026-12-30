local ADDON, ns = ...
local GetItemInfo = ns.GetItemInfo
local GetItemQualityColor = ns.GetItemQualityColor
local UI = ns.UI
local Ledger

local LIST_WIDTH = 170
local ROW_HEIGHT = 18
local LOOT_WHO_WIDTH, LOOT_HOW_WIDTH = 110, 84
local STANDING = { active = "Active", reserve = "Standby", bench = "Bench" }
local DASH = "–"

local page, list, detail
local listFold
local listRows, memberRows, requestRows, logRows, lootRows, classChips = {}, {}, {}, {}, {}, {}
local lowerView = "loot"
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

local OFFLINE_FADE = 0.4

local function rgb(code)
    return tonumber(code:sub(5, 6), 16) / 255, tonumber(code:sub(7, 8), 16) / 255, tonumber(code:sub(9, 10), 16) / 255
end
local function light(key)
    local m = ns.Roster and ns.Roster:Get(key)
    if not m then return 0.5, 0.5, 0.5 end
    local days = m.online and 0 or (m.lastOnline or 0) / 86400
    return rgb(days < 3 and UI.Good() or (days <= 14 and UI.Mid() or UI.Bad()))
end

local function nextNight(teamId)
    local now = Ledger:Now()
    for _, ev in ipairs(Ledger:Events(today(), 28)) do
        if ev.team == teamId and not ev.cancelled and ev.at >= now then return ev end
    end
    return nil
end

local function whenText(at)
    at = Ledger:GuildTime(at)
    local days = math.floor(at / Ledger.DAY)
    local wd = Ledger._weekday(days)
    local _, m, d = Ledger._civil(days)
    local clock = UI.Clock((at % Ledger.DAY) / 60)
    return UI.WEEKDAYS_SHORT[wd] .. " " .. d .. " " .. UI.MONTHS[m]:sub(1, 3) .. " at " .. clock
end

local function add(kind, data)
    if not Ledger:Add(kind, data) then
        ns:Print("Not allowed")
        return false
    end
    return true
end

local gradient = UI.Gradient

local BANNERS = {}
local PLAIN_BANNER = { 0.09, 0.08, 0.06, 0.2, 0.18, 0.14 }

local COLOUR_BANNERS = {
    { "crimson", "Crimson", 0.12, 0.02, 0.02, 0.55, 0.08, 0.06 },
    { "ember", "Ember", 0.14, 0.05, 0.01, 0.62, 0.28, 0.04 },
    { "gold", "Gold", 0.12, 0.09, 0.02, 0.6, 0.47, 0.12 },
    { "emerald", "Emerald", 0.02, 0.1, 0.04, 0.1, 0.45, 0.2 },
    { "teal", "Teal", 0.02, 0.09, 0.1, 0.06, 0.4, 0.42 },
    { "azure", "Azure", 0.02, 0.05, 0.14, 0.1, 0.3, 0.62 },
    { "violet", "Violet", 0.07, 0.03, 0.12, 0.36, 0.16, 0.55 },
    { "rose", "Rose", 0.12, 0.03, 0.07, 0.58, 0.18, 0.36 },
    { "frost", "Frost", 0.08, 0.1, 0.13, 0.5, 0.6, 0.7 },
    { "shadow", "Shadow", 0.02, 0.02, 0.03, 0.16, 0.16, 0.2 },
}
for _, c in ipairs(COLOUR_BANNERS) do BANNERS[c[2]] = { c[3], c[4], c[5], c[6], c[7], c[8] } end

local BANNER_PRESETS = { { "auto", "First raid night" }, { "plain", "Plain" } }
for _, c in ipairs(COLOUR_BANNERS) do BANNER_PRESETS[#BANNER_PRESETS + 1] = { c[1], c[2] } end

local function clearable(text)
    text = strtrim(text or "")
    return text ~= "" and text or " "
end

local function bannerRaid(team)
    for _, b in ipairs(BANNER_PRESETS) do
        if b[1] ~= "auto" and b[1] == team.banner then return b[1] == "plain" and "Plain" or b[2] end
    end
    if type(team.banner) == "string" and team.banner ~= "" and team.banner ~= "auto" then return team.banner end
    return team.nights and team.nights[1] and team.nights[1].raid
end

local function bannerChoices(current)
    local out = { BANNER_PRESETS[1] }
    local listed = {}
    for _, name in ipairs(UI.KnownRaids and UI.KnownRaids() or {}) do
        if #name <= 16 and not BANNERS[name] then
            listed[name] = true
            out[#out + 1] = { name, name .. " art" }
        end
    end
    if type(current) == "string" and #current > 0 and not listed[current] then
        local preset = false
        for _, b in ipairs(BANNER_PRESETS) do if b[1] == current then preset = true end end
        if not preset then out[#out + 1] = { current, current .. " art" } end
    end
    for i = 2, #BANNER_PRESETS do out[#out + 1] = BANNER_PRESETS[i] end
    return out
end

local function bannerArt(raid)
    if type(raid) ~= "string" or raid == "" or BANNERS[raid] or not ns.Art then return nil end
    return ns.Art.Banner(raid)
end

local EFFECTS = {
    { kind = "buff", spell = 6673, name = "Battle Shout", what = "Attack power", class = "WARRIOR" },
    { kind = "buff", spell = 1459, name = "Arcane Intellect", what = "Intellect", class = "MAGE" },
    { kind = "buff", spell = 1243, name = "Power Word: Fortitude", what = "Stamina", class = "PRIEST" },
    { kind = "buff", spell = 14752, name = "Divine Spirit", what = "Spirit", class = "PRIEST" },
    { kind = "buff", spell = 976, name = "Shadow Protection", what = "Shadow resistance", class = "PRIEST" },
    { kind = "buff", spell = 1126, name = "Mark of the Wild", what = "Armor, stats and resistances", class = "DRUID" },
    { kind = "buff", spell = 17007, name = "Leader of the Pack", what = "Melee and ranged crit", class = "DRUID",
        talent = true, roles = { tank = true, melee = true }, note = "Feral druids in Cat or Bear Form" },
    { kind = "buff", spell = 24907, name = "Moonkin Aura", what = "Spell crit", class = "DRUID", talent = true,
        roles = { ranged = true }, note = "Balance druids in Moonkin Form" },
    { kind = "buff", spell = 19506, name = "Trueshot Aura", what = "Ranged attack power", class = "HUNTER",
        talent = true },
    { kind = "buff", spell = 6307, name = "Blood Pact", what = "Stamina", class = "WARLOCK" },
    { kind = "buff", spell = 6201, name = "Healthstones", what = "Healing", class = "WARLOCK" },
    { kind = "buff", spell = 8075, name = "Strength of Earth Totem", what = "Strength", class = "SHAMAN" },
    { kind = "buff", spell = 8835, name = "Grace of Air Totem", what = "Agility", class = "SHAMAN" },
    { kind = "buff", spell = 8512, name = "Windfury Totem", what = "Extra melee attack", class = "SHAMAN" },
    { kind = "buff", spell = 5675, name = "Mana Spring Totem", what = "Mana regen", class = "SHAMAN" },
    { kind = "buff", spell = 8184, name = "Fire Resistance Totem", what = "Fire resistance", class = "SHAMAN" },
    { kind = "buff", spell = 8181, name = "Frost Resistance Totem", what = "Frost resistance", class = "SHAMAN" },
    { kind = "buff", spell = 10595, name = "Nature Resistance Totem", what = "Nature resistance", class = "SHAMAN" },
    { kind = "buff", spell = 19740, name = "Blessing of Might", what = "Attack power", class = "PALADIN", each = true },
    { kind = "buff", spell = 19742, name = "Blessing of Wisdom", what = "Mana regen", class = "PALADIN", each = true },
    { kind = "buff", spell = 20217, name = "Blessing of Kings", what = "All stats", class = "PALADIN", each = true },
    { kind = "buff", spell = 1038, name = "Salvation", what = "Less threat", class = "PALADIN" },
    { kind = "buff", spell = 465, name = "Devotion Aura", what = "Armor", class = "PALADIN" },
    { kind = "debuff", spell = 7386, name = "Sunder Armor", what = "Reduced armor", class = "WARRIOR" },
    { kind = "debuff", spell = 1160, name = "Demoralizing Shout", what = "Reduced melee attack power",
        class = "WARRIOR" },
    { kind = "debuff", spell = 6343, name = "Thunder Clap", what = "Slower attacks", class = "WARRIOR" },
    { kind = "debuff", spell = 8647, name = "Expose Armor", what = "Reduced armor", class = "ROGUE" },
    { kind = "debuff", spell = 770, name = "Faerie Fire", what = "Reduced armor", class = "DRUID" },
    { kind = "debuff", spell = 99, name = "Demoralizing Roar", what = "Reduced melee attack power", class = "DRUID" },
    { kind = "debuff", spell = 1130, name = "Hunter's Mark", what = "Ranged attack power", class = "HUNTER" },
    { kind = "debuff", spell = 704, name = "Curse of Recklessness", what = "Reduced armor", class = "WARLOCK" },
    { kind = "debuff", spell = 1490, name = "Curse of the Elements", what = "Magic damage taken", class = "WARLOCK" },
    { kind = "debuff", spell = 20186, name = "Judgement of Wisdom", what = "Mana back to attackers",
        class = "PALADIN", iconSpells = { 20166, 20271 } },
    { kind = "debuff", spell = 21183, name = "Judgement of the Crusader", what = "Holy damage taken",
        class = "PALADIN", iconSpells = { 21082, 20271 } },
}
UI.RAID_EFFECTS = EFFECTS

local function spellIcon(id)
    if C_Spell and C_Spell.GetSpellTexture then return C_Spell.GetSpellTexture(id) end
    if GetSpellTexture then return GetSpellTexture(id) end
    return nil
end

local function buffCasters(team)
    local byClass = {}
    for key, standing in pairs(team.members) do
        local m = standing == "active" and ns.Roster and ns.Roster:Get(key)
        if m and m.class then
            byClass[m.class] = byClass[m.class] or {}
            table.insert(byClass[m.class], key)
        end
    end
    for _, keys in pairs(byClass) do table.sort(keys, function(a, b) return UI.MemberName(a) < UI.MemberName(b) end) end
    local out, used = {}, {}
    for _, b in ipairs(EFFECTS) do
        local keys = byClass[b.class] or {}
        local who
        if b.each then
            used[b.class] = (used[b.class] or 0) + 1
            who = keys[used[b.class]]
        elseif b.roles then
            for _, key in ipairs(keys) do
                if b.roles[UI.MainRole(key) or ""] then
                    who = key
                    break
                end
            end
        else
            who = keys[1]
        end
        out[#out + 1] = { buff = b, key = who or false }
    end
    return out
end
UI.BuffCasters = buffCasters

local function newTeamDialog()
    local FIELD = 170
    local dlg = UI:Dialog("New team", 380, 170)
    local form = UI:Panel(dlg.body, "Team", 352)
    form:SetPoint("TOPLEFT")
    form:SetFieldWidth(FIELD)
    local name = UI:EditBox(nil, nil, FIELD)
    name:SetMaxLetters(32)
    UI.Hint(name, "Shown in the team list")
    form:AddRow("Name", name)
    local sizeValue = 20
    local size = UI:Dropdown(nil, FIELD, function()
        local out = {}
        for _, n in ipairs({ 5, 10, 15, 20, 25, 40 }) do out[#out + 1] = { n, n .. " players" } end
        return out
    end, function(v) sizeValue = v end)
    size:SetValue(sizeValue)
    form:AddRow("Size", size)
    form:AddRow("Leader", UI:Text(form, "GameFontHighlight", UI.ColoredName(me())), "Passed from Team settings")
    UI:FitDialog(dlg, form)
    UI:DialogError(dlg, "")
    UI:DialogButton(dlg, "Create", function()
        local n = strtrim(name:GetText() or "")
        if n == "" then return UI:DialogError(dlg, "Name needed") end
        local id = Ledger:NewId("t")
        if add("team.create", { id = id, name = n, size = sizeValue, leader = me() }) then
            selectedTeam = id
            UI:CloseDialog()
            refresh()
        else
            UI:DialogError(dlg, "Officers only")
        end
    end)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
end

UI.RAIDS = ns.RAIDS

function UI.KnownRaids()
    local seen, out = {}, {}
    for _, r in ipairs(UI.RAIDS) do
        seen[r.name] = true
        out[#out + 1] = r.name
    end
    local listed = #out
    local others = {}
    local function addOther(name)
        if type(name) == "string" and name ~= "" and not seen[name] then
            seen[name] = true
            others[#others + 1] = name
        end
    end
    for _, team in pairs(ns.Ledger:State().teams) do
        for _, night in ipairs(team.nights or {}) do addOther(night.raid) end
    end
    for name in pairs(ns.db and ns.db.raidsSeen or {}) do addOther(name) end
    table.sort(others)
    for i, name in ipairs(others) do out[listed + i] = name end
    return out
end

ns:On("PLAYER_ENTERING_WORLD", function()
    if not (GetInstanceInfo and ns.db) then return end
    local name, kind = GetInstanceInfo()
    if kind == "raid" and type(name) == "string" and name ~= "" then
        ns.db.raidsSeen = ns.db.raidsSeen or {}
        ns.db.raidsSeen[name] = true
    end
end)

function UI.RaidBox(parent, width, value, onChange)
    local box = UI:EditBox(parent, nil, width)
    box:SetMaxLetters(40)
    box:SetText(value or "")
    if box.SetTextInsets then box:SetTextInsets(6, 22, 0, 0) end
    box:SetScript("OnTextChanged", function(self) onChange(strtrim(self:GetText() or "")) end)
    local arrow = CreateFrame("Button", nil, box)
    arrow:SetSize(16, 16)
    arrow:SetPoint("RIGHT", box, "RIGHT", -3, 0)
    local tex = arrow:CreateTexture(nil, "ARTWORK")
    tex:SetAllPoints()
    tex:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
    tex:SetRotation(-math.pi / 2)
    arrow:SetHighlightTexture("Interface\\Buttons\\UI-Listbox-Highlight2", "ADD")
    arrow:SetScript("OnClick", function(self)
        local current = strtrim(box:GetText() or "")
        local items = { { "Any raid", function() box:SetText("") end, checked = current == "" } }
        for _, name in ipairs(UI.KnownRaids()) do
            local size
            for _, r in ipairs(UI.RAIDS) do if r.name == name then size = r.size end end
            local label = size and (name .. " (" .. size .. ")") or name
            items[#items + 1] = { label, function() box:SetText(name) end, checked = current == name }
        end
        UI:Menu(self, items)
    end)
    box.arrow = arrow
    return box
end

local function hourChoices()
    local out = {}
    for h = 1, 6 do out[#out + 1] = { h * 60, h == 1 and "1 hour" or (h .. " hours") } end
    return out
end

local function nightColumns()
    local starts = (ns.char and ns.char.clock24) and 91 or 144
    local length = 127 + starts + 10
    return { { "Day", 9, 110 }, { "Starts", 127, starts }, { "Length", length, 92 }, { "Raid", length + 102, 0 } }
end

local function nightHeader()
    local head = CreateFrame("Frame")
    for _, col in ipairs(nightColumns()) do
        local label = UI:Text(head, "GameFontDisableSmall", col[1])
        label:SetPoint("BOTTOMLEFT", col[2], 2)
    end
    return head
end

local function nightRow(night, onRemove)
    local row = CreateFrame("Frame")
    row.stripe = row:CreateTexture(nil, "BACKGROUND")
    row.stripe:SetAllPoints()
    UI.Shade(row.stripe, "band")
    local wd, start = night.wd or 7, night.start or 20 * 60
    if night.wd then wd, start = Ledger:NightInGuildTime(wd, start) end
    row.night = { wd = wd, start = start, len = night.len or 180, raid = night.raid or "" }
    local function weekdays()
        local out = {}
        for i, label in ipairs(UI.WEEKDAYS) do out[#out + 1] = { i, label } end
        return out
    end
    local cols = nightColumns()
    local parts = {
        UI:Dropdown(row, cols[1][3], weekdays, function(v) row.night.wd = v end),
        UI:TimePicker(row, function(v) row.night.start = v end),
        UI:Dropdown(row, cols[3][3], hourChoices, function(v) row.night.len = v end),
        UI.RaidBox(row, 120, row.night.raid, function(v) row.night.raid = v end),
    }
    local values = { row.night.wd, row.night.start, row.night.len }
    for i, d in ipairs(parts) do
        d:SetPoint("LEFT", cols[i][2], 0)
        if values[i] ~= nil then d:SetValue(values[i]) end
    end
    if not parts[3].text:GetText() or parts[3].text:GetText() == "" then
        parts[3].text:SetText(math.floor(row.night.len / 60 + 0.5) .. " hours")
    end
    local remove = UI:IconButton(row, UI.ICON_NO, 16, "Remove night", onRemove)
    remove:SetPoint("RIGHT", -9, 0)
    parts[4]:SetPoint("RIGHT", remove, "LEFT", -8, 0)
    return row
end

local function numberBox(value)
    local box = UI:EditBox(nil, nil, 40, true)
    box:SetMaxLetters(2)
    box:SetText(tostring(value or 0))
    box:SetJustifyH("CENTER")
    return box
end

local function pairRow(panel, striped, cells)
    local row = CreateFrame("Frame")
    if striped then
        local stripe = row:CreateTexture(nil, "BACKGROUND")
        stripe:SetAllPoints()
        UI.Shade(stripe, "band")
    end
    local half = (panel:GetWidth() - 2) / 2
    for i, cell in ipairs(cells) do
        local x = (i - 1) * half
        local label = UI:Text(row, "GameFontNormal", cell[1])
        label:SetPoint("LEFT", x + 8, 0)
        cell[2]:SetParent(row)
        cell[2]:ClearAllPoints()
        cell[2]:SetPoint("RIGHT", row, "LEFT", x + half - 10, 0)
        if cell[3] then
            local hit = CreateFrame("Frame", nil, row)
            hit:SetPoint("LEFT", x, 0)
            hit:SetSize(half - 60, 26)
            hit:EnableMouse(true)
            hit:SetScript("OnEnter", function(self)
                ns.TipOwner(self)
                GameTooltip:SetText(cell[1], 1, 1, 1)
                GameTooltip:AddLine(cell[3], 1, 0.82, 0, true)
                GameTooltip:Show()
            end)
            hit:SetScript("OnLeave", GameTooltip_Hide)
        end
    end
    panel:AddFrame(row, 26)
    return row
end

local function settingsDialog(team)
    local isLeader = Ledger:LeadsTeam(team.id)
    local isMain = team.leader == me()
    local COL, GAP, FIELD = 320, 16, 170
    local WIDTH = COL * 2 + GAP + 2 * (UI.DIALOG_PAD + 2)
    local dlg = UI:Dialog("Team settings: " .. team.name, WIDTH, 400)
    local body = dlg.body

    local teamPanel = UI:Panel(body, "Team", COL)
    teamPanel:SetPoint("TOPLEFT")
    teamPanel:SetFieldWidth(FIELD)
    local name = UI:EditBox(nil, nil, FIELD)
    name:SetMaxLetters(32)
    name:SetText(team.name)
    local sizeValue = team.size
    local size = UI:Dropdown(nil, 120, function()
        local out = {}
        for _, n in ipairs({ 5, 10, 15, 20, 25, 40 }) do out[#out + 1] = { n, n .. " players" } end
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
    local coleads = team.coleads or {}
    local function reopen()
        UI:CloseDialog()
        refresh()
        local fresh = Ledger:State().teams[team.id]
        if fresh and Ledger:RunsTeam(team.id) then settingsDialog(fresh) end
    end
    local function passLead(key)
        UI:Confirm("Pass lead", "Make " .. UI.MemberName(key) .. " the Leader of " .. team.name .. "?|n"
            .. "The Leader is the raid leader and organizer of the team's events.|n"
            .. "The old Leader stays on as a co-leader.", "Pass lead", function()
            if not team.officers[key] then add("team.officer", { id = team.id, m = key, on = true }) end
            add("team.lead", { id = team.id, to = key })
            reopen()
        end)
    end
    local leadPanel = UI:Panel(body, "Leadership", COL)
    leadPanel:SetPoint("TOPLEFT", teamPanel, "BOTTOMLEFT", 0, -UI.SECTION_GAP)
    leadPanel:SetFieldWidth(110)
    if isLeader then
        UI.PanelButton(leadPanel, "Add", function()
            UI:PickMembers({
                title = "Team officers: " .. team.name,
                action = "Make officer",
                exclude = function(m)
                    return not team.members[m.key] or m.key == team.leader or team.officers[m.key] ~= nil
                end,
                onPick = function(keys)
                    for _, key in ipairs(keys) do add("team.officer", { id = team.id, m = key, on = true }) end
                    reopen()
                end,
                onCancel = function() settingsDialog(Ledger:State().teams[team.id]) end,
            })
        end)
    end
    local ROLE_TIP = {
        Leader = "Raid leader and organizer of the team's events",
        ["Co-leader"] = "Every permission the Leader has",
        Officer = "Approves requests, adds and removes members and can run loot",
    }
    local function menuFor(key, role)
        local items = {}
        if role == "Leader" then return items end
        local mine = key == me()
        if isMain then
            items[#items + 1] = { "Make Leader", function() passLead(key) end }
        end
        if role == "Officer" and isLeader then
            items[#items + 1] = { "Make co-leader", function()
                if add("team.colead", { id = team.id, m = key, on = true }) then reopen() end
            end }
            items[#items + 1] = { "Remove officer", function()
                if add("team.officer", { id = team.id, m = key }) then reopen() end
            end }
        elseif role == "Co-leader" and (isMain or mine) then
            items[#items + 1] = { mine and "Step down to officer" or "Make officer", function()
                if add("team.colead", { id = team.id, m = key }) then reopen() end
            end }
            items[#items + 1] = { mine and "Step down to member" or "Remove from leadership", function()
                if add("team.officer", { id = team.id, m = key }) then reopen() end
            end }
        end
        return items
    end
    local function leadRow(key, role)
        local row = leadPanel:AddRow(UI.ColoredName(key), UI:Text(leadPanel, role == "Officer" and "GameFontHighlight"
            or "GameFontNormal", role))
        local items = isLeader and menuFor(key, role) or {}
        row:EnableMouse(true)
        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        UI.HoverTint(hl, key)
        UI.NameHover(row, function(self)
            ns.TipOwner(self)
            GameTooltip:SetText(UI.MemberName(key), 1, 1, 1)
            GameTooltip:AddLine(role, 1, 0.82, 0)
            GameTooltip:AddLine(ROLE_TIP[role], 1, 1, 1, true)
            if #items > 0 then GameTooltip:AddLine("Click for options", 0.6, 0.6, 0.6) end
            GameTooltip:Show()
        end, row.label)
        row:SetScript("OnMouseUp", function(self)
            if #items == 0 then return end
            GameTooltip:Hide()
            local menu = { { UI.MemberName(key), nil, title = true } }
            for _, item in ipairs(items) do menu[#menu + 1] = item end
            UI:Menu(self, menu)
        end)
    end
    leadRow(team.leader, "Leader")
    local coKeys, officerKeys = {}, {}
    for key in pairs(coleads) do
        if team.members[key] and key ~= team.leader then coKeys[#coKeys + 1] = key end
    end
    for key in pairs(team.officers or {}) do
        if not coleads[key] and key ~= team.leader then officerKeys[#officerKeys + 1] = key end
    end
    local byName = function(a, b) return UI.MemberName(a) < UI.MemberName(b) end
    table.sort(coKeys, byName)
    table.sort(officerKeys, byName)
    for _, key in ipairs(coKeys) do leadRow(key, "Co-leader") end
    for _, key in ipairs(officerKeys) do leadRow(key, "Officer") end
    if isLeader then
        leadPanel:AddNote(#coKeys + #officerKeys > 0 and "Click a name to change their role"
            or "Add picks team officers")
    end

    local nightsPanel = UI:Panel(body, "Raid nights", COL * 2 + GAP)
    local rows = {}
    local addButton = UI.PanelButton(nightsPanel, "Add night")

    local lootPanel = UI:Panel(body, "Loot", COL)
    lootPanel:SetPoint("TOPLEFT", teamPanel, "TOPRIGHT", GAP, 0)
    lootPanel:SetFieldWidth(FIELD)
    local own = team.lootRule or {}
    local guildRule = Ledger:State().lootRule
    local function systemName(rule, plus)
        if rule == "msos" and plus then return "MS > OS +1" end
        return UI.RULE_NAMES[rule] or "MS > OS"
    end
    local ruleValue = "guild"
    if own.rule then ruleValue = (own.rule == "msos" and own.plusOne == "on") and "msos1" or own.rule end
    local layout
    local rulePick = UI:Dropdown(nil, FIELD, function()
        return { { "guild", "Guild's (" .. systemName(guildRule.rule, guildRule.plusOne == "on") .. ")" },
            { "msos", "MS > OS" }, { "msos1", "MS > OS +1" }, { "sr", "Soft reserve" }, { "dkp", "DKP" } }
    end, function(v)
        ruleValue = v
        layout()
    end)
    rulePick:SetValue(ruleValue)
    local srValue = team.srMax or 1
    local srPick = UI:Dropdown(nil, FIELD, function()
        return { { 1, "1 item" }, { 2, "2 items" }, { 3, "3 items" } }
    end,
        function(v) srValue = v end)
    srPick:SetValue(srValue)
    local function seated(first)
        return function()
            local out = { { "none", first } }
            local keys = {}
            for key, standing in pairs(team.members) do
                if standing == "active" then keys[#keys + 1] = key end
            end
            table.sort(keys, function(a, b) return UI.MemberName(a) < UI.MemberName(b) end)
            for _, key in ipairs(keys) do out[#out + 1] = { key, UI.MemberName(key) } end
            return out
        end
    end
    local lmValue, deValue = team.lm or "none", team.de or "none"
    local lmPick = UI:Dropdown(nil, FIELD, seated("Team leader"), function(v) lmValue = v end)
    lmPick:SetValue(lmValue)
    local dePick = UI:Dropdown(nil, FIELD, seated("Nobody"), function(v) deValue = v end)
    dePick:SetValue(deValue)
    local droleBox = UI:EditBox(nil, nil, 170, true)
    droleBox:SetMaxLetters(20)
    droleBox:SetText(team.drole ~= "none" and team.drole or "")
    local function fillLoot()
        lootPanel:Reset()
        lootPanel:AddRow("Loot system", rulePick, "MS > OS +1 counts each main spec win against the next roll")
        local rule = ruleValue == "guild" and guildRule.rule or ruleValue
        srPick:SetShown(rule == "sr")
        if rule == "sr" then lootPanel:AddRow("Reserves each", srPick, "Soft reserves lock at the first pull") end
        lootPanel:AddRow("Loot master", lmPick, "Each raid night starts with this loot master")
        lootPanel:AddRow("Disenchanter", dePick, "Each raid night starts with this disenchanter")
        droleBox:Hide()
    end

    local reqPanel = UI:Panel(body, "Requirements", COL)
    reqPanel:SetPoint("TOPLEFT", lootPanel, "BOTTOMLEFT", 0, -UI.SECTION_GAP)
    local tanks, healers = numberBox(team.tanks), numberBox(team.healers)
    local melee, ranged = numberBox(team.melee), numberBox(team.ranged)
    local gear = numberBox(team.minGear)
    gear:SetMaxLetters(3)
    pairRow(reqPanel, false, { { "Tanks", tanks, "Tanks wanted" }, { "Healers", healers, "Healers wanted" } })
    pairRow(reqPanel, true, { { "Melee", melee, "Melee damage wanted" }, { "Ranged", ranged, "Ranged damage wanted" } })
    pairRow(reqPanel, false, { { "Min item level", gear, "Average item level a member needs|n0 for none" } })

    local pagePanel = UI:Panel(body, "Page", COL)
    pagePanel:SetFieldWidth(FIELD)
    local bannerValue = team.banner or "auto"
    local bannerPick = UI:Dropdown(nil, FIELD, function() return bannerChoices(team.banner) end,
        function(v) bannerValue = v end)
    bannerPick:SetValue(bannerValue)
    pagePanel:AddRow("Banner", bannerPick, "Art or colour at the top of the team")
    local note = UI:EditBox(nil, nil, FIELD)
    note:SetMaxLetters(200)
    note:SetText(team.note or "")
    UI.Hint(note, "Shown on the team page")
    pagePanel:AddRow("Pinned note", note, "Shown at the top of the team")
    local logStart = Ledger:TeamLogOpen(team)
    local logValue = logStart
    local logPick = UI:Dropdown(nil, FIELD, function()
        return { { "leaders", "Leadership" }, { "team", "Whole team" } }
    end, function(v) logValue = v end)
    logPick:SetValue(logValue)
    pagePanel:AddRow("Log readers", logPick, "Who reads the team's log")

    layout = function()
        fillLoot()
        nightsPanel:Reset()
        for i, r in ipairs(rows) do
            if i == 1 then nightsPanel:AddFrame(nightHeader(), 18) end
            nightsPanel:AddFrame(r, 30)
            r.stripe:SetShown(i % 2 == 0)
            r:Show()
        end
        addButton:SetShown(#rows < 7)
        if #rows == 0 then
            local foot = CreateFrame("Frame")
            nightsPanel:AddFrame(foot, 30)
            local none = UI:Text(foot, "GameFontDisable", "No raid nights yet. Add night sets one.")
            none:SetPoint("LEFT", 9, 0)
        end
        local gap = UI.SECTION_GAP
        teamPanel:Stretch(0)
        leadPanel:Stretch(0)
        reqPanel:Stretch(0)
        pagePanel:Stretch(0)
        local leftHeight = teamPanel:GetHeight() + gap + leadPanel:GetHeight()
        local rightHeight = lootPanel:GetHeight() + gap + reqPanel:GetHeight()
        local pageHeight = gap + pagePanel:GetHeight()
        local pageLeft = math.abs(leftHeight + pageHeight - rightHeight)
            <= math.abs(rightHeight + pageHeight - leftHeight)
        pagePanel:ClearAllPoints()
        if pageLeft then
            pagePanel:SetPoint("TOPLEFT", leadPanel, "BOTTOMLEFT", 0, -gap)
            leftHeight = leftHeight + gap + pagePanel:GetHeight()
        else
            pagePanel:SetPoint("TOPLEFT", reqPanel, "BOTTOMLEFT", 0, -gap)
            rightHeight = rightHeight + gap + pagePanel:GetHeight()
        end
        local leftLast, rightLast = pageLeft and pagePanel or leadPanel, pageLeft and reqPanel or pagePanel
        if leftHeight < rightHeight then
            leftLast:Stretch(leftLast:GetHeight() + rightHeight - leftHeight)
        else
            rightLast:Stretch(rightLast:GetHeight() + leftHeight - rightHeight)
        end
        local top = math.max(leftHeight, rightHeight)
        nightsPanel:ClearAllPoints()
        nightsPanel:SetPoint("TOPLEFT", teamPanel, "TOPLEFT", 0, -(top + gap))
        UI:FitDialogHeight(dlg, top + gap + nightsPanel:GetHeight())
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

    local function collect()
        local nights = {}
        for _, r in ipairs(rows) do
            local n = r.night
            local wd, start = Ledger:NightFromGuildTime(n.wd, n.start)
            nights[#nights + 1] = { wd = wd, start = start, len = n.len, raid = n.raid ~= "" and n.raid or nil }
        end
        local data = {
            id = team.id, nights = nights, note = clearable(note:GetText()), banner = bannerValue,
            tanks = tonumber(tanks:GetText()) or 0, healers = tonumber(healers:GetText()) or 0,
            melee = tonumber(melee:GetText()) or 0, ranged = tonumber(ranged:GetText()) or 0, damage = 0,
            minGear = tonumber(gear:GetText()) or 0,
            logOpen = (team.logOpen or logValue ~= logStart) and logValue or nil,
            srMax = srValue,
        }
        if lmValue ~= (team.lm or "none") then data.lm = lmValue end
        if deValue ~= (team.de or "none") then data.de = deValue end
        local drole = strtrim(droleBox:GetText() or "")
        if drole == "" then
            if team.drole and team.drole ~= "none" then data.drole = "none" end
        elseif not Ledger._snowflake(drole) then
            data.badRole = true
        else
            data.drole = drole
        end
        if isLeader then
            local n = strtrim(name:GetText() or "")
            data.name = n ~= "" and n or nil
            data.size = sizeValue
        end
        return data
    end
    local function same(x, y)
        if type(x) ~= "table" or type(y) ~= "table" then return x == y end
        for k, v in pairs(x) do
            if not same(v, y[k]) then return false end
        end
        for k in pairs(y) do
            if x[k] == nil then return false end
        end
        return true
    end
    local opened = collect()

    UI:DialogError(dlg, "")
    UI:DialogButton(dlg, "Save", function()
        local data = collect()
        if data.badRole then return UI:DialogError(dlg, "Discord role needs 17 to 20 digits") end
        local changed = false
        for field, value in pairs(data) do
            if field ~= "id" then
                if same(value, opened[field]) then data[field] = nil else changed = true end
            end
        end
        if team.classes then data.classes, changed = "all", true end
        local rule = ruleValue == "msos1" and "msos" or ruleValue
        local plus = ruleValue == "guild" and "guild" or (ruleValue == "msos1" and "on" or "off")
        if (own.rule or "guild") ~= rule or (own.plusOne or "guild") ~= plus then
            UI.Write("loot.rule", { team = team.id, rule = rule, plusOne = plus })
        end
        if not changed or add("team.set", data) then
            UI:CloseDialog()
            refresh()
        else
            UI:DialogError(dlg, "Not saved")
        end
    end)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
    if Ledger:IsOfficerKey(me()) then
        UI:DialogDanger(dlg, "Delete team", function()
            UI:Confirm("Delete team", "Delete " .. team.name .. "?|nIts members, raid nights and log go with it.",
                "Delete team", function()
                if add("team.delete", { id = team.id }) then selectedTeam = nil end
                refresh()
            end)
        end)
    end
end

local function addMemberDialog(team)
    local active = 0
    for _, standing in pairs(team.members or {}) do
        if standing == "active" then active = active + 1 end
    end
    local open = math.max(0, (team.size or 0) - active)
    UI:PickMembers({
        title = "Add members: " .. team.name,
        action = "Add",
        exclude = function(m) return team.members and team.members[m.key] ~= nil end,
        status = function(keys)
            local n = #keys
            if n == 0 then
                if open == 0 then return "Active is full at " .. team.size .. ". New members join as Standby." end
                return open .. " of " .. team.size .. " Active " .. (open == 1 and "place" or "places") .. " open"
            end
            local toActive = math.min(n, open)
            if toActive == n then return n .. " picked for Active" end
            if toActive == 0 then return n .. " picked for Standby" end
            return toActive .. " picked for Active and " .. (n - toActive) .. " for Standby"
        end,
        onPick = function(keys)
            local writes = {}
            for i, key in ipairs(keys) do
                writes[i] = { "team.member", { id = team.id, m = key, op = "add",
                    status = i <= open and "active" or "reserve" } }
            end
            local added = Ledger:AddMany(writes)
            if added == 0 then return "Not added" end
            if added < #keys then ns:Print((#keys - added) .. " could not be added to " .. team.name) end
            refresh()
        end,
    })
end

local function listRow(i)
    local row = listRows[i]
    if row then return row end
    row = CreateFrame("Button", nil, list)
    row:SetHeight(44)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * 44)
    row:SetPoint("RIGHT")
    row.tint = row:CreateTexture(nil, "BACKGROUND", nil, -3)
    row.tint:SetAllPoints()
    row.tint:Hide()
    row.art = row:CreateTexture(nil, "BACKGROUND", nil, -2)
    row.art:SetAllPoints()
    row.art:SetAlpha(0.55)
    row.art:Hide()
    row.fade = row:CreateTexture(nil, "BACKGROUND", nil, -1)
    row.fade:SetAllPoints()
    UI.ArtFade(row.fade)
    row.fade:Hide()
    row.sel = row:CreateTexture(nil, "BACKGROUND")
    row.sel:SetAllPoints()
    gradient(row.sel, "HORIZONTAL", 0.93, 0.77, 0.25, 0.22, 0.93, 0.77, 0.25, 0.03)
    local rule = row:CreateTexture(nil, "BORDER")
    rule:SetPoint("BOTTOMLEFT")
    rule:SetPoint("BOTTOMRIGHT")
    rule:SetHeight(1)
    rule:SetColorTexture(0, 0, 0, 0.6)
    row.name = UI:Text(row, "GameFontHighlightMedium")
    row.name:SetPoint("TOPLEFT", 10, -7)
    row.name:SetPoint("RIGHT", -76, 0)
    row.name:SetWordWrap(false)
    row.role = UI:Text(row, "GameFontHighlightSmall")
    row.role:SetPoint("TOPRIGHT", -8, -9)
    row.role:SetJustifyH("RIGHT")
    row.sub = UI:Text(row, "GameFontHighlightSmall")
    row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -4)
    row.sub:SetPoint("RIGHT", -76, 0)
    row.sub:SetTextColor(0.8, 0.8, 0.8)
    row.sub:SetWordWrap(false)
    row.ask = UI:Text(row, "GameFontHighlightSmall")
    row.ask:SetPoint("BOTTOMRIGHT", -8, 8)
    row.ask:SetJustifyH("RIGHT")
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture("Interface\\FriendsFrame\\UI-FriendsFrame-HighlightBar-Blue")
    hl:SetBlendMode("ADD")
    row:SetScript("OnClick", function(self)
        selectedTeam = self.teamId
        confirmLeave = false
        refresh()
    end)
    listRows[i] = row
    return row
end

local searchText = ""

local function matches(team)
    if searchText == "" then return true end
    if team.name:lower():find(searchText, 1, true) then return true end
    for key in pairs(team.members) do
        if UI.MemberName(key):lower():find(searchText, 1, true) then return true end
    end
    return false
end

local function fillList(state)
    local teams = {}
    for _, t in ipairs(sortedTeams(state)) do
        if matches(t) then teams[#teams + 1] = t end
    end
    if searchText ~= "" and teams[1] and not (selectedTeam and matches(state.teams[selectedTeam] or teams[1])) then
        selectedTeam = teams[1].id
    end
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
        row.name:SetText(team.name)
        local raid = bannerRaid(team)
        local tint = BANNERS[raid]
        row.tint:SetShown(tint ~= nil)
        if tint then
            gradient(row.tint, "HORIZONTAL", tint[1], tint[2], tint[3], 0.9, tint[4], tint[5], tint[6], 0.9)
        end
        local art, region = bannerArt(raid)
        local shown = UI.CoverArt(row.art, art, region, 0.4)
        row.fade:SetShown(shown or tint ~= nil)
        local active = 0
        for _, standing in pairs(team.members) do
            if standing == "active" then active = active + 1 end
        end
        local role = ""
        local standing = team.members[me()]
        if team.leader == me() then
            role = "|cff40d040Leading|r"
        elseif Ledger:IsCoLeader(team.id) then
            role = "|cff40d040Co-leader|r"
        elseif team.officers[me()] then
            role = "|cff40d040Officer|r"
        elseif standing then
            role = "|cff40d040" .. (standing == "active" and "Member" or STANDING[standing]) .. "|r"
        elseif team.applied[me()] then
            role = "|cffffd100Applied|r"
        end
        local ask = ""
        if Ledger:RunsTeam(team.id) then
            local waiting = count(team.applied)
            if waiting > 0 then
                ask = "|cffffd100" .. waiting .. (waiting == 1 and " request" or " requests") .. "|r"
            end
        end
        row.sub:SetText(active .. "/" .. team.size .. " filled")
        row.role:SetText(role)
        row.ask:SetText(ask)
        row.sel:SetShown(team.id == selectedTeam)
        row:Show()
    end
    for i = #teams + 1, #listRows do listRows[i]:Hide() end
    list.empty:SetShown(#teams == 0)
    if listFold then listFold:Fit() end
    list.empty:SetText(searchText ~= "" and "No match" or "No teams yet")
    list.newTeam:SetShown(Ledger:IsOfficerKey(me()))
end

local MEMBERS_WIDTH = 425
local MEMBERS_BAR = 22
local MEMBER_STATUS_WIDTH = 80
local MEMBER_COLUMNS = {
    { key = "name",   label = "Name",        left = 6, right = 278 },
    { key = "role",   label = "Role",        right = 248, width = 28, justify = "CENTER" },
    { key = "others", label = "Other teams", right = 166, width = 80 },
    { key = "status", label = "Status",      right = 84, width = MEMBER_STATUS_WIDTH, justify = "CENTER" },
    { key = "gear",   label = "Gear",        right = 46, width = 36, justify = "CENTER" },
    { key = "att",    label = "Att.",        right = 4, width = 40, justify = "RIGHT" },
    { key = "class", hidden = true },
}

local function placeMemberColumn(region, parent, col)
    if col.hidden then
        region:Hide()
        return
    end
    if col.left then
        region:SetPoint("LEFT", parent, "LEFT", col.left, 0)
        region:SetPoint("RIGHT", parent, "RIGHT", -col.right, 0)
    else
        region:SetPoint("RIGHT", parent, "RIGHT", -col.right, 0)
        region:SetWidth(col.width)
    end
    region:SetJustifyH(col.justify or "LEFT")
end

local function memberRow(i)
    local row = memberRows[i]
    if row then return row end
    row = CreateFrame("Button", nil, detail.members)
    row:SetHeight(ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
    row:SetPoint("RIGHT")
    row.cells = {}
    for _, col in ipairs(MEMBER_COLUMNS) do
        local fs = UI:Text(row, "GameFontHighlight")
        fs:SetWordWrap(false)
        placeMemberColumn(fs, row, col)
        row.cells[col.key] = fs
    end
    row.light = row:CreateTexture(nil, "ARTWORK")
    row.light:SetSize(8, 8)
    row.light:SetPoint("RIGHT", row.cells.status, "CENTER", -24, 0)
    row.light:SetTexture("Interface\\Buttons\\WHITE8X8")
    row.stripe = row:CreateTexture(nil, "BACKGROUND")
    row.stripe:SetAllPoints()
    UI.Shade(row.stripe, "stripe")
    row.stripe:SetShown(i % 2 == 0)
    row.divider = row:CreateTexture(nil, "BORDER")
    row.divider:SetPoint("BOTTOMLEFT")
    row.divider:SetPoint("BOTTOMRIGHT")
    row.divider:SetHeight(1)
    row.divider:SetColorTexture(1, 0.82, 0, 0.45)
    row.divider:Hide()
    row.hl = row:CreateTexture(nil, "HIGHLIGHT")
    row.hl:SetAllPoints()
    row.hl:SetTexture("Interface\\FriendsFrame\\UI-FriendsFrame-HighlightBar-Blue")
    row.hl:SetBlendMode("ADD")
    UI.RowFill(row.hl)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    UI.NameHover(row, function(self)
        if ns.Roster then UI.MemberTooltip(self, ns.Roster:Get(self.key)) end
    end, row.cells.name)
    row:SetScript("OnClick", function(self)
        local team = Ledger:State().teams[selectedTeam]
        if not team or not Ledger:RunsTeam(team.id) then return UI:NameMenu(self, self.key) end
        local key, items = self.key, { { UI.MemberName(self.key), nil, title = true } }
        local status = {}
        for _, s in ipairs({ "active", "reserve", "bench" }) do
            status[#status + 1] = { STANDING[s], function()
                add("team.member", { id = team.id, m = key, op = "status", status = s })
            end, checked = team.members[key] == s }
        end
        items[#items + 1] = { "Status", sub = status }
        local m = ns.Roster and ns.Roster:Get(key)
        local main = UI.MainRole(key)
        local roles = {}
        for _, role in ipairs(UI.CLASS_ROLES[m and m.class or ""] or UI.ALL_ROLES) do
            roles[#roles + 1] = { UI.RoleIcon(role) .. " " .. UI.ROLE_TEXT[role], function()
                add("role.set", { m = key, main = role })
            end, checked = main == role }
        end
        items[#items + 1] = { "Main role (guild-wide)", sub = roles }
        local specs = UI.SpecMenuItems(key, m and m.class, add)
        if #specs > 0 then items[#items + 1] = { "Main spec (guild-wide)", sub = specs } end
        local co = Ledger:IsCoLeader(team.id, key)
        local mayChange = key ~= me() and key ~= team.leader and (team.leader == me() or not co)
        if team.leader == me() and key ~= me() then
            items[#items + 1] = { "Make Leader", function()
                UI:Confirm("Pass lead", "Make " .. UI.MemberName(key) .. " the Leader of " .. team.name .. "?|n"
                    .. "The Leader is the raid leader and organizer of the team's events.|n"
                    .. "The old Leader stays on as a co-leader.", "Pass lead", function()
                    if not team.officers[key] then add("team.officer", { id = team.id, m = key, on = true }) end
                    add("team.lead", { id = team.id, to = key })
                end)
            end }
        end
        if Ledger:LeadsTeam(team.id) and mayChange then
            if not co then
                items[#items + 1] = { "Make co-leader", function()
                    if not team.officers[key] then add("team.officer", { id = team.id, m = key, on = true }) end
                    add("team.colead", { id = team.id, m = key, on = true })
                end }
            else
                items[#items + 1] = { "Remove co-leader", function()
                    add("team.colead", { id = team.id, m = key })
                end }
            end
            if not co then
                local promoted = team.officers[key]
                items[#items + 1] = { promoted and "Remove team officer" or "Make team officer", function()
                    add("team.officer", { id = team.id, m = key, on = not promoted })
                end }
            end
        end
        if mayChange and (Ledger:LeadsTeam(team.id) or not team.officers[key]) then
            items[#items + 1] = { "Remove from team", function()
                local ask = "Remove " .. UI.MemberName(key) .. " from " .. team.name .. "?|n" ..
                    "Their answers for the team's nights and its loot history stay."
                UI:Confirm("Remove from team", ask, "Remove", function()
                    add("team.member", { id = team.id, m = key, op = "remove" })
                end)
            end }
        end
        for _, item in ipairs(UI.NameItems(key)) do items[#items + 1] = item end
        UI:Menu(self, items)
    end)
    memberRows[i] = row
    return row
end

local function requestRow(i)
    local row = requestRows[i]
    if row then return row end
    row = CreateFrame("Frame", nil, detail.requests)
    row:SetHeight(24)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * 24)
    local stripe = row:CreateTexture(nil, "BACKGROUND")
    stripe:SetAllPoints()
    UI.Shade(stripe, i % 2 == 0 and "stripe" or "well")
    row:SetPoint("RIGHT")
    row.name = UI:Text(row, "GameFontHighlight")
    row.name:SetPoint("LEFT", 6, 0)
    UI.NameLinks(row)
    row.accept = UI:IconButton(row, UI.ICON_YES, 18, "Accept")
    row.accept:SetPoint("RIGHT", -28, 0)
    row.decline = UI:IconButton(row, UI.ICON_NO, 18, "Decline")
    row.decline:SetPoint("RIGHT", -4, 0)
    requestRows[i] = row
    return row
end

local function logRow(i)
    local row = logRows[i]
    if row then return row end
    row = UI:Text(detail.log, "GameFontHighlightSmall")
    if i == 1 then row:SetPoint("TOPLEFT", 6, 0) else row:SetPoint("TOPLEFT", logRows[i - 1], "BOTTOMLEFT", 0, -4) end
    row:SetPoint("RIGHT", -6, 0)
    row:SetWordWrap(true)
    row:SetJustifyH("LEFT")
    logRows[i] = row
    return row
end

local function lootRow(i)
    local row = lootRows[i]
    if row then return row end
    row = CreateFrame("Button", nil, detail.loot)
    row:SetHeight(22)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * 22)
    row:SetPoint("RIGHT")
    local function cell(left, right, grey)
        local fs = UI:Text(row, grey and "GameFontDisable" or "GameFontHighlight")
        fs:SetPoint("LEFT", row, "LEFT", left, 0)
        if right then fs:SetPoint("RIGHT", row, "LEFT", right, 0) else fs:SetPoint("RIGHT", -4, 0) end
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
        return fs
    end
    row.stripe = row:CreateTexture(nil, "BACKGROUND")
    row.stripe:SetAllPoints()
    UI.Shade(row.stripe, "stripe")
    row.stripe:SetShown(i % 2 == 0)
    UI.NameLinks(row)
    row.date = cell(8, 54, true)
    row.how = UI:Text(row, "GameFontDisable")
    row.how:SetPoint("RIGHT", -4, 0)
    row.how:SetWidth(LOOT_HOW_WIDTH)
    row.how:SetJustifyH("LEFT")
    row.how:SetWordWrap(false)
    row.who = UI:Text(row, "GameFontHighlight")
    row.who:SetWidth(LOOT_WHO_WIDTH)
    row.who:SetJustifyH("LEFT")
    row.who:SetWordWrap(false)
    row.item = UI:Text(row, "GameFontHighlight")
    row.item:SetPoint("LEFT", 58, 0)
    row.item:SetPoint("RIGHT", row.who, "LEFT", -6, 0)
    row.item:SetJustifyH("LEFT")
    row.item:SetWordWrap(false)
    function row:PlaceWho(hasHow)
        self.who:ClearAllPoints()
        self.who:SetPoint("RIGHT", self, "RIGHT", hasHow and -(LOOT_HOW_WIDTH + 10) or -4, 0)
    end
    row:PlaceWho(false)
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture("Interface\\FriendsFrame\\UI-FriendsFrame-HighlightBar-Blue")
    hl:SetBlendMode("ADD")
    UI.ItemHover(row, function(self)
        if not self.itemId then return end
        ns.TipOwner(self)
        GameTooltip:SetHyperlink("item:" .. self.itemId)
        GameTooltip:Show()
    end, row.item)
    row:SetScript("OnClick", function(self)
        if UI.LinkToChat(self.itemId) then return end
        if self.lootId and UI.OpenLoot then UI:OpenLoot(self.lootId) end
    end)
    lootRows[i] = row
    return row
end

local EFFECT_SIZE = 22

local function classChip(i)
    local chip = classChips[i]
    if chip then return chip end
    chip = CreateFrame("Frame", nil, detail.classes)
    chip:SetHeight(20)
    chip.icon = chip:CreateTexture(nil, "ARTWORK")
    chip.icon:SetSize(EFFECT_SIZE, EFFECT_SIZE)
    chip.icon:SetPoint("LEFT")
    chip.text = UI:Text(chip, "GameFontHighlightSmall")
    chip.text:SetPoint("LEFT", chip.icon, "RIGHT", 4, 0)
    chip.text:SetWordWrap(false)
    chip:EnableMouse(true)
    chip:SetScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:AddLine(self.tipTitle or "")
        if self.tipText then GameTooltip:AddLine(self.tipText, 1, 1, 1) end
        GameTooltip:Show()
    end)
    chip:SetScript("OnLeave", GameTooltip_Hide)
    classChips[i] = chip
    return chip
end

local function fillClasses(team)
    local groups = { buff = {}, debuff = {} }
    for _, item in ipairs(buffCasters(team)) do
        local b = item.buff
        local tip = b.what .. (item.key and ("|n" .. UI.MemberName(item.key)) or "|nNobody on the team")
        if b.note then tip = tip .. "|n|cff999999" .. b.note .. "|r" end
        if b.talent then tip = tip .. "|n|cff999999Needs a talent|r" end
        local icon = spellIcon(b.spell)
        for _, id in ipairs(b.iconSpells or {}) do
            if icon then break end
            icon = spellIcon(id)
        end
        table.insert(groups[b.kind], { icon = icon, grey = not item.key, title = b.name, tip = tip })
    end
    local n = 0
    local step = EFFECT_SIZE + 3
    local lineH = EFFECT_SIZE + 4
    local fullW = detail.classes:GetWidth() or 0
    local perLine = math.max(4, math.floor((fullW - 70 - 4) / step))
    local y = 0
    for row, kind in ipairs({ "buff", "debuff" }) do
        local have = 0
        local label = detail.effectLabels[row]
        label:SetText(kind == "buff" and "Buffs" or "Debuffs")
        label:ClearAllPoints()
        label:SetPoint("TOPLEFT", 8, -2 - y * lineH - 5)
        for i, item in ipairs(groups[kind]) do
            n = n + 1
            local chip = classChip(n)
            chip.icon:SetTexture(item.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            chip.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
            chip.icon:SetDesaturated(item.grey)
            chip.icon:SetAlpha(item.grey and 0.35 or 1)
            chip.text:SetText("")
            chip.tipTitle, chip.tipText = item.title, item.tip
            chip:SetWidth(EFFECT_SIZE)
            chip:ClearAllPoints()
            chip:SetPoint("TOPLEFT", detail.classes, "TOPLEFT", 70 + ((i - 1) % perLine) * step,
                -2 - (y + math.floor((i - 1) / perLine)) * lineH)
            chip:Show()
            if not item.grey then have = have + 1 end
        end
        local tally = detail.effectCounts[row]
        tally:SetText(have .. " of " .. #groups[kind])
        tally:ClearAllPoints()
        local total = #groups[kind]
        local lines = math.max(1, math.ceil(total / perLine))
        local lastCol = total == 0 and 0 or ((total - 1) % perLine) + 1
        local tallyW = math.ceil(tally:GetStringWidth() or 40) + 8
        if 70 + lastCol * step + 6 + tallyW <= fullW then
            tally:SetPoint("LEFT", detail.classes, "TOPLEFT", 70 + lastCol * step + 6,
                -2 - (y + lines - 1) * lineH - EFFECT_SIZE / 2)
        else
            tally:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -6)
            if lines < 2 then lines = 2 end
        end
        y = y + lines
    end
    detail.classes:SetHeight(y * lineH + 2)
    for i = n + 1, #classChips do classChips[i]:Hide() end
    detail.classesLabel:SetText("Raid buffs and debuffs")
    detail.classesBar.right:SetText("")
end

local function fillLines(holder, items)
    holder.lines = holder.lines or {}
    for i, item in ipairs(items) do
        local line = holder.lines[i]
        if not line then
            line = CreateFrame("Button", nil, holder)
            line:SetHeight(20)
            line:SetPoint("TOPLEFT", 0, -(i - 1) * 20)
            line:SetPoint("RIGHT")
            line.label = UI:Text(line, "GameFontHighlight")
            line.label:SetPoint("LEFT", 8, 0)
            line.value = UI:Text(line, "GameFontHighlight")
            line.value:SetPoint("RIGHT", -8, 0)
            line.mid = UI:Text(line, "GameFontHighlight")
            line.mid:SetPoint("RIGHT", line.value, "LEFT", -8, 0)
            line.mid:SetJustifyH("LEFT")
            line.mid:SetWordWrap(false)
            line.hl = line:CreateTexture(nil, "HIGHLIGHT")
            line.hl:SetAllPoints()
            line.hl:SetTexture("Interface\\FriendsFrame\\UI-FriendsFrame-HighlightBar-Blue")
            line.hl:SetBlendMode("ADD")
            holder.lines[i] = line
        end
        line.label:SetText(item[1])
        line.label:ClearAllPoints()
        line.label:SetPoint("LEFT", 8, 0)
        if (item[3] or "") == "" then
            line.label:SetPoint("RIGHT", line.value, "LEFT", -6, 0)
            line.label:SetJustifyH("LEFT")
            line.label:SetWordWrap(false)
        end
        line.mid:SetPoint("LEFT", item.midLeft or 88, 0)
        line.mid:SetText(item[3] or "")
        line.value:SetText(item[2] or "")
        line.value:SetTextColor(unpack(item.color or { 1, 1, 1 }))
        line:SetScript("OnClick", item.onClick)
        line:EnableMouse(item.onClick ~= nil)
        line:Show()
    end
    for i = #items + 1, #holder.lines do holder.lines[i]:Hide() end
    return #items
end

local function teamsOf(state, key, except)
    local names = {}
    for _, t in pairs(state.teams) do
        if t.id ~= except and t.members[key] then names[#names + 1] = t.name end
    end
    table.sort(names)
    return names
end

local ROLE_RANK = { tank = 1, healer = 2, melee = 3, ranged = 4 }

local memberSort = UI.NewSort({
    name = function(key) return UI.MemberName(key):lower() end,
    role = function(key) return ROLE_RANK[UI.MainRole(key) or ""] end,
    status = function(key)
        local m = ns.Roster and ns.Roster:Get(key)
        if m and m.online then return 0 end
        return m and m.lastOnline or nil
    end,
    gear = function(key)
        local m = ns.Roster and ns.Roster:Get(key)
        return m and m.ilvl and -m.ilvl or nil
    end,
    others = function(key)
        local names = teamsOf(Ledger:State(), key, selectedTeam)
        return #names > 0 and table.concat(names, ", "):lower() or nil
    end,
    att = function(key)
        local attended, counted = Ledger:Attendance(key, selectedTeam)
        return counted > 0 and -(attended / counted) or nil
    end,
}, function(a, b)
    local ma, mb = ns.Roster and ns.Roster:Get(a), ns.Roster and ns.Roster:Get(b)
    local oa, ob = ma and ma.online or false, mb and mb.online or false
    if oa ~= ob then return oa end
    local ra, rb = ROLE_RANK[UI.MainRole(a) or ""] or 9, ROLE_RANK[UI.MainRole(b) or ""] or 9
    if ra ~= rb then return ra < rb end
    local na, nb = UI.MemberName(a), UI.MemberName(b)
    if na ~= nb then return na < nb end
    return a < b
end)

local function fillDetail(state)
    local team = selectedTeam and state.teams[selectedTeam]
    detail:SetShown(team ~= nil)
    if team then
        page.none:Say(nil)
    elseif next(Ledger:State().teams) then
        page.none:Say("No team picked", "The list on the left holds every team")
    elseif Ledger:IsOfficerKey(me()) then
        page.none:Say("No teams yet", "New team starts one with its members, raid nights and loot")
    else
        page.none:Say("No teams yet", "Officers set teams up")
    end
    if not team then return end
    local mine = team.members[me()]
    local runs = Ledger:RunsTeam(team.id)

    local raid = bannerRaid(team)
    local c = BANNERS[raid] or PLAIN_BANNER
    gradient(detail.bannerBg, "HORIZONTAL", c[1], c[2], c[3], 1, c[4], c[5], c[6], 1)
    local art, region = bannerArt(raid)
    UI.CoverArt(detail.bannerArt, art, region, 0.4)

    local keys = {}
    local active = 0
    for key, standing in pairs(team.members) do
        keys[#keys + 1] = key
        if standing == "active" then active = active + 1 end
    end
    local total, scored = 0, 0
    for _, key in ipairs(keys) do
        local attended, counted = Ledger:Attendance(key, team.id)
        if counted > 0 then
            total = total + attended / counted
            scored = scored + 1
        end
    end

    detail.title:SetText(team.name)
    local facts = { { "Size", team.size .. "-player" }, { "Leader", UI.ColoredName(team.leader) },
        { "Filled", active .. "/" .. team.size } }
    if scored > 0 then facts[#facts + 1] = { "Attendance", math.floor(total * 100 / scored + 0.5) .. "%" } end
    local nxt = nextNight(team.id)
    facts[#facts + 1] = { "Next", nxt and whenText(nxt.at) or "No raid planned" }
    for i, fact in ipairs(facts) do
        local label = detail.factLabels[i]
        if not label then
            label = UI:Text(detail.facts, "GameFontHighlight")
            label:SetPoint("LEFT", i == 1 and detail.facts or detail.factLabels[i - 1], i == 1 and "LEFT" or "RIGHT",
                i == 1 and 0 or 20, 0)
            detail.factLabels[i] = label
        end
        label:SetText(UI.Hex("dim") .. fact[1] .. "|r " .. fact[2])
        label:Show()
    end
    for i = #facts + 1, #detail.factLabels do detail.factLabels[i]:Hide() end
    local rule, plusOne, ownRule, ownPlus = Ledger:RuleFor(team.id)
    detail.lootTag.text:SetText("Loot System:|n|cffffffff" .. (UI.RULE_NAMES[rule] or rule) .. (plusOne and " +1" or "")
        .. "|r")
    detail.lootTag:SetWidth((detail.lootTag.text:GetStringWidth() or 80) + 16)
    detail.lootTag:SetHeight((detail.lootTag.text:GetStringHeight() or 24) + 8)
    detail.lootTag.tip = (ownRule or ownPlus) and "Team's own rule" or "Guild's rule"
    fillClasses(team)
    local note = team.note ~= "" and team.note or nil
    detail.note:SetText(note or (runs and "|cff888888Pin a note|r" or ""))
    detail.noteButton:SetShown(runs)

    detail.settings:SetShown(runs)
    detail.editSchedule:SetShown(runs)
    if mine then
        detail.join:SetShown(team.leader ~= me())
        detail.join:SetText(confirmLeave and "Leave" or "Leave team")
        detail.stay:SetShown(confirmLeave)
    else
        detail.join:Show()
        detail.join:SetText(team.applied[me()] and "Withdraw" or "Apply")
        detail.stay:Hide()
    end

    local have = { tank = 0, healer = 0, melee = 0, ranged = 0, damage = 0 }
    for _, key in ipairs(keys) do
        local role = team.members[key] == "active" and UI.MainRole(key)
        if role and have[role] then have[role] = have[role] + 1 end
    end
    local req = {}
    local shown = { "tank", "healer", "melee", "ranged" }
    if have.damage > 0 or (team.damage or 0) > 0 then shown[#shown + 1] = "damage" end
    for _, role in ipairs(shown) do
        local r = { role, UI.ROLE_PLURAL[role], team[UI.ROLE_FIELD[role]] }
        local want = r[3] or 0
        local short = want > 0 and have[r[1]] < want
        local field = UI.ROLE_FIELD[role]
        local item = { UI.RoleIcon(r[1], 14) .. " " .. r[2], have[r[1]] .. " of " .. (want > 0 and want or DASH),
            color = short and { 1, 0.3, 0.3 } or nil }
        if runs then
            item[2] = item[2] .. " |TInterface\\ChatFrame\\ChatFrameExpandArrow:12|t"
            item.onClick = function(self)
                local items = { { r[2] .. " wanted", nil, title = true } }
                for n = 0, math.min(team.size, field == "tanks" and 10 or (field == "healers" and 15 or 40)) do
                    items[#items + 1] = { tostring(n), function() add("team.set", { id = team.id, [field] = n }) end,
                        checked = want == n }
                end
                UI:Menu(self, items)
            end
        end
        if short then req[#req + 1] = item end
    end
    if team.minGear and team.minGear > 0 then
        local below = 0
        for _, key in ipairs(keys) do
            local m = team.members[key] == "active" and ns.Roster:Get(key)
            if m and m.ilvl and m.ilvl < team.minGear then below = below + 1 end
        end
        if below > 0 then
            req[#req + 1] = { "Gear " .. team.minGear, below .. " below", color = { 1, 0.3, 0.3 } }
        end
    end
    if #req == 0 then req[1] = { UI.Hex("dim") .. "All met|r", "" } end
    local reqLines = fillLines(detail.req, req)

    local nights = {}
    for _, n in ipairs(team.nights or {}) do
        local wd, start = Ledger:NightInGuildTime(n.wd, n.start)
        nights[#nights + 1] = { UI.WEEKDAYS_SHORT[wd], "|cffaaaaaa" .. UI.Clock(start) .. " for " ..
            math.floor(n.len / 60) .. "h|r", n.raid or "Any raid", midLeft = 44 }
    end

    local nightLines = fillLines(detail.schedule, nights)
    detail.noNights:SetShown(#nights == 0)
    local reqOpen, nightsOpen = not detail.reqBar:IsFolded(), not detail.scheduleBar:IsFolded()
    detail.req:SetShown(reqOpen)
    detail.schedule:SetShown(nightsOpen)
    local tall = math.max(reqOpen and reqLines or 0, nightsOpen and math.max(nightLines, 1) or 0) * 20
    detail.req:SetHeight(math.max(tall, 1))
    detail.schedule:SetHeight(math.max(tall, 1))
    detail.grid:SetHeight(22 + (tall > 0 and (tall + 4) or 0))

    local benchedOn = {}
    local now = Ledger:Now()
    for _, ev in ipairs(Ledger:Events(today(), 8)) do
        if ev.team == team.id and not ev.cancelled and ev.at >= now and ev.at < now + 7 * Ledger.DAY then
            for key, a in pairs(state.answers[ev.id] or {}) do
                if a.ans == "absent" and not benchedOn[key] then
                    benchedOn[key] = UI.WEEKDAYS_SHORT[Ledger._weekday(math.floor(ev.at / Ledger.DAY))]
                end
            end
        end
    end

    memberSort:Apply(keys)
    memberSort:Update()
    local order = { active = 1, reserve = 2, bench = 3 }
    local place = {}
    for i, key in ipairs(keys) do place[key] = i end
    table.sort(keys, function(a, b)
        local x, y = order[team.members[a]], order[team.members[b]]
        if x ~= y then return x < y end
        return place[a] < place[b]
    end)
    local y, group, inGroup = 0, nil, 0
    local heads = detail.memberHeads
    for _, h in pairs(heads) do h:Hide() end
    local counts = {}
    for _, key in ipairs(keys) do counts[team.members[key]] = (counts[team.members[key]] or 0) + 1 end
    detail.membersBar.right:SetText(string.format("%d/%d Active", active, team.size))
    detail.addMember:SetShown(Ledger:RunsTeam(team.id))
    detail.membersBar.right:SetPoint("RIGHT", Ledger:RunsTeam(team.id) and -112 or -8, 0)
    for i, key in ipairs(keys) do
        local row = memberRow(i)
        local standing = team.members[key]
        if standing ~= group then
            group, inGroup = standing, 0
            if standing ~= "active" then
                local h = heads[standing]
                if not h then
                    h = CreateFrame("Frame", nil, detail.members)
                    h:SetHeight(22)
                    local under = h:CreateTexture(nil, "BACKGROUND")
                    under:SetPoint("BOTTOMLEFT")
                    under:SetPoint("BOTTOMRIGHT")
                    under:SetHeight(1)
                    UI.Shade(under, "rule")
                    h.text = UI:Text(h, "GameFontNormalSmall")
                    UI.Accent(h.text)
                    h.text:SetPoint("BOTTOMLEFT", 6, 4)
                    heads[standing] = h
                end
                h:ClearAllPoints()
                h:SetPoint("TOPLEFT", 0, -(y + 4))
                h:SetPoint("RIGHT")
                h.text:SetText(STANDING[standing] .. " (" .. (counts[standing] or 0) .. ")")
                h:Show()
                y = y + 26
            end
        end
        inGroup = inGroup + 1
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -y)
        row:SetPoint("RIGHT")
        row.stripe:SetShown(inGroup % 2 == 0)
        local nextKey = keys[i + 1]
        local here, after = ns.Roster:Get(key), nextKey and ns.Roster:Get(nextKey)
        row.divider:SetShown(#memberSort.sorts == 0 and here and here.online and nextKey ~= nil
            and team.members[nextKey] == standing and not (after and after.online) or false)
        y = y + ROW_HEIGHT
        row.key = key
        UI.HoverTint(row.hl, key)
        row.light:SetVertexColor(light(key))
        local tag = key == team.leader and "  |cffffd100Lead|r"
            or (team.coleads and team.coleads[key] and "  |cffffd100Co-leader|r")
            or (team.officers[key] and "  |cffffd100Officer|r" or "")
        local cr, cg, cb = UI.ClassColor(key)
        row.cells.name:SetText(string.format("|cff%02x%02x%02x%s|r%s", cr * 255, cg * 255, cb * 255,
            UI.MemberName(key), tag))
        local role = UI.MainRole(key)
        row.cells.role:SetText(role and UI.RoleIcon(role, 14) or DASH)
        row.role = role
        local out = benchedOn[key]
        row.cells.status:SetText(STANDING[standing] .. (out and (" |cffffd100Benched " .. out .. "|r") or ""))
        local statusWidth = math.min(row.cells.status:GetStringWidth() or 0, MEMBER_STATUS_WIDTH)
        row.light:SetPoint("RIGHT", row.cells.status, "CENTER", -math.floor(statusWidth / 2) - 3, 0)
        if standing == "active" then
            row.cells.status:SetTextColor(1, 1, 1)
        else
            row.cells.status:SetTextColor(0.6, 0.6, 0.6)
        end
        local m = ns.Roster:Get(key)
        row.cells.class:SetText(m and m.class and UI.ClassIcon(m.class) or DASH)
        row.cells.class:SetTextColor(1, 1, 1)
        local ilvl = m and m.ilvl
        row.cells.gear:SetText(ilvl and tostring(math.floor(ilvl)) or DASH)
        local low = ilvl and team.minGear and team.minGear > 0 and ilvl < team.minGear
        if low then row.cells.gear:SetTextColor(1, 0.3, 0.3) else row.cells.gear:SetTextColor(1, 1, 1) end
        local others = teamsOf(state, key, team.id)
        row.cells.others:SetText(#others == 1 and others[1] or #others > 1 and (#others .. " teams") or DASH)
        local attended, counted = Ledger:Attendance(key, team.id)
        row.cells.att:SetText(counted > 0 and (math.floor(attended * 100 / counted + 0.5) .. "%") or DASH)
        local fade = m and m.online and 1 or OFFLINE_FADE
        for _, cell in pairs(row.cells) do cell:SetAlpha(fade) end
        row:Show()
    end
    for i = #keys + 1, #memberRows do memberRows[i]:Hide() end
    detail.members:SetHeight(math.max(1, y))
    local seen = detail.membersScroll:GetWidth() or 0
    if seen > 0 then detail.members:SetWidth(math.max(1, seen - MEMBERS_BAR)) end
    detail.membersScroll:UpdateBar()

    local leads = Ledger:RunsTeam(team.id)
    local readsLog = runs or (mine and ns.Ledger:TeamLogOpen(team) == "team")
    local membersOpen = not detail.membersBar:IsFolded()
    detail.membersHead:SetShown(membersOpen)
    detail.membersScroll:SetShown(membersOpen)
    detail.lower:SetShown(true)
    detail.membersScroll:ClearAllPoints()
    detail.membersScroll:SetPoint("TOPLEFT", detail.membersHead, "BOTTOMLEFT", 0, -2)
    detail.membersScroll:SetPoint("BOTTOMRIGHT", detail.side, "BOTTOMRIGHT")
    detail.membersScroll:UpdateBar()
    detail.lower:ClearAllPoints()
    detail.lower:SetPoint("LEFT", detail.main, "LEFT")
    detail.lower:SetPoint("RIGHT", detail.main, "RIGHT")
    detail.classes:SetShown(not detail.classesBar:IsFolded())
    detail.lower:SetPoint("TOP", detail.classes:IsShown() and detail.classes or detail.classesBar, "BOTTOM", 0, -12)
    detail.lower:SetPoint("BOTTOM", detail, "BOTTOM")
    if not readsLog then lowerView = "loot" end
    local onLog = lowerView == "log"
    detail.lowerSeg:SetShown(readsLog)
    detail.lowerSeg:SetSelected(lowerView)
    detail.lootBar.title:SetShown(not readsLog)
    local body = onLog and detail.log or detail.loot
    local columns = { { detail.lootBar, body } }
    detail.log:SetShown(onLog)
    detail.loot:SetShown(not onLog)
    local stripWidth = detail.lower:GetWidth() or 600
    local share = #columns > 1 and (stripWidth - 8) * 0.4 or stripWidth
    local first = #columns > 1 and (stripWidth - 8) * 0.6 or stripWidth
    if #columns > 1 and UI.Size("teams.lower") then
        first = math.max(150, math.min(UI.Size("teams.lower"), stripWidth - (#columns - 1) * 158))
        share = (stripWidth - first - (#columns - 1) * 8) / (#columns - 1)
    end
    detail.lowerMax = stripWidth - (#columns - 1) * 158
    local x = 0
    for i, col in ipairs(columns) do
        local w = i == 1 and first or share
        col[1]:ClearAllPoints()
        col[1]:SetPoint("TOPLEFT", detail.lower, "TOPLEFT", x, 0)
        if i == #columns then
            col[1]:SetPoint("TOPRIGHT", detail.lower, "TOPRIGHT", 0, 0)
        else
            col[1]:SetWidth(w)
        end
        x = x + w + 8
        col[2]:ClearAllPoints()
        col[2]:SetPoint("TOPLEFT", col[1], "BOTTOMLEFT", 0, -4)
        col[2]:SetPoint("TOPRIGHT", col[1], "BOTTOMRIGHT", 0, -4)
        col[2]:SetPoint("BOTTOM", detail.lower, "BOTTOM")
    end
    detail.lowerGrip:ClearAllPoints()
    detail.lowerGrip:SetPoint("TOPLEFT", columns[1][1], "TOPRIGHT", 1, 0)
    detail.lowerGrip:SetPoint("BOTTOM", detail.lower, "BOTTOM")
    detail.lowerGrip:SetShown(#columns > 1)

    local items = {}
    for _, item in ipairs(Ledger:Loot()) do
        if item.team == team.id then items[#items + 1] = item end
        if #items >= 20 then break end
    end
    detail.lootBar.right:SetText((not onLog and #items > 0) and (#items .. (#items == 1 and " item" or " items"))
        or "")
    for i, item in ipairs(items) do
        local row = lootRow(i)
        local name, _, quality = GetItemInfo(item.item)
        local qr, qg, qb = 1, 1, 1
        if quality and GetItemQualityColor then qr, qg, qb = GetItemQualityColor(quality) end
        local _, mo, d = Ledger._civil(math.floor(item.at / Ledger.DAY))
        row.date:SetText(UI.MONTHS[mo]:sub(1, 3) .. " " .. d)
        row.item:SetText(name or ("Item " .. item.item))
        row.item:SetTextColor(qr, qg, qb)
        row.who:SetText(UI.ColoredName(item.to))
        local how = (item.how == "won" or item.how == "roll") and item.roll and ("Won with " .. item.roll)
            or (item.how == "de" and "Disenchanted") or ""
        row.how:SetText(how)
        row:PlaceWho(how ~= "")
        row.itemId, row.lootId = item.item, item.id
        row:Show()
    end
    for i = #items + 1, #lootRows do lootRows[i]:Hide() end
    detail.noLoot:SetShown(#items == 0)

    local applied = {}
    if leads then
        for key in pairs(team.applied) do applied[#applied + 1] = key end
        table.sort(applied)
    end
    detail.inboxButton:SetShown(leads)
    detail.inboxButton:SetText(#applied > 0 and ("|cffffd100Requests (" .. #applied .. ")|r") or "Requests")
    UI.FitButton(detail.inboxButton)
    if not leads then detail.inbox:Hide() end
    detail.inbox:SetHeight(28 + math.max(1, #applied) * 24 + 6)
    detail.join:ClearAllPoints()
    if leads then
        detail.join:SetPoint("RIGHT", detail.inboxButton, "LEFT", -6, 0)
    elseif detail.settings:IsShown() then
        detail.join:SetPoint("RIGHT", detail.settings, "LEFT", -6, 0)
    else
        detail.join:SetPoint("RIGHT", detail.settings, "RIGHT")
    end
    for i, key in ipairs(applied) do
        local row = requestRow(i)
        row.name:SetText(UI.ColoredName(key))
        row.accept:SetScript("OnClick", function()
            local fresh = Ledger:State().teams[team.id] or team
            local seated = 0
            for _, standing in pairs(fresh.members) do
                if standing == "active" then seated = seated + 1 end
            end
            local status = seated < (fresh.size or 0) and "active" or "reserve"
            add("team.member", { id = team.id, m = key, op = "add", status = status })
        end)
        row.decline:SetScript("OnClick", function() add("team.member", { id = team.id, m = key, op = "decline" }) end)
        row:Show()
    end
    for i = #applied + 1, #requestRows do requestRows[i]:Hide() end
    detail.noRequests:SetShown(leads and #applied == 0)

    local lines = {}
    if readsLog then
        for i = #state.log, 1, -1 do
            local line = state.log[i]
            if line.team == team.id and line.text then
                local said = line.voided and (UI.Hex("muted") .. UI.LogSentence(line, true) .. "|r")
                    or UI.LogSentence(line)
                lines[#lines + 1] = UI.Hex("dim") .. UI.LogTime(line.t) .. "|r  " .. said
                if #lines >= 12 then break end
            end
        end
    end
    for i, text in ipairs(lines) do
        local row = logRow(i)
        row:SetText(text)
        row:Show()
    end
    for i = #lines + 1, #logRows do logRows[i]:Hide() end
    detail.noLog:SetShown(readsLog and #lines == 0)
end

refresh = function()
    if not page or not page:IsVisible() then return end
    local state = Ledger:State()
    fillList(state)
    fillDetail(state)
end

local function build(container)
    page = container
    Ledger = ns.Ledger
    local searchBox = UI:CreateSearchBox(page, "Search teams and members", function(text)
        searchText = text
        refresh()
    end)
    local logs = UI:FlatButton(page.toolbar, "Logs", 70)
    UI.FitButton(logs)
    logs:SetPoint("LEFT", searchBox, "RIGHT", 10, 0)
    logs:Disable()
    if logs.SetMotionScriptsWhileDisabled then logs:SetMotionScriptsWhileDisabled(true) end
    logs:SetScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:SetText("Team logs", 1, 1, 1)
        GameTooltip:AddLine("Raid logs to view in game", 0.8, 0.8, 0.8, true)
        GameTooltip:AddLine("Coming later", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    logs:SetScript("OnLeave", GameTooltip_Hide)
    page.logsButton = logs

    local listFrame = CreateFrame("Frame", nil, page)
    listFrame:SetPoint("TOPLEFT", 4, -4)
    listFrame:SetPoint("BOTTOMLEFT", 4, 4)
    listFrame:SetWidth(LIST_WIDTH)
    local listBg = listFrame:CreateTexture(nil, "BACKGROUND")
    listBg:SetAllPoints()
    listBg:SetColorTexture(0, 0, 0, 0.3)
    local listEdge = listFrame:CreateTexture(nil, "BORDER")
    listEdge:SetPoint("TOPRIGHT")
    listEdge:SetPoint("BOTTOMRIGHT")
    listEdge:SetWidth(1)
    listEdge:SetColorTexture(0, 0, 0, 1)
    local listBar = UI:SectionBar(listFrame, "Teams")
    listBar:SetPoint("TOPLEFT")
    listBar:SetPoint("TOPRIGHT", -1, 0)
    list = CreateFrame("Frame", nil, listFrame)
    list:SetPoint("TOPLEFT", listBar, "BOTTOMLEFT")
    list:SetPoint("BOTTOMRIGHT", -1, 40)
    list.empty = UI:Text(list, "GameFontDisable", "No teams yet")
    list.empty:SetPoint("TOP", 0, -16)
    list.newTeam = UI:Button(listFrame, "New team", LIST_WIDTH - 24, newTeamDialog)
    list.newTeam:SetPoint("BOTTOM", 0, 10)

    listBar:SetPoint("TOPRIGHT", -15, 0)
    list:SetPoint("BOTTOMRIGHT", -15, 40)
    list.newTeam:SetPoint("LEFT", 6, 0)
    list.newTeam:SetPoint("RIGHT", -20, 0)
    listFold = UI:FoldColumn(listFrame, { key = "teams.list", label = "Teams", width = LIST_WIDTH, resizable = true,
        min = 140, max = 260, hide = { listBar, list, list.newTeam } })

    page.none = UI:EmptyState(page)
    page.none:SetPoint("CENTER", LIST_WIDTH / 2, 0)

    detail = CreateFrame("Frame", nil, page)
    detail:SetPoint("TOPLEFT", listFrame, "TOPRIGHT", 8, 0)
    detail:SetPoint("BOTTOMRIGHT", -4, 4)

    local banner = CreateFrame("Frame", nil, detail)
    banner:SetPoint("TOPLEFT")
    banner:SetPoint("TOPRIGHT")
    banner:SetHeight(88)
    detail.bannerBg = banner:CreateTexture(nil, "BACKGROUND", nil, -2)
    detail.bannerBg:SetAllPoints()
    detail.bannerArt = banner:CreateTexture(nil, "BACKGROUND", nil, -1)
    detail.bannerArt:SetAllPoints()
    detail.bannerArt:Hide()
    local shade = banner:CreateTexture(nil, "BACKGROUND", nil, 0)
    shade:SetAllPoints()
    gradient(shade, "HORIZONTAL", 0, 0, 0, 0.6, 0, 0, 0, 0.1)
    local floor = banner:CreateTexture(nil, "BACKGROUND", nil, 1)
    floor:SetPoint("BOTTOMLEFT")
    floor:SetPoint("BOTTOMRIGHT")
    floor:SetHeight(36)
    gradient(floor, "VERTICAL", 0, 0, 0, 0.45, 0, 0, 0, 0)
    local edge = banner:CreateTexture(nil, "BORDER")
    edge:SetPoint("BOTTOMLEFT")
    edge:SetPoint("BOTTOMRIGHT")
    edge:SetHeight(1)
    edge:SetColorTexture(0, 0, 0, 1)
    detail.title = UI:Text(banner, "GameFontNormalTitle")
    detail.title:SetPoint("TOPLEFT", 14, -10)
    detail.title:SetPoint("TOPRIGHT", -250, -10)
    detail.title:SetWordWrap(false)
    detail.facts = CreateFrame("Frame", nil, banner)
    detail.facts:SetHeight(14)
    detail.facts:SetPoint("TOPLEFT", detail.title, "BOTTOMLEFT", 0, -6)
    detail.facts:SetPoint("RIGHT", -14, 0)
    if detail.facts.SetClipsChildren then detail.facts:SetClipsChildren(true) end
    UI.NameLinks(detail.facts)
    detail.factLabels = {}
    detail.note = UI:Text(banner, "GameFontNormalSmall")
    detail.note:SetPoint("TOPLEFT", detail.facts, "BOTTOMLEFT", 0, -4)
    detail.note:SetPoint("RIGHT", -14, 0)
    detail.note:SetWordWrap(false)
    detail.noteButton = CreateFrame("Button", nil, banner)
    detail.noteButton:SetAllPoints(detail.note)
    detail.noteButton:SetScript("OnClick", function()
        local team = Ledger:State().teams[selectedTeam]
        if not team then return end
        local dlg = UI:Dialog("Pinned note: " .. team.name, 460, 140)
        local form = UI:Panel(dlg.body, "Team page", 412)
        form:SetPoint("TOPLEFT")
        form:SetFieldWidth(300)
        local box = UI:EditBox(nil, nil, 300)
        box:SetMaxLetters(200)
        box:SetText(team.note or "")
        UI.Hint(box, "Shown at the top of the team")
        form:AddRow("Pinned note", box, "Shown at the top of the team")
        UI:DialogButton(dlg, "Save", function()
            if add("team.set", { id = team.id, note = clearable(box:GetText()) }) then UI:CloseDialog() end
        end)
        UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
        UI:FitDialog(dlg, form)
    end)

    detail.settings = UI:Button(banner, "Team settings", 110, function()
        local team = Ledger:State().teams[selectedTeam]
        if team then settingsDialog(team) end
    end)
    detail.settings:SetPoint("TOPRIGHT", -10, -10)
    detail.lootTag = CreateFrame("Frame", nil, banner)
    detail.lootTag:SetHeight(32)
    detail.lootTag:SetPoint("TOPRIGHT", detail.settings, "BOTTOMRIGHT", 0, -6)
    local tagBg = detail.lootTag:CreateTexture(nil, "BACKGROUND")
    tagBg:SetAllPoints()
    tagBg:SetColorTexture(0, 0, 0, 0.45)
    detail.lootTag.text = UI:Text(detail.lootTag, "GameFontNormalSmall")
    detail.lootTag.text:SetPoint("CENTER")
    detail.lootTag.text:SetJustifyH("CENTER")
    detail.lootTag:EnableMouse(true)
    detail.lootTag:SetScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:AddLine("Loot rule")
        GameTooltip:AddLine(self.tip or "", 1, 1, 1)
        GameTooltip:Show()
    end)
    detail.lootTag:SetScript("OnLeave", GameTooltip_Hide)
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
    detail.settings:HookScript("OnHide", function() detail.join:SetPoint("RIGHT", detail.settings, "RIGHT") end)
    detail.settings:HookScript("OnShow", function() detail.join:SetPoint("RIGHT", detail.settings, "LEFT", -6, 0) end)

    detail.side = CreateFrame("Frame", nil, detail)
    detail.side:SetPoint("TOPRIGHT", banner, "BOTTOMRIGHT", 0, -8)
    detail.side:SetPoint("BOTTOMRIGHT")
    detail.side:SetWidth(MEMBERS_WIDTH)
    detail.main = CreateFrame("Frame", nil, detail)
    detail.main:SetPoint("TOPLEFT", banner, "BOTTOMLEFT", 0, -8)
    detail.main:SetPoint("BOTTOMRIGHT", detail.side, "BOTTOMLEFT", -8, 0)

    local function relayout() refresh() end
    detail.grid = CreateFrame("Frame", nil, detail)
    detail.grid:SetPoint("TOPLEFT", banner, "BOTTOMLEFT", 0, -8)
    detail.grid:SetPoint("RIGHT", detail.main, "RIGHT")
    detail.grid:SetHeight(80)
    local reqBar = UI.SubBar(UI:SectionBar(detail, "Requirements", "teams.req", relayout))
    detail.reqBar = reqBar
    reqBar:SetPoint("TOPLEFT", detail.grid, "TOPLEFT")
    reqBar:SetPoint("RIGHT", detail.main, "CENTER", -20, 0)
    detail.req = CreateFrame("Frame", nil, detail)
    detail.req:SetPoint("TOPLEFT", reqBar, "BOTTOMLEFT", 0, -2)
    detail.req:SetPoint("RIGHT", reqBar, "RIGHT")
    detail.req:SetHeight(60)

    detail.scheduleBar = UI.SubBar(UI:SectionBar(detail, "Schedule", "teams.schedule", relayout))
    detail.scheduleBar:SetPoint("TOPLEFT", detail.grid, "TOP", -12, 0)
    detail.scheduleBar:SetPoint("RIGHT", detail.main, "RIGHT")
    detail.editSchedule = UI:Button(detail.scheduleBar, "Edit", 50, function()
        local team = Ledger:State().teams[selectedTeam]
        if team then settingsDialog(team) end
    end)
    detail.editSchedule:SetHeight(18)
    detail.editSchedule:SetPoint("RIGHT", -4, 0)
    detail.schedule = CreateFrame("Frame", nil, detail)
    detail.schedule:SetPoint("TOPLEFT", detail.scheduleBar, "BOTTOMLEFT", 0, -2)
    detail.schedule:SetPoint("RIGHT", detail.scheduleBar, "RIGHT")
    detail.schedule:SetHeight(60)
    detail.noNights = UI:Text(detail.schedule, "GameFontDisable", "No raid nights yet")
    detail.noNights:SetPoint("TOPLEFT", 8, -3)

    detail.classesBar = UI.SubBar(UI:SectionBar(detail, "Classes", "teams.classes", relayout))
    detail.classesBar:SetPoint("TOPLEFT", detail.grid, "BOTTOMLEFT", 0, -12)
    detail.classesBar:SetPoint("RIGHT", detail.main, "RIGHT")
    detail.classesLabel = detail.classesBar.title
    detail.classes = CreateFrame("Frame", nil, detail)
    detail.classes:SetHeight(2 * (EFFECT_SIZE + 4) + 2)
    detail.effectLabels = {}
    detail.effectCounts = {}
    for row = 1, 2 do
        local label = UI:Text(detail.classes, "GameFontDisable")
        label:SetPoint("TOPLEFT", 8, -2 - (row - 1) * (EFFECT_SIZE + 4) - 5)
        detail.effectLabels[row] = label
        detail.effectCounts[row] = UI:Text(detail.classes, "GameFontHighlightSmall")
    end
    detail.classes:SetPoint("TOPLEFT", detail.classesBar, "BOTTOMLEFT", 0, -2)
    detail.classes:SetPoint("RIGHT", detail.main, "RIGHT")
    if detail.classes.SetClipsChildren then detail.classes:SetClipsChildren(true) end

    detail.membersBar = UI.MainBar(UI:SectionBar(detail, "Members"))
    detail.membersBar:SetPoint("TOPLEFT", detail.side, "TOPLEFT")
    detail.membersBar:SetPoint("RIGHT", detail.side, "RIGHT")
    detail.addMember = UI:Button(detail.membersBar, "Add member", 100, function()
        local team = Ledger:State().teams[selectedTeam]
        if team then addMemberDialog(team) end
    end)
    detail.addMember:SetHeight(18)
    detail.addMember:SetPoint("RIGHT", -3, 0)

    local head = CreateFrame("Frame", nil, detail)
    detail.membersHead = head
    head:SetHeight(20)
    head:SetPoint("TOPLEFT", detail.membersBar, "BOTTOMLEFT", 0, -2)
    head:SetPoint("RIGHT", detail.side, "RIGHT", -MEMBERS_BAR, 0)
    for _, col in ipairs(MEMBER_COLUMNS) do
        if not col.hidden then
            local h = memberSort:Header(head, { key = col.key, label = col.label, left = 0, width = 10,
                justify = col.justify }, function() refresh() end)
            h:ClearAllPoints()
            h:SetPoint("TOP")
            h:SetPoint("BOTTOM")
            if col.left then
                h:SetPoint("LEFT", head, "LEFT", col.left - 4, 0)
                h:SetPoint("RIGHT", head, "RIGHT", -col.right, 0)
            elseif col.justify == "CENTER" then
                h:SetPoint("RIGHT", head, "RIGHT", -col.right, 0)
                h:SetWidth(col.width)
            else
                h:SetPoint("RIGHT", head, "RIGHT", -col.right + 4, 0)
                h:SetWidth(col.width + 4)
            end
            if col.key == "status" then
                h:HookScript("OnEnter", function()
                    GameTooltip:AddLine("Green light: seen in the last 3 days", 1, 1, 1)
                    GameTooltip:AddLine("Yellow light: seen 3 to 14 days ago", 1, 1, 1)
                    GameTooltip:AddLine("Red light: not seen for longer", 1, 1, 1)
                    GameTooltip:AddLine("Active: core spot and going by default", 1, 1, 1)
                    GameTooltip:AddLine("Standby: fills open spots", 1, 1, 1)
                    GameTooltip:AddLine("Bench: held out by team leadership", 1, 1, 1)

                    GameTooltip:Show()
                end)
            end
        end
    end
    local headRule = head:CreateTexture(nil, "BORDER")
    headRule:SetPoint("BOTTOMLEFT")
    headRule:SetPoint("BOTTOMRIGHT")
    headRule:SetHeight(1)
    headRule:SetColorTexture(1, 1, 1, 0.08)

    local scroll = CreateFrame("ScrollFrame", nil, detail, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -2)
    scroll:SetPoint("BOTTOMRIGHT", detail.side, "BOTTOMRIGHT")
    detail.membersScroll = scroll
    detail.members = CreateFrame("Frame", nil, scroll)
    detail.memberHeads = {}
    detail.members:SetSize(MEMBERS_WIDTH - MEMBERS_BAR, 1)
    scroll:SetScrollChild(detail.members)
    UI.AutoBar(scroll)
    UI.UnderBar(scroll, MEMBERS_BAR, true)

    detail.lower = CreateFrame("Frame", nil, detail)
    detail.lower:SetPoint("BOTTOMLEFT")
    detail.lower:SetPoint("BOTTOMRIGHT")
    detail.lower:SetHeight(160)
    detail.lowerGrip = UI:Grip(detail.lower, "x", function() return detail.lootBar:GetWidth() end, function(v)
        v = math.max(150, math.min(v, detail.lowerMax or v))
        if v ~= UI.Size("teams.lower") then
            UI.Size("teams.lower", v)
            refresh()
        end
    end, function()
        UI.ClearSize("teams.lower")
        refresh()
    end)
    detail.lootBar = UI.MainBar(UI:SectionBar(detail.lower, "Loot history"))
    detail.lootBar:SetPoint("TOPLEFT")
    detail.lowerSeg = UI:Segment(detail.lootBar, 200, { { "loot", "Loot history" }, { "log", "Audit log" } },
        function(v)
            lowerView = v
            refresh()
        end)
    detail.lowerSeg:SetHeight(22)
    detail.lowerSeg:SetPoint("LEFT", 0, 0)
    detail.loot = CreateFrame("Frame", nil, detail.lower)
    detail.loot:SetPoint("TOPLEFT", detail.lootBar, "BOTTOMLEFT", 0, -4)
    detail.loot:SetPoint("BOTTOMRIGHT")
    if detail.loot.SetClipsChildren then detail.loot:SetClipsChildren(true) end
    detail.noLoot = UI:Text(detail.loot, "GameFontDisable", "No loot yet")
    detail.noLoot:SetPoint("TOPLEFT", 6, -2)
    detail.inboxButton = UI:FlatButton(banner, "Requests", 90, function()
        detail.inbox:SetShown(not detail.inbox:IsShown())
    end)
    detail.inboxButton:SetHeight(22)
    detail.inboxButton:SetPoint("RIGHT", detail.settings, "LEFT", -6, 0)
    detail.inbox = CreateFrame("Frame", nil, detail)
    detail.inbox:SetFrameStrata("DIALOG")
    detail.inbox:SetWidth(240)
    detail.inbox:SetPoint("TOPRIGHT", detail.inboxButton, "BOTTOMRIGHT", 0, -4)
    detail.inbox:EnableMouse(true)
    detail.inbox:Hide()
    local inboxBg = detail.inbox:CreateTexture(nil, "BACKGROUND", nil, -8)
    inboxBg:SetAllPoints()
    UI.Paint(inboxBg, "bar")
    for _, point in ipairs({ "TOP", "BOTTOM" }) do
        local line = detail.inbox:CreateTexture(nil, "BORDER")
        line:SetPoint(point .. "LEFT")
        line:SetPoint(point .. "RIGHT")
        line:SetHeight(1)
        UI.Shade(line, "rule")
    end
    local inboxTitle = UI:Text(detail.inbox, "GameFontNormal", "Requests to join")
    UI.Accent(inboxTitle)
    inboxTitle:SetPoint("TOPLEFT", 8, -8)
    detail.requests = CreateFrame("Frame", nil, detail.inbox)
    detail.requests:SetPoint("TOPLEFT", 4, -28)
    detail.requests:SetPoint("BOTTOMRIGHT", -4, 6)
    detail.noRequests = UI:Text(detail.requests, "GameFontDisable", "None waiting")
    detail.noRequests:SetPoint("TOPLEFT", 6, -4)

    detail.log = CreateFrame("Frame", nil, detail.lower)
    detail.log:SetPoint("TOPLEFT", detail.lootBar, "BOTTOMLEFT", 0, -4)
    detail.log:SetPoint("BOTTOMRIGHT")
    if detail.log.SetClipsChildren then detail.log:SetClipsChildren(true) end
    UI.NameLinks(detail.log)
    detail.noLog = UI:Text(detail.log, "GameFontDisable", "Nothing yet")
    detail.noLog:SetPoint("TOPLEFT", 6, 0)

    for _, body in ipairs({ detail.req, detail.schedule, detail.classes, detail.loot, detail.log }) do
        local well = body:CreateTexture(nil, "BACKGROUND", nil, -8)
        well:SetAllPoints()
        UI.Shade(well, "well")
    end
    local membersWell = detail.side:CreateTexture(nil, "BACKGROUND", nil, -8)
    membersWell:SetPoint("TOPLEFT", detail.membersBar, "BOTTOMLEFT")
    membersWell:SetPoint("BOTTOMRIGHT")
    UI.Shade(membersWell, "well")

    page:HookScript("OnShow", refresh)
    detail:SetScript("OnSizeChanged", UI.Settled(function() refresh() end))
    ns.RegisterCallback(page, "LEDGER_UPDATED", refresh)
    ns.RegisterCallback(page, "LOOK_CHANGED", refresh)
    ns.RegisterCallback(page, "LAYOUT_RESET", refresh)
    ns.RegisterCallback(page, "ROSTER_UPDATED", refresh)
    refresh()
end

UI:RegisterPage({ key = "teams", label = "Teams", order = 30, build = build })

function UI:ShowTeam(id)
    if not ns.Ledger:State().teams[id] then return end
    selectedTeam = id
    confirmLeave = false
    UI:ShowPage("teams")
    if refresh then refresh() end
end
