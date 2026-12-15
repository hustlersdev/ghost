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
    it("draws a confirm's Keep as a secondary button and its action as the primary", function()
        local c = helpers.client({ name = "Tester", skipUI = false, allowMissing = true })
        c.ns.UI:Toggle("overview")
        local dlg = c.ns.UI:Confirm("Close lobby", "Close lobby #1?", "Close lobby", function() end)
        local keep, action
        for _, b in ipairs(dlg.buttons) do
            if b:GetText() == "Keep" then keep = b elseif b:GetText() == "Close lobby" then action = b end
        end
        assert.are.equal("secondary", keep.kind)
        assert.are.equal("primary", action.kind)
        assert.is_true(c.ns.UI.IsDangerLabel("Delete event"))
        assert.is_false(c.ns.UI.IsDangerLabel("Save"))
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

describe("Side list widths", function()
    local function fs(width, text, points)
        return {
            GetStringWidth = function() return text end, GetText = function() return "x" end,
            IsShown = function() return true end, CanWordWrap = function() return false end,
            GetWidth = function() return width end, GetNumPoints = function() return #points end,
            GetPoint = function(_, i) return points[i] end,
        }
    end
    local function frame(width, regions, children)
        return {
            GetWidth = function() return width end, IsShown = function() return true end,
            GetRegions = function() return unpack(regions) end,
            GetChildren = function() return unpack(children or {}) end,
        }
    end

    it("fits a list to its widest single-line text that stretches with it", function()
        local ns = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }).ns
        local row = frame(180, { fs(164, 120, { "TOPLEFT", "RIGHT" }), fs(164, 60, { "TOPLEFT", "RIGHT" }),
            fs(40, 90, { "LEFT" }) })
        local column = frame(200, {}, { row })
        assert.are.equal(156, ns.UI.FitWidth(column))
        assert.is_nil(ns.UI.FitWidth(frame(200, {}, {})))
    end)
end)
