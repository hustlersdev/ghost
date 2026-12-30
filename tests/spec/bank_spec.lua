local helpers = require("helpers")

local function vaultClient(world, tabs, logs, extra)
    local opts = { name = "Tester", globals = {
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
    } }
    for k, v in pairs(extra or {}) do opts[k] = v end
    return helpers.client(opts, world)
end

local function texts(c)
    local out = {}
    for _, f in ipairs(c.frames) do
        local t = f.IsVisible and f:IsVisible() and f.GetText and f:GetText()
        if type(t) == "string" then out[#out + 1] = t end
    end
    return table.concat(out, "\n")
end

local function click(c, label)
    for _, f in ipairs(c.frames) do
        if f.GetText and f:GetText() == label and f.IsVisible and f:IsVisible() and f.scripts and f.scripts.OnClick then
            f.scripts.OnClick(f, "LeftButton")
            return true
        end
    end
    return false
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

    it("keeps the game's order for log lines from the same hour, oldest first", function()
        local world = helpers.world()
        local lines = {}
        for i = 1, 40 do
            lines[#lines + 1] = { "deposit", "Ann", "|Hitem:1234::|h[Item]|h", i, 1, nil, 0, 0, 0, i <= 5 and 3 or 1 }
        end
        local c = vaultClient(world, { { [1] = { 1234, 20 } } }, { lines })
        world:Advance(30)
        c:Fire("GUILDBANKFRAME_OPENED")
        world:Advance(10)
        local log = c.ns.Bank:Contents().log
        local counts = {}
        for _, l in ipairs(log) do
            if l.id then counts[#counts + 1] = l.n end
        end
        local want = {}
        for i = 1, 40 do want[i] = i end
        assert.are.same(want, counts)
        for i = 2, #log do assert.is_true(log[i - 1].at <= log[i].at) end
        assert.are.same({}, c.errors)
    end)

    it("ties each note to its own log line even when the line's time moves on a later read", function()
        local B = helpers.client({ name = "Tester" }).ns.Bank
        local log = {
            { at = 10000, id = 1234, n = 1, who = "Ann" },
            { at = 10500, id = 1234, n = 1, who = "Ann" },
            { at = 20000, gold = -500, who = "Bob" },
        }
        local notes = {
            a = { id = "a", at = 10400, who = "Ann", item = 1234, n = 1, text = "second" },
            b = { id = "b", at = 19000, who = "Bob", item = 0, n = -500, text = "repairs" },
            c = { id = "c", at = 10000, who = "Cat", item = 1234, n = 1, text = "someone else" },
        }
        local hit = B._matchNotes(log, notes)
        assert.is_nil(hit[log[1]])
        assert.are.equal("second", hit[log[2]].text)
        assert.are.equal("repairs", hit[log[3]].text)
    end)

    it("says why the list is empty and offers the way out", function()
        local world = helpers.world()
        local c = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        c.ns.UI:ShowPage("bank")
        assert.is_truthy(texts(c):find("No bank items to show yet", 1, true))
        c.ns.Bank.Contents = function()
            return { at = c.ns.Ledger:Now(), src = "vault", items = { [1234] = 2 }, log = {} }
        end
        c.ns:Fire("BANK_UPDATED")
        assert.falsy(texts(c):find("No bank items to show yet", 1, true))
        local search
        for _, def in ipairs(c.ns.UI:GetPages()) do if def.key == "bank" then search = def.page.search end end
        search:SetText("zzz")
        search.scripts.OnTextChanged(search, true)
        assert.is_truthy(texts(c):find("No items match the search", 1, true))
        assert.is_true(click(c, "Clear search"))
        assert.falsy(texts(c):find("No items match the search", 1, true))
        assert.are.same({}, c.errors)
    end)

    it("shows who made each log change and a bank manager's note beside it", function()
        local world = helpers.world()
        local logs = { { { "withdraw", "Magic", "|Hitem:1234::|h[Item]|h", 3, 1, nil, 0, 0, 0, 2 } } }
        local c = vaultClient(world, { { [1] = { 1234, 20 } } }, logs,
            { rankIndex = 0, skipUI = false, allowMissing = true })
        world:Advance(30)
        c:Fire("GUILDBANKFRAME_OPENED")
        world:Advance(10)
        c.ns.UI:ShowPage("bank")
        world:Advance(1)
        assert.is_true(click(c, "Log"))
        world:Advance(1)
        local all = texts(c)
        assert.truthy(all:find("Who", 1, true))
        assert.truthy(all:find("Magic", 1, true))
        assert.truthy(all:find("Vegas", 1, true))
        local line = c.ns.Bank:Contents().log[1].id and c.ns.Bank:Contents().log[1] or c.ns.Bank:Contents().log[2]
        local item, n = c.ns.Bank._lineValue(line)
        assert.is_true(c.ns.Ledger:Add("bank.note", { id = "x1", at = line.at, who = line.who, item = item, n = n,
            text = "Raid pots for Hyjal" }))
        world:Advance(1)
        all = texts(c)
        assert.truthy(all:find("Raid pots for Hyjal", 1, true))
        assert.truthy(all:find("Edit", 1, true))
        assert.are.same({}, c.errors)
    end)

    it("folds the requests drawer until a request comes in, and flashes the Bank tab for officers", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        local ann = helpers.client({ name = "Ann", skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        gm.ns.UI:ShowPage("overview")
        ann.ns.UI:ShowPage("overview")
        gm.ns.UI:ShowPage("bank")
        world:Advance(2)
        assert.falsy(texts(gm):find("No requests", 1, true))
        gm.ns.UI:ShowPage("overview")
        assert.is_true(ann.ns.Ledger:Add("bank.req", { id = "b1", items = "7076:2" }))
        world:Advance(10)
        assert.is_true(gm.ns.UI:TabAlert("bank"))
        assert.is_false(ann.ns.UI:TabAlert("bank"))
        gm.ns.UI:ShowPage("bank")
        world:Advance(2)
        assert.is_false(gm.ns.UI:TabAlert("bank"))
        assert.truthy(texts(gm):find("Requests (1)", 1, true))
        assert.truthy(texts(gm):find("Approve", 1, true))
        assert.are.same({}, gm.errors)
        assert.are.same({}, ann.errors)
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

    it("leaves a tab alone when a member without access opens the bank right after logging in", function()
        local world = helpers.world()
        local full = vaultClient(world, { { [1] = { 1234, 20 } }, { [1] = { 999, 1 } } }, {})
        local other = helpers.client({ name = "Other" }, world)
        world:Advance(30)
        full:Fire("GUILDBANKFRAME_OPENED")
        world:Advance(10)
        full:Fire("GUILDBANKFRAME_CLOSED")
        world:Advance(600)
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
        world:Advance(5)
        part:Fire("GUILDBANKFRAME_OPENED")
        world:Advance(120)
        assert.are.same({ [1234] = 7, [999] = 1 }, other.ns.Bank:Contents().items)
        assert.are.same({ [1234] = 7, [999] = 1 }, full.ns.Bank:Contents().items)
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

    local function vaultSends(c, channel)
        local out = {}
        for _, m in ipairs(helpers.decodeSent(c)) do
            if m.t == "BANK" and m.channel == channel then out[#out + 1] = m end
        end
        return out
    end

    it("sends an officer's read of a tab members can see to the guild once a member's read matches it", function()
        local world = helpers.world()
        local tabs = { { [1] = { 1234, 20 } }, { [1] = { 999, 1 } } }
        local logs = { { { "withdraw", "Magic", "|Hitem:1234::|h[Item]|h", 3, 1, nil, 0, 0, 0, 2 } },
            { { "deposit", "Magic", "|Hitem:999::|h[Item]|h", 1, 1, nil, 0, 0, 0, 2 } } }
        local gm = vaultClient(world, tabs, logs, { rankIndex = 0, officer = true })
        local bob = vaultClient(world, tabs, logs, { name = "Bob", rankIndex = 3, seed = 7 })
        bob.env.GetGuildBankTabInfo = function(tab) return "Tab", "icon", tab == 1 end
        local cat = helpers.client({ name = "Cat", rankIndex = 4, seed = 11 }, world)
        world:Advance(30)
        gm:Fire("GUILDBANKFRAME_OPENED")
        world:Advance(10)
        assert.are.equal(0, #vaultSends(gm, "GUILD"))
        assert.is_nil(cat.ns.Bank:Contents().at)
        bob:Fire("GUILDBANKFRAME_OPENED")
        world:Advance(10)
        assert.are.same({ [1234] = 20 }, cat.ns.Bank:Contents().items)
        world:Advance(600)
        tabs[1][2] = { 1234, 5 }
        tabs[2][2] = { 999, 4 }
        gm:Fire("GUILDBANKBAGSLOTS_CHANGED")
        world:Advance(10)
        local sent = vaultSends(gm, "GUILD")
        assert.are.equal(1, #sent)
        assert.is_nil(sent[1].d.tabs[2])
        assert.are.same({ [1234] = 25 }, sent[1].d.items)
        for _, l in ipairs(sent[1].d.log) do assert.are_not.equal(999, l.id) end
        assert.are.same({ [1234] = 25 }, cat.ns.Bank:Contents().items)
        assert.is_nil(cat.ns.Bank:Contents().tabs[2])
        assert.are.same({ [1234] = 25, [999] = 5 }, gm.ns.Bank:Contents().items)
        assert.are.same({}, gm.errors)
    end)

    it("keeps an officer's tabs off the guild when a member's claim does not match the vault", function()
        local world = helpers.world()
        local gm = vaultClient(world, { { [1] = { 1234, 20 } }, { [1] = { 999, 1 } } }, {},
            { rankIndex = 0, officer = true })
        local bob = helpers.client({ name = "Bob", rankIndex = 3, seed = 7 }, world)
        world:Advance(30)
        gm:Fire("GUILDBANKFRAME_OPENED")
        world:Advance(10)
        local t = bob.ns.Ledger:Now()
        bob.ns.Comm:Send("BANK", { at = t, src = "vault", items = { [999] = 2 }, tabs = { [2] = { [999] = 2 } },
            ta = { [2] = t } }, "GUILD")
        world:Advance(5)
        gm.ns.Bank:Share(true)
        world:Advance(5)
        gm:Fire("GUILDBANKFRAME_OPENED")
        world:Advance(10)
        gm.ns.Bank:Share(true)
        world:Advance(5)
        assert.are.equal(0, #vaultSends(gm, "GUILD"))
        assert.is_nil(gm.ns.Bank:Contents().tabPub)
    end)

    it("leaves a newcomer's catch-up to the bank ask instead of sharing again on each arrival", function()
        local world = helpers.world()
        local c = vaultClient(world, { { [1] = { 1234, 20 } } }, {})
        world:Advance(30)
        c:Fire("GUILDBANKFRAME_OPENED")
        world:Advance(10)
        assert.are.equal(1, bankSends(c))
        c.ns:Fire("MEMBER_ARRIVED", "Late-Realm")
        world:Advance(30)
        assert.are.equal(1, bankSends(c))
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
