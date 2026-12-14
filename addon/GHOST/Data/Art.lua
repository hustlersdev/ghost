local ADDON, ns = ...

local Art = {}
ns.Art = Art

local PATH = "Interface\\EncounterJournal\\"
local FALLBACK = { lore = "UI-EJ-LOREBG-", button = "UI-EJ-DUNGEONBUTTON-", bg = "UI-EJ-BACKGROUND-" }

local instances, scanned, memo = {}, false, {}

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
        out[key(name)] = { icon = icon, display = display }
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

local function fallback(name, kind)
    return file(PATH .. FALLBACK[kind] .. tostring(name or ""):gsub("[^%a%d]", ""))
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

function Art.Report()
    local lines = {}
    for _, raid in ipairs(ns.RAIDS or {}) do
        local art = Art.Raid(raid.name)
        local faces = 0
        for _, boss in ipairs(raid.bosses) do
            if Art.Boss(raid.name, boss) then faces = faces + 1 end
        end
        lines[#lines + 1] = raid.name .. ": " .. (art and "raid art" or "no raid art") .. ", "
            .. faces .. " of " .. #raid.bosses .. " boss portraits"
    end
    return lines
end

function Art.Reset()
    instances, scanned, memo = {}, false, {}
end
