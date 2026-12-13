-- Raid runs a started event from the game's side: who is asked to the group when it starts, and Invite all.

local helpers = require("helpers")

describe("Raid invites", function()
    -- A guild master online with Ann and Bob, and Cat offline. Ann goes and Dan is away.
    local function setup()
        local world = helpers.world()
        local c = helpers.client({ name = "Gm", rankIndex = 0, officer = true }, world)
        local rows = { { "Ann-Realm", true }, { "Bob-Realm", true }, { "Cat-Realm", false }, { "Dan-Realm", true } }
        for _, m in ipairs(rows) do
            world:AddMember(helpers.GUILD, { name = m[1], online = m[2] })
        end
        world:Advance(30)
        c.ns.Roster:Scan()
        local asked = {}
        c.env.C_PartyInfo = { InviteUnit = function(name) asked[#asked + 1] = name end,
            ConvertToRaid = function() end }
        c.env.GetNumGroupMembers = function() return 0 end
        return c, asked
    end

    local function sorted(list)
        table.sort(list)
        return list
    end

    it("invites those going when the event starts, and every online member of a guild event with Invite all", function()
        local c, asked = setup()
        local L = c.ns.Ledger
        assert.is_true(L:Add("event.create", { id = "e1", name = "Fishing", at = L:Now() + 600, len = 60 }))
        local ev = L:Events(math.floor(L:Now() / L.DAY), 2)[1]
        assert.is_true(L:Add("answer", { ev = "e1", m = "Ann-Realm", ans = "going" }))
        assert.is_true(L:Add("answer", { ev = "e1", m = "Dan-Realm", ans = "absent", why = "Away" }))
        assert.is_true(c.ns.Raid:Start(ev))
        assert.are.same({ "Ann" }, asked)
        for i = #asked, 1, -1 do asked[i] = nil end
        c.ns.Raid:Invite(ev, true)
        assert.are.same({ "Ann", "Bob" }, sorted(asked))
        assert.are.same({}, c.errors)
    end)
end)
