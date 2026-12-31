local helpers = require("helpers")

local function row(g, C, y, gap, id)
    for x = 1, C.W do g.grid[(y - 1) * C.W + x] = x == gap and 0 or (id or 1) end
end

local function hold(g, id, x, y)
    g.id, g.turn, g.x, g.y, g.wait, g.rest, g.slides = id, 1, x, y or 1, 0, 0, 0
end

describe("Cryptfall", function()
    local c, C, g
    before_each(function()
        c = helpers.client({ name = "Ann" })
        C = c.ns.Crypt
        g = C.New()
        g.state = "playing"
    end)

    it("deals every stone once before any comes again", function()
        local seen = { [g.id] = 1 }
        for _, id in ipairs(g.queue) do seen[id] = (seen[id] or 0) + 1 end
        for _, id in ipairs(g.bag) do seen[id] = (seen[id] or 0) + 1 end
        for id = 1, C.STONES do assert.are.equal(1, seen[id]) end
        assert.is_nil(seen[C.GHOST])
    end)

    it("stops stones at the walls and turns them away from a wall", function()
        hold(g, 3, 1, 5)
        assert.is_false(C.Move(g, -1))
        assert.is_true(C.Turn(g, 1))
        while C.Move(g, 1) do end
        assert.is_true(C.Turn(g, 1))
        for _, cell in ipairs(C.Cells(g.id, g.turn)) do
            assert.is_true(g.x + cell[1] >= 1 and g.x + cell[1] <= C.W)
        end
    end)

    it("clears full rows, drops what is above and pays more for more rows", function()
        for y = 15, 18 do row(g, C, y, 5) end
        g.grid[(14 - 1) * C.W + 1] = 7
        hold(g, 3, 3)
        assert.is_true(C.Turn(g, 1))
        while g.x + C.Cells(g.id, g.turn)[1][1] > 5 do assert.is_true(C.Move(g, -1)) end
        assert.are.same({ 15, 16, 17, 18 }, C.Drop(g))
        assert.are.equal(1000, g.score)
        assert.are.equal(4, g.rows)
        assert.are.equal(7, g.grid[(18 - 1) * C.W + 1])
        assert.are.equal(0, g.grid[(18 - 1) * C.W + 2])
    end)

    it("sends a ghost after ten rows, and it fills the lowest buried gap", function()
        g.rows = 9
        row(g, C, 18, 5)
        row(g, C, 17, 1)
        row(g, C, 16, 2)
        hold(g, C.GHOST, 5)
        assert.are.equal(18, C.Landing(g))
        assert.are.same({ 18 }, C.Drop(g))
        assert.are.equal(2, C.Level(g))
        assert.are.equal(C.GHOST, g.id == C.GHOST and g.id or g.queue[1])
        assert.is_true(C.Speed(2) < C.Speed(1))
        hold(g, C.GHOST, 4, 17)
        assert.is_true(C.Move(g, 1))
        assert.are.equal(16, g.y)
    end)

    it("falls with time, rests before it sets and cannot be slid forever", function()
        hold(g, 4, 4)
        assert.is_false(C.Step(g, 0.1))
        assert.is_true(C.Step(g, 0.9))
        assert.are.equal(2, g.y)
        g.y = 17
        assert.is_false(C.Step(g, 0.3))
        local slid = 0
        for i = 1, 40 do
            if C.Move(g, i % 2 == 0 and 1 or -1) then slid = slid + 1 end
            local _, gone = C.Step(g, 0.05)
            if gone then break end
        end
        assert.is_true(slid <= C.SLIDES + 1)
        assert.are.equal(4, g.grid[(18 - 1) * C.W + 4] + g.grid[(18 - 1) * C.W + 3] > 0 and 4)
    end)

    it("keeps one stone for later, once per stone", function()
        local first, second = g.id, g.queue[1]
        assert.is_true(C.Keep(g))
        assert.are.same({ first, second }, { g.kept, g.id })
        assert.is_false(C.Keep(g))
        C.Drop(g)
        assert.is_true(C.Keep(g))
        assert.are.equal(first, g.id)
    end)

    it("ends when stones reach the top", function()
        local drops = 0
        while g.state == "playing" and drops < 60 do
            C.Drop(g)
            drops = drops + 1
        end
        assert.are.equal("over", g.state)
        assert.is_nil(C.Drop(g))
    end)

    it("plays thousands of random moves without breaking the board", function()
        for seed = 1, 6 do
            math.randomseed(seed)
            local run = C.New()
            run.state = "playing"
            for _ = 1, 1500 do
                local r = math.random(1, 7)
                if r <= 2 then C.Move(run, -1) elseif r <= 4 then C.Move(run, 1)
                elseif r == 5 then C.Turn(run, 1) elseif r == 6 then C.Step(run, 0.2) else C.Drop(run) end
                if math.random(1, 40) == 1 then C.Keep(run) end
                assert.is_true(C.Valid(run))
                if run.state == "over" then break end
            end
        end
    end)

    it("keeps an unfinished game paused, and replaces a broken one", function()
        local own = C:Start()
        own.score = 300
        C.checked = nil
        assert.are.equal("paused", C:Game().state)
        assert.are.equal(300, C:Game().score)
        c.ns.char.crypt = { grid = {}, queue = {}, bag = {}, state = "playing" }
        assert.are.equal("ready", C:Game().state)
    end)

    it("keeps the best score, counting a game left unfinished", function()
        local own = C:Start()
        own.score, own.rows = 700, 5
        C:Fresh()
        assert.are.equal(700, (C:Best()))
        own = C:Game()
        own.score, own.rows, own.state = 200, 2, "over"
        assert.is_false(C:Finished(own))
        assert.is_false(C:Finished(own))
        assert.are.same({ s = 700, l = 5 }, C:Shared())
        assert.are.same({ played = 2, rows = 7, deepest = 5 }, C:Stats())
    end)

    it("drops forged scores from a report", function()
        local clean = c.ns.Roster._sanitize
        local function cf(t) return clean({ key = "Cat-Realm", updated = 5, cf = t }).cf end
        assert.are.same({ s = 1000, l = 4 }, cf({ s = 1000, l = 4, x = "|cffff0000" }))
        assert.is_nil(cf({ s = 1100, l = 4 }))
        assert.is_nil(cf({ s = 150, l = 1 }))
        assert.is_nil(cf({ s = 100, l = 0 }))
        assert.is_nil(cf({ s = 300, l = 4 }))
        assert.is_nil(cf({ s = 0 / 0, l = 4 }))
        assert.is_nil(cf({ s = "1000", l = 4 }))
        assert.is_nil(cf("1000"))
        assert.are.equal(2500 + 5000, C.MostPoints(20))
    end)

    it("ranks best scores across the guild", function()
        local world = helpers.world()
        local ann = helpers.client({ name = "Ann", class = "MAGE", seed = 303 }, world)
        local bob = helpers.client({ name = "Bob", class = "ROGUE", seed = 404 }, world)
        world:Advance(60)
        for who, score in pairs({ [ann] = 400, [bob] = 900 }) do
            local run = who.ns.Crypt:Start()
            run.score, run.rows, run.state = score, 4, "over"
            assert.is_true(who.ns.Crypt:Finished(run))
        end
        world:Advance(C.SHARE_DELAY + 30)
        for _, who in ipairs({ ann, bob }) do
            local list = who.ns.Crypt:Board()
            assert.are.same({ "Bob-Realm", 900, "Ann-Realm", 400 }, { list[1].key, list[1].s, list[2].key, list[2].s })
            assert.are.same({}, who.errors)
        end
    end)
end)

describe("Cryptfall page", function()
    local world, c, C, P
    before_each(function()
        world = helpers.world()
        c = helpers.client({ name = "Ann", rankIndex = 4, skipUI = false, allowMissing = true }, world)
        C = c.ns.Crypt
        world:Advance(30)
        c.ns.char.setup = "done"
        c.ns.char.game = "crypt"
        c.ns.UI:Toggle("games")
        world:Advance(1)
        P = c.ns.UI.cryptPage
        P.keys.SetPropagateKeyboardInput = function(self, on) self.passed = on end
    end)

    local function click(b) b.scripts.OnClick(b, "LeftButton") end
    local function down(page, key) page.keys.scripts.OnKeyDown(page.keys, key) end
    local function up(page, key) page.keys.scripts.OnKeyUp(page.keys, key) end
    local function tick(page, dt) page.keys.scripts.OnUpdate(page.keys, dt) end

    it("listens to keys and time only while a game runs", function()
        assert.is_true(P.area:IsVisible())
        assert.is_false(P.keys:IsShown())
        assert.is_true(P.cover:IsShown())
        click(P.go)
        assert.is_true(P.keys:IsShown())
        assert.is_false(P.cover:IsShown())
        local g = C:Game()
        local x = g.x
        down(P, "LEFT")
        assert.are.equal(x - 1, g.x)
        assert.is_false(P.keys.passed)
        down(P, "LEFT")
        assert.are.equal(x - 1, g.x)
        tick(P, 0.24)
        assert.is_true(g.x < x - 1)
        up(P, "LEFT")
        down(P, "W")
        assert.is_true(P.keys.passed)
        down(P, "SPACE")
        local filled = 0
        for _, id in ipairs(g.grid) do if id ~= 0 then filled = filled + 1 end end
        assert.is_true(filled >= 3)
        down(P, "P")
        assert.are.equal("paused", g.state)
        assert.is_false(P.keys:IsShown())
        assert.are.equal("Resume", P.go:GetText())
        assert.are.same({}, c.errors)
    end)

    it("pauses when the window closes, when chat opens and in combat", function()
        click(P.go)
        c.ns.UI:Toggle()
        P.area:RunScript("OnHide")
        assert.are.equal("paused", C:Game().state)
        assert.is_false(P.keys:IsShown())
        c.ns.UI:Toggle("games")
        click(P.go)
        assert.are.equal("playing", C:Game().state)
        c.env.GetCurrentKeyBoardFocus = function() return {} end
        tick(P, 0.01)
        assert.are.equal("paused", C:Game().state)
        c.env.GetCurrentKeyBoardFocus = function() end
        click(P.go)
        c:Fire("PLAYER_REGEN_DISABLED")
        assert.are.equal("paused", C:Game().state)
        c.env.InCombatLockdown = function() return true end
        click(P.go)
        assert.are.equal("paused", C:Game().state)
        assert.is_truthy(P.note:GetText():find("Not during combat", 1, true))
        assert.are.same({}, c.errors)
    end)

    it("ends a game on the page and puts the score on the board", function()
        click(P.go)
        local g = C:Game()
        g.score, g.rows = 400, 4
        for _ = 1, 60 do
            if g.state == "playing" then
                down(P, "SPACE")
                up(P, "SPACE")
            end
        end
        assert.are.equal("over", g.state)
        assert.is_false(P.keys:IsShown())
        assert.are.equal("Game over", P.head:GetText())
        assert.are.equal("400", P.lbList.rows[1].cells[4]:GetText())
        click(P.go)
        assert.are.equal("playing", C:Game().state)
        assert.are.equal(0, C:Game().score)
        assert.are.same({}, c.errors)
    end)

    it("moves the same game into a small pop out", function()
        click(P.go)
        local g = C:Game()
        c.env.SlashCmdList.GHOSTCRYPT("")
        local win = c.env.GHOSTCryptFrame
        assert.is_true(win:IsVisible())
        local W = win.page
        W.keys.SetPropagateKeyboardInput = function() end
        assert.is_true(win:GetWidth() <= 340)
        assert.is_false(W.side:IsShown())
        click(W.go)
        assert.are.equal(g, C:Game())
        assert.is_true(W.keys:IsShown())
        assert.is_false(P.keys:IsShown())
        assert.is_true(P.cover:IsShown())
        click(W.boardBtn)
        assert.is_true(W.side:IsShown())
        c.env.SlashCmdList.GHOSTCRYPT("")
        W.area:RunScript("OnHide")
        assert.are.equal("paused", g.state)
        assert.are.same({}, c.errors)
    end)

    it("leaves the Games list when officers turn it off", function()
        local off = helpers.client({ name = "Off", rankIndex = 1, officer = true }, world)
        world:Advance(30)
        assert.is_true(off.ns.Ledger:Add("games.set", { crypt = 0 }))
        world:Advance(30)
        assert.is_false(c.ns.Ledger:GameOn("crypt"))
        assert.is_false(P.area:IsVisible())
        assert.are.same({}, c.errors)
    end)
end)
