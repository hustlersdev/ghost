local helpers = require("helpers")

describe("Raid invites", function()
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

describe("Pug records", function()
    it("stores the spec and professions a pug's own GHOST reports in the raid", function()
        local world = helpers.world()
        local c = helpers.client({ name = "Gm", rankIndex = 0, officer = true, group = 1 }, world)
        world:AddMember(helpers.GUILD, { name = "Ann-Realm", online = true })
        world:Advance(30)
        c.ns.Roster:Scan()
        c.env.C_PartyInfo = { InviteUnit = function() end, ConvertToRaid = function() end }
        local rows = { { "Gm", "WARRIOR" }, { "Ann", "PRIEST" }, { "Pri-Other", "PRIEST" } }
        c.env.GetNumGroupMembers = function() return #rows end
        c.env.GetRaidRosterInfo = function(i)
            local r = rows[i]
            return r[1], 0, 1, 60, r[2], r[2], "", true, false, r[3], false, "NONE"
        end
        local L = c.ns.Ledger
        local function tell(from, payload)
            c.ns.Comm:Receive(helpers.envelope(c, "PUG_INFO", payload), "RAID", from)
        end
        tell("Pri-Other", { spec = "Shadow", prof = "Alchemy 300,Herbalism 280" })
        assert.is_true(L:Add("event.create", { id = "e1", name = "Hyjal", at = L:Now() + 60, len = 180 }))
        local ev = L:Events(math.floor(L:Now() / L.DAY), 2)[1]
        assert.is_true(c.ns.Raid:Start(ev))
        world:Advance(60)
        local p = L:State().pugs["Pri-Other"]
        assert.are.equal("Shadow", p.auto)
        assert.are.equal("Alchemy 300,Herbalism 280", p.prof)
        tell("Ann-Realm", { spec = "Holy" })
        tell("Pri-Other", { spec = "Frostfire", prof = "<b>" })
        tell("Pri-Other", { spec = "Shadow", prof = "Alchemy 301,Herbalism 285" })
        world:Advance(60)
        assert.are.equal("Alchemy 300,Herbalism 280", L:State().pugs["Pri-Other"].prof)
        assert.are.equal("Shadow", L:State().pugs["Pri-Other"].auto)
        assert.is_true(L:Add("pug", { op = "spec", m = "Pri-Other", ev = ev.id, spec = "Holy" }))
        tell("Pri-Other", { spec = "Discipline" })
        world:Advance(60)
        local pug = L:Pugs()[1]
        assert.are.equal("Holy", pug.spec)
        assert.is_false(pug.specAuto)
        assert.is_nil(L:State().roles["Ann-Realm"])
        assert.are.same({}, c.errors)
    end)

    it("writes each pug once per run with class and a guessed role, and skips guild members", function()
        local world = helpers.world()
        local c = helpers.client({ name = "Gm", rankIndex = 0, officer = true, group = 1 }, world)
        world:AddMember(helpers.GUILD, { name = "Ann-Realm", online = true })
        world:Advance(30)
        c.ns.Roster:Scan()
        c.env.C_PartyInfo = { InviteUnit = function() end, ConvertToRaid = function() end }
        local rows = {
            { "Gm", "WARRIOR" }, { "Ann", "PRIEST" }, { "Rog-Other", "ROGUE" }, { "Tnk-Other", "WARRIOR", "MAINTANK" },
            { "Pri-Other", "PRIEST" },
        }
        c.env.GetNumGroupMembers = function() return #rows end
        c.env.GetRaidRosterInfo = function(i)
            local r = rows[i]
            return r[1], 0, 1, 60, r[2], r[2], "", true, false, r[3], false, "NONE"
        end
        local L = c.ns.Ledger
        assert.is_true(L:Add("event.create", { id = "e1", name = "Hyjal", at = L:Now() + 60, len = 180 }))
        local ev = L:Events(math.floor(L:Now() / L.DAY), 2)[1]
        assert.is_true(c.ns.Raid:Start(ev))
        world:Advance(5)
        local pugs = L:State().pugs
        assert.is_nil(pugs["Ann-Realm"])
        assert.is_nil(pugs["Gm-Realm"])
        assert.are.equal("melee", pugs["Rog-Other"].runs.e1.role)
        assert.are.equal("tank", pugs["Tnk-Other"].runs.e1.role)
        assert.are.equal("PRIEST", pugs["Pri-Other"].class)
        assert.is_nil(pugs["Pri-Other"].runs.e1.role)
        local function count()
            local n = 0
            for _, e in pairs(c.ns:GuildData().ledger.entries) do
                if e.k == "pug" then n = n + 1 end
            end
            return n
        end
        assert.are.equal(3, count())
        c.ns.Raid:Look(true)
        assert.are.equal(3, count())
        local list = L:Pugs()
        assert.are.equal(3, #list)
        assert.are.equal("Hyjal", list[1].runs[1].name)
        assert.are.same({}, c.errors)
    end)
end)

describe("Pug records without realms", function()
    local function forever()
        local world = helpers.world()
        local c = helpers.client({ name = "Gm", rankIndex = 0, officer = true, group = 1 }, world)
        c.env.GetNormalizedRealmName = function() return nil end
        c.env.GetRealmName = function() return "" end
        world:AddMember(helpers.GUILD, { name = "Tsiana Ebonguard", online = true })
        world:AddMember(helpers.GUILD, { name = "Argabad Pala", online = true })
        world:Advance(30)
        c.ns.Roster:Scan()
        c.env.C_PartyInfo = { InviteUnit = function() end, ConvertToRaid = function() end }
        return c, world
    end

    it("reads a surname given as a realm as the guild member's name", function()
        local c = forever()
        assert.are.equal("Tsiana Ebonguard", c.ns:NameKey("Tsiana", "Ebonguard"))
        assert.are.equal("Tsiana Ebonguard", c.ns:NameKey("Tsiana-Ebonguard"))
        assert.are.equal("Tsiana Ebonguard", c.ns:SameKey("Tsiana-Ebonguard"))
        assert.are.equal("Tsiana Ebonguard", c.ns:NameKey("Tsiana Ebonguard"))
        assert.are.equal("Argabad", c.ns:NameKey("Argabad"))
    end)

    it("never lists guild members as pugs, including entries written under the split name", function()
        local c, world = forever()
        local rows = { { "Tsiana Ebonguard", "PALADIN" }, { "Pip Other", "PRIEST" }, { "Unknown", "MAGE" } }
        c.env.GetNumGroupMembers = function() return #rows end
        c.env.GetRaidRosterInfo = function(i)
            local r = rows[i]
            return r[1], 0, 1, 60, r[2], r[2], "", true, false, nil, false, "NONE"
        end
        local L = c.ns.Ledger
        assert.is_true(L:Add("event.create", { id = "e1", name = "Hyjal", at = L:Now() + 60, len = 180 }))
        local ev = L:Events(math.floor(L:Now() / L.DAY), 2)[1]
        assert.is_true(c.ns.Raid:Start(ev))
        world:Advance(5)
        assert.is_true(L:Add("pug", { op = "seen", ev = "e1", m = "Argabad-Pala", class = "PALADIN" }))
        assert.is_true(L:Add("run.seen", { ev = "e1", seen = { ["Argabad-Pala"] = 106 } }))
        local names = {}
        for _, p in ipairs(L:Pugs()) do names[#names + 1] = p.key end
        assert.are.same({ "Pip Other" }, names)
        assert.is_false(L:IsPug("Argabad-Pala"))
        assert.is_true(L:IsPug("Pip Other"))
        assert.are.equal(106, L:Run("e1").seen["Argabad Pala"])
        assert.is_nil(L:Run("e1").seen["Argabad-Pala"])
        assert.are.same({}, c.errors)
    end)
end)
