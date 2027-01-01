local helpers = require("helpers")

local function fixed(spots)
    local list = {}
    for i, v in ipairs(spots) do list[i] = v end
    return function(g)
        for _, i in ipairs(list) do g.mine[i] = true end
        g.state, g.started = "playing", 0
    end
end

describe("Minesweeper", function()
    local M
    before_each(function() M = helpers.client({ login = false }):Load().ns.Mines end)

    local function board(w, h, mines)
        local g = M.New(w, h, #mines, "c")
        g.w, g.h, g.cells, g.n = w, h, w * h, #mines
        fixed(mines)(g)
        return g
    end

    it("uses the classic board sizes", function()
        local b, i, e = M.New(0, 0, 0, "b"), M.New(0, 0, 0, "i"), M.New(0, 0, 0, "e")
        assert.are.same({ 9, 9, 10 }, { b.w, b.h, b.n })
        assert.are.same({ 16, 16, 40 }, { i.w, i.h, i.n })
        assert.are.same({ 30, 16, 99 }, { e.w, e.h, e.n })
        local c = M.New(50, 2, 5000)
        assert.are.same({ 30, 9, 232, "c" }, { c.w, c.h, c.n, c.level })
    end)

    it("never puts a mine under the first click", function()
        for seed = 1, 50 do
            math.randomseed(seed)
            local g = M.New(0, 0, 0, "e")
            local first = (seed * 37) % g.cells + 1
            assert.is_not.equal("lost", M.Reveal(g, first, 1))
            local n = 0
            for _ in pairs(g.mine) do n = n + 1 end
            assert.are.equal(99, n)
            assert.is_nil(g.mine[first])
            assert.are.equal(1, g.started)
        end
    end)

    it("floods out from an empty square and stops at numbers", function()
        local g = board(5, 5, { 25 })
        assert.are.equal("won", M.Reveal(g, 1, 3))
        assert.are.equal(24, g.opened)
        assert.are.equal("flag", g.mark[25])
        assert.are.equal(0, M.Left(g))
        g = board(5, 5, { 13, 25 })
        M.Reveal(g, 1, 0)
        assert.is_true(g.open[1])
        assert.is_true(g.open[7])
        assert.is_nil(g.open[13])
        assert.are.equal(1, M.Count(g, 7))
    end)

    it("flags, question marks and clears with right clicks, and flags block a reveal", function()
        local g = board(5, 5, { 13 })
        assert.are.equal("flag", M.Toggle(g, 13, true))
        assert.are.equal(0, M.Left(g))
        assert.is_nil(M.Reveal(g, 13, 1))
        assert.are.equal("?", M.Toggle(g, 13, true))
        assert.are.equal(1, M.Left(g))
        assert.are.equal("none", M.Toggle(g, 13, true))
        M.Toggle(g, 13, false)
        assert.are.equal("none", M.Toggle(g, 13, false))
    end)

    it("chords a number whose flags are all placed", function()
        local g = board(5, 5, { 1 })
        M.Reveal(g, 7, 0)
        assert.is_nil(M.Chord(g, 7, 1))
        M.Toggle(g, 1, true)
        assert.are.equal("won", M.Chord(g, 7, 2))
    end)

    it("loses a chord with a wrong flag and shows the hit mine", function()
        local g = board(5, 5, { 1, 3 })
        M.Reveal(g, 7, 0)
        M.Reveal(g, 2, 0)
        M.Toggle(g, 6, true)
        M.Toggle(g, 1, true)
        assert.are.equal("lost", M.Chord(g, 2, 4))
        assert.are.equal("lost", g.state)
        assert.are.equal(3, g.hit)
        assert.are.equal(40, M.Tenths(g))
    end)

    it("counts time in tenths and shows whole seconds from 1", function()
        local g = board(5, 5, { 25 })
        g.started = 10
        assert.are.equal(1, M.Seconds(g, 10.4))
        assert.are.equal(13, M.Seconds(g, 22.05))
        assert.are.equal(120, M.Tenths(g, 22.05))
        assert.are.equal(999, M.Seconds(g, 5000))
        assert.are.equal("12.0", M.Format(120))
    end)

    it("leaves paused time out of the clock", function()
        local g = board(5, 5, { 25 })
        g.started = 10
        M.Pause(g, 20)
        M.Pause(g, 25)
        assert.are.equal(100, M.Tenths(g, 60))
        M.Resume(g, 70)
        M.Resume(g, 75)
        assert.are.equal(150, M.Tenths(g, 75))
        local ready = M.New(0, 0, 0, "b")
        M.Pause(ready, 5)
        assert.is_nil(ready.paused)
    end)

    it("refuses impossible times for the leaderboard", function()
        assert.is_false(M.Plausible("b", 4))
        assert.is_true(M.Plausible("b", 5))
        assert.is_false(M.Plausible("e", 100))
        assert.is_false(M.Plausible("e", 12.5 * 10 + 0.5))
        assert.is_false(M.Plausible("c", 500))
        assert.is_false(M.Plausible("i", 10000))
        assert.are.same({ b = 50, e = 900 }, M.CleanTimes({ b = 50, i = 3, e = 900, x = 50 }))
        assert.is_nil(M.CleanTimes({ b = "fast" }))
        assert.is_nil(M.CleanTimes("b"))
    end)
end)

describe("Minesweeper best times", function()
    local function win(c, level, seconds)
        local M = c.ns.Mines
        local g = M.New(0, 0, 0, level)
        M.Plant(g, 1)
        g.state, g.started, g.ended = "won", 0, seconds
        return M:Finished(g, seconds)
    end

    it("keeps the best time per board and counts wins", function()
        local c = helpers.client({ name = "Ann" })
        local M = c.ns.Mines
        assert.is_true(win(c, "b", 30.25))
        assert.is_false(win(c, "b", 40))
        assert.is_true(win(c, "b", 20))
        assert.are.equal(200, M:Best("b"))
        assert.is_false(win(c, "b", 0.1))
        local _, won = M:Stats("b")
        assert.are.equal(4, won)
        assert.are.equal(200, M:Best("b"))
        assert.are.same({ b = 200 }, M:Shared())
    end)

    it("shares best times with the guild in the member report and ranks them", function()
        local world = helpers.world()
        local ann = helpers.client({ name = "Ann", class = "MAGE", seed = 303 }, world)
        local bob = helpers.client({ name = "Bob", class = "ROGUE", seed = 404 }, world)
        world:Advance(60)
        win(ann, "e", 120)
        win(bob, "e", 95.5)
        world:Advance(ann.ns.Mines.SHARE_DELAY + 30)
        local list = ann.ns.Mines:Board("e")
        assert.are.equal(2, #list)
        assert.are.same({ "Bob-Realm", 955 }, { list[1].key, list[1].t })
        assert.are.same({ "Ann-Realm", 1200 }, { list[2].key, list[2].t })
        assert.are.equal(955, bob.ns.Mines:Board("e")[1].t)
        assert.are.same({}, ann.ns.Mines:Board("b"))
        assert.are.same({}, ann.errors)
        assert.are.same({}, bob.errors)
    end)

    it("drops a forged time from a report", function()
        local c = helpers.client({ name = "Ann" })
        local clean = c.ns.Roster._sanitize({ key = "Cat-Realm", updated = 5, ms = { b = 1, i = 80, e = "x" } })
        assert.are.same({ i = 80 }, clean.ms)
        assert.is_nil(c.ns.Roster._sanitize({ key = "Cat-Realm", updated = 5, ms = { b = 1 } }).ms)
    end)
end)

describe("Minesweeper page", function()
    local function visible(c, text)
        for _, f in ipairs(c.frames) do
            if f.GetText and f:GetText() == text and f:IsVisible() then return f end
        end
    end

    local function page()
        local world = helpers.world()
        local c = helpers.client({ name = "Ann", rankIndex = 4, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        c.ns.char.setup = "done"
        c.ns.char.game = "mines"
        c.ns.UI:Toggle("games")
        world:Advance(1)
        return c, world, c.ns.UI.minesPage
    end

    local function click(cell, button)
        cell.scripts.OnEnter(cell)
        cell.scripts.OnMouseDown(cell, button)
        cell.scripts.OnMouseUp(cell, button)
        cell.scripts.OnLeave(cell)
    end

    local function follow(P, frame)
        frame:HookScript("OnHide", function() P.area:RunScript("OnHide") end)
        frame:HookScript("OnShow", function() P.area:RunScript("OnShow") end)
    end

    it("lists Minesweeper and plays a beginner board to a win with clicks", function()
        local c, world, P = page()
        assert.is_truthy(P)
        assert.is_true(P.area:IsVisible())
        assert.are.equal(81, #P.cells)
        local g = P.game
        click(P.cells[41], "LeftButton")
        assert.are.equal("playing", g.state)
        for i = 1, g.cells do
            if g.mine[i] then click(P.cells[i], "RightButton") end
        end
        assert.are.equal(0, c.ns.Mines.Left(g))
        world:Advance(12)
        for i = 1, g.cells do
            if not g.mine[i] and not g.open[i] then click(P.cells[i], "LeftButton") end
        end
        assert.are.equal("won", g.state)
        assert.is_truthy(c.ns.Mines:Best("b"))
        assert.is_truthy(P.board.bar.right:GetText():find("^New best "))
        assert.are.equal(1, #c.ns.Mines:Board("b"))
        assert.are.same({}, c.errors)
    end)

    it("chords with the middle button and loses on a mine", function()
        local c, _, P = page()
        P:SetLevel("i")
        assert.are.equal(256, P.game.cells)
        local g = P.game
        click(P.cells[1], "LeftButton")
        local hit
        for i = 1, g.cells do
            if g.mine[i] then hit = i break end
        end
        click(P.cells[hit], "LeftButton")
        assert.are.equal("lost", g.state)
        assert.are.equal(hit, g.hit)
        assert.are.equal("Hit a mine", P.board.bar.right:GetText())
        click(P.cells[1], "MiddleButton")
        assert.are.equal("lost", g.state)
        P.face.scripts.OnClick(P.face, "LeftButton")
        assert.are.equal("ready", P.game.state)
        assert.are.same({}, c.errors)
    end)

    it("pops out into a small window sized to the board, with the leaderboard on demand", function()
        local c = page()
        local UI = c.ns.UI
        UI:ToggleMines(true)
        local win = c.env.GHOSTMinesFrame
        assert.is_true(win:IsVisible())
        local P = win.page
        assert.are.equal(81, P.game.cells)
        local narrow = win:GetWidth()
        assert.is_true(narrow <= 360)
        assert.is_false(P.side:IsShown())
        P.boardBtn.scripts.OnClick(P.boardBtn, "LeftButton")
        assert.is_true(P.side:IsShown())
        assert.is_true(win:GetWidth() > narrow + 100)
        P:SetLevel("e")
        assert.are.equal(480, P.game.cells)
        assert.is_true(win:GetWidth() < 1000)
        c.env.SlashCmdList.GHOSTMINES("")
        assert.is_false(win:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("stops the timer while the pop out is minimized or closed", function()
        local c, world = page()
        c.ns.UI:ToggleMines(true)
        local win = c.env.GHOSTMinesFrame
        local P = win.page
        follow(P, win)
        click(P.cells[41], "LeftButton")
        P.game.state = "playing"
        world:Advance(10)
        local function tenths() return c.ns.Mines.Tenths(P.game, c.env.GetTime()) end
        local before = tenths()
        assert.is_true(before >= 95)
        win.mini.scripts.OnClick(win.mini, "LeftButton")
        assert.is_false(win:IsShown())
        world:Advance(60)
        assert.are.equal(before, tenths())
        win.ghost.scripts.OnClick(win.ghost, "LeftButton")
        assert.are.equal(before, tenths())
        c.ns.UI:ToggleMines()
        assert.is_false(win:IsShown())
        world:Advance(60)
        c.ns.UI:ToggleMines()
        assert.are.equal(before, tenths())
        world:Advance(5)
        assert.is_true(math.abs(tenths() - before - 50) <= 1)
        assert.are.same({}, c.errors)
    end)

    it("stops the timer while the Games page is hidden", function()
        local c, world, P = page()
        click(P.cells[41], "LeftButton")
        P.game.state = "playing"
        world:Advance(10)
        local before = c.ns.Mines.Tenths(P.game, c.env.GetTime())
        P.area:Hide()
        world:Advance(60)
        P.area:Show()
        assert.are.equal(before, c.ns.Mines.Tenths(P.game, c.env.GetTime()))
        assert.are.same({}, c.errors)
    end)

    it("leaves the Games list when officers turn it off", function()
        local world = helpers.world()
        local off = helpers.client({ name = "Off", rankIndex = 1, officer = true }, world)
        local ann = helpers.client({ name = "Ann", rankIndex = 4, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        ann.ns.char.setup = "done"
        ann.ns.char.game = "mines"
        ann.ns.UI:Toggle("games")
        world:Advance(1)
        assert.is_truthy(visible(ann, "Minesweeper"))
        assert.is_true(ann.ns.UI.minesPage.area:IsVisible())
        assert.is_true(off.ns.Ledger:Add("games.set", { mines = 0 }))
        world:Advance(30)
        assert.is_false(ann.ns.Ledger:GameOn("mines"))
        assert.is_true(ann.ns.Ledger:GameOn("poker"))
        assert.is_nil(visible(ann, "Minesweeper"))
        assert.is_false(ann.ns.UI.minesPage.area:IsVisible())
        assert.are.same({}, ann.errors)
    end)
end)
