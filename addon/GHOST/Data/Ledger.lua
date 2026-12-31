local ADDON, ns = ...

local Ledger = ns:NewModule("Ledger")

Ledger.DAY = 86400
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
Ledger.PUSH_WAIT = 30
Ledger.MAX_AWAY_DAYS = 92
Ledger.RANKS_PER_ENTRY = 25
Ledger.MAX_BLOCKED = 60

local ANSWERS = { going = true, late = true, absent = true, notgoing = true, clear = true }
local STANDINGS = { active = true, reserve = true, bench = true }
local ROLES = { tank = true, healer = true, melee = true, ranged = true, damage = true }
local DPS_KIND = { WARRIOR = "melee", ROGUE = "melee", PALADIN = "melee", HUNTER = "ranged", MAGE = "ranged",
    WARLOCK = "ranged", PRIEST = "ranged" }

Ledger.CLASS_SPECS = {
    WARRIOR = { "Arms", "Fury", "Protection" }, PALADIN = { "Holy", "Protection", "Retribution" },
    HUNTER = { "Beast Mastery", "Marksmanship", "Survival" }, ROGUE = { "Assassination", "Combat", "Subtlety" },
    PRIEST = { "Discipline", "Holy", "Shadow" }, SHAMAN = { "Elemental", "Enhancement", "Restoration" },
    MAGE = { "Arcane", "Fire", "Frost" }, WARLOCK = { "Affliction", "Demonology", "Destruction" },
    DRUID = { "Balance", "Feral", "Restoration" },
}
local SPEC_NAMES = {}
for _, specs in pairs(Ledger.CLASS_SPECS) do
    for _, spec in ipairs(specs) do SPEC_NAMES[spec] = true end
end
Ledger.DETECTED = "detected"

local SPEC_ROLE = { Protection = "tank", Holy = "healer", Discipline = "healer", Restoration = "healer",
    Balance = "ranged", Elemental = "ranged", Shadow = "ranged", Enhancement = "melee", Retribution = "melee" }

function Ledger.SpecRole(class, spec)
    if not SPEC_NAMES[spec or ""] or spec == "Feral" then return nil end
    return SPEC_ROLE[spec] or DPS_KIND[class or ""]
end

function Ledger.IsSpec(spec)
    return SPEC_NAMES[spec or ""] == true
end

function Ledger._role(role, class)
    if role == "damage" then return DPS_KIND[class or ""] or "damage" end
    return role
end
local MARKS = { present = true, late = true, absent = true, bench = true, out = true }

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

function Ledger._weekday(days)
    return (days + 4) % 7 + 1
end

function Ledger._dayKey(days)
    local y, m, d = Ledger._civil(days)
    return string.format("%04d-%02d-%02d", y, m, d)
end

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

Ledger.ZONES = {
    { "server", "Server time", nil, nil, "Server" },
    { "pst", "US Pacific", -8, "us", "PT" }, { "mst", "US Mountain", -7, "us", "MT" },
    { "cst", "US Central", -6, "us", "CT" }, { "est", "US Eastern", -5, "us", "ET" }, { "utc", "UTC", 0, nil, "UTC" },
    { "uk", "UK and Ireland", 0, "eu", "UK" }, { "cet", "Central Europe", 1, "eu", "CET" },
    { "eet", "Eastern Europe", 2, "eu", "EET" }, { "aest", "Australia East", 10, "au", "AET" },
}
local ZONE = {}
for _, z in ipairs(Ledger.ZONES) do ZONE[z[1]] = z end
Ledger.US_ZONES = { { "hst", "Hawaii", -10 }, { "akst", "Alaska", -9, "us" }, { "pst", "Pacific", -8, "us" },
    { "mst", "Mountain", -7, "us" }, { "cst", "Central", -6, "us" }, { "est", "Eastern", -5, "us" } }
local SERVER_ZONES = { [1] = { "pst", "mst", "cst", "est", "aest" }, [3] = { "cet", "uk", "eet" } }

local function nthSunday(y, m, n)
    local first = Ledger._days(y, m, 1)
    return first + (8 - Ledger._weekday(first)) % 7 + (n - 1) * 7
end
local function lastSunday(y, m)
    local nextFirst = m == 12 and Ledger._days(y + 1, 1, 1) or Ledger._days(y, m + 1, 1)
    local last = nextFirst - 1
    return last - (Ledger._weekday(last) - 1)
end

function Ledger._zoneTime(utc, id)
    local z = type(id) == "table" and id or ZONE[id or "server"]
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

function Ledger:ZoneTag()
    local z = ZONE[self:State().tz or "server"] or ZONE.server
    return z[5]
end

local serverZone
function Ledger:ServerZone()
    if serverZone ~= nil then return serverZone or nil end
    local now = GetServerTime()
    local shift = self:Now() - now
    local region = ns.GameEvents and ns.GameEvents:Region() or 1
    serverZone = false
    for _, id in ipairs(SERVER_ZONES[region] or {}) do
        if not serverZone and Ledger._zoneTime(now, id) - now == shift then serverZone = id end
    end
    return serverZone or nil
end

function Ledger:ToUTC(at)
    self:Now()
    local utc, zone = at - offset, self:ServerZone()
    if not zone then return utc end
    for _ = 1, 2 do utc = at - (Ledger._zoneTime(utc, zone) - utc) end
    return utc
end

function Ledger:ZoneTimes(at)
    local utc = self:ToUTC(at)
    local out = {}
    for _, z in ipairs(Ledger.US_ZONES) do out[#out + 1] = { name = z[2], at = Ledger._zoneTime(utc, z) } end
    return out, utc
end

function Ledger:GuildTime(at)
    local tz = self:State().tz
    return tz and Ledger._zoneTime(self:ToUTC(at), tz) or at
end

function Ledger:FromGuildTime(t)
    self:Now()
    if not self:State().tz then return t end
    local at = t
    for _ = 1, 3 do at = at + (t - self:GuildTime(at)) end
    return at
end

function Ledger:GuildDay(at)
    return math.floor(self:GuildTime(at) / Ledger.DAY)
end

function Ledger:GuildEvents(fromDays, count)
    if not self:State().tz then return self:Events(fromDays, count) end
    local out = {}
    for _, ev in ipairs(self:Events(fromDays - 1, count + 2)) do
        local d = self:GuildDay(ev.at)
        if d >= fromDays and d < fromDays + count then out[#out + 1] = ev end
    end
    return out
end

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

function Ledger._id(entry)
    return entry.a .. "#" .. entry.s
end

function Ledger._before(x, y)
    if x.t ~= y.t then return x.t < y.t end
    if x.a ~= y.a then return x.a < y.a end
    return x.s < y.s
end

function Ledger._nightId(teamId, days, start)
    return teamId .. "@" .. Ledger._dayKey(days) .. "@" .. start
end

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

local FIELDS = {
    ["team.create"] = { id = { str, 24, req = true }, name = { str, 32, req = true }, size = { int, 5, 40, req = true },
        leader = { "key", req = true } },
    ["team.set"] = { id = { str, 24, req = true }, name = { str, 32 }, size = { int, 5, 40 }, nights = { "nights" },
        note = { str, 200 }, banner = { str, 16 }, tanks = { int, 0, 10 }, healers = { int, 0, 15 },
        damage = { int, 0, 40 }, melee = { int, 0, 40 },
        ranged = { int, 0, 40 }, minGear = { int, 0, 400 }, classes = { str, 100 }, buffs = { str, 4 },
        logOpen = { str, 8 }, srMax = { int, 1, 3 }, drole = { str, 20 }, lm = { str, 64 }, de = { str, 64 } },
    ["reserve"] = { ev = { str, 64, req = true }, items = { str, 40 } },
    ["hardres"] = { team = { str, 24, req = true }, item = { int, 1, req = true }, to = { "key" },
        off = { "bool" }, note = { str, 60 } },
    ["team.delete"] = { id = { str, 24, req = true } },
    ["team.lead"] = { id = { str, 24, req = true }, to = { "key", req = true } },
    ["team.officer"] = { id = { str, 24, req = true }, m = { "key", req = true }, on = { "bool" } },
    ["team.colead"] = { id = { str, 24, req = true }, m = { "key", req = true }, on = { "bool" } },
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
    ["event.opt"] = { ev = { str, 64, req = true }, on = { "bool" } },
    ["event.delete"] = { id = { str, 24, req = true } },
    ["wcl.set"] = { ev = { str, 64, req = true }, url = { str, 160 } },
    ["answer"] = { ev = { str, 64, req = true }, m = { "key", req = true }, ans = { str, 8, req = true },
        why = { str, 120 }, eta = { int, 0, 1439 }, thru = { int, 0 } },
    ["review"] = { ev = { str, 64, req = true }, m = { "key", req = true }, ok = { "bool" } },
    ["away.set"] = { id = { str, 24, req = true }, from = { int, 0, req = true }, to = { int, 0, req = true },
        note = { str, 120 }, officers = { "bool" }, days = { "days" }, every = { int, 1, 2 }, post = { "bool" } },
    ["away.for"] = { m = { "key", req = true }, id = { str, 24, req = true }, from = { int, 0, req = true },
        to = { int, 0, req = true }, note = { str, 120 }, officers = { "bool" }, days = { "days" },
        every = { int, 1, 2 }, post = { "bool" } },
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
    ["spec.set"] = { m = { "key", req = true }, spec = { str, 16, req = true }, auto = { "bool" } },
    ["run.start"] = { ev = { str, 48, req = true }, late = { "bool" } },
    ["run.seen"] = { ev = { str, 48, req = true }, seen = { "seen", req = true } },
    ["run.kill"] = { ev = { str, 48, req = true }, boss = { str, 40, req = true } },
    ["run.done"] = { ev = { str, 48, req = true } },
    ["run.mark"] = { ev = { str, 48, req = true }, m = { "key", req = true }, mark = { str, 8, req = true } },
    ["loot.add"] = { id = { str, 24, req = true }, item = { int, 1, req = true }, to = { "key", req = true },
        ev = { str, 64 }, zone = { str, 40 }, boss = { str, 40 }, how = { str, 8 }, roll = { int, 0, 1000 },
        spec = { str, 8 }, n = { int, 0, 80 }, rolls = { str, 1200 }, cost = { int, 0, 100000 } },
    ["loot.edit"] = { id = { str, 24, req = true }, to = { "key", req = true }, why = { str, 120, req = true },
        how = { str, 8 } },
    ["loot.team"] = { id = { str, 24, req = true }, team = { str, 24 } },
    ["loot.rule"] = { team = { str, 24 }, rule = { str, 8 }, plusOne = { str, 8 }, quality = { int, 2, 5 } },
    ["craft.add"] = { id = { str, 24, req = true }, item = { int, -10000000, 10000000, req = true },
        name = { str, 64 }, prof = { str, 40 }, mats = { str, 8, req = true }, note = { str, 120 }, to = { "key" } },
    ["craft.step"] = { id = { str, 24, req = true }, op = { str, 8, req = true } },
    ["bank.char"] = { m = { "key" } },
    ["dr.game"] = { id = { str, 24, req = true }, n = { int, 0 }, kind = { str, 8, req = true }, norisk = { "bool" },
        players = { str, 400, req = true }, pot = { int, 0 }, owe = { str, 400 }, lb = { str, 64 } },
    ["dr.ok"] = { id = { str, 24, req = true } },
    ["pk.ok"] = { id = { str, 24, req = true } },
    ["dr.paid"] = { id = { str, 24, req = true }, i = { int, 1, 40, req = true } },
    ["dr.part"] = { id = { str, 24, req = true }, i = { int, 1, 40, req = true }, amt = { int, 1, req = true } },
    ["pk.game"] = { id = { str, 24, req = true }, n = { int, 0 }, variant = { str, 8, req = true },
        value = { int, 0 }, players = { str, 400, req = true }, hands = { int, 0 }, ranked = { int, 0, 1 },
        tb = { str, 64 } },
    ["pk.claim"] = { day = { int, 0, req = true } },
    ["pk.reset"] = { m = { "key", req = true } },
    ["games.set"] = { page = { int, 0, 1 }, deathroll = { int, 0, 1 }, poker = { int, 0, 1 }, ai = { int, 0, 1 },
        mines = { int, 0, 1 }, solitaire = { int, 0, 1 }, freecell = { int, 0, 1 }, words = { int, 0, 1 },
        crypt = { int, 0, 1 }, pinball = { int, 0, 1 },
        sudoku = { int, 0, 1 } },
    ["pages.set"] = { layers = { int, 0, 1 }, sims = { int, 0, 1 }, lfg = { int, 0, 1 } },
    ["note.del"] = { id = { str, 24, req = true }, title = { str, 40 }, owner = { "key" } },
    ["alt.set"] = { m = { "key", req = true }, main = { "key" } },
    ["inviter"] = { m = { "key", req = true }, by = { "key", req = true }, at = { int, 0, req = true } },
    ["member.join"] = { m = { "key", req = true }, at = { int, 0 } },
    ["member.left"] = { m = { "key", req = true }, at = { int, 0 }, rank = { str, 32 }, ri = { int, 0, 9 },
        by = { "key" } },
    ["mnote"] = { m = { "key", req = true }, text = { str, 200 } },
    ["onote"] = { m = { "key", req = true }, text = { str, 200 } },
    ["wish"] = { raid = { str, 24, req = true }, items = { str, 120 } },
    ["need"] = { list = { str, 400 }, note = { str, 120 } },
    ["seen"] = { zone = { str, 40, req = true }, item = { int, 1, req = true }, boss = { str, 40 } },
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
    ["bank.note"] = { id = { str, 24, req = true }, at = { int, 0 }, who = { str, 48 }, item = { int, 0 },
        n = { int, -1e12, 1e12 }, text = { str, 120 } },
    ["link"] = { code = { str, 8, req = true } },
    ["pub.set"] = { cid = { str, 32, req = true }, hook = { str, 20, req = true } },
    ["post.set"] = { ev = { str, 64, req = true }, msg = { str, 20, req = true }, hook = { str, 20, req = true } },
    ["disc.id"] = { m = { "key", req = true }, id = { str, 20, req = true } },
    ["invite.set"] = { url = { str, 120, req = true } },
    ["invite.pug"] = { url = { str, 120, req = true } },
    ["rank"] = { r = { "ranks", req = true } },
    ["pug"] = { op = { str, 8, req = true }, m = { "key", req = true }, ev = { str, 64 }, class = { str, 12 },
        role = { str, 8 }, note = { str, 200 }, spec = { str, 16 }, auto = { "bool" }, prof = { str, 120 } },
    ["void"] = { id = { str, 80, req = true }, why = { str, 120 } },
}

function Ledger._discordInvite(url)
    if type(url) ~= "string" then return false end
    local code = url:match("^https://discord%.gg/([%w%-]+)$") or url:match("^https://discord%.com/invite/([%w%-]+)$")
    return code ~= nil and #code >= 2 and #code <= 32
end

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
    return { a = a, s = s, t = t, k = k, d = clean, r = entry.r and true or nil }
end

Ledger.PRIVATE = { pug = { "note" }, trial = { "why" }, onote = { "text" },
    ["away.set"] = { "note", when = "officers" }, ["away.for"] = { "note", when = "officers" } }

function Ledger._redact(e)
    local fields = Ledger.PRIVATE[e.k]
    if not fields or type(e.d) ~= "table" then return e end
    if fields.when and not e.d[fields.when] then return e end
    local cut
    for _, f in ipairs(fields) do
        if e.d[f] ~= nil then cut = true end
    end
    if not cut then return e end
    local d = {}
    for k, v in pairs(e.d) do d[k] = v end
    for _, f in ipairs(fields) do d[f] = nil end
    return { a = e.a, s = e.s, t = e.t, k = e.k, d = d, r = true, prov = e.prov, seen = e.seen, v = e.v }
end

function Ledger._isPrivate(e)
    return Ledger._redact(e) ~= e
end

function Ledger._reclean(entries)
    local changed = false
    for id, e in pairs(entries) do
        if e.x and FIELDS[e.k] then
            local clean = Ledger._clean(e)
            if clean then
                clean.prov, clean.seen, clean.v = e.prov, e.seen, e.v
                entries[id] = clean
                changed = true
            end
        end
    end
    return changed
end

local function newState()
    return { teams = {}, events = {}, nights = {}, answers = {}, reviews = {}, away = {}, log = {}, roles = {},
        runs = {}, marks = {}, loot = {}, lootRule = { rule = "msos", plusOne = "off", quality = 4 },
        crafts = {}, craftCount = 0, bankReqs = {}, bankCount = 0, bankNotes = {},
        deathroll = {}, poker = {}, pokerClaims = {}, pokerReset = {}, gamesOff = {}, notesDeleted = {}, alts = {},
        pokerOk = {}, drOk = {}, pagesOn = {},
        nightSet = {}, fills = {}, recs = {}, recruiting = nil,
        trials = {}, oroles = {}, pageAccess = {}, perms = {}, links = {}, reserves = {},
        posts = {}, discIds = {}, ranks = {}, pugs = {}, inviters = {}, mnotes = {}, onotes = {}, wishes = {},
        hardres = {}, needs = {}, seen = {}, optional = {}, doubted = {}, moves = {},
        voided = {}, voidOf = {}, voidLines = {} }
end

local function leads(team, key)
    return key ~= nil and (team.leader == key or (team.coleads ~= nil and team.coleads[key] == true))
end

local function teamRole(state, teamId, key)
    local team = state.teams[teamId]
    if not team then return nil end
    if leads(team, key) then return "leader" end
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
        if leads(team, key) or team.officers[key] then return true end
    end
    return false
end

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

local function logLine(state, entry, teamId, text)
    state.log[#state.log + 1] = { t = entry.t, a = entry.a, k = entry.k, team = teamId, text = text, d = entry.d,
        src = entry }
end

local APPLY = {}

local GM_KINDS = { rank = true, ["guild.set"] = true, orole = true, ["page.set"] = true, ["perm.set"] = true }

Ledger.UNVOIDABLE = { ["pk.game"] = true, ["dr.game"] = true, ["pk.ok"] = true, ["dr.ok"] = true,
    ["pk.claim"] = true, ["dr.paid"] = true, ["dr.part"] = true, rank = true,
    void = true }

function Ledger._voidable(e)
    return type(e) == "table" and not e.x and FIELDS[e.k] ~= nil and not Ledger.UNVOIDABLE[e.k]
end

Ledger.VOID_TEXT = {
    ["loot.add"] = { "recorded loot for {to}", "loot award to {to}" },
    ["loot.edit"] = { "changed a loot award", "loot award change" },
    ["loot.team"] = { "moved a loot award", "loot award move" },
    ["run.mark"] = { "marked the attendance of {m}", "attendance mark for {m}" },
    ["run.seen"] = { "recorded attendance", "attendance record" },
    ["run.start"] = { "started a night", "night start" },
    ["run.kill"] = { "recorded a kill of {boss}", "kill of {boss}" },
    ["run.done"] = { "ended a night", "night end" },
    ["team.create"] = { "created a team", "new team" },
    ["team.delete"] = { "deleted a team", "team delete" },
    ["team.member"] = { "changed the place of {m} on a team", "team change for {m}" },
    ["event.create"] = { "created an event", "new event" },
    ["event.delete"] = { "deleted an event", "event delete" },
    ["event.cancel"] = { "cancelled an event", "event cancel" },
    ["night.change"] = { "changed a raid night", "raid night change" },
    answer = { "answered for {m}", "signup answer for {m}" },
    ["away.for"] = { "set time off for {m}", "time off for {m}" },
    ["alt.set"] = { "linked {m} as an alt", "alt link of {m}" },
    trial = { "changed the trial of {m}", "trial change for {m}" },
    mnote = { "wrote a note on {m}", "note on {m}" },
    onote = { "wrote an officer note on {m}", "officer note on {m}" },
}

function Ledger._voidWords(k)
    local words = Ledger.VOID_TEXT[k]
    if words then return words[1], words[2] end
    return "made a change", "change"
end

APPLY["void"] = function(state, e, isOfficer, rankAt)
    local id = e.d.id
    local target = state.byId and state.byId[id]
    if not Ledger._voidable(target) or state.voided[id] then return false end
    if GM_KINDS[target.k] then
        if rankAt(e.a) ~= 0 then return false end
    elseif not isOfficer(e.a) then
        return false
    end
    state.voided[id] = e
    local line = state.voidLines[id]
    if line then line.voided, line.why = e.a, e.d.why end
    local d = {}
    for f, v in pairs(target.d or {}) do d[f] = v end
    d.author = target.a
    local _, noun = Ledger._voidWords(target.k)
    state.log[#state.log + 1] = { t = e.t, a = e.a, k = "void", team = line and line.team, d = d, src = e,
        text = "voided {author}'s " .. noun .. (e.d.why and (": " .. e.d.why) or "") }
    return true
end

local function moveSpan(team, m, t, st)
    team.spans = team.spans or {}
    local list = team.spans[m] or {}
    team.spans[m] = list
    local last = list[#list]
    if last and not last.to then last.to = t end
    if st then list[#list + 1] = { from = t, st = st } end
end

function Ledger._standingAt(team, key, at)
    local list = team and team.spans and team.spans[key]
    if not list then return nil end
    for i = #list, 1, -1 do
        local s = list[i]
        if s.from <= at and (not s.to or at < s.to) then return s.st end
    end
    return nil
end

APPLY["rank"] = function(state, e, isOfficer, rankOf)
    local mine = rankOf(e.a)
    if mine == 0 then
        for key, r in pairs(e.d.r) do state.ranks[key] = r end
        return true
    end
    if mine == nil or not isOfficer(e.a) then return false end
    local any = false
    for key, r in pairs(e.d.r) do
        local was, held = rankOf(key), state.ranks[key]
        if was ~= nil and was > mine and r >= was and (held == nil or r >= held) then
            state.ranks[key] = r
            any = true
        end
    end
    return any
end

APPLY["team.create"] = function(state, e, isOfficer)
    local d = e.d
    if not isOfficer(e.a) or state.teams[d.id] then return false end
    state.teams[d.id] = {
        id = d.id, name = d.name, size = d.size, leader = d.leader, officers = {},
        members = { [d.leader] = "active" }, applied = {}, nights = {}, created = e.t, by = e.a,
        spans = { [d.leader] = { { from = e.t, st = "active" } } },
    }
    logLine(state, e, d.id, "created the team {team}")
    return true
end

APPLY["team.set"] = function(state, e)
    local d, team = e.d, state.teams[e.d.id]
    if not team or not runsTeam(state, d.id, e.a) then return false end
    if d.drole and d.drole ~= "none" and not Ledger._snowflake(d.drole) then return false end
    if (d.name or d.size) and not leads(team, e.a) then return false end
    for _, field in ipairs({ "lm", "de" }) do
        if d[field] and d[field] ~= "none" and team.members[d[field]] ~= "active" then return false end
    end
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
    if team.classes == "all" then team.classes = nil end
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
    if not team or team.leader ~= e.a or not team.officers[e.d.to] then return false end
    team.officers[e.d.to] = nil
    team.officers[e.a] = true
    team.coleads = team.coleads or {}
    team.coleads[e.d.to] = nil
    team.coleads[e.a] = true
    team.leader = e.d.to
    logLine(state, e, e.d.id, "passed the lead of {team} to {to}")
    return true
end

APPLY["team.officer"] = function(state, e)
    local team, m = state.teams[e.d.id], e.d.m
    if not team or not leads(team, e.a) or not team.members[m] or m == team.leader then return false end
    if not e.d.on and m ~= e.a and leads(team, m) and team.leader ~= e.a then return false end
    team.officers[m] = e.d.on or nil
    if not e.d.on and team.coleads then team.coleads[m] = nil end
    logLine(state, e, e.d.id, e.d.on and "made {m} an officer of {team}" or "removed {m} as an officer of {team}")
    return true
end

APPLY["team.colead"] = function(state, e)
    local team, m = state.teams[e.d.id], e.d.m
    if not team or not leads(team, e.a) or not team.members[m] or m == team.leader then return false end
    if not e.d.on and m ~= e.a and team.leader ~= e.a then return false end
    team.coleads = team.coleads or {}
    team.coleads[m] = e.d.on or nil
    if e.d.on then team.officers[m] = true end
    logLine(state, e, e.d.id, e.d.on and "made {m} a co-leader of {team}" or "removed {m} as a co-leader of {team}")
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
        if not runsTeam(state, d.id, e.a) or team.members[m] then return false end
        team.members[m] = STANDINGS[d.status] and d.status or "active"
        team.applied[m] = nil
        moveSpan(team, m, e.t, team.members[m])
        logLine(state, e, d.id, "added {m} to {team}")
    elseif op == "decline" then
        if not runsTeam(state, d.id, e.a) or not team.applied[m] then return false end
        team.applied[m] = nil
        logLine(state, e, d.id, "declined the application of {m} to {team}")
    elseif op == "remove" then
        if not team.members[m] or m == team.leader then return false end
        if m ~= e.a and not (leads(team, e.a) or (team.officers[e.a] and not team.officers[m])) then
            return false
        end
        if m ~= e.a and team.coleads and team.coleads[m] and team.leader ~= e.a then return false end
        team.members[m], team.officers[m] = nil, nil
        if team.coleads then team.coleads[m] = nil end
        moveSpan(team, m, e.t, nil)
        logLine(state, e, d.id, m == e.a and "left {team}" or "removed {m} from {team}")
    elseif op == "status" then
        if not runsTeam(state, d.id, e.a) or not team.members[m] or not STANDINGS[d.status] then return false end
        team.members[m] = d.status
        moveSpan(team, m, e.t, d.status)
        logLine(state, e, d.id, "set {m} to " .. d.status .. " on {team}")
    else
        return false
    end
    return true
end

APPLY["night.change"] = function(state, e)
    local teamId = e.d.id:match("^(.-)@")
    if not teamId then return false end
    if not (teamRole(state, teamId, e.a) == "officer" or Ledger._allowed(state, "movenights", e.a, teamId)) then
        return false
    end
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

APPLY["event.delete"] = function(state, e, isOfficer)
    local ev = state.events[e.d.id]
    if not ev or not mayEditEvent(state, ev, e.a, isOfficer) then return false end
    state.events[e.d.id] = nil
    logLine(state, e, ev.team, "deleted the event " .. (ev.name or ""))
    return true
end

APPLY["event.opt"] = function(state, e, isOfficer)
    local d = e.d
    local teamId, at, ev = eventInfo(state, d.ev)
    if not at or (ev and ev.cancelled) then return false end
    local may = (ev and mayEditEvent(state, ev, e.a, isOfficer)) or (teamId and runsTeam(state, teamId, e.a))
        or isOfficer(e.a) or Ledger._allowed(state, "fixatt", e.a, teamId)
    if not may then return false end
    state.optional = state.optional or {}
    state.optional[d.ev] = d.on or nil
    local what = ev and ("the event " .. (ev.name or "")) or "a night of {team}"
    logLine(state, e, teamId, d.on and ("made " .. what .. " optional") or ("made " .. what .. " count again"))
    return true
end

APPLY["answer"] = function(state, e, isOfficer)
    local d = e.d
    if not ANSWERS[d.ans] then return false end
    local teamId, at, ev = eventInfo(state, d.ev)
    if not at then return false end
    local staff = isOfficer(e.a) or (teamId and runsTeam(state, teamId, e.a)) or (ev and ev.by == e.a)
    if d.m ~= e.a and not staff then return false end
    if d.m == e.a and not staff and e.t >= at then return false end
    state.answers[d.ev] = state.answers[d.ev] or {}
    local prev = state.answers[d.ev][d.m]
    local keep = prev and prev.by ~= d.m and d.m == e.a and prev.ans == d.ans
    if d.ans == "clear" then
        state.answers[d.ev][d.m] = nil
    else
        state.answers[d.ev][d.m] = { ans = d.ans, why = d.why, eta = d.eta, thru = d.thru, by = e.a, at = e.t,
            seq = e.s }
    end
    if state.reviews[d.ev] and not keep then state.reviews[d.ev][d.m] = nil end
    local text = d.ans == "absent" and "posted an absence" or (d.ans == "late" and "posted a late arrival" or nil)
    if d.m ~= e.a then
        text = d.ans == "clear" and "removed the answer of {m}" or (d.ans == "absent" and "marked {m} absent")
            or ("set {m} to " .. d.ans)
    end
    logLine(state, e, teamId, text)
    return true
end

APPLY["review"] = function(state, e, isOfficer)
    local d = e.d
    local teamId = eventInfo(state, d.ev)
    if not (isOfficer(e.a) or (teamId and runsTeam(state, teamId, e.a))) then return false end
    local _, at = eventInfo(state, d.ev)
    if not at then return false end
    local ans = Ledger._answerFor(state, { id = d.ev, team = teamId, at = at }, d.m)
    if ans ~= "absent" and ans ~= "late" then return false end
    state.reviews[d.ev] = state.reviews[d.ev] or {}
    state.reviews[d.ev][d.m] = { ok = d.ok or false, by = e.a, at = e.t }
    logLine(state, e, teamId, d.ok and "approved the excuse of {m}" or "declined the excuse of {m}")
    return true
end

local function setAway(state, e, m)
    local d = e.d
    if d.to < d.from or (d.to - d.from) > Ledger.MAX_AWAY_DAYS * Ledger.DAY then return false end
    state.away[m] = state.away[m] or {}
    state.away[m][d.id] = { id = d.id, from = d.from, to = d.to, note = d.note, officers = d.officers,
        days = d.days, every = d.every, post = d.post, set = e.t, by = m ~= e.a and e.a or nil }
    return true
end

APPLY["away.set"] = function(state, e)
    return setAway(state, e, e.a)
end

APPLY["away.for"] = function(state, e, isOfficer)
    if e.d.m ~= e.a and not isOfficer(e.a) then return false end
    if not setAway(state, e, e.d.m) then return false end
    if e.d.m ~= e.a then logLine(state, e, nil, "set time off for {m}") end
    return true
end

APPLY["link"] = function(state, e)
    state.links[e.a] = e.d.code
    return true
end

function Ledger._companionId(value)
    return type(value) == "string" and #value >= 1 and #value <= 32 and value:match("^[%w_%-]+$") ~= nil
end

APPLY["pub.set"] = function(state, e, isOfficer)
    if not isOfficer(e.a) or not Ledger._companionId(e.d.cid) or not Ledger._snowflake(e.d.hook) then return false end
    state.publisher = { cid = e.d.cid, hook = e.d.hook, by = e.a, at = e.t }
    logLine(state, e, nil, "moved Discord posting to companion " .. e.d.cid)
    return true
end

APPLY["post.set"] = function(state, e, isOfficer)
    if not isOfficer(e.a) or not Ledger._snowflake(e.d.msg) or not Ledger._snowflake(e.d.hook) then return false end
    state.posts[e.d.ev] = { msg = e.d.msg, hook = e.d.hook }
    return true
end

local function inviteApply(field, what)
    return function(state, e, isOfficer)
        if not isOfficer(e.a) then return false end
        if e.d.url == "none" then
            state[field] = nil
        elseif Ledger._discordInvite(e.d.url) then
            state[field] = { url = e.d.url, at = e.t, by = e.a }
        else
            return false
        end
        logLine(state, e, nil, (state[field] and "set the " or "cleared the ") .. what)
        return true
    end
end

APPLY["invite.set"] = inviteApply("discordInvite", "Discord invite")
APPLY["invite.pug"] = inviteApply("pugInvite", "pug raid Discord invite")

APPLY["disc.id"] = function(state, e, isOfficer)
    if not isOfficer(e.a) or not Ledger._snowflake(e.d.id) and e.d.id ~= "none" then return false end
    state.discIds[e.d.m] = e.d.id ~= "none" and e.d.id or nil
    return true
end

APPLY["guild.set"] = function(state, e, _, rankOf)
    if rankOf(e.a) ~= 0 then return false end
    if e.d.officerRank then state.officerRank = e.d.officerRank end
    if e.d.tz and ZONE[e.d.tz] then state.tz = e.d.tz ~= "server" and e.d.tz or nil end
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
    { "bank", "Manage bank", "officer" },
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

function Ledger._allowed(state, act, key, teamId)
    local rankOf, isOfficer = state.rankOf, state.isOfficer
    if not rankOf or not key then return false end
    if rankOf(key) == 0 then return true end
    local cols, plainOfficer = Ledger._pageColumns(state, key, isOfficer(key))
    if plainOfficer then return Ledger._actAllowed(state, act, "officer") end
    for _, col in ipairs(cols) do
        local counts = col ~= "lead" or not teamId or (state.teams[teamId] and leads(state.teams[teamId], key))
        if counts and Ledger._actAllowed(state, act, col) then return true end
    end
    return false
end

function Ledger._pageAllowed(state, page, col)
    local v = state.pageAccess[page] and state.pageAccess[page][col]
    if v ~= nil then return v == 1 end
    return not (page == "bank" and col == "trial")
end

local function startWindow(state)
    return (state.startWindow or Ledger.START_WINDOW / 60) * 60
end

local function mayRun(state, evId, key, isOfficer)
    local teamId, _, ev = eventInfo(state, evId)
    if teamId and runsTeam(state, teamId, key) then return true end
    if ev and ev.by == key then return true end
    return isOfficer(key)
end

function Ledger._logUrl(text)
    if type(text) ~= "string" then return nil end
    local s = text:gsub("^%s+", ""):gsub("%s+$", "")
    if s == "" or s:find("[%s|\"'<>]") then return nil end
    if not s:lower():find("^https?://") then s = "https://" .. s end
    local host = s:match("^[Hh][Tt][Tt][Pp][Ss]?://([^/?#:]+)")
    if not host then return nil end
    host = host:lower()
    if host ~= "warcraftlogs.com" and not host:find("^[%w%-%.]+%.warcraftlogs%.com$") then return nil end
    if #s > 160 then return nil end
    return s
end

local function maySetLogs(state, evId, key, isOfficer)
    local _, at = eventInfo(state, evId)
    if not at then return false end
    if mayRun(state, evId, key, isOfficer) then return true end
    local n = state.nightSet[evId]
    return n ~= nil and n.rl == key
end

APPLY["wcl.set"] = function(state, e, isOfficer)
    local d = e.d
    if not maySetLogs(state, d.ev, e.a, isOfficer) then return false end
    local teamId, _, ev = eventInfo(state, d.ev)
    local what = ev and ("the event " .. (ev.name or "")) or "a night of {team}"
    state.wcl = state.wcl or {}
    if d.url == nil then
        if not state.wcl[d.ev] then return false end
        state.wcl[d.ev] = nil
        logLine(state, e, teamId, "removed the Warcraft Logs link of " .. what)
        return true
    end
    local url = Ledger._logUrl(d.url)
    if not url then return false end
    state.wcl[d.ev] = { url = url, by = e.a, t = e.t }
    logLine(state, e, teamId, "set the Warcraft Logs link of " .. what)
    return true
end

APPLY["run.start"] = function(state, e, isOfficer)
    local d = e.d
    local teamId, at, ev = eventInfo(state, d.ev)
    if not at or state.runs[d.ev] or not mayRun(state, d.ev, e.a, isOfficer) then return false end
    if e.t < at - startWindow(state) then return false end
    local change = state.nights[d.ev]
    if (ev and ev.cancelled) or (change and change.cancel) then return false end
    state.runs[d.ev] = { by = e.a, at = e.t, start = at, seen = {}, late = d.late or nil }
    logLine(state, e, teamId, "started the night for {team}")
    return true
end

APPLY["reserve"] = function(state, e)
    local d = e.d
    local teamId, at = eventInfo(state, d.ev)
    if not at or not teamId or state.runs[d.ev] or e.t >= at then return false end
    if Ledger._ruleFor(state, teamId) ~= "sr" then return false end
    local team = state.teams[teamId]
    if not team.members[e.a] then return false end
    local ids = {}
    local held = state.hardres[teamId]
    for id in (d.items or ""):gmatch("%d+") do
        ids[#ids + 1] = tonumber(id)
        if held and held[ids[#ids]] then return false end
    end
    if #ids > (team.srMax or 1) then return false end
    state.reserves[d.ev] = state.reserves[d.ev] or {}
    state.reserves[d.ev][e.a] = #ids > 0 and ids or nil
    return true
end

APPLY["hardres"] = function(state, e, isOfficer)
    local d = e.d
    if not state.teams[d.team] or not (isOfficer(e.a) or runsTeam(state, d.team, e.a)) then return false end
    state.hardres[d.team] = state.hardres[d.team] or {}
    if d.off then
        if not state.hardres[d.team][d.item] then return false end
        state.hardres[d.team][d.item] = nil
        logLine(state, e, d.team, "took a hard reserve off for {team}")
        return true
    end
    state.hardres[d.team][d.item] = { to = d.to, by = e.a, at = e.t, note = d.note }
    logLine(state, e, d.team, d.to and "hard reserved an item for {to} on {team}"
        or "hard reserved an item for the guild on {team}")
    for evId, byKey in pairs(state.reserves) do
        if eventInfo(state, evId) == d.team then
            for key, ids in pairs(byKey) do
                for i = #ids, 1, -1 do
                    if ids[i] == d.item then table.remove(ids, i) end
                end
                if #ids == 0 then byKey[key] = nil end
            end
        end
    end
    return true
end

APPLY["run.done"] = function(state, e, isOfficer)
    local run = state.runs[e.d.ev]
    if not run or run.done or not mayRun(state, e.d.ev, e.a, isOfficer) then return false end
    run.done = e.t
    logLine(state, e, (eventInfo(state, e.d.ev)), "confirmed attendance for {team}")
    return true
end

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
    for raw, minute in pairs(d.seen) do
        local key = ns:SameKey(raw)
        if not run.seen[key] or minute < run.seen[key] then run.seen[key] = minute end
    end
    return true
end

APPLY["run.mark"] = function(state, e, isOfficer)
    local d = e.d
    if not MARKS[d.mark] or not state.runs[d.ev] then return false end
    if not (mayRun(state, d.ev, e.a, isOfficer) or Ledger._allowed(state, "fixatt", e.a, (eventInfo(state, d.ev)))) then
        return false
    end
    state.marks[d.ev] = state.marks[d.ev] or {}
    state.marks[d.ev][d.m] = d.mark
    logLine(state, e, (eventInfo(state, d.ev)),
        d.mark == "out" and "removed {m} from the attendance" or ("marked {m} " .. d.mark))
    return true
end

local PUG_ROLES = { tank = true, healer = true, melee = true, ranged = true }
APPLY["pug"] = function(state, e, isOfficer)
    local d = e.d
    local m = ns:SameKey(d.m)
    local p = state.pugs[m]
    if d.op == "seen" then
        if not d.ev or not state.runs[d.ev] or not mayRun(state, d.ev, e.a, isOfficer) then return false end
        if p and p.runs[d.ev] then return false end
        p = p or { runs = {} }
        state.pugs[m] = p
        p.class = d.class or p.class
        p.runs[d.ev] = { role = PUG_ROLES[d.role or ""] and d.role or nil, by = e.a }
        return true
    elseif d.op == "role" then
        local run = p and d.ev and p.runs[d.ev]
        if not run or not PUG_ROLES[d.role or ""] then return false end
        if not (mayRun(state, d.ev, e.a, isOfficer) or isOfficer(e.a)) then return false end
        run.role = d.role
        logLine(state, e, (eventInfo(state, d.ev)), "set the role of {m} to " .. d.role)
        return true
    elseif d.op == "spec" then
        local clear = d.spec == Ledger.DETECTED and not d.auto
        if not p or not (SPEC_NAMES[d.spec or ""] or clear) then return false end
        if d.auto then
            if not (d.ev and p.runs[d.ev] and mayRun(state, d.ev, e.a, isOfficer)) then return false end
            p.auto = d.spec
            return true
        end
        if not (isOfficer(e.a) or (d.ev and p.runs[d.ev] and mayRun(state, d.ev, e.a, isOfficer))) then
            return false
        end
        if clear then
            if not p.spec then return false end
            p.spec = nil
            logLine(state, e, nil, "set the main spec of {m} back to detected")
            return true
        end
        p.spec = d.spec
        logLine(state, e, nil, "set the main spec of {m} to " .. d.spec)
        return true
    elseif d.op == "prof" then
        if not p or not d.prof or not (d.ev and p.runs[d.ev] and mayRun(state, d.ev, e.a, isOfficer)) then
            return false
        end
        p.prof = d.prof
        return true
    elseif d.op == "sign" then
        local teamId, at, ev = eventInfo(state, d.ev or "")
        if not at or (ev and ev.cancelled) or e.t > at + Ledger.DAY then return false end
        if not mayRun(state, d.ev, e.a, isOfficer) then return false end
        if d.class and not Ledger.CLASS_SPECS[d.class] then return false end
        if d.spec and not SPEC_NAMES[d.spec] then return false end
        local role = PUG_ROLES[d.role or ""] and d.role or nil
        p = p or { runs = {} }
        state.pugs[m] = p
        p.class = d.class or p.class
        if d.spec then p.spec = d.spec end
        p.signs = p.signs or {}
        local had = p.signs[d.ev]
        p.signs[d.ev] = { role = role, by = had and had.by or e.a, at = had and had.at or e.t }
        if not had then logLine(state, e, teamId, "signed up pug {m} for " .. ((ev and ev.name) or "a raid night")) end
        return true
    elseif d.op == "unsign" then
        if not (p and p.signs and d.ev and p.signs[d.ev]) then return false end
        if not mayRun(state, d.ev, e.a, isOfficer) then return false end
        p.signs[d.ev] = nil
        if not next(p.signs) then p.signs = nil end
        if not next(p.runs) and not p.signs and not p.note then state.pugs[m] = nil end
        logLine(state, e, (eventInfo(state, d.ev)), "took pug {m} off a signup")
        return true
    elseif d.op == "note" then
        if not p or not isOfficer(e.a) then return false end
        p.note, p.noteBy, p.noteAt = d.note, e.a, e.t
        logLine(state, e, nil, d.note and "wrote a pug note on {m}" or "cleared the pug note on {m}")
        return true
    end
    return false
end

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
    if d.m ~= e.a then logLine(state, e, nil, "set the role of {m}") end
    return true
end

APPLY["spec.set"] = function(state, e, isOfficer)
    local d = e.d
    local clear = d.spec == Ledger.DETECTED and not d.auto
    if not SPEC_NAMES[d.spec] and not clear then return false end
    if d.auto then
        if d.m ~= e.a then return false end
        local held = state.roles[d.m] or {}
        state.roles[d.m] = held
        held.auto, held.autoBy = d.spec, e.a
        return true
    end
    if d.m ~= e.a and not isOfficer(e.a) and not leadsTeamOf(state, e.a, d.m) then return false end
    local held = state.roles[d.m] or {}
    state.roles[d.m] = held
    if clear then
        if not held.spec then return false end
        held.spec, held.specBy = nil, e.a
        if d.m ~= e.a then logLine(state, e, nil, "set the main spec of {m} back to detected") end
        return true
    end
    held.spec = d.spec
    held.specBy = e.a
    if d.m ~= e.a then logLine(state, e, nil, "set the main spec of {m}") end
    return true
end

APPLY["away.remove"] = function(state, e, isOfficer)
    local m = e.d.m or e.a
    if m ~= e.a and not isOfficer(e.a) then return false end
    if not (state.away[m] and state.away[m][e.d.id]) then return false end
    state.away[m][e.d.id] = nil
    if m ~= e.a then logLine(state, e, nil, "removed time off for {m}") end
    return true
end

Ledger.LOOT_RULES = { msos = true, dkp = true, sr = true }
Ledger.DKP_DEFAULTS = { dkpKill = 10, dkpPresent = 0, dkpLate = 0, dkpExcused = 0, dkpAbsent = 0 }
Ledger.LOOT_HOW = { looted = true, won = true, de = true, bank = true, lm = true, group = true }
Ledger.LOOT_SPEC = { ms = true, os = true, sr = true }

local function mayRecordLoot(state, evId, key, isOfficer)
    if Ledger._allowed(state, "runloot", key, evId and (eventInfo(state, evId))) then return true end
    if evId then return mayRun(state, evId, key, isOfficer) end
    return leadsAnyTeam(state, key)
end

Ledger.LOOT_SAME = 180

APPLY["loot.add"] = function(state, e, isOfficer)
    local d = e.d
    if state.loot[d.id] or not mayRecordLoot(state, d.ev, e.a, isOfficer) then return false end
    local same = tostring(d.item) .. "|" .. tostring(d.to) .. "|" .. tostring(d.ev)
    state.lootSame = state.lootSame or {}
    local seen = state.lootSame[same]
    for i = 1, seen and #seen or 0, 2 do
        if seen[i] ~= e.a and math.abs(e.t - seen[i + 1]) <= Ledger.LOOT_SAME then return false end
    end
    if not seen then
        seen = {}
        state.lootSame[same] = seen
    end
    seen[#seen + 1], seen[#seen + 2] = e.a, e.t
    local teamId = d.ev and eventInfo(state, d.ev) or nil
    state.loot[d.id] = { id = d.id, item = d.item, to = d.to, ev = d.ev, team = teamId, zone = d.zone, boss = d.boss,
        how = Ledger.LOOT_HOW[d.how] and d.how or "looted", roll = d.roll, spec = Ledger.LOOT_SPEC[d.spec] and d.spec,
        n = d.n, rolls = d.rolls, cost = d.cost, at = e.t, by = e.a, edits = {}, src = e }
    logLine(state, e, teamId, "recorded loot for {to}")
    return true
end

Ledger.LOOT_EDIT_HOW = { won = true, de = true, bank = true }

APPLY["loot.edit"] = function(state, e, isOfficer)
    local item = state.loot[e.d.id]
    if not item or not mayRecordLoot(state, item.ev, e.a, isOfficer) then return false end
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

APPLY["loot.team"] = function(state, e, isOfficer)
    local item = state.loot[e.d.id]
    local to = e.d.team
    if not item or item.team == to or (to and not state.teams[to]) then return false end
    if not isOfficer(e.a) then
        if to and not runsTeam(state, to, e.a) then return false end
        if item.team and not runsTeam(state, item.team, e.a) then return false end
    end
    local was = item.team
    item.team = to
    logLine(state, e, to or was, to and "moved an award to {team}" or "took an award off its team")
    return true
end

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

function Ledger._late(e)
    return e.seen ~= nil and not e.v and e.t < Ledger.SIGN_FROM and e.seen >= Ledger.SIGN_FROM
end

local function lateGame(state, e)
    if not Ledger._late(e) then return nil end
    state.doubted[Ledger._id(e)] = true
    return true
end

APPLY["dr.game"] = function(state, e)
    local d = e.d
    if state.deathroll[d.id] or (d.kind ~= "pot" and d.kind ~= "duel") then return false end
    local inGame = false
    for name in tostring(d.players):gmatch("[^,]+") do
        if name == e.a then inGame = true end
    end
    if not inGame then return false end
    state.deathroll[d.id] = { id = d.id, n = d.n, kind = d.kind, norisk = d.norisk, players = d.players, pot = d.pot,
        owe = d.owe, host = e.a, at = e.t, paid = {}, part = {}, lb = d.lb, late = lateGame(state, e) }
    return true
end

APPLY["pk.game"] = function(state, e)
    local d = e.d
    if state.poker[d.id] then return false end
    local count = 0
    for _ in tostring(d.players):gmatch("[^,=]+=%-?%d+") do count = count + 1 end
    if count < ((d.ranked == 1 and (d.value or 0) == 0) and 1 or 2) then return false end
    state.poker[d.id] = { id = d.id, n = d.n, variant = d.variant, value = d.value, players = d.players,
        hands = d.hands, ranked = d.ranked, host = e.a, at = e.t, tb = d.tb, late = lateGame(state, e) }
    return true
end

local function signGame(list)
    return function(state, e)
        local signed = state[list][e.d.id] or {}
        if signed[e.a] then return false end
        signed[e.a] = true
        state[list][e.d.id] = signed
        return true
    end
end
APPLY["pk.ok"] = signGame("pokerOk")
APPLY["dr.ok"] = signGame("drOk")

Ledger.SIGN_FROM = 1797724800

Ledger.BOT_LOSS_CAP = 20000

function Ledger._countedPoker(state)
    local out, groups = {}, {}
    for id, g in pairs(state.poker) do
        if (g.at or 0) < Ledger.SIGN_FROM and not g.late then
            out[#out + 1] = g
        else
            local signed = state.pokerOk[id] or {}
            local kept, gain, loss = {}, 0, 0
            for key, net in tostring(g.players or ""):gmatch("([^,=]+)=(%-?%d+)") do
                net = tonumber(net)
                if key:sub(1, 1) == "*" then
                    kept[#kept + 1] = key .. "=" .. net
                    if net < 0 then loss = loss + math.min(-net, Ledger.BOT_LOSS_CAP) end
                elseif key == g.host or signed[key] then
                    kept[#kept + 1] = key .. "=" .. net
                    if net > 0 then gain = gain + net else loss = loss - net end
                end
            end
            local copy = {}
            for k, v in pairs(g) do copy[k] = v end
            copy.players = table.concat(kept, ",")
            local group = groups[g.tb or id] or { gain = 0, loss = 0, games = {} }
            groups[g.tb or id] = group
            group.gain, group.loss = group.gain + gain, group.loss + loss
            group.games[#group.games + 1] = copy
        end
    end
    for _, group in pairs(groups) do
        for _, g in ipairs(group.games) do
            if group.gain > group.loss then
                local kept = {}
                for item in g.players:gmatch("[^,]+") do
                    if item:sub(1, 1) == "*" or not item:find("=%d") then kept[#kept + 1] = item end
                end
                g.players = table.concat(kept, ",")
            end
            if g.players ~= "" then out[#out + 1] = g end
        end
    end
    return out
end

function Ledger._countedDeathroll(state)
    local out = {}
    for id, g in pairs(state.deathroll) do
        local ok = (g.at or 0) < Ledger.SIGN_FROM and not g.late
        if not ok then
            local signed = state.drOk[id] or {}
            ok = true
            for key in tostring(g.owe or ""):gmatch("([^,>]+)>[^,:]+:%d+") do
                if key ~= g.host and not signed[key] then ok = false end
            end
        end
        if ok then out[#out + 1] = g end
    end
    return out
end

APPLY["games.set"] = function(state, e, isOfficer)
    if not isOfficer(e.a) then return false end
    local any = false
    for _, f in ipairs({ "page", "deathroll", "poker", "ai", "mines", "solitaire", "freecell", "words",
        "crypt", "pinball", "sudoku" }) do
        if e.d[f] then
            state.gamesOff[f] = e.d[f] == 0 or nil
            any = true
        end
    end
    if not any then return false end
    logLine(state, e, nil, "changed the game settings")
    return true
end

Ledger.OPT_IN_PAGES = { layers = "Layers", sims = "Sims", lfg = "LFG" }

APPLY["pages.set"] = function(state, e, isOfficer)
    if not isOfficer(e.a) then return false end
    local any = false
    for page, name in pairs(Ledger.OPT_IN_PAGES) do
        if e.d[page] then
            state.pagesOn[page] = e.d[page] == 1 or nil
            logLine(state, e, nil, "turned the " .. name .. " page " .. (e.d[page] == 1 and "on" or "off"))
            any = true
        end
    end
    return any
end

APPLY["pk.reset"] = function(state, e, isOfficer)
    if not isOfficer(e.a) then return false end
    local m = e.d.m
    state.pokerReset[m] = e.t
    if state.pokerClaims[m] then state.pokerClaims[m].n = 0 end
    logLine(state, e, nil, "reset a poker wallet to the starting chips")
    return true
end

APPLY["pk.claim"] = function(state, e)
    local day = e.d.day
    if math.abs(day - math.floor(e.t / 86400)) > 1 then return false end
    local c = state.pokerClaims[e.a] or { n = 0 }
    if c.last and day <= c.last then return false end
    c.n, c.last = c.n + 1, day
    state.pokerClaims[e.a] = c
    return true
end

APPLY["trial"] = function(state, e, isOfficer)
    local d = e.d
    if not isOfficer(e.a) then return false end
    local t = state.trials[d.m]
    if d.op == "start" then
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
    elseif d.op == "remove" then
        if not t or (t.st ~= "running" and t.st ~= "declined") then return false end
        state.trials[d.m] = nil
        logLine(state, e, nil, "took {m} off the trial list")
    else
        return false
    end
    return true
end

APPLY["recruit.set"] = function(state, e)
    if not Ledger._allowed(state, "recruit", e.a) then return false end
    local d = e.d
    state.recruiting = { on = d.on or false, open = d.open or false, needs = d.needs, nights = d.nights,
        pub = d.pub or false, at = e.t, by = e.a }
    logLine(state, e, nil, d.on and "updated recruiting" or "turned recruiting off")
    return true
end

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

APPLY["inviter"] = function(state, e, isOfficer)
    local d = e.d
    if d.m == d.by or (e.a ~= d.by and not isOfficer(e.a)) then return false end
    local old = state.inviters[d.m]
    if old and (old.by == d.by or old.at >= d.at) then return false end
    state.inviters[d.m] = { by = d.by, at = d.at }
    return true
end

local function memberMove(kind)
    return function(state, e, isOfficer)
        local d = e.d
        local at = d.at or e.t
        if not isOfficer(e.a) or at > e.t then return false end
        local list = state.moves[d.m] or {}
        local last = list[#list]
        if last and (last.k == kind or last.at > at) then return false end
        list[#list + 1] = { k = kind, at = at, rank = d.rank, ri = d.ri, by = d.by }
        state.moves[d.m] = list
        return true
    end
end

APPLY["member.join"] = memberMove("join")
APPLY["member.left"] = memberMove("left")

APPLY["mnote"] = function(state, e, isOfficer)
    local d = e.d
    if d.m ~= e.a and not isOfficer(e.a) then return false end
    state.mnotes[d.m] = d.text and { text = d.text, by = e.a, at = e.t } or nil
    if d.m ~= e.a then logLine(state, e, nil, d.text and "wrote a note on {m}" or "cleared the note on {m}") end
    return true
end

APPLY["onote"] = function(state, e, isOfficer)
    local d = e.d
    if not isOfficer(e.a) then return false end
    state.onotes[d.m] = (d.text or e.r) and { text = d.text, by = e.a, at = e.t } or nil
    logLine(state, e, nil, (d.text or e.r) and "wrote an officer note on {m}" or "cleared the officer note on {m}")
    return true
end

Ledger.WISH_MAX = 15
APPLY["wish"] = function(state, e)
    local d = e.d
    local ids = {}
    for id in (d.items or ""):gmatch("%d+") do
        if #ids < Ledger.WISH_MAX then ids[#ids + 1] = tonumber(id) end
    end
    state.wishes[e.a] = state.wishes[e.a] or {}
    state.wishes[e.a][d.raid] = #ids > 0 and ids or nil
    return true
end

APPLY["seen"] = function(state, e)
    local d = e.d
    local zone = state.seen[d.zone] or {}
    if zone[d.item] then return false end
    zone[d.item] = { boss = d.boss or "Trash", by = e.a, at = e.t }
    state.seen[d.zone] = zone
    return true
end

Ledger.NEED_MAX = 12
APPLY["need"] = function(state, e)
    local d = e.d
    local list = {}
    for k in (d.list or ""):gmatch("[^|]+") do
        if #list < Ledger.NEED_MAX then list[#list + 1] = k end
    end
    state.needs[e.a] = (#list > 0 or d.note) and { list = list, note = d.note, at = e.t } or nil
    return true
end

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

APPLY["dr.part"] = function(state, e)
    local g = state.deathroll[e.d.id]
    if not g then return false end
    local i = 0
    for _, to, amount in tostring(g.owe or ""):gmatch("([^,>]+)>([^,:]+):(%d+)") do
        i = i + 1
        if i == e.d.i then
            if to ~= e.a or g.paid[i] then return false end
            g.part = g.part or {}
            local left = tonumber(amount) - (g.part[i] or 0)
            g.part[i] = (g.part[i] or 0) + math.min(e.d.amt, left)
            if g.part[i] >= tonumber(amount) then g.paid[i] = true end
            return true
        end
    end
    return false
end

APPLY["bank.char"] = function(state, e, isOfficer)
    if not isOfficer(e.a) then return false end
    state.bankChar = e.d.m
    logLine(state, e, nil, e.d.m and "named {m} the bank character" or "cleared the bank character")
    return true
end

function Ledger._bankItems(text)
    local out = {}
    for id, n in tostring(text or ""):gmatch("(%d+):(%d+)") do
        id, n = tonumber(id), tonumber(n)
        if id > 0 and n > 0 and n <= 1000 and #out < 12 then out[#out + 1] = { id = id, n = n } end
    end
    return out
end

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

APPLY["bank.step"] = function(state, e)
    local r = state.bankReqs[e.d.id]
    local step = BANK_STEPS[e.d.op]
    if not r or not step or r.status ~= step.from then return false end
    if step.requester and r.by ~= e.a then return false end
    if step.officer and (not Ledger._allowed(state, "bank", e.a) or (e.d.op ~= "fill" and r.by == e.a)) then
        return false
    end
    r.status = step.to
    r.changed, r.officer = e.t, step.officer and e.a or r.officer
    r.why = e.d.why or r.why
    logLine(state, e, nil, step.text)
    return true
end

APPLY["bank.note"] = function(state, e)
    local d = e.d
    if not Ledger._allowed(state, "bank", e.a) then return false end
    local note = state.bankNotes[d.id]
    if not d.text then
        if not note then return false end
        state.bankNotes[d.id] = nil
        logLine(state, e, nil, "removed a note from the bank log")
        return true
    end
    if note then
        note.text, note.by, note.t = d.text, e.a, e.t
        logLine(state, e, nil, "edited a note in the bank log")
        return true
    end
    if not d.at or not d.n or d.n == 0 then return false end
    state.bankNotes[d.id] = { id = d.id, at = d.at, who = d.who, item = d.item or 0, n = d.n, text = d.text,
        by = e.a, t = e.t }
    logLine(state, e, nil, "added a note to the bank log")
    return true
end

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
                elseif m.mark == "absent" and not state.optional[evId] then
                    add(key, m.excused and cfg.dkpExcused or cfg.dkpAbsent)
                end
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

function Ledger._plusCounts(state, evId)
    local out = {}
    for _, item in pairs(state.loot) do
        if item.ev == evId and (item.how == "won" or item.how == "group") and item.spec == "ms" then
            out[item.to] = (out[item.to] or 0) + 1
        end
    end
    return out
end

Ledger.DEFAULT_OFFICER_RANK = 1

function Ledger._knewRank(changes, at)
    local r
    for _, c in ipairs(changes or {}) do
        if c[2] > at then break end
        r = c[1]
    end
    return r
end

local function replayOnce(entries, rankOf, rankSeen, voids)
    local state, took = newState(), {}
    local skip = voids and voids.skip
    if voids then state.byId, state.voidOf = voids.byId, voids.of end
    local lastRecord, firstRank, records, pos = {}, {}, {}, {}
    for i, e in ipairs(entries) do
        pos[e] = i
        if e.k == "rank" and not e.prov and type(e.d.r) == "table" then
            for key, r in pairs(e.d.r) do
                lastRecord[key] = e
                if firstRank[key] == nil then firstRank[key] = r end
                records[key] = records[key] or {}
                table.insert(records[key], e)
            end
        end
    end
    local function credible(rec, key)
        local by = rankOf(rec.a)
        if by == nil then return false end
        return by == 0 or (by <= (state.officerRank or Ledger.DEFAULT_OFFICER_RANK) and rec.d.r[key] > by)
    end
    local function rankAt(key)
        local held, live, cur = state.ranks[key], rankOf(key), state.cur
        local judged = cur and cur.seen and not cur.v
        local rank
        if held == nil then
            rank = live
            if rank == nil then rank = firstRank[key] end
        elseif cur and lastRecord[key] and Ledger._before(cur, lastRecord[key]) then
            rank = held
        elseif live == nil or live <= held or not cur then
            rank = live or held
        else
            rank = held
        end
        local trusted = rank
        if judged and held ~= nil then
            local knew = Ledger._knewRank(rankSeen[key], cur.seen)
            if knew and knew > held and knew > rank then rank = knew end
        end
        local at = judged and rank ~= nil and records[key] and pos[cur]
        if at then
            local worst
            for _, rec in ipairs(records[key]) do
                local r = rec.d.r[key]
                if pos[rec] > at and (rec.seen or 0) < cur.seen and r > rank and (not worst or r > worst)
                    and credible(rec, key) then
                    worst = r
                end
            end
            if worst then rank = live and math.max(rank, math.min(worst, live)) or worst end
        end
        if rank ~= trusted then state.judged = true end
        return rank
    end
    local function isOfficer(key)
        local rank = rankAt(key)
        return rank ~= nil and rank <= (state.officerRank or Ledger.DEFAULT_OFFICER_RANK)
    end
    state.isOfficer, state.rankOf = isOfficer, rankAt
    for _, e in ipairs(entries) do
        state.cur, state.judged = e, nil
        local fn = APPLY[e.k]
        if fn and not (e.prov and not Ledger._relayable(e)) then
            local id = skip and Ledger._id(e)
            if id and skip[id] then
                local text = Ledger._voidWords(e.k)
                local line = { t = e.t, a = e.a, k = e.k, text = text, d = e.d, src = e }
                state.log[#state.log + 1] = line
                state.voidLines[id] = line
            else
                local ok, applied = pcall(fn, state, e, isOfficer, rankAt)
                if ok and applied then
                    took[e] = true
                elseif state.judged then
                    state.doubted[Ledger._id(e)] = true
                end
            end
        end
    end
    state.cur, state.judged = nil, nil
    state.tail = entries[#entries]
    return state, took
end

Ledger.VOID_PASSES = 3

local function voidPlan(entries, rankOf)
    local list
    for _, e in ipairs(entries) do
        if e.k == "void" and not e.prov and not e.x then
            list = list or {}
            list[#list + 1] = e
        end
    end
    if not list then return nil end
    local byId, est, recorded = {}, Ledger.DEFAULT_OFFICER_RANK, {}
    for _, e in ipairs(entries) do byId[Ledger._id(e)] = e end
    local of, skip = {}, {}
    for _, e in ipairs(entries) do
        if e.k == "guild.set" and not e.prov and e.d.officerRank and rankOf(e.a) == 0 then est = e.d.officerRank end
        if e.k == "rank" and not e.prov and type(e.d.r) == "table" then
            for key, r in pairs(e.d.r) do
                if recorded[key] == nil or r < recorded[key] then recorded[key] = r end
            end
        end
        if e.k == "void" and not e.prov and not e.x then
            local id = e.d.id
            local target = byId[id]
            local best = recorded[e.a]
            if best == nil then best = rankOf(e.a) end
            local need = target and GM_KINDS[target.k] and 0 or est
            if best ~= nil and best <= need then
                of[id] = true
                if Ledger._voidable(target) then skip[id] = true end
            end
        end
    end
    return { byId = byId, of = of, skip = skip }
end

function Ledger._replay(entries, rankOf, rankSeen)
    table.sort(entries, Ledger._before)
    rankSeen = rankSeen or {}
    local voids = voidPlan(entries, rankOf)
    local state, took = replayOnce(entries, rankOf, rankSeen, voids)
    for _ = 2, voids and Ledger.VOID_PASSES or 1 do
        local same = true
        for id in pairs(voids.skip) do
            if not state.voided[id] then same = false end
        end
        for id in pairs(state.voided) do
            if not voids.skip[id] then same = false end
        end
        if same then break end
        local skip = {}
        for id in pairs(state.voided) do skip[id] = true end
        voids.skip = skip
        state, took = replayOnce(entries, rankOf, rankSeen, voids)
    end
    return state, took
end

function Ledger._extend(st, e)
    if not st or not st.tail or e.k == "rank" or e.k == "void" or not Ledger._before(st.tail, e) then return false end
    if next(st.voidOf) and st.voidOf[Ledger._id(e)] then return false end
    local fn = APPLY[e.k]
    local applied = false
    if fn and not (e.prov and not Ledger._relayable(e)) then
        st.cur, st.judged = e, nil
        local ok, did = pcall(fn, st, e, st.isOfficer, st.rankOf)
        local judged = st.judged
        st.cur, st.judged = nil, nil
        if not ok then return false end
        applied = did and true or false
        if not applied and judged then st.doubted[Ledger._id(e)] = true end
    end
    st.tail, st.countedPoker, st.gen = e, nil, (st.gen or 0) + 1
    return true, applied
end

local RELAYABLE = { answer = true, ["away.set"] = true, ["away.for"] = true, ["away.remove"] = true,
    ["role.set"] = true, reserve = true, link = true, ["bank.req"] = true, ["craft.add"] = true,
    ["pk.claim"] = true,
    ["run.start"] = true, ["run.seen"] = true, ["run.kill"] = true, ["run.done"] = true, fill = true,
    ["spec.set"] = true, wish = true, mnote = true }

function Ledger._relayable(e)
    if e.k == "inviter" then return e.d.by == e.a end
    return RELAYABLE[e.k] == true and (e.d.m == nil or e.d.m == e.a)
end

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
                local raid = n.raid
                if change and change.raid then raid = change.raid ~= "" and change.raid or nil end
                out[#out + 1] = {
                    id = id, team = teamId, at = change and change.to or days * Ledger.DAY + n.start * 60,
                    len = change and change.len or n.len, raid = raid,
                    cancelled = change and change.cancel or nil, night = true, optional = state.optional[id],
                }
            end
        end
    end
    table.sort(out, function(x, y) return x.at < y.at end)
    return out
end

function Ledger._marks(state, evId)
    local run = state.runs[evId]
    if not run then return nil end
    local teamId, at, ev = eventInfo(state, evId)
    local team = teamId and state.teams[teamId]
    local keys = {}
    if team then
        for key in pairs(team.spans or {}) do
            if Ledger._standingAt(team, key, at) then keys[key] = true end
        end
    end
    local night = state.nightSet[evId]
    local evObj = { id = evId, team = teamId, at = at, night = ev == nil }
    if not team then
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
    for key in pairs(state.marks[evId] or {}) do keys[key] = true end
    local out = {}
    for key in pairs(keys) do
        local seen = run.seen[key]
        local standing = team and Ledger._standingAt(team, key, at)
        local mark
        if seen then
            mark = seen <= Ledger.LATE_GRACE and "present" or "late"
        elseif standing == "bench" or (night and night.bench[key]) then
            mark = "bench"
        elseif standing == "reserve" and not (night and night.pull[key]) then
            mark = nil
        else
            mark = "absent"
        end
        local fixed = state.marks[evId] and state.marks[evId][key]
        if fixed then mark = fixed ~= "out" and fixed or nil end
        local excused
        if mark == "absent" then
            local ans, _, src = Ledger._answerFor(state, evObj, key)
            local review = Ledger._reviewFor(state, evId, key, src)
            excused = (ans == "absent" or ans == "late") and review and review.ok or nil
        end
        if mark then out[key] = { mark = mark, excused = excused } end
    end
    return out
end

Ledger.LOOT_SLACK = 1800

function Ledger._lootSeen(state, ev)
    local lo, hi = ev.at - Ledger.LOOT_SLACK, ev.at + (ev.len or 180) * 60 + Ledger.LOOT_SLACK
    local out = {}
    local function note(key)
        if type(key) == "string" and key ~= "" and #key <= 64 then out[key] = 0 end
    end
    for _, item in pairs(state.loot) do
        local ours = item.ev == ev.id or (not item.ev and item.at >= lo and item.at < hi
            and not (ev.raid and item.zone and item.zone ~= ev.raid))
        if ours then
            note(item.by)
            if item.how ~= "bank" then note(item.to) end
            for _, ed in ipairs(item.edits or {}) do note(ed.from) end
            for _, r in ipairs(Ledger._rollsOf(item.rolls)) do note(r.key) end
        end
    end
    return out
end

function Ledger._attendance(state, key, teamId)
    local attended, counted = 0, 0
    for evId in pairs(state.runs) do
        local evTeam = eventInfo(state, evId)
        if not teamId or evTeam == teamId then
            local m = (Ledger._marks(state, evId) or {})[key]
            if m and not (m.mark == "absent" and (m.excused or state.optional[evId])) then
                counted = counted + 1
                if m.mark ~= "absent" then attended = attended + 1 end
            end
        end
    end
    return attended, counted
end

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

function Ledger._reviewFor(state, evId, key, src)
    local own = state.reviews[evId] and state.reviews[evId][key]
    if own then return own end
    return src and state.reviews[src] and state.reviews[src][key] or nil
end

function Ledger._answerFor(state, ev, key)
    local own = state.answers[ev.id] and state.answers[ev.id][key]
    local night = state.nightSet[ev.id]
    if night and night.bench[key] and not (own and (own.ans == "absent" or own.ans == "late")) then
        return "bench", own
    end
    if own then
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

local function sumKey(e)
    if e.s >= Ledger.BOT_SEQ then return e.a .. "@d" end
    return e.a
end
Ledger._sumKey = sumKey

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
    if type(sum) ~= "table" then return clean, false end
    for a, s in pairs(sum) do
        if count >= Ledger.MAX_SUMMARY then return clean, true end
        if isKey(a) and type(s) == "table" and int(s[1], 0) and int(s[2], 0) then
            clean[a] = { s[1], s[2], int(s[3], 0), int(s[4], 0) }
            count = count + 1
        end
    end
    return clean, false
end

function Ledger._trimSummary(sum)
    local keys = {}
    for k in pairs(sum) do keys[#keys + 1] = k end
    if #keys <= Ledger.MAX_SUMMARY then return sum, false end
    table.sort(keys, function(x, y)
        if sum[x][1] ~= sum[y][1] then return sum[x][1] > sum[y][1] end
        return x < y
    end)
    local out = {}
    for i = 1, Ledger.MAX_SUMMARY do out[keys[i]] = sum[keys[i]] end
    return out, true
end

function Ledger._behind(mine, theirs)
    for k, s in pairs(theirs) do
        local own = mine[k]
        if not own or s[1] > own[1] or s[2] > own[2] then return true end
    end
    return false
end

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
        if not head or head[2] < s[2] or (head[2] == s[2] and head[3] ~= s[3]) then out[#out + 1] = k end
    end
    table.sort(out)
    return out
end

function Ledger._missing(entries, sum, partial)
    local mine = Ledger._summary(entries)
    local upTo = {}
    for k, theirs in pairs(sum) do
        if theirs[3] and mine[k] then upTo[k] = theirs[1] end
    end
    local first = next(upTo) and Ledger._summary(entries, upTo) or {}
    local want = {}
    for k, own in pairs(mine) do
        local theirs = sum[k]
        if not theirs then
            want[k] = not partial and "all"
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

local state, firePending, recleaned, batchOfficer, lastChanged, rankDirty
local knownOfficerRank, knownFor = Ledger.DEFAULT_OFFICER_RANK, nil
local heardIds = {}
local answerTimer, answerFor, answerPartial

local function store()
    local guild = ns:GuildData()
    if not guild then return nil end
    guild.ledger = guild.ledger or { entries = {}, seq = 0 }
    return guild.ledger
end

local function rankOf(key)
    local guild = key and ns:GuildData()
    local member = guild and guild.members and guild.members[key]
    if not member or member.left or type(member.rankIndex) ~= "number" then return nil end
    return member.rankIndex
end

local function officerRankNow()
    if state then return state.officerRank or Ledger.DEFAULT_OFFICER_RANK end
    if rankDirty or knownFor ~= store() then return Ledger:State().officerRank or Ledger.DEFAULT_OFFICER_RANK end
    return knownOfficerRank
end
Ledger._officerRankNow = officerRankNow

local function officerKnown()
    local me = ns:PlayerKey()
    local rank = me and rankOf(me)
    if rank == nil then return nil end
    return rank <= officerRankNow()
end
Ledger._officerKnown = officerKnown

local function ranksNow()
    local guild = ns:GuildData()
    local members = guild and guild.members or {}
    return function(key)
        local member = key and members[key]
        if not member or member.left or type(member.rankIndex) ~= "number" then return nil end
        return member.rankIndex
    end
end

function Ledger:IsOfficerKey(key)
    local rank = rankOf(key)
    return rank ~= nil and rank <= officerRankNow()
end

Ledger.FIRE_WAIT = 0.2
Ledger.FIRE_WAIT_BUSY = 2
Ledger.BUSY_WINDOW = 3

local fireToken, fireBusy = 0, false

local function fire(busy)
    if firePending and (busy or not fireBusy) then return end
    fireToken = fireToken + 1
    local token = fireToken
    firePending, fireBusy = true, busy and true or false
    C_Timer.After(busy and Ledger.FIRE_WAIT_BUSY or Ledger.FIRE_WAIT, function()
        if token ~= fireToken then return end
        firePending, fireBusy = false, false
        ns:Fire("LEDGER_UPDATED")
    end)
end

function Ledger:Changed()
    state = nil
    local now = GetTime()
    local busy = lastChanged ~= nil and now - lastChanged < Ledger.BUSY_WINDOW
    lastChanged = now
    fire(busy)
end

function Ledger:State()
    if state then return state end
    local led = store()
    if not led then return newState() end
    if recleaned ~= led then
        recleaned = led
        Ledger._reclean(led.entries)
    end
    local list = {}
    for _, e in pairs(led.entries) do list[#list + 1] = e end
    state = Ledger._replay(list, ranksNow(), led.rankSeen)
    knownOfficerRank, knownFor = state.officerRank or Ledger.DEFAULT_OFFICER_RANK, led
    rankDirty = nil
    return state
end

local sendMade

function Ledger:Batch(run)
    if batchOfficer then return run() end
    local before = officerKnown()
    batchOfficer = { before, moved = {} }
    local ok, err = pcall(run)
    local moved = batchOfficer.moved
    batchOfficer = nil
    if not ok then error(err, 0) end
    if #moved > 0 then sendMade(moved) end
    local after = officerKnown()
    if after ~= before then
        if after == false then
            self:PurgePrivate()
        elseif after then
            self:AskOfficerText()
        end
    end
end

Ledger.SEQ_EPOCH = 1750000000

function Ledger._stamp(led, e)
    local now = Ledger:Now()
    local last = led.seenAt or 0
    if now <= last then now = last + 0.001 end
    led.seenAt = now
    if e then e.seen = now end
    return now
end

local seqChecked
local function seqBase(led, now)
    local me = ns:PlayerKey()
    if seqChecked ~= led then
        seqChecked = led
        for _, e in pairs(led.entries) do
            if e.a == me and e.s > (led.seq or 0) and e.s < Ledger.BOT_SEQ then led.seq = e.s end
        end
    end
    return math.max(led.seq or 0, now - Ledger.SEQ_EPOCH)
end


local loginAt

local function moveOwn(led, held)
    local moved = {}
    for f, v in pairs(held) do moved[f] = v end
    moved.s = seqBase(led, Ledger:Now()) + 1
    led.seq = moved.s
    led.entries[Ledger._id(moved)] = moved
    return moved
end

function Ledger:Store(entry, direct, vouched)
    local led = store()
    if not led then return false end
    local clean = Ledger._clean(entry)
    if not clean then return false end
    if clean.t > self:Now() + Ledger.MAX_FUTURE then return false end
    if clean.k == "guild.set" or clean.k == "rank" or clean.k == "void" then rankDirty = true end
    local officer
    if batchOfficer then officer = batchOfficer[1] else officer = officerKnown() end
    local me = ns:PlayerKey()
    if officer == false and clean.a ~= me then clean = Ledger._redact(clean) end
    local id = Ledger._id(clean)
    local held = led.entries[id]
    local moved
    if held and held.a == me and not held.prov and held.s < Ledger.BOT_SEQ
        and (held.t ~= clean.t or held.k ~= clean.k)
        and (direct or (loginAt and held.t >= loginAt and clean.t < held.t)) then
        moved = moveOwn(led, held)
        held = nil
    end
    if held then
        local same = clean.k == held.k and clean.t == held.t
        local fresh = vouched and same and not held.v
        if fresh then held.v = true end
        if held.r and not clean.r then
            if not direct or not same or type(held.d) ~= "table" then return false end
            for _, f in ipairs(Ledger.PRIVATE[held.k] or {}) do held.d[f] = clean.d[f] end
            held.r, held.prov = nil, nil
            self:Changed()
            return true
        end
        if held.prov and direct then
            if clean.r and not held.r then
                clean.d, clean.r = held.d, nil
            end
            clean.seen, clean.v = held.seen, (vouched and same) or held.v or nil
            led.entries[id] = clean
            self:Changed()
            return true
        end
        if fresh and state and state.doubted[id] then
            self:Changed()
            return true
        end
        return false
    end
    if clean.r and officer then self:AskOfficerText() end
    local back = Ledger._recall(led, id, clean, self:Now())
    if back and back[3] then direct = true end
    if not direct then
        clean.prov = true
        if not clean.x and not Ledger._relayable(clean) then self:AskAuthors() end
    end
    if vouched then clean.v = true end
    Ledger._stamp(led, clean)
    if back then clean.seen, clean.v = back[1], clean.v or back[2] or nil end
    if clean.a == me and clean.s > (led.seq or 0) and clean.s < Ledger.BOT_SEQ then led.seq = clean.s end
    led.entries[id] = clean
    if moved then
        if moved.k == "guild.set" or moved.k == "rank" then rankDirty = true end
        self:Changed()
        if batchOfficer then
            batchOfficer.moved[#batchOfficer.moved + 1] = moved
        else
            sendMade({ moved })
        end
    elseif Ledger._extend(state, clean) then
        if clean.k == "guild.set" then knownOfficerRank = state.officerRank or Ledger.DEFAULT_OFFICER_RANK end
        fire()
    else
        self:Changed()
    end
    return true
end

local function wire(e)
    local w = Ledger._redact(e)
    return { a = w.a, s = w.s, t = w.t, k = w.k, d = w.d, r = w.r and 1 or nil }
end

local function fullWire(e)
    return { a = e.a, s = e.s, t = e.t, k = e.k, d = e.d }
end

function sendMade(kept)
    local batch = {}
    for _, e in ipairs(kept) do
        batch[#batch + 1] = wire(e)
        if #batch >= Ledger.MAX_BATCH then
            ns.Comm:Send("LEDGER", { e = batch }, "GUILD", nil, "NORMAL")
            batch = {}
        end
    end
    if #batch > 0 then ns.Comm:Send("LEDGER", { e = batch }, "GUILD", nil, "NORMAL") end
    Ledger:SendOfficerText(kept)
end

local function extendAll(led, made)
    if not (state and state.tail and knownFor == led) then return false end
    for _, e in ipairs(made) do
        local ok, applied = Ledger._extend(state, e)
        if not (ok and applied) then
            state = nil
            return false
        end
    end
    return true
end

Ledger.STALE_LINE = "GHOST needs an update before guild changes can be saved"
Ledger.STALE_LINE_GAP = 60
Ledger.STALE_LINE_MAX = 1800

local staleSaidAt, staleGap
function Ledger:RefuseStale()
    local t = GetTime()
    local told = ns.Comm.receiveOnlyAnnounced
    staleGap = staleGap or Ledger.STALE_LINE_GAP
    if staleSaidAt and t - staleSaidAt < staleGap then return false end
    if staleSaidAt then staleGap = math.min(staleGap * 2, Ledger.STALE_LINE_MAX) end
    staleSaidAt = t
    if type(told) == "number" and t - told < Ledger.STALE_LINE_GAP then return false end
    ns:Print(Ledger.STALE_LINE)
    return true
end

function Ledger:AddMany(list)
    local led = store()
    local me = ns:PlayerKey()
    local results = {}
    if not led or not me or type(list) ~= "table" or #list == 0 then return 0, results end
    if ns.Comm.receiveOnly then
        for i = 1, #list do results[i] = false end
        self:RefuseStale()
        return 0, results
    end
    local now = self:Now()
    local base = seqBase(led, now)
    local made, at = {}, {}
    for i, item in ipairs(list) do
        results[i] = false
        local entry = Ledger._clean({ a = me, s = base + #made + 1, t = now, k = item[1], d = item[2] })
        if entry and not entry.x then
            Ledger._stamp(led, entry)
            made[#made + 1] = entry
            at[entry] = i
        end
    end
    if #made == 0 then return 0, results end
    if extendAll(led, made) then
        for _, e in ipairs(made) do
            results[at[e]] = true
            led.entries[Ledger._id(e)] = e
            if e.k == "guild.set" then knownOfficerRank = state.officerRank or Ledger.DEFAULT_OFFICER_RANK end
        end
        led.seq = base + #made
        fire()
        sendMade(made)
        return #made, results
    end
    local trial = {}
    for _, e in pairs(led.entries) do trial[#trial + 1] = e end
    for _, e in ipairs(made) do trial[#trial + 1] = e end
    local trialState, took = Ledger._replay(trial, ranksNow(), led.rankSeen)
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
        state = trialState
        knownOfficerRank, knownFor, rankDirty = state.officerRank or Ledger.DEFAULT_OFFICER_RANK, led, nil
        fire()
    else
        for _, e in ipairs(kept) do
            if e.k == "guild.set" then rankDirty = true end
        end
        self:Changed()
    end
    sendMade(kept)
    return #kept, results
end

function Ledger:Add(kind, data)
    return self:AddMany({ { kind, data } }) == 1
end

function Ledger._botRelay(e, sender)
    return e.s >= Ledger.BOT_SEQ and (e.k == "answer" or e.k == "fill") and Ledger:IsOfficerKey(sender)
end

function Ledger._vouched(e, senderRank, officerRank)
    if senderRank == nil then return false end
    if GM_KINDS[e.k] or not FIELDS[e.k] then return senderRank == 0 end
    return senderRank <= officerRank
end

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

local answering
local vouchedAt = {}
local vouchedCount = 0
local askedAbout = {}
local sentAt = {}

local function onEntries(payload, sender, channel)
    if type(payload.e) ~= "table" then return end
    local led = store()
    if not led then return end
    local rank = rankOf(sender)
    local officerRank = officerRankNow()
    local me = ns:PlayerKey()
    local confirmed = false
    Ledger:Batch(function()
        for i = 1, math.min(#payload.e, Ledger.MAX_BATCH) do
            local e = payload.e[i]
            if type(e) == "table" and type(e.a) == "string" and type(e.s) == "number" and type(e.k) == "string" then
                local id = e.a .. "#" .. e.s
                heardIds[id] = true
                if answering and answering.want[id] and me and sender < me then
                    answering.yieldUntil = GetTime() + Ledger.YIELD_MIN + math.random() * Ledger.YIELD_MIN
                end
                local vouched = e.a ~= sender and Ledger._vouched(e, rank, officerRank)
                local direct = e.a == sender or vouched
                if direct then
                    if not vouchedAt[id] then vouchedCount = vouchedCount + 1 end
                    vouchedAt[id] = GetTime()
                end
                local held = led.entries[id]
                local waiting = held and held.prov
                if Ledger:Store(e, direct, vouched) and waiting then confirmed = true end
                local kept = e.a == sender and channel == "GUILD" and led.entries[id]
                if kept and kept.x then ns.Comm:SchemaWitness(sender) end
            end
        end
    end)
    if vouchedCount > 4000 then vouchedAt, vouchedCount = {}, 0 end
    if confirmed and #Ledger._blocked(led.entries) > 0 then Ledger:AskAuthors() end
end

local function answerStep()
    local a = answering
    local led = store()
    if not a then return end
    if not led then
        answering = nil
        return
    end
    if ns.Comm:IsHeld("GUILD") then
        a.yieldUntil = math.max(a.yieldUntil or 0, GetTime() + Ledger.YIELD_MIN + math.random() * Ledger.YIELD_MIN)
    end
    local wait = (a.yieldUntil or 0) - GetTime()
    if wait > 0 then
        C_Timer.After(wait, function() if answering == a then answerStep() end end)
        return
    end
    local batch = {}
    local doubted = officerKnown() and Ledger:State().doubted or {}
    while a.i <= #a.ids and #batch < Ledger.MAX_BATCH do
        local id = a.ids[a.i]
        a.i = a.i + 1
        local e = led.entries[id]
        if e and not heardIds[id] and not doubted[id] then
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

local function sendAnswer()
    answerTimer = nil
    local led = store()
    local sum, partial = answerFor, answerPartial
    answerFor, answerPartial = nil, nil
    if not led or not sum then return end
    local ids = Ledger._missing(led.entries, sum, partial)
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
    local officerRank = officerRankNow()
    local own, others = {}, {}
    for i = 1, math.min(#blocked, Ledger.MAX_BLOCKED) do
        local id = blocked[i]
        local e = type(id) == "string" and led.entries[id]
        if e and not e.prov and GetTime() - (sentAt[id] or -math.huge) > Ledger.RESEND_WAIT then
            if e.a == me then
                heardIds[id] = true
                sentAt[id] = GetTime()
                own[#own + 1] = e
            elseif Ledger._vouched(e, myRank, officerRank) and not Ledger:State().doubted[id] then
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
            if e and not e.prov and (vouchedAt[id] or 0) < asked and not Ledger:State().doubted[id] then
                vouchedAt[id] = GetTime()
                sentAt[id] = GetTime()
                list[#list + 1] = e
            end
        end
        sendBatches(list, "BULK")
    end)
end

local summaryHeard = {}
local function onSummary(payload, sender)
    local led = store()
    if not led then return end
    if type(sender) == "string" then summaryHeard[sender] = GetTime() end
    sendOwn(payload.pv)
    if type(sender) == "string" then
        local blocked = Ledger._blocked(led.entries)
        if #blocked > 0 then
            local rank = rankOf(sender)
            local officerRank = officerRankNow()
            for _, id in ipairs(blocked) do
                local e = led.entries[id]
                if e.a == sender or Ledger._vouched(e, rank, officerRank) then
                    Ledger:AskAuthors()
                    break
                end
            end
        end
    end
    local sum, partial = Ledger._cleanSummary(payload.sum)
    partial = partial or payload.more == 1
    if Ledger._behind(Ledger._summary(led.entries), sum) then
        Ledger:CatchUp(payload.push == 1 and Ledger:IsOfficerKey(sender))
    else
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
    if #Ledger._missing(led.entries, sum, partial) == 0 then return end
    if answerFor then
        answerPartial = answerPartial and partial
        for a, s in pairs(sum) do
            local held = answerFor[a]
            if not held then
                answerFor[a] = s
            elseif s[1] ~= held[1] or s[2] ~= held[2] or s[3] ~= held[3] then
                answerFor[a] = { math.min(s[1], held[1]), math.min(s[2], held[2]) }
            end
        end
        if not partial then
            for a in pairs(answerFor) do
                if not sum[a] then answerFor[a] = nil end
            end
        end
    else
        answerFor, answerPartial = sum, partial
        heardIds = {}
    end
    if not answerTimer then
        answerTimer = true
        local delay = Ledger.ANSWER_DELAY_MIN + math.random() * (Ledger.ANSWER_DELAY_MAX - Ledger.ANSWER_DELAY_MIN)
        local myRank = rankOf(ns:PlayerKey())
        if myRank == nil or myRank > officerRankNow() then
            delay = delay + Ledger.ANSWER_DELAY_MAX
        end
        C_Timer.After(delay, sendAnswer)
    end
end

local askTimer
function Ledger:AskAuthors()
    if askTimer then return end
    askTimer = true
    C_Timer.After(Ledger.SUMMARY_DELAY_MIN + math.random() * Ledger.SUMMARY_DELAY_MIN, function()
        askTimer = nil
        Ledger:SendSummary()
    end)
end

local lastCatchUp
function Ledger:CatchUp(now)
    local t = GetTime()
    if not now and lastCatchUp and t - lastCatchUp < Ledger.CATCHUP_WAIT then return end
    lastCatchUp = t
    self:AskAuthors()
end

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

Ledger.DOUBT_ASK_DAYS = 3

function Ledger:DoubtsDue()
    local led = store()
    local due = {}
    if not led then return due end
    local asked = led.doubtAsked or {}
    local since = self:Now() - Ledger.DOUBT_ASK_DAYS * Ledger.DAY
    local doubted = self:State().doubted
    for id, at in pairs(asked) do
        if not doubted[id] or not led.entries[id] then asked[id] = nil end
        if type(at) ~= "number" then asked[id] = nil end
    end
    for id in pairs(doubted) do
        if led.entries[id] and (asked[id] or -math.huge) < since then due[#due + 1] = id end
    end
    table.sort(due)
    led.doubtAsked = next(asked) and asked or nil
    return due
end

function Ledger:SendSummary(push)
    local led = store()
    if not led then return false end
    local blocked = Ledger._blocked(led.entries)
    local now = self:Now()
    for _, id in ipairs(self:DoubtsDue()) do
        if #blocked >= Ledger.MAX_BLOCKED then break end
        blocked[#blocked + 1] = id
        led.doubtAsked = led.doubtAsked or {}
        led.doubtAsked[id] = now
    end
    local sum, more = Ledger._trimSummary(Ledger._summary(led.entries))
    local payload = { sum = sum, pv = #blocked > 0 and blocked or nil }
    if push and not ns.Comm.receiveOnly then payload.push = 1 end
    if more then payload.more = 1 end
    ns.Comm:Send("LEDGER_SUM", payload, "GUILD", nil, "NORMAL")
    return true
end

local pushedAt
function Ledger:SyncWait()
    if not pushedAt then return 0 end
    return math.max(0, math.ceil(Ledger.PUSH_WAIT - (GetTime() - pushedAt)))
end

function Ledger:SyncNow()
    if self:SyncWait() > 0 then return false end
    if not self:SendSummary(self:IsOfficerKey(ns:PlayerKey())) then return false end
    pushedAt = GetTime()
    lastCatchUp = pushedAt
    self:AskOfficerText(true)
    return true
end

Ledger.OFFICER_ASK_WAIT = 10
Ledger.OFFICER_ANSWER_MIN = 1
Ledger.OFFICER_ANSWER_MAX = 6
Ledger.OFFICER_RESEND = 60

local officerSent = {}
local officerAskTimer

local function onlineOfficers()
    local out, me = {}, ns:PlayerKey()
    for _, m in ipairs(ns.Roster and ns.Roster:GetMembers() or {}) do
        if m.online and m.key ~= me and Ledger:IsOfficerKey(m.key) and #out < Ledger.WHISPER_OFFICERS then
            out[#out + 1] = m.key
        end
    end
    return out
end

Ledger.WHISPER_OFFICERS = 8

function Ledger:SendOwnText(entries, to)
    local me = ns:PlayerKey()
    local batch = {}
    for _, e in ipairs(entries) do
        if e.a == me and not e.r and Ledger._isPrivate(e) and #batch < Ledger.MAX_BATCH then
            officerSent[Ledger._id(e)] = GetTime()
            batch[#batch + 1] = fullWire(e)
        end
    end
    if #batch == 0 then return end
    for _, key in ipairs(to and { to } or onlineOfficers()) do
        ns.Comm:Send("LEDGER_O", { e = batch }, "WHISPER", key, "BULK")
    end
end

function Ledger:SendOfficerText(entries)
    if officerKnown() ~= true then return self:SendOwnText(entries) end
    local batch = {}
    for _, e in ipairs(entries) do
        if not e.r and not e.prov and Ledger._isPrivate(e) then
            local id = Ledger._id(e)
            officerSent[id] = GetTime()
            batch[#batch + 1] = fullWire(e)
            if #batch >= Ledger.MAX_BATCH then
                ns.Comm:Send("LEDGER_O", { e = batch }, "OFFICER", nil, "BULK")
                batch = {}
            end
        end
    end
    if #batch > 0 then ns.Comm:Send("LEDGER_O", { e = batch }, "OFFICER", nil, "BULK") end
end

function Ledger._hiddenIds(entries, cap)
    local out = {}
    for id, e in pairs(entries) do
        if e.r then out[#out + 1] = id end
    end
    table.sort(out)
    while #out > cap do table.remove(out) end
    return out
end

Ledger.OFFICER_RETRY = 60
Ledger.OFFICER_TRIES = 3

local officerTries = 0

function Ledger:AskOfficerText(now, retry)
    if officerAskTimer then return end
    if not retry then officerTries = 0 end
    officerAskTimer = true
    C_Timer.After(now and 1 or Ledger.OFFICER_ASK_WAIT, function()
        officerAskTimer = nil
        local led = store()
        if not led or officerKnown() ~= true then return end
        local ids = Ledger._hiddenIds(led.entries, Ledger.MAX_BLOCKED)
        if #ids == 0 then return end
        ns.Comm:Send("LEDGER_OASK", { ids = ids }, "GUILD", nil, "BULK")
        officerTries = officerTries + 1
        if officerTries < Ledger.OFFICER_TRIES then
            C_Timer.After(Ledger.OFFICER_RETRY, function() Ledger:AskOfficerText(true, true) end)
        end
    end)
end

local function fromOfficer(sender)
    return type(sender) == "string" and officerKnown() == true and Ledger:IsOfficerKey(sender)
end

local function onOfficerEntries(payload, sender, channel)
    if type(payload.e) ~= "table" then return end
    local trusted = fromOfficer(sender)
    if not trusted and not (channel == "WHISPER" and officerKnown() == true) then return end
    local led = store()
    if not led then return end
    local rank = rankOf(sender)
    local officerRank = officerRankNow()
    Ledger:Batch(function()
        for i = 1, math.min(#payload.e, Ledger.MAX_BATCH) do
            local e = payload.e[i]
            if type(e) == "table" and type(e.a) == "string" and type(e.s) == "number" and type(e.k) == "string"
                and (trusted or e.a == sender) then
                officerSent[e.a .. "#" .. e.s] = GetTime()
                local vouched = e.a ~= sender and Ledger._vouched(e, rank, officerRank)
                Ledger:Store(e, e.a == sender or vouched, vouched)
            end
        end
    end)
end

local function onOfficerAsk(payload, sender)
    if type(payload.ids) ~= "table" or type(sender) ~= "string" or not Ledger:IsOfficerKey(sender) then return end
    local officer = officerKnown() == true
    local want = {}
    for i = 1, math.min(#payload.ids, Ledger.MAX_BLOCKED) do
        if type(payload.ids[i]) == "string" then want[#want + 1] = payload.ids[i] end
    end
    if #want == 0 then return end
    local asked = GetTime()
    local span = Ledger.OFFICER_ANSWER_MAX - Ledger.OFFICER_ANSWER_MIN
    C_Timer.After(Ledger.OFFICER_ANSWER_MIN + math.random() * span, function()
        local led = store()
        if not led then return end
        local list = {}
        for _, id in ipairs(want) do
            local e = led.entries[id]
            local last = officerSent[id]
            if e and not (last and (last >= asked or GetTime() - last < Ledger.OFFICER_RESEND)) then
                list[#list + 1] = e
            end
        end
        if officer then Ledger:SendOfficerText(list) else Ledger:SendOwnText(list, sender) end
    end)
end

function Ledger._purgePrivate(entries, me)
    local n = 0
    for id, e in pairs(entries) do
        local cut = e.a == me and e or Ledger._redact(e)
        if cut ~= e then
            entries[id] = cut
            n = n + 1
        end
    end
    return n
end

function Ledger:PurgePrivate()
    local led = store()
    if not led or officerKnown() ~= false then return 0 end
    local n = Ledger._purgePrivate(led.entries, ns:PlayerKey())
    if n > 0 then self:Changed() end
    return n
end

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

function Ledger._rollsOf(text)
    local out = {}
    for key, spec, roll, count in tostring(text or ""):gmatch("([^,;]+),(%a+),(%d+),(%d+)") do
        out[#out + 1] = { key = key, spec = spec, roll = tonumber(roll), count = tonumber(count) }
    end
    return out
end

function Ledger:NightSet(evId)
    return self:State().nightSet[evId] or { bench = {}, pull = {} }
end

function Ledger:IsOptional(evId)
    local opt = self:State().optional
    return evId ~= nil and opt ~= nil and opt[evId] == true
end

function Ledger:MayMarkOptional(evId, key)
    key = key or ns:PlayerKey()
    local st = self:State()
    local teamId, at, ev = eventInfo(st, evId)
    if not at then return false end
    if self:IsOfficerKey(key) or (ev and ev.by == key) or (teamId and runsTeam(st, teamId, key)) then return true end
    return Ledger._allowed(st, "fixatt", key, teamId)
end

function Ledger:LogLink(evId)
    local wcl = self:State().wcl
    return wcl and wcl[evId] or nil
end

function Ledger:MayRun(evId, key)
    key = key or ns:PlayerKey()
    local officer = function(k) return self:IsOfficerKey(k) end
    return evId ~= nil and (officer(key) or mayRun(self:State(), evId, key, officer))
end

function Ledger:MaySetLogs(evId, key)
    local st = self:State()
    key = key or ns:PlayerKey()
    return maySetLogs(st, evId, key, function(k) return self:IsOfficerKey(k) end)
end

function Ledger:Fills(evId)
    return self:State().fills[evId] or {}
end

function Ledger:Run(evId)
    return self:State().runs[evId]
end

function Ledger:LootSeen(ev)
    return Ledger._lootSeen(self:State(), ev)
end

function Ledger:CanRecord(ev)
    return self:MayRun(ev.id) and not self:Run(ev.id) and not ev.cancelled
        and self:Now() >= ev.at + (ev.len or 180) * 60
end

local markCache = setmetatable({}, { __mode = "k" })

function Ledger:Marks(evId)
    local st = self:State()
    local held = markCache[st]
    if not held or held.gen ~= st.gen then
        held = { gen = st.gen, marks = {} }
        markCache[st] = held
    end
    local marks = held.marks
    if marks[evId] == nil then marks[evId] = Ledger._marks(st, evId) or false end
    return marks[evId] or nil
end

function Ledger:Attendance(key, teamId)
    local st = self:State()
    local attended, counted = 0, 0
    for evId in pairs(st.runs) do
        local evTeam = eventInfo(st, evId)
        if not teamId or evTeam == teamId then
            local m = (self:Marks(evId) or {})[key]
            if m and not (m.mark == "absent" and (m.excused or st.optional[evId])) then
                counted = counted + 1
                if m.mark ~= "absent" then attended = attended + 1 end
            end
        end
    end
    return attended, counted
end

function Ledger:Loot()
    local out = {}
    for _, item in pairs(self:State().loot) do out[#out + 1] = item end
    table.sort(out, function(x, y)
        if x.at ~= y.at then return x.at > y.at end
        return x.id > y.id
    end)
    return out
end

function Ledger:Crafts()
    local out = {}
    for _, c in pairs(self:State().crafts) do out[#out + 1] = c end
    table.sort(out, function(x, y) return x.n > y.n end)
    return out
end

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

function Ledger.InGuild(key)
    local Roster = ns.Roster
    if not Roster or type(key) ~= "string" then return false end
    local m = Roster:Get(ns:SameKey(key))
    return m ~= nil and not m.left
end

local function shownPug(key)
    return key ~= UNKNOWNOBJECT and key ~= "Unknown" and not Ledger.InGuild(key)
end

function Ledger:Pugs()
    local st = self:State()
    local out = {}
    for key, p in pairs(st.pugs) do
        if shownPug(key) then
            local runs = {}
            for evId, r in pairs(p.runs) do
                local teamId, at, ev = eventInfo(st, evId)
                local team = teamId and st.teams[teamId]
                local raid
                if not ev and teamId and at then
                    for _, night in ipairs(Ledger._nights(st, teamId, math.floor(at / Ledger.DAY), 1)) do
                        if night.id == evId then raid = night.raid end
                    end
                end
                runs[#runs + 1] = { ev = evId, at = at or 0, role = r.role, team = teamId,
                    name = (ev and ev.name) or raid or (team and team.name) or nil }
            end
            table.sort(runs, function(x, y) return x.at > y.at end)
            local signs, missed = {}, {}
            local now = self:Now()
            for evId, sg in pairs(p.signs or {}) do
                local teamId, at, ev = eventInfo(st, evId)
                if at and not p.runs[evId] and not (ev and ev.cancelled) then
                    local team = teamId and st.teams[teamId]
                    local item = { ev = evId, at = at, role = sg.role, team = teamId, by = sg.by,
                        name = (ev and ev.name) or (team and team.name) or nil }
                    if now < at + ((ev and ev.len) or 180) * 60 then
                        signs[#signs + 1] = item
                    elseif st.runs[evId] then
                        missed[#missed + 1] = item
                    end
                end
            end
            table.sort(signs, function(x, y) return x.at < y.at end)
            table.sort(missed, function(x, y) return x.at > y.at end)
            local last = runs[1] and runs[1].at or 0
            if signs[#signs] and signs[#signs].at > last then last = signs[#signs].at end
            out[#out + 1] = { key = key, class = p.class, note = p.note, noteBy = p.noteBy, noteAt = p.noteAt,
                spec = p.spec or p.auto, specAuto = p.spec == nil and p.auto ~= nil, prof = p.prof,
                runs = runs, signs = signs, missed = missed, last = last }
        end
    end
    table.sort(out, function(x, y)
        if x.last ~= y.last then return x.last > y.last end
        return x.key < y.key
    end)
    return out
end

function Ledger:SignedPugs(evId)
    local out = {}
    for key, p in pairs(self:State().pugs) do
        local sg = p.signs and p.signs[evId]
        if sg and shownPug(key) then
            out[#out + 1] = { key = key, class = p.class, spec = p.spec or p.auto, role = sg.role, by = sg.by }
        end
    end
    table.sort(out, function(x, y) return x.key < y.key end)
    return out
end

function Ledger:IsPug(key)
    key = ns:SameKey(key)
    return self:State().pugs[key] ~= nil and shownPug(key)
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

function Ledger:BankNotes()
    return self:State().bankNotes
end

function Ledger:GameOn(name)
    if not (IsInGuild and IsInGuild()) then return true end
    local off = self:State().gamesOff or {}
    if off.page and name ~= "ai" then return false end
    return not off[name]
end

function Ledger:PageOn(page)
    if not Ledger.OPT_IN_PAGES[page] then return true end
    if not (IsInGuild and IsInGuild()) then return false end
    return self:State().pagesOn[page] == true
end

function Ledger:PokerGames()
    local st = self:State()
    if not st.countedPoker then st.countedPoker = Ledger._countedPoker(st) end
    local out = {}
    for _, g in ipairs(st.countedPoker) do out[#out + 1] = g end
    table.sort(out, function(x, y) return x.at > y.at end)
    return out
end

function Ledger:DeathrollGames()
    local out = Ledger._countedDeathroll(self:State())
    table.sort(out, function(x, y) return x.at > y.at end)
    return out
end

function Ledger:UnsignedGames(me)
    local st = self:State()
    local out = {}
    local function open(g, list)
        return g.host ~= me and ((g.at or 0) >= Ledger.SIGN_FROM or g.late) and not (st[list][g.id] or {})[me]
    end
    for _, g in pairs(st.poker) do
        local net = ("," .. tostring(g.players or "")):match("," .. me:gsub("(%W)", "%%%1") .. "=(%-?%d+)")
        if net and open(g, "pokerOk") then out[#out + 1] = { kind = "pk.ok", game = g, net = tonumber(net) } end
    end
    for _, g in pairs(st.deathroll) do
        local owed = 0
        for key, amount in tostring(g.owe or ""):gmatch("([^,>]+)>[^,:]+:(%d+)") do
            if key == me then owed = owed + tonumber(amount) end
        end
        if owed > 0 and open(g, "drOk") then out[#out + 1] = { kind = "dr.ok", game = g, owed = owed } end
    end
    return out
end

function Ledger._trialsOnJoin(st)
    if st.trialJoin ~= nil then return st.trialJoin == 1 end
    return next(st.trials) ~= nil
end

function Ledger:TrialsOnJoin()
    return Ledger._trialsOnJoin(self:State())
end

function Ledger:Moves(key)
    return key and self:State().moves[key] or {}
end

function Ledger:AllMoves() return self:State().moves end

function Ledger:InviterOf(key)
    local inv = key and self:State().inviters[key]
    return inv and inv.by, inv and inv.at
end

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
function Ledger:MemberNote(key) return self:State().mnotes[key] end
function Ledger:OfficerNote(key) return self:State().onotes[key] end
function Ledger:Wishes(key) return self:State().wishes[key] or {} end
function Ledger:Needs(key) return self:State().needs[key] end
function Ledger:Seen(zone) return self:State().seen[zone] end
function Ledger:AllNeeds() return self:State().needs end
function Ledger:Reserves(evId) return self:State().reserves[evId] or {} end
function Ledger:Publisher() return self:State().publisher end
function Ledger:HardReserves(teamId) return teamId and self:State().hardres[teamId] or {} end
function Ledger:HardReserve(teamId, itemId)
    return teamId and itemId and (self:State().hardres[teamId] or {})[itemId] or nil
end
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
function Ledger:GuildUsesDKP() return self:State().lootRule.rule == "dkp" end
function Ledger:ActAllowed(act, col) return Ledger._actAllowed(self:State(), act, col) end
function Ledger:Allowed(act, key, teamId) return Ledger._allowed(self:State(), act, key or ns:PlayerKey(), teamId) end
function Ledger:PageAllowed(page, col) return Ledger._pageAllowed(self:State(), page, col) end

function Ledger._pageColumns(st, key, officer)
    if officer then
        local out = {}
        for id, r in pairs(st.oroles) do
            if r.holder == key then out[#out + 1] = id end
        end
        return out, #out == 0
    end
    local t = st.trials[key]
    local onTeam, leading = false, false
    for _, team in pairs(st.teams) do
        if leads(team, key) then leading = true end
        if team.members[key] then onTeam = true end
    end
    local out = { (t and (t.st == "running" or t.st == "declined")) and "trial" or onTeam and "raider" or "member" }
    if leading then out[#out + 1] = "lead" end
    return out, false
end

function Ledger:MaySeePage(page, key)
    if not self:PageOn(page) then return false end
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

function Ledger:StartWindow() return startWindow(self:State()) end
function Ledger:InactiveDays() return self:State().inactiveDays or 30 end
function Ledger:MasterLootRemind() return self:State().mlRemind or 2 end

function Ledger:TeamLogOpen(team)
    return team and team.logOpen or self:State().teamLogs or "leaders"
end

function Ledger:AnswerFor(ev, key)
    return Ledger._answerFor(self:State(), ev, key or ns:PlayerKey())
end

function Ledger:AnswerCounts(ev)
    local st = self:State()
    local team = ev.team and st.teams[ev.team]
    local keys, out = {}, {}
    for key in pairs(team and team.members or {}) do keys[key] = true end
    for key in pairs(st.answers[ev.id] or {}) do keys[key] = true end
    for key in pairs(keys) do
        local ans = Ledger._answerFor(st, ev, key)
        if ans then out[ans] = (out[ans] or 0) + 1 end
    end
    return out
end

function Ledger:TeamRole(teamId, key)
    return teamRole(self:State(), teamId, key or ns:PlayerKey())
end

function Ledger:IsCoLeader(teamId, key)
    local team = self:State().teams[teamId]
    key = key or ns:PlayerKey()
    return team ~= nil and team.leader ~= key and leads(team, key)
end

function Ledger:LeadsTeam(teamId, key)
    local team = self:State().teams[teamId]
    return team ~= nil and leads(team, key or ns:PlayerKey())
end

function Ledger:RunsTeam(teamId, key)
    return runsTeam(self:State(), teamId, key or ns:PlayerKey())
end

function Ledger:CanCreateEvents(key)
    key = key or ns:PlayerKey()
    return self:IsOfficerKey(key) or leadsAnyTeam(self:State(), key)
end

local idCount = 0
function Ledger:NewId(prefix)
    idCount = idCount + 1
    return (prefix or "x") .. string.format("%x%x%03x", GetServerTime() % 0x1000000, idCount % 0x1000,
        math.random(0, 0xfff))
end

local preCheck
function Ledger:OnInit()
    ns.Comm:Register("LEDGER", onEntries)
    ns.Comm:Register("LEDGER_SUM", onSummary)
    preCheck = ns.Comm:PreCheck("LEDGER_HI", function() return Ledger:TopHash() end,
        function() Ledger:SendSummary() end,
        function(sender, since) return (summaryHeard[sender] or -math.huge) >= since end)
    ns.Comm:Register("LEDGER_O", onOfficerEntries)
    ns.Comm:Register("LEDGER_OASK", onOfficerAsk)
    ns.RegisterCallback(self, "NEWER_VERSION", function() Ledger:SchemaWitnesses() end)
    local ranks, witnessed = {}, false
    ns.RegisterCallback(self, "ROSTER_UPDATED", function()
        local g = ns:GuildData()
        if not witnessed and g and g.members and next(g.members) then
            witnessed = true
            Ledger:SchemaWitnesses()
        end
        local changed = Ledger._noteRanks(store(), g and g.members)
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
            rankDirty = true
            self:Changed()
            self:RecordRanks()
            local officer = officerKnown()
            if officer == false then
                self:PurgePrivate()
            elseif officer then
                self:AskOfficerText()
            end
        end
    end)
end

Ledger.RANK_CHANGES_KEPT = 6

function Ledger._noteRanks(led, members)
    if not led then return false end
    led.rankSeen = led.rankSeen or {}
    local changed, at = false, nil
    for key, m in pairs(members or {}) do
        if not m.left and type(m.rankIndex) == "number" then
            local list = led.rankSeen[key] or {}
            local last = list[#list]
            if not last or last[1] ~= m.rankIndex then
                at = at or Ledger._stamp(led)
                list[#list + 1] = { m.rankIndex, at }
                while #list > Ledger.RANK_CHANGES_KEPT do table.remove(list, 1) end
                led.rankSeen[key] = list
                changed = true
            end
        end
    end
    return changed
end

function Ledger._demotions(held, members, mine)
    local out = {}
    for key, r in pairs(members) do
        if held[key] ~= nil and held[key] > mine and r > held[key] then out[key] = r end
    end
    return out
end

Ledger.RANK_WAIT = 5
Ledger.RANK_WAIT_OFFICER = 10

local rankTimer
function Ledger:RecordRanks()
    if rankTimer then return end
    rankTimer = true
    local me0 = ns:PlayerKey()
    local wait = Ledger.RANK_WAIT
    if not (me0 and rankOf(me0) == 0) then wait = wait + Ledger.RANK_WAIT_OFFICER * (1 + math.random()) end
    C_Timer.After(wait, function()
        rankTimer = nil
        local me = ns:PlayerKey()
        local mine = me and rankOf(me)
        if mine == nil or (mine ~= 0 and not self:IsOfficerKey(me)) then return end
        local g = ns:GuildData()
        local members = {}
        for key, m in pairs(g and g.members or {}) do
            if not m.left and type(m.rankIndex) == "number" then members[key] = m.rankIndex end
        end
        local held = self:State().ranks
        if mine ~= 0 then members = Ledger._demotions(held, members, mine) end
        local list = {}
        for _, chunk in ipairs(Ledger._rankChanges(held, members)) do
            list[#list + 1] = { "rank", { r = chunk } }
        end
        if #list > 0 then self:AddMany(list) end
    end)
end

function Ledger:OwnWaiting()
    local led = store()
    local me = ns:PlayerKey()
    local list = {}
    if not led or not me then return list end
    for _, e in pairs(led.entries) do
        if e.a == me and e.prov and not e.x and e.s < Ledger.BOT_SEQ and not Ledger.UNVOIDABLE[e.k] then
            list[#list + 1] = e
        end
    end
    table.sort(list, Ledger._before)
    return list
end

function Ledger:KeepOwn()
    if ns.Comm.receiveOnly then
        self:RefuseStale()
        return 0
    end
    local list = self:OwnWaiting()
    if #list == 0 then return 0 end
    for _, e in ipairs(list) do
        e.prov = nil
        if e.k == "guild.set" or e.k == "rank" then rankDirty = true end
    end
    self:Changed()
    self:Broadcast(list)
    self:SendOfficerText(list)
    return #list
end

function Ledger._topHash(sum)
    local h, n = 0, 0
    for k, s in pairs(sum) do
        h = ns.Comm.MixHash(h, k, s[1], s[2], s[3])
        n = n + s[2]
    end
    return h, n
end

function Ledger:TopHash()
    local led = store()
    if not led then return nil end
    return Ledger._topHash(Ledger._summary(led.entries))
end

Ledger.STALE_WITNESS_DAYS = 14

function Ledger:SchemaWitnesses()
    local led = store()
    if not led then return 0 end
    local since, seen, n = self:Now() - Ledger.STALE_WITNESS_DAYS * Ledger.DAY, {}, 0
    for _, e in pairs(led.entries) do
        if e.x and not e.prov and e.t >= since and not seen[e.a] then
            seen[e.a] = true
            n = n + 1
            ns.Comm:SchemaWitness(e.a)
        end
    end
    return n
end

function Ledger:LightCheckDue()
    local led = store()
    if not led or not ns.Comm:LightLoad() then return false end
    if #Ledger._blocked(led.entries) > 0 or #self:DoubtsDue() > 0 then return false end
    return true
end

function Ledger:SendLogin()
    if preCheck and self:LightCheckDue() then return preCheck.Send() end
    return self:SendSummary()
end

function Ledger:MayVoid(id)
    local led = store()
    local me = ns:PlayerKey()
    local e = led and type(id) == "string" and led.entries[id]
    if not e or e.prov or not Ledger._voidable(e) or not self:IsOfficerKey(me) then return false end
    if self:State().voided[id] then return false end
    if GM_KINDS[e.k] then return rankOf(me) == 0 end
    return true
end

function Ledger:Void(id, why)
    if not self:MayVoid(id) then return false end
    why = type(why) == "string" and strtrim(why) or ""
    return self:Add("void", { id = id, why = why ~= "" and why:sub(1, 120) or nil })
end

local function canon(v, out)
    if type(v) ~= "table" then
        out[#out + 1] = type(v):sub(1, 1) .. tostring(v)
        return
    end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(x, y) return tostring(x) < tostring(y) end)
    out[#out + 1] = "{"
    for _, k in ipairs(keys) do
        out[#out + 1] = tostring(k) .. "="
        canon(v[k], out)
        out[#out + 1] = ";"
    end
    out[#out + 1] = "}"
end

function Ledger._digest(e)
    local w = Ledger._redact(e)
    local out = { tostring(w.k), "|", tostring(w.t), "|" }
    canon(w.d, out)
    local text = table.concat(out)
    local h1, h2 = 5381, 2166136261
    for i = 1, #text do
        local b = text:byte(i)
        h1 = (h1 * 33 + b) % 4294967296
        h2 = (h2 * 65599 + b) % 4294967291
    end
    return string.format("%08x%08x", h1, h2)
end

Ledger.RESYNC_KEEP = 14 * 86400

function Ledger._resync(led, me, now)
    local memo = {}
    local old = led.resync
    if type(old) == "table" and type(old.memo) == "table" and now - (old.at or 0) < Ledger.RESYNC_KEEP then
        memo = old.memo
    end
    local dropped = 0
    for id, e in pairs(led.entries) do
        if e.a ~= me then
            memo[id] = { e.seen, e.v or nil, Ledger._digest(e), e.prov or nil }
            led.entries[id] = nil
            dropped = dropped + 1
        end
    end
    led.resync = { at = now, memo = memo }
    return dropped
end

function Ledger._recall(led, id, e, now)
    local rs = led.resync
    if type(rs) ~= "table" or type(rs.memo) ~= "table" then return nil end
    if now - (rs.at or 0) >= Ledger.RESYNC_KEEP then
        led.resync = nil
        return nil
    end
    local back = rs.memo[id]
    if type(back) ~= "table" or back[3] ~= Ledger._digest(e) then return nil end
    rs.memo[id] = nil
    return { back[1], back[2], not back[4] }
end

function Ledger:Resync()
    local led = store()
    local me = ns:PlayerKey()
    if not led or not me then return nil end
    local n = Ledger._resync(led, me, self:Now())
    heardIds, askedAbout, sentAt, vouchedAt, vouchedCount, officerSent = {}, {}, {}, {}, 0, {}
    answerFor, answerPartial, answering = nil, nil, nil
    lastCatchUp, pushedAt = nil, nil
    rankDirty = true
    self:Changed()
    self:SendSummary()
    return n
end

function Ledger:OnLogin()
    loginAt = self:Now()
    self:SchemaWitnesses()
    local tries = 0
    local function send()
        tries = tries + 1
        if not Ledger:SendLogin() and tries < Ledger.SUMMARY_TRIES then
            C_Timer.After(Ledger.SUMMARY_DELAY_MIN, send)
        end
    end
    C_Timer.After(math.random(Ledger.SUMMARY_DELAY_MIN, Ledger.SUMMARY_DELAY_MAX), send)
end

Ledger._newState = newState
Ledger._apply = APPLY
