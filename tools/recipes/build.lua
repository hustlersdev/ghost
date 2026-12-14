local trainingDir, sourcesDir, outPath = ...
if not (trainingDir and sourcesDir and outPath) then
    io.stderr:write("usage: luajit build.lua <WhatsTraining> <WhatsTraining_RecipeSources> <out.lua>\n")
    os.exit(1)
end

local PROFESSIONS = {
    { 171, "Alchemy" }, { 164, "Blacksmithing" }, { 185, "Cooking" }, { 333, "Enchanting" },
    { 202, "Engineering" }, { 129, "First Aid" }, { 356, "Fishing" }, { 182, "Herbalism" },
    { 165, "Leatherworking" }, { 186, "Mining" }, { 393, "Skinning" }, { 197, "Tailoring" },
}
local FILES = { [129] = "FirstAid" }

local function load(path, env)
    local chunk = assert(loadfile(path))
    setfenv(chunk, env)
    return chunk("WhatsTraining", env.ns)
end

local ns = { L = setmetatable({}, { __index = function(_, k) return k end }) }
local env = setmetatable({ ns = ns }, { __index = _G })
for _, p in ipairs(PROFESSIONS) do
    load(trainingDir .. "/Crafting/Recipes/Camelot/" .. (FILES[p[1]] or p[2]) .. ".lua", env)
end
load(sourcesDir .. "/Camelot/Data.lua", env)
local data = env.WhatsTraining_RecipeSourcesData
for _, p in ipairs(PROFESSIONS) do
    load(sourcesDir .. "/Camelot/" .. (FILES[p[1]] or p[2]) .. ".lua", env)
end

local npcIndex, npcLines = {}, {}
local function clean(text)
    return (tostring(text or ""):gsub("[|\n]", " "))
end
local function npc(i)
    if npcIndex[i] then return npcIndex[i] end
    local s = data.sources[i]
    if not s then return nil end
    local place = s.places and s.places[1] or {}
    for _, p in ipairs(s.places or {}) do
        if p.map and (p.pins or p.areaWaypoints) then
            place = p
            break
        end
    end
    local side = s.side == "Alliance" and "A" or s.side == "Horde" and "H" or ""
    local x, y = "", ""
    if place.map and place.pins and place.pins[2] then
        x, y = place.pins[1], place.pins[2]
    elseif place.map and place.areaWaypoints and place.areaWaypoints[2] then
        x, y = place.areaWaypoints[1] * 100, place.areaWaypoints[2] * 100
    end
    if x ~= "" then x, y = ("%.1f"):format(x), ("%.1f"):format(y) end
    local fields = { clean(s.name), side, place.area or "" }
    if x ~= "" then
        fields[4], fields[5], fields[6] = place.map, x, y
    end
    npcLines[#npcLines + 1] = table.concat(fields, "|")
    npcIndex[i] = #npcLines
    return #npcLines
end
local function npcs(list, limit)
    local out = {}
    for _, i in ipairs(list or {}) do
        local n = npc(i)
        if n then out[#out + 1] = n end
        if limit and #out >= limit then break end
    end
    return table.concat(out, ".")
end

local questIndex, questLines = {}, {}
local function quest(q)
    local key = q.name
    if questIndex[key] then return questIndex[key] end
    local sides = {}
    for _, alt in ipairs(q.alternatives or {}) do
        for _, side in ipairs(alt.sides or {}) do sides[side] = true end
    end
    local side = (sides.Alliance and not sides.Horde) and "A" or (sides.Horde and not sides.Alliance) and "H" or ""
    local alt = q.alternatives and q.alternatives[1] or {}
    local area = alt.areas and alt.areas[1] or ""
    questLines[#questLines + 1] = table.concat({ clean(q.name), q.level or "", side, area }, "|")
    questIndex[key] = #questLines
    return #questLines
end

local function sourceTokens(recipe, facts)
    local out = {}
    facts = facts or {}
    for _, kind in ipairs(recipe.source or {}) do
        if kind == "trainer" then
            local who = facts.trainers and #facts.trainers > 0 and ("@" .. npcs(facts.trainers)) or ""
            out[#out + 1] = "T:" .. (recipe.cost or "") .. who
        end
    end
    if facts.vendors and #facts.vendors > 0 then out[#out + 1] = "V:" .. npcs(facts.vendors, 8) end
    for _, drop in ipairs(facts.drops or {}) do
        local c = drop.category
        if c == "boss" then
            out[#out + 1] = "B:" .. npcs(drop.sources, 4) .. "@" .. (drop.instance or "") .. "@" .. (drop.area or "")
        elseif c == "specific" then
            out[#out + 1] = "S:" .. npcs(drop.sources, 6) .. "@" .. (drop.instance or "")
        elseif c == "world" then
            local l = drop.levels or {}
            out[#out + 1] = "W:" .. (l[1] or "") .. "." .. (l[2] or "")
        elseif c == "zone" then
            local l = drop.levels or {}
            out[#out + 1] = "Z:" .. (drop.area or "") .. "." .. (l[1] or "") .. "." .. (l[2] or "")
        elseif c == "container" or c == "object" then
            out[#out + 1] = "C:" .. npcs(drop.sources, 4)
        end
    end
    for _, q in ipairs(facts.quests or {}) do out[#out + 1] = "Q:" .. quest(q) end
    for _, tag in ipairs(facts.other or recipe.source or {}) do
        if tag == "crafted" or tag == "world_object" then out[#out + 1] = "O:" .. tag end
    end
    local seen, unique = {}, {}
    for _, t in ipairs(out) do
        if not seen[t] then
            seen[t] = true
            unique[#unique + 1] = t
        end
    end
    if #unique == 0 then
        for _, kind in ipairs(recipe.source or {}) do unique[#unique + 1] = "K:" .. kind end
    end
    return table.concat(unique, ";")
end

local function rep(list)
    if type(list) ~= "table" then return "" end
    local out = {}
    for i = 1, #list, 3 do
        if type(list[i]) == "number" and type(list[i + 1]) == "number" then
            out[#out + 1] = list[i] .. "." .. list[i + 1]
        end
    end
    return table.concat(out, ".")
end

local groupIndex, groupLines = {}, {}
local function group(tokens)
    if tokens == "" then return "" end
    if groupIndex[tokens] then return groupIndex[tokens] end
    local line, parts = "", {}
    for token in tokens:gmatch("[^;]+") do
        if line ~= "" and #line + #token + 1 > 100 then
            parts[#parts + 1] = line
            line = "+" .. token
        else
            line = line == "" and token or (line .. ";" .. token)
        end
    end
    parts[#parts + 1] = line
    local wrapped = {}
    for _, part in ipairs(parts) do
        while #part > 110 do
            local head = part:sub(1, 110):match("^.*%.")
            if not head then break end
            wrapped[#wrapped + 1] = head
            part = "~" .. part:sub(#head + 1)
        end
        wrapped[#wrapped + 1] = part
    end
    groupLines[#groupLines + 1] = table.concat(wrapped, "\n")
    groupIndex[tokens] = #groupLines
    return #groupLines
end

local function quoted(text)
    local q = ("%q"):format(text)
    return (q:gsub("(%f[%w][Yy])([Oo])([Uu]%w*)", function(y, o, rest)
        local tail = rest:sub(2):lower()
        if tail == "" or tail == "r" or tail == "rs" or tail == "rself" or tail == "'re" then
            return y .. "\\" .. o:byte() .. rest
        end
    end))
end

local lines, total = {}, 0
for _, p in ipairs(PROFESSIONS) do
    local rows = {}
    for _, r in ipairs(ns.Recipes[p[1]] or {}) do
        if type(r.spell) == "number" then
            local fields = { r.spell, r.skill or 0, r.creates or "", r.teach or "", rep(r.reputation),
                group(sourceTokens(r, data.recipes[r.spell])) }
            rows[#rows + 1] = table.concat(fields, ",")
        end
    end
    total = total + #rows
    lines[#lines + 1] = ("    [%q] = [[\n%s\n]],"):format(p[2], table.concat(rows, "\n"))
end

local function block(name, list)
    return ("    %s = [[\n%s\n]],\n"):format(name, table.concat(list, "\n"))
end
local out = assert(io.open(outPath, "wb"))
out:write("local ADDON, ns = ...\n\n")
out:write("ns.RecipeBookData = {\n")
out:write(block("npc", npcLines))
out:write("    quest = {\n")
for _, q in ipairs(questLines) do out:write("        " .. quoted(q) .. ",\n") end
out:write("    },\n")
out:write(block("source", groupLines))
out:write("    professions = {\n")
for _, l in ipairs(lines) do out:write("    " .. l .. "\n") end
out:write("    },\n}\n")
out:close()
print(("%d recipes, %d sources, %d quests"):format(total, #npcLines, #questLines))
