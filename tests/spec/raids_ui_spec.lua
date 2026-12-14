local helpers = require("helpers")

local LINK = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r"

local function guildClient(opts)
    local world = helpers.world()
    opts = opts or {}
    local c = helpers.client({ name = opts.name or "Gm", rankIndex = opts.rankIndex or 0, skipUI = false,
        allowMissing = true }, world)
    world:Advance(30)
    return c, world
end

local function shownButton(c, text)
    for i = #c.frames, 1, -1 do
        local f = c.frames[i]
        if f.frameType == "Button" and f.GetText and f:GetText() == text and f:IsVisible() then return f end
    end
end

local function click(f) f.scripts.OnClick(f, "LeftButton") end

describe("Raids page", function()
    it("writes trade time left in hours and minutes", function()
        local c = guildClient()
        local UI = c.ns.UI
        assert.are.equal("1h 59m left", UI.TimeLeft(7140))
        assert.are.equal("12m left", UI.TimeLeft(720))
        assert.are.equal("0m left", UI.TimeLeft(-5))
    end)

    it("shows loot waiting on the Journal tab and counts it on Loot history", function()
        local c = guildClient()
        c.ns.Loot:AddToRoll(LINK, 19019, nil, "Hyjal Summit", "Archimonde")
        c.ns.UI:Toggle("loot")
        local waiting = shownButton(c, "Loot history 1")
        assert.is_not_nil(waiting)
        local found
        for _, f in ipairs(c.frames) do
            if f.GetText and f:GetText() == "Loot to roll" and f:IsVisible() then found = true end
        end
        assert.is_true(found)
        assert.are.same({}, c.errors)
    end)

    it("hides Loot rule from members on every tab", function()
        local world = helpers.world()
        helpers.client({ name = "Gm", rankIndex = 0 }, world)
        local m = helpers.client({ name = "Mem", rankIndex = 5, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        m.ns.UI:Toggle("loot")
        assert.is_nil(shownButton(m, "Loot rule"))
        assert.are.same({}, m.errors)
    end)

    it("sorts Loot history by a heading, up then down", function()
        local c = guildClient()
        local L = c.ns.Ledger
        local me = c.ns:PlayerKey()
        assert.is_true(L:Add("loot.add", { id = "a", item = 16795, to = me, how = "won", roll = 50 }))
        assert.is_true(L:Add("loot.add", { id = "b", item = 16797, to = me, how = "de" }))
        c.ns.UI:Toggle("loot")
        click(shownButton(c, "Loot history"))
        local reason
        for _, f in ipairs(c.frames) do
            if rawget(f, "sort") and rawget(f, "key") == "reason" then reason = f end
        end
        assert.is_not_nil(reason)
        click(reason)
        assert.is_true(reason.arrow:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("puts an award, or the whole raid that day, on a team's loot history from the drawer", function()
        local c = guildClient()
        local L = c.ns.Ledger
        local me = c.ns:PlayerKey()
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 40, leader = me }))
        assert.is_true(L:Add("loot.add", { id = "a", item = 16795, to = me, zone = "Onyxia's Lair" }))
        assert.is_true(L:Add("loot.add", { id = "b", item = 16797, to = me, zone = "Onyxia's Lair" }))
        assert.is_true(L:Add("loot.add", { id = "c", item = 16798, to = me, zone = "Hyjal Summit" }))
        c.ns.UI:Toggle("loot")
        c.ns.UI:OpenLoot("a")
        local set = shownButton(c, "Set team")
        assert.is_not_nil(set)
        click(set)
        local whole
        for _, item in ipairs(c.lastMenu) do
            if item.text == "Whole raid that day, 2 awards" then whole = item end
        end
        assert.is_not_nil(whole)
        whole.items[1].args[#whole.items[1].args]()
        local st = L:State()
        assert.are.equal("t1", st.loot.a.team)
        assert.are.equal("t1", st.loot.b.team)
        assert.is_nil(st.loot.c.team)
        click(set)
        for _, item in ipairs(c.lastMenu) do
            if item.text == "No team" then item.args[#item.args]() end
        end
        assert.is_nil(L:State().loot.a.team)
        assert.are.equal("t1", L:State().loot.b.team)
        assert.are.same({}, c.errors)
    end)

    it("titles a boss's page with the boss", function()
        local c = guildClient()
        c.ns.UI:OpenPlan(nil, "Barrow Deeps|Amethrax")
        local view
        for _, f in ipairs(c.frames) do
            if rawget(f, "ghostJournal") then view = f end
        end
        assert.are.equal("Amethrax", view.title:GetText())
        assert.is_truthy(view.sub:GetText():find("Barrow Deeps", 1, true))
    end)
end)

describe("Roll window", function()
    local function rollFrame(c) return c.env.GHOSTRollFrame end

    it("folds to its title bar on close for the drop and opens again on a click", function()
        local c = guildClient()
        c.ns.Roll:_begin({ id = "r1", link = LINK }, "Lm-Realm")
        local f = rollFrame(c)
        assert.is_true(f:IsShown())
        f.foldedFor = "r1"
        c.ns:Fire("ROLL_CHANGED")
        assert.is_true(f:IsShown())
        assert.is_false(f.body:IsShown())
        assert.is_truthy(f.title:GetText():find("Loot roll", 1, true))
        c.ns.Roll:_begin({ id = "r2", link = LINK }, "Lm-Realm")
        assert.is_true(f.body:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("closes on the close button unless the roll still runs, and minimizes on the minimize button", function()
        local c = guildClient()
        local Roll = c.ns.Roll
        Roll:_begin({ id = "r1", link = LINK }, "Lm-Realm")
        local f = rollFrame(c)
        f.close()
        assert.is_true(f:IsShown())
        assert.is_false(f.body:IsShown())
        f.close()
        assert.is_false(f:IsShown())
        c.ns:Fire("ROLL_CHANGED", Roll.session)
        assert.is_false(f:IsShown())
        Roll:_begin({ id = "r2", link = LINK }, "Lm-Realm")
        assert.is_true(f.body:IsShown())
        f.minimize()
        assert.is_true(f:IsShown())
        assert.is_false(f.body:IsShown())
        Roll:_begin({ id = "r3", link = LINK }, "Lm-Realm")
        Roll.session.started = Roll.session.started - 100
        f.close()
        assert.is_false(f:IsShown())
        Roll:_begin({ id = "r4", link = LINK }, "Lm-Realm")
        Roll.session.award = { to = "Ann-Realm", how = "won" }
        c.ns:Fire("ROLL_CHANGED", Roll.session)
        f.close()
        assert.is_false(f:IsShown())
        Roll:_begin({ id = "r5", link = LINK }, "Lm-Realm")
        f.minimize()
        Roll.session.award = { to = "Ann-Realm", how = "won" }
        c.ns:Fire("ROLL_CHANGED", Roll.session)
        assert.is_false(f:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("tells a player off a reserved item who reserved it", function()
        local c = guildClient()
        c.ns.Roll:_begin({ id = "r1", link = LINK, rule = "sr", res = { "Ann-Realm" } }, "Lm-Realm")
        local f = rollFrame(c)
        assert.is_true(f.status:IsShown())
        assert.is_truthy(f.status:GetText():find("Reserved by", 1, true))
        assert.are.equal("Reservers roll 100", f.hint:GetText())
    end)

    it("hints a bid under DKP", function()
        local c = guildClient()
        c.ns.Roll:_begin({ id = "r1", link = LINK, rule = "dkp" }, "Lm-Realm")
        assert.are.equal("Type a bid, Enter", rollFrame(c).hint:GetText())
    end)
end)

describe("Widgets and Scratchpad", function()
    it("locks every floater from one switch", function()
        local c = guildClient()
        local UI = c.ns.UI
        UI:SetWidget("online", true)
        UI:LockFloaters(true)
        assert.is_true(UI:FloatersLocked())
        UI:LockFloaters(false)
        assert.is_false(UI:FloatersLocked())
        assert.are.same({}, c.errors)
    end)

    it("keeps a note's new title when the box loses focus", function()
        local c = guildClient()
        local Pad = c.ns.Scratchpad
        local note = Pad:New("Plan")
        c.ns.UI:Toggle("scratchpad")
        c.ns.UI:OpenNote(note.id)
        local box
        for _, f in ipairs(c.frames) do
            if f.frameType == "EditBox" and f:IsVisible() and f.GetText and f:GetText() == "Plan" then box = f end
        end
        box:SetText("Onyxia")
        box.scripts.OnEditFocusLost(box)
        assert.are.equal("Onyxia", Pad:Get(note.id).title)
        assert.are.same({}, c.errors)
    end)
end)
