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
        local none, why = B._read({ v = 99, guild = "Test Guild" }, "Test Guild")
        assert.is_nil(none)
        assert.are.equal("version", why)
        local inbox = B._read({ v = 1, guild = "Test Guild", at = 50, sum = { ["Ann-Realm"] = 2, bad = "x" },
            links = { ["Ann-Realm"] = "ann#1" }, entries = {
                { a = "Ann-Realm", s = B.BOT_SEQ + 1, k = "answer" },
                -- Only answers and fill-in requests come from Discord, and only under the bot's numbers.
                { a = "Gm-Realm", s = B.BOT_SEQ + 2, k = "guild.set" },
                { a = "Ann-Realm", s = 5, k = "answer" },
                "junk" } }, "Test Guild")
        assert.are.equal(50, inbox.at)
        assert.are.same({ ["Ann-Realm"] = 2 }, inbox.sum)
        assert.are.equal("ann#1", inbox.links["Ann-Realm"])
        assert.are.equal(1, #inbox.entries)
    end)

    it("reads the companion's name, webhook and post ids, and only digits as ids", function()
        local inbox = B._read({ v = 1, guild = "G", cid = "parker-pc", hook = "223456789012345678",
            posts = { e1 = "323456789012345678", e2 = "abc", e3 = "12", _schedule = "423456789012345678",
                ["_n:t1@20800"] = "523456789012345678" } }, "G")
        assert.are.equal("parker-pc", inbox.cid)
        assert.are.equal("223456789012345678", inbox.hook)
        assert.are.same({ e1 = "323456789012345678", _schedule = "423456789012345678",
            ["_n:t1@20800"] = "523456789012345678" }, inbox.posts)
        local bad = B._read({ v = 1, guild = "G", cid = "<b>", hook = "x" }, "G")
        assert.is_nil(bad.cid)
        assert.is_nil(bad.hook)
    end)

    it("exports the publisher, the post ids and each member's Discord id", function()
        local members = { ["Ann-Realm"] = { name = "Ann" }, ["Bob-Realm"] = { name = "Bob" } }
        local reports = { ["Ann-Realm"] = { did = "123456789012345678" } }
        local state = { publisher = { cid = "pc", hook = "223456789012345678" },
            posts = { e1 = { msg = "323456789012345678", hook = "223456789012345678" } },
            discIds = { ["Bob-Realm"] = "423456789012345678" } }
        local out = B._export({}, {}, {}, members, reports, 1, state)
        assert.are.equal("pc", out.publisher.cid)
        assert.are.equal("323456789012345678", out.posts.e1.msg)
        assert.are.equal("123456789012345678", out.roster["Ann-Realm"].did)
        assert.are.equal("423456789012345678", out.roster["Bob-Realm"].did)
    end)

    it("exports the entries the bot lacks, oldest first, the roster and the ranks", function()
        local entries = {
            ["Ann-Realm#2"] = { a = "Ann-Realm", s = 2, t = 20, k = "answer", d = {} },
            ["Ann-Realm#1"] = { a = "Ann-Realm", s = 1, t = 10, k = "answer", d = {} },
            ["Bob-Realm#1"] = { a = "Bob-Realm", s = 1, t = 15, k = "answer", d = {} },
        }
        local members = {
            ["Ann-Realm"] = { name = "Ann", class = "MAGE", rank = "Officer", rankIndex = 1, lastOnlineAt = 5 },
            ["Bob-Realm"] = { name = "Bob", class = "ROGUE", rank = "Member", rankIndex = 3 },
            ["Old-Realm"] = { name = "Old", left = true },
        }
        local info = { guild = "Test Guild", key = "Test Guild-Realm", at = 99, by = "Ann-Realm", officer = false }
        local out = B._export(info, entries, { ["Ann-Realm"] = 1 }, members, { ["Ann-Realm"] = { ver = "0.1" } }, 1)
        assert.are.equal(1, out.v)
        assert.are.equal(2, #out.entries)
        assert.are.equal("Bob-Realm", out.entries[1].a)
        assert.are.equal(2, out.entries[2].s)
        assert.are.equal(0, out.more)
        assert.are.equal("0.1", out.roster["Ann-Realm"].v)
        assert.is_true(out.roster["Ann-Realm"].g)
        assert.is_nil(out.roster["Old-Realm"])
        assert.is_true(out.ranks[1].officer)
        assert.is_false(out.ranks[3].officer)
        -- A member's copy never writes officer-only data.
        assert.is_nil(out.off)
        info.officer = true
        assert.is_table(B._export(info, entries, {}, members, {}, 1).off)
    end)

    it("caps the export and says how many it left out", function()
        local entries = {}
        for i = 1, B.MAX_EXPORT + 5 do
            entries["Ann-Realm#" .. i] = { a = "Ann-Realm", s = i, t = i, k = "answer", d = {} }
        end
        local out = B._export({}, entries, {}, {}, {}, 1)
        assert.are.equal(B.MAX_EXPORT, #out.entries)
        assert.are.equal(5, out.more)
        assert.are.equal(1, out.entries[1].s)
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
        officer.inbox = {
            v = 1, guild = helpers.GUILD, at = L:Now(),
            sum = { ["Gm-Realm"] = gm.ns:GuildData().ledger.seq }, links = { ["Ann-Realm"] = "ann" },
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

        -- The officer's next save writes the export the companion reads, now that a companion has been seen.
        officer:Logout()
        local export = officer.saved.GHOSTDB.export[officer.ns:GuildKey()]
        assert.are.equal(1, export.v)
        assert.is_true(export.officer)
        assert.are.equal(officer.ns.Bridge:LastSeen(), export.inboxAt)
        assert.is_table(export.roster["Ann-Realm"])
        -- The snapshot a webhook-only companion posts from: the event with Ann going, and no reasons anywhere.
        local ev = export.view.events[1]
        assert.are.equal("e1", ev.id)
        assert.are.equal("event", ev.kind)
        assert.are.same({ "Ann-Realm" }, ev.going)
        assert.is_false(ev.locked)
    end)

    it("keeps an answer numbered as the bot's provisional unless an officer passes it on", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, seed = 7 }, world)
        local ann = helpers.client({ name = "Ann", seed = 9 }, world)
        world:Advance(30)
        local L = gm.ns.Ledger
        local today = math.floor(L:Now() / L.DAY)
        assert.is_true(L:Add("event.create", { id = "e1", name = "Meeting", at = (today + 2) * L.DAY + 72000 }))
        world:Advance(5)
        -- Ann forges an entry under the bot's numbers in Bob's name.
        local forged = { a = "Bob-Realm", s = L.BOT_SEQ + 9, t = L:Now(), k = "answer",
            d = { ev = "e1", m = "Bob-Realm", ans = "absent" } }
        ann.ns.Comm:Send("LEDGER", { e = { forged } }, "GUILD", nil, "NORMAL")
        world:Advance(5)
        local held = gm.ns:GuildData().ledger.entries["Bob-Realm#" .. (L.BOT_SEQ + 9)]
        assert.is_not_nil(held)
        assert.is_true(held.prov)
    end)

    it("does not write an export from a member's copy that never saw a companion", function()
        local ann = helpers.client({ name = "Ann", rankIndex = 3 })
        ann:Logout()
        local export = ann.saved.GHOSTDB.export
        assert.is_nil(export and export[ann.ns:GuildKey()])
    end)

    it("takes a link code only in the expected shape", function()
        local gm = helpers.client({ name = "Gm", rankIndex = 0 })
        assert.is_false(gm.ns.Bridge:Link("no"))
        assert.is_true(gm.ns.Bridge:Link("ab12cd"))
        assert.are.equal("AB12CD", gm.ns.Ledger:State().links["Gm-Realm"])
    end)
end)
