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
