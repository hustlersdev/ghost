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

    it("takes a note's change from its owner's alt, and from nobody else", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0 }, world)
        local ann = helpers.client({ name = "Ann", rankIndex = 4, seed = 3 }, world)
        world:Advance(30)
        local note = ann.ns.Scratchpad:New("Herbs")
        ann.ns.Scratchpad:Share(note, true)
        world:Advance(8)
        assert.are.equal(1, #gm.ns.Scratchpad:Lists().shared)
        -- A stranger sends the same id under their own name.
        local clean = ann.ns.Scratchpad._clean(note)
        clean.owner, clean.title, clean.at = "Eve-Realm", "Mine now", clean.at + 50
        local eve = helpers.client({ name = "Eve", rankIndex = 4, seed = 8 }, world)
        world:Advance(30)
        eve.ns.Comm:Send("NOTE", clean, "GUILD")
        world:Advance(5)
        assert.are.equal("Herbs", gm.ns.Scratchpad:Lists().shared[1].title)
        -- The owner's alt, known to the guild as such, does the same.
        assert.is_true(gm.ns.Ledger:Add("alt.set", { m = "Eve-Realm", main = "Ann-Realm" }))
        world:Advance(5)
        clean.at = clean.at + 50
        eve.ns.Comm:Send("NOTE", clean, "GUILD")
        world:Advance(5)
        assert.are.equal("Mine now", gm.ns.Scratchpad:Lists().shared[1].title)
        -- A stamp far ahead of now is refused.
        clean.title, clean.at = "Later", clean.at + 100000
        eve.ns.Comm:Send("NOTE", clean, "GUILD")
        world:Advance(5)
        assert.are.equal("Mine now", gm.ns.Scratchpad:Lists().shared[1].title)
    end)

    it("tells a guildmate who was offline that a shared note is gone", function()
        local world = helpers.world()
        local ann = helpers.client({ name = "Ann", rankIndex = 4 }, world)
        local bob = helpers.client({ name = "Bob", rankIndex = 4, seed = 3 }, world)
        world:Advance(30)
        local note = ann.ns.Scratchpad:New("Herbs")
        ann.ns.Scratchpad:Share(note, true)
        world:Advance(8)
        assert.are.equal(1, #bob.ns.Scratchpad:Lists().shared)
        bob:Logout()
        assert.is_true(ann.ns.Scratchpad:Delete(note))
        world:Advance(10)
        bob:Login()
        assert.are.equal(1, #bob.ns.Scratchpad:Lists().shared)
        world:Advance(60)
        assert.are.equal(0, #bob.ns.Scratchpad:Lists().shared)
    end)

    it("sends a drawing once the pen rests, not while it moves", function()
        local world = helpers.world()
        local ann = helpers.client({ name = "Ann", rankIndex = 4 }, world)
        world:Advance(30)
        local Pad = ann.ns.Scratchpad
        local note = Pad:New("Map")
        Pad:Share(note, true)
        local function sent()
            local n = 0
            for _, m in ipairs(helpers.decodeSent(ann)) do
                if m.t == "NOTE" then n = n + 1 end
            end
            return n
        end
        for i = 1, 6 do
            Pad:AddStroke(note, 1, { 0, i * 10, 500, i * 10 + 300 })
            world:Advance(2)
        end
        assert.are.equal(0, sent())
        world:Advance(10)
        assert.are.equal(1, sent())
    end)

    it("keeps a team's boss plan that its leaders and officers co-edit, part by part, and reaches a late login",
        function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0 }, world)
        local lea = helpers.client({ name = "Lea", rankIndex = 4 }, world)
        local bob = helpers.client({ name = "Bob", rankIndex = 4 }, world)
        world:Advance(30)
        assert.is_true(gm.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Lea-Realm" }))
        world:Advance(30)
        local key = "Onyxia's Lair|Onyxia"
        local P = lea.ns.Scratchpad
        assert.are.equal(P._planId("t1", key), gm.ns.Scratchpad._planId("t1", key))
        local plan = P:Plan("t1", key, true)
        assert.is_true(P:SetPlanText(plan, "strat", "Face her away"))
        P:AddStroke(plan, 2, { 0, 0, 500, 500, 1000, 1000 })
        -- The guild officer writes the assignments at the same time; neither undoes the other.
        local gplan = gm.ns.Scratchpad:Plan("t1", key, true)
        assert.is_true(gm.ns.Scratchpad:SetPlanText(gplan, "assign", "Tanks: Lea"))
        world:Advance(5)
        for _, c in ipairs({ gm, lea, bob }) do
            local n = c.ns.Scratchpad:Plan("t1", key)
            assert.are.equal("Face her away", (c.ns.Scratchpad:PlanText(n, "strat")))
            assert.are.equal("Tanks: Lea", (c.ns.Scratchpad:PlanText(n, "assign")))
            assert.are.equal(1, #n.strokes)
        end
        -- A member off the team's leadership reads it but cannot change it, and a forged copy is refused.
        local bplan = bob.ns.Scratchpad:Plan("t1", key)
        assert.is_false(bob.ns.Scratchpad:MayEdit(bplan))
        assert.is_false(bob.ns.Scratchpad:SetPlanText(bplan, "strat", "mine"))
        local forged = bob.ns.Scratchpad._clean(bplan)
        forged.parts.strat = { t = "forged", at = forged.at + 100, by = "Bob-Realm" }
        bob.ns.Comm:Send("NOTE", forged, "GUILD", nil, "BULK")
        world:Advance(5)
        assert.are.equal("Face her away", (gm.ns.Scratchpad:PlanText(gm.ns.Scratchpad:Plan("t1", key), "strat")))
        -- A plan is not deleted like a note.
        assert.is_false(gm.ns.Scratchpad:Delete(gm.ns.Scratchpad:Plan("t1", key)))

        -- With Lea offline, a guildmate logging in for the first time gets the plan from whoever holds it.
        lea.online = false
        local cat = helpers.client({ name = "Cat", rankIndex = 4 }, world)
        world:Advance(60)
        local got = cat.ns.Scratchpad:Plan("t1", key)
        assert.is_truthy(got)
        assert.are.equal("Tanks: Lea", (cat.ns.Scratchpad:PlanText(got, "assign")))
        assert.are.equal(1, #got.strokes)
        assert.are.equal(1, #gm.ns.Scratchpad:Lists().plans)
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

    it("leaves the map to OpenMap when it is loaded, and still answers a guildmate who asks", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0 }, world)
        local ann = helpers.client({ name = "Ann", rankIndex = 4 }, world)
        world:Advance(30)
        local function asks()
            local n = 0
            for _, e in ipairs(helpers.decodeSent(gm)) do
                if e.t == "POS_ASK" then n = n + 1 end
            end
            return n
        end
        local map = gm.env.CreateFrame("Frame")
        map.ScrollContainer = false -- (no canvas: only the asking is under test)
        gm.env.WorldMapFrame = map
        gm.ns.Location:OnLogin()
        local loaded = gm.env.C_AddOns.IsAddOnLoaded
        gm.env.C_AddOns.IsAddOnLoaded = function(name) return name == "OpenMap" or loaded(name) end
        assert.is_true(gm.ns.Location.OpenMapLoaded())
        map:Show()
        world:Advance(12)
        assert.are.equal(0, asks())
        map:Hide()
        gm.env.C_AddOns.IsAddOnLoaded = loaded
        map:Show()
        world:Advance(1)
        assert.are.equal(1, asks())
        map:Hide()
        world:Advance(6)

        ann.env.C_AddOns.IsAddOnLoaded = function(name) return name == "OpenMap" end
        ann.ns.Location.Mine = function() return 1429, 500, 250 end
        gm.ns.Comm:Send("POS_ASK", {}, "GUILD", nil, "BULK")
        world:Advance(5)
        assert.is_not_nil(gm.ns.Location.positions["Ann-Realm"])
        assert.are.same({}, gm.errors)
    end)
end)
