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

    local function bankSends(c)
        local n = 0
        for _, m in ipairs(helpers.decodeSent(c)) do
            if m.t == "BANK" then n = n + 1 end
        end
        return n
    end

    it("leaves a tab alone when a later look could not read it", function()
        local world = helpers.world()
        local full = vaultClient(world, { { [1] = { 1234, 20 } }, { [1] = { 999, 1 } } }, {})
        local other = helpers.client({ name = "Other" }, world)
        world:Advance(30)
        full:Fire("GUILDBANKFRAME_OPENED")
        world:Advance(10)
        assert.are.same({ [1234] = 20, [999] = 1 }, other.ns.Bank:Contents().items)
        -- A member with no access to the second tab looks later: the first tab has changed.
        local part = helpers.client({ name = "Part", seed = 5, globals = {
            GetNumGuildBankTabs = function() return 2 end,
            GetCurrentGuildBankTab = function() return 1 end,
            GetGuildBankItemLink = function(tab, slot)
                return (tab == 1 and slot == 1) and "|cffffffff|Hitem:1234::::::::60:::::|h[Item]|h|r" or nil
            end,
            GetGuildBankItemInfo = function() return "icon", 7 end,
            GetGuildBankMoney = function() return 5 end,
            QueryGuildBankTab = function() end,
            QueryGuildBankLog = function() end,
        } }, world)
        world:Advance(60)
        part:Fire("GUILDBANKFRAME_OPENED")
        world:Advance(10)
        assert.are.same({ [1234] = 7, [999] = 1 }, other.ns.Bank:Contents().items)
        assert.are.same({ [1234] = 7, [999] = 1 }, full.ns.Bank:Contents().items)
        assert.are.equal(5, other.ns.Bank:Contents().gold)
    end)

    it("reaches a member who logs in later, from one copy, and is not sent again unchanged", function()
        local world = helpers.world()
        local c = vaultClient(world, { { [1] = { 1234, 20 } } }, {})
        local other = helpers.client({ name = "Other", seed = 9 }, world)
        world:Advance(30)
        c:Fire("GUILDBANKFRAME_OPENED")
        world:Advance(10)
        assert.are.equal(1, bankSends(c))
        c:Fire("GUILDBANKBAGSLOTS_CHANGED")
        c:Fire("GUILDBANKBAGSLOTS_CHANGED")
        world:Advance(10)
        assert.are.equal(1, bankSends(c))
        local late = helpers.client({ name = "Late", seed = 21 }, world)
        world:Advance(60)
        assert.are.same({ [1234] = 20 }, late.ns.Bank:Contents().items)
        assert.are.equal(2, bankSends(c) + bankSends(other))
    end)

    it("bounds what a bank message can set", function()
        local world = helpers.world()
        local a = helpers.client({ name = "Ann" }, world)
        local b = helpers.client({ name = "Bob", seed = 4 }, world)
        world:Advance(30)
        local t = a.ns.Ledger:Now()
        a.ns.Comm:Send("BANK", { at = t, src = "vault", gold = 1e30, items = {}, tabs = { [1] = { [5] = 2 },
            [99] = { [6] = 1 } }, log = { { at = t + 1e9, n = 1, id = 5 } } }, "GUILD")
        world:Advance(5)
        local bank = b.ns.Bank:Contents()
        assert.are.same({ [5] = 2 }, bank.items)
        assert.are.equal(b.ns.Bank.MAX_GOLD, bank.gold)
        assert.are.equal(0, #bank.log)
    end)
end)
