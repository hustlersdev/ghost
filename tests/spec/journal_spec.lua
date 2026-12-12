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
        assert.is_true(button("Journal").on)
        assert.is_false(button("Loot history").on)
        assert.are.equal("Hyjal Summit", (view:Picked()))

        -- Walking into another raid opens it.
        inside(c, "Barrow Deeps")
        c:Fire("ZONE_CHANGED_NEW_AREA")
        assert.are.equal("Barrow Deeps", (view:Picked()))

        -- A boss narrows the drops to it, and All bosses widens them again.
        local chill = bossRow("Chillhowl")
        chill.scripts.OnClick(chill, "LeftButton")
        assert.are.equal("Chillhowl", select(2, view:Picked()))
        local all = bossRow("All bosses")
        all.scripts.OnClick(all, "LeftButton")
        assert.is_nil(select(2, view:Picked()))

        -- A raid drop goes on the same wishlist as the Soft reserves tab's.
        local want = button("Wishlist")
        want.scripts.OnClick(want, "LeftButton")
        assert.are.equal(1, #c.ns.char.wish["Barrow Deeps"])
        assert.is_truthy(UI.Wished("Barrow Deeps", c.ns.char.wish["Barrow Deeps"][1]))

        view:SetQuery("ony")
        assert.are.equal("Search", view.title:GetText())
        view:SetQuery("")
        assert.are.equal("Barrow Deeps", view.title:GetText())

        local history = button("Loot history")
        history.scripts.OnClick(history, "LeftButton")
        assert.is_false(view:IsShown())
        assert.are.same({}, c.errors)
    end)
end)
