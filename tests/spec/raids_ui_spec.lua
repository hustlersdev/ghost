local helpers = require("helpers")

local LINK = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r"

local function guildClient(opts)
    local world = helpers.world()
    opts = opts or {}
    local c = helpers.client({ name = opts.name or "Gm", rankIndex = opts.rankIndex or 0, skipUI = false,
        allowMissing = true }, world)
    world:Advance(30)
    return c, world
end

local function shownButton(c, text)
    for i = #c.frames, 1, -1 do
        local f = c.frames[i]
        if f.frameType == "Button" and f.GetText and f:GetText() == text and f:IsVisible() then return f end
    end
end

local function click(f) f.scripts.OnClick(f, "LeftButton") end

describe("Raids page", function()
    it("writes trade time left in hours and minutes", function()
        local c = guildClient()
        local UI = c.ns.UI
        assert.are.equal("1h 59m left", UI.TimeLeft(7140))
        assert.are.equal("12m left", UI.TimeLeft(720))
        assert.are.equal("0m left", UI.TimeLeft(-5))
    end)

    local function shownText(c, text)
        for _, f in ipairs(c.frames) do
            if f.GetText and f:GetText() == text and f:IsVisible() then return f end
        end
    end

    it("lists loot waiting on Loot history only and counts it on the tab", function()
        local c = guildClient()
        c.ns.Loot:AddToRoll(LINK, 19019, nil, "Hyjal Summit", "Archimonde")
        c.ns.UI:Toggle("loot")
        local history = shownButton(c, "Loot history 1")
        assert.is_not_nil(history)
        assert.is_nil(shownText(c, "Loot to roll"))
        click(history)
        assert.is_not_nil(shownText(c, "Loot to roll"))
        assert.is_not_nil(shownText(c, LINK))
        click(shownButton(c, "Loot table"))
        assert.is_nil(shownText(c, "Loot to roll"))
        assert.are.same({}, c.errors)
    end)

    it("shows a roll on the Journal only while its window is minimized or closed", function()
        local c = guildClient()
        local Roll = c.ns.Roll
        c.ns.UI:Toggle("loot")
        Roll:_begin({ id = "r1", link = LINK }, "Lm-Realm")
        Roll:_onRoll("Ann-Realm", 80, 1, 100)
        assert.is_nil(shownButton(c, "Show roll"))
        local f = c.env.GHOSTRollFrame
        f.minimize()
        assert.is_not_nil(shownText(c, "Rolling " .. LINK))
        click(shownButton(c, "Show roll"))
        assert.is_true(f.body:IsShown())
        assert.is_nil(shownButton(c, "Show roll"))
        f.minimize()
        f.close()
        assert.is_not_nil(shownButton(c, "Show roll"))
        Roll.session.award = { to = "Ann-Realm", how = "won", roll = 80 }
        c.ns:Fire("ROLL_CHANGED", Roll.session)
        assert.is_nil(shownButton(c, "Show roll"))
        assert.are.same({}, c.errors)
    end)

    it("hides Loot rule from members on every tab", function()
        local world = helpers.world()
        helpers.client({ name = "Gm", rankIndex = 0 }, world)
        local m = helpers.client({ name = "Mem", rankIndex = 5, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        m.ns.UI:Toggle("loot")
        assert.is_nil(shownButton(m, "Loot rule"))
        assert.are.same({}, m.errors)
    end)

    it("sorts Loot history by a heading, up then down", function()
        local c = guildClient()
        local L = c.ns.Ledger
        local me = c.ns:PlayerKey()
        assert.is_true(L:Add("loot.add", { id = "a", item = 16795, to = me, how = "won", roll = 50 }))
        assert.is_true(L:Add("loot.add", { id = "b", item = 16797, to = me, how = "de" }))
        c.ns.UI:Toggle("loot")
        click(shownButton(c, "Loot history"))
        local reason
        for _, f in ipairs(c.frames) do
            if rawget(f, "sort") and rawget(f, "key") == "reason" then reason = f end
        end
        assert.is_not_nil(reason)
        click(reason)
        assert.is_true(reason.arrow:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("puts an award, or the whole raid that day, on a team's loot history from the drawer", function()
        local c = guildClient()
        local L = c.ns.Ledger
        local me = c.ns:PlayerKey()
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 40, leader = me }))
        assert.is_true(L:Add("loot.add", { id = "a", item = 16795, to = me, zone = "Onyxia's Lair" }))
        assert.is_true(L:Add("loot.add", { id = "b", item = 16797, to = me, zone = "Onyxia's Lair" }))
        assert.is_true(L:Add("loot.add", { id = "c", item = 16798, to = me, zone = "Hyjal Summit" }))
        c.ns.UI:Toggle("loot")
        c.ns.UI:OpenLoot("a")
        local set = shownButton(c, "Set team")
        assert.is_not_nil(set)
        click(set)
        local whole
        for _, item in ipairs(c.lastMenu) do
            if item.text == "Whole raid that day (2 awards)" then whole = item end
        end
        assert.is_not_nil(whole)
        whole.items[1].args[#whole.items[1].args]()
        local st = L:State()
        assert.are.equal("t1", st.loot.a.team)
        assert.are.equal("t1", st.loot.b.team)
        assert.is_nil(st.loot.c.team)
        click(set)
        for _, item in ipairs(c.lastMenu) do
            if item.text == "No team" then item.args[#item.args]() end
        end
        assert.is_nil(L:State().loot.a.team)
        assert.are.equal("t1", L:State().loot.b.team)
        assert.are.same({}, c.errors)
    end)

    it("opens a night's loot as the team filter and the night's date in the search box", function()
        local c = guildClient()
        local L = c.ns.Ledger
        local me = c.ns:PlayerKey()
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 40, leader = me }))
        assert.is_true(L:Add("event.create", { id = "e1", name = "Ony", at = L:Now() + 600, len = 60, team = "t1" }))
        assert.is_true(L:Add("event.create", { id = "e2", name = "Fun", at = L:Now() + 600, len = 60 }))
        c.ns.UI:Toggle("loot")
        c.ns.UI:OpenNightLoot("e1")
        local drop, box
        for _, f in ipairs(c.frames) do
            if rawget(f, "value") == "t1" and f:IsVisible() then drop = f end
            if f.frameType == "EditBox" and f:IsVisible() and f:GetText() ~= "" then box = f end
        end
        assert.is_not_nil(drop)
        local _, m, d = L._civil(math.floor((L:Now() + 600) / L.DAY))
        assert.are.equal(c.ns.UI.MONTHS[m]:sub(1, 3) .. " " .. d, box:GetText())
        c.ns.UI:OpenNightLoot("e2")
        local events
        for _, f in ipairs(c.frames) do
            if rawget(f, "value") == "events" and f:IsVisible() then events = f end
        end
        assert.is_not_nil(events)
        assert.are.same({}, c.errors)
    end)

    it("finds a night's loot by the night's own date, and Dec 1 only on Dec 1", function()
        local c, world = guildClient()
        world.step = 1800
        local L = c.ns.Ledger
        local me = c.ns:PlayerKey()
        local day = math.floor(L:Now() / L.DAY)
        local _, m = L._civil(day)
        while select(3, L._civil(day)) ~= 1 or select(2, L._civil(day)) ~= m do day = day + 1 end
        local start = day * L.DAY + 23 * 3600
        world:Advance(start - L:Now() - 1200)
        assert.is_true(L:Add("event.create", { id = "e1", name = "Ony", at = start, len = 120 }))
        world:Advance(1200 + 3 * 3600)
        assert.is_true(L:Add("loot.add", { id = "a", item = 16795, to = me, ev = "e1" }))
        world:Advance(9 * L.DAY - 4 * 3600)
        assert.is_true(L:Add("event.create", { id = "e2", name = "Ony", at = L:Now() + 600, len = 120 }))
        world:Advance(1200)
        assert.is_true(L:Add("loot.add", { id = "b", item = 16797, to = me, ev = "e2" }))
        assert.are.equal(10, select(3, L._civil(math.floor(L:EventAt("e2") / L.DAY))))
        c.ns.UI:Toggle("loot")
        c.ns.UI:OpenNightLoot("e1")
        local list
        for _, f in ipairs(c.frames) do
            if rawget(f, "ghostCount") then list = f end
        end
        assert.are.equal(1, list.ghostCount)
        assert.are.same({}, c.errors)
    end)

    it("names a group roll Need or Greed only when the roll was seen", function()
        local reason = guildClient().ns.UI.LootReason
        assert.are.equal("Need roll 87", reason({ how = "group", spec = "ms", roll = 87 }))
        assert.are.equal("Greed roll 12", reason({ how = "group", spec = "os", roll = 12 }))
        assert.are.equal("Won on a group roll", reason({ how = "group" }))
    end)

    it("numbers each drop of an item for the guild and counts them on the Journal and reserves", function()
        local c, world = guildClient()
        local L = c.ns.Ledger
        local me = c.ns:PlayerKey()
        assert.is_true(L:Add("loot.add", { id = "z1", item = 278614, to = me, zone = "Barrow Deeps",
            boss = "Amethrax" }))
        world:Advance(60)
        assert.is_true(L:Add("loot.add", { id = "a2", item = 278614, to = me, how = "de" }))
        world:Advance(60)
        assert.is_true(L:Add("loot.add", { id = "m3", item = 278658, to = me }))
        local Loot = c.ns.Loot
        assert.are.equal(1, Loot:DropNumber("z1"))
        assert.are.equal(2, Loot:DropNumber("a2"))
        assert.are.equal(1, Loot:DropNumber("m3"))
        assert.are.equal(2, Loot:DropCount(278614))
        assert.are.equal(0, Loot:DropCount(278662))
        local text = c.ns.UI.DropText(L:State().loot.a2)
        assert.are.equal("#2 of 2", text)
        c.ns.UI:Toggle("loot")
        local view
        for _, f in ipairs(c.frames) do
            if rawget(f, "ghostJournal") then view = f end
        end
        view:OpenBoss("Barrow Deeps", "Amethrax")
        local counts = {}
        for _, r in ipairs(view.rows) do
            if r:IsShown() and r.itemId then counts[r.itemId] = r.drops:GetText() end
        end
        assert.are.equal("2", counts[278614])
        assert.are.equal("1", counts[278658])
        assert.are.equal("", counts[278662])
        c.ns.UI.ToggleWish("Barrow Deeps", 278614)
        click(shownButton(c, "Wishlist / Reserves"))
        local row
        for _, f in ipairs(c.frames) do
            if rawget(f, "itemId") == 278614 and rawget(f, "boss") and f:IsShown() then row = f end
        end
        assert.is_not_nil(row)
        assert.are.equal("Amethrax", row.boss:GetText())
        assert.are.equal("2", row.drops:GetText())
        assert.are.same({}, c.errors)
    end)

    it("adds wishes from a search, lists hard reserves per team and shows them to the guild", function()
        local c = guildClient()
        local L, UI = c.ns.Ledger, c.ns.UI
        local me = c.ns:PlayerKey()
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 40, leader = me }))
        UI:Toggle("loot")
        click(shownButton(c, "Wishlist / Reserves"))
        local view
        for _, f in ipairs(c.frames) do
            if rawget(f, "modes") and rawget(f, "rows") then view = f end
        end
        assert.is_not_nil(view)
        local function rowOf(id)
            for _, r in ipairs(view.rows) do
                if r:IsShown() and r.itemId == id then return r end
            end
        end
        view:Refresh("amethrax")
        local hit = rowOf(278614)
        assert.is_not_nil(hit)
        assert.are.equal("Wishlist", hit.act1:GetText())
        click(hit.act1)
        assert.is_truthy(UI.Wished("Barrow Deeps", 278614))
        view:Refresh("")
        assert.is_truthy(rowOf(278614))
        click(shownButton(c, "Hard reserves"))
        assert.are.equal("hard", c.ns.char.resMode)
        assert.is_true(L:Add("hardres", { team = "t1", item = 278614, to = me }))
        view:Refresh("")
        local held = rowOf(278614)
        assert.is_not_nil(held)
        assert.truthy(held.right:GetText():find("^For "))
        assert.is_true(held.remove:IsShown())
        click(shownButton(c, "Guild"))
        assert.truthy(rowOf(278614).right:GetText():find("Hard reserve", 1, true))
        c.ns.Roll:HardAward("|cffa335ee|Hitem:278614::::::::60:::::|h[Thing]|h|r", { to = me })
        assert.are.equal("hr", c.ns.Loot.pending[278614][1].how)
        assert.are.equal("Hard reserve", UI.LootReason({ how = "hr" }))
        assert.are.same({}, c.errors)
    end)

    it("takes a wished item off the wishlist once it is looted, but keeps one already owned", function()
        local c = guildClient()
        local UI = c.ns.UI
        local count = {}
        c.ns.GetItemCount = function(id) return count[id] or 0 end
        local worn
        c.env.GetInventoryItemLink = function(_, slot)
            if slot == 11 and worn then return "|Hitem:" .. worn .. "::::|h[Ring]|h" end
        end
        UI.ToggleWish("Barrow Deeps", 278614)
        UI.WatchWishes()
        count[278658] = 1
        UI.ToggleWish("Barrow Deeps", 278658)
        UI.ToggleWish("Hyjal Summit", 278210)
        assert.are.equal(0, UI.ClearAcquiredWishes())
        count[278614] = 1
        assert.are.equal(1, UI.ClearAcquiredWishes())
        assert.is_nil(UI.Wished("Barrow Deeps", 278614))
        assert.is_truthy(UI.Wished("Barrow Deeps", 278658))
        worn = 278210
        assert.are.equal(1, UI.ClearAcquiredWishes())
        assert.is_nil(c.ns.char.wish["Hyjal Summit"])
        assert.are.same({}, c.errors)
    end)

    it("colours an uncached item name by its last known quality, or a guess, never plain white", function()
        local c = guildClient()
        local UI = c.ns.UI
        c.env.ITEM_QUALITY_COLORS = { [3] = { r = 0, g = 0.44, b = 0.87 }, [4] = { r = 0.64, g = 0.21, b = 0.93 } }
        assert.are.equal("|cffa335ed[Thing]|r", UI.QualityName(999001, "[Thing]", 4))
        c.ns.db.itemQuality[999001] = 3
        assert.are.equal("|cff0070dd[Thing]|r", UI.QualityName(999001, "[Thing]", 4))
        assert.are.same({}, c.errors)
    end)

    it("files drops recorded under a boss's title with the boss itself", function()
        local c = guildClient()
        local L = c.ns.Ledger
        assert.is_true(L:Add("loot.add", { id = "t1", item = 278210, to = c.ns:PlayerKey(), zone = "Hyjal Summit",
            boss = "Bandalar, Summit Guardian" }))
        local bosses = {}
        for _, g in ipairs(c.ns.RaidLoot("Hyjal Summit")) do bosses[g[1]] = (bosses[g[1]] or 0) + 1 end
        assert.is_nil(bosses["Bandalar, Summit Guardian"])
        assert.are.equal(1, bosses.Bandalar)
        assert.are.equal("Elder Minderel", c.ns.BossName("Hyjal Summit", "Elder Minderei, the Ancient"))
        assert.are.equal("Someone Else", c.ns.BossName("Hyjal Summit", "Someone Else"))
    end)

    it("titles a boss's page with the boss", function()
        local c = guildClient()
        c.ns.UI:OpenPlan(nil, "Barrow Deeps|Amethrax")
        local view
        for _, f in ipairs(c.frames) do
            if rawget(f, "ghostJournal") then view = f end
        end
        assert.are.equal("Amethrax", view.title:GetText())
        assert.is_truthy(view.sub:GetText():find("Barrow Deeps", 1, true))
    end)
end)

describe("Group soft reserve buttons", function()
    local world, host, raider, members

    local function stub(c)
        c.ns.Roll.Group = function() return members end
        c.ns.Roll.MayRun = function(_, key) return members[key] and members[key].lead or false end
    end

    local function bar(c)
        c.ns.UI:Toggle("loot")
        click(shownButton(c, "Wishlist / Reserves"))
        for _, f in ipairs(c.frames) do
            if rawget(f, "group") and rawget(f, "modes") then return f.group end
        end
    end

    before_each(function()
        world = helpers.world()
        host = helpers.client({ name = "Host", rankIndex = 0, group = 1, skipUI = false, allowMissing = true }, world)
        raider = helpers.client({ name = "Raider", rankIndex = 5, group = 1, skipUI = false, allowMissing = true,
            seed = 4 }, world)
        members = { ["Host-Realm"] = { lead = true }, ["Raider-Realm"] = {} }
        stub(host)
        stub(raider)
        world:Advance(30)
    end)

    it("offers a leader Open soft reserve and shows raiders nothing until one is open", function()
        local hostBar, raiderBar = bar(host), bar(raider)
        assert.is_true(hostBar:IsShown())
        assert.is_not_nil(shownButton(host, "Open soft reserve"))
        assert.is_nil(shownButton(host, "Take over"))
        assert.is_false(raiderBar:IsShown())
        assert.is_nil(shownButton(raider, "Open soft reserve"))
        host.ns.UI.Menu = function(_, _, items)
            for _, item in ipairs(items) do
                if item[1] == "2" then item[2]() end
            end
        end
        click(shownButton(host, "Open soft reserve"))
        world:Advance(5)
        assert.are.equal(2, host.ns.SoftRes.session.max)
        assert.is_nil(shownButton(host, "Open soft reserve"))
        for _, label in ipairs({ "Lock", "Remind", "End soft reserve", "Pick reserves" }) do
            assert.is_not_nil(shownButton(host, label), label)
        end
        raider.ns.UI.RefreshLootPage()
        assert.is_true(raiderBar:IsShown())
        assert.is_not_nil(shownButton(raider, "Pick reserves"))
        for _, label in ipairs({ "Lock", "Remind", "End soft reserve", "Take over" }) do
            assert.is_nil(shownButton(raider, label), label)
        end
        local asked
        raider.ns.SoftRes.Slash = function(_, rest) asked = rest end
        click(shownButton(raider, "Pick reserves"))
        assert.are.equal("", asked)
        assert.are.same({}, host.errors)
        assert.are.same({}, raider.errors)
    end)

    it("locks, hands over and ends the run's soft reserve from its buttons", function()
        bar(host)
        local raiderBar = bar(raider)
        assert.is_true(host.ns.SoftRes:Open(1))
        world:Advance(5)
        click(shownButton(host, "Lock"))
        assert.is_true(host.ns.SoftRes.session.locked)
        assert.is_not_nil(shownButton(host, "Unlock"))
        assert.is_nil(shownButton(host, "Remind"))
        world:Advance(5)
        raider.ns.UI.RefreshLootPage()
        assert.is_nil(shownButton(raider, "Pick reserves"))
        members["Raider-Realm"].lead = true
        raiderBar:GetParent():Refresh()
        click(shownButton(raider, "Take over"))
        assert.are.equal("Raider-Realm", raider.ns.SoftRes.session.host)
        assert.is_not_nil(shownButton(raider, "End soft reserve"))
        click(shownButton(raider, "End soft reserve"))
        click(shownButton(raider, "End"))
        assert.is_nil(raider.ns.SoftRes.session)
        world:Advance(5)
        assert.is_nil(host.ns.SoftRes.session)
        assert.are.same({}, raider.errors)
    end)
end)

describe("Roll window", function()
    local function rollFrame(c) return c.env.GHOSTRollFrame end

    it("folds to its title bar on close for the drop and opens again on a click", function()
        local c = guildClient()
        c.ns.Roll:_begin({ id = "r1", link = LINK }, "Lm-Realm")
        local f = rollFrame(c)
        assert.is_true(f:IsShown())
        f.foldedFor = "r1"
        c.ns:Fire("ROLL_CHANGED")
        assert.is_true(f:IsShown())
        assert.is_false(f.body:IsShown())
        assert.is_truthy(f.title:GetText():find("Loot roll", 1, true))
        c.ns.Roll:_begin({ id = "r2", link = LINK }, "Lm-Realm")
        assert.is_true(f.body:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("goes away a few seconds after the item is awarded", function()
        local c, world = guildClient()
        local Roll = c.ns.Roll
        Roll:_begin({ id = "r1", link = LINK }, "Lm-Realm")
        local f = rollFrame(c)
        Roll.session.award = { to = "Ann-Realm", how = "won", roll = 89 }
        c.ns:Fire("ROLL_CHANGED", Roll.session)
        assert.is_true(f:IsShown())
        world:Advance(5)
        assert.is_false(f:IsShown())
        c.ns:Fire("ROLL_CHANGED", Roll.session)
        assert.is_false(f:IsShown())
        Roll:_begin({ id = "r2", link = LINK }, "Lm-Realm")
        assert.is_true(f:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("closes on the close button unless the roll still runs, and minimizes on the minimize button", function()
        local c = guildClient()
        local Roll = c.ns.Roll
        Roll:_begin({ id = "r1", link = LINK }, "Lm-Realm")
        local f = rollFrame(c)
        f.close()
        assert.is_true(f:IsShown())
        assert.is_false(f.body:IsShown())
        f.close()
        assert.is_false(f:IsShown())
        c.ns:Fire("ROLL_CHANGED", Roll.session)
        assert.is_false(f:IsShown())
        Roll:_begin({ id = "r2", link = LINK }, "Lm-Realm")
        assert.is_true(f.body:IsShown())
        f.minimize()
        assert.is_true(f:IsShown())
        assert.is_false(f.body:IsShown())
        Roll:_begin({ id = "r3", link = LINK }, "Lm-Realm")
        Roll.session.started = Roll.session.started - 100
        f.close()
        assert.is_false(f:IsShown())
        Roll:_begin({ id = "r4", link = LINK }, "Lm-Realm")
        Roll.session.award = { to = "Ann-Realm", how = "won" }
        c.ns:Fire("ROLL_CHANGED", Roll.session)
        f.close()
        assert.is_false(f:IsShown())
        Roll:_begin({ id = "r5", link = LINK }, "Lm-Realm")
        f.minimize()
        Roll.session.award = { to = "Ann-Realm", how = "won" }
        c.ns:Fire("ROLL_CHANGED", Roll.session)
        assert.is_false(f:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("asks the loot master before the award and shows who rolled more than once", function()
        local c, world = guildClient()
        local Roll = c.ns.Roll
        Roll.MayRun = function() return true end
        Roll:_begin({ id = "r1", link = LINK }, c.ns:PlayerKey())
        local f = rollFrame(c)
        Roll:_onRoll("Ann-Realm", 80, 1, 100)
        Roll:_onRoll("Bob-Realm", 40, 1, 100)
        Roll:_onRoll("Bob-Realm", 99, 1, 100)
        assert.is_truthy(f.hint:GetText():find("Rolled again", 1, true))
        assert.is_truthy(f.hint:GetText():find("99", 1, true))
        f.minimize()
        assert.is_false(f.body:IsShown())
        Roll:_finish()
        assert.is_nil(Roll.session.award)
        assert.is_true(f.body:IsShown())
        assert.is_truthy(f.status:GetText():find("Award to", 1, true))
        assert.is_truthy(f.status:GetText():find("MS 80", 1, true))
        assert.is_true(f.awardButton:IsEnabled())
        click(f.awardButton)
        assert.are.equal("Ann-Realm", Roll.session.award.to)
        world:Advance(5)
        Roll:_begin({ id = "r2", link = LINK }, c.ns:PlayerKey())
        Roll:_onRoll("Ann-Realm", 80, 1, 100)
        Roll:_onRoll("Bob-Realm", 80, 1, 100)
        Roll:_finish()
        assert.is_truthy(f.status:GetText():find("Tie at 80", 1, true))
        assert.are.equal("Tiebreaker", f.awardButton:GetText())
        assert.is_true(f.awardButton:IsEnabled())
        c.env.IsInRaid = function() return true end
        click(f.awardButton)
        assert.is_true(Roll.session.tie)
        assert.are.equal("Award", f.awardButton:GetText())
        assert.are.equal("Tiebreaker", f.rule:GetText())
        assert.is_truthy(f.status:GetText():find("Tie between", 1, true))
        assert.are.same({}, c.errors)
    end)

    it("asks in a dialog before the winner of the game's own roll gets the item", function()
        local c, world = guildClient()
        local ns = c.ns
        ns.Loot.IsMasterLooter = function() return true end
        ns.Roll.Group = function() return { ["Ann-Realm"] = {} } end
        ns.Loot:AddToRoll(LINK, 19019)
        ns.Loot:ToRoll()[1].corpse = true
        assert.is_truthy(ns.LootWon:Offer(19019, LINK, { to = "Ann-Realm", how = "group", roll = 91, spec = "ms" }))
        world:Advance(1)
        assert.is_true(ns.UI:DialogOpen())
        assert.are.equal(1, #ns.Loot:ToRoll())
        click(shownButton(c, "Not now"))
        world:Advance(3)
        assert.is_false(ns.UI:DialogOpen())
        assert.are.equal(1, #ns.LootWon:Waiting())
        ns.Loot:AddToRoll(LINK, 19019)
        ns.Loot:ToRoll()[2].corpse = true
        ns.UI:Dialog("Other", 300, 100)
        ns.LootWon:Offer(19019, LINK, { to = "Ann-Realm", how = "group", roll = 50, spec = "os" }, "7:3")
        ns.LootWon:Offer(19019, LINK, { to = "Ann-Realm", how = "group", roll = 60, spec = "os" }, "7:4")
        world:Advance(3)
        assert.is_nil(shownButton(c, "Award"))
        ns.UI:CloseDialog()
        world:Advance(2)
        click(shownButton(c, "Award"))
        assert.are.equal(1, #ns.Loot:ToRoll())
        assert.are.equal(1, #ns.LootWon:Waiting())
        assert.are.same({}, c.errors)
    end)

    it("tells a player off a reserved item who reserved it", function()
        local c = guildClient()
        c.ns.Roll:_begin({ id = "r1", link = LINK, rule = "sr", res = { "Ann-Realm" } }, "Lm-Realm")
        local f = rollFrame(c)
        assert.is_true(f.status:IsShown())
        assert.is_truthy(f.status:GetText():find("Reserved by", 1, true))
        assert.are.equal("Reservers roll 100", f.hint:GetText())
    end)

    it("hints a bid under DKP", function()
        local c = guildClient()
        c.ns.Roll:_begin({ id = "r1", link = LINK, rule = "dkp" }, "Lm-Realm")
        assert.are.equal("Type a bid and press Enter", rollFrame(c).hint:GetText())
    end)
end)

describe("Widgets and Scratchpad", function()
    it("locks every floater from one switch", function()
        local c = guildClient()
        local UI = c.ns.UI
        UI:SetWidget("online", true)
        UI:LockFloaters(true)
        assert.is_true(UI:FloatersLocked())
        UI:LockFloaters(false)
        assert.is_false(UI:FloatersLocked())
        assert.are.same({}, c.errors)
    end)

    it("keeps a note's new title when the box loses focus", function()
        local c = guildClient()
        local Pad = c.ns.Scratchpad
        local note = Pad:New("Plan")
        c.ns.UI:Toggle("scratchpad")
        c.ns.UI:OpenNote(note.id)
        local box
        for _, f in ipairs(c.frames) do
            if f.frameType == "EditBox" and f:IsVisible() and f.GetText and f:GetText() == "Plan" then box = f end
        end
        box:SetText("Onyxia")
        box.scripts.OnEditFocusLost(box)
        assert.are.equal("Onyxia", Pad:Get(note.id).title)
        assert.are.same({}, c.errors)
    end)

    it("drags a sticker, edits a label in place and saves plan text from the Scratchpad", function()
        local c, world = guildClient()
        local L, Pad = c.ns.Ledger, c.ns.Scratchpad
        assert.is_true(L:Add("team.create", { id = "t1", name = "Small", size = 10, leader = "Gm-Realm" }))
        world:Advance(5)
        local plan = Pad:Plan("t1", "Hyjal Summit|Bandalar", true)
        Pad:AddSticker(plan, 1, 100, 100)
        Pad:AddLabel(plan, 500, 500, "Tanks", 2, 1)
        c.ns.UI:Toggle("scratchpad")
        c.ns.UI:OpenNote(plan.id)
        local board
        for _, f in ipairs(c.frames) do
            local drawable = f.scripts.OnMouseDown and f.scripts.OnUpdate
            if f.frameType == "Button" and drawable and f:IsVisible() then board = f end
        end
        board.width, board.height = 1000, 1000
        local cx, cy = 100, 100
        c.env.GetCursorPosition = function() return cx, -cy end
        board.scripts.OnMouseDown(board, "LeftButton")
        cx, cy = 300, 320
        board.scripts.OnUpdate(board)
        board.scripts.OnMouseUp(board, "LeftButton")
        assert.are.same({ k = 1, x = 300, y = 320 }, Pad:Get(plan.id).stickers[1])
        cx, cy = 505, 500
        board.scripts.OnMouseDown(board, "LeftButton")
        board.scripts.OnMouseUp(board, "LeftButton")
        local editor
        for _, f in ipairs(c.frames) do
            if f.frameType == "EditBox" and f:IsVisible() and f:GetText() == "Tanks" then editor = f end
        end
        editor:SetText("Main tank")
        editor.scripts.OnEnterPressed(editor)
        assert.are.equal("Main tank", Pad:Get(plan.id).labels[1].t)
        cx, cy = 300, 320
        board.scripts.OnMouseDown(board, "RightButton")
        assert.are.equal(0, #Pad:Get(plan.id).stickers)
        local edit = shownButton(c, "Edit")
        edit.scripts.OnClick(edit, "LeftButton")
        local boxes = {}
        for _, f in ipairs(c.frames) do
            if f.frameType == "EditBox" and f.parent and f.parent.frameType == "ScrollFrame" and f:IsVisible() then
                boxes[#boxes + 1] = f
            end
        end
        assert.are.equal(3, #boxes)
        boxes[1]:SetText("Tank and spank")
        local save = shownButton(c, "Save")
        save.scripts.OnClick(save, "LeftButton")
        assert.are.equal("Tank and spank", (Pad:PlanText(plan, "strat")))
        assert.are.same({}, c.errors)
    end)

    it("moves a plan off its team into My notes and back from the list's menu", function()
        local c, world = guildClient()
        local L, Pad = c.ns.Ledger, c.ns.Scratchpad
        assert.is_true(L:Add("team.create", { id = "t1", name = "Small", size = 10, leader = "Gm-Realm" }))
        assert.is_true(L:Add("team.create", { id = "t2", name = "Big", size = 20, leader = "Gm-Realm" }))
        world:Advance(5)
        local plan = Pad:Plan("t1", "Hyjal Summit|Bandalar", true)
        Pad:SetPlanText(plan, "assign", "Tanks: Gm")
        c.ns.UI:Toggle("scratchpad")
        c.ns.UI:OpenNote(plan.id)
        local function row(prefix)
            for i = #c.frames, 1, -1 do
                local f = c.frames[i]
                local text = f.frameType == "Button" and f.text and f:IsVisible() and f.text:GetText() or ""
                if text:find(prefix, 1, true) and f.scripts.OnClick then return f end
            end
        end
        local function menu(prefix)
            local r = row(prefix)
            r.scripts.OnClick(r, "RightButton")
            local out = {}
            for _, item in ipairs(c.lastMenu) do out[item.text] = item end
            return out
        end
        local items = menu("Bandalar |cff808080Small")
        for _, name in ipairs({ "Move to team", "Copy to team", "Copy to My notes", "Move to My notes" }) do
            assert.is_truthy(items[name], name)
        end
        items["Move to My notes"].args[1]()
        local yes = shownButton(c, "Move")
        yes.scripts.OnClick(yes, "LeftButton")
        assert.is_false(Pad._hasContent(Pad:Plan("t1", "Hyjal Summit|Bandalar")))
        local draft = Pad:Lists().mine[1]
        assert.is_true(Pad:IsDraft(draft))
        items = menu("Bandalar |cff808080No team")
        local big
        for _, sub in ipairs(items["Add to team plan"].items) do
            if sub.text == "Big" then big = sub end
        end
        big.args[1]()
        yes = shownButton(c, "Add")
        yes.scripts.OnClick(yes, "LeftButton")
        assert.are.equal("Tanks: Gm", (Pad:PlanText(Pad:Plan("t2", "Hyjal Summit|Bandalar"), "assign")))
        assert.is_nil(Pad:Get(draft.id))
        assert.are.same({}, c.errors)
    end)
end)

describe("Screen widgets", function()
    local function floater(c, id)
        for _, f in ipairs(c.ns.UI.floaters) do
            if f.id == id then return f end
        end
    end

    local function shownRows(f)
        local out = {}
        for _, r in ipairs(f.rows or {}) do
            if r:IsShown() then out[#out + 1] = r end
        end
        return out
    end

    local function plain(text) return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

    local function raidNight(c, world, going)
        local L = c.ns.Ledger
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }))
        for i = 1, going do
            assert.is_true(L:Add("team.member", { id = "t1", m = "Mem" .. i .. "-Realm", op = "add" }))
        end
        assert.is_true(L:Add("event.create", { id = "e1", team = "t1", name = "Night", at = L:Now() + 172800,
            len = 180 }))
        world:Advance(1)
        return L
    end

    local function crowd(n)
        local world = helpers.world()
        for i = 1, n do world:AddMember(helpers.GUILD, { name = "Mem" .. i .. "-Realm", class = "MAGE" }) end
        local c = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        return c, world
    end

    it("counts active members as going on the Next raid widget", function()
        local c, world = crowd(4)
        local L = raidNight(c, world, 4)
        assert.is_true(L:Add("answer", { ev = "e1", m = "Mem1-Realm", ans = "absent" }))
        c.ns.UI:SetWidget("nextraid", true)
        local rows = shownRows(floater(c, "w_nextraid"))
        assert.are.equal(3, #rows)
        assert.are.equal("Core", plain(rows[2].text:GetText()))
        assert.are.equal("Going", plain(rows[2].right:GetText()))
        assert.are.equal("4 going   0 late   1 absent", plain(rows[3].text:GetText()))
        rows[1].scripts.OnClick(rows[1], "LeftButton")
        assert.are.equal("calendar", c.ns.UI:GetCurrentPage())
        assert.are.same({}, c.errors)
    end)

    it("locks a widget added while widgets are locked, and unlocking one lifts the lock", function()
        local c = guildClient()
        local UI = c.ns.UI
        UI:LockFloaters(true)
        UI:SetWidget("online", true)
        local f = floater(c, "w_online")
        assert.is_true(f.saved.locked)
        f.lock.scripts.OnClick(f.lock)
        assert.is_false(f.saved.locked)
        assert.is_false(UI:FloatersLocked())
        assert.are.same({}, c.errors)
    end)

    it("fills widgets as soon as they are shown again", function()
        local c = guildClient()
        local UI = c.ns.UI
        UI.FloatLook().shown = false
        UI:SetWidget("online", true)
        assert.are.equal(0, #shownRows(floater(c, "w_online")))
        UI:ToggleFloaters()
        assert.are.equal(2, #shownRows(floater(c, "w_online")))
        assert.are.same({}, c.errors)
    end)

    it("hides an empty widget while locked and shows it once loot waits, even after a hidden spell", function()
        local c, world = guildClient()
        local UI = c.ns.UI
        UI:SetWidget("toroll", true)
        local f = floater(c, "w_toroll")
        assert.is_true(f:IsShown())
        UI:LockFloaters(true)
        assert.is_false(f:IsShown())
        c.ns.Loot:AddToRoll(LINK, 19019, "a1")
        world:Advance(1)
        assert.is_true(f:IsShown())
        assert.is_true(c.ns.Loot:Settle(1, nil, { how = "de" }))
        world:Advance(1)
        assert.is_false(f:IsShown())
        UI:ToggleFloaters()
        c.ns.Loot:AddToRoll(LINK, 19019, "a2")
        world:Advance(1)
        assert.is_false(f:IsShown())
        UI:ToggleFloaters()
        assert.is_true(f:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("links names in the Online widget", function()
        local c = guildClient()
        c.ns.UI:SetWidget("online", true)
        local row = shownRows(floater(c, "w_online"))[2]
        assert.is_truthy(row.text:GetText():find("|Hghostname:", 1, true))
        assert.is_true(row.ghostNameLinks)
        assert.is_function(row.scripts.OnHyperlinkClick)
    end)

    it("refills item names once the game has loaded them", function()
        local world = helpers.world()
        local known = false
        local c = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true, globals = {
            C_Item = { GetItemInfo = function() if known then return "Edge", nil, 4 end end } } }, world)
        world:Advance(30)
        assert.is_true(c.ns.Ledger:Add("loot.add", { id = c.ns.Ledger:NewId("l"), item = 17076, to = "Gm-Realm",
            how = "lm" }))
        world:Advance(1)
        c.ns.UI:SetWidget("loot", true)
        local row = shownRows(floater(c, "w_loot"))[1]
        assert.are.equal("Item 17076", row.text:GetText())
        known = true
        c:Fire("GET_ITEM_INFO_RECEIVED", 17076, true)
        world:Advance(1)
        assert.are.equal("Edge", plain(row.text:GetText()))
        assert.are.same({}, c.errors)
    end)

    it("makes rows taller for larger text", function()
        local c, world = guildClient()
        local UI = c.ns.UI
        UI:SetWidget("online", true)
        local f = floater(c, "w_online")
        local small = f.rows[1].height
        UI.SavedLook().bodyPx = 18
        c.ns:Fire("LOOK_CHANGED")
        world:Advance(1)
        assert.is_true(f.rows[1].height >= 20 and f.rows[1].height > small)
        assert.are.same({}, c.errors)
    end)

    it("rebuilds only the widgets an update touches", function()
        local c, world = guildClient()
        local built = {}
        for _, def in ipairs(c.ns.UI.SCREEN_WIDGETS) do
            local lines = def.lines
            c.ns.UI:SetWidget(def.key, true)
            def.lines = function(...)
                built[#built + 1] = def.key
                return lines(...)
            end
        end
        world:Advance(2)
        built = {}
        c.ns:Fire("BANK_UPDATED")
        world:Advance(1)
        assert.are.same({ "bank" }, built)
    end)

    it("shares one layout, starts it from the first character's widgets and can keep one apart", function()
        local world = helpers.world()
        local saved = { GHOSTCharDB = { widgets = { on = { counts = true, bank = true }, lootRows = 3 },
            floats = { w_counts = { point = "TOPLEFT", rel = "BOTTOMLEFT", x = 50, y = 400, h = 90 },
                w_bank = { snap = { to = "w_counts", point = "TOPLEFT", rel = "BOTTOMLEFT", x = 0, y = 0 } },
                n_1 = { x = 5 } } } }
        local c = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true, saved = saved },
            world)
        world:Advance(30)
        local UI, shared = c.ns.UI, c.ns.db.layout
        assert.is_true(shared.widgets.on.nextraid)
        assert.is_nil(shared.widgets.on.counts)
        assert.are.equal(50, shared.floats.w_nextraid.x)
        assert.is_nil(shared.floats.w_nextraid.h)
        assert.are.equal("w_nextraid", shared.floats.w_bank.snap.to)
        assert.is_nil(shared.floats.n_1)
        assert.is_true(c.ns.char.widgets.on.counts)
        UI:SetWidget("bank", false)
        assert.is_true(c.ns.char.widgets.on.bank)
        UI:UseOwnLayout(true)
        UI.RefreshScreenWidgets()
        assert.is_true(UI.WidgetOn("bank"))
        UI:UseOwnLayout(false)
        assert.is_false(UI.WidgetOn("bank"))
        assert.is_true(UI.WidgetOn("nextraid"))
        assert.are.same({}, c.errors)
    end)
end)
