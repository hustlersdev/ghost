local ADDON, ns = ...

local GameEvents = ns:NewModule("GameEvents")

local DAY, HOUR = 86400, 3600

GameEvents.FAIRE_HOUR = 4
GameEvents.FAIRE_DAYS = 7
GameEvents.FAIRE_PLACES = {
    { "Elwynn Forest", "south of Goldshire" },
    { "Mulgore", "south-west of Thunder Bluff" },
}

GameEvents.RESETS = {
    [1] = { wd = 3, hour = 15, zone = "pst" },
    [2] = { wd = 4, hour = 23, zone = 9 },
    [3] = { wd = 4, hour = 4, zone = "cet" },
    [4] = { wd = 4, hour = 23, zone = 8 },
}

function GameEvents:Region()
    local ok, id = false, nil
    if GetCurrentRegion then ok, id = pcall(GetCurrentRegion) end
    return ok and self.RESETS[id] and id or 1
end

local function zoned(utc, zone)
    if type(zone) == "number" then return utc + zone * HOUR end
    return ns.Ledger._zoneTime(utc, zone)
end

function GameEvents:ServerWall(utc, zone)
    local L = ns.Ledger
    local offset = L:Now() - GetServerTime()
    local nowZoned = zone and zoned(GetServerTime(), zone)
    if nowZoned and nowZoned - GetServerTime() == offset then return zoned(utc, zone) end
    return utc + offset
end

function GameEvents.FaireOpens(y, m)
    local third = ns.Ledger._days(y, m, 3)
    return third + (2 - ns.Ledger._weekday(third)) % 7
end

local function faire(y, m)
    local L = ns.Ledger
    local opens = GameEvents.FaireOpens(y, m)
    local place = GameEvents.FAIRE_PLACES[m % 2 == 1 and 1 or 2]
    return { id = "game:faire:" .. L._dayKey(opens), game = "faire", name = "Darkmoon Faire", short = "Faire",
        place = place[1], where = place[2], at = opens * DAY + GameEvents.FAIRE_HOUR * HOUR,
        len = GameEvents.FAIRE_DAYS * 24 * 60 }
end

function GameEvents:FaireOn(days)
    local y, m = ns.Ledger._civil(days)
    local f = faire(y, m)
    local first = math.floor(f.at / DAY)
    if days >= first and days < first + self.FAIRE_DAYS then return f end
end

function GameEvents:Between(fromDays, count)
    local L = ns.Ledger
    local lo, hi = fromDays * DAY, (fromDays + count) * DAY
    local out = {}
    local y, m = L._civil(fromDays)
    local ly, lm = L._civil(fromDays + count)
    while y < ly or (y == ly and m <= lm) do
        local f = faire(y, m)
        if f.at >= lo and f.at < hi then out[#out + 1] = f end
        m = m + 1
        if m > 12 then y, m = y + 1, 1 end
    end
    local r = self.RESETS[self:Region()]
    for d = fromDays - 1, fromDays + count do
        if L._weekday(d) == r.wd then
            local at = self:ServerWall(d * DAY + r.hour * HOUR, r.zone)
            if at >= lo and at < hi then
                out[#out + 1] = { id = "game:reset:" .. L._dayKey(d), game = "reset", name = "Raid reset",
                    short = "Reset", at = at, len = 0 }
            end
        end
    end
    table.sort(out, function(a, b) return a.at < b.at end)
    return out
end
