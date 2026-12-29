local ADDON, ns = ...

ns.RAID_LOOT = {
    ["Barrow Deeps"] = {
        ["Chillhowl"] = {
            { 279493, "Chillhowl's Dominion" }, { 278555, "Deepscar Knucklebreaker" },
            { 278666, "Crystalstring Hornbow" }, { 18204, "Eskhandar's Pelt" }, { 278607, "Auroral Epaulets" },
            { 278611, "Legguards of Bitter Cold" }, { 278615, "Crown of the Hollow Queen" },
            { 278616, "Winterhide Cinch" }, { 278656, "Snowrunners" }, { 278657, "Deepwell Armguards" },
            { 277172, "Corrupted Chillhowl Shard" } },
        ["Khalith the Dreadspinner"] = {
            { 278664, "Gallowsbough" }, { 278939, "The Hanging Thread" }, { 278659, "Webwoven Sash" },
            { 278660, "Twin Fang Mantle" }, { 278934, "Dreadspun Legwraps" }, { 278935, "Scarletfang Vest" },
            { 278936, "Mask of the Dreadmother" }, { 278938, "Venomclasp Gauntlets" }, { 278942, "Gravesilk Mantle" },
            { 279496, "Broodweaver's Sabatons" }, { 277174, "Corrupted Dreadspinner Shard" } },
        ["Amethrax"] = {
            { 278614, "Strataspike" }, { 278658, "Crystalline Rampart" }, { 278662, "Garb of Endless Gleam" },
            { 278663, "Cabochon-Stitched Leggings" }, { 278914, "Crystalheart Skullcap" },
            { 278918, "Gemcutter's Grips" }, { 278919, "Pulsewalker Boots" }, { 278920, "Talusguard Legplates" },
            { 278921, "Ring of Violet Diamonds" }, { 279494, "Vambraces of Echoing Stone" },
            { 277179, "Corrupted Amethrax Shard" } },
        ["Elder Tangleclaw"] = {
            { 278668, "The Tangleclaw" }, { 278669, "Blackmaw Chopper" }, { 278963, "Totem of Elders" },
            { 278962, "Omenfur Pelt" }, { 278947, "Hands of the Ancestors" }, { 278958, "Greatbear Legguards" },
            { 278959, "Skyhowl Spaulder" }, { 278960, "Crown of the Blackmaw" }, { 278961, "Earthshaker Sabatons" },
            { 279497, "Warbelt of the Wildlord" }, { 277175, "Corrupted Tangleclaw Shard" } },
        ["Well of Sorrow"] = {
            { 278661, "Hexcalibur" }, { 278927, "Purified Loop" }, { 278928, "Manaflow Bracers" },
            { 278929, "Moonmist Mask" }, { 278930, "Stillwater Striders" },
            { 278931, "Breastplate of the Drowned Moon" }, { 278932, "Undertow Legplates" },
            { 278933, "Riptide Pendant" }, { 278667, "Sorrow's Reflection" },
            { 279495, "Leggings of Overwhelming Power" }, { 277178, "Corrupted Sorrowful Shard" } },
        ["Ravus and Darlissa"] = {
            { 278916, "Waistguard of Hidden Splendor" }, { 278964, "Darlissa's Embrace" },
            { 279034, "Corrupted Gloves of the Warden" }, { 279035, "Corrupted Gloves of the Sentinel" },
            { 279036, "Corrupted Gloves of the Harbinger" }, { 278965, "Lover's Guile" },
            { 278966, "Footpads of Secret Trysts" }, { 278967, "Kilt of Eternal Devotion" },
            { 278968, "Mantle of Desire" }, { 278969, "Idol of Primal Attraction" }, { 278556, "Sayaadstep Sandals" },
            { 278670, "Edge of Obsession" }, { 279498, "Locket of Forbidden Love" } },
        ["Del'lynar Songwood"] = {
            { 278941, "Songwood Grasps" }, { 278665, "Riftbite" }, { 278671, "Parallax" },
            { 278937, "Flickerstep Treads" }, { 278940, "Circlet of Preserved Moments" },
            { 278943, "Bracers of Elsewhere" }, { 278945, "The Uncertain Circle" },
            { 278971, "Gloves of Distant Self" }, { 278975, "Inverted Stopwatch" }, { 279499, "Paradox Band" } },
        ["Sonya Darkhallow"] = {
            { 278981, "Signet of Darkhallow" }, { 269027, "Sonya's Darkened Glaive" },
            { 278944, "Waistguard of the Inexorable" }, { 278957, "Buriza-Do Kyanon" },
            { 278976, "Footpads of Final Judgment" }, { 278977, "Nightwarden Bindings" },
            { 278978, "Bracers of Unending Watch" }, { 278979, "Warden's Resolve" }, { 278980, "Hunter's Trophy" },
            { 279503, "Talons of the Iron Raven" }, { 279037, "Corrupted Leggings of the Warden" },
            { 279038, "Corrupted Leggings of the Sentinel" }, { 279039, "Corrupted Leggings of the Harbinger" } },
        ["Umbrinoth"] = {
            { 278913, "Umbrinoth's Heart" }, { 278608, "Demonhide Harness" }, { 278613, "Pit Lord Pauldrons" },
            { 278655, "Felclaw Gauntlets" }, { 278678, "Drazhuul, Harvester of Empires" },
            { 278685, "Armplates of Dominion" }, { 278915, "Pauldrons of Shattered Summits" },
            { 278917, "Drape of the Black March" }, { 278922, "Legion Commander Mantle" },
            { 278923, "Grips of Tortured Worlds" }, { 278924, "Mooncrusher Handguards" },
            { 278925, "Skullforged Pauldrons" }, { 278926, "Fallen World Girdle" }, { 278946, "Deepburn Mantle" },
            { 278951, "Darklash Girdle" }, { 278956, "Doomseer Breastplate" },
            { 278970, "Legwraps of Gathering Flame" }, { 278973, "Warhide Vest" }, { 278985, "Felbrand" },
            { 278986, "Defiance Waistcord" }, { 278988, "Legionmaster's Handgrips" }, { 278989, "Worldbreaker Belt" },
            { 278990, "Left Tusk of Umbrinoth" }, { 280573, "Right Tusk of Umbrinoth" },
            { 278948, "Destructive Bindings", "?" }, { 278972, "Hood of Fractured Halls", "?" },
            { 278974, "Dreadbound Sabatons", "?" }, { 278987, "Doomwarden Spaulders", "?" } },
        ["Trash"] = {
            { 278992, "Barrow Bastion" }, { 279511, "Rootsilk Cuffs" }, { 279512, "Ring of Feral Hunger" },
            { 278991, "Ancient Verdict" }, { 279295, "Formula: Torch of Light" },
            { 279296, "Formula: Steadfast Libram" }, { 279297, "Formula: Libram of Infusion" },
            { 279298, "Formula: Totem of Urgency" }, { 279299, "Formula: Idol of Swiftness" },
            { 279300, "Formula: Idol of the Ursine Twins" }, { 279301, "Pattern: Elderwild Waistcord" },
            { 279302, "Pattern: Outlaw's Collar" }, { 279303, "Pattern: Elderwild Pants" },
            { 279304, "Pattern: Eternity Pauldrons" }, { 279305, "Pattern: Tranquil Wristguards" },
            { 279306, "Pattern: Mourning Handguards" }, { 279307, "Pattern: Wild Leather Armor Kit" },
            { 279308, "Plans: Ironwood Blade" }, { 279309, "Plans: Forest Defender's Axe" },
            { 279310, "Plans: Greenhammer" }, { 279311, "Plans: Evergreen Shield" },
            { 279312, "Plans: Depleted Thorium Sabatons" }, { 279313, "Plans: Heavy Thorium Gauntlets" },
            { 279314, "Plans: Azerothium Legplates" }, { 279315, "Pattern: Robes of Fiery Devastation" },
            { 279316, "Pattern: Mana-infused Cord" }, { 279317, "Pattern: Rime-encrusted Boots" },
            { 279318, "Pattern: Fel Cape" }, { 279319, "Pattern: Cloak of Earth and Sky" },
            { 279320, "Pattern: Felblood Soul Bag" }, { 279321, "Schematic: SAF-T Ultra Precision Scope" },
            { 279322, "Schematic: Hyper Deluxe Sniper Rifle Mk XVII" },
            { 18257, "Recipe: Major Rejuvenation Potion" }, { 18259, "Formula: Enchant Weapon - Spell Power" },
            { 18260, "Formula: Enchant Weapon - Healing Power" }, { 18291, "Schematic: Force Reactive Disk" } },
    },
    ["Hyjal Summit"] = {
        ["Bandalar"] = {
            { 278202, "Dreampiercer" }, { 278203, "Moonwoven Leggings" }, { 278204, "Wildkeeper's Cord" },
            { 278205, "Longwatch Handguards" }, { 278206, "Dreamcaller's Visage" }, { 278207, "Ironoak Breastplate" },
            { 278208, "Seed of Eternity" }, { 278209, "Bandalar's Grasp" }, { 278210, "Moonwake Bands" },
            { 278211, "Grovewalker Treads" }, { 278212, "Mantle of the Greatstag" },
            { 278509, "Vest of the Lightless Sky" }, { 278496, "Starbreaker Gauntlets" },
            { 278519, "Votive Ring" }, { 278215, "Drape of the Black Thorn" }, { 278513, "Belt of Fallen Kingdoms" },
            { 278214, "Rootbreaker Boots" }, { 278213, "Stormroot Bindings" },
            { 18202, "Eskhandar's Left Claw" } },
        ["Ancient of Decay"] = {
            { 278217, "Wyr'raendor, the Rotcleaver" }, { 278216, "Bulwark of Lost Seasons" },
            { 278271, "Seed of Unreason" }, { 278236, "Robe of Withered Boughs" },
            { 278237, "Mask of Festering Madness" }, { 278238, "Thornrot Treads" }, { 278239, "Grips of Fading Life" },
            { 278240, "Rootbound Girdle" }, { 278247, "Hood of Twisted Renewal" },
            { 278248, "Leggings of Forgotten Duty" }, { 278250, "Sporebloom Bracers" },
            { 278251, "Blightbark Hauberk" }, { 278253, "Fallen Grove Sabatons" }, { 278270, "Decayer's Drape" },
            { 278511, "Kaldorei Resistance Leggings" }, { 279484, "Shawl of the Seventh Vision" },
            { 279485, "Gloves of Unbound Thought" }, { 279486, "Dynastic Breastplate" },
            { 272403, "Valiant's Waistguard" },
            { 278497, "Cord of Ancient Burden" } },
        ["Time-Lost Battalion"] = {
            { 278218, "Rumination" }, { 278260, "Wraithfang Knives" }, { 278269, "Basaltus' Seal" },
            { 278264, "Vaelorian's Clutches" }, { 278256, "Belt of Endless Marches" },
            { 278257, "Spiritbound Wristguards" }, { 278259, "Phantom Commander Cloak" },
            { 278266, "Legionstriders" }, { 278267, "Legguards of the Last Stand" },
            { 278526, "Pauldrons of Zin-Azshari" }, { 278520, "Moonscribe Trousers" }, { 278539, "Astral Veil" },
            { 279489, "Starcaller Cord" },
            { 278254, "Footwraps of the Fallen Watch" }, { 278255, "Echoesworn Brigandine" },
            { 278258, "Greathelm of the Colossus" }, { 278263, "Spritewing Mantle" },
            { 278268, "Girdle of Living Granite" }, { 278498, "Astraea's Promise" } },
        ["Sylvestris Dusksong"] = {
            { 278219, "Featherstorm Longbow" }, { 278220, "Stormwraith's Talon" },
            { 278278, "Libram of the Wild Sky" }, { 278272, "Belt of Restorative Gales" },
            { 278273, "Roostkeeper's Visage" }, { 278275, "Cuirass of the Broken Oath" },
            { 278277, "Huntmaster's Gauntlets" }, { 278280, "Tempestwing Circlet" },
            { 278294, "Dusksong Dungarees" }, { 278295, "Girdle of Soothing Winds" },
            { 278296, "Aerieguard Breastplate" }, { 278546, "Shockseed Amulet" }, { 278547, "Nighthunt Signet" },
            { 18203, "Eskhandar's Right Claw" }, { 278274, "Summitrider Footpads" },
            { 278297, "Thundercrest Pauldrons" }, { 278298, "Skywarden Pendant" }, { 278537, "Great-Horn Gauntlets" },
            { 278499, "Kindred Bands" } },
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
            { 278229, "Soulrip Staff" }, { 278449, "Tunic of the Restless" }, { 278450, "Phantomspeaker Mask" },
            { 278463, "Shriekstep Slippers" }, { 278474, "Legplates of Mourning" },
            { 279028, "Corrupted Pauldrons of the Warden" }, { 279029, "Corrupted Pauldrons of the Sentinel" },
            { 279030, "Corrupted Pauldrons of the Harbinger" }, { 278445, "Vambraces of Bound Spirit" },
            { 278453, "Whisperchain Amulet" },
            { 278505, "Shackles of Lost Sisters" } },
        ["Elder Minderel"] = {
            { 278312, "Frozen Shoulderpads" }, { 278313, "Cowl of Winter's Grace" }, { 278317, "Shroud of Vitality" },
            { 278318, "Headdress of Enduring Faith" }, { 278319, "Leggings of the White Summit" },
            { 278320, "Waistband of Ala'ro" }, { 278480, "Foreststalker Treads" },
            { 278541, "Vest of Unshackled Beasts" }, { 278542, "Dreamsap Wristguards" }, { 278222, "Beastbreaker" },
            { 278315, "Helm of the Unbreakable" }, { 278501, "Blackthorne Boots" }, { 278321, "Snowdrift Bindings" },
            { 278322, "Bearclaw Bracers" }, { 278544, "Wildfang Chainmail" }, { 278314, "Chain of the Dark Elder" },
            { 278323, "Great Bear's Mark" }, { 278316, "Froststride Sabatons" }, { 278223, "Fang of the Forlorn" } },
        ["Anara Chillwind"] = {
            { 278221, "Eventide Blade" }, { 278304, "Prism of Duality" }, { 278299, "Robe of Veiled Stars" },
            { 278300, "Astral Bindings" }, { 278301, "Phasewalkers" }, { 278302, "Crown of the Crescent Hunt" },
            { 278303, "Shattering Star Girdle" }, { 278305, "Wand of Pale Light" }, { 278306, "Moonstep Slippers" },
            { 278307, "Starshaper Vestments" }, { 278309, "Starfall Leggings" },
            { 278310, "Gauntlets of Lunar Resolve" }, { 278311, "Ring of Last Light" }, { 278500, "Convergence Plate" },
            { 278524, "Moon Guard Warhelm" }, { 278538, "Oath of Elune" },
            { 279487, "Shoulders of the First Priestess" }, { 278308, "Moonsplitter Cord" },
            { 278540, "Starlight Throwing Knives" } },
        ["Tracker Stillwind"] = {
            { 278224, "Yjn'raathma, Sword of the Still Wind" }, { 278390, "Godhunter Grips" },
            { 278412, "Cloak of the Unerring" }, { 279040, "Corrupted Boots of the Warden" },
            { 279041, "Corrupted Boots of the Sentinel" }, { 279042, "Corrupted Boots of the Harbinger" },
            { 278451, "Crown of Vigilance" }, { 278389, "Wildweave Pants" },
            { 278410, "Spaulders of the King's Hunt" }, { 16665, "Tome of Tranquilizing Shot" },
            { 278502, "Stillwind's Bindings" }, { 278393, "Primeval Beast Girdle" } },
        ["Council of Thorns"] = {
            { 278443, "Leggings of Ancient Council" }, { 278456, "Rootbinder's Boots" },
            { 279488, "Nightsaber Leggings" }, { 278457, "Starsong Circlet" }, { 278454, "Astralthorn Dagger" },
            { 278407, "Gloves of Flourishing Grace" }, { 278409, "Ashleaf Treads" }, { 278447, "Sacred Glade Talwar" },
            { 278455, "Footwraps of Serenity" }, { 278506, "Ring of Root and Star" }, { 279490, "Vanguard Greathelm" },
            { 278392, "Grovemender's Cinch" }, { 278446, "Cloak of the Verdant Conclave" },
            { 278458, "Bracers of Natural Order" }, { 278459, "Direclaw Greaves" },
            { 278460, "Idol of the Wild Court" }, { 278522, "Footpads of the Sisterhood" },
            { 278411, "Legplates of Predatory Instinct" } },
        ["Nythus the Dreambound"] = {
            { 278405, "Despair's End" }, { 278475, "Gorget of Remorse" }, { 278394, "Drake Root Pauldrons" },
            { 278429, "Dreambound Husk" }, { 278464, "Gloves of Bitter Service" }, { 278473, "Sky-Shorn Bracers" },
            { 278395, "Band of the Bound Wyrm" }, { 278461, "Secare'alas, Edge of Shattering Skies" },
            { 278408, "Chaps of Faded Reverie" }, { 278444, "Boots of Emerald Lightning" },
            { 278448, "Lucid Slumber Leggings" }, { 278452, "Warplate of Burden" }, { 278476, "Bark of the Scale" },
            { 278507, "Dream Prison Shackles" }, { 266151, "Twisted Bough of the World Tree" },
            { 278441, "Dreamless Sky Epaulets" } },
        ["The Wild King"] = {
            { 278477, "Sorlandris, Branch of a Thousand Shapes" }, { 280213, "Darkened Apotheosis Signet" },
            { 279024, "Corrupted Chestguard of the Warden" }, { 279025, "Corrupted Chestguard of the Sentinel" },
            { 279026, "Corrupted Chestguard of the Harbinger" }, { 278427, "Worldspine Maul" },
            { 280207, "Amalgamation Splitter" }, { 291869, "Wild God's Blessing" }, { 278487, "Wild God's Favor" },
            { 278481, "Final Bloom Spaulders" }, { 279482, "Mantle of Malignant Ascension" },
            { 278488, "Thaloruun, Crown of the Wild King" }, { 278478, "Temerabor, Greatsword of Reckoning" },
            { 278495, "King's Covenant" }, { 280205, "Cloak of Wild Majesty" }, { 280210, "Ritualforged Breastplate" },
            { 280208, "Bracers of the Unmade King" }, { 278486, "Mortal King Legguards" },
            { 280209, "Gloves of Stolen Divinity" }, { 280211, "Bracers of Borrowed Power" },
            { 280212, "Band of Fallen Ambition" }, { 280603, "Mossmane Groverunner" } },
        ["Trash"] = {
            { 279513, "Dream's Divide" }, { 279514, "Springtide Sash" }, { 279515, "Howling Peak Helm" },
            { 279516, "Overgrowth Leggings" }, { 279517, "Frost Giant Belt" }, { 279518, "Nordrassil's Ward" },
            { 279519, "Gift of Cenarius" }, { 279295, "Formula: Torch of Light" },
            { 279296, "Formula: Steadfast Libram" }, { 279297, "Formula: Libram of Infusion" },
            { 279298, "Formula: Totem of Urgency" }, { 279299, "Formula: Idol of Swiftness" },
            { 279300, "Formula: Idol of the Ursine Twins" }, { 279301, "Pattern: Elderwild Waistcord" },
            { 279302, "Pattern: Outlaw's Collar" }, { 279304, "Pattern: Eternity Pauldrons" },
            { 279305, "Pattern: Tranquil Wristguards" }, { 279306, "Pattern: Mourning Handguards" },
            { 279307, "Pattern: Wild Leather Armor Kit" }, { 279308, "Plans: Ironwood Blade" },
            { 279309, "Plans: Forest Defender's Axe" }, { 279312, "Plans: Depleted Thorium Sabatons" },
            { 279313, "Plans: Heavy Thorium Gauntlets" }, { 279315, "Pattern: Robes of Fiery Devastation" },
            { 279316, "Pattern: Mana-infused Cord" }, { 279317, "Pattern: Rime-encrusted Boots" },
            { 279318, "Pattern: Fel Cape" }, { 279319, "Pattern: Cloak of Earth and Sky" },
            { 279320, "Pattern: Felblood Soul Bag" }, { 279321, "Schematic: SAF-T Ultra Precision Scope" },
            { 279322, "Schematic: Hyper Deluxe Sniper Rifle Mk XVII" },
            { 18257, "Recipe: Major Rejuvenation Potion" }, { 18259, "Formula: Enchant Weapon - Spell Power" },
            { 18260, "Formula: Enchant Weapon - Healing Power" }, { 18291, "Schematic: Force Reactive Disk" } },
    },
    ["Onyxia's Lair"] = {
        ["Onyxia"] = {
            { 278548, "Sash of the Broodmother" }, { 278549, "Bracers of Royal Authority" },
            { 278550, "Regent's Veil" }, { 278551, "Matron's Call" }, { 278552, "Grips of Influence" },
            { 278553, "Prestor's Stride" }, { 279031, "Corrupted Helm of the Warden" },
            { 279032, "Corrupted Helm of the Sentinel" }, { 279033, "Corrupted Helm of the Harbinger" },
            { 228166, "Key to the Kingdom" }, { 228162, "Deceit" }, { 228165, "Dragonslayer's Javelin" },
            { 17067, "Ancient Cornerstone Grimoire" }, { 17078, "Sapphiron Drape" }, { 279047, "Black Court Bindings" },
            { 17064, "Shard of the Scale" }, { 17068, "Deathbringer" }, { 17075, "Vis'kag the Bloodletter" },
            { 18205, "Eskhandar's Collar" }, { 18813, "Ring of Binding" }, { 18705, "Mature Black Dragon Sinew" },
            { 18422, "Head of Onyxia" }, { 18423, "Head of Onyxia" },
            { 17966, "Onyxia Hide Backpack" } },
    },
}

local nameById
function ns.RaidItemName(id)
    if not nameById then
        nameById = {}
        for _, bosses in pairs(ns.RAID_LOOT) do
            for _, items in pairs(bosses) do
                for _, it in ipairs(items) do nameById[it[1]] = nameById[it[1]] or it[2] end
            end
        end
    end
    return nameById[id]
end

local bossItems
function ns.RaidBossItem(id)
    if not bossItems then
        bossItems = {}
        for _, bosses in pairs(ns.RAID_LOOT) do
            for boss, items in pairs(bosses) do
                for _, it in ipairs(boss ~= "Trash" and items or {}) do bossItems[it[1]] = true end
            end
        end
        for _, bosses in pairs(ns.RAID_LOOT) do
            for _, it in ipairs(bosses.Trash or {}) do bossItems[it[1]] = nil end
        end
    end
    return bossItems[id] or false
end

function ns.BossName(raidName, boss)
    if type(boss) ~= "string" or boss == "" then return boss end
    for _, list in ipairs({ ns.RAIDS or {}, ns.DUNGEONS or {} }) do
        for _, raid in ipairs(list) do
            for _, entry in ipairs(raid.name == raidName and raid.bosses or {}) do
                local names = type(entry) == "table" and entry or { entry }
                for _, n in ipairs(names) do
                    if boss == n or boss:sub(1, #n + 1) == n .. "," then return names[1] end
                end
            end
        end
    end
    return boss
end

function ns.RaidLoot(raidName)
    local byBoss, order = {}, {}
    local function add(boss, id, name, unsure, need)
        boss = boss and boss ~= "" and boss or "Trash"
        if not byBoss[boss] then
            byBoss[boss] = { list = {}, have = {} }
            order[#order + 1] = boss
        end
        local b = byBoss[boss]
        if b.have[id] then return end
        b.have[id] = true
        b.list[#b.list + 1] = { id = id, name = name, unconfirmed = unsure or nil, need = need }
    end
    local tables = ns.RAID_LOOT[raidName] or (ns.DUNGEON_LOOT or {})[raidName] or (ns.MISC_LOOT or {})[raidName]
        or {}
    for _, list in ipairs({ ns.RAIDS or {}, ns.DUNGEONS or {}, ns.MISC or {} }) do
        for _, raid in ipairs(list) do
            if raid.name == raidName then
                for _, boss in ipairs(raid.bosses) do
                    local name = type(boss) == "table" and boss[1] or boss
                    for _, it in ipairs(tables[name] or {}) do add(name, it[1], it[2], it[3] == "?", it[4]) end
                end
            end
        end
    end
    for boss, items in pairs(tables) do
        for _, it in ipairs(items) do add(boss, it[1], it[2], it[3] == "?", it[4]) end
    end
    local state = ns.Ledger and ns.Ledger.State and ns.Ledger:State()
    for _, rec in pairs(state and state.loot or {}) do
        if rec.zone == raidName and type(rec.item) == "number" then
            add(ns.BossName(raidName, rec.boss), rec.item, nil)
        end
    end
    for item, rec in pairs(state and state.seen and state.seen[raidName] or {}) do
        add(ns.BossName(raidName, rec.boss), item, nil)
    end
    local out = {}
    for _, boss in ipairs(order) do out[#out + 1] = { boss, byBoss[boss].list } end
    return out
end
