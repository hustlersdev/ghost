local helpers = require("helpers")

local function plain(value, seen)
    if type(value) ~= "table" then
        if type(value) == "function" then return nil end
        return value
    end
    seen = seen or {}
    if seen[value] then return seen[value] end
    local out = {}
    seen[value] = out
    for k, v in pairs(value) do
        if k ~= "tail" and k ~= "countedPoker" and k ~= "gen" and type(v) ~= "function" then out[k] = plain(v, seen) end
    end
    return out
end

describe("Sync efficiency", function()
    local world

    before_each(function() world = helpers.world() end)

    local function login(name, opts)
        opts = opts or {}
        opts.name = name
        opts.seed = opts.seed or #name * 101
        return (helpers.client(opts, world))
    end

    describe("ledger replay", function()
        it("adds new entries to the built state without replaying the whole ledger", function()
            local gm = login("Gm", { rankIndex = 0 })
            world:Advance(30)
            local L = gm.ns.Ledger
            assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }))
            L:State()
            local replays = 0
            local replay = L._replay
            L._replay = function(...)
                replays = replays + 1
                return replay(...)
            end
            assert.is_true(L:Add("team.create", { id = "t2", name = "Alt", size = 10, leader = "Gm-Realm" }))
            assert.is_true(L:Store({ a = "Ann-Realm", s = 1, t = L:Now() + 1, k = "away.remove", d = { id = "x" } },
                true))
            assert.are.equal("Alt", L:State().teams.t2.name)
            L._replay = replay
            assert.are.equal(0, replays)
        end)

        it("ends with the same state as a full replay", function()
            local gm = login("Gm", { rankIndex = 0 })
            local ann = login("Ann")
            world:Advance(30)
            local L = gm.ns.Ledger
            assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Ann-Realm" }))
            world:Advance(2)
            assert.is_true(L:Add("event.create", { id = "e1", name = "Hyjal", at = L:Now() + 86400 }))
            world:Advance(2)
            assert.is_true(ann.ns.Ledger:Add("away.set", { id = "a1", from = 20000, to = 20002 }))
            world:Advance(2)
            assert.is_true(L:Add("guild.set", { officerRank = 2 }))
            assert.is_false(L:Add("team.create", { id = "t1", name = "Twice", size = 10, leader = "Gm-Realm" }))
            world:Advance(10)
            for _, c in ipairs({ gm, ann }) do
                local built = plain(c.ns.Ledger:State())
                c.ns.Ledger:Changed()
                local again = plain(c.ns.Ledger:State())
                assert.are.same(again, built)
            end
            assert.are.equal("Core", L:State().teams.t1.name)
            assert.are.same({}, gm.errors)
            assert.are.same({}, ann.errors)
        end)

        it("replays in full when an entry arrives out of order", function()
            local gm = login("Gm", { rankIndex = 0 })
            world:Advance(30)
            local L = gm.ns.Ledger
            assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }))
            L:State()
            local replays = 0
            local replay = L._replay
            L._replay = function(...)
                replays = replays + 1
                return replay(...)
            end
            assert.is_true(L:Store({ a = "Ann-Realm", s = 1, t = 5, k = "away.remove", d = { id = "x" } }, true))
            L:State()
            L._replay = replay
            assert.are.equal(1, replays)
        end)

        it("does not replay for every batch to learn the officer rank", function()
            local gm = login("Gm", { rankIndex = 0 })
            world:Advance(30)
            local L = gm.ns.Ledger
            L:State()
            local before = L._officerRankNow()
            L:Changed()
            local replays = 0
            local replay = L._replay
            L._replay = function(...)
                replays = replays + 1
                return replay(...)
            end
            assert.are.equal(before, L._officerRankNow())
            L._replay = replay
            assert.are.equal(0, replays)
        end)
        it("learns a new officer rank from a relayed guild setting confirmed later", function()
            local gm = login("Gm", { rankIndex = 0 })
            world:Advance(30)
            local L = gm.ns.Ledger
            L:State()
            local e = { a = "Gm-Realm", s = gm.ns:GuildData().ledger.seq + 5, t = L:Now(), k = "guild.set",
                d = { officerRank = 3 } }
            assert.is_true(L:Store(e))
            assert.is_true(L:Store(e, true))
            assert.are.equal(3, L._officerRankNow())
        end)
    end)

    describe("summaries", function()
        local L
        before_each(function() L = login("Gm", { rankIndex = 0 }).ns.Ledger end)

        local function entries(spec)
            local out = {}
            for author, seqs in pairs(spec) do
                for _, s in ipairs(seqs) do
                    local e = L._clean({ a = author, s = s, t = s, k = "away.remove", d = { id = "x" } })
                    out[L._id(e)] = e
                end
            end
            return out
        end

        it("catches up only when the other copy holds more in the shared range", function()
            local mine = entries({ ["Ann-Realm"] = { 1, 2, 3 } })
            local theirs = L._summary(entries({ ["Ann-Realm"] = { 1, 3 } }))
            assert.are.same({}, L._differs(mine, theirs))
            local more = L._summary(entries({ ["Ann-Realm"] = { 1, 2, 3 } }))
            more["Ann-Realm"][3] = more["Ann-Realm"][3] + 1
            assert.are.same({ "Ann-Realm" }, L._differs(mine, more))
            local short = entries({ ["Ann-Realm"] = { 1, 3 } })
            assert.are.same({ "Ann-Realm" }, L._differs(short, L._summary(mine)))
        end)

        it("sends the most recent authors when the summary is over the cap, and says so", function()
            local sum = {}
            for i = 1, L.MAX_SUMMARY + 20 do sum["P" .. i .. "-Realm"] = { i, 1, 0, i } end
            local trimmed, more = L._trimSummary(sum)
            assert.is_true(more)
            local n = 0
            for _ in pairs(trimmed) do n = n + 1 end
            assert.are.equal(L.MAX_SUMMARY, n)
            assert.is_nil(trimmed["P1-Realm"])
            assert.is_not_nil(trimmed["P" .. (L.MAX_SUMMARY + 20) .. "-Realm"])
            local same, none = L._trimSummary({ ["Ann-Realm"] = { 1, 1, 0, 1 } })
            assert.is_false(none)
            assert.is_not_nil(same["Ann-Realm"])
        end)

        it("does not resend whole histories for authors left out of a partial summary", function()
            local mine = entries({ ["Ann-Realm"] = { 1, 2 }, ["Bob-Realm"] = { 1 } })
            local sum = L._summary(entries({ ["Ann-Realm"] = { 1 } }))
            assert.are.same({ "Bob-Realm#1", "Ann-Realm#2" }, L._missing(mine, sum))
            assert.are.same({ "Ann-Realm#2" }, L._missing(mine, sum, true))
            local big = {}
            for i = 1, L.MAX_SUMMARY + 5 do big["P" .. i .. "-Realm"] = { 1, 1, 0, 1 } end
            local clean, cut = L._cleanSummary(big)
            assert.is_true(cut)
            local _, whole = L._cleanSummary({ ["Ann-Realm"] = { 1, 1, 0, 1 } })
            assert.is_false(whole)
            assert.is_not_nil(next(clean))
        end)
    end)

    describe("sending", function()
        it("keeps guild messages flowing after a raid message is refused outside a group", function()
            local ann = login("Ann")
            world:Advance(30)
            local Comm = ann.ns.Comm
            local raid
            Comm:Send("ROLL_ASK", {}, "RAID", nil, "ALERT", function(ok) raid = ok end)
            world:Advance(2)
            assert.is_false(raid)
            assert.is_false((Comm:IsHeld("GUILD")))
            local guild
            Comm:Send("PING", {}, "GUILD", nil, "NORMAL", function(ok) guild = ok end)
            world:Advance(2)
            assert.is_true(guild)
            assert.are.equal(0, Comm:QueueSize())
        end)

        it("never interleaves two long messages of different priority on one channel", function()
            local ann = login("Ann")
            local bob = login("Bob")
            world:Advance(60)
            local got = {}
            bob.ns.Comm:Register("BIG", function(payload) got[#got + 1] = payload.n end)
            local function words(seed)
                local w = {}
                for i = 1, 300 do w[i] = ("w%03d-%x"):format(i, i * seed) end
                return w
            end
            ann.ns.Comm:Send("BIG", { n = 1, w = words(7919) }, "GUILD", nil, "BULK")
            ann.ns.Comm:Send("BIG", { n = 2, w = words(104729) }, "GUILD", nil, "NORMAL")
            world:Advance(120)
            table.sort(got)
            assert.are.same({ 1, 2 }, got)
        end)

        it("stops reading a guildmate who sends an oversized message", function()
            local ann = login("Ann")
            world:Advance(30)
            local Comm = ann.ns.Comm
            local heard = 0
            Comm:Register("PING", function() heard = heard + 1 end)
            Comm:Receive(("x"):rep(ann.ns.Codec.MAX_ENCODED + 1), "GUILD", "Bob")
            Comm:Receive(helpers.envelope(ann, "PING", {}), "GUILD", "Bob")
            assert.are.equal(1, heard)
            local big = ("a"):rep(ann.ns.Codec.MAX_DECODED + 10)
            Comm:Receive(helpers.envelope(ann, "PING", { x = big }), "GUILD", "Bob")
            Comm:Receive(helpers.envelope(ann, "PING", {}), "GUILD", "Bob")
            assert.are.equal(1, heard)
            Comm:Receive(helpers.envelope(ann, "PING", {}), "WHISPER", "Bob")
            Comm:Receive(helpers.envelope(ann, "PING", {}), "GUILD", "Cat")
            assert.are.equal(3, heard)
        end)

        it("needs two guildmates on a newer release before calling this copy outdated", function()
            local ann = login("Ann")
            world:Advance(30)
            local Comm = ann.ns.Comm
            local function from(sender, av)
                local text = ann.ns.Codec.Encode({ v = ann.ns.protocol, av = av, t = "PING", d = {} })
                Comm:Receive(text, "GUILD", sender)
            end
            from("Bob", "99.0.0")
            assert.is_nil(Comm.newestVersion)
            from("Bob", "99.0.0")
            assert.is_nil(Comm.newestVersion)
            from("Cat", "99.0.0-beta.1")
            from("Dan", "99.0.0-beta.1")
            assert.is_nil(Comm.newestVersion)
            from("Cat", "99.0.0")
            assert.are.equal("99.0.0", Comm.newestVersion)
        end)
    end)

    describe("answers during a boss fight", function()
        it("holds ledger answers while sends are held, so the first answer after the fight wins", function()
            local gm = login("Gm", { rankIndex = 0 })
            local ann = login("Ann")
            world:Advance(30)
            for i = 1, 12 do
                assert.is_true(gm.ns.Ledger:Add("event.create", { id = "e" .. i, name = "Event " .. i,
                    at = gm.ns.Ledger:Now() + 86400 * i }))
                world:Advance(1)
            end
            world:Advance(30)
            ann:StartEncounter()
            local bob = login("Bob")
            world:Advance(120)
            local sentBefore = #ann.sent
            ann:EndEncounter(true)
            world:Advance(120)
            local resent = 0
            for _, env in ipairs(helpers.decodeSent(ann)) do
                if env.t == "LEDGER" then resent = resent + #env.d.e end
            end
            assert.is_true(sentBefore <= #ann.sent)
            assert.is_true(resent < 12)
            local held = 0
            for _ in pairs(bob.ns:GuildData().ledger.entries) do held = held + 1 end
            assert.is_true(held >= 12)
            assert.are.same({}, ann.errors)
        end)
    end)
end)
