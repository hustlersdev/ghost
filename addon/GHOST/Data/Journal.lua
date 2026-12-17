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
