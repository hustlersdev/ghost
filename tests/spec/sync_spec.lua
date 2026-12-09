-- These specs run whole clients side by side on one simulated realm and let the roster sync play out over the
-- network stub: HELLO from the player who logs in, OFFER from peers holding newer reports, PULL to the chosen
-- peer and SYNC with the reports themselves.

local helpers = require("helpers")

local function typesSent(client, channel)
    local list = {}
    for _, env in ipairs(helpers.decodeSent(client)) do
        if not channel or env.channel == channel then list[#list + 1] = env.t end
    end
    return list
end

local function indexOf(list, value)
    for i, v in ipairs(list) do
        if v == value then return i end
    end
    return nil
end

describe("Roster sync between clients", function()
    local world

    before_each(function()
        world = helpers.world()
    end)

    local function login(name, opts)
        opts = opts or {}
        opts.name = name
        opts.seed = opts.seed or #name * 101
        return (helpers.client(opts, world))
    end

    it("exchanges reports between two members online together", function()
        local ann = login("Ann", { class = "MAGE" })
        local bob = login("Bob", { class = "ROGUE" })
        world:Advance(60)
        assert.is_true(ann.ns.Roster:Get("Bob-Realm").hasGhost)
        assert.is_true(bob.ns.Roster:Get("Ann-Realm").hasGhost)
        assert.is_nil(bob.ns.Roster:Get("Ann-Realm").relayed)
        assert.are.same({}, ann.errors)
        assert.are.same({}, bob.errors)
    end)

    it("brings a late member up to date with HELLO, OFFER, PULL and SYNC", function()
        local ann = login("Ann")
        local cat = login("Cat", { class = "PRIEST" })
        world:Advance(60)
        cat:Logout()
        world:Advance(5)

        local bob = login("Bob")
        world:Advance(90)

        local bobSent = typesSent(bob)
        local annSent = typesSent(ann)
        local hello, pull = indexOf(bobSent, "HELLO"), indexOf(bobSent, "PULL")
        assert.is_not_nil(hello)
        assert.is_not_nil(pull)
        assert.is_true(hello < pull)
        assert.is_not_nil(indexOf(typesSent(ann, "WHISPER"), "OFFER"))
        assert.is_true(indexOf(annSent, "OFFER") < indexOf(annSent, "SYNC"))

        local catRecord = bob.ns.Roster:Get("Cat-Realm")
        assert.is_true(catRecord.hasGhost)
        assert.are.equal("PRIEST", catRecord.class)
        assert.is_true(catRecord.relayed)
        local annRecord = bob.ns.Roster:Get("Ann-Realm")
        assert.is_true(annRecord.hasGhost)
        assert.is_nil(annRecord.relayed)
        for _, c in ipairs({ ann, bob }) do assert.are.same({}, c.errors) end
    end)

    it("sends many reports in batches and the asker ends up with all of them", function()
        local ann = login("Ann")
        world:Advance(1)
        local now = world:ServerTime()
        for i = 1, 8 do
            ann.ns.Roster:Accept(helpers.report(("Member%d-Realm"):format(i), now - i, {
                gear = { [1] = ("|cffa335ee|Hitem:%d::::::::60:::::|h[Item %d]|h|r"):format(16800 + i, i) },
            }), true)
        end
        world:Advance(60)
        local bob = login("Bob")
        world:Advance(180)
        local syncs = 0
        for _, env in ipairs(helpers.decodeSent(ann)) do
            if env.t == "SYNC" then
                syncs = syncs + 1
                assert.is_true(#env.d.r <= ann.ns.Roster.BATCH)
            end
        end
        assert.is_true(syncs >= 3)
        for i = 1, 8 do
            local r = bob.ns.Roster:Get(("Member%d-Realm"):format(i))
            assert.is_not_nil(r, "missing Member" .. i)
            assert.is_true(r.relayed)
        end
        assert.are.same({}, ann.errors)
        assert.are.same({}, bob.errors)
    end)

    it("pulls from only one peer when several offer", function()
        local ann = login("Ann")
        local cat = login("Cat")
        world:Advance(1)
        local now = world:ServerTime()
        ann.ns.Roster:Accept(helpers.report("Far1-Realm", now), true)
        cat.ns.Roster:Accept(helpers.report("Far1-Realm", now), true)
        cat.ns.Roster:Accept(helpers.report("Far2-Realm", now), true)
        world:Advance(60)
        local bob = login("Bob")
        world:Advance(90)
        local pulls = {}
        for _, env in ipairs(helpers.decodeSent(bob)) do
            if env.t == "PULL" then pulls[#pulls + 1] = env.target end
        end
        assert.are.equal(1, #pulls)
        assert.is_not_nil(bob.ns.Roster:Get("Far1-Realm"))
        -- Only the chosen peer may answer with SYNC. Earlier syncs between Ann and Cat are not addressed to Bob.
        local syncsToBob = {}
        for _, c in ipairs({ ann, cat }) do
            for _, env in ipairs(helpers.decodeSent(c)) do
                if env.t == "SYNC" and env.target == "Bob-Realm" then syncsToBob[c:FullName()] = true end
            end
        end
        assert.are.same({ [pulls[1]] = true }, syncsToBob)
    end)

    it("replaces a relayed copy with the member's own report when they log in", function()
        local ann = login("Ann")
        local cat = login("Cat")
        world:Advance(60)
        cat:Logout()
        local bob = login("Bob")
        world:Advance(90)
        assert.is_true(bob.ns.Roster:Get("Cat-Realm").relayed)
        cat:Login()
        world:Advance(60)
        assert.is_nil(bob.ns.Roster:Get("Cat-Realm").relayed)
        assert.are.same({}, ann.errors)
    end)

    it("holds the HELLO of a member who logs in during a boss fight until it ends", function()
        login("Ann")
        world:Advance(60)
        local bob = login("Bob")
        bob:StartEncounter()
        world:Advance(60)
        assert.are.same({}, bob:SentOn("GHOST"))
        assert.is_true(bob.ns.Comm:QueueSize() >= 1)
        bob:EndEncounter(true)
        world:Advance(60)
        assert.is_not_nil(indexOf(typesSent(bob), "HELLO"))
        assert.is_true(bob.ns.Roster:Get("Ann-Realm").hasGhost)
    end)

    it("keeps a sync within the addon message size limit", function()
        login("Ann")
        login("Bob")
        world:Advance(120)
        for _, entry in ipairs(world.log) do
            assert.is_true(#entry.text <= 255)
        end
    end)
end)
