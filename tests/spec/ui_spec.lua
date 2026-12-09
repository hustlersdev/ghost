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
        gm.ns.UI:Toggle("calendar")
        world:Advance(1)
        assert.are.same({}, gm.errors)
    end)

    -- Clicking every button the pages made, once each, walks most of the code behind them: menus, dialogs, the
    -- calendar's day panel and the answer buttons. Buttons made by those clicks are left alone.
    it("survives a click on every button", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local L = gm.ns.Ledger
        local today = math.floor(L:Now() / L.DAY)
        L:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" })
        L:Add("team.set", { id = "t1",
            nights = { { wd = L._weekday(today + 1), start = 1200, len = 180, raid = "MC" } } })
        L:Add("event.create", { id = "e1", name = "Meeting", at = (today + 2) * L.DAY + 3600 * 20 })
        for _, key in ipairs({ "teams", "calendar", "settings" }) do
            gm.ns.UI:ShowPage(key)
            world:Advance(1)
        end
        local snapshot = {}
        for _, f in ipairs(gm.frames) do snapshot[#snapshot + 1] = f end
        local failures = {}
        for _, f in ipairs(snapshot) do
            local click = f.scripts and f.scripts.OnClick
            if click then
                local ok, err = pcall(click, f, "LeftButton")
                if not ok then failures[#failures + 1] = tostring(err) end
            end
        end
        world:Advance(1)
        assert.are.same({}, failures)
        assert.are.same({}, gm.errors)
    end)
end)
