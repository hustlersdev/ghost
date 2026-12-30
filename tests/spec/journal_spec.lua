local helpers = require("helpers")

local function client()
    local world = helpers.world()
    local c = helpers.client({ name = "Tester", rankIndex = 0, skipUI = false, allowMissing = true }, world)
    world:Advance(30)
    return c, world
end

local function inside(c, name)
    c.env.IsInInstance = function() return name ~= nil, name and "raid" or "none" end
    c.env.GetInstanceInfo = function() return name or "Kalimdor", name and "raid" or "none" end
end

describe("Journal", function()
    it("lists Forever's raids, raids first, with their bosses", function()
        local c = client()
        local list = c.ns.Journal.Instances()
        assert.are.same({ "Barrow Deeps", "Hyjal Summit", "Onyxia's Lair" },
            { list[1].name, list[2].name, list[3].name })
        assert.are.equal("raid", list[1].kind)
        assert.are.equal(13, #list[2].bosses)
        assert.are.equal("Elder Minderel", list[2].bosses[9])
    end)

    it("puts drops recorded under a fight's name on its boss", function()
        local c = client()
        local fights = {
            ["Hyjal Summit"] = {
                ["The Restoration of Ala'ro"] = "Elder Minderel",
                ["Priestess of the Eclipse"] = "Anara Chillwind",
                ["Sylvestris and Stormwraith"] = "Sylvestris Dusksong",
                ["Bandalar, Summit Guardian"] = "Bandalar",
            },
            ["Barrow Deeps"] = {
                ["Torment of the Sayaad"] = "Ravus and Darlissa",
                ["The Fallen Warden"] = "Sonya Darkhallow",
                ["Deepscar Matriarch"] = "Chillhowl",
            },
        }
        local n = 0
        for zone, names in pairs(fights) do
            for fight in pairs(names) do
                n = n + 1
                assert.is_truthy(c.ns.Ledger:Add("loot.add", { id = "f" .. n, item = 900000 + n, to = "Tester-Realm",
                    zone = zone, boss = fight, how = "won" }))
            end
        end
        local checked = 0
        for zone, names in pairs(fights) do
            local where = {}
            for _, g in ipairs(c.ns.RaidLoot(zone)) do
                assert.is_nil(names[g[1]], g[1])
                for _, it in ipairs(g[2]) do where[it.id] = g[1] end
            end
            for _, rec in pairs(c.ns.Ledger:State().loot) do
                if rec.zone == zone then
                    checked = checked + 1
                    assert.are.equal(names[rec.boss], where[rec.item])
                end
            end
        end
        assert.are.equal(7, checked)
    end)

    it("finds drops by item, boss, instance and short name", function()
        local c = client()
        local J = c.ns.Journal
        local hits = J.Search("hexcal")
        assert.are.equal(1, #hits)
        assert.are.same({ "Barrow Deeps", "Well of Sorrow", 278661 }, { hits[1].instance, hits[1].boss,
            hits[1].items[1].id })
        hits = J.Search("chillhowl")
        assert.are.equal("Chillhowl", hits[1].boss)
        assert.is_true(#hits[1].items >= 10)
        for _, q in ipairs({ "ony", "Onyxia's" }) do
            hits = J.Search(q)
            assert.is_true(#hits > 0)
            for _, h in ipairs(hits) do
                assert.is_true(h.instance == "Onyxia's Lair" or h.boss == "Sonya Darkhallow")
            end
        end
        assert.are.same({}, J.Search("no such thing"))
    end)

    it("finds drops by slot and armour or weapon type, every word of the search matching", function()
        local c = client()
        c.env.INVTYPE_LEGS = "Legs"
        c.ns.GetItemInfo = function(id)
            if id == 278932 then
                return "Undertow Legplates", nil, 4, 60, 60, "Armor", "Plate", 1, "INVTYPE_LEGS", 1
            end
        end
        local J, words = c.ns.Journal, c.ns.UI.ItemWords
        local function found(query)
            for _, h in ipairs(J.Search(query, words)) do
                for _, it in ipairs(h.items) do if it.id == 278932 then return h.boss end end
            end
        end
        assert.are.equal("Well of Sorrow", found("plate legs"))
        assert.are.equal("Well of Sorrow", found("barrow armor legs"))
        assert.is_nil(found("plate sword"))
        assert.is_nil(found("hyjal plate legs"))
    end)

    it("keeps a search match when the game's item cache forgets the item", function()
        local c = client()
        local cached = true
        c.ns.GetItemInfo = function(id)
            if id == 18311 and cached then
                return "Quel'dorai Channeling Rod", nil, 3, 57, 52, "Weapon", "Staves", 1, "INVTYPE_2HWEAPON", 1
            end
        end
        c.ns.UI:Toggle("loot")
        local view
        for _, f in ipairs(c.frames) do
            if rawget(f, "ghostJournal") then view = f end
        end
        view:SetQuery("quel")
        assert.are.equal("1 drop in 1 instance", view.sub:GetText())
        local searches, search = 0, c.ns.Journal.Search
        c.ns.Journal.Search = function(...)
            searches = searches + 1
            return search(...)
        end
        cached = false
        c:Fire("GET_ITEM_INFO_RECEIVED", 18311, true)
        c:Fire("GET_ITEM_INFO_RECEIVED", 282712, false)
        view:Refresh()
        assert.are.equal(0, searches)
        assert.are.equal("1 drop in 1 instance", view.sub:GetText())
        c:Fire("GET_ITEM_INFO_RECEIVED", 18302, true)
        view:Refresh()
        assert.are.equal(1, searches)
        assert.are.equal("1 drop in 1 instance", view.sub:GetText())
    end)

    it("knows the instance the player is in, by its name with any apostrophe", function()
        local c = client()
        inside(c, nil)
        assert.is_nil(c.ns.Journal.Current())
        inside(c, "Onyxia\226\128\153s Lair")
        assert.are.equal("Onyxia's Lair", c.ns.Journal.Current())
        inside(c, "The Deadmines")
        assert.are.equal("The Deadmines", c.ns.Journal.Current())
        inside(c, "Gurubashi Arena")
        assert.is_nil(c.ns.Journal.Current())
    end)

    it("opens the Loot page on the Journal, on the instance the player is in, with a wishlist", function()
        local c = client()
        inside(c, "Hyjal Summit")
        local UI = c.ns.UI
        UI:Toggle("loot")
        local function button(text)
            for i = #c.frames, 1, -1 do
                local f = c.frames[i]
                if f.frameType == "Button" and f.GetText and f:GetText() == text and f:IsVisible() then return f end
            end
        end
        local function bossRow(text)
            for _, f in ipairs(c.frames) do
                local n = rawget(f, "name")
                if f.frameType == "Button" and type(n) == "table" and n.GetText and n:GetText() == text
                    and f:IsVisible() then return f end
            end
        end
        local view
        for _, f in ipairs(c.frames) do
            if rawget(f, "ghostJournal") then view = f end
        end
        assert.is_true(button("Loot table").on)
        assert.is_false(button("Loot history").on)
        assert.are.equal("Hyjal Summit", (view:Picked()))

        inside(c, "Barrow Deeps")
        c:Fire("ZONE_CHANGED_NEW_AREA")
        assert.are.equal("Barrow Deeps", (view:Picked()))

        local chill = bossRow("Chillhowl")
        chill.scripts.OnClick(chill, "LeftButton")
        assert.are.equal("Chillhowl", select(2, view:Picked()))
        local all = bossRow("All bosses")
        all.scripts.OnClick(all, "LeftButton")
        assert.is_nil(select(2, view:Picked()))

        local want
        for i = #c.frames, 1, -1 do
            local f = c.frames[i]
            if rawget(f, "want") and rawget(f, "itemId") and f:IsShown() then want = f.want end
        end
        want.scripts.OnClick(want, "LeftButton")
        assert.are.equal(1, #c.ns.char.wish["Barrow Deeps"])
        assert.is_truthy(UI.Wished("Barrow Deeps", c.ns.char.wish["Barrow Deeps"][1]))

        view:SetQuery("hexcal")
        assert.are.equal("Search", view.title:GetText())
        local places = {}
        for _, b in ipairs(view.instanceButtons) do
            if b:IsShown() then places[#places + 1] = b.inst.name end
        end
        assert.are.same({ "Barrow Deeps" }, places)
        assert.are.equal("Well of Sorrow", view.bossButtons[1].name:GetText())
        assert.is_false(view.bossButtons[2]:IsShown())
        view.bossButtons[1].scripts.OnClick(view.bossButtons[1], "LeftButton")
        view:SetQuery("")
        assert.are.equal("Barrow Deeps", view.title:GetText())
        local back = 0
        for _, b in ipairs(view.instanceButtons) do
            if b:IsShown() then back = back + 1 end
        end
        assert.is_true(back > 1)

        local history = button("Loot history")
        history.scripts.OnClick(history, "LeftButton")
        assert.is_false(view:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("folds a boss's drops under its heading, all of them at once, and the boss column", function()
        local c, world = client()
        inside(c, nil)
        c.ns.UI:Toggle("loot")
        world:Advance(1)
        local view
        for _, f in ipairs(c.frames) do
            if rawget(f, "ghostJournal") then view = f end
        end
        view:Open("Barrow Deeps")
        local function shown()
            local heads, items = 0, 0
            for _, r in ipairs(view.rows) do
                if r:IsShown() then
                    if r.itemId then items = items + 1 else heads = heads + 1 end
                end
            end
            return heads, items
        end
        local function click(f) f.scripts.OnClick(f, "LeftButton") end
        local heads, all = shown()
        assert.is_true(heads > 1 and all > 10)
        local first = #c.ns.Journal.Drops("Barrow Deeps")[1][2]

        click(view.rows[1])
        assert.are.same({ heads, all - first }, { shown() })
        view:SetQuery("barrow")
        assert.are.equal(all, select(2, shown()))
        view:SetQuery("")
        click(view.rows[1])
        assert.are.same({ heads, all }, { shown() })

        click(view.foldAll)
        assert.are.same({ heads, 0 }, { shown() })
        assert.are.equal("Open all", view.foldAll:GetText())
        view:Open("Hyjal Summit")
        assert.is_true(select(2, shown()) > 0)
        view:Open("Barrow Deeps")
        click(view.foldAll)
        assert.are.same({ heads, all }, { shown() })

        local column = view.bossButtons[1].parent.parent.parent.parent
        for _, f in ipairs({ column:GetChildren() }) do
            if f.frameType == "Button" then click(f) end
        end
        assert.are.equal(16, column:GetWidth())
        assert.is_false(view.bossButtons[1]:IsVisible())
        assert.are.same({}, c.errors)
    end)
    it("puts the Journal and its drawers away when a player's loot history opens", function()
        local c = client()
        local UI = c.ns.UI
        UI:Toggle("loot")
        local view = UI.journalView
        view:OpenBoss("Barrow Deeps", "Amethrax")
        assert.is_true(view.planBox:IsVisible())
        UI:Toggle("overview")
        UI:OpenPlayerLoot(c.ns:PlayerKey())
        c.world:Advance(1)
        for _, f in ipairs({ view, view.planBox, view.viewerSide, view.bossFold.column, view.sideFold.column }) do
            assert.is_false(f:IsVisible())
        end
        view:OpenBoss("Barrow Deeps", "Chillhowl")
        c.world:Advance(1)
        assert.is_false(view:IsVisible())
        assert.are.same({}, c.errors)
    end)
    it("shows a raid boss's page with its drops and a team's plan, edited by its leader", function()
        local c = client()
        inside(c, "Onyxia's Lair")
        local UI, L = c.ns.UI, c.ns.Ledger
        local me = c.ns:PlayerKey()
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 40, leader = me }))
        UI:Toggle("loot")
        local view
        for _, f in ipairs(c.frames) do
            if rawget(f, "ghostJournal") then view = f end
        end
        local key = UI.StrategyKey("Onyxia's Lair", "Onyxia")
        assert.are.equal("Onyxia", select(2, view:Picked()))
        assert.is_false(view.bossButtons[1]:GetParent():GetParent():GetParent():IsVisible())
        assert.is_true(view.planBar:IsVisible())
        local p = view.panels[key]
        assert.is_true(p:IsShown())
        assert.is_true(view.planBar:IsVisible())
        assert.is_true(view.team:IsShown())
        assert.are.equal("Nothing yet", p.cols[1].text:GetText())

        assert.is_true(p.edit:IsShown())
        p.edit.scripts.OnClick(p.edit, "LeftButton")
        assert.is_true(p.cols[1].edit:IsShown())
        p.cols[1].edit.box:SetText("Face her away. Wait for 5 sunders.")
        p.cols[2].edit.box:SetText("Main tank: Tester\nOff tank: Bob")
        p.save.scripts.OnClick(p.save, "LeftButton")
        local s = UI.Strategy("t1", key)
        assert.are.equal("Face her away. Wait for 5 sunders.", s.strat)
        assert.are.equal("Main tank: Tester\nOff tank: Bob", s.assign)
        assert.is_nil(s.note)
        assert.are.equal(me, s.by)
        assert.is_false(p.cols[1].edit:IsShown())
        assert.is_true(UI.HasStrategy("t1", key))

        c.env.IsInRaid = function() return true end
        view:Refresh()
        assert.is_true(p.post:IsShown())
        p.post.scripts.OnClick(p.post, "LeftButton")
        local said = {}
        for _, line in ipairs(c.chat) do
            if line.chatType == "RAID" then said[#said + 1] = line.text end
        end
        assert.are.same({ "Onyxia: Main tank: Tester", "Off tank: Bob" }, said)

        local note = c.ns.Scratchpad:Plan("t1", key)
        assert.are.equal("Face her away. Wait for 5 sunders.", (c.ns.Scratchpad:PlanText(note, "strat")))
        p.draw.scripts.OnClick(p.draw, "LeftButton")
        assert.is_false(view:IsVisible())
        assert.is_true(c.ns.Scratchpad:MayEdit(note))
        UI:OpenPlan("t1", key)
        assert.is_true(view:IsVisible())
        assert.are.equal("Onyxia", select(2, view:Picked()))

        view:OpenBoss("Onyxia's Lair", nil)
        assert.are.equal("Onyxia", select(2, view:Picked()))
        c.ns.GetItemInfo = function(id)
            if id == 278932 then
                return "Undertow Legplates", nil, 4, 60, 60, "Armor", "Plate", 1, "INVTYPE_LEGS", 1
            end
        end
        c.env.INVTYPE_LEGS = "Legs"
        view:OpenBoss("Barrow Deeps", nil)
        local function shownItems()
            local count = 0
            for _, r in ipairs(view.rows) do
                if r:IsShown() and r.itemId then count = count + 1 end
            end
            return count
        end
        local all = shownItems()
        view.slotFilter.scripts.OnClick(view.slotFilter, "RightButton")
        local legs
        for _, item in ipairs(c.lastMenu) do
            if item.text == "Legs" then legs = item end
        end
        legs.args[2]()
        assert.are.equal(4, shownItems())
        assert.are.equal("Legs", view.hSlot:GetText():match("Legs"))
        view.slotFilter.scripts.OnClick(view.slotFilter, "RightButton")
        c.lastMenu[1].args[2]()
        assert.are.equal(all, shownItems())
        view:OpenBoss("Onyxia's Lair", nil)
        assert.is_true(view.planBar:IsVisible())

        assert.are.equal("a || b", UI.StrategyColour("a | b"))
        assert.are.same({}, c.errors)
    end)
    it("lists plans for the teams a player is slotted on or filled in for, and every team for an officer", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        local ann = helpers.client({ name = "Ann", rankIndex = 4, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local L = gm.ns.Ledger
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }))
        assert.is_true(L:Add("team.create", { id = "t2", name = "Alt", size = 10, leader = "Gm-Realm" }))
        world:Advance(10)
        local function names(c)
            local out = {}
            for _, t in ipairs(c.ns.UI.StrategyTeams()) do out[#out + 1] = t[2] end
            return out
        end
        assert.are.same({ "Alt", "Core" }, names(gm))
        assert.are.equal("t2", gm.ns.UI.StrategyTeam(10))
        assert.are.same({ { "t1", "Core" } }, gm.ns.UI.StrategyTeams(20))
        assert.are.same({}, gm.ns.UI.StrategyTeams(40))
        assert.are.same({}, names(ann))
        assert.is_nil(ann.ns.UI.StrategyTeam())
        assert.is_true(L:Add("team.member", { id = "t1", m = "Ann-Realm", op = "add" }))
        local days = math.floor(L:Now() / L.DAY) + 1
        local ev = "t2@" .. L._dayKey(days) .. "@1200"
        world:Advance(10)
        assert.is_true(ann.ns.Ledger:Add("fill", { ev = ev, op = "ask", m = "Ann-Realm" }))
        world:Advance(10)
        assert.are.same({ "Core" }, names(ann))
        assert.is_true(L:Add("fill", { ev = ev, op = "give", m = "Ann-Realm" }))
        world:Advance(10)
        assert.are.same({ "Alt", "Core" }, names(ann))
        assert.are.equal("t1", ann.ns.UI.StrategyTeam())
    end)
    it("colours a plan's names by the team's slotted member first, then mains, then anyone", function()
        local world = helpers.world()
        world:AddMember(helpers.GUILD, { name = "Vegas Jacksyn-Realm", class = "WARRIOR" })
        world:AddMember(helpers.GUILD, { name = "Vegas Arcane-Realm", class = "MAGE" })
        world:AddMember(helpers.GUILD, { name = "Tsiana Ebonguard-Realm", class = "PALADIN" })
        world:AddMember(helpers.GUILD, { name = "Tsiana Aaa-Realm", class = "MAGE" })
        local c = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        c.env.RAID_CLASS_COLORS = { WARRIOR = { r = 1, g = 0, b = 0 }, MAGE = { r = 0, g = 0, b = 1 },
            PALADIN = { r = 0, g = 1, b = 0 } }
        world:Advance(30)
        local L, UI = c.ns.Ledger, c.ns.UI
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }))
        assert.is_true(L:Add("team.member", { id = "t1", m = "Tsiana Ebonguard-Realm", op = "add" }))
        assert.is_true(L:Add("alt.set", { m = "Vegas Arcane-Realm", main = "Vegas Jacksyn-Realm" }))
        world:Advance(5)
        local red, blue, green = "|cffff0000", "|cff0000ff", "|cff00ff00"
        assert.are.equal("@" .. red .. "Vegas|r: MT", UI.StrategyColour("@Vegas: MT"))
        assert.are.equal("@" .. blue .. "Tsiana|r: adds", UI.StrategyColour("@Tsiana: adds"))
        assert.are.equal("@" .. green .. "Tsiana|r: adds", UI.StrategyColour("@Tsiana: adds", "t1"))
        assert.are.same({}, c.errors)
    end)

    local GEAR = {
        [278932] = { "INVTYPE_LEGS", 4, 4 },
        [278661] = { "INVTYPE_2HWEAPON", 2, 8 },
        [278927] = { "INVTYPE_FINGER", 4, 0 },
        [278930] = { "INVTYPE_FEET", 4, 1 },
        [277178] = { "INVTYPE_NON_EQUIP_IGNORE", 15, 0 },
        [279034] = { "", 15, 0, "Classes: Hunter, |cff3fc7ebMage|r, Druid" },
        [900001] = { "INVTYPE_CLOAK", 4, 1 },
        [900002] = { "INVTYPE_WEAPONOFFHAND", 2, 13 },
        [900003] = { "INVTYPE_WAIST", 4, 1, "Classes: Priest" },
        [900004] = { "", 9, 2, "Classes: Mage" },
        [900005] = { "INVTYPE_RELIC", 4, 8 },
    }

    local function geared(class, label)
        local c, world = client()
        c.env.UnitClass = function() return label, class end
        c.env.ITEM_CLASSES_ALLOWED = "Classes: %s"
        c.env.C_TooltipInfo = { GetItemByID = function(id)
            local g = GEAR[id]
            return { lines = { { leftText = "Name" }, { leftText = g and g[4] } } }
        end }
        c.ns.GetItemInfoInstant = function(id)
            local g = GEAR[id] or { "", 15, 0 }
            return id, "", "", g[1], 1, g[2], g[3]
        end
        c.ns.GetItemInfo = function(id) return "Item " .. id end
        return c, world
    end

    it("knows what each class can wear", function()
        local want = {
            { "WARRIOR", "Warrior", { 278661, 278927, 278930, 278932, 900001, 900002 } },
            { "MAGE", "Mage", { 278927, 278930, 279034, 900001 } },
            { "PRIEST", "Priest", { 278927, 278930, 900001, 900003 } },
            { "SHAMAN", "Shaman", { 278927, 278930, 900001 } },
            { "DRUID", "Druid", { 278927, 278930, 279034, 900001, 900005 } },
        }
        for _, w in ipairs(want) do
            local c = geared(w[1], w[2])
            local got = {}
            for id in pairs(GEAR) do
                if c.ns.Journal.CanWear(id) then got[#got + 1] = id end
            end
            table.sort(got)
            assert.are.same(w[3], got, w[1])
        end
    end)

    it("asks again about a tier token until the game has loaded it", function()
        local c = geared("MAGE", "Mage")
        local loaded = false
        c.ns.GetItemInfo = function(id) return loaded and "Item " .. id or nil end
        local read = c.env.C_TooltipInfo.GetItemByID
        c.env.C_TooltipInfo.GetItemByID = function(id) return loaded and read(id) or nil end
        assert.is_false(c.ns.Journal.CanWear(279034))
        loaded = true
        assert.is_true(c.ns.Journal.CanWear(279034))
    end)

    it("shows only wearable drops while the box is ticked, in lists and search", function()
        local c = geared("MAGE", "Mage")
        c.ns.UI:Toggle("loot")
        local view, box
        for _, f in ipairs(c.frames) do
            if rawget(f, "ghostJournal") then view = f end
            if rawget(f, "wearable") then box = f.wearable end
        end
        local function ids()
            local out = {}
            for _, r in ipairs(view.rows) do
                if r:IsShown() and r.itemId then out[#out + 1] = r.itemId end
            end
            table.sort(out)
            return out
        end
        view:OpenBoss("Barrow Deeps", "Well of Sorrow")
        local all = #ids()
        assert.is_true(box:IsShown())
        box:SetChecked(true)
        box:GetScript("OnClick")(box)
        assert.are.same({ 278927, 278930 }, ids())
        assert.is_true(c.ns.char.journalWearable)
        view:SetQuery("hexcalibur")
        assert.are.same({}, ids())
        assert.are.equal("Nothing wearable here", view.empty:GetText())
        view:SetQuery("")
        view:OpenBoss("Barrow Deeps", "Chillhowl")
        assert.are.same({}, ids())
        assert.is_true(view.empty:IsShown())
        view:OpenBoss("Barrow Deeps", "Well of Sorrow")
        box:SetChecked(false)
        box:GetScript("OnClick")(box)
        assert.are.equal(all, #ids())
        assert.is_nil(c.ns.char.journalWearable)
    end)

    it("filters by armor type and slot together", function()
        local c = geared("MAGE", "Mage")
        local function got(...)
            local picks, out = {}, {}
            for _, key in ipairs({ ... }) do picks[key] = true end
            for id in pairs(GEAR) do
                if c.ns.Journal.IsGear(id, picks) then out[#out + 1] = id end
            end
            table.sort(out)
            return out
        end
        assert.are.same({ 278930, 900003 }, got("cloth"))
        assert.are.same({ 278932 }, got("plate"))
        assert.are.same({ 278930 }, got("cloth", "feet"))
        assert.are.same({}, got("plate", "feet"))
        assert.are.same({ 278927, 278930, 900003 }, got("cloth", "ring"))
        assert.are.same({ 278927 }, got("ring"))
        assert.are.same({ 279034 }, got("hands"))
        assert.are.same({ 278661, 900002 }, got("twohand", "offhand"))
        assert.are.same({ 900001, 900005 }, got("back", "relic"))
        assert.are.equal(11, #got())
    end)

    it("picks several gear types from one list and remembers them for the character", function()
        local c = geared("MAGE", "Mage")
        c.ns.UI:Toggle("loot")
        local view, gear
        for _, f in ipairs(c.frames) do
            if rawget(f, "ghostJournal") then view = f end
            if rawget(f, "gear") and rawget(f, "wearable") then gear = f.gear end
        end
        local function ids()
            local out = {}
            for _, r in ipairs(view.rows) do
                if r:IsShown() and r.itemId then out[#out + 1] = r.itemId end
            end
            table.sort(out)
            return out
        end
        local function pick(label)
            for _, f in ipairs(c.frames) do
                if rawget(f, "tick") and rawget(f, "box") and f:IsShown() and f.label:GetText() == label then
                    return f:GetScript("OnClick")(f)
                end
            end
            error("no choice " .. label)
        end
        view:OpenBoss("Barrow Deeps", "Well of Sorrow")
        assert.are.equal("All gear", gear.text:GetText())
        gear:GetScript("OnClick")(gear)
        pick("Ring")
        assert.are.equal("Ring", gear.text:GetText())
        assert.are.same({ 278927 }, ids())
        pick("Two-handed")
        pick("Slot")
        assert.are.equal("2 picked", gear.text:GetText())
        assert.are.same({ 278661, 278927 }, ids())
        assert.are.same({ ring = true, twohand = true }, c.ns.char.journalGear)
        view:SetWearableOnly(true)
        assert.are.same({ 278927 }, ids())
        view:SetWearableOnly(false)
        pick("Ring")
        assert.are.same({ 278661 }, ids())
        pick("All gear")
        assert.are.equal("All gear", gear.text:GetText())
        assert.is_nil(c.ns.char.journalGear)
    end)

    it("knows the six pieces of every class and spec for each tier token", function()
        local c = geared("DRUID", "Druid")
        local J, seen, n = c.ns.Journal, {}, 0
        for id in pairs(c.ns.TIER_TOKENS) do
            for _, p in ipairs(J.TierPieces(id)) do
                assert.is_number(p.id)
                assert.is_nil(seen[p.id])
                seen[p.id] = true
                n = n + 1
            end
        end
        assert.are.equal(108, n)
        assert.are.equal("DRUID", J.TierPieces(279034)[1].class)
        assert.are.equal(6, #J.TierPieces(279034))
        assert.are.equal(4, #J.TierPieces(279034, true))
        assert.is_nil(J.TierPieces(278932))
    end)

    it("lists what a tier token turns into when it is clicked, and hides it again", function()
        local c = geared("MAGE", "Mage")
        c.ns.UI:Toggle("loot")
        local view
        for _, f in ipairs(c.frames) do
            if rawget(f, "ghostJournal") then view = f end
        end
        local function shown()
            local rows, order = {}, {}
            for _, r in ipairs(view.rows) do
                if r:IsShown() and r.itemId then
                    rows[r.itemId] = r
                    order[#order + 1] = r.itemId
                end
            end
            return rows, order
        end
        view:OpenBoss("Barrow Deeps", "Ravus and Darlissa")
        local rows, order = shown()
        local before, token = #order, rows[279034]
        assert.is_true(token.box:IsShown())
        assert.is_nil(rows[280451])
        token:GetScript("OnClick")(token)
        rows, order = shown()
        assert.are.equal(before + 6, #order)
        assert.are.equal("All specs", rows[280451].typeText:GetText())
        assert.is_truthy(rows[280451].slot:GetText():find("Mage", 1, true))
        assert.is_false(rows[280451].want:IsShown())
        for i, id in ipairs(order) do
            if id == 279034 then assert.are.equal(280451, order[i + 1]) end
        end
        view:SetWearableOnly(true)
        assert.is_nil(shown()[280893])
        assert.is_truthy(shown()[280451])
        view:SetWearableOnly(false)
        token = shown()[279034]
        token:GetScript("OnClick")(token)
        order = select(2, shown())
        assert.are.equal(before, #order)
    end)
end)
