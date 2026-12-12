-- The look's shared rules: dialogs keep red for the action and draw Keep or Cancel flat, the footer only says
-- synced once the guild has been heard from, the window is as wide as its tabs and the Bank needs no bank character.

local helpers = require("helpers")

local function texts(c)
    local out = {}
    for _, f in ipairs(c.frames) do
        local t = f.GetText and f:GetText()
        if type(t) == "string" then out[#out + 1] = t end
    end
    return table.concat(out, "\n")
end

describe("UX style", function()
    it("draws a confirm's Keep flat and its action red", function()
        local c = helpers.client({ name = "Tester", skipUI = false, allowMissing = true })
        c.ns.UI:Toggle("overview")
        local dlg = c.ns.UI:Confirm("Close lobby", "Close lobby #1?", "Close lobby", function() end)
        local keep, action
        for _, b in ipairs(dlg.buttons) do
            if b:GetText() == "Keep" then keep = b elseif b:GetText() == "Close lobby" then action = b end
        end
        assert.is_not_nil(keep.face, "Keep is a flat button")
        assert.is_nil(action.face, "the action stays a red button")
        assert.is_true(c.ns.UI.IsQuietLabel("Cancel"))
        assert.is_true(c.ns.UI.IsQuietLabel("Keep lobby"))
        assert.is_false(c.ns.UI.IsQuietLabel("Save"))
        assert.are.same({}, c.errors)
    end)

    it("says not synced yet until the guild is heard from, and no sync at all outside a guild", function()
        local c = helpers.client({ name = "Tester", skipUI = false, allowMissing = true })
        c.ns.UI:Toggle("overview")
        c.ns.Comm.lastSync = nil
        c.world:Advance(2)
        local text = c.ns.UI.frame.version:GetText()
        assert.truthy(text:find("Not synced yet", 1, true))
        assert.falsy(text:find("Synced", 1, true))
        local loner = helpers.client({ name = "Loner", noGuild = true, skipUI = false, allowMissing = true })
        loner.ns.UI:Toggle("overview")
        loner.world:Advance(2)
        text = loner.ns.UI.frame.version:GetText()
        assert.falsy(text:find("sync", 1, true))
        assert.truthy(text:find("Up-to-date", 1, true))
    end)

    it("keeps the bank character out of the Bank page and Guild settings", function()
        local c = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true })
        c.ns.UI:Toggle("bank")
        c.world:Advance(1)
        c.ns.UI:Toggle("settings")
        c.ns.UI:ShowSettings("guild")
        c.world:Advance(1)
        local all = texts(c)
        assert.truthy(all:find("Officers down to", 1, true), "Guild settings were drawn")
        assert.falsy(all:find("Bank character", 1, true))
        assert.falsy(all:find("No bank character", 1, true))
        assert.are.same({}, c.errors)
    end)
end)
