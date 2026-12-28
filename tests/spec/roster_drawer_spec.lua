local helpers = require("helpers")

describe("Roster drawer", function()
    local function shown(c, pattern)
        for _, f in ipairs(c.frames) do
            local text = (tostring(f:GetText() or ""):gsub("|c%x%x%x%x%x%x%x%x", ""))
            if f.frameType == "FontString" and text:find(pattern) and f:IsVisible() then return f end
        end
    end

    local function button(c, label)
        for _, f in ipairs(c.frames) do
            if f.frameType == "Button" and f.GetText and f:GetText() == label and f:IsVisible() then return f end
        end
    end

    local function hitFor(c, pattern)
        local sec = c.ns.UI._drawerSection("raids")
        for _, r in ipairs(sec.rows) do
            if r.hit:IsShown() and (r.value:GetText() or ""):find(pattern) then return r.hit end
        end
    end

    local function choose(c, label)
        for _, item in ipairs(c.lastMenu) do
            if item.text == label then return item.args[#item.args]() end
        end
        error("no menu item " .. label)
    end

    local function openOfficer(c)
        local bar = c.ns.UI._drawerSection("officer").bar
        if bar:IsFolded() then bar.scripts.OnClick(bar, "LeftButton") end
    end

    local function setup()
        local world = helpers.world()
        local c = helpers.client({ name = "Gm", rankIndex = 0, officer = true, skipUI = false,
            allowMissing = true }, world)
        local ann = helpers.client({ name = "Ann", rankIndex = 3 }, world)
        world:Advance(30)
        c.ns.char.setup = "done"
        local L = c.ns.Ledger
        local key = ann:FullName()
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 20, leader = c.ns:PlayerKey() }))
        assert.is_true(L:Add("team.member", { id = "t1", m = key, op = "add" }))
        assert.is_true(L:Add("event.create", { id = "e1", name = "Hyjal", at = L:Now() + 60, len = 60, team = "t1" }))
        assert.is_true(L:Add("event.create", { id = "e2", name = "Onyxia", at = L:Now() + 7200, len = 60,
            team = "t1" }))
        world:Advance(120)
        assert.is_true(L:Add("run.start", { ev = "e1" }))
        world:Advance(7300)
        assert.is_true(L:Add("run.start", { ev = "e2" }))
        assert.is_true(L:Add("run.mark", { ev = "e2", m = key, mark = "out" }))
        world:Advance(3600)
        return c, world, key
    end

    it("shows a member's attendance beside the gear and changes a mark from there", function()
        local c, world, key = setup()
        local L, UI = c.ns.Ledger, c.ns.UI
        UI:ShowMember(key)
        world:Advance(1)
        assert.is_truthy(shown(c, "^Gear$"))
        assert.is_nil(button(c, "Attendance"))
        assert.is_truthy(shown(c, "^Attendance$"))
        local width, columns = UI._drawerLayout()
        assert.are.equal(600, width)
        assert.are.equal(2, columns)
        assert.is_truthy(shown(c, "^Hyjal %(Core%)$"))
        assert.is_nil(shown(c, "^Onyxia %(Core%)$"))
        assert.are.equal("absent", L:Marks("e1")[key].mark)
        local hit = hitFor(c, "^Hyjal %(Core%)$")
        assert.is_truthy(hit)
        hit.scripts.OnClick(hit, "LeftButton")
        choose(c, "Late")
        world:Advance(1)
        assert.are.equal("late", L:Marks("e1")[key].mark)
        assert.is_truthy(shown(c, "Late"))

        local add = button(c, "Add to event")
        assert.is_truthy(add)
        add.scripts.OnClick(add, "LeftButton")
        local label
        for _, item in ipairs(c.lastMenu) do
            if type(item.text) == "string" and item.text:find("^Onyxia %(Core%) on ") then label = item.text end
        end
        assert.is_truthy(label)
        choose(c, label)
        world:Advance(1)
        assert.are.equal("present", L:Marks("e2")[key].mark)
        assert.is_truthy(shown(c, "^Onyxia %(Core%)$"))
        assert.is_nil(button(c, "Add to a night"))
        assert.are.same({}, c.errors)
    end)

    it("lists every item a member received under the gear", function()
        local c, world, key = setup()
        local L, UI = c.ns.Ledger, c.ns.UI
        for i = 1, 10 do
            assert.is_true(L:Add("loot.add", { id = "l" .. i, item = 16700 + i, to = key, ev = "e1", how = "won",
                roll = 40 + i, boss = "Azgalor" }))
        end
        UI:ShowMember(key)
        world:Advance(1)
        assert.is_truthy(shown(c, "^Gear$"))
        local loot = button(c, "Loot")
        loot.scripts.OnClick(loot, "LeftButton")
        world:Advance(1)
        assert.is_truthy(shown(c, "^Gear$"))
        assert.is_nil(shown(c, "^Attendance$"))
        local n = 0
        for _, f in ipairs(c.frames) do
            local text = f.frameType == "FontString" and tostring(f:GetText() or "") or ""
            if text:find("Won with %d+ from Azgalor") and f:IsVisible() then
                n = n + 1
            end
        end
        assert.are.equal(10, n)
        assert.are.same({}, c.errors)
    end)

    it("resizes the drawer by its grip, one column when narrow, and resets on double-click", function()
        local c, world, key = setup()
        local UI = c.ns.UI
        UI:ShowMember(key)
        world:Advance(1)
        UI._setDrawerWidth(400, true)
        local width, columns = UI._drawerLayout()
        assert.are.equal(400, width)
        assert.are.equal(1, columns)
        assert.are.equal(400, c.ns.char.sizes["roster.drawer"])
        UI._setDrawerWidth(10, true)
        assert.are.equal(300, (UI._drawerLayout()))
        UI.ClearSize("roster.drawer")
        UI._setDrawerWidth(600)
        width, columns = UI._drawerLayout()
        assert.are.equal(600, width)
        assert.are.equal(2, columns)
        assert.is_nil(c.ns.char.sizes["roster.drawer"])
        assert.are.same({}, c.errors)
    end)

    it("shows the public note under Notes and the officer note in the Officer section", function()
        local c, world, key = setup()
        local UI = c.ns.UI
        local function setNotes(note, officerNote)
            for _, gm in ipairs(world:Guild(c.guild).members) do
                if gm.name == key then gm.note, gm.officerNote = note, officerNote end
            end
            c.ns.Roster:RequestRoster()
            world:Advance(30)
        end
        setNotes("Tank alt, ask first", "Promote after Hyjal")
        UI:ShowMember(key)
        world:Advance(1)
        assert.is_truthy(shown(c, "^Notes$"))
        assert.is_truthy(shown(c, "^Tank alt, ask first$"))
        assert.is_true(UI._drawerSection("officer").bar:IsFolded())
        assert.is_nil(shown(c, "^Officer note"))
        openOfficer(c)
        assert.is_truthy(shown(c, "^Officer note"))
        assert.is_truthy(shown(c, "^Promote after Hyjal$"))
        setNotes("", "")
        UI:ShowMember(key)
        world:Advance(1)
        assert.is_truthy(shown(c, "^No guild note"))
        assert.is_truthy(shown(c, "^No officer note"))
        assert.are.same({}, c.errors)
    end)

    it("sets a member's main spec from the drawer and shows it in the MS column", function()
        local c, world, key = setup()
        local L, UI = c.ns.Ledger, c.ns.UI
        UI:ShowMember(key)
        world:Advance(1)
        local sec = UI._drawerSection("general")
        local hit
        for _, r in ipairs(sec.rows) do
            if r.hit:IsShown() and (r.value:GetText() or ""):find("Pick spec") then hit = r.hit end
        end
        assert.is_truthy(hit)
        hit.scripts.OnClick(hit, "LeftButton")
        local label
        for _, item in ipairs(c.lastMenu) do
            if type(item.text) == "string" and item.text:find("Fury$") then label = item.text end
        end
        assert.is_truthy(label)
        assert.is_truthy(label:find("Ability_Warrior_InnerRage", 1, true))
        choose(c, label)
        world:Advance(1)
        assert.are.equal("Fury", L:State().roles[key].spec)
        assert.is_truthy(table.concat(UI._rosterColumns(), ","):find("role,spec", 1, true))
        assert.is_truthy(shown(c, "^MS$"))
        assert.is_truthy(shown(c, "Fury$"))
        assert.are.same({}, c.errors)
    end)

    it("fills an unset main spec from the player's own talents", function()
        local world = helpers.world()
        local c = helpers.client({ name = "Dru", class = "DRUID", rankIndex = 3 }, world)
        world:Advance(30)
        local points = { 0, 31, 20 }
        c.env.GetTalentTabInfo = function(i) return "Tree", "icon", points[i], "bg" end
        c.ns.Self:SuggestSpec()
        local me = c.ns:PlayerKey()
        local function held() return c.ns.Ledger:State().roles[me] end
        assert.are.equal("Feral", held().auto)
        assert.is_nil(held().spec)
        points = { 0, 0, 51 }
        c.ns.Self:SuggestSpec()
        assert.are.equal("Restoration", held().auto)
        assert.is_true(c.ns.Ledger:Add("spec.set", { m = me, spec = "Balance" }))
        points = { 0, 41, 0 }
        c.ns.Self:SuggestSpec()
        assert.are.equal("Restoration", held().auto)
        assert.are.equal("Balance", held().spec)
    end)

    it("switches the Roster list to past pugs and back", function()
        local c, world, key = setup()
        local L, UI = c.ns.Ledger, c.ns.UI
        assert.is_true(L:Add("pug", { op = "seen", ev = "e1", m = "Zed-Other", class = "PRIEST" }))
        UI:Toggle("roster")
        world:Advance(1)
        local pugs = button(c, "Pugs")
        pugs.scripts.OnClick(pugs, "LeftButton")
        world:Advance(1)
        assert.are.equal("pugs", (UI._rosterView()))
        assert.is_truthy(shown(c, "^Pugs and former members$"))
        assert.is_truthy(shown(c, "Zed"))
        assert.is_nil(shown(c, "^Online only$"))
        UI:ShowMember(key)
        world:Advance(1)
        assert.are.equal("members", (UI._rosterView()))
        assert.is_nil(shown(c, "^Pugs and former members$"))
        assert.is_truthy(shown(c, "^Online only$"))
        assert.are.same({}, c.errors)
    end)
    it("edits public and officer notes from the drawer through the game roster", function()
        local c, world, key = setup()
        local UI = c.ns.UI
        UI:ShowMember(key)
        world:Advance(1)
        local function noteHit(section, pattern)
            for _, r in ipairs(UI._drawerSection(section).rows) do
                if r.hit:IsShown() and (r.value:GetText() or ""):find(pattern) then return r.hit end
            end
        end
        local hit = noteHit("notes", "No guild note")
        assert.is_truthy(hit and hit.onClick)
        hit.scripts.OnClick(hit, "LeftButton")
        local box
        for _, f in ipairs(c.frames) do
            if f.frameType == "EditBox" and f:IsVisible() then box = f end
        end
        box:SetText("Tank alt")
        button(c, "Save").scripts.OnClick(button(c, "Save"), "LeftButton")
        world:Advance(30)
        local row
        for _, gm in ipairs(world:Guild(c.guild).members) do if gm.name == key then row = gm end end
        assert.are.equal("Tank alt", row.note)
        assert.is_true(c.ns.Roster:SetNote(key, true, "Promote soon"))
        world:Advance(30)
        assert.are.equal("Promote soon", row.officerNote)
        UI:ShowMember(key)
        world:Advance(1)
        openOfficer(c)
        assert.is_truthy(shown(c, "^Tank alt$"))
        assert.is_truthy(shown(c, "^Promote soon$"))
        assert.are.same({}, c.errors)
    end)

    it("switches notes to GHOST notes, edits them with the Edit button and keeps officer notes among officers",
        function()
        local c, world, key = setup()
        local UI, L = c.ns.UI, c.ns.Ledger
        UI:ShowMember(key)
        world:Advance(1)
        local notes = UI._drawerSection("notes")
        for _, b in ipairs(notes.tabs.buttons) do
            if b.value == "ghost" then b.scripts.OnClick(b, "LeftButton") end
        end
        world:Advance(1)
        assert.is_truthy(shown(c, "^No GHOST note"))
        assert.is_true(notes.edit:IsShown())
        notes.edit.scripts.OnClick(notes.edit, "LeftButton")
        local box
        for _, f in ipairs(c.frames) do
            if f.frameType == "EditBox" and f:IsVisible() then box = f end
        end
        box:SetText("Raid leader on Fridays")
        button(c, "Save").scripts.OnClick(button(c, "Save"), "LeftButton")
        world:Advance(1)
        assert.are.equal("Raid leader on Fridays", L:MemberNote(key).text)
        assert.is_truthy(shown(c, "^Raid leader on Fridays$"))

        assert.is_true(L:Add("onote", { m = key, text = "Watch loot rolls" }))
        openOfficer(c)
        local onote = UI._drawerSection("onote")
        for _, b in ipairs(onote.tabs.buttons) do
            if b.value == "ghost" then b.scripts.OnClick(b, "LeftButton") end
        end
        world:Advance(30)
        assert.is_truthy(shown(c, "^Watch loot rolls$"))
        assert.is_true(L._isPrivate({ k = "onote", d = { m = key, text = "x" } }))
        assert.is_false(L._isPrivate({ k = "mnote", d = { m = key, text = "x" } }))
        assert.are.same({}, c.errors)
    end)

    it("shows a member's shared wishlist under the Wishlist tab beside Gear", function()
        local c, world, key = setup()
        local UI = c.ns.UI
        local ann
        for _, cl in ipairs(world.clients) do
            if cl.ns:PlayerKey() == key then ann = cl end
        end
        assert.is_true(ann.ns.Ledger:Add("wish", { raid = "Hyjal Summit", items = "19019,18832" }))
        world:Advance(30)
        assert.are.same({ 19019, 18832 }, c.ns.Ledger:Wishes(key)["Hyjal Summit"])
        UI:ShowMember(key)
        world:Advance(1)
        local gear = UI._drawerSection("gear")
        assert.is_false(gear.bar:IsFolded())
        for _, b in ipairs(gear.tabs.buttons) do
            if b.value == "wish" then b.scripts.OnClick(b, "LeftButton") end
        end
        world:Advance(1)
        assert.is_truthy(shown(c, "^Hyjal Summit"))
        assert.is_nil(gear.rows[1].hit.link)
        assert.is_false(gear.rows[1].label:IsShown())
        assert.are.equal("item:19019", gear.rows[2].hit.link)
        assert.are.equal("item:18832", gear.rows[3].hit.link)
        assert.is_nil(gear.rows[2].drop)
        assert.is_nil(gear.rows[2].hit.onClick)
        assert.are.same({}, c.errors)
    end)

    it("removes own wishlist items from the drawer with the X and the right-click menu", function()
        local c, world = setup()
        local UI = c.ns.UI
        local me = c.ns:PlayerKey()
        UI.ToggleWish("Hyjal Summit", 19019)
        UI.ToggleWish("Hyjal Summit", 18832)
        UI.ToggleWish("Barrow Deeps", 278666)
        UI:ShowMember(me)
        world:Advance(1)
        local gear = UI._drawerSection("gear")
        for _, b in ipairs(gear.tabs.buttons) do
            if b.value == "wish" then b.scripts.OnClick(b, "LeftButton") end
        end
        assert.are.equal(5, #gear.data)
        assert.is_truthy(gear.data[1].header and gear.data[3].header)
        local menu
        function UI:Menu(_, items) menu = items end
        gear.rows[4].hit.scripts.OnClick(gear.rows[4].hit, "LeftButton")
        assert.is_nil(menu)
        gear.rows[4].hit.scripts.OnClick(gear.rows[4].hit, "RightButton")
        assert.are.equal("Remove from wishlist", menu[2][1])
        menu[2][2]()
        assert.is_nil(UI.Wished("Hyjal Summit", 19019))
        assert.are.equal(4, #gear.data)
        menu[2][2]()
        assert.is_nil(UI.Wished("Hyjal Summit", 19019))
        gear.rows[2].drop.scripts.OnClick(gear.rows[2].drop, "LeftButton")
        assert.is_nil(UI.Wished("Barrow Deeps", 278666))
        assert.are.equal(2, #gear.data)
        gear.rows[2].drop.scripts.OnClick(gear.rows[2].drop, "LeftButton")
        assert.are.equal(1, #gear.data)
        assert.is_false(gear.rows[1].drop ~= nil and gear.rows[1].drop:IsShown())
        world:Advance(30)
        assert.are.same({}, c.ns.Ledger:Wishes(me))
        assert.are.same({}, c.errors)
    end)

    it("lines each General value up with its own label", function()
        local c, world, key = setup()
        local UI = c.ns.UI
        UI:ShowMember(key)
        world:Advance(1)
        local sec = UI._drawerSection("general")
        local checked = 0
        for _, r in ipairs(sec.rows) do
            if r.hit:IsShown() then
                local point = r.value.lastPoint
                local relative = point[2]
                if type(relative) ~= "table" then relative = r.value:GetParent() end
                assert.are.equal(sec.box, relative)
                checked = checked + 1
            end
        end
        assert.is_true(checked > 0)
        assert.are.same({}, c.errors)
    end)

    it("spreads General, Attendance and Loot across the right column with no dark well", function()
        local c, world, key = setup()
        local UI = c.ns.UI
        UI:ShowMember(key)
        world:Advance(1)
        local views = UI._drawerViews()
        local total = 0
        for _, b in ipairs(views.buttons) do total = total + b:GetWidth() end
        total = total + (#views.buttons - 1) * views.gap
        local _, _, _, outer = UI._drawerLayout()
        assert.is_true(math.abs(total - (outer - 8)) < 0.01)
        assert.is_false(views.well:IsShown())
        assert.is_false(UI._drawerSection("gear").tabs.well:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("keeps Attendance under General, hides it without nights and scrolls past ten lines", function()
        local c, world, key = setup()
        local L, UI = c.ns.Ledger, c.ns.UI
        local bob = helpers.client({ name = "Bob", rankIndex = 3 }, world)
        world:Advance(30)
        c.ns.Roster:RequestRoster()
        world:Advance(30)
        UI:ShowMember(bob:FullName())
        world:Advance(1)
        local nights = UI._drawerSection("raids")
        assert.is_false(nights.bar:IsShown())
        for i = 3, 14 do
            assert.is_true(L:Add("event.create", { id = "x" .. i, name = "Night " .. i, at = L:Now() + 60 * i,
                len = 15, team = "t1" }))
        end
        for i = 3, 14 do
            world:Advance(60)
            assert.is_true(L:Add("run.start", { ev = "x" .. i }))
            assert.is_true(L:Add("run.mark", { ev = "x" .. i, m = key, mark = "present" }))
        end
        world:Advance(1200)
        UI:ShowMember(key)
        world:Advance(1)
        assert.is_true(nights.bar:IsShown())
        assert.is_true(#nights.data > 10)
        assert.are.equal(nights.rowTops[11], nights.scroll:GetHeight())
        assert.are.equal(nights.scroll.content, nights.rows[1].hit:GetParent())
        assert.are.same({}, c.errors)
    end)

    it("hides the attendance summary and officer note on the Loot tab", function()
        local c, world, key = setup()
        local UI = c.ns.UI
        UI:ShowMember(key)
        world:Advance(1)
        local officerBar = UI._drawerSection("officer").bar
        if officerBar:IsFolded() then officerBar.scripts.OnClick(officerBar, "LeftButton") end
        assert.is_true(UI._drawerSection("attsum").box:IsShown())
        assert.is_true(UI._drawerSection("onote").box:IsShown())
        local loot = button(c, "Loot")
        loot.scripts.OnClick(loot, "LeftButton")
        world:Advance(1)
        assert.is_false(UI._drawerSection("attsum").box:IsShown())
        assert.is_false(UI._drawerSection("onote").box:IsShown())
        assert.is_false(UI._drawerSection("onote").bar:IsShown())
        assert.are.same({}, c.errors)
    end)
end)
