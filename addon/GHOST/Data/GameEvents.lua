-- GameEvents works out the game's own dates that the Calendar shows beside the guild's: the Darkmoon Faire and the
-- weekly raid reset. Every copy computes them for itself, so they are never sent to the guild and never enter the
-- ledger. Like the guild's events they are kept in server time and shown in the guild's time zone.
--
-- The Faire follows the holiday table in Forever's client: it opens at 4 AM server time on the first Monday from
-- the 3rd of the month on, stays for seven days, and alternates between Elwynn Forest in odd months and Mulgore
-- in even ones. Barrow Deeps, Hyjal Summit and Onyxia's Lair all reset together once a week, at a fixed UTC hour
-- for the region.

local ADDON, ns = ...

local GameEvents = ns:NewModule("GameEvents")

local DAY, HOUR = 86400, 3600

GameEvents.FAIRE_HOUR = 4
GameEvents.FAIRE_DAYS = 7
GameEvents.FAIRE_PLACES = {
    { "Elwynn Forest", "south of Goldshire" },
    { "Mulgore", "south-west of Thunder Bluff" },
}

-- Each region's weekly reset as a UTC weekday (1 Sunday to 7 Saturday) and hour, and the zone its servers keep,
-- by GetCurrentRegion's number. The zone is one of Ledger.ZONES or fixed hours from UTC.
GameEvents.RESETS = {
    [1] = { wd = 3, hour = 15, zone = "pst" },   -- Americas: Tuesday 15:00 UTC, 7 AM Pacific standard time
    [2] = { wd = 4, hour = 23, zone = 9 },       -- Korea: Thursday 8 AM
    [3] = { wd = 4, hour = 4, zone = "cet" },    -- Europe: Wednesday 04:00 UTC
    [4] = { wd = 4, hour = 23, zone = 8 },       -- Taiwan: Thursday 7 AM
}

function GameEvents:Region()
    local ok, id = false, nil
    if GetCurrentRegion then ok, id = pcall(GetCurrentRegion) end
    return ok and self.RESETS[id] and id or 1
end

-- ServerWall turns a UTC time into the server's wall clock. The region's zone gives the hour across summer time,
-- as long as it agrees with the clock the server shows now; when it does not, the server's present distance from
-- UTC is used for every date.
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

-- FaireOpens gives the day the Faire opens in a month, in ledger days.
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

-- FaireOn gives the Faire that runs on a day, or nil.
function GameEvents:FaireOn(days)
    local y, m = ns.Ledger._civil(days)
    local f = faire(y, m)
    local first = math.floor(f.at / DAY)
    if days >= first and days < first + self.FAIRE_DAYS then return f end
end

-- Between gives the Faire openings and raid resets from a day for a number of days, sorted by time.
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
