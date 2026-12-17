local helpers = require("helpers")

describe("LFG board", function()
    local function texts(c, pattern)
        local out = {}
        for _, f in ipairs(c.frames) do
            if f.GetText and f:IsVisible() then
                local text = (tostring(f:GetText() or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
                if text:find(pattern) then out[#out + 1] = f end
            end
        end
        return out
    end

    local function setup()
        local world = helpers.world()
        local c = helpers.client({ name = "Gm", rankIndex = 0, officer = true, skipUI = false,
            allowMissing = true }, world)
        local ann = helpers.client({ name = "Ann", rankIndex = 3, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        c.ns.char.setup = "done"
        return c, ann, world
    end

    it("lists every dungeon with a key short enough for the synced wishlist", function()
        local c = setup()
        assert.is_true(#c.ns.DUNGEONS >= 30)
        local seen = {}
        for _, d in ipairs(c.ns.DUNGEONS) do
            assert.is_true(#d.key <= 24, d.key)
            assert.is_nil(seen[d.key])
            seen[d.key] = true
            assert.are.equal(d.key, c.ns.WishKey(d.name))
            assert.are.equal(d.name, c.ns.InstanceName(d.key))
        end
        assert.are.equal("SM Cathedral", c.ns.WishKey("Scarlet Monastery Cathedral"))
        assert.are.equal("Hyjal Summit", c.ns.WishKey("Hyjal Summit"))
        assert.is_truthy(c.ns.Journal.Find("Shaper's Terrace"))
    end)

    it("shares the dungeons a member needs and their note, and puts them on the board", function()
        local c, ann, world = setup()
        local key = ann:FullName()
        assert.is_true(ann.ns.Board.ToggleNeed("SM Cathedral"))
        assert.is_true(ann.ns.Board.ToggleNeed("The Deadmines"))
        ann.ns.Board.SetNote("Tank, evenings")
        world:Advance(30)
        local need = c.ns.Ledger:Needs(key)
        assert.are.same({ "SM Cathedral", "The Deadmines" }, need.list)
        assert.are.equal("Tank, evenings", need.note)
        local entries = c.ns.Board.Entries("SM Cathedral")
        assert.are.equal(1, #entries)
        assert.are.equal(key, entries[1].key)
        assert.is_true(entries[1].needs)
        ann.ns.Board.ToggleNeed("The Deadmines")
        world:Advance(30)
        assert.are.same({ "SM Cathedral" }, c.ns.Ledger:Needs(key).list)
        assert.are.equal(0, c.ns.Board.Count("The Deadmines"))
        assert.are.same({}, c.errors)
    end)

    it("adds dungeon wishes to the board under the dungeon's short key", function()
        local c, ann, world = setup()
        local key = ann:FullName()
        ann.ns.UI.ToggleWish("Scarlet Monastery Library", 7714)
        world:Advance(30)
        assert.are.same({ 7714 }, c.ns.Ledger:Wishes(key)["SM Library"])
        local entries = c.ns.Board.Entries("SM Library")
        assert.are.equal(1, #entries)
        assert.is_false(entries[1].needs)
        assert.are.same({ 7714 }, entries[1].items)
        assert.is_truthy(ann.ns.UI.Wished("Scarlet Monastery Library", 7714))
    end)

    it("shows needs and raid wishlists as cards and opens a dungeon's loot in the drawer", function()
        local c, ann, world = setup()
        local UI = c.ns.UI
        c.ns.DUNGEON_LOOT["The Deadmines"] = { ["Edwin VanCleef"] = { { 5193, "Cape of the Brotherhood" } } }
        ann.ns.Board.ToggleNeed("The Deadmines")
        ann.ns.UI.ToggleWish("Hyjal Summit", 278202)
        world:Advance(30)
        UI:ShowPage("lfg")
        world:Advance(1)
        assert.is_true(#texts(c, "^The Deadmines$") > 0)
        assert.is_true(#texts(c, "^1 needs a run$") > 0)
        assert.is_true(#texts(c, "^1 farming$") > 0)
        assert.is_true(#texts(c, "^Needs run$") > 0)
        UI:ShowBoard("The Deadmines")
        world:Advance(1)
        assert.is_true(#texts(c, "^Edwin VanCleef$") > 0)
        assert.is_true(#texts(c, "^Need a run$") > 0)
        assert.are.same({}, c.errors)
    end)

    it("groups the page tabs in folders, one open at a time, and opening one keeps the page", function()
        local c = setup()
        local UI = c.ns.UI
        UI:ShowPage("overview")
        local hub, tools = UI:FolderTab("hub"), UI:FolderTab("tools")
        assert.is_true(hub:IsShown())
        assert.is_true(UI:FolderOpen("hub"))
        local lfgTab = UI:GetPages()
        local tabOf = {}
        for _, def in ipairs(lfgTab) do tabOf[def.key] = def.tab end
        assert.is_true(tabOf.roster:IsShown())
        assert.is_false(tabOf.lfg:IsShown())
        tools.scripts.OnClick(tools, "LeftButton")
        assert.are.equal("overview", UI:GetCurrentPage())
        assert.is_true(tabOf.lfg:IsShown())
        assert.is_true(tabOf.games:IsShown())
        assert.is_false(tabOf.roster:IsShown())
        tabOf.games.scripts.OnClick(tabOf.games, "LeftButton")
        assert.are.equal("games", UI:GetCurrentPage())
        assert.is_true(UI:FolderOpen("tools"))
        UI:ShowPage("teams")
        assert.is_true(UI:FolderOpen("organize"))
        assert.is_true(tabOf.calendar:IsShown())
        assert.is_false(tabOf.games:IsShown())
        local label = (tools:GetText() or ""):gsub("|T.-|t", "")
        assert.is_truthy(label:find("|cff%x+T|r|cffffffffo|r"))
        local organize = UI:FolderTab("organize")
        assert.is_false(organize.lit)
        assert.is_true(organize.marked)
        assert.is_truthy((organize:GetText() or ""):find("|cffffffff"))
        local plain = (hub:GetText() or ""):gsub("|T.-|t", "")
        assert.is_false(hub.lit)
        assert.is_truthy(plain:find("^|cff%x+G|r|cffffffffu|r"))
        assert.is_truthy(plain:find("|cff%x+H|r|cffffffffu|r"))
        hub.scripts.OnEnter(hub)
        assert.is_nil(((hub:GetText() or ""):gsub("|T.-|t", "")):find("|cffffffff"))
        hub.scripts.OnLeave(hub)
        assert.is_truthy((hub:GetText() or ""):find("|cffffffff"))
        assert.are.same({}, c.errors)
    end)

    it("carries loot for every dungeon grouped by boss with trash last", function()
        local c = setup()
        for _, d in ipairs(c.ns.DUNGEONS) do
            local groups = c.ns.RaidLoot(d.name)
            assert.is_true(#groups >= 2, d.name)
            assert.is_true(#d.bosses >= 1, d.name)
            for i, g in ipairs(groups) do
                if g[1] == "Trash" then assert.are.equal(#groups, i, d.name) end
            end
        end
        local cath = c.ns.RaidLoot("Scarlet Monastery Cathedral")
        assert.are.equal("Scarlet Commander Mograine & High Inquisitor Whitemane", cath[1][1])
        assert.are.equal(cath[1][1], c.ns.BossName("Scarlet Monastery Cathedral", "High Inquisitor Whitemane"))
        assert.is_nil(c.ns.DUNGEON_DATA)
        local scholo = c.ns.Dungeon("Scholomance")
        for _, boss in ipairs(scholo.bosses) do assert.are_not.equal("Blood Steward of Kirtonos", boss) end
        assert.are.equal("Kirtonos the Herald", scholo.bosses[1])
    end)

    it("learns dungeon drops missing from the library and shares them", function()
        local c, ann, world = setup()
        ann.env.IsInInstance = function() return true, "party" end
        ann.env.GetInstanceInfo = function() return "The Deadmines" end
        ann:Fire("CHAT_MSG_LOOT", "You receive loot: |cff0070dd|Hitem:99901::::|h[Odd Find]|h|r.")
        ann:Fire("CHAT_MSG_LOOT", "You receive loot: |cff0070dd|Hitem:872::::|h[Rockslicer]|h|r.")
        ann:Fire("CHAT_MSG_LOOT", "You receive loot: |cffffffff|Hitem:2589::::|h[Linen Cloth]|h|r.")
        ann:Fire("CHAT_MSG_LOOT", "Bob receives loot: |cff0070dd|Hitem:99902::::|h[Other]|h|r.")
        world:Advance(30)
        local seen = c.ns.Ledger:Seen("The Deadmines")
        assert.is_truthy(seen[99901])
        assert.is_nil(seen[872])
        assert.is_nil(seen[2589])
        assert.is_nil(seen[99902])
        local found
        for _, g in ipairs(c.ns.RaidLoot("The Deadmines")) do
            for _, it in ipairs(g[2]) do
                if it.id == 99901 then found = g[1] end
            end
        end
        assert.are.equal("Trash", found)
        assert.is_false(ann.ns.Board.NoteDrop(ann:FullName(), "|cff0070dd|Hitem:99901::::|h[Odd Find]|h|r"))
        assert.are.same({}, c.errors)
        assert.are.same({}, ann.errors)
    end)

    it("keeps a folder clickable while it holds the page on show", function()
        local c = setup()
        c.env.PanelTemplates_SelectTab = function(tab) tab:Disable() end
        c.env.PanelTemplates_DeselectTab = function(tab) tab:Enable() end
        local UI = c.ns.UI
        UI:ShowPage("roster")
        local organize = UI:FolderTab("organize")
        organize.scripts.OnClick(organize, "LeftButton")
        assert.is_true(UI:FolderOpen("organize"))
        local hub = UI:FolderTab("hub")
        assert.is_true(hub:IsEnabled())
        assert.is_true(hub.tinted)
        hub.scripts.OnClick(hub, "LeftButton")
        assert.is_true(UI:FolderOpen("hub"))
        assert.are.equal("roster", UI:GetCurrentPage())
        assert.are.same({}, c.errors)
    end)

    it("raises a browsed folder and folds back to the page's folder after a while unused", function()
        local c, _, world = setup()
        local UI = c.ns.UI
        UI:ShowPage("roster")
        local share = UI:FolderTab("share")
        share.scripts.OnClick(share, "LeftButton")
        assert.is_true(UI:FolderOpen("share"))
        world:Advance(UI.FOLDER_IDLE - 5)
        assert.is_true(UI:FolderOpen("share"))
        world:Advance(10)
        assert.is_true(UI:FolderOpen("hub"))
        assert.are.equal("roster", UI:GetCurrentPage())
        assert.is_true(UI:FolderTab("hub").marked)
        share.scripts.OnClick(share, "LeftButton")
        assert.is_true(UI:FolderTab("hub").marked)
        assert.is_false(UI:FolderTab("hub").lit)
        assert.is_true(UI:FolderTab("share").lit)
        UI:ShowPage("bank")
        world:Advance(UI.FOLDER_IDLE + 5)
        assert.is_true(UI:FolderOpen("share"))
        assert.are.same({}, c.errors)
    end)

    it("labels places with their group size and lists dungeons from the highest level down", function()
        local c = setup()
        local J = c.ns.Journal
        local last, firstDungeon = 99, nil
        for _, inst in ipairs(J.Instances()) do
            if inst.kind == "dungeon" then
                local d = c.ns.Dungeon(inst.name)
                firstDungeon = firstDungeon or inst
                assert.is_true(d.max <= last, inst.name)
                last = d.max
            end
        end
        assert.are.equal("Upper Blackrock Spire (5)", J.Label(firstDungeon))
        assert.are.equal("Barrow Deeps (10)", J.Label(J.Find("Barrow Deeps")))
        local lastDungeon
        for _, inst in ipairs(J.Instances()) do
            if inst.kind == "dungeon" then lastDungeon = inst end
        end
        assert.are.equal(18, c.ns.Dungeon(lastDungeon.name).max)
        assert.are.equal("misc", J.Instances()[#J.Instances()].kind)
        assert.are.same({}, c.errors)
    end)

    it("lists places with the size beside a name that never pushes it out, and scrolls by wheel only", function()
        local c, _, world = setup()
        local UI = c.ns.UI
        UI:ShowPage("loot")
        world:Advance(1)
        local sizes, scroll = 0, nil
        for _, f in ipairs(c.frames) do
            if f.barless then scroll = f end
            if f.GetText and f:GetText() == "(5)" then sizes = sizes + 1 end
        end
        assert.is_true(sizes >= 30)
        assert.is_truthy(scroll)
        scroll:GetScrollChild():SetHeight(scroll:GetHeight() + 100)
        assert.is_false(scroll.ScrollBar:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("shows page tab names in white that turn gold on hover", function()
        local c = setup()
        local UI = c.ns.UI
        UI:ShowPage("overview")
        local tab
        for _, def in ipairs(UI:GetPages()) do
            if def.key == "roster" then tab = def.tab end
        end
        assert.are.equal("|cffffffffRoster|r", tab:GetText())
        tab.scripts.OnEnter(tab)
        assert.is_truthy(tab:GetText():find("^|cff%x+Roster|r$"))
        assert.is_nil(tab:GetText():find("ffffff"))
        tab.scripts.OnLeave(tab)
        assert.are.equal("|cffffffffRoster|r", tab:GetText())
    end)

    it("draws uncached item names in a remembered or likely quality colour instead of white", function()
        local c = setup()
        local info = c.ns.UI._boardItemInfo
        c.env.ITEM_QUALITY_COLORS = { [2] = { hex = "|cff1eff00" }, [3] = { hex = "|cff0070dd" },
            [4] = { hex = "|cffa335ee" } }
        c.ns.GetItemInfo = function() return nil end
        local text = info(99001, 4)
        assert.is_truthy(text:find("^|c%x+%[Item 99001%]|r$"))
        assert.are.equal(c.env.ITEM_QUALITY_COLORS[4].hex, text:sub(1, 10))
        c.ns.db.itemMemo[99002] = "2|Green Thing"
        assert.are.equal(c.env.ITEM_QUALITY_COLORS[2].hex .. "[Green Thing]|r", (info(99002, 4)))
        c.ns.GetItemInfo = function() return "Blue Thing", nil, 3 end
        info(99003, 4)
        assert.are.equal("3|Blue Thing", c.ns.db.itemMemo[99003])
    end)
end)
