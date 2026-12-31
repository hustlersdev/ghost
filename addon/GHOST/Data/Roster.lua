local ADDON, ns = ...

local Roster = ns:NewModule("Roster")

Roster.MAX_DIGEST = 1200
Roster.BATCH = 3
Roster.OFFER_DELAY_MIN = 1
Roster.OFFER_DELAY_MAX = 6
Roster.OFFER_WINDOW = 3
Roster.OFFER_COOLDOWN = 120
Roster.HELLO_DELAY_MIN = 5
Roster.LEFT_KEEP = 90 * 86400
Roster.HELLO_DELAY_MAX = 15
Roster.REFRESH = 60
Roster.MAX_SESSIONS = 2
Roster.MAX_FUTURE = 300
Roster.RELAY_FUTURE = 60

local function isSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) and true or false
end

local function now()
    return GetServerTime and GetServerTime() or time()
end

local function str(value, maxLen)
    if type(value) ~= "string" or value == "" or #value > maxLen then return nil end
    return value
end

local function num(value, lo, hi)
    if type(value) ~= "number" or value ~= value or value < lo or value > hi then return nil end
    return value
end

local function isKey(value)
    if str(value, 64) == nil then return false end
    if ns:Realm() then return value:find("^[^%-]+%-.+$") ~= nil end
    return not value:find("-", 1, true)
end
Roster._isKey = isKey

function Roster._normalizeKey(name, realm)
    return ns:NameKey(name, realm or false)
end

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
    local race = num(report.race, 1, 99)
    if race then clean.race = math.floor(race) end
    if report.sex == 2 or report.sex == 3 then clean.sex = report.sex end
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
    if ns.Mines then clean.ms = ns.Mines.CleanTimes(report.ms) end
    if ns.Patience then clean.pt = ns.Patience.Clean(report.pt) end
    if ns.Words then clean.wd = ns.Words.Clean(report.wd) end
    if ns.Crypt then clean.cf = ns.Crypt.Clean(report.cf) end
    if ns.Pinball then clean.pb = ns.Pinball.Clean(report.pb) end
    if ns.Sudoku then clean.su = ns.Sudoku.Clean(report.su) end
    if ns.Sims then clean.sim = ns.Sims.Clean(report.sim) end
    return clean
end

local function addsLooks(existing, incoming)
    return existing.updated == incoming.updated and incoming.race ~= nil and existing.race == nil
end

function Roster._merge(existing, incoming, direct, nowTime)
    if type(incoming) ~= "table" or type(incoming.updated) ~= "number" then return nil end
    if nowTime and incoming.updated > nowTime + Roster.MAX_FUTURE then return nil end
    if existing and addsLooks(existing, incoming) then
        if direct then
            incoming.relayed = nil
            return incoming
        end
        existing.race, existing.sex = incoming.race, incoming.sex
        return existing
    end
    if direct then
        if existing and not existing.relayed and existing.updated >= incoming.updated then return nil end
        incoming.relayed = nil
        return incoming
    end
    if existing and existing.updated >= incoming.updated then return nil end
    if nowTime and incoming.updated > nowTime + Roster.RELAY_FUTURE then return nil end
    incoming.relayed = true
    return incoming
end

function Roster._digest(reports)
    local digest = {}
    for key, report in pairs(reports) do
        if type(report.updated) == "number" then digest[key] = report.updated end
    end
    return digest
end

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

function Roster._lastOnlineSeconds(years, months, days, hours)
    if not (years or months or days or hours) then return nil end
    return ((years or 0) * 365 + (months or 0) * 30 + (days or 0)) * 86400 + (hours or 0) * 3600
end

local function eventKey(name, realm)
    return type(name) == "string" and not isSecret(name) and Roster._normalizeKey(name, realm) or nil
end

function Roster._readEventLog(entries, realm, nowTime)
    local out, invites = {}, {}
    for _, e in ipairs(entries) do
        local who, by = e[1] == "invite" and eventKey(e[3], realm), eventKey(e[2], realm)
        if who and by then
            local at = nowTime - (Roster._lastOnlineSeconds(e[5], e[6], e[7], e[8]) or 0)
            invites[who] = invites[who] or {}
            table.insert(invites[who], { by = by, at = at })
        end
    end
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
            local at = nowTime - ago
            by = eventKey(by, realm)
            if kind == "joined" then by = Roster._inviterBefore(invites[key], at) end
            out[#out + 1] = { kind = kind, key = key, at = at, by = by }
        end
    end
    return out
end

local function linePattern(text)
    if type(text) ~= "string" then return nil end
    return "^" .. text:gsub("[%(%)%.%+%-%*%?%[%]%^%$]", "%%%0"):gsub("%%s", "(.+)") .. "$"
end

function Roster._isJoinLine(msg)
    local pattern = linePattern(ERR_GUILD_JOIN_S)
    if type(msg) ~= "string" or not pattern or isSecret(msg) then return false end
    return msg:match(pattern) ~= nil
end

function Roster._invitedName(msg)
    local pattern = linePattern(ERR_GUILD_INVITE_S)
    if type(msg) ~= "string" or not pattern or isSecret(msg) then return nil end
    return msg:match(pattern)
end

function Roster._systemMove(msg)
    if type(msg) ~= "string" or isSecret(msg) then return nil end
    for _, line in ipairs({ { ERR_GUILD_JOIN_S, "join" }, { ERR_GUILD_LEAVE_S, "left" },
        { ERR_GUILD_REMOVE_SS, "left" } }) do
        local pattern = linePattern(line[1])
        if pattern then
            local who, by = msg:match(pattern)
            if who then return line[2], who, by end
        end
    end
    return nil
end

function Roster._addMove(m, move)
    m.moves = m.moves or {}
    local last = m.moves[#m.moves]
    if last and (last.k == move.k or last.at > move.at) then return false end
    m.moves[#m.moves + 1] = move
    return true
end

Roster.WITNESS_HOLD = 30

function Roster._witness(members, key, kind, at, by)
    local m = members[key]
    if kind == "join" then
        if m and not m.left then return false end
        m = m or {}
        members[key] = m
        m.left, m.leftAt, m.joinedAt = nil, nil, at
    else
        if m and m.left then return false end
        m = m or {}
        members[key] = m
        m.left, m.leftAt = true, at
    end
    m.heldAt = at
    return Roster._addMove(m, { k = kind, at = at, by = by, rank = kind == "left" and m.rank or nil,
        ri = kind == "left" and m.rankIndex or nil })
end

function Roster._seedMoves(m, logged)
    local moves = m.moves or {}
    local first = moves[1]
    local out = {}
    for _, e in ipairs(logged) do
        if (not first or e.at < first.at - Roster.EVENT_SLACK) and (#out == 0 or out[#out].k ~= e.k) then
            out[#out + 1] = { k = e.k, at = e.at, by = e.by, log = true }
        end
    end
    if first and out[#out] and out[#out].k == first.k then out[#out] = nil end
    if #out == 0 then return false end
    for _, mv in ipairs(moves) do out[#out + 1] = mv end
    m.moves = out
    return true
end

function Roster._refineMoves(m, logged)
    local changed = false
    for i, mv in ipairs(m.moves or {}) do
        if mv.scan then
            local prev = m.moves[i - 1]
            local best
            for _, e in ipairs(logged) do
                if e.k == mv.k and e.at < mv.at - Roster.EVENT_SLACK and (not prev or e.at > prev.at) then
                    best = e
                end
            end
            if best then
                mv.at, mv.by = best.at, mv.by or best.by
                if mv.k == "join" and m.joinedAt and not m.left then m.joinedAt = best.at end
                if mv.k == "left" and m.left and i == #m.moves then m.leftAt = best.at end
                changed = true
            end
            mv.scan = nil
        end
    end
    return changed
end

function Roster._logMoves(events)
    local byKey = {}
    for _, e in ipairs(events or {}) do
        local k = e.kind == "joined" and "join" or ((e.kind == "left" or e.kind == "removed") and "left") or nil
        if k then
            byKey[e.key] = byKey[e.key] or {}
            table.insert(byKey[e.key], { k = k, at = e.at, by = e.kind == "removed" and e.by or nil })
        end
    end
    for _, list in pairs(byKey) do table.sort(list, function(a, b) return a.at < b.at end) end
    return byKey
end

function Roster._mergeMoves(own, shared, shift)
    local all = {}
    for _, mv in ipairs(own or {}) do
        all[#all + 1] = { k = mv.k, at = mv.at + shift, rank = mv.rank, ri = mv.ri, by = mv.by, log = mv.log }
    end
    for _, mv in ipairs(shared or {}) do
        all[#all + 1] = { k = mv.k, at = mv.at, rank = mv.rank, ri = mv.ri, by = mv.by, shared = true }
    end
    table.sort(all, function(a, b)
        if a.at ~= b.at then return a.at < b.at end
        return a.shared and not b.shared
    end)
    local out = {}
    for _, mv in ipairs(all) do
        local last = out[#out]
        if not last or last.k ~= mv.k then
            out[#out + 1] = mv
        else
            last.rank, last.ri, last.by = last.rank or mv.rank, last.ri or mv.ri, last.by or mv.by
        end
    end
    return out
end

function Roster._inviterBefore(list, at)
    local best
    for _, inv in ipairs(list or {}) do
        if inv.at <= at + Roster.EVENT_SLACK and (not best or inv.at > best.at) then best = inv end
    end
    return best and best.by
end

Roster.EVENT_SLACK = 2 * 3600
Roster.MAX_EVENTS = 300

function Roster._mergeEvents(kept, fresh)
    local changed = false
    for _, e in ipairs(fresh) do
        local seen = false
        for _, k in ipairs(kept) do
            if k.kind == e.kind and k.key == e.key and math.abs(k.at - e.at) <= Roster.EVENT_SLACK then
                seen = true
                if e.by and k.by ~= e.by then
                    k.by = e.by
                    changed = true
                end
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

function Roster._applyScan(members, rows, complete, nowTime)
    local seen, changed = {}, false
    local known = next(members) ~= nil
    for _, row in ipairs(rows) do
        seen[row.key] = true
        local m = members[row.key]
        if not m then
            m = { joinedAt = known and nowTime or nil }
            members[row.key] = m
            if known then m.moves = { { k = "join", at = nowTime, scan = true } } end
            changed = true
        end
        local held = m.heldAt and nowTime - m.heldAt < Roster.WITNESS_HOLD
        if m.left and not held then
            m.left, m.leftAt, m.joinedAt = nil, nil, nowTime
            Roster._addMove(m, { k = "join", at = nowTime, scan = true })
            changed = true
        end
        for _, field in ipairs({ "name", "rank", "rankIndex", "level", "class", "note" }) do
            if m[field] ~= row[field] then
                m[field] = row[field]
                changed = true
            end
        end
        if row.online then
            m.lastOnlineAt = nowTime
        elseif row.lastOnline then
            m.lastOnlineAt = nowTime - row.lastOnline
        end
    end
    if complete and #rows > 0 then
        for key, m in pairs(members) do
            local held = m.heldAt and nowTime - m.heldAt < Roster.WITNESS_HOLD
            if not seen[key] and not m.left and not held then
                m.left, m.leftAt = true, nowTime
                Roster._addMove(m, { k = "left", at = nowTime, rank = m.rank, ri = m.rankIndex, scan = true })
                changed = true
            end
        end
    end
    return changed
end

Roster.KEPT_FIELDS = { key = true, updated = true, class = true, level = true, ms = true, main = true,
    relayed = true }

function Roster._expire(members, reports, nowTime, keep)
    local trimmed = false
    for key, m in pairs(members) do
        local report = reports and reports[key]
        if report and m.left and m.leftAt and nowTime - m.leftAt > keep then
            for field in pairs(report) do
                if not Roster.KEPT_FIELDS[field] then
                    report[field] = nil
                    trimmed = true
                end
            end
        end
    end
    return trimmed
end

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
        record.race = report.race
        record.sex = report.sex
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

local live = {}
local liveGuild
local cache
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

function Roster:IsOfficer()
    local fn = (C_GuildInfo and C_GuildInfo.CanViewOfficerNote) or CanViewOfficerNote
    if not fn then return false end
    local ok, can = pcall(fn)
    if not ok or isSecret(can) then return false end
    return can and true or false
end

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

function Roster:Events(since)
    local guild = store()
    if not guild or not guild.eventLogAt then return nil end
    local list = {}
    for _, e in ipairs(guild.events or {}) do
        if not since or e.at >= since then list[#list + 1] = e end
    end
    return list
end

function Roster:InviterOf(key)
    local by = key and ns.Ledger and ns.Ledger:InviterOf(key)
    if by then return by end
    local guild = key and store()
    for _, e in ipairs(guild and guild.events or {}) do
        if e.kind == "joined" and e.key == key then return e.by end
    end
    return nil
end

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

function Roster:HasLeft(key)
    local guild = key and store()
    local m = guild and guild.members[key]
    return m ~= nil and m.left == true
end

function Roster:Reports()
    local guild = store()
    if not guild then return {}, {} end
    return guild.reports, guild.members
end

function Roster:Standings(read, own, better)
    local me = ns:PlayerKey()
    local reports, members = self:Reports()
    local best = {}
    local function offer(key, report, entry)
        if not entry then return end
        local main = report and report.main
        local who = main and (members[main] or reports[main]) and main or key
        if not best[who] or better(entry, best[who]) then best[who] = entry end
    end
    for key, report in pairs(reports) do
        if key ~= me and members[key] then offer(key, report, read(report)) end
    end
    if me then offer(me, reports[me], own()) end
    local list = {}
    for who, entry in pairs(best) do
        local e = { key = who }
        for k, v in pairs(entry) do e[k] = v end
        list[#list + 1] = e
    end
    table.sort(list, function(a, b)
        if better(a, b) then return true end
        if better(b, a) then return false end
        return a.key < b.key
    end)
    for i, e in ipairs(list) do
        e.place = i > 1 and not better(list[i - 1], e) and list[i - 1].place or i
    end
    return list
end

function Roster:RequestReport(key)
    if key and live[key] and live[key].online then
        ns.Comm:Send("REPORT_REQ", {}, "WHISPER", key, "NORMAL")
    end
end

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

function Roster:AcceptOwn(report)
    self:Accept(report, true)
end

local heard = {}
local function onReport(payload, sender)
    if payload.key ~= sender then return end
    Roster:Accept(payload, true)
    if not heard[sender] then
        heard[sender] = true
        ns:Fire("MEMBER_ARRIVED", sender)
    end
end

local helloSent = false
local offers, offerTimer, syncSource
local offerRoutes = {}
local promised, lastOffered = {}, {}
local sessions, sessionQueue = 0, {}

function Roster._digestHash(digest)
    local h, n = 0, 0
    for key, stamp in pairs(digest) do
        h = ns.Comm.MixHash(h, key, stamp)
        n = n + 1
    end
    return h, n
end

local preCheck, helloHeard = nil, {}
function Roster:DigestHash()
    local guild = store()
    if not guild then return nil end
    return Roster._digestHash(Roster._digest(guild.reports))
end

function Roster:SendLogin()
    helloSent = true
    if preCheck and ns.Comm:LightLoad() then return preCheck.Send() end
    return self:SendHello()
end

function Roster:SendHello()
    local guild = store()
    if not guild then return end
    helloSent = true
    offers, syncSource = {}, nil
    ns.Comm:Send("HELLO", { dg = Roster._digest(guild.reports), g = 1 }, "GUILD", nil, "NORMAL")
end

local function forMe(payload, channel)
    if channel == "WHISPER" then return true end
    return payload.to ~= nil and payload.to == ns.Comm:PlayerKey()
end

local function reply(msgType, payload, peer, guildRoute, prio, onSent)
    if guildRoute then
        payload.to = peer
        return ns.Comm:Send(msgType, payload, "GUILD", nil, prio, onSent)
    end
    return ns.Comm:Send(msgType, payload, "WHISPER", peer, prio, onSent)
end

local heardOffer = {}
local function onHello(payload, sender)
    helloHeard[sender] = GetTime()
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

function Roster._knownMember(guild, key)
    local m = guild and guild.members and guild.members[key]
    return not (m and m.left)
end

local function onSync(payload, sender, channel)
    if type(payload.r) ~= "table" then return end
    if not forMe(payload, channel) or sender ~= syncSource then return end
    local guild = store()
    for i = 1, math.min(#payload.r, 10) do
        local report = payload.r[i]
        if type(report) == "table" and Roster._knownMember(guild, report.key) then
            Roster:Accept(report, report.key == sender)
        end
    end
    if payload.last then syncSource = nil end
end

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
    for key, row in pairs(newLive) do
        local old = live[key]
        if not old or old.online ~= row.online or old.zone ~= row.zone or old.officerNote ~= row.officerNote then
            changed = true
        end
    end
    live = newLive
    if changed then
        self:Changed()
        self:RecordInviters(guild)
        self:RecordMoves()
    end

    if not helloSent then
        helloSent = true
        C_Timer.After(math.random(Roster.HELLO_DELAY_MIN, Roster.HELLO_DELAY_MAX), function() Roster:SendLogin() end)
    end
end

Roster.NOTE_MAX = 31

local function canCall(fn)
    if not fn then return false end
    local ok, can = pcall(fn)
    return ok and not isSecret(can) and can and true or false
end

function Roster:CanEditNote(key, officer)
    if officer then
        if not GuildRosterSetOfficerNote then return false end
        return canCall((C_GuildInfo and C_GuildInfo.CanEditOfficerNote) or CanEditOfficerNote)
    end
    if not GuildRosterSetPublicNote then return false end
    return key == ns:PlayerKey() or canCall((C_GuildInfo and C_GuildInfo.CanEditPublicNote) or CanEditPublicNote)
end

function Roster:SetNote(key, officer, text)
    if not self:CanEditNote(key, officer) then return false end
    text = tostring(text or ""):gsub("[\r\n]", " ")
    text = text:sub(1, Roster.NOTE_MAX)
    local total = GetNumGuildMembers()
    if type(total) ~= "number" then return false end
    local realm = ns:Realm()
    for i = 1, total do
        local row = Roster._rowFromRoster(realm, GetGuildRosterInfo(i))
        if row and row.key == key then
            local ok = pcall(officer and GuildRosterSetOfficerNote or GuildRosterSetPublicNote, i, text)
            if not ok then return false end
            local guild = store()
            if guild and guild.members[key] and not officer then guild.members[key].note = text end
            if live[key] and officer then live[key].officerNote = text end
            self:Changed()
            self:RequestRoster()
            return true
        end
    end
    return false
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
    for key, logged in pairs(Roster._logMoves(guild.events)) do
        local m = guild.members[key]
        if m and Roster._refineMoves(m, logged) then changed = true end
        if m and Roster._seedMoves(m, logged) then changed = true end
    end
    if changed then self:Changed() end
    self:RecordInviters(guild)
    self:RecordMoves()
end

function Roster:Witness(msg)
    local kind, who, by = Roster._systemMove(msg)
    local key = kind and eventKey(who, ns:Realm())
    if not key then return false end
    checkGuild()
    local guild = store()
    if not guild then return false end
    if not Roster._witness(guild.members, key, kind, now(), eventKey(by, ns:Realm())) then return false end
    self:Changed()
    self:RecordMoves()
    C_Timer.After(2, function() Roster:RequestRoster() end)
    return true
end

function Roster._shift()
    local L = ns.Ledger
    return L and L.Now and (L:Now() - now()) or 0
end

function Roster:Moves(key)
    local guild = key and store()
    local m = guild and guild.members[key]
    local L = ns.Ledger
    return Roster._mergeMoves(m and m.moves, L and L.Moves and L:Moves(key), Roster._shift())
end

function Roster:WasMember(key, at)
    local guild = key and store()
    local m = guild and guild.members[key]
    if not m then return false end
    local moves = self:Moves(key)
    if #moves == 0 then return not (m.left and m.leftAt and m.leftAt + Roster._shift() < at) end
    local inside = moves[1].k == "left"
    for _, mv in ipairs(moves) do
        if mv.at > at then break end
        inside = mv.k == "join"
    end
    return inside
end

function Roster._moveWrites(members, shared, logAt, shift, nowLedger)
    local out = {}
    for key, m in pairs(members) do
        local list = shared[key]
        local last = list and list[#list]
        local kind, after = last and last.k, last and last.at or -1
        for _, mv in ipairs(m.moves or {}) do
            if mv.scan and not (logAt and logAt >= mv.at) and nowLedger - shift - mv.at < Roster.LOG_WAIT then
                break
            end
            local at = math.min(mv.at + shift, nowLedger)
            if not mv.log and at > after and mv.k ~= kind then
                local d = { m = key, at = at }
                if mv.k == "left" then d.rank, d.ri, d.by = mv.rank, mv.ri, mv.by end
                out[#out + 1] = { mv.k == "join" and "member.join" or "member.left", d }
                kind, after = mv.k, at
            end
        end
    end
    table.sort(out, function(a, b)
        if a[2].at ~= b[2].at then return a[2].at < b[2].at end
        return a[2].m < b[2].m
    end)
    return out
end

Roster.LOG_WAIT = 900
Roster.MOVE_DELAY_MIN = 5
Roster.MOVE_DELAY_MAX = 45

local movePending

local function moveWrites()
    local L, guild, me = ns.Ledger, store(), ns:PlayerKey()
    if not L or not L.AllMoves or not guild or not me or not L:IsOfficerKey(me) then return {} end
    return Roster._moveWrites(guild.members, L:AllMoves(), guild.eventLogAt, Roster._shift(), L:Now())
end

function Roster:RecordMoves()
    if movePending or #moveWrites() == 0 then return end
    movePending = true
    local span = Roster.MOVE_DELAY_MAX - Roster.MOVE_DELAY_MIN
    C_Timer.After(Roster.MOVE_DELAY_MIN + math.random() * span, function()
        movePending = nil
        local writes = moveWrites()
        if #writes > 0 then ns.Ledger:AddMany(writes) end
    end)
end

Roster.INVITER_WAIT = 600

function Roster._inviterWrites(events, members, inviterOf, me, officer, nowTime)
    local out, done = {}, {}
    for _, e in ipairs(events) do
        local m = members[e.key]
        if e.kind == "joined" and e.by and not done[e.key] and m and not m.left then
            done[e.key] = true
            local by, at = inviterOf(e.key)
            local stale = not by or (by ~= e.by and at < e.at - Roster.EVENT_SLACK)
            if stale and (e.by == me or (officer and nowTime - e.at > Roster.INVITER_WAIT)) then
                out[#out + 1] = { "inviter", { m = e.key, by = e.by, at = e.at } }
            end
        end
    end
    return out
end

Roster.INVITER_DELAY_MIN = 5
Roster.INVITER_DELAY_MAX = 45

local inviterPending

local function inviterWrites(guild, officer)
    local L, me = ns.Ledger, ns:PlayerKey()
    if not L or not me or not guild.events then return {}, me end
    return Roster._inviterWrites(guild.events, guild.members, function(key) return L:InviterOf(key) end,
        me, officer and L:IsOfficerKey(me), now()), me
end

function Roster:RecordInviters(guild)
    local L = ns.Ledger
    local writes, me = inviterWrites(guild, true)
    if #writes == 0 then return end
    local own, others = {}, false
    for _, w in ipairs(writes) do
        if w[2].by == me then own[#own + 1] = w else others = true end
    end
    if #own > 0 then L:AddMany(own) end
    if not others or inviterPending then return end
    inviterPending = true
    local span = Roster.INVITER_DELAY_MAX - Roster.INVITER_DELAY_MIN
    C_Timer.After(Roster.INVITER_DELAY_MIN + math.random() * span, function()
        inviterPending = nil
        local g = store()
        if not g then return end
        local later = inviterWrites(g, true)
        if #later > 0 then L:AddMany(later) end
    end)
end

function Roster:OnInit()
    ns.Comm:Register("REPORT", onReport)
    ns.Comm:Register("HELLO", onHello)
    preCheck = ns.Comm:PreCheck("ROSTER_HI", function() return Roster:DigestHash() end,
        function() Roster:SendHello() end,
        function(sender, since) return (helloHeard[sender] or -math.huge) >= since end)
    ns.Comm:Register("OFFER", onOffer)
    ns.Comm:Register("PULL", onPull)
    ns.Comm:Register("SYNC", onSync)
end

function Roster:OnLogin()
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
    ns:On("GUILD_EVENT_LOG_UPDATE", function() Roster:ReadEventLog() end)
    ns:On("CHAT_MSG_SYSTEM", function(_, msg)
        Roster:Witness(msg)
        if Roster._isJoinLine(msg) then C_Timer.After(2, function() Roster:RequestEventLog() end) end
    end)
    self:RequestRoster()
    self:RequestEventLog()
    C_Timer.NewTicker(Roster.REFRESH, function() Roster:RequestRoster() end)
    C_Timer.NewTicker(Roster.REFRESH * 5, function() Roster:RequestEventLog() end)
end
