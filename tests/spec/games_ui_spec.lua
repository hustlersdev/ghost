local helpers = require("helpers")

local function games(name)
    local world = helpers.world()
    local c = helpers.client({ name = name or "Ann", rankIndex = 4, skipUI = false, allowMissing = true }, world)
    world:Advance(30)
    c.ns.char.setup = "done"
    c.ns.UI:Toggle("games")
    world:Advance(1)
    return c, world
end

local function visible(c, text)
    for _, f in ipairs(c.frames) do
        if f.GetText and f:GetText() == text and f:IsVisible() then return f end
    end
end

local function shownText(c, pattern)
    for _, f in ipairs(c.frames) do
        if f.GetText and f:IsVisible() and type(f:GetText()) == "string" and f:GetText():find(pattern) then
            return f
        end
    end
end

describe("Games page", function()
    it("opens a lobby from the New lobby dialog and fills the page with it", function()
        local c, world = games()
        local new = visible(c, "New lobby")
        assert.is_truthy(new)
        new.scripts.OnClick(new, "LeftButton")
        world:Advance(1)
        local open = visible(c, "Open lobby")
        assert.is_truthy(open)
        open.scripts.OnClick(open, "LeftButton")
        world:Advance(1)
        local mine = c.ns.Deathroll:Mine()
        assert.is_truthy(mine)
        assert.is_true(mine.tradeCheck)
        assert.is_truthy(shownText(c, "^Deathroll #" .. mine.n .. "$"))
        assert.is_truthy(visible(c, "Start"))
        assert.is_nil(visible(c, "Open lobby"))
        assert.are.same({}, c.errors)
    end)

    it("opens a pot lobby with the trade check off when the host unticks it", function()
        local c, world = games()
        local new = visible(c, "New lobby")
        new.scripts.OnClick(new, "LeftButton")
        world:Advance(1)
        local row
        for _, f in ipairs(c.frames) do
            if f.label and f.label.GetText and f.label:GetText() == "Trade check" and f:IsVisible() then row = f end
        end
        assert.is_truthy(row)
        local box = row.control
        box:SetChecked(false)
        box.scripts.OnClick(box, "LeftButton")
        local open = visible(c, "Open lobby")
        open.scripts.OnClick(open, "LeftButton")
        world:Advance(1)
        assert.is_false(c.ns.Deathroll:Mine().tradeCheck)
        assert.is_truthy(shownText(c, "no trade check"))
    end)

    it("shows the player's own record and recent games when no lobby is open", function()
        local c, world = games()
        local me = c.ns:PlayerKey()
        c.ns.Ledger:Add("dr.game", { id = "g1", n = 1, kind = "duel", players = me .. ",Bob-Realm", pot = 50000 })
        world:Advance(1)
        c.ns:Fire("DEATHROLL_CHANGED")
        assert.is_truthy(shownText(c, "^Own record$"))
        assert.is_truthy(shownText(c, "^#1 1v1"))
        assert.are.same({}, c.errors)
    end)

    it("ranks players on the Leaderboard tab and lets the player owed mark a debt paid", function()
        local c, world = games()
        local me = c.ns:PlayerKey()
        c.ns.Ledger:Add("dr.game", { id = "g1", n = 1, kind = "duel", players = me .. ",Bob-Realm", pot = 50000,
            owe = "Bob-Realm>" .. me .. ":50000" })
        world:Advance(1)
        local tab = visible(c, "Leaderboard")
        tab.scripts.OnClick(tab, "LeftButton")
        world:Advance(1)
        assert.is_truthy(shownText(c, "^Ranking$"))
        assert.is_truthy(shownText(c, "^#1 of 2$"))
        local debt
        for _, f in ipairs(c.frames) do
            if f.cells and f:IsVisible() and (f.cells[1]:GetText() or ""):find("owes") then debt = f end
        end
        assert.is_truthy(debt)
        debt.scripts.OnClick(debt, "LeftButton")
        local paid
        for _, item in ipairs(c.lastMenu or {}) do
            if item.text == "Mark paid" or item[1] == "Mark paid" then paid = item end
        end
        assert.is_truthy(paid)
        local fn = paid.args[1]
        fn()
        world:Advance(1)
        assert.are.same({}, c.ns.Deathroll:Debts())
        assert.are.same({}, c.errors)
    end)
end)
