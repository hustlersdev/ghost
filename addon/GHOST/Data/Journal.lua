-- Journal is GHOST's own loot journal: every instance it knows, its bosses and what they drop, a search across all of
-- them, and the instance the player stands in. Raids come from Raids.lua and RaidLoot.lua; dungeons wait for their
-- own tables (ns.DUNGEONS and ns.DUNGEON_LOOT, same shapes), which Parker chose to add after the raids (2026-12-11).
-- The data is GHOST's own, from Wowhead's Forever database and the guild's own loot records, never another addon's.

local ADDON, ns = ...

ns.DUNGEONS = ns.DUNGEONS or {}
ns.DUNGEON_LOOT = ns.DUNGEON_LOOT or {}

local Journal = {}
ns.Journal = Journal

-- Short names players type for an instance, found by the search as well as its full name.
Journal.ALIASES = {
    ["Barrow Deeps"] = { "bd", "barrow" },
    ["Hyjal Summit"] = { "hs", "hyjal" },
    ["Onyxia's Lair"] = { "ony", "onyxia" },
}

-- Plain folds a name for matching: lower case, curly apostrophes as straight ones.
local function plain(text)
    return (tostring(text or ""):lower():gsub("\226\128\153", "'"))
end
Journal._plain = plain

local function bossNames(list)
    local out = {}
    for _, boss in ipairs(list or {}) do out[#out + 1] = type(boss) == "table" and boss[1] or boss end
    return out
end

-- Instances lists every instance in browse order: raids first, then dungeons, as
-- { name, kind = "raid" / "dungeon", size, level, bosses = { names } }.
function Journal.Instances()
    local out = {}
    for _, r in ipairs(ns.RAIDS or {}) do
        out[#out + 1] = { name = r.name, kind = "raid", size = r.size, bosses = bossNames(r.bosses) }
    end
    for _, d in ipairs(ns.DUNGEONS) do
        out[#out + 1] = { name = d.name, kind = "dungeon", size = d.size or 5, level = d.level,
            bosses = bossNames(d.bosses) }
    end
    return out
end

function Journal.Find(name)
    local want = plain(name)
    if want == "" then return nil end
    for _, inst in ipairs(Journal.Instances()) do
        if plain(inst.name) == want then return inst end
    end
    return nil
end

-- Drops gives an instance's loot by boss, as RaidLoot does: { { boss, { { id, name, unconfirmed }, ... } }, ... }.
function Journal.Drops(name)
    return ns.RaidLoot and ns.RaidLoot(name) or {}
end

-- Current names the known instance the player is in, or nil: by the instance's own name, then the zone's.
function Journal.Current()
    if IsInInstance and not IsInInstance() then return nil end
    local inst = GetInstanceInfo and Journal.Find((GetInstanceInfo()))
    if not inst and GetRealZoneText then inst = Journal.Find(GetRealZoneText()) end
    return inst and inst.name or nil
end

-- Search finds every drop whose item, boss or instance (or the instance's short name) matches the query, grouped
-- as { instance, boss, items }. itemName names an item from its id when the list has no name for it.
function Journal.Search(query, itemName)
    local q = plain(query)
    local out = {}
    if q == "" then return out end
    for _, inst in ipairs(Journal.Instances()) do
        local whole = plain(inst.name):find(q, 1, true) ~= nil
        for _, alias in ipairs(Journal.ALIASES[inst.name] or {}) do
            if alias == q then whole = true end
        end
        for _, group in ipairs(Journal.Drops(inst.name)) do
            local boss, items = group[1], group[2]
            local all = whole or plain(boss):find(q, 1, true) ~= nil
            local hits = {}
            for _, it in ipairs(items) do
                local n = it.name or (itemName and itemName(it.id)) or ""
                if all or plain(n):find(q, 1, true) then hits[#hits + 1] = it end
            end
            if #hits > 0 then out[#out + 1] = { instance = inst.name, boss = boss, items = hits } end
        end
    end
    return out
end
