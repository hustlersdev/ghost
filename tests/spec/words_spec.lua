local helpers = require("helpers")

local function at(c, day, seconds)
    c.ns.Words.Clock = function() return day * 86400 + (seconds or 3600) end
end

local function wrong(W, day, n)
    local out, answer = {}, W.For(day)
    for i = 1, W.Count() do
        local word = W.Answer(i)
        if word ~= answer then out[#out + 1] = word end
        if #out == n then return out end
    end
end

describe("Daily Word", function()
    local c, W
    before_each(function()
        c = helpers.client({ name = "Ann" })
        W = c.ns.Words
        at(c, W.LAUNCH)
    end)

    it("holds a long clean list of five-letter words", function()
        assert.is_true(W.Count() > 2000)
        local seen = {}
        for i = 1, W.Count() do
            local word = W.Answer(i)
            assert.is_truthy(word:find("^%l%l%l%l%l$"))
            assert.is_nil(seen[word])
            seen[word] = true
        end
        assert.is_true(W.Known("crane"))
        assert.is_true(W.Known(W.Answer(1)))
        assert.is_true(W.Known(W.Answer(W.Count())))
        assert.is_false(W.Known("zzzzz"))
        assert.is_false(W.Known("ane c"))
        assert.is_false(W.Known("cat"))
    end)

    it("gives every client the same word for a day and no repeat in a round", function()
        local other = helpers.client({ name = "Bob", seed = 9 }).ns.Words
        local seen = {}
        for k = 0, W.Count() - 1 do
            local word = W.For(W.LAUNCH + k)
            assert.is_nil(seen[word])
            seen[word] = true
            if k % 97 == 0 then assert.are.equal(word, other.For(W.LAUNCH + k)) end
        end
        assert.are_not.equal(W.For(W.LAUNCH), W.For(W.LAUNCH + W.Count()))
    end)

    it("marks doubled letters only as often as the word has them", function()
        assert.are.same({ "miss", "miss", "miss", "hit", "hit" }, W.Score("geese", "those"))
        assert.are.same({ "miss", "near", "hit", "hit", "miss" }, W.Score("lolly", "hello"))
        assert.are.equal("hit", W.Keys({ "geese", "those" }, "those").e)
    end)

    it("refuses short, unknown and repeated guesses without using a try", function()
        local w = wrong(W, W.LAUNCH, 1)[1]
        assert.are.equal("short", select(2, W:Guess("cat")))
        assert.are.equal("unknown", select(2, W:Guess("zzzzz")))
        assert.are.equal("next", W:Guess(w:upper()))
        assert.are.equal("again", select(2, W:Guess(w)))
        assert.are.equal(1, #W:Today().tries)
    end)

    it("counts streaks over days and ends them on a miss or a skipped day", function()
        assert.are.equal("won", W:Guess(W.For(W.LAUNCH)))
        assert.are.equal("done", select(2, W:Guess("crane")))
        at(c, W.LAUNCH + 1)
        assert.are.equal("won", W:Guess(W.For(W.LAUNCH + 1)))
        assert.are.equal(2, W:Stats().streak)
        at(c, W.LAUNCH + 3)
        assert.are.equal(0, W:Stats().streak)
        W:Guess(W.For(W.LAUNCH + 3))
        assert.are.equal(1, W:Stats().streak)
        at(c, W.LAUNCH + 4)
        local result
        for _, w in ipairs(wrong(W, W.LAUNCH + 4, 6)) do result = W:Guess(w) end
        assert.are.equal("lost", result)
        assert.are.same({ played = 4, won = 3, streak = 0, best = 2 }, W:Stats())
    end)

    it("drops forged results from a report", function()
        local clean = c.ns.Roster._sanitize
        local function wd(t) return clean({ key = "Cat-Realm", updated = 5, wd = t }).wd end
        local L = W.LAUNCH
        assert.are.same({ d = L, n = 3, v = 1, w = 1, s = 1 }, wd({ d = L, n = 3, v = 1, w = 1, s = 1, word = "x" }))
        assert.is_nil(wd({ d = L, n = 3, v = 1, w = 90, s = 90 }))
        assert.is_nil(wd({ d = L + 9, n = 3, v = 1, w = 1, s = 1 }))
        assert.is_nil(wd({ d = L, n = 0, v = 1, w = 1, s = 1 }))
        assert.is_nil(wd({ d = L, n = 7, v = 1, w = 1, s = 1 }))
        assert.is_nil(wd("crane"))
    end)

    it("ranks today's tries and the streaks across the guild, never the word", function()
        local world = helpers.world()
        local ann = helpers.client({ name = "Ann", class = "MAGE", seed = 303 }, world)
        local bob = helpers.client({ name = "Bob", class = "ROGUE", seed = 404 }, world)
        world:Advance(60)
        at(ann, W.LAUNCH)
        at(bob, W.LAUNCH)
        local A, B = ann.ns.Words, bob.ns.Words
        A:Guess(wrong(A, A.LAUNCH, 1)[1])
        A:Guess(A.For(A.LAUNCH))
        B:Guess(B.For(B.LAUNCH))
        world:Advance(A.SHARE_DELAY + 30)
        local list = A:Board("today")
        assert.are.same({ "Bob-Realm", 1, "Ann-Realm", 2 }, { list[1].key, list[1].n, list[2].key, list[2].n })
        list = B:Board("all")
        assert.are.same({ 1, 1 }, { list[1].place, list[2].place })
        for _, r in pairs((ann.ns.Roster:Reports())) do
            for _, v in pairs(r.wd or {}) do assert.are.equal("number", type(v)) end
        end
        at(ann, W.LAUNCH + 1)
        assert.are.same({}, A:Board("today"))
        assert.are.same({}, ann.errors)
        assert.are.same({}, bob.errors)
    end)
end)

describe("Daily Word page", function()
    it("types with the letter keys, solves the word and pops out", function()
        local world = helpers.world()
        local c = helpers.client({ name = "Ann", rankIndex = 4, skipUI = false, allowMissing = true }, world)
        local W = c.ns.Words
        at(c, W.LAUNCH)
        world:Advance(30)
        c.ns.char.setup = "done"
        c.ns.char.game = "words"
        c.ns.UI:Toggle("games")
        world:Advance(1)
        local P = c.ns.UI.wordsPage
        assert.is_true(P.area:IsVisible())
        assert.are.equal("Word 1", P.board.bar.right:GetText())
        local function press(key) P.keys[key].scripts.OnClick(P.keys[key], "LeftButton") end
        local function enter(word)
            for letter in word:gmatch(".") do press(letter) end
            press("enter")
        end
        enter("zz")
        assert.is_truthy(P.note:GetText():find("Five letters needed", 1, true))
        press("back")
        press("back")
        enter(wrong(W, W.LAUNCH, 1)[1])
        assert.are.equal(1, #W:Today().tries)
        local painted, UI = {}, c.ns.UI
        local paint = UI.WordPaint
        UI.WordPaint = function(tex, key)
            painted[tex] = key
            return paint(tex, key)
        end
        P:Paint()
        UI.WordPaint = paint
        local gone = 0
        for _, k in pairs(P.keys) do
            assert.are.equal(k.mark == "miss" and "gone" or k.mark or "key", painted[k.fill])
            if k.mark == "miss" then gone = gone + 1 end
        end
        assert.is_true(gone > 0)
        P.input:ClearFocus()
        P:Paint()
        assert.is_truthy(P.note:GetText():find("Click an empty square to type", 1, true))
        enter(W.For(W.LAUNCH))
        assert.are.equal("hit", P.tiles[2][5].mark)
        assert.is_truthy(P.note:GetText():find("Solved", 1, true))
        assert.are.equal(1, #W:Board("today"))
        assert.is_false(P.try:IsShown())
        assert.is_false(P.board3:IsShown())
        P.more.scripts.OnClick(P.more, "LeftButton")
        assert.are.equal("Unranked", P.board.bar.right:GetText())
        assert.is_true(P.board3:IsShown())
        assert.is_false(P.more:IsShown())
        c.ns.UI:ToggleWords(true)
        assert.is_true(c.env.GHOSTWordFrame:IsVisible())
        assert.is_true(c.env.GHOSTWordFrame:GetWidth() < 340)
        c.env.SlashCmdList.GHOSTWORD("")
        assert.is_false(c.env.GHOSTWordFrame:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("removes clicked letters, fills the gap and offers Try? on a full word", function()
        local world = helpers.world()
        local c = helpers.client({ name = "Ann", rankIndex = 4, skipUI = false, allowMissing = true }, world)
        local W = c.ns.Words
        at(c, W.LAUNCH)
        world:Advance(30)
        c.ns.char.setup = "done"
        c.ns.UI:ToggleWords(true)
        local P = c.env.GHOSTWordFrame.page
        local input = P.input
        local function typed(text)
            input:SetText(text)
            input.scripts.OnTextChanged(input)
        end
        for letter in ("crone"):gmatch(".") do
            assert.is_false(P.try:IsShown())
            typed(" " .. letter)
        end
        assert.is_true(P.try:IsShown())
        P.tiles[1][3].scripts.OnClick(P.tiles[1][3], "RightButton")
        assert.are.equal("cr_ne", (P.slots[1] .. P.slots[2] .. (P.slots[3] or "_") .. P.slots[4] .. P.slots[5]))
        assert.is_false(P.try:IsShown())
        typed(" a")
        assert.are.equal("a", P.slots[3])
        typed("")
        assert.is_nil(P.slots[5])
        typed(" e")
        P.tiles[2][1].scripts.OnClick(P.tiles[2][1], "LeftButton")
        assert.are.equal("e", P.slots[5])
        P.try.scripts.OnClick(P.try, "LeftButton")
        assert.are.same({ "crane" }, W:Today().tries)
        assert.are.same({}, P.slots)
        world:Advance(3)
        assert.are.same({}, c.errors)
    end)

    it("plays Warcraft words without end and keeps them off the leaderboard", function()
        local world = helpers.world()
        local c = helpers.client({ name = "Ann", rankIndex = 4, skipUI = false, allowMissing = true }, world)
        local W = c.ns.Words
        at(c, W.LAUNCH)
        world:Advance(30)
        c.ns.char.setup = "done"
        c.ns.UI:ToggleWords(true)
        local P = c.env.GHOSTWordFrame.page
        local daily, more = P.modes.buttons[1], P.modes.buttons[2]
        assert.are.same({ true, false }, { daily.on, more.on })
        local shade
        more.label.SetTextColor = function(_, red) shade = red end
        more.scripts.OnLeave(more)
        assert.is_true(shade > 0.85)
        more.scripts.OnClick(more, "LeftButton")
        assert.are.equal("Unranked", P.board.bar.right:GetText())
        local seen = {}
        for i = 1, W.LoreCount() do
            local word = W:AnswerTo(W:Endless())
            assert.is_nil(seen[word])
            seen[word] = true
            if i <= 3 then
                for letter in word:gmatch(".") do P:Add(letter) end
                P:Submit()
                assert.are.equal("Next", P.try:GetText())
                assert.is_true(P.try:IsShown())
                P.try.scripts.OnClick(P.try, "LeftButton")
                assert.is_false(P.try:IsShown())
            else
                assert.are.equal("won", W:Guess(word, true))
                W:NextEndless()
            end
        end
        assert.are.equal(1, W:Endless().at)
        assert.are.equal(W.LoreCount(), W:Endless().won)
        assert.is_true(seen.jaina)
        assert.is_true(W.Known("jaina", true))
        assert.is_false(W.Known("jaina"))
        assert.are.equal(0, #W:Today().tries)
        assert.is_nil(W:Shared())
        assert.are.same({}, W:Board("all"))
        world:Advance(3)
        assert.are.same({}, c.errors)
    end)

    it("holds a long clean Warcraft list and shows the word after six misses", function()
        local c = helpers.client({ name = "Ann" })
        local W = c.ns.Words
        assert.is_true(W.LoreCount() > 300)
        for i = 1, W.LoreCount() do assert.is_truthy(W.Lore(i):find("^%l%l%l%l%l$")) end
        local answer, result = W:AnswerTo(W:Endless())
        for i = 1, 7 do
            if W.Lore(i) ~= answer and not W:Endless().done then result = W:Guess(W.Lore(i), true) end
        end
        assert.are.equal("lost", result)
        assert.are.equal(0, W:Endless().won)
        W:NextEndless()
        assert.are.same({}, W:Endless().tries)
    end)

    it("leaves the Games list when officers turn it off", function()
        local world = helpers.world()
        local off = helpers.client({ name = "Off", rankIndex = 1, officer = true }, world)
        local ann = helpers.client({ name = "Ann", rankIndex = 4 }, world)
        world:Advance(30)
        assert.is_true(off.ns.Ledger:Add("games.set", { words = 0, solitaire = 0 }))
        world:Advance(30)
        assert.is_false(ann.ns.Ledger:GameOn("words"))
        assert.is_false(ann.ns.Ledger:GameOn("solitaire"))
        assert.is_true(ann.ns.Ledger:GameOn("freecell"))
    end)
end)
