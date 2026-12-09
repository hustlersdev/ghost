-- The bridge reads what the companion wrote for the game and says which of the game's entries have reached
-- Discord. The pure parts are checked on their own, and then a client logs in over an inbox and passes the
-- Discord answers on to a guildmate.

local helpers = require("helpers")

describe("Bridge", function()
    local B
    before_each(function() B = helpers.client({ login = false }):Load().ns.Bridge end)

    it("tells Discord's entries from the game's by their number", function()
        assert.is_true(B.FromDiscord({ a = "Ann-Realm", s = B.BOT_SEQ + 4 }))
        assert.is_false(B.FromDiscord({ a = "Ann-Realm", s = 4 }))
    end)

    it("counts the game's entries the bot does not hold yet", function()
        local sum = { ["Ann-Realm"] = 3 }
        local entries = {
            a = { a = "Ann-Realm", s = 3 },
            b = { a = "Ann-Realm", s = 4 },
            c = { a = "Bob-Realm", s = 1 },
            d = { a = "Bob-Realm", s = B.BOT_SEQ + 1 },
        }
        assert.is_true(B.Reached(sum, entries.a))
        assert.is_false(B.Reached(sum, entries.b))
        assert.is_true(B.Reached(sum, entries.d))
        assert.are.equal(2, B.Pending(entries, sum))
    end)

    it("reads only an inbox for this guild and this version", function()
        assert.is_nil(B._read({ v = 1, guild = "Other" }, "Test Guild"))
        assert.is_nil(B._read({ v = 99, guild = "Test Guild" }, "Test Guild"))
        local inbox = B._read({ v = 1, guild = "Test Guild", at = 50, sum = { ["Ann-Realm"] = 2, bad = "x" },
            links = { ["Ann-Realm"] = "ann#1" }, entries = { { a = "Ann-Realm" }, "junk" } }, "Test Guild")
        assert.are.equal(50, inbox.at)
        assert.are.same({ ["Ann-Realm"] = 2 }, inbox.sum)
        assert.are.equal("ann#1", inbox.links["Ann-Realm"])
        assert.are.equal(1, #inbox.entries)
    end)
end)

describe("Bridge in game", function()
    it("takes Discord's answers at login and passes them to the guild", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, seed = 7 }, world)
        local ann = helpers.client({ name = "Ann", seed = 9 }, world)
        world:Advance(30)
        local L = gm.ns.Ledger
        local today = math.floor(L:Now() / L.DAY)
        assert.is_true(L:Add("event.create", { id = "e1", name = "Meeting", at = (today + 2) * L.DAY + 72000 }))
        world:Advance(5)

        -- The companion wrote an inbox while the officer was away, holding Ann's answer from Discord.
        gm:Logout()
        world:Advance(5)
        local officer = helpers.client({ name = "Gm", rankIndex = 0, seed = 7, login = false }, world)
        officer.saved = gm.saved
        officer.env.GHOST_INBOX = {
            v = 1, guild = helpers.GUILD, at = L:Now(),
            sum = { ["Gm-Realm"] = 1 }, links = { ["Ann-Realm"] = "ann" },
            entries = { { a = "Ann-Realm", s = L.BOT_SEQ + 1, t = L:Now(), k = "answer",
                d = { ev = "e1", m = "Ann-Realm", ans = "going" } } },
        }
        officer:Login()
        world:Advance(60)
        local B = officer.ns.Bridge
        assert.are.equal("going", (officer.ns.Ledger:AnswerFor({ id = "e1", at = (today + 2) * L.DAY + 72000 },
            "Ann-Realm")))
        assert.are.equal("ann", B:DiscordName("Ann-Realm"))
        assert.are.equal(0, B:PendingCount())
        assert.are.equal("going", (ann.ns.Ledger:AnswerFor({ id = "e1", at = (today + 2) * L.DAY + 72000 },
            "Ann-Realm")))
        local held = ann.ns:GuildData().ledger.entries["Ann-Realm#" .. (L.BOT_SEQ + 1)]
        assert.is_not_nil(held)
        assert.is_nil(held.prov)
        assert.are.same({}, officer.errors)
        assert.are.same({}, ann.errors)
    end)

    it("takes a link code only in the expected shape", function()
        local gm = helpers.client({ name = "Gm", rankIndex = 0 })
        assert.is_false(gm.ns.Bridge:Link("no"))
        assert.is_true(gm.ns.Bridge:Link("ab12cd"))
        assert.are.equal("AB12CD", gm.ns.Ledger:State().links["Gm-Realm"])
    end)
end)
