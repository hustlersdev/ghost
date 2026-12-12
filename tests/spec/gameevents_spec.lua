-- These specs cover GameEvents: the Darkmoon Faire's dates and places from Forever's holiday table, and the weekly
-- raid reset at its UTC hour turned into server time.

local helpers = require("helpers")

-- A client on a realm whose clock runs on US Pacific time, as the Americas' servers do.
local function pacificClient(region)
    local world = helpers.world()
    local c = helpers.client({ name = "Tester", globals = {
        GetCurrentRegion = function() return region or 1 end,
        C_DateAndTime = { GetCurrentCalendarTime = function()
            local t = os.date("!*t", world:ServerTime() - 8 * 3600)
            return { year = t.year, month = t.month, monthDay = t.day, hour = t.hour, minute = t.min }
        end },
    } }, world)
    return c, world
end

describe("GameEvents", function()
    it("opens the Faire on the first Monday from the 3rd, alternating Elwynn Forest and Mulgore", function()
        local c = helpers.client({ name = "Tester" })
        local G, L = c.ns.GameEvents, c.ns.Ledger
        local want = {
            { 2026, 11, 9, "Elwynn Forest" }, { 2026, 12, 7, "Mulgore" }, { 2027, 1, 4, "Elwynn Forest" },
            { 2027, 2, 8, "Mulgore" }, { 2027, 5, 3, "Elwynn Forest" }, { 2027, 8, 9, "Mulgore" },
            { 2027, 12, 6, "Mulgore" },
        }
        for _, w in ipairs(want) do
            local opens = L._days(w[1], w[2], w[3])
            assert.are.equal(opens, G.FaireOpens(w[1], w[2]))
            local f = G:FaireOn(opens)
            assert.are.equal(w[4], f.place)
            assert.are.equal(opens * L.DAY + 4 * 3600, f.at)
            assert.is_not_nil(G:FaireOn(opens + 6))
            assert.is_nil(G:FaireOn(opens + 7))
            assert.is_nil(G:FaireOn(opens - 1))
        end
        assert.are.same({}, c.errors)
    end)

    it("lists a month's Faire and its Tuesday resets in time order", function()
        local c = helpers.client({ name = "Tester" })
        local G, L = c.ns.GameEvents, c.ns.Ledger
        local list = G:Between(L._days(2026, 12, 1), 31)
        local faires, resets = 0, 0
        for i, ev in ipairs(list) do
            if i > 1 then assert.is_true(list[i - 1].at <= ev.at) end
            if ev.game == "faire" then faires = faires + 1 end
            if ev.game == "reset" then
                resets = resets + 1
                assert.are.equal(3, L._weekday(math.floor(ev.at / L.DAY)))
                -- This test realm's server keeps UTC, so the reset reads 15:00.
                assert.are.equal(15 * 3600, ev.at % L.DAY)
            end
        end
        assert.are.equal(1, faires)
        assert.are.equal(5, resets)
    end)

    it("puts the Americas' reset at 7 AM Pacific in winter and 8 AM in summer", function()
        local c = pacificClient(1)
        local G, L = c.ns.GameEvents, c.ns.Ledger
        local winter = G:Between(L._days(2026, 12, 15), 1)
        assert.are.equal(1, #winter)
        assert.are.equal(L._days(2026, 12, 15) * L.DAY + 7 * 3600, winter[1].at)
        local summer = G:Between(L._days(2027, 7, 6), 1)
        assert.are.equal(L._days(2027, 7, 6) * L.DAY + 8 * 3600, summer[1].at)
        assert.are.same({}, c.errors)
    end)

    it("uses Europe's Wednesday reset for an EU client", function()
        local c = helpers.client({ name = "Tester", globals = { GetCurrentRegion = function() return 3 end } })
        local G, L = c.ns.GameEvents, c.ns.Ledger
        local list = G:Between(L._days(2026, 12, 13), 7)
        assert.are.equal(1, #list)
        assert.are.equal(L._days(2026, 12, 16) * L.DAY + 4 * 3600, list[1].at)
    end)

    it("shows the Faire and the reset in the Calendar and its day panel without errors", function()
        local c = helpers.client({ name = "Tester", rankIndex = 0, skipUI = false, allowMissing = true })
        c.ns.UI:Toggle("calendar")
        local cell
        for _, f in ipairs(c.frames) do
            local text = f.GetText and f:GetText()
            if text == "Faire" and f:IsShown() then cell = f.parent end
        end
        assert.is_not_nil(cell)
        cell.scripts.OnClick(cell, "LeftButton")
        local seen = {}
        for _, f in ipairs(c.frames) do
            local text = f.GetText and f:GetText()
            if type(text) == "string" and f:IsShown() then seen[text] = true end
        end
        assert.is_true(seen["Game"] or false)
        assert.is_true(seen["Darkmoon Faire, Mulgore"] or seen["Darkmoon Faire, Elwynn Forest"] or false)
        assert.are.same({}, c.errors)
    end)
end)
