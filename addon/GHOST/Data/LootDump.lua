local ADDON, ns = ...

local Dump = {}
ns.LootDump = Dump

Dump.PASSES = 3
Dump.WAIT = 2

local function lootCount()
    if C_EncounterJournal and C_EncounterJournal.GetNumLoot then
        local ok, n = pcall(C_EncounterJournal.GetNumLoot)
        if ok and n then return n end
    end
    if EJ_GetNumLoot then
        local ok, n = pcall(EJ_GetNumLoot)
        if ok and n then return n end
    end
    return 0
end

local function lootAt(i)
    if C_EncounterJournal and C_EncounterJournal.GetLootInfoByIndex then
        local ok, info = pcall(C_EncounterJournal.GetLootInfoByIndex, i)
        if ok and type(info) == "table" then return info.itemID, info.encounterID, info.name end
    end
    if EJ_GetLootInfoByIndex then
        local ok, a, b, c, d, e, f, g = pcall(EJ_GetLootInfoByIndex, i)
        if ok and type(a) == "table" then return a.itemID, a.encounterID, a.name end
        if ok and a then
            local id = tonumber(e) or (type(f) == "string" and tonumber(f:match("item:(%d+)"))) or nil
            return id, g, a, b, c, d
        end
    end
    return nil
end

local function clearFilters()
    if EJ_ResetLootFilter then pcall(EJ_ResetLootFilter) end
    if EJ_SetLootFilter then pcall(EJ_SetLootFilter, 0, 0) end
    if C_EncounterJournal and C_EncounterJournal.ResetSlotFilter then pcall(C_EncounterJournal.ResetSlotFilter) end
end

local function readInstance(out, id, name, raid)
    local entry = out[name]
    if not entry then
        entry = { id = id, raid = raid or nil, bosses = {}, items = {} }
        out[name] = entry
    end
    if EJ_SelectInstance then pcall(EJ_SelectInstance, id) end
    clearFilters()
    local encounters = {}
    local j = 1
    while EJ_GetEncounterInfoByIndex do
        local ok, boss, _, encounter = pcall(EJ_GetEncounterInfoByIndex, j, id)
        if not ok or not boss then break end
        encounters[#encounters + 1] = { boss, encounter }
        if not entry.bosses[j] then entry.bosses[j] = { name = boss, id = encounter, items = {} } end
        j = j + 1
    end
    local function take(list, seen, itemId)
        if itemId and not seen[itemId] then
            seen[itemId] = true
            list[#list + 1] = itemId
        end
    end
    local seenAll = {}
    for _, it in ipairs(entry.items) do seenAll[it[1]] = true end
    for i = 1, lootCount() do
        local itemId, encounter = lootAt(i)
        if itemId and not seenAll[itemId] then
            seenAll[itemId] = true
            entry.items[#entry.items + 1] = { itemId, encounter }
        end
    end
    for k, enc in ipairs(encounters) do
        local b = entry.bosses[k]
        local seen = {}
        for _, itemId in ipairs(b.items) do seen[itemId] = true end
        if EJ_SelectEncounter and enc[2] then
            pcall(EJ_SelectEncounter, enc[2])
            clearFilters()
            for i = 1, lootCount() do take(b.items, seen, (lootAt(i))) end
        end
    end
end

local function readTier(out, raid)
    local i = 1
    while EJ_GetInstanceByIndex do
        local ok, id, name = pcall(EJ_GetInstanceByIndex, i, raid)
        if ok and id and not name and EJ_GetInstanceInfo then name = select(2, pcall(EJ_GetInstanceInfo, id)) end
        if not ok or not id then return end
        readInstance(out, id, name, raid)
        i = i + 1
    end
end

Dump.ID_MAX = 3000

local function loadJournal()
    local load = C_AddOns and C_AddOns.LoadAddOn or LoadAddOn
    if load and not EncounterJournal then pcall(load, "Blizzard_EncounterJournal") end
end

local function scanIds(out)
    if not EJ_GetInstanceInfo then return 0 end
    local found = 0
    for id = 1, Dump.ID_MAX do
        local ok, name, _, _, _, _, _, _, _, _, _, _, isRaid = pcall(EJ_GetInstanceInfo, id)
        if ok and type(name) == "string" and name ~= "" then
            found = found + 1
            readInstance(out, id, name, isRaid and true or false)
        end
    end
    return found
end

function Dump.Scan(out)
    out = out or {}
    loadJournal()
    if not EJ_GetInstanceByIndex and not EJ_GetInstanceInfo then return out, false end
    local before = 0
    for _ in pairs(out) do before = before + 1 end
    local tiers = EJ_GetNumTiers and EJ_SelectTier and EJ_GetNumTiers() or 0
    local was = tiers > 0 and EJ_GetCurrentTier and EJ_GetCurrentTier()
    if tiers == 0 then
        readTier(out, false)
        readTier(out, true)
    end
    for t = 1, tiers do
        if pcall(EJ_SelectTier, t) then
            readTier(out, false)
            readTier(out, true)
        end
    end
    local listed = 0
    for _ in pairs(out) do listed = listed + 1 end
    Dump.tiers, Dump.listed = tiers, listed - before
    if listed == before then Dump.byId = scanIds(out) end
    if was then pcall(EJ_SelectTier, was) end
    return out, true
end

function Dump.Count(out)
    local places, items = 0, 0
    for _, entry in pairs(out or {}) do
        places = places + 1
        local seen = {}
        for _, it in ipairs(entry.items) do seen[it[1]] = true end
        for _, b in ipairs(entry.bosses) do
            for _, id in ipairs(b.items) do seen[id] = true end
        end
        for _ in pairs(seen) do items = items + 1 end
    end
    return places, items
end

function Dump.Run(pass)
    pass = pass or 1
    ns.db.lootDump = pass == 1 and { at = GetServerTime and GetServerTime() or 0, places = {} } or ns.db.lootDump
    local _, ok = Dump.Scan(ns.db.lootDump.places)
    if not ok then
        ns:Print("This client has no Adventure Guide functions to read")
        return
    end
    local places, items = Dump.Count(ns.db.lootDump.places)
    if pass < Dump.PASSES then
        ns:Print(("Reading the Adventure Guide, pass %d of %d"):format(pass, Dump.PASSES))
        C_Timer.After(Dump.WAIT, function() Dump.Run(pass + 1) end)
        return
    end
    ns.db.lootDump.items = items
    ns.db.lootDump.tiers, ns.db.lootDump.listed, ns.db.lootDump.byId = Dump.tiers, Dump.listed, Dump.byId
    ns:Print(("Adventure Guide read: %d places, %d items. Type /reload to save it"):format(places, items))
    ns:Print(("Tiers %d, listed %d, found by id %d"):format(Dump.tiers or 0, Dump.listed or 0, Dump.byId or 0))
end
