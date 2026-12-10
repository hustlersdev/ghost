-- RaidLoot lists what each of Forever's raid bosses has been seen to drop, from the item ids players have found
-- so far. Forever hides a raid's loot until someone loots it, so these lists grow as drops are found: add a line
-- { id, "Name" } under the boss. An entry whose id is not yet confirmed carries "?" as its third field; an item
-- found with no id yet waits in a comment until its id is known. Drops the guild records itself (the Loot history)
-- are merged in at run time, so the lists are a starting point, not a limit.

local ADDON, ns = ...

ns.RAID_LOOT = {
    ["Barrow Deeps"] = {
        ["Chillhowl"] = {
            { 279493, "Chillhowl's Dominion" }, { 278555, "Deepscar Knucklebreaker" },
            { 278611, "Legguards of Bitter Cold" },
            { 278657, "Deepwell Armguards" } },
        ["Khalith the Dreadspinner"] = {
            { 278664, "Gallowsbough" }, { 278934, "Dreadspun Legwraps" }, { 278936, "Mask of the Dreadmother" },
            { 278938, "Venomclasp Gauntlets" }, { 278939, "The Hanging Thread" }, { 278942, "Gravesilk Mantle" },
            { 279496, "Broodweaver's Sabatons" } },
        ["Amethrax"] = {
            { 278914, "Crystalheart Skullcap" }, { 278918, "Gemcutter's Grips" }, { 278920, "Talusguard Legplates" },
            { 278921, "Ring of Violet Diamonds" } },
        ["Elder Tangleclaw"] = {
            { 278668, "The Tangleclaw" }, { 279497, "Warbelt of the Wildlord" }, { 278669, "Blackmaw Chopper" },
            { 278958, "Greatbear Legguards" }, { 278960, "Crown of the Blackmaw" },
            { 278962, "Omenfur Pelt" }, { 278963, "Totem of Elders" } },
        ["Well of Sorrow"] = { { 278932, "Undertow Legplates" } },
        ["Trash"] = { { 278992, "Barrow Bastion" } },
    },
    ["Hyjal Summit"] = {
        ["Bandalar"] = {
            { 278202, "Dreampiercer" }, { 278203, "Moonwoven Leggings" }, { 278204, "Wildkeeper's Cord" },
            { 278205, "Longwatch Handguards" }, { 278206, "Dreamcaller's Visage" }, { 278207, "Ironoak Breastplate" },
            { 278208, "Seed of Eternity" }, { 278209, "Bandalar's Grasp" }, { 278210, "Moonwake Bands" },
            { 278211, "Grovewalker Treads" }, { 278212, "Mantle of the Greatstag" },
            { 278509, "Vest of the Lightless Sky" }, { 278496, "Starbreaker Gauntlets" },
            { 278519, "Votive Ring" }, { 278215, "Drape of the Black Thorn" }, { 278513, "Belt of Fallen Kingdoms" },
            { 278214, "Rootbreaker Boots" }, { 278213, "Stormroot Bindings" } },
        ["Ancient of Decay"] = {
            { 278251, "Blightbark Hauberk" }, { 279485, "Gloves of Unbound Thought" },
            { 278217, "Wyr'raendor, the Rotcleaver" },
            -- Wowhead lists this one as sold by a vendor in Stranglethorn, so it may not be a boss drop.
            { 272403, "Valiant's Waistguard", "?" } },
        ["Time-Lost Battalion"] = {
            { 278264, "Vaelorian's Clutches" }, { 278266, "Legionstriders" }, { 278267, "Legguards of the Last Stand" },
            { 278269, "Basaltus' Seal" }, { 278526, "Pauldrons of Zin-Azshari" },
            { 278520, "Moonscribe Trousers" } },
        ["Sylvestris Dusksong"] = {
            { 278278, "Libram of the Wild Sky" }, { 278272, "Belt of Restorative Gales" },
            { 278294, "Dusksong Dungarees" } },
        ["Old Gloomlurker"] = {
            { 278226, "Wand of Forgotten Wails" }, { 278227, "Dreadmire Hatchet" }, { 278413, "Mirewoven Mitts" },
            { 278414, "Miststalker Leggings" }, { 278416, "Belt of Faded Steps" }, { 278417, "Helm of the Murkwatch" },
            { 278418, "Suffocating Gauntlets" }, { 278419, "Old Gloomlurker Eye" },
            { 278420, "Robe of Unseen Whispers" }, { 278421, "Spaulders of Lost Paths" },
            { 278422, "Gloomhide Chestguard" }, { 278424, "Girdle of the Drowned" },
            { 278425, "Patient Terror Pauldrons" }, { 278426, "Gloomrunner's Ring" },
            { 278514, "Shroud of Bygone Thrones" }, { 278510, "Thunderwake Handguards" },
            { 278508, "Last Seer's Handwraps" }, { 278503, "Boots of Hidden Tracks" } },
        ["Gharalis the Abyssal"] = {
            { 278504, "Gharalis' Nightmare" }, { 278228, "Halberd of Regret" }, { 278428, "Cincture of Possession" },
            { 278430, "Rothide Handguards" }, { 278431, "Pauldrons of the Hollow God" },
            { 278432, "Helm of the Empty Vessel" }, { 278433, "Loop of Lingering Echoes" },
            { 278434, "Specterskin Bracers" }, { 278435, "Bands of the Abyss" },
            { 278436, "Leggings of Borrowed Flesh" }, { 278438, "Soulwake Gauntlets" },
            { 278439, "Monolith Sabatons" }, { 278440, "Totem of The Undergrove" }, { 278442, "Sunken Spaulders" },
            { 279491, "Stagspeaker Sash" }, { 280206, "Abysswalker Greathammer" }, { 279492, "Boots of Gentle Rain" },
            { 278545, "Dawnbloom Bracers" } },
        ["Kathris the Haunted"] = {
            { 278449, "Tunic of the Restless" }, { 278450, "Phantomspeaker Mask" },
            { 278463, "Shriekstep Slippers" }, { 279028, "Corrupted Pauldrons of the Warden" },
            { 279029, "Corrupted Pauldrons of the Sentinel" }, { 279030, "Corrupted Pauldrons of the Harbinger" },
            { 278445, "Vambraces of Bound Spirit" }, { 278453, "Whisperchain Amulet" } },
        ["Elder Minderel"] = {
            { 278312, "Frozen Shoulderpads" }, { 278480, "Foreststalker Treads" }, { 278542, "Dreamsap Wristguards" },
            { 278313, "Cowl of Winter's Grace" }, { 278541, "Vest of Unshackled Beasts" },
            { 278320, "Waistband of Ala'ro" } },
        ["Anara Chillwind"] = { -- also Prism of Duality, trinket, id not yet known
            { 278299, "Robe of Veiled Stars" }, { 278301, "Phasewalkers" }, { 278302, "Crown of the Crescent Hunt" },
            { 278303, "Shattering Star Girdle" }, { 278305, "Wand of Pale Light" }, { 278306, "Moonstep Slippers" },
            { 278309, "Starfall Leggings" }, { 278500, "Convergence Plate" }, { 278221, "Eventide Blade" } },
        ["Tracker Stillwind"] = { -- also Yjn'raathma, Sword of the Still Wind, id not yet known
            { 279040, "Corrupted Boots of the Warden" }, { 279041, "Corrupted Boots of the Sentinel" },
            { 279042, "Corrupted Boots of the Harbinger" }, { 278451, "Crown of Vigilance" },
            { 278389, "Wildweave Pants" } },
        ["Council of Thorns"] = { { 278443, "Leggings of Ancient Council" }, { 278456, "Rootbinder's Boots" } },
        ["Nythus the Dreadbound"] = { { 278464, "Gloves of Bitter Service" } },
        ["The Wild King"] = {
            { 280213, "Darkened Apotheosis Signet" }, { 278477, "Sorlandris, Branch of a Thousand Shapes" } },
    },
    ["Onyxia's Lair"] = {
        -- Onyxia keeps some of her older drops under their old ids. Those marked "?" are ids found for Forever that
        -- Wowhead's Forever database does not have yet.
        ["Onyxia"] = {
            { 278548, "Sash of the Broodmother" }, { 278549, "Bracers of Royal Authority" },
            { 278550, "Regent's Veil" }, { 278551, "Matron's Call" }, { 278552, "Grips of Influence" },
            { 278553, "Prestor's Stride" }, { 279031, "Corrupted Helm of the Warden" },
            { 279032, "Corrupted Helm of the Sentinel" }, { 279033, "Corrupted Helm of the Harbinger" },
            { 228166, "Key to the Kingdom" }, { 228162, "Deceit" }, { 228165, "Dragonslayer's Javelin" },
            { 17067, "Ancient Cornerstone Grimoire" }, { 17078, "Sapphiron Drape" }, { 279047, "Black Court Bindings" },
            { 17064, "Shard of the Scale", "?" }, { 17068, "Deathbringer", "?" },
            { 17075, "Vis'kag the Bloodletter", "?" },
            { 18205, "Eskhandar's Collar", "?" }, { 18813, "Ring of Binding", "?" } },
    },
}

-- RaidItemName names a listed raid drop by its id, for when the client has not loaded the item yet.
function ns.RaidItemName(id)
    for _, bosses in pairs(ns.RAID_LOOT) do
        for _, items in pairs(bosses) do
            for _, it in ipairs(items) do
                if it[1] == id then return it[2] end
            end
        end
    end
    return nil
end

-- RaidLoot gives a raid's drops by boss, as { boss, { { id, name, unconfirmed }, ... } } in the raid's boss order
-- with any other source (trash, a boss GHOST does not list) after, and the guild's own recorded drops from that
-- raid merged in.
function ns.RaidLoot(raidName)
    local byBoss, order = {}, {}
    local function add(boss, id, name, unsure)
        boss = boss and boss ~= "" and boss or "Trash"
        if not byBoss[boss] then
            byBoss[boss] = { list = {}, have = {} }
            order[#order + 1] = boss
        end
        local b = byBoss[boss]
        if b.have[id] then return end
        b.have[id] = true
        b.list[#b.list + 1] = { id = id, name = name, unconfirmed = unsure or nil }
    end
    for _, raid in ipairs(ns.RAIDS or {}) do
        if raid.name == raidName then
            for _, boss in ipairs(raid.bosses) do
                local name = type(boss) == "table" and boss[1] or boss
                for _, it in ipairs((ns.RAID_LOOT[raidName] or {})[name] or {}) do
                    add(name, it[1], it[2], it[3] == "?")
                end
            end
        end
    end
    for boss, items in pairs(ns.RAID_LOOT[raidName] or {}) do
        for _, it in ipairs(items) do add(boss, it[1], it[2], it[3] == "?") end
    end
    local state = ns.Ledger and ns.Ledger.State and ns.Ledger:State()
    for _, rec in pairs(state and state.loot or {}) do
        if rec.zone == raidName and type(rec.item) == "number" then add(rec.boss, rec.item, nil) end
    end
    local out = {}
    for _, boss in ipairs(order) do out[#out + 1] = { boss, byBoss[boss].list } end
    return out
end
