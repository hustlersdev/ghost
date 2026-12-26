local helpers = require("helpers")

local H = 3600

local function pacificClient(own)
    local world = helpers.world()
    local c
    c = helpers.client({ name = "Tester", rankIndex = 0, skipUI = false, allowMissing = true, globals = {
        GetCurrentRegion = function() return 1 end,
        date = function(f, t)
            if f == "*t" and t then return os.date("!*t", t + own * H) end
            return os.date(f, t)
        end,
        C_DateAndTime = { GetCurrentCalendarTime = function()
            local t = os.date("!*t", world:ServerTime() - 8 * H)
            return { year = t.year, month = t.month, monthDay = t.day, hour = t.hour, minute = t.min }
        end },
    } }, world)
    world:Advance(30)
    return c, world
end

local function clocks(rows)
    local out = {}
    for _, r in ipairs(rows) do out[r.name] = r.clock end
    return out
end

describe("US time zones", function()
    it("turns a server time into every zone from Hawaii to Eastern", function()
        local c = pacificClient(-5)
        local L, UI = c.ns.Ledger, c.ns.UI
        assert.are.equal("pst", L:ServerZone())
        local rows = UI.ZoneRows(L._days(2026, 1, 13) * L.DAY + 21 * H + 1800)
        assert.are.same({ "Hawaii", "Alaska", "Pacific", "Mountain", "Central", "Eastern" }, (function()
            local names = {}
            for _, r in ipairs(rows) do names[#names + 1] = r.name end
            return names
        end)())
        assert.are.same({ Hawaii = "Tue 7:30 PM", Alaska = "Tue 8:30 PM", Pacific = "Tue 9:30 PM",
            Mountain = "Tue 10:30 PM", Central = "Tue 11:30 PM", Eastern = "Wed 12:30 AM" }, clocks(rows))
        assert.is_true(rows[6].own)
        assert.is_false(rows[3].own)
    end)

    it("moves with summer time, except Hawaii", function()
        local c = pacificClient(-5)
        local L, UI = c.ns.Ledger, c.ns.UI
        assert.are.same({ Hawaii = "Tue 5:00 PM", Alaska = "Tue 7:00 PM", Pacific = "Tue 8:00 PM",
            Mountain = "Tue 9:00 PM", Central = "Tue 10:00 PM", Eastern = "Tue 11:00 PM" },
            clocks(UI.ZoneRows(L._days(2026, 7, 14) * L.DAY + 20 * H)))
        for _, day in ipairs({ { 2026, 3, 7 }, { 2026, 3, 8 }, { 2026, 10, 31 }, { 2026, 11, 1 } }) do
            local at = L._days(day[1], day[2], day[3]) * L.DAY + 20 * H
            assert.are.equal(at, L:ZoneTimes(at)[3].at)
            assert.are.equal(at + 3 * H, L:ZoneTimes(at)[6].at)
        end
    end)

    it("keeps an event at its set hour in the guild's zone after the clocks change", function()
        local c = pacificClient(-5)
        local L = c.ns.Ledger
        assert.is_true(L:Add("guild.set", { tz = "est" }))
        for _, month in ipairs({ 1, 7 }) do
            local at = L._days(2026, month, 14) * L.DAY + 17 * H
            assert.are.equal(at + 3 * H, L:GuildTime(at))
            assert.are.equal(at, L:FromGuildTime(at + 3 * H))
        end
    end)

    it("keeps the realm's own offset where no zone fits", function()
        local c = helpers.client({ name = "Tester" })
        local L = c.ns.Ledger
        assert.is_nil(L:ServerZone())
        local at = L._days(2026, 1, 13) * L.DAY + 20 * H
        assert.are.equal(at, L:ToUTC(at))
    end)

    it("marks event times in the drawer and opens a clock from the toolbar", function()
        local c = pacificClient(-5)
        local L, UI = c.ns.Ledger, c.ns.UI
        local at = (math.floor(L:Now() / L.DAY) + 2) * L.DAY + 20 * H
        assert.is_true(L:Add("event.create", { id = "e1", name = "Raid", at = at, len = 120 }))
        UI:Toggle("calendar")
        UI:OpenEvent({ id = "e1", at = at })
        local function mark()
            for _, f in ipairs(c.frames) do
                if f.zones and f.zones.at == at and f:IsShown() and f.zones:IsShown() then return f.zones end
            end
        end
        assert.is_not_nil(mark())
        local tip = {}
        c.env.GameTooltip.AddDoubleLine = function(_, l, r) tip[#tip + 1] = l .. r end
        mark():GetScript("OnEnter")(mark())
        assert.are.equal(6, #tip)
        assert.is_truthy(tip[6]:find("Eastern (local)", 1, true))
        assert.is_truthy(tip[6]:find("11:00 PM", 1, true))
        local button
        for _, f in ipairs(c.frames) do if f.drawer and f.rows then button = f end end
        assert.is_false(button.drawer:IsShown())
        button:GetScript("OnClick")(button)
        assert.is_true(button.drawer:IsShown() and button.drawer:IsOpen())
        local now = UI.ZoneRows(L:Now())
        assert.are.equal(now[1].clock, button.rows[1].control:GetText())
        button:GetScript("OnClick")(button)
        assert.is_false(button.drawer:IsOpen())
        assert.are.same({}, c.errors)
    end)
end)
