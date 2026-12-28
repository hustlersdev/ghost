local ADDON, ns = ...

local Sims = ns:NewModule("Sims")

Sims.SITE = "https://www.wowsims.com/forever/"
Sims.EXPORTER = "WowSimsExporter"
Sims.MAX_TEXT = 150000
Sims.MAX_UPGRADES = 8
Sims.MAX_ITEMS = 17
Sims.MAX_DPS = 100000
Sims.SHARE_DELAY = 5
Sims.ERRORS = {
    empty = "Paste the results file first",
    format = "This is not a results file from the Upgrades tab",
    metric = "Only DPS results can be imported",
    current = "The results have no row for the current gear",
    other = "The gear in these results is not this character's",
}

local REGIONS = { [1] = "us", [2] = "kr", [3] = "eu", [4] = "tw" }
local SPEC_PAGES = {
    DRUID = { Balance = "balance", Feral = "feralcat", Restoration = "restoration" },
    PALADIN = { Holy = "holy", Protection = "protection", Retribution = "retribution" },
    SHAMAN = { Elemental = "elemental", Enhancement = "enhancement", Restoration = "restoration" },
    PRIEST = { Discipline = "healer", Holy = "healer", Shadow = "dps" },
    WARRIOR = { Arms = "dps", Fury = "dps", Protection = "protection" },
    HUNTER = {}, ROGUE = {}, MAGE = {}, WARLOCK = {},
}
local ROLE_PAGES = {
    DRUID = { tank = "feralbear", healer = "restoration", melee = "feralcat", ranged = "balance" },
    PALADIN = { tank = "protection", healer = "holy", melee = "retribution" },
    SHAMAN = { healer = "restoration", melee = "enhancement", ranged = "elemental" },
    PRIEST = { healer = "healer", ranged = "dps" },
    WARRIOR = { tank = "protection", melee = "dps" },
}
local DEFAULT_PAGE = { DRUID = "balance", PALADIN = "retribution", SHAMAN = "elemental" }

local function now()
    return GetServerTime and GetServerTime() or time()
end

function Sims.Page(class, spec, role)
    local specs = SPEC_PAGES[class or ""]
    if not specs then return nil end
    local page = specs[spec or ""]
    if spec == "Feral" and role == "tank" then page = "feralbear" end
    page = page or (not spec and ROLE_PAGES[class] and ROLE_PAGES[class][role or ""])
    return class:lower() .. "/" .. (page or DEFAULT_PAGE[class] or "dps")
end

function Sims.CanSim(class, spec, role)
    local page = Sims.Page(class, spec, role)
    if not page then return false end
    return not (page:find("/healer$") or page:find("/restoration$") or page:find("/holy$"))
end

local function encode(text)
    return (text:gsub("[^%w%-_%.~]", function(ch) return string.format("%%%02X", ch:byte()) end))
end

function Sims.Link(name, class, spec, role, region)
    local page = Sims.Page(class, spec, role)
    local first, last = (name or ""):match("^([^%s%-]+)[%s%-]+([^%s%-]+)$")
    if not page or not first or not REGIONS[region] then return nil end
    return Sims.SITE .. page .. "/?armory=" .. REGIONS[region] .. "/" .. encode(first .. "-" .. last)
end

function Sims:LinkFor(key)
    local m = ns.Roster and ns.Roster:Get(key)
    local held = ns.Ledger and ns.Ledger:State().roles[key] or {}
    local class = m and m.class
    if not class and key == ns:PlayerKey() then class = select(2, UnitClass("player")) end
    local ok, region = false, nil
    if GetCurrentRegion then ok, region = pcall(GetCurrentRegion) end
    local role = held.main and ns.Ledger._role(held.main, class) or nil
    local name = ns:Realm() and key:gsub("%-[^%-]*$", "") or key
    return Sims.Link(name, class, held.spec or held.auto, role, ok and region or 1)
end

function Sims._rows(text)
    text = text:gsub("^\239\187\191", ""):gsub("\r\n?", "\n")
    local head = text:match("^[^\n]*") or ""
    local sep = head:find("\t", 1, true) and "\t" or ","
    local stop = "[" .. sep .. "\n]"
    local rows, row = {}, {}
    local at, size = 1, #text
    while at <= size do
        local cell, after
        if text:sub(at, at) == '"' then
            local from, parts = at + 1, {}
            while true do
                local quote = text:find('"', from, true)
                if not quote then return rows end
                parts[#parts + 1] = text:sub(from, quote - 1)
                if text:sub(quote + 1, quote + 1) ~= '"' then
                    after = quote + 1
                    break
                end
                parts[#parts + 1] = '"'
                from = quote + 2
            end
            cell = table.concat(parts)
        else
            after = text:find(stop, at) or size + 1
            cell = text:sub(at, after - 1)
        end
        row[#row + 1] = cell
        if after > size or text:sub(after, after) == "\n" then
            rows[#rows + 1] = row
            row = {}
        elseif after == size then
            row[#row + 1] = ""
            rows[#rows + 1] = row
        end
        at = after + 1
    end
    return rows
end

function Sims.GearHash(ids)
    local sorted = {}
    for i, id in ipairs(ids) do sorted[i] = id end
    table.sort(sorted)
    local h = 7
    for _, id in ipairs(sorted) do h = (h * 31 + id) % 2147483647 end
    return h
end

function Sims.GearIds(gear)
    local ids = {}
    for _, slot in ipairs(ns.Self.SLOTS) do
        local link = gear and gear[slot]
        local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
        if id then ids[#ids + 1] = id end
    end
    return ids
end

local function added(ids, base)
    local left, out = {}, {}
    for _, id in ipairs(base) do left[id] = (left[id] or 0) + 1 end
    for _, id in ipairs(ids) do
        if (left[id] or 0) > 0 then left[id] = left[id] - 1 else out[#out + 1] = id end
    end
    return out
end

local function tenth(n) return math.floor(n * 10 + 0.5) / 10 end

function Sims.Parse(text, equipped)
    if type(text) ~= "string" or not text:find("%S") then return nil, "empty" end
    local rows = Sims._rows(text)
    local head = rows[1]
    local col = {}
    for i, name in ipairs(head or {}) do col[name] = col[name] or i end
    if not (col.encounter == 1 and col.duration and col.current_gear and col.diff and col.bundle) then
        return nil, "format"
    end
    if not col.dps then return nil, "metric" end
    local list, current = {}, nil
    local first = rows[2]
    for i = 2, #rows do
        local r = rows[i]
        local dps, diff = tonumber(r[col.dps]), tonumber(r[col.diff])
        if #r == #head and dps and diff and r[1] == first[1] and r[col.duration] == first[col.duration] then
            local ids = {}
            for c = col.bundle + 3, #head, 4 do
                local id = tonumber(r[c])
                if id and id > 0 then ids[#ids + 1] = id end
            end
            local entry = { dps = dps, diff = diff, ids = ids }
            list[#list + 1] = entry
            if r[col.current_gear] == "yes" and (not current or (diff == 0 and current.diff ~= 0)) then
                current = entry
            end
        end
    end
    if #list == 0 then return nil, "format" end
    local base, dps
    if current then
        base, dps = current.ids, current.dps
        if equipped and #equipped >= 8 and #equipped - #added(equipped, base) < 3 then return nil, "other" end
    else
        local top = list[1]
        for _, e in ipairs(list) do if e.diff > top.diff then top = e end end
        if top.diff <= 0 or not equipped or #equipped == 0 then return nil, "current" end
        base, dps = equipped, top.dps - top.diff
    end
    table.sort(list, function(a, b) return a.dps > b.dps end)
    local out = { d = tenth(dps), b = tenth(math.max(dps, list[1].dps)), t = tonumber(first[col.duration]),
        h = Sims.GearHash(base), u = {} }
    local seen = {}
    for _, e in ipairs(list) do
        local gain = tenth(e.dps - dps)
        if gain <= 0 or #out.u >= Sims.MAX_UPGRADES then break end
        local new = added(e.ids, base)
        local sorted = { unpack(new) }
        table.sort(sorted)
        local sig = table.concat(sorted, ":")
        if not seen[sig] then
            seen[sig] = true
            out.u[#out.u + 1] = { g = gain, i = new }
        end
    end
    return out
end

local function number(v, low, high)
    return type(v) == "number" and v >= low and v <= high and v or nil
end

function Sims.Clean(sim)
    if type(sim) ~= "table" then return nil end
    local d, b = number(sim.d, 1, Sims.MAX_DPS), number(sim.b, 1, Sims.MAX_DPS)
    local at = number(sim.at, 1, now() + 60)
    if not d or not b or b < d or not at then return nil end
    local out = { d = d, b = b, at = math.floor(at), t = number(sim.t, 1, 3600), h = number(sim.h, 0, 2147483647),
        u = {} }
    if type(sim.u) == "table" then
        for n = 1, math.min(#sim.u, Sims.MAX_UPGRADES) do
            local u = sim.u[n]
            local g = type(u) == "table" and type(u.i) == "table" and number(u.g, 0.1, Sims.MAX_DPS)
            if g and g <= b - d + 0.11 then
                local ids = {}
                for i = 1, math.min(#u.i, Sims.MAX_ITEMS) do
                    local id = number(u.i[i], 1, 10000000)
                    if id then ids[#ids + 1] = math.floor(id) end
                end
                out.u[#out.u + 1] = { g = g, i = ids }
            end
        end
    end
    return out
end

function Sims:Sharing()
    return not (ns.char and ns.char.simPrivate)
end

function Sims:SetSharing(on)
    if not ns.char then return end
    ns.char.simPrivate = not on or nil
    ns:Fire("SIMS_CHANGED")
    ns.Self:Schedule(Sims.SHARE_DELAY, true)
end

function Sims.On()
    return ns.Ledger ~= nil and ns.Ledger:PageOn("sims")
end

Sims.SWITCH_SPREAD = 55
local wasOn = false
local function followSetting()
    local on = Sims.On()
    if on == wasOn then return end
    wasOn = on
    if ns.char and ns.char.sim then
        ns.Self:Schedule(Sims.SHARE_DELAY + math.random() * Sims.SWITCH_SPREAD, true)
    end
end

function Sims:OnInit()
    ns.RegisterCallback(Sims, "LEDGER_UPDATED", followSetting)
end

function Sims:OnLogin()
    wasOn = Sims.On()
end

function Sims:Shared()
    return Sims.On() and self:Sharing() and ns.char and Sims.Clean(ns.char.sim) or nil
end

local function wornGear()
    local gear = {}
    for _, slot in ipairs(ns.Self.SLOTS) do
        local link = GetInventoryItemLink("player", slot)
        if not (issecretvalue and issecretvalue(link)) then gear[slot] = link end
    end
    return gear
end

function Sims:Import(text)
    local sim, why = Sims.Parse(text, Sims.GearIds(wornGear()))
    if not sim then return nil, Sims.ERRORS[why] end
    sim.at = now()
    sim = Sims.Clean(sim)
    if not sim or not ns.char then return nil, Sims.ERRORS.format end
    ns.char.sim = sim
    ns:Fire("SIMS_CHANGED")
    ns.Self:Schedule(Sims.SHARE_DELAY, true)
    return sim
end

function Sims:Clear()
    if not ns.char then return end
    ns.char.sim = nil
    ns:Fire("SIMS_CHANGED")
    ns.Self:Schedule(Sims.SHARE_DELAY, true)
end

function Sims:Of(key)
    if key == ns:PlayerKey() then return ns.char and Sims.Clean(ns.char.sim) or nil end
    local reports = ns.Roster and ns.Roster:Reports() or {}
    return reports[key] and Sims.Clean(reports[key].sim) or nil
end

function Sims:GearChanged(key, sim)
    if not sim or not sim.h then return false end
    local gear
    if key == ns:PlayerKey() then
        gear = wornGear()
    else
        local reports = ns.Roster and ns.Roster:Reports() or {}
        gear = reports[key] and reports[key].gear
    end
    local ids = Sims.GearIds(gear)
    return #ids > 0 and Sims.GearHash(ids) ~= sim.h
end

function Sims:Exporter()
    if not (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded(Sims.EXPORTER)) then return nil end
    local ace = LibStub("AceAddon-3.0", true)
    local addon = ace and ace:GetAddon(Sims.EXPORTER, true)
    return addon and type(addon.CreateWindow) == "function" and addon or nil
end

function Sims:OpenExporter()
    local addon = self:Exporter()
    if not addon then return false end
    local ok = pcall(addon.CreateWindow, addon, true)
    return ok
end
