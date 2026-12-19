local helpers = require("helpers")

describe("Loot", function()
    local Loot
    before_each(function() Loot = helpers.client({ login = false }):Load().ns.Loot end)

    it("turns the game's loot formats into patterns", function()
        assert.are.equal("^(.+) receives loot: (.+)%.$", Loot._pattern("%s receives loot: %s."))
    end)

    it("reads who received which item", function()
        local link = "|cffa335ee|Hitem:17076::::::::60:::::|h[Bonereaver's Edge]|h|r"
        local key, got = Loot._parse("Ann receives loot: " .. link .. ".")
        assert.are.equal(link, got)
        assert.is_truthy(key:find("^Ann"))
        local own = Loot._parse("You receive loot: " .. link .. "x2.")
        assert.is_truthy(own)
        assert.is_nil(Loot._parse("Ann has selected Greed for: " .. link))
    end)

    it("reads an item's id and quality from its link", function()
        assert.are.same({ 17076, 4 }, { Loot._itemOf("|cffa335ee|Hitem:17076::::|h[Edge]|h|r") })
        assert.are.same({ 2589, 1 }, { Loot._itemOf("|cffffffff|Hitem:2589::::|h[Linen Cloth]|h|r") })
        assert.is_nil(Loot._itemOf("no link"))
    end)
end)

describe("Crafting", function()
    it("reads what a recipe makes from its link", function()
        local Crafting = helpers.client({ login = false }):Load().ns.Crafting
        assert.are.equal(7076, Crafting._idOf("|cff1eff00|Hitem:7076::::|h[Essence of Earth]|h|r"))
        assert.are.equal(-20034, Crafting._idOf("|cffffffff|Henchant:20034|h[Enchant Weapon - Crusader]|h|r"))
        assert.is_nil(Crafting._idOf("plain text"))
    end)
end)

describe("Bank", function()
    it("works out deposits and withdrawals from one look to the next", function()
        local Bank = helpers.client({ login = false }):Load().ns.Bank
        local changes, gold = Bank._diff({ items = { [1] = 5, [2] = 3 }, gold = 100 },
            { items = { [1] = 2, [3] = 4 }, gold = 250 })
        assert.are.same({ { id = 1, n = -3 }, { id = 2, n = -3 }, { id = 3, n = 4 } }, changes)
        assert.are.equal(150, gold)
    end)
end)

describe("Loot in a raid", function()
    local LINK = "|cffa335ee|Hitem:17076::::|h[Edge]|h|r"
    local world, off, group

    local function stub(c)
        c.ns.Roll.Group = function() return group end
        c.ns.Loot.RunNow = function() return { id = "e1" } end
    end

    local function count(c)
        local n = 0
        for _, item in pairs(c.ns.Ledger:State().loot) do
            if item.item == 17076 then n = n + 1 end
        end
        return n
    end

    before_each(function()
        world = helpers.world()
        off = helpers.client({ name = "Off", rankIndex = 1, group = 1 }, world)
        group = { ["Pug-Realm"] = { lead = true, ml = true }, ["Off-Realm"] = {}, ["Ann-Realm"] = {} }
        stub(off)
        world:Advance(40)
    end)

    it("is written by a backup when the raid's recorder does not run GHOST", function()
        assert.is_true(off.ns.Loot:_backup("Ann-Realm", LINK))
        assert.are.equal(0, count(off))
        world:Advance(30)
        assert.are.equal(1, count(off))
    end)

    it("is written once when two backups saw the same item", function()
        local two = helpers.client({ name = "Two", rankIndex = 1, group = 1 }, world)
        stub(two)
        world:Advance(40)
        assert.is_true(off.ns.Loot:_backup("Ann-Realm", LINK))
        assert.is_true(two.ns.Loot:_backup("Ann-Realm", LINK))
        world:Advance(60)
        assert.are.equal(1, count(off))
        assert.are.equal(1, count(two))
    end)

    it("is left to a recorder who has been heard from and may record", function()
        local rec = helpers.client({ name = "Rec", rankIndex = 1, group = 1 }, world)
        stub(rec)
        group = { ["Rec-Realm"] = { lead = true, ml = true }, ["Off-Realm"] = {}, ["Ann-Realm"] = {} }
        world:Advance(40)
        off.ns.Comm.heardInGroup["Rec-Realm"] = true
        assert.is_false(off.ns.Loot:_backup("Ann-Realm", LINK))
        world:Advance(30)
        assert.are.equal(0, count(off))
    end)

    it("is written by a backup when the recorder runs GHOST but may not record", function()
        off.ns.Comm.heardInGroup["Pug-Realm"] = true
        off.ns.Comm.versions["Pug-Realm"] = "0.1.0"
        assert.is_true(off.ns.Loot:_backup("Ann-Realm", LINK))
        world:Advance(30)
        assert.are.equal(1, count(off))
    end)

    it("counts one drop once when two recorders wrote it at the same moment", function()
        local two = helpers.client({ name = "Two", rankIndex = 1, group = 1, seed = 777 }, world)
        stub(two)
        world:Advance(40)
        local function add(c)
            return c.ns.Ledger:Add("loot.add", { id = c.ns.Ledger:NewId("l"), item = 17076, to = "Ann-Realm",
                ev = "e1", how = "looted" })
        end
        assert.is_truthy(add(off))
        assert.is_truthy(add(two))
        world:Advance(30)
        assert.are.equal(1, count(off))
        assert.are.equal(1, count(two))
        local function kept(c)
            for id, item in pairs(c.ns.Ledger:State().loot) do
                if item.item == 17076 then return id end
            end
        end
        assert.are.equal(kept(off), kept(two))
        world:Advance(200)
        assert.is_truthy(add(off))
        world:Advance(30)
        assert.are.equal(2, count(off))
        assert.are.equal(2, count(two))
    end)

    it("keeps two awards of the same item apart until each is looted", function()
        local Loot = off.ns.Loot
        Loot.pending = { [17076] = { { to = "Ann-Realm", how = "won", roll = 90 },
            { to = "Bob-Realm", how = "won", roll = 40 } } }
        assert.is_truthy(Loot:Record("Bob-Realm", LINK))
        assert.are.equal(1, #Loot.pending[17076])
        assert.are.equal("Ann-Realm", Loot.pending[17076][1].to)
        assert.is_truthy(Loot:Record("Ann-Realm", LINK))
        assert.is_nil(Loot.pending[17076])
        local rolls = {}
        for _, item in pairs(off.ns.Ledger:State().loot) do rolls[item.to] = item.roll end
        assert.are.same({ ["Ann-Realm"] = 90, ["Bob-Realm"] = 40 }, rolls)
    end)

    it("records a Need or Greed group roll win with the winning roll and everyone's rolls", function()
        local Loot = off.ns.Loot
        assert.is_true(Loot:GroupRoll("Need Roll - 87 for " .. LINK .. " by Ann"))
        assert.is_true(Loot:GroupRoll("Greed Roll - 99 for " .. LINK .. " by Bob"))
        assert.is_true(Loot:GroupRoll("Ann won: " .. LINK))
        assert.is_false(Loot:GroupRoll("Ann receives loot: " .. LINK .. "."))
        assert.is_truthy(Loot:Record("Ann-Realm", LINK))
        local item
        for _, it in pairs(off.ns.Ledger:State().loot) do item = it end
        assert.are.same({ "group", 87, "ms", 2 }, { item.how, item.roll, item.spec, item.n })
        assert.are.equal(2, #off.ns.Ledger._rollsOf(item.rolls))
        assert.is_true(Loot:GroupRoll("Greed Roll - 12 for " .. LINK .. " by You"))
        assert.is_true(Loot:GroupRoll("You won: " .. LINK))
        assert.are.same({ "os", 12 }, { Loot.pending[17076][1].spec, Loot.pending[17076][1].roll })
        assert.are.equal("Off-Realm", Loot.pending[17076][1].to)
    end)
end)

describe("Layers", function()
    it("tells a guildmate who logs in which layer everyone is on", function()
        local world = helpers.world()
        local ann = helpers.client({ name = "Ann" }, world)
        world:Advance(60)
        ann.ns.Layers.mine = 3
        local bob = helpers.client({ name = "Bob" }, world)
        world:Advance(40)
        assert.are.equal(3, bob.ns.Layers.members["Ann-Realm"].l)
    end)

    it("forgets a guildmate's layer after a while without word", function()
        local world = helpers.world()
        local ann = helpers.client({ name = "Ann" }, world)
        local L = ann.ns.Layers
        L.members["Old-Realm"] = { l = 2, host = true, at = world.now }
        world:Advance(L.STALE + 1)
        L.members["New-Realm"] = { l = 2, host = true, at = world.now }
        assert.are.same({ "New-Realm" }, L:Hosts(2))
        assert.is_nil(L.members["Old-Realm"])
    end)
end)

describe("Raid attendance", function()
    it("waits for the end of a fight to write who was seen, and writes only the new names", function()
        local world = helpers.world()
        local off = helpers.client({ name = "Off", rankIndex = 1, group = 1 }, world)
        world:Advance(40)
        local names = { "Off", "Ann" }
        off.env.GetNumGroupMembers = function() return #names end
        off.env.GetRaidRosterInfo = function(i) return names[i] end
        local run = { seen = {}, start = 0 }
        off.ns.Raid.Active = function() return { { ev = { id = "e1", at = off.ns.Ledger:Now() }, run = run } } end
        local sent = {}
        off.ns.Ledger.Add = function(_, kind, data)
            sent[#sent + 1] = { kind = kind, data = data }
            for key, at in pairs(data.seen) do run.seen[key] = at end
            return true
        end
        off.combat = true
        off.ns.Raid:Look(false)
        assert.are.equal(0, #sent)
        off.combat = false
        off:Fire("PLAYER_REGEN_ENABLED")
        assert.are.equal(1, #sent)
        assert.is_not_nil(sent[1].data.seen["Ann-Realm"])
        names[3] = "Bob"
        world:Advance(off.ns.Raid.SEND_EVERY + 1)
        off.ns.Raid:Look(false)
        assert.are.equal(2, #sent)
        assert.is_nil(sent[2].data.seen["Ann-Realm"])
        assert.is_not_nil(sent[2].data.seen["Bob-Realm"])
    end)

    it("starts the night once the raid forms with enough of its team, without inviting", function()
        local world = helpers.world()
        local off = helpers.client({ name = "Off", rankIndex = 1, officer = true, group = 1 }, world)
        world:Advance(40)
        local L = off.ns.Ledger
        local invited = 0
        off.env.C_PartyInfo = { InviteUnit = function() invited = invited + 1 end, ConvertToRaid = function() end }
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Off-Realm" }))
        for _, m in ipairs({ "Ann-Realm", "Bob-Realm", "Cat-Realm" }) do
            assert.is_true(L:Add("team.member", { id = "t1", m = m, op = "add" }))
        end
        assert.is_true(L:Add("event.create", { id = "e1", name = "Raid", at = L:Now() + 7200, len = 180,
            team = "t1" }))
        local names = { "Off", "Ann", "Bob" }
        off.env.GetNumGroupMembers = function() return #names end
        off.env.GetRaidRosterInfo = function(i) return names[i] end
        names[4] = "Cat"
        off.ns.Raid:Look(false)
        assert.is_nil(L:Run("e1"))
        names[4] = nil
        world:Advance(7200 - 600)
        off.ns.Raid:Look(false)
        assert.is_nil(L:Run("e1"))
        names[4] = "Cat"
        off.ns.Raid:Look(false)
        assert.is_not_nil(L:Run("e1"))
        assert.are.equal(0, invited)
        assert.is_not_nil(L:Run("e1").seen["Ann-Realm"])
        assert.are.same({}, off.errors)
    end)
end)


describe("Recent loot", function()
    local function recent(items, pugs, quality)
        local ns = helpers.client({ login = false }):Load().ns
        ns.Ledger.Loot = function() return items end
        ns.Ledger.IsPug = function(_, key) return pugs[key] == true end
        ns.GetItemInfo = function(id)
            local q = quality and quality[id]
            if q == "unknown" then return nil end
            return "Item" .. id, nil, q or 4
        end
        return ns.Loot:Recent(0), ns
    end

    it("says who an item went to", function()
        local out = recent({ { id = "a", item = 17076, to = "Ann-Realm", at = 50, how = "won", roll = 88 } }, {})
        assert.are.equal(1, #out)
        assert.is_truthy(out[1].what:find(" awarded to ", 1, true))
        assert.is_truthy(out[1].what:find("roll 88", 1, true))
        assert.is_truthy(out[1].what:find("[", 1, true))
    end)

    it("links an item to chat on shift-click and ignores plain clicks", function()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true })
        local sent = {}
        gm.env.HandleModifiedItemClick = function(link) sent[#sent + 1] = link end
        gm.env.IsShiftKeyDown = function() return false end
        assert.is_false(gm.ns.UI.LinkToChat(17076))
        gm.env.IsShiftKeyDown = function() return true end
        assert.is_true(gm.ns.UI.LinkToChat(17076))
        assert.is_true(#sent <= 1)
    end)

    it("hands a ctrl-clicked item to the game so it opens the dressing room", function()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true })
        gm.env.HandleModifiedItemClick = function() end
        gm.env.IsShiftKeyDown = function() return false end
        gm.env.IsControlKeyDown = function() return true end
        assert.is_true(gm.ns.UI.LinkToChat(17076))
        assert.is_false(gm.ns.UI.LinkToChat(-133))
    end)

    it("folds a night's pug awards into one line with a short tooltip", function()
        local items = {}
        for i = 1, 7 do
            items[i] = { id = "p" .. i, item = 100 + i, to = i % 2 == 0 and "Pug-Other" or "Zed-Other",
                at = 100 - i, ev = "e1" }
        end
        items[8] = { id = "m", item = 99, to = "Ann-Realm", at = 10, ev = "e1" }
        local out, ns = recent(items, { ["Pug-Other"] = true, ["Zed-Other"] = true })
        assert.are.equal(2, #out)
        assert.are.equal("7 pieces dropped and were awarded to 2 pugs", out[1].what)
        assert.are.equal(7, #out[1].tip)
        assert.are.equal("& more...", out[1].tip[7])
        assert.is_true(ns.Loot.IsPugAward(items[1]))
        assert.is_false(ns.Loot.IsPugAward(items[8]))
    end)

    it("shows only epic and better drops", function()
        local out = recent({
            { id = "e", item = 1, to = "Ann-Realm", at = 50 },
            { id = "b", item = 2, to = "Ann-Realm", at = 40 },
            { id = "u", item = 3, to = "Ann-Realm", at = 30 },
            { id = "p", item = 4, to = "Pug-Other", at = 20 },
            { id = "l", item = 5, to = "Ann-Realm", at = 10 },
        }, { ["Pug-Other"] = true }, { [1] = 4, [2] = 3, [3] = "unknown", [4] = 2, [5] = 5 })
        assert.are.equal(2, #out)
        assert.is_truthy(out[1].what:find("[Item1]", 1, true))
        assert.is_truthy(out[2].what:find("[Item5]", 1, true))
    end)
end)
