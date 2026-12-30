local ADDON, ns = ...

ns.DUNGEONS = ns.DUNGEONS or {}
ns.DUNGEON_LOOT = ns.DUNGEON_LOOT or {}

local Journal = {}
ns.Journal = Journal

Journal.ALIASES = {
    ["Barrow Deeps"] = { "bd", "barrow" },
    ["Hyjal Summit"] = { "hs", "hyjal" },
    ["Onyxia's Lair"] = { "ony", "onyxia" },
}

local function plain(text)
    return (tostring(text or ""):lower():gsub("\226\128\153", "'"))
end
Journal._plain = plain

local function bossNames(list)
    local out = {}
    for _, boss in ipairs(list or {}) do out[#out + 1] = type(boss) == "table" and boss[1] or boss end
    return out
end

local instances
function Journal.Deeper(a, b)
    if (a.max or 0) ~= (b.max or 0) then return (a.max or 0) > (b.max or 0) end
    if (a.min or 0) ~= (b.min or 0) then return (a.min or 0) > (b.min or 0) end
    return a.name < b.name
end

function Journal.Label(inst)
    return inst.size and (inst.name .. " (" .. inst.size .. ")") or inst.name
end

function Journal.Instances()
    if instances then return instances end
    local out = {}
    for _, r in ipairs(ns.RAIDS or {}) do
        out[#out + 1] = { name = r.name, kind = "raid", size = r.size, bosses = bossNames(r.bosses) }
    end
    local dungeons = {}
    for i, d in ipairs(ns.DUNGEONS) do dungeons[i] = d end
    table.sort(dungeons, Journal.Deeper)
    for _, d in ipairs(dungeons) do
        out[#out + 1] = { name = d.name, kind = "dungeon", size = d.size or 5, level = d.level,
            bosses = bossNames(d.bosses) }
    end
    for _, m in ipairs(ns.MISC or {}) do
        out[#out + 1] = { name = m.name, kind = "misc", needs = m.needs, tip = m.tip, unit = m.unit, items = m.items,
            bosses = bossNames(m.bosses) }
    end
    instances = out
    return out
end

function Journal.Count(inst, n)
    local unit = inst and inst.unit or { "boss", "bosses" }
    return n .. " " .. (n == 1 and unit[1] or unit[2])
end

function Journal.Find(name)
    local want = plain(name)
    if want == "" then return nil end
    for _, inst in ipairs(Journal.Instances()) do
        if plain(inst.name) == want then return inst end
    end
    local bare = want:gsub("^the ", "")
    for _, inst in ipairs(Journal.Instances()) do
        if (plain(inst.name):gsub("^the ", "")) == bare then return inst end
    end
    return nil
end

function Journal.Drops(name)
    return ns.RaidLoot and ns.RaidLoot(name) or {}
end

function Journal.Current()
    if IsInInstance and not IsInInstance() then return nil end
    local inst = GetInstanceInfo and Journal.Find((GetInstanceInfo()))
    if not inst and GetRealZoneText then inst = Journal.Find(GetRealZoneText()) end
    return inst and inst.name or nil
end

local function set(text)
    local out = {}
    for w in text:gmatch("%S+") do out[tonumber(w) or w] = true end
    return out
end

local WEAPONS = {
    WARRIOR = set("0 1 2 3 4 5 6 7 8 10 13 15 16 18"),
    PALADIN = set("0 1 4 5 6 7 8"),
    HUNTER = set("0 1 2 3 6 7 8 10 13 15 16 18"),
    ROGUE = set("0 2 3 4 7 13 15 16 18"),
    PRIEST = set("4 10 15 19"),
    SHAMAN = set("0 1 4 5 10 13 15"),
    MAGE = set("7 10 15 19"),
    WARLOCK = set("7 10 15 19"),
    DRUID = set("4 5 6 10 13 15"),
}
local ANY_WEAPON = set("14 20")
local ARMOR = {
    WARRIOR = set("1 2 3 4 6"),
    PALADIN = set("1 2 3 4 6 7 11"),
    HUNTER = set("1 2 3"),
    ROGUE = set("1 2"),
    PRIEST = set("1"),
    SHAMAN = set("1 2 3 6 9 11"),
    MAGE = set("1"),
    WARLOCK = set("1"),
    DRUID = set("1 2 8 11"),
}
local ANY_ARMOR = set("0 5")
local SHOOTS = set("WARRIOR HUNTER ROGUE")
local DUAL = SHOOTS
local WEAPON, ARMOR_CLASS, AMMO, RECIPE = 2, 4, 6, 9

local function classLine(id)
    if not (C_TooltipInfo and C_TooltipInfo.GetItemByID) then return nil end
    local lead = (ITEM_CLASSES_ALLOWED or "Classes: %s"):match("^(.-)%%s")
    if not lead or lead == "" then return nil end
    local data = C_TooltipInfo.GetItemByID(id)
    for _, line in ipairs(data and data.lines or {}) do
        local text = line.leftText
        if type(text) == "string" and not (issecretvalue and issecretvalue(text)) then
            text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            if text:sub(1, #lead) == lead then return text:sub(#lead + 1) end
        end
    end
    return nil
end

local function named(list, class, label)
    local other = LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]
    for name in list:gmatch("[^,]+") do
        name = strtrim(name)
        if name == label or name == other then return true end
    end
    return false
end

local wears = {}
function Journal.CanWear(id)
    if wears[id] ~= nil then return wears[id] end
    local label, class = UnitClass("player")
    if not (class and WEAPONS[class] and ns.GetItemInfoInstant) then return true end
    local _, _, _, loc, _, kind, sub = ns.GetItemInfoInstant(id)
    if not kind then return true end
    local gear = type(loc) == "string" and loc ~= "" and not loc:find("NON_EQUIP", 1, true)
    local ok = kind ~= RECIPE
    if gear and kind == WEAPON then
        ok = ANY_WEAPON[sub] or WEAPONS[class][sub] and (loc ~= "INVTYPE_WEAPONOFFHAND" or DUAL[class])
    elseif gear and kind == ARMOR_CLASS then
        ok = ANY_ARMOR[sub] or loc == "INVTYPE_CLOAK" or ARMOR[class][sub]
    elseif gear and kind == AMMO then
        ok = SHOOTS[class]
    end
    ok = ok and true or false
    if ok then
        local list = classLine(id)
        if list then ok = named(list, class, label) else ok = gear end
        if not ns.GetItemInfo(id) then return ok end
    end
    wears[id] = ok
    return ok
end

local ARMOR_TYPES = { "cloth", "leather", "mail", "plate" }
local BODY = {
    INVTYPE_HEAD = "head", INVTYPE_SHOULDER = "shoulder", INVTYPE_CHEST = "chest", INVTYPE_ROBE = "chest",
    INVTYPE_WRIST = "wrist", INVTYPE_HAND = "hands", INVTYPE_WAIST = "waist", INVTYPE_LEGS = "legs",
    INVTYPE_FEET = "feet",
}
local OTHER = {
    INVTYPE_WEAPON = "onehand", INVTYPE_WEAPONMAINHAND = "onehand", INVTYPE_2HWEAPON = "twohand",
    INVTYPE_WEAPONOFFHAND = "offhand", INVTYPE_HOLDABLE = "offhand", INVTYPE_SHIELD = "offhand",
    INVTYPE_RANGED = "ranged", INVTYPE_RANGEDRIGHT = "ranged", INVTYPE_THROWN = "ranged", INVTYPE_RELIC = "relic",
    INVTYPE_NECK = "neck", INVTYPE_CLOAK = "back", INVTYPE_FINGER = "ring", INVTYPE_TRINKET = "trinket",
}
Journal.GEAR = {
    { nil, "Armor type", title = true },
    { "cloth", "Cloth" }, { "leather", "Leather" }, { "mail", "Mail" }, { "plate", "Plate" },
    { nil, "Weapons and off hand", title = true },
    { "onehand", "One-handed" }, { "twohand", "Two-handed" }, { "offhand", "Off hand" }, { "shield", "Shield" },
    { "ranged", "Ranged" }, { "relic", "Relic" },
    { nil, "Slot", title = true },
    { "head", "Head" }, { "neck", "Neck" }, { "shoulder", "Shoulder" }, { "back", "Back" }, { "chest", "Chest" },
    { "wrist", "Wrist" }, { "hands", "Hands" }, { "waist", "Waist" }, { "legs", "Legs" }, { "feet", "Feet" },
    { "ring", "Ring" }, { "trinket", "Trinket" },
}

function Journal.IsGear(id, picks)
    if not next(picks) then return true end
    local token = ns.TIER_TOKENS[id]
    if token then return picks[token[1]] == true end
    if not ns.GetItemInfoInstant then return true end
    local _, _, _, loc, _, kind, sub = ns.GetItemInfoInstant(id)
    if not kind then return true end
    local slot = BODY[loc]
    if not slot then
        return (OTHER[loc] ~= nil and picks[OTHER[loc]] == true) or (loc == "INVTYPE_SHIELD" and picks.shield == true)
    end
    local typed, slotted = false, false
    for _, name in ipairs(ARMOR_TYPES) do typed = typed or picks[name] == true end
    for _, name in pairs(BODY) do slotted = slotted or picks[name] == true end
    if not (typed or slotted) then return false end
    if slotted and not picks[slot] then return false end
    return not typed or (kind == ARMOR_CLASS and ARMOR_TYPES[sub] ~= nil
        and picks[ARMOR_TYPES[sub]] == true)
end

function Journal.TierPieces(id, ownOnly)
    local token = ns.TIER_TOKENS[id]
    if not token then return nil end
    local _, class = UnitClass("player")
    local mine, rest = {}, {}
    for _, tier in ipairs(ns.TIER_SETS) do
        if tier.group == token[2] then
            local list = tier.class == class and mine or rest
            list[#list + 1] = { id = tier[token[1]], class = tier.class, spec = tier.spec }
        end
    end
    if ownOnly and #mine > 0 then return mine end
    for _, piece in ipairs(rest) do mine[#mine + 1] = piece end
    return mine
end

function Journal.Keep(groups, test, keepEmpty)
    local out = {}
    for _, g in ipairs(groups) do
        local items = {}
        for _, it in ipairs(g.items) do
            if test(it.id) then items[#items + 1] = it end
        end
        if #items > 0 or keepEmpty then
            out[#out + 1] = { instance = g.instance, boss = g.boss, items = items }
        end
    end
    return out
end

function Journal.Search(query, itemWords)
    local words = {}
    for w in plain(query):gmatch("%S+") do words[#words + 1] = w end
    local out = {}
    if #words == 0 then return out end
    for _, inst in ipairs(Journal.Instances()) do
        local place = plain(inst.name .. " " .. (ns.PlaceLabel and ns.PlaceLabel(inst.name) or "") .. " "
            .. table.concat(Journal.ALIASES[inst.name] or {}, " "))
        for _, group in ipairs(Journal.Drops(inst.name)) do
            local boss, items = group[1], group[2]
            local hits = {}
            for _, it in ipairs(items) do
                local hay = place .. " " .. plain(boss) .. " " .. plain(it.name or "") .. " " ..
                    plain(itemWords and itemWords(it.id) or "")
                local all = true
                for _, w in ipairs(words) do
                    if not hay:find(w, 1, true) then
                        all = false
                        break
                    end
                end
                if all then hits[#hits + 1] = it end
            end
            if #hits > 0 then out[#out + 1] = { instance = inst.name, boss = boss, items = hits } end
        end
    end
    return out
end
