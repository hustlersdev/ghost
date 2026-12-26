local ADDON, ns = ...

ns.RAIDS = {
    { name = "Barrow Deeps", size = 10, short = "Barrow", bosses = {
        "Amethrax", { "Chillhowl", "Deepscar Matriarch" }, "Elder Tangleclaw", "Khalith the Dreadspinner",
        "Well of Sorrow", { "Ravus and Darlissa", "Torment of the Sayaad", "Ravus", "Darlissa" },
        "Del'lynar Songwood", { "Sonya Darkhallow", "The Fallen Warden" }, "Umbrinoth",
    } },
    { name = "Hyjal Summit", size = 20, short = "Hyjal", bosses = {
        "Bandalar", "Ancient of Decay", { "Time-Lost Battalion", "Vaelorian" },
        { "Sylvestris Dusksong", "Sylvestris and Stormwraith" }, "Old Gloomlurker",
        "Gharalis the Abyssal", "Kathris the Haunted", { "Anara Chillwind", "Priestess of the Eclipse" },
        { "Elder Minderel", "Elder Minderei", "The Restoration of Ala'ro" },
        "Tracker Stillwind", { "Council of Thorns", "Mave Whisperwind", "Lady Starsong" },
        { "Nythus the Dreambound", "Nythus the Dreadbound" },
        { "The Wild King", "Valdrus Blackthorne" },
    } },
    { name = "Onyxia's Lair", size = 40, short = "Ony", bosses = { "Onyxia" } },
}

local function names(boss)
    return type(boss) == "table" and boss or { boss }
end

function ns.RaidOf(bossNames)
    local best, bestCount = nil, 0
    for _, raid in ipairs(ns.RAIDS) do
        local count = 0
        for _, boss in ipairs(raid.bosses) do
            for _, n in ipairs(names(boss)) do
                if bossNames[n] then
                    count = count + 1
                    break
                end
            end
        end
        if count > bestCount then best, bestCount = raid, count end
    end
    return best, bestCount
end
