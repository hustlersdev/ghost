-- The Teams page lists the guild's teams down a narrow left column and shows the picked team on the right: a
-- banner with its facts and buttons, the pinned note, the schedule and requirements side by side, the members
-- with their activity lights and standings, and for the team's leadership the open applications and the log.
-- Everything here reads from and writes to the ledger, so a change shows on every member's copy.

local ADDON, ns = ...
local GetItemInfo = ns.GetItemInfo
local GetItemQualityColor = ns.GetItemQualityColor
local UI = ns.UI
local Ledger

local LIST_WIDTH = 200
local ROW_HEIGHT = 18
-- The reserve standing reads Standby on screen. Parker, 2026-12-10.
local STANDING = { active = "Active", reserve = "Standby", bench = "Bench" }
local DASH = "–"

local page, list, detail
local listRows, memberRows, requestRows, logRows, lootRows, classChips = {}, {}, {}, {}, {}, {}
-- Which of Loot history and Audit log the lower section shows.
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

-- The light is green within three days of the member last being online, yellow up to fourteen, red after, in the
-- Colour-blind safe colours when that is on.
local function rgb(code)
    return tonumber(code:sub(5, 6), 16) / 255, tonumber(code:sub(7, 8), 16) / 255, tonumber(code:sub(9, 10), 16) / 255
end
local function light(key)
    local m = ns.Roster and ns.Roster:Get(key)
    if not m then return 0.5, 0.5, 0.5, "Not in the guild" end
    if m.online then
        local r, g, b = rgb(UI.Good())
        return r, g, b, "Online"
    end
    local days = (m.lastOnline or 0) / 86400
    local seen = m.lastOnline and ("Seen " .. math.floor(days) .. " days ago") or "Last seen unknown"
    local r, g, b = rgb(days < 3 and UI.Good() or (days <= 14 and UI.Mid() or UI.Bad()))
    return r, g, b, seen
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
    return UI.WEEKDAYS_SHORT[wd] .. " " .. d .. " " .. UI.MONTHS[m]:sub(1, 3) .. ", " .. clock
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

------------------------------------------------------------------------------------------------------------
-- Shared pieces
------------------------------------------------------------------------------------------------------------

local gradient = UI.Gradient

-- Banner colours by name, dark on the left where the name sits and richer on the right. GHOST ships no raid art
-- of its own: a raid banner is whatever art the client has for it.
local BANNERS = {}
local PLAIN_BANNER = { 0.09, 0.08, 0.06, 0.2, 0.18, 0.14 }

-- Bare colour banners run from a deep shade on the left to a bright one on the right, with no art.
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

-- The banner presets a leader picks in Team settings, stored by a short key. Without one the banner follows the
-- team's first raid night. A key the list no longer has, such as an old raid preset, also follows the raid night.
local BANNER_PRESETS = { { "auto", "First raid night" }, { "plain", "Plain" } }
for _, c in ipairs(COLOUR_BANNERS) do BANNER_PRESETS[#BANNER_PRESETS + 1] = { c[1], c[2] } end

-- An emptied text field is sent as a single space, since the ledger drops empty strings, and the ledger clears
-- the field when it sees one.
local function clearable(text)
    text = strtrim(text or "")
    return text ~= "" and text or " "
end

local function bannerRaid(team)
    for _, b in ipairs(BANNER_PRESETS) do
        if b[1] ~= "auto" and b[1] == team.banner then return b[1] == "plain" and "Plain" or b[2] end
    end
    return team.nights and team.nights[1] and team.nights[1].raid
end

-- The banner art is the encounter journal's own background for the raid, found by the raid's name with its
-- spaces and marks taken out, so GHOST ships none of its own. A raid whose art the client lacks, or a client that
-- cannot say, keeps the plain colours.
local function bannerArt(raid)
    if type(raid) ~= "string" or raid == "" or BANNERS[raid] or not GetFileIDFromPath then return nil end
    local path = "Interface\\EncounterJournal\\UI-EJ-BACKGROUND-" .. raid:gsub("[^%a%d]", "")
    if not GetFileIDFromPath(path) then return nil end
    return path
end


-- The raid buffs and debuffs each class brings, after the buff and debuff groups of Wowhead's Forever raid
-- composition tool, raid-wide utility only: talents that only add to a player's own damage stay out. "talent"
-- marks one that needs a talent, so a member of the class may not have it. "roles" names the main roles that can
-- bring it, so a healing druid does not count for Leader of the Pack, and "note" says so in the tooltip. One paladin
-- gives one blessing, so each blessing needs a paladin of its own; any one member covers the rest of a class's.
-- Forever differs from Classic here: both factions field paladins and shamans, Divine Spirit and Blessing of Kings
-- are trained by every priest and paladin, Salvation is no longer a blessing, Curse of Shadow is gone and Curse of
-- the Elements covers every magic school.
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
    -- Forever draws no icon for these two judgement debuffs by their spell ids, nor by their icon files' names, so
    -- they borrow the icons of the seals they come from (Seal of Wisdom, Seal of the Crusader), then Judgement's.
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

-- BuffCasters pairs each buff and debuff with the Active member who brings it, or false when nobody on the team
-- does. A buff that names roles counts only members whose main role is one of them.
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

-- The officer who makes a team leads it to begin with, and passes the lead from Team settings once the new
-- leader is on the team as a team officer.
local function newTeamDialog()
    local WIDTH = 380
    local dlg = UI:Dialog("New team", WIDTH, 170)
    local form = UI:Panel(dlg.body, "Team", WIDTH - 28)
    form:SetPoint("TOPLEFT")
    local name = UI:EditBox(nil, nil, 200)
    name:SetMaxLetters(32)
    form:AddRow("Name", name)
    local sizeValue = 20
    local size = UI:Dropdown(nil, 120, function()
        local out = {}
        for _, n in ipairs({ 5, 10, 15, 20, 25, 40 }) do out[#out + 1] = { n, n .. " players" } end
        return out
    end, function(v) sizeValue = v end)
    size:SetValue(sizeValue)
    form:AddRow("Size", size)
    form:AddRow("Leader", UI:Text(form, "GameFontHighlight", UI.MemberName(me())), "Passed from Team settings")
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

-- Forever's raids come from Data/Raids.lua. A night's raid is typed, and the arrow beside it offers these, then
-- any other raid the guild's teams use or this character has entered, so a raid Blizzard adds later works before
-- GHOST lists it.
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

-- RaidBox is a raid name box with an arrow that offers the known raids, sizes beside them; a blank box means any
-- raid. Team settings and the Calendar's Change night both use it. onChange gets the trimmed name.
function UI.RaidBox(parent, width, value, onChange)
    local box = UI:EditBox(parent, nil, width - 18)
    box:SetMaxLetters(40)
    box:SetText(value or "")
    box:SetScript("OnTextChanged", function(self) onChange(strtrim(self:GetText() or "")) end)
    local arrow = CreateFrame("Button", nil, box)
    arrow:SetSize(16, 16)
    arrow:SetPoint("LEFT", box, "RIGHT", 2, 0)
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
            local label = size and (name .. ", " .. size) or name
            items[#items + 1] = { label, function() box:SetText(name) end, checked = current == name }
        end
        UI:Menu(self, items)
    end)
    box.arrow = arrow
    return box
end

local function raidField(row, width)
    return UI.RaidBox(row, width, row.night.raid, function(v) row.night.raid = v end)
end

local function hourChoices()
    local out = {}
    for h = 1, 6 do out[#out + 1] = { h * 60, h == 1 and "1 hour" or (h .. " hours") } end
    return out
end

-- Raid nights lay out as columns under their own headings: day, start, length and raid, with a remove mark at
-- the end of each line.
local NIGHT_COLUMNS = { { "Day", 10, 96 }, { "Starts", 114, 144 }, { "Length", 266, 80 }, { "Raid", 354, 150 } }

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
    -- The row shows and takes the weekday and start by the guild's clocks.
    local wd, start = night.wd or 7, night.start or 20 * 60
    if night.wd then wd, start = Ledger:NightInGuildTime(wd, start) end
    row.night = { wd = wd, start = start, len = night.len or 180, raid = night.raid or "" }
    local function weekdays()
        local out = {}
        for i, label in ipairs(UI.WEEKDAYS) do out[#out + 1] = { i, label } end
        return out
    end
    local parts = {
        UI:Dropdown(row, NIGHT_COLUMNS[1][3], weekdays, function(v) row.night.wd = v end),
        UI:TimePicker(row, function(v) row.night.start = v end),
        UI:Dropdown(row, NIGHT_COLUMNS[3][3], hourChoices, function(v) row.night.len = v end),
        raidField(row, NIGHT_COLUMNS[4][3]),
    }
    local values = { row.night.wd, row.night.start, row.night.len }
    for i, d in ipairs(parts) do
        d:SetPoint("LEFT", NIGHT_COLUMNS[i][2] + (i == 4 and 6 or 0), 0)
        if values[i] ~= nil then d:SetValue(values[i]) end
    end
    -- A length that is not a whole number of hours still shows, as the nearest hour.
    if not parts[3].text:GetText() or parts[3].text:GetText() == "" then
        parts[3].text:SetText(math.floor(row.night.len / 60 + 0.5) .. " hours")
    end
    -- The remove mark sits right after the raid box and its arrow.
    local remove = UI:IconButton(row, UI.ICON_NO, 16, "Remove night", onRemove)
    remove:SetPoint("LEFT", NIGHT_COLUMNS[4][2] + 6 + NIGHT_COLUMNS[4][3] + 4, 0)
    return row
end

local function numberBox(value)
    local box = UI:EditBox(nil, nil, 40, true)
    box:SetMaxLetters(2)
    box:SetText(tostring(value or 0))
    box:SetJustifyH("CENTER")
    return box
end

-- Team settings lays its titled panels out in two columns: the team and its raid nights on the left, and the
-- loot rule, requirements, classes and the page on the right. The leader alone renames or resizes the team and
-- passes the lead.
local function settingsDialog(team)
    local isLeader = team.leader == me()
    local LEFT, RIGHT, GAP = 536, 330, 10
    local WIDTH = LEFT + RIGHT + GAP + 28
    local dlg = UI:Dialog("Team settings, " .. team.name, WIDTH, 400)
    local body = dlg.body
    local inner = LEFT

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
        -- The lead passes to any member of the team, picked in the shared member picker; a member who is not yet a
        -- team officer is made one first, and the old leader stays an officer.
        local pass = UI:Button(nil, "Pick a member", 200, function()
            UI:PickMembers({
                title = "Pass lead, " .. team.name,
                action = "Pass lead",
                single = true,
                exclude = function(m) return not team.members[m.key] or m.key == team.leader end,
                onPick = function(keys)
                    local key = keys[1]
                    if not key then return end
                    if not team.officers[key] then add("team.officer", { id = team.id, m = key, on = true }) end
                    add("team.lead", { id = team.id, to = key })
                    refresh()
                end,
                onCancel = function() settingsDialog(Ledger:State().teams[team.id]) end,
            })
        end)
        teamPanel:AddRow("Pass lead", pass, "Any member of the team, the old leader stays a team officer")
    end
    -- Team officers help the leader run the team: they approve requests, add and remove members, set standings and
    -- the night's loot master, and can be loot master. The leader names them here. Parker, 2026-12-10.
    local officerNames = {}
    for key in pairs(team.officers or {}) do officerNames[#officerNames + 1] = UI.ColoredName(key) end
    table.sort(officerNames)
    teamPanel:AddRow("Officers", UI:Text(teamPanel, #officerNames > 0 and "GameFontHighlight" or "GameFontDisable",
        #officerNames > 0 and table.concat(officerNames, ", ") or "None yet"),
        "Team officers approve requests, add and remove members and can run loot")
    if isLeader then
        local function reopen()
            UI:CloseDialog()
            refresh()
            settingsDialog(Ledger:State().teams[team.id])
        end
        -- Officers are picked in the shared member picker, from the team's own members, several at once.
        local addOfficer = UI:Button(nil, "Pick members", 200, function()
            UI:PickMembers({
                title = "Team officers, " .. team.name,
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
        teamPanel:AddRow("Add officer", addOfficer, "Make a member of the team a team officer")
        if #officerNames > 0 then
            local removeOfficer = UI:Dropdown(nil, 200, function()
                local out = {}
                for key in pairs(team.officers) do out[#out + 1] = { key, UI.MemberName(key) } end
                table.sort(out, function(a, b) return a[2] < b[2] end)
                return out
            end, function(key)
                if add("team.officer", { id = team.id, m = key }) then reopen() end
            end)
            removeOfficer.text:SetText("Pick an officer")
            teamPanel:AddRow("Remove officer", removeOfficer, "They stay on the team as a member")
        end
    end

    local nightsPanel = UI:Panel(body, "Raid nights", inner)
    nightsPanel:SetPoint("TOPLEFT", teamPanel, "BOTTOMLEFT", 0, -8)
    local rows = {}
    local addButton = UI:Button(body, "Add night", 100)

    -- The loot system starts as the guild's, and a choice here gives the team its own. +1 is a system of its own,
    -- MS > OS +1, and Reserves each shows only while the team runs soft reserve.
    local lootPanel = UI:Panel(body, "Loot", RIGHT)
    lootPanel:SetPoint("TOPLEFT", teamPanel, "TOPRIGHT", GAP, 0)
    local own = team.lootRule or {}
    local guildRule = Ledger:State().lootRule
    local function systemName(rule, plus)
        if rule == "msos" and plus then return "MS > OS +1" end
        return UI.RULE_NAMES[rule] or "MS > OS"
    end
    local ruleValue = "guild"
    if own.rule then ruleValue = (own.rule == "msos" and own.plusOne == "on") and "msos1" or own.rule end
    local layout
    local rulePick = UI:Dropdown(nil, 170, function()
        return { { "guild", "Guild's, " .. systemName(guildRule.rule, guildRule.plusOne == "on") },
            { "msos", "MS > OS" }, { "msos1", "MS > OS +1" }, { "sr", "Soft reserve" }, { "dkp", "DKP" } }
    end, function(v)
        ruleValue = v
        layout()
    end)
    rulePick:SetValue(ruleValue)
    local srValue = team.srMax or 1
    local srPick = UI:Dropdown(nil, 170, function() return { { 1, "1 item" }, { 2, "2 items" }, { 3, "3 items" } } end,
        function(v) srValue = v end)
    srPick:SetValue(srValue)
    -- The team's loot master and disenchanter, from its seated members; each raid night starts with them and can
    -- change them for that night. Parker, 2026-12-10.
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
    local lmPick = UI:Dropdown(nil, 170, seated("Team leader"), function(v) lmValue = v end)
    lmPick:SetValue(lmValue)
    local dePick = UI:Dropdown(nil, 170, seated("Nobody"), function(v) deValue = v end)
    dePick:SetValue(deValue)
    local droleBox = UI:EditBox(nil, nil, 170, true)
    droleBox:SetMaxLetters(20)
    droleBox:SetText(team.drole ~= "none" and team.drole or "")
    local function fillLoot()
        lootPanel:Reset()
        lootPanel:AddRow("Loot system", rulePick, "MS > OS +1 counts each main spec win against the next roll")
        local rule = ruleValue == "guild" and guildRule.rule or ruleValue
        srPick:SetShown(rule == "sr")
        if rule == "sr" then lootPanel:AddRow("Reserves each", srPick, "Soft reserve, locks at the first pull") end
        lootPanel:AddRow("Loot master", lmPick, "Each raid night starts with this loot master")
        lootPanel:AddRow("Disenchanter", dePick, "Each raid night starts with this disenchanter")
        -- Discord role waits for the Discord bot, so the row stays out until it ships.
        droleBox:Hide()
    end

    local reqPanel = UI:Panel(body, "Requirements", RIGHT)
    reqPanel:SetPoint("TOPLEFT", lootPanel, "BOTTOMLEFT", 0, -8)
    local tanks, healers = numberBox(team.tanks), numberBox(team.healers)
    local melee, ranged = numberBox(team.melee), numberBox(team.ranged)
    reqPanel:AddRow("Tanks wanted", tanks)
    reqPanel:AddRow("Healers wanted", healers)
    reqPanel:AddRow("Melee wanted", melee)
    reqPanel:AddRow("Ranged wanted", ranged)
    local gear = numberBox(team.minGear)
    gear:SetMaxLetters(3)
    reqPanel:AddRow("Minimum item level", gear, "Average item level a member needs, 0 for none")

    -- The page's own settings sit under the raid nights, so the two columns come out close in height.
    local pagePanel = UI:Panel(body, "Page", inner)
    pagePanel:SetPoint("TOPLEFT", nightsPanel, "BOTTOMLEFT", 0, -8)
    local bannerValue = team.banner or "auto"
    local bannerPick = UI:Dropdown(nil, 170, function() return BANNER_PRESETS end, function(v) bannerValue = v end)
    bannerPick:SetValue(bannerValue)
    pagePanel:AddRow("Banner", bannerPick, "Art or colour at the top of the team")
    local note = UI:EditBox(nil, nil, 300)
    note:SetMaxLetters(200)
    note:SetText(team.note or "")
    pagePanel:AddRow("Pinned note", note, "Shown at the top of the team")
    local logStart = Ledger:TeamLogOpen(team)
    local logValue = logStart
    local logPick = UI:Dropdown(nil, 170, function()
        return { { "leaders", "Leadership" }, { "team", "Whole team" } }
    end, function(v) logValue = v end)
    logPick:SetValue(logValue)
    pagePanel:AddRow("Log readers", logPick, "Who reads the team's log")

    layout = function()
        fillLoot()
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
        local leftHeight = teamPanel:GetHeight() + 8 + nightsPanel:GetHeight() + 8 + pagePanel:GetHeight()
        local rightHeight = lootPanel:GetHeight() + reqPanel:GetHeight() + 8
        dlg:SetHeight(34 + math.max(leftHeight, rightHeight) + 16 + 46)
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

    -- Collect reads the form into a team.set. It runs once when the form opens and again on Save, and only what
    -- differs between the two is written, so a setting a guildmate changed meanwhile is not put back.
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
        if data.badRole then return UI:DialogError(dlg, "Discord role, 17 to 20 digits") end
        local changed = false
        for field, value in pairs(data) do
            if field ~= "id" then
                if same(value, opened[field]) then data[field] = nil else changed = true end
            end
        end
        -- Teams no longer pick classes; an old pick is cleared.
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
        local del = UI:Button(body, "Delete team", 110, function()
            UI:Confirm("Delete team", "Delete " .. team.name .. "?|nIts members, raid nights and log go with it.",
                "Delete team", function()
                if add("team.delete", { id = team.id }) then selectedTeam = nil end
                refresh()
            end)
        end)
        del:SetPoint("BOTTOMLEFT", dlg, "BOTTOMLEFT", 12, 10)
    end
end

-- Add members ticks any number of guild members in the shared picker and puts them all on the team at once (Parker,
-- 2026-12-12). Picks fill the team's open Active places in the order they were ticked, and the rest join as Standby,
-- so Active never passes the team's size.
local function addMemberDialog(team)
    local active = 0
    for _, standing in pairs(team.members or {}) do
        if standing == "active" then active = active + 1 end
    end
    local open = math.max(0, (team.size or 0) - active)
    UI:PickMembers({
        title = "Add members, " .. team.name,
        action = "Add",
        exclude = function(m) return team.members and team.members[m.key] ~= nil end,
        status = function(keys)
            local n = #keys
            if n == 0 then
                if open == 0 then return "Active is full at " .. team.size .. ", new members join as Standby" end
                return open .. " of " .. team.size .. " Active " .. (open == 1 and "place" or "places") .. " open"
            end
            local toActive = math.min(n, open)
            local parts = {}
            if toActive > 0 then parts[#parts + 1] = toActive .. " to Active" end
            if n > toActive then parts[#parts + 1] = (n - toActive) .. " to Standby" end
            return n .. " picked, " .. table.concat(parts, ", ")
        end,
        onPick = function(keys)
            -- Everyone picked goes in with one write. The first fill the open Active places.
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

------------------------------------------------------------------------------------------------------------
-- The team list
------------------------------------------------------------------------------------------------------------

local function listRow(i)
    local row = listRows[i]
    if row then return row end
    row = CreateFrame("Button", nil, list)
    row:SetHeight(44)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * 44)
    row:SetPoint("RIGHT")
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
    row.name:SetPoint("RIGHT", -6, 0)
    row.name:SetWordWrap(false)
    row.sub = UI:Text(row, "GameFontHighlightSmall")
    row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -4)
    row.sub:SetPoint("RIGHT", -6, 0)
    row.sub:SetTextColor(0.8, 0.8, 0.8)
    row.sub:SetWordWrap(false)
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

-- A team matches the search when its name or one of its members' names holds the text.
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
        -- The second line gives how full the team is and the player's place on it.
        -- Only Active members count towards the team's size, as on the team's own page.
        local active = 0
        for _, standing in pairs(team.members) do
            if standing == "active" then active = active + 1 end
        end
        local sub = active .. "/" .. team.size .. " filled"
        local standing = team.members[me()]
        if team.leader == me() then
            sub = sub .. ", |cff40d040Leading|r"
        elseif team.officers[me()] then
            sub = sub .. ", |cff40d040Officer|r"
        elseif standing then
            sub = sub .. ", |cff40d040" .. (standing == "active" and "Member" or STANDING[standing]) .. "|r"
        elseif team.applied[me()] then
            sub = sub .. ", |cffffd100Applied|r"
        end
        if Ledger:RunsTeam(team.id) then
            local waiting = count(team.applied)
            if waiting > 0 then
                sub = sub .. ", |cffffd100" .. waiting .. (waiting == 1 and " request" or " requests") .. "|r"
            end
        end
        row.sub:SetText(sub)
        row.sel:SetShown(team.id == selectedTeam)
        row:Show()
    end
    for i = #teams + 1, #listRows do listRows[i]:Hide() end
    list.empty:SetShown(#teams == 0)
    list.empty:SetText(searchText ~= "" and "No match" or "No teams yet")
    list.newTeam:SetShown(Ledger:IsOfficerKey(me()))
end

------------------------------------------------------------------------------------------------------------
-- The team's detail
------------------------------------------------------------------------------------------------------------

-- The members list sits in its own column on the right, below the banner, running down the page (Parker,
-- 2026-12-10). It shows Name, Role, Other teams, Status, Gear and Attendance (Parker, 2026-12-12, over the earlier
-- tooltip-only rule); the row's tooltip keeps class, other teams and attendance too. right is a column's distance
-- from the row's right edge; Name takes what is left.
local MEMBERS_WIDTH = 425
local MEMBERS_BAR = 22 -- the room the members' scroll bar keeps at the column's right edge
local MEMBER_COLUMNS = {
    { key = "name",   label = "Name",        left = 6, right = 292 },
    { key = "role",   label = "Role",        right = 258, width = 32, justify = "CENTER" },
    { key = "others", label = "Other teams", right = 172, width = 82 },
    { key = "status", label = "Status",      right = 84, width = 86 },
    { key = "gear",   label = "Gear",        right = 46, width = 34, justify = "RIGHT" },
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
    -- The status light leads the status cell: green when seen in the last three days, gold within two weeks, red after.
    row.light = row:CreateTexture(nil, "ARTWORK")
    row.light:SetSize(8, 8)
    row.light:SetPoint("RIGHT", row.cells.status, "LEFT", -5, 0)
    -- A plain square shows its colour at full strength; the game's grey indicator dimmed it.
    row.light:SetTexture("Interface\\Buttons\\WHITE8X8")
    -- Every other row is shaded, as in the Roster.
    row.stripe = row:CreateTexture(nil, "BACKGROUND")
    row.stripe:SetAllPoints()
    UI.Shade(row.stripe, "stripe")
    row.stripe:SetShown(i % 2 == 0)
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture("Interface\\FriendsFrame\\UI-FriendsFrame-HighlightBar-Blue")
    hl:SetBlendMode("ADD")
    UI.RowFill(hl)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:AddLine(UI.ColoredName(self.key))
        GameTooltip:AddDoubleLine("Role", self.role and UI.ROLE_TEXT[self.role] or DASH, 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddDoubleLine("Class", self.cells.class:GetText(), 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddDoubleLine("Other teams", self.cells.others:GetText(), 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddDoubleLine("Attendance", self.cells.att:GetText(), 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddDoubleLine("Activity", self.seen or DASH, 0.8, 0.8, 0.8, 1, 1, 1)
        GameTooltip:AddLine("Light, green seen in 3 days, yellow 3 to 14 days, red longer", 0.7, 0.7, 0.7, true)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
    row:SetScript("OnClick", function(self)
        local team = Ledger:State().teams[selectedTeam]
        if not team or not Ledger:RunsTeam(team.id) then return end
        -- Status and Role open side menus of their own, so the menu stays short. Parker, 2026-12-10.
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
        -- The main role is the member's own, guild-wide: the Roster shows the same.
        items[#items + 1] = { "Main role (guild-wide)", sub = roles }
        if team.leader == me() and key ~= me() then
            local promoted = team.officers[key]
            items[#items + 1] = { promoted and "Remove team officer" or "Make team officer", function()
                add("team.officer", { id = team.id, m = key, on = not promoted })
            end }
        end
        -- Team officers remove members too, though not the leader or another officer.
        if key ~= me() and key ~= team.leader and (team.leader == me() or not team.officers[key]) then
            items[#items + 1] = { "Remove from team", function()
                local ask = "Remove " .. UI.MemberName(key) .. " from " .. team.name .. "?|n" ..
                    "Their answers for the team's nights and its loot history stay."
                UI:Confirm("Remove from team", ask, "Remove", function()
                    add("team.member", { id = team.id, m = key, op = "remove" })
                end)
            end }
        end
        -- Whisper and Invite, as on the Roster, for anyone but the player.
        if key ~= me() then
            local name = UI.MemberName(key)
            items[#items + 1] = { "Whisper", function() if ChatFrame_SendTell then ChatFrame_SendTell(name) end end }
            items[#items + 1] = { "Invite", function()
                if C_PartyInfo and C_PartyInfo.InviteUnit then C_PartyInfo.InviteUnit(name) end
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
    row:SetHeight(24)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * 24)
    local stripe = row:CreateTexture(nil, "BACKGROUND")
    stripe:SetAllPoints()
    UI.Shade(stripe, i % 2 == 0 and "stripe" or "well")
    row:SetPoint("RIGHT")
    row.name = UI:Text(row, "GameFontHighlight")
    row.name:SetPoint("LEFT", 6, 0)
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
    -- A log line wraps onto a second line when it is long, so names are never cut off.
    row = UI:Text(detail.log, "GameFontHighlightSmall")
    if i == 1 then row:SetPoint("TOPLEFT", 6, 0) else row:SetPoint("TOPLEFT", logRows[i - 1], "BOTTOMLEFT", 0, -4) end
    row:SetPoint("RIGHT", -6, 0)
    row:SetWordWrap(true)
    row:SetJustifyH("LEFT")
    logRows[i] = row
    return row
end

-- A loot line gives the date, the item in its quality colour, the winner and the reason, and opens the item on
-- the Loot page when clicked.
local function lootRow(i)
    local row = lootRows[i]
    if row then return row end
    row = CreateFrame("Button", nil, detail.loot)
    row:SetHeight(22)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * 22)
    row:SetPoint("RIGHT")
    -- Date, item, who and how, in columns as the design's loot table has them.
    local function cell(left, right, grey)
        local fs = UI:Text(row, grey and "GameFontDisable" or "GameFontHighlight")
        fs:SetPoint("LEFT", row, "LEFT", left, 0)
        if right then fs:SetPoint("RIGHT", row, "LEFT", right, 0) else fs:SetPoint("RIGHT", -4, 0) end
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
        return fs
    end
    row.date = cell(8, 54, true)
    row.item = cell(58, 0)
    row.who = cell(0, 0)
    row.how = cell(0, nil, true)
    row:SetScript("OnSizeChanged", function(self, w)
        w = w or self:GetWidth() or 400
        self.item:SetPoint("RIGHT", self, "LEFT", 58 + (w - 58) * 0.5, 0)
        self.who:SetPoint("LEFT", self, "LEFT", 62 + (w - 58) * 0.5, 0)
        self.who:SetPoint("RIGHT", self, "LEFT", 58 + (w - 58) * 0.72, 0)
        self.how:SetPoint("LEFT", self, "LEFT", 62 + (w - 58) * 0.72, 0)
    end)
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture("Interface\\FriendsFrame\\UI-FriendsFrame-HighlightBar-Blue")
    hl:SetBlendMode("ADD")
    row:SetScript("OnEnter", function(self)
        if not self.itemId then return end
        ns.TipOwner(self)
        GameTooltip:SetHyperlink("item:" .. self.itemId)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", GameTooltip_Hide)
    row:SetScript("OnClick", function(self)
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

-- The raid buffs row shows, under the team's header, every buff and then every debuff the guild's classes bring,
-- as icons: bright when an Active member brings it, greyed when nobody does. The tooltip names the effect, what
-- it does and who brings it.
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
    local counts = {}
    local n = 0
    for row, kind in ipairs({ "buff", "debuff" }) do
        local have = 0
        local label = detail.effectLabels[row]
        label:SetText(kind == "buff" and "Buffs" or "Debuffs")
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
            chip:SetPoint("TOPLEFT", detail.classes, "TOPLEFT", 70 + (i - 1) * (EFFECT_SIZE + 3),
                -2 - (row - 1) * (EFFECT_SIZE + 4))
            chip:Show()
            if not item.grey then have = have + 1 end
        end
        counts[#counts + 1] = (kind == "buff" and "Buffs " or "Debuffs ") .. have .. " of " .. #groups[kind]
    end
    for i = n + 1, #classChips do classChips[i]:Hide() end
    detail.classesLabel:SetText("Raid buffs and debuffs")
    detail.classesBar.right:SetText(table.concat(counts, ", "))
end

-- Lines fills a block of label and value lines, made on first use, and gives back how many it showed.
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
            -- The middle cell stops short of the value, so a long raid name is cut rather than run into it.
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

-- The members table sorts by its headings the way the Roster does.
local memberSort = UI.NewSort({
    name = function(key) return UI.MemberName(key):lower() end,
    role = function(key)
        local order = { tank = 1, healer = 2, melee = 3, ranged = 4 }
        return order[UI.MainRole(key) or ""]
    end,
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
    local na, nb = UI.MemberName(a), UI.MemberName(b)
    if na ~= nb then return na < nb end
    return a < b
end)

local function fillDetail(state)
    local team = selectedTeam and state.teams[selectedTeam]
    detail:SetShown(team ~= nil)
    page.none:SetShown(team == nil)
    if not team then return end
    local mine = team.members[me()]
    local runs = Ledger:RunsTeam(team.id)

    -- The banner takes the colours of the team's first raid night.
    local raid = bannerRaid(team)
    local c = BANNERS[raid] or PLAIN_BANNER
    gradient(detail.bannerBg, "HORIZONTAL", c[1], c[2], c[3], 1, c[4], c[5], c[6], 1)
    local art = bannerArt(raid)
    detail.bannerArt:SetShown(art ~= nil)
    -- SetTexture reports a file it could not load, and the banner then keeps its colours alone.
    if art and detail.bannerArt:SetTexture(art) == false then detail.bannerArt:Hide() end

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
    local facts = { team.size .. "-player", "Leader " .. UI.MemberName(team.leader),
        active .. "/" .. team.size .. " filled" }
    if scored > 0 then facts[#facts + 1] = math.floor(total * 100 / scored + 0.5) .. "% attendance" end
    local nxt = nextNight(team.id)
    facts[#facts + 1] = nxt and ("Next " .. whenText(nxt.at)) or "No raid planned"
    detail.facts:SetText(table.concat(facts, ", "))
    -- The Loot tag names the rule in force and whether it is the guild's or the team's own.
    local rule, plusOne, ownRule, ownPlus = Ledger:RuleFor(team.id)
    -- Two lines, as Parker asked: the heading, then the rule in white under it.
    detail.lootTag.text:SetText("Loot System:|n|cffffffff" .. (UI.RULE_NAMES[rule] or rule) .. (plusOne and " +1" or "")
        .. "|r")
    detail.lootTag:SetWidth((detail.lootTag.text:GetStringWidth() or 80) + 16)
    detail.lootTag:SetHeight((detail.lootTag.text:GetStringHeight() or 24) + 8)
    detail.lootTag.tip = (ownRule or ownPlus) and "Team's own rule" or "Guild's rule"
    fillClasses(team)
    -- The leadership sees a prompt where the note would be, and clicks it to write or change the note.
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

    -- Requirements read the Active members by main role against the team's targets, red where short.
    -- Damage is melee and ranged. A member whose old role still reads plain DPS shows on a DPS line of its own.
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
        -- Every role reads "have of wanted", a dash where the team set no target.
        local item = { UI.RoleIcon(r[1], 14) .. " " .. r[2], have[r[1]] .. " of " .. (want > 0 and want or DASH),
            color = short and { 1, 0.3, 0.3 } or nil }
        -- The team's leadership sets each target by clicking its line.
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
        req[#req + 1] = item
    end
    req[#req + 1] = { "Lowest gear", (team.minGear and team.minGear > 0) and tostring(team.minGear) or "None" }
    local reqLines = fillLines(detail.req, req)

    local nights = {}
    for _, n in ipairs(team.nights or {}) do
        -- Short day names leave the raid its room, so "Hyjal Summit" reads whole.
        local wd, start = Ledger:NightInGuildTime(n.wd, n.start)
        nights[#nights + 1] = { UI.WEEKDAYS_SHORT[wd], "|cffaaaaaa" .. UI.Clock(start) .. ", " ..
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

    -- A member who posted Absent for one of the team's nights in the coming week is benched for it, and the
    -- status names the first such day.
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

    -- Members: Active first, then Standby, then Bench (STYLE.md L18); the heading sorts order each group, and the
    -- name settles the rest.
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
    -- The bar counts each standing: Active against the team's size, then Standby and Bench (Parker, 2026-12-12).
    detail.membersBar.right:SetText(string.format("%d/%d Active, %d Standby, %d Bench", active, team.size,
        counts.reserve or 0, counts.bench or 0))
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
        y = y + ROW_HEIGHT
        row.key = key
        local r, g, b, seen = light(key)
        row.light:SetVertexColor(r, g, b)
        row.seen = seen
        local tag = key == team.leader and "  |cffffd100Lead|r"
            or (team.officers[key] and "  |cffffd100Officer|r" or "")
        local cr, cg, cb = UI.ClassColor(key)
        row.cells.name:SetText(string.format("|cff%02x%02x%02x%s|r%s", cr * 255, cg * 255, cb * 255,
            UI.MemberName(key), tag))
        -- The member's main role as its icon: tank, healer, melee or ranged.
        local role = UI.MainRole(key)
        row.cells.role:SetText(role and UI.RoleIcon(role, 14) or DASH)
        row.role = role
        local out = benchedOn[key]
        row.cells.status:SetText(STANDING[standing] .. (out and (" |cffffd100Benched " .. out .. "|r") or ""))
        if standing == "active" then
            row.cells.status:SetTextColor(1, 1, 1)
        else
            row.cells.status:SetTextColor(0.6, 0.6, 0.6)
        end
        local m = ns.Roster:Get(key)
        local cls = m and m.class and LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[m.class]
        row.cells.class:SetText(cls or DASH)
        row.cells.class:SetTextColor(1, 1, 1)
        local ilvl = m and m.ilvl
        row.cells.gear:SetText(ilvl and tostring(math.floor(ilvl)) or DASH)
        local low = ilvl and team.minGear and team.minGear > 0 and ilvl < team.minGear
        if low then row.cells.gear:SetTextColor(1, 0.3, 0.3) else row.cells.gear:SetTextColor(1, 1, 1) end
        local others = teamsOf(state, key, team.id)
        row.cells.others:SetText(#others > 0 and table.concat(others, ", ") or DASH)
        local attended, counted = Ledger:Attendance(key, team.id)
        row.cells.att:SetText(counted > 0 and (math.floor(attended * 100 / counted + 0.5) .. "%") or DASH)
        row:SetAlpha(m and m.online and 1 or 0.75)
        row:Show()
    end
    for i = #keys + 1, #memberRows do memberRows[i]:Hide() end
    detail.members:SetHeight(math.max(1, y))
    -- The rows are as wide as the column shows, so Role, Status and Gear are never pushed out of sight.
    local seen = detail.membersScroll:GetWidth() or 0
    if seen > 0 then detail.members:SetWidth(math.max(1, seen - MEMBERS_BAR)) end
    -- The scroll bar shows only when the members overflow, so a short list carries no stray arrows beside it.
    detail.membersScroll:UpdateBar()

    -- Applications and the log sit under the members for the team's leadership only. The members table is as tall
    -- as its rows, up to the room left after the strip's own minimum, and the strip takes the rest. A folded
    -- section shrinks to its bar.
    local leads = Ledger:RunsTeam(team.id)
    local readsLog = runs or (mine and ns.Ledger:TeamLogOpen(team) == "team")
    local membersOpen = not detail.membersBar:IsFolded()
    detail.membersHead:SetShown(membersOpen)
    detail.membersScroll:SetShown(membersOpen)
    detail.lower:SetShown(true)
    -- The members run down their own column to the page's foot.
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
    -- Loot history and the audit log share one section, with a switch at its top for those who may read the log
    -- (Parker, 2026-12-10); requests, for the team's leadership, take the strip's right side.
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
    -- The first column keeps a width the player dragged it to, and the others share the rest.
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
        col[1]:SetWidth(w)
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
        local cr, cg, cb = UI.ClassColor(item.to)
        row.date:SetText(UI.MONTHS[mo]:sub(1, 3) .. " " .. d)
        row.item:SetText(name or ("Item " .. item.item))
        row.item:SetTextColor(qr, qg, qb)
        row.who:SetText(UI.MemberName(item.to))
        row.who:SetTextColor(cr, cg, cb)
        row.how:SetText((item.how == "won" or item.how == "roll") and item.roll and ("Won with " .. item.roll)
            or (item.how == "de" and "Disenchanted" or "Looted"))
        row:GetScript("OnSizeChanged")(row, detail.loot:GetWidth())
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
    -- Requests wait in an inbox beside Team settings, its count lit while any wait. Parker, 2026-12-10.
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
        row.name:SetText(UI.MemberName(key))
        row.name:SetTextColor(UI.ClassColor(key))
        row.accept:SetScript("OnClick", function()
            -- An accepted request takes an open Active place, or joins as Standby when the team is full, as the
            -- member picker does. The team is read again at the click, since the list may be a moment old.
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
                lines[#lines + 1] = UI.Hex("dim") .. UI.LogTime(line.t) .. "|r  " .. UI.LogSentence(line)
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

------------------------------------------------------------------------------------------------------------
-- Building the page
------------------------------------------------------------------------------------------------------------

local function build(container)
    page = container
    Ledger = ns.Ledger
    local searchBox = UI:CreateSearchBox(page, "Search teams and members", function(text)
        searchText = text
        refresh()
    end)
    -- A place for the team's raid logs, to view in game later: shown now, greyed out. Parker, 2026-12-10.
    local logs = UI:FlatButton(page.toolbar, "Logs", 70)
    UI.FitButton(logs)
    logs:SetPoint("LEFT", searchBox, "RIGHT", 10, 0)
    logs:Disable()
    if logs.SetMotionScriptsWhileDisabled then logs:SetMotionScriptsWhileDisabled(true) end
    logs:SetScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:SetText("Team logs", 1, 1, 1)
        GameTooltip:AddLine("Raid logs to view in game, coming later", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    logs:SetScript("OnLeave", GameTooltip_Hide)
    page.logsButton = logs

    -- The team list is a column of rows divided by dark rules, the picked team lit with a gold wash.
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

    -- The team list folds into a thin strip on its inner edge and resizes from the grip beside it.
    listBar:SetPoint("TOPRIGHT", -15, 0)
    list:SetPoint("BOTTOMRIGHT", -15, 40)
    list.newTeam:SetPoint("LEFT", 6, 0)
    list.newTeam:SetPoint("RIGHT", -20, 0)
    UI:FoldColumn(listFrame, { key = "teams.list", label = "Teams", width = LIST_WIDTH, resizable = true,
        min = 150, max = 360, hide = { listBar, list, list.newTeam } })

    page.none = UI:Text(page, "GameFontDisableLarge", "No team picked")
    page.none:SetPoint("CENTER", LIST_WIDTH / 2, 0)

    detail = CreateFrame("Frame", nil, page)
    detail:SetPoint("TOPLEFT", listFrame, "TOPRIGHT", 8, 0)
    detail:SetPoint("BOTTOMRIGHT", -4, 4)

    -- The banner carries the raid's colours behind a dark shade, so the gold name and the facts stay readable.
    local banner = CreateFrame("Frame", nil, detail)
    banner:SetPoint("TOPLEFT")
    banner:SetPoint("TOPRIGHT")
    banner:SetHeight(78)
    detail.bannerBg = banner:CreateTexture(nil, "BACKGROUND", nil, -2)
    detail.bannerBg:SetAllPoints()
    -- The art's picture fills the top left of its file, and the banner shows a band across its middle.
    detail.bannerArt = banner:CreateTexture(nil, "BACKGROUND", nil, -1)
    detail.bannerArt:SetAllPoints()
    detail.bannerArt:SetTexCoord(0, 0.68, 0.24, 0.44)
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
    detail.title = UI:Text(banner, "GameFontNormalHuge")
    detail.title:SetPoint("TOPLEFT", 14, -12)
    detail.facts = UI:Text(banner, "GameFontHighlight")
    detail.facts:SetPoint("TOPLEFT", detail.title, "BOTTOMLEFT", 0, -6)
    detail.facts:SetPoint("RIGHT", -14, 0)
    detail.facts:SetWordWrap(false)
    detail.note = UI:Text(banner, "GameFontNormalSmall")
    detail.note:SetPoint("TOPLEFT", detail.facts, "BOTTOMLEFT", 0, -4)
    detail.note:SetPoint("RIGHT", -14, 0)
    detail.note:SetWordWrap(false)
    detail.noteButton = CreateFrame("Button", nil, banner)
    detail.noteButton:SetAllPoints(detail.note)
    detail.noteButton:SetScript("OnClick", function()
        local team = Ledger:State().teams[selectedTeam]
        if not team then return end
        local dlg = UI:Dialog("Pinned note, " .. team.name, 460, 140)
        local form = UI:Panel(dlg.body, "Shown at the top of the team", 432)
        form:SetPoint("TOPLEFT")
        local box = UI:EditBox(nil, nil, 320)
        box:SetMaxLetters(200)
        box:SetText(team.note or "")
        form:AddRow("Note", box)
        UI:FitDialog(dlg, form)
        UI:DialogButton(dlg, "Save", function()
            if add("team.set", { id = team.id, note = clearable(box:GetText()) }) then UI:CloseDialog() end
        end)
        UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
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
    -- The join button keeps its place whether or not Team settings shows.
    detail.settings:HookScript("OnHide", function() detail.join:SetPoint("RIGHT", detail.settings, "RIGHT") end)
    detail.settings:HookScript("OnShow", function() detail.join:SetPoint("RIGHT", detail.settings, "LEFT", -6, 0) end)

    -- Under the banner the page splits in two: the members in a column of their own on the right, everything else
    -- in the main column beside them.
    detail.side = CreateFrame("Frame", nil, detail)
    detail.side:SetPoint("TOPRIGHT", banner, "BOTTOMRIGHT", 0, -8)
    detail.side:SetPoint("BOTTOMRIGHT")
    detail.side:SetWidth(MEMBERS_WIDTH)
    detail.main = CreateFrame("Frame", nil, detail)
    detail.main:SetPoint("TOPLEFT", banner, "BOTTOMLEFT", 0, -8)
    detail.main:SetPoint("BOTTOMRIGHT", detail.side, "BOTTOMLEFT", -8, 0)

    -- Requirements and Schedule sit side by side under the banner in a grid as tall as the taller of the two.
    local function relayout() refresh() end
    detail.grid = CreateFrame("Frame", nil, detail)
    detail.grid:SetPoint("TOPLEFT", banner, "BOTTOMLEFT", 0, -8)
    detail.grid:SetPoint("RIGHT", detail.main, "RIGHT")
    detail.grid:SetHeight(80)
    local reqBar = UI:SectionBar(detail, "Requirements", "teams.req", relayout)
    detail.reqBar = reqBar
    reqBar:SetPoint("TOPLEFT", detail.grid, "TOPLEFT")
    -- Requirements' lines are short, so Schedule takes the larger share and raid names read whole.
    reqBar:SetPoint("RIGHT", detail.main, "CENTER", -28, 0)
    -- The title has the bar to itself: the counts below are of Active members, as the rows' tooltips say.
    detail.req = CreateFrame("Frame", nil, detail)
    detail.req:SetPoint("TOPLEFT", reqBar, "BOTTOMLEFT", 0, -2)
    detail.req:SetPoint("RIGHT", reqBar, "RIGHT")
    detail.req:SetHeight(60)

    detail.scheduleBar = UI:SectionBar(detail, "Schedule", "teams.schedule", relayout)
    detail.scheduleBar:SetPoint("TOPLEFT", detail.grid, "TOP", -12, 0)
    detail.scheduleBar:SetPoint("RIGHT", detail.main, "RIGHT")
    -- The team's leaders change the weekly nights from the Schedule bar, which opens Team settings; a single
    -- night changes from the Calendar.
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

    -- The classes row runs across the page above the members: approved classes, or the buffs they bring.
    -- The raid buffs and debuffs fold like the page's other sections. Parker, 2026-12-10.
    detail.classesBar = UI:SectionBar(detail, "Classes", "teams.classes", relayout)
    detail.classesBar:SetPoint("TOPLEFT", detail.grid, "BOTTOMLEFT", 0, -12)
    detail.classesBar:SetPoint("RIGHT", detail.main, "RIGHT")
    detail.classesLabel = detail.classesBar.title
    detail.classes = CreateFrame("Frame", nil, detail)
    detail.classes:SetHeight(2 * (EFFECT_SIZE + 4) + 2)
    detail.effectLabels = {}
    for row = 1, 2 do
        local label = UI:Text(detail.classes, "GameFontDisable")
        label:SetPoint("TOPLEFT", 8, -2 - (row - 1) * (EFFECT_SIZE + 4) - 5)
        detail.effectLabels[row] = label
    end
    detail.classes:SetPoint("TOPLEFT", detail.classesBar, "BOTTOMLEFT", 0, -2)
    detail.classes:SetPoint("RIGHT", detail.main, "RIGHT")
    if detail.classes.SetClipsChildren then detail.classes:SetClipsChildren(true) end

    -- The members list has no fold: it is the column's whole purpose. Parker, 2026-12-10.
    detail.membersBar = UI:SectionBar(detail, "Members")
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
            -- Each heading sorts its column within the Active, Standby and Bench groups, as the Roster's do.
            local h = memberSort:Header(head, { key = col.key, label = col.label, left = 0, width = 10,
                justify = col.justify == "RIGHT" and "RIGHT" or nil }, function() refresh() end)
            h:ClearAllPoints()
            h:SetPoint("TOP")
            h:SetPoint("BOTTOM")
            if col.left then
                h:SetPoint("LEFT", head, "LEFT", col.left - 4, 0)
                h:SetPoint("RIGHT", head, "RIGHT", -col.right, 0)
            else
                h:SetPoint("RIGHT", head, "RIGHT", -col.right + 4, 0)
                h:SetWidth(col.width + 4)
            end
            if col.key == "status" then
                -- Hovering Status also explains the light's colours and the three standings.
                h:HookScript("OnEnter", function()
                    GameTooltip:AddLine("Light, green seen in 3 days, yellow 3 to 14 days, red longer", 1, 1, 1)
                    GameTooltip:AddLine("Active, core spot, going by default", 1, 1, 1)
                    GameTooltip:AddLine("Standby, fills open spots", 1, 1, 1)
                    GameTooltip:AddLine("Bench, held out by team leadership", 1, 1, 1)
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

    -- A team can hold forty members, more than fit, so the members scroll inside their own frame.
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

    -- The lower strip holds the team's loot history, then Applications for the leader and the team's log.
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
    detail.lootBar = UI:SectionBar(detail.lower, "Loot history")
    detail.lootBar:SetPoint("TOPLEFT")
    detail.lowerSeg = UI:Segment(detail.lootBar, 200, { { "loot", "Loot history" }, { "log", "Audit log" } },
        function(v)
            lowerView = v
            refresh()
        end)
    -- The switch fills the bar's left end, flush with its edge. Parker, 2026-12-10.
    detail.lowerSeg:SetHeight(22)
    detail.lowerSeg:SetPoint("LEFT", 0, 0)
    detail.loot = CreateFrame("Frame", nil, detail.lower)
    detail.loot:SetPoint("TOPLEFT", detail.lootBar, "BOTTOMLEFT", 0, -4)
    detail.loot:SetPoint("BOTTOMRIGHT")
    if detail.loot.SetClipsChildren then detail.loot:SetClipsChildren(true) end
    detail.noLoot = UI:Text(detail.loot, "GameFontDisable", "No loot yet")
    detail.noLoot:SetPoint("TOPLEFT", 6, -2)
    -- Requests open from a button beside Team settings, as a small inbox that drops down under it.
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
    detail.noLog = UI:Text(detail.log, "GameFontDisable", "Nothing yet")
    detail.noLog:SetPoint("TOPLEFT", 6, 0)

    -- Each section's body sits in a sunken well under its bar, so the sections read apart. Parker, 2026-12-10.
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
