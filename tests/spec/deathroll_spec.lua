local helpers = require("helpers")

describe("Deathroll", function()
    local DR
    before_each(function() DR = helpers.client({ login = false }):Load().ns.Deathroll end)

    it("opens at the bet in gold times the multiplier", function()
        local lobby = DR._new("Ann", 1, "pot", { bet = 50000, mult = 1000 })
        assert.are.equal(5000, lobby.open)
        assert.are.equal(1000, DR._new("Ann", 2, "duel", { norisk = true, open = 1000 }).open)
    end)

    it("locks a 1v1 once both seats are taken", function()
        local lobby = DR._new("Ann", 1, "duel", { bet = 10000, mult = 100 })
        assert.is_true(DR._join(lobby, "Bob"))
        assert.is_true(lobby.locked)
        assert.is_false(DR._join(lobby, "Cid"))
    end)

    it("waits for every buy-in in a pot with gold", function()
        local lobby = DR._new("Ann", 1, "pot", { bet = 10000, mult = 100 })
        DR._join(lobby, "Bob")
        lobby.paid.Ann = 10000
        assert.is_false(DR._start(lobby))
        lobby.paid.Bob = 10000
        assert.is_true(DR._start(lobby))
        assert.are.equal("Ann", DR._current(lobby))
    end)

    it("plays a 1v1 to the first 1 and has the loser owe the bet", function()
        local lobby = DR._new("Ann", 1, "duel", { bet = 10000, mult = 100 })
        DR._join(lobby, "Bob")
        DR._start(lobby)
        assert.is_false(DR._roll(lobby, "Bob", 50, 1, 100))
        assert.is_true(DR._roll(lobby, "Ann", 40, 1, 100))
        assert.is_false(DR._roll(lobby, "Bob", 3, 1, 100))
        assert.are.equal("won", DR._roll(lobby, "Bob", 1, 1, 40))
        assert.are.same({ "Ann", "Bob" }, lobby.out)
        assert.are.same({ { from = "Bob", to = "Ann", amount = 10000 } }, DR._debts(lobby))
    end)

    it("restarts the round led by the second roller after a knockout", function()
        local lobby = DR._new("Ann", 1, "pot", { norisk = true, open = 100 })
        DR._join(lobby, "Bob")
        DR._join(lobby, "Cid")
        DR._start(lobby)
        DR._roll(lobby, "Ann", 60, 1, 100)
        DR._roll(lobby, "Bob", 10, 1, 60)
        assert.are.equal("out", DR._roll(lobby, "Cid", 1, 1, 10))
        assert.are.same({ "Bob", 100 }, { DR._current(lobby), lobby.max })
    end)

    it("ranks players by their record and leaves no-risk games out", function()
        local list = DR._standings({
            { kind = "duel", players = "Ann,Bob", pot = 10000 },
            { kind = "duel", players = "Bob,Ann", pot = 30000 },
            { kind = "duel", norisk = true, players = "Ann,Bob" },
        })
        local by = {}
        for _, r in ipairs(list) do by[r.key] = r end
        assert.are.same({ 2, 1, 20000 }, { by.Bob.games, by.Bob.wins, by.Bob.net })
        assert.are.equal(-20000, by.Ann.net)
    end)
end)

describe("Layers", function()
    it("reads the layer from a creature's GUID", function()
        local Layers = helpers.client({ login = false }):Load().ns.Layers
        assert.are.equal(4321, Layers._layerOf("Creature-0-5250-0-4321-3100-0000123456"))
        local _, npc = Layers._layerOf("Creature-0-5250-0-4321-3100-0000123456")
        assert.are.equal(3100, npc)
        Layers.mine, Layers.readings = nil, {}
        assert.is_true(Layers._read(4321, 3100, 0))
        Layers.mine = 4321
        assert.is_false(Layers._read(9364, 4949, 1))
        assert.is_false(Layers._read(9364, 4949, 2))
        assert.is_false(Layers._read(4321, 3100, 3))
        assert.is_false(Layers._read(9364, 4949, 4))
        assert.is_true(Layers._read(9364, 3296, 5))
        Layers.mine = 9364
        assert.is_false(Layers._read(2183, 3100, 10))
        assert.is_false(Layers._read(2183, 3296, 10 + Layers.CONFIRM_WINDOW + 1))
        assert.is_nil(Layers._layerOf("Player-5250-00000001"))
        assert.is_nil(Layers._layerOf(nil))
    end)

    it("pauses hosting while the player is in a group", function()
        local c = helpers.client({ login = false }):Load()
        local Layers = c.ns.Layers
        c.ns.Ledger.PageOn = function() return true end
        Layers.Settings().host = true
        assert.is_true(Layers.Hosting())
        c.group = {}
        assert.is_false(Layers.Hosting())
        c.group = nil
        assert.is_true(Layers.Hosting())
    end)
end)

describe("Deathroll debts", function()
    local DR
    before_each(function() DR = helpers.client({ login = false }):Load().ns.Deathroll end)

    it("settles the oldest debts a traded amount covers", function()
        local debts = {
            { from = "Bob", to = "Ann", amount = 30000, at = 1 },
            { from = "Cid", to = "Ann", amount = 10000, at = 2 },
            { from = "Bob", to = "Ann", amount = 50000, at = 3 },
            { from = "Bob", to = "Ann", amount = 20000, at = 4 },
        }
        local out = DR._settle(debts, "Bob", "Ann", 50000)
        assert.are.equal(2, #out)
        assert.are.equal(1, out[1].at)
        assert.are.equal(4, out[2].at)
        assert.are.same({}, DR._settle(debts, "Bob", "Ann", 5000))
    end)

    it("marks a debt settled when the debtor trades the gold", function()
        local c = helpers.client({}):Load()
        local me = c.ns:PlayerKey()
        c.ns.Ledger:Add("dr.game", { id = "g1", n = 1, kind = "duel", players = me .. ",Bob-Realm", pot = 50000,
            owe = "Bob-Realm>" .. me .. ":50000" })
        assert.are.equal(1, #c.ns.Deathroll:Debts())
        assert.are.equal(1, c.ns.Deathroll:SettleByTrade("Bob-Realm", 40000))
        assert.are.equal(1, #c.ns.Deathroll:Debts())
        assert.are.equal(1, c.ns.Deathroll:SettleByTrade("Bob-Realm", 10000))
        assert.are.same({}, c.ns.Deathroll:Debts())
    end)

    local function forever(c)
        c.env.GetNormalizedRealmName = function() return nil end
        c.env.GetRealmName = function() return "" end
        c.env.IsInGuild = function() return true end
    end

    it("settles by trade when the game gives the partner's surname apart from the first name", function()
        local c = helpers.client({})
        forever(c)
        c.env.UnitFullName = function() return "Ann", "Banks" end
        c.ns._playerKey = nil
        c.ns.Ledger:Add("dr.game", { id = "g1", n = 1, kind = "duel", players = "Ann Banks,Magic Steve",
            pot = 50000, owe = "Magic Steve>Ann Banks:50000" })
        assert.are.equal(1, #c.ns.Deathroll:Debts())
        c.env.UnitName = function(unit) if unit == "NPC" then return "Magic", "Steve" end end
        c.env.GetTargetTradeMoney = function() return 50000 end
        c.env.GetPlayerTradeMoney = function() return 0 end
        c:Fire("TRADE_SHOW")
        c:Fire("TRADE_ACCEPT_UPDATE", 1, 1)
        c:Fire("TRADE_CLOSED")
        c:Fire("UI_INFO_MESSAGE", 0, c.env.ERR_TRADE_COMPLETE)
        assert.are.same({}, c.ns.Deathroll:Debts())
    end)

    it("lowers a debt by a smaller payment and settles it when the rest arrives", function()
        local c = helpers.client({}):Load()
        local me = c.ns:PlayerKey()
        local dr = c.ns.Deathroll
        c.ns.Ledger:Add("dr.game", { id = "g3", n = 3, kind = "duel", players = me .. ",Bob-Realm", pot = 50000,
            owe = "Bob-Realm>" .. me .. ":50000" })
        assert.are.equal(1, dr:SettleByTrade("Bob-Realm", 20000))
        assert.are.equal(30000, dr:Debts()[1].amount)
        assert.are.equal(30000, (dr:Between("Bob-Realm", me)))
        assert.are.equal(1, dr:SettleByTrade("Bob-Realm", 90000))
        assert.are.same({}, dr:Debts())
    end)

    it("only lets the owed player lower a debt, and never past what is owed", function()
        local c = helpers.client({}):Load()
        local me = c.ns:PlayerKey()
        local L = c.ns.Ledger
        L:Add("dr.game", { id = "g4", n = 4, kind = "duel", players = me .. ",Bob-Realm", pot = 50000,
            owe = me .. ">Bob-Realm:50000" })
        assert.is_falsy(L:Add("dr.part", { id = "g4", i = 1, amt = 50000 }))
        assert.are.equal(50000, c.ns.Deathroll:Debts()[1].amount)
        assert.is_false(L._relayable({ k = "dr.part", a = "Bob-Realm", d = {} }))
    end)

    it("leaves debts alone when Settle debt is unticked for the trade", function()
        local c = helpers.client({}):Load()
        local me = c.ns:PlayerKey()
        c.ns.Ledger:Add("dr.game", { id = "g5", n = 5, kind = "duel", players = me .. ",Bob-Realm", pot = 50000,
            owe = "Bob-Realm>" .. me .. ":50000" })
        c.ns.Deathroll.settleTrade = false
        assert.are.equal(0, c.ns.Deathroll:SettleByTrade("Bob-Realm", 50000))
        assert.are.equal(1, #c.ns.Deathroll:Debts())
        c.ns.Deathroll.settleTrade = true
    end)

    it("shows the debt beside the trade window", function()
        local c = helpers.client({ skipUI = false, allowMissing = true })
        local me = c.ns:PlayerKey()
        c.env.IsInGuild = function() return true end
        c.env.TradeFrame = c.env.CreateFrame("Frame", "TradeFrame", c.env.UIParent)
        c.ns.Ledger:Add("dr.game", { id = "g6", n = 6, kind = "duel", players = me .. ",Bob-Realm", pot = 50000,
            owe = "Bob-Realm>" .. me .. ":50000" })
        c.env.UnitName = function(unit) if unit == "NPC" then return "Bob" end end
        assert.is_true(c.ns.UI:ShowTradeDebt())
        c.env.UnitName = function(unit) if unit == "NPC" then return "Cid" end end
        assert.is_false(c.ns.UI:ShowTradeDebt())
        c.ns.Ledger:Add("dr.game", { id = "g7", n = 7, kind = "duel", players = me .. ",Cid-Realm", pot = 50000,
            owe = me .. ">Cid-Realm:50000" })
        assert.is_false(c.ns.UI:ShowTradeDebt())
    end)

    it("tells the debtor which debts a trade paid", function()
        local c = helpers.client({})
        forever(c)
        c.env.UnitFullName = function() return "Magic", "Steve" end
        c.ns._playerKey = nil
        c.ns.Ledger:Add("dr.game", { id = "g2", n = 7, kind = "duel", players = "Ann Banks,Magic Steve",
            pot = 50000, owe = "Magic Steve>Ann Banks:50000" })
        c.env.UnitName = function(unit) if unit == "NPC" then return "Ann", "Banks" end end
        c.env.GetTargetTradeMoney = function() return 0 end
        c.env.GetPlayerTradeMoney = function() return 50000 end
        c:Fire("TRADE_SHOW")
        c:Fire("TRADE_ACCEPT_UPDATE", 1, 1)
        c:Fire("UI_INFO_MESSAGE", 0, c.env.ERR_TRADE_COMPLETE)
        assert.is_truthy(c.printed[#c.printed]:find("Deathroll #7 paid", 1, true))
        assert.are.equal(1, #c.ns.Deathroll:Debts())
    end)
end)

describe("Deathroll host away", function()
    local world, ann, bob

    before_each(function()
        world = helpers.world()
        ann = helpers.client({ name = "Ann", group = 1 }, world)
        bob = helpers.client({ name = "Bob", group = 1 }, world)
        world:Advance(5)
    end)

    local function lobbyFor(c, id) return c.ns.Deathroll.lobbies[id] end

    it("keeps a hosted lobby through a host reload", function()
        local lobby = ann.ns.Deathroll:Open("duel", { norisk = true, open = 100 })
        world:Advance(1)
        bob.ns.Deathroll:Join(lobbyFor(bob, lobby.id))
        world:Advance(2)
        ann:Reload()
        world:Advance(8)
        local back = lobbyFor(ann, lobby.id)
        assert.is_not_nil(back)
        assert.is_true(back.host == ann.ns:PlayerKey())
        assert.are.equal(2, #back.seats)
        assert.is_nil(bob.ns.Deathroll.HostAway(lobbyFor(bob, lobby.id)))
    end)

    it("pauses while the host is away and cancels after five minutes", function()
        local lobby = ann.ns.Deathroll:Open("duel", { norisk = true, open = 100 })
        world:Advance(1)
        bob.ns.Deathroll:Join(lobbyFor(bob, lobby.id))
        world:Advance(2)
        ann:Logout()
        world:Advance(60)
        assert.is_truthy(bob.ns.Deathroll.HostAway(lobbyFor(bob, lobby.id)))
        world:Advance(260)
        assert.are.equal("closed", lobbyFor(bob, lobby.id).state)
        ann:Login()
        world:Advance(8)
        assert.are.equal("closed", lobbyFor(ann, lobby.id).state)
    end)
end)
