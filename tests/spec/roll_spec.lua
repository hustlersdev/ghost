-- A loot roll is read from the game's own /roll lines, so these specs feed it lines in the game's format and check
-- the order the rule puts the rollers in.

local helpers = require("helpers")

describe("Roll", function()
    local ns, Roll
    before_each(function()
        ns = helpers.client({ login = false }):Load().ns
        Roll = ns.Roll
    end)

    it("ranks DKP bids from the highest, an equal bid going to the first", function()
        local ranked = Roll._rankBids({ A = { bid = 30, at = 2 }, B = { bid = 50, at = 3 }, C = { bid = 30, at = 1 } })
        assert.are.equal("B", ranked[1].key)
        assert.are.equal("C", ranked[2].key)
        assert.are.equal(50, ranked[1].bid)
    end)

    it("reads a /roll result", function()
        assert.are.same({ "Ann", 94, 1, 100 }, { Roll._parseRoll("Ann rolls 94 (1-100)") })
        assert.is_nil(Roll._parseRoll("Ann receives loot: something."))
    end)

    it("knows main spec and off spec by the roll's range", function()
        assert.are.equal("ms", Roll._specOf(1, 100))
        assert.are.equal("os", Roll._specOf(1, 99))
        assert.is_nil(Roll._specOf(1, 50))
        assert.is_nil(Roll._specOf(2, 100))
    end)

    it("puts main spec above off spec whatever the roll", function()
        local ranked = Roll._rank({ A = { roll = 99, spec = "os" }, B = { roll = 3, spec = "ms" } }, false)
        assert.are.same({ "B", "A" }, { ranked[1].key, ranked[2].key })
    end)

    it("lets the lowest +1 count win among main spec rolls", function()
        local rolls = { A = { roll = 97, spec = "ms" }, B = { roll = 40, spec = "ms" }, C = { roll = 60, spec = "ms" } }
        local ranked = Roll._rank(rolls, true, { A = 1 })
        assert.are.same({ "C", "B", "A" }, { ranked[1].key, ranked[2].key, ranked[3].key })
        ranked = Roll._rank(rolls, false, { A = 1 })
        assert.are.equal("A", ranked[1].key)
    end)

    it("keeps every ranked roll with the award and reads them back", function()
        local rolls = { ["Ann-Realm"] = { roll = 94, spec = "ms" }, ["Bob-Realm"] = { roll = 50, spec = "os" } }
        local ranked = Roll._rank(rolls, true, { ["Ann-Realm"] = 2 })
        local back = ns.Ledger._rollsOf(Roll._rollsText(ranked))
        assert.are.equal(2, #back)
        assert.are.same({ key = "Ann-Realm", spec = "ms", roll = 94, count = 2 }, back[1])
        assert.are.equal("os", back[2].spec)
        assert.is_nil(Roll._rollsText({}))
    end)

    it("takes one roll in range from each player and keeps the rest aside", function()
        Roll:_begin({ id = "r1", link = "|cffa335ee|Hitem:17076::::|h[Edge]|h|r" }, "Lm-Realm")
        assert.is_true(Roll:_onRoll("Ann-Realm", 50, 1, 100))
        assert.is_false(Roll:_onRoll("Ann-Realm", 90, 1, 100))
        assert.is_false(Roll:_onRoll("Bob-Realm", 12, 1, 20))
        assert.are.equal(1, #Roll:Ranked())
        assert.are.equal(2, #Roll.session.ignored)
    end)
end)
