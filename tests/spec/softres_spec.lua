local helpers = require("helpers")

describe("SoftRes", function()
    it("reads picks as item ids, no more than allowed", function()
        local S = helpers.client({ login = false }):Load().ns.SoftRes
        assert.are.same({ 17076, 18814 }, S._parse("17076,18814", 2))
        assert.is_nil(S._parse("1,2,3", 2))
        assert.are.same({}, S._parse("", 1))
        assert.is_nil(S._parse(("1,"):rep(30), 3))
    end)

    it("keeps only clean lines from a list that arrived, for players in the group", function()
        local S = helpers.client({ login = false }):Load().ns.SoftRes
        local clean = S._clean({ id = "s1", max = 1, picks = { ["Ann-Realm"] = "17076", ["Zed-Realm"] = "1",
            ["Bob-Realm"] = "1,2" }, forfeit = { ["Ann-Realm"] = 50, ["Nope-Realm"] = 9 }, log = { "1|Lea|locked" } },
            function(key) return key ~= "Zed-Realm" end)
        assert.are.same({ ["Ann-Realm"] = { 17076 } }, clean.picks)
        assert.are.same({ ["Ann-Realm"] = 50 }, clean.forfeit)
        assert.are.same({ "1|Lea|locked" }, clean.log)
        assert.is_nil(S._clean({ id = "s1", max = 9 }))
    end)

    describe("in a raid", function()
        local world, lea, pug, members
        before_each(function()
            world = helpers.world()
            lea = helpers.client({ name = "Lea", group = 1 }, world)
            pug = helpers.client({ name = "Pug", group = 1, guild = false }, world)
            members = { ["Lea-Realm"] = { lead = true }, ["Pug-Realm"] = {}, ["Ann-Realm"] = {} }
            for _, c in ipairs({ lea, pug }) do
                c.ns.Roll.Group = function() return members end
                c.ns.Roll.MayRun = function(_, key) return key == "Lea-Realm" end
            end
            world:Advance(40)
        end)

        local function said(c, text)
            for _, line in ipairs(c.chat) do
                if line.text:find(text, 1, true) then return true end
            end
            return false
        end

        it("takes a pickup player's picks through the host and shows them to the whole raid", function()
            assert.is_true(lea.ns.SoftRes:Open(1))
            world:Advance(5)
            assert.is_not_nil(pug.ns.SoftRes.session)
            assert.is_true(pug.ns.SoftRes:Pick({ 17076 }))
            world:Advance(5)
            assert.are.same({ "Pug-Realm" }, lea.ns.SoftRes:Reservers(17076))
            assert.are.same({ "Pug-Realm" }, pug.ns.SoftRes:Reservers(17076))
            assert.is_false(pug.ns.SoftRes:Pick({ 1, 2 }))
        end)

        it("names who has still to pick and locks at the first pull", function()
            lea.ns.SoftRes:Open(1)
            lea.ns.SoftRes:Pick({ 17076 })
            assert.are.same({ "Ann-Realm", "Pug-Realm" }, lea.ns.SoftRes:Missing())
            lea:StartEncounter()
            assert.is_true(lea.ns.SoftRes.session.locked)
            lea:EndEncounter(true)
            lea.lockdown = false
            world:Advance(10)
            assert.is_true(said(lea, "still to pick: Ann, Pug"))
            assert.is_true(said(lea, "locked, first pull"))
            assert.is_false(lea.ns.SoftRes:Pick({ 18814 }))
        end)

        it("lets the host change a player's reserves after the lock, announced and logged", function()
            lea.ns.SoftRes:Open(1)
            lea.ns.SoftRes:Lock(true)
            assert.is_true(lea.ns.SoftRes:Set("Pug-Realm", { 18814 }))
            assert.are.same({ "Pug-Realm" }, lea.ns.SoftRes:Reservers(18814))
            assert.is_true(said(lea, "Lea changed Pug to"))
            local log = lea.ns.SoftRes.session.log
            assert.truthy(log[#log]:find("Pug set to 18814", 1, true))
            assert.is_false(pug.ns.SoftRes:Set("Pug-Realm", { 1 }))
        end)

        it("forfeits the reserves of a player who leaves, and clears it when they come back", function()
            lea.ns.SoftRes:Open(1)
            lea.ns.SoftRes:_take("Pug-Realm", { 17076 })
            members["Pug-Realm"] = nil
            assert.is_true(lea.ns.SoftRes:_check())
            assert.is_number(lea.ns.SoftRes.session.forfeit["Pug-Realm"])
            assert.are.same({}, lea.ns.SoftRes:Reservers(17076))
            assert.is_true(said(lea, "Pug left the group, reserve forfeit"))
            members["Pug-Realm"] = {}
            assert.is_true(lea.ns.SoftRes:_check())
            assert.are.same({ "Pug-Realm" }, lea.ns.SoftRes:Reservers(17076))
        end)

        local function stub(c)
            c.ns.Roll.Group = function() return members end
            c.ns.Roll.MayRun = function(_, key) return members[key] and members[key].lead or false end
        end

        it("keeps every pick through the host's reload and gives a reloading raider the list back", function()
            lea.ns.SoftRes:Open(1)
            world:Advance(5)
            pug.ns.SoftRes:Pick({ 17076 })
            world:Advance(5)
            lea:Reload()
            stub(lea)
            world:Advance(10)
            assert.are.same({ "Pug-Realm" }, lea.ns.SoftRes:Reservers(17076))
            assert.are.equal("Lea-Realm", lea.ns.SoftRes.session.host)
            pug:Reload()
            stub(pug)
            assert.is_nil(pug.ns.SoftRes.session)
            world:Advance(15)
            assert.are.same({ "Pug-Realm" }, pug.ns.SoftRes:Reservers(17076))
            assert.are.same({}, lea.errors)
            assert.are.same({}, pug.errors)
        end)

        it("follows the same host after the lead changes, until the new leader takes the list over", function()
            local ann = helpers.client({ name = "Ann", group = 1 }, world)
            for _, c in ipairs({ lea, pug, ann }) do stub(c) end
            world:Advance(40)
            lea.ns.SoftRes:Open(1)
            world:Advance(5)
            members["Lea-Realm"].lead, members["Ann-Realm"].lead = nil, true
            assert.is_true(pug.ns.SoftRes:Pick({ 17076 }))
            world:Advance(5)
            assert.are.same({ "Pug-Realm" }, ann.ns.SoftRes:Reservers(17076))
            assert.is_false(pug.ns.SoftRes:Take())
            assert.is_true(ann.ns.SoftRes:Take())
            world:Advance(5)
            assert.are.equal("Ann-Realm", lea.ns.SoftRes.session.host)
            assert.are.equal("Ann-Realm", pug.ns.SoftRes.session.host)
            assert.are.same({ "Pug-Realm" }, lea.ns.SoftRes:Reservers(17076))
            assert.is_true(ann.ns.SoftRes:Lock(true))
            world:Advance(5)
            assert.is_true(pug.ns.SoftRes.session.locked)
            assert.is_nil(lea.saved and lea.ns.char.softres)
        end)

        it("hands the list to the new loot master, so a raider who reloads still sees it", function()
            local ann = helpers.client({ name = "Ann", group = 1 }, world)
            for _, c in ipairs({ lea, pug, ann }) do stub(c) end
            local runs = "Lea-Realm"
            for _, c in ipairs({ lea, pug, ann }) do
                c.ns.Roll.MayRun = function(_, key) return key == runs end
            end
            world:Advance(40)
            lea.ns.SoftRes:Open(1)
            world:Advance(5)
            pug.ns.SoftRes:Pick({ 17076 })
            world:Advance(5)
            runs = "Ann-Realm"
            for _, c in ipairs({ lea, pug, ann }) do c:Fire("PARTY_LOOT_METHOD_CHANGED") end
            world:Advance(10)
            assert.are.equal("Ann-Realm", ann.ns.SoftRes.session.host)
            assert.are.equal("Ann-Realm", lea.ns.SoftRes.session.host)
            pug:Reload()
            stub(pug)
            pug.ns.Roll.MayRun = function(_, key) return key == runs end
            world:Advance(15)
            assert.are.same({ "Pug-Realm" }, pug.ns.SoftRes:Reservers(17076))
        end)

        it("lets a raider who reloads follow the same host when the loot master runs no GHOST", function()
            for _, c in ipairs({ lea, pug }) do stub(c) end
            lea.ns.SoftRes:Open(1)
            world:Advance(5)
            pug.ns.SoftRes:Pick({ 17076 })
            world:Advance(5)
            for _, c in ipairs({ lea, pug }) do
                c.ns.Roll.MayRun = function(_, key) return key == "Ann-Realm" end
            end
            pug:Reload()
            stub(pug)
            pug.ns.Roll.MayRun = function(_, key) return key == "Ann-Realm" end
            world:Advance(15)
            assert.are.same({ "Pug-Realm" }, pug.ns.SoftRes:Reservers(17076))
            assert.are.equal("Lea-Realm", pug.ns.SoftRes.session.host)
        end)

        it("tells a player whose pick the host never confirmed", function()
            lea.ns.SoftRes:Open(1)
            world:Advance(5)
            lea:Logout()
            assert.is_true(pug.ns.SoftRes:Pick({ 17076 }))
            assert.is_true(pug.ns.SoftRes:Pending())
            world:Advance(20)
            assert.is_false(pug.ns.SoftRes:Pending())
            local told = false
            for _, line in ipairs(pug.printed) do
                if line:find("Soft reserve not confirmed by Lea", 1, true) then told = true end
            end
            assert.is_true(told)
        end)

        it("sends the list again only when the group's members change", function()
            lea.ns.SoftRes:Open(1)
            world:Advance(5)
            local function states()
                local n = 0
                for _, m in ipairs(helpers.decodeSent(lea)) do
                    if m.t == "SR_STATE" then n = n + 1 end
                end
                return n
            end
            local before = states()
            lea:Fire("GROUP_ROSTER_UPDATE")
            world:Advance(5)
            assert.are.equal(before, states())
            members["Bob-Realm"] = {}
            lea:Fire("GROUP_ROSTER_UPDATE")
            world:Advance(5)
            assert.are.equal(before + 1, states())
        end)

        it("sends nothing of the guild's on the raid channel", function()
            lea.ns.SoftRes:Open(1)
            world:Advance(5)
            for _, m in ipairs(helpers.decodeSent(lea)) do
                if m.channel == "RAID" or m.channel == "PARTY" then
                    assert.is_true(lea.ns.Comm.GROUP[m.t], m.t)
                end
            end
        end)
    end)
    it("lists a raid's known drops by boss, merges the guild's own, and marks unconfirmed ids", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0 }, world)
        world:Advance(30)
        local ns = gm.ns
        local loot = ns.RaidLoot("Onyxia's Lair")
        assert.are.equal("Onyxia", loot[1][1])
        local unsure = {}
        for _, it in ipairs(loot[1][2]) do if it.unconfirmed then unsure[#unsure + 1] = it.id end end
        assert.are.same({}, unsure)
        local hyjal = ns.RaidLoot("Hyjal Summit")
        assert.are.equal("Bandalar", hyjal[1][1])
        unsure = {}
        for _, boss in ipairs(hyjal) do
            for _, it in ipairs(boss[2]) do if it.unconfirmed then unsure[#unsure + 1] = it.id end end
        end
        table.sort(unsure)
        assert.are.same({}, unsure)
        local where = {}
        for _, g in ipairs(hyjal) do
            for _, it in ipairs(g[2]) do where[it.id] = g[1] end
        end
        assert.are.equal("Elder Minderel", where[278323])
        assert.are.equal("Sylvestris Dusksong", where[278499])
        assert.are.equal("Nythus the Dreambound", where[278408])
        assert.are.equal("Council of Thorns", where[278411])
        assert.are.equal("The Wild King", where[278487])
        assert.is_nil(where[279037])
        local barrow = {}
        for _, g in ipairs(ns.RaidLoot("Barrow Deeps")) do
            for _, it in ipairs(g[2]) do barrow[it.id] = g[1] end
        end
        assert.are.equal("Sonya Darkhallow", barrow[279037])
        assert.are.equal("Del'lynar Songwood", barrow[279499])
        assert.are.equal("Ravus and Darlissa", barrow[279498])
        assert.are.equal("Umbrinoth", barrow[278678])
        for _, bosses in pairs(ns.RAID_LOOT) do assert.is_nil(bosses["Boss unknown"]) end
        assert.are.equal("Council of Thorns", where[278458])
        assert.are.equal("The Wild King", where[280208])
        for raid, bosses in pairs(ns.RAID_LOOT) do
            local seen = {}
            for boss, items in pairs(bosses) do
                for _, it in ipairs(items) do
                    assert.is_nil(seen[it[1]], raid .. ": " .. it[2] .. " under " .. boss)
                    seen[it[1]] = boss
                end
            end
        end
        for _, raid in ipairs({ "Barrow Deeps", "Hyjal Summit" }) do
            local trash = {}
            for _, it in ipairs(ns.RAID_LOOT[raid]["Trash"]) do trash[it[1]] = it end
            for _, id in ipairs({ 279296, 279306, 279312, 279318, 279320, 18257, 18259, 18260 }) do
                assert.is_truthy(trash[id], raid .. " " .. id)
            end
            assert.is_nil(trash[279308][3])
        end
        assert.are.equal("Sash of the Broodmother", ns.RaidItemName(278548))
        assert.is_true(ns.Ledger:Add("loot.add", { id = "x1", item = 299999, to = "Gm-Realm",
            boss = "Onyxia", zone = "Onyxia's Lair", how = "won" }))
        local last = ns.RaidLoot("Onyxia's Lair")[1][2]
        assert.are.equal(299999, last[#last].id)
        for raid, bosses in pairs(ns.RAID_LOOT) do
            for boss, items in pairs(bosses) do
                for _, it in ipairs(items) do
                    assert.is_true(type(it[1]) == "number" and type(it[2]) == "string", raid .. " " .. boss)
                end
            end
        end
    end)

    it("reads a typed name with a surname, in any case, as the group member", function()
        local c = helpers.client({ login = false }):Load()
        c.env.GetNormalizedRealmName = function() return nil end
        c.env.GetRealmName = function() return "" end
        c.ns.Roll.Group = function() return { ["Magic Steve"] = {}, ["Eric Pants"] = {} } end
        local S = c.ns.SoftRes
        assert.are.equal("Magic Steve", S._typedKey("Magic Steve"))
        assert.are.equal("Magic Steve", S._typedKey("magic steve"))
        assert.are.equal("Magic Steve", S._typedKey("Magic-Steve"))
        assert.are.equal("Eric Pants", S._typedKey("eric"))
    end)

    it("opens the reserve dialog for a typed full name", function()
        local c = helpers.client({ login = false }):Load()
        c.env.GetNormalizedRealmName = function() return nil end
        c.env.GetRealmName = function() return "" end
        c.ns._playerKey = "Vegas Jacksyn"
        c.ns.PlayerKey = function() return "Vegas Jacksyn" end
        c.ns.Roll.Group = function() return { ["Magic Steve"] = {} } end
        c.ns.SoftRes.session = { host = "Vegas Jacksyn", max = 1, picks = {} }
        local title
        c.ns.UI = c.ns.UI or {}
        c.ns.UI.ReserveDialog = function(t) title = t end
        assert.is_true(c.ns.SoftRes:Slash("set Magic Steve"))
        assert.truthy(title and title:find("Magic Steve", 1, true))
    end)
end)
