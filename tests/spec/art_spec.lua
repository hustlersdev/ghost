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
        EJ_GetEncounterInfo = function(encounter)
            if encounter == 801 then return "Amethrax", "", 801, 5000 end
            return "", "", encounter, 0
        end,
        C_EncounterJournal = { GetSectionInfo = function(id)
            return ({
                [5000] = { title = "Stage One", description = "", firstChildSectionID = 5001,
                    siblingSectionID = 5003 },
                [5001] = { title = "Crystal Spike", description = "Spikes erupt.$bullet;Move out.", abilityIcon = 42,
                    siblingSectionID = 5002 },
                [5002] = { title = "Gleam", description = "Blinds nearby players." },
                [5003] = { title = "Stage Two", description = "Shatters." },
            })[id]
        end },
    }
end

local function click(f) f.scripts.OnClick(f, "LeftButton") end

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
        assert.are.equal("Barrow Deeps: journal art, 2 boss portraits, 7 boss models, 1 with abilities",
            Art.Report()[1])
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
            if rawget(f, "ghostJournal") then
                for _, name in ipairs({ "OpenBoss", "Refresh" }) do
                    local run = f[name]
                    f[name] = function(...)
                        run(...)
                        c.world:Advance(0.05)
                    end
                end
                return f
            end
        end
    end

    local function wide(view)
        view.scroll:GetParent():SetWidth(1100)
        view.scroll.content:SetWidth(620)
        view.scroll:SetHeight(400)
    end

    it("shows the raid's art on the Journal, and the boss viewer only on a boss's own page", function()
        local c = client(journal({}))
        local view = journalView(c)
        wide(view)
        view:Open("Barrow Deeps")
        assert.is_true(view.banner:IsShown())
        assert.are.equal(9003, view.banner.texture)
        local viewer = view.viewer
        assert.is_false(view.withViewer)
        assert.is_false(viewer:IsShown())
        assert.are.equal(0, c.ns.UI.BossModelsInUse())
        view:OpenBoss("Barrow Deeps", "Amethrax")
        assert.is_true(view.withViewer)
        assert.is_true(viewer:IsShown())
        assert.are.equal("Amethrax", viewer.boss)
        assert.are.equal(9003, viewer.art.texture)
        assert.are.equal(144670, viewer.model.display)
        assert.are.equal(7001, viewer.portrait)
        assert.are.equal("Amethrax", viewer.name:GetText())
        view:OpenBoss("Barrow Deeps", "Chillhowl")
        assert.are.equal("Chillhowl", viewer.boss)
        assert.are.equal(141938, viewer.model.display)
        assert.are.equal(1, c.ns.UI.BossModelsInUse())
        view:Open("Barrow Deeps")
        assert.is_false(viewer:IsShown())
        assert.are.equal(0, c.ns.UI.BossModelsInUse())
        view:OpenBoss("Barrow Deeps", "Khalith the Dreadspinner")
        assert.are.equal("Khalith the Dreadspinner", viewer.boss)
        view:SetQuery("ony")
        assert.is_false(view.banner:IsShown())
        assert.is_false(viewer:IsShown())
        assert.are.equal(0, c.ns.UI.BossModelsInUse())
        local arts = 0
        for _, b in ipairs(view.instanceButtons) do
            if b.art:IsShown() then arts = arts + 1 end
        end
        assert.are.equal(12, arts)
        assert.are.same({}, c.errors)
    end)

    it("shows the boss's portrait, then the raid's art and name, when a model will not load", function()
        local c = client(journal({}))
        local view = journalView(c)
        wide(view)
        view:OpenBoss("Barrow Deeps", "Amethrax")
        local viewer = view.viewer
        assert.are.equal(144670, viewer.model.display)
        c.world:Advance(4)
        assert.is_nil(viewer.model)
        assert.is_true(c.ns.UI.BossModelFailed(144670))
        assert.is_true(viewer.face:IsShown())
        assert.are.equal(7001, viewer.face.texture)
        view:OpenBoss("Barrow Deeps", "Chillhowl")
        viewer.model:RunScript("OnModelLoaded")
        c.world:Advance(2)
        assert.are.equal(141938, viewer.model.display)
        assert.is_false(viewer.face:IsShown())
        view:OpenBoss("Barrow Deeps", "Trash")
        assert.is_false(viewer:IsShown())
        assert.is_nil(viewer.model)
        assert.are.same({}, c.errors)
    end)

    it("lists a boss's abilities from the game's journal behind an Abilities toggle, with the model kept", function()
        local c = client(journal({}))
        local Art = c.ns.Art
        local list = Art.Abilities("Barrow Deeps", "Amethrax")
        assert.are.equal(4, #list)
        assert.are.same({ "Stage One", "Crystal Spike", "Gleam", "Stage Two" },
            { list[1].title, list[2].title, list[3].title, list[4].title })
        assert.are.equal(1, list[2].depth)
        assert.are.equal("Spikes erupt.- Move out.", list[2].text)
        assert.is_nil(Art.Abilities("Barrow Deeps", "Ravus and Darlissa"))
        local view = journalView(c)
        wide(view)
        view:OpenBoss("Barrow Deeps", "Amethrax")
        local viewer = view.viewer
        assert.is_true(viewer.toggle:IsShown())
        assert.is_nil(viewer.noteBox)
        click(viewer.toggle)
        assert.is_true(viewer.noteBox:IsShown())
        assert.are.equal("Crystal Spike", viewer.noteBox.rows[2].title:GetText())
        assert.are.equal(144670, viewer.model.display)
        viewer.noteBox.rows[2]:RunScript("OnEnter")
        click(viewer.toggle)
        assert.is_false(viewer.noteBox:IsShown())
        view:OpenBoss("Barrow Deeps", "Ravus and Darlissa")
        assert.is_true(viewer:IsShown())
        assert.is_false(viewer.toggle:IsShown())
        assert.is_false(viewer.noteBox:IsShown())
        view:OpenBoss("Barrow Deeps", "Trash")
        assert.is_false(viewer:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("keeps the viewer without a model when boss models are off, and in the side column with drawers open", function()
        local c = client(journal({}))
        local view = journalView(c)
        wide(view)
        view:OpenBoss("Barrow Deeps", "Amethrax")
        assert.are.equal(144670, view.viewer.model.display)
        assert.is_false(view.sideFold.folded)
        c.ns.UI.SavedLook().bossModels = false
        view:Refresh()
        assert.is_true(view.viewer:IsShown())
        assert.is_nil(view.viewer.model)
        assert.are.equal(0, c.ns.UI.BossModelsInUse())
        view:OpenBoss("Onyxia's Lair", "Onyxia")
        view:OpenBoss("Barrow Deeps", "Ravus and Darlissa")
        assert.is_true(view.viewer:IsShown())
        view:OpenBoss("Barrow Deeps", "Chillhowl")
        assert.is_false(view.withViewer)
        assert.is_false(view.viewer:IsShown())
        c.ns.UI.SavedLook().bossModels = nil
        view:OpenBoss("Barrow Deeps", "Amethrax")
        c.ns.UI.SavedLook().bossModels = nil
        view.scroll:GetParent():SetWidth(690)
        view:Refresh()
        assert.is_true(view.viewer.toggle:GetFrameLevel() > view.viewer.model:GetFrameLevel())
        view.scroll:GetParent():SetWidth(560)
        view:Refresh()
        assert.is_true(view.withViewer)
        assert.are.equal(180, view.viewer:GetWidth())
        assert.is_true(view.viewer:IsShown())
        assert.are.equal(view.planBox, view.planBar:GetParent())
        view.scroll:GetParent():SetWidth(1400)
        view:Refresh()
        assert.are.equal(view.planBox, view.planBar:GetParent())
        view:Open("Barrow Deeps")
        assert.is_false(view.sideFold.folded)
        click(view.bossButtons[1])
        assert.is_false(view.sideFold.folded)
        click(view.bossButtons[2])
        assert.is_true(view.sideFold.folded)
        click(view.sideFold.strip)
        assert.is_false(view.sideFold.folded)
        click(view.bossButtons[2])
        assert.is_true(view.sideFold.folded)
        click(view.bossButtons[1])
        assert.is_false(view.sideFold.folded)
        assert.is_false(view.bossFold.folded)
        view.sideFold.folded, view.bossFold.folded = true, true
        view:Place()
        assert.are.same({}, c.errors)
    end)

    it("lays out a boss page once when its plan reports a new width on every move", function()
        local c = client(journal({}))
        assert.is_true(c.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 10,
            leader = c.ns:PlayerKey() }))
        local view = journalView(c)
        wide(view)
        view:OpenBoss("Barrow Deeps", "Amethrax")
        local p = view.panels[c.ns.UI.StrategyKey("Barrow Deeps", "Amethrax")]
        assert.is_not_nil(p)
        local place = p.SetPoint
        p.SetPoint = function(self, point, host, rel, x, ...)
            place(self, point, host, rel, x, ...)
            if point == "RIGHT" and self.scripts.OnSizeChanged then
                self.scripts.OnSizeChanged(self, (host:GetWidth() or 0) + (x or 0), 100)
            end
        end
        local refresh, depth, deepest, count = view.Refresh, 0, 0, 0
        view.Refresh = function(...)
            count, depth = count + 1, depth + 1
            deepest = math.max(deepest, depth)
            refresh(...)
            depth = depth - 1
        end
        view:OpenBoss("Barrow Deeps", "Ravus and Darlissa")
        view:OpenBoss("Barrow Deeps", "Amethrax")
        c.world:Advance(1)
        assert.is_true(deepest <= 2)
        assert.is_true(count <= 4)
        assert.are.equal(view.planScroll.content, p:GetParent())
        assert.are.same({}, c.errors)
    end)

    it("folds the plan up and the boss away in drawers of their own, and keeps their sizes", function()
        local c = client(journal({}))
        local UI = c.ns.UI
        assert.is_true(c.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 10,
            leader = c.ns:PlayerKey() }))
        local view = journalView(c)
        wide(view)
        local main = view.scroll:GetParent()
        main:SetHeight(500)
        view:OpenBoss("Barrow Deeps", "Amethrax")
        local x, y = 0, 0
        c.env.GetCursorPosition = function() return x, y end
        local function press(strip) strip.scripts.OnMouseDown(strip, "LeftButton") end
        local function release(strip, button) strip.scripts.OnMouseUp(strip, button or "LeftButton") end
        local function settle() c.world:Advance(0.05) end

        local strip = view.planStrip
        local full = view.planBody
        assert.is_true(full > 60)
        assert.is_true(view.planScroll:IsShown())
        press(strip)
        release(strip)
        settle()
        assert.is_true(view:PlanFolded())
        assert.is_false(view.planScroll:IsShown())
        assert.is_true(view.planBar:IsVisible())
        assert.are.equal(37, view.planBox:GetHeight())
        view:OpenBoss("Barrow Deeps", "Chillhowl")
        assert.is_true(view:PlanFolded())
        press(strip)
        y = -(full - 10)
        strip.scripts.OnUpdate(strip)
        release(strip)
        assert.is_false(view:PlanFolded())
        assert.are.equal(full - 10, view.planBody)
        press(strip)
        y = y - 400
        strip.scripts.OnUpdate(strip)
        release(strip)
        assert.are.equal(full, view.planBody)
        assert.is_nil(UI.Size("loot.journal.plan"))
        press(strip)
        y = y + 400
        strip.scripts.OnUpdate(strip)
        release(strip)
        assert.is_true(view:PlanFolded())
        release(strip, "RightButton")
        assert.is_false(view:PlanFolded())
        assert.are.equal(full, view.planBody)

        view:OpenBoss("Barrow Deeps", "Amethrax")
        local fold, side = view.viewerFold, view.viewerSide
        local open = side:GetWidth()
        assert.are.equal(open - 16, view.viewer:GetWidth())
        assert.are.equal(1, UI.BossModelsInUse())
        click(fold.strip)
        settle()
        assert.are.equal(16, side:GetWidth())
        assert.is_true(side:IsShown())
        assert.is_false(view.viewer:IsVisible())
        assert.are.equal(0, UI.BossModelsInUse())
        view:OpenBoss("Barrow Deeps", "Chillhowl")
        assert.is_false(view.viewer:IsVisible())
        assert.are.equal(0, UI.BossModelsInUse())
        click(fold.strip)
        settle()
        settle()
        assert.are.equal(open, side:GetWidth())
        assert.are.equal("Chillhowl", view.viewer.boss)
        assert.are.equal(141938, view.viewer.model.display)
        press(fold.strip)
        x = 30
        fold.strip.scripts.OnUpdate(fold.strip)
        release(fold.strip)
        assert.are.equal(open - 30, side:GetWidth())
        click(fold.strip)
        view:Open("Barrow Deeps")
        assert.is_false(side:IsShown())

        view.planStrip.scripts.OnEnter(view.planStrip)
        click(fold.strip)
        UI.Folded("loot.journal.plan", true)
        UI:RestoreColumns()
        assert.is_false(view:PlanFolded())
        assert.is_false(fold.folded)
        assert.are.same({}, c.errors)
    end)

    it("gives a dungeon boss page the viewer and no heading row over its drops", function()
        local spells = { [12889] = { "Curse of Tongues", 136140, "Slows casting." }, [8379] = { "Disarm", 132343, "" } }
        local c = client({
            GetSpellInfo = function(id)
                local sp = spells[id]
                if sp then return sp[1], nil, sp[2] end
            end,
            GetSpellDescription = function(id) return spells[id] and spells[id][3] or "" end,
        })
        c.ns.DUNGEONS[#c.ns.DUNGEONS + 1] = { name = "Scholomance", bosses = { "Kirtonos the Herald", "Vectus" } }
        c.ns.DUNGEON_LOOT["Scholomance"] = { ["Kirtonos the Herald"] = { { 13955, "Stoneform Shoulders" } },
            ["Vectus"] = { { 13985, "Windreaver Greaves" } }, ["Trash"] = { { 18699, "Icy Tomb Spaulders" } } }
        local Art = c.ns.Art
        assert.are.equal(143673, Art.Model("Scholomance", "Kirtonos the Herald"))
        assert.are.equal(10506, Art.Creature("Scholomance", { "Kirtonos the Herald" }))
        local list = Art.Abilities("Scholomance", "Kirtonos the Herald")
        assert.are.same({ "Curse of Tongues", "Disarm" }, { list[1].title, list[2].title })
        assert.are.equal("Slows casting.", Art.SpellText(list[1].spell))
        assert.are.equal(10432, Art.Creature("Scholomance", "Vectus"))
        assert.is_nil(Art.Abilities("Scholomance", "Vectus"))
        local view = journalView(c)
        wide(view)
        view:OpenBoss("Scholomance", "Kirtonos the Herald")
        assert.is_true(view.viewer:IsShown())
        assert.are.equal("Kirtonos the Herald", view.viewer.boss)
        assert.are.equal(143673, view.viewer.model.display)
        assert.is_true(view.viewer.toggle:IsShown())
        c.world:Advance(2)
        assert.are.equal(-10506, view.viewer.model.display)
        view:OpenBoss("Scholomance", "Vectus")
        assert.is_true(view.viewer:IsShown())
        assert.is_false(view.viewer.toggle:IsShown())
        c.world:Advance(2)
        assert.is_true(c.ns.UI.BossModelFailed(2606))
        assert.are.equal(-10432, view.viewer.model.display)
        c.world:Advance(2)
        assert.is_true(c.ns.UI.BossModelFailed(-10432))
        assert.is_false(view.viewer:IsShown())
        assert.is_false(view.withViewer)
        view:OpenBoss("Scholomance", "Trash")
        assert.is_false(view.viewer:IsShown())
        local headings = 0
        for _, r in ipairs(view.rows) do
            if r:IsShown() and r.head:IsShown() then headings = headings + 1 end
        end
        assert.are.equal(0, headings)
        assert.are.same({}, c.errors)
    end)

    it("turns boss models off and back on from Settings", function()
        local c = client(journal({}))
        c.ns.UI:Toggle("settings")
        c.ns.UI:ShowSettings("appearance")
        c.world:Advance(1)
        local label, box
        for _, f in ipairs(c.frames) do
            if f.frameType == "FontString" and f:GetText() == "Boss models" and f:IsVisible() then label = f end
        end
        for _, f in ipairs(c.frames) do
            if f.frameType == "CheckButton" and f:IsVisible() and f:GetParent() == label:GetParent() then box = f end
        end
        for _, want in ipairs({ false, true, false, true }) do
            box:SetChecked(want)
            box.scripts.OnClick(box, "LeftButton")
            assert.are.equal(want, c.ns.UI.BossModelsOn())
            assert.are.equal(want, box:GetChecked() and true or false)
        end
        assert.are.same({}, c.errors)
    end)

    it("stays calm when the game reloads a model on every change made to it", function()
        local c = client(journal({}))
        local loads, calls = 0, 0
        local make = c.env.CreateFrame
        c.env.CreateFrame = function(kind, name, parent, template)
            local f = make(kind, name, parent, template)
            if kind ~= "PlayerModel" then return f end
            for _, method in ipairs({ "SetCamDistanceScale", "SetAlpha", "SetSize", "SetFacing", "SetPortraitZoom",
                "SetDisplayInfo", "SetPoint", "ClearAllPoints" }) do
                local run = f[method]
                f[method] = function(self, ...)
                    calls = calls + 1
                    assert(calls < 5000, "model calls run away")
                    if run then run(self, ...) end
                    loads = loads + 1
                    if self.scripts and self.scripts.OnModelLoaded then self.scripts.OnModelLoaded(self) end
                end
            end
            f.GetModelFileID = function() return 1 end
            return f
        end
        local view = journalView(c)
        wide(view)
        view:OpenBoss("Hyjal Summit", "Bandalar")
        c.world:Advance(1)
        view:OpenBoss("Barrow Deeps", "Amethrax")
        c.world:Advance(1)
        for _ = 1, 20 do view.scroll:RunScript("OnVerticalScroll", 10) end
        assert.is_true(calls < 200)
        assert.are.same({}, c.errors)
    end)

    it("zooms each boss on its own with the mouse wheel and keeps it", function()
        local c = client(journal({}))
        local view = journalView(c)
        wide(view)
        view:OpenBoss("Barrow Deeps", "Amethrax")
        local m = view.viewer.model
        assert.are.equal(144670, m.display)
        local before = m.ghostScale
        m:RunScript("OnMouseWheel", 1)
        assert.is_true(m.ghostScale < before)
        assert.is_true(c.ns.UI.BossModelFill(144670) > c.ns.UI.BOSS_MODEL_FILL)
        assert.are.equal(c.ns.UI.BOSS_MODEL_FILL, c.ns.UI.BossModelFill(141938))
        c:Slash("/ghost bosssize 5")
        assert.are.equal(5, c.ns.UI.BossModelFill(144670))
        assert.are.equal(1, #c.ns.UI.BossModelSizes())
        assert.are.same({}, c.errors)
    end)

    it("folds the Raids and Dungeons lists in the side bar from their headings", function()
        local c = client()
        c.ns.char.folds = { ["loot.journal"] = true, ["journal.raids"] = true }
        c.ns.DUNGEONS[#c.ns.DUNGEONS + 1] = { name = "Scholomance", bosses = { "Vectus" } }
        c.ns.DUNGEON_LOOT["Scholomance"] = { ["Vectus"] = { { 13985, "Windreaver Greaves" } } }
        local view = journalView(c)
        local raids, dungeons = view.sideBars[1], view.sideBars[2]
        local function shown(kind)
            local n = 0
            for _, b in ipairs(view.instanceButtons) do
                if b:IsShown() and b.inst.kind == kind then n = n + 1 end
            end
            return n
        end
        local raidCount, dungeonCount = shown("raid"), shown("dungeon")
        assert.is_true(raidCount > 0)
        assert.is_true(dungeonCount > 0)
        assert.are.equal(tostring(raidCount), raids.right:GetText())
        click(raids)
        assert.is_true(raids:IsFolded())
        assert.are.equal(0, shown("raid"))
        assert.are.equal(dungeonCount, shown("dungeon"))
        click(dungeons)
        assert.are.equal(0, shown("dungeon"))
        click(raids)
        assert.are.equal(raidCount, shown("raid"))
        assert.are.same({}, c.errors)
    end)

    it("lists reputation rewards and the Reals vendor under Misc, with no plans and a wishlist", function()
        local c = client(journal({}))
        local view = journalView(c)
        wide(view)
        local misc = view.sideBars[3]
        assert.are.equal("2", misc.right:GetText())
        view:Open("Reputations")
        local names = {}
        for _, b in ipairs(view.bossButtons) do
            if b:IsShown() then names[#names + 1] = b.name:GetText() end
        end
        assert.are.equal("All factions", names[1])
        assert.is_truthy(table.concat(names, "|"):find("Argent Dawn", 1, true))
        assert.are.equal("Needs", view.hDrops:GetText())
        view:OpenBoss("Reputations", "Argent Dawn")
        assert.is_false(view.planBar:IsVisible())
        assert.is_false(view.withViewer)
        local row
        for _, r in ipairs(view.rows) do
            if r:IsShown() and r.itemId == 22703 then row = r end
        end
        assert.are.equal("Exalted", row.drops:GetText())
        click(row.want)
        assert.is_truthy(c.ns.UI.Wished("Reputations", 22703))
        view:Open("Reals")
        assert.are.equal("Pix Xizzix", select(2, view:Picked()))
        assert.are.equal("Reals", view.hDrops:GetText())
        assert.are.equal("Price in Tarnished Undermine Reals", view.dropsTip)
        assert.are.equal("36 items", view.sub:GetText())
        local costs = {}
        for _, r in ipairs(view.rows) do
            if r:IsShown() and r.itemId then costs[r.itemId] = r.drops:GetText() end
        end
        assert.are.equal("125", costs[272437])
        assert.are.equal("5", costs[272151])
        view:Open("Barrow Deeps")
        assert.are.equal("Drops", view.hDrops:GetText())
        assert.are.equal("Times it dropped for the guild", view.dropsTip)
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
