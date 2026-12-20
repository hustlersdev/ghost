local helpers = require("helpers")

local RANKS = { ["Gm-Realm"] = 0, ["Off-Realm"] = 1 }
local function isOfficer(key) return RANKS[key] or 2 end

describe("Membership history", function()
    local L
    before_each(function() L = helpers.client({ login = false }):Load().ns.Ledger end)

    local seq = 0
    local function entry(a, t, k, d)
        seq = seq + 1
        return L._clean({ a = a, s = seq, t = t, k = k, d = d })
    end

    describe("on a team", function()
        local DAY = 86400
        local at = 20000 * DAY + 20 * 3600

        local function night()
            return {
                entry("Gm-Realm", at - 9 * DAY, "team.create", { id = "t1", name = "Core", size = 20,
                    leader = "Lea-Realm" }),
                entry("Lea-Realm", at - 9 * DAY + 1, "team.member", { id = "t1", m = "Ann-Realm", op = "add" }),
                entry("Lea-Realm", at - 9 * DAY + 2, "team.member", { id = "t1", m = "Bob-Realm", op = "add" }),
                entry("Gm-Realm", at - 9 * DAY + 3, "event.create", { id = "e1", name = "Raid", at = at,
                    team = "t1" }),
                entry("Gm-Realm", at - 8 * DAY, "loot.rule", { rule = "dkp" }),
                entry("Gm-Realm", at - 8 * DAY, "guild.set", { dkpKill = 0, dkpPresent = 5, dkpAbsent = -10 }),
                entry("Lea-Realm", at - 600, "run.start", { ev = "e1" }),
                entry("Lea-Realm", at + 60, "run.seen", { ev = "e1", seen = { ["Ann-Realm"] = 0 } }),
            }
        end

        it("does not mark a member added ten days after a night absent, nor take their DKP", function()
            local list = night()
            list[#list + 1] = entry("Lea-Realm", at + 10 * DAY, "team.member", { id = "t1", m = "Cat-Realm",
                op = "add" })
            local s = L._replay(list, isOfficer)
            local marks = L._marks(s, "e1")
            assert.is_nil(marks["Cat-Realm"])
            assert.are.equal("absent", marks["Bob-Realm"].mark)
            assert.is_nil(L._dkp(s)["Cat-Realm"])
            assert.are.same({ 0, 0 }, { L._attendance(s, "Cat-Realm", "t1") })
        end)

        it("keeps the absences of a member benched later", function()
            local list = night()
            list[#list + 1] = entry("Lea-Realm", at + 2 * DAY, "team.member", { id = "t1", m = "Bob-Realm",
                op = "status", status = "bench" })
            local s = L._replay(list, isOfficer)
            assert.are.equal("absent", L._marks(s, "e1")["Bob-Realm"].mark)
            assert.are.equal(-10, L._dkp(s)["Bob-Realm"])
        end)

        it("judges a bench mark by the standing at the night's start", function()
            local list = night()
            list[#list + 1] = entry("Lea-Realm", at - 2 * DAY, "team.member", { id = "t1", m = "Bob-Realm",
                op = "status", status = "bench" })
            list[#list + 1] = entry("Lea-Realm", at + DAY, "team.member", { id = "t1", m = "Bob-Realm",
                op = "status", status = "active" })
            local s = L._replay(list, isOfficer)
            assert.are.equal("bench", L._marks(s, "e1")["Bob-Realm"].mark)
        end)

        it("keeps a removed member's past marks and loot", function()
            local list = night()
            list[#list + 1] = entry("Lea-Realm", at + 3600, "loot.add", { id = "l1", item = 1, to = "Ann-Realm",
                ev = "e1" })
            list[#list + 1] = entry("Lea-Realm", at + 3 * DAY, "team.member", { id = "t1", m = "Ann-Realm",
                op = "remove" })
            list[#list + 1] = entry("Lea-Realm", at + 3 * DAY + 1, "team.member", { id = "t1", m = "Bob-Realm",
                op = "remove" })
            local s = L._replay(list, isOfficer)
            local marks = L._marks(s, "e1")
            assert.are.equal("present", marks["Ann-Realm"].mark)
            assert.are.equal("absent", marks["Bob-Realm"].mark)
            assert.are.same({ 0, 1 }, { L._attendance(s, "Bob-Realm", "t1") })
            assert.are.equal(-10, L._dkp(s)["Bob-Realm"])
            assert.are.equal("Ann-Realm", s.loot.l1.to)
        end)

        it("keeps each add and remove made in one day", function()
            local list = night()
            for i = 1, 2 do
                list[#list + 1] = entry("Lea-Realm", at + DAY + i * 10, "team.member", { id = "t1", m = "Cat-Realm",
                    op = "add" })
                list[#list + 1] = entry("Lea-Realm", at + DAY + i * 10 + 5, "team.member", { id = "t1",
                    m = "Cat-Realm", op = "remove" })
            end
            local s = L._replay(list, isOfficer)
            assert.are.equal(2, #s.teams.t1.spans["Cat-Realm"])
            assert.is_nil(s.teams.t1.members["Cat-Realm"])
            assert.is_nil(L._standingAt(s.teams.t1, "Cat-Realm", at + DAY + 18))
            assert.are.equal("active", L._standingAt(s.teams.t1, "Cat-Realm", at + DAY + 22))
        end)
    end)

    describe("in the guild", function()
        local R

        before_each(function()
            R = helpers.client({ login = false }):Load().ns.Roster
            _G.ERR_GUILD_JOIN_S = "%s has joined the guild."
            _G.ERR_GUILD_LEAVE_S = "%s has left the guild."
            _G.ERR_GUILD_REMOVE_SS = "%s has been kicked out of the guild by %s."
        end)

        after_each(function()
            _G.ERR_GUILD_JOIN_S, _G.ERR_GUILD_LEAVE_S, _G.ERR_GUILD_REMOVE_SS = nil, nil, nil
        end)

        it("reads joins, leaves and kicks from the system lines", function()
            assert.are.same({ "join", "Cid" }, { R._systemMove("Cid has joined the guild.") })
            assert.are.same({ "left", "Cid" }, { R._systemMove("Cid has left the guild.") })
            assert.are.same({ "left", "Cid", "Gm" }, { R._systemMove("Cid has been kicked out of the guild by Gm.") })
            assert.is_nil(R._systemMove("Cid has come online."))
        end)

        it("records four moves when a member is kicked and invited back twice in one day", function()
            local members = { ["Cid-Realm"] = { rank = "Raider", rankIndex = 3 } }
            assert.is_true(R._witness(members, "Cid-Realm", "left", 1000, "Gm-Realm"))
            assert.is_true(R._witness(members, "Cid-Realm", "join", 1060))
            assert.is_false(R._witness(members, "Cid-Realm", "join", 1061))
            assert.is_true(R._witness(members, "Cid-Realm", "left", 2000, "Gm-Realm"))
            assert.is_true(R._witness(members, "Cid-Realm", "join", 2030))
            local moves = members["Cid-Realm"].moves
            assert.are.equal(4, #moves)
            assert.are.same({ k = "left", at = 1000, by = "Gm-Realm", rank = "Raider", ri = 3 }, moves[1])
            assert.are.equal("join", moves[4].k)
        end)

        it("holds a scan that has not caught up with a system line", function()
            local members = { ["Cid-Realm"] = { rank = "Raider", rankIndex = 3 }, ["Ann-Realm"] = {} }
            R._witness(members, "Cid-Realm", "left", 1000)
            local rows = { { key = "Cid-Realm", name = "Cid", rank = "Raider" }, { key = "Ann-Realm", name = "Ann" } }
            R._applyScan(members, rows, true, 1005)
            assert.is_true(members["Cid-Realm"].left)
            R._applyScan(members, { { key = "Ann-Realm", name = "Ann" } }, true, 1060)
            assert.are.equal(1, #members["Cid-Realm"].moves)
            R._applyScan(members, rows, true, 1200)
            assert.is_nil(members["Cid-Realm"].left)
            assert.are.equal(2, #members["Cid-Realm"].moves)
        end)

        it("records a leave from a scan with the rank held before", function()
            local members = { ["Cid-Realm"] = { rank = "Officer", rankIndex = 1 }, ["Ann-Realm"] = {} }
            R._applyScan(members, { { key = "Ann-Realm", name = "Ann" } }, true, 5000)
            local mv = members["Cid-Realm"].moves[1]
            assert.are.same({ "left", "Officer", 1 }, { mv.k, mv.rank, mv.ri })
        end)

        it("takes a better time for a move seen late from the guild log, and older moves from it too", function()
            local H = 3600
            local m = { moves = { { k = "left", at = 100 * H, scan = true } } }
            local logged = { { k = "join", at = 10 * H }, { k = "left", at = 40 * H, by = "Gm-Realm" } }
            assert.is_true(R._refineMoves(m, logged))
            assert.are.equal(40 * H, m.moves[1].at)
            assert.are.equal("Gm-Realm", m.moves[1].by)
            assert.is_true(R._seedMoves(m, logged))
            assert.are.same({ "join", "left" }, { m.moves[1].k, m.moves[2].k })
            assert.is_true(m.moves[1].log)
            assert.is_false(R._seedMoves(m, logged))
        end)

        it("merges shared and own moves without doubling one seen by both", function()
            local own = { { k = "left", at = 100, rank = "Raider" }, { k = "join", at = 150 } }
            local shared = { { k = "left", at = 99 }, { k = "join", at = 152 }, { k = "left", at = 300 } }
            local out = R._mergeMoves(own, shared, 0)
            assert.are.same({ "left", "join", "left" }, { out[1].k, out[2].k, out[3].k })
            assert.are.equal("Raider", out[1].rank)
        end)

        it("writes only moves the ledger lacks, waits for the guild log on a late one, and skips log ones", function()
            local members = {
                ["Cid-Realm"] = { moves = { { k = "left", at = 100, rank = "Raider", ri = 3, by = "Gm-Realm" },
                    { k = "join", at = 160 } } },
                ["Dee-Realm"] = { moves = { { k = "join", at = 50, log = true },
                    { k = "left", at = 500, scan = true } } },
            }
            local shared = { ["Cid-Realm"] = { { k = "left", at = 101 } } }
            local out = R._moveWrites(members, shared, 400, 0, 700)
            assert.are.same({ { "member.join", { m = "Cid-Realm", at = 160 } } }, out)
            out = R._moveWrites(members, shared, 600, 0, 10000)
            assert.are.equal(2, #out)
            assert.are.equal(2, #R._moveWrites(members, shared, nil, 0, 500 + R.LOG_WAIT))
            assert.are.same({ "member.left", { m = "Dee-Realm", at = 500 } }, out[2])
        end)
    end)

    describe("in the ledger", function()
        it("takes moves from officers only, once each, never relayed", function()
            local moves = {
                entry("Ann-Realm", 100, "member.left", { m = "Cid-Realm" }),
                entry("Off-Realm", 110, "member.left", { m = "Cid-Realm", rank = "Raider", ri = 3, by = "Gm-Realm" }),
                entry("Gm-Realm", 111, "member.left", { m = "Cid-Realm", at = 109 }),
                entry("Gm-Realm", 120, "member.join", { m = "Cid-Realm" }),
                entry("Off-Realm", 130, "member.left", { m = "Cid-Realm", at = 125 }),
                entry("Off-Realm", 140, "member.join", { m = "Cid-Realm" }),
                entry("Off-Realm", 150, "member.join", { m = "Cid-Realm", at = 999 }),
            }
            local s = L._replay(moves, isOfficer)
            local list = s.moves["Cid-Realm"]
            assert.are.equal(4, #list)
            assert.are.same({ k = "left", at = 110, rank = "Raider", ri = 3, by = "Gm-Realm" }, list[1])
            assert.are.same({ "join", "left", "join" }, { list[2].k, list[3].k, list[4].k })
            assert.is_false(L._relayable({ a = "Off-Realm", k = "member.left", d = { m = "Cid-Realm" } }))
            local prov = entry("Off-Realm", 200, "member.left", { m = "Bob-Realm" })
            prov.prov = true
            assert.is_nil(L._replay({ prov }, isOfficer).moves["Bob-Realm"])
        end)

        it("shares a leave and rejoin an officer saw with a member who was offline", function()
            local world = helpers.world()
            world:AddMember(helpers.GUILD, { name = "Cid-Realm", class = "MAGE", rank = "Raider", rankIndex = 2 })
            local off = helpers.client({ name = "Off", rankIndex = 1 }, world)
            world:Advance(10)
            for i = 1, 2 do
                world:RemoveMember(helpers.GUILD, "Cid-Realm")
                off:Fire("CHAT_MSG_SYSTEM", "Cid has been kicked out of the guild by Off.")
                world:Advance(5)
                world:AddMember(helpers.GUILD, { name = "Cid-Realm", class = "MAGE", rankIndex = 2 })
                off:Fire("CHAT_MSG_SYSTEM", "Cid has joined the guild.")
                world:Advance(i == 1 and 40 or 5)
            end
            world:Advance(off.ns.Roster.MOVE_DELAY_MAX + 5)
            local shared = off.ns.Ledger:Moves("Cid-Realm")
            assert.are.equal(4, #shared)
            assert.are.equal("Raider", shared[1].rank)
            assert.are.equal("Off-Realm", shared[1].by)
            local late = helpers.client({ name = "Ann", rankIndex = 3 }, world)
            world:Advance(120)
            assert.are.equal(4, #late.ns.Ledger:Moves("Cid-Realm"))
            assert.are.equal(4, #late.ns.Roster:Moves("Cid-Realm"))
        end)
    end)

    describe("on screen", function()
        local function shown(c, pattern)
            for _, f in ipairs(c.frames) do
                local text = (tostring(f:GetText() or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
                if f.frameType == "FontString" and text:find(pattern) and f:IsVisible() then return f end
            end
        end

        it("lists joins, removals and the rank before in the drawer and on the Officers page", function()
            local world = helpers.world()
            world:AddMember(helpers.GUILD, { name = "Cid-Realm", class = "MAGE", rank = "Raider", rankIndex = 2 })
            local c = helpers.client({ name = "Gm", rankIndex = 0, officer = true, skipUI = false,
                allowMissing = true }, world)
            world:Advance(30)
            c.ns.char.setup = "done"
            world:RemoveMember(helpers.GUILD, "Cid-Realm")
            c:Fire("CHAT_MSG_SYSTEM", "Cid has been kicked out of the guild by Gm.")
            world:Advance(40)
            world:AddMember(helpers.GUILD, { name = "Cid-Realm", class = "MAGE", rankIndex = 2 })
            c:Fire("CHAT_MSG_SYSTEM", "Cid has joined the guild.")
            world:Advance(5)
            local UI = c.ns.UI
            UI:ShowMember("Cid-Realm")
            world:Advance(1)
            assert.is_truthy(shown(c, "^Removed$"))
            assert.is_truthy(shown(c, "^Removed by$"))
            assert.is_truthy(shown(c, "^Previous rank$"))
            assert.is_truthy(shown(c, "^Raider$"))
            UI:ShowOfficersTab("members")
            world:Advance(1)
            assert.is_truthy(shown(c, "^Removed$"))
            assert.is_truthy(shown(c, "^Joined$"))
            assert.are.same({}, c.errors)
        end)
    end)

    describe("after a member left", function()
        it("keeps their loot off the pug list and their scores on the boards", function()
            local world = helpers.world()
            world:AddMember(helpers.GUILD, { name = "Cid-Realm", class = "MAGE" })
            local c = helpers.client({ name = "Me", rankIndex = 1, skipUI = false }, world)
            world:Advance(10)
            local Led, Rc = c.ns.Ledger, c.ns.Roster
            local won = Led:Now() - 60
            local item = { id = "l1", item = 1, to = "Cid-Realm", at = won, how = "won" }
            world:RemoveMember(helpers.GUILD, "Cid-Realm")
            world:Advance(Rc.REFRESH + 5)
            assert.is_true(Rc:HasLeft("Cid-Realm"))
            assert.is_false(c.ns.Loot.IsPugAward(item))
            item.at = Led:Now() + 3600
            assert.is_true(c.ns.Loot.IsPugAward(item))
            local guild = c.ns:GuildData()
            guild.reports["Cid-Realm"] = { key = "Cid-Realm", updated = 1, class = "MAGE", ms = { b = 300 },
                gear = {} }
            guild.members["Cid-Realm"].leftAt = 1
            Rc._expire(guild.members, guild.reports, world:ServerTime(), Rc.LEFT_KEEP)
            assert.is_not_nil(guild.members["Cid-Realm"])
            assert.is_nil(guild.reports["Cid-Realm"].gear)
            local onBoard = false
            for _, e in ipairs(c.ns.Mines:Board("b")) do
                if e.key == "Cid-Realm" then onBoard = true end
            end
            assert.is_true(onBoard)
            assert.are.equal("|cff808080Cid (left)|r", c.ns.UI.BoardName("Cid-Realm"))
        end)

        it("keeps their deathroll standings", function()
            local DR = helpers.client({ login = false }):Load().ns.Deathroll
            local list = DR._standings({ { players = "Cid-Realm,Ann-Realm", pot = 100, kind = "duel" } })
            local keys = {}
            for _, r in ipairs(list) do keys[r.key] = r.wins end
            assert.are.same({ ["Cid-Realm"] = 1, ["Ann-Realm"] = 0 }, keys)
        end)
    end)
end)
