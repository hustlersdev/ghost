-- Raids lists Forever's raids, which follow their own path rather than Classic's. All three went live on
-- 9 December 2026 and reset weekly. Each has its players, the short name the calendar's cells use, and its bosses
-- by the names the game reports when a fight ends, so a night can say how many it killed.
--
-- Loot tables are left out on purpose: Forever hides a raid's drops until someone loots them, so GHOST learns
-- them from the Loot history as they drop rather than shipping a guessed list. Boss order past the first is not
-- known; the lists keep the order the game's raid achievements use. Names marked "spelling unconfirmed" appear
-- spelt two ways in early guides, and both spellings count.

local ADDON, ns = ...

ns.RAIDS = {
    { name = "Barrow Deeps", size = 10, short = "Barrow", bosses = {
        "Amethrax", "Chillhowl", "Elder Tangleclaw", "Khalith the Dreadspinner", "Well of Sorrow",
        -- Behind the warded door, opened with the Brooch of the Wardens.
        "Ravus and Darlissa", "Del'lynar Songwood", "Sonya Darkhallow",
    } },
    { name = "Hyjal Summit", size = 20, short = "Hyjal", bosses = {
        "Bandalar", "Ancient of Decay", "Time-Lost Battalion", "Sylvestris Dusksong", "Old Gloomlurker",
        "Gharalis the Abyssal", "Kathris the Haunted", "Anara Chillwind",
        { "Elder Minderel", "Elder Minderei" }, -- spelling unconfirmed
        "Tracker Stillwind", "Council of Thorns",
        { "Nythus the Dreadbound", "Nythus the Dreambound" }, -- spelling unconfirmed
        "The Wild King",
    } },
    { name = "Onyxia's Lair", size = 40, short = "Ony", bosses = { "Onyxia" } },
}

local function names(boss)
    return type(boss) == "table" and boss or { boss }
end

-- RaidOf names the raid a set of boss names belongs to, by the most of them it lists, or nil.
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
