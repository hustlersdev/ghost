local helpers = require("helpers")

describe("Light reload", function()
    local world

    before_each(function() world = helpers.world() end)

    local function login(name, opts)
        opts = opts or {}
        opts.name = name
        opts.seed = opts.seed or #name * 101
        return (helpers.client(opts, world))
    end

    local function typesSince(client, from)
        local out = {}
        for i, env in ipairs(helpers.decodeSent(client)) do
            if i > (from or 0) then out[env.t] = (out[env.t] or 0) + 1 end
        end
        return out
    end

    local function oldCopy(client)
        local encode = client.ns.Codec.Encode
        client.ns.Codec.Encode = function(env)
            env.sv = nil
            return encode(env)
        end
    end

    local function entries(client)
        return client.ns:GuildData().ledger.entries
    end

    it("hashes a summary the same whatever order its authors come in", function()
        local L = login("Gm", { rankIndex = 0 }).ns.Ledger
        local a = { ["Ann-Realm"] = { 3, 3, 99, 1 }, ["Bob-Realm"] = { 5, 4, 7, 2 } }
        local b = { ["Bob-Realm"] = { 5, 4, 7, 2 }, ["Ann-Realm"] = { 3, 3, 99, 1 } }
        local h1, n1 = L._topHash(a)
        local h2, n2 = L._topHash(b)
        assert.are.equal(h1, h2)
        assert.are.equal(7, n1)
        assert.are.equal(n1, n2)
        local swapped = { ["Ann-Realm"] = { 5, 4, 7, 2 }, ["Bob-Realm"] = { 3, 3, 99, 1 } }
        assert.are_not.equal(h1, (L._topHash(swapped)))
        assert.are_not.equal(h1, (L._topHash({ ["Ann-Realm"] = { 3, 3, 98, 1 }, ["Bob-Realm"] = { 5, 4, 7, 2 } })))
    end)

    it("sends a full summary and report at login and only small checks on a reload with nothing new", function()
        local gm = login("Gm", { rankIndex = 0 })
        local ann = login("Ann")
        world:Advance(60)
        assert.is_true(gm.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }))
        world:Advance(30)
        local first = typesSince(ann)
        assert.is_true((first.LEDGER_SUM or 0) >= 1)
        assert.is_true((first.REPORT or 0) >= 1)
        assert.is_true((first.HELLO or 0) >= 1)
        ann:Reload()
        world:Advance(90)
        local after = typesSince(ann)
        assert.are.equal(1, after.LEDGER_HI)
        assert.are.equal(1, after.ROSTER_HI)
        assert.is_nil(after.LEDGER_SUM)
        assert.is_nil(after.HELLO)
        assert.is_nil(after.REPORT)
        assert.is_nil(typesSince(gm).LEDGER_HI)
        assert.are.same({}, gm.errors)
        assert.are.same({}, ann.errors)
    end)

    it("still sends a changed report on a reload", function()
        login("Gm", { rankIndex = 0 })
        local ann = login("Ann")
        world:Advance(60)
        ann.level = 61
        ann:Reload()
        world:Advance(60)
        assert.are.equal(1, typesSince(ann).REPORT)
    end)

    it("catches up on an entry made while the client was reloading", function()
        local gm = login("Gm", { rankIndex = 0 })
        local ann = login("Ann")
        world:Advance(60)
        ann:Logout()
        assert.is_true(gm.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }))
        world:Advance(5)
        ann:Login(true)
        world:Advance(120)
        assert.is_not_nil(entries(ann)["Gm-Realm#" .. gm.ns:GuildData().ledger.seq])
        assert.are.equal(1, typesSince(ann).LEDGER_HI)
        assert.is_true((typesSince(ann).LEDGER_SUM or 0) >= 1)
        assert.is_true((typesSince(gm).LEDGER_HI or 0) >= 1)
        assert.are.equal("Core", ann.ns.Ledger:State().teams.t1.name)
    end)

    it("shares an entry the reloading client made that never went out", function()
        local gm = login("Gm", { rankIndex = 0 })
        local ann = login("Ann")
        world:Advance(60)
        ann:StartEncounter()
        assert.is_true(ann.ns.Ledger:Add("away.set", { id = "a1", from = 20000, to = 20002 }))
        world:Advance(5)
        local id = "Ann-Realm#" .. ann.ns:GuildData().ledger.seq
        assert.is_nil(entries(gm)[id])
        ann:Reload()
        world:Advance(150)
        assert.is_not_nil(entries(gm)[id])
    end)

    it("lets one guildmate answer a reload whose record differs", function()
        local gm = login("Gm", { rankIndex = 0 })
        local others = {}
        for _, name in ipairs({ "Bob", "Cat", "Dan", "Eve" }) do others[#others + 1] = login(name) end
        local ann = login("Ann")
        world:Advance(60)
        ann:Logout()
        assert.is_true(gm.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }))
        world:Advance(10)
        local marks = {}
        for i, c in ipairs(others) do marks[i] = #helpers.decodeSent(c) end
        local gmMark = #helpers.decodeSent(gm)
        ann:Login(true)
        world:Advance(60)
        local replies = (typesSince(gm, gmMark).LEDGER_HI or 0)
        for i, c in ipairs(others) do replies = replies + (typesSince(c, marks[i]).LEDGER_HI or 0) end
        assert.are.equal(1, replies)
    end)

    it("sends the full summary on a reload when an older copy was heard", function()
        local gm = login("Gm", { rankIndex = 0 })
        local old = login("Old")
        oldCopy(old)
        local ann = login("Ann")
        world:Advance(60)
        assert.is_number(ann.ns:GuildData().oldCopyAt)
        ann:Reload()
        world:Advance(60)
        local after = typesSince(ann)
        assert.is_nil(after.LEDGER_HI)
        assert.is_nil(after.ROSTER_HI)
        assert.are.equal(1, after.LEDGER_SUM)
        assert.are.equal(1, after.HELLO)
        assert.are.same({}, gm.errors)
    end)

    it("goes back to the light check a week after the last older copy", function()
        login("Gm", { rankIndex = 0 })
        local ann = login("Ann")
        world:Advance(60)
        ann.ns:GuildData().oldCopyAt = world:ServerTime() - 8 * 86400
        ann:Reload()
        world:Advance(60)
        assert.are.equal(1, typesSince(ann).LEDGER_HI)
    end)

    it("costs 40 raiders far fewer messages to reload than to log in", function()
        local clients = {}
        for i = 1, 40 do
            clients[i] = login("R" .. string.char(64 + (i - 1) % 26 + 1) .. (i > 26 and "x" or ""),
                { rankIndex = i == 1 and 0 or 2, seed = i * 7 })
        end
        world:Advance(90)
        for i = 1, 40 do clients[i].ns.Ledger:Add("away.set", { id = "a" .. i, from = 20000, to = 20002 }) end
        world:Advance(120)
        for _, c in ipairs(clients) do
            for a = 1, 120 do
                local key = "Far" .. a .. "-Realm"
                c.ns.Ledger:Store({ a = key, s = 1, t = 1000 + a, k = "away.remove", d = { id = "f" .. a } }, true)
                c.ns.Roster:Accept({ key = key, class = "MAGE", level = 60, ver = "0.20.0", updated = 1765000000 + a })
            end
        end
        local function chunks(run)
            local mark = #world.log
            run()
            world:Advance(150)
            local n = 0
            for i = mark + 1, #world.log do
                if world.log[i].prefix == "GHOST" then n = n + 1 end
            end
            return n
        end
        local full = chunks(function()
            for _, c in ipairs(clients) do
                c:Logout()
                c:Login()
            end
        end)
        local light = chunks(function()
            for _, c in ipairs(clients) do c:Reload() end
        end)
        assert.is_true(light * 2 < full, light .. " chunks on reload, " .. full .. " on login")
        for _, c in ipairs(clients) do assert.are.same({}, c.errors) end
    end)
end)
