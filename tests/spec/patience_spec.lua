local helpers = require("helpers")

describe("Solitaire and FreeCell rules", function()
    local PT
    before_each(function() PT = helpers.client({ login = false }):Load().ns.Patience end)

    local function empty(mode)
        local g = PT.New(mode)
        for _, p in ipairs(PT.Piles(mode)) do g.piles[p] = {} end
        g.down = {}
        g.state = "playing"
        return g
    end

    local function snapshot(g)
        local out = {}
        for _, p in ipairs(PT.Piles(g.mode)) do
            out[#out + 1] = p .. "=" .. table.concat(g.piles[p]) .. "/" .. (g.down[p] or 0)
        end
        return table.concat(out, " ")
    end

    it("deals Klondike with one to seven cards a column and 24 in the stock", function()
        local g = PT.New("k1")
        for col = 1, 7 do
            assert.are.equal(col, #g.piles["t" .. col])
            assert.are.equal(col - 1, g.down["t" .. col])
        end
        assert.are.equal(24, #g.piles.s)
    end)

    it("deals the classic numbered FreeCell hands", function()
        local g = PT.New("fc", 1)
        local top = {}
        for col = 1, 8 do top[col] = g.piles["t" .. col][1] end
        assert.are.same({ "Jd", "2d", "9h", "Jc", "5d", "7h", "7c", "5h" }, top)
        assert.are.equal(7, #g.piles.t4)
        assert.are.equal(6, #g.piles.t5)
    end)

    it("never deals the FreeCell hand that cannot be solved", function()
        local picks = { 11982, 5 }
        local g = PT.New("fc", nil, function() return table.remove(picks, 1) end)
        assert.are.equal(5, g.deal)
    end)

    it("builds columns down in alternating colours, with only a King on an empty one", function()
        local g = empty("k1")
        g.piles.t1, g.piles.t2, g.piles.t3 = { "9s" }, { "Th" }, { "8s" }
        assert.is_true(PT.CanDrop(g, "t1", 1, "t2"))
        assert.is_false(PT.CanDrop(g, "t3", 1, "t1"))
        assert.is_false(PT.CanDrop(g, "t1", 1, "t4"))
        g.piles.t5 = { "Kd", "Qs" }
        assert.is_true(PT.CanDrop(g, "t5", 1, "t4"))
        assert.is_false(PT.CanDrop(g, "t5", 2, "t4"))
    end)

    it("builds the foundations up by suit from the Ace", function()
        local g = empty("k1")
        g.piles.w = { "2h", "Ah" }
        assert.is_false(PT.CanDrop(g, "w", 1, "f1"))
        assert.is_true(PT.Move(g, "w", 2, "f1"))
        assert.are.equal("f1", PT.HomeFor(g, "w", 1))
        g.piles.t1 = { "2s" }
        assert.is_nil(PT.HomeFor(g, "t1", 1))
    end)

    it("turns a face-down card over and undoes the whole move", function()
        local g = empty("k1")
        g.piles.t1, g.down.t1 = { "3c", "9s" }, 1
        g.piles.t2 = { "Th" }
        assert.is_false(PT.Movable(g, "t1", 1))
        local before = snapshot(g)
        assert.is_true(PT.Move(g, "t1", 2, "t2"))
        assert.are.equal(0, g.down.t1)
        assert.is_true(PT.Undo(g))
        assert.are.equal(before, snapshot(g))
        assert.is_false(PT.Undo(g))
    end)

    it("draws one or three and turns the waste back in the same order", function()
        for mode, draws in pairs({ k1 = 24, k3 = 8 }) do
            local g = PT.New(mode)
            local before = snapshot(g)
            for _ = 1, draws do assert.is_true(PT.Draw(g)) end
            assert.are.equal(0, #g.piles.s)
            assert.is_true(PT.Draw(g))
            assert.are.equal(before, snapshot(g))
            for _ = 1, draws + 1 do assert.is_true(PT.Undo(g)) end
            assert.are.equal(before, snapshot(g))
        end
    end)

    it("limits a FreeCell run by the free cells and empty columns", function()
        local g = empty("fc")
        for i = 1, 8 do g.piles["t" .. i] = { "Kc" } end
        assert.are.equal(5, PT.Reach(g, "t1"))
        g.piles.c1, g.piles.c2, g.piles.c3, g.piles.c4 = { "As" }, { "2s" }, { "3s" }, { "4s" }
        assert.are.equal(1, PT.Reach(g, "t1"))
        g.piles.t1, g.piles.t2 = { "9s", "8h" }, { "Td" }
        assert.is_false(PT.CanDrop(g, "t1", 1, "t2"))
        g.piles.t3 = {}
        assert.is_true(PT.CanDrop(g, "t1", 1, "t2"))
        assert.is_false(PT.CanDrop(g, "t1", 1, "t3"))
    end)

    it("keeps all 52 cards through thousands of random moves and undoes", function()
        math.randomseed(11)
        for _, mode in ipairs(PT.ORDER) do
            local g = PT.New(mode)
            g.state = "playing"
            local start = snapshot(g)
            for _ = 1, 400 do
                local piles = PT.Piles(mode)
                local from, to = piles[math.random(#piles)], piles[math.random(#piles)]
                if math.random(4) == 1 then PT.Draw(g) end
                PT.Move(g, from, math.max(1, #g.piles[from] - math.random(0, 2)), to)
            end
            local n = 0
            for _, p in ipairs(PT.Piles(mode)) do n = n + #g.piles[p] end
            assert.are.equal(52, n)
            while PT.Undo(g) do n = n + 1 end
            assert.are.equal(start, snapshot(g))
        end
    end)

    it("knows when the rest plays itself and when FreeCell has no move left", function()
        local g = empty("k1")
        local pack = PT.Pack()
        for i = #pack, 1, -1 do table.insert(g.piles["t" .. (i % 7 + 1)], pack[i]) end
        assert.is_true(PT.CanFinish(g))
        while PT.Home(g) do assert.is_true(g.moves <= 52) end
        assert.are.equal("won", g.state)
        g = empty("fc")
        for i = 1, 8 do g.piles["t" .. i] = { "Kc" } end
        assert.is_false(PT.Stuck(g))
        for i = 1, 4 do g.piles["c" .. i] = { "Ks" } end
        assert.is_true(PT.Stuck(g))
    end)
end)

local function finish(c, mode, seconds)
    local PT = c.ns.Patience
    local g = PT:Deal(mode)
    for _, p in ipairs(PT.Piles(mode)) do g.piles[p], g.down[p] = {}, 0 end
    for i, code in ipairs(PT.Pack()) do table.insert(g.piles["f" .. ((i - 1) % 4 + 1)], code) end
    g.piles.t1 = { table.remove(g.piles.f1) }
    g.state, g.t = "playing", seconds
    assert.is_true(PT:Play(mode, "Home"))
    assert.are.equal("won", g.state)
end

describe("Solitaire and FreeCell standings", function()
    it("ranks best times from the member report", function()
        local world = helpers.world()
        local ann = helpers.client({ name = "Ann", class = "MAGE", seed = 303 }, world)
        local bob = helpers.client({ name = "Bob", class = "ROGUE", seed = 404 }, world)
        world:Advance(60)
        finish(ann, "k1", 200)
        finish(ann, "k1", 300)
        finish(bob, "k1", 95.5)
        finish(bob, "fc", 400)
        world:Advance(ann.ns.Patience.SHARE_DELAY + 30)
        local list = ann.ns.Patience:Board("k1")
        assert.are.equal(2, #list)
        assert.are.same({ "Bob-Realm", 955, 1 }, { list[1].key, list[1].t, list[1].place })
        assert.are.same({ "Ann-Realm", 2000, 2 }, { list[2].key, list[2].t, list[2].w })
        assert.are.equal(4000, ann.ns.Patience:Board("fc")[1].t)
        assert.are.same({}, ann.ns.Patience:Board("k3"))
        assert.are.same({}, ann.errors)
        assert.are.same({}, bob.errors)
    end)

    it("drops impossible times and win counts from a report", function()
        local c = helpers.client({ name = "Ann" })
        local clean = c.ns.Roster._sanitize({ key = "Cat-Realm", updated = 5, pt = { k1 = { t = 3, w = 1 },
            k3 = { t = 900, w = 2, x = "y" }, fc = { t = 900, w = -1 }, zz = { t = 900, w = 1 } } })
        assert.are.same({ k3 = { t = 900, w = 2 } }, clean.pt)
        assert.is_nil(c.ns.Roster._sanitize({ key = "Cat-Realm", updated = 5, pt = "fast" }).pt)
    end)

    it("replaces a damaged saved game with a new deal", function()
        local c = helpers.client({ name = "Ann" })
        local g = c.ns.Patience:Game("k1")
        assert.are.equal(g, c.ns.Patience:Game("k1"))
        table.remove(g.piles.s)
        c.ns.Patience.sound = nil
        assert.are_not.equal(g, c.ns.Patience:Game("k1"))
    end)
end)

describe("Solitaire and FreeCell pages", function()
    local function page(game)
        local world = helpers.world()
        local c = helpers.client({ name = "Ann", rankIndex = 4, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        c.ns.char.setup = "done"
        c.ns.char.game = game
        c.ns.UI:Toggle("games")
        world:Advance(1)
        return c, world, c.ns.UI.patiencePages[game]
    end

    local function click(card, button)
        card.scripts.OnMouseUp(card, button or "LeftButton")
    end

    it("plays Solitaire with clicks, undo and restart", function()
        local c, world, P = page("solitaire")
        assert.is_true(P.area:IsVisible())
        local g = P.game
        click(P.cards[g.piles.s[24]])
        assert.are.equal(1, #g.piles.w)
        assert.are.equal("playing", g.state)
        world:Advance(5)
        assert.is_true(g.t > 3)
        P.undoBtn.scripts.OnClick(P.undoBtn)
        assert.are.equal(0, #g.piles.w)
        click(P.cards[g.piles.s[24]])
        local t = g.t
        P.againBtn.scripts.OnClick(P.againBtn)
        assert.are.equal(24, #g.piles.s)
        assert.is_true(g.t >= t)
        P:SetMode("k3")
        click(P.cards[P.game.piles.s[24]])
        assert.are.equal(3, #P.game.piles.w)
        assert.are.equal(g, c.ns.Patience:Game("k1"))
        assert.are.same({}, c.errors)
    end)

    it("plays a card on a double-click only and counts every double-click", function()
        local c, world, P = page("solitaire")
        local g = P.game
        for _, p in ipairs(c.ns.Patience.Piles("k1")) do g.piles[p], g.down[p] = {}, 0 end
        g.piles.s = { "2c" }
        g.piles.t1, g.piles.t2, g.piles.t3 = { "9s", "8h" }, { "9c" }, { "4d" }
        g.state = "playing"
        c.ns.Patience:Changed("k1")
        click(P.cards["8h"])
        world:Advance(1)
        click(P.cards["8h"])
        assert.are.equal(0, g.moves)
        click(P.cards["4d"])
        click(P.cards["8h"])
        assert.are.same({ 0, 1 }, { g.moves, #g.piles.t2 })
        click(P.cards["8h"])
        assert.are.same({ 1, 2 }, { g.moves, #g.piles.t2 })
        click(P.cards["8h"])
        assert.are.equal(1, g.moves)
        world:Advance(1)
        click(P.cards["4d"])
        click(P.cards["4d"])
        assert.are.same({ 2, 1 }, { g.moves, #g.piles.t3 })
        assert.are.equal("Moves", P.count:GetText():match("Moves"))
        assert.is_truthy(P.count:GetText():find("2$"))
        assert.are.same({}, c.errors)
    end)

    it("keeps the rank and suit inside the visible strip of a stacked card", function()
        local c, _, P = page("freecell")
        local card = P.cards[P.game.piles.t1[1]]
        local rankY, suitY, size
        card.rank.SetPoint = function(_, _, _, _, _, y) rankY = -y end
        card.suit.SetPoint = function(_, _, _, _, _, y) suitY = -y end
        card.suit.SetSize = function(_, w) size = w end
        card:Beside(true)
        card:Beside(false)
        assert.is_true(suitY + size / 2 <= 31)
        assert.is_true(suitY - size / 2 >= rankY + 9)
        assert.are.equal("GHOSTFontCard19", c.ns.UI.CardFont(19))
        assert.are.same({}, c.errors)
    end)

    it("moves the suit beside the rank only in a crowded column", function()
        local c, _, P = page("freecell")
        local g = P.game
        assert.is_false(P.cards[g.piles.t1[1]].beside)
        assert.is_false(P.cards[g.piles.t1[1]].big:IsShown())
        local below, top = g.piles.t1[#g.piles.t1 - 1], g.piles.t1[#g.piles.t1]
        assert.is_true(P.cards[top].big:IsShown())
        P.Cursor = function() return 0, 0 end
        P:Lift("t1", #g.piles.t1)
        assert.is_true(P.cards[below].big:IsShown())
        P.drag = nil
        P:Paint()
        assert.is_false(P.cards[below].big:IsShown())
        for _ = 1, 5 do table.insert(g.piles.t1, table.remove(g.piles.t2)) end
        c.ns.Patience:Changed("fc")
        assert.is_true(P.cards[g.piles.t1[1]].beside)
        assert.is_false(P.cards[g.piles.t2[1]].beside)
        assert.are.same({}, c.errors)
    end)

    it("shows a rank, its suit and one large figure on each card", function()
        local c, _, P = page("freecell")
        local ten, king = P:Card("Th"), P:Card("Ks")
        ten:Set("Th")
        king:Set("Ks")
        assert.are.equal("10", ten.rank:GetText())
        assert.is_truthy(ten.suit:GetTexture():find("HeartM", 1, true))
        assert.is_truthy(ten.big:GetTexture():find("Heart$"))
        assert.is_truthy(king.big:GetTexture():find("KingSpade$"))
        for _, r in ipairs({ "A", "J", "Q", "K" }) do
            for _, s in ipairs({ "s", "h", "d", "c" }) do
                local card = P:Card(r .. s)
                card:Set(r .. s)
                local file = card.big:GetTexture():match("Media\\Cards\\(%a+)$")
                local art = io.open("addon/GHOST/Media/Cards/" .. file .. ".tga", "rb")
                assert.is_truthy(art, file)
                art:close()
            end
        end
        king:Set("back")
        assert.is_false(king.rank:IsShown())
        assert.is_false(king.big:IsShown())
        king:Set("Ks")
        king:Covered(false)
        assert.is_true(king.big:IsShown())
        king:Covered(true)
        assert.is_false(king.big:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("finishes a sorted game by itself and shows the best time", function()
        local c, world, P = page("solitaire")
        local PT = c.ns.Patience
        local g = P.game
        for _, p in ipairs(PT.Piles("k1")) do g.piles[p], g.down[p] = {}, 0 end
        local pack = PT.Pack()
        for i = #pack, 1, -1 do table.insert(g.piles["t" .. (i % 7 + 1)], pack[i]) end
        g.state, g.t = "playing", 100
        PT:Changed("k1")
        world:Advance(10)
        assert.are.equal("won", g.state)
        assert.is_truthy(P.board.bar.right:GetText():find("New best", 1, true))
        assert.are.equal(1, #PT:Board("k1"))
        P.newBtn.scripts.OnClick(P.newBtn)
        assert.are.equal("ready", P.game.state)
        assert.are.same({}, c.errors)
    end)

    it("shares one FreeCell game between the page and the pop out", function()
        local c = page("freecell")
        c.ns.UI:ToggleFreeCell(true)
        local win = c.env.GHOSTFreeCellFrame
        assert.is_true(win:IsVisible())
        assert.are.equal(c.ns.UI.patiencePages.freecell.game, win.page.game)
        local narrow = win:GetWidth()
        assert.is_true(narrow < 500)
        win.page.boardBtn.scripts.OnClick(win.page.boardBtn)
        assert.is_true(win:GetWidth() > narrow + 200)
        c.env.SlashCmdList.GHOSTFREECELL("")
        assert.is_false(win:IsShown())
        c.env.SlashCmdList.GHOSTSOLITAIRE("")
        assert.is_true(c.env.GHOSTSolitaireFrame:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("moves a dragged run to the column it is dropped on", function()
        local c, _, P = page("freecell")
        local g = P.game
        for i = 1, 8 do g.piles["t" .. i] = {} end
        g.piles.t1, g.piles.t2, g.piles.t3 = { "9s", "8h" }, { "Td" }, { "Tc" }
        P:Paint()
        P.drag = { pile = "t1", i = 1, cards = {}, dx = 0, dy = 0 }
        P.Follow = function(self) self.drag.x, self.drag.y = self.at.t2.x + 6, self.at.t2.y + 20 end
        P:Drop()
        assert.are.same({ "Td", "9s", "8h" }, g.piles.t2)
        P.drag = { pile = "t2", i = 2, cards = {}, dx = 0, dy = 0 }
        P.Follow = function(self) self.drag.x, self.drag.y = self.at.t3.x, self.at.t3.y end
        P:Drop()
        assert.are.same({ "Tc" }, g.piles.t3)
        assert.are.same({}, c.errors)
    end)
end)
