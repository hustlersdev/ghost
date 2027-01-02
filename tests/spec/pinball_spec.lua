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

    local function machine(key) return P.Machine(key) end

    it("keeps the ball on every table and ends every game after three balls", function()
        for _, m in ipairs(P.MACHINES) do
            for seed = 1, 10 do
                local rand, what = seeded(seed), m.key .. " " .. seed
                local g, frames = P.New(rand, m.key), 0
                while not P.Over(g) and frames < 60000 do
                    frames = frames + 1
                    if g.ball.wait then launch(P, g, 0.3 + 0.7 * rand()) end
                    P.Flip(g, 1, frames % 47 < 9)
                    P.Flip(g, 2, frames % 53 < 9)
                    P.Advance(g, 1 / 60)
                    g.events = 0
                    for _, b in ipairs(g.balls) do
                        assert.is_true(b.x > 8 and b.x < 312 and b.y > 8, what .. ": " .. b.x .. ", " .. b.y)
                        if not b.lane and b.y > 170 then assert.is_true(b.x < 284, what .. ": back in the lane") end
                    end
                end
                assert.is_true(P.Over(g), what .. " never ended")
                assert.are.equal(3, g.number)
                assert.are.equal(0, g.score % 10)
            end
        end
    end)

    it("has four machines with a word, a goal and lights of their own", function()
        local seen = {}
        for _, m in ipairs(P.MACHINES) do
            seen[#seen + 1] = m.key
            assert.are.equal(#m.word, #m.targets)
            assert.is_true(#m.goal > 0 and #m.lanes <= 4 and #m.bumpers <= 5)
            assert.are.equal(m, machine(m.key))
        end
        assert.are.same({ "grave", "dragon", "moon", "works" }, seen)
        assert.are.equal("grave", machine("gone").key)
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
        local b = machine("grave").bumpers[1]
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

    local function spell(g)
        for _, t in ipairs(g.machine.targets) do
            if t.drop then
                drop(g, t.x, t.y + 14, 0, -200)
            else
                drop(g, t.x + (t.x < 146 and 14 or -14), t.y, t.x < 146 and -200 or 200, 0)
            end
            run(g, 0.05)
        end
    end

    it("lights the jackpot with the machine's word, and the jackpot brings a second ball", function()
        for _, m in ipairs(P.MACHINES) do
            local g = P.New(seeded(1), m.key)
            spell(g)
            assert.is_true(g.jackpot, m.key)
            assert.is_true(saw(g, "spell"))
            local before = g.score
            drop(g, m.well.x, m.well.y, 0, 0)
            g.ball.rest = 0
            P.Advance(g, 1 / 60)
            assert.is_false(g.jackpot)
            assert.are.equal(before + P.POINTS.jackpot, g.score)
            run(g, 1)
            assert.is_nil(g.ball.held)
            for _ = 1, 120 do
                if #g.balls < 2 then P.Advance(g, 1 / 60) end
            end
            assert.are.equal(2, #g.balls, m.key)
        end
    end)

    it("doubles points with two balls and only counts the last one lost", function()
        local g = P.New(seeded(1))
        drop(g, 200, 330)
        g.extra = 0
        run(g, 0.05)
        assert.are.equal(2, #g.balls)
        local b, before = machine("grave").bumpers[1], g.score
        g.balls[2].x, g.balls[2].y, g.balls[2].vx, g.balls[2].vy = 250, 330, 0, 0
        drop(g, b.x, b.y - 27, 0, 200)
        run(g, 0.05)
        assert.are.equal(before + 2 * P.POINTS.bumper, g.score)
        g.balls[1].x, g.balls[1].y, g.balls[1].vy = 146, 556, 300
        run(g, 0.05)
        assert.are.equal(1, #g.balls)
        assert.are.equal(1, g.number)
        assert.are.equal(g.balls[1], g.ball)
    end)

    it("lights another letter when a lit one is hit, and drops a hit target out of the way", function()
        local g = P.New(seeded(1))
        local t = machine("grave").targets[2]
        for _ = 1, 2 do
            drop(g, t.x + 14, t.y, -200, 0)
            run(g, 0.05)
        end
        assert.are.same({ false, true, true, false, false }, g.letters)
        g = P.New(seeded(1), "dragon")
        t = machine("dragon").targets[3]
        drop(g, t.x, t.y + 14, 0, -300)
        run(g, 0.05)
        assert.is_true(g.letters[3])
        drop(g, t.x, t.y + 14, 0, -400)
        run(g, 0.08)
        assert.is_true(g.ball.y < t.y)
    end)

    it("pays for beating the ghost or the dragon, which comes back later", function()
        for _, key in ipairs({ "grave", "dragon" }) do
            local g, m = P.New(seeded(1), key), machine(key).boss
            for hit = 1, m.hits do
                assert.are.equal(0, g.boss.away)
                drop(g, g.boss.x, g.boss.y - m.r - 9, 0, 200)
                P.Advance(g, 1 / 60)
                assert.are.equal(hit % m.hits, g.boss.hits)
            end
            assert.is_true(saw(g, "slain"))
            assert.are.equal((m.hits - 1) * m.points + m.bonus, g.score)
            assert.is_true(g.boss.away > 0)
            g.boss.away = 0.01
            run(g, 0.05)
            assert.are.equal(0, g.boss.away)
        end
    end)

    it("spins the spinners, turns the gears and swirls the moonwell", function()
        local g = P.New(seeded(1))
        local p = machine("grave").spinners[1]
        drop(g, 259, p.y - 4, 0, 400)
        run(g, 0.3)
        assert.is_true(saw(g, "spin"))
        g = P.New(seeded(1), "works")
        local w = machine("works").gears[1]
        drop(g, w.x, w.y - w.r - 9, 0, 200)
        run(g, 0.05)
        assert.is_true(saw(g, "gear"))
        assert.is_true(g.ball.vx > 60)
        g = P.New(seeded(1), "moon")
        local pool = machine("moon").pool
        drop(g, pool.x + 30, pool.y, 0, 0)
        run(g, 0.3)
        assert.is_true(g.score > 0)
        assert.is_true(g.ball.x < pool.x + 30)
    end)

    it("works the third flipper of Clockwork with the left key", function()
        local g = P.New(seeded(1), "works")
        P.Flip(g, 1, true)
        run(g, 0.2)
        assert.are.equal(P.FLIPPER.up, g.flip[1])
        assert.are.equal(P.FLIPPER.rest, g.flip[2])
        assert.are.equal(P.FLIPPER.up, g.flip[3])
    end)

    it("raises the multiplier with the three lanes, and the flippers move the lights", function()
        local g = P.New(seeded(1))
        drop(g, machine("grave").lanes[1].x, 80, 0, 50)
        run(g, 0.1)
        assert.are.same({ true, false, false }, g.lanes)
        P.Flip(g, 2, true)
        assert.are.same({ false, true, false }, g.lanes)
        P.Flip(g, 1, true)
        assert.are.same({ true, false, false }, g.lanes)
        for i = 2, 3 do
            drop(g, machine("grave").lanes[i].x, 80, 0, 50)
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
    local function play(c, score, key)
        local P = c.ns.Pinball
        local g = P.New(nil, key)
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

    it("keeps a record and a leaderboard for each machine", function()
        local world = helpers.world()
        local ann = helpers.client({ name = "Ann", class = "MAGE", seed = 303 }, world)
        local bob = helpers.client({ name = "Bob", class = "ROGUE", seed = 404 }, world)
        world:Advance(60)
        play(ann, 8000)
        play(ann, 3000, "dragon")
        play(bob, 9500, "dragon")
        play(bob, 700, "moon")
        world:Advance(ann.ns.Pinball.SHARE_DELAY + 30)
        for _, c in ipairs({ ann, bob }) do
            local P = c.ns.Pinball
            local function board(key)
                local out = {}
                for i, e in ipairs(P:Board(key)) do out[i] = e.key .. " " .. e.s end
                return out
            end
            assert.are.same({ "Ann-Realm 8000" }, board("grave"))
            assert.are.same({ "Bob-Realm 9500", "Ann-Realm 3000" }, board("dragon"))
            assert.are.same({ "Bob-Realm 700" }, board("moon"))
            assert.are.same({}, board("works"))
            assert.are.same({}, c.errors)
        end
        assert.are.equal(8000, (ann.ns.Pinball:Record()))
        assert.are.equal(3000, (ann.ns.Pinball:Record("dragon")))
        assert.is_nil((bob.ns.Pinball:Record("grave")))
    end)

    it("still reads a report from a version with one table", function()
        local c = helpers.client({ name = "Ann" })
        assert.are.same({ s = 500, n = 2 }, c.ns.Pinball.Clean({ s = 500, n = 2 }))
    end)

    it("drops a malformed score from a report", function()
        local c = helpers.client({ name = "Ann" })
        local clean = c.ns.Pinball.Clean
        assert.are.same({ s = 100, n = 1 }, clean({ s = 100, n = 1, x = "extra" }))
        for _, bad in ipairs({ { s = 105, n = 1 }, { s = -10, n = 1 }, { s = 1e12, n = 1 }, { s = 0 / 0, n = 1 },
            { s = 100, n = 0 }, { s = 100, n = 1.5 }, { s = 100 }, { s = {}, n = 1 } }) do
            assert.is_nil(clean(bad))
        end
        assert.are.same({ moon = { s = 50, n = 1 } }, clean({ s = 5, moon = { s = 50, n = 1, x = 1 }, works = "x",
            dragon = { s = 15, n = 1 }, other = { s = 50, n = 1 } }))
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

    it("switches machines, pausing one game and keeping it for later", function()
        local c, _, P = page()
        assert.are.equal("Graveyard", P.card.title:GetText())
        press(P)
        local g = c.ns.UI.PinballGame()
        g.score = 500
        P.picks[2].scripts.OnClick(P.picks[2], "LeftButton")
        assert.is_false(P:Running())
        assert.are.equal("dragon", c.ns.char.pbMachine)
        assert.are.equal("Dragon's Lair", P.card.title:GetText())
        assert.are.equal("Dragon's Lair", P.lb.bar.right:GetText())
        assert.are.equal("Paused at 500", P.picks[1].best:GetText())
        press(P)
        assert.are.equal("dragon", c.ns.UI.PinballGame().machine.key)
        tick(P, 0.1)
        for i = 3, 4 do
            P.picks[i].scripts.OnClick(P.picks[i], "LeftButton")
            press(P)
            P:Launch(true)
            tick(P, 1)
            P:Launch(false)
            tick(P, 4)
        end
        P.picks[1].scripts.OnClick(P.picks[1], "LeftButton")
        assert.are.equal(g, c.ns.UI.PinballGame())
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
        win.page.chooser.next.scripts.OnClick(win.page.chooser.next, "LeftButton")
        assert.are.equal("Dragon's Lair", win.page.board.bar.title:GetText())
        win.page.chooser.prev.scripts.OnClick(win.page.chooser.prev, "LeftButton")
        win.page.chooser.prev.scripts.OnClick(win.page.chooser.prev, "LeftButton")
        assert.are.equal("Clockwork", win.page.board.bar.title:GetText())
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
