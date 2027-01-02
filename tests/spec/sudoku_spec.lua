local helpers = require("helpers")

local function answers(S, puzzle, most)
    local v, found = {}, 0
    for i = 1, 81 do
        local b = puzzle:byte(i)
        v[i] = b < 96 and b - 48 or 0
    end
    local function step()
        local at, open
        for i = 1, 81 do
            if v[i] == 0 then
                local seen, list = {}, {}
                for _, j in ipairs(S.Peers(i)) do seen[v[j]] = true end
                for d = 1, 9 do if not seen[d] then list[#list + 1] = d end end
                if not open or #list < #open then at, open = i, list end
                if #list < 2 then break end
            end
        end
        if not at then
            found = found + 1
            return
        end
        for _, d in ipairs(open) do
            v[at] = d
            step()
            if found >= most then break end
        end
        v[at] = 0
    end
    step()
    return found
end

local function legal(S, g)
    for i = 1, 81 do
        for _, j in ipairs(S.Peers(i)) do
            if S.Answer(g, i) == S.Answer(g, j) then return false end
        end
    end
    return true
end

local function blanks(S, g)
    local out = {}
    for i = 1, 81 do if not S.Value(g, i) then out[#out + 1] = i end end
    return out
end

local function solve(S, level)
    local g, result = S:Game(level), nil
    for _, i in ipairs(blanks(S, g)) do result = S:Play(level, "Place", i, S.Answer(g, i)) end
    return result
end

describe("Sudoku puzzles", function()
    local c, S
    before_each(function()
        c = helpers.client({ name = "Ann" })
        S = c.ns.Sudoku
    end)

    it("have exactly one answer, and harder levels show fewer numbers", function()
        local given = {}
        for _, level in ipairs(S.ORDER) do
            local list, seen, n = c.ns.SudokuList[level], {}, 0
            assert.is_true(#list >= 80)
            for _, p in ipairs(list) do
                assert.is_nil(seen[p])
                seen[p] = true
                assert.are.equal(81, #p)
                assert.is_true(legal(S, { p = p }))
                assert.are.equal(1, answers(S, p, 2))
                n = n + select(2, p:gsub("%d", ""))
            end
            given[level] = n / #list
        end
        assert.is_true(given.e > given.m and given.m > given.h)
    end)

    it("are reshuffled into new ones that still have one answer", function()
        local source, seen = c.ns.SudokuList.h[1], {}
        for _ = 1, 30 do
            local p = S.Mix(source, c.env.math.random)
            assert.is_nil(seen[p])
            seen[p] = true
            assert.is_true(legal(S, { p = p }))
            assert.are.equal(1, answers(S, p, 2))
            assert.are.equal(select(2, source:gsub("%d", "")), select(2, p:gsub("%d", "")))
        end
    end)
end)

describe("Sudoku rules", function()
    local c, S, g, open
    before_each(function()
        c = helpers.client({ name = "Ann" })
        S = c.ns.Sudoku
        S:Deal("e")
        g = S:Game("e")
        open = blanks(S, g)
    end)

    it("allow three undos per puzzle, however a number is taken back", function()
        local a, b = open[1], open[2]
        local d = S.Answer(g, a)
        local other = d % 9 + 1
        assert.is_true(S:Play("e", "Place", a, d))
        assert.is_true(S:Play("e", "Place", a, other))
        assert.are.equal(2, g.undos)
        assert.is_true(S:Play("e", "Clear", a))
        assert.are.equal(1, g.undos)
        S:Play("e", "Place", a, d)
        S:Play("e", "Place", b, S.Answer(g, b))
        assert.are.equal(b, select(2, S:Play("e", "Undo")))
        assert.are.equal(0, g.undos)
        for _, try in ipairs({ { "Undo" }, { "Clear", a }, { "Place", a, other } }) do
            local ok, why = S:Play("e", unpack(try))
            assert.is_false(ok)
            assert.are.equal("undos", why)
        end
        assert.are.equal(d, g.put[a])
        assert.is_true(S:Play("e", "Restart"))
        assert.is_nil(g.put[a])
        assert.are.equal(0, g.undos)
        S:Deal("e")
        assert.are.equal(3, S:Game("e").undos)
    end)

    it("leave the printed numbers alone and spend nothing on a repeat", function()
        for i = 1, 81 do
            if S.Given(g, i) then
                assert.is_false(S:Play("e", "Place", i, 1))
                assert.is_false(S:Play("e", "Clear", i))
                assert.is_false(S:Play("e", "Note", i, 1))
            end
        end
        assert.is_false(S:Play("e", "Undo"))
        S:Play("e", "Place", open[1], 4)
        assert.is_false(S:Play("e", "Place", open[1], 4))
        assert.are.equal(3, g.undos)
    end)

    it("keep notes free, hide used ones and bring them back after an undo", function()
        local i = open[1]
        local d = S.Answer(g, i)
        assert.is_true(S:Play("e", "Note", i, d))
        assert.is_true(S.HasNote(g, i, d))
        local near
        for _, j in ipairs(S.Peers(i)) do if not S.Value(g, j) then near = j end end
        S:Play("e", "Place", near, d)
        assert.is_false(S.HasNote(g, i, d))
        assert.are.equal("seen", select(2, S:Play("e", "Note", i, d)))
        S:Play("e", "Undo")
        assert.is_true(S.HasNote(g, i, d))
        assert.are.equal(2, g.undos)
        assert.is_true(S:Play("e", "Clear", i))
        assert.is_false(S.HasNote(g, i, d))
        assert.are.equal(2, g.undos)
    end)

    it("mark repeats and only count the right grid as solved", function()
        local last = open[#open]
        for n = 1, #open - 1 do S:Play("e", "Place", open[n], S.Answer(g, open[n])) end
        S:Play("e", "Place", last, S.Answer(g, last) % 9 + 1)
        assert.is_true(S.Clash(g, last))
        assert.are.equal(0, S.Empty(g))
        assert.are.equal("playing", g.state)
        S:Play("e", "Place", last, S.Answer(g, last))
        assert.are.equal("won", g.state)
        assert.is_false(S:Play("e", "Undo"))
    end)
end)

describe("Sudoku standings", function()
    it("start the clock with the puzzle and stop it while the game is closed", function()
        local S = helpers.client({ name = "Ann" }).ns.Sudoku
        S:Tick("m", 10)
        S:Tick("m", 11)
        assert.are.equal(0, S:Game("m").t)
        assert.is_true(S:Start("m"))
        assert.is_false(S:Start("m"))
        S:Tick("m", 12)
        S:Tick("m", 500)
        assert.are.equal(2, S:Game("m").t)
    end)

    it("keep the best time and every win", function()
        local S = helpers.client({ name = "Ann" }).ns.Sudoku
        for n, t in ipairs({ 400, 300, 350, 5 }) do
            S:Deal("e").t = t
            assert.is_true(solve(S, "e"))
            local best, won, played = S:Record("e")
            assert.are.same({ n == 1 and 4000 or 3000, n, n }, { best, won, played })
        end
        assert.are.same({ e = { t = 3000, w = 4 } }, S:Shared())
    end)

    it("drop forged results from a report", function()
        local clean = helpers.client({ name = "Ann" }).ns.Roster._sanitize
        local function su(t) return clean({ key = "Cat-Realm", updated = 5, su = t }).su end
        assert.are.same({ e = { t = 3000, w = 2 } }, su({ e = { t = 3000, w = 2, x = "|c" }, z = { t = 3000, w = 2 } }))
        for _, bad in ipairs({ { t = 299, w = 1 }, { t = 3000.5, w = 1 }, { t = 3000, w = 0 }, { t = "3000", w = 1 },
            { t = 1e9, w = 1 }, { t = 3000, w = 1e9 }, 5 }) do
            assert.is_nil(su({ e = bad }))
        end
        assert.is_nil(su("fast"))
    end)

    it("reach the guild and rank by time", function()
        local world = helpers.world()
        local ann = helpers.client({ name = "Ann", class = "MAGE", seed = 303 }, world)
        local bob = helpers.client({ name = "Bob", class = "ROGUE", seed = 404 }, world)
        world:Advance(60)
        ann.ns.Sudoku:Deal("h").t = 900
        solve(ann.ns.Sudoku, "h")
        bob.ns.Sudoku:Deal("h").t = 700
        solve(bob.ns.Sudoku, "h")
        world:Advance(ann.ns.Sudoku.SHARE_DELAY + 30)
        for _, c in ipairs({ ann, bob }) do
            local list = c.ns.Sudoku:Board("h")
            assert.are.same({ "Bob-Realm", 7000, "Ann-Realm", 9000 },
                { list[1].key, list[1].t, list[2].key, list[2].t })
            assert.are.same({}, c.ns.Sudoku:Board("e"))
            assert.are.same({}, c.errors)
        end
    end)

    it("keep an unfinished puzzle over a reload and replace a broken one", function()
        local world = helpers.world()
        local c = helpers.client({ name = "Ann" }, world)
        local S = c.ns.Sudoku
        local g = S:Deal("m")
        local i = blanks(S, g)[1]
        S:Play("m", "Place", i, 5)
        local p = g.p
        c:Reload()
        g = c.ns.Sudoku:Game("m")
        assert.are.same({ p, 5, "playing" }, { g.p, g.put[i], g.state })
        c.ns.char.sudoku.m = { level = "m", p = "junk", state = "playing" }
        assert.are.equal("ready", c.ns.Sudoku:Game("m").state)
        c.ns.char.sudoku.m.undos = 99
        c.ns.Sudoku.known = nil
        assert.are.equal(3, c.ns.Sudoku:Game("m").undos)
    end)
end)

describe("Sudoku page", function()
    local world, c, S, P
    local function click(b, button) b.scripts.OnClick(b, button or "LeftButton") end
    local function typed(text)
        P.input:SetText(text)
        P.input.scripts.OnTextChanged(P.input)
    end
    before_each(function()
        world = helpers.world()
        c = helpers.client({ name = "Ann", rankIndex = 4, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        c.ns.char.setup = "done"
        c.ns.char.game = "sudoku"
        S = c.ns.Sudoku
        c.ns.UI:Toggle("games")
        world:Advance(1)
        P = c.ns.UI.sudokuPage
    end)

    it("hides the numbers until Start, then types into the picked square", function()
        assert.is_true(P.area:IsVisible())
        assert.is_true(P.cover:IsShown())
        for i = 1, 81 do assert.are.equal("", P.cells[i].text:GetText()) end
        click(P.start)
        assert.is_false(P.cover:IsShown())
        local g = S:Game("e")
        local i = blanks(S, g)[1]
        assert.are.equal(i, P.pick)
        local d = S.Answer(g, i)
        typed(" n")
        typed(" " .. d)
        assert.is_true(S.HasNote(g, i, d))
        assert.is_true(P.cells[i].marks[d]:IsShown())
        typed(" N")
        typed(" " .. d)
        assert.are.equal(tostring(d), P.cells[i].text:GetText())
        assert.are.equal("same", P.cells[i].look)
        P.input.scripts.OnArrowPressed(P.input, "DOWN")
        assert.are.equal(i + 9 > 81 and i - 72 or i + 9, P.pick)
        click(P.undoBtn)
        assert.are.equal(i, P.pick)
        assert.are.equal("Undo (2 left)", P.undoBtn:GetText())
        click(P.keys[d])
        typed("")
        typed(" " .. d)
        typed("0")
        typed(" " .. d)
        typed("")
        assert.is_truthy(P.note:GetText():find("No undos left", 1, true))
        assert.are.equal(d, g.put[i])
        assert.is_false(P.undoBtn:IsEnabled())
        assert.are.same({}, c.errors)
    end)

    it("shows a wrong number in red even when nothing repeats", function()
        click(P.start)
        local g = S:Game("e")
        local i, d
        for _, j in ipairs(blanks(S, g)) do
            for n = 1, 9 do
                if not d and n ~= S.Answer(g, j) and not S.Seen(g, j, n) then i, d = j, n end
            end
        end
        local shade
        P.cells[i].text.SetTextColor = function(_, ...) shade = { ... } end
        local bad = c.ns.UI.SUDOKU_PAINT.bad
        S:Play("e", "Place", i, d)
        assert.is_false(S.Clash(g, i))
        assert.are.equal("wrong", P.cells[i].look)
        assert.are.same({ bad[1], bad[2], bad[3] }, shade)
        S:Play("e", "Place", i, S.Answer(g, i))
        assert.is_false(S.Wrong(g, i))
        assert.are_not.equal("wrong", P.cells[i].look)
        assert.is_true(shade[3] > shade[1])
        assert.are.same({}, c.errors)
    end)

    it("shows the solved time and asks before dropping an unfinished puzzle", function()
        click(P.start)
        S:Game("e").t = 372
        solve(S, "e")
        assert.is_truthy(P.note:GetText():find("New best, 6:12", 1, true))
        assert.are.equal(1, #P.lbList.rows)
        click(P.newBtn)
        local g = S:Game("e")
        assert.are.equal("playing", g.state)
        S:Play("e", "Place", blanks(S, g)[1], 3)
        click(P.newBtn)
        assert.are.equal(g, S:Game("e"))
        click(c.env.GHOSTDialog.yes)
        assert.are_not.equal(g, S:Game("e"))
        assert.are.same({}, c.errors)
    end)

    it("shares one puzzle with a small pop out that remembers the level", function()
        click(P.seg.buttons[3])
        assert.are.equal("Sudoku Hard", P.board.bar.title:GetText())
        c.ns.UI:ToggleSudoku(true)
        local win = c.env.GHOSTSudokuFrame
        assert.is_true(win:IsVisible())
        assert.are.equal("h", win.page.level)
        assert.are.equal(P.game, win.page.game)
        local narrow = win:GetWidth()
        assert.is_true(narrow < 360)
        click(win.page.boardBtn)
        assert.is_true(win:GetWidth() > narrow + 200)
        c.env.SlashCmdList.GHOSTSUDOKU("")
        assert.is_false(win:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("leaves the Games list when officers turn it off", function()
        local off = helpers.client({ name = "Off", rankIndex = 1, officer = true }, world)
        world:Advance(30)
        assert.is_true(off.ns.Ledger:Add("games.set", { sudoku = 0 }))
        world:Advance(30)
        assert.is_false(c.ns.Ledger:GameOn("sudoku"))
        assert.is_true(c.ns.Ledger:GameOn("words"))
        assert.is_false(P.area:IsShown())
    end)
end)
