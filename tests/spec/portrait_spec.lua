local helpers = require("helpers")

describe("Character drawer portrait", function()
    local SWORD = "|cff0070dd|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r"
    local HELM = "|cffa335ee|Hitem:16921::::::::60:::::|h[Halo of Transcendence]|h|r"

    local function record(c, opts)
        opts = opts or {}
        local models = {}
        local make = c.env.CreateFrame
        c.env.CreateFrame = function(kind, ...)
            local f = make(kind, ...)
            if kind == "PlayerModel" or kind == "DressUpModel" then
                f.calls = {}
                for _, m in ipairs({ "SetUnit", "SetCustomRace", "Undress", "TryOn", "ClearModel",
                    "SetPortraitZoom", "SetRotation", "SetCreature" }) do
                    rawset(f, m, function(_, ...) f.calls[#f.calls + 1] = { m, ... } end)
                end
                rawset(f, "GetModelFileID", function() if not opts.uncached then return 123 end end)
                if opts.noRace then rawset(f, "SetCustomRace", false) end
                models[kind] = f
            end
            return f
        end
        return models
    end

    local function called(model, name)
        local out = {}
        for _, call in ipairs(model and model.calls or {}) do
            if call[1] == name then out[#out + 1] = call end
        end
        return out
    end

    local function setup(opts)
        local world = helpers.world()
        local c = helpers.client({ name = "Gm", rankIndex = 0, officer = true, skipUI = false,
            allowMissing = true }, world)
        local ann = helpers.client({ name = "Ann", rankIndex = 3, sex = 3, gear = { [1] = HELM, [16] = SWORD } },
            world)
        world:Advance(30)
        c.ns.char.setup = "done"
        local models = record(c, opts)
        return c, world, ann:FullName(), models
    end

    it("sends race and sex with the gear report and reads them back", function()
        local c, _, key = setup()
        local m = c.ns.Roster:Get(key)
        assert.are.equal(2, m.race)
        assert.are.equal(3, m.sex)
        assert.is_truthy(m.gear[16])
        local clean = c.ns.Roster._sanitize({ key = key, updated = 5, race = "x", sex = 9 })
        assert.is_nil(clean.race)
        assert.is_nil(clean.sex)
    end)

    it("is on by default", function()
        local c = setup()
        assert.is_true(c.ns.UI.Portrait.Enabled())
    end)

    it("dresses a model from synced race, sex and gear when the character is not nearby", function()
        local c, world, key, models = setup()
        c.ns.UI:ShowMember(key)
        world:Advance(1)
        local dress = models.DressUpModel
        assert.is_truthy(dress)
        assert.are.same({ "SetUnit", "player" }, called(dress, "SetUnit")[1])
        assert.are.same({ "SetCustomRace", 2, 1 }, called(dress, "SetCustomRace")[1])
        assert.are.equal(1, #called(dress, "Undress"))
        assert.are.same({ HELM, SWORD }, { called(dress, "TryOn")[1][2], called(dress, "TryOn")[2][2] })
        assert.is_true(dress:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("slides the drawer's sections down to show the whole model and back", function()
        local c, world, key, models = setup()
        c.ns.UI:ShowMember(key)
        world:Advance(1)
        c.env.GetCursorPosition = function() return 0, 0 end
        c.ns.UI._slideMax = function() return 300 end
        local strip = c.ns.UI._drawer().modelStrip
        assert.is_true(strip:IsVisible())
        local function click()
            strip.scripts.OnMouseDown(strip, "LeftButton")
            strip.scripts.OnMouseUp(strip, "LeftButton")
        end
        click()
        world:Advance(1)
        assert.is_true(c.ns.UI._drawer().reveal)
        local zoom = called(models.DressUpModel, "SetPortraitZoom")
        assert.are.same({ "SetPortraitZoom", 0 }, zoom[#zoom])
        click()
        world:Advance(1)
        assert.is_false(c.ns.UI._drawer().reveal)
        assert.are.equal(0, c.ns.UI._drawer().slide)
        zoom = called(models.DressUpModel, "SetPortraitZoom")
        assert.are.same({ "SetPortraitZoom", 1 }, zoom[#zoom])
        assert.are.same({}, c.errors)
    end)

    it("gives the portrait the whole title section with nothing dark over it", function()
        local c, world, key = setup()
        c.ns.UI:ShowMember(key)
        world:Advance(1)
        local drawer = c.ns.UI._drawer()
        local holder = c.ns.UI.Portrait.Attach(drawer)
        assert.is_nil(holder.wash)
        assert.are.equal("BOTTOMRIGHT", holder.view.lastPoint[1])
        assert.is_true(holder.view.lastPoint[2] >= 0)
        assert.are.equal(4, drawer.icon.lastPoint[2])
        assert.are.same({}, c.errors)
    end)

    it("shows the live model of a group member in sight", function()
        local c, world, key, models = setup()
        c.env.IsInRaid = function() return false end
        c.env.UnitName = function(unit)
            if unit == "player" then return "Gm" end
            if unit == "party2" then return "Ann" end
        end
        c.env.UnitIsVisible = function() return true end
        c.env.UnitIsConnected = function() return true end
        c.ns.UI:ShowMember(key)
        world:Advance(1)
        local live = models.PlayerModel
        assert.is_truthy(live)
        assert.are.same({ "SetUnit", "party2" }, called(live, "SetUnit")[1])
        assert.is_true(live:IsShown())
        assert.are.equal(1, #called(live, "SetPortraitZoom"))
    end)

    it("dresses a stock NPC of the same race and sex when the model cannot take another race", function()
        local c, world, key, models = setup({ noRace = true })
        local m = c.ns.Roster:Get(key)
        c.ns.UI:ShowMember(key)
        world:Advance(1)
        local dress = models.DressUpModel
        local stand = c.ns.UI.Portrait.Stand(m.race, m.sex)
        assert.is_truthy(stand)
        assert.are.same({ "SetCreature", stand }, called(dress, "SetCreature")[1])
        assert.are.equal(0, #called(dress, "SetCustomRace"))
        assert.is_true(#called(dress, "TryOn") > 0)
        assert.is_true(dress:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("asks again for a stock NPC the game has not loaded yet", function()
        local c, world, _, models = setup({ uncached = true })
        local host = c.env.CreateFrame("Frame", nil, c.env.UIParent)
        c.ns.UI.Portrait.Seat(host, { race = 1, sex = 2 })
        world:Advance(10)
        assert.are.equal(6, #called(models.DressUpModel, "SetCreature"))
        assert.is_nil(c.ns.UI.Portrait.Stand(1, 2))
        assert.is_false(models.DressUpModel:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("keeps class icons when no stock NPC fits the race", function()
        local P = require("helpers").client({ name = "Solo", skipUI = false }, helpers.world()).ns.UI.Portrait
        assert.is_nil(P.Stand(99, 2))
        assert.is_nil(P.Stand(1, 1))
        assert.are.equal(295, P.Stand(1, 2))
        assert.are.equal(6740, P.Stand(1, 3))
    end)

    it("puts a seat's stock face in once and keeps it while nothing changes", function()
        local c, world, _, models = setup()
        local P = c.ns.UI.Portrait
        local host = c.env.CreateFrame("Frame", nil, c.env.UIParent)
        assert.is_true(P.Seat(host, { race = 2, sex = 3, gear = { [3] = HELM, [5] = SWORD } }))
        world:Advance(1)
        local face = models.DressUpModel
        assert.are.same({ "SetCreature", 6929 }, called(face, "SetCreature")[1])
        assert.are.equal(1, #called(face, "TryOn"))
        assert.is_true(P.Seat(host, { race = 2, sex = 3, gear = { [3] = HELM, [5] = SWORD } }))
        world:Advance(1)
        assert.are.equal(1, #called(face, "SetCreature"))
        assert.is_false(P.Seat(host, nil))
        assert.is_false(face:IsShown())
        assert.is_true(P.Seat(host, { race = 5, sex = 2 }))
        world:Advance(1)
        assert.are.equal(2, #called(face, "SetCreature"))
        assert.is_false(P.Seat(host, nil))
        assert.is_false(face:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("shows nothing and clears the model when turned off", function()
        local c, world, key, models = setup()
        c.ns.UI:ShowMember(key)
        world:Advance(1)
        c.ns.char.look = c.ns.char.look or {}
        c.ns.char.look.portrait = false
        c.ns:Fire("LOOK_CHANGED")
        local dress = models.DressUpModel
        assert.is_false(dress:IsShown())
        assert.is_true(#called(dress, "ClearModel") >= 2)
        c.ns.UI:ShowMember(key)
        world:Advance(1)
        assert.is_false(dress:IsShown())
        assert.is_nil(models.PlayerModel)
    end)

    it("has a toggle in Settings, Appearance and in the setup's Look step", function()
        local c, world = setup()
        c.ns.UI:Toggle("settings")
        c.ns.UI:ShowSettings("appearance")
        world:Advance(1)
        local found
        for _, f in ipairs(c.frames) do
            if f.frameType == "FontString" and f:GetText() == "3D portraits" and f:IsVisible() then found = true end
        end
        assert.is_true(found)
        local src = assert(io.open("addon/GHOST/UI/Setup.lua")):read("*a")
        assert.truthy(src:find('{ "appearance", "3D models", only = { "3D portraits" } }', 1, true))
    end)
    it("keeps the dressed model as it is when the drawer refills with nothing new", function()
        local c, world, key, models = setup()
        c.ns.UI:ShowMember(key)
        world:Advance(1)
        local dress = models.DressUpModel
        c.ns:Fire("ROSTER_UPDATED")
        c.ns:Fire("LEDGER_UPDATED")
        c.ns.UI.Portrait._refreshAll(nil, "raid7")
        world:Advance(1)
        assert.are.equal(1, #called(dress, "Undress"))
        assert.is_true(dress:IsShown())
    end)

    it("takes a relayed copy of the same report that adds race and sex", function()
        local c = setup()
        local R = c.ns.Roster
        local old = { key = "X-Realm", updated = 10 }
        local new = { key = "X-Realm", updated = 10, race = 4, sex = 3 }
        local kept = R._merge(old, new, false, 100)
        assert.are.equal(old, kept)
        assert.are.same({ 4, 3 }, { kept.race, kept.sex })
        assert.is_nil(R._merge(kept, { key = "X-Realm", updated = 10 }, false, 100))
        local direct = { key = "X-Realm", updated = 10, race = 4, sex = 2 }
        assert.are.equal(direct, R._merge({ key = "X-Realm", updated = 10, relayed = true }, direct, true, 100))
    end)
end)
