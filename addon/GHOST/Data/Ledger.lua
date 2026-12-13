-- The ledger is the guild's shared record of teams, raid nights, events, answers, absences and away schedules.
-- It is a log that only grows: every change is an entry stamped with the game server's time, its author and the
-- author's own sequence number, and the current state is worked out by replaying the entries in order. A
-- correction is a new entry, so the history stays honest and two copies that hold the same entries always agree.
--
-- Each entry is checked against the author's rights at the moment it is replayed. Officers make teams, a team's
-- leader and team officers run that team, and a member changes only their own answers and away schedules. An
-- entry that fails its check stays in the log but changes nothing.
--
-- Entries spread over the guild channel. The author sends each new entry to the guild at once. A copy that logs
-- in sends a summary of what it holds, and the copies that hold more answer on the guild channel after a short
-- random wait, which lets one answer cover everyone who logged in at the same time. An officer's or leader's
-- entry that arrives from someone other than its author is kept as provisional until the author sends it.
--
-- The functions whose names start with an underscore touch no game API, so the test harness can call them.

local ADDON, ns = ...

local Ledger = ns:NewModule("Ledger")

Ledger.DAY = 86400
-- Entries made in Discord are numbered from here up, so they never meet the numbers a copy hands out itself.
Ledger.BOT_SEQ = 1000000000
Ledger.START_WINDOW = 3600
Ledger.LATE_GRACE = 15
Ledger.MAX_RUN_MINUTES = 720
Ledger.MAX_RUN_SIZE = 60
Ledger.WEEKS_AHEAD = 4
Ledger.MAX_FUTURE = 300
Ledger.MAX_BATCH = 6
Ledger.MAX_SUMMARY = 400
Ledger.ANSWER_DELAY_MIN = 2
Ledger.ANSWER_DELAY_MAX = 10
Ledger.ANSWER_STEP = 0.5
Ledger.YIELD_MIN = 4
Ledger.VOUCH_DELAY_MIN = 3
Ledger.RESEND_WAIT = 20
Ledger.SUMMARY_DELAY_MIN = 6
Ledger.SUMMARY_DELAY_MAX = 18
Ledger.SUMMARY_TRIES = 20
Ledger.CATCHUP_WAIT = 60
Ledger.MAX_AWAY_DAYS = 92
Ledger.RANKS_PER_ENTRY = 25
Ledger.MAX_BLOCKED = 60

local ANSWERS = { going = true, late = true, absent = true, notgoing = true, clear = true }
local STANDINGS = { active = true, reserve = true, bench = true }
-- Damage is split into melee and ranged. "damage" is kept for roles set before the split, and reads as melee or
-- ranged by class where the class has only one way to deal damage (Ledger._role).
local ROLES = { tank = true, healer = true, melee = true, ranged = true, damage = true }
local DPS_KIND = { WARRIOR = "melee", ROGUE = "melee", PALADIN = "melee", HUNTER = "ranged", MAGE = "ranged",
    WARLOCK = "ranged", PRIEST = "ranged" }

-- Role gives a role as tank, healer, melee or ranged, with an old "damage" read by class; a druid's or shaman's
-- old "damage" stays "damage" until they pick.
function Ledger._role(role, class)
    if role == "damage" then return DPS_KIND[class or ""] or "damage" end
    return role
end
local MARKS = { present = true, late = true, absent = true, bench = true }

local function isSecret(value)
    return issecretvalue and issecretvalue(value) or false
end

local function str(value, maxLen)
    if type(value) ~= "string" or isSecret(value) or value == "" then return nil end
    return value:sub(1, maxLen or 64)
end

local function int(value, lo, hi)
    if type(value) ~= "number" or isSecret(value) or value ~= value then return nil end
    value = math.floor(value)
    if (lo and value < lo) or (hi and value > hi) then return nil end
    return value
end

------------------------------------------------------------------------------------------------------------
-- Dates
------------------------------------------------------------------------------------------------------------

-- Times in the ledger are the server's wall clock written as seconds, the way the guild reads "Tuesday 8:00"
-- on the server, so a raid night stays at 8:00 for everyone whatever their own time zone. Days are counted from
-- 1 January 1970 with Howard Hinnant's civil-date arithmetic, which needs no os.date and no time zone.
function Ledger._days(y, m, d)
    y = m <= 2 and y - 1 or y
    local era = math.floor(y / 400)
    local yoe = y - era * 400
    local mp = (m + 9) % 12
    local doy = math.floor((153 * mp + 2) / 5) + d - 1
    local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
    return era * 146097 + doe - 719468
end

function Ledger._civil(days)
    days = days + 719468
    local era = math.floor(days / 146097)
    local doe = days - era * 146097
    local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
    local y = yoe + era * 400
    local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
    local mp = math.floor((5 * doy + 2) / 153)
    local d = doy - math.floor((153 * mp + 2) / 5) + 1
    local m = mp < 10 and mp + 3 or mp - 9
    return m <= 2 and y + 1 or y, m, d
end

-- Weekdays run from 1 for Sunday to 7 for Saturday, as the game's own calendar numbers them.
function Ledger._weekday(days)
    return (days + 4) % 7 + 1
end

function Ledger._dayKey(days)
    local y, m, d = Ledger._civil(days)
    return string.format("%04d-%02d-%02d", y, m, d)
end

-- Now returns the server's wall clock in ledger seconds, which also stamps every entry. The game's calendar gives
-- the server's date and time only to the minute, so its distance from GetServerTime is rounded to the quarter
-- hour every time zone keeps to, and the stamp keeps whole seconds. Without the calendar the server is read as
-- if it ran on UTC.
local offset
function Ledger._offset(wall, epoch)
    return math.floor((wall - epoch) / 900 + 0.5) * 900
end

function Ledger:Now()
    if not offset then
        local get = C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime
        local ok, t = false, nil
        if get then ok, t = pcall(get) end
        if ok and type(t) == "table" and t.year and t.month and t.monthDay then
            local wall = Ledger._days(t.year, t.month, t.monthDay) * Ledger.DAY + (t.hour or 0) * 3600
                + (t.minute or 0) * 60
            offset = Ledger._offset(wall, GetServerTime())
        else
            offset = 0
        end
    end
    return GetServerTime() + offset
end

-- The guild picks the time zone its times read in. Times are kept in server time; a zone only changes how they
-- show. Each zone has its standard hours from UTC and the summer time rule it follows.
Ledger.ZONES = {
    { "server", "Server time" },
    { "pst", "US Pacific", -8, "us" }, { "mst", "US Mountain", -7, "us" }, { "cst", "US Central", -6, "us" },
    { "est", "US Eastern", -5, "us" }, { "utc", "UTC", 0 }, { "uk", "UK and Ireland", 0, "eu" },
    { "cet", "Central Europe", 1, "eu" }, { "eet", "Eastern Europe", 2, "eu" },
    { "aest", "Australia East", 10, "au" },
}
local ZONE = {}
for _, z in ipairs(Ledger.ZONES) do ZONE[z[1]] = z end

local function nthSunday(y, m, n)
    local first = Ledger._days(y, m, 1)
    return first + (8 - Ledger._weekday(first)) % 7 + (n - 1) * 7
end
local function lastSunday(y, m)
    local nextFirst = m == 12 and Ledger._days(y + 1, 1, 1) or Ledger._days(y, m + 1, 1)
    local last = nextFirst - 1
    return last - (Ledger._weekday(last) - 1)
end

-- ZoneTime gives the wall clock in a zone for a UTC time, in ledger seconds, or nil for server time. Summer time
-- starts and ends at the hour each region changes its clocks.
function Ledger._zoneTime(utc, id)
    local z = ZONE[id or "server"]
    if not z or not z[3] then return nil end
    local std = utc + z[3] * 3600
    local y = Ledger._civil(math.floor(std / Ledger.DAY))
    local summer = false
    if z[4] == "us" then
        summer = std >= nthSunday(y, 3, 2) * Ledger.DAY + 2 * 3600 and std < nthSunday(y, 11, 1) * Ledger.DAY + 3600
    elseif z[4] == "eu" then
        summer = utc >= lastSunday(y, 3) * Ledger.DAY + 3600 and utc < lastSunday(y, 10) * Ledger.DAY + 3600
    elseif z[4] == "au" then
        summer = not (std >= nthSunday(y, 4, 1) * Ledger.DAY + 2 * 3600 and std < nthSunday(y, 10, 1) * Ledger.DAY
            + 2 * 3600)
    end
    return std + (summer and 3600 or 0)
end

function Ledger._zoneName(id)
    local z = ZONE[id or "server"]
    return z and z[2] or "Server time"
end

-- GuildTime turns a server time into the guild's own zone, or gives it back unchanged when the guild keeps server
-- time.
function Ledger:GuildTime(at)
    self:Now()
    local tz = self:State().tz
    return tz and Ledger._zoneTime(at - offset, tz) or at
end

-- FromGuildTime is the other way round: the server time at which the guild's clocks show the given time. The
-- forms take a day and a start in the guild's zone and store it through this.
function Ledger:FromGuildTime(t)
    self:Now()
    if not self:State().tz then return t end
    local at = t
    for _ = 1, 3 do at = at + (t - self:GuildTime(at)) end
    return at
end

-- GuildDay gives the day a server time falls on by the guild's clocks, which is the day the calendar shows it on.
function Ledger:GuildDay(at)
    return math.floor(self:GuildTime(at) / Ledger.DAY)
end

-- GuildEvents lists the events on the given days as the guild's clocks count them.
function Ledger:GuildEvents(fromDays, count)
    if not self:State().tz then return self:Events(fromDays, count) end
    local out = {}
    for _, ev in ipairs(self:Events(fromDays - 1, count + 2)) do
        local d = self:GuildDay(ev.at)
        if d >= fromDays and d < fromDays + count then out[#out + 1] = ev end
    end
    return out
end

-- A team's weekly night is kept as a weekday and a start by the server's clock. NightInGuildTime gives the weekday
-- and start the guild's clocks show for its next turn, and NightFromGuildTime turns what a form took back.
local function nightShift(self, wd, start, back)
    if not self:State().tz then return wd, start end
    local days = math.floor(self:Now() / Ledger.DAY)
    days = days + (wd - Ledger._weekday(days)) % 7
    local at = days * Ledger.DAY + start * 60
    local to = back and self:FromGuildTime(at) or self:GuildTime(at)
    return Ledger._weekday(math.floor(to / Ledger.DAY)), math.floor((to % Ledger.DAY) / 60)
end
function Ledger:NightInGuildTime(wd, start) return nightShift(self, wd, start, false) end
function Ledger:NightFromGuildTime(wd, start) return nightShift(self, wd, start, true) end

------------------------------------------------------------------------------------------------------------
-- Entries
------------------------------------------------------------------------------------------------------------

function Ledger._id(entry)
    return entry.a .. "#" .. entry.s
end

-- Entries are replayed by server stamp, then author, then sequence, so every copy replays them the same way.
function Ledger._before(x, y)
    if x.t ~= y.t then return x.t < y.t end
    if x.a ~= y.a then return x.a < y.a end
    return x.s < y.s
end

-- A night's id joins the team, the day and the start, so a night moved to another hour is a different night.
function Ledger._nightId(teamId, days, start)
    return teamId .. "@" .. Ledger._dayKey(days) .. "@" .. start
end

-- NightsSig writes a weekly schedule as text, so a settings change that leaves it as it was keeps no new copy.
local function nightsSig(list)
    local parts = {}
    for _, n in ipairs(list or {}) do
        parts[#parts + 1] = table.concat({ n.wd, n.start, n.len or "", n.raid or "" }, ",")
    end
    table.sort(parts)
    return table.concat(parts, ";")
end

local function cleanNights(list)
    if type(list) ~= "table" then return nil end
    local out = {}
    for i = 1, math.min(#list, 7) do
        local n = list[i]
        if type(n) == "table" then
            local wd, start, len = int(n.wd, 1, 7), int(n.start, 0, 1439), int(n.len, 15, 720)
            if wd and start and len then
                out[#out + 1] = { wd = wd, start = start, len = len, raid = str(n.raid, 24) }
            end
        end
    end
    return out
end

-- Each kind lists the fields its data may carry and how each is checked. Anything else is dropped, and an
-- entry missing a required field is refused, because a hostile message must not be able to put strange values
-- into the saved file.
local FIELDS = {
    ["team.create"] = { id = { str, 24, req = true }, name = { str, 32, req = true }, size = { int, 5, 40, req = true },
        leader = { "key", req = true } },
    ["team.set"] = { id = { str, 24, req = true }, name = { str, 32 }, size = { int, 5, 40 }, nights = { "nights" },
        note = { str, 200 }, banner = { str, 16 }, tanks = { int, 0, 10 }, healers = { int, 0, 15 },
        damage = { int, 0, 40 }, melee = { int, 0, 40 },
        ranged = { int, 0, 40 }, minGear = { int, 0, 400 }, classes = { str, 100 }, buffs = { str, 4 },
        logOpen = { str, 8 }, srMax = { int, 1, 3 }, drole = { str, 20 }, lm = { str, 64 }, de = { str, 64 } },
    ["reserve"] = { ev = { str, 64, req = true }, items = { str, 40 } },
    ["team.delete"] = { id = { str, 24, req = true } },
    ["team.lead"] = { id = { str, 24, req = true }, to = { "key", req = true } },
    ["team.officer"] = { id = { str, 24, req = true }, m = { "key", req = true }, on = { "bool" } },
    ["team.member"] = { id = { str, 24, req = true }, m = { "key", req = true }, op = { str, 8, req = true },
        status = { str, 8 } },
    ["night.change"] = { id = { str, 64, req = true }, cancel = { "bool" }, del = { "bool" },
        to = { int, 0 }, len = { int, 15, 720 },
        raid = { str, 32 } },
    ["event.create"] = { id = { str, 24, req = true }, name = { str, 48, req = true }, short = { str, 8 },
        at = { int, 0, req = true }, len = { int, 15, 720 }, team = { str, 24 }, cap = { int, 1, 80 } },
    ["event.set"] = { id = { str, 24, req = true }, name = { str, 48 }, short = { str, 8 }, at = { int, 0 },
        len = { int, 15, 720 }, cap = { int, 1, 80 },
        nocap = { "bool" }, noshort = { "bool" } },
    ["event.cancel"] = { id = { str, 24, req = true } },
    ["event.delete"] = { id = { str, 24, req = true } },
    ["answer"] = { ev = { str, 64, req = true }, m = { "key", req = true }, ans = { str, 8, req = true },
        why = { str, 120 }, eta = { int, 0, 1439 }, thru = { int, 0 } },
    ["review"] = { ev = { str, 64, req = true }, m = { "key", req = true }, ok = { "bool" } },
    ["away.set"] = { id = { str, 24, req = true }, from = { int, 0, req = true }, to = { int, 0, req = true },
        note = { str, 120 }, officers = { "bool" }, days = { "days" }, every = { int, 1, 2 }, post = { "bool" } },
    ["away.remove"] = { id = { str, 24, req = true }, m = { "key" } },
    ["guild.set"] = { officerRank = { int, 0, 9 }, setup = { "bool" }, tz = { str, 8 }, combatLog = { int, 0, 1 },
        trialDays = { int, 7, 60 }, trialJoin = { int, 0, 1 }, inactiveDays = { int, 7, 180 },
        startWindow = { int, 15, 180 }, mlRemind = { int, 0, 10 }, teamLogs = { str, 8 },
        dkpKill = { int, 0, 100 }, dkpPresent = { int, -50, 100 }, dkpLate = { int, -50, 100 },
        dkpExcused = { int, -50, 100 }, dkpAbsent = { int, -50, 100 }, srSee = { str, 8 } },
    ["page.set"] = { page = { str, 16, req = true }, col = { str, 24, req = true }, on = { int, 0, 1, req = true } },
    ["perm.set"] = { act = { str, 16, req = true }, col = { str, 24, req = true }, on = { int, 0, 1, req = true } },
    ["orole"] = { id = { str, 24, req = true }, op = { str, 8, req = true }, name = { str, 24 }, m = { "key" } },
    ["trial"] = { m = { "key", req = true }, op = { str, 8, req = true }, sponsor = { "key" }, days = { int, 1, 60 },
        why = { str, 160 } },
    ["role.set"] = { m = { "key", req = true }, main = { str, 8 }, off = { str, 8 } },
    ["run.start"] = { ev = { str, 48, req = true } },
    ["run.seen"] = { ev = { str, 48, req = true }, seen = { "seen", req = true } },
    ["run.kill"] = { ev = { str, 48, req = true }, boss = { str, 40, req = true } },
    ["run.done"] = { ev = { str, 48, req = true } },
    ["run.mark"] = { ev = { str, 48, req = true }, m = { "key", req = true }, mark = { str, 8, req = true } },
    ["loot.add"] = { id = { str, 24, req = true }, item = { int, 1, req = true }, to = { "key", req = true },
        ev = { str, 64 }, zone = { str, 40 }, boss = { str, 40 }, how = { str, 8 }, roll = { int, 0, 1000 },
        spec = { str, 8 }, n = { int, 0, 80 }, rolls = { str, 1200 }, cost = { int, 0, 100000 } },
    ["loot.edit"] = { id = { str, 24, req = true }, to = { "key", req = true }, why = { str, 120, req = true },
        how = { str, 8 } },
    ["loot.rule"] = { team = { str, 24 }, rule = { str, 8 }, plusOne = { str, 8 }, quality = { int, 2, 5 } },
    ["craft.add"] = { id = { str, 24, req = true }, item = { int, -10000000, 10000000, req = true },
        name = { str, 64 }, prof = { str, 40 }, mats = { str, 8, req = true }, note = { str, 120 }, to = { "key" } },
    ["craft.step"] = { id = { str, 24, req = true }, op = { str, 8, req = true } },
    ["bank.char"] = { m = { "key" } },
    ["dr.game"] = { id = { str, 24, req = true }, n = { int, 0 }, kind = { str, 8, req = true }, norisk = { "bool" },
        players = { str, 400, req = true }, pot = { int, 0 }, owe = { str, 400 } },
    ["dr.paid"] = { id = { str, 24, req = true }, i = { int, 1, 40, req = true } },
    ["note.del"] = { id = { str, 24, req = true }, title = { str, 40 }, owner = { "key" } },
    ["alt.set"] = { m = { "key", req = true }, main = { "key" } },
    ["recruit.set"] = { on = { "bool" }, open = { "bool" }, needs = { str, 400 }, nights = { str, 120 },
        pub = { "bool" } },
    ["rec"] = { id = { str, 24, req = true }, op = { str, 8, req = true }, name = { str, 48 }, class = { str, 12 },
        spec = { str, 16 }, lvl = { int, 1, 60 }, raid = { "bool" }, pvp = { "bool" }, craft = { "bool" },
        p1 = { str, 16 }, p2 = { str, 16 } },
    ["night.set"] = { ev = { str, 64, req = true }, op = { str, 8, req = true }, m = { "key", req = true } },
    ["fill"] = { ev = { str, 64, req = true }, op = { str, 8, req = true }, m = { "key", req = true },
        note = { str, 120 } },
    ["bank.req"] = { id = { str, 24, req = true }, items = { str, 200, req = true }, note = { str, 120 } },
    ["bank.step"] = { id = { str, 24, req = true }, op = { str, 8, req = true }, why = { str, 120 } },
    ["link"] = { code = { str, 8, req = true } },
    ["pub.set"] = { cid = { str, 32, req = true }, hook = { str, 20, req = true } },
    ["post.set"] = { ev = { str, 64, req = true }, msg = { str, 20, req = true }, hook = { str, 20, req = true } },
    ["disc.id"] = { m = { "key", req = true }, id = { str, 20, req = true } },
    ["invite.set"] = { url = { str, 120, req = true } },
    ["rank"] = { r = { "ranks", req = true } },
}

-- A Discord invite is a discord.gg or discord.com/invite link and nothing else, so the Overview's copy box never
-- carries another site. "none" clears it.
function Ledger._discordInvite(url)
    if type(url) ~= "string" then return false end
    local code = url:match("^https://discord%.gg/([%w%-]+)$") or url:match("^https://discord%.com/invite/([%w%-]+)$")
    return code ~= nil and #code >= 2 and #code <= 32
end

-- Discord ids (users, roles, messages, webhooks) are 17 to 20 digits. Nothing else passes as one.
function Ledger._snowflake(value)
    return type(value) == "string" and #value >= 17 and #value <= 20 and value:match("^%d+$") ~= nil
end

local function isKey(value)
    return type(value) == "string" and not isSecret(value) and #value >= 2 and #value <= 64
end

local function cleanField(spec, value)
    local kind = spec[1]
    if kind == "key" then return isKey(value) and value or nil end
    if kind == "bool" then return value == true or nil end
    if kind == "nights" then return cleanNights(value) end
    -- A seen list maps members to the minute after the start they were first in the raid.
    if kind == "seen" then
        if type(value) ~= "table" then return nil end
        local out, n = {}, 0
        for key, minute in pairs(value) do
            local m = int(minute, 0, Ledger.MAX_RUN_MINUTES)
            if isKey(key) and m and n < Ledger.MAX_RUN_SIZE then
                out[key] = m
                n = n + 1
            end
        end
        return n > 0 and out or nil
    end
    -- A rank list maps members to their guild rank index, 0 for the Guild Master.
    if kind == "ranks" then
        if type(value) ~= "table" then return nil end
        local out, n = {}, 0
        for key, rank in pairs(value) do
            local r = int(rank, 0, 9)
            if isKey(key) and r and n < Ledger.RANKS_PER_ENTRY then
                out[key] = r
                n = n + 1
            end
        end
        return n > 0 and out or nil
    end
    if kind == "days" then
        if type(value) ~= "table" then return nil end
        local out = {}
        for _, wd in ipairs(value) do
            local d = int(wd, 1, 7)
            if d and #out < 7 then out[#out + 1] = d end
        end
        return #out > 0 and out or nil
    end
    return kind(value, spec[2], spec[3])
end

-- A kind this copy does not know comes from a newer release. Its entry is kept as it came, within these limits, and
-- changes nothing here: it still counts in summaries, so copies on different releases agree on what they hold, and
-- it is passed on whole to copies that do know it. A later release of this copy reads it again (Ledger._reclean).
Ledger.UNKNOWN_KEYS = 24
Ledger.UNKNOWN_TEXT = 1300

local function plain(value, depth)
    local kind = type(value)
    if isSecret(value) then return nil end
    if kind == "boolean" then return value end
    if kind == "number" then return value == value and value or nil end
    if kind == "string" then return #value <= Ledger.UNKNOWN_TEXT and value or nil end
    if kind ~= "table" or depth >= 2 then return nil end
    local out, n = {}, 0
    for key, v in pairs(value) do
        local keyKind = type(key)
        if (keyKind == "string" and #key <= 64 or keyKind == "number") and not isSecret(key) then
            local copy = plain(v, depth + 1)
            if copy ~= nil and n < 64 then
                out[key] = copy
                n = n + 1
            end
        end
    end
    return out
end

local function cleanUnknown(a, s, t, k, d)
    if #k > 24 or not k:match("^[%l%.]+$") then return nil end
    local out, n = {}, 0
    for key, v in pairs(d) do
        if type(key) == "string" and #key <= 24 and n < Ledger.UNKNOWN_KEYS then
            local copy = plain(v, 0)
            if copy ~= nil then
                out[key] = copy
                n = n + 1
            end
        end
    end
    return { a = a, s = s, t = t, k = k, d = out, x = true }
end

-- Clean returns a safe copy of an entry, or nil when it is not one.
function Ledger._clean(entry)
    if type(entry) ~= "table" then return nil end
    local a, s, t, k = entry.a, int(entry.s, 1), int(entry.t, 0), entry.k
    if not isKey(a) or not s or not t or type(k) ~= "string" then return nil end
    if not FIELDS[k] then return cleanUnknown(a, s, t, k, type(entry.d) == "table" and entry.d or {}) end
    local d = type(entry.d) == "table" and entry.d or {}
    local clean = {}
    for field, spec in pairs(FIELDS[k]) do
        local value = cleanField(spec, d[field])
        if value == nil and spec.req then return nil end
        clean[field] = value
    end
    return { a = a, s = s, t = t, k = k, d = clean }
end

-- Reclean reads the kept entries of once unknown kinds again, for a copy that has since been updated. It returns
-- whether any entry changed.
function Ledger._reclean(entries)
    local changed = false
    for id, e in pairs(entries) do
        if e.x and FIELDS[e.k] then
            local clean = Ledger._clean(e)
            if clean then
                clean.prov = e.prov
                entries[id] = clean
                changed = true
            end
        end
    end
    return changed
end

------------------------------------------------------------------------------------------------------------
-- Replay
------------------------------------------------------------------------------------------------------------

-- The state a replay builds. Teams and events are keyed by id, answers by event id then member, and away
-- entries by author then id.
local function newState()
    return { teams = {}, events = {}, nights = {}, answers = {}, reviews = {}, away = {}, log = {}, roles = {},
        runs = {}, marks = {}, loot = {}, lootRule = { rule = "msos", plusOne = "off", quality = 4 },
        crafts = {}, craftCount = 0, bankReqs = {}, bankCount = 0,
        deathroll = {}, notesDeleted = {}, alts = {}, nightSet = {}, fills = {}, recs = {}, recruiting = nil,
        trials = {}, oroles = {}, pageAccess = {}, perms = {}, links = {}, reserves = {},
        posts = {}, discIds = {}, ranks = {} }
end

local function teamRole(state, teamId, key)
    local team = state.teams[teamId]
    if not team then return nil end
    if team.leader == key then return "leader" end
    if team.officers[key] then return "officer" end
    if team.members[key] then return "member" end
    return nil
end

local function runsTeam(state, teamId, key)
    local role = teamRole(state, teamId, key)
    return role == "leader" or role == "officer"
end

local function leadsAnyTeam(state, key)
    for _, team in pairs(state.teams) do
        if team.leader == key or team.officers[key] then return true end
    end
    return false
end

-- An event id names either a one-off event or a team's night, so the event's team and start can be found
-- from either.
local function eventInfo(state, evId)
    local ev = state.events[evId]
    if ev then return ev.team, ev.at, ev end
    local teamId, day, start = evId:match("^(.-)@(%d+%-%d+%-%d+)@(%d+)$")
    if not teamId then return nil end
    local y, m, d = day:match("^(%d+)%-(%d+)%-(%d+)$")
    local days = Ledger._days(tonumber(y), tonumber(m), tonumber(d))
    local change = state.nights[evId]
    local at = days * Ledger.DAY + tonumber(start) * 60
    if change and change.to then at = change.to end
    return teamId, at, nil
end

-- Each log line is what its author did, written to follow their name: "added {m} to {team}". The pages put the
-- author's name before it in class colour and fill each {field} from the entry: a member's name, the team's name or
-- the loot rule (UI.LogSentence).
local function logLine(state, entry, teamId, text)
    state.log[#state.log + 1] = { t = entry.t, a = entry.a, k = entry.k, team = teamId, text = text, d = entry.d }
end

-- Apply changes the state for one entry when its author may make it, and returns whether it did.
-- isOfficer(key) says whether a member holds an officer rank in the guild, and rankOf(key) gives their rank
-- index, 0 for the Guild Master.
local APPLY = {}

-- The Guild Master records members' ranks as they change, so later replays judge each entry by the rank its
-- author held when writing it.
APPLY["rank"] = function(state, e, _, rankOf)
    if rankOf(e.a) ~= 0 then return false end
    for key, r in pairs(e.d.r) do state.ranks[key] = r end
    return true
end

APPLY["team.create"] = function(state, e, isOfficer)
    local d = e.d
    if not isOfficer(e.a) or state.teams[d.id] then return false end
    state.teams[d.id] = {
        id = d.id, name = d.name, size = d.size, leader = d.leader, officers = {},
        members = { [d.leader] = "active" }, applied = {}, nights = {}, created = e.t, by = e.a,
    }
    logLine(state, e, d.id, "created the team {team}")
    return true
end

APPLY["team.set"] = function(state, e)
    local d, team = e.d, state.teams[e.d.id]
    if not team or not runsTeam(state, d.id, e.a) then return false end
    -- A Discord id is digits only, 17 to 20 of them, or "none" to clear it.
    if d.drole and d.drole ~= "none" and not Ledger._snowflake(d.drole) then return false end
    -- The name and the size belong to the leader alone.
    if (d.name or d.size) and team.leader ~= e.a then return false end
    -- The team's own loot master and disenchanter come from its seated (Active) members, or "none" to clear them.
    -- Parker, 2026-12-10.
    for _, field in ipairs({ "lm", "de" }) do
        if d[field] and d[field] ~= "none" and team.members[d[field]] ~= "active" then return false end
    end
    -- Each new weekly schedule is kept with the time it was set, so it fills nights from then on and the nights
    -- the old one already gave stay as they were.
    if d.nights and nightsSig(d.nights) ~= nightsSig(team.nights) then
        team.plans = team.plans or {}
        team.plans[#team.plans + 1] = { from = e.t, nights = d.nights }
    end
    for _, field in ipairs({ "name", "size", "nights", "note", "banner", "tanks", "healers", "damage", "melee",
        "ranged", "minGear", "classes", "buffs", "logOpen", "srMax", "drole", "lm", "de" }) do
        if d[field] ~= nil then team[field] = d[field] end
    end
    if team.lm == "none" then team.lm = nil end
    if team.de == "none" then team.de = nil end
    -- "all" approves every class, which is also where a team starts.
    if team.classes == "all" then team.classes = nil end
    -- A blank note clears the note, and the automatic banner clears the leader's pick.
    if team.note and not team.note:find("%S") then team.note = nil end
    if team.banner == "auto" then team.banner = nil end
    logLine(state, e, d.id, "changed the settings of {team}")
    return true
end

APPLY["team.delete"] = function(state, e, isOfficer)
    local team = state.teams[e.d.id]
    if not isOfficer(e.a) or not team then return false end
    state.teams[e.d.id] = nil
    logLine(state, e, nil, "deleted the team " .. (team.name or e.d.id))
    return true
end

APPLY["team.lead"] = function(state, e)
    local team = state.teams[e.d.id]
    -- The lead passes only from the leader to one of the team's officers, and the old leader stays an officer.
    if not team or team.leader ~= e.a or not team.officers[e.d.to] then return false end
    team.officers[e.d.to] = nil
    team.officers[e.a] = true
    team.leader = e.d.to
    logLine(state, e, e.d.id, "passed the lead of {team} to {to}")
    return true
end

APPLY["team.officer"] = function(state, e)
    local team, m = state.teams[e.d.id], e.d.m
    if not team or team.leader ~= e.a or not team.members[m] or m == team.leader then return false end
    team.officers[m] = e.d.on or nil
    logLine(state, e, e.d.id, e.d.on and "made {m} an officer of {team}" or "removed {m} as an officer of {team}")
    return true
end

APPLY["team.member"] = function(state, e)
    local d, team = e.d, state.teams[e.d.id]
    if not team then return false end
    local m, op = d.m, d.op
    if op == "apply" then
        if m ~= e.a or team.members[m] then return false end
        team.applied[m] = e.t
        logLine(state, e, d.id, "applied to join {team}")
    elseif op == "withdraw" then
        if m ~= e.a then return false end
        team.applied[m] = nil
    elseif op == "add" then
        -- The leader and team officers take members on, approve requests and remove members (Parker, 2026-12-10);
        -- only the leader removes a team officer.
        if not runsTeam(state, d.id, e.a) or team.members[m] then return false end
        team.members[m] = STANDINGS[d.status] and d.status or "active"
        team.applied[m] = nil
        logLine(state, e, d.id, "added {m} to {team}")
    elseif op == "decline" then
        if not runsTeam(state, d.id, e.a) or not team.applied[m] then return false end
        team.applied[m] = nil
        logLine(state, e, d.id, "declined the application of {m} to {team}")
    elseif op == "remove" then
        -- The leader removes members, and any member may leave, but the leader must pass the lead first.
        if not team.members[m] or m == team.leader then return false end
        if m ~= e.a and not (team.leader == e.a or (team.officers[e.a] and not team.officers[m])) then
            return false
        end
        team.members[m], team.officers[m] = nil, nil
        logLine(state, e, d.id, m == e.a and "left {team}" or "removed {m} from {team}")
    elseif op == "status" then
        if not runsTeam(state, d.id, e.a) or not team.members[m] or not STANDINGS[d.status] then return false end
        team.members[m] = d.status
        logLine(state, e, d.id, "set {m} to " .. d.status .. " on {team}")
    else
        return false
    end
    return true
end

APPLY["night.change"] = function(state, e)
    local teamId = e.d.id:match("^(.-)@")
    if not teamId then return false end
    -- Team officers run their team; anyone else moves nights by the Permissions table.
    if not (teamRole(state, teamId, e.a) == "officer" or Ledger._allowed(state, "movenights", e.a, teamId)) then
        return false
    end
    -- A change keeps what an earlier change set and the entry leaves out, so a night moved and then given a new
    -- length keeps both.
    local change = state.nights[e.d.id] or {}
    for _, field in ipairs({ "cancel", "del", "to", "len", "raid" }) do
        if e.d[field] ~= nil then change[field] = e.d[field] end
    end
    state.nights[e.d.id] = change
    logLine(state, e, teamId, e.d.del and "deleted a night of {team}" or (e.d.cancel and "cancelled a night of {team}"
        or "changed a night of {team}"))
    return true
end

APPLY["event.create"] = function(state, e, isOfficer)
    local d = e.d
    if state.events[d.id] then return false end
    if not isOfficer(e.a) then
        -- A team leader can make guild events, and can attach only teams they run.
        if not leadsAnyTeam(state, e.a) then return false end
        if d.team and not runsTeam(state, d.team, e.a) then return false end
    end
    if d.team and not state.teams[d.team] then return false end
    state.events[d.id] = { id = d.id, name = d.name, short = d.short, at = d.at, len = d.len or 180, team = d.team,
        cap = d.cap, by = e.a }
    logLine(state, e, d.team, "created the event " .. (d.name or ""))
    return true
end

local function mayEditEvent(state, ev, key, isOfficer)
    return ev.by == key or isOfficer(key) or (ev.team and runsTeam(state, ev.team, key))
end

APPLY["event.set"] = function(state, e, isOfficer)
    local ev = state.events[e.d.id]
    if not ev or ev.cancelled or not mayEditEvent(state, ev, e.a, isOfficer) then return false end
    for _, field in ipairs({ "name", "short", "at", "len", "cap" }) do
        if e.d[field] ~= nil then ev[field] = e.d[field] end
    end
    -- A limit or a short name is taken off by name, since a field left out means no change.
    if e.d.nocap then ev.cap = nil end
    if e.d.noshort then ev.short = nil end
    logLine(state, e, ev.team, "changed the event " .. (ev.name or ""))
    return true
end

APPLY["event.cancel"] = function(state, e, isOfficer)
    local ev = state.events[e.d.id]
    if not ev or not mayEditEvent(state, ev, e.a, isOfficer) then return false end
    ev.cancelled = true
    logLine(state, e, ev.team, "cancelled the event " .. (ev.name or ""))
    return true
end

-- Deleting takes the event off the calendar for everyone, where cancelling leaves it there marked cancelled.
APPLY["event.delete"] = function(state, e, isOfficer)
    local ev = state.events[e.d.id]
    if not ev or not mayEditEvent(state, ev, e.a, isOfficer) then return false end
    state.events[e.d.id] = nil
    logLine(state, e, ev.team, "deleted the event " .. (ev.name or ""))
    return true
end

-- A member answers for themself until the event starts. After that, and for anyone else, only officers and
-- the people running the event's team may set an answer.
APPLY["answer"] = function(state, e, isOfficer)
    local d = e.d
    if not ANSWERS[d.ans] then return false end
    local teamId, at, ev = eventInfo(state, d.ev)
    if not at then return false end
    local staff = isOfficer(e.a) or (teamId and runsTeam(state, teamId, e.a)) or (ev and ev.by == e.a)
    if d.m ~= e.a and not staff then return false end
    if d.m == e.a and not staff and e.t >= at then return false end
    state.answers[d.ev] = state.answers[d.ev] or {}
    if d.ans == "clear" then
        state.answers[d.ev][d.m] = nil
    else
        state.answers[d.ev][d.m] = { ans = d.ans, why = d.why, eta = d.eta, thru = d.thru, by = e.a, at = e.t,
            seq = e.s }
    end
    -- A posted or changed absence waits for review again.
    if state.reviews[d.ev] then state.reviews[d.ev][d.m] = nil end
    -- Staff changing another member's answer is always kept in the audit log.
    local text = d.ans == "absent" and "posted an absence" or (d.ans == "late" and "posted a late arrival" or nil)
    if d.m ~= e.a then text = d.ans == "clear" and "removed the answer of {m}" or ("set {m} to " .. d.ans) end
    logLine(state, e, teamId, text)
    return true
end

APPLY["review"] = function(state, e, isOfficer)
    local d = e.d
    local teamId = eventInfo(state, d.ev)
    if not (isOfficer(e.a) or (teamId and runsTeam(state, teamId, e.a))) then return false end
    -- The absence may be the member's own answer for the night, or follow from an absence through a later date
    -- or from time off.
    local _, at = eventInfo(state, d.ev)
    if not at then return false end
    local ans = Ledger._answerFor(state, { id = d.ev, team = teamId, at = at }, d.m)
    if ans ~= "absent" and ans ~= "late" then return false end
    state.reviews[d.ev] = state.reviews[d.ev] or {}
    state.reviews[d.ev][d.m] = { ok = d.ok or false, by = e.a, at = e.t }
    logLine(state, e, teamId, d.ok and "approved the excuse of {m}" or "declined the excuse of {m}")
    return true
end

APPLY["away.set"] = function(state, e)
    local d = e.d
    if d.to < d.from or (d.to - d.from) > Ledger.MAX_AWAY_DAYS * Ledger.DAY then return false end
    state.away[e.a] = state.away[e.a] or {}
    state.away[e.a][d.id] = { id = d.id, from = d.from, to = d.to, note = d.note, officers = d.officers,
        days = d.days, every = d.every, post = d.post, set = e.t }
    return true
end

-- The Guild Master sets which ranks count as officers, the lowest rank index that still does. It lives in the
-- ledger so every copy agrees, and the guild can change it when its ranks change.
-- A link code ties the author to a Discord account once the bot matches it with the /link that handed it out.
-- Only the latest code counts. The code is seen by the guild, so the bot accepts it only from the character
-- the Discord member named in /link.
APPLY["link"] = function(state, e)
    state.links[e.a] = e.d.code
    return true
end

-- Companion ids are short names of letters, digits, "-" and "_"; every Discord id is a snowflake.
function Ledger._companionId(value)
    return type(value) == "string" and #value >= 1 and #value <= 32 and value:match("^[%w_%-]+$") ~= nil
end

-- One companion posts for the guild: the one an officer chose with "Publish from this PC". Every other companion
-- stands by, and taking over is always someone's choice, so two PCs never post the same night twice.
APPLY["pub.set"] = function(state, e, isOfficer)
    if not isOfficer(e.a) or not Ledger._companionId(e.d.cid) or not Ledger._snowflake(e.d.hook) then return false end
    state.publisher = { cid = e.d.cid, hook = e.d.hook, by = e.a, at = e.t }
    logLine(state, e, nil, "moved Discord posting to companion " .. e.d.cid)
    return true
end

-- The publisher's Discord message for each event, so a companion that takes over edits the same posts.
APPLY["post.set"] = function(state, e, isOfficer)
    if not isOfficer(e.a) or not Ledger._snowflake(e.d.msg) or not Ledger._snowflake(e.d.hook) then return false end
    state.posts[e.d.ev] = { msg = e.d.msg, hook = e.d.hook }
    return true
end

-- The guild's Discord invite, which officers set and every member sees on the Overview.
APPLY["invite.set"] = function(state, e, isOfficer)
    if not isOfficer(e.a) then return false end
    if e.d.url == "none" then
        state.discordInvite = nil
    elseif Ledger._discordInvite(e.d.url) then
        state.discordInvite = { url = e.d.url, at = e.t, by = e.a }
    else
        return false
    end
    logLine(state, e, nil, state.discordInvite and "set the Discord invite" or "cleared the Discord invite")
    return true
end

-- An officer's record of a member's Discord user id, for members who have not set it on their own profile.
-- "none" clears it.
APPLY["disc.id"] = function(state, e, isOfficer)
    if not isOfficer(e.a) or not Ledger._snowflake(e.d.id) and e.d.id ~= "none" then return false end
    state.discIds[e.d.m] = e.d.id ~= "none" and e.d.id or nil
    return true
end

APPLY["guild.set"] = function(state, e, _, rankOf)
    if rankOf(e.a) ~= 0 then return false end
    if e.d.officerRank then state.officerRank = e.d.officerRank end
    if e.d.tz and ZONE[e.d.tz] then state.tz = e.d.tz ~= "server" and e.d.tz or nil end
    -- The Guild Master finishing the guild setup is kept, so nobody else is asked to wait for it again.
    if e.d.setup then state.guildSetup = { at = e.t, by = e.a } end
    logLine(state, e, nil, "changed the guild settings")
    if e.d.combatLog then state.combatLog = e.d.combatLog end
    if e.d.trialDays then state.trialDays = e.d.trialDays end
    if e.d.trialJoin then state.trialJoin = e.d.trialJoin end
    if e.d.inactiveDays then state.inactiveDays = e.d.inactiveDays end
    if e.d.startWindow then state.startWindow = e.d.startWindow end
    if e.d.mlRemind then state.mlRemind = e.d.mlRemind end
    if e.d.teamLogs == "leaders" or e.d.teamLogs == "team" then state.teamLogs = e.d.teamLogs end
    if e.d.srSee == "raid" or e.d.srSee == "lm" then state.srSee = e.d.srSee end
    state.dkp = state.dkp or {}
    for _, f in ipairs({ "dkpKill", "dkpPresent", "dkpLate", "dkpExcused", "dkpAbsent" }) do
        if e.d[f] then state.dkp[f] = e.d[f] end
    end
    return true
end

-- The Guild Master names the guild's officer roles, each a name and the officer who holds it, and adds, changes
-- or removes them. Roles keep the order they were added in.
APPLY["orole"] = function(state, e, _, rankOf)
    if rankOf(e.a) ~= 0 then return false end
    local d = e.d
    local role = state.oroles[d.id]
    if d.op == "add" then
        if role or not d.name then return false end
        state.oroleCount = (state.oroleCount or 0) + 1
        state.oroles[d.id] = { id = d.id, name = d.name, holder = d.m, n = state.oroleCount }
        logLine(state, e, nil, "added the officer role " .. d.name)
    elseif d.op == "set" then
        if not role then return false end
        local was = role.name
        if d.name and d.name ~= role.name then
            role.name = d.name
            logLine(state, e, nil, "renamed the officer role " .. was .. " to " .. d.name)
        end
        if d.m and d.m ~= role.holder then
            role.holder = d.m
            logLine(state, e, nil, "gave the officer role " .. role.name .. " to {m}")
        end
    elseif d.op == "del" then
        if not role then return false end
        state.oroles[d.id] = nil
        logLine(state, e, nil, "removed the officer role " .. role.name)
    else
        return false
    end
    return true
end

-- Page access: the Guild Master ticks which officer roles and which kinds of member see each page. Overview,
-- Settings and the Officers page are not in the table. Columns are officer role ids, then "lead" for team leaders,
-- "raider" for members on a team, "member" and "trial".
Ledger.PAGES = { "roster", "teams", "calendar", "loot", "crafting", "bank", "scratchpad", "layers", "games" }
Ledger.PAGE_COLUMNS = { "lead", "raider", "member", "trial" }
local PAGE_SET, COLUMN_SET = {}, {}
for _, p in ipairs(Ledger.PAGES) do PAGE_SET[p] = true end
for _, c in ipairs(Ledger.PAGE_COLUMNS) do COLUMN_SET[c] = true end

APPLY["page.set"] = function(state, e, _, rankOf)
    local d = e.d
    if rankOf(e.a) ~= 0 or not PAGE_SET[d.page] then return false end
    local role = state.oroles[d.col]
    if not COLUMN_SET[d.col] and not role then return false end
    state.pageAccess[d.page] = state.pageAccess[d.page] or {}
    state.pageAccess[d.page][d.col] = d.on
    local who = role and role.name or (d.col:sub(1, 1):upper() .. d.col:sub(2))
    local pageName = d.page:sub(1, 1):upper() .. d.page:sub(2)
    logLine(state, e, nil, d.on == 1 and ("showed the " .. pageName .. " page to " .. who)
        or ("hid the " .. pageName .. " page from " .. who))
    return true
end

-- Actions: the rest of the Permissions table, one row for each thing a role may do. Each default lists the
-- columns that may: "officer" stands for every officer role (and an officer who holds none), and the "lead" column
-- counts only for the leader's own team. Running a team stays with its leader and team officers whatever the
-- table says, and Create teams and Create events are fixed rules rather than rows.
Ledger.ACTIONS = {
    { "movenights", "Move nights", "officer lead" },
    { "fills", "Fill-in requests", "officer lead" },
    { "fixatt", "Fix attendance", "officer lead" },
    { "reasons", "Absence reasons", "officer lead" },
    { "lootrule", "Loot rule", "officer" },
    { "runloot", "Run loot", "officer lead" },
    { "pushnotes", "Push notes", "officer lead" },
    { "strategy", "Edit strategy", "officer lead" },
    { "sharenotes", "Share notes", "officer lead raider member trial" },
    { "readnotes", "Read officer notes", "officer" },
    { "writenotes", "Write officer notes", "officer" },
    { "recruit", "Post recruitment", "officer raider" },
}
local ACTION_DEFAULT = {}
for _, a in ipairs(Ledger.ACTIONS) do
    ACTION_DEFAULT[a[1]] = {}
    for col in a[3]:gmatch("%S+") do ACTION_DEFAULT[a[1]][col] = true end
end

APPLY["perm.set"] = function(state, e, _, rankOf)
    local d = e.d
    if rankOf(e.a) ~= 0 or not ACTION_DEFAULT[d.act] then return false end
    local role = state.oroles[d.col]
    if not COLUMN_SET[d.col] and not role then return false end
    state.perms[d.act] = state.perms[d.act] or {}
    state.perms[d.act][d.col] = d.on
    local label
    for _, a in ipairs(Ledger.ACTIONS) do
        if a[1] == d.act then label = a[2] end
    end
    local who = role and role.name or (d.col:sub(1, 1):upper() .. d.col:sub(2))
    logLine(state, e, nil, d.on == 1 and ("allowed " .. label .. " for " .. who)
        or ("took " .. label .. " away from " .. who))
    return true
end

function Ledger._actAllowed(state, act, col)
    local v = state.perms[act] and state.perms[act][col]
    if v ~= nil then return v == 1 end
    local def = ACTION_DEFAULT[act]
    if not def then return false end
    if state.oroles[col] then return def.officer == true end
    return def[col] == true
end

-- Allowed answers whether key may take an action, for a team's business when teamId is given. The Guild Master
-- always may.
function Ledger._allowed(state, act, key, teamId)
    local rankOf, isOfficer = state.rankOf, state.isOfficer
    if not rankOf or not key then return false end
    if rankOf(key) == 0 then return true end
    local cols, plainOfficer = Ledger._pageColumns(state, key, isOfficer(key))
    if plainOfficer then return Ledger._actAllowed(state, act, "officer") end
    for _, col in ipairs(cols) do
        local counts = col ~= "lead" or not teamId or (state.teams[teamId] and state.teams[teamId].leader == key)
        if counts and Ledger._actAllowed(state, act, col) then return true end
    end
    return false
end

-- Every page is shown to everyone until the Guild Master says otherwise, except the Bank, which trials don't see.
function Ledger._pageAllowed(state, page, col)
    local v = state.pageAccess[page] and state.pageAccess[page][col]
    if v ~= nil then return v == 1 end
    return not (page == "bank" and col == "trial")
end

-- The start window is how long before its start a night may be started, an hour unless the guild set another.
local function startWindow(state)
    return (state.startWindow or Ledger.START_WINDOW / 60) * 60
end

-- Whoever runs a night starts it: the team's leader or team officers, the organiser of a guild event, or a guild
-- officer. Starting opens no sooner than the guild's window before the start.
local function mayRun(state, evId, key, isOfficer)
    local teamId, _, ev = eventInfo(state, evId)
    if teamId and runsTeam(state, teamId, key) then return true end
    if ev and ev.by == key then return true end
    return isOfficer(key)
end

APPLY["run.start"] = function(state, e, isOfficer)
    local d = e.d
    local teamId, at, ev = eventInfo(state, d.ev)
    if not at or state.runs[d.ev] or not mayRun(state, d.ev, e.a, isOfficer) then return false end
    if e.t < at - startWindow(state) then return false end
    -- A cancelled event or night never starts, whatever an out-of-date copy thought.
    local change = state.nights[d.ev]
    if (ev and ev.cancelled) or (change and change.cancel) then return false end
    state.runs[d.ev] = { by = e.a, at = e.t, start = at, seen = {} }
    logLine(state, e, teamId, "started the night for {team}")
    return true
end

-- An officer or leader in the raid sends who they have seen so far. Lists merge, keeping each member's earliest
-- minute, so two officers' copies agree.
-- A soft reserve is a member's own list of item ids for a night played under soft reserve, as many as the team
-- allows (one to three). It locks when the night starts. An empty list takes the reserves back.
APPLY["reserve"] = function(state, e)
    local d = e.d
    local teamId, at = eventInfo(state, d.ev)
    if not at or not teamId or state.runs[d.ev] or e.t >= at then return false end
    if Ledger._ruleFor(state, teamId) ~= "sr" then return false end
    local team = state.teams[teamId]
    if not team.members[e.a] then return false end
    local ids = {}
    for id in (d.items or ""):gmatch("%d+") do ids[#ids + 1] = tonumber(id) end
    if #ids > (team.srMax or 1) then return false end
    state.reserves[d.ev] = state.reserves[d.ev] or {}
    state.reserves[d.ev][e.a] = #ids > 0 and ids or nil
    return true
end

-- Whoever runs a night confirms its attendance once it is over, which is when Discord's summary goes out. A later
-- correction still counts; the summary is edited.
APPLY["run.done"] = function(state, e, isOfficer)
    local run = state.runs[e.d.ev]
    if not run or run.done or not mayRun(state, e.d.ev, e.a, isOfficer) then return false end
    run.done = e.t
    logLine(state, e, (eventInfo(state, e.d.ev)), "confirmed attendance for {team}")
    return true
end

-- A boss killed on a started night, noted by whoever runs it. Each boss counts once a night.
APPLY["run.kill"] = function(state, e, isOfficer)
    local d = e.d
    local run = state.runs[d.ev]
    if not run or not mayRun(state, d.ev, e.a, isOfficer) then return false end
    run.kills = run.kills or {}
    if run.kills[d.boss] then return false end
    run.kills[d.boss] = e.t
    logLine(state, e, (eventInfo(state, d.ev)), "recorded a kill of " .. d.boss)
    return true
end

APPLY["run.seen"] = function(state, e, isOfficer)
    local d = e.d
    local run = state.runs[d.ev]
    if not run or not mayRun(state, d.ev, e.a, isOfficer) then return false end
    for key, minute in pairs(d.seen) do
        if not run.seen[key] or minute < run.seen[key] then run.seen[key] = minute end
    end
    return true
end

-- A correction sets one member's mark on a night and goes into the log.
APPLY["run.mark"] = function(state, e, isOfficer)
    local d = e.d
    if not MARKS[d.mark] or not state.runs[d.ev] then return false end
    if not (mayRun(state, d.ev, e.a, isOfficer) or Ledger._allowed(state, "fixatt", e.a, (eventInfo(state, d.ev)))) then
        return false
    end
    state.marks[d.ev] = state.marks[d.ev] or {}
    state.marks[d.ev][d.m] = d.mark
    logLine(state, e, (eventInfo(state, d.ev)), "marked {m} " .. d.mark)
    return true
end

-- A member picks their own main role, and an officer can set anyone's. Off spec is gone (Parker, 2026-12-11): an
-- older entry's off field is ignored, and one that set only an off spec changes nothing.
-- Who set a role is kept, so the tooltip can say when an officer chose it.
-- A team's leader and officers set the roles of the team's members from the team's page. Parker, 2026-12-10.
local function leadsTeamOf(state, a, m)
    for id, team in pairs(state.teams) do
        if team.members[m] and runsTeam(state, id, a) then return true end
    end
    return false
end

APPLY["role.set"] = function(state, e, isOfficer)
    local d = e.d
    if d.m ~= e.a and not isOfficer(e.a) and not leadsTeamOf(state, e.a, d.m) then return false end
    local main = d.main and ROLES[d.main] and d.main or nil
    if not main then return false end
    local held = state.roles[d.m] or {}
    state.roles[d.m] = held
    held.main = main
    held.by = e.a
    -- An officer setting someone else's role is kept in the audit log.
    if d.m ~= e.a then logLine(state, e, nil, "set the role of {m}") end
    return true
end

-- A member takes back their own time off; an officer may remove anyone's, and that is kept in the audit log.
APPLY["away.remove"] = function(state, e, isOfficer)
    local m = e.d.m or e.a
    if m ~= e.a and not isOfficer(e.a) then return false end
    if not (state.away[m] and state.away[m][e.d.id]) then return false end
    state.away[m][e.d.id] = nil
    if m ~= e.a then logLine(state, e, nil, "removed time off for {m}") end
    return true
end

------------------------------------------------------------------------------------------------------------
-- Loot
------------------------------------------------------------------------------------------------------------

Ledger.LOOT_RULES = { msos = true, dkp = true, sr = true }
-- The guild's DKP amounts until the Guild Master sets them: ten a kill, and attendance adding nothing.
Ledger.DKP_DEFAULTS = { dkpKill = 10, dkpPresent = 0, dkpLate = 0, dkpExcused = 0, dkpAbsent = 0 }
Ledger.LOOT_HOW = { looted = true, won = true, de = true, bank = true, lm = true }
Ledger.LOOT_SPEC = { ms = true, os = true, sr = true }

-- Loot is recorded by whoever runs the night it dropped on, the organiser of a guild event, or an officer. Loot
-- from no recorded night, such as a pick-up raid, is an officer's or a team leader's to record.
local function mayRecordLoot(state, evId, key, isOfficer)
    if Ledger._allowed(state, "runloot", key, evId and (eventInfo(state, evId))) then return true end
    if evId then return mayRun(state, evId, key, isOfficer) end
    return leadsAnyTeam(state, key)
end

APPLY["loot.add"] = function(state, e, isOfficer)
    local d = e.d
    if state.loot[d.id] or not mayRecordLoot(state, d.ev, e.a, isOfficer) then return false end
    local teamId = d.ev and eventInfo(state, d.ev) or nil
    state.loot[d.id] = { id = d.id, item = d.item, to = d.to, ev = d.ev, team = teamId, zone = d.zone, boss = d.boss,
        how = Ledger.LOOT_HOW[d.how] and d.how or "looted", roll = d.roll, spec = Ledger.LOOT_SPEC[d.spec] and d.spec,
        n = d.n, rolls = d.rolls, cost = d.cost, at = e.t, by = e.a, edits = {} }
    logLine(state, e, teamId, "recorded loot for {to}")
    return true
end

-- An award is corrected by the same people who may record it, with a reason that stays on the item.
Ledger.LOOT_EDIT_HOW = { won = true, de = true, bank = true }

APPLY["loot.edit"] = function(state, e, isOfficer)
    local item = state.loot[e.d.id]
    if not item or not mayRecordLoot(state, item.ev, e.a, isOfficer) then return false end
    -- An edit moves the award to another player, changes what became of the item (won, disenchanted, banked), or
    -- both. One that changes neither is refused.
    local how = e.d.how
    if how and not Ledger.LOOT_EDIT_HOW[how] then return false end
    if how == item.how then how = nil end
    if item.to == e.d.to and not how then return false end
    item.edits[#item.edits + 1] = { from = item.to, to = e.d.to, why = e.d.why, by = e.a, at = e.t, how = how,
        was = how and item.how or nil }
    local moved = item.to ~= e.d.to
    item.to = e.d.to
    if how then item.how = how end
    logLine(state, e, item.team, moved and "moved an award to {to}" or "changed what became of an award")
    return true
end

-- A craft request moves from open to claimed, crafted and received. The requester posts and cancels it until it is
-- crafted, a crafter claims it and drops it back, the crafter who claimed it marks it crafted, and only the
-- requester's Received completes it, so a crafter cannot score their own work.
-- A request may name the crafter it is meant for in to; that crafter's copy tells them at their next login. That
-- crafter may decline it, which leaves it open for any crafter and notes who declined.
Ledger.CRAFT_MATS = { req = true, crafter = true, talk = true }

APPLY["craft.add"] = function(state, e)
    local d = e.d
    if state.crafts[d.id] or not Ledger.CRAFT_MATS[d.mats] or d.item == 0 then return false end
    state.craftCount = state.craftCount + 1
    state.crafts[d.id] = { id = d.id, n = 100 + state.craftCount, item = d.item, name = d.name, prof = d.prof,
        mats = d.mats, note = d.note, to = d.to ~= e.a and d.to or nil, by = e.a, at = e.t, status = "open" }
    logLine(state, e, nil, "asked for a craft of " .. (d.name or "an item"))
    return true
end

local CRAFT_STEPS = {
    claim = { from = "open", to = "claimed", text = "claimed a craft" },
    decline = { from = "open", to = "open", text = "declined a craft" },
    drop = { from = "claimed", to = "open", text = "dropped a craft", crafter = true },
    done = { from = "claimed", to = "crafted", text = "finished a craft", crafter = true },
    got = { from = "crafted", to = "received", text = "received a craft", requester = true },
    cancel = { text = "cancelled a craft", requester = true },
}

APPLY["craft.step"] = function(state, e)
    local c = state.crafts[e.d.id]
    local step = CRAFT_STEPS[e.d.op]
    if not c or not step then return false end
    if step.requester and c.by ~= e.a then return false end
    if step.crafter and c.crafter ~= e.a then return false end
    if e.d.op == "cancel" then
        if c.status ~= "open" and c.status ~= "claimed" then return false end
    elseif c.status ~= step.from then
        return false
    end
    if e.d.op == "decline" and c.to ~= e.a then return false end
    if e.d.op == "claim" then
        if c.by == e.a then return false end
        c.crafter = e.a
    elseif e.d.op == "decline" then
        c.to, c.declined = nil, e.a
    elseif e.d.op == "drop" then
        c.crafter = nil
    end
    c.status = e.d.op == "cancel" and "cancelled" or step.to
    c.changed = e.t
    logLine(state, e, nil, step.text)
    return true
end

-- A finished deathroll goes into the guild's history from its host's copy. A debt in it closes when the player
-- owed, or the debtor's trade seen by the player owed, marks it paid.
APPLY["dr.game"] = function(state, e)
    local d = e.d
    if state.deathroll[d.id] or (d.kind ~= "pot" and d.kind ~= "duel") then return false end
    -- Only a player in the game may record it, so nobody can post debts between others.
    local inGame = false
    for name in tostring(d.players):gmatch("[^,]+") do
        if name == e.a then inGame = true end
    end
    if not inGame then return false end
    state.deathroll[d.id] = { id = d.id, n = d.n, kind = d.kind, norisk = d.norisk, players = d.players, pot = d.pot,
        owe = d.owe, host = e.a, at = e.t, paid = {} }
    return true
end

-- Officers start a trial, extend it with a reason, approve it, or decline it with a reason; a declined trial can
-- be kept on as a Member, which ends it.
APPLY["trial"] = function(state, e, isOfficer)
    local d = e.d
    if not isOfficer(e.a) then return false end
    local t = state.trials[d.m]
    if d.op == "start" then
        -- A member has one trial. A start for someone whose trial was already decided comes from a copy that had
        -- not heard of it, and would put an approved member back on trial for the whole guild.
        if t then return false end
        local days = state.trialDays or 14
        state.trials[d.m] = { start = e.t, review = e.t + days * Ledger.DAY, sponsor = d.sponsor, st = "running",
            ext = {}, by = e.a }
        logLine(state, e, nil, "started a trial for {m}")
    elseif d.op == "extend" then
        if not t or t.st ~= "running" or not d.days or not d.why then return false end
        t.review = t.review + d.days * Ledger.DAY
        t.ext[#t.ext + 1] = { days = d.days, why = d.why, by = e.a, at = e.t }
        logLine(state, e, nil, "extended the trial of {m}: " .. d.why)
    elseif d.op == "approve" then
        if not t or t.st ~= "running" then return false end
        t.st, t.endBy, t.endAt = "approved", e.a, e.t
        logLine(state, e, nil, "approved the trial of {m}")
    elseif d.op == "decline" then
        if not t or t.st ~= "running" or not d.why then return false end
        t.st, t.why, t.endBy, t.endAt = "declined", d.why, e.a, e.t
        logLine(state, e, nil, "declined the trial of {m}: " .. d.why)
    elseif d.op == "keep" then
        if not t or t.st ~= "declined" then return false end
        t.st = "kept"
        logLine(state, e, nil, "kept {m} on as a member")
    else
        return false
    end
    return true
end

-- Officers set the guild's recruiting status, which every member reads on the Overview.
APPLY["recruit.set"] = function(state, e)
    if not Ledger._allowed(state, "recruit", e.a) then return false end
    local d = e.d
    state.recruiting = { on = d.on or false, open = d.open or false, needs = d.needs, nights = d.nights,
        pub = d.pub or false, at = e.t, by = e.a }
    logLine(state, e, nil, d.on and "updated recruiting" or "turned recruiting off")
    return true
end

-- Any member recommends someone for the guild, and an officer invites or declines them.
APPLY["rec"] = function(state, e, isOfficer)
    local d = e.d
    local r = state.recs[d.id]
    if d.op == "add" then
        if r or not d.name or not d.name:find("%S+%s+%S+") then return false end
        state.recs[d.id] = { name = d.name, class = d.class, spec = d.spec, lvl = d.lvl, raid = d.raid, pvp = d.pvp,
            craft = d.craft, p1 = d.p1, p2 = d.p2, by = e.a, at = e.t, st = "waiting" }
        logLine(state, e, nil, "recommended " .. d.name)
    elseif d.op == "invite" or d.op == "decline" then
        if not r or r.st ~= "waiting" or not isOfficer(e.a) then return false end
        r.st = d.op == "invite" and "invited" or "declined"
        r.officer = e.a
        logLine(state, e, nil, (d.op == "invite" and "invited " or "declined ") .. r.name)
    else
        return false
    end
    return true
end

-- Whoever runs a night benches a member for that night or takes the bench back, pulls a reserve in or out, and
-- names the night's loot master and raid leader from the team's leader and officers, and its disenchanter from the
-- team's members (Parker, 2026-12-10).
local NIGHT_OPS = { bench = true, unbench = true, pull = true, unpull = true, lm = true, rl = true, de = true,
    unde = true }
APPLY["night.set"] = function(state, e, isOfficer)
    local d = e.d
    local teamId, at = eventInfo(state, d.ev)
    if not at or not NIGHT_OPS[d.op] or not mayRun(state, d.ev, e.a, isOfficer) then return false end
    local n = state.nightSet[d.ev] or { bench = {}, pull = {} }
    state.nightSet[d.ev] = n
    if d.op == "bench" or d.op == "unbench" then
        n.bench[d.m] = d.op == "bench" or nil
        logLine(state, e, teamId, d.op == "bench" and "benched {m} for the night" or "removed {m} from the bench")
    elseif d.op == "pull" or d.op == "unpull" then
        local team = teamId and state.teams[teamId]
        if d.op == "pull" and not (team and team.members[d.m] == "reserve") then return false end
        n.pull[d.m] = d.op == "pull" or nil
        logLine(state, e, teamId, d.op == "pull" and "pulled {m} in from the reserves"
            or "sent {m} back to the reserves")
    elseif d.op == "de" then
        local team = teamId and state.teams[teamId]
        if team and not team.members[d.m] then return false end
        n.de = d.m
        logLine(state, e, teamId, "made {m} disenchanter")
    elseif d.op == "unde" then
        -- False, not nil, so a night with nobody disenchanting does not fall back to the team's disenchanter.
        n.de = false
        logLine(state, e, teamId, "cleared the disenchanter")
    else
        local team = teamId and state.teams[teamId]
        local seated = d.op == "lm" and team and team.members[d.m] == "active"
        if teamId and not seated and not runsTeam(state, teamId, d.m) then return false end
        n[d.op] = d.m
        logLine(state, e, teamId, d.op == "rl" and "made {m} raid leader" or "made {m} loot master")
    end
    return true
end

-- A member who isn't on a night's team asks to fill in, and whoever runs the night gives a spot or declines. The
-- asker can take the request back while it waits.
APPLY["fill"] = function(state, e, isOfficer)
    local d = e.d
    local teamId, at = eventInfo(state, d.ev)
    if not at or not teamId then return false end
    local team = state.teams[teamId]
    state.fills[d.ev] = state.fills[d.ev] or {}
    local f = state.fills[d.ev][d.m]
    if d.op == "ask" then
        if d.m ~= e.a or (team and team.members[d.m]) or (f and f.st ~= "cancel") then return false end
        state.fills[d.ev][d.m] = { st = "asked", note = d.note, at = e.t }
        logLine(state, e, teamId, "asked to fill in on {team}")
    elseif d.op == "cancel" then
        if d.m ~= e.a or not f or f.st ~= "asked" then return false end
        f.st = "cancel"
    elseif d.op == "give" or d.op == "decline" then
        if not f or f.st == "cancel" then return false end
        local may = mayRun(state, d.ev, e.a, isOfficer) or Ledger._allowed(state, "fills", e.a, teamId)
        if not may then return false end
        f.st = d.op == "give" and "given" or "declined"
        f.by = e.a
        logLine(state, e, teamId, d.op == "give" and "gave {m} a fill-in spot" or "declined the fill-in request of {m}")
    else
        return false
    end
    return true
end

-- Officers tie a character to its main, or untie it with no main. A main is never itself an alt, and a character
-- that is some other character's main can't become an alt, so links are always one step deep.
APPLY["alt.set"] = function(state, e, isOfficer)
    local d = e.d
    if not isOfficer(e.a) then return false end
    if d.main then
        if d.main == d.m or state.alts[d.main] then return false end
        for _, main in pairs(state.alts) do
            if main == d.m then return false end
        end
        state.alts[d.m] = d.main
        logLine(state, e, nil, "linked {m} as an alt of {main}")
    else
        if not state.alts[d.m] then return false end
        state.alts[d.m] = nil
        logLine(state, e, nil, "unlinked the alt {m}")
    end
    return true
end

-- An officer deleting someone else's shared note removes it for everyone and leaves a line in the guild log.
APPLY["note.del"] = function(state, e, isOfficer)
    if not isOfficer(e.a) or state.notesDeleted[e.d.id] then return false end
    state.notesDeleted[e.d.id] = true
    logLine(state, e, nil, "deleted the note " .. (e.d.title or "Note") .. " by {owner}")
    return true
end

APPLY["dr.paid"] = function(state, e)
    local g = state.deathroll[e.d.id]
    if not g then return false end
    local i = 0
    for _, to in tostring(g.owe or ""):gmatch("([^,>]+)>([^,:]+):%d+") do
        i = i + 1
        if i == e.d.i then
            if to ~= e.a or g.paid[i] then return false end
            g.paid[i] = true
            return true
        end
    end
    return false
end

-- Officers name the guild's bank character, whose bags, bank and gold the Bank page shows.
APPLY["bank.char"] = function(state, e, isOfficer)
    if not isOfficer(e.a) then return false end
    state.bankChar = e.d.m
    logLine(state, e, nil, e.d.m and "named {m} the bank character" or "cleared the bank character")
    return true
end

-- Items reads a request's items, written "id:count" and joined by commas, into a list.
function Ledger._bankItems(text)
    local out = {}
    for id, n in tostring(text or ""):gmatch("(%d+):(%d+)") do
        id, n = tonumber(id), tonumber(n)
        if id > 0 and n > 0 and n <= 1000 and #out < 12 then out[#out + 1] = { id = id, n = n } end
    end
    return out
end

-- A bank request waits for an officer, who approves or declines it, though never their own. An approved request
-- is filled from the vault, and the requester can cancel while it still waits.
APPLY["bank.req"] = function(state, e)
    local d = e.d
    local items = Ledger._bankItems(d.items)
    if state.bankReqs[d.id] or #items == 0 then return false end
    state.bankCount = state.bankCount + 1
    state.bankReqs[d.id] = { id = d.id, n = 200 + state.bankCount, items = items, note = d.note, by = e.a, at = e.t,
        status = "waiting" }
    logLine(state, e, nil, "asked the guild bank for items")
    return true
end

local BANK_STEPS = {
    approve = { from = "waiting", to = "approved", officer = true, text = "approved a bank request" },
    decline = { from = "waiting", to = "declined", officer = true, text = "declined a bank request" },
    cancel = { from = "waiting", to = "cancelled", requester = true, text = "cancelled a bank request" },
    fill = { from = "approved", to = "filled", officer = true, text = "filled a bank request" },
}

APPLY["bank.step"] = function(state, e, isOfficer)
    local r = state.bankReqs[e.d.id]
    local step = BANK_STEPS[e.d.op]
    if not r or not step or r.status ~= step.from then return false end
    if step.requester and r.by ~= e.a then return false end
    if step.officer and (not isOfficer(e.a) or (e.d.op ~= "fill" and r.by == e.a)) then return false end
    r.status = step.to
    r.changed, r.officer = e.t, step.officer and e.a or r.officer
    r.why = e.d.why or r.why
    logLine(state, e, nil, step.text)
    return true
end

-- Officers choose the guild's loot rule and the quality worth recording, and a team's leadership can give the
-- team its own rule and +1 switch, which "guild" hands back to the guild's.
-- A team's plans for raid bosses live in the Scratchpad (Data/Scratchpad.lua). The team's leader and team officers
-- edit them, and so does whoever the Permissions table's Edit strategy row allows (officers and the team's leader by
-- default). Parker, 2026-12-12.
function Ledger._mayEditStrategy(state, teamId, key)
    if not teamId or not state.teams[teamId] then return false end
    return runsTeam(state, teamId, key) or Ledger._allowed(state, "strategy", key, teamId)
end

APPLY["loot.rule"] = function(state, e)
    local d = e.d
    local target
    if d.team then
        local team = state.teams[d.team]
        if not team or not runsTeam(state, d.team, e.a) then return false end
        team.lootRule = team.lootRule or {}
        target = team.lootRule
    else
        if not Ledger._allowed(state, "lootrule", e.a) then return false end
        target = state.lootRule
        if d.quality then target.quality = d.quality end
    end
    -- "guild" hands a team's choice back to the guild, and the guild's own rule can never be unset.
    if d.rule == "guild" and d.team then
        target.rule = nil
    elseif Ledger.LOOT_RULES[d.rule] then
        target.rule = d.rule
    end
    if d.plusOne == "guild" and d.team then
        target.plusOne = nil
    elseif d.plusOne == "on" or d.plusOne == "off" then
        target.plusOne = d.plusOne
    end
    logLine(state, e, d.team, d.team and "changed the loot rule of {team} to {rule}"
        or "changed the guild loot rule to {rule}")
    return true
end

-- RuleFor gives the rule and +1 switch in force for a team, falling back to the guild's for whatever the team has
-- not chosen, with whether each came from the team.
-- DKP adds up, for every night played under the DKP rule, the guild's amount for each boss killed for everyone in
-- the raid, plus the points for each member's attendance mark, less the price of every item they won under it.
-- Nothing is stored: the totals come from the log every time, like attendance.
function Ledger._dkp(state)
    local cfg = setmetatable(state.dkp or {}, { __index = Ledger.DKP_DEFAULTS })
    local total = {}
    local function add(key, n)
        if n ~= 0 then total[key] = (total[key] or 0) + n end
    end
    for evId, run in pairs(state.runs) do
        local teamId = eventInfo(state, evId)
        if Ledger._ruleFor(state, teamId) == "dkp" then
            local kills = 0
            for _ in pairs(run.kills or {}) do kills = kills + 1 end
            for key, m in pairs(Ledger._marks(state, evId) or {}) do
                if m.mark == "present" or m.mark == "late" then add(key, kills * cfg.dkpKill) end
                if m.mark == "present" then add(key, cfg.dkpPresent)
                elseif m.mark == "late" then add(key, cfg.dkpLate)
                elseif m.mark == "absent" then add(key, m.excused and cfg.dkpExcused or cfg.dkpAbsent) end
            end
        end
    end
    for _, item in pairs(state.loot) do
        if item.cost then add(item.to, -item.cost) end
    end
    return total
end

function Ledger._ruleFor(state, teamId)
    local guild = state.lootRule
    local own = teamId and state.teams[teamId] and state.teams[teamId].lootRule or {}
    return own.rule or guild.rule, (own.plusOne or guild.plusOne) == "on", own.rule ~= nil, own.plusOne ~= nil
end

-- PlusCounts gives each member's +1 count on a night: one for every main spec win recorded on it.
function Ledger._plusCounts(state, evId)
    local out = {}
    for _, item in pairs(state.loot) do
        if item.ev == evId and item.how == "won" and item.spec == "ms" then out[item.to] = (out[item.to] or 0) + 1 end
    end
    return out
end

-- Replay builds the state from a list of clean entries, sorting the list in place. rankOf(key) gives a member's
-- rank index or nil, and a member counts as an officer at or above the officer rank the state holds at that
-- point, which is the second rank until the Guild Master sets another. Replay also returns the set of entries
-- that took effect, kept apart from the entries themselves so nothing extra lands in the saved file.
Ledger.DEFAULT_OFFICER_RANK = 1

function Ledger._replay(entries, rankOf)
    table.sort(entries, Ledger._before)
    local state, took = newState(), {}
    -- Ranks are judged as they stood when each entry was written (decision D2). The Guild Master's copy writes
    -- rank entries as it sees ranks change, and replay keeps that history in state.ranks. An entry is judged by
    -- the rank its author held then. The roster's rank today stands in only where the history has nothing newer
    -- to say: for a member it never recorded, and for a change made since its last record, such as a promotion
    -- the Guild Master has yet to see. A member who has left keeps the rank the history last gave them.
    local lastRecord, firstRank = {}, {}
    for _, e in ipairs(entries) do
        if e.k == "rank" and not e.prov and type(e.d.r) == "table" then
            for key, r in pairs(e.d.r) do
                lastRecord[key] = e
                if firstRank[key] == nil then firstRank[key] = r end
            end
        end
    end
    local current
    local function rankAt(key)
        local held, live = state.ranks[key], rankOf(key)
        if held == nil then
            if live ~= nil then return live end
            return firstRank[key]
        end
        local later = current and lastRecord[key] and Ledger._before(current, lastRecord[key])
        if later or live == nil then return held end
        return math.min(held, live)
    end
    local function isOfficer(key)
        local rank = rankAt(key)
        return rank ~= nil and rank <= (state.officerRank or Ledger.DEFAULT_OFFICER_RANK)
    end
    -- The Permissions table needs both to answer who may act, so the state keeps them for the replay's length.
    state.isOfficer, state.rankOf = isOfficer, rankAt
    for _, e in ipairs(entries) do
        current = e
        local fn = APPLY[e.k]
        -- A relayed copy that has not yet come from its author counts only for what members do for themselves
        -- (decision D1), so a client that makes up an officer's entry changes nothing with it.
        if fn and not (e.prov and not Ledger._relayable(e)) then
            local ok, applied = pcall(fn, state, e, isOfficer, rankAt)
            if ok and applied then took[e] = true end
        end
    end
    current = nil
    return state, took
end

-- The kinds a member writes for themselves. A relayed copy of one of these is trusted before its author confirms
-- it, as long as it is about its own author; every other kind needs the author's own copy.
local RELAYABLE = { answer = true, ["away.set"] = true, ["away.remove"] = true, ["role.set"] = true,
    reserve = true, link = true, ["bank.req"] = true, ["craft.add"] = true, ["dr.game"] = true, ["dr.paid"] = true,
    ["run.start"] = true, ["run.seen"] = true, ["run.kill"] = true, ["run.done"] = true, fill = true }

function Ledger._relayable(e)
    return RELAYABLE[e.k] == true and (e.d.m == nil or e.d.m == e.a)
end

-- Blocked lists the ids of relayed entries that wait for their author's own copy, newest first and at most
-- MAX_BLOCKED, so a summary can ask the authors to send them.
function Ledger._blocked(entries)
    local list = {}
    for _, e in pairs(entries) do
        if e.prov and not e.x and not Ledger._relayable(e) then list[#list + 1] = e end
    end
    table.sort(list, function(x, y) return Ledger._before(y, x) end)
    local ids = {}
    for i = 1, math.min(#list, Ledger.MAX_BLOCKED) do ids[i] = Ledger._id(list[i]) end
    return ids
end

-- RankChanges gives the roster's ranks that differ from what the ledger last recorded, in lists of at most
-- RANKS_PER_ENTRY, for the Guild Master's copy to write. members maps keys to rank indexes.
function Ledger._rankChanges(recorded, members)
    local keys = {}
    for key, rank in pairs(members) do
        if recorded[key] ~= rank then keys[#keys + 1] = key end
    end
    table.sort(keys)
    local out, chunk, n = {}, nil, 0
    for _, key in ipairs(keys) do
        if not chunk or n >= Ledger.RANKS_PER_ENTRY then
            chunk, n = {}, 0
            out[#out + 1] = chunk
        end
        chunk[key] = members[key]
        n = n + 1
    end
    return out
end

------------------------------------------------------------------------------------------------------------
-- Raid nights
------------------------------------------------------------------------------------------------------------

-- DayPlans gives the weekly schedules that fill a day, each with the time before which its nights count (nil for
-- all of them). The schedule set last by the end of the day fills it whole, so a schedule set today still gives
-- tonight's night. The one in force as the day began keeps the nights that had already started before it was
-- first changed that day. A schedule set before any day it would fill gives no earlier nights. Parker, 2026-12-12.
local function dayPlans(team, days)
    local plans = team.plans
    if not plans then return { { team.nights } } end
    local dayStart, dayEnd = days * Ledger.DAY, (days + 1) * Ledger.DAY
    local before, last, firstChange
    for _, p in ipairs(plans) do
        if p.from < dayStart then
            before = p
        elseif p.from < dayEnd then
            last = p
            firstChange = firstChange or p.from
        end
    end
    local out = {}
    if last then out[#out + 1] = { last.nights } end
    if before then out[#out + 1] = { before.nights, firstChange } end
    return out
end

-- Nights lists a team's nights from day fromDays for the given number of days, each with its id and start in
-- ledger seconds. A cancelled night is listed with cancelled = true, and a moved one at its new start. A night
-- only fills days from when its weekly schedule was set, though one already started keeps its place.
function Ledger._nights(state, teamId, fromDays, count)
    local team, out = state.teams[teamId], {}
    if not team or not team.nights then return out end
    for days = fromDays, fromDays + count - 1 do
        local wd, seen = Ledger._weekday(days), {}
        local list = {}
        for _, plan in ipairs(dayPlans(team, days)) do
            for _, n in ipairs(plan[1] or {}) do
                if n.wd == wd and (not plan[2] or days * Ledger.DAY + n.start * 60 < plan[2]) then
                    list[#list + 1] = n
                end
            end
        end
        -- A night that was started stays, whichever schedule gave it.
        for _, plan in ipairs(team.plans or {}) do
            for _, n in ipairs(plan.nights) do
                if n.wd == wd and state.runs[Ledger._nightId(teamId, days, n.start)] then list[#list + 1] = n end
            end
        end
        for _, n in ipairs(list) do
            local id = Ledger._nightId(teamId, days, n.start)
            local change = state.nights[id]
            if not seen[id] and not (change and change.del) then
                seen[id] = true
                -- A blank raid on a changed night means any raid.
                local raid = n.raid
                if change and change.raid then raid = change.raid ~= "" and change.raid or nil end
                out[#out + 1] = {
                    id = id, team = teamId, at = change and change.to or days * Ledger.DAY + n.start * 60,
                    len = change and change.len or n.len, raid = raid,
                    cancelled = change and change.cancel or nil, night = true,
                }
            end
        end
    end
    table.sort(out, function(x, y) return x.at < y.at end)
    return out
end

-- AnswerFor gives a member's answer for an event, falling back to what they start as: Going for a team night
-- or team event when they are an Active member, nothing otherwise. An Absent answer with a later end date
-- covers the member's nights up to that date.
-- Marks gives every member's mark on a recorded night. Expected members are the team's for a raid night, or those
-- going or late for a guild event, and anyone seen in the raid counts too. A member first seen within the grace
-- period is Present and later Late, a benched member is Bench, and anyone else Absent, excused only when their
-- absence was posted and approved. Corrections win over all of it. A night nobody started has no marks.
function Ledger._marks(state, evId)
    local run = state.runs[evId]
    if not run then return nil end
    local teamId, at, ev = eventInfo(state, evId)
    local team = teamId and state.teams[teamId]
    local keys = {}
    if team then
        for key in pairs(team.members) do keys[key] = true end
    end
    local night = state.nightSet[evId]
    local evObj = { id = evId, team = teamId, at = at, night = ev == nil }
    if not team then
        -- Those on Standby for a full event were not expected.
        for key, a in pairs(state.answers[evId] or {}) do
            if (a.ans == "going" and Ledger._answerFor(state, evObj, key) == "going") or a.ans == "late" then
                keys[key] = true
            end
        end
    end
    for key in pairs(run.seen) do keys[key] = true end
    for key, f in pairs(state.fills[evId] or {}) do
        if f.st == "given" then keys[key] = true end
    end
    local out = {}
    for key in pairs(keys) do
        local seen = run.seen[key]
        local mark, excused
        if seen then
            mark = seen <= Ledger.LATE_GRACE and "present" or "late"
        elseif (team and team.members[key] == "bench") or (night and night.bench[key]) then
            mark = "bench"
        elseif team and team.members[key] == "reserve" and not (night and night.pull[key]) then
            -- A reserve nobody pulled in wasn't expected, so the night leaves them out.
            mark = nil
        else
            mark = "absent"
            local ans, _, src = Ledger._answerFor(state, evObj, key)
            local review = Ledger._reviewFor(state, evId, key, src)
            excused = (ans == "absent" or ans == "late") and review and review.ok or false
        end
        local fixed = state.marks[evId] and state.marks[evId][key]
        if fixed then
            mark = fixed
            if fixed ~= "absent" then excused = nil end
        end
        if mark then out[key] = { mark = mark, excused = excused or nil } end
    end
    return out
end

-- Attendance scores a member over every recorded night they were expected, or only one team's nights. Present,
-- Late and Bench count as attended, an excused absence is left out, and any other absence counts as missed.
function Ledger._attendance(state, key, teamId)
    local attended, counted = 0, 0
    for evId in pairs(state.runs) do
        local evTeam = eventInfo(state, evId)
        if not teamId or evTeam == teamId then
            local m = (Ledger._marks(state, evId) or {})[key]
            if m and not (m.mark == "absent" and m.excused) then
                counted = counted + 1
                if m.mark ~= "absent" then attended = attended + 1 end
            end
        end
    end
    return attended, counted
end

-- AwayCovers says whether a time off entry covers a day: inside its dates and, for a repeat, on one of its
-- weekdays in a week the repeat runs.
function Ledger._awayCovers(a, days)
    local fromDays, toDays = math.floor(a.from / Ledger.DAY), math.floor(a.to / Ledger.DAY)
    if days < fromDays or days > toDays then return false end
    if not a.days then return true end
    local wd, hit = Ledger._weekday(days), false
    for _, d in ipairs(a.days) do
        if d == wd then hit = true end
    end
    if not hit then return false end
    return (a.every or 1) == 1 or math.floor((days - fromDays) / 7) % 2 == 0
end

-- ReviewFor gives the review of a member's absence on a night: the night's own, or else the one given to the
-- absence that covers it, so approving an absence through a date excuses every night up to that date.
function Ledger._reviewFor(state, evId, key, src)
    local own = state.reviews[evId] and state.reviews[evId][key]
    if own then return own end
    return src and state.reviews[src] and state.reviews[src][key] or nil
end

-- The third value names the event whose answer covers this one, when the answer was given for an earlier night.
function Ledger._answerFor(state, ev, key)
    local own = state.answers[ev.id] and state.answers[ev.id][key]
    local night = state.nightSet[ev.id]
    -- A bench for the night holds over everything but the member's own Absent or Late.
    if night and night.bench[key] and not (own and (own.ans == "absent" or own.ans == "late")) then
        return "bench", own
    end
    if own then
        -- An event with a limit on its spots keeps the first to answer Going or Late, and holds the rest on
        -- Standby in the order they answered. A spot that opens goes to the next in line with nothing to write.
        local cap = own.ans == "going" and state.events[ev.id] and state.events[ev.id].cap
        if cap then
            local ahead = 0
            for other, a in pairs(state.answers[ev.id]) do
                if other ~= key and (a.ans == "going" or a.ans == "late") then
                    local first = a.ans == "late" or a.at < own.at or (a.at == own.at and (a.seq < own.seq
                        or (a.seq == own.seq and other < key)))
                    if first then ahead = ahead + 1 end
                end
            end
            if ahead >= cap then return "reserve", own end
        end
        return own.ans, own
    end
    if night and night.pull[key] then return "going", nil end
    local fill = state.fills[ev.id] and state.fills[ev.id][key]
    if fill and fill.st == "given" then return "going", nil end
    if ev.team then
        for evId, byMember in pairs(state.answers) do
            local a = byMember[key]
            if a and a.ans == "absent" and a.thru and a.thru >= ev.at and evId ~= ev.id then
                local _, at = eventInfo(state, evId)
                if at and at <= ev.at then return "absent", a, evId end
            end
        end
        -- Time off is an absence from every team night it covers, read here so that nights added or moved later
        -- follow it, and taking the time off away takes the absences with it. Time off set after a night began
        -- says nothing about that night.
        local days = math.floor(ev.at / Ledger.DAY)
        for _, a in pairs(state.away[key] or {}) do
            if (a.set or 0) <= ev.at and Ledger._awayCovers(a, days) then
                return "absent", { ans = "absent", why = (not a.officers and a.note) or "Away", away = a.id,
                    at = a.set, by = key }, nil
            end
        end
        local team = state.teams[ev.team]
        if team and team.members[key] == "active" then return "going", nil end
        if team and team.members[key] then return team.members[key], nil end
    end
    return nil, nil
end

------------------------------------------------------------------------------------------------------------
-- Summaries for sync
------------------------------------------------------------------------------------------------------------

-- A summary maps each author to the highest sequence held and how many entries are held from them, which shows
-- both entries missing at the end and gaps in the middle.
-- Entries numbered by the bot are counted under the author's key with "@d" added, so they never look like a gap
-- in the numbers the author's own copy hands out.
local function sumKey(e)
    if e.s >= Ledger.BOT_SEQ then return e.a .. "@d" end
    return e.a
end
Ledger._sumKey = sumKey

-- The third number is a check over the entries' numbers and stamps, which does not depend on their order. Two
-- copies with the same three numbers for an author hold the same entries from them. The fourth is the lowest
-- number held. upTo, when given, maps each
-- author to a number, and only entries numbered up to it are counted.
local function mix(h, e)
    return (h + (e.s % 65521) * 40503 + (e.t % 65521) * 251 + e.s) % 4294967296
end

function Ledger._summary(entries, upTo)
    local sum = {}
    for _, e in pairs(entries) do
        local k = sumKey(e)
        if not upTo or (upTo[k] and e.s <= upTo[k]) then
            local s = sum[k]
            if not s then
                s = { 0, 0, 0, e.s }
                sum[k] = s
            end
            if e.s > s[1] then s[1] = e.s end
            if e.s < s[4] then s[4] = e.s end
            s[2] = s[2] + 1
            s[3] = mix(s[3], e)
        end
    end
    return sum
end

function Ledger._cleanSummary(sum)
    local clean, count = {}, 0
    if type(sum) ~= "table" then return clean end
    for a, s in pairs(sum) do
        if count >= Ledger.MAX_SUMMARY then break end
        if isKey(a) and type(s) == "table" and int(s[1], 0) and int(s[2], 0) then
            clean[a] = { s[1], s[2], int(s[3], 0), int(s[4], 0) }
            count = count + 1
        end
    end
    return clean
end

-- Behind says whether a summary from another copy shows it holds entries this one lacks: for some author it has
-- a later number or more entries than the summary of this copy's own entries, mine.
function Ledger._behind(mine, theirs)
    for k, s in pairs(theirs) do
        local own = mine[k]
        if not own or s[1] > own[1] or s[2] > own[2] then return true end
    end
    return false
end

-- Differs lists the authors for whom another copy's summary shows entries this copy lacks that the counts alone do
-- not show: the check numbers differ and the other copy's entries are not simply the first of this copy's.
function Ledger._differs(entries, theirs)
    local mine = Ledger._summary(entries)
    local upTo = {}
    for k, s in pairs(theirs) do
        local own = mine[k]
        if s[3] and own and not (s[1] == own[1] and s[2] == own[2] and s[3] == own[3]) then upTo[k] = s[1] end
    end
    local out = {}
    if not next(upTo) then return out end
    local first = Ledger._summary(entries, upTo)
    for k in pairs(upTo) do
        local head, s = first[k], theirs[k]
        if not (head and head[2] == s[2] and head[3] == s[3]) then out[#out + 1] = k end
    end
    table.sort(out)
    return out
end

-- Missing lists the ids of entries held here that a summary shows the other copy lacks. For each author the other
-- copy is in one of four places. It holds the same entries, and gets nothing. It holds the first of this copy's
-- entries and no others, and gets the later ones. It holds more than this copy and its numbers start no later, and
-- gets nothing, because this copy is the one to ask. Or it differs in some other way, as a copy does that started
-- again after losing its saved file, and gets every entry from that author, since the summary cannot say which.
-- A summary from an older release has no check number, and is read by its count alone as it was then.
function Ledger._missing(entries, sum)
    local mine = Ledger._summary(entries)
    local upTo = {}
    for k, theirs in pairs(sum) do
        if theirs[3] and mine[k] then upTo[k] = theirs[1] end
    end
    local first = next(upTo) and Ledger._summary(entries, upTo) or {}
    local want = {}   -- author to "all", "later" or false
    for k, own in pairs(mine) do
        local theirs = sum[k]
        if not theirs then
            want[k] = "all"
        elseif not theirs[3] then
            want[k] = (theirs[2] < theirs[1] and own[2] > theirs[2]) and "all" or "later"
        elseif theirs[1] == own[1] and theirs[2] == own[2] and theirs[3] == own[3] then
            want[k] = false
        else
            local head = first[k]
            if head and head[2] == theirs[2] and head[3] == theirs[3] then
                want[k] = "later"
            elseif theirs[1] >= own[1] and theirs[2] > own[2] and not (theirs[4] and theirs[4] > own[1]) then
                want[k] = false
            else
                want[k] = "all"
            end
        end
    end
    local out = {}
    for id, e in pairs(entries) do
        local k = sumKey(e)
        local w = want[k]
        if w == "all" or (w == "later" and e.s > sum[k][1]) then out[#out + 1] = id end
    end
    table.sort(out, function(x, y) return Ledger._before(entries[x], entries[y]) end)
    return out
end

------------------------------------------------------------------------------------------------------------
-- The live ledger
------------------------------------------------------------------------------------------------------------

local state, firePending, recleaned
local heardIds = {}           -- entries heard on the guild channel since the waiting answer began
local answerTimer, answerFor  -- the answer to summaries that is waiting to go out

local function store()
    local guild = ns:GuildData()
    if not guild then return nil end
    guild.ledger = guild.ledger or { entries = {}, seq = 0 }
    return guild.ledger
end

-- A member's rank comes from the saved roster, and a member who left has none. It is read straight from the saved
-- members, because a replay asks for a rank at every entry and Roster:Get builds a whole record each time.
local function rankOf(key)
    local guild = key and ns:GuildData()
    local member = guild and guild.members and guild.members[key]
    if not member or member.left or type(member.rankIndex) ~= "number" then return nil end
    return member.rankIndex
end

-- RanksNow gives a rankOf that reads one fetch of the guild's members, for the length of a replay.
local function ranksNow()
    local guild = ns:GuildData()
    local members = guild and guild.members or {}
    return function(key)
        local member = key and members[key]
        if not member or member.left or type(member.rankIndex) ~= "number" then return nil end
        return member.rankIndex
    end
end

-- An officer is the Guild Master or a member whose rank is at or above the guild's officer rank.
function Ledger:IsOfficerKey(key)
    local rank = rankOf(key)
    return rank ~= nil and rank <= (self:State().officerRank or Ledger.DEFAULT_OFFICER_RANK)
end

local function fire()
    if firePending then return end
    firePending = true
    C_Timer.After(0.2, function()
        firePending = false
        ns:Fire("LEDGER_UPDATED")
    end)
end

function Ledger:Changed()
    state = nil
    fire()
end

function Ledger:State()
    if state then return state end
    local led = store()
    if not led then return newState() end
    if recleaned ~= led then
        -- Once per session, entries of kinds an older release of this copy could not read are read again.
        recleaned = led
        Ledger._reclean(led.entries)
    end
    local list = {}
    for _, e in pairs(led.entries) do list[#list + 1] = e end
    state = Ledger._replay(list, ranksNow())
    return state
end

-- Store takes one entry and keeps it when it is new, or confirms a provisional copy when the author sends it.
function Ledger:Store(entry, direct)
    local led = store()
    if not led then return false end
    local clean = Ledger._clean(entry)
    if not clean then return false end
    if clean.t > self:Now() + Ledger.MAX_FUTURE then return false end
    local id = Ledger._id(clean)
    local held = led.entries[id]
    if held then
        -- The author's own copy of an entry replaces a relayed one, whose content may have been altered.
        if held.prov and direct then
            led.entries[id] = clean
            self:Changed()
            return true
        end
        return false
    end
    if not direct then
        clean.prov = true
        -- A relayed entry that has to wait for its author makes this copy ask for it in a moment, in case the
        -- author or an officer who holds it is online.
        if not clean.x and not Ledger._relayable(clean) then self:AskAuthors() end
    end
    -- An entry of the player's own coming back, after a lost saved file or from another computer, moves the
    -- sequence past it so new entries never reuse its id.
    if clean.a == ns:PlayerKey() and clean.s > (led.seq or 0) and clean.s < Ledger.BOT_SEQ then led.seq = clean.s end
    led.entries[id] = clean
    self:Changed()
    return true
end

local function wire(e)
    return { a = e.a, s = e.s, t = e.t, k = e.k, d = e.d }
end

-- New entries are numbered from the server's clock rather than from one, so a copy that lost its saved file, or the
-- same character on a second computer, never hands out a number it used before: a reused number is an entry every
-- other copy already holds and so drops. Within a session the numbers still rise by one.
Ledger.SEQ_EPOCH = 1750000000

-- AddMany makes several entries from the player in one go: list holds { kind, data } pairs. They are tried against
-- one replay, the ones the player may make are kept and sent to the guild together, and the rest take no number.
-- It returns how many were kept and, by position, whether each was.
function Ledger:AddMany(list)
    local led = store()
    local me = ns:PlayerKey()
    local results = {}
    if not led or not me or type(list) ~= "table" or #list == 0 then return 0, results end
    local now = self:Now()
    local base = math.max(led.seq or 0, now - Ledger.SEQ_EPOCH)
    local made, at = {}, {}
    for i, item in ipairs(list) do
        results[i] = false
        local entry = Ledger._clean({ a = me, s = base + #made + 1, t = now, k = item[1], d = item[2] })
        if entry and not entry.x then
            made[#made + 1] = entry
            at[entry] = i
        end
    end
    if #made == 0 then return 0, results end
    local trial = {}
    for _, e in pairs(led.entries) do trial[#trial + 1] = e end
    for _, e in ipairs(made) do trial[#trial + 1] = e end
    local trialState, took = Ledger._replay(trial, ranksNow())
    local kept = {}
    for _, e in ipairs(made) do
        if took[e] then
            kept[#kept + 1] = e
            results[at[e]] = true
        end
    end
    if #kept == 0 then return 0, results end
    for n, e in ipairs(kept) do
        e.s = base + n
        led.entries[Ledger._id(e)] = e
    end
    led.seq = base + #kept
    if #kept == #made then
        -- Every entry took, so the replay that tried them is the new state and nothing is replayed again.
        state = trialState
        fire()
    else
        self:Changed()
    end
    local batch = {}
    for _, e in ipairs(kept) do
        batch[#batch + 1] = wire(e)
        if #batch >= Ledger.MAX_BATCH then
            ns.Comm:Send("LEDGER", { e = batch }, "GUILD", nil, "NORMAL")
            batch = {}
        end
    end
    if #batch > 0 then ns.Comm:Send("LEDGER", { e = batch }, "GUILD", nil, "NORMAL") end
    return #kept, results
end

-- Add makes a new entry from the player and sends it to the guild. It returns false when the change is not one
-- the player may make, so the UI can say so instead of sending it.
function Ledger:Add(kind, data)
    return self:AddMany({ { kind, data } }) == 1
end

-- An answer the bot numbered is vouched for by the bot, so it counts as confirmed when an officer passes it on
-- from the companion's inbox. From anyone else, or of any kind the bot never makes, it stays provisional.
function Ledger._botRelay(e, sender)
    return e.s >= Ledger.BOT_SEQ and (e.k == "answer" or e.k == "fill") and Ledger:IsOfficerKey(sender)
end

-- Vouched says whether an entry counts as confirmed when it comes from someone other than its author (decision D1,
-- narrowed on 2026-12-12). An officer by today's rank vouches for what officers, team leaders and members write, so
-- the entries of an officer who has left, or lost their saved file, still reach members who join later. Only the
-- Guild Master vouches for the kinds only a Guild Master writes, and for a kind this copy cannot read.
local GM_KINDS = { rank = true, ["guild.set"] = true, orole = true, ["page.set"] = true, ["perm.set"] = true }

function Ledger._vouched(e, senderRank, officerRank)
    if senderRank == nil then return false end
    if GM_KINDS[e.k] or not FIELDS[e.k] then return senderRank == 0 end
    return senderRank <= officerRank
end

-- Broadcast passes entries this copy took from elsewhere, such as Discord, on to the guild a batch at a time.
function Ledger:Broadcast(entries)
    local batch = {}
    for _, e in ipairs(entries) do
        batch[#batch + 1] = wire(e)
        if #batch >= Ledger.MAX_BATCH then
            ns.Comm:Send("LEDGER", { e = batch }, "GUILD", nil, "BULK")
            batch = {}
        end
    end
    if #batch > 0 then ns.Comm:Send("LEDGER", { e = batch }, "GUILD", nil, "BULK") end
end

local answering              -- the answer going out now: { ids, i, want, yieldUntil }
local vouchedAt = {}         -- entry id to when a confirmed copy of it was last heard on the channel
local vouchedCount = 0
local askedAbout = {}        -- author to the summary numbers this copy last asked about
local sentAt = {}            -- entry id to when this copy last sent it as a confirmed copy

local function onEntries(payload, sender)
    if type(payload.e) ~= "table" then return end
    local led = store()
    if not led then return end
    local rank = rankOf(sender)
    local officerRank = Ledger:State().officerRank or Ledger.DEFAULT_OFFICER_RANK
    local me = ns:PlayerKey()
    local confirmed = false
    for i = 1, math.min(#payload.e, Ledger.MAX_BATCH) do
        local e = payload.e[i]
        if type(e) == "table" and type(e.a) == "string" and type(e.s) == "number" and type(e.k) == "string" then
            local id = e.a .. "#" .. e.s
            heardIds[id] = true
            -- Another copy is sending what this one was about to. The copy whose name sorts first carries on and the
            -- other waits a while, so two answers do not go out in step.
            if answering and answering.want[id] and me and sender < me then
                answering.yieldUntil = GetTime() + Ledger.YIELD_MIN + math.random() * Ledger.YIELD_MIN
            end
            local direct = e.a == sender or Ledger._vouched(e, rank, officerRank)
            if direct then
                if not vouchedAt[id] then vouchedCount = vouchedCount + 1 end
                vouchedAt[id] = GetTime()
            end
            local held = led.entries[id]
            if Ledger:Store(e, direct) and held and held.prov then confirmed = true end
        end
    end
    if vouchedCount > 4000 then vouchedAt, vouchedCount = {}, 0 end
    -- A summary names at most MAX_BLOCKED waiting entries, so while confirmations keep arriving and more wait, this
    -- copy asks again.
    if confirmed and #Ledger._blocked(led.entries) > 0 then Ledger:AskAuthors() end
end

-- An answer goes out a batch at a time, the next once the last has left this client, and each batch holds only what
-- nobody else has sent on the channel in the meantime. Queued all at once, the answers of every copy online would
-- cross on the way out and each would send nearly everything.
local function answerStep()
    local a = answering
    local led = store()
    if not a then return end
    if not led then
        answering = nil
        return
    end
    local wait = (a.yieldUntil or 0) - GetTime()
    if wait > 0 then
        C_Timer.After(wait, function() if answering == a then answerStep() end end)
        return
    end
    local batch = {}
    while a.i <= #a.ids and #batch < Ledger.MAX_BATCH do
        local id = a.ids[a.i]
        a.i = a.i + 1
        local e = led.entries[id]
        if e and not heardIds[id] then
            heardIds[id] = true
            if not e.prov then sentAt[id] = GetTime() end
            batch[#batch + 1] = wire(e)
        end
    end
    if #batch == 0 then
        answering = nil
        return
    end
    local sent = ns.Comm:Send("LEDGER", { e = batch }, "GUILD", nil, "BULK", function(didSend)
        if answering ~= a then return end
        if not didSend then
            answering = nil
            return
        end
        C_Timer.After(Ledger.ANSWER_STEP, function() if answering == a then answerStep() end end)
    end)
    if not sent then answering = nil end
end

-- An answer to summaries waits a random moment so one copy answers for everyone. What an answer still under way had
-- left to send is carried over into the new one.
local function sendAnswer()
    answerTimer = nil
    local led = store()
    local sum = answerFor
    answerFor = nil
    if not led or not sum then return end
    local ids = Ledger._missing(led.entries, sum)
    local want = {}
    for _, id in ipairs(ids) do want[id] = true end
    if answering then
        for i = answering.i, #answering.ids do
            local id = answering.ids[i]
            if not want[id] and led.entries[id] and not heardIds[id] then
                want[id] = true
                ids[#ids + 1] = id
            end
        end
        table.sort(ids, function(x, y) return Ledger._before(led.entries[x], led.entries[y]) end)
    end
    answering = { ids = ids, i = 1, want = want }
    answerStep()
end

-- A summary also names relayed entries its copy holds that wait for their author. The author's copy sends its own
-- of those at once, which confirms them everywhere. An officer's copy that holds confirmed copies of the rest sends
-- those a few seconds later, unless somebody else has by then, since an officer vouches for them too.
local function sendBatches(list, prio)
    local batch = {}
    for _, e in ipairs(list) do
        batch[#batch + 1] = wire(e)
        if #batch >= Ledger.MAX_BATCH then
            ns.Comm:Send("LEDGER", { e = batch }, "GUILD", nil, prio)
            batch = {}
        end
    end
    if #batch > 0 then ns.Comm:Send("LEDGER", { e = batch }, "GUILD", nil, prio) end
end

local function sendOwn(blocked)
    local led = store()
    local me = ns:PlayerKey()
    if not led or not me or type(blocked) ~= "table" then return end
    local myRank = rankOf(me)
    local officerRank = Ledger:State().officerRank or Ledger.DEFAULT_OFFICER_RANK
    local own, others = {}, {}
    for i = 1, math.min(#blocked, Ledger.MAX_BLOCKED) do
        local id = blocked[i]
        local e = type(id) == "string" and led.entries[id]
        -- A copy this one sent moments ago was still on its way when the summary was made.
        if e and not e.prov and GetTime() - (sentAt[id] or -math.huge) > Ledger.RESEND_WAIT then
            if e.a == me then
                heardIds[id] = true
                sentAt[id] = GetTime()
                own[#own + 1] = e
            elseif Ledger._vouched(e, myRank, officerRank) then
                others[#others + 1] = id
            end
        end
    end
    sendBatches(own, "BULK")
    if #others == 0 then return end
    local asked = GetTime()
    C_Timer.After(Ledger.VOUCH_DELAY_MIN + math.random() * Ledger.VOUCH_DELAY_MIN, function()
        local now, list = store(), {}
        if not now then return end
        for _, id in ipairs(others) do
            local e = now.entries[id]
            if e and not e.prov and (vouchedAt[id] or 0) < asked then
                vouchedAt[id] = GetTime()
                sentAt[id] = GetTime()
                list[#list + 1] = e
            end
        end
        sendBatches(list, "BULK")
    end)
end

local function onSummary(payload, sender)
    local led = store()
    if not led then return end
    sendOwn(payload.pv)
    -- An author, or an officer who can vouch, who logs in while this copy holds relayed entries that wait gets this
    -- copy's summary, so they can send their copies of those entries.
    if type(sender) == "string" then
        local blocked = Ledger._blocked(led.entries)
        if #blocked > 0 then
            local rank = rankOf(sender)
            local officerRank = Ledger:State().officerRank or Ledger.DEFAULT_OFFICER_RANK
            for _, id in ipairs(blocked) do
                local e = led.entries[id]
                if e.a == sender or Ledger._vouched(e, rank, officerRank) then
                    Ledger:AskAuthors()
                    break
                end
            end
        end
    end
    local sum = Ledger._cleanSummary(payload.sum)
    -- A copy asks for what it lacks only when it logs in, so one that logged in while nobody holding the guild's
    -- entries was online would never catch up. A summary that shows the sender holds more makes it ask again.
    if Ledger._behind(Ledger._summary(led.entries), sum) then
        Ledger:CatchUp()
    else
        -- The same difference is asked about once, or two copies that can never agree on an author would ask each
        -- other for good.
        local fresh = false
        for _, k in ipairs(Ledger._differs(led.entries, sum)) do
            local mark = sum[k][1] .. ":" .. sum[k][2] .. ":" .. sum[k][3]
            if askedAbout[k] ~= mark then
                askedAbout[k] = mark
                fresh = true
            end
        end
        if fresh then Ledger:CatchUp(true) end
    end
    if #Ledger._missing(led.entries, sum) == 0 then return end
    -- Summaries that arrive while an answer waits are merged, keeping the lower count for each author, so one
    -- answer covers every copy that asked. A merged summary drops its check numbers, which no longer describe
    -- either copy.
    if answerFor then
        for a, s in pairs(sum) do
            local held = answerFor[a]
            if not held then
                answerFor[a] = s
            elseif s[1] ~= held[1] or s[2] ~= held[2] or s[3] ~= held[3] then
                answerFor[a] = { math.min(s[1], held[1]), math.min(s[2], held[2]) }
            end
        end
        for a in pairs(answerFor) do
            if not sum[a] then answerFor[a] = nil end
        end
    else
        -- Only what goes out on the channel after this summary counts as already sent, because an entry heard
        -- earlier in the session never reached the copy that is asking now.
        answerFor = sum
        heardIds = {}
    end
    if not answerTimer then
        answerTimer = true
        local delay = Ledger.ANSWER_DELAY_MIN + math.random() * (Ledger.ANSWER_DELAY_MAX - Ledger.ANSWER_DELAY_MIN)
        -- An officer's copy answers first, because what it sends counts as confirmed and needs no second round.
        local myRank = rankOf(ns:PlayerKey())
        if myRank == nil or myRank > (Ledger:State().officerRank or Ledger.DEFAULT_OFFICER_RANK) then
            delay = delay + Ledger.ANSWER_DELAY_MAX
        end
        C_Timer.After(delay, sendAnswer)
    end
end

-- AskAuthors sends this copy's summary, which names the relayed entries waiting for their authors, a few seconds
-- from now, once for any number of calls in between.
local askTimer
function Ledger:AskAuthors()
    if askTimer then return end
    askTimer = true
    C_Timer.After(Ledger.SUMMARY_DELAY_MIN + math.random() * Ledger.SUMMARY_DELAY_MIN, function()
        askTimer = nil
        Ledger:SendSummary()
    end)
end

-- CatchUp sends this copy's summary so the copies that hold more answer it, at most once a CATCHUP_WAIT, since
-- an entry this copy cannot take would otherwise have it ask on every summary it hears.
local lastCatchUp
function Ledger:CatchUp(now)
    local t = GetTime()
    if not now and lastCatchUp and t - lastCatchUp < Ledger.CATCHUP_WAIT then return end
    lastCatchUp = t
    self:AskAuthors()
end

-- Status counts what this copy holds, for /ghost status: every entry, the relayed ones that wait for their author
-- by author, and the ones of a kind only a newer release reads.
function Ledger:Status()
    local led = store()
    if not led then return nil end
    local out = { entries = 0, waiting = 0, unknown = 0, authors = {}, seq = led.seq or 0 }
    local by = {}
    for _, e in pairs(led.entries) do
        out.entries = out.entries + 1
        if e.x then
            out.unknown = out.unknown + 1
        elseif e.prov and not Ledger._relayable(e) then
            out.waiting = out.waiting + 1
            by[e.a] = (by[e.a] or 0) + 1
        end
    end
    for key, n in pairs(by) do out.authors[#out.authors + 1] = { key = key, n = n } end
    table.sort(out.authors, function(x, y)
        if x.n ~= y.n then return x.n > y.n end
        return x.key < y.key
    end)
    return out
end

-- SendSummary returns false when the guild is not known yet, so the summary at login can try again.
function Ledger:SendSummary()
    local led = store()
    if not led then return false end
    local blocked = Ledger._blocked(led.entries)
    local payload = { sum = Ledger._summary(led.entries), pv = #blocked > 0 and blocked or nil }
    ns.Comm:Send("LEDGER_SUM", payload, "GUILD", nil, "NORMAL")
    return true
end

------------------------------------------------------------------------------------------------------------
-- Reading the state for the UI
------------------------------------------------------------------------------------------------------------

-- Events lists everything on the calendar between two days, one-off events and team nights alike, in order.
function Ledger:Events(fromDays, count)
    local s = self:State()
    local out = {}
    local lo, hi = fromDays * Ledger.DAY, (fromDays + count) * Ledger.DAY
    for _, ev in pairs(s.events) do
        if ev.at >= lo and ev.at < hi then out[#out + 1] = ev end
    end
    for teamId in pairs(s.teams) do
        for _, night in ipairs(Ledger._nights(s, teamId, fromDays, count)) do out[#out + 1] = night end
    end
    table.sort(out, function(x, y) return x.at < y.at end)
    return out
end

-- RollsOf reads the rolls kept with an item, "key,spec,roll,count" joined by ";", in the order they ranked.
function Ledger._rollsOf(text)
    local out = {}
    for key, spec, roll, count in tostring(text or ""):gmatch("([^,;]+),(%a+),(%d+),(%d+)") do
        out[#out + 1] = { key = key, spec = spec, roll = tonumber(roll), count = tonumber(count) }
    end
    return out
end

-- NightSet gives a night's benches, pulled reserves and loot master, and Fills its fill-in requests by member.
function Ledger:NightSet(evId)
    return self:State().nightSet[evId] or { bench = {}, pull = {} }
end

function Ledger:Fills(evId)
    return self:State().fills[evId] or {}
end

function Ledger:Run(evId)
    return self:State().runs[evId]
end

-- Marks are worked out once per state, since the Roster asks for every member's score on each refresh.
local markCache = setmetatable({}, { __mode = "k" })

function Ledger:Marks(evId)
    local st = self:State()
    local held = markCache[st]
    if not held then
        held = {}
        markCache[st] = held
    end
    if held[evId] == nil then held[evId] = Ledger._marks(st, evId) or false end
    return held[evId] or nil
end

function Ledger:Attendance(key, teamId)
    local st = self:State()
    local attended, counted = 0, 0
    for evId in pairs(st.runs) do
        local evTeam = eventInfo(st, evId)
        if not teamId or evTeam == teamId then
            local m = (self:Marks(evId) or {})[key]
            if m and not (m.mark == "absent" and m.excused) then
                counted = counted + 1
                if m.mark ~= "absent" then attended = attended + 1 end
            end
        end
    end
    return attended, counted
end

-- Loot lists every recorded item, newest first.
function Ledger:Loot()
    local out = {}
    for _, item in pairs(self:State().loot) do out[#out + 1] = item end
    table.sort(out, function(x, y)
        if x.at ~= y.at then return x.at > y.at end
        return x.id > y.id
    end)
    return out
end

-- Crafts gives the craft requests newest first, and CraftPoints the confirmed crafts of each crafter.
function Ledger:Crafts()
    local out = {}
    for _, c in pairs(self:State().crafts) do out[#out + 1] = c end
    table.sort(out, function(x, y) return x.n > y.n end)
    return out
end

-- EventAt gives when an event or a team's night starts, or nil for an id it does not know.
-- FillTeams gives the teams a member was given a fill-in (PUG) spot on, for a night from since on.
function Ledger:FillTeams(key, since)
    local out = {}
    for evId, list in pairs(self:State().fills) do
        local f = list[key]
        if f and f.st == "given" then
            local teamId, at = eventInfo(self:State(), evId)
            if teamId and at and at >= since then out[teamId] = true end
        end
    end
    return out
end

function Ledger:EventAt(evId)
    local _, at = eventInfo(self:State(), evId)
    return at
end

function Ledger:BankRequests()
    local out = {}
    for _, r in pairs(self:State().bankReqs) do out[#out + 1] = r end
    table.sort(out, function(x, y) return x.n > y.n end)
    return out
end

function Ledger:DeathrollGames()
    local out = {}
    for _, g in pairs(self:State().deathroll) do out[#out + 1] = g end
    table.sort(out, function(x, y) return x.at > y.at end)
    return out
end

-- MainOf gives the main an officer tied a character to, and AltsOf the characters tied to a main.
function Ledger:MainOf(key)
    return self:State().alts[key]
end

function Ledger:AltsOf(main)
    local out = {}
    for alt, m in pairs(self:State().alts) do
        if m == main then out[#out + 1] = alt end
    end
    table.sort(out)
    return out
end

function Ledger:CraftPoints()
    local out = {}
    for _, c in pairs(self:State().crafts) do
        if c.status == "received" and c.crafter then out[c.crafter] = (out[c.crafter] or 0) + 1 end
    end
    return out
end

function Ledger:MayEditStrategy(teamId, key)
    return Ledger._mayEditStrategy(self:State(), teamId, key or ns:PlayerKey())
end

function Ledger:RuleFor(teamId)
    return Ledger._ruleFor(self:State(), teamId)
end

function Ledger:PlusCounts(evId)
    return Ledger._plusCounts(self:State(), evId)
end

function Ledger:MayRecordLoot(evId, key)
    key = key or ns:PlayerKey()
    if self:IsOfficerKey(key) then return true end
    if evId then return self:MayRun(evId, key) end
    return self:CanCreateEvents(key)
end

-- MayRun says whether the player may start and mark a night, and CanStart whether it may be started now.
function Ledger:MayRun(evId, key)
    local st = self:State()
    key = key or ns:PlayerKey()
    local teamId, _, ev = eventInfo(st, evId)
    if teamId and runsTeam(st, teamId, key) then return true end
    if ev and ev.by == key then return true end
    return self:IsOfficerKey(key)
end

function Ledger:CanStart(ev)
    local now = self:Now()
    return self:MayRun(ev.id) and not self:Run(ev.id) and not ev.cancelled and now >= ev.at - startWindow(self:State())
        and now < ev.at + (ev.len or 180) * 60
end

-- OfficerRoles lists the guild's officer roles in the order they were added, and RolesOf the ones a member holds.
function Ledger:OfficerRoles()
    local out = {}
    for _, r in pairs(self:State().oroles) do out[#out + 1] = r end
    table.sort(out, function(x, y) return x.n < y.n end)
    return out
end

function Ledger:RolesOf(key)
    local out = {}
    for _, r in ipairs(self:OfficerRoles()) do
        if r.holder == key then out[#out + 1] = r end
    end
    return out
end

function Ledger:DKP() return Ledger._dkp(self:State()) end
-- Reserves gives a night's soft reserves by member, and Reservers the members who reserved one item, in order.
function Ledger:Reserves(evId) return self:State().reserves[evId] or {} end
function Ledger:Publisher() return self:State().publisher end
function Ledger:Reservers(evId, itemId)
    local out = {}
    for key, ids in pairs(self:Reserves(evId)) do
        for _, id in ipairs(ids) do
            if id == itemId then out[#out + 1] = key end
        end
    end
    table.sort(out)
    return out
end
function Ledger:DKPConfig() return setmetatable(self:State().dkp or {}, { __index = Ledger.DKP_DEFAULTS }) end
-- GuildUsesDKP is true when the guild's own loot system is DKP, which is when the Roster shows points.
function Ledger:GuildUsesDKP() return self:State().lootRule.rule == "dkp" end
function Ledger:ActAllowed(act, col) return Ledger._actAllowed(self:State(), act, col) end
function Ledger:Allowed(act, key, teamId) return Ledger._allowed(self:State(), act, key or ns:PlayerKey(), teamId) end
function Ledger:PageAllowed(page, col) return Ledger._pageAllowed(self:State(), page, col) end

-- PageColumns gives the columns that decide what a member sees: the officer roles they hold (an officer with none
-- sees every page), or what kind of member they are, plus team leader when they lead a team.
function Ledger._pageColumns(st, key, officer)
    if officer then
        local out = {}
        for id, r in pairs(st.oroles) do
            if r.holder == key then out[#out + 1] = id end
        end
        return out, #out == 0
    end
    local t = st.trials[key]
    local onTeam, leads = false, false
    for _, team in pairs(st.teams) do
        if team.leader == key then leads = true end
        if team.members[key] then onTeam = true end
    end
    local out = { (t and (t.st == "running" or t.st == "declined")) and "trial" or onTeam and "raider" or "member" }
    if leads then out[#out + 1] = "lead" end
    return out, false
end

-- MaySeePage says whether a member sees a page in their row of tabs. The Guild Master sees everything, and pages
-- outside the table are always shown.
function Ledger:MaySeePage(page, key)
    key = key or ns:PlayerKey()
    if not key or not PAGE_SET[page] or rankOf(key) == 0 then return true end
    local st = self:State()
    local cols, all = Ledger._pageColumns(st, key, self:IsOfficerKey(key))
    if all then return true end
    for _, c in ipairs(cols) do
        if Ledger._pageAllowed(st, page, c) then return true end
    end
    return false
end

-- The guild's own settings, with the defaults a guild starts with.
function Ledger:StartWindow() return startWindow(self:State()) end
function Ledger:InactiveDays() return self:State().inactiveDays or 30 end
function Ledger:MasterLootRemind() return self:State().mlRemind or 2 end

-- TeamLogOpen says who reads a team's audit log: its leadership, or the whole team. A team that never chose
-- follows the guild's default.
function Ledger:TeamLogOpen(team)
    return team and team.logOpen or self:State().teamLogs or "leaders"
end

function Ledger:AnswerFor(ev, key)
    return Ledger._answerFor(self:State(), ev, key or ns:PlayerKey())
end

function Ledger:TeamRole(teamId, key)
    return teamRole(self:State(), teamId, key or ns:PlayerKey())
end

function Ledger:RunsTeam(teamId, key)
    return runsTeam(self:State(), teamId, key or ns:PlayerKey())
end

function Ledger:CanCreateEvents(key)
    key = key or ns:PlayerKey()
    return self:IsOfficerKey(key) or leadsAnyTeam(self:State(), key)
end

-- NewId makes an id for a new team, event or away entry from the player's sequence and the server time, which
-- no other copy can produce.
-- NewId makes an id for a new team, item or note: the time, a count of ids made this session and a random part,
-- so two made in one second, or by two players at once, differ.
local idCount = 0
function Ledger:NewId(prefix)
    idCount = idCount + 1
    return (prefix or "x") .. string.format("%x%x%03x", GetServerTime() % 0x1000000, idCount % 0x1000,
        math.random(0, 0xfff))
end

------------------------------------------------------------------------------------------------------------
-- Start-up
------------------------------------------------------------------------------------------------------------

function Ledger:OnInit()
    ns.Comm:Register("LEDGER", onEntries)
    ns.Comm:Register("LEDGER_SUM", onSummary)
    -- Only ranks and departures change what the ledger allows, so a roster update that moves neither (a zone,
    -- a level, a report) keeps the replayed state.
    local ranks = {}
    ns.RegisterCallback(self, "ROSTER_UPDATED", function()
        local g = ns:GuildData()
        local changed = false
        local seen = {}
        for key, m in pairs(g and g.members or {}) do
            local sig = (m.rankIndex or -1) .. (m.left and "x" or "")
            seen[key] = true
            if ranks[key] ~= sig then
                ranks[key] = sig
                changed = true
            end
        end
        for key in pairs(ranks) do
            if not seen[key] then
                ranks[key] = nil
                changed = true
            end
        end
        if changed then
            self:Changed()
            self:RecordRanks()
        end
    end)
end

-- RecordRanks has the Guild Master's copy write the ranks that changed since the ledger last recorded them, a
-- few seconds after the roster settles, so every copy can judge old entries by the ranks of their day.
local rankTimer
function Ledger:RecordRanks()
    if rankTimer then return end
    rankTimer = true
    C_Timer.After(5, function()
        rankTimer = nil
        local me = ns:PlayerKey()
        if not me or rankOf(me) ~= 0 then return end
        local g = ns:GuildData()
        local members = {}
        for key, m in pairs(g and g.members or {}) do
            if not m.left and type(m.rankIndex) == "number" then members[key] = m.rankIndex end
        end
        local list = {}
        for _, chunk in ipairs(Ledger._rankChanges(self:State().ranks, members)) do
            list[#list + 1] = { "rank", { r = chunk } }
        end
        self:AddMany(list)
    end)
end

-- The guild's name can reach the client after login, and until it does there is no ledger to summarise, so the
-- summary at login tries again a few times rather than being lost.
function Ledger:OnLogin()
    local tries = 0
    local function send()
        tries = tries + 1
        if not Ledger:SendSummary() and tries < Ledger.SUMMARY_TRIES then
            C_Timer.After(Ledger.SUMMARY_DELAY_MIN, send)
        end
    end
    C_Timer.After(math.random(Ledger.SUMMARY_DELAY_MIN, Ledger.SUMMARY_DELAY_MAX), send)
end

Ledger._newState = newState
Ledger._apply = APPLY
