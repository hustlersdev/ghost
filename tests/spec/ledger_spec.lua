local helpers = require("helpers")

local RANKS = { ["Gm-Realm"] = 0, ["Off-Realm"] = 1 }
local function isOfficer(key) return RANKS[key] or 2 end

describe("Ledger", function()
    local L
    before_each(function() L = helpers.client({ login = false }):Load().ns.Ledger end)

    local seq = 0
    local function entry(a, t, k, d)
        seq = seq + 1
        return L._clean({ a = a, s = seq, t = t, k = k, d = d })
    end

    it("keeps the companion that posts, its post ids and Discord ids from officers only", function()
        local id, hook = "123456789012345678", "223456789012345678"
        local s = L._replay({
            entry("Ann-Realm", 1, "pub.set", { cid = "ann-pc", hook = hook }),
            entry("Off-Realm", 2, "pub.set", { cid = "bad id!", hook = hook }),
            entry("Off-Realm", 3, "pub.set", { cid = "off-pc", hook = hook }),
            entry("Off-Realm", 4, "post.set", { ev = "e1", msg = id, hook = hook }),
            entry("Off-Realm", 5, "post.set", { ev = "e2", msg = "12", hook = hook }),
            entry("Ann-Realm", 6, "post.set", { ev = "e3", msg = id, hook = hook }),
            entry("Off-Realm", 7, "disc.id", { m = "Ann-Realm", id = id }),
            entry("Bob-Realm", 8, "disc.id", { m = "Bob-Realm", id = id }),
        }, isOfficer)
        assert.are.equal("off-pc", s.publisher.cid)
        assert.are.equal("Off-Realm", s.publisher.by)
        assert.are.same({ e1 = { msg = id, hook = hook } }, s.posts)
        assert.are.same({ ["Ann-Realm"] = id }, s.discIds)
    end)

    it("reads a time in the guild's zone, with each region's summer time", function()
        local H = 3600
        local winter = L._days(2026, 1, 15) * L.DAY + 20 * H
        local summer = L._days(2026, 7, 15) * L.DAY + 20 * H
        assert.equal(winter - 5 * H, L._zoneTime(winter, "est"))
        assert.equal(summer - 4 * H, L._zoneTime(summer, "est"))
        assert.equal(winter, L._zoneTime(winter, "uk"))
        assert.equal(summer + H, L._zoneTime(summer, "uk"))
        assert.equal(winter + 11 * H, L._zoneTime(winter, "aest"))
        assert.equal(summer + 10 * H, L._zoneTime(summer, "aest"))
        assert.is_nil(L._zoneTime(winter, "server"))
        local s = L._replay({
            entry("Off-Realm", 1, "guild.set", { tz = "est" }),
            entry("Gm-Realm", 2, "guild.set", { tz = "bogus" }),
        }, RANKS)
        assert.is_nil(s.tz)
    end)

    it("puts events on the guild's own day and takes times back from its clocks", function()
        local world = helpers.world()
        local c = helpers.client({ name = "Gm", rankIndex = 0 }, world)
        world:Advance(40)
        local Led = c.ns.Ledger
        local at = Led._days(2026, 12, 15) * Led.DAY + 23 * 3600
        assert.are.equal(at, Led:FromGuildTime(at))
        assert.is_true(Led:Add("event.create", { id = "e1", name = "Late one", at = at, len = 60 }))
        assert.are.equal(1, #Led:GuildEvents(Led._days(2026, 12, 15), 1))
        assert.is_true(Led:Add("guild.set", { tz = "aest" }))
        local shown = Led:GuildTime(at)
        assert.are_not.equal(at, shown)
        assert.are.equal(at, Led:FromGuildTime(shown))
        local day = Led:GuildDay(at)
        assert.are.equal(1, #Led:GuildEvents(day, 1))
        assert.are.equal(0, #Led:GuildEvents(day - 1, 1) + #Led:GuildEvents(day + 1, 1))
        local wd, start = Led:NightInGuildTime(3, 20 * 60)
        assert.are.same({ 3, 20 * 60 }, { Led:NightFromGuildTime(wd, start) })
    end)

    it("splits damage into melee and ranged, reading an old damage role by class", function()
        assert.equal("melee", L._role("damage", "WARRIOR"))
        assert.equal("ranged", L._role("damage", "MAGE"))
        assert.equal("damage", L._role("damage", "DRUID"))
        assert.equal("ranged", L._role("ranged", "SHAMAN"))
        assert.equal("tank", L._role("tank", "WARRIOR"))
    end)

    it("keeps a Discord invite link from officers only, and only a Discord one", function()
        local s = L._replay({
            entry("Off-Realm", 1, "invite.set", { url = "https://discord.gg/AbC-12" }),
            entry("Ann-Realm", 2, "invite.set", { url = "https://discord.gg/mine" }),
            entry("Off-Realm", 3, "invite.set", { url = "https://evil.example/discord.gg/x" }),
        }, isOfficer)
        assert.are.equal("https://discord.gg/AbC-12", s.discordInvite.url)
        assert.is_true(L._discordInvite("https://discord.com/invite/abc"))
        assert.is_false(L._discordInvite("http://discord.gg/abc"))
        s = L._replay({
            entry("Off-Realm", 1, "invite.set", { url = "https://discord.gg/AbC-12" }),
            entry("Off-Realm", 2, "invite.set", { url = "none" }),
        }, isOfficer)
        assert.is_nil(s.discordInvite)
    end)

    it("keeps a separate pug raid invite beside the guild one", function()
        local s = L._replay({
            entry("Off-Realm", 1, "invite.set", { url = "https://discord.gg/guild" }),
            entry("Off-Realm", 2, "invite.pug", { url = "https://discord.gg/pugs" }),
            entry("Ann-Realm", 3, "invite.pug", { url = "https://discord.gg/mine" }),
        }, isOfficer)
        assert.are.equal("https://discord.gg/guild", s.discordInvite.url)
        assert.are.equal("https://discord.gg/pugs", s.pugInvite.url)
        s = L._replay({
            entry("Off-Realm", 1, "invite.pug", { url = "https://discord.gg/pugs" }),
            entry("Off-Realm", 2, "invite.pug", { url = "none" }),
        }, isOfficer)
        assert.is_nil(s.pugInvite)
    end)

    describe("dates", function()
        it("turns days into civil dates and back", function()
            assert.are.equal(0, L._days(1970, 1, 1))
            assert.are.same({ 2026, 12, 9 }, { L._civil(L._days(2026, 12, 9)) })
            assert.are.same({ 2028, 2, 29 }, { L._civil(L._days(2028, 2, 29)) })
            assert.are.equal("2026-03-01", L._dayKey(L._days(2026, 2, 28) + 1))
        end)

        it("numbers weekdays from Sunday", function()
            assert.are.equal(5, L._weekday(0))
            assert.are.equal(4, L._weekday(L._days(2026, 12, 9)))
        end)

        it("rounds the server's distance from UTC to a quarter hour", function()
            assert.are.equal(-6 * 3600, L._offset(1000 - 6 * 3600 + 40, 1000))
            assert.are.equal(1800, L._offset(1000 + 1790, 1000))
        end)
    end)

    describe("_clean", function()
        it("keeps known fields and refuses entries missing required ones", function()
            local e = L._clean({ a = "Gm-Realm", s = 1, t = 10, k = "team.create",
                d = { id = "t1", name = "Core", size = 20, leader = "Lea-Realm", extra = "dropped" } })
            assert.are.same({ id = "t1", name = "Core", size = 20, leader = "Lea-Realm" }, e.d)
            assert.is_nil(L._clean({ a = "Gm-Realm", s = 1, t = 10, k = "team.create", d = { id = "t1" } }))
            assert.is_nil(L._clean({ a = "Gm-Realm", s = 1, t = 10, k = "Not A Kind", d = {} }))
            assert.is_nil(L._clean({ a = "Gm-Realm", s = 0, t = 10, k = "away.remove", d = { id = "a" } }))
        end)

        it("keeps only sane raid nights", function()
            local e = L._clean({ a = "Lea-Realm", s = 1, t = 10, k = "team.set", d = { id = "t1",
                nights = { { wd = 3, start = 1200, len = 180, raid = "MC" }, { wd = 9, start = 1, len = 60 } } } })
            assert.are.same({ { wd = 3, start = 1200, len = 180, raid = "MC" } }, e.d.nights)
        end)
    end)

    describe("teams", function()
        local function base()
            return {
                entry("Gm-Realm", 10, "team.create", { id = "t1", name = "Core", size = 20, leader = "Lea-Realm" }),
                entry("Lea-Realm", 20, "team.member", { id = "t1", m = "Ann-Realm", op = "add" }),
                entry("Lea-Realm", 21, "team.member", { id = "t1", m = "Bob-Realm", op = "add", status = "reserve" }),
            }
        end

        it("lets only officers make teams", function()
            local s = L._replay({ entry("Ann-Realm", 10, "team.create",
                { id = "t1", name = "Mine", size = 10, leader = "Ann-Realm" }) }, isOfficer)
            assert.is_nil(s.teams.t1)
            s = L._replay(base(), isOfficer)
            assert.are.equal("Lea-Realm", s.teams.t1.leader)
            assert.are.same({ ["Lea-Realm"] = "active", ["Ann-Realm"] = "active", ["Bob-Realm"] = "reserve" },
                s.teams.t1.members)
        end)

        it("gives a guild officer no say over a team", function()
            local list = base()
            list[#list + 1] = entry("Off-Realm", 30, "team.member", { id = "t1", m = "Cat-Realm", op = "add" })
            list[#list + 1] = entry("Off-Realm", 31, "team.set", { id = "t1", note = "Fire resist" })
            local s = L._replay(list, isOfficer)
            assert.is_nil(s.teams.t1.members["Cat-Realm"])
            assert.is_nil(s.teams.t1.note)
        end)

        it("keeps the name and size for the leader while team officers run the rest", function()
            local list = base()
            list[#list + 1] = entry("Lea-Realm", 30, "team.officer", { id = "t1", m = "Ann-Realm", on = true })
            list[#list + 1] = entry("Ann-Realm", 31, "team.set", { id = "t1", name = "Renamed" })
            list[#list + 1] = entry("Ann-Realm", 32, "team.set", { id = "t1", note = "Bring potions" })
            list[#list + 1] = entry("Ann-Realm", 33, "team.member", { id = "t1", m = "Bob-Realm", op = "status",
                status = "bench" })
            local s = L._replay(list, isOfficer)
            assert.are.equal("Core", s.teams.t1.name)
            assert.are.equal("Bring potions", s.teams.t1.note)
            assert.are.equal("bench", s.teams.t1.members["Bob-Realm"])
        end)

        it("passes the lead only to a team officer, who keeps the old leader on as one", function()
            local list = base()
            list[#list + 1] = entry("Lea-Realm", 30, "team.lead", { id = "t1", to = "Ann-Realm" })
            local s = L._replay(list, isOfficer)
            assert.are.equal("Lea-Realm", s.teams.t1.leader)
            list[#list + 1] = entry("Lea-Realm", 31, "team.officer", { id = "t1", m = "Ann-Realm", on = true })
            list[#list + 1] = entry("Lea-Realm", 32, "team.lead", { id = "t1", to = "Ann-Realm" })
            s = L._replay(list, isOfficer)
            assert.are.equal("Ann-Realm", s.teams.t1.leader)
            assert.is_true(s.teams.t1.officers["Lea-Realm"])
        end)

        it("gives co-leaders the leader's say while the leader stays the team's leader", function()
            local list = base()
            list[#list + 1] = entry("Ann-Realm", 30, "team.colead", { id = "t1", m = "Ann-Realm", on = true })
            local s = L._replay(list, isOfficer)
            assert.is_nil(s.teams.t1.coleads)
            list[#list + 1] = entry("Lea-Realm", 31, "team.colead", { id = "t1", m = "Ann-Realm", on = true })
            list[#list + 1] = entry("Ann-Realm", 32, "team.set", { id = "t1", name = "Renamed", size = 25 })
            list[#list + 1] = entry("Ann-Realm", 33, "team.officer", { id = "t1", m = "Bob-Realm", on = true })
            list[#list + 1] = entry("Ann-Realm", 34, "team.lead", { id = "t1", to = "Bob-Realm" })
            list[#list + 1] = entry("Ann-Realm", 35, "team.member", { id = "t1", m = "Lea-Realm", op = "remove" })
            s = L._replay(list, isOfficer)
            local team = s.teams.t1
            assert.are.equal("Lea-Realm", team.leader)
            assert.is_true(team.coleads["Ann-Realm"])
            assert.is_true(team.officers["Ann-Realm"])
            assert.are.equal("Renamed", team.name)
            assert.are.equal(25, team.size)
            assert.is_true(team.officers["Bob-Realm"])
            assert.are.equal("active", team.members["Lea-Realm"])
        end)

        it("lets only the leader remove a co-leader, though a co-leader may step down", function()
            local list = base()
            list[#list + 1] = entry("Lea-Realm", 30, "team.colead", { id = "t1", m = "Ann-Realm", on = true })
            list[#list + 1] = entry("Lea-Realm", 31, "team.colead", { id = "t1", m = "Bob-Realm", on = true })
            list[#list + 1] = entry("Ann-Realm", 32, "team.colead", { id = "t1", m = "Bob-Realm" })
            list[#list + 1] = entry("Ann-Realm", 33, "team.officer", { id = "t1", m = "Bob-Realm" })
            list[#list + 1] = entry("Ann-Realm", 34, "team.member", { id = "t1", m = "Bob-Realm", op = "remove" })
            local s = L._replay(list, isOfficer)
            assert.is_true(s.teams.t1.coleads["Bob-Realm"])
            assert.are.equal("reserve", s.teams.t1.members["Bob-Realm"])
            list[#list + 1] = entry("Bob-Realm", 35, "team.colead", { id = "t1", m = "Bob-Realm" })
            list[#list + 1] = entry("Lea-Realm", 36, "team.officer", { id = "t1", m = "Ann-Realm" })
            s = L._replay(list, isOfficer)
            assert.is_nil(s.teams.t1.coleads["Bob-Realm"])
            assert.is_true(s.teams.t1.officers["Bob-Realm"])
            assert.is_nil(s.teams.t1.coleads["Ann-Realm"])
            assert.is_nil(s.teams.t1.officers["Ann-Realm"])
        end)

        it("keeps the old leader on as a co-leader after passing the lead", function()
            local list = base()
            list[#list + 1] = entry("Lea-Realm", 30, "team.colead", { id = "t1", m = "Ann-Realm", on = true })
            list[#list + 1] = entry("Lea-Realm", 31, "team.lead", { id = "t1", to = "Ann-Realm" })
            local s = L._replay(list, isOfficer)
            assert.are.equal("Ann-Realm", s.teams.t1.leader)
            assert.is_nil(s.teams.t1.coleads["Ann-Realm"])
            assert.is_true(s.teams.t1.coleads["Lea-Realm"])
            assert.is_true(s.teams.t1.officers["Lea-Realm"])
        end)

        it("drops a co-leader who leaves the team", function()
            local list = base()
            list[#list + 1] = entry("Lea-Realm", 30, "team.colead", { id = "t1", m = "Ann-Realm", on = true })
            list[#list + 1] = entry("Ann-Realm", 31, "team.member", { id = "t1", m = "Ann-Realm", op = "remove" })
            local s = L._replay(list, isOfficer)
            assert.is_nil(s.teams.t1.members["Ann-Realm"])
            assert.is_nil(s.teams.t1.coleads["Ann-Realm"])
            assert.is_nil(s.teams.t1.officers["Ann-Realm"])
        end)

        it("lets team officers take members on and remove them, but not other officers", function()
            local list = base()
            list[#list + 1] = entry("Lea-Realm", 30, "team.officer", { id = "t1", m = "Ann-Realm", on = true })
            list[#list + 1] = entry("Lea-Realm", 31, "team.member", { id = "t1", m = "Eve-Realm", op = "add" })
            list[#list + 1] = entry("Lea-Realm", 32, "team.officer", { id = "t1", m = "Eve-Realm", on = true })
            list[#list + 1] = entry("Cat-Realm", 33, "team.member", { id = "t1", m = "Cat-Realm", op = "apply" })
            list[#list + 1] = entry("Dan-Realm", 34, "team.member", { id = "t1", m = "Dan-Realm", op = "apply" })
            list[#list + 1] = entry("Ann-Realm", 35, "team.member", { id = "t1", m = "Cat-Realm", op = "add" })
            list[#list + 1] = entry("Ann-Realm", 36, "team.member", { id = "t1", m = "Dan-Realm", op = "decline" })
            list[#list + 1] = entry("Ann-Realm", 37, "team.member", { id = "t1", m = "Bob-Realm", op = "remove" })
            list[#list + 1] = entry("Ann-Realm", 38, "team.member", { id = "t1", m = "Eve-Realm", op = "remove" })
            list[#list + 1] = entry("Bob-Realm", 39, "team.member", { id = "t1", m = "Cat-Realm", op = "remove" })
            local s = L._replay(list, isOfficer)
            assert.are.equal("active", s.teams.t1.members["Cat-Realm"])
            assert.is_nil(s.teams.t1.applied["Dan-Realm"])
            assert.is_nil(s.teams.t1.members["Bob-Realm"])
            assert.are.equal("active", s.teams.t1.members["Eve-Realm"])
        end)

        it("lets a team's leader and officers set its members' roles, and nobody else's", function()
            local list = base()
            list[#list + 1] = entry("Lea-Realm", 30, "team.officer", { id = "t1", m = "Ann-Realm", on = true })
            list[#list + 1] = entry("Ann-Realm", 31, "role.set", { m = "Bob-Realm", main = "tank" })
            list[#list + 1] = entry("Lea-Realm", 32, "role.set", { m = "Ann-Realm", main = "healer" })
            list[#list + 1] = entry("Ann-Realm", 33, "role.set", { m = "Zed-Realm", main = "tank" })
            local s = L._replay(list, isOfficer)
            assert.are.equal("tank", s.roles["Bob-Realm"].main)
            assert.are.equal("healer", s.roles["Ann-Realm"].main)
            assert.is_nil(s.roles["Zed-Realm"])
        end)

        it("lets members apply and leave, and the leader add them", function()
            local list = base()
            list[#list + 1] = entry("Cat-Realm", 30, "team.member", { id = "t1", m = "Cat-Realm", op = "apply" })
            list[#list + 1] = entry("Cat-Realm", 31, "team.member", { id = "t1", m = "Dan-Realm", op = "apply" })
            list[#list + 1] = entry("Ann-Realm", 32, "team.member", { id = "t1", m = "Ann-Realm", op = "remove" })
            list[#list + 1] = entry("Ann-Realm", 33, "team.member", { id = "t1", m = "Bob-Realm", op = "remove" })
            list[#list + 1] = entry("Lea-Realm", 34, "team.member", { id = "t1", m = "Lea-Realm", op = "remove" })
            local s = L._replay(list, isOfficer)
            assert.is_not_nil(s.teams.t1.applied["Cat-Realm"])
            assert.is_nil(s.teams.t1.applied["Dan-Realm"])
            assert.is_nil(s.teams.t1.members["Ann-Realm"])
            assert.are.equal("reserve", s.teams.t1.members["Bob-Realm"])
            assert.are.equal("active", s.teams.t1.members["Lea-Realm"])
            local count = 0
            for _, line in ipairs(s.log) do
                if line.text == "left {team}" then count = count + 1 end
            end
            assert.are.equal(1, count)
        end)
    end)

    describe("recruiting", function()
        it("lets officers set the status and any member recommend, officers deciding", function()
            local list = {
                entry("Ann-Realm", 10, "recruit.set", { on = true, open = true }),
                entry("Off-Realm", 11, "recruit.set", { on = true, open = false, needs = "2:healer:PRIEST:Holy" }),
                entry("Ann-Realm", 12, "rec", { id = "r1", op = "add", name = "Bo Lee", class = "MAGE", lvl = 60 }),
                entry("Ann-Realm", 13, "rec", { id = "r2", op = "add", name = "Single", class = "MAGE", lvl = 60 }),
                entry("Ann-Realm", 14, "rec", { id = "r1", op = "invite" }),
                entry("Off-Realm", 15, "rec", { id = "r1", op = "invite" }),
                entry("Off-Realm", 16, "rec", { id = "r1", op = "decline" }),
            }
            local s = L._replay(list, isOfficer)
            assert.is_false(s.recruiting.open)
            assert.are.equal("Off-Realm", s.recruiting.by)
            assert.are.equal("invited", s.recs.r1.st)
            assert.is_nil(s.recs.r2)
        end)
    end)

    describe("trials", function()
        it("starts, extends with a reason, and declines then keeps a trial", function()
            local day = L.DAY
            local list = {
                entry("Ann-Realm", 10, "trial", { m = "New-Realm", op = "start" }),
                entry("Off-Realm", 11, "trial", { m = "New-Realm", op = "start", sponsor = "Ann-Realm" }),
                entry("Off-Realm", 12, "trial", { m = "New-Realm", op = "start" }),
                entry("Off-Realm", 13, "trial", { m = "New-Realm", op = "extend", days = 7 }),
                entry("Off-Realm", 14, "trial", { m = "New-Realm", op = "extend", days = 7, why = "Missed a week" }),
                entry("Off-Realm", 15, "trial", { m = "New-Realm", op = "decline", why = "Rarely online" }),
            }
            local s = L._replay(list, isOfficer)
            local t = s.trials["New-Realm"]
            assert.are.equal("Ann-Realm", t.sponsor)
            assert.are.equal(11 + 21 * day, t.review)
            assert.are.equal("declined", t.st)
            list[#list + 1] = entry("Off-Realm", 16, "trial", { m = "New-Realm", op = "keep" })
            assert.are.equal("kept", L._replay(list, isOfficer).trials["New-Realm"].st)
            list[#list + 1] = entry("Off-Realm", 17, "trial", { m = "New-Realm", op = "start" })
            assert.are.equal("kept", L._replay(list, isOfficer).trials["New-Realm"].st)
        end)

        it("is not started for a new member unless the guild turns trials on", function()
            local world = helpers.world()
            local one = helpers.client({ name = "One", rankIndex = 1 }, world)
            world:Advance(200)
            helpers.client({ name = "Newbie", rankIndex = 5 }, world)
            world:Advance(200)
            assert.is_nil(one.ns.Ledger:State().trials["Newbie-Realm"])
        end)

        it("can be taken off the list by an officer", function()
            local list = {
                entry("Off-Realm", 10, "trial", { m = "New-Realm", op = "start" }),
                entry("Off-Realm", 11, "trial", { m = "New-Realm", op = "remove" }),
            }
            assert.is_nil(L._replay(list, isOfficer).trials["New-Realm"])
        end)

        it("starts on join by default only for a guild that already ran trials", function()
            local start = entry("Off-Realm", 10, "trial", { m = "New-Realm", op = "start" })
            assert.is_false(L._trialsOnJoin(L._replay({}, isOfficer)))
            assert.is_true(L._trialsOnJoin(L._replay({ start }, isOfficer)))
            local off = entry("Gm-Realm", 11, "guild.set", { trialJoin = 0 })
            assert.is_false(L._trialsOnJoin(L._replay({ start, off }, function() return true end)))
        end)

        it("is started once for a new member with two officers online, after their copies have caught up", function()
            local world = helpers.world()
            local gm = helpers.client({ name = "Gm", rankIndex = 0, seed = 555 }, world)
            local one = helpers.client({ name = "One", rankIndex = 1 }, world)
            local two = helpers.client({ name = "Two", rankIndex = 1, seed = 777 }, world)
            world:Advance(200)
            assert.is_true(gm.ns.Ledger:Add("guild.set", { trialJoin = 1 }))
            world:Advance(30)
            helpers.client({ name = "Newbie", rankIndex = 5 }, world)
            world:Advance(200)
            for _, c in ipairs({ one, two }) do
                local t = c.ns.Ledger:State().trials["Newbie-Realm"]
                assert.is_not_nil(t)
                assert.are.equal("running", t.st)
                local n = 0
                for _, e in pairs(c.ns:GuildData().ledger.entries) do
                    if e.k == "trial" then n = n + 1 end
                end
                assert.are.equal(1, n)
            end
        end)
    end)

    describe("nights and answers", function()
        local day, tuesday

        local function setup()
            tuesday = L._days(2026, 12, 8)
            day = L.DAY
            local list = {
                entry("Gm-Realm", 10, "team.create", { id = "t1", name = "Core", size = 20, leader = "Lea-Realm" }),
                entry("Lea-Realm", 11, "team.member", { id = "t1", m = "Ann-Realm", op = "add" }),
                entry("Lea-Realm", 12, "team.member", { id = "t1", m = "Bob-Realm", op = "add", status = "reserve" }),
                entry("Lea-Realm", 13, "team.set", { id = "t1",
                    nights = { { wd = 3, start = 20 * 60, len = 180, raid = "MC" } } }),
            }
            return list
        end

        it("fills in a team's nights on its weekday", function()
            local s = L._replay(setup(), isOfficer)
            local nights = L._nights(s, "t1", tuesday, 14)
            assert.are.equal(2, #nights)
            assert.are.equal(tuesday * day + 20 * 3600, nights[1].at)
            assert.are.equal("t1@2026-12-08@1200", nights[1].id)
            assert.are.equal((tuesday + 7) * day + 20 * 3600, nights[2].at)
        end)

        it("fills nights only from the day a weekly schedule is set, and keeps the ones the old one gave", function()
            local list = setup()
            local wed = { wd = 4, start = 20 * 60, len = 180 }
            list[#list + 1] = entry("Lea-Realm", (tuesday + 2) * day + 12 * 3600, "team.set", { id = "t1",
                nights = { { wd = 3, start = 20 * 60, len = 180, raid = "MC" }, wed } })
            list[#list + 1] = entry("Gm-Realm", 30, "team.create", { id = "t2", name = "Alt", size = 20,
                leader = "Lea-Realm" })
            list[#list + 1] = entry("Lea-Realm", (tuesday + 8) * day + 21 * 3600, "team.set", { id = "t2",
                nights = { wed } })
            local s = L._replay(list, isOfficer)
            local ids = {}
            for _, n in ipairs(L._nights(s, "t1", tuesday, 14)) do ids[#ids + 1] = n.id end
            assert.are.same({ "t1@2026-12-08@1200", "t1@2026-12-15@1200", "t1@2026-12-16@1200" }, ids)
            ids = {}
            for _, n in ipairs(L._nights(s, "t2", tuesday, 14)) do ids[#ids + 1] = n.id end
            assert.are.same({ "t2@2026-12-16@1200" }, ids)
        end)

        it("keeps past nights when a weekday is dropped, and one already begun on the day it changed", function()
            local list = setup()
            list[#list + 1] = entry("Lea-Realm", (tuesday + 7) * day + 23 * 3600, "team.set", { id = "t1",
                nights = { { wd = 4, start = 20 * 60, len = 180 } } })
            local s = L._replay(list, isOfficer)
            local ids = {}
            for _, n in ipairs(L._nights(s, "t1", tuesday, 21)) do ids[#ids + 1] = n.id end
            assert.are.same({ "t1@2026-12-08@1200", "t1@2026-12-15@1200", "t1@2026-12-16@1200",
                "t1@2026-12-23@1200" }, ids)
        end)

        it("cancels or moves a single night", function()
            local list = setup()
            list[#list + 1] = entry("Lea-Realm", 20, "night.change", { id = "t1@2026-12-08@1200", cancel = true })
            list[#list + 1] = entry("Ann-Realm", 21, "night.change", { id = "t1@2026-12-15@1200", cancel = true })
            local s = L._replay(list, isOfficer)
            local nights = L._nights(s, "t1", tuesday, 14)
            assert.is_true(nights[1].cancelled)
            assert.is_nil(nights[2].cancelled)
        end)

        it("lets officers set time off for another member and logs it", function()
            local list = setup()
            list[#list + 1] = entry("Bob-Realm", 21, "away.for", { m = "Ann-Realm", id = "a1", from = tuesday * day,
                to = tuesday * day + day })
            list[#list + 1] = entry("Gm-Realm", 22, "away.for", { m = "Ann-Realm", id = "a2", from = tuesday * day,
                to = tuesday * day + day, note = "Moving house" })
            local s = L._replay(list, isOfficer)
            assert.is_nil(s.away["Ann-Realm"]["a1"])
            assert.are.equal("Moving house", s.away["Ann-Realm"]["a2"].note)
            assert.are.equal("Gm-Realm", s.away["Ann-Realm"]["a2"].by)
            assert.is_nil(s.away["Gm-Realm"])
            local seen = false
            for _, line in ipairs(s.log) do
                if line.a == "Gm-Realm" and line.text == "set time off for {m}" then seen = true end
            end
            assert.is_true(seen)
        end)

        it("keeps staff removing a member's absence or time off in the audit log", function()
            local list = setup()
            list[#list + 1] = entry("Ann-Realm", 20, "answer", { ev = "t1@2026-12-08@1200", m = "Ann-Realm",
                ans = "absent", why = "Away" })
            list[#list + 1] = entry("Ann-Realm", 21, "away.set", { id = "a1", from = tuesday * day,
                to = tuesday * day + day })
            list[#list + 1] = entry("Bob-Realm", 22, "away.remove", { id = "a1", m = "Ann-Realm" })
            list[#list + 1] = entry("Gm-Realm", 23, "answer", { ev = "t1@2026-12-08@1200", m = "Ann-Realm",
                ans = "clear" })
            list[#list + 1] = entry("Gm-Realm", 24, "away.remove", { id = "a1", m = "Ann-Realm" })
            local s = L._replay(list, isOfficer)
            assert.is_nil(s.answers["t1@2026-12-08@1200"]["Ann-Realm"])
            assert.is_nil(s.away["Ann-Realm"]["a1"])
            local seen = {}
            for _, line in ipairs(s.log) do
                if line.a == "Gm-Realm" and line.text then seen[line.text] = true end
            end
            assert.is_true(seen["removed the answer of {m}"])
            assert.is_true(seen["removed time off for {m}"])
        end)

        it("keeps a Warcraft Logs link per event from its leaders only", function()
            local list = setup()
            local ev = "t1@2026-12-08@1200"
            local url = "https://classic.warcraftlogs.com/reports/Ab12Cd34"
            list[#list + 1] = entry("Ann-Realm", 20, "wcl.set", { ev = ev, url = url })
            list[#list + 1] = entry("Lea-Realm", 21, "wcl.set", { ev = ev, url = "https://x.example/warcraftlogs.com" })
            list[#list + 1] = entry("Lea-Realm", 22, "wcl.set", { ev = "e9", url = url })
            local s = L._replay(list, isOfficer)
            assert.is_nil((s.wcl or {})[ev])
            list[#list + 1] = entry("Lea-Realm", 23, "night.set", { ev = ev, op = "rl", m = "Lea-Realm" })
            list[#list + 1] = entry("Lea-Realm", 24, "wcl.set", { ev = ev, url = "warcraftlogs.com/reports/Zz9" })
            list[#list + 1] = entry("Lea-Realm", 25, "wcl.set", { ev = ev, url = url })
            s = L._replay(list, isOfficer)
            assert.are.equal(url, s.wcl[ev].url)
            assert.are.equal("Lea-Realm", s.wcl[ev].by)
            list[#list + 1] = entry("Gm-Realm", 26, "wcl.set", { ev = ev })
            assert.is_nil(L._replay(list, isOfficer).wcl[ev])
        end)

        it("takes only warcraftlogs.com links", function()
            assert.are.equal("https://warcraftlogs.com/reports/x", L._logUrl(" warcraftlogs.com/reports/x "))
            assert.are.equal("http://vanilla.warcraftlogs.com/r", L._logUrl("http://vanilla.warcraftlogs.com/r"))
            assert.is_nil(L._logUrl("https://warcraftlogs.com.evil.example/r"))
            assert.is_nil(L._logUrl("https://notwarcraftlogs.com/r"))
            assert.is_nil(L._logUrl("https://warcraftlogs.com/a b"))
            assert.is_nil(L._logUrl("https://warcraftlogs.com/|cffff0000"))
            assert.is_nil(L._logUrl(""))
        end)

        it("deletes a single night off the calendar, and one-off events only for those who may", function()
            local list = setup()
            list[#list + 1] = entry("Lea-Realm", 20, "night.change", { id = "t1@2026-12-08@1200", del = true })
            list[#list + 1] = entry("Lea-Realm", 21, "event.create", { id = "e1", name = "Fishing", at = 100 })
            list[#list + 1] = entry("Ann-Realm", 22, "event.delete", { id = "e1" })
            local s = L._replay(list, isOfficer)
            local nights = L._nights(s, "t1", tuesday, 14)
            assert.are.equal(1, #nights)
            assert.are.equal("t1@2026-12-15@1200", nights[1].id)
            assert.is_not_nil(s.events.e1)
            list[#list + 1] = entry("Lea-Realm", 23, "event.delete", { id = "e1" })
            assert.is_nil(L._replay(list, isOfficer).events.e1)
        end)

        it("starts Active members as Going and reserves as Reserve", function()
            local s = L._replay(setup(), isOfficer)
            local night = L._nights(s, "t1", tuesday, 1)[1]
            assert.are.equal("going", (L._answerFor(s, night, "Ann-Realm")))
            assert.are.equal("reserve", (L._answerFor(s, night, "Bob-Realm")))
            assert.is_nil((L._answerFor(s, night, "Cat-Realm")))
        end)

        it("benches for one night, pulls a reserve in, and gives a fill-in spot", function()
            local list = setup()
            local ev = "t1@2026-12-08@1200"
            list[#list + 1] = entry("Lea-Realm", 20, "night.set", { ev = ev, op = "bench", m = "Ann-Realm" })
            list[#list + 1] = entry("Lea-Realm", 21, "night.set", { ev = ev, op = "pull", m = "Bob-Realm" })
            list[#list + 1] = entry("Ann-Realm", 22, "night.set", { ev = ev, op = "pull", m = "Ann-Realm" })
            list[#list + 1] = entry("Cat-Realm", 23, "fill", { ev = ev, op = "ask", m = "Cat-Realm" })
            list[#list + 1] = entry("Cat-Realm", 24, "fill", { ev = ev, op = "give", m = "Cat-Realm" })
            list[#list + 1] = entry("Lea-Realm", 25, "fill", { ev = ev, op = "give", m = "Cat-Realm" })
            list[#list + 1] = entry("Lea-Realm", 26, "night.set", { ev = ev, op = "lm", m = "Lea-Realm" })
            local s = L._replay(list, isOfficer)
            local night = L._nights(s, "t1", tuesday, 1)[1]
            assert.are.equal("bench", (L._answerFor(s, night, "Ann-Realm")))
            assert.are.equal("going", (L._answerFor(s, night, "Bob-Realm")))
            assert.are.equal("going", (L._answerFor(s, night, "Cat-Realm")))
            assert.are.equal("given", s.fills[ev]["Cat-Realm"].st)
            assert.are.equal("Lea-Realm", s.nightSet[ev].lm)
        end)

        it("names a night's raid leader from its leadership and its disenchanter from its members", function()
            local list = setup()
            local ev = "t1@2026-12-08@1200"
            list[#list + 1] = entry("Lea-Realm", 20, "night.set", { ev = ev, op = "rl", m = "Lea-Realm" })
            list[#list + 1] = entry("Lea-Realm", 21, "night.set", { ev = ev, op = "rl", m = "Ann-Realm" })
            list[#list + 1] = entry("Lea-Realm", 22, "night.set", { ev = ev, op = "de", m = "Ann-Realm" })
            list[#list + 1] = entry("Lea-Realm", 23, "night.set", { ev = ev, op = "de", m = "Zed-Realm" })
            list[#list + 1] = entry("Ann-Realm", 24, "night.set", { ev = ev, op = "unde", m = "Ann-Realm" })
            local s = L._replay(list, isOfficer)
            assert.are.equal("Lea-Realm", s.nightSet[ev].rl)
            assert.are.equal("Ann-Realm", s.nightSet[ev].de)
            list[#list + 1] = entry("Lea-Realm", 25, "night.set", { ev = ev, op = "unde", m = "Ann-Realm" })
            assert.is_false(L._replay(list, isOfficer).nightSet[ev].de)
        end)

        it("gives a team its own loot master and disenchanter from its seated members", function()
            local list = setup()
            list[#list + 1] = entry("Lea-Realm", 20, "team.set", { id = "t1", lm = "Ann-Realm", de = "Ann-Realm" })
            list[#list + 1] = entry("Lea-Realm", 21, "team.set", { id = "t1", de = "Bob-Realm" })
            local s = L._replay(list, isOfficer)
            assert.are.equal("Ann-Realm", s.teams.t1.lm)
            assert.are.equal("Ann-Realm", s.teams.t1.de)
            list[#list + 1] = entry("Lea-Realm", 22, "team.set", { id = "t1", lm = "none" })
            assert.is_nil(L._replay(list, isOfficer).teams.t1.lm)
        end)

        it("locks a member's own answer at the start, but not the leader's change", function()
            local list = setup()
            local start = tuesday * day + 20 * 3600
            list[#list + 1] = entry("Ann-Realm", start - 60, "answer", { ev = "t1@2026-12-08@1200", m = "Ann-Realm",
                ans = "late", eta = 20 * 60 + 30 })
            list[#list + 1] = entry("Ann-Realm", start + 60, "answer", { ev = "t1@2026-12-08@1200", m = "Ann-Realm",
                ans = "going" })
            list[#list + 1] = entry("Ann-Realm", start - 60, "answer", { ev = "t1@2026-12-08@1200", m = "Bob-Realm",
                ans = "absent" })
            local s = L._replay(list, isOfficer)
            local night = L._nights(s, "t1", tuesday, 1)[1]
            assert.are.equal("late", (L._answerFor(s, night, "Ann-Realm")))
            assert.are.equal("reserve", (L._answerFor(s, night, "Bob-Realm")))
            list[#list + 1] = entry("Lea-Realm", start + 120, "answer", { ev = "t1@2026-12-08@1200", m = "Ann-Realm",
                ans = "going" })
            s = L._replay(list, isOfficer)
            assert.are.equal("going", (L._answerFor(s, night, "Ann-Realm")))
        end)

        it("carries an Absent through its end date and reviews it", function()
            local list = setup()
            list[#list + 1] = entry("Ann-Realm", 100, "answer", { ev = "t1@2026-12-08@1200", m = "Ann-Realm",
                ans = "absent", why = "Holiday", thru = (tuesday + 8) * day })
            list[#list + 1] = entry("Bob-Realm", 101, "review",
                { ev = "t1@2026-12-08@1200", m = "Ann-Realm", ok = true })
            local s = L._replay(list, isOfficer)
            local nights = L._nights(s, "t1", tuesday, 21)
            assert.are.equal("absent", (L._answerFor(s, nights[2], "Ann-Realm")))
            assert.are.equal("going", (L._answerFor(s, nights[3], "Ann-Realm")))
            assert.is_nil(s.reviews["t1@2026-12-08@1200"])
            list[#list + 1] = entry("Lea-Realm", 102, "review",
                { ev = "t1@2026-12-08@1200", m = "Ann-Realm", ok = true })
            s = L._replay(list, isOfficer)
            assert.is_true(s.reviews["t1@2026-12-08@1200"]["Ann-Realm"].ok)
            list[#list + 1] = entry("Ann-Realm", 103, "answer", { ev = "t1@2026-12-08@1200", m = "Ann-Realm",
                ans = "absent", why = "Still away" })
            s = L._replay(list, isOfficer)
            assert.is_nil(s.reviews["t1@2026-12-08@1200"]["Ann-Realm"])
        end)

        it("lets staff mark a known absence with a verdict that the member's own Absent keeps", function()
            local list = setup()
            local ev = "t1@2026-12-08@1200"
            list[#list + 1] = entry("Bob-Realm", 100, "answer", { ev = ev, m = "Ann-Realm", ans = "absent" })
            local s = L._replay(list, isOfficer)
            assert.is_nil(s.answers[ev])
            list[#list] = entry("Lea-Realm", 100, "answer", { ev = ev, m = "Ann-Realm", ans = "absent",
                why = "Told the leader" })
            list[#list + 1] = entry("Lea-Realm", 101, "review", { ev = ev, m = "Ann-Realm" })
            s = L._replay(list, isOfficer)
            local night = L._nights(s, "t1", tuesday, 1)[1]
            local ans, a = L._answerFor(s, night, "Ann-Realm")
            assert.are.equal("absent", ans)
            assert.are.equal("Lea-Realm", a.by)
            assert.is_false(s.reviews[ev]["Ann-Realm"].ok)
            local marked
            for _, line in ipairs(s.log) do
                if line.a == "Lea-Realm" and line.text == "marked {m} absent" then marked = true end
            end
            assert.is_true(marked)
            list[#list + 1] = entry("Ann-Realm", 102, "answer", { ev = ev, m = "Ann-Realm", ans = "absent",
                why = "Work" })
            s = L._replay(list, isOfficer)
            assert.is_false(s.reviews[ev]["Ann-Realm"].ok)
            assert.are.equal("Work", s.answers[ev]["Ann-Realm"].why)
            list[#list + 1] = entry("Ann-Realm", 103, "answer", { ev = ev, m = "Ann-Realm", ans = "absent",
                why = "Work again" })
            s = L._replay(list, isOfficer)
            assert.is_nil(s.reviews[ev]["Ann-Realm"])
            list[#list + 1] = entry("Gm-Realm", 104, "answer", { ev = ev, m = "Ann-Realm", ans = "absent" })
            list[#list + 1] = entry("Gm-Realm", 105, "review", { ev = ev, m = "Ann-Realm", ok = true })
            list[#list + 1] = entry("Ann-Realm", 106, "answer", { ev = ev, m = "Ann-Realm", ans = "going" })
            s = L._replay(list, isOfficer)
            assert.are.equal("going", (L._answerFor(s, night, "Ann-Realm")))
            assert.is_nil(s.reviews[ev]["Ann-Realm"])
        end)

        it("excuses every night an approved absence covers", function()
            local list = setup()
            list[#list + 1] = entry("Ann-Realm", 100, "answer", { ev = "t1@2026-12-08@1200", m = "Ann-Realm",
                ans = "absent", why = "Holiday", thru = (tuesday + 8) * day })
            list[#list + 1] = entry("Lea-Realm", 102, "review",
                { ev = "t1@2026-12-08@1200", m = "Ann-Realm", ok = true })
            local s = L._replay(list, isOfficer)
            local nights = L._nights(s, "t1", tuesday, 21)
            local ans, _, src = L._answerFor(s, nights[2], "Ann-Realm")
            assert.are.equal("absent", ans)
            assert.are.equal("t1@2026-12-08@1200", src)
            assert.is_true(L._reviewFor(s, nights[2].id, "Ann-Realm", src).ok)
            assert.is_nil(L._reviewFor(s, nights[3].id, "Ann-Realm", nil))
        end)

        it("reads time off as Absent on the team nights it covers, until it is taken away", function()
            local list = setup()
            list[#list + 1] = entry("Ann-Realm", 100, "away.set", { id = "a1", from = (tuesday + 7) * day,
                to = (tuesday + 8) * day - 1, note = "Trip" })
            local s = L._replay(list, isOfficer)
            local nights = L._nights(s, "t1", tuesday, 21)
            assert.are.equal("going", (L._answerFor(s, nights[1], "Ann-Realm")))
            local ans, a = L._answerFor(s, nights[2], "Ann-Realm")
            assert.are.equal("absent", ans)
            assert.are.equal("Trip", a.why)
            assert.are.equal("going", (L._answerFor(s, nights[3], "Ann-Realm")))
            list[#list + 1] = entry("Lea-Realm", 101, "review", { ev = nights[2].id, m = "Ann-Realm", ok = true })
            list[#list + 1] = entry("Lea-Realm", 102, "review", { ev = nights[3].id, m = "Ann-Realm", ok = true })
            s = L._replay(list, isOfficer)
            assert.is_true(s.reviews[nights[2].id]["Ann-Realm"].ok)
            assert.is_nil(s.reviews[nights[3].id])
            list[#list + 1] = entry("Ann-Realm", 103, "answer", { ev = nights[2].id, m = "Ann-Realm", ans = "going" })
            s = L._replay(list, isOfficer)
            assert.are.equal("going", (L._answerFor(s, nights[2], "Ann-Realm")))
            list[#list] = entry("Ann-Realm", 103, "away.remove", { id = "a1" })
            s = L._replay(list, isOfficer)
            assert.are.equal("going", (L._answerFor(s, nights[2], "Ann-Realm")))
        end)

        it("leaves a night that already began out of time off set afterwards", function()
            local list = setup()
            list[#list + 1] = entry("Ann-Realm", tuesday * day + 1200 * 60 + 10, "away.set", { id = "a1",
                from = tuesday * day,
                to = (tuesday + 8) * day - 1 })
            local s = L._replay(list, isOfficer)
            local nights = L._nights(s, "t1", tuesday, 21)
            assert.are.equal("going", (L._answerFor(s, nights[1], "Ann-Realm")))
            assert.are.equal("absent", (L._answerFor(s, nights[2], "Ann-Realm")))
        end)

        it("holds answers past an event's spots on Standby and moves them up as spots open", function()
            local at = tuesday * day + 20 * 3600
            local list = setup()
            list[#list + 1] = entry("Gm-Realm", 50, "event.create", { id = "e1", name = "Hunt", at = at, cap = 2 })
            for i, name in ipairs({ "Ann-Realm", "Bob-Realm", "Cat-Realm" }) do
                list[#list + 1] = entry(name, 60 + i, "answer", { ev = "e1", m = name, ans = "going" })
            end
            local s = L._replay(list, isOfficer)
            local ev = s.events.e1
            assert.are.equal("going", (L._answerFor(s, ev, "Ann-Realm")))
            assert.are.equal("going", (L._answerFor(s, ev, "Bob-Realm")))
            assert.are.equal("reserve", (L._answerFor(s, ev, "Cat-Realm")))
            list[#list + 1] = entry("Ann-Realm", 70, "answer", { ev = "e1", m = "Ann-Realm", ans = "notgoing" })
            s = L._replay(list, isOfficer)
            assert.are.equal("going", (L._answerFor(s, s.events.e1, "Cat-Realm")))
            list[#list + 1] = entry("Gm-Realm", 71, "event.set", { id = "e1", short = "Hnt" })
            list[#list + 1] = entry("Gm-Realm", 72, "event.set", { id = "e1", nocap = true, noshort = true })
            s = L._replay(list, isOfficer)
            assert.is_nil(s.events.e1.cap)
            assert.is_nil(s.events.e1.short)
            assert.are.equal("Hunt", s.events.e1.name)
        end)

        it("lets team leaders make guild events and attach only their own teams", function()
            local list = setup()
            list[#list + 1] = entry("Gm-Realm", 30, "team.create", { id = "t2", name = "Alt", size = 10,
                leader = "Cat-Realm" })
            list[#list + 1] = entry("Lea-Realm", 31, "event.create", { id = "e1", name = "Meeting", at = 5000 })
            list[#list + 1] = entry("Lea-Realm", 32, "event.create", { id = "e2", name = "Alt run", at = 5000,
                team = "t2" })
            list[#list + 1] = entry("Ann-Realm", 33, "event.create", { id = "e3", name = "Mine", at = 5000 })
            local s = L._replay(list, isOfficer)
            assert.is_not_nil(s.events.e1)
            assert.is_nil(s.events.e2)
            assert.is_nil(s.events.e3)
        end)

        it("keeps away entries per author and within three months", function()
            local list = {
                entry("Ann-Realm", 10, "away.set", { id = "a1", from = 0, to = 7 * day, note = "Work", days = { 2, 4 },
                    every = 1 }),
                entry("Ann-Realm", 11, "away.set", { id = "a2", from = 0, to = 200 * day }),
                entry("Bob-Realm", 12, "away.remove", { id = "a1" }),
            }
            local s = L._replay(list, isOfficer)
            assert.is_not_nil(s.away["Ann-Realm"].a1)
            assert.is_nil(s.away["Ann-Realm"].a2)
        end)
    end)

    describe("roles", function()
        it("lets a member set their own roles and an officer set anyone's", function()
            local list = {
                entry("Ann-Realm", 10, "role.set", { m = "Ann-Realm", main = "healer", off = "damage" }),
                entry("Bob-Realm", 11, "role.set", { m = "Ann-Realm", main = "tank" }),
                entry("Off-Realm", 12, "role.set", { m = "Bob-Realm", main = "tank" }),
                entry("Ann-Realm", 13, "role.set", { m = "Ann-Realm", off = "healer" }),
            }
            local s = L._replay(list, isOfficer)
            assert.are.equal("healer", s.roles["Ann-Realm"].main)
            assert.is_nil(s.roles["Ann-Realm"].off)
            assert.are.equal("Ann-Realm", s.roles["Ann-Realm"].by)
            assert.are.equal("tank", s.roles["Bob-Realm"].main)
            assert.are.equal("Off-Realm", s.roles["Bob-Realm"].by)
        end)

        it("keeps a main spec beside the main role, set by the member or an officer", function()
            local list = {
                entry("Ann-Realm", 10, "role.set", { m = "Ann-Realm", main = "tank" }),
                entry("Ann-Realm", 11, "spec.set", { m = "Ann-Realm", spec = "Feral" }),
                entry("Bob-Realm", 12, "spec.set", { m = "Ann-Realm", spec = "Balance" }),
                entry("Off-Realm", 13, "spec.set", { m = "Bob-Realm", spec = "Holy" }),
                entry("Off-Realm", 14, "spec.set", { m = "Bob-Realm", spec = "Frostfire" }),
            }
            local s = L._replay(list, isOfficer)
            assert.are.equal("tank", s.roles["Ann-Realm"].main)
            assert.are.equal("Feral", s.roles["Ann-Realm"].spec)
            assert.are.equal("Holy", s.roles["Bob-Realm"].spec)
            assert.are.equal("Off-Realm", s.roles["Bob-Realm"].specBy)
            assert.is_true(L._relayable({ k = "spec.set", a = "Ann-Realm", d = { m = "Ann-Realm" } }))
            local auto = L._replay({
                entry("Ann-Realm", 20, "spec.set", { m = "Ann-Realm", spec = "Feral", auto = true }),
                entry("Off-Realm", 21, "spec.set", { m = "Ann-Realm", spec = "Balance", auto = true }),
            }, isOfficer)
            assert.are.equal("Feral", auto.roles["Ann-Realm"].auto)
        end)

        it("goes back to the detected spec, and reads a main role from a spec", function()
            local s = L._replay({
                entry("Ann-Realm", 10, "spec.set", { m = "Ann-Realm", spec = "Shadow", auto = true }),
                entry("Ann-Realm", 11, "spec.set", { m = "Ann-Realm", spec = "Holy" }),
                entry("Bob-Realm", 12, "spec.set", { m = "Ann-Realm", spec = "detected" }),
            }, isOfficer)
            assert.are.equal("Holy", s.roles["Ann-Realm"].spec)
            s = L._replay({
                entry("Ann-Realm", 10, "spec.set", { m = "Ann-Realm", spec = "Shadow", auto = true }),
                entry("Ann-Realm", 11, "spec.set", { m = "Ann-Realm", spec = "Holy" }),
                entry("Ann-Realm", 12, "spec.set", { m = "Ann-Realm", spec = "detected" }),
            }, isOfficer)
            assert.is_nil(s.roles["Ann-Realm"].spec)
            assert.are.equal("Shadow", s.roles["Ann-Realm"].auto)
            assert.are.equal("tank", L.SpecRole("WARRIOR", "Protection"))
            assert.are.equal("ranged", L.SpecRole("PRIEST", "Shadow"))
            assert.are.equal("melee", L.SpecRole("ROGUE", "Combat"))
            assert.is_nil(L.SpecRole("DRUID", "Feral"))
            assert.is_nil(L.SpecRole("WARRIOR", "detected"))
        end)
    end)

    describe("loot", function()
        local function team()
            return {
                entry("Gm-Realm", 10, "team.create", { id = "t1", name = "Core", size = 20, leader = "Lea-Realm" }),
            }
        end

        it("records loot from officers and a night's leadership, and refuses members and repeats", function()
            local list = team()
            list[#list + 1] = entry("Off-Realm", 20, "loot.add", { id = "l1", item = 17076, to = "Ann-Realm",
                boss = "Onyxia", zone = "Onyxia's Lair", how = "won", roll = 94, spec = "ms" })
            list[#list + 1] = entry("Lea-Realm", 21, "loot.add", { id = "l2", item = 1, to = "Ann-Realm",
                ev = "t1@2026-12-09@1200" })
            list[#list + 1] = entry("Mem-Realm", 22, "loot.add", { id = "l3", item = 2, to = "Mem-Realm" })
            list[#list + 1] = entry("Off-Realm", 23, "loot.add", { id = "l1", item = 3, to = "Bob-Realm" })
            local st = L._replay(list, isOfficer)
            assert.are.equal(17076, st.loot.l1.item)
            assert.are.equal("won", st.loot.l1.how)
            assert.are.equal("t1", st.loot.l2.team)
            assert.is_nil(st.loot.l3)
        end)

        it("corrects an award with a reason and keeps the edit", function()
            local list = team()
            list[#list + 1] = entry("Off-Realm", 20, "loot.add", { id = "l1", item = 5, to = "Ann-Realm" })
            list[#list + 1] = entry("Mem-Realm", 21, "loot.edit", { id = "l1", to = "Mem-Realm", why = "mine" })
            list[#list + 1] = entry("Off-Realm", 22, "loot.edit", { id = "l1", to = "Bob-Realm", why = "Misclick" })
            local item = L._replay(list, isOfficer).loot.l1
            assert.are.equal("Bob-Realm", item.to)
            assert.are.same({ from = "Ann-Realm", to = "Bob-Realm", why = "Misclick" },
                { from = item.edits[1].from, to = item.edits[1].to, why = item.edits[1].why })
            assert.are.equal(1, #item.edits)
            list[#list + 1] = entry("Off-Realm", 23, "loot.edit", { id = "l1", to = "Bob-Realm", why = "Sharded",
                how = "de" })
            list[#list + 1] = entry("Off-Realm", 24, "loot.edit", { id = "l1", to = "Bob-Realm", why = "Again",
                how = "de" })
            list[#list + 1] = entry("Off-Realm", 25, "loot.edit", { id = "l1", to = "Bob-Realm", why = "Odd",
                how = "stolen" })
            item = L._replay(list, isOfficer).loot.l1
            assert.are.equal("de", item.how)
            assert.are.equal(2, #item.edits)
            assert.are.equal("de", item.edits[2].how)
        end)

        it("moves an award onto a team's history, by officers or the team's leaders only", function()
            local list = team()
            list[#list + 1] = entry("Gm-Realm", 11, "team.create", { id = "t2", name = "Alt", size = 10,
                leader = "Two-Realm" })
            list[#list + 1] = entry("Off-Realm", 20, "loot.add", { id = "l1", item = 5, to = "Ann-Realm" })
            list[#list + 1] = entry("Mem-Realm", 21, "loot.team", { id = "l1", team = "t1" })
            list[#list + 1] = entry("Off-Realm", 22, "loot.team", { id = "l1", team = "nope" })
            assert.is_nil(L._replay(list, isOfficer).loot.l1.team)
            list[#list + 1] = entry("Lea-Realm", 23, "loot.team", { id = "l1", team = "t1" })
            assert.are.equal("t1", L._replay(list, isOfficer).loot.l1.team)
            list[#list + 1] = entry("Two-Realm", 24, "loot.team", { id = "l1", team = "t2" })
            assert.are.equal("t1", L._replay(list, isOfficer).loot.l1.team)
            list[#list + 1] = entry("Off-Realm", 25, "loot.team", { id = "l1", team = "t2" })
            assert.are.equal("t2", L._replay(list, isOfficer).loot.l1.team)
            list[#list + 1] = entry("Two-Realm", 26, "loot.team", { id = "l1" })
            assert.is_nil(L._replay(list, isOfficer).loot.l1.team)
        end)

        it("lets a team's leaders and officers, and the Edit strategy row, edit the team's boss plans", function()
            local list = team()
            list[#list + 1] = entry("Gm-Realm", 11, "team.create", { id = "t2", name = "Alt", size = 10,
                leader = "Two-Realm" })
            local st = L._replay(list, isOfficer)
            assert.is_true(L._mayEditStrategy(st, "t1", "Lea-Realm"))
            assert.is_true(L._mayEditStrategy(st, "t1", "Off-Realm"))
            assert.is_false(L._mayEditStrategy(st, "t1", "Two-Realm"))
            assert.is_false(L._mayEditStrategy(st, "t1", "Mem-Realm"))
            assert.is_false(L._mayEditStrategy(st, "nope", "Off-Realm"))
            list[#list + 1] = entry("Gm-Realm", 30, "perm.set", { act = "strategy", col = "member", on = 1 })
            st = L._replay(list, isOfficer)
            assert.is_true(L._mayEditStrategy(st, "t1", "Mem-Realm"))
        end)

        it("lets a team choose its own rule and +1 and hand them back to the guild's", function()
            local list = team()
            list[#list + 1] = entry("Off-Realm", 20, "loot.rule", { plusOne = "on", quality = 3 })
            list[#list + 1] = entry("Lea-Realm", 21, "loot.rule", { team = "t1", plusOne = "off" })
            local st = L._replay(list, isOfficer)
            assert.are.equal(3, st.lootRule.quality)
            assert.are.same({ "msos", false, false, true }, { L._ruleFor(st, "t1") })
            assert.are.same({ "msos", true, false, false }, { L._ruleFor(st, nil) })
            list[#list + 1] = entry("Lea-Realm", 22, "loot.rule", { team = "t1", plusOne = "guild" })
            assert.are.same({ "msos", true, false, false }, { L._ruleFor(L._replay(list, isOfficer), "t1") })
        end)

        it("counts main spec wins on a night as +1", function()
            local list = team()
            for i, who in ipairs({ "Ann-Realm", "Ann-Realm", "Bob-Realm" }) do
                list[#list + 1] = entry("Off-Realm", 20 + i, "loot.add", { id = "l" .. i, item = i, to = who,
                    ev = "e1", how = "won", spec = i == 3 and "os" or "ms" })
            end
            assert.are.same({ ["Ann-Realm"] = 2 }, L._plusCounts(L._replay(list, isOfficer), "e1"))
        end)
    end)

    it("sets a team's banner and note and clears them again", function()
        local list = {
            entry("Gm-Realm", 100, "team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }),
            entry("Gm-Realm", 101, "team.set", { id = "t1", banner = "mc", note = "Fire resist" }),
        }
        local team = L._replay(list, isOfficer).teams.t1
        assert.are.same({ "mc", "Fire resist" }, { team.banner, team.note })
        list[#list + 1] = entry("Gm-Realm", 102, "team.set", { id = "t1", banner = "auto", note = " " })
        team = L._replay(list, isOfficer).teams.t1
        assert.is_nil(team.banner)
        assert.is_nil(team.note)
    end)

    it("keeps a team's approved classes, buff tracking and log readers", function()
        local list = {
            entry("Gm-Realm", 100, "team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }),
            entry("Gm-Realm", 101, "team.set", { id = "t1", classes = "WARRIOR,PRIEST", buffs = "on",
                logOpen = "team" }),
        }
        local team = L._replay(list, isOfficer).teams.t1
        assert.are.same({ "WARRIOR,PRIEST", "on", "team" }, { team.classes, team.buffs, team.logOpen })
        list[#list + 1] = entry("Gm-Realm", 102, "team.set", { id = "t1", classes = "all" })
        assert.is_nil(L._replay(list, isOfficer).teams.t1.classes)
    end)

    it("moves a craft request from open to received and scores the crafter", function()
        local list = {
            entry("Ann-Realm", 100, "craft.add", { id = "c1", item = 7076, prof = "Alchemy", mats = "req" }),
            entry("Ann-Realm", 101, "craft.step", { id = "c1", op = "claim" }),
            entry("Bob-Realm", 102, "craft.step", { id = "c1", op = "claim" }),
            entry("Ann-Realm", 103, "craft.step", { id = "c1", op = "done" }),
            entry("Bob-Realm", 104, "craft.step", { id = "c1", op = "done" }),
            entry("Bob-Realm", 105, "craft.step", { id = "c1", op = "got" }),
            entry("Ann-Realm", 106, "craft.step", { id = "c1", op = "got" }),
        }
        local c = L._replay(list, isOfficer).crafts.c1
        assert.are.same({ "received", "Bob-Realm", 101 }, { c.status, c.crafter, c.n })
    end)

    it("lets only the crafter a request names decline it, which opens it to everyone", function()
        local list = {
            entry("Ann-Realm", 100, "craft.add", { id = "c1", item = 7076, mats = "req", to = "Bob-Realm" }),
            entry("Cat-Realm", 101, "craft.step", { id = "c1", op = "decline" }),
            entry("Ann-Realm", 102, "craft.step", { id = "c1", op = "decline" }),
        }
        local c = L._replay(list, isOfficer).crafts.c1
        assert.are.same({ "open", "Bob-Realm" }, { c.status, c.to })
        list[#list + 1] = entry("Bob-Realm", 103, "craft.step", { id = "c1", op = "decline" })
        c = L._replay(list, isOfficer).crafts.c1
        assert.are.same({ "open", "Bob-Realm" }, { c.status, c.declined })
        assert.is_nil(c.to)
        list[#list + 1] = entry("Bob-Realm", 104, "craft.step", { id = "c1", op = "decline" })
        list[#list + 1] = entry("Cat-Realm", 105, "craft.step", { id = "c1", op = "claim" })
        c = L._replay(list, isOfficer).crafts.c1
        assert.are.same({ "claimed", "Cat-Realm" }, { c.status, c.crafter })
        list = { entry("Ann-Realm", 100, "craft.add", { id = "c2", item = 7076, mats = "req" }),
            entry("Bob-Realm", 101, "craft.step", { id = "c2", op = "decline" }) }
        assert.is_nil(L._replay(list, isOfficer).crafts.c2.declined)
    end)

    it("lets only the requester cancel a craft request, and only before it is crafted", function()
        local list = {
            entry("Ann-Realm", 100, "craft.add", { id = "c1", item = 7076, mats = "talk" }),
            entry("Bob-Realm", 101, "craft.step", { id = "c1", op = "cancel" }),
        }
        assert.are.equal("open", L._replay(list, isOfficer).crafts.c1.status)
        list[#list + 1] = entry("Ann-Realm", 102, "craft.step", { id = "c1", op = "cancel" })
        assert.are.equal("cancelled", L._replay(list, isOfficer).crafts.c1.status)
        list = { entry("Ann-Realm", 100, "craft.add", { id = "c2", item = 7076, mats = "nope" }) }
        assert.is_nil(L._replay(list, isOfficer).crafts.c2)
    end)

    it("takes bank requests that officers other than the requester approve and fill", function()
        local list = {
            entry("Gm-Realm", 100, "bank.req", { id = "b1", items = "13444:5,13446:2", note = "Raid" }),
            entry("Gm-Realm", 101, "bank.step", { id = "b1", op = "approve" }),
            entry("Ann-Realm", 102, "bank.step", { id = "b1", op = "approve" }),
        }
        local r = L._replay(list, isOfficer).bankReqs.b1
        assert.are.same({ { id = 13444, n = 5 }, { id = 13446, n = 2 } }, r.items)
        assert.are.equal("waiting", r.status)
        list[#list + 1] = entry("Off-Realm", 103, "bank.step", { id = "b1", op = "approve" })
        list[#list + 1] = entry("Gm-Realm", 104, "bank.step", { id = "b1", op = "fill" })
        r = L._replay(list, isOfficer).bankReqs.b1
        assert.are.same({ "filled", "Gm-Realm" }, { r.status, r.officer })
        list = { entry("Ann-Realm", 100, "bank.req", { id = "b2", items = "nothing" }) }
        assert.is_nil(L._replay(list, isOfficer).bankReqs.b2)
    end)

    it("lets bank managers add, edit and remove a note on a bank log line", function()
        local line = { id = "n1", at = 5000, who = "Ann", item = 13444, n = -3, text = "For Hyjal" }
        local list = { entry("Ann-Realm", 100, "bank.note", line) }
        assert.is_nil(L._replay(list, isOfficer).bankNotes.n1)
        list = { entry("Off-Realm", 100, "bank.note", line) }
        local note = L._replay(list, isOfficer).bankNotes.n1
        assert.are.same({ "For Hyjal", "Off-Realm", 13444, -3 }, { note.text, note.by, note.item, note.n })
        list[#list + 1] = entry("Gm-Realm", 101, "bank.note", { id = "n1", text = "For Hyjal, night 2" })
        list[#list + 1] = entry("Ann-Realm", 102, "bank.note", { id = "n1", text = "Mine now" })
        note = L._replay(list, isOfficer).bankNotes.n1
        assert.are.same({ "For Hyjal, night 2", "Gm-Realm", 5000 }, { note.text, note.by, note.at })
        list[#list + 1] = entry("Off-Realm", 103, "bank.note", { id = "n1" })
        assert.is_nil(L._replay(list, isOfficer).bankNotes.n1)
        list = { entry("Off-Realm", 100, "bank.note", { id = "n2", text = "No line" }) }
        assert.is_nil(L._replay(list, isOfficer).bankNotes.n2)
    end)

    describe("attendance", function()
        local DAY = 86400
        local at = 20000 * DAY + 20 * 3600
        local function night()
            return {
                entry("Gm-Realm", at - 9 * DAY, "team.create", { id = "t1", name = "Core", size = 20,
                    leader = "Lea-Realm" }),
                entry("Lea-Realm", at - 9 * DAY + 1, "team.member", { id = "t1", m = "Ann-Realm", op = "add" }),
                entry("Lea-Realm", at - 9 * DAY + 2, "team.member", { id = "t1", m = "Bob-Realm", op = "add" }),
                entry("Lea-Realm", at - 9 * DAY + 3, "team.member", { id = "t1", m = "Cat-Realm", op = "add" }),
                entry("Lea-Realm", at - 9 * DAY + 4, "team.member", { id = "t1", m = "Dan-Realm", op = "add" }),
                entry("Lea-Realm", at - 9 * DAY + 5, "team.member", { id = "t1", m = "Dan-Realm", op = "status",
                    status = "bench" }),
                entry("Gm-Realm", at - 9 * DAY + 6, "event.create", { id = "e1", name = "Raid", at = at,
                    team = "t1" }),
                entry("Cat-Realm", at - DAY, "answer", { ev = "e1", m = "Cat-Realm", ans = "absent", why = "Work" }),
                entry("Lea-Realm", at - DAY + 5, "review", { ev = "e1", m = "Cat-Realm", ok = true }),
            }
        end

        it("adds up DKP from kills and attendance, less loot, only under the DKP rule", function()
            local list = night()
            list[#list + 1] = entry("Lea-Realm", at - 600, "run.start", { ev = "e1" })
            list[#list + 1] = entry("Lea-Realm", at + 60, "run.seen", { ev = "e1",
                seen = { ["Ann-Realm"] = 0, ["Bob-Realm"] = 40 } })
            list[#list + 1] = entry("Lea-Realm", at + 1800, "run.kill", { ev = "e1", boss = "Lucifron" })
            list[#list + 1] = entry("Lea-Realm", at + 1801, "run.kill", { ev = "e1", boss = "Lucifron" })
            list[#list + 1] = entry("Lea-Realm", at + 3600, "run.kill", { ev = "e1", boss = "Magmadar" })
            list[#list + 1] = entry("Lea-Realm", at + 3700, "loot.add", { id = "l1", item = 1, to = "Ann-Realm",
                ev = "e1", cost = 15 })
            assert.are.same({ ["Ann-Realm"] = -15 }, L._dkp(L._replay(list, isOfficer)))
            list[#list + 1] = entry("Gm-Realm", at - 8 * DAY, "loot.rule", { rule = "dkp" })
            list[#list + 1] = entry("Gm-Realm", at - 8 * DAY, "guild.set", { dkpKill = 10, dkpPresent = 5,
                dkpExcused = 2, dkpAbsent = -10 })
            local pts = L._dkp(L._replay(list, isOfficer))
            assert.are.equal(20 + 5 - 15, pts["Ann-Realm"])
            assert.are.equal(20, pts["Bob-Realm"])
            assert.are.equal(2, pts["Cat-Realm"])
            assert.is_nil(pts["Dan-Realm"])
            list[#list + 1] = entry("Ann-Realm", at + 4 * 3600, "run.done", { ev = "e1" })
            assert.is_nil(L._replay(list, isOfficer).runs.e1.done)
            list[#list + 1] = entry("Lea-Realm", at + 4 * 3600 + 1, "run.done", { ev = "e1" })
            assert.are.equal(at + 4 * 3600 + 1, L._replay(list, isOfficer).runs.e1.done)
        end)

        it("counts an absence an officer marked ahead of time in attendance and DKP", function()
            local list = night()
            list[#list + 1] = entry("Gm-Realm", at - 8 * DAY, "loot.rule", { rule = "dkp" })
            list[#list + 1] = entry("Gm-Realm", at - 8 * DAY, "guild.set", { dkpKill = 0, dkpExcused = 2,
                dkpAbsent = -10 })
            list[#list + 1] = entry("Lea-Realm", at - 3600, "answer", { ev = "e1", m = "Bob-Realm", ans = "absent" })
            list[#list + 1] = entry("Lea-Realm", at - 3599, "review", { ev = "e1", m = "Bob-Realm", ok = true })
            list[#list + 1] = entry("Gm-Realm", at - 3000, "answer", { ev = "e1", m = "Ann-Realm", ans = "absent" })
            list[#list + 1] = entry("Gm-Realm", at - 2999, "review", { ev = "e1", m = "Ann-Realm" })
            list[#list + 1] = entry("Lea-Realm", at - 600, "run.start", { ev = "e1" })
            local s = L._replay(list, isOfficer)
            local marks = L._marks(s, "e1")
            assert.are.same({ mark = "absent", excused = true }, marks["Bob-Realm"])
            assert.are.same({ mark = "absent" }, marks["Ann-Realm"])
            local pts = L._dkp(s)
            assert.are.equal(2, pts["Bob-Realm"])
            assert.are.equal(-10, pts["Ann-Realm"])
        end)

        it("records a night afterwards from its loot, marking the rest absent until changed", function()
            local list = night()
            list[#list + 1] = entry("Lea-Realm", at + 600, "loot.add", { id = "l1", item = 1, to = "Ann-Realm",
                rolls = "Ann-Realm,ms,90,0;Pug-Other,ms,12,0" })
            list[#list + 1] = entry("Lea-Realm", at + 9000, "loot.add", { id = "l2", item = 2, to = "Lea-Realm",
                how = "bank" })
            list[#list + 1] = entry("Lea-Realm", at + 9 * 3600, "loot.add", { id = "l3", item = 3, to = "Bob-Realm" })
            local st = L._replay(list, isOfficer)
            local ev = { id = "e1", team = "t1", at = at, len = 180 }
            local seen = L._lootSeen(st, ev)
            assert.are.same({ ["Ann-Realm"] = 0, ["Pug-Other"] = 0, ["Lea-Realm"] = 0 }, seen)
            list[#list + 1] = entry("Lea-Realm", at + DAY, "run.start", { ev = "e1", late = true })
            list[#list + 1] = entry("Lea-Realm", at + DAY + 1, "run.seen", { ev = "e1", seen = seen })
            st = L._replay(list, isOfficer)
            assert.is_true(st.runs.e1.late)
            local marks = L._marks(st, "e1")
            assert.are.equal("present", marks["Ann-Realm"].mark)
            assert.are.equal("present", marks["Pug-Other"].mark)
            assert.are.equal("absent", marks["Bob-Realm"].mark)
            assert.are.equal("bench", marks["Dan-Realm"].mark)
            assert.is_true(marks["Cat-Realm"].excused)
        end)

        it("takes soft reserves from the team's members, as many as allowed, until the night starts", function()
            local list = night()
            list[#list + 1] = entry("Lea-Realm", at - 5 * DAY, "reserve", { ev = "e1", items = "17076" })
            assert.is_nil(L._replay(list, isOfficer).reserves.e1)
            list[#list + 1] = entry("Lea-Realm", at - 8 * DAY, "loot.rule", { team = "t1", rule = "sr" })
            list[#list + 1] = entry("Lea-Realm", at - 8 * DAY + 1, "team.set", { id = "t1", srMax = 2 })
            list[#list + 1] = entry("Ann-Realm", at - DAY, "reserve", { ev = "e1", items = "17076,18814" })
            list[#list + 1] = entry("Bob-Realm", at - DAY, "reserve", { ev = "e1", items = "1,2,3" })
            list[#list + 1] = entry("Zed-Realm", at - DAY, "reserve", { ev = "e1", items = "17076" })
            list[#list + 1] = entry("Cat-Realm", at + 60, "reserve", { ev = "e1", items = "17076" })
            local s = L._replay(list, isOfficer)
            assert.are.same({ 17076, 18814 }, s.reserves.e1["Ann-Realm"])
            assert.is_nil(s.reserves.e1["Bob-Realm"])
            assert.is_nil(s.reserves.e1["Zed-Realm"])
            assert.is_nil(s.reserves.e1["Cat-Realm"])
            list[#list + 1] = entry("Ann-Realm", at - 600, "reserve", { ev = "e1" })
            assert.is_nil(L._replay(list, isOfficer).reserves.e1["Ann-Realm"])
        end)

        it("keeps hard reserves per team, set by its leaders, and refuses soft reserves on them", function()
            local list = night()
            list[#list + 1] = entry("Lea-Realm", at - 8 * DAY, "loot.rule", { team = "t1", rule = "sr" })
            list[#list + 1] = entry("Lea-Realm", at - 8 * DAY + 1, "team.set", { id = "t1", srMax = 2 })
            list[#list + 1] = entry("Ann-Realm", at - 3 * DAY, "reserve", { ev = "e1", items = "17076,18814" })
            list[#list + 1] = entry("Ann-Realm", at - 3 * DAY, "hardres",
                { team = "t1", item = 18814, to = "Ann-Realm" })
            assert.is_nil(next(L._replay(list, isOfficer).hardres))
            list[#list + 1] = entry("Lea-Realm", at - 2 * DAY, "hardres",
                { team = "t1", item = 18814, to = "Bob-Realm" })
            list[#list + 1] = entry("Lea-Realm", at - 2 * DAY, "hardres", { team = "t1", item = 19019 })
            list[#list + 1] = entry("Bob-Realm", at - DAY, "reserve", { ev = "e1", items = "18814" })
            local s = L._replay(list, isOfficer)
            assert.are.equal("Bob-Realm", s.hardres.t1[18814].to)
            assert.is_nil(s.hardres.t1[19019].to)
            assert.are.same({ 17076 }, s.reserves.e1["Ann-Realm"])
            assert.is_nil(s.reserves.e1["Bob-Realm"])
            list[#list + 1] = entry("Lea-Realm", at - 600, "hardres", { team = "t1", item = 18814, off = true })
            list[#list + 1] = entry("Bob-Realm", at - 500, "reserve", { ev = "e1", items = "18814" })
            s = L._replay(list, isOfficer)
            assert.is_nil(s.hardres.t1[18814])
            assert.are.same({ 18814 }, s.reserves.e1["Bob-Realm"])
        end)

        it("records pugs by the run's leaders, roles by leaders or officers, and notes by officers only", function()
            local list = night()
            list[#list + 1] = entry("Lea-Realm", at - 600, "pug", { op = "seen", ev = "e1", m = "Pug-Other",
                class = "PRIEST" })
            assert.is_nil(L._replay(list, isOfficer).pugs["Pug-Other"])
            list[#list + 1] = entry("Lea-Realm", at - 500, "run.start", { ev = "e1" })
            list[#list + 1] = entry("Ann-Realm", at + 60, "pug", { op = "seen", ev = "e1", m = "Zed-Other",
                class = "MAGE", role = "ranged" })
            list[#list + 1] = entry("Lea-Realm", at + 60, "pug", { op = "seen", ev = "e1", m = "Pug-Other",
                class = "PRIEST", role = "bogus" })
            list[#list + 1] = entry("Gm-Realm", at + 61, "pug", { op = "seen", ev = "e1", m = "Pug-Other",
                class = "PRIEST", role = "tank" })
            local s = L._replay(list, isOfficer)
            assert.is_nil(s.pugs["Zed-Other"])
            assert.are.equal("PRIEST", s.pugs["Pug-Other"].class)
            assert.is_nil(s.pugs["Pug-Other"].runs.e1.role)
            list[#list + 1] = entry("Ann-Realm", at + 120, "pug", { op = "role", ev = "e1", m = "Pug-Other",
                role = "healer" })
            list[#list + 1] = entry("Lea-Realm", at + 121, "pug", { op = "role", ev = "e1", m = "Pug-Other",
                role = "damage" })
            assert.is_nil(L._replay(list, isOfficer).pugs["Pug-Other"].runs.e1.role)
            list[#list + 1] = entry("Lea-Realm", at + 122, "pug", { op = "role", ev = "e1", m = "Pug-Other",
                role = "healer" })
            list[#list + 1] = entry("Lea-Realm", at + 123, "pug", { op = "note", m = "Pug-Other", note = "Great" })
            list[#list + 1] = entry("Off-Realm", at + 124, "pug", { op = "note", m = "Zed-Other", note = "Who" })
            s = L._replay(list, isOfficer)
            assert.are.equal("healer", s.pugs["Pug-Other"].runs.e1.role)
            assert.is_nil(s.pugs["Pug-Other"].note)
            assert.is_nil(s.pugs["Zed-Other"])
            list[#list + 1] = entry("Off-Realm", at + 125, "pug", { op = "note", m = "Pug-Other",
                note = "Strong healer, invite back" })
            s = L._replay(list, isOfficer)
            assert.are.equal("Strong healer, invite back", s.pugs["Pug-Other"].note)
            assert.are.equal("Off-Realm", s.pugs["Pug-Other"].noteBy)
            list[#list + 1] = entry("Off-Realm", at + 126, "pug", { op = "note", m = "Pug-Other" })
            assert.is_nil(L._replay(list, isOfficer).pugs["Pug-Other"].note)
        end)

        it("signs pugs up for an event ahead of the raid by its leaders or officers only", function()
            local list = night()
            list[#list + 1] = entry("Ann-Realm", at - DAY, "pug", { op = "sign", ev = "e1", m = "Zed-Other",
                class = "MAGE", role = "ranged" })
            list[#list + 1] = entry("Lea-Realm", at - DAY, "pug", { op = "sign", ev = "e1", m = "Bad-Other",
                class = "NOTACLASS" })
            list[#list + 1] = entry("Lea-Realm", at - DAY, "pug", { op = "sign", ev = "nope", m = "Bad-Other",
                class = "MAGE" })
            list[#list + 1] = entry("Lea-Realm", at - DAY + 1, "pug", { op = "sign", ev = "e1", m = "Pug-Other",
                class = "PRIEST", spec = "Holy", role = "healer" })
            list[#list + 1] = entry("Off-Realm", at - DAY + 2, "pug", { op = "sign", ev = "e1", m = "Tan-Other",
                class = "WARRIOR", spec = "Protection", role = "bogus" })
            local s = L._replay(list, isOfficer)
            assert.is_nil(s.pugs["Zed-Other"])
            assert.is_nil(s.pugs["Bad-Other"])
            assert.are.equal("PRIEST", s.pugs["Pug-Other"].class)
            assert.are.equal("Holy", s.pugs["Pug-Other"].spec)
            assert.are.equal("healer", s.pugs["Pug-Other"].signs.e1.role)
            assert.are.equal("Lea-Realm", s.pugs["Pug-Other"].signs.e1.by)
            assert.is_nil(s.pugs["Tan-Other"].signs.e1.role)
            assert.is_nil(next(s.pugs["Pug-Other"].runs))
            list[#list + 1] = entry("Off-Realm", at - DAY + 3, "pug", { op = "sign", ev = "e1", m = "Tan-Other",
                class = "WARRIOR", role = "tank" })
            list[#list + 1] = entry("Ann-Realm", at - DAY + 4, "pug", { op = "unsign", ev = "e1", m = "Pug-Other" })
            s = L._replay(list, isOfficer)
            assert.are.equal("tank", s.pugs["Tan-Other"].signs.e1.role)
            assert.are.equal("Off-Realm", s.pugs["Tan-Other"].signs.e1.by)
            assert.is_not_nil(s.pugs["Pug-Other"].signs.e1)
            list[#list + 1] = entry("Lea-Realm", at - DAY + 5, "pug", { op = "unsign", ev = "e1", m = "Tan-Other" })
            s = L._replay(list, isOfficer)
            assert.is_nil(s.pugs["Tan-Other"])
            list[#list + 1] = entry("Lea-Realm", at + 2 * DAY, "pug", { op = "sign", ev = "e1", m = "Late-Other",
                class = "MAGE" })
            assert.is_nil(L._replay(list, isOfficer).pugs["Late-Other"])
        end)

        it("keeps a signed pug's role when the raid sees them and lists who never came", function()
            local list = night()
            list[#list + 1] = entry("Lea-Realm", at - DAY, "pug", { op = "sign", ev = "e1", m = "Pug-Other",
                class = "PRIEST", role = "healer" })
            list[#list + 1] = entry("Lea-Realm", at - DAY, "pug", { op = "sign", ev = "e1", m = "Gone-Other",
                class = "ROGUE", role = "melee" })
            list[#list + 1] = entry("Lea-Realm", at - 500, "run.start", { ev = "e1" })
            list[#list + 1] = entry("Lea-Realm", at + 60, "pug", { op = "seen", ev = "e1", m = "Pug-Other",
                class = "PRIEST", role = "healer" })
            local s = L._replay(list, isOfficer)
            assert.are.equal("healer", s.pugs["Pug-Other"].runs.e1.role)
            assert.are.equal("healer", s.pugs["Pug-Other"].signs.e1.role)
        end)

        it("takes a team's Discord role only as an id", function()
            local list = night()
            list[#list + 1] = entry("Lea-Realm", at, "team.set", { id = "t1", drole = "abc" })
            assert.is_nil(L._replay(list, isOfficer).teams.t1.drole)
            list[#list + 1] = entry("Lea-Realm", at + 1, "team.set", { id = "t1", drole = "123456789012345678" })
            assert.are.equal("123456789012345678", L._replay(list, isOfficer).teams.t1.drole)
        end)

        it("opens a night to its leader an hour before and not sooner", function()
            local list = night()
            list[#list + 1] = entry("Lea-Realm", at - 2 * 3600, "run.start", { ev = "e1" })
            assert.is_nil(L._replay(list, isOfficer).runs.e1)
            list[#list] = entry("Ann-Realm", at - 600, "run.start", { ev = "e1" })
            assert.is_nil(L._replay(list, isOfficer).runs.e1)
            list[#list] = entry("Lea-Realm", at - 600, "run.start", { ev = "e1" })
            assert.is_not_nil(L._replay(list, isOfficer).runs.e1)
        end)

        it("follows the start window the Guild Master sets", function()
            local list = night()
            list[#list + 1] = entry("Gm-Realm", at - 8 * DAY, "guild.set", { startWindow = 120 })
            list[#list + 1] = entry("Lea-Realm", at - 90 * 60, "run.start", { ev = "e1" })
            assert.is_not_nil(L._replay(list, isOfficer).runs.e1)
            list[#list - 1] = entry("Gm-Realm", at - 8 * DAY, "guild.set", { startWindow = 30 })
            assert.is_nil(L._replay(list, isOfficer).runs.e1)
        end)

        it("marks present, late, bench and absent, and leaves an approved absence out of the score", function()
            local list = night()
            list[#list + 1] = entry("Lea-Realm", at - 600, "run.start", { ev = "e1" })
            list[#list + 1] = entry("Lea-Realm", at + 600, "run.seen", { ev = "e1",
                seen = { ["Lea-Realm"] = 0, ["Ann-Realm"] = 5 } })
            list[#list + 1] = entry("Gm-Realm", at + 1200, "run.seen", { ev = "e1", seen = { ["Ann-Realm"] = 40 } })
            list[#list + 1] = entry("Lea-Realm", at + 3000, "run.seen", { ev = "e1", seen = { ["Bob-Realm"] = 50 } })
            local s = L._replay(list, isOfficer)
            local m = L._marks(s, "e1")
            assert.are.equal("present", m["Ann-Realm"].mark)
            assert.are.equal("late", m["Bob-Realm"].mark)
            assert.are.equal("bench", m["Dan-Realm"].mark)
            assert.are.equal("absent", m["Cat-Realm"].mark)
            assert.is_true(m["Cat-Realm"].excused)
            assert.are.same({ 1, 1 }, { L._attendance(s, "Bob-Realm") })
            assert.are.same({ 0, 0 }, { L._attendance(s, "Cat-Realm") })

            list[#list + 1] = entry("Lea-Realm", at + 4 * 3600, "run.mark", { ev = "e1", m = "Bob-Realm",
                mark = "absent" })
            s = L._replay(list, isOfficer)
            assert.are.same({ 0, 1 }, { L._attendance(s, "Bob-Realm") })
            assert.are.same({ 1, 1 }, { L._attendance(s, "Ann-Realm", "t1") })
        end)

        it("leaves no-shows on an optional night out of attendance and DKP", function()
            local list = night()
            list[#list + 1] = entry("Gm-Realm", at - 8 * DAY, "loot.rule", { rule = "dkp" })
            list[#list + 1] = entry("Gm-Realm", at - 8 * DAY, "guild.set", { dkpKill = 0, dkpPresent = 5,
                dkpAbsent = -10 })
            list[#list + 1] = entry("Lea-Realm", at - 600, "run.start", { ev = "e1" })
            list[#list + 1] = entry("Lea-Realm", at + 600, "run.seen", { ev = "e1", seen = { ["Ann-Realm"] = 0 } })
            local s = L._replay(list, isOfficer)
            assert.are.same({ 0, 1 }, { L._attendance(s, "Bob-Realm") })
            assert.are.equal(-10, L._dkp(s)["Bob-Realm"])

            list[#list + 1] = entry("Ann-Realm", at + 700, "event.opt", { ev = "e1", on = true })
            assert.is_nil(L._replay(list, isOfficer).optional.e1)
            list[#list] = entry("Lea-Realm", at + 700, "event.opt", { ev = "e1", on = true })
            s = L._replay(list, isOfficer)
            assert.is_true(s.optional.e1)
            assert.are.same({ 0, 0 }, { L._attendance(s, "Bob-Realm") })
            assert.are.same({ 1, 1 }, { L._attendance(s, "Ann-Realm") })
            assert.is_nil(L._dkp(s)["Bob-Realm"])
            assert.are.equal(5, L._dkp(s)["Ann-Realm"])

            list[#list + 1] = entry("Gm-Realm", at + 800, "event.opt", { ev = "e1" })
            s = L._replay(list, isOfficer)
            assert.is_nil(s.optional.e1)
            assert.are.same({ 0, 1 }, { L._attendance(s, "Bob-Realm") })
        end)

        it("marks a weekly raid night optional by its night id", function()
            local list = night()
            local id = "t1@2024-10-04@1200"
            list[#list + 1] = entry("Lea-Realm", at, "event.opt", { ev = id, on = true })
            list[#list + 1] = entry("Lea-Realm", at, "event.opt", { ev = "nonsense", on = true })
            local s = L._replay(list, isOfficer)
            assert.is_true(s.optional[id])
            assert.is_nil(s.optional.nonsense)
        end)
    end)

    describe("officer ranks", function()
        it("lets only the Guild Master move the officer rank", function()
            local list = {
                entry("Off-Realm", 10, "guild.set", { officerRank = 2 }),
                entry("Ann-Realm", 11, "team.create", { id = "t1", name = "A", size = 10, leader = "Ann-Realm" }),
            }
            local s = L._replay(list, isOfficer)
            assert.is_nil(s.teams.t1)
            list[#list + 1] = entry("Gm-Realm", 12, "guild.set", { officerRank = 2 })
            list[#list + 1] = entry("Ann-Realm", 13, "team.create", { id = "t2", name = "B", size = 10,
                leader = "Ann-Realm" })
            s = L._replay(list, isOfficer)
            assert.are.equal(2, s.officerRank)
            assert.is_not_nil(s.teams.t2)
            list[#list + 1] = entry("Gm-Realm", 14, "guild.set", { officerRank = 0 })
            list[#list + 1] = entry("Off-Realm", 15, "team.create", { id = "t3", name = "C", size = 10,
                leader = "Off-Realm" })
            s = L._replay(list, isOfficer)
            assert.is_nil(s.teams.t3)
        end)

        it("lets only the Guild Master name, change and remove officer roles", function()
            local list = {
                entry("Off-Realm", 10, "orole", { id = "o1", op = "add", name = "Raid lead", m = "Off-Realm" }),
                entry("Gm-Realm", 11, "orole", { id = "o2", op = "add", name = "Recruiter", m = "Off-Realm" }),
                entry("Gm-Realm", 12, "orole", { id = "o3", op = "add", name = "Banker" }),
                entry("Gm-Realm", 13, "orole", { id = "o2", op = "set", name = "Recruiting", m = "Gm-Realm" }),
                entry("Off-Realm", 14, "orole", { id = "o3", op = "del" }),
            }
            local s = L._replay(list, isOfficer)
            assert.is_nil(s.oroles.o1)
            assert.are.equal("Recruiting", s.oroles.o2.name)
            assert.are.equal("Gm-Realm", s.oroles.o2.holder)
            assert.is_not_nil(s.oroles.o3)
            list[#list + 1] = entry("Gm-Realm", 15, "orole", { id = "o3", op = "del" })
            assert.is_nil(L._replay(list, isOfficer).oroles.o3)
        end)

        it("shows pages by the Guild Master's page access, hiding the Bank from trials by default", function()
            local list = {
                entry("Gm-Realm", 10, "team.create", { id = "t1", name = "Core", size = 20, leader = "Lea-Realm" }),
                entry("Lea-Realm", 11, "team.member", { id = "t1", m = "Ann-Realm", op = "add" }),
                entry("Off-Realm", 12, "trial", { m = "Tia-Realm", op = "start" }),
                entry("Gm-Realm", 13, "orole", { id = "o1", op = "add", name = "Banker", m = "Off-Realm" }),
                entry("Off-Realm", 14, "page.set", { page = "loot", col = "member", on = 0 }),
                entry("Gm-Realm", 15, "page.set", { page = "loot", col = "member", on = 0 }),
                entry("Gm-Realm", 16, "page.set", { page = "games", col = "o1", on = 0 }),
                entry("Gm-Realm", 17, "page.set", { page = "overview", col = "member", on = 0 }),
                entry("Gm-Realm", 18, "page.set", { page = "games", col = "nobody", on = 0 }),
            }
            local s = L._replay(list, isOfficer)
            local function sees(key, page, officer)
                local cols, all = L._pageColumns(s, key, officer)
                if all then return true end
                for _, c in ipairs(cols) do
                    if L._pageAllowed(s, page, c) then return true end
                end
                return false
            end
            assert.is_false(sees("Bob-Realm", "loot"))
            assert.is_true(sees("Ann-Realm", "loot"))
            assert.is_true(sees("Lea-Realm", "loot"))
            assert.is_false(sees("Tia-Realm", "bank"))
            assert.is_true(sees("Bob-Realm", "bank"))
            assert.is_false(sees("Off-Realm", "games", true))
            assert.is_true(sees("Two-Realm", "games", true))
            assert.is_nil(s.pageAccess.overview)
            assert.is_nil(s.pageAccess.games.nobody)
        end)

        it("lets each role act by the Guild Master's Permissions table", function()
            local list = {
                entry("Gm-Realm", 10, "team.create", { id = "t1", name = "Core", size = 20, leader = "Lea-Realm" }),
                entry("Gm-Realm", 10, "team.create", { id = "t2", name = "Alt", size = 10, leader = "Zed-Realm" }),
                entry("Lea-Realm", 11, "team.member", { id = "t1", m = "Ann-Realm", op = "add" }),
                entry("Off-Realm", 12, "trial", { m = "Tia-Realm", op = "start" }),
                entry("Gm-Realm", 13, "orole", { id = "o1", op = "add", name = "Banker", m = "Off-Realm" }),
            }
            local s = L._replay(list, isOfficer)
            assert.is_true(L._allowed(s, "lootrule", "Off-Realm"))
            assert.is_true(L._allowed(s, "movenights", "Lea-Realm", "t1"))
            assert.is_false(L._allowed(s, "movenights", "Lea-Realm", "t2"))
            assert.is_false(L._allowed(s, "runloot", "Bob-Realm"))
            assert.is_true(L._allowed(s, "recruit", "Ann-Realm"))
            assert.is_true(L._allowed(s, "sharenotes", "Tia-Realm"))
            assert.is_false(L._allowed(s, "readnotes", "Lea-Realm"))
            assert.is_true(L._allowed(s, "readnotes", "Gm-Realm"))

            list[#list + 1] = entry("Lea-Realm", 19, "night.change", { id = "t1@50", cancel = true })
            list[#list + 1] = entry("Off-Realm", 20, "perm.set", { act = "runloot", col = "member", on = 1 })
            list[#list + 1] = entry("Gm-Realm", 21, "perm.set", { act = "runloot", col = "member", on = 1 })
            list[#list + 1] = entry("Gm-Realm", 22, "perm.set", { act = "lootrule", col = "o1", on = 0 })
            list[#list + 1] = entry("Gm-Realm", 23, "perm.set", { act = "movenights", col = "lead", on = 0 })
            list[#list + 1] = entry("Gm-Realm", 24, "perm.set", { act = "nothing", col = "lead", on = 1 })
            list[#list + 1] = entry("Gm-Realm", 25, "perm.set", { act = "runloot", col = "nobody", on = 1 })
            list[#list + 1] = entry("Off-Realm", 26, "loot.rule", { rule = "msos", quality = 3 })
            list[#list + 1] = entry("Lea-Realm", 27, "night.change", { id = "t1@100", cancel = true })
            s = L._replay(list, isOfficer)
            assert.is_true(L._allowed(s, "runloot", "Bob-Realm"))
            assert.is_false(L._allowed(s, "lootrule", "Off-Realm"))
            assert.are.equal(4, s.lootRule.quality)
            assert.is_nil(s.nights["t1@100"])
            assert.is_true(s.nights["t1@50"].cancel)
            assert.is_nil(s.perms.nothing)
            assert.is_nil(s.perms.runloot.nobody)
        end)

        it("keeps the guild's settings from the Guild Master only", function()
            local list = {
                entry("Off-Realm", 10, "guild.set", { inactiveDays = 60, mlRemind = 0, teamLogs = "team" }),
            }
            local s = L._replay(list, isOfficer)
            assert.is_nil(s.inactiveDays)
            assert.is_nil(s.mlRemind)
            list[#list + 1] = entry("Gm-Realm", 11, "guild.set", { inactiveDays = 60, mlRemind = 0,
                teamLogs = "team" })
            list[#list + 1] = entry("Gm-Realm", 12, "guild.set", { teamLogs = "nobody", inactiveDays = 3 })
            s = L._replay(list, isOfficer)
            assert.are.equal(60, s.inactiveDays)
            assert.are.equal(0, s.mlRemind)
            assert.are.equal("team", s.teamLogs)
        end)
    end)

    describe("summaries", function()
        it("tells when another copy holds entries this one lacks", function()
            local mine = { ["Ann-Realm"] = { 3, 3 } }
            assert.is_false(L._behind(mine, {}))
            assert.is_false(L._behind(mine, { ["Ann-Realm"] = { 3, 3 } }))
            assert.is_false(L._behind(mine, { ["Ann-Realm"] = { 2, 2 } }))
            assert.is_true(L._behind(mine, { ["Ann-Realm"] = { 4, 4 } }))
            assert.is_true(L._behind({ ["Ann-Realm"] = { 3, 2 } }, { ["Ann-Realm"] = { 3, 3 } }))
            assert.is_true(L._behind(mine, { ["Bob-Realm"] = { 1, 1 } }))
        end)

        it("finds what the other copy lacks, including gaps", function()
            local entries = {}
            for i = 1, 3 do
                local e = L._clean({ a = "Ann-Realm", s = i, t = i, k = "away.remove", d = { id = "x" } })
                entries[L._id(e)] = e
            end
            local e = L._clean({ a = "Bob-Realm", s = 1, t = 9, k = "away.remove", d = { id = "x" } })
            entries[L._id(e)] = e
            assert.are.same({}, L._missing(entries, L._summary(entries)))
            assert.are.same({ "Ann-Realm#3", "Bob-Realm#1" },
                L._missing(entries, { ["Ann-Realm"] = { 2, 2 } }))
            assert.are.same({ "Ann-Realm#1", "Ann-Realm#2", "Ann-Realm#3" },
                L._missing(entries, { ["Ann-Realm"] = { 3, 2 }, ["Bob-Realm"] = { 1, 1 } }))
        end)

        it("sends only what a copy with the same first entries lacks, by the check number", function()
            local entries, first = {}, {}
            for i = 1, 5 do
                local e = L._clean({ a = "Ann-Realm", s = i * 10, t = i, k = "away.remove", d = { id = "x" } })
                entries[L._id(e)] = e
                if i <= 3 then first[L._id(e)] = e end
            end
            assert.are.same({}, L._missing(entries, L._summary(entries)))
            assert.are.same({ "Ann-Realm#40", "Ann-Realm#50" }, L._missing(entries, L._summary(first)))
            assert.are.same({}, L._missing(first, L._summary(entries)))
            local other = {}
            for id, e in pairs(first) do other[id] = e end
            other["Ann-Realm#30"] = L._clean({ a = "Ann-Realm", s = 30, t = 99, k = "away.remove", d = { id = "y" } })
            assert.are.equal(5, #L._missing(entries, L._summary(other)))
        end)

        it("keeps an entry of a kind from a newer release, counts it, and reads it once the kind is known", function()
            local e = L._clean({ a = "Gm-Realm", s = 4, t = 10, k = "future.kind",
                d = { id = "f1", n = 3, list = { 1, 2 }, fn = print } })
            assert.is_true(e.x)
            assert.are.same({ id = "f1", n = 3, list = { 1, 2 } }, e.d)
            local entries = { [L._id(e)] = e }
            assert.are.same({ 4, 1 }, { L._summary(entries)["Gm-Realm"][1], L._summary(entries)["Gm-Realm"][2] })
            local state, took = L._replay({ e }, function() return 0 end)
            assert.is_nil(took[e])
            assert.are.same({}, state.teams)
            assert.is_false(L._reclean(entries))
            local known = { a = "Gm-Realm", s = 5, t = 11, k = "away.remove", d = { id = "a1", junk = 1 }, x = true }
            entries = { [L._id(known)] = known }
            assert.is_true(L._reclean(entries))
            assert.is_nil(entries["Gm-Realm#5"].x)
            assert.are.same({ id = "a1" }, entries["Gm-Realm#5"].d)
        end)
    end)
end)

describe("Ledger trust", function()
    local L
    before_each(function() L = helpers.client({ login = false }):Load().ns.Ledger end)
    local seq = 0
    local function entry(a, t, k, d, prov)
        seq = seq + 1
        local e = L._clean({ a = a, s = seq, t = t, k = k, d = d })
        e.prov = prov
        return e
    end
    local function team(a, t, id, prov)
        return entry(a, t, "team.create", { id = id, name = id, size = 10, leader = a }, prov)
    end

    it("judges an officer's entries by the rank they held when writing them", function()
        local now = { ["Gm-Realm"] = 0, ["Off-Realm"] = 3 }
        local s = L._replay({
            entry("Gm-Realm", 1, "rank", { r = { ["Off-Realm"] = 1 } }),
            team("Off-Realm", 2, "kept"),
            entry("Gm-Realm", 3, "rank", { r = { ["Off-Realm"] = 3 } }),
            team("Off-Realm", 4, "late"),
        }, function(k) return now[k] end)
        assert.is_not_nil(s.teams.kept)
        assert.is_nil(s.teams.late)
        assert.are.equal(3, s.ranks["Off-Realm"])
    end)

    it("keeps a departed officer's entries and honours a promotion not yet recorded", function()
        local now = { ["Gm-Realm"] = 0, ["New-Realm"] = 1 }
        local s = L._replay({
            entry("Gm-Realm", 1, "rank", { r = { ["Old-Realm"] = 1, ["New-Realm"] = 4 } }),
            team("Old-Realm", 2, "old"),
            team("New-Realm", 3, "new"),
        }, function(k) return now[k] end)
        assert.is_not_nil(s.teams.old)
        assert.is_not_nil(s.teams.new)
    end)

    it("takes rank records from the Guild Master only", function()
        local s = L._replay({ entry("Off-Realm", 1, "rank", { r = { ["Ann-Realm"] = 0 } }) },
            function(k) return ({ ["Gm-Realm"] = 0, ["Off-Realm"] = 1 })[k] end)
        assert.is_nil(s.ranks["Ann-Realm"])
    end)

    it("lets a relayed entry count only for what a member does for themselves", function()
        local ranks = function(k) return ({ ["Gm-Realm"] = 0, ["Off-Realm"] = 1 })[k] or 2 end
        local s = L._replay({
            team("Off-Realm", 1, "real"),
            team("Off-Realm", 2, "forged", true),
            entry("Ann-Realm", 3, "role.set", { m = "Ann-Realm", main = "healer" }, true),
            entry("Bob-Realm", 4, "role.set", { m = "Ann-Realm", main = "tank" }, true),
        }, ranks)
        assert.is_not_nil(s.teams.real)
        assert.is_nil(s.teams.forged)
        assert.are.equal("healer", s.roles["Ann-Realm"].main)
        local blocked = L._blocked({ a = team("Off-Realm", 5, "x", true), b = team("Off-Realm", 6, "y"),
            c = entry("Ann-Realm", 7, "role.set", { m = "Ann-Realm", main = "healer" }, true) })
        assert.are.equal(1, #blocked)
    end)

    it("splits rank changes into entries of a few members each", function()
        local members = {}
        for i = 1, 30 do members["M" .. i .. "-Realm"] = 2 end
        members["M1-Realm"] = 1
        local chunks = L._rankChanges({ ["M2-Realm"] = 2 }, members)
        local n = 0
        for _, c in ipairs(chunks) do for _ in pairs(c) do n = n + 1 end end
        assert.are.equal(29, n)
        assert.are.equal(2, #chunks)
    end)
end)

describe("Ledger between clients", function()
    local world

    before_each(function() world = helpers.world() end)

    it("replaces a relayed entry with its author's own and moves the sequence past the player's entries", function()
        local gm = helpers.client({ name = "Gm", rankIndex = 0 }, world)
        world:Advance(30)
        local L = gm.ns.Ledger
        local led = gm.ns:GuildData().ledger
        assert.is_true(L:Store({ a = "Ann-Realm", s = 1, t = L:Now(), k = "away.remove", d = { id = "forged" } }))
        assert.is_true(L:Store({ a = "Ann-Realm", s = 1, t = L:Now(), k = "away.remove", d = { id = "real" } }, true))
        assert.are.equal("real", led.entries["Ann-Realm#1"].d.id)
        assert.is_nil(led.entries["Ann-Realm#1"].prov)
        local later = led.seq + 40
        L:Store({ a = "Gm-Realm", s = later, t = L:Now(), k = "away.remove", d = { id = "old" } })
        assert.are.equal(later, led.seq)
    end)

    it("refuses a deathroll game recorded by someone not in it", function()
        local gm = helpers.client({ name = "Gm", rankIndex = 0 }, world)
        world:Advance(30)
        local L = gm.ns.Ledger
        assert.is_false(L:Add("dr.game", { id = "d1", kind = "duel", players = "Ann-Realm,Bob-Realm", pot = 100 }))
        assert.is_true(L:Add("dr.game", { id = "d2", kind = "duel", players = "Ann-Realm,Gm-Realm", pot = 100 }))
    end)

    local function login(name, opts)
        opts = opts or {}
        opts.name = name
        opts.seed = opts.seed or #name * 101
        return (helpers.client(opts, world))
    end

    it("keeps trial reasons and pug notes among officers, and strips them from members", function()
        local gm = login("Gm", { rankIndex = 0, officer = true })
        local ann = login("Ann", { rankIndex = 5 })
        world:Advance(30)
        assert.is_true(gm.ns.Ledger:Add("trial", { m = "Ann-Realm", op = "start", why = "Watch the loot" }))
        world:Advance(10)
        local id = gm.ns.Ledger._id({ a = "Gm-Realm", s = gm.ns:GuildData().ledger.seq })
        assert.are.equal("Watch the loot", gm.ns:GuildData().ledger.entries[id].d.why)
        local held = ann.ns:GuildData().ledger.entries[id]
        assert.is_not_nil(held)
        assert.is_nil(held.d.why)
        assert.is_true(held.r)
        assert.is_nil(ann.ns.Ledger:State().trials["Ann-Realm"].why)

        local two = login("Two", { rankIndex = 1, officer = true })
        world:Advance(120)
        local got = two.ns:GuildData().ledger.entries[id]
        assert.is_not_nil(got)
        assert.are.equal("Watch the loot", got.d.why)
        assert.is_nil(got.r)

        local entries = ann.ns:GuildData().ledger.entries
        entries[id] = { a = "Gm-Realm", s = held.s, t = held.t, k = "trial",
            d = { m = "Ann-Realm", op = "start", why = "Watch the loot" } }
        assert.are.equal(1, ann.ns.Ledger._purgePrivate(entries))
        assert.is_nil(entries[id].d.why)
        assert.are.equal(0, ann.ns.Ledger._purgePrivate(entries))
        local note = { a = "Gm-Realm", s = 9, t = 9, k = "pug", d = { op = "note", m = "Pug-Other", note = "Rude" } }
        local cut = ann.ns.Ledger._redact(note)
        assert.is_nil(cut.d.note)
        assert.are.equal("Rude", note.d.note)
        assert.is_true(cut.r)
    end)

    it("spreads an officer's team to members online and to one who logs in later", function()
        local gm = login("Gm", { rankIndex = 0 })
        local ann = login("Ann")
        world:Advance(30)
        assert.is_true(gm.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Ann-Realm" }))
        assert.is_false(ann.ns.Ledger:Add("team.create", { id = "t2", name = "Nope", size = 10, leader = "Ann-Realm" }))
        world:Advance(5)
        assert.are.equal("Core", ann.ns.Ledger:State().teams.t1.name)

        local bob = login("Bob")
        world:Advance(60)
        local team = bob.ns.Ledger:State().teams.t1
        assert.is_not_nil(team)
        assert.are.equal("Ann-Realm", team.leader)
        assert.are.same({}, gm.errors)
        assert.are.same({}, ann.errors)
        assert.are.same({}, bob.errors)
    end)

    it("lets an officer's Sync now fill a change an online member missed", function()
        local gm = login("Gm", { rankIndex = 0 })
        local ann = login("Ann")
        world:Advance(30)
        local heard = ann.prefixes.GHOST
        ann.prefixes.GHOST = nil
        assert.is_true(gm.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Ann-Realm" }))
        world:Advance(5)
        ann.prefixes.GHOST = heard
        world:Advance(90)
        assert.is_nil(ann.ns.Ledger:State().teams.t1)
        assert.is_true(gm.ns.Ledger:SyncNow())
        assert.is_false(gm.ns.Ledger:SyncNow())
        assert.is_true(gm.ns.Ledger:SyncWait() > 0)
        world:Advance(40)
        assert.are.equal("Core", ann.ns.Ledger:State().teams.t1.name)
        assert.are.equal(0, gm.ns.Ledger:SyncWait())
        assert.are.same({}, gm.errors)
        assert.are.same({}, ann.errors)
    end)

    it("marks an entry relayed by someone else as provisional until its author sends it", function()
        local gm = login("Gm", { rankIndex = 0 })
        local ann = login("Ann")
        world:Advance(30)
        gm.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Ann-Realm" })
        world:Advance(5)
        gm:Logout()
        world:Advance(5)
        local bob = login("Bob")
        world:Advance(60)
        local guild = bob.ns:GuildData()
        local id
        for key, e in pairs(guild.ledger.entries) do
            if e.k == "team.create" then id = key end
        end
        assert.is_not_nil(id)
        assert.is_true(guild.ledger.entries[id].prov)
        assert.is_nil(bob.ns.Ledger:State().teams.t1)
        local back = helpers.client({ name = "Gm", rankIndex = 0, seed = 7, login = false }, world)
        back.saved = gm.saved
        back:Login()
        world:Advance(90)
        assert.is_nil(guild.ledger.entries[id].prov)
        assert.is_not_nil(bob.ns.Ledger:State().teams.t1)
        assert.are.same({}, ann.errors)
        assert.are.same({}, bob.errors)
    end)

    it("takes an officer's word for an entry whose author is away", function()
        local gm = login("Gm", { rankIndex = 0 })
        local off = login("Off", { rankIndex = 1 })
        world:Advance(30)
        gm.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Off-Realm" })
        gm.ns.Ledger:Add("guild.set", { inactiveDays = 45 })
        world:Advance(5)
        gm:Logout()
        world:Advance(5)
        local bob = login("Bob")
        world:Advance(90)
        assert.is_not_nil(bob.ns.Ledger:State().teams.t1)
        assert.are.equal(30, bob.ns.Ledger:InactiveDays())
        local status = bob.ns.Ledger:Status()
        assert.is_true(status.waiting >= 1)
        assert.are.equal("Gm-Realm", status.authors[1].key)
        assert.are.same({}, off.errors)
        assert.are.same({}, bob.errors)
    end)

    it("has an officer confirm entries a member's copy took from another member", function()
        local gm = login("Gm", { rankIndex = 0 })
        local ann = login("Ann")
        world:Advance(30)
        gm.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Ann-Realm" })
        world:Advance(5)
        gm:Logout()
        world:Advance(5)
        local bob = login("Bob")
        world:Advance(60)
        assert.is_nil(bob.ns.Ledger:State().teams.t1)
        local off = helpers.client({ name = "Off", rankIndex = 1, seed = 11, login = false }, world)
        off:Login()
        off.ns.Ledger:Store({ a = "Gm-Realm", s = 1, t = 1, k = "away.remove", d = { id = "none" } }, true)
        for id, e in pairs(ann.ns:GuildData().ledger.entries) do
            if e.k == "team.create" then
                off.ns.Ledger:Store({ a = e.a, s = e.s, t = e.t, k = e.k, d = e.d }, true)
                assert.is_nil(off.ns:GuildData().ledger.entries[id].prov)
            end
        end
        bob.ns.Ledger:AskAuthors()
        world:Advance(60)
        assert.is_not_nil(bob.ns.Ledger:State().teams.t1)
        assert.are.same({}, off.errors)
        assert.are.same({}, bob.errors)
    end)

    it("never reuses an entry number after the saved file is lost", function()
        local gm = login("Gm", { rankIndex = 0 })
        local ann = login("Ann")
        world:Advance(30)
        assert.is_true(gm.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }))
        world:Advance(5)
        gm:Logout()
        world:Advance(5)
        ann:Logout()
        world:Advance(5)
        local back = login("Gm", { rankIndex = 0, seed = 7 })
        world:Advance(3)
        assert.is_true(back.ns.Ledger:Add("team.create", { id = "t2", name = "Alts", size = 10, leader = "Gm-Realm" }))
        world:Advance(5)
        local again = helpers.client({ name = "Ann", seed = 9, login = false }, world)
        again.saved = ann.saved
        again:Login()
        world:Advance(120)
        local teams = again.ns.Ledger:State().teams
        assert.is_not_nil(teams.t1)
        assert.is_not_nil(teams.t2)
        local held = 0
        for _, e in pairs(back.ns:GuildData().ledger.entries) do
            if e.k == "team.create" then held = held + 1 end
        end
        assert.are.equal(2, held)
    end)

    it("writes several entries with one replay's worth of work and one message", function()
        local gm = login("Gm", { rankIndex = 0 })
        world:Advance(30)
        local L = gm.ns.Ledger
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }))
        local before = #helpers.decodeSent(gm)
        local n, results = L:AddMany({
            { "team.member", { id = "t1", m = "Ann-Realm", op = "add" } },
            { "team.member", { id = "nope", m = "Bob-Realm", op = "add" } },
            { "team.member", { id = "t1", m = "Cat-Realm", op = "add", status = "reserve" } },
        })
        assert.are.equal(2, n)
        assert.are.same({ true, false, true }, results)
        local team = L:State().teams.t1
        assert.are.equal("active", team.members["Ann-Realm"])
        assert.are.equal("reserve", team.members["Cat-Realm"])
        local sent = helpers.decodeSent(gm)
        assert.are.equal(before + 1, #sent)
        assert.are.equal(2, #sent[#sent].d.e)
        assert.are.equal(sent[#sent].d.e[1].s + 1, sent[#sent].d.e[2].s)
    end)

    it("answers a copy that logs in once, however many copies hold the entries", function()
        local gm = login("Gm", { rankIndex = 0 })
        local holders = { gm, login("Ann"), login("Cat"), login("Dan") }
        world:Advance(30)
        for i = 1, 30 do
            local at = gm.ns.Ledger:Now() + i * 3600
            gm.ns.Ledger:Add("event.create", { id = "e" .. i, name = "Event " .. i, at = at })
        end
        world:Advance(20)
        local marks = {}
        for i, c in ipairs(holders) do marks[i] = #helpers.decodeSent(c) end
        local bob = login("Bob")
        world:Advance(120)
        local count = 0
        for _ in pairs(bob.ns.Ledger:State().events) do count = count + 1 end
        assert.are.equal(30, count)
        local sentEntries = 0
        for i, c in ipairs(holders) do
            local sent = helpers.decodeSent(c)
            for j = marks[i] + 1, #sent do
                if sent[j].t == "LEDGER" then sentEntries = sentEntries + #sent[j].d.e end
            end
        end
        local held = 0
        for _ in pairs(gm.ns:GuildData().ledger.entries) do held = held + 1 end
        assert.is_true(sentEntries >= held)
        assert.is_true(sentEntries < held * 2)
    end)

    it("catches up a member who logged in while nobody holding the entries was online", function()
        local gm = login("Gm", { rankIndex = 0 })
        world:Advance(30)
        gm.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" })
        world:Advance(5)
        gm:Logout()
        world:Advance(5)
        local bob = login("Bob")
        world:Advance(60)
        assert.is_nil(bob.ns.Ledger:State().teams.t1)
        local back = helpers.client({ name = "Gm", rankIndex = 0, seed = 7, login = false }, world)
        back.saved = gm.saved
        back:Login()
        world:Advance(90)
        assert.is_not_nil(bob.ns.Ledger:State().teams.t1)
        assert.are.same({}, back.errors)
        assert.are.same({}, bob.errors)
    end)

    it("sends the summary at login once the guild's name arrives late", function()
        local gm = login("Gm", { rankIndex = 0 })
        world:Advance(30)
        gm.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" })
        world:Advance(5)
        local bob = helpers.client({ name = "Bob", seed = 303, login = false }, world)
        bob:Load()
        local real = bob.env.GetGuildInfo
        local late = true
        bob.env.GetGuildInfo = function(...)
            if late then return nil end
            return real(...)
        end
        bob:Login()
        world:Advance(30)
        late = false
        world:Advance(60)
        assert.is_not_nil(bob.ns.Ledger:State().teams.t1)
        assert.are.same({}, bob.errors)
    end)

    it("has the Guild Master's copy record ranks in the ledger", function()
        local gm = login("Gm", { rankIndex = 0 })
        login("Ann", { rankIndex = 1 })
        world:Advance(60)
        local ranks = gm.ns.Ledger:State().ranks
        assert.are.equal(0, ranks["Gm-Realm"])
        assert.are.equal(1, ranks["Ann-Realm"])
        assert.are.same({}, gm.errors)
    end)
end)

describe("Alts", function()
    it("lets officers tie an alt to a main one step deep, and untie it", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0 }, world)
        world:Advance(30)
        local L = gm.ns.Ledger
        assert.is_true(L:Add("alt.set", { m = "Bob-Realm", main = "Ann-Realm" }))
        assert.are.equal("Ann-Realm", L:MainOf("Bob-Realm"))
        assert.are.same({ "Bob-Realm" }, L:AltsOf("Ann-Realm"))
        assert.is_false(L:Add("alt.set", { m = "Cid-Realm", main = "Bob-Realm" }))
        assert.is_false(L:Add("alt.set", { m = "Ann-Realm", main = "Cid-Realm" }))
        assert.is_true(L:Add("alt.set", { m = "Bob-Realm" }))
        assert.is_nil(L:MainOf("Bob-Realm"))
    end)
end)

describe("Ledger review fixes", function()
    it("replays once for a message that carries several entries", function()
        local world = helpers.world()
        local ann = helpers.client({ name = "Ann", rankIndex = 1 }, world)
        local bob = helpers.client({ name = "Bob", rankIndex = 1 }, world)
        world:Advance(60)
        local replays = 0
        local replay = bob.ns.Ledger._replay
        bob.ns.Ledger._replay = function(...)
            replays = replays + 1
            return replay(...)
        end
        local list = {}
        for i = 1, 6 do
            list[i] = { "loot.add", { id = ann.ns.Ledger:NewId("l"), item = 100 + i, to = "Ann-Realm",
                how = "looted" } }
        end
        assert.are.equal(6, (ann.ns.Ledger:AddMany(list)))
        world:Advance(10)
        assert.is_true(replays <= 2)
        local n = 0
        for _ in pairs(bob.ns.Ledger:State().loot) do n = n + 1 end
        assert.are.equal(6, n)
    end)

    it("refuses to swap a held officer-only entry for another kind under the same number", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, officer = true }, world)
        local bob = helpers.client({ name = "Bob", rankIndex = 3 }, world)
        local mal = helpers.client({ name = "Mal", rankIndex = 2 }, world)
        world:Advance(120)
        assert.is_true(gm.ns.Ledger:Add("onote", { m = "Bob-Realm", text = "secret" }))
        world:Advance(60)
        local id, held
        for i, e in pairs(bob.ns:GuildData().ledger.entries) do
            if e.k == "onote" then id, held = i, e end
        end
        assert.is_true(held.r)
        assert.is_false(bob.ns.Ledger:IsOfficerKey("Mal-Realm"))
        mal.ns.Comm:Send("LEDGER", { e = { { a = held.a, s = held.s, t = held.t, k = "guild.set",
            d = { officerRank = 2 } } } }, "GUILD", nil, "NORMAL")
        world:Advance(30)
        assert.are.equal("onote", bob.ns:GuildData().ledger.entries[id].k)
        assert.is_false(bob.ns.Ledger:IsOfficerKey("Mal-Realm"))
    end)
end)

describe("Ledger rank changes and first-seen times", function()
    local L
    before_each(function() L = helpers.client({ login = false }):Load().ns.Ledger end)
    local seq = 0
    local function entry(a, t, k, d, seen, v)
        seq = seq + 1
        local e = L._clean({ a = a, s = seq, t = t, k = k, d = d })
        e.seen, e.v = seen, v
        return e
    end
    local function team(a, t, id, seen, v)
        return entry(a, t, "team.create", { id = id, name = id, size = 10, leader = a }, seen, v)
    end
    local live = { ["Gm-Realm"] = 0, ["Off-Realm"] = 3, ["Two-Realm"] = 1 }
    local function now(k) return live[k] end

    it("ends a demoted officer's rights for entries first seen after the demotion, before any record", function()
        local seen = { ["Off-Realm"] = { { 1, 100 }, { 3, 200 } } }
        local s = L._replay({
            entry("Gm-Realm", 1, "rank", { r = { ["Off-Realm"] = 1 } }),
            team("Off-Realm", 2, "early", 150),
            team("Off-Realm", 3, "late", 250),
            team("Off-Realm", 4, "vouched", 260, true),
            team("Off-Realm", 5, "old"),
        }, now, seen)
        assert.is_not_nil(s.teams.early)
        assert.is_nil(s.teams.late)
        assert.is_not_nil(s.teams.vouched)
        assert.is_not_nil(s.teams.old)
        assert.is_true(s.doubted[L._id({ a = "Off-Realm", s = seq - 2 })])
        assert.is_false(s.isOfficer("Off-Realm"))
    end)

    it("refuses an entry dated before a recorded demotion when it was first seen after it", function()
        local s = L._replay({
            entry("Gm-Realm", 1, "rank", { r = { ["Off-Realm"] = 1 } }, 10),
            team("Off-Realm", 2, "kept", 20),
            entry("Gm-Realm", 10, "rank", { r = { ["Off-Realm"] = 3 } }, 30),
            team("Off-Realm", 5, "backdated", 40),
            team("Off-Realm", 6, "relayed", 45, true),
        }, now)
        assert.is_not_nil(s.teams.kept)
        assert.is_nil(s.teams.backdated)
        assert.is_not_nil(s.teams.relayed)
    end)

    it("replays history held before first-seen times exactly as before", function()
        local s = L._replay({
            entry("Gm-Realm", 1, "rank", { r = { ["Off-Realm"] = 1 } }),
            team("Off-Realm", 2, "a"),
            entry("Gm-Realm", 10, "rank", { r = { ["Off-Realm"] = 3 } }),
            team("Off-Realm", 5, "backdated"),
            team("Off-Realm", 11, "after"),
        }, now, { ["Off-Realm"] = { { 3, 1 } } })
        assert.is_not_nil(s.teams.a)
        assert.is_not_nil(s.teams.backdated)
        assert.is_nil(s.teams.after)
    end)

    it("lets an officer record a demotion below their own rank and nothing at or above it", function()
        local ranks = { ["Gm-Realm"] = 0, ["Two-Realm"] = 1, ["Ann-Realm"] = 4, ["Bob-Realm"] = 2, ["Cid-Realm"] = 1,
            ["Dan-Realm"] = 2 }
        local s = L._replay({
            entry("Gm-Realm", 1, "rank", { r = { ["Two-Realm"] = 1, ["Ann-Realm"] = 2, ["Bob-Realm"] = 2,
                ["Cid-Realm"] = 1, ["Dan-Realm"] = 5 } }),
            entry("Two-Realm", 2, "rank", { r = { ["Ann-Realm"] = 4 } }),
            entry("Two-Realm", 3, "rank", { r = { ["Bob-Realm"] = 1 } }),
            entry("Two-Realm", 4, "rank", { r = { ["Cid-Realm"] = 3 } }),
            entry("Two-Realm", 5, "rank", { r = { ["Dan-Realm"] = 3 } }),
            entry("Two-Realm", 6, "rank", { r = { ["Gm-Realm"] = 5 } }),
            entry("Bob-Realm", 7, "rank", { r = { ["Ann-Realm"] = 9 } }),
        }, function(k) return ranks[k] end)
        assert.are.equal(4, s.ranks["Ann-Realm"])
        assert.are.equal(2, s.ranks["Bob-Realm"])
        assert.are.equal(1, s.ranks["Cid-Realm"])
        assert.are.equal(5, s.ranks["Dan-Realm"])
        assert.is_nil(s.ranks["Gm-Realm"])
        assert.are.same({ ["Ann-Realm"] = 4 }, L._demotions({ ["Ann-Realm"] = 2, ["Cid-Realm"] = 1, ["Dan-Realm"] = 5 },
            { ["Ann-Realm"] = 4, ["Cid-Realm"] = 3, ["Dan-Realm"] = 3, ["New-Realm"] = 6 }, 1))
    end)

    it("asks for signatures on a game dated before signing began but first seen after it", function()
        local before, after = L.SIGN_FROM - 100, L.SIGN_FROM + 100
        local function game(id, seen, v)
            return entry("Ann-Realm", before, "pk.game", { id = id, variant = "holdem",
                players = "Ann-Realm=50,Bob-Realm=-50" }, seen, v)
        end
        local function duel(id, seen)
            return entry("Ann-Realm", before, "dr.game", { id = id, kind = "duel", pot = 10,
                players = "Ann-Realm,Bob-Realm", owe = "Bob-Realm>Ann-Realm:10" }, seen)
        end
        local s = L._replay({ game("p-old"), game("p-early", before), game("p-late", after),
            game("p-vouched", after, true), duel("d-old"), duel("d-late", after) }, now)
        local nets = {}
        for _, g in ipairs(L._countedPoker(s)) do nets[g.id] = g.players end
        assert.are.equal("Ann-Realm=50,Bob-Realm=-50", nets["p-old"])
        assert.are.equal("Ann-Realm=50,Bob-Realm=-50", nets["p-early"])
        assert.are.equal("Ann-Realm=50,Bob-Realm=-50", nets["p-vouched"])
        assert.is_nil(nets["p-late"])
        local duels = {}
        for _, g in ipairs(L._countedDeathroll(s)) do duels[g.id] = true end
        assert.is_true(duels["d-old"])
        assert.is_nil(duels["d-late"])
    end)
end)

describe("Ledger rank trust between clients", function()
    local world
    before_each(function() world = helpers.world() end)

    local function login(name, opts)
        opts = opts or {}
        opts.name = name
        opts.seed = opts.seed or #name * 101
        return (helpers.client(opts, world))
    end

    local function setRank(client, rank)
        client:GuildRow().rankIndex = rank
        client.rankIndex = rank
        for _, c in ipairs(world:Online()) do c:Fire("GUILD_ROSTER_UPDATE", true) end
        world:Advance(2)
    end

    local function forge(client, t, k, d)
        local led = client.ns:GuildData().ledger
        led.seq = (led.seq or 0) + 1
        client.ns.Comm:Send("LEDGER", { e = { { a = client:FullName(), s = led.seq, t = t, k = k, d = d } } },
            "GUILD", nil, "NORMAL")
    end

    it("refuses a demoted officer's team delete while the Guild Master is offline", function()
        local gm = login("Gm", { rankIndex = 0, officer = true })
        local two = login("Two", { rankIndex = 1, officer = true })
        local ann = login("Ann", { rankIndex = 2, officer = true })
        local bob = login("Bob", { rankIndex = 4 })
        world:Advance(30)
        assert.is_true(gm.ns.Ledger:Add("guild.set", { officerRank = 2 }))
        assert.is_true(gm.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }))
        world:Advance(10)
        gm:Logout()
        world:Advance(5)
        assert.is_true(bob.ns.Ledger:IsOfficerKey("Ann-Realm"))
        setRank(ann, 3)
        forge(ann, ann.ns.Ledger:Now(), "team.delete", { id = "t1" })
        world:Advance(5)
        assert.is_not_nil(bob.ns.Ledger:State().teams.t1)
        world:Advance(40)
        assert.is_not_nil(bob.ns.Ledger:State().teams.t1)
        assert.is_not_nil(two.ns.Ledger:State().teams.t1)
        assert.are.equal(3, bob.ns.Ledger:State().ranks["Ann-Realm"])
        assert.is_false(ann.ns.Ledger:Add("team.delete", { id = "t1" }))
        assert.are.same({}, bob.errors)
        assert.are.same({}, two.errors)
    end)

    it("refuses a backdated entry after a recorded demotion on every copy", function()
        local gm = login("Gm", { rankIndex = 0, officer = true })
        local ann = login("Ann", { rankIndex = 1, officer = true })
        local bob = login("Bob")
        local gil = login("Gil")
        world:Advance(30)
        assert.is_true(gm.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }))
        world:Advance(10)
        local officerTime = ann.ns.Ledger:Now()
        world:Advance(60)
        setRank(ann, 2)
        world:Advance(10)
        assert.are.equal(2, gil.ns.Ledger:State().ranks["Ann-Realm"])
        forge(ann, officerTime, "team.delete", { id = "t1" })
        world:Advance(20)
        for _, c in ipairs({ gm, bob, gil }) do
            assert.is_not_nil(c.ns.Ledger:State().teams.t1)
            assert.are.same({}, c.errors)
        end
        local back = helpers.client({ name = "Bob", seed = 5, login = false }, world)
        bob:Logout()
        back.saved = bob.saved
        back:Login()
        world:Advance(5)
        assert.is_not_nil(back.ns.Ledger:State().teams.t1)
    end)

    it("keeps the guild's history unchanged when an older copy's saved entries carry no first-seen times", function()
        local gm = login("Gm", { rankIndex = 0, officer = true })
        local ann = login("Ann", { rankIndex = 1, officer = true })
        local bob = login("Bob")
        world:Advance(30)
        assert.is_true(ann.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Ann-Realm" }))
        world:Advance(10)
        bob:Logout()
        local function strip(t)
            for _, v in pairs(t) do
                if type(v) == "table" then
                    if v.a and v.s and v.k then v.seen, v.v = nil, nil else strip(v) end
                end
            end
        end
        strip(bob.saved)
        setRank(ann, 2)
        world:Advance(10)
        local back = helpers.client({ name = "Bob", seed = 5, login = false }, world)
        back.saved = bob.saved
        back:Login()
        world:Advance(30)
        assert.is_not_nil(back.ns.Ledger:State().teams.t1)
        assert.is_not_nil(gm.ns.Ledger:State().teams.t1)
        assert.are.same({}, back.errors)
    end)

    it("has a demoting officer record the demotion and never a promotion", function()
        local gm = login("Gm", { rankIndex = 0, officer = true })
        local two = login("Two", { rankIndex = 1, officer = true })
        local ann = login("Ann", { rankIndex = 2, officer = true })
        local bob = login("Bob", { rankIndex = 4 })
        world:Advance(30)
        assert.is_true(gm.ns.Ledger:Add("guild.set", { officerRank = 2 }))
        world:Advance(10)
        gm:Logout()
        world:Advance(5)
        setRank(bob, 3)
        world:Advance(40)
        assert.are.equal(4, two.ns.Ledger:State().ranks["Bob-Realm"])
        setRank(ann, 3)
        world:Advance(40)
        assert.are.equal(3, two.ns.Ledger:State().ranks["Ann-Realm"])
        assert.are.equal(3, bob.ns.Ledger:State().ranks["Ann-Realm"])
        assert.is_false(two.ns.Ledger:Add("rank", { r = { ["Bob-Realm"] = 2 } }))
        assert.is_false(two.ns.Ledger:Add("rank", { r = { ["Ann-Realm"] = 1 } }))
        assert.is_false(two.ns.Ledger:Add("rank", { r = { ["Two-Realm"] = 0 } }))
        assert.are.same({}, two.errors)
    end)
end)

describe("Ledger own entries after a crash", function()
    local world
    before_each(function() world = helpers.world() end)

    it("moves a reused entry number, keeps the guild's copy and keeps waiting entries on request", function()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, officer = true, seed = 3 }, world)
        local bob = helpers.client({ name = "Bob", seed = 4 }, world)
        local ann = helpers.client({ name = "Ann", seed = 5 }, world)
        world:Advance(30)
        ann:Save()
        gm:Logout()
        local list = {}
        for i = 1, 30 do list[i] = { "need", { list = "item" .. i } } end
        assert.are.equal(30, ann.ns.Ledger:AddMany(list))
        world:Advance(10)
        ann.online = false
        ann:GuildRow().online = false
        ann:Login()
        world:Advance(3)
        assert.is_true(ann.ns.Ledger:Add("need", { list = "after" }))
        local first = ann.ns:GuildData().ledger.seq
        world:Advance(180)
        local found
        for _, e in pairs(bob.ns:GuildData().ledger.entries) do
            if e.k == "need" and e.d.list == "after" then found = e end
        end
        assert.is_not_nil(found)
        assert.is_true(found.s > first)
        local status = ann.ns.Ledger:Status()
        assert.are.equal(30, status.waiting)
        assert.are.equal(30, #ann.ns.Ledger:OwnWaiting())
        assert.are.equal(30, ann.ns.Ledger:KeepOwn())
        assert.are.equal(0, ann.ns.Ledger:Status().waiting)
        assert.is_true(ann.ns.Ledger:Add("need", { list = "later" }))
        world:Advance(10)
        assert.are.equal("later", bob.ns.Ledger:Needs("Ann-Realm").list[1])
        assert.are.same({}, ann.errors)
        assert.are.same({}, bob.errors)
    end)

    it("numbers new entries past the character's own held entries, waiting ones too", function()
        local ann = helpers.client({ name = "Ann", seed = 5 }, world)
        world:Advance(30)
        local L = ann.ns.Ledger
        local led = ann.ns:GuildData().ledger
        local far = L:Now() - L.SEQ_EPOCH + 500
        led.entries["Ann-Realm#" .. far] = { a = "Ann-Realm", s = far, t = L:Now() - 50, k = "need",
            d = { list = "x" }, prov = true }
        led.seq = 0
        ann:Reload()
        world:Advance(3)
        assert.is_true(ann.ns.Ledger:Add("need", { list = "y" }))
        assert.are.equal(far + 1, ann.ns:GuildData().ledger.seq)
    end)

    it("never sends a first-seen time or vouch mark on the wire", function()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, officer = true, seed = 3 }, world)
        world:Advance(30)
        assert.is_true(gm.ns.Ledger:Add("need", { list = "x" }))
        world:Advance(5)
        local led = gm.ns:GuildData().ledger
        local sawOne = false
        for _, e in pairs(led.entries) do
            if e.k == "need" then
                sawOne = true
                assert.is_number(e.seen)
            end
        end
        assert.is_true(sawOne)
        for _, env in ipairs(helpers.decodeSent(gm)) do
            for _, e in ipairs(env.t == "LEDGER" and env.d.e or {}) do
                assert.is_nil(e.seen)
                assert.is_nil(e.v)
                assert.is_nil(e.prov)
            end
        end
    end)
end)
