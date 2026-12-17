local ADDON, ns = ...

ns.DUNGEONS = {
    { name = "Ragefire Chasm", min = 13, max = 18, zone = "Orgrimmar" },
    { name = "The Hall of Thanes", min = 13, max = 18, zone = "Ironforge", new = true },
    { name = "Ruins of Lordaeron", min = 15, max = 20, zone = "Tirisfal Glades", new = true },
    { name = "Wailing Caverns", min = 17, max = 24, zone = "The Barrens" },
    { name = "The Deadmines", min = 17, max = 26, zone = "Westfall" },
    { name = "Shadowfang Keep", min = 22, max = 30, zone = "Silverpine Forest" },
    { name = "Blackfathom Deeps", min = 24, max = 32, zone = "Ashenvale" },
    { name = "The Stockade", min = 24, max = 32, zone = "Stormwind City" },
    { name = "Excavation Site: Wetlands", key = "Excavation Site", min = 26, max = 31, zone = "Wetlands",
        new = true },
    { name = "City of Dalaran", min = 28, max = 33, zone = "Alterac Mountains", new = true },
    { name = "Gnomeregan", min = 29, max = 38, zone = "Dun Morogh" },
    { name = "Razorfen Kraul", min = 29, max = 38, zone = "The Barrens" },
    { name = "Scarlet Monastery Graveyard", key = "SM Graveyard", min = 30, max = 38, zone = "Tirisfal Glades" },
    { name = "Scarlet Monastery Library", key = "SM Library", min = 33, max = 41, zone = "Tirisfal Glades" },
    { name = "Scarlet Monastery Armory", key = "SM Armory", min = 36, max = 44, zone = "Tirisfal Glades" },
    { name = "The Drowned City", min = 35, max = 40, zone = "Stranglethorn Vale", new = true },
    { name = "Razorfen Downs", min = 37, max = 46, zone = "The Barrens" },
    { name = "Scarlet Monastery Cathedral", key = "SM Cathedral", min = 38, max = 46, zone = "Tirisfal Glades" },
    { name = "Krol'dok Stronghold", min = 40, max = 45, zone = "Riverglades", new = true },
    { name = "Uldaman", min = 41, max = 51, zone = "Badlands" },
    { name = "Zul'Farrak", min = 44, max = 54, zone = "Tanaris" },
    { name = "Maraudon", min = 46, max = 55, zone = "Desolace" },
    { name = "Alcaz Prison", min = 48, max = 53, zone = "Dustwallow Marsh", new = true },
    { name = "Sunken Temple", min = 50, max = 60, zone = "Swamp of Sorrows" },
    { name = "Blackrock Depths", min = 52, max = 60, zone = "Blackrock Mountain" },
    { name = "Dire Maul East", min = 54, max = 60, zone = "Feralas" },
    { name = "Blackmaw Hold", min = 55, max = 60, zone = "Azshara", new = true },
    { name = "Lower Blackrock Spire", min = 55, max = 60, zone = "Blackrock Mountain" },
    { name = "Dire Maul North", min = 56, max = 60, zone = "Feralas" },
    { name = "Dire Maul West", min = 56, max = 60, zone = "Feralas" },
    { name = "Scholomance", min = 58, max = 60, zone = "Western Plaguelands" },
    { name = "The Shaper's Terrace", min = 58, max = 60, zone = "Un'Goro Crater", new = true },
    { name = "Stratholme Main Gate", label = "Stratholme (Live)", min = 58, max = 60,
        zone = "Eastern Plaguelands" },
    { name = "Stratholme Service Gate", label = "Stratholme (Undead)", min = 58, max = 60,
        zone = "Eastern Plaguelands" },
    { name = "Upper Blackrock Spire", min = 59, max = 60, zone = "Blackrock Mountain" },
}

ns.DUNGEON_LOOT = ns.DUNGEON_LOOT or {}

for _, d in ipairs(ns.DUNGEONS) do
    d.key = d.key or d.name
    d.size = 5
    d.level = d.min .. "-" .. d.max
    d.bosses = d.bosses or {}
    local loot = {}
    for _, group in ipairs((ns.DUNGEON_DATA or {})[d.name] or {}) do
        local boss, items = group[1], {}
        for i, id in ipairs(group[2]) do items[i] = { id } end
        loot[boss] = items
        if boss ~= "Trash" then
            local names = { boss }
            for part in boss:gmatch("[^&]+") do
                part = part:match("^%s*(.-)%s*$")
                if part ~= boss then names[#names + 1] = part end
            end
            d.bosses[#d.bosses + 1] = #names > 1 and names or boss
        end
    end
    ns.DUNGEON_LOOT[d.name] = loot
end
ns.DUNGEON_DATA = nil

function ns.Dungeon(nameOrKey)
    for _, d in ipairs(ns.DUNGEONS) do
        if d.name == nameOrKey or d.key == nameOrKey then return d end
    end
    return nil
end

function ns.WishKey(name)
    local d = ns.Dungeon(name)
    return d and d.key or name
end

function ns.InstanceName(key)
    local d = ns.Dungeon(key)
    return d and d.name or key
end

function ns.PlaceLabel(name)
    local d = name and ns.Dungeon(name)
    return d and d.label or name
end
