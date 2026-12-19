local ADDON, ns = ...
local GetItemInfo = ns.GetItemInfo

local Bridge = ns:NewModule("Bridge")

Bridge.BOT_SEQ = ns.Ledger.BOT_SEQ
Bridge.EXPORT_VERSION = 1
Bridge.INBOX_VERSION = 1
Bridge.MAX_EXPORT = 2000
Bridge.MAX_IMPORT = 2000
Bridge.MAX_POSTS = 500
Bridge.LINK_CODE = "^%w%w%w%w%w%w%w?%w?$"
Bridge.BOT_KINDS = { answer = true, fill = true }

local L = ns.Ledger
local imported = false

local function data()
    local guild = ns:GuildData()
    if not guild then return nil end
    guild.bridge = guild.bridge or {}
    return guild.bridge
end

function Bridge.FromDiscord(entry)
    return type(entry.s) == "number" and entry.s >= Bridge.BOT_SEQ
end

function Bridge.Reached(sum, entry)
    if Bridge.FromDiscord(entry) or entry.k == "rank" then return true end
    local held = sum and sum[entry.a]
    return type(held) == "number" and held >= entry.s
end

function Bridge._outbox(entries, sum)
    local out = {}
    for _, e in pairs(entries or {}) do
        if not Bridge.Reached(sum, e) then out[#out + 1] = e end
    end
    table.sort(out, function(x, y) return ns.Ledger._before(x, y) end)
    return out
end

function Bridge.Pending(entries, sum)
    return #Bridge._outbox(entries, sum)
end

function Bridge._read(inbox, guildName)
    if type(inbox) ~= "table" then return nil, "none" end
    if inbox.v ~= Bridge.INBOX_VERSION then return nil, "version" end
    if type(inbox.guild) ~= "string" or inbox.guild ~= guildName then return nil, "guild" end
    local sum = {}
    for a, s in pairs(type(inbox.sum) == "table" and inbox.sum or {}) do
        if type(a) == "string" and #a <= 64 and type(s) == "number" then sum[a] = s end
    end
    local links = {}
    for key, name in pairs(type(inbox.links) == "table" and inbox.links or {}) do
        if type(key) == "string" and #key <= 64 and type(name) == "string" and #name <= 40 then links[key] = name end
    end
    local cid = L._companionId(inbox.cid) and inbox.cid or nil
    local hook = L._snowflake(inbox.hook) and inbox.hook or nil
    local posts, n = {}, 0
    for ev, msg in pairs(type(inbox.posts) == "table" and inbox.posts or {}) do
        if n >= Bridge.MAX_POSTS then break end
        if type(ev) == "string" and #ev <= 64 and L._snowflake(msg) then
            posts[ev] = msg
            n = n + 1
        end
    end
    local entries = {}
    for i, e in ipairs(type(inbox.entries) == "table" and inbox.entries or {}) do
        if i > Bridge.MAX_IMPORT then break end
        if type(e) == "table" and Bridge.FromDiscord(e) and Bridge.BOT_KINDS[e.k] then entries[#entries + 1] = e end
    end
    return { at = tonumber(inbox.at) or 0, sum = sum, links = links, entries = entries, cid = cid, hook = hook,
        posts = posts }
end

function Bridge._export(info, entries, sum, members, reports, officerRank, state)
    local out = Bridge._outbox(entries, sum)
    local list, more = {}, 0
    for i, e in ipairs(out) do
        if i > Bridge.MAX_EXPORT then
            more = #out - Bridge.MAX_EXPORT
            break
        end
        list[i] = { a = e.a, s = e.s, t = e.t, k = e.k, d = e.d }
    end
    local roster, ranks = {}, {}
    for key, m in pairs(members or {}) do
        if not m.left then
            local rep = reports and reports[key]
            roster[key] = { n = m.name, c = m.class, r = m.rankIndex, g = rep ~= nil or nil,
                v = rep and rep.ver or nil, seen = m.lastOnlineAt, dn = rep and rep.dc or nil,
                did = (rep and L._snowflake(rep.did) and rep.did) or (state and state.discIds[key]) or nil }
            if type(m.rankIndex) == "number" and m.rank then
                ranks[m.rankIndex] = { n = m.rank, officer = m.rankIndex <= officerRank }
            end
        end
    end
    return {
        v = Bridge.EXPORT_VERSION, addon = info.addon, guild = info.guild, key = info.key,
        at = info.at, wall = info.wall, by = info.by, officer = info.officer or false,
        entries = list, more = more, inboxAt = info.inboxAt,
        roster = roster, ranks = ranks,
        publisher = state and state.publisher or nil, posts = state and state.posts or nil,
        off = info.officer and (info.off or {}) or nil,
    }
end

Bridge.VIEW_BACK, Bridge.VIEW_AHEAD, Bridge.VIEW_DONE = 1, 14, 7

local function sorted(set)
    local out = {}
    for key in pairs(set) do out[#out + 1] = key end
    table.sort(out)
    return out
end

function Bridge._view(state, now, itemName)
    local today = math.floor(now / L.DAY)
    local list = {}
    for _, ev in pairs(state.events) do list[#list + 1] = ev end
    for teamId in pairs(state.teams) do
        for _, n in ipairs(L._nights(state, teamId, today - Bridge.VIEW_DONE, Bridge.VIEW_DONE + Bridge.VIEW_AHEAD)) do
            list[#list + 1] = n
        end
    end
    table.sort(list, function(x, y) return x.at < y.at end)
    local events, done = {}, {}
    for _, ev in ipairs(list) do
        local team = ev.team and state.teams[ev.team]
        local minutes = ev.len or 180
        local over = now >= ev.at + minutes * 60
        local run = state.runs[ev.id]
        if ev.at >= (today - Bridge.VIEW_BACK) * L.DAY and ev.at < (today + Bridge.VIEW_AHEAD) * L.DAY
            and not ev.cancelled then
            local by = { going = {}, late = {}, absent = {}, reserve = {}, bench = {}, unanswered = {} }
            local keys = {}
            if team then
                for key in pairs(team.members) do keys[key] = true end
            end
            for key in pairs(state.answers[ev.id] or {}) do keys[key] = true end
            local roles = { tank = { 0, team and team.tanks or 0 }, healer = { 0, team and team.healers or 0 },
                melee = { 0, team and team.melee or 0 }, ranged = { 0, team and team.ranged or 0 },
                damage = { 0, team and ((team.damage or 0) + (team.melee or 0) + (team.ranged or 0)) or 0 } }
            for key in pairs(keys) do
                local ans, own = L._answerFor(state, ev, key)
                if ans == "late" then
                    by.late[#by.late + 1] = { key, own and own.eta }
                elseif ans == "notgoing" then
                    by.absent[#by.absent + 1] = key
                elseif by[ans] then
                    by[ans][#by[ans] + 1] = key
                elseif not ans then
                    by.unanswered[#by.unanswered + 1] = key
                end
                local m = ns.Roster and ns.Roster:Get(key)
                local role = state.roles[key] and L._role(state.roles[key].main, m and m.class)
                if (ans == "going" or ans == "late") and roles[role] then
                    roles[role][1] = roles[role][1] + 1
                    if role ~= "tank" and role ~= "healer" and role ~= "damage" then
                        roles.damage[1] = roles.damage[1] + 1
                    end
                end
            end
            for _, k in ipairs({ "going", "absent", "reserve", "bench", "unanswered" }) do table.sort(by[k]) end
            table.sort(by.late, function(x, y) return x[1] < y[1] end)
            local fill = {}
            for key, f in pairs(state.fills[ev.id] or {}) do
                if f.st == "asked" then fill[key] = true end
            end
            events[#events + 1] = {
                id = ev.id, kind = ev.night and "night" or "event", team = ev.team, teamName = team and team.name,
                role = team and team.drole or nil,
                title = ev.name or (team and team.name .. (ev.raid and (", " .. ev.raid) or "")) or ev.id,
                start = ev.at, minutes = minutes, size = team and team.size or ev.cap, locked = now >= ev.at,
                going = by.going, late = by.late, absent = by.absent, reserve = by.reserve, bench = by.bench,
                fill = sorted(fill), unanswered = by.unanswered,
                roles = { tank = roles.tank, healer = roles.healer, melee = roles.melee, ranged = roles.ranged,
                    damage = roles.damage },
            }
        end
        if over and run and run.done and ev.at >= (today - Bridge.VIEW_DONE) * L.DAY then
            local marks = { present = {}, late = {}, absent = {}, bench = {} }
            for key, m in pairs(L._marks(state, ev.id) or {}) do
                if marks[m.mark] then marks[m.mark][#marks[m.mark] + 1] = key end
            end
            for _, v in pairs(marks) do table.sort(v) end
            local loot = {}
            for _, item in pairs(state.loot) do
                if item.ev == ev.id then
                    local how = item.how == "de" and "disenchanted" or item.how == "bank" and "to the guild bank"
                        or item.cost and ("won for " .. item.cost)
                        or item.roll and ("won with " .. item.roll) or "looted"
                    loot[#loot + 1] = { id = item.item, item = itemName and itemName(item.item) or nil, to = item.to,
                        how = how, at = item.at }
                end
            end
            table.sort(loot, function(x, y) return x.at < y.at end)
            done[#done + 1] = { id = ev.id, team = ev.team, start = ev.at, present = marks.present, late = marks.late,
                absent = marks.absent, bench = marks.bench, loot = loot }
        end
    end
    return { at = now, events = events, done = done }
end

function Bridge:Import()
    if imported then return end
    local guildName = GetGuildInfo("player")
    local store = data()
    if not guildName or not store then return end
    imported = true
    local inbox, why = Bridge._read(_G.GHOST_INBOX, guildName)
    if why == "version" then
        store.problem = "version"
        ns:Print("The companion's inbox is a newer version, update GHOST")
        return
    end
    if not inbox or inbox.at <= (store.at or 0) then return end
    store.problem = nil
    store.at, store.sum, store.links = inbox.at, inbox.sum, inbox.links
    store.cid, store.hook = inbox.cid, inbox.hook
    local pub = ns.Ledger:Publisher()
    if pub and inbox.cid == pub.cid and ns.Ledger:IsOfficerKey(ns:PlayerKey()) then
        local known = ns.Ledger:State().posts
        for ev, msg in pairs(inbox.posts) do
            local had = known[ev]
            if not had or had.msg ~= msg or had.hook ~= pub.hook then
                ns.Ledger:Add("post.set", { ev = ev, msg = msg, hook = pub.hook })
            end
        end
    end
    local fresh = {}
    ns.Ledger:Batch(function()
        for _, e in ipairs(inbox.entries) do
            if ns.Ledger:Store(e, true) then fresh[#fresh + 1] = e end
        end
    end)
    if #fresh > 0 then ns.Ledger:Broadcast(fresh) end
    ns:Fire("BRIDGE_UPDATED")
end

function Bridge:Writes()
    local store = data()
    if store and store.at then return true end
    local me = ns:PlayerKey()
    return me ~= nil and ns.Ledger:IsOfficerKey(me)
end

function Bridge:WriteExport()
    local guild, key = ns:GuildData(), ns:GuildKey()
    if not guild or not key then return end
    ns.db.export = ns.db.export or {}
    if not self:Writes() then
        ns.db.export[key] = nil
        return
    end
    local store = data()
    local me = ns:PlayerKey()
    local officer = ns.Ledger:IsOfficerKey(me)
    local info = {
        addon = ns.version,
        guild = GetGuildInfo("player"), key = key, at = GetServerTime(), wall = ns.Ledger:Now(), by = me,
        officer = officer, inboxAt = store.at,
    }
    local led = guild.ledger or {}
    local export = Bridge._export(info, led.entries, store.sum, guild.members, guild.reports,
        ns.Ledger:State().officerRank or ns.Ledger.DEFAULT_OFFICER_RANK, ns.Ledger:State())
    local ok, view = pcall(Bridge._view, ns.Ledger:State(), info.wall, function(id)
        return GetItemInfo and (GetItemInfo(id)) or nil
    end)
    if ok then export.view = view end
    ns.db.export[key] = export
end

function Bridge:Status(entry)
    local store = data()
    if not entry or not store or not store.at then return nil end
    return Bridge.Reached(store.sum, entry) and "discord" or "waiting"
end

function Bridge:PendingCount()
    local store = data()
    local guild = ns:GuildData()
    local led = guild and guild.ledger
    if not store or not led then return 0 end
    return Bridge.Pending(led.entries, store.sum)
end

function Bridge:LastSeen()
    local store = data()
    return store and store.at or nil
end

function Bridge:Problem()
    local store = data()
    return store and store.problem or nil
end

function Bridge:Companion()
    local store = data()
    if not store or not store.cid then return nil end
    return { cid = store.cid, hook = store.hook }
end

function Bridge:Publish()
    local mine = self:Companion()
    if not mine or not mine.hook then return false end
    return ns.Ledger:Add("pub.set", { cid = mine.cid, hook = mine.hook })
end

function Bridge:DiscordName(key)
    local store = data()
    return store and store.links and store.links[key] or nil
end

function Bridge:Link(code)
    code = strtrim(code or ""):upper()
    if not code:match(Bridge.LINK_CODE) then
        ns:Print("Link code, 6 to 8 letters and digits from /link in Discord")
        return false
    end
    if ns.Ledger:Add("link", { code = code }) then
        ns:Print("Link code sent, reaches Discord at the next officer reload")
        return true
    end
    ns:Print("Link code not sent")
    return false
end

function Bridge:OnInit()
    ns.RegisterCallback(self, "ROSTER_UPDATED", function() self:Import() end)
    ns:On("PLAYER_LOGOUT", function() self:WriteExport() end)
end

function Bridge:OnLogin()
    self:Import()
end
