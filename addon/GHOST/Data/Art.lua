local ADDON, ns = ...

local Art = {}
ns.Art = Art

local PATH = "Interface\\EncounterJournal\\"
local FALLBACK = { lore = "UI-EJ-LOREBG-", button = "UI-EJ-DUNGEONBUTTON-", bg = "UI-EJ-BACKGROUND-" }

local instances, scanned, memo = {}, false, {}

Art.LORE = { 0, 390 / 512, 0, 213 / 256, 390 / 213 }
Art.BUTTON = { 0, 174 / 256, 0, 95 / 128, 174 / 95 }
Art.BACKGROUND = { 0, 800 / 1024, 0, 422 / 512, 800 / 422 }
Art.PORTRAIT = { 0, 1, 0, 1, 2 }

local SCREENS = {
    barrowdeeps = { 7963774, { 0, 1, 0.16, 0.84, 2.61 } },
    hyjalsummit = { 7963778, { 0, 1, 0.16, 0.84, 2.61 } },
    onyxiaslair = { 131863, { 0, 1, 0.24, 1, 1.754 } },
    alcazprison = { 7963734, { 0, 1, 0.16, 0.84, 2.61 } },
    thedrownedcity = { 7963741, { 0, 1, 0.16, 0.84, 2.61 } },
    kroldokstronghold = { 7963780, { 0, 1, 0.16, 0.84, 2.61 } },
    theshapersterrace = { 7963783, { 0, 1, 0.16, 0.84, 2.61 } },
    blackmawhold = { 7963784, { 0, 1, 0.16, 0.84, 2.61 } },
    ruinsoflordaeron = { 131867, { 0, 1, 0.24, 1, 1.754 } },
    excavationsitewetlands = { 131876, { 0, 1, 0.24, 1, 1.754 } },
    cityofdalaran = { 236058, { 0, 1, 0.24, 1, 1.754 } },
    thehallofthanes = { 131838, { 0, 1, 0.24, 1, 1.754 } },
}

local MODELS = {
    barrowdeeps = {
        amethrax = 144670, chillhowl = 141938, eldertangleclaw = 145087, khaliththedreadspinner = 144154,
        wellofsorrow = 144287, ravusanddarlissa = 105317, dellynarsongwood = 142070, sonyadarkhallow = 142071,
        umbrinoth = 144614,
    },
    hyjalsummit = {
        bandalar = 136071, ancientofdecay = 137771, timelostbattalion = 136165, sylvestrisdusksong = 140306,
        oldgloomlurker = 140148, gharalistheabyssal = 138177, kathristhehaunted = 136184,
        anarachillwind = 136065, elderminderel = 138023, trackerstillwind = 136167, councilofthorns = 136168,
        nythusthedreambound = 137726, thewildking = 139660,
    },
    onyxiaslair = { onyxia = 8570 },
}

local function key(name)
    local text = tostring(name or ""):lower():gsub("\226\128\153", "'"):gsub("&", " and ")
    return (text:gsub("[^%a%d]", ""))
end
Art.Key = key

local function file(path)
    if not GetFileIDFromPath then return nil end
    local ok, id = pcall(GetFileIDFromPath, path)
    return ok and id or nil
end

local function journalBusy()
    local ej = _G.EncounterJournal
    return ej ~= nil and ej.IsShown ~= nil and ej:IsShown()
end

local function readTier(raid)
    local i = 1
    while true do
        local id, name, _, bg, button, lore = EJ_GetInstanceByIndex(i, raid)
        if not id then return end
        local k = key(name)
        if not instances[k] then instances[k] = { id = id, bg = bg, button = button, lore = lore } end
        i = i + 1
    end
end

local function scan()
    if scanned then return end
    if not EJ_GetInstanceByIndex then
        scanned = true
        return
    end
    if journalBusy() then return end
    scanned = true
    local tiers = EJ_GetNumTiers and EJ_SelectTier and EJ_GetNumTiers() or 0
    local was = tiers > 0 and EJ_GetCurrentTier and EJ_GetCurrentTier()
    if tiers == 0 then
        pcall(readTier, true)
        pcall(readTier, false)
        return
    end
    for t = 1, tiers do
        if pcall(EJ_SelectTier, t) then
            pcall(readTier, true)
            pcall(readTier, false)
        end
    end
    if was then pcall(EJ_SelectTier, was) end
end

local function readBosses(entry)
    local out = {}
    if EJ_SelectInstance then pcall(EJ_SelectInstance, entry.id) end
    local j = 1
    while true do
        local ok, name, _, encounter = pcall(EJ_GetEncounterInfoByIndex, j, entry.id)
        if not ok or not name then break end
        local icon, display
        if EJ_GetCreatureInfo and encounter then
            local got, _, _, _, d, ic = pcall(EJ_GetCreatureInfo, 1, encounter)
            if got then icon, display = ic, d end
        end
        out[key(name)] = { icon = icon, display = display, encounter = encounter }
        j = j + 1
    end
    return out
end

local function bossesOf(entry)
    if entry.bosses then return entry.bosses end
    if not EJ_GetEncounterInfoByIndex or journalBusy() then return {} end
    entry.bosses = readBosses(entry)
    return entry.bosses
end

Art.ALIASES = {
    ["The Deadmines"] = { "Deadmines" },
    ["The Stockade"] = { "StormwindStockade", "Stockade" },
    ["Scarlet Monastery Graveyard"] = { "ScarletMonastery" },
    ["Scarlet Monastery Library"] = { "ScarletMonastery" },
    ["Scarlet Monastery Armory"] = { "ScarletMonastery" },
    ["Scarlet Monastery Cathedral"] = { "ScarletMonastery" },
    ["Dire Maul East"] = { "DireMaul" },
    ["Dire Maul North"] = { "DireMaul" },
    ["Dire Maul West"] = { "DireMaul" },
    ["Stratholme Main Gate"] = { "Stratholme" },
    ["Stratholme Service Gate"] = { "Stratholme" },
    ["Lower Blackrock Spire"] = { "BlackrockSpire" },
    ["Upper Blackrock Spire"] = { "BlackrockSpire" },
    ["Sunken Temple"] = { "TempleofAtalHakkar", "TheTempleofAtalHakkar" },
    ["Excavation Site: Wetlands"] = { "ExcavationSite" },
}

local function fallback(name, kind)
    local found = file(PATH .. FALLBACK[kind] .. tostring(name or ""):gsub("[^%a%d]", ""))
    for _, alias in ipairs(found and {} or Art.ALIASES[name] or {}) do
        found = file(PATH .. FALLBACK[kind] .. alias)
        if found then break end
    end
    return found
end

local function remember(k, fn)
    if memo[k] ~= nil then return memo[k] or nil end
    local value = fn()
    if scanned and not journalBusy() then memo[k] = value or false end
    return value
end

local function raidArt(name)
    local entry = instances[key(name)] or {}
    local lore = entry.lore or fallback(name, "lore")
    local button = entry.button or fallback(name, "button")
    local bg = entry.bg or fallback(name, "bg")
    if not (lore or button or bg) then return nil end
    return { lore = lore, button = button, bg = bg }
end

function Art.Raid(name)
    if type(name) ~= "string" or name == "" then return nil end
    scan()
    return remember("raid:" .. key(name), function() return raidArt(name) end)
end

local function bossArt(raid, names)
    local entry = type(raid) == "string" and instances[key(raid)]
    local found = entry and bossesOf(entry) or {}
    for _, n in ipairs(names) do
        local hit = found[key(n)]
        if hit and hit.icon then return hit.icon end
    end
    for _, n in ipairs(names) do
        local id = file(PATH .. "UI-EJ-BOSS-" .. tostring(n):gsub("[^%a%d]", ""))
        if id then return id end
    end
    return nil
end

function Art.Boss(raid, names)
    if type(names) ~= "table" then names = { names } end
    scan()
    return remember("boss:" .. key(raid) .. ":" .. key(names[1]), function() return bossArt(raid, names) end)
end

Art.ABILITY_MAX = 60

local function section(id)
    local C = C_EncounterJournal
    if C and C.GetSectionInfo then
        local ok, info = pcall(C.GetSectionInfo, id)
        if ok and type(info) == "table" then return info end
    end
    if EJ_GetSectionInfo then
        local ok, title, desc, kind, icon, _, sibling, child = pcall(EJ_GetSectionInfo, id)
        if ok and title then
            return { title = title, description = desc, headerType = kind, abilityIcon = icon,
                siblingSectionID = sibling, firstChildSectionID = child }
        end
    end
    return nil
end

local function clean(text)
    text = tostring(text or "")
    text = text:gsub("%$bullet;", "- "):gsub("|n", "\n")
    return (text:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function readAbilities(encounter)
    local out = {}
    if not EJ_GetEncounterInfo then return out end
    local ok, _, _, _, root = pcall(EJ_GetEncounterInfo, encounter)
    if not ok or type(root) ~= "number" or root <= 0 then return out end
    local seen = {}
    local function walk(id, depth)
        while id and id > 0 and #out < Art.ABILITY_MAX and not seen[id] do
            seen[id] = true
            local info = section(id)
            if not info then return end
            if info.title and info.title ~= "" then
                out[#out + 1] = { title = info.title, text = clean(info.description),
                    icon = info.abilityIcon ~= 0 and info.abilityIcon or nil, depth = depth }
            end
            if info.firstChildSectionID then walk(info.firstChildSectionID, depth + 1) end
            id = info.siblingSectionID
        end
    end
    walk(root, 0)
    return out
end

local dungeonIndex = {}

local function dungeonBoss(place, names)
    local list = ns.DUNGEON_BOSSES and ns.DUNGEON_BOSSES[place]
    if not list then return nil end
    local index = dungeonIndex[place]
    if not index then
        index = {}
        for _, b in ipairs(list) do
            index[key(b[1])] = b
            for part in b[1]:gmatch("[^&/]+") do index[key(part)] = index[key(part)] or b end
        end
        dungeonIndex[place] = index
    end
    for _, n in ipairs(names) do
        if index[key(n)] then return index[key(n)] end
        for part in tostring(n):gmatch("[^&/]+") do
            if index[key(part)] then return index[key(part)] end
        end
    end
    return nil
end
Art.DungeonBoss = dungeonBoss

local function spellInfo(id)
    if C_Spell and C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, id)
        if ok and type(info) == "table" and info.name then return info.name, info.iconID end
    end
    if GetSpellInfo then
        local ok, name, _, icon = pcall(GetSpellInfo, id)
        if ok and name then return name, icon end
    end
    return nil
end

function Art.SpellText(id)
    local text
    if C_Spell and C_Spell.GetSpellDescription then
        local ok, value = pcall(C_Spell.GetSpellDescription, id)
        if ok then text = value end
    end
    if (not text or text == "") and GetSpellDescription then
        local ok, value = pcall(GetSpellDescription, id)
        if ok then text = value end
    end
    return text and clean(text) or nil
end

local function dungeonAbilities(place, names)
    local boss = dungeonBoss(place, names)
    if not boss then return nil end
    local out, seen = {}, {}
    for _, id in ipairs(boss[4] or {}) do
        local name, icon = spellInfo(id)
        if name and not seen[name] then
            seen[name] = true
            out[#out + 1] = { title = name, icon = icon, spell = id, depth = 0 }
        end
    end
    return #out > 0 and out or nil
end

function Art.Abilities(raid, names)
    if type(names) ~= "table" then names = { names } end
    if type(raid) == "string" and ns.DUNGEON_BOSSES and ns.DUNGEON_BOSSES[raid] then
        return dungeonAbilities(raid, names)
    end
    scan()
    return remember("abilities:" .. key(raid) .. ":" .. key(names[1]), function()
        local entry = type(raid) == "string" and instances[key(raid)]
        local found = entry and bossesOf(entry) or {}
        for _, n in ipairs(names) do
            local hit = found[key(n)]
            if hit and hit.encounter then
                local list = readAbilities(hit.encounter)
                if #list > 0 then return list end
            end
        end
        return nil
    end)
end

function Art.Banner(name)
    local art = Art.Raid(name)
    if art and art.lore then return art.lore, Art.LORE end
    local screen = SCREENS[key(name)]
    if screen then return screen[1], screen[2] end
    if art and art.bg then return art.bg, Art.BACKGROUND end
    return nil
end

function Art.Thumb(name)
    local art = Art.Raid(name)
    if art and art.button then return art.button, Art.BUTTON end
    return Art.Banner(name)
end

function Art.Model(raid, names)
    if type(names) ~= "table" then names = { names } end
    local models = MODELS[key(raid)] or {}
    for _, n in ipairs(names) do
        if models[key(n)] then return models[key(n)] end
    end
    local boss = dungeonBoss(raid, names)
    return boss and boss[3] and boss[3] > 0 and boss[3] or nil
end

function Art.Creature(raid, names)
    if type(names) ~= "table" then names = { names } end
    local boss = dungeonBoss(raid, names)
    return boss and boss[2] and boss[2] > 0 and boss[2] or nil
end

function Art.Report()
    local lines = {}
    for _, raid in ipairs(ns.RAIDS or {}) do
        local art = Art.Raid(raid.name)
        local faces = 0
        local models = 0
        for _, boss in ipairs(raid.bosses) do
            if Art.Boss(raid.name, boss) then
                faces = faces + 1
            elseif Art.Model(raid.name, boss) then
                models = models + 1
            end
        end
        local notes = 0
        for _, boss in ipairs(raid.bosses) do
            if Art.Abilities(raid.name, boss) then notes = notes + 1 end
        end
        lines[#lines + 1] = raid.name .. ": " .. (art and "journal art" or "loading screen art") .. ", "
            .. faces .. " boss portraits, " .. models .. " boss models, " .. notes .. " with abilities"
    end
    local bare = {}
    for _, d in ipairs(ns.DUNGEONS or {}) do
        if not Art.Thumb(d.name) then bare[#bare + 1] = d.name end
    end
    lines[#lines + 1] = #bare == 0 and "Every dungeon has art" or "Dungeons without art:"
    for _, name in ipairs(bare) do lines[#lines + 1] = "  " .. name end
    return lines
end

function Art.Reset()
    instances, scanned, memo = {}, false, {}
end
