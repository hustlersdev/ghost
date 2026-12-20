local helpers = require("helpers")

local function encode(c, msgType, payload, av)
    return c.ns.Codec.Encode({ v = c.ns.protocol, av = av, t = msgType, d = payload or {} })
end

local function sentOn(c, msgType)
    local out = {}
    for _, env in ipairs(helpers.decodeSent(c)) do
        if env.t == msgType then out[#out + 1] = env end
    end
    return out
end

local function signFromZero(clients)
    for _, c in ipairs(clients) do c.ns.Ledger.SIGN_FROM = 0 end
end

describe("Addon message security", function()
    describe("who may whisper", function()
        it("drops group messages whispered by a player outside the group and the guild", function()
            local world = helpers.world()
            local ann = helpers.client({ name = "Ann" }, world)
            world:Advance(30)
            local got = 0
            ann.ns.Comm:Register("SR_STATE", function() got = got + 1 end)
            ann.ns.Comm:Receive(helpers.envelope(ann, "SR_STATE", {}), "WHISPER", "Stranger")
            assert.are.equal(0, got)
            assert.is_false(ann.ns.Comm:Send("PK_STATE", {}, "WHISPER", "Stranger"))
        end)

        it("takes group messages by whisper from a player in the group", function()
            local world = helpers.world()
            local ann = helpers.client({ name = "Ann", group = 1 }, world)
            world:Advance(30)
            ann.env.GetNumGroupMembers = function() return 2 end
            ann.env.GetRaidRosterInfo = function(i) return ({ "Ann", "Pug" })[i] end
            local got = 0
            ann.ns.Comm:Register("SR_STATE", function() got = got + 1 end)
            ann.ns.Comm:Receive(helpers.envelope(ann, "SR_STATE", {}), "WHISPER", "Pug")
            ann.ns.Comm:Receive(helpers.envelope(ann, "SR_STATE", {}), "WHISPER", "Other")
            assert.are.equal(1, got)
        end)

        it("turns whispers away while the roster is empty and once a member has left", function()
            local world = helpers.world()
            local ann = helpers.client({ name = "Ann" }, world)
            world:Advance(30)
            local got = 0
            ann.ns.Comm:Register("REPORT_REQ", function() got = got + 1 end)
            local g = ann.ns:GuildData()
            g.members = {}
            ann.ns.Comm:Receive(helpers.envelope(ann, "REPORT_REQ", {}), "WHISPER", "Stranger")
            assert.are.equal(0, got)
            g.members["Gone-Realm"] = { left = true }
            ann.ns.Comm.heardInGuild["Gone-Realm"] = true
            ann.ns.Comm:Receive(helpers.envelope(ann, "REPORT_REQ", {}), "WHISPER", "Gone")
            assert.are.equal(0, got)
            ann.ns.Comm.heardInGuild["New-Realm"] = true
            ann.ns.Comm:Receive(helpers.envelope(ann, "REPORT_REQ", {}), "WHISPER", "New")
            assert.are.equal(1, got)
        end)

        it("reads release versions only from guild and group senders", function()
            local world = helpers.world()
            local ann = helpers.client({ name = "Ann" }, world)
            world:Advance(30)
            local Comm = ann.ns.Comm
            Comm:Receive(encode(ann, "LFG", {}, "99.0.0"), "CHANNEL", "Stranger")
            Comm:Receive(encode(ann, "REPORT_REQ", {}, "98.0.0"), "WHISPER", "Stranger")
            assert.is_nil(Comm.newestVersion)
            assert.is_nil(Comm.versions["Stranger-Realm"])
            Comm:Receive(encode(ann, "PING", {}, "97.0.0"), "GUILD", "Pal")
            Comm:Receive(encode(ann, "PING", {}, "97.0.0"), "GUILD", "Mate")
            assert.are.equal("97.0.0", Comm.newestVersion)
        end)
    end)

    describe("poker and pug messages", function()
        it("ignores a guild table whispered by someone outside the guild and keeps table numbers numeric", function()
            local world = helpers.world()
            local ann = helpers.client({ name = "Ann", group = 1 }, world)
            local bob = helpers.client({ name = "Bob", group = 1 }, world)
            world:Advance(30)
            local seats = { { key = "Ann-Realm", stack = 1000 } }
            ann.ns.Comm.heardInGroup["Stranger-Realm"] = true
            ann.ns.Comm:Receive(helpers.envelope(ann, "PK_STATE", { id = "Stranger-Realm#p1", host = "Stranger-Realm",
                where = "guild", seats = seats, ranked = true, buyin = 1e9, state = "open", n = 1 }),
                "WHISPER", "Stranger")
            assert.is_nil(ann.ns.Poker.tables["Stranger-Realm#p1"])
            ann.ns.Comm:Receive(helpers.envelope(ann, "PK_STATE", { id = "Bob-Realm#p1", host = "Bob-Realm",
                where = "group", seats = seats, state = "open", n = "|cffff0000fake|r" }), "RAID", "Bob")
            assert.are.equal(0, ann.ns.Poker.tables["Bob-Realm#p1"].n)
            assert.are.same({}, bob.errors)
        end)

        it("ignores poker table state whose id belongs to another host", function()
            local world = helpers.world()
            local ann = helpers.client({ name = "Ann", group = 1 }, world)
            helpers.client({ name = "Bob", group = 1 }, world)
            world:Advance(30)
            ann.ns.Comm:Receive(helpers.envelope(ann, "PK_STATE", { id = "Cal-Realm#p1", host = "Bob-Realm",
                where = "group", seats = {}, state = "open", n = 1 }), "RAID", "Bob")
            assert.is_nil(ann.ns.Poker.tables["Cal-Realm#p1"])
        end)

        it("takes a poker table handed over only from that table's host", function()
            local world = helpers.world()
            local ann = helpers.client({ name = "Ann", group = 1 }, world)
            helpers.client({ name = "Bob", group = 1 }, world)
            world:Advance(30)
            local seats = { { seat = 1, key = "Bob-Realm", stack = 100, mv = true },
                { seat = 2, key = "Ann-Realm", stack = 100, mv = true }, { seat = 3, key = "*Thrall", stack = 100 } }
            ann.ns.Comm:Receive(helpers.envelope(ann, "PK_STATE", { id = "Bob-Realm#p1", host = "Bob-Realm",
                where = "group", seats = seats, state = "open", n = 1, buyin = 100, max = 9 }), "RAID", "Bob")
            ann.ns.Comm:Receive(helpers.envelope(ann, "PK_MOVE", { id = "Bob-Realm#p1",
                seats = { { seat = 2, key = "Ann-Realm", stack = 999999 } } }), "WHISPER", "Cal")
            assert.is_nil(next(ann.ns.Poker.hosted))
        end)

        it("takes a pug's spec report only from the group channels", function()
            local world = helpers.world()
            local off = helpers.client({ name = "Off", rankIndex = 0, group = 1 }, world)
            world:Advance(30)
            local added = 0
            local real = off.ns.Ledger.AddMany
            off.ns.Ledger.AddMany = function(self, list, ...)
                for _, item in ipairs(list) do if item[1] == "pug" then added = added + 1 end end
                return real(self, list, ...)
            end
            off.ns.Comm.heardInGroup["Pug-Realm"] = true
            off.ns.Comm:Receive(helpers.envelope(off, "PUG_INFO", { spec = "Fury" }), "WHISPER", "Pug")
            world:Advance(60)
            assert.are.equal(0, added)
        end)
    end)

    describe("officers-only absence notes", function()
        it("sends the note only to officers and keeps it on the author's own copy", function()
            local world = helpers.world()
            local gm = helpers.client({ name = "Gm", rankIndex = 0, officer = true }, world)
            local bob = helpers.client({ name = "Bob", rankIndex = 3 }, world)
            local cat = helpers.client({ name = "Cat", rankIndex = 3 }, world)
            world:Advance(120)
            local day = 86400
            local from = math.floor(bob.ns.Ledger:Now() / day + 3) * day
            assert.is_true(bob.ns.Ledger:Add("away.set", { id = "a1", from = from, to = from + day,
                note = "Hospital visit", officers = true }))
            assert.is_true(bob.ns.Ledger:Add("away.set", { id = "a2", from = from + 5 * day, to = from + 6 * day,
                note = "Wedding" }))
            world:Advance(60)
            for _, env in ipairs(sentOn(bob, "LEDGER")) do
                for _, e in ipairs(env.d.e) do
                    if e.d.id == "a1" then
                        assert.is_nil(e.d.note)
                        assert.are.equal(1, e.r)
                    end
                end
            end
            local function note(c, id)
                for _, e in pairs(c.ns:GuildData().ledger.entries) do
                    if e.k == "away.set" and e.d.id == id then return e.d.note, e.r end
                end
            end
            assert.is_nil((note(cat, "a1")))
            assert.are.equal("Wedding", (note(cat, "a2")))
            assert.are.equal("Hospital visit", (note(gm, "a1")))
            assert.are.equal("Hospital visit", (note(bob, "a1")))
            bob.ns.Ledger:PurgePrivate()
            assert.are.equal("Hospital visit", (note(bob, "a1")))
            for _, env in ipairs(sentOn(bob, "LEDGER_O")) do assert.are.equal("WHISPER", env.channel) end
            for _, c in ipairs({ gm, bob, cat }) do assert.are.same({}, c.errors) end
        end)

        it("answers an officer's ask for a note it wrote by whisper", function()
            local world = helpers.world()
            local bob = helpers.client({ name = "Bob", rankIndex = 3 }, world)
            world:Advance(60)
            local day = 86400
            local from = math.floor(bob.ns.Ledger:Now() / day + 3) * day
            assert.is_true(bob.ns.Ledger:Add("away.set", { id = "a1", from = from, to = from + day,
                note = "Private", officers = true }))
            world:Advance(10)
            local gm = helpers.client({ name = "Gm", rankIndex = 0, officer = true }, world)
            world:Advance(240)
            for _, e in pairs(gm.ns:GuildData().ledger.entries) do
                if e.k == "away.set" then assert.are.equal("Private", e.d.note) end
            end
        end)
    end)

    describe("game results", function()
        local world, ann, bob, cat, mal
        before_each(function()
            world = helpers.world()
            ann = helpers.client({ name = "Ann", rankIndex = 3 }, world)
            bob = helpers.client({ name = "Bob", rankIndex = 3 }, world)
            cat = helpers.client({ name = "Cat", rankIndex = 3 }, world)
            mal = helpers.client({ name = "Mal", rankIndex = 3 }, world)
            world:Advance(120)
            signFromZero({ ann, bob, cat, mal })
        end)

        local function pk(c, data)
            data.variant, data.value, data.ranked, data.n, data.hands = "holdem", 0, 1, 1, 3
            data.id = c.ns.Ledger:NewId("p")
            return c.ns.Ledger:Add("pk.game", data)
        end

        it("never counts a forged poker result against a player who did not sit at that table", function()
            local start = cat.ns.Poker:Wallet("Bob-Realm")
            assert.is_true(pk(mal, { players = "Bob-Realm=-5000,Mal-Realm=5000", tb = "Mal-Realm#p1" }))
            world:Advance(30)
            assert.are.equal(start, cat.ns.Poker:Wallet("Bob-Realm"))
            assert.are.equal(start, cat.ns.Poker:Wallet("Mal-Realm"))
            assert.are.equal(0, #cat.ns.Ledger:PokerGames())
        end)

        it("counts a result once every player who sat has signed it, up to what they bought in", function()
            local start = cat.ns.Poker:Wallet("Bob-Realm")
            bob.ns.Poker._noteSat({ id = "Ann-Realm#p1", buyin = 2000 }, "sit")
            assert.is_true(pk(ann, { players = "Ann-Realm=500,Bob-Realm=-500", tb = "Ann-Realm#p1" }))
            world:Advance(30)
            assert.are.equal(start - 500, cat.ns.Poker:Wallet("Bob-Realm"))
            assert.are.equal(start + 500, cat.ns.Poker:Wallet("Ann-Realm"))
            assert.is_true(pk(ann, { players = "Ann-Realm=5000,Bob-Realm=-5000", tb = "Ann-Realm#p1" }))
            world:Advance(30)
            assert.are.equal(start - 500, cat.ns.Poker:Wallet("Bob-Realm"))
            assert.are.equal(start, cat.ns.Poker:Wallet("Ann-Realm"))
        end)

        it("caps what a table of AI players can pay out", function()
            local start = cat.ns.Poker:Wallet("Mal-Realm")
            assert.is_true(pk(mal, { players = "*Tyrande=-900000,Mal-Realm=900000", tb = "Mal-Realm#p2" }))
            world:Advance(30)
            assert.are.equal(start, cat.ns.Poker:Wallet("Mal-Realm"))
            assert.is_true(pk(mal, { players = "*Thrall=-300,Mal-Realm=300", tb = "Mal-Realm#p3" }))
            world:Advance(30)
            assert.are.equal(start + 300, cat.ns.Poker:Wallet("Mal-Realm"))
        end)

        it("shows a deathroll debt only once the player who owes has signed it", function()
            assert.is_true(mal.ns.Ledger:Add("dr.game", { id = "d1", n = 1, kind = "duel", pot = 100000,
                players = "Mal-Realm,Bob-Realm", owe = "Bob-Realm>Mal-Realm:100000", lb = "Mal-Realm#1" }))
            world:Advance(30)
            assert.are.equal(0, #cat.ns.Deathroll:Debts())
            bob.ns.Deathroll._noteRoll({ id = "Ann-Realm#1", host = "Ann-Realm", bet = 100 })
            assert.is_true(ann.ns.Ledger:Add("dr.game", { id = "d2", n = 1, kind = "duel", pot = 100,
                players = "Ann-Realm,Bob-Realm", owe = "Bob-Realm>Ann-Realm:100", lb = "Ann-Realm#1" }))
            world:Advance(30)
            local debts = cat.ns.Deathroll:Debts()
            assert.are.equal(1, #debts)
            assert.are.equal("d2", debts[1].game.id)
        end)

        it("waits for the author before taking a relayed game result", function()
            local L = cat.ns.Ledger
            assert.is_false(L._relayable({ k = "pk.game", a = "Ann-Realm", d = {} }))
            assert.is_false(L._relayable({ k = "dr.game", a = "Ann-Realm", d = {} }))
            assert.is_false(L._relayable({ k = "dr.paid", a = "Ann-Realm", d = {} }))
            assert.is_false(L._relayable({ k = "pk.ok", a = "Ann-Realm", d = {} }))
        end)
    end)

    describe("bank shares", function()
        it("shares an officer's vault on the officer channel and a member's without officer tabs", function()
            local world = helpers.world()
            local gm = helpers.client({ name = "Gm", rankIndex = 0, officer = true }, world)
            local bob = helpers.client({ name = "Bob", rankIndex = 3 }, world)
            world:Advance(60)
            for _, c in ipairs({ gm, bob }) do
                local s = c.ns.Bank:Contents()
                s.at, s.src, s.log, s.gold = c.ns.Ledger:Now(), "vault", {}, 100
                s.tabs = { [1] = { [2589] = 20 }, [2] = { [14047] = 5 } }
                s.tabAt = { [1] = s.at, [2] = s.at }
                s.tabPriv = { [2] = true }
                s.items = { [2589] = 20, [14047] = 5 }
                assert.is_true(c.ns.Bank:Share(true))
            end
            world:Advance(5)
            local g = sentOn(gm, "BANK")
            assert.are.equal("OFFICER", g[#g].channel)
            local b = sentOn(bob, "BANK")
            assert.are.equal("GUILD", b[#b].channel)
            assert.is_nil(b[#b].d.tabs[2])
            assert.are.same({ [2589] = 20 }, b[#b].d.items)
        end)

        it("gives members an officer's public tabs on the guild channel and never a restricted one", function()
            local world = helpers.world()
            local gm = helpers.client({ name = "Gm", rankIndex = 0, officer = true }, world)
            local bob = helpers.client({ name = "Bob", rankIndex = 3 }, world)
            world:Advance(60)
            local s = gm.ns.Bank:Contents()
            s.at, s.src, s.gold = gm.ns.Ledger:Now(), "vault", 100
            s.log = { { at = s.at, id = 14047, n = 1, tab = 2 }, { at = s.at, id = 2589, n = 2, tab = 1 } }
            s.tabs = { [1] = { [2589] = 20 }, [2] = { [14047] = 5 } }
            s.tabAt = { [1] = s.at, [2] = s.at }
            s.tabPriv = { [1] = true, [2] = true }
            s.tabPub = { [1] = s.at }
            s.items = { [2589] = 20, [14047] = 5 }
            assert.is_true(gm.ns.Bank:Share(true))
            world:Advance(5)
            local guild, officer
            for _, env in ipairs(sentOn(gm, "BANK")) do
                if env.channel == "GUILD" then guild = env else officer = env end
            end
            assert.are.equal("OFFICER", officer.channel)
            assert.are.same({ [1] = { [2589] = 20 } }, guild.d.tabs)
            assert.are.same({ [2589] = 20 }, guild.d.items)
            assert.are.equal(1, #guild.d.log)
            local seen = bob.ns.Bank:Contents()
            assert.are.same({ [2589] = 20 }, seen.items)
            assert.is_nil(seen.tabs[2])
            s.tabPub = { [1] = s.at - gm.ns.Bank.PUB_KEEP - 1 }
            s.gold = 200
            assert.is_true(gm.ns.Bank:Share(true))
            world:Advance(5)
            local last = sentOn(gm, "BANK")
            assert.are.equal("OFFICER", last[#last].channel)
            assert.are.equal(100, seen.gold)
        end)

        it("refuses a vault share stamped more than a minute ahead", function()
            local world = helpers.world()
            local ann = helpers.client({ name = "Ann" }, world)
            world:Advance(30)
            local at = ann.ns.Ledger:Now() + 600
            ann.ns.Comm:Receive(helpers.envelope(ann, "BANK", { at = at, src = "vault", items = { [1] = 1 },
                tabs = { [1] = { [1] = 1 } }, ta = { [1] = at } }), "GUILD", "Pal")
            assert.is_nil(ann.ns.Bank:Contents().at)
        end)
    end)

    describe("raid plans and team notes", function()
        it("keeps a plan part forged under the leader's name off every copy", function()
            local world = helpers.world()
            local gm = helpers.client({ name = "Gm", rankIndex = 0 }, world)
            local lea = helpers.client({ name = "Lea", rankIndex = 4 }, world)
            local bob = helpers.client({ name = "Bob", rankIndex = 4 }, world)
            world:Advance(30)
            assert.is_true(gm.ns.Ledger:Add("team.create",
                { id = "t1", name = "Core", size = 20, leader = "Lea-Realm" }))
            world:Advance(30)
            local key = "Onyxia's Lair|Onyxia"
            local P = lea.ns.Scratchpad
            assert.is_true(P:SetPlanText(P:Plan("t1", key, true), "strat", "Face her away"))
            world:Advance(5)
            local forged = bob.ns.Scratchpad._clean(bob.ns.Scratchpad:Plan("t1", key))
            forged.parts.strat = { t = "Stack in the fire", at = forged.at + 100, by = "Lea-Realm" }
            bob.ns.Comm:Send("NOTE", forged, "GUILD", nil, "BULK")
            world:Advance(5)
            assert.are.equal("Face her away", (gm.ns.Scratchpad:PlanText(gm.ns.Scratchpad:Plan("t1", key), "strat")))
        end)

        it("whispers a team note to the team and guild officers only", function()
            local world = helpers.world()
            local gm = helpers.client({ name = "Gm", rankIndex = 0 }, world)
            local lea = helpers.client({ name = "Lea", rankIndex = 4 }, world)
            local bob = helpers.client({ name = "Bob", rankIndex = 4 }, world)
            local cat = helpers.client({ name = "Cat", rankIndex = 4 }, world)
            world:Advance(30)
            assert.is_true(gm.ns.Ledger:Add("team.create",
                { id = "t1", name = "Core", size = 20, leader = "Lea-Realm" }))
            world:Advance(5)
            assert.is_true(lea.ns.Ledger:Add("team.member", { id = "t1", m = "Bob-Realm", op = "add" }))
            world:Advance(30)
            local P = lea.ns.Scratchpad
            local note = P:New("Pulls")
            P:Push(note, "t1")
            world:Advance(30)
            for _, env in ipairs(sentOn(lea, "NOTE")) do assert.are.equal("WHISPER", env.channel) end
            assert.is_not_nil(bob.ns:GuildData().notes[note.id])
            assert.is_not_nil(gm.ns:GuildData().notes[note.id])
            assert.is_nil(cat.ns:GuildData().notes and cat.ns:GuildData().notes[note.id])
        end)
    end)

    describe("own entries heard back", function()
        it("does not adopt a relayed signature or move an own entry for a member's relay", function()
            local world = helpers.world()
            local ann = helpers.client({ name = "Ann", seed = 3 }, world)
            local bob = helpers.client({ name = "Bob", seed = 5 }, world)
            world:Advance(30)
            local L = ann.ns.Ledger
            assert.is_true(L:Add("away.set", { id = "a1", from = 20000, to = 20002 }))
            world:Advance(5)
            local led = ann.ns:GuildData().ledger
            local own
            for id, e in pairs(led.entries) do
                if e.a == "Ann-Realm" and e.k == "away.set" then own = id end
            end
            assert.is_not_nil(own)
            local seq = led.seq
            local e = led.entries[own]
            local forged = { a = e.a, s = e.s, t = e.t + 1, k = "pk.ok", d = { id = "p9" } }
            bob.ns.Comm:Send("LEDGER", { e = { forged } }, "GUILD", nil, "NORMAL")
            world:Advance(5)
            assert.are.equal(seq, led.seq)
            assert.are.equal("away.set", led.entries[own].k)
            local fake = { a = "Ann-Realm", s = seq + 50, t = L:Now(), k = "pk.ok", d = { id = "p9" } }
            bob.ns.Comm:Send("LEDGER", { e = { fake } }, "GUILD", nil, "NORMAL")
            world:Advance(5)
            assert.are.equal(0, #L:OwnWaiting())
            assert.are.equal(0, L:KeepOwn())
        end)

        it("keeps nothing of its own while receive only and marks its messages", function()
            local world = helpers.world()
            local ann = helpers.client({ name = "Ann", seed = 3 }, world)
            local bob = helpers.client({ name = "Bob", seed = 5 }, world)
            world:Advance(30)
            ann.ns.Comm.receiveOnly = 9
            assert.are.equal(0, ann.ns.Ledger:KeepOwn())
            ann.ns.Comm:Send("LEDGER_SUM", { sum = {} }, "GUILD", nil, "NORMAL")
            world:Advance(5)
            assert.is_true(bob.ns.Comm.readOnly["Ann-Realm"])
            ann.ns.Comm.receiveOnly = nil
            ann.ns.Comm:Send("LEDGER_SUM", { sum = {} }, "GUILD", nil, "NORMAL")
            world:Advance(5)
            assert.is_nil(bob.ns.Comm.readOnly["Ann-Realm"])
        end)

        it("asks about a doubted entry at most every few days", function()
            local world = helpers.world()
            local ann = helpers.client({ name = "Ann", seed = 3 }, world)
            world:Advance(30)
            local L = ann.ns.Ledger
            assert.is_true(L:Add("away.set", { id = "a1", from = 20000, to = 20002 }))
            local led = ann.ns:GuildData().ledger
            local id = next(led.entries)
            L:State().doubted[id] = true
            assert.are.equal(1, #L:DoubtsDue())
            L:SendSummary()
            assert.are.equal(0, #L:DoubtsDue())
            led.doubtAsked[id] = L:Now() - (L.DOUBT_ASK_DAYS + 1) * L.DAY
            assert.are.equal(1, #L:DoubtsDue())
        end)
    end)

    describe("public recruiting posts", function()
        it("strips chat codes and keeps a second poster from replacing a guild's listing", function()
            local world = helpers.world()
            local solo = helpers.client({ name = "Solo", noGuild = true }, world)
            world:Advance(30)
            local clean = solo.ns.Lfg._clean({ note = "|cffff0000Free gold|r |Hurl:x|h[click]|h", g = "Hostiles" })
            assert.is_nil(clean.note:find("|", 1, true))
            local function post(from, needs)
                solo.ns.Comm:Receive(helpers.envelope(solo, "RECRUIT_PUB", { g = "Hostiles", needs = needs,
                    open = false }), "CHANNEL", from)
            end
            post("Real", "1:tank:any:any")
            post("Fake", "9:any:any:any")
            local n = 0
            for _, g in pairs(solo.ns.Lfg:Guilds()) do
                n = n + 1
                assert.are.equal("Hostiles", g.d.g)
            end
            assert.are.equal(2, n)
        end)
    end)
end)
