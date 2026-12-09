-- These specs cover the Bank module reading the game's guild bank: its tabs as the server sends them, its gold and
-- its logs, and sharing the result with the guild.

local helpers = require("helpers")

local function vaultClient(world, tabs, logs)
    return helpers.client({ name = "Tester", globals = {
        GetNumGuildBankTabs = function() return #tabs end,
        GetGuildBankItemLink = function(tab, slot)
            local s = tabs[tab] and tabs[tab][slot]
            return s and ("|cffffffff|Hitem:" .. s[1] .. "::::::::60:::::|h[Item]|h|r") or nil
        end,
        GetGuildBankItemInfo = function(tab, slot)
            local s = tabs[tab] and tabs[tab][slot]
            return s and "icon" or nil, s and s[2] or 0
        end,
        GetGuildBankMoney = function() return 18219 end,
        QueryGuildBankTab = function() end,
        QueryGuildBankLog = function() end,
        GetNumGuildBankTransactions = function(tab) return #(logs[tab] or {}) end,
        GetGuildBankTransaction = function(tab, i) return unpack(logs[tab][i]) end,
        GetNumGuildBankMoneyTransactions = function() return 1 end,
        GetGuildBankMoneyTransaction = function() return "deposit", "Vegas", 500, 0, 0, 1, 0 end,
    } }, world)
end

describe("Bank", function()
    it("reads every tab, the gold and the logs when the guild bank opens, and shares them", function()
        local world = helpers.world()
        local tabs = { { [1] = { 1234, 20 }, [5] = { 1234, 5 } }, { [2] = { 999, 1 } } }
        local logs = { { { "withdraw", "Magic", "|Hitem:1234::|h[Item]|h", 3, 1, nil, 0, 0, 0, 2 } } }
        local c = vaultClient(world, tabs, logs)
        local other = helpers.client({ name = "Other" }, world)
        world:Advance(30)
        c:Fire("GUILDBANKFRAME_OPENED")
        world:Advance(10)
        local bank = c.ns.Bank:Contents()
        assert.are.same({ [1234] = 25, [999] = 1 }, bank.items)
        assert.are.equal(18219, bank.gold)
        assert.are.equal("vault", bank.src)
        assert.are.equal(2, #bank.log)
        local seen = other.ns.Bank:Contents()
        assert.are.same({ [1234] = 25, [999] = 1 }, seen.items)
        assert.are.equal("Magic", seen.log[2].who)
        assert.are.equal(-3, seen.log[2].n)
        assert.are.same({}, c.errors)
    end)

    it("keeps a tab the server has not sent yet", function()
        local world = helpers.world()
        local tabs = { { [1] = { 1234, 20 } }, { [1] = { 999, 1 } } }
        local c = vaultClient(world, tabs, {})
        world:Advance(30)
        c:Fire("GUILDBANKFRAME_OPENED")
        world:Advance(3)
        tabs[2] = {}
        c:Fire("GUILDBANKBAGSLOTS_CHANGED")
        world:Advance(3)
        assert.are.same({ [1234] = 20, [999] = 1 }, c.ns.Bank:Contents().items)
    end)
end)
