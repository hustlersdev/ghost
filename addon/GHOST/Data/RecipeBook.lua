local ADDON, ns = ...

local RecipeBook = ns:NewModule("RecipeBook")

local KIND_LABEL = { T = "Trainer", V = "Vendor", B = "Drop", S = "Drop", W = "Drop", Z = "Drop", C = "Drop",
    Q = "Quest", O = "Other" }
local KIND_ORDER = { "Trainer", "Vendor", "Quest", "Drop", "Other" }
local OTHER = { crafted = "Crafted by another profession", world_object = "Found in the world" }
local PLAIN_KIND = { trainer = "T", vendor = "V", drop = "W", quest = "Q" }
local STANDING = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }

local function lines(text)
    local out = {}
    for line in (text or ""):gmatch("[^\n]+") do out[#out + 1] = line end
    return out
end

local function split(text, sep)
    local out = {}
    for part in (text .. sep):gmatch("(.-)%" .. sep) do out[#out + 1] = part end
    return out
end

local function numbers(text)
    local out = {}
    for n in (text or ""):gmatch("%d+") do out[#out + 1] = tonumber(n) end
    return out
end

function RecipeBook._parse(data)
    local npc = {}
    for i, line in ipairs(lines(data.npc)) do
        local f = split(line, "|")
        npc[i] = { name = f[1], side = f[2] ~= "" and f[2] or nil, area = tonumber(f[3]), map = tonumber(f[4]),
            x = tonumber(f[5]), y = tonumber(f[6]) }
    end
    local quest = {}
    for i, line in ipairs(data.quest or {}) do
        local f = split(line, "|")
        quest[i] = { name = f[1], level = tonumber(f[2]), side = f[3] ~= "" and f[3] or nil, area = tonumber(f[4]) }
    end
    local groups = {}
    for _, line in ipairs(lines(data.source)) do
        if line:sub(1, 1) == "+" and #groups > 0 then
            groups[#groups] = groups[#groups] .. ";" .. line:sub(2)
        elseif line:sub(1, 1) == "~" and #groups > 0 then
            groups[#groups] = groups[#groups] .. line:sub(2)
        else
            groups[#groups + 1] = line
        end
    end
    local list, bySpell = {}, {}
    local profs = {}
    for prof in pairs(data.professions or {}) do profs[#profs + 1] = prof end
    table.sort(profs)
    for _, prof in ipairs(profs) do
        for _, line in ipairs(lines(data.professions[prof])) do
            local f = split(line, ",")
            local spell = tonumber(f[1])
            if spell then
                local creates = tonumber(f[3])
                local entry = {
                    spell = spell, skill = tonumber(f[2]) or 0, creates = creates, teach = tonumber(f[4]),
                    rep = numbers(f[5]), source = groups[tonumber(f[6]) or 0] or "", prof = prof,
                    id = creates or -spell,
                }
                list[#list + 1] = entry
                bySpell[spell] = entry
            end
        end
    end
    return { list = list, bySpell = bySpell, npc = npc, quest = quest, professions = profs }
end

function RecipeBook:Load()
    if not self.book then
        self.book = RecipeBook._parse(ns.RecipeBookData or {})
        ns.RecipeBookData = nil
    end
    return self.book
end

function RecipeBook:Entries()
    return self:Load().list
end

function RecipeBook:Professions()
    return self:Load().professions
end

local function tokens(source)
    local out = {}
    for token in (source or ""):gmatch("[^;]+") do
        local kind, args = token:match("^(%u):(.*)$")
        if kind then out[#out + 1] = { kind = kind, args = args } end
    end
    return out
end

function RecipeBook.Kinds(entry)
    if entry.kinds then return entry.kinds end
    local seen, out = {}, {}
    for _, t in ipairs(tokens(entry.source)) do
        local label = t.kind == "K" and KIND_LABEL[PLAIN_KIND[t.args] or ""] or KIND_LABEL[t.kind]
        if label then seen[label] = true end
    end
    for _, label in ipairs(KIND_ORDER) do
        if seen[label] then out[#out + 1] = label end
    end
    for i = 2, #out do out[i] = out[i]:lower() end
    entry.kinds = #out > 0 and table.concat(out, " or ") or "Starter"
    return entry.kinds
end

local function areaName(area)
    if not area then return nil end
    local name = C_Map and C_Map.GetAreaInfo and C_Map.GetAreaInfo(area)
    if type(name) == "string" and name ~= "" then return name end
    return nil
end

local function instanceName(id)
    if not id or not GetRealZoneText then return nil end
    local ok, name = pcall(GetRealZoneText, id)
    if ok and type(name) == "string" and name ~= "" then return name end
    return nil
end

local function money(copper)
    copper = tonumber(copper)
    if not copper or copper <= 0 then return nil end
    local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. "g" end
    if s > 0 then parts[#parts + 1] = s .. "s" end
    if c > 0 then parts[#parts + 1] = c .. "c" end
    return table.concat(parts, " ")
end

local SIDE = { A = "Alliance", H = "Horde" }

local function myside()
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    return faction == "Alliance" and "A" or faction == "Horde" and "H" or nil
end

local function npcLine(book, index, mine)
    local n = book.npc[tonumber(index) or 0]
    if not n then return nil end
    local text = n.name
    local where = areaName(n.area)
    if where then text = text .. " in " .. where end
    if n.side and mine and n.side ~= mine then text = text .. " (" .. SIDE[n.side] .. ")" end
    local point = n.map and n.x and { map = n.map, x = n.x / 100, y = n.y / 100, title = n.name } or nil
    return text, n.side, point
end

local function hereMap()
    if not (C_Map and C_Map.GetBestMapForUnit) then return nil end
    local ok, map = pcall(C_Map.GetBestMapForUnit, "player")
    return ok and map or nil
end

local function npcItems(book, args, mine)
    local out, here = {}, hereMap()
    for _, index in ipairs(split(args, ".")) do
        local text, side, point = npcLine(book, index, mine)
        if text then
            out[#out + 1] = { text = text, other = side and mine and side ~= mine or false, point = point,
                here = point and here and point.map == here or false }
        end
    end
    table.sort(out, function(a, b)
        if a.other ~= b.other then return not a.other end
        if a.here ~= b.here then return a.here end
        return a.text < b.text
    end)
    return out
end

local function npcList(book, args, mine, limit)
    local out = npcItems(book, args, mine)
    local texts = {}
    for i = 1, math.min(#out, limit or #out) do texts[i] = out[i].text end
    return texts, #out, out[1] and out[1].point
end

local function repText(rep)
    local out = {}
    for i = 1, #rep, 2 do
        local id, standing = rep[i], rep[i + 1]
        local name
        if C_Reputation and C_Reputation.GetFactionDataByID then
            local ok, info = pcall(C_Reputation.GetFactionDataByID, id)
            name = ok and type(info) == "table" and info.name or nil
        end
        if not name and GetFactionInfoByID then
            local ok, n = pcall(GetFactionInfoByID, id)
            name = ok and n or nil
        end
        if type(name) == "string" and name ~= "" then
            out[#out + 1] = (STANDING[standing] or "Friendly") .. " with " .. name
        end
    end
    if #out == 0 then return nil end
    return "Requires " .. table.concat(out, " or ")
end

function RecipeBook:Where(entry)
    local book, mine = self:Load(), myside()
    local out = {}
    local function add(kind, text, point) out[#out + 1] = { kind = kind, text = text, point = point } end
    for _, t in ipairs(tokens(entry.source)) do
        local k, a = t.kind, t.args
        if k == "T" then
            local price, who = a:match("^([^@]*)@?(.*)$")
            local cost = money(price)
            local items = who ~= "" and npcItems(book, who, mine) or {}
            local own = {}
            for _, item in ipairs(items) do
                if not item.other then own[#own + 1] = item end
            end
            if #own == 0 then
                add("Trainer", "Any " .. entry.prof .. " trainer" .. (cost and (" (" .. cost .. ")") or ""))
            else
                for i = 1, math.min(#own, 4) do
                    add("Trainer", own[i].text .. (cost and (" (" .. cost .. ")") or ""), own[i].point)
                end
                if #own > 4 then add("Trainer", "And " .. (#own - 4) .. " more trainers") end
            end
        elseif k == "V" then
            local items = npcItems(book, a, mine)
            for i = 1, math.min(#items, 4) do add("Vendor", items[i].text, items[i].point) end
            if #items > 4 then add("Vendor", "And " .. (#items - 4) .. " more vendors") end
        elseif k == "B" or k == "S" then
            local who, inst = a:match("^([^@]*)@?([^@]*)")
            local texts, _, point = npcList(book, who, mine, 3)
            local place = instanceName(tonumber(inst))
            local text = table.concat(texts, "; ")
            if place and not text:find(place, 1, true) then text = text .. " in " .. place end
            if text ~= "" then add("Drop", text, point) end
        elseif k == "C" then
            local texts, _, point = npcList(book, a, mine, 3)
            if #texts > 0 then add("Drop", table.concat(texts, "; "), point) end
        elseif k == "W" then
            local lo, hi = a:match("^(%d*)%.(%d*)$")
            add("Drop", "World drop" .. ((lo and lo ~= "") and (" (mobs level " .. lo .. " to " .. hi .. ")") or ""))
        elseif k == "Z" then
            local area, lo, hi = a:match("^(%d*)%.(%d*)%.(%d*)$")
            local where = areaName(tonumber(area)) or "One zone"
            add("Drop", where .. ((lo and lo ~= "") and (" (mobs level " .. lo .. " to " .. hi .. ")") or ""))
        elseif k == "Q" then
            local q = book.quest[tonumber(a) or 0]
            if q then
                local text = q.name .. (q.level and (" (level " .. q.level .. ")") or "")
                local where = areaName(q.area)
                if where then text = text .. " in " .. where end
                if q.side and q.side ~= mine then text = text .. " (" .. SIDE[q.side] .. ")" end
                add("Quest", text)
            end
        elseif k == "O" then
            add("Other", OTHER[a] or a)
        elseif k == "K" then
            local label = KIND_LABEL[PLAIN_KIND[a] or ""] or "Other"
            add(label, label == "Vendor" and "Sold by a vendor" or label == "Drop" and "Drops in the world"
                or label == "Quest" and "Quest reward" or label)
        end
    end
    if #out == 0 then add("Starter", "Known when the profession is learned") end
    local rep = entry.rep and #entry.rep > 0 and repText(entry.rep)
    if rep then add("Reputation", rep) end
    return out
end

function RecipeBook:Name(entry)
    local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(entry.spell)
    local name = type(info) == "table" and info.name or (GetSpellInfo and GetSpellInfo(entry.spell))
    if type(name) == "string" and name ~= "" then return name end
    return "Recipe " .. entry.spell
end
