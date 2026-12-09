-- The loot recorder reads the game's loot lines, so these specs feed it lines in the game's own formats.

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
