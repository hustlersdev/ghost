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

    local function setup(off)
        local world = helpers.world()
        local c = helpers.client({ name = "Gm", rankIndex = 0, officer = true, skipUI = false,
            allowMissing = true }, world)
        local ann = helpers.client({ name = "Ann", rankIndex = 3, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        c.ns.char.setup = "done"
        if not off then
            assert(c.ns.Ledger:Add("pages.set", { lfg = 1 }))
            world:Advance(10)
        end
        return c, ann, world
    end

    it("stays hidden and shares no needs until an officer turns the page on", function()
        local c, ann, world = setup(true)
        local def
        for _, d in ipairs(ann.ns.UI:GetPages()) do
            if d.key == "lfg" then def = d end
        end
        assert.is_false(ann.ns.UI:IsPageVisible(def))
        assert.is_true(ann.ns.Board.ToggleNeed("The Deadmines"))
        world:Advance(120)
        assert.is_nil(c.ns.Ledger:Needs(ann:FullName()))
        assert.is_true(c.ns.Ledger:Add("pages.set", { lfg = 1 }))
        world:Advance(60)
        assert.is_true(ann.ns.UI:IsPageVisible(def))
        assert.are.same({ "The Deadmines" }, c.ns.Ledger:Needs(ann:FullName()).list)
        assert.are.same({}, ann.errors)
    end)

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

    it("removes own wishlist items by right-click on the board and in the place drawer", function()
        local c, ann, world = setup()
        local UI = c.ns.UI
        ann.ns.UI.ToggleWish("Hyjal Summit", 278202)
        UI.ToggleWish("Hyjal Summit", 278202)
        world:Advance(30)
        UI:ShowBoard("Hyjal Summit")
        world:Advance(1)
        local menu
        function UI:Menu(_, items) menu = items end
        local mine, theirs, row
        for _, f in ipairs(c.frames) do
            if f.itemId == 278202 and f:IsVisible() then
                if f.scripts.OnMouseUp then
                    row = f
                elseif f.tex and f.scripts.OnClick and f.parent.role then
                    if f.wishKey then mine = f else theirs = f end
                end
            end
        end
        theirs.scripts.OnClick(theirs, "RightButton")
        assert.is_nil(menu)
        mine.scripts.OnClick(mine, "RightButton")
        assert.are.equal("Remove from wishlist", menu[2][1])
        menu[2][2]()
        assert.is_nil(UI.Wished("Hyjal Summit", 278202))
        assert.are.equal(1, #c.ns.Board.Entries("Hyjal Summit"))
        menu = nil
        row.scripts.OnMouseUp(row, "RightButton")
        assert.is_nil(menu)
        UI.ToggleWish("Hyjal Summit", 278202)
        row.scripts.OnMouseUp(row, "RightButton")
        menu[2][2]()
        assert.is_nil(UI.Wished("Hyjal Summit", 278202))
        assert.are.same({}, c.errors)
    end)

    it("splits the places list into a Raids section and a Dungeons section like the Journal", function()
        local c = setup()
        local UI = c.ns.UI
        UI:ShowPage("lfg")
        local heads = UI._boardHeads()
        assert.is_true(heads.raid:IsShown())
        assert.is_true(heads.dungeon:IsShown())
        assert.is_true(#texts(c, "^Raids$") > 0)
        assert.is_true(#texts(c, "^Dungeons$") > 0)
        assert.are.equal(0, #texts(c, "^Dungeons and raids$"))
        assert.are.equal(0, #texts(c, "places? on the board"))
        assert.are.equal(0, heads.raid.top)
        assert.is_true(heads.raid.parent.parent.barless)
        assert.is_true(heads.dungeon.top > heads.raid.top)
        assert.are.same({}, c.errors)
    end)

    it("groups the page tabs in folders, one open at a time, and opening one keeps the page", function()
        local c = setup()
        local UI = c.ns.UI
        local function settle()
            for _ = 1, 30 do UI._stepTabFades(nil, 0.1) end
        end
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
        settle()
        assert.are.equal("overview", UI:GetCurrentPage())
        assert.is_true(tabOf.lfg:IsShown())
        assert.is_true(tabOf.games:IsShown())
        assert.is_false(tabOf.roster:IsShown())
        tabOf.games.scripts.OnClick(tabOf.games, "LeftButton")
        assert.are.equal("games", UI:GetCurrentPage())
        assert.is_true(UI:FolderOpen("tools"))
        UI:ShowPage("teams")
        settle()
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

    it("raises a clicked folder and its pages, then settles to the chosen page after a few seconds", function()
        local c, _, world = setup()
        local selected = {}
        c.env.PanelTemplates_SelectTab = function(tab) selected[tab] = true tab:Disable() end
        c.env.PanelTemplates_DeselectTab = function(tab) selected[tab] = nil tab:Enable() end
        local UI = c.ns.UI
        UI:ShowPage("roster")
        local share = UI:FolderTab("share")
        assert.is_nil(selected[share])
        share.scripts.OnClick(share, "LeftButton")
        assert.are.equal("share", UI:RaisedFolder())
        assert.is_true(selected[share])
        assert.is_true(share:IsEnabled())
        local function up()
            local n, clickable = 0, true
            for tab in pairs(selected) do
                if tab:IsShown() then
                    n = n + 1
                    clickable = clickable and tab:IsEnabled()
                end
            end
            return n, clickable
        end
        for _ = 1, 30 do UI._stepTabFades(nil, 0.1) end
        assert.are.same({ 1, true }, { up() })
        world:Advance(2)
        UI:ShowPage("bank")
        assert.are.equal("share", UI:RaisedFolder())
        assert.is_true(selected[share])
        world:Advance(UI.FOLDER_SETTLE - 1)
        assert.are.equal("share", UI:RaisedFolder())
        world:Advance(2)
        assert.is_nil(UI:RaisedFolder())
        assert.is_nil(selected[share])
        assert.are.same({ 1, false }, { up() })
        local hub = UI:FolderTab("hub")
        hub.scripts.OnClick(hub, "LeftButton")
        assert.are.equal("hub", UI:RaisedFolder())
        hub.scripts.OnClick(hub, "LeftButton")
        assert.is_nil(UI:RaisedFolder())
        assert.are.same({}, c.errors)
    end)

    it("fades between the raised and normal tab art instead of switching at once", function()
        local c = setup()
        local alpha = {}
        c.env.PanelTemplates_SelectTab = function(tab)
            if not tab.lo then return end
            tab.lo:Hide()
            tab.hi:Show()
        end
        c.env.PanelTemplates_DeselectTab = function(tab)
            if not tab.lo then return end
            tab.hi:Hide()
            tab.lo:Show()
        end
        local UI = c.ns.UI
        UI:ShowPage("roster")
        local share = UI:FolderTab("share")
        share.lo, share.hi = share:CreateTexture(), share:CreateTexture()
        share.hi:Hide()
        share.lo.SetAlpha = function(r, a) alpha[r] = a end
        share.hi.SetAlpha = share.lo.SetAlpha
        share.scripts.OnClick(share, "LeftButton")
        assert.are.equal(0, alpha[share.hi])
        assert.is_true(share.lo:IsShown())
        UI._stepTabFades(nil, UI.TAB_FADE * 0.8)
        assert.are.equal(0, alpha[share.hi])
        UI._stepTabFades(nil, UI.TAB_FADE / 2)
        assert.is_true(alpha[share.hi] > 0 and alpha[share.hi] < 1)
        assert.is_true(alpha[share.lo] > 0 and alpha[share.lo] < 1)
        UI._stepTabFades(nil, UI.TAB_FADE)
        assert.are.equal(1, alpha[share.hi])
        assert.is_false(share.lo:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("grows a folder's page tabs in a wave without the selected glow, then shrinks them back", function()
        local c, _, world = setup()
        local UI = c.ns.UI
        UI:ShowPage("roster")
        local function part(h)
            local r = { h = h }
            function r.GetHeight(self) return self.h end
            function r.SetHeight(self, v) self.h = v end
            function r.SetPoint() end
            return r
        end
        local tabs = {}
        for i = 1, 40 do
            local tab = c.env["GHOSTMainFrameTab" .. i]
            if tab and not tab.folder then
                tab.Left, tab.Middle, tab.Right = part(32), part(32), part(32)
                tab.LeftActive, tab.Text = part(40), part(0)
                tab.MiddleHighlight = part(32)
                tabs[#tabs + 1] = tab
            end
        end
        local share = UI:FolderTab("share")
        share.scripts.OnClick(share, "LeftButton")
        local grown = {}
        for _, tab in ipairs(tabs) do
            if tab:IsShown() and not tab.raisedState and tab.growTarget == 40 then grown[#grown + 1] = tab end
        end
        assert.are.equal(2, #grown)
        for _, tab in ipairs(grown) do assert.is_false(tab.raisedState) end
        UI._stepTabFades(nil, UI.TAB_FADE / 2)
        local first, second = grown[1].Middle.h, grown[2].Middle.h
        assert.is_true(first > 32 and first < 40)
        assert.is_true(first > second)
        UI._stepTabFades(nil, UI.TAB_FADE * 4)
        assert.are.equal(40, grown[1].Middle.h)
        assert.are.equal(40, grown[2].Middle.h)
        assert.are.equal(40, grown[1].MiddleHighlight.h)
        UI:ShowPage("bank")
        world:Advance(UI.FOLDER_SETTLE + 1)
        UI._stepTabFades(nil, UI.TAB_FADE * 4)
        local plain, lit = 0, 0
        for _, tab in ipairs(grown) do
            local h = tab.raisedState and 40 or 32
            assert.are.equal(h, tab.Middle.h)
            assert.are.equal(h, tab.MiddleHighlight.h)
            if tab.raisedState then lit = lit + 1 else plain = plain + 1 end
        end
        assert.are.same({ 1, 1 }, { plain, lit })
        assert.are.same({}, c.errors)
    end)

    it("slides a folder's page tabs out one at a time and back in one at a time when it closes", function()
        local c = setup()
        local UI = c.ns.UI
        local function settle()
            for _ = 1, 30 do UI._stepTabFades(nil, 0.1) end
        end
        UI:ShowPage("overview")
        local tabOf, alpha = {}, {}
        for _, def in ipairs(UI:GetPages()) do
            local tab = def.tab
            tabOf[def.key] = tab
            tab.SetAlpha = function(t, a) alpha[t] = a end
            tab.SetWidth = function(t, w) t.width = w end
            tab.GetWidth = function(t) return t.width or 80 end
        end
        local crafting, bank = tabOf.crafting, tabOf.bank
        local share = UI:FolderTab("share")
        share.scripts.OnClick(share, "LeftButton")
        assert.is_true(crafting:IsShown() and bank:IsShown())
        assert.is_true(tabOf.roster:IsShown())
        assert.are.equal(0, alpha[crafting])
        UI._stepTabFades(nil, UI.TAB_STEP / 2)
        UI._stepTabFades(nil, UI.TAB_SLIDE / 2)
        assert.is_true(alpha[crafting] > 0 and alpha[crafting] < 1)
        assert.are.equal(0, alpha[bank])
        settle()
        assert.are.equal(1, alpha[crafting])
        assert.are.equal(1, alpha[bank])
        assert.is_false(tabOf.roster:IsShown())
        share.scripts.OnClick(share, "LeftButton")
        assert.is_true(crafting:IsShown() and bank:IsShown())
        UI._stepTabFades(nil, UI.TAB_STEP / 2)
        UI._stepTabFades(nil, UI.TAB_SLIDE / 2)
        assert.is_true(alpha[bank] < 1)
        assert.are.equal(1, alpha[crafting])
        settle()
        assert.is_false(crafting:IsShown())
        assert.is_false(bank:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("moves a tab's text with the tab as it grows or shrinks instead of snapping", function()
        local c = setup()
        local UI = c.ns.UI
        UI:ShowPage("overview")
        for _ = 1, 30 do UI._stepTabFades(nil, 0.1) end
        local tabOf = {}
        for _, def in ipairs(UI:GetPages()) do tabOf[def.key] = def.tab end
        local tab = tabOf.roster
        local y
        local function part(h)
            local r = { h = h }
            function r.GetHeight(self) return self.h end
            function r.SetHeight(self, v) self.h = v end
            function r.SetPoint(_, _, _, _, _, oy) y = oy end
            return r
        end
        tab.Left, tab.Middle, tab.Right, tab.LeftActive, tab.Text = part(32), part(32), part(32), part(42), part(0)
        UI:ShowPage("roster")
        assert.are.equal(2, y)
        UI._stepTabFades(nil, UI.TAB_FADE / 2)
        assert.is_true(y < 2 and y > -3)
        for _ = 1, 30 do UI._stepTabFades(nil, 0.1) end
        assert.are.equal(-3, y)
        UI:ShowPage("overview")
        assert.are.equal(-3, y)
        UI._stepTabFades(nil, UI.TAB_FADE / 2)
        assert.is_true(y < 2 and y > -3)
        assert.are.same({}, c.errors)
    end)

    it("settles raised tabs from the right, the last one raised shrinking first", function()
        local c, _, world = setup()
        local UI = c.ns.UI
        UI:ShowPage("overview")
        local function part(h)
            local r = { h = h }
            function r.GetHeight(self) return self.h end
            function r.SetHeight(self, v) self.h = v end
            function r.SetPoint() end
            return r
        end
        local share = UI:FolderTab("share")
        local tabOf = {}
        for _, def in ipairs(UI:GetPages()) do tabOf[def.key] = def.tab end
        for _, tab in ipairs({ share, tabOf.crafting, tabOf.bank }) do
            tab.Left, tab.Middle, tab.Right = part(32), part(32), part(32)
            tab.LeftActive, tab.Text = part(40), part(0)
        end
        share.scripts.OnClick(share, "LeftButton")
        UI:ShowPage("crafting")
        for _ = 1, 30 do UI._stepTabFades(nil, 0.1) end
        assert.are.equal(40, tabOf.bank.Middle.h)
        assert.are.equal(40, share.Middle.h)
        world.step = 0.01
        world:Advance(UI.FOLDER_SETTLE + 0.005)
        assert.is_true(tabOf.bank.Middle.h < 40)
        assert.are.equal(40, share.Middle.h)
        for _ = 1, 30 do UI._stepTabFades(nil, 0.1) end
        assert.are.equal(32, tabOf.bank.Middle.h)
        assert.are.equal(32, share.Middle.h)
        assert.are.equal(40, tabOf.crafting.Middle.h)
        assert.are.same({}, c.errors)
    end)

    it("flashes a folded folder's tab while one of its pages wants attention", function()
        local c = setup()
        local UI = c.ns.UI
        UI:ShowPage("overview")
        local share = UI:FolderTab("share")
        UI:SetTabAlert("bank", true)
        assert.is_truthy(share.alert)
        assert.is_true(share.alert:IsShown())
        UI:SetTabAlert("bank", false)
        assert.is_false(share.alert:IsShown())
        UI:SetTabAlert("bank", true)
        share.scripts.OnClick(share, "LeftButton")
        assert.is_false(share.alert:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("hides the flat tab highlight on a raised tab so its old outline never shows", function()
        local c, _, world = setup()
        local UI = c.ns.UI
        UI:ShowPage("roster")
        local share = UI:FolderTab("share")
        local seen = {}
        share.MiddleHighlight = share:CreateTexture()
        share.MiddleHighlight.SetAlpha = function(_, a) seen[#seen + 1] = a end
        local locked
        share.LockHighlight = function() locked = true end
        share.UnlockHighlight = function() locked = false end
        share.scripts.OnClick(share, "LeftButton")
        assert.are.equal(0, seen[#seen])
        assert.is_false(locked)
        UI:ShowPage("bank")
        world:Advance(UI.FOLDER_SETTLE + 1)
        assert.are.equal(0.4, seen[#seen])
        assert.is_true(locked)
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
