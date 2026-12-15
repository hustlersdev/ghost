local helpers = require("helpers")

local INSTANCES = {
    { 701, "Barrow Deeps", 9001, 9002, 9003 },
    { 702, "Onyxia\226\128\153s Lair", 9011, 9012, 9013 },
}
local ENCOUNTERS = {
    [701] = { { "Amethrax", 801 }, { "Ravus & Darlissa", 802 } },
    [702] = { { "Onyxia", 811 } },
}
local FACES = { [801] = 7001, [802] = 7002, [811] = 7011 }

local function journal(calls)
    local tier = 1
    return {
        EJ_GetNumTiers = function() return 2 end,
        EJ_GetCurrentTier = function() return tier end,
        EJ_SelectTier = function(t)
            tier = t
            calls[#calls + 1] = "tier" .. t
        end,
        EJ_GetInstanceByIndex = function(i, raid)
            if tier ~= 2 or not raid then return nil end
            local row = INSTANCES[i]
            if not row then return nil end
            return row[1], row[2], "", row[3], row[4], row[5]
        end,
        EJ_SelectInstance = function() end,
        EJ_GetEncounterInfoByIndex = function(j, id)
            local e = (ENCOUNTERS[id] or {})[j]
            if e then return e[1], "", e[2] end
        end,
        EJ_GetCreatureInfo = function(_, encounter)
            return 1, "", "", 0, FACES[encounter]
        end,
    }
end

local function client(globals)
    local world = helpers.world()
    local c = helpers.client({ name = "Tester", rankIndex = 0, skipUI = false, allowMissing = true,
        globals = globals }, world)
    world:Advance(30)
    return c
end

describe("Raid art", function()
    it("finds raid art and boss portraits in the game's journal, then puts the tier back", function()
        local calls = {}
        local c = client(journal(calls))
        local Art = c.ns.Art
        local raid = Art.Raid("Barrow Deeps")
        assert.are.same({ lore = 9003, button = 9002, bg = 9001 }, raid)
        assert.are.equal(9013, Art.Raid("Onyxia's Lair").lore)
        assert.are.equal("tier1", calls[#calls])
        assert.are.equal(7002, Art.Boss("Barrow Deeps", "Ravus and Darlissa"))
        assert.are.equal(7011, Art.Boss("Onyxia's Lair", { "Onyxia" }))
        assert.is_nil(Art.Boss("Barrow Deeps", "Chillhowl"))
        assert.is_nil(Art.Raid("Hyjal Summit"))
        assert.are.equal("Barrow Deeps: journal art, 2 boss portraits, 6 boss models", Art.Report()[1])
        assert.are.equal(9003, (Art.Banner("Barrow Deeps")))
        assert.are.equal(9002, (Art.Thumb("Barrow Deeps")))
        assert.are.equal(7963778, (Art.Banner("Hyjal Summit")))
    end)

    it("falls back to game files by name, and to nothing", function()
        local c = client({ GetFileIDFromPath = function(path)
            if path == "Interface\\EncounterJournal\\UI-EJ-BOSS-Onyxia" then return 55 end
            if path == "Interface\\EncounterJournal\\UI-EJ-LOREBG-OnyxiasLair" then return 56 end
        end })
        local Art = c.ns.Art
        assert.are.equal(56, Art.Raid("Onyxia's Lair").lore)
        assert.are.equal(55, Art.Boss("Onyxia's Lair", "Onyxia"))
        assert.is_nil(Art.Raid("Barrow Deeps"))
        assert.is_nil(Art.Boss("Barrow Deeps", "Amethrax"))
        assert.are.equal(7963774, (Art.Banner("Barrow Deeps")))
        assert.are.equal(7963774, (Art.Thumb("Barrow Deeps")))
        assert.are.equal(144670, Art.Model("Barrow Deeps", "Amethrax"))
        assert.are.equal(138023, Art.Model("Hyjal Summit", { "Elder Minderel", "Elder Minderei" }))
        assert.is_nil(Art.Banner("The Deadmines"))
    end)

    local function journalView(c)
        c.ns.UI:Toggle("loot")
        for _, f in ipairs(c.frames) do
            if rawget(f, "ghostJournal") then return f end
        end
    end

    local function liveCards(view)
        local out = {}
        for _, card in ipairs(view.cards) do
            if card:IsShown() and card.model then out[#out + 1] = card end
        end
        return out
    end

    it("shows the raid's art on the Journal and a boss card beside each boss's drops", function()
        local c = client(journal({}))
        local view = journalView(c)
        view.scroll.content:SetWidth(900)
        view:Open("Barrow Deeps")
        assert.is_true(view.banner:IsShown())
        assert.are.equal(9003, view.banner.texture)
        assert.is_true(view.withCards)
        local amethrax = view.cards[1]
        assert.are.equal("Amethrax", amethrax.boss)
        assert.are.equal(9003, amethrax.art.texture)
        assert.are.equal(144670, amethrax.display)
        assert.are.equal(144670, amethrax.model.display)
        assert.are.equal(7001, amethrax.portrait)
        assert.is_false(amethrax.face:IsShown())
        view:OpenBoss("Barrow Deeps", "Chillhowl")
        assert.are.equal("Chillhowl", view.cards[1].boss)
        assert.are.equal(141938, view.cards[1].model.display)
        assert.is_false(view.cards[2]:IsShown())
        view:SetQuery("ony")
        assert.is_false(view.banner:IsShown())
        assert.are.equal(0, #liveCards(view))
        local arts = 0
        for _, b in ipairs(view.instanceButtons) do
            if b.art:IsShown() then arts = arts + 1 end
        end
        assert.are.equal(3, arts)
        assert.are.same({}, c.errors)
    end)

    it("keeps at most four boss models alive and frees them off screen", function()
        local c = client()
        local view = journalView(c)
        view.scroll.content:SetWidth(900)
        view.scroll:SetHeight(5000)
        view:Open("Hyjal Summit")
        assert.are.equal(c.ns.UI.BOSS_MODELS_LIVE, #liveCards(view))
        assert.are.equal(4, c.ns.UI.BossModelsInUse())
        view.scroll:SetHeight(320)
        view:Live()
        assert.are.equal(1, #liveCards(view))
        assert.are.same({}, c.errors)
    end)

    it("shows the boss's portrait, then the raid's art and name, when a model will not load", function()
        local c = client(journal({}))
        local view = journalView(c)
        view.scroll.content:SetWidth(900)
        view:OpenBoss("Barrow Deeps", "Amethrax")
        local card = view.cards[1]
        assert.are.equal(144670, card.model.display)
        c.world:Advance(4)
        assert.is_nil(card.model)
        assert.is_true(c.ns.UI.BossModelFailed(144670))
        assert.is_true(card.face:IsShown())
        assert.are.equal(7001, card.face.texture)
        view:OpenBoss("Barrow Deeps", "Chillhowl")
        card = view.cards[1]
        card.model:RunScript("OnModelLoaded")
        c.world:Advance(2)
        assert.are.equal(141938, card.model.display)
        assert.is_false(card.face:IsShown())
        view:OpenBoss("Barrow Deeps", "Trash")
        assert.is_nil(view.cards[1].model)
        assert.are.equal("Barrow Deeps", view.cards[1].name:GetText())
        assert.are.same({}, c.errors)
    end)

    it("turns boss models off from Settings and drops the cards on a narrow page", function()
        local c = client()
        local view = journalView(c)
        view.scroll.content:SetWidth(900)
        view:OpenBoss("Onyxia's Lair", "Onyxia")
        assert.are.equal(8570, view.cards[1].model.display)
        c.ns.UI.SavedLook().bossModels = false
        view:Refresh()
        assert.is_nil(view.cards[1].model)
        assert.are.equal(0, c.ns.UI.BossModelsInUse())
        assert.are.equal(131863, view.cards[1].art.texture)
        c.ns.UI.SavedLook().bossModels = nil
        view.scroll.content:SetWidth(500)
        view:Refresh()
        assert.is_false(view.withCards)
        assert.is_false(view.cards[1]:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("puts the raid's art behind a raid night's drawer heading", function()
        local c = client(journal({}))
        local L = c.ns.Ledger
        local today = math.floor(L:Now() / L.DAY)
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 10, leader = c.ns:PlayerKey() }))
        assert.is_true(L:Add("team.set", { id = "t1", nights = { { wd = L._weekday(today + 2), start = 1200,
            len = 180, raid = "Barrow Deeps" } } }))
        local night
        for _, ev in ipairs(L:Events(today, 7)) do
            if ev.night then night = ev end
        end
        assert.are.equal("Barrow Deeps", night.raid)
        local UI = c.ns.UI
        UI:Toggle("calendar")
        UI:OpenEvent(night)
        local art
        for _, f in ipairs(c.frames) do
            if f.frameType == "Texture" and f.texture == 9003 then art = f end
        end
        assert.is_not_nil(art)
        assert.is_true(art:IsShown())
        assert.are.same({}, c.errors)
    end)
end)
