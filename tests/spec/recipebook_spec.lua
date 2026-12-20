local helpers = require("helpers")

local function book()
    local c = helpers.client({ login = false }):Load()
    return c, c.ns.RecipeBook
end

describe("RecipeBook", function()
    it("loads every Forever recipe with its profession", function()
        local _, R = book()
        local list = R:Entries()
        assert.is_true(#list > 2000)
        local profs = {}
        for _, prof in ipairs(R:Professions()) do profs[prof] = 0 end
        for _, e in ipairs(list) do
            assert.is_number(e.spell)
            assert.is_number(e.skill)
            assert.are.equal(e.creates or -e.spell, e.id)
            profs[e.prof] = profs[e.prof] + 1
        end
        for _, prof in ipairs({ "Alchemy", "Blacksmithing", "Cooking", "Enchanting", "Engineering", "First Aid",
            "Leatherworking", "Tailoring", "Mining" }) do
            assert.is_true(profs[prof] > 0, prof)
        end
    end)

    it("parses sources, quests and wrapped source lines", function()
        local R = book().ns.RecipeBook
        local parsed = R._parse({
            npc = "Vendor One|A|12\nBoss Two||\nVendor Three|H|14",
            quest = { "Big Quest|30|H|14" },
            source = "T:500\nV:1.3;Q:1\nB:2@36@1581\n+W:10.20",
            professions = { Cooking = "100,1,200,300,,1\n101,25,,301,72.5,2\n102,40,202,,,3\n103,0,,,,", },
        })
        local by = parsed.bySpell
        assert.are.equal(4, #parsed.list)
        assert.are.equal(-101, by[101].id)
        assert.are.equal("Trainer", R.Kinds(by[100]))
        assert.are.equal("Vendor or quest", R.Kinds(by[101]))
        assert.are.equal("Drop", R.Kinds(by[102]))
        assert.are.equal("Starter", R.Kinds(by[103]))
        assert.are.same({ 72, 5 }, by[101].rep)
        R.book = parsed
        local where = R:Where(by[100])
        assert.are.equal("Any Cooking trainer (5s)", where[1].text)
        where = R:Where(by[101])
        assert.are.equal("Vendor", where[1].kind)
        assert.truthy((where[1].text .. where[2].text):find("Vendor One", 1, true))
        assert.are.equal("Quest", where[3].kind)
        assert.truthy(where[3].text:find("Big Quest (level 30)", 1, true))
        where = R:Where(by[102])
        assert.are.equal(2, #where)
        assert.truthy(where[2].text:find("World drop (mobs level 10 to 20)", 1, true))
        assert.are.equal("Known when the profession is learned", R:Where(by[103])[1].text)
    end)
end)

describe("RecipeBook trainers", function()
    it("rejoins a source list wrapped over several lines", function()
        local R = book().ns.RecipeBook
        local parsed = R._parse({
            source = "T:100@1.2.\n~3.4\n+V:5",
            professions = { Cooking = "100,1,200,,,1" },
        })
        assert.are.equal("T:100@1.2.3.4;V:5", parsed.bySpell[100].source)
    end)

    it("names the trainers on the player's side with a map point, and keeps the old line without them", function()
        local R = book().ns.RecipeBook
        local parsed = R._parse({
            npc = "Trainer Horde|H|1|1411|47.2|52.6\nTrainer Ally|A|14|1426|40|40\nTrainer Both||12",
            source = "T:100@1.2.3\nT:200",
            professions = { Cooking = "100,1,200,,,1\n101,5,201,,,2" },
        })
        R.book = parsed
        local where = R:Where(parsed.bySpell[100])
        assert.are.equal(2, #where)
        assert.are.equal("Trainer", where[1].kind)
        local names = where[1].text .. where[2].text
        assert.truthy(names:find("Trainer Horde", 1, true))
        assert.truthy(names:find("Trainer Both", 1, true))
        assert.falsy(names:find("Trainer Ally", 1, true))
        local own = where[1].text:find("Trainer Horde", 1, true) and where[1] or where[2]
        assert.are.equal(1411, own.point.map)
        assert.are.equal("Trainer Horde", own.point.title)
        assert.is_true(math.abs(own.point.x - 0.472) < 1e-9 and math.abs(own.point.y - 0.526) < 1e-9)
        assert.truthy(own.text:find("1s", 1, true))
        assert.are.equal("Any Cooking trainer (2s)", R:Where(parsed.bySpell[101])[1].text)
    end)
end)

describe("Find on the map", function()
    it("opens the game map on the spot and glides OpenMap there", function()
        local world = helpers.world()
        local c = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(5)
        local opened, glide = nil, nil
        c.env.C_Map = c.env.C_Map or {}
        c.env.C_Map.OpenWorldMap = function(map) opened = map end
        c.env.OpenMapAPI = {
            Showing = function() return "stitched" end,
            WorldFromMap = function(map, x, y) return map + x, y end,
            ShowWorld = function(u, v) glide = { u, v } end,
        }
        c.ns.UI.ShowOnMap({ map = 1426, x = 0.5, y = 0.25, title = "Thamner Pol" })
        world:Advance(1)
        assert.are.equal(1426, opened)
        assert.are.same({ 1426.5, 0.25 }, glide)
        assert.are.same({}, c.errors)
    end)
end)

describe("Recipe library page", function()
    it("lists every recipe, filters by search, sorts and marks guild crafters", function()
        local world = helpers.world()
        local c = helpers.client({ name = "Tester", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local first = c.ns.RecipeBook:Entries()[1]
        local guild = c.ns:GuildData()
        local key = c.ns:PlayerKey()
        guild.reports[key] = guild.reports[key] or { key = key }
        guild.reports[key].rec = { [first.prof] = { first.id } }
        c.ns.Roster:Changed()
        local UI = c.ns.UI
        UI:Toggle("crafting")
        local function button(text)
            for i = #c.frames, 1, -1 do
                local f = c.frames[i]
                if f.frameType == "Button" and f.GetText and f:GetText() == text and f:IsShown() then return f end
            end
        end
        local function shown()
            local out = {}
            for _, f in ipairs(c.frames) do
                local e = rawget(f, "entry")
                if f.frameType == "Button" and rawget(f, "cells") and f:IsShown() and e and e.spell then
                    out[#out + 1] = e
                end
            end
            return out
        end
        local toggle = button("Recipe library")
        toggle.scripts.OnClick(toggle, "LeftButton")
        local rows = shown()
        assert.is_true(#rows > 5)
        assert.is_true(#rows < 60)
        for i = 2, #rows do
            assert.is_true(rows[i - 1].prof < rows[i].prof
                or (rows[i - 1].prof == rows[i].prof and rows[i - 1].skill <= rows[i].skill))
        end
        local known
        for _, e in ipairs(c.ns.RecipeBook:Entries()) do
            if e.spell == first.spell then known = e end
        end
        assert.are.equal(1, #known.crafters)
        for _, f in ipairs(c.frames) do
            local e = rawget(f, "entry")
            if f.frameType == "Button" and rawget(f, "cells") and f:IsShown() and e == rows[1] then
                f.scripts.OnClick(f, "LeftButton")
            end
        end
        local back = button("Guild recipes")
        back.scripts.OnClick(back, "LeftButton")
        assert.are.equal(0, #shown())
        assert.are.same({}, c.errors)
    end)
end)
