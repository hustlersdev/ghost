-- The Roster page: columns that would sit empty stay hidden (Zone too), Inactive is a tick with a dim empty
-- state, and roles read Melee or Ranged rather than a bare damage word.

local helpers = require("helpers")

describe("Roster page", function()
    local function client()
        local world = helpers.world()
        local c = helpers.client({ name = "Gm", rankIndex = 0, officer = true, skipUI = false, allowMissing = true },
            world)
        world:Advance(30)
        c.ns.UI:ShowPage("roster")
        world:Advance(1)
        return c, world
    end
    local function shown(c, pattern, kind)
        for _, f in ipairs(c.frames) do
            local text = tostring(f:GetText() or "")
            if f.frameType == (kind or "FontString") and text:find(pattern) and f:IsVisible() then
                return f
            end
        end
    end
    it("hides the Gear and Discord columns while no member has either", function()
        local c = client()
        assert.is_truthy(shown(c, "^Last online$"))
        assert.is_nil(shown(c, "^Gear$"))
        assert.is_nil(shown(c, "^Discord$"))
        assert.is_nil(shown(c, "Discord not linked"))
        assert.are.same({}, c.errors)
    end)

    it("shows a sortable Zone column once a member online has a zone", function()
        local c, world = client()
        assert.is_nil(shown(c, "^Zone$"))
        world:AddMember(helpers.GUILD, { name = "Ann-Realm", class = "MAGE", online = true, zone = "Orgrimmar" })
        world:Advance(30)
        c.ns.UI:ShowPage("roster")
        world:Advance(1)
        assert.is_truthy(table.concat(c.ns.UI._rosterColumns(), ","):find("team,zone", 1, true))
        local header = shown(c, "^Zone$")
        assert.is_truthy(header)
        local button = header:GetParent()
        button:GetScript("OnClick")(button, "LeftButton")
        world:Advance(1)
        assert.are.same({}, c.errors)
    end)

    it("offers Inactive as a tick and says plainly when no one is inactive", function()
        local c, world = client()
        assert.is_truthy(shown(c, "^Inactive$"))
        assert.is_nil(shown(c, "^Inactive$", "Button"))
        -- Tick each box on the toolbar in turn: one of them is Inactive.
        for _, f in ipairs(c.frames) do
            if f.frameType == "CheckButton" and f:IsVisible() and not shown(c, "^No one offline") then
                f:SetChecked(true)
                f:GetScript("OnClick")(f)
                world:Advance(1)
            end
        end
        assert.is_truthy(shown(c, "^No one offline %d+%+ days$"))
        assert.are.same({}, c.errors)
    end)

    it("maps an old damage role to Melee or Ranged by class", function()
        local Ledger = helpers.client({ login = false }):Load().ns.Ledger
        assert.are.equal("melee", Ledger._role("damage", "ROGUE"))
        assert.are.equal("ranged", Ledger._role("damage", "MAGE"))
    end)
end)
