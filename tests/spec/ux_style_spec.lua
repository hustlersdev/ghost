local helpers = require("helpers")

local function texts(c)
    local out = {}
    for _, f in ipairs(c.frames) do
        local t = f.GetText and f:GetText()
        if type(t) == "string" then out[#out + 1] = t end
    end
    return table.concat(out, "\n")
end

describe("UX style", function()
    it("draws a confirm's Keep as a secondary button and its action as the primary", function()
        local c = helpers.client({ name = "Tester", skipUI = false, allowMissing = true })
        c.ns.UI:Toggle("overview")
        local dlg = c.ns.UI:Confirm("Close lobby", "Close lobby #1?", "Close lobby", function() end)
        local keep, action
        for _, b in ipairs(dlg.buttons) do
            if b:GetText() == "Keep" then keep = b elseif b:GetText() == "Close lobby" then action = b end
        end
        assert.are.equal("secondary", keep.kind)
        assert.are.equal("primary", action.kind)
        assert.is_true(c.ns.UI.IsDangerLabel("Delete event"))
        assert.is_false(c.ns.UI.IsDangerLabel("Save"))
        assert.is_true(c.ns.UI.IsQuietLabel("Cancel"))
        assert.is_true(c.ns.UI.IsQuietLabel("Keep lobby"))
        assert.is_false(c.ns.UI.IsQuietLabel("Save"))
        assert.are.same({}, c.errors)
    end)

    it("narrows a fitted confirm to its line and buttons", function()
        local c = helpers.client({ name = "Tester", skipUI = false, allowMissing = true })
        c.ns.UI:Toggle("overview")
        local ask = "Erase everything on Ancient of Decay?"
        local wide = c.ns.UI:Confirm("Erase all", ask, "Erase all", function() end):GetWidth()
        local dlg = c.ns.UI:Confirm("Erase all", ask, "Erase all", function() end, nil, true)
        local buttons = 0
        for _, b in ipairs(dlg.buttons) do buttons = buttons + b:GetWidth() end
        assert.is_true(dlg:GetWidth() < wide)
        assert.is_true(dlg:GetWidth() > buttons)
        assert.are.same({}, c.errors)
    end)

    it("says not synced yet until the guild is heard from, and no sync at all outside a guild", function()
        local c = helpers.client({ name = "Tester", skipUI = false, allowMissing = true })
        c.ns.UI:Toggle("overview")
        c.ns.Comm.lastSync = nil
        c.world:Advance(2)
        local text = c.ns.UI.frame.version:GetText()
        assert.truthy(text:find("Not synced yet", 1, true))
        assert.falsy(text:find("Synced", 1, true))
        local loner = helpers.client({ name = "Loner", noGuild = true, skipUI = false, allowMissing = true })
        loner.ns.UI:Toggle("overview")
        loner.world:Advance(2)
        text = loner.ns.UI.frame.version:GetText()
        assert.falsy(text:find("sync", 1, true))
        assert.truthy(text:find("Up-to-date", 1, true))
    end)

    it("keeps the bank character out of the Bank page and Guild settings", function()
        local c = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true })
        c.ns.UI:Toggle("bank")
        c.world:Advance(1)
        c.ns.UI:Toggle("settings")
        c.ns.UI:ShowSettings("guild")
        c.world:Advance(1)
        local all = texts(c)
        assert.truthy(all:find("Officers down to", 1, true), "Guild settings were drawn")
        assert.falsy(all:find("Bank character", 1, true))
        assert.falsy(all:find("No bank character", 1, true))
        assert.are.same({}, c.errors)
    end)
end)

describe("Side list widths", function()
    local function fs(width, text, points)
        return {
            GetStringWidth = function() return text end, GetText = function() return "x" end,
            IsShown = function() return true end, CanWordWrap = function() return false end,
            GetWidth = function() return width end, GetNumPoints = function() return #points end,
            GetPoint = function(_, i) return points[i] end,
        }
    end
    local function frame(width, regions, children)
        return {
            GetWidth = function() return width end, IsShown = function() return true end,
            GetRegions = function() return unpack(regions) end,
            GetChildren = function() return unpack(children or {}) end,
        }
    end

    it("fits a list to its widest single-line text that stretches with it", function()
        local ns = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }).ns
        local row = frame(180, { fs(164, 120, { "TOPLEFT", "RIGHT" }), fs(164, 60, { "TOPLEFT", "RIGHT" }),
            fs(40, 90, { "LEFT" }) })
        local column = frame(200, {}, { row })
        assert.are.equal(156, ns.UI.FitWidth(column))
        assert.is_nil(ns.UI.FitWidth(frame(200, {}, {})))
    end)
end)

describe("Button roles", function()
    it("makes buttons that save, close out or go to another page red and keeps view switches flat", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, officer = true, skipUI = false,
            allowMissing = true }, world)
        world:Advance(30)
        gm.ns.char.setup = "done"
        local function button(text)
            for i = #gm.frames, 1, -1 do
                local f = gm.frames[i]
                if f.frameType == "Button" and f.GetText and f:GetText() == text and f:IsVisible() then return f end
            end
        end
        local function red(b) return b ~= nil and (b.kind == "primary" or b.kind == "danger") end
        gm.ns.UI:ShowPage("overview")
        world:Advance(1)
        assert.is_true(red(button("Set link")))
        assert.is_nil(button("Copy link"))
        gm.ns.UI:ShowPage("games")
        world:Advance(1)
        assert.is_true(red(button("Pop out")))
        gm.ns.UI:ShowPage("calendar")
        world:Advance(1)
        assert.are.equal("secondary", button("Today").kind)
        gm.ns.UI:ShowPage("crafting")
        world:Advance(1)
        local library, guild = button("Recipe library"), button("Guild recipes")
        assert.is_false(red(library))
        assert.is_false(red(guild))
        assert.is_true(guild.on)
        library:RunScript("OnClick", "LeftButton")
        assert.is_true(library.on)
        assert.is_false(guild.on)
        assert.are.same({}, gm.errors)
    end)
end)

describe("Item tooltips", function()
    it("show only while the mouse is over the item icon or the item name text", function()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true })
        local scripts, shown, hidden = {}, 0, 0
        local row = {
            HookScript = function(_, k, fn) scripts[k] = fn end,
            SetScript = function(_, k, fn) scripts[k] = fn end,
            GetEffectiveScale = function() return 1 end,
        }
        local icon = { GetRect = function() return 0, 0, 16, 16 end, IsShown = function() return true end }
        local name = { GetRect = function() return 20, 0, 300, 16 end, IsShown = function() return true end,
            GetStringWidth = function() return 80 end, GetJustifyH = function() return "LEFT" end }
        local cx = 200
        gm.env.GetCursorPosition = function() return cx, 8 end
        gm.env.GameTooltip_Hide = function() hidden = hidden + 1 end
        gm.ns.UI.ItemHover(row, function() shown = shown + 1 end, icon, name)
        scripts.OnEnter(row)
        assert.are.equal(0, shown)
        cx = 60
        scripts.OnUpdate(row)
        assert.are.equal(1, shown)
        cx = 8
        scripts.OnUpdate(row)
        assert.are.equal(1, shown)
        cx = 250
        scripts.OnUpdate(row)
        assert.are.equal(1, hidden)
        scripts.OnLeave(row)
        assert.is_nil(scripts.OnUpdate)
    end)
    it("keeps an item and a player name on one row apart, each with its own tooltip", function()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true })
        local scripts, shown = {}, {}
        local row = {
            HookScript = function(_, k, fn) scripts[k] = fn end,
            SetScript = function(_, k, fn) scripts[k] = fn end,
            GetEffectiveScale = function() return 1 end,
        }
        local item = { GetRect = function() return 0, 0, 100, 16 end, IsShown = function() return true end,
            GetStringWidth = function() return 80 end, GetJustifyH = function() return "LEFT" end }
        local name = { GetRect = function() return 200, 0, 100, 16 end, IsShown = function() return true end,
            GetStringWidth = function() return 50 end, GetJustifyH = function() return "LEFT" end }
        local cx = 40
        gm.env.GetCursorPosition = function() return cx, 8 end
        gm.ns.UI.ItemHover(row, function() shown[#shown + 1] = "item" end, item)
        gm.ns.UI.NameHover(row, function() shown[#shown + 1] = "name" end, name)
        scripts.OnEnter(row)
        cx = 220
        scripts.OnUpdate(row)
        cx = 280
        scripts.OnUpdate(row)
        assert.are.same({ "item", "name" }, shown)
    end)
    it("shows player tooltips on the Roster and a team's members only over the name", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        assert.is_true(gm.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }))
        local cx = 300
        gm.env.GetCursorPosition = function() return cx, 8 end
        local lines = {}
        local tip = gm.env.GameTooltip
        tip.AddLine = function(_, text) lines[#lines + 1] = text end
        local function check(row)
            local name = row.cells.name
            name.GetRect = function() return 10, 0, 120, 16 end
            name.GetStringWidth = function() return 60 end
            row.GetRect = function() return 0, 0, 500, 16 end
            lines = {}
            tip:Hide()
            cx = 300
            row:RunScript("OnEnter")
            assert.is_false(tip:IsShown())
            assert.are.same({}, lines)
            cx = 30
            row:RunScript("OnUpdate")
            assert.is_true(tip:IsShown())
            assert.is_true(#lines > 0)
            cx = 300
            row:RunScript("OnUpdate")
            assert.is_false(tip:IsShown())
            row:RunScript("OnLeave")
        end
        local init
        gm.env.CreateScrollBoxListLinearView = function()
            return setmetatable({ SetElementInitializer = function(_, _, fn) init = fn end },
                { __index = function() return function() end end })
        end
        gm.ns.UI:ShowPage("roster")
        world:Advance(1)
        assert.is_function(init)
        local rosterRow = gm.env.CreateFrame("Button")
        init(rosterRow, gm.ns.Roster:Get("Gm-Realm"))
        check(rosterRow)
        gm.ns.UI:ShowTeam("t1")
        world:Advance(1)
        local teamRow
        for _, f in ipairs(gm.frames) do
            if rawget(f, "key") == "Gm-Realm" and rawget(f, "cells") and f.cells.att then teamRow = f end
        end
        assert.is_not_nil(teamRow)
        check(teamRow)
        assert.are.same({}, gm.errors)
    end)
    it("gives every dialog footer button one width and puts a destructive action at the footer's left", function()
        local c = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true })
        c.world:Advance(30)
        c.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" })
        c.ns.UI:ShowPage("teams")
        c.world:Advance(1)
        for _, f in ipairs(c.frames) do
            if f.GetText and f:GetText() == "Team settings" and f:IsVisible() then
                f:RunScript("OnClick", "LeftButton")
            end
        end
        local dlg = c.env.GHOSTDialog
        assert.is_true(dlg:IsShown())
        assert.are.equal(2, #dlg.buttons)
        assert.are.equal(dlg.buttons[1]:GetWidth(), dlg.buttons[2]:GetWidth())
        assert.are.equal("primary", dlg.buttons[1].kind)
        assert.are.equal("secondary", dlg.buttons[2].kind)
        assert.are.equal("Delete team", dlg.left:GetText())
        assert.are.equal("danger", dlg.left.kind)
        assert.are.same({}, c.errors)
    end)

    it("lines up a panel's fields at one width", function()
        local c = helpers.client({ name = "Tester", skipUI = false, allowMissing = true })
        local UI = c.ns.UI
        local dlg = UI:Dialog("Test", 400, 200)
        local p = UI:Panel(dlg.body, "Things", 360)
        p:SetFieldWidth(180)
        local box = UI:EditBox(nil, nil, 90)
        local pick = UI:Dropdown(nil, 120, { { 1, "One" } })
        local go = UI:FlatButton(nil, "Pick", 60)
        local n = UI:EditBox(nil, nil, 40, true)
        p:AddRow("Name", box)
        p:AddRow("Choice", pick)
        p:AddRow("Member", go)
        p:AddRow("Count", n)
        assert.are.equal(180, box:GetWidth())
        assert.are.equal(180, pick:GetWidth())
        assert.are.equal(180, go:GetWidth())
        assert.are.equal(40, n:GetWidth())
        assert.are.same({}, c.errors)
    end)

    it("gives keyed drawers a grip and keeps a dragged width until reset", function()
        local c = helpers.client({ name = "Tester", skipUI = false, allowMissing = true })
        local UI = c.ns.UI
        UI:Toggle("bank")
        c.world:Advance(1)
        local page = UI.frame
        local d = UI:CreateDrawer(page, 300, { key = "test.drawer", min = 240, max = 420 })
        assert.is_truthy(d.grip)
        d:SetDrawerWidth(360, true)
        assert.are.equal(360, d:GetWidth())
        assert.are.equal(360, UI.Size("test.drawer"))
        d:SetDrawerWidth(1000, true)
        assert.is_true(d:GetWidth() <= 420)
        d:SetDrawerWidth(10)
        assert.are.equal(240, d:GetWidth())
        UI.ClearSize("test.drawer")
        assert.is_nil(UI.Size("test.drawer"))
        assert.is_nil(UI:CreateDrawer(page, 300).grip)
        assert.are.same({}, c.errors)
    end)
end)
