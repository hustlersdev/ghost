-- The UI draws nothing outside the game, but loading it against the stub still catches a misspelt name, a nil
-- call or a page that fails to build, which would otherwise only show up as an error in game.

local helpers = require("helpers")

describe("UI", function()
    it("builds every page and opens the Teams page with a team on it", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        assert.is_true(gm.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }))
        assert.is_true(gm.ns.Ledger:Add("team.set", { id = "t1", note = "Bring potions",
            nights = { { wd = 3, start = 1200, len = 180, raid = "MC" } }, tanks = 2 }))
        for _, key in ipairs({ "roster", "teams", "calendar", "settings" }) do
            gm.ns.UI:Toggle(key)
            world:Advance(1)
            gm.ns.UI:Toggle(key)
        end
        gm.ns.UI:Toggle("teams")
        world:Advance(1)
        assert.are.same({}, gm.errors)
    end)
end)
