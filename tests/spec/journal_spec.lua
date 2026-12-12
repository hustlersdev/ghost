-- The Loot page's Journal: GHOST's own loot journal of Forever's raids, its search and the instance the player is in.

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
            for _, h in ipairs(hits) do assert.are.equal("Onyxia's Lair", h.instance) end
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

    it("knows the instance the player is in, by its name with any apostrophe", function()
        local c = client()
        inside(c, nil)
        assert.is_nil(c.ns.Journal.Current())
        inside(c, "Onyxia\226\128\153s Lair")
        assert.are.equal("Onyxia's Lair", c.ns.Journal.Current())
        inside(c, "The Deadmines")
        assert.is_nil(c.ns.Journal.Current())
    end)

    it("opens the Raids page on raid and boss drawers, the raid the player is in open, with a wishlist", function()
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
        local view
        for _, f in ipairs(c.frames) do
            if rawget(f, "ghostJournal") then view = f end
        end
        local function row(kind, text)
            for _, f in ipairs(view.pools[kind]) do
                if f:IsShown() and f.name:GetText() == text then return f end
            end
        end
        assert.is_true(button("Journal").on)
        assert.is_false(button("Loot history").on)
        assert.is_true(view:IsOpen("Hyjal Summit"))
        assert.is_false(view:IsOpen("Barrow Deeps"))
        assert.is_nil(row("boss", "Chillhowl"))

        -- Walking into another raid opens its drawer.
        inside(c, "Barrow Deeps")
        c:Fire("ZONE_CHANGED_NEW_AREA")
        assert.is_true(view:IsOpen("Barrow Deeps"))
        local chill = row("boss", "Chillhowl")
        assert.is_truthy(chill)

        -- A boss's drawer opens on its drops, and shuts again.
        chill.scripts.OnClick(chill, "LeftButton")
        assert.is_true(view:IsOpen("Barrow Deeps", "Chillhowl"))
        local want = button("Wishlist")
        want.scripts.OnClick(want, "LeftButton")
        assert.are.equal(1, #c.ns.char.wish["Barrow Deeps"])
        assert.is_truthy(UI.Wished("Barrow Deeps", c.ns.char.wish["Barrow Deeps"][1]))
        chill = row("boss", "Chillhowl")
        chill.scripts.OnClick(chill, "LeftButton")
        assert.is_false(view:IsOpen("Barrow Deeps", "Chillhowl"))

        -- A search opens what matches and nothing else; clearing it puts the drawers back.
        view:SetQuery("ony")
        assert.is_truthy(row("raid", "Onyxia's Lair"))
        assert.is_nil(row("raid", "Barrow Deeps"))
        view:SetQuery("")
        assert.is_truthy(row("raid", "Barrow Deeps"))
        assert.is_nil(row("boss", "Onyxia"))
        local fold = button("Fold all")
        fold.scripts.OnClick(fold, "LeftButton")
        assert.is_false(view:IsOpen("Barrow Deeps"))

        local history = button("Loot history")
        history.scripts.OnClick(history, "LeftButton")
        assert.is_false(view:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("keeps a team's plan in each raid boss's drawer, edited by its leader and posted to raid chat", function()
        local c = client()
        inside(c, "Onyxia's Lair")
        local UI, L = c.ns.UI, c.ns.Ledger
        local me = c.ns:PlayerKey()
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 20, leader = me }))
        UI:Toggle("loot")
        local view
        for _, f in ipairs(c.frames) do
            if rawget(f, "ghostJournal") then view = f end
        end
        view:Open("Onyxia's Lair", "Onyxia")
        local key = UI.StrategyKey("Onyxia's Lair", "Onyxia")
        local p = view.panels[key]
        assert.is_truthy(p)
        assert.is_true(p:IsShown())
        assert.are.equal("Nothing yet", p.cols[1].text:GetText())

        -- The leader edits, and a save writes only the boxes that changed.
        assert.is_true(p.edit:IsShown())
        p.edit.scripts.OnClick(p.edit, "LeftButton")
        assert.is_true(p.cols[1].edit:IsShown())
        p.cols[1].edit.box:SetText("Face her away. Wait for 5 sunders.")
        p.cols[2].edit.box:SetText("Main tank: Tester\nOff tank: Bob")
        p.save.scripts.OnClick(p.save, "LeftButton")
        local s = L:Strategy("t1", key)
        assert.are.equal("Face her away. Wait for 5 sunders.", s.strat)
        assert.are.equal("Main tank: Tester\nOff tank: Bob", s.assign)
        assert.is_nil(s.note)
        assert.are.equal(me, s.by)
        assert.is_false(p.cols[1].edit:IsShown())
        assert.is_true(UI.HasStrategy("t1", key))

        -- In a raid the assignments go to raid chat, the boss named on the first line.
        assert.are.same({ "Onyxia: Main tank: Tester", "Off tank: Bob" },
            UI.AssignmentLines("Onyxia", s.assign))
        c.env.IsInRaid = function() return true end
        view:Refresh()
        assert.is_true(p.post:IsShown())
        p.post.scripts.OnClick(p.post, "LeftButton")
        local said = {}
        for _, line in ipairs(c.chat) do
            if line.chatType == "RAID" then said[#said + 1] = line.text end
        end
        assert.are.same({ "Onyxia: Main tank: Tester", "Off tank: Bob" }, said)

        -- The game's codes in a box are shown as written, never read.
        assert.are.equal("a || b", UI.StrategyColour("a | b"))
        assert.are.same({}, c.errors)
    end)
end)
