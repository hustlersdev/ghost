local helpers = require("helpers")

describe("Hand-out", function()
    local EDGE = "|cffa335ee|Hitem:17076::::|h[Edge]|h|r"
    local RING = "|cff0070dd|Hitem:18821::::|h[Ring]|h|r"
    local SHARD = "|cff0070dd|Hitem:20725::::|h[Nexus Crystal]|h|r"
    local world, ml, Loot, Handout, slots, given, candidates

    local function lootOf(item)
        local out = {}
        for _, it in pairs(ml.ns.Ledger:State().loot) do
            if it.item == item then out[#out + 1] = it end
        end
        return out
    end

    local function lines(chatType, pattern)
        local out = {}
        for _, line in ipairs(ml.chat) do
            if line.chatType == chatType and (not pattern or line.text:find(pattern, 1, true)) then
                out[#out + 1] = line.text
            end
        end
        return out
    end

    before_each(function()
        world = helpers.world()
        ml = helpers.client({ name = "Ml", rankIndex = 1, group = 1 }, world)
        world:Advance(40)
        Loot, Handout = ml.ns.Loot, ml.ns.Handout
        Loot.IsMasterLooter = function() return true end
        Loot.RunNow = function() return { id = "e1" } end
        ml.ns.Roll.Group = function()
            return { ["Ml-Realm"] = { lead = true, ml = true }, ["Ann-Realm"] = {}, ["Bob-Realm"] = {} }
        end
        slots = { EDGE, RING }
        given, candidates = {}, { "Ml", "Ann", "Bob" }
        ml.env.GetNumLootItems = function() return #slots end
        ml.env.GetLootSlotLink = function(i) return slots[i] end
        ml.env.GetLootThreshold = function() return 3 end
        ml.env.GetLootSourceInfo = function() return "Creature-0-1-2-3-4-5" end
        ml.env.GetMasterLootCandidate = function(_, i) return candidates[i] end
        ml.env.GiveMasterLoot = function(slot, cand)
            given[#given + 1] = { slot = slot, to = candidates[cand] }
            slots[slot] = nil
        end
    end)

    describe("boss loot in raid chat", function()
        local BOSS = "|cffa335ee|Hitem:279493::::|h[Chillhowl's Dominion]|h|r"
        local CLOTH = "|cffffffff|Hitem:14047::::|h[Runecloth]|h|r"

        before_each(function()
            ml.env.IsInRaid = function() return true end
            slots = { BOSS, RING, CLOTH }
        end)

        it("lists everything once, also after a reopen", function()
            ml:Fire("ENCOUNTER_END", 1, "Chillhowl", 1, 25, 1)
            ml:Fire("LOOT_OPENED")
            ml:Fire("LOOT_CLOSED")
            ml:Fire("LOOT_OPENED")
            local got = lines("RAID", "GHOST loot")
            assert.are.same({ "GHOST loot, Chillhowl: " .. BOSS .. " " .. RING .. " " .. CLOTH }, got)
        end)

        it("splits long lists into lines the game accepts", function()
            slots = { BOSS, BOSS, RING, EDGE, CLOTH, RING, EDGE, CLOTH }
            ml:Fire("LOOT_OPENED")
            local got = lines("RAID", "GHOST loot")
            assert.is_true(#got > 1)
            local n = 0
            for _, line in ipairs(got) do
                assert.is_true(#line <= 255)
                for _ in line:gmatch("|Hitem:") do n = n + 1 end
            end
            assert.are.equal(#slots, n)
        end)

        it("stays quiet for trash, for others and when switched off", function()
            slots = { RING, CLOTH }
            ml:Fire("LOOT_OPENED")
            slots = { BOSS }
            Loot.IsMasterLooter = function() return false end
            ml:Fire("LOOT_OPENED")
            Loot.IsMasterLooter = function() return true end
            Handout:SetOn("handPost", false)
            ml:Fire("LOOT_OPENED")
            assert.are.same({}, lines("RAID", "GHOST loot"))
        end)

        it("knows a boss by its rank when the items are new", function()
            slots = { EDGE }
            ml.env.UnitGUID = function() return "Creature-0-1-2-3-4-5" end
            ml.env.UnitClassification = function() return "worldboss" end
            ml:Fire("LOOT_OPENED")
            assert.are.equal(1, #lines("RAID", "GHOST loot"))
        end)

        it("is not taken for a roll call", function()
            assert.is_false(Loot:Announced("GHOST loot: " .. EDGE, "Ml", "CHAT_MSG_RAID"))
            assert.is_true(Loot:Announced(EDGE, "Ml", "CHAT_MSG_RAID"))
        end)
    end)

    describe("the game's Request Roll", function()
        local drop, tied

        local function pick(name, state, roll)
            return { playerName = name, state = state, roll = roll, isSelf = name == "Ml" }
        end

        local function update()
            ml:Fire("LOOT_HISTORY_UPDATE_DROP", 7, 1)
        end

        before_each(function()
            ml.env.IsInRaid = function() return true end
            drop = { lootListKey = 1, itemHyperlink = EDGE, startTime = 5, rollInfos = {} }
            ml.env.C_LootHistory = {
                GetAllEncounterInfos = function() return { { encounterID = 7 } } end,
                GetSortedDropsForEncounter = function() return { drop } end,
            }
            tied = nil
            ml.ns.RegisterCallback({}, "LOOT_TIED", function(_, t) tied = t end)
            ml:Fire("LOOT_OPENED")
            assert.is_true(ml.ns.LootWon:Requested(1))
        end)

        it("waits for every pick, posts the rolls and hands out after a yes", function()
            drop.rollInfos = { pick("Bob", 0), pick("Ann", 4), pick("Ml", 5) }
            update()
            assert.are.equal(0, #ml.ns.LootWon:Waiting())
            drop.rollInfos = { pick("Ann", 3), pick("Bob", 0, 41), pick("Ml", 5) }
            update()
            local offers = ml.ns.LootWon:Waiting()
            assert.are.equal(1, #offers)
            assert.are.same({ "Bob-Realm", 41, "ms" }, { offers[1].to, offers[1].award.roll, offers[1].award.spec })
            assert.are.equal(1, #lines("RAID", "rolls: Bob-Realm Need 41 and 1 more"))
            assert.are.same({}, given)
            assert.is_true(ml.ns.LootWon:Accept(offers[1]))
            assert.are.same({ { slot = 1, to = "Bob" } }, given)
            update()
            assert.are.equal(1, #lines("RAID", "rolls:"))
        end)

        it("does not take a first answer for the whole raid", function()
            drop.rollInfos = { pick("Ann", 3, 12) }
            update()
            assert.are.equal(0, #ml.ns.LootWon:Waiting())
            world:Advance(70)
            assert.are.equal("Ann-Realm", ml.ns.LootWon:Waiting()[1].to)
        end)

        it("reads the results without an update once the time is up", function()
            drop.rollInfos = { pick("Ann", 3, 88), pick("Bob", 3, 12), pick("Ml", 4) }
            world:Advance(70)
            assert.are.equal("Ann-Realm", ml.ns.LootWon:Waiting()[1].to)
        end)

        it("offers a tiebreaker instead of picking between equal rolls", function()
            drop.rollInfos = { pick("Ann", 0, 88), pick("Bob", 0, 88), pick("Ml", 5) }
            update()
            assert.are.equal(0, #ml.ns.LootWon:Waiting())
            assert.are.same({ "Ann-Realm", "Bob-Realm" }, tied.tied)
            assert.is_true(ml.ns.Roll:TieRoll(tied.link, tied.tied, tied.first))
            assert.is_true(ml.ns.Roll.session.tie)
        end)

        it("says so when everyone passed", function()
            drop.rollInfos = { pick("Ann", 5), pick("Bob", 5), pick("Ml", 5) }
            update()
            assert.are.equal(1, #lines("RAID", "everyone passed"))
        end)

        it("tells the loot master when the game gives nothing back", function()
            world:Advance(70)
            assert.is_truthy(ml.printed[#ml.printed]:find("no roll results", 1, true))
            assert.are.equal(0, #ml.ns.char.lootAsked)
        end)

        it("is ignored for anyone but the loot master", function()
            Loot.IsMasterLooter = function() return false end
            assert.is_false(ml.ns.LootWon:Requested(1))
        end)
    end)

    it("sends an awarded corpse item straight to the winner while the corpse is open", function()
        ml:Fire("LOOT_OPENED")
        assert.is_true(Loot:Settle(Loot:IndexOf(17076), "Bob-Realm", { how = "won", roll = 80, spec = "ms" }))
        assert.are.same({ { slot = 1, to = "Bob" } }, given)
        assert.are.equal(0, #Handout:Queue())
        assert.is_truthy(Loot:Record("Bob-Realm", EDGE))
        assert.are.same({ "Bob-Realm", "won" }, { lootOf(17076)[1].to, lootOf(17076)[1].how })
    end)

    it("keeps an award made with the corpse closed and hands it out when the corpse opens again", function()
        ml:Fire("LOOT_OPENED")
        ml:Fire("LOOT_CLOSED")
        assert.is_true(Loot:Settle(Loot:IndexOf(18821), "Ann-Realm", { how = "won" }))
        assert.are.equal(0, #given)
        assert.are.equal(1, #Handout:Queue())
        ml:Fire("LOOT_OPENED")
        assert.are.same({ { slot = 2, to = "Ann" } }, given)
        assert.are.equal(0, #Handout:Queue())
    end)

    it("sends disenchant awards to the chosen disenchanter", function()
        ml.ns.char.handDE = "Ann-Realm"
        ml:Fire("LOOT_OPENED")
        assert.is_true(Loot:Settle(Loot:IndexOf(17076), nil, { how = "de" }))
        assert.are.same({ { slot = 1, to = "Ann" } }, given)
    end)

    it("does nothing when hand-out on award is off", function()
        Handout:SetOn("handGive", false)
        ml:Fire("LOOT_OPENED")
        assert.is_true(Loot:Settle(Loot:IndexOf(17076), "Bob-Realm", { how = "won" }))
        assert.are.equal(0, #given)
    end)

    it("says so when the winner can't take the item, then records it to the winner once looted", function()
        candidates = { "Ml", "Ann" }
        ml:Fire("LOOT_OPENED")
        assert.is_true(Loot:Settle(Loot:IndexOf(17076), "Bob-Realm", { how = "won", roll = 80 }))
        assert.are.equal(0, #given)
        assert.is_truthy(ml.printed[#ml.printed]:find("Not handed out", 1, true))
        assert.is_truthy(Loot:Record("Ml-Realm", EDGE))
        local got = lootOf(17076)
        assert.are.same({ "Bob-Realm", "won", 80 }, { got[1].to, got[1].how, got[1].roll })
        assert.are.equal(1, #Handout:Owed())
        assert.are.equal("Bob-Realm", Handout:Owed()[1].to)
        assert.is_nil(Loot:IndexOf(17076))
    end)

    it("owes a bag item awarded to another raider and fills the trade with it", function()
        Loot:AddToRoll(RING, 18821, "e1")
        assert.is_true(Loot:Settle(1, "Ann-Realm", { how = "won" }))
        assert.are.equal(1, #Handout:Owed())
        local bags = { [0] = { [3] = 18821 } }
        local placed = {}
        local cursor
        ml.env.C_Container = {
            GetContainerNumSlots = function(bag) return bags[bag] and 16 or 0 end,
            GetContainerItemID = function(bag, slot) return bags[bag] and bags[bag][slot] end,
            GetContainerItemInfo = function() return { isLocked = false } end,
            PickupContainerItem = function(bag, slot) cursor = bags[bag][slot] end,
        }
        ml.env.ClickTradeButton = function(slot)
            placed[slot] = cursor
            cursor = nil
        end
        ml.env.GetTradePlayerItemLink = function(slot) return placed[slot] and RING or nil end
        ml.env.UnitName = function(unit) if unit == "NPC" then return "Ann" end end
        ml:Fire("TRADE_SHOW")
        world:Advance(1)
        assert.are.same({ [1] = 18821 }, placed)
        ml:Fire("TRADE_ACCEPT_UPDATE", 1, 1)
        ml:Fire("TRADE_CLOSED")
        ml:Fire("UI_INFO_MESSAGE", 0, ml.env.ERR_TRADE_COMPLETE)
        assert.are.equal(0, #Handout:Owed())
        assert.are.same({ RING .. " has been traded to Ann" }, lines("RAID", "traded"))
    end)

    it("announces a raid item traded by hand and stays quiet about other items", function()
        local cloth = "|cffffffff|Hitem:2589::::|h[Linen Cloth]|h|r"
        ml.ns.Ledger:Add("loot.add", { id = "l9", item = 18821, to = "Ml-Realm", ev = "e1", how = "won" })
        local trade = { RING, cloth }
        ml.env.GetTradePlayerItemLink = function(slot) return trade[slot] end
        ml.env.UnitName = function(unit) if unit == "NPC" then return "Bob" end end
        ml:Fire("TRADE_SHOW")
        ml:Fire("TRADE_PLAYER_ITEM_CHANGED", 1)
        ml:Fire("UI_INFO_MESSAGE", 0, ml.env.ERR_TRADE_COMPLETE)
        assert.are.same({ RING .. " has been traded to Bob" }, lines("RAID", "traded"))
    end)

    it("hands out items under the recorded quality by rule without recording them", function()
        ml.ns.char.handLow = "de"
        ml.ns.char.handDE = "Ann-Realm"
        ml:Fire("LOOT_OPENED")
        assert.are.same({ { slot = 2, to = "Ann" } }, given)
        assert.is_nil(Loot:IndexOf(18821))
        assert.are.equal(1, #lines("RAID", "(disenchanter)"))
        assert.is_falsy(Loot:Record("Ann-Realm", RING))
        assert.are.equal(0, #lootOf(18821))
        assert.is_truthy(Loot:IndexOf(17076))
    end)

    it("follows an item rule and records the award as disenchanted", function()
        slots = { SHARD, EDGE }
        Handout:SetItemRule(17076, "de")
        ml.ns.char.handDE = "Bob-Realm"
        ml:Fire("LOOT_OPENED")
        assert.are.same({ { slot = 2, to = "Bob" } }, given)
        assert.is_truthy(Loot:Record("Bob-Realm", EDGE))
        assert.are.same({ "Bob-Realm", "de" }, { lootOf(17076)[1].to, lootOf(17076)[1].how })
        assert.are.equal(1, Handout:RuleCount())
    end)

    it("announces a give from the menu in a raid warning", function()
        ml.env.UnitIsGroupLeader = function() return true end
        ml:Fire("LOOT_OPENED")
        assert.is_true(Loot:Route(Loot:IndexOf(17076), "lm", "Bob-Realm"))
        world:Advance(1)
        assert.are.same({ { slot = 1, to = "Bob" } }, given)
        assert.are.same({ EDGE .. ", given to Bob" }, lines("RAID_WARNING", "given"))
    end)

    it("reads the trade time the game shows on a bag item", function()
        local text = ml.env.BIND_TRADE_TIME_REMAINING:format("1 hour 52 min")
        assert.are.equal("1 hour 52 min", Handout._tradeLeft(text))
        assert.are.equal(6720, Handout._seconds("1 hour 52 min"))
        assert.are.equal(300, Handout._seconds("5 min"))
        assert.is_nil(Handout._seconds("soon"))
    end)

    local function drop(over)
        local d = { lootListKey = 3, itemHyperlink = EDGE, startTime = 100,
            winner = { playerName = "Bob", state = 0, roll = 91, isSelf = false },
            rollInfos = { { playerName = "Bob", state = 0, roll = 91 }, { playerName = "Ann", state = 3, roll = 95 },
                { playerName = "Ml", isSelf = true, state = 5 } } }
        for k, v in pairs(over or {}) do d[k] = v end
        return d
    end

    local function history(drops)
        ml.env.C_LootHistory = { GetSortedDropsForEncounter = function() return drops end }
        ml:Fire("LOOT_HISTORY_UPDATE_DROP", 7, 3)
    end

    it("asks before handing out what the game's own Request Roll decided", function()
        ml:Fire("LOOT_OPENED")
        local open = drop()
        open.winner = nil
        history({ open })
        assert.are.equal(0, #ml.ns.LootWon:Waiting())
        history({ drop() })
        history({ drop() })
        ml:Fire("CHAT_MSG_LOOT", "Bob won: " .. EDGE)
        local waiting = ml.ns.LootWon:Waiting()
        assert.are.equal(1, #waiting)
        assert.are.equal("Bob-Realm", waiting[1].to)
        assert.are.equal(0, #given)
        assert.are.equal(1, #Loot:Pending()[17076])
        assert.is_true(ml.ns.LootWon:Accept(waiting[1]))
        assert.is_false(ml.ns.LootWon:Accept(waiting[1]))
        assert.are.same({ { slot = 1, to = "Bob" } }, given)
        assert.are.equal(1, #Loot:Pending()[17076])
        assert.is_truthy(Loot:Record("Bob-Realm", EDGE))
        local it = lootOf(17076)[1]
        assert.are.same({ "Bob-Realm", "group", 91, "ms", 2 }, { it.to, it.how, it.roll, it.spec, it.n })
        assert.are.equal(0, #ml.ns.LootWon:Waiting())
    end)

    it("drops the question when the loot master hands the item out by hand", function()
        ml:Fire("LOOT_OPENED")
        ml:Fire("CHAT_MSG_LOOT", "Need Roll - 91 for " .. EDGE .. " by Bob")
        ml:Fire("CHAT_MSG_LOOT", "Bob won: " .. EDGE)
        assert.are.equal(1, #ml.ns.LootWon:Waiting())
        assert.is_truthy(Loot:Record("Bob-Realm", EDGE))
        assert.are.equal(0, #ml.ns.LootWon:Waiting())
        assert.are.equal(91, lootOf(17076)[1].roll)
    end)

    it("asks nothing of a player who is not the loot master", function()
        ml:Fire("LOOT_OPENED")
        Loot.IsMasterLooter = function() return false end
        history({ drop() })
        assert.are.equal(0, #ml.ns.LootWon:Waiting())
    end)

    it("keeps two copies won by one player apart", function()
        slots = { EDGE, EDGE }
        ml:Fire("LOOT_OPENED")
        history({ drop() })
        ml.env.C_LootHistory.GetSortedDropsForEncounter = function() return { drop({ lootListKey = 4 }) } end
        ml:Fire("LOOT_HISTORY_UPDATE_DROP", 7, 4)
        ml:Fire("CHAT_MSG_LOOT", "Bob won: " .. EDGE)
        ml:Fire("CHAT_MSG_LOOT", "Bob won: " .. EDGE)
        local waiting = ml.ns.LootWon:Waiting()
        assert.are.equal(2, #waiting)
        assert.is_true(ml.ns.LootWon:Accept(waiting[1]))
        assert.is_true(ml.ns.LootWon:Accept(waiting[2]))
        assert.are.equal(2, #given)
    end)
end)

describe("Award call", function()
    it("names the winner with spec and roll, or the DKP paid", function()
        local Roll = helpers.client({ login = false }):Load().ns.Roll
        assert.are.equal("[X] won by Ann (MS 87)", Roll._wonText("[X]", "Ann", { roll = 87, spec = "ms" }))
        assert.are.equal("[X] won by Ann (40 DKP)", Roll._wonText("[X]", "Ann", { cost = 40 }))
        assert.are.equal("[X] won by Ann", Roll._wonText("[X]", "Ann", {}))
    end)
end)

describe("Reserve search", function()
    it("finds a drop from part of its name and lists every drop a vague word matches", function()
        local c = helpers.client({ skipUI = false })
        local UI, raid = c.ns.UI, c.ns.RAIDS[1].name
        local first = c.ns.RaidLoot(raid)[1][2][1]
        local name = first.name or c.ns.RaidItemName(first.id)
        local one = UI.ReserveMatches(name:upper(), raid)
        assert.are.same({ first.id }, { one[1].id })
        assert.are.equal(1, #one)
        local word = name:match("%a%a%a%a+")
        local part = UI.ReserveMatches(word:lower(), raid)
        local hit = false
        for _, f in ipairs(part) do hit = hit or f.id == first.id end
        assert.is_true(hit)
        assert.are.same({}, UI.ReserveMatches("zzqx", raid))
    end)
end)
