local helpers = require("helpers")

local function seeded(seed)
    return function()
        seed = (seed * 16807) % 2147483647
        return seed / 2147483647
    end
end

local function launch(P, g, power)
    P.Charge(g, true)
    g.charge = power
    P.Charge(g, false)
end

describe("Pinball table", function()
    local P
    before_each(function() P = helpers.client({ login = false }):Load().ns.Pinball end)

    local function drop(g, x, y, vx, vy)
        local b = g.ball
        b.wait, b.lane, b.x, b.y, b.vx, b.vy = false, false, x, y, vx or 0, vy or 0
    end

    local function run(g, seconds)
        for _ = 1, math.floor(seconds * 60) do P.Advance(g, 1 / 60) end
    end

    local function saw(g, kind)
        for i = 1, g.events do
            if g.kinds[i] == kind then return true end
        end
        return false
    end

    it("keeps the ball on the table and ends every game after three balls", function()
        for seed = 1, 25 do
            local rand = seeded(seed)
            local g, frames = P.New(rand), 0
            while not P.Over(g) and frames < 60000 do
                frames = frames + 1
                if g.ball.wait then launch(P, g, 0.3 + 0.7 * rand()) end
                P.Flip(g, 1, frames % 47 < 9)
                P.Flip(g, 2, frames % 53 < 9)
                P.Advance(g, 1 / 60)
                g.events = 0
                local b = g.ball
                assert.is_true(b.x > 8 and b.x < 312 and b.y > 8, seed .. ": " .. b.x .. ", " .. b.y)
                if not b.lane and b.y > 170 then assert.is_true(b.x < 284, seed .. ": back in the lane") end
            end
            assert.is_true(P.Over(g), "seed " .. seed .. " never ended")
            assert.are.equal(3, g.number)
            assert.are.equal(0, g.score % 10)
        end
    end)

    it("rolls a weak launch back to the plunger", function()
        local g = P.New(seeded(1))
        launch(P, g, 0)
        assert.is_false(g.ball.wait)
        run(g, 4)
        assert.is_true(g.ball.wait)
        assert.are.equal(1, g.number)
    end)

    it("scores a bumper and throws the ball away from it", function()
        local g = P.New(seeded(1))
        local b = P.BUMPERS[1]
        drop(g, b.x, b.y - 40, 0, 200)
        run(g, 0.1)
        assert.are.equal(P.POINTS.bumper, g.score)
        assert.is_true(saw(g, "bumper"))
        assert.is_true(g.ball.vy < 0)
    end)

    it("sends the ball up with a flipper", function()
        local g = P.New(seeded(1))
        drop(g, 122, 470)
        run(g, 0.1)
        P.Flip(g, 1, true)
        run(g, 0.1)
        assert.is_true(g.ball.vy < -400, tostring(g.ball.vy))
    end)

    it("lights the jackpot with all five letters and pays it in the well", function()
        local g = P.New(seeded(1))
        for _, t in ipairs(P.TARGETS) do
            drop(g, t.x + 14, t.y, -200, 0)
            run(g, 0.05)
        end
        assert.is_true(g.jackpot)
        assert.is_true(saw(g, "ghost"))
        local before = g.score
        drop(g, P.WELL.x - 10, P.WELL.y, 100, 0)
        run(g, 0.1)
        assert.is_false(g.jackpot)
        assert.are.equal(before + P.POINTS.jackpot, g.score)
        run(g, 1)
        assert.is_nil(g.ball.held)
    end)

    it("raises the multiplier with the three lanes, and the flippers move the lights", function()
        local g = P.New(seeded(1))
        drop(g, P.LANES[1].x, 80, 0, 50)
        run(g, 0.1)
        assert.are.same({ true, false, false }, g.lanes)
        P.Flip(g, 2, true)
        assert.are.same({ false, true, false }, g.lanes)
        P.Flip(g, 1, true)
        assert.are.same({ true, false, false }, g.lanes)
        for i = 2, 3 do
            drop(g, P.LANES[i].x, 80, 0, 50)
            run(g, 0.1)
        end
        assert.are.equal(2, g.mult)
        assert.are.same({ false, false, false }, g.lanes)
    end)

    it("gives back a ball lost early once, then counts it", function()
        local g = P.New(seeded(1))
        g.save = 5
        drop(g, 146, 545, 0, 300)
        run(g, 0.2)
        assert.is_true(saw(g, "saved"))
        assert.are.equal(1, g.number)
        drop(g, 146, 545, 0, 300)
        run(g, 0.2)
        assert.are.equal(2, g.number)
    end)

    it("slows down rather than skipping when a frame is long", function()
        local g = P.New(seeded(1))
        drop(g, 200, 300)
        P.Advance(g, 5)
        assert.is_true(g.clock <= 0.05)
        assert.is_true(g.ball.y < 302)
    end)
end)

describe("Pinball scores", function()
    local function play(c, score)
        local P = c.ns.Pinball
        local g = P.New()
        g.score, g.state = score, "over"
        return P:Finished(g)
    end

    it("keeps the best score and counts games", function()
        local c = helpers.client({ name = "Ann" })
        assert.is_true(play(c, 5000))
        assert.is_false(play(c, 4000))
        assert.is_true(play(c, 12340))
        local best, played, last = c.ns.Pinball:Record()
        assert.are.same({ 12340, 3, 12340 }, { best, played, last })
        assert.are.same({ s = 12340, n = 3 }, c.ns.Pinball:Shared())
        assert.are.equal("1,234,560", c.ns.Pinball.Format(1234560))
        assert.are.equal("90", c.ns.Pinball.Format(90))
    end)

    it("shares best scores with the guild and ranks them", function()
        local world = helpers.world()
        local ann = helpers.client({ name = "Ann", class = "MAGE", seed = 303 }, world)
        local bob = helpers.client({ name = "Bob", class = "ROGUE", seed = 404 }, world)
        world:Advance(60)
        play(ann, 8000)
        play(bob, 9500)
        world:Advance(ann.ns.Pinball.SHARE_DELAY + 30)
        for _, c in ipairs({ ann, bob }) do
            local list = c.ns.Pinball:Board()
            assert.are.equal(2, #list)
            assert.are.same({ "Bob-Realm", 9500 }, { list[1].key, list[1].s })
            assert.are.same({ "Ann-Realm", 8000 }, { list[2].key, list[2].s })
            assert.are.same({}, c.errors)
        end
    end)

    it("drops a malformed score from a report", function()
        local c = helpers.client({ name = "Ann" })
        local clean = c.ns.Pinball.Clean
        assert.are.same({ s = 100, n = 1 }, clean({ s = 100, n = 1, x = "extra" }))
        for _, bad in ipairs({ { s = 105, n = 1 }, { s = -10, n = 1 }, { s = 1e12, n = 1 }, { s = 0 / 0, n = 1 },
            { s = 100, n = 0 }, { s = 100, n = 1.5 }, { s = 100 }, { s = {}, n = 1 } }) do
            assert.is_nil(clean(bad))
        end
        assert.is_nil(clean("100"))
        assert.is_nil(c.ns.Roster._sanitize({ key = "Cat-Realm", updated = 5, pb = { s = "x", n = 1 } }).pb)
    end)
end)

describe("Pinball page", function()
    local function page()
        local world = helpers.world()
        local c = helpers.client({ name = "Ann", rankIndex = 4, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        c.ns.char.setup = "done"
        c.ns.char.game = "pinball"
        c.ns.UI:Toggle("games")
        world:Advance(1)
        return c, world, c.ns.UI.pinballPage
    end

    local function key(P, name, up)
        P.keys.scripts[up and "OnKeyUp" or "OnKeyDown"](P.keys, name)
    end

    local function hidden(P)
        assert.is_false(P.play:IsVisible())
        P.play:RunScript("OnHide")
    end

    local function press(P) P.card.button.scripts.OnClick(P.card.button, "LeftButton") end

    local function tick(P, seconds)
        for _ = 1, math.floor(seconds * 60) do
            local fn = P.play.scripts.OnUpdate
            if fn then fn(P.play, 1 / 60) end
        end
    end

    it("starts from the card and launches with Space", function()
        local c, _, P = page()
        assert.is_true(P.area:IsVisible())
        assert.is_true(P.card:IsShown())
        assert.is_nil(P.play.scripts.OnUpdate)
        press(P)
        assert.is_false(P.card:IsShown())
        key(P, "SPACE")
        tick(P, 0.8)
        key(P, "SPACE", true)
        local g = c.ns.UI.PinballGame()
        assert.is_false(g.ball.wait)
        tick(P, 1)
        assert.is_true(g.ball.y < 496)
        assert.are.same({}, c.errors)
    end)

    it("does no work while it waits, is paused or is hidden", function()
        local c, _, P = page()
        press(P)
        tick(P, 0.1)
        assert.is_nil(P.play.scripts.OnUpdate)
        key(P, "A")
        assert.is_truthy(P.play.scripts.OnUpdate)
        key(P, "A", true)
        tick(P, 0.5)
        assert.is_nil(P.play.scripts.OnUpdate)
        P:Launch(true)
        tick(P, 0.6)
        P:Launch(false)
        assert.is_truthy(P.play.scripts.OnUpdate)
        key(P, "ESCAPE")
        assert.is_nil(P.play.scripts.OnUpdate)
        assert.are.equal("Paused", P.card.title:GetText())
        press(P)
        assert.is_truthy(P.play.scripts.OnUpdate)
        P.area:Hide()
        hidden(P)
        assert.is_nil(P.play.scripts.OnUpdate)
        assert.is_false(P:Running())
        assert.are.same({}, c.errors)
    end)

    it("gives the keyboard back when combat starts", function()
        local c, _, P = page()
        press(P)
        assert.is_true(P:Running())
        c:Fire("PLAYER_REGEN_DISABLED")
        assert.is_false(P:Running())
        key(P, "D")
        assert.is_false(c.ns.UI.PinballGame().held[2])
        assert.are.same({}, c.errors)
    end)

    it("pauses while a chat box has the keyboard", function()
        local c, _, P = page()
        press(P)
        P:Launch(true)
        c.env.GetCurrentKeyBoardFocus = function() return {} end
        tick(P, 0.1)
        assert.is_false(P:Running())
        assert.is_false(c.ns.UI.PinballGame().charging)
        assert.are.same({}, c.errors)
    end)

    it("plays with the mouse buttons", function()
        local c, _, P = page()
        press(P)
        local g = c.ns.UI.PinballGame()
        P.play.scripts.OnMouseDown(P.play, "LeftButton")
        assert.is_true(g.charging)
        tick(P, 0.8)
        P.play.scripts.OnMouseUp(P.play, "LeftButton")
        assert.is_false(g.ball.wait)
        P.play.scripts.OnMouseDown(P.play, "LeftButton")
        P.play.scripts.OnMouseDown(P.play, "RightButton")
        assert.are.same({ true, true }, g.held)
        P.play.scripts.OnMouseUp(P.play, "RightButton")
        assert.are.same({ true, false }, g.held)
        assert.are.same({}, c.errors)
    end)

    it("shows the result and records the score when the last ball is lost", function()
        local c, _, P = page()
        press(P)
        local g = c.ns.UI.PinballGame()
        g.number, g.score = 3, 4200
        local b = g.ball
        b.wait, b.lane, b.x, b.y, b.vx, b.vy = false, false, 146, 545, 0, 300
        P:Wake()
        tick(P, 0.3)
        assert.are.equal("Game over", P.card.title:GetText())
        assert.are.equal("New best 4,200", P.card.line:GetText())
        assert.are.equal("Play again", P.card.button:GetText())
        assert.are.equal(4200, (c.ns.Pinball:Record()))
        assert.are.equal(1, #c.ns.Pinball:Board())
        press(P)
        assert.are.equal(0, c.ns.UI.PinballGame().score)
        P.newBtn.scripts.OnClick(P.newBtn, "LeftButton")
        assert.are.equal(1, select(2, c.ns.Pinball:Record()))
        assert.are.same({}, c.errors)
    end)

    it("carries the game into a small pop out with the leaderboard on demand", function()
        local c, _, P = page()
        press(P)
        local g = c.ns.UI.PinballGame()
        c.ns.UI:TogglePinball(true)
        local win = c.env.GHOSTPinballFrame
        assert.is_true(win:IsVisible())
        press(win.page)
        assert.are.equal(g, c.ns.UI.PinballGame())
        assert.is_true(win.page:Running())
        assert.is_false(P:Running())
        local narrow = win:GetWidth()
        assert.is_true(narrow <= 300)
        assert.is_false(win.page.side:IsShown())
        win.page.boardBtn.scripts.OnClick(win.page.boardBtn, "LeftButton")
        assert.is_true(win.page.side:IsShown())
        assert.is_true(win:GetWidth() > narrow + 100)
        c.env.SlashCmdList.GHOSTPINBALL("")
        assert.is_false(win:IsShown())
        hidden(win.page)
        assert.is_false(win.page:Running())
        assert.are.same({}, c.errors)
    end)

    it("leaves the Games list when an officer turns it off", function()
        local world = helpers.world()
        local ann = helpers.client({ name = "Ann", rankIndex = 4 }, world)
        local off = helpers.client({ name = "Off", rankIndex = 1, officer = true }, world)
        world:Advance(60)
        assert.is_true(ann.ns.Ledger:GameOn("pinball"))
        assert.is_true(off.ns.Ledger:Add("games.set", { pinball = 0 }))
        world:Advance(30)
        assert.is_false(ann.ns.Ledger:GameOn("pinball"))
        assert.is_true(ann.ns.Ledger:GameOn("words"))
    end)
end)
