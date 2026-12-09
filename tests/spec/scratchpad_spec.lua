-- The Scratchpad's thinning and cleaning are pure, and its notes travel between two clients in one world.

local helpers = require("helpers")

describe("Scratchpad", function()
    it("thins a straight stroke to its two ends and keeps a corner", function()
        local Pad = helpers.client({ login = false }):Load().ns.Scratchpad
        assert.are.same({ 0, 0, 100, 0 }, Pad._thin({ 0, 0, 25, 1, 50, 0, 75, 1, 100, 0 }, 4))
        assert.are.same({ 0, 0, 50, 0, 50, 50 }, Pad._thin({ 0, 0, 25, 0, 50, 0, 50, 25, 50, 50 }, 4))
    end)

    it("cleans a note from another player to the board and its limits", function()
        local Pad = helpers.client({ login = false }):Load().ns.Scratchpad
        local n = Pad._clean({ id = "n1", owner = "Ann-Realm", title = "Boss", at = 5, share = "guild",
            strokes = { { c = 99, p = { -5, 2000, 10, 10, 7 } } }, labels = { { x = 1, y = 2, t = "Tank", s = 9 } },
            marks = { [8] = { x = 500, y = 500 }, [9] = { x = 1, y = 1 } } })
        assert.are.same({ { c = 8, p = { 0, 1000, 10, 10 } } }, n.strokes)
        assert.are.equal(4, n.labels[1].s)
        assert.is_nil(n.marks[9])
        assert.is_nil(Pad._clean({ id = 5 }))
    end)

    it("shares a note with a guildmate, and an officer's delete reaches everyone", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0 }, world)
        local ann = helpers.client({ name = "Ann", rankIndex = 4 }, world)
        world:Advance(30)
        local note = ann.ns.Scratchpad:New("Herbs")
        ann.ns.Scratchpad:AddStroke(note, 2, { 0, 0, 50, 50, 100, 100 })
        assert.are.equal(0, #gm.ns.Scratchpad:Lists().shared)
        ann.ns.Scratchpad:Share(note, true)
        world:Advance(5)
        local seen = gm.ns.Scratchpad:Lists().shared
        assert.are.equal(1, #seen)
        assert.are.same({ 0, 0, 100, 100 }, seen[1].strokes[1].p)
        assert.is_true(gm.ns.Scratchpad:Delete(seen[1]))
        world:Advance(5)
        assert.are.equal(0, #gm.ns.Scratchpad:Lists().shared)
        assert.is_true(gm.ns.Ledger:State().notesDeleted[note.id])
    end)
end)

describe("Location", function()
    it("answers a guildmate's map while sharing, which starts on, and not once turned off", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0 }, world)
        local ann = helpers.client({ name = "Ann", rankIndex = 4 }, world)
        world:Advance(30)
        ann.ns.Location.Mine = function() return 1429, 500, 250 end
        ann.ns.Location.SetSharing(false)
        gm.ns.Comm:Send("POS_ASK", {}, "GUILD", nil, "BULK")
        world:Advance(5)
        assert.is_nil(gm.ns.Location.positions["Ann-Realm"])
        ann.ns.Location.SetSharing(true)
        gm.ns.Comm:Send("POS_ASK", {}, "GUILD", nil, "BULK")
        world:Advance(5)
        local p = gm.ns.Location.positions["Ann-Realm"]
        assert.are.same({ 1429, 0.5, 0.25 }, { p.m, p.x, p.y })
    end)
end)
