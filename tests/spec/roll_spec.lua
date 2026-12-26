local helpers = require("helpers")

describe("Roll", function()
    local ns, Roll
    before_each(function()
        ns = helpers.client({ login = false }):Load().ns
        Roll = ns.Roll
    end)

    it("ranks DKP bids from the highest, an equal bid going to the first", function()
        local ranked = Roll._rankBids({ A = { bid = 30, at = 2 }, B = { bid = 50, at = 3 }, C = { bid = 30, at = 1 } })
        assert.are.equal("B", ranked[1].key)
        assert.are.equal("C", ranked[2].key)
        assert.are.equal(50, ranked[1].bid)
    end)

    it("reads a /roll result", function()
        assert.are.same({ "Ann", 94, 1, 100 }, { Roll._parseRoll("Ann rolls 94 (1-100)") })
        assert.is_nil(Roll._parseRoll("Ann receives loot: something."))
    end)

    it("knows main spec and off spec by the roll's range", function()
        assert.are.equal("ms", Roll._specOf(1, 100))
        assert.are.equal("os", Roll._specOf(1, 99))
        assert.is_nil(Roll._specOf(1, 50))
        assert.is_nil(Roll._specOf(2, 100))
    end)

    it("puts main spec above off spec whatever the roll", function()
        local ranked = Roll._rank({ A = { roll = 99, spec = "os" }, B = { roll = 3, spec = "ms" } }, false)
        assert.are.same({ "B", "A" }, { ranked[1].key, ranked[2].key })
    end)

    it("lets the lowest +1 count win among main spec rolls", function()
        local rolls = { A = { roll = 97, spec = "ms" }, B = { roll = 40, spec = "ms" }, C = { roll = 60, spec = "ms" } }
        local ranked = Roll._rank(rolls, true, { A = 1 })
        assert.are.same({ "C", "B", "A" }, { ranked[1].key, ranked[2].key, ranked[3].key })
        ranked = Roll._rank(rolls, false, { A = 1 })
        assert.are.equal("A", ranked[1].key)
    end)

    it("keeps every ranked roll with the award and reads them back", function()
        local rolls = { ["Ann-Realm"] = { roll = 94, spec = "ms" }, ["Bob-Realm"] = { roll = 50, spec = "os" } }
        local ranked = Roll._rank(rolls, true, { ["Ann-Realm"] = 2 })
        local back = ns.Ledger._rollsOf(Roll._rollsText(ranked))
        assert.are.equal(2, #back)
        assert.are.same({ key = "Ann-Realm", spec = "ms", roll = 94, count = 2 }, back[1])
        assert.are.equal("os", back[2].spec)
        assert.is_nil(Roll._rollsText({}))
    end)

    it("takes one roll in range from each player and keeps the rest aside", function()
        Roll:_begin({ id = "r1", link = "|cffa335ee|Hitem:17076::::|h[Edge]|h|r" }, "Lm-Realm")
        assert.is_true(Roll:_onRoll("Ann-Realm", 50, 1, 100))
        assert.is_false(Roll:_onRoll("Ann-Realm", 90, 1, 100))
        assert.is_false(Roll:_onRoll("Bob-Realm", 12, 1, 20))
        assert.are.equal(1, #Roll:Ranked())
        assert.are.equal(50, Roll:Ranked()[1].roll)
        assert.are.equal(1, #Roll.session.ignored)
        assert.are.same({ n = 1, roll = 90, low = 1, high = 100 }, Roll.session.again["Ann-Realm"])
    end)

    it("counts a roll line that shows only a group member's first name on Forever", function()
        local c = helpers.client({ login = false }):Load()
        c.env.GetNormalizedRealmName = function() return nil end
        c.env.GetRealmName = function() return "" end
        c.env.IsInRaid = function() return false end
        c.env.UnitName = function(unit) if unit == "party1" then return "Magic", "Steve" end end
        c.ns.Roll.Group = function() return { ["Magic Steve"] = {}, ["Eric Pants"] = {} } end
        c.ns.Roll:_begin({ id = "r1", link = "|cffa335ee|Hitem:17076::::|h[Edge]|h|r" }, "Eric Pants")
        c:Fire("CHAT_MSG_SYSTEM", "Magic rolls 50 (1-100)")
        c:Fire("CHAT_MSG_SYSTEM", "Eric-Pants rolls 40 (1-100)")
        local ranked = c.ns.Roll:Ranked()
        assert.are.equal(2, #ranked)
        assert.are.equal("Magic Steve", ranked[1].key)
        assert.are.equal("Eric Pants", ranked[2].key)
    end)
end)

describe("Roll in a raid", function()
    local LINK = "|cffa335ee|Hitem:17076::::|h[Edge]|h|r"
    local world, lea, pug, members

    local function stub(c)
        c.ns.Roll.Group = function() return members end
        c.ns.Roll.MayRun = function(_, key) return members[key] and members[key].lead or false end
    end

    before_each(function()
        world = helpers.world()
        lea = helpers.client({ name = "Lea", group = 1 }, world)
        pug = helpers.client({ name = "Pug", group = 1, guild = false }, world)
        members = { ["Lea-Realm"] = { lead = true }, ["Pug-Realm"] = {}, ["Ann-Realm"] = {} }
        stub(lea)
        stub(pug)
        world:Advance(40)
    end)

    it("gives a raider who reloads the open roll with the rolls so far", function()
        assert.is_true(lea.ns.Roll:Start(LINK))
        world:Advance(2)
        for _, c in ipairs({ lea, pug }) do c:Fire("CHAT_MSG_SYSTEM", "Ann rolls 94 (1-100)") end
        assert.are.equal(1, #pug.ns.Roll:Ranked())
        pug:Reload()
        stub(pug)
        assert.is_nil(pug.ns.Roll.session)
        world:Advance(10)
        local s = pug.ns.Roll.session
        assert.is_not_nil(s)
        assert.are.equal(lea.ns.Roll.session.id, s.id)
        local ranked = pug.ns.Roll:Ranked()
        assert.are.equal(1, #ranked)
        assert.are.equal("Ann-Realm", ranked[1].key)
        assert.are.equal(94, ranked[1].roll)
        assert.is_true(pug.ns.Roll:TimeLeft() <= lea.ns.Roll:TimeLeft() + 1)
    end)

    it("brings back the loot master's open roll after a reload, and drops one from hours ago", function()
        assert.is_true(lea.ns.Roll:Start(LINK))
        world:Advance(2)
        for _, c in ipairs({ lea, pug }) do c:Fire("CHAT_MSG_SYSTEM", "Ann rolls 94 (1-100)") end
        local id = lea.ns.Roll.session.id
        lea:Reload()
        stub(lea)
        world:Advance(10)
        local s = lea.ns.Roll.session
        assert.are.equal(id, s.id)
        assert.are.equal("Lea-Realm", s.lm)
        assert.are.equal(94, lea.ns.Roll:Ranked()[1].roll)
        world:Advance(30)
        assert.is_true(lea.ns.Roll.session.ended)
        lea:Reload()
        stub(lea)
        world:Advance(10)
        assert.is_true(lea.ns.Roll.session.ended)
        assert.is_nil(lea.ns.Roll.session.award)
        assert.is_true(lea.ns.Roll:Award())
        assert.are.equal("Ann-Realm", lea.ns.Roll.session.award.to)
        assert.is_nil(lea.ns.char.roll)
        assert.are.equal(1, #lea.ns.Loot:Pending()[17076])
        lea.ns.Roll:Cancel()
        assert.is_true(lea.ns.Roll:Start(LINK))
        lea:Logout()
        world:Advance(lea.ns.Roll.KEEP + 60)
        lea:Login()
        stub(lea)
        world:Advance(10)
        assert.is_nil(lea.ns.Roll.session)
        assert.is_nil(lea.ns.char.roll)
    end)

    it("ends every copy on the list the loot master awarded from", function()
        lea.ns.Roll:Start(LINK)
        world:Advance(2)
        lea:Fire("CHAT_MSG_SYSTEM", "Ann rolls 94 (1-100)")
        assert.are.equal(0, #pug.ns.Roll:Ranked())
        assert.is_true(lea.ns.Roll:Award("Ann-Realm"))
        world:Advance(3)
        assert.are.equal("Ann-Realm", pug.ns.Roll.session.award.to)
        assert.are.equal(1, #pug.ns.Roll:Ranked())
    end)

    it("counts no roll from a bystander outside the group", function()
        lea.ns.Roll:Start(LINK)
        world:Advance(2)
        lea:Fire("CHAT_MSG_SYSTEM", "Zed rolls 100 (1-100)")
        assert.are.equal(0, #lea.ns.Roll:Ranked())
    end)

    it("is not held up by a roll whose loot master has left", function()
        lea.ns.Roll:Start(LINK)
        world:Advance(2)
        assert.is_true(pug.ns.Roll:Busy())
        members["Lea-Realm"] = nil
        members["Pug-Realm"].lead = true
        assert.is_false(pug.ns.Roll:Busy())
        assert.is_true(lea.ns.Roll:Busy())
    end)

    it("announces in a raid warning when the loot master leads or assists, and in raid chat otherwise", function()
        local function said(kind)
            local n = 0
            for _, line in ipairs(lea.chat) do
                if line.chatType == kind then n = n + 1 end
            end
            return n
        end
        lea.env.UnitIsGroupLeader = function() return true end
        assert.is_true(lea.ns.Roll:Start(LINK))
        world:Advance(1)
        assert.are.equal(1, said("RAID_WARNING"))
        assert.are.equal(0, said("RAID"))
        lea.env.UnitIsGroupLeader = function() return false end
        lea.env.UnitIsGroupAssistant = function() return false end
        assert.is_true(lea.ns.Roll:Award("Ann-Realm"))
        world:Advance(1)
        assert.are.equal(1, said("RAID_WARNING"))
        assert.are.equal(1, said("RAID"))
    end)

    it("counts down the last seconds and waits for the loot master to confirm the top roll", function()
        lea.env.UnitIsGroupLeader = function() return true end
        assert.is_true(lea.ns.Roll:Start(LINK))
        assert.is_truthy(lea.chat[#lea.chat].text:find("30 seconds", 1, true))
        world:Advance(2)
        for _, c in ipairs({ lea, pug }) do
            c:Fire("CHAT_MSG_SYSTEM", "Ann rolls 94 (1-100)")
            c:Fire("CHAT_MSG_SYSTEM", "Pug rolls 99 (1-99)")
        end
        world:Advance(20)
        assert.is_nil(lea.ns.Roll.session.award)
        world:Advance(10)
        local count = {}
        for _, line in ipairs(lea.chat) do
            if line.chatType == "RAID_WARNING" and line.text:match("^%d$") then count[#count + 1] = line.text end
        end
        assert.are.same({ "5", "4", "3", "2", "1" }, count)
        assert.is_nil(lea.ns.Roll.session.award)
        assert.is_truthy(lea.chat[#lea.chat].text:find("rolls closed", 1, true))
        world:Advance(60)
        assert.is_nil(lea.ns.Roll.session.award)
        assert.is_true(pug.ns.Roll.session.ended)
        assert.is_nil(lea.ns.Loot:Pending()[17076])
        assert.is_false(lea.ns.Roll:Start(LINK))
        assert.is_true(lea.ns.Roll:Award())
        world:Advance(1)
        assert.are.equal("Ann-Realm", lea.ns.Roll.session.award.to)
        assert.is_truthy(lea.chat[#lea.chat].text:find("won by", 1, true))
        world:Advance(3)
        assert.are.equal("Ann-Realm", pug.ns.Roll.session.award.to)
    end)

    it("leaves a tie at the top to the loot master", function()
        assert.is_true(lea.ns.Roll:Start(LINK))
        world:Advance(2)
        lea:Fire("CHAT_MSG_SYSTEM", "Ann rolls 50 (1-100)")
        lea:Fire("CHAT_MSG_SYSTEM", "Pug rolls 50 (1-100)")
        world:Advance(35)
        assert.is_nil(lea.ns.Roll.session.award)
        assert.is_truthy(lea.chat[#lea.chat].text:find("tie between", 1, true))
        assert.is_true(lea.ns.Roll:Busy())
    end)

    it("breaks a tie with a roll only the tied players can win and records the first rolls", function()
        local function all(text)
            for _, c in ipairs({ lea, pug }) do c:Fire("CHAT_MSG_SYSTEM", text) end
        end
        lea.ns.Roll:Start(LINK)
        assert.is_false(lea.ns.Roll:TieBreak())
        world:Advance(2)
        all("Ann rolls 77 (1-100)")
        all("Pug rolls 77 (1-100)")
        all("Lea rolls 20 (1-100)")
        world:Advance(35)
        assert.is_false(pug.ns.Roll:TieBreak())
        assert.is_true(lea.ns.Roll:TieBreak())
        world:Advance(2)
        assert.is_truthy(lea.chat[#lea.chat].text:find("GHOST tiebreaker", 1, true))
        assert.is_true(pug.ns.Roll.session.tie)
        world:Advance(20)
        assert.are.same({ "Ann-Realm", "Pug-Realm" }, lea.ns.Roll:Tied())
        assert.is_true(lea.ns.Roll:TieBreak())
        world:Advance(2)
        all("Lea rolls 100 (1-100)")
        all("Ann rolls 30 (1-100)")
        lea:Reload()
        stub(lea)
        world:Advance(8)
        all("Pug rolls 31 (1-100)")
        world:Advance(20)
        assert.are.equal(2, #pug.ns.Roll:Ranked())
        assert.are.equal("Pug-Realm", lea.ns.Roll:Winner().key)
        assert.is_nil(lea.ns.Roll.session.award)
        assert.is_true(lea.ns.Roll:Award())
        world:Advance(3)
        assert.is_truthy(lea.chat[#lea.chat].text:find("tiebreaker 31", 1, true))
        assert.are.equal("Pug-Realm", pug.ns.Roll.session.award.to)
        local kept = lea.ns.Loot:Pending()[17076][1]
        assert.are.same({ "Pug-Realm", 77, "ms", 3 }, { kept.to, kept.roll, kept.spec, kept.n })
        assert.are.equal(3, #lea.ns.Ledger._rollsOf(kept.rolls))
    end)

    it("practises a tiebreaker in a test roll", function()
        local before = #helpers.sentTypes(lea)
        lea.ns.Roll:StartTest(LINK, true)
        world:Advance(35)
        assert.are.equal(2, #lea.ns.Roll:Tied())
        assert.is_true(lea.ns.Roll:TieBreak())
        world:Advance(20)
        assert.is_true(lea.ns.Roll.session.test)
        assert.are.equal(2, #lea.ns.Roll:Ranked())
        assert.are.equal(before, #helpers.sentTypes(lea))
    end)

    it("ignores a roll made after a tie was called, on every copy", function()
        assert.is_true(lea.ns.Roll:Start(LINK))
        world:Advance(2)
        for _, c in ipairs({ lea, pug }) do
            c:Fire("CHAT_MSG_SYSTEM", "Ann rolls 77 (1-100)")
            c:Fire("CHAT_MSG_SYSTEM", "Pug rolls 77 (1-100)")
        end
        world:Advance(35)
        assert.is_true(lea.ns.Roll.session.ended)
        assert.is_true(pug.ns.Roll.session.ended)
        for _, c in ipairs({ lea, pug }) do c:Fire("CHAT_MSG_SYSTEM", "Lea rolls 99 (1-100)") end
        assert.is_nil(lea.ns.Roll.session.rolls["Lea-Realm"])
        assert.is_nil(pug.ns.Roll.session.rolls["Lea-Realm"])
        assert.is_false(lea.ns.Roll:Award())
        assert.is_true(lea.ns.Roll:Award("Ann-Realm"))
    end)

    it("counts a roll made in the last second", function()
        assert.is_true(lea.ns.Roll:Start(LINK))
        world:Advance(30.5)
        lea:Fire("CHAT_MSG_SYSTEM", "Ann rolls 12 (1-100)")
        world:Advance(3)
        assert.is_true(lea.ns.Roll.session.ended)
        assert.are.equal("Ann-Realm", lea.ns.Roll:Winner().key)
    end)

    it("tells a raider who reloads after the rolls closed that they are closed", function()
        lea.ns.Roll:Start(LINK)
        world:Advance(2)
        lea:Fire("CHAT_MSG_SYSTEM", "Ann rolls 94 (1-100)")
        world:Advance(35)
        pug:Reload()
        stub(pug)
        world:Advance(10)
        assert.is_true(pug.ns.Roll.session.ended)
    end)

    it("does not start a roll while messages are held", function()
        lea:Fire("ENCOUNTER_START", 1, "Boss", 9, 40)
        assert.is_false(lea.ns.Roll:Start(LINK))
        assert.is_nil(lea.ns.Roll.session)
    end)

    it("runs a test roll on this copy only, sending and recording nothing", function()
        local before = #helpers.sentTypes(lea)
        local loot = 0
        for _ in pairs(lea.ns.Ledger:State().loot) do loot = loot + 1 end
        assert.is_true(lea.ns.Roll:StartTest(LINK))
        world:Advance(8)
        assert.is_nil(pug.ns.Roll.session)
        assert.are.equal(2, #lea.ns.Roll:Ranked())
        assert.is_true(lea.ns.Roll.session.passed["Testrogue"])
        assert.is_false(lea.ns.Roll:Busy())
        assert.is_true(lea.ns.Roll:Answer("ms"))
        assert.are.equal(3, #lea.ns.Roll:Ranked())
        assert.is_true(lea.ns.Roll:Award("Lea-Realm"))
        assert.are.equal("Lea-Realm", lea.ns.Roll.session.award.to)
        lea.ns.Roll:Cancel()
        world:Advance(5)
        assert.are.equal(before, #helpers.sentTypes(lea))
        assert.is_nil(pug.ns.Roll.session)
        local after = 0
        for _ in pairs(lea.ns.Ledger:State().loot) do after = after + 1 end
        assert.are.equal(loot, after)
        assert.is_nil(lea.ns.Loot.pending and lea.ns.Loot.pending[17076])
    end)
end)
