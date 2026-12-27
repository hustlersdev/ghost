local helpers = require("helpers")

describe("Receive only on a newer schema", function()
    local world

    before_each(function() world = helpers.world() end)

    local function login(name, opts)
        opts = opts or {}
        opts.name = name
        opts.seed = opts.seed or #name * 101
        return (helpers.client(opts, world))
    end

    local function newer(client, version)
        client.ns.schema = 2
        client.ns.version = version or "0.21.0"
    end

    local function sentTypes(client, from)
        local out = {}
        for i, env in ipairs(helpers.decodeSent(client)) do
            if i > (from or 0) then out[env.t] = (out[env.t] or 0) + 1 end
        end
        return out
    end

    local function said(client, text)
        for _, line in ipairs(client.printed) do
            if line:find(text, 1, true) then return true end
        end
        return false
    end

    local function ping(from)
        from.ns.Comm:Send("LEDGER_SUM", { sum = {} }, "GUILD", nil, "NORMAL")
    end

    it("puts the schema version on every envelope", function()
        local ann = login("Ann")
        world:Advance(30)
        for _, env in ipairs(helpers.decodeSent(ann)) do assert.are.equal(ann.ns.schema, env.sv) end
    end)

    it("needs an officer among the guildmates before it stops sharing", function()
        local ann = login("Ann")
        local bob, cat = login("Bob"), login("Cat")
        world:Advance(30)
        newer(bob)
        newer(cat)
        ping(bob)
        ping(cat)
        world:Advance(2)
        assert.is_nil(ann.ns.Comm.receiveOnly)
    end)

    it("needs two guildmates on the guild channel before it stops sharing", function()
        local ann = login("Ann")
        local bob, cat = login("Bob", { rankIndex = 1 }), login("Cat")
        world:Advance(30)
        newer(bob)
        newer(cat)
        ping(bob)
        world:Advance(2)
        assert.is_nil(ann.ns.Comm.receiveOnly)
        cat.ns.Comm:Send("REPORT_REQ", {}, "WHISPER", "Ann-Realm")
        world:Advance(2)
        assert.is_nil(ann.ns.Comm.receiveOnly)
        ping(cat)
        world:Advance(2)
        assert.are.equal(2, ann.ns.Comm.receiveOnly)
        assert.are.equal(2, ann.ns.db.staleSchema.sv)
    end)

    it("ignores prerelease copies unless this copy is one", function()
        local ann = login("Ann")
        local bob, cat = login("Bob", { rankIndex = 1 }), login("Cat")
        world:Advance(30)
        newer(bob, "0.21.0-beta.1")
        newer(cat, "0.21.0-beta.1")
        ping(bob)
        ping(cat)
        world:Advance(2)
        assert.is_nil(ann.ns.Comm.receiveOnly)
    end)

    it("takes unknown kinds of entry from their authors as witnesses", function()
        local ann = login("Ann")
        local bob, cat = login("Bob", { rankIndex = 1 }), login("Cat")
        world:Advance(30)
        bob.ns.version, cat.ns.version = "99.0.0", "99.0.0"
        local function future(c)
            local L = c.ns.Ledger
            c.ns.Comm:Send("LEDGER", { e = { { a = c.ns:PlayerKey(), s = L:Now() * 10, t = L:Now(), k = "future.kind",
                d = { x = 1 } } } }, "GUILD", nil, "NORMAL")
        end
        future(bob)
        world:Advance(2)
        assert.is_nil(ann.ns.Comm.receiveOnly)
        future(cat)
        world:Advance(2)
        assert.is_number(ann.ns.Comm.receiveOnly)
        ann:Logout()
        ann.saved.GHOSTDB.staleSchema = nil
        ann:Login()
        world:Advance(1)
        assert.is_nil(ann.ns.Comm.receiveOnly)
        ping(bob)
        ping(cat)
        world:Advance(2)
        assert.is_number(ann.ns.Comm.receiveOnly)
    end)

    it("ignores unknown kinds of entry from copies that are no newer than this one", function()
        local ann = login("Ann")
        local bob, cat = login("Bob", { rankIndex = 1 }), login("Cat")
        world:Advance(30)
        for _, c in ipairs({ bob, cat }) do
            local L = c.ns.Ledger
            c.ns.Comm:Send("LEDGER", { e = { { a = c.ns:PlayerKey(), s = L:Now() * 10, t = L:Now(), k = "future.kind",
                d = { x = 1 } } } }, "GUILD", nil, "NORMAL")
        end
        world:Advance(2)
        assert.are.equal(2, ann.ns.Ledger:Status().unknown)
        assert.is_nil(ann.ns.Comm.receiveOnly)
        ann:Reload()
        world:Advance(30)
        assert.is_nil(ann.ns.Comm.receiveOnly)
    end)

    it("does not count an unknown entry that came by whisper", function()
        local ann = login("Ann")
        local bob, cat = login("Bob", { rankIndex = 1 }), login("Cat")
        world:Advance(30)
        for _, c in ipairs({ bob, cat }) do
            local L = c.ns.Ledger
            c.ns.version = "99.0.0"
            c.ns.Comm:Send("LEDGER", { e = { { a = c.ns:PlayerKey(), s = L:Now() * 10, t = L:Now(), k = "future.kind",
                d = { x = 1 } } } }, "WHISPER", "Ann-Realm", "NORMAL")
        end
        world:Advance(2)
        assert.is_nil(ann.ns.Comm.receiveOnly)
    end)

    it("keeps receiving and storing but answers nothing and saves nothing of its own", function()
        local gm = login("Gm", { rankIndex = 0 })
        local ann = login("Ann")
        local bob, cat = login("Bob", { rankIndex = 1 }), login("Cat")
        world:Advance(60)
        assert.is_true(gm.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }))
        world:Advance(10)
        newer(gm)
        newer(bob)
        newer(cat)
        ping(bob)
        ping(cat)
        world:Advance(2)
        assert.is_number(ann.ns.Comm.receiveOnly)
        assert.is_nil(gm.ns.Comm.receiveOnly)
        assert.is_true(said(ann, "GHOST needs an update to keep syncing"))

        assert.is_true(gm.ns.Ledger:Add("team.create", { id = "t2", name = "Alt", size = 10, leader = "Gm-Realm" }))
        world:Advance(5)
        assert.are.equal("Alt", ann.ns.Ledger:State().teams.t2.name)

        local mark = #helpers.decodeSent(ann)
        assert.is_false(ann.ns.Ledger:Add("away.set", { id = "a0", from = 20000, to = 20002 }))
        assert.is_false(said(ann, "GHOST needs an update before guild changes can be saved"))
        world:Advance(61)
        assert.is_false(ann.ns.Ledger:Add("away.set", { id = "a1", from = 20000, to = 20002 }))
        assert.is_true(said(ann, "GHOST needs an update before guild changes can be saved"))
        assert.is_nil(ann.ns.Ledger:State().away.a1)

        bob:Logout()
        cat:Logout()
        gm:Logout()
        gm.saved.GHOSTDB.guilds = nil
        gm:Login()
        newer(gm)
        world:Advance(120)
        local sent = sentTypes(ann, mark)
        assert.is_nil(sent.LEDGER)
        assert.is_nil(sent.OFFER)
        assert.is_nil(sent.SYNC)
        assert.is_nil(sent.LEDGER_HI)
        assert.is_nil(gm.ns.Ledger:State().teams.t1)
        assert.is_false(ann.ns.Comm:Send("BANK", {}, "GUILD"))
        assert.is_true(ann.ns.Comm:Send("BANK_ASK", { at = 0 }, "GUILD"))
        assert.is_true(ann.ns.Comm:Send("ROLL_PASS", {}, "GUILD"))
        assert.is_true(ann.ns.Ledger:SendSummary(true))
        world:Advance(3)
        local last
        for _, env in ipairs(helpers.decodeSent(ann)) do
            if env.t == "LEDGER_SUM" then last = env end
        end
        assert.is_nil(last.d.push)
        assert.are.same({}, ann.errors)
    end)

    it("says it once a session and stays receive only after a reload until it updates", function()
        local ann = login("Ann")
        local bob, cat = login("Bob", { rankIndex = 1 }), login("Cat")
        world:Advance(30)
        newer(bob)
        newer(cat)
        ping(bob)
        ping(cat)
        world:Advance(2)
        ping(bob)
        world:Advance(2)
        local lines = 0
        for _, line in ipairs(ann.printed) do
            if line:find("keep syncing", 1, true) then lines = lines + 1 end
        end
        assert.are.equal(1, lines)
        ann:Reload()
        world:Advance(1)
        assert.are.equal(2, ann.ns.Comm.receiveOnly)
        assert.is_true(said(ann, "keep syncing"))
        ann:Logout()
        ann.saved.GHOSTDB.staleSchema.sv = 1
        ann:Login()
        world:Advance(1)
        assert.is_nil(ann.ns.Comm.receiveOnly)
        assert.is_nil(ann.ns.db.staleSchema)
    end)

    it("drops the mark on login once this copy has updated, whatever schema it held", function()
        for _, av in ipairs({ "0.0.1", false }) do
            local ann = login("Ann" .. (av and "a" or "b"))
            world:Advance(5)
            ann:Logout()
            ann.saved.GHOSTDB.staleSchema = { sv = 2, av = av or nil, at = world:ServerTime(), shown = true }
            ann:Login()
            world:Advance(1)
            assert.is_nil(ann.ns.Comm.receiveOnly)
            assert.is_nil(ann.ns.db.staleSchema)
            assert.is_false(said(ann, "keep syncing"))
            assert.is_true(ann.ns.Ledger:Add("away.set", { id = "a0", from = 20000, to = 20002 }))
        end
    end)

    it("forgets a receive only mark nobody has confirmed for two weeks", function()
        local ann = login("Ann")
        world:Advance(5)
        ann:Logout()
        ann.saved.GHOSTDB.staleSchema = { sv = 2, av = ann.ns.version, at = world:ServerTime() - 15 * 86400 }
        ann:Login()
        assert.is_nil(ann.ns.Comm.receiveOnly)
    end)

    it("shows the update notice once, out of combat, and names what is paused on the footer", function()
        local ann = login("Ann", { skipUI = false, allowMissing = true })
        local bob, cat = login("Bob", { rankIndex = 1 }), login("Cat")
        world:Advance(30)
        ann.ns.UI:Toggle()
        world:Advance(1)
        ann.ns.UI:CloseDialog()
        newer(bob)
        newer(cat)
        ping(bob)
        ping(cat)
        world:Advance(2)
        local dlg = ann.env.GHOSTDialog
        assert.is_true(dlg:IsShown())
        assert.are.equal("Update GHOST", dlg.title:GetText())
        assert.is_true(dlg.notice)
        assert.is_true(ann.ns.db.staleSchema.shown)
        ann.ns.UI:CloseDialog()
        ann:Reload()
        world:Advance(2)
        assert.is_false(ann.env.GHOSTDialog ~= nil and ann.env.GHOSTDialog:IsShown())
        ann.ns.UI:Toggle()
        world:Advance(2)
        local footer = ann.ns.UI.frame.footer
        assert.is_true(footer.outdated)
        assert.are.equal(ann.ns.UI.RECEIVE_ONLY_PAUSED, footer.paused)
        for _, list in ipairs({ ann.ns.UI.RECEIVE_ONLY_PAUSED, ann.ns.UI.RECEIVE_ONLY_KEPT }) do
            for _, line in ipairs(list) do
                assert.is_nil(line:lower():find("%f[%a]you%f[%A]"))
                assert.is_nil(line:find(",", 1, true))
            end
        end
    end)
end)
