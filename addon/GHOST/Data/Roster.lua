-- Roster joins two sources into one list of members. The game's guild roster says who is in the guild, their
-- rank, level, notes and whether they are online. Each member's own copy of GHOST adds a report with item
-- level, professions, gear and alts. Reports are kept per guild in the saved data, so a member who is offline
-- still shows what they last reported.
--
-- Members pass reports to each other so that a player who logs in late still sees everyone, including what members
-- who are offline last reported. On login the copy sends HELLO with a digest of what it holds. Peers that hold
-- something newer each answer with a small OFFER, the asker picks one of them with PULL, and only that peer sends the
-- reports, a few at a time at BULK priority. Choosing one peer keeps ten guildmates from all answering the same login
-- with the same data.
--
-- Addon whispers between Forever's "First Surname" names did not arrive in the first two-player test, so OFFER, PULL
-- and SYNC go on the guild channel, addressed with to. Copies that heard a SYNC meant for someone else keep any report
-- in it that is newer than theirs. A HELLO without g comes from an older copy, which is still answered by whisper.
--
-- The functions whose names start with an underscore touch no game API, so the test harness can call them.

local ADDON, ns = ...

local Roster = ns:NewModule("Roster")

-- A digest larger than this is cut off when it arrives, since no guild is that big and a hostile message could
-- otherwise make the copy compare a huge table.
Roster.MAX_DIGEST = 1200
Roster.BATCH = 3
Roster.OFFER_DELAY_MIN = 1
Roster.OFFER_DELAY_MAX = 6
Roster.OFFER_WINDOW = 3
Roster.OFFER_COOLDOWN = 120
Roster.HELLO_DELAY_MIN = 5
-- A member who left is kept this long, for the pages that show who left.
Roster.LEFT_KEEP = 90 * 86400
Roster.HELLO_DELAY_MAX = 15
Roster.REFRESH = 60
Roster.MAX_SESSIONS = 2
-- A report stamped further ahead than this is refused, so that a wrong clock cannot pin an old report in place.
Roster.MAX_FUTURE = 300

local function isSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) and true or false
end

local function now()
    return GetServerTime and GetServerTime() or time()
end

------------------------------------------------------------------------------------------------------------
-- Pure functions
------------------------------------------------------------------------------------------------------------

local function str(value, maxLen)
    if type(value) ~= "string" or value == "" or #value > maxLen then return nil end
    return value
end

local function num(value, lo, hi)
    if type(value) ~= "number" or value ~= value or value < lo or value > hi then return nil end
    return value
end

-- A key is "Name-Realm" on clients that have realms, and on Forever the full name with no dash at all.
local function isKey(value)
    if str(value, 64) == nil then return false end
    if ns:Realm() then return value:find("^[^%-]+%-.+$") ~= nil end
    return not value:find("-", 1, true)
end
Roster._isKey = isKey

-- Keys follow Core's NameKey: "Name-Realm" where the client has realms, and the full name alone on Forever.
function Roster._normalizeKey(name, realm)
    return ns:NameKey(name, realm or false)
end

-- Sanitize copies only the fields GHOST knows, with types and sizes checked, because a report comes from
-- another player's client and is stored in the saved data. It returns nil when the report is unusable.
function Roster._sanitize(report)
    if type(report) ~= "table" or not isKey(report.key) then return nil end
    local updated = num(report.updated, 0, 4e9)
    if not updated then return nil end
    local clean = {
        key = report.key,
        updated = updated,
        class = str(report.class, 20),
        level = num(report.level, 1, 200),
        ilvl = num(report.ilvl, 0, 2000),
        ver = str(report.ver, 32),
    }
    if clean.class and not clean.class:find("^[A-Z_]+$") then clean.class = nil end
    if type(report.prof) == "table" then
        local list = {}
        for i = 1, math.min(#report.prof, 8) do
            local p = report.prof[i]
            if type(p) == "table" and str(p.name, 40) then
                list[#list + 1] = { name = p.name, skill = num(p.skill, 0, 1000), max = num(p.max, 0, 1000) }
            end
        end
        if #list > 0 then clean.prof = list end
    end
    if type(report.rec) == "table" then
        local rec, profs = {}, 0
        for prof, ids in pairs(report.rec) do
            if profs >= 6 then break end
            if str(prof, 40) and type(ids) == "table" then
                local list = {}
                for i = 1, math.min(#ids, 800) do
                    local id = num(ids[i], -10000000, 10000000)
                    if id and id ~= 0 then list[#list + 1] = math.floor(id) end
                end
                if #list > 0 then
                    rec[prof] = list
                    profs = profs + 1
                end
            end
        end
        if profs > 0 then clean.rec = rec end
    end
    if type(report.gear) == "table" then
        local gear, any = {}, false
        for slot = 1, 19 do
            local link = str(report.gear[slot], 400)
            if link and link:find("|Hitem:", 1, true) then
                gear[slot] = link
                any = true
            end
        end
        if any then clean.gear = gear end
    end
    if isKey(report.main) and report.main ~= report.key then clean.main = report.main end
    if type(report.alts) == "table" then
        local alts = {}
        for i = 1, math.min(#report.alts, 30) do
            if isKey(report.alts[i]) then alts[#alts + 1] = report.alts[i] end
        end
        if #alts > 0 then clean.alts = alts end
    end
    if type(report.dc) == "string" and #report.dc <= 40 and report.dc:find("^[^|]+$") then clean.dc = report.dc end
    if ns.Ledger._snowflake(report.did) then clean.did = report.did end
    return clean
end

-- Merge decides whether an incoming report replaces the stored one and returns what to store, or nil to keep
-- the old one. A report that comes straight from its own member beats anything relayed, even a relayed copy
-- with a later stamp, because only the member can speak for themselves. A relayed report is taken only when it
-- is strictly newer, and it stays marked relayed.
function Roster._merge(existing, incoming, direct, nowTime)
    if type(incoming) ~= "table" or type(incoming.updated) ~= "number" then return nil end
    if nowTime and incoming.updated > nowTime + Roster.MAX_FUTURE then return nil end
    if direct then
        if existing and not existing.relayed and existing.updated >= incoming.updated then return nil end
        incoming.relayed = nil
        return incoming
    end
    if existing and existing.updated >= incoming.updated then return nil end
    incoming.relayed = true
    return incoming
end

-- The digest maps each key to the stamp of the report held for it.
function Roster._digest(reports)
    local digest = {}
    for key, report in pairs(reports) do
        if type(report.updated) == "number" then digest[key] = report.updated end
    end
    return digest
end

-- A digest from another player is checked like any other incoming data and cut to MAX_DIGEST entries.
function Roster._cleanDigest(digest)
    local clean, count = {}, 0
    if type(digest) ~= "table" then return clean end
    for key, stamp in pairs(digest) do
        if count >= Roster.MAX_DIGEST then break end
        if isKey(key) and type(stamp) == "number" then
            clean[key] = stamp
            count = count + 1
        end
    end
    return clean
end

-- NewerThan lists the keys whose report here is newer than the one in the digest, newest first, and also
-- returns the newest stamp among them.
function Roster._newerThan(reports, digest)
    local keys, newest = {}, 0
    for key, report in pairs(reports) do
        local theirs = digest[key]
        if type(report.updated) == "number" and (not theirs or report.updated > theirs) then
            keys[#keys + 1] = key
            if report.updated > newest then newest = report.updated end
        end
    end
    table.sort(keys, function(a, b) return reports[a].updated > reports[b].updated end)
    return keys, newest
end

-- Retail's GetGuildRosterLastOnline gives years, months, days and hours. A month is counted as 30 days and a
-- year as 365, which is close enough for "3 days ago".
function Roster._lastOnlineSeconds(years, months, days, hours)
    if not (years or months or days or hours) then return nil end
    return ((years or 0) * 365 + (months or 0) * 30 + (days or 0)) * 86400 + (hours or 0) * 3600
end

-- The game's guild event log keeps the guild's recent joins, leaves and removals with how long ago each was, in
-- years, months, days and hours, whether or not anyone with GHOST was online at the time. ReadEventLog turns its
-- entries, each { type, player1, player2, rank, years, months, days, hours }, into { kind, key, by, at } with kind
-- joined, left or removed. An invite is left out, since the join that follows it is what counts.
function Roster._readEventLog(entries, realm, nowTime)
    local out = {}
    for _, e in ipairs(entries) do
        local kind, who, by
        if e[1] == "join" then
            kind, who = "joined", e[2]
        elseif e[1] == "quit" then
            kind, who = "left", e[2]
        elseif e[1] == "remove" then
            kind, who, by = "removed", e[3], e[2]
        end
        local key = kind and type(who) == "string" and not isSecret(who) and Roster._normalizeKey(who, realm)
        if key then
            local ago = Roster._lastOnlineSeconds(e[5], e[6], e[7], e[8]) or 0
            out[#out + 1] = { kind = kind, key = key, at = nowTime - ago,
                by = type(by) == "string" and not isSecret(by) and Roster._normalizeKey(by, realm) or nil }
        end
    end
    return out
end

-- The log only gives times to the hour, and reading it again an hour later shifts every entry by up to an hour,
-- so an entry with the same kind and member as a kept one within this many seconds is the same event.
Roster.EVENT_SLACK = 2 * 3600
Roster.MAX_EVENTS = 300

-- MergeEvents adds the entries of a fresh read that are not already kept, keeps the list newest first, and cuts
-- it to MAX_EVENTS. The kept list outlives the game's log, which holds only its latest entries.
function Roster._mergeEvents(kept, fresh)
    local changed = false
    for _, e in ipairs(fresh) do
        local seen = false
        for _, k in ipairs(kept) do
            if k.kind == e.kind and k.key == e.key and math.abs(k.at - e.at) <= Roster.EVENT_SLACK then
                seen = true
                break
            end
        end
        if not seen then
            kept[#kept + 1] = e
            changed = true
        end
    end
    table.sort(kept, function(a, b) return a.at > b.at end)
    for i = #kept, Roster.MAX_EVENTS + 1, -1 do kept[i] = nil end
    return changed
end

-- RowFromRoster turns the values of retail's GetGuildRosterInfo into a row. Their order is name, rank name,
-- rank index, level, class display name, zone, public note, officer note, online, status, class file, and more
-- that GHOST does not read.
function Roster._rowFromRoster(realm, name, rank, rankIndex, level, _, zone, note, officerNote, online, _,
                               classFile)
    if isSecret(name) then return nil end
    local key = Roster._normalizeKey(name, realm)
    if not key then return nil end
    return {
        key = key,
        name = key:match("^([^%-]+)"),
        gameName = name,
        rank = type(rank) == "string" and rank or nil,
        rankIndex = type(rankIndex) == "number" and rankIndex or nil,
        level = type(level) == "number" and level or nil,
        class = type(classFile) == "string" and classFile or nil,
        zone = type(zone) == "string" and zone ~= "" and zone or nil,
        note = type(note) == "string" and note or "",
        officerNote = type(officerNote) == "string" and officerNote or nil,
        online = online and true or false,
    }
end

-- ApplyScan folds a scan of the game's roster into the saved member list and returns true when anything
-- changed. Officer notes, online state and zone are left out of the saved list on purpose, because they are
-- live facts and officer notes must not sit in a member's saved file. A member missing from a complete scan is
-- marked left rather than deleted, and one who comes back is marked present again.
function Roster._applyScan(members, rows, complete, nowTime)
    local seen, changed = {}, false
    -- The first scan of a guild finds everyone at once, so only members who turn up after it count as joining.
    local known = next(members) ~= nil
    for _, row in ipairs(rows) do
        seen[row.key] = true
        local m = members[row.key]
        if not m then
            m = { joinedAt = known and nowTime or nil }
            members[row.key] = m
            changed = true
        end
        for _, field in ipairs({ "name", "rank", "rankIndex", "level", "class", "note" }) do
            if m[field] ~= row[field] then
                m[field] = row[field]
                changed = true
            end
        end
        if m.left then
            m.left, m.leftAt, m.joinedAt = nil, nil, nowTime
            changed = true
        end
        if row.online then
            m.lastOnlineAt = nowTime
        elseif row.lastOnline then
            m.lastOnlineAt = nowTime - row.lastOnline
        end
    end
    if complete and #rows > 0 then
        for key, m in pairs(members) do
            if not seen[key] and not m.left then
                m.left, m.leftAt = true, nowTime
                changed = true
            end
        end
    end
    return changed
end

-- Expire forgets members who left the guild more than keep seconds ago, with their reports, so the saved file
-- stops growing with every departure.
function Roster._expire(members, reports, nowTime, keep)
    local dropped = false
    for key, m in pairs(members) do
        if m.left and m.leftAt and nowTime - m.leftAt > keep then
            members[key] = nil
            if reports then reports[key] = nil end
            dropped = true
        end
    end
    return dropped
end

-- BuildRecord makes the record the UI reads, in the shape the data contract describes. member is the saved
-- entry, live is this session's row from the game (or nil), and report is the member's last report (or nil).
function Roster._buildRecord(key, member, live, report, canSeeOfficer, nowTime)
    member = member or {}
    local record = {
        key = key,
        name = member.name or key:match("^([^%-]+)"),
        class = member.class or (report and report.class),
        level = member.level or (report and report.level),
        rank = member.rank,
        rankIndex = member.rankIndex,
        online = live and live.online or false,
        zone = live and live.online and live.zone or nil,
        note = member.note or "",
        left = member.left or nil,
        leftAt = member.leftAt,
        joinedAt = member.joinedAt,
        hasGhost = report ~= nil,
    }
    if not record.online and member.lastOnlineAt and nowTime then
        record.lastOnline = math.max(0, nowTime - member.lastOnlineAt)
    end
    if canSeeOfficer and live then record.officerNote = live.officerNote end
    if report then
        record.ghostVersion = report.ver
        record.ilvl = report.ilvl
        record.gear = report.gear
        record.mainKey = report.main
        record.discord = report.dc
        record.updated = report.updated
        record.relayed = report.relayed or nil
        record.recipes = report.rec
        if report.prof then
            local list = {}
            for i, p in ipairs(report.prof) do list[i] = { name = p.name, skill = p.skill, max = p.max } end
            record.professions = list
        end
    end
    return record
end

------------------------------------------------------------------------------------------------------------
-- State
------------------------------------------------------------------------------------------------------------

local live = {}          -- key -> this session's row from the game, including officer notes
local liveGuild          -- the guild key that live belongs to
local cache              -- the records last built, cleared on every change
local firePending = false

local function store()
    local guild = ns:GuildData()
    if not guild then return nil end
    guild.reports = guild.reports or {}
    guild.members = guild.members or {}
    return guild
end

local function checkGuild()
    local key = ns:GuildKey()
    if key ~= liveGuild then
        liveGuild = key
        live = {}
        cache = nil
        Roster.version = (Roster.version or 0) + 1
    end
end

-- Changes are gathered for a fifth of a second before ROSTER_UPDATED fires, because a roster scan and a sync
-- each produce many small changes at once.
function Roster:Changed()
    cache = nil
    Roster.version = (Roster.version or 0) + 1
    if firePending then return end
    firePending = true
    C_Timer.After(0.2, function()
        firePending = false
        ns:Fire("ROSTER_UPDATED")
    end)
end

------------------------------------------------------------------------------------------------------------
-- Public API for the UI
------------------------------------------------------------------------------------------------------------

function Roster:IsOfficer()
    local fn = (C_GuildInfo and C_GuildInfo.CanViewOfficerNote) or CanViewOfficerNote
    if not fn then return false end
    local ok, can = pcall(fn)
    if not ok or isSecret(can) then return false end
    return can and true or false
end

-- GetMembers returns a fresh array of records for everyone in the guild. Members who left are included only
-- when includeLeft is true, and carry left = true.
function Roster:GetMembers(includeLeft)
    checkGuild()
    local guild = store()
    if not guild then return {} end
    if not cache then
        cache = {}
        local officer = self:IsOfficer()
        local t = now()
        for key, member in pairs(guild.members) do
            cache[#cache + 1] = Roster._buildRecord(key, member, live[key], guild.reports[key], officer, t)
        end
    end
    local list = {}
    for _, record in ipairs(cache) do
        if includeLeft or not record.left then list[#list + 1] = record end
    end
    return list
end

-- Events gives the joins, leaves and removals read from the game's guild event log since a time, newest first,
-- each { kind, key, by, at }. It returns nil while the log has never been read for this guild, so a caller can
-- fall back to the joins and leaves the roster scans noticed.
function Roster:Events(since)
    local guild = store()
    if not guild or not guild.eventLogAt then return nil end
    local list = {}
    for _, e in ipairs(guild.events or {}) do
        if not since or e.at >= since then list[#list + 1] = e end
    end
    return list
end

-- NameClass gives a member's name and class straight from the saved lists, for the many places that only colour
-- or name a member: sort comparisons and rows call it thousands of times, and a full record each time is waste.
function Roster:NameClass(key)
    local guild = key and store()
    if not guild then return nil end
    local member, report = guild.members[key], guild.reports and guild.reports[key]
    if not member and not report then return nil end
    return (member and member.name) or key:match("^([^%-]+)"), (member and member.class) or (report and report.class)
end

function Roster:Get(key)
    checkGuild()
    local guild = store()
    if not guild or not key then return nil end
    local member, report = guild.members[key], guild.reports[key]
    if not member and not report then return nil end
    return Roster._buildRecord(key, member, live[key], report, self:IsOfficer(), now())
end

-- RequestReport asks one online member for their report straight away, for a panel that has none to show.
function Roster:RequestReport(key)
    if key and live[key] and live[key].online then
        ns.Comm:Send("REPORT_REQ", {}, "WHISPER", key, "NORMAL")
    end
end

------------------------------------------------------------------------------------------------------------
-- Reports
------------------------------------------------------------------------------------------------------------

-- Accept stores one report and says whether it changed anything. direct is true only when the report came
-- from the member it describes.
function Roster:Accept(report, direct)
    local guild = store()
    if not guild then return false end
    local clean = Roster._sanitize(report)
    if not clean then return false end
    local merged = Roster._merge(guild.reports[clean.key], clean, direct, now())
    if not merged then return false end
    merged.recv = now()
    guild.reports[clean.key] = merged
    self:Changed()
    return true
end

-- The player's own report comes from Self and counts as direct.
function Roster:AcceptOwn(report)
    self:Accept(report, true)
end

local heard = {}
local function onReport(payload, sender)
    -- A REPORT is only ever sent by the member it describes, so one about somebody else is dropped.
    if payload.key ~= sender then return end
    Roster:Accept(payload, true)
    -- The first report from a member this session usually means they just logged in and have never heard ours.
    if not heard[sender] then
        heard[sender] = true
        ns:Fire("MEMBER_ARRIVED", sender)
    end
end

------------------------------------------------------------------------------------------------------------
-- Sync between members
------------------------------------------------------------------------------------------------------------

local helloSent = false
local offers, offerTimer, syncSource      -- the asker's side
local offerRoutes = {}                    -- peer -> true when its offer came on the guild channel
local promised, lastOffered = {}, {}     -- the answering side
local sessions, sessionQueue = 0, {}

function Roster:SendHello()
    local guild = store()
    if not guild then return end
    helloSent = true
    offers, syncSource = {}, nil
    ns.Comm:Send("HELLO", { dg = Roster._digest(guild.reports), g = 1 }, "GUILD", nil, "NORMAL")
end

-- ForMe says whether an OFFER, PULL or SYNC is meant for this copy: a whisper always is, and one on the guild channel
-- names its asker in to.
local function forMe(payload, channel)
    if channel == "WHISPER" then return true end
    return payload.to ~= nil and payload.to == ns.Comm:PlayerKey()
end

-- Reply sends an OFFER, PULL or SYNC to one peer by the route it understands.
local function reply(msgType, payload, peer, guildRoute, prio, onSent)
    if guildRoute then
        payload.to = peer
        return ns.Comm:Send(msgType, payload, "GUILD", nil, prio, onSent)
    end
    return ns.Comm:Send(msgType, payload, "WHISPER", peer, prio, onSent)
end

-- An answering peer waits a random moment before offering, so offers from a busy guild spread out, and offers
-- to the same asker at most once every OFFER_COOLDOWN seconds. On the guild channel every peer hears the other
-- offers, so one that hears an offer at least as large as its own before its turn stays quiet.
local heardOffer = {}
local function onHello(payload, sender)
    local guild = store()
    if not guild then return end
    local t = GetTime()
    if lastOffered[sender] and t - lastOffered[sender] < Roster.OFFER_COOLDOWN then return end
    local digest = Roster._cleanDigest(payload.dg)
    local keys, newest = Roster._newerThan(guild.reports, digest)
    if #keys == 0 then return end
    local guildRoute = payload.g == 1
    lastOffered[sender] = t
    promised[sender] = { digest = digest, expires = t + 60, guild = guildRoute }
    heardOffer[sender] = nil
    local delay = Roster.OFFER_DELAY_MIN + math.random() * (Roster.OFFER_DELAY_MAX - Roster.OFFER_DELAY_MIN)
    C_Timer.After(delay, function()
        if guildRoute and (heardOffer[sender] or 0) >= #keys then return end
        reply("OFFER", { n = #keys, newest = newest }, sender, guildRoute, "NORMAL")
    end)
end

-- The asker gathers offers for OFFER_WINDOW seconds after the first one and pulls from the peer that offers
-- the most reports.
local function choose()
    offerTimer = nil
    local best, bestN = nil, 0
    for peer, n in pairs(offers or {}) do
        if n > bestN then best, bestN = peer, n end
    end
    offers = nil
    if best then
        syncSource = best
        reply("PULL", {}, best, offerRoutes[best], "NORMAL")
    end
end

local function onOffer(payload, sender, channel)
    local n = tonumber(payload.n)
    if not n or n <= 0 then return end
    if not forMe(payload, channel) then
        -- Somebody else's offer to an asker this copy also means to answer.
        if type(payload.to) == "string" then heardOffer[payload.to] = math.max(heardOffer[payload.to] or 0, n) end
        return
    end
    if not offers or syncSource then return end
    offers[sender] = n
    offerRoutes[sender] = channel ~= "WHISPER"
    if not offerTimer then
        offerTimer = true
        C_Timer.After(Roster.OFFER_WINDOW, choose)
    end
end

-- A session sends the promised reports a few at a time. Each batch waits until the previous one has left the
-- client, which keeps the shared prefix free for calendar changes in between.
local function runSession(asker, digest, guildRoute)
    local guild = store()
    if not guild then return end
    sessions = sessions + 1
    local keys = Roster._newerThan(guild.reports, digest)
    local index = 1
    local done = false
    local function finish()
        if done then return end
        done = true
        sessions = sessions - 1
        local nextSession = table.remove(sessionQueue, 1)
        if nextSession then runSession(nextSession.asker, nextSession.digest, nextSession.guild) end
    end
    local function step()
        local batch = {}
        while #batch < Roster.BATCH and index <= #keys do
            local report = guild.reports[keys[index]]
            if report then
                local copy = {}
                for k, v in pairs(report) do
                    if k ~= "relayed" and k ~= "recv" then copy[k] = v end
                end
                batch[#batch + 1] = copy
            end
            index = index + 1
        end
        local last = index > #keys
        local sent = reply("SYNC", { r = batch, last = last or nil }, asker, guildRoute, "BULK",
            function(didSend)
                if done then return end
                if last or not didSend then finish() else C_Timer.After(1, step) end
            end)
        if not sent then finish() end
    end
    -- A message held through a long fight, or one the game refused, might never call back, so a session gives
    -- up after five minutes and frees its place.
    C_Timer.After(300, finish)
    step()
end

local function onPull(payload, sender, channel)
    if not forMe(payload, channel) then return end
    local promise = promised[sender]
    promised[sender] = nil
    if not promise or GetTime() > promise.expires then return end
    if sessions >= Roster.MAX_SESSIONS then
        sessionQueue[#sessionQueue + 1] = { asker = sender, digest = promise.digest, guild = promise.guild }
    else
        runSession(sender, promise.digest, promise.guild)
    end
end

-- A sync meant for another copy is still read: any report in it newer than the one held here is kept as relayed,
-- so one catch-up on the guild channel brings everyone who was behind up to date.
local function onSync(payload, sender, channel)
    if type(payload.r) ~= "table" then return end
    local mine = forMe(payload, channel)
    if mine and sender ~= syncSource then return end
    for i = 1, math.min(#payload.r, 10) do
        local report = payload.r[i]
        -- A report from the member it describes counts as direct even when it arrives in a sync.
        Roster:Accept(report, type(report) == "table" and report.key == sender)
    end
    if mine and payload.last then syncSource = nil end
end

------------------------------------------------------------------------------------------------------------
-- Reading the game's roster
------------------------------------------------------------------------------------------------------------

function Roster:RequestRoster()
    if not IsInGuild() then return end
    if C_GuildInfo and C_GuildInfo.GuildRoster then
        C_GuildInfo.GuildRoster()
    elseif GuildRoster then
        GuildRoster()
    end
end

function Roster:Scan()
    checkGuild()
    local guild = store()
    if not guild then return end
    local total = GetNumGuildMembers()
    if type(total) ~= "number" or total == 0 then return end
    local realm = ns:Realm()
    local officer = self:IsOfficer()
    local rows, newLive = {}, {}
    for i = 1, total do
        local row = Roster._rowFromRoster(realm, GetGuildRosterInfo(i))
        if row then
            if not row.online and GetGuildRosterLastOnline then
                row.lastOnline = Roster._lastOnlineSeconds(GetGuildRosterLastOnline(i))
            end
            if not officer then row.officerNote = nil end
            rows[#rows + 1] = row
            newLive[row.key] = row
        end
    end
    local changed = Roster._applyScan(guild.members, rows, #rows == total, now())
    if #rows == total and Roster._expire(guild.members, guild.reports, now(), Roster.LEFT_KEEP) then changed = true end
    -- Online state, zones and officer notes change without changing the saved list, so they are compared
    -- here before deciding whether the UI needs to hear about it.
    for key, row in pairs(newLive) do
        local old = live[key]
        if not old or old.online ~= row.online or old.zone ~= row.zone or old.officerNote ~= row.officerNote then
            changed = true
        end
    end
    live = newLive
    if changed then self:Changed() end

    if not helloSent then
        helloSent = true
        C_Timer.After(math.random(Roster.HELLO_DELAY_MIN, Roster.HELLO_DELAY_MAX), function() Roster:SendHello() end)
    end
end

function Roster:RequestEventLog()
    if IsInGuild() and QueryGuildEventLog then QueryGuildEventLog() end
end

function Roster:ReadEventLog()
    checkGuild()
    local guild = store()
    if not guild or not GetNumGuildEvents or not GetGuildEventInfo then return end
    local total = GetNumGuildEvents()
    if type(total) ~= "number" then return end
    local entries = {}
    for i = 1, total do entries[i] = { GetGuildEventInfo(i) } end
    guild.events = guild.events or {}
    local changed = Roster._mergeEvents(guild.events, Roster._readEventLog(entries, ns:Realm(), now()))
    if not guild.eventLogAt then changed = true end
    guild.eventLogAt = now()
    if changed then self:Changed() end
end

------------------------------------------------------------------------------------------------------------
-- Start-up
------------------------------------------------------------------------------------------------------------

function Roster:OnInit()
    ns.Comm:Register("REPORT", onReport)
    ns.Comm:Register("HELLO", onHello)
    ns.Comm:Register("OFFER", onOffer)
    ns.Comm:Register("PULL", onPull)
    ns.Comm:Register("SYNC", onSync)
end

function Roster:OnLogin()
    -- GUILD_ROSTER_UPDATE can come in bursts, so a scan waits half a second and runs once for the burst.
    local scanPending = false
    ns:On("GUILD_ROSTER_UPDATE", function()
        if scanPending then return end
        scanPending = true
        C_Timer.After(0.5, function()
            scanPending = false
            Roster:Scan()
        end)
    end)
    ns:On("PLAYER_GUILD_UPDATE", function()
        checkGuild()
        Roster:RequestRoster()
        Roster:Changed()
    end)
    -- The guild event log is asked for at login and every few minutes after, far less often than the roster.
    ns:On("GUILD_EVENT_LOG_UPDATE", function() Roster:ReadEventLog() end)
    self:RequestRoster()
    self:RequestEventLog()
    C_Timer.NewTicker(Roster.REFRESH, function() Roster:RequestRoster() end)
    C_Timer.NewTicker(Roster.REFRESH * 5, function() Roster:RequestEventLog() end)
end
