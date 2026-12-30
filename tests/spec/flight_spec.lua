local helpers = require("helpers")

local function setup()
    local world = helpers.world()
    local c = helpers.client({ name = "Ann", rankIndex = 0, skipUI = false, allowMissing = true }, world)
    world:Advance(30)
    c.ns.char.setup = "done"
    return c, world
end

local function takeOff(c, world, lag)
    c:Fire("PLAYER_CONTROL_LOST")
    world:Advance(lag or 0)
    c.taxi = true
    world:Advance(4)
end

local function land(c, world)
    c.taxi = false
    c:Fire("PLAYER_CONTROL_GAINED")
    world:Advance(1)
end

local function window(c) return c.env.GHOSTFlightFrame end

local function shown(c)
    local f = window(c)
    return f ~= nil and f:IsShown() and true or false
end

local function press(c, text)
    for _, b in ipairs(window(c).buttons) do
        if b:GetText() == text then return b.scripts.OnClick(b, "LeftButton") end
    end
    error("no button " .. text)
end

describe("Flight path offer", function()
    it("asks when a flight starts and goes away on landing", function()
        local c, world = setup()
        takeOff(c, world)
        assert.is_true(shown(c))
        land(c, world)
        assert.is_false(shown(c))
        assert.are.same({}, c.errors)
    end)

    it("waits for the game to report the flight", function()
        local c, world = setup()
        takeOff(c, world, 1)
        assert.is_true(shown(c))
    end)

    it("stays away when control is lost without a flight", function()
        local c, world = setup()
        c:Fire("PLAYER_CONTROL_LOST")
        world:Advance(5)
        assert.is_false(shown(c))
    end)

    it("opens the Games page", function()
        local c, world = setup()
        takeOff(c, world)
        press(c, "Open Games")
        world:Advance(1)
        assert.is_false(shown(c))
        assert.are.equal("games", c.ns.UI:GetCurrentPage())
        assert.is_true(c.ns.UI.frame:IsShown())
        land(c, world)
        takeOff(c, world)
        assert.is_false(shown(c))
        assert.are.same({}, c.errors)
    end)

    it("closes on Not now and asks again on the next flight", function()
        local c, world = setup()
        takeOff(c, world)
        press(c, "Not now")
        world:Advance(5)
        assert.is_false(shown(c))
        land(c, world)
        takeOff(c, world)
        assert.is_true(shown(c))
    end)

    it("stops after Don't show this again until Settings turns it back on", function()
        local c, world = setup()
        takeOff(c, world)
        local box = window(c).never
        box:SetChecked(true)
        box.scripts.OnClick(box, "LeftButton")
        land(c, world)
        assert.is_false(c.ns.UI.FlightOffer())
        takeOff(c, world)
        assert.is_false(shown(c))
        land(c, world)
        c.ns.UI.SetFlightOffer(true)
        takeOff(c, world)
        assert.is_true(shown(c))
        assert.is_falsy(box:GetChecked())
    end)

    it("stays away while officers have the Games page off", function()
        local c, world = setup()
        assert.is_truthy(c.ns.Ledger:Add("games.set", { page = 0 }))
        world:Advance(1)
        takeOff(c, world)
        assert.is_false(shown(c))
    end)

    local function drag(c, finish)
        local f = window(c)
        f.scripts.OnDragStart(f)
        f.GetPoint = function() return "CENTER", c.env.UIParent, "CENTER", 40, 60 end
        finish(f)
    end

    it("opens where it was dragged to, also after a reload", function()
        local c, world = setup()
        takeOff(c, world)
        drag(c, function(f) f.scripts.OnDragStop(f) end)
        assert.are.same({ "CENTER", "CENTER", 40, 60 }, c.ns.db.flightPlace)
        land(c, world)
        c:Reload()
        world:Advance(30)
        takeOff(c, world)
        assert.is_true(shown(c))
        assert.are.same({ "CENTER", c.env.UIParent, "CENTER", 40, 60 }, window(c).lastPoint)
        assert.are.same({}, c.errors)
    end)

    it("keeps the spot when the flight lands in the middle of a drag", function()
        local c, world = setup()
        takeOff(c, world)
        drag(c, function() land(c, world) end)
        assert.is_false(shown(c))
        assert.are.same({ "CENTER", "CENTER", 40, 60 }, c.ns.db.flightPlace)
    end)
end)
