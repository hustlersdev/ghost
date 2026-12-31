local helpers = require("helpers")

local WINDOWS = {
    { "ToggleDeathroll", "GHOSTDeathrollFrame", "deathroll" },
    { "TogglePoker", "GHOSTPokerFrame", "poker" },
    { "ToggleMines", "GHOSTMinesFrame", "mines" },
    { "ToggleSolitaire", "GHOSTSolitaireFrame", "solitaire" },
    { "ToggleFreeCell", "GHOSTFreeCellFrame", "freecell" },
    { "ToggleWords", "GHOSTWordFrame", "words" },
    { "ToggleCrypt", "GHOSTCryptFrame", "crypt" },
    { "TogglePinball", "GHOSTPinballFrame", "pinball" },
    { "ToggleSudoku", "GHOSTSudokuFrame", "sudoku" },
}

local function client()
    local world = helpers.world()
    local c = helpers.client({ name = "Ann", rankIndex = 4, skipUI = false, allowMissing = true }, world)
    world:Advance(30)
    c.ns.char.setup = "done"
    return c, world
end

local function click(f, button) f.scripts.OnClick(f, button or "LeftButton") end

local function escape(c)
    local found = false
    for _, name in ipairs(c.env.UISpecialFrames) do
        local f = c.env[name]
        if f and f:IsShown() then
            f:Hide()
            found = true
        end
    end
    return found
end

local function mouse(c, over)
    for _, w in ipairs(WINDOWS) do
        local win = c.env[w[2]]
        if win then win.IsMouseOver = function() return win == over end end
    end
    c:Fire("GLOBAL_MOUSE_DOWN", "LeftButton")
end

describe("Escape on game pop-outs", function()
    it("deselects every game window and leaves it open", function()
        local c = client()
        local UI = c.ns.UI
        if UI.frame then UI.frame:Hide() end
        for _, w in ipairs(WINDOWS) do
            UI[w[1]](UI, true)
            local win = c.env[w[2]]
            assert.are.equal(win, UI.GameParts.Selected())
            assert.is_true(escape(c))
            assert.is_true(win:IsShown())
            assert.is_nil(UI.GameParts.Selected())
            assert.is_false(escape(c))
            assert.is_true(win:IsShown())
        end
        assert.are.same({}, c.errors)
    end)

    it("selects on a click inside and deselects on a click outside or when the window closes", function()
        local c = client()
        local UI = c.ns.UI
        UI:ToggleMines(true)
        UI:ToggleSolitaire(true)
        local mines, solitaire = c.env.GHOSTMinesFrame, c.env.GHOSTSolitaireFrame
        assert.are.equal(solitaire, UI.GameParts.Selected())
        mouse(c, mines)
        assert.are.equal(mines, UI.GameParts.Selected())
        solitaire:Hide()
        assert.are.equal(mines, UI.GameParts.Selected())
        mouse(c, nil)
        assert.is_nil(UI.GameParts.Selected())
        assert.is_false(escape(c))
        mouse(c, mines)
        mines:Hide()
        assert.is_nil(UI.GameParts.Selected())
        assert.is_false(escape(c))
        assert.are.same({}, c.errors)
    end)

    it("stops typing and pauses a running game, but a click elsewhere does not pause it", function()
        local c = client()
        local UI = c.ns.UI
        UI:ToggleWords(true)
        local input = c.env.GHOSTWordFrame.page.input
        input.scripts.OnEscapePressed(input)
        assert.is_nil(UI.GameParts.Selected())
        assert.is_true(c.env.GHOSTWordFrame:IsShown())
        for _, w in ipairs({ { "ToggleCrypt", "GHOSTCryptFrame", "Play" },
            { "TogglePinball", "GHOSTPinballFrame", "Press" } }) do
            UI[w[1]](UI, true)
            local win = c.env[w[2]]
            local P = win.page
            local running = P.Driving or P.Running
            P[w[3]](P)
            mouse(c, nil)
            assert.is_true(running(P))
            mouse(c, win)
            escape(c)
            assert.is_false(running(P))
            assert.is_true(win:IsShown())
        end
        local pinball = c.env.GHOSTPinballFrame
        pinball.page:Press()
        mouse(c, pinball)
        pinball.page.keys.scripts.OnKeyDown(pinball.page.keys, "ESCAPE")
        assert.is_false(pinball.page:Running())
        assert.is_nil(UI.GameParts.Selected())
        assert.is_true(pinball:IsShown())
        assert.are.same({}, c.errors)
    end)
end)

describe("Game pop-out ghosts", function()
    it("shrinks every game window to a ghost and opens it again", function()
        local c = client()
        local UI = c.ns.UI
        for _, w in ipairs(WINDOWS) do
            UI[w[1]](UI, true)
            local win = c.env[w[2]]
            assert.is_true(win:IsShown())
            click(win.mini)
            assert.is_false(win:IsShown())
            assert.is_true(win.ghost:IsShown())
            assert.is_true(UI.GameParts.Minimized(w[3]))
            click(win.ghost)
            assert.is_true(win:IsShown())
            assert.is_false(win.ghost:IsShown())
            win:Hide()
            assert.is_false(win.ghost:IsShown())
        end
        assert.are.same({}, c.errors)
    end)

    it("hides the ghost when the window opens another way or on a right-click", function()
        local c = client()
        local UI = c.ns.UI
        UI:ToggleMines(true)
        local win = c.env.GHOSTMinesFrame
        click(win.mini)
        c.env.SlashCmdList.GHOSTMINES("")
        assert.is_true(win:IsShown())
        assert.is_false(win.ghost:IsShown())
        click(win.mini)
        click(win.ghost, "RightButton")
        assert.is_false(win:IsShown())
        assert.is_false(win.ghost:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("keeps ghosts apart and remembers a dragged one", function()
        local c = client()
        local UI = c.ns.UI
        UI:ToggleMines(true)
        UI:ToggleSudoku(true)
        local mines, sudoku = c.env.GHOSTMinesFrame, c.env.GHOSTSudokuFrame
        click(mines.mini)
        click(sudoku.mini)
        assert.is_true(math.abs(mines.ghost.x - sudoku.ghost.x) >= 48)
        local g = mines.ghost
        g.scripts.OnDragStart(g)
        g.GetPoint = function() return "TOPLEFT", nil, "TOPLEFT", 40, -60 end
        g.scripts.OnDragStop(g)
        assert.are.same({ "TOPLEFT", "TOPLEFT", 40, -60 }, c.ns.char.ghostPlace.mines)
        assert.are.same({}, c.errors)
    end)

    it("bounces on a waiting turn and keeps a minimized poker table seated", function()
        local c = client()
        local UI = c.ns.UI
        UI:TogglePoker(true)
        local win = c.env.GHOSTPokerFrame
        click(win.mini)
        assert.is_true(UI.PokerLooking())
        assert.is_falsy(win.ghost.scripts.OnUpdate)
        local turn = true
        UI.GameTurn = function(game) return game == "poker" and turn end
        c.ns:Fire("POKER_CHANGED")
        assert.is_true(win.ghost.turn)
        win.ghost.scripts.OnUpdate(win.ghost, 0.2)
        turn = false
        c.ns:Fire("POKER_CHANGED")
        assert.is_false(win.ghost.turn)
        assert.is_falsy(win.ghost.scripts.OnUpdate)
        click(win.ghost, "RightButton")
        assert.is_false(UI.PokerLooking())
        assert.are.same({}, c.errors)
    end)
end)
