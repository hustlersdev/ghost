local helpers = require("helpers")
local Secret = helpers.Secret

local LINK = "|cffa335ee|Hitem:16800::::::::60:::::|h[Arcanist Boots]|h|r"

describe("Roster", function()
    local R
    before_each(function() R = helpers.client({ login = false }):Load().ns.Roster end)

    describe("keys", function()
        it("adds the realm to a bare name and keeps a full one", function()
            assert.are.equal("Ann-Realm", R._normalizeKey("Ann", "Realm"))
            assert.are.equal("Ann-Far", R._normalizeKey("Ann-Far", "Realm"))
            assert.are.equal("Ann", R._normalizeKey("Ann", nil))
            assert.is_nil(R._normalizeKey("", "Realm"))
            assert.is_nil(R._normalizeKey(5, "Realm"))
        end)

        it("accepts only Name-Realm of a sane length", function()
            assert.is_true(R._isKey("Ann-Realm"))
            assert.is_false(R._isKey("Ann"))
            assert.is_false(R._isKey("-Realm"))
            assert.is_false(R._isKey(string.rep("a", 60) .. "-Realm"))
            assert.is_false(R._isKey(7))
        end)
    end)

    describe("_sanitize", function()
        it("keeps the known fields of a good report", function()
            local clean = R._sanitize({
                key = "Ann-Realm", updated = 100, class = "MAGE", level = 60, ilvl = 61.4, ver = "0.1.0",
                prof = { { name = "Tailoring", skill = 300, max = 300 } }, gear = { [1] = LINK },
                main = "Main-Realm", alts = { "Alt-Realm" }, extra = "dropped",
            })
            assert.are.same({
                key = "Ann-Realm", updated = 100, class = "MAGE", level = 60, ilvl = 61.4, ver = "0.1.0",
                prof = { { name = "Tailoring", skill = 300, max = 300 } }, gear = { [1] = LINK },
                main = "Main-Realm", alts = { "Alt-Realm" },
            }, clean)
        end)

        it("refuses a report without a key or a stamp", function()
            assert.is_nil(R._sanitize(nil))
            assert.is_nil(R._sanitize("text"))
            assert.is_nil(R._sanitize({ key = "bad", updated = 1 }))
            assert.is_nil(R._sanitize({ key = "Ann-Realm" }))
            assert.is_nil(R._sanitize({ key = "Ann-Realm", updated = -1 }))
            assert.is_nil(R._sanitize({ key = "Ann-Realm", updated = 0 / 0 }))
        end)

        it("drops fields with the wrong type or shape", function()
            local clean = R._sanitize({
                key = "Ann-Realm", updated = 1, class = "mage<script>", level = 999, ilvl = "61", ver = {},
                prof = { "x", { name = string.rep("n", 50) }, { name = "Mining", skill = 5000 } },
                gear = { [1] = "not a link", [2] = LINK, [25] = LINK },
                main = "Ann-Realm", alts = { "nope", "Alt-Realm", 5 },
            })
            assert.is_nil(clean.class)
            assert.is_nil(clean.level)
            assert.is_nil(clean.ilvl)
            assert.is_nil(clean.ver)
            assert.are.same({ { name = "Mining" } }, clean.prof)
            assert.are.same({ [2] = LINK }, clean.gear)
            assert.is_nil(clean.main)
            assert.are.same({ "Alt-Realm" }, clean.alts)
        end)

        it("caps the lists a report may carry", function()
            local prof, alts = {}, {}
            for i = 1, 20 do prof[i] = { name = "P" .. i } end
            for i = 1, 50 do alts[i] = "Alt" .. i .. "-Realm" end
            local clean = R._sanitize({ key = "Ann-Realm", updated = 1, prof = prof, alts = alts })
            assert.are.equal(8, #clean.prof)
            assert.are.equal(30, #clean.alts)
        end)
    end)

    describe("_merge", function()
        local NOW = 1000

        it("takes a direct report over an older or relayed one", function()
            assert.are.equal(10, R._merge(nil, { updated = 10 }, true, NOW).updated)
            assert.is_not_nil(R._merge({ updated = 5 }, { updated = 10 }, true, NOW))
            local m = R._merge({ updated = 50, relayed = true }, { updated = 10 }, true, NOW)
            assert.is_not_nil(m)
            assert.is_nil(m.relayed)
        end)

        it("keeps a direct report against a direct one that is not newer", function()
            assert.is_nil(R._merge({ updated = 10 }, { updated = 10 }, true, NOW))
            assert.is_nil(R._merge({ updated = 10 }, { updated = 9 }, true, NOW))
        end)

        it("takes a relayed report only when it is strictly newer, and marks it", function()
            local m = R._merge(nil, { updated = 10 }, false, NOW)
            assert.is_true(m.relayed)
            assert.is_nil(R._merge({ updated = 10 }, { updated = 10 }, false, NOW))
            assert.is_nil(R._merge({ updated = 10 }, { updated = 5 }, false, NOW))
            assert.is_true(R._merge({ updated = 10 }, { updated = 11 }, false, NOW).relayed)
        end)

        it("refuses a stamp too far in the future and anything without a stamp", function()
            assert.is_nil(R._merge(nil, { updated = NOW + R.MAX_FUTURE + 1 }, true, NOW))
            assert.is_not_nil(R._merge(nil, { updated = NOW + R.MAX_FUTURE }, true, NOW))
            assert.is_nil(R._merge(nil, { updated = "10" }, true, NOW))
            assert.is_nil(R._merge(nil, nil, true, NOW))
        end)
    end)

    describe("digests", function()
        it("maps each key to its stamp", function()
            assert.are.same({ ["A-R"] = 5, ["B-R"] = 7 },
                R._digest({ ["A-R"] = { updated = 5 }, ["B-R"] = { updated = 7 }, ["C-R"] = {} }))
        end)

        it("cleans a digest from another player", function()
            assert.are.same({}, R._cleanDigest("text"))
            assert.are.same({ ["A-R"] = 5 }, R._cleanDigest({ ["A-R"] = 5, bad = 1, ["B-R"] = "7" }))
            local huge = {}
            for i = 1, R.MAX_DIGEST + 100 do huge["M" .. i .. "-R"] = i end
            local n = 0
            for _ in pairs(R._cleanDigest(huge)) do n = n + 1 end
            assert.are.equal(R.MAX_DIGEST, n)
        end)

        it("lists what is newer here, newest first", function()
            local reports = { ["A-R"] = { updated = 5 }, ["B-R"] = { updated = 7 }, ["C-R"] = { updated = 9 } }
            local keys, newest = R._newerThan(reports, { ["A-R"] = 5, ["B-R"] = 3 })
            assert.are.same({ "C-R", "B-R" }, keys)
            assert.are.equal(9, newest)
            keys, newest = R._newerThan(reports, { ["A-R"] = 5, ["B-R"] = 7, ["C-R"] = 9 })
            assert.are.same({}, keys)
            assert.are.equal(0, newest)
        end)
    end)

    describe("reading the game's roster", function()
        it("turns last-online parts into seconds", function()
            assert.is_nil(R._lastOnlineSeconds())
            assert.are.equal(3 * 3600, R._lastOnlineSeconds(0, 0, 0, 3))
            assert.are.equal((365 + 30 + 2) * 86400, R._lastOnlineSeconds(1, 1, 2, 0))
        end)

        it("makes a row from GetGuildRosterInfo's values", function()
            local row = R._rowFromRoster("Realm", "Bob", "Officer", 1, 60, "Warrior", "Orgrimmar", "tank",
                "officer only", true, 0, "WARRIOR")
            assert.are.same({
                key = "Bob-Realm", name = "Bob", gameName = "Bob", rank = "Officer", rankIndex = 1, level = 60,
                class = "WARRIOR",
                zone = "Orgrimmar", note = "tank", officerNote = "officer only", online = true,
            }, row)
            assert.are.equal("Bob-Far", R._rowFromRoster("Realm", "Bob-Far").key)
            assert.are.equal("", R._rowFromRoster("Realm", "Bob").note)
            assert.is_nil(R._rowFromRoster("Realm", "Bob", nil, nil, nil, nil, "").zone)
        end)

        it("skips a row whose name is secret", function()
            assert.is_nil(R._rowFromRoster("Realm", Secret.new(), "Officer", 1, 60))
            assert.is_nil(R._rowFromRoster("Realm", nil))
        end)
    end)

    describe("_applyScan", function()
        local function row(key, extra)
            local r = { key = key, name = key:match("^[^-]+"), rank = "Member", rankIndex = 2, level = 60,
                class = "MAGE", note = "", online = false }
            for k, v in pairs(extra or {}) do r[k] = v end
            return r
        end

        it("adds new members and leaves live facts out of the saved list", function()
            local members = {}
            assert.is_true(R._applyScan(members, { row("Ann-R", { online = true, zone = "Z", officerNote = "x" }) },
                true, 100))
            assert.are.same({ name = "Ann", rank = "Member", rankIndex = 2, level = 60, class = "MAGE", note = "",
                lastOnlineAt = 100 }, members["Ann-R"])
        end)

        it("reports no change for the same scan twice", function()
            local members = {}
            R._applyScan(members, { row("Ann-R") }, true, 100)
            assert.is_false(R._applyScan(members, { row("Ann-R") }, true, 200))
        end)

        it("marks a missing member as left only on a complete scan, and back when they return", function()
            local members = {}
            R._applyScan(members, { row("Ann-R"), row("Bob-R") }, true, 100)
            assert.is_false(R._applyScan(members, { row("Ann-R") }, false, 200))
            assert.is_nil(members["Bob-R"].left)
            assert.is_true(R._applyScan(members, { row("Ann-R") }, true, 300))
            assert.is_true(members["Bob-R"].left)
            assert.are.equal(300, members["Bob-R"].leftAt)
            assert.is_true(R._applyScan(members, { row("Ann-R"), row("Bob-R") }, true, 400))
            assert.is_nil(members["Bob-R"].left)
        end)

        it("dates a join only after the first scan, and again when a member comes back", function()
            local members = {}
            R._applyScan(members, { row("Ann-R") }, true, 100)
            assert.is_nil(members["Ann-R"].joinedAt)
            R._applyScan(members, { row("Ann-R"), row("Bob-R") }, true, 200)
            assert.are.equal(200, members["Bob-R"].joinedAt)
            R._applyScan(members, { row("Ann-R") }, true, 300)
            R._applyScan(members, { row("Ann-R"), row("Bob-R") }, true, 400)
            assert.are.equal(400, members["Bob-R"].joinedAt)
        end)

        it("does not mark everyone left on an empty scan", function()
            local members = {}
            R._applyScan(members, { row("Ann-R") }, true, 100)
            R._applyScan(members, {}, true, 200)
            assert.is_nil(members["Ann-R"].left)
        end)

        it("works out when an offline member was last seen", function()
            local members = {}
            R._applyScan(members, { row("Ann-R", { lastOnline = 3600 }) }, true, 10000)
            assert.are.equal(6400, members["Ann-R"].lastOnlineAt)
        end)
    end)

    describe("_buildRecord", function()
        local member = { name = "Ann", class = "MAGE", level = 60, rank = "Member", rankIndex = 2, note = "n",
            lastOnlineAt = 900 }

        it("fills the record the UI reads", function()
            local report = { key = "Ann-Realm", ver = "0.1.0", ilvl = 61.4, gear = { [1] = LINK }, main = "M-Realm",
                updated = 800, prof = { { name = "Tailoring", skill = 300, max = 300 } } }
            local r = R._buildRecord("Ann-Realm", member, { online = true, zone = "Z", officerNote = "o" }, report,
                false, 1000)
            assert.are.equal("Ann", r.name)
            assert.is_true(r.online)
            assert.are.equal("Z", r.zone)
            assert.is_nil(r.officerNote)
            assert.is_nil(r.lastOnline)
            assert.is_true(r.hasGhost)
            assert.are.equal("0.1.0", r.ghostVersion)
            assert.are.equal("M-Realm", r.mainKey)
            assert.are.same({ { name = "Tailoring", skill = 300, max = 300 } }, r.professions)
            assert.are.equal(800, r.updated)
        end)

        it("shows officer notes only to an officer", function()
            local live = { online = true, officerNote = "o" }
            assert.are.equal("o", R._buildRecord("Ann-Realm", member, live, nil, true, 1000).officerNote)
            assert.is_nil(R._buildRecord("Ann-Realm", member, live, nil, false, 1000).officerNote)
        end)

        it("gives an offline member a last-online time and no zone", function()
            local r = R._buildRecord("Ann-Realm", member, { online = false, zone = "Z" }, nil, false, 1000)
            assert.are.equal(100, r.lastOnline)
            assert.is_nil(r.zone)
            assert.is_false(r.hasGhost)
        end)

        it("falls back to the report for class and level", function()
            local r = R._buildRecord("New-Realm", nil, nil, { class = "PRIEST", level = 42 }, false, 1000)
            assert.are.equal("New", r.name)
            assert.are.equal("PRIEST", r.class)
            assert.are.equal(42, r.level)
        end)
    end)

    describe("the guild event log", function()
        local H = 3600

        it("reads joins, leaves and removals with their times, and who invited each new member", function()
            local events = R._readEventLog({
                { "invite", "Ann", "Cid", nil, 0, 0, 0, 2 },
                { "join", "Cid", nil, nil, 0, 0, 0, 2 },
                { "quit", "Bob", nil, nil, 0, 0, 1, 0 },
                { "remove", "Ann", "Dee", nil, 0, 1, 0, 0 },
                { "promote", "Ann", "Cid", "Officer", 0, 0, 0, 1 },
            }, "Realm", 10000000)
            assert.are.same({
                { kind = "joined", key = "Cid-Realm", by = "Ann-Realm", at = 10000000 - 2 * H },
                { kind = "left", key = "Bob-Realm", at = 10000000 - 24 * H },
                { kind = "removed", key = "Dee-Realm", by = "Ann-Realm", at = 10000000 - 30 * 24 * H },
            }, events)
        end)

        it("takes the latest invite before a join, and none after it", function()
            local events = R._readEventLog({
                { "invite", "Ann", "Cid", nil, 0, 0, 5, 0 },
                { "invite", "Bob", "Cid", nil, 0, 0, 1, 0 },
                { "join", "Cid", nil, nil, 0, 0, 1, 0 },
                { "join", "Dee", nil, nil, 0, 0, 3, 0 },
                { "invite", "Ann", "Dee", nil, 0, 0, 1, 0 },
            }, "Realm", 10000000)
            assert.are.equal("Bob-Realm", events[1].by)
            assert.is_nil(events[2].by)
        end)

        it("fills in the inviter on a join already kept", function()
            local kept = { { kind = "joined", key = "Cid-Realm", at = 1000 * H } }
            assert.is_true(R._mergeEvents(kept, { { kind = "joined", key = "Cid-Realm", by = "Ann-Realm",
                at = 1000 * H } }))
            assert.are.equal("Ann-Realm", kept[1].by)
        end)

        it("records an invite from the inviter at once, and from an officer after a wait", function()
            local events = { { kind = "joined", key = "Cid-Realm", by = "Me-Realm", at = 1000 },
                { kind = "joined", key = "Dee-Realm", by = "Ann-Realm", at = 1000 },
                { kind = "joined", key = "Old-Realm", by = "Ann-Realm", at = 1000 } }
            local members = { ["Cid-Realm"] = {}, ["Dee-Realm"] = {}, ["Old-Realm"] = { left = true } }
            local none = function() return nil end
            local mine = R._inviterWrites(events, members, none, "Me-Realm", false, 1100)
            assert.are.same({ { "inviter", { m = "Cid-Realm", by = "Me-Realm", at = 1000 } } }, mine)
            assert.are.equal(1, #R._inviterWrites(events, members, none, "Me-Realm", true, 1100))
            assert.are.equal(2, #R._inviterWrites(events, members, none, "Me-Realm", true, 1000 + 2 * H))
            local known = function() return "Me-Realm", 1000 end
            assert.are.equal(0, #R._inviterWrites(events, members, known, "Me-Realm", false, 1100))
        end)

        it("waits a random moment and checks again before an officer records someone else's invite", function()
            local world = helpers.world()
            local c = helpers.client({ name = "Off", rankIndex = 1 }, world)
            helpers.client({ name = "Cid", rankIndex = 5 }, world)
            world:Advance(60)
            local Rc, L = c.ns.Roster, c.ns.Ledger
            local guild = c.ns:GuildData()
            local at = L:Now() - 2 * H
            table.insert(guild.events, { kind = "joined", key = "Cid-Realm", by = "Ann-Realm", at = at })
            Rc:RecordInviters(guild)
            assert.is_nil(L:InviterOf("Cid-Realm"))
            world:Advance(Rc.INVITER_DELAY_MAX + 1)
            assert.are.equal("Ann-Realm", (L:InviterOf("Cid-Realm")))
        end)

        it("lets a guildmate relay an inviter's own record, but holds one written for someone else", function()
            local L = helpers.client({ login = false }):Load().ns.Ledger
            local d = { m = "Cid-Realm", by = "Ann-Realm" }
            assert.is_true(L._relayable({ a = "Ann-Realm", k = "inviter", d = d }))
            assert.is_false(L._relayable({ a = "Bob-Realm", k = "inviter", d = d }))
        end)

        it("spots the guild join line", function()
            _G.ERR_GUILD_JOIN_S = "%s has joined the guild."
            assert.is_true(R._isJoinLine("Cid has joined the guild."))
            assert.is_false(R._isJoinLine("Cid has left the guild."))
            _G.ERR_GUILD_JOIN_S = nil
        end)

        it("keeps an event once when the log is read again an hour later", function()
            local kept = {}
            assert.is_true(R._mergeEvents(kept, { { kind = "joined", key = "Cid-Realm", at = 1000 * H } }))
            assert.is_false(R._mergeEvents(kept, { { kind = "joined", key = "Cid-Realm", at = 1001 * H } }))
            assert.are.equal(1, #kept)
            assert.is_true(R._mergeEvents(kept, { { kind = "left", key = "Cid-Realm", at = 1005 * H },
                { kind = "joined", key = "Cid-Realm", at = 1100 * H } }))
            assert.are.same({ 1100 * H, 1005 * H, 1000 * H }, { kept[1].at, kept[2].at, kept[3].at })
        end)

        it("is read at login and gives the Overview its joins and leaves", function()
            local world = helpers.world()
            world:AddMember(helpers.GUILD, { name = "Ann-Realm", class = "MAGE" })
            world:Guild(helpers.GUILD).events = { { "join", "Ann", nil, nil, 0, 0, 2, 0 },
                { "quit", "Old", nil, nil, 0, 0, 3, 0 } }
            local c = helpers.client({ name = "Me", skipUI = false, allowMissing = true }, world)
            world:Advance(2)
            local events = c.ns.Roster:Events(world:ServerTime() - 7 * 86400)
            assert.are.equal(2, #events)
            assert.are.equal("Ann-Realm", events[1].key)
            assert.are.equal("left", events[2].kind)
            c.ns.UI:Toggle("overview")
            world:Advance(1)
            assert.are.same({}, c.errors)
        end)

        it("shares who invited a member through the ledger when the inviter reads the log", function()
            local world = helpers.world()
            world:AddMember(helpers.GUILD, { name = "Ann-Realm", class = "MAGE" })
            world:Guild(helpers.GUILD).events = { { "invite", "Me", "Ann", nil, 0, 0, 0, 1 },
                { "join", "Ann", nil, nil, 0, 0, 0, 1 } }
            local c = helpers.client({ name = "Me", skipUI = false, allowMissing = true }, world)
            local other = helpers.client({ name = "Bob", allowMissing = true }, world)
            world:Advance(5)
            assert.are.equal("Me-Realm", c.ns.Ledger:InviterOf("Ann-Realm"))
            assert.are.equal("Me-Realm", other.ns.Ledger:InviterOf("Ann-Realm"))
            assert.are.equal("Me-Realm", other.ns.Roster:InviterOf("Ann-Realm"))
            assert.are.same({}, c.errors)
        end)
    end)

    describe("in a client", function()
        local function guildWorld()
            local world = helpers.world()
            world:AddMember(helpers.GUILD, { name = "Ann-Realm", rankIndex = 1, class = "MAGE", note = "healer",
                officerNote = "promote", online = true, zone = "Orgrimmar" })
            world:AddMember(helpers.GUILD, { name = "Bob-Realm", class = "ROGUE", lastOnline = 86400 })
            return world
        end

        it("lists everyone in the guild after a scan", function()
            local world = guildWorld()
            local c = helpers.client({ name = "Me" }, world)
            world:Advance(2)
            local byKey = {}
            for _, r in ipairs(c.ns.Roster:GetMembers()) do byKey[r.key] = r end
            assert.is_not_nil(byKey["Me-Realm"])
            assert.are.equal("healer", byKey["Ann-Realm"].note)
            assert.is_true(byKey["Ann-Realm"].online)
            assert.are.equal("Orgrimmar", byKey["Ann-Realm"].zone)
            assert.is_false(byKey["Bob-Realm"].online)
            assert.is_true(byKey["Bob-Realm"].lastOnline >= 86400 and byKey["Bob-Realm"].lastOnline < 86410)
            assert.is_nil(byKey["Ann-Realm"].officerNote)
            assert.is_false(c.ns.Roster:IsOfficer())
            assert.are.same({}, c.errors)
        end)

        it("shows officer notes to an officer and never saves them", function()
            local world = guildWorld()
            local c = helpers.client({ name = "Me", officer = true }, world)
            world:Advance(2)
            assert.is_true(c.ns.Roster:IsOfficer())
            assert.are.equal("promote", c.ns.Roster:Get("Ann-Realm").officerNote)
            c:Save()
            local saved = c.saved.GHOSTDB.guilds[c.ns:GuildKey()].members["Ann-Realm"]
            assert.is_nil(saved.officerNote)
        end)

        it("fires ROSTER_UPDATED once for a burst of changes", function()
            local world = guildWorld()
            local c = helpers.client({ name = "Me" }, world)
            world:Advance(2)
            local owner, n = {}, 0
            c.ns.RegisterCallback(owner, "ROSTER_UPDATED", function() n = n + 1 end)
            for i = 1, 5 do
                c.ns.Roster:Accept(helpers.report("M" .. i .. "-Realm", world:ServerTime()), true)
            end
            world:Advance(1)
            assert.are.equal(1, n)
        end)

        it("marks a member who left the guild and can still list them", function()
            local world = guildWorld()
            local c = helpers.client({ name = "Me" }, world)
            world:Advance(2)
            world:RemoveMember(helpers.GUILD, "Bob-Realm")
            c.ns.Roster:RequestRoster()
            world:Advance(2)
            local present, all = c.ns.Roster:GetMembers(), c.ns.Roster:GetMembers(true)
            assert.are.equal(#all - 1, #present)
            assert.is_true(c.ns.Roster:Get("Bob-Realm").left)
        end)

        it("accepts a REPORT only from the member it describes", function()
            local c, world = helpers.client({ name = "Me" })
            local now = world:ServerTime()
            c.ns.Comm:Receive(helpers.envelope(c, "REPORT", helpers.report("Ann-Realm", now)), "GUILD", "Bob")
            assert.is_nil(c.ns.Roster:Get("Ann-Realm"))
            c.ns.Comm:Receive(helpers.envelope(c, "REPORT", helpers.report("Ann-Realm", now)), "GUILD", "Ann")
            local r = c.ns.Roster:Get("Ann-Realm")
            assert.is_true(r.hasGhost)
            assert.is_nil(r.relayed)
        end)

        it("returns nothing outside a guild", function()
            local c = helpers.client({ noGuild = true })
            assert.are.same({}, c.ns.Roster:GetMembers())
            assert.is_nil(c.ns.Roster:Get("Ann-Realm"))
            assert.is_false(c.ns.Roster:Accept(helpers.report("Ann-Realm", 1), true))
        end)

        it("keeps the reports across a reload", function()
            local c, world = helpers.client({ name = "Me" })
            c.ns.Roster:Accept(helpers.report("Ann-Realm", world:ServerTime(), { ilvl = 55 }), true)
            c:Reload()
            assert.are.equal(55, c.ns.Roster:Get("Ann-Realm").ilvl)
        end)
    end)

    it("keeps a member who left long ago, trimming their report to what boards need", function()
        local members = { ["Old-Realm"] = { left = true, leftAt = 100 }, ["New-Realm"] = { left = true, leftAt = 900 },
            ["Here-Realm"] = {} }
        local gear = { [1] = "|Hitem:1|h" }
        local reports = { ["Old-Realm"] = { key = "Old-Realm", updated = 5, class = "MAGE", ms = { 1 }, gear = gear },
            ["New-Realm"] = { gear = gear }, ["Here-Realm"] = { gear = gear } }
        assert.is_true(R._expire(members, reports, 1000, 500))
        assert.is_not_nil(members["Old-Realm"])
        assert.are.same({ key = "Old-Realm", updated = 5, class = "MAGE", ms = { 1 } }, reports["Old-Realm"])
        assert.are.equal(gear, reports["New-Realm"].gear)
        assert.are.equal(gear, reports["Here-Realm"].gear)
        assert.is_false(R._expire(members, reports, 1000, 500))
    end)
end)
