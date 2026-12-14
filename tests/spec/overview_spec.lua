local helpers = require("helpers")

describe("Overview", function()
    local function client(motd)
        local world = helpers.world()
        local c = helpers.client({ name = "Gm", rankIndex = 0, officer = true, skipUI = false, allowMissing = true,
            globals = { GetGuildRosterMOTD = function() return motd or "" end } }, world)
        world:Advance(30)
        return c, world
    end
    local function shown(c, pattern)
        for _, f in ipairs(c.frames) do
            if f.frameType == "FontString" and (f:GetText() or ""):find(pattern) and f:IsVisible() then return f end
        end
    end

    it("shows the Discord invite once: not again under a message of the day that carries it", function()
        local c, world = client("Join us at https://discord.gg/abcDEF")
        assert.is_true(c.ns.Ledger:Add("invite.set", { url = "https://discord.gg/abcDEF" }))
        c.ns.UI:ShowPage("overview")
        world:Advance(1)
        assert.is_nil(shown(c, "^Discord$"))
        local d, w2 = client("Raid at eight")
        assert.is_true(d.ns.Ledger:Add("invite.set", { url = "https://discord.gg/abcDEF" }))
        d.ns.UI:ShowPage("overview")
        w2:Advance(1)
        assert.is_truthy(shown(d, "^Discord$"))
        assert.are.same({}, c.errors)
        assert.are.same({}, d.errors)
    end)

    it("shows the pug raid invite on its own row, even when the guild invite is in the message of the day", function()
        local c, world = client("Join us at https://discord.gg/abcDEF")
        assert.is_true(c.ns.Ledger:Add("invite.set", { url = "https://discord.gg/abcDEF" }))
        assert.is_true(c.ns.Ledger:Add("invite.pug", { url = "https://discord.gg/pugRaid" }))
        c.ns.UI:ShowPage("overview")
        world:Advance(1)
        assert.is_truthy(shown(c, "^Discord$"))
        assert.is_truthy(shown(c, "pugRaid"))
        assert.is_nil(shown(c, "^https://discord.gg/abcDEF$"))
        assert.is_nil(shown(c, "^Pug raids$"))
        local d, w2 = client("Raid at eight")
        assert.is_true(d.ns.Ledger:Add("invite.set", { url = "https://discord.gg/abcDEF" }))
        assert.is_true(d.ns.Ledger:Add("invite.pug", { url = "https://discord.gg/pugRaid" }))
        d.ns.UI:ShowPage("overview")
        w2:Advance(1)
        assert.is_truthy(shown(d, "^Guild$"))
        assert.is_truthy(shown(d, "^Pug raids$"))
        assert.is_truthy(shown(d, "^https://discord.gg/abcDEF$"))
        assert.are.same({}, c.errors)
        assert.are.same({}, d.errors)
    end)

    it("names who is online and offers Finish setup after setup was left for later", function()
        local c, world = client()
        c.ns.char.setup = "skipped"
        c.ns.UI:ShowPage("overview")
        world:Advance(1)
        assert.is_truthy(shown(c, "online"))
        assert.is_truthy(shown(c, "^Setup not finished$"))
        c.ns.char.setup = "done"
        c.ns:Fire("LEDGER_UPDATED")
        world:Advance(1)
        assert.is_nil(shown(c, "^Setup not finished$"))
        assert.are.same({}, c.errors)
    end)
end)
