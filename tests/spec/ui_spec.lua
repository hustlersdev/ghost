local helpers = require("helpers")

describe("UI", function()
    it("builds every page and opens the Teams page with a team on it", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        assert.is_true(gm.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }))
        assert.is_true(gm.ns.Ledger:Add("team.set", { id = "t1", note = "Bring potions",
            nights = { { wd = 3, start = 1200, len = 180, raid = "MC" } }, tanks = 2 }))
        assert.is_true(gm.ns.Ledger:Add("invite.set", { url = "https://discord.gg/abc123" }))
        for _, key in ipairs({ "overview", "roster", "teams", "calendar", "loot", "crafting", "bank", "games",
            "layers", "officers", "scratchpad", "settings", "lfg", "sims" }) do
            gm.ns.UI:Toggle(key)
            world:Advance(1)
            gm.ns.UI:Toggle(key)
        end
        gm.ns.UI:Toggle("teams")
        world:Advance(1)
        gm.ns.UI:Toggle("calendar")
        world:Advance(1)
        assert.are.same({}, gm.errors)
    end)

    it("gives every scroll bar its own track so none floats over the rows", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        assert.is_true(gm.ns.Ledger:Add("pages.set", { layers = 1, sims = 1, lfg = 1 }))
        for _, key in ipairs({ "overview", "roster", "teams", "calendar", "loot", "crafting", "bank", "games",
            "layers", "officers", "scratchpad", "settings", "lfg", "sims" }) do
            gm.ns.UI:Toggle(key)
            world:Advance(1)
            gm.ns.UI:Toggle(key)
        end
        local bars, bare = 0, {}
        for _, f in ipairs(gm.frames) do
            local bar = f.template == "UIPanelScrollFrameTemplate" and rawget(f, "ScrollBar")
                or ((f.template == "MinimalScrollBar" or f.template == "WowTrimScrollBar") and f)
            if bar then
                bars = bars + 1
                if not rawget(bar, "ghostTrack") then bare[#bare + 1] = tostring(f.template) end
            end
        end
        assert.is_true(bars > 10)
        assert.are.same({}, bare)
        assert.are.same({}, gm.errors)
    end)

    it("opens a member's recipes on the Crafting page from the Roster", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        gm.ns.UI:OpenCrafts("Gm-Realm", "First Aid")
        world:Advance(1)
        gm.ns.UI:OpenCrafts("Gm-Realm")
        world:Advance(1)
        assert.are.same({}, gm.errors)
    end)

    it("keeps the login summary and raid reminders out of chat until turned on", function()
        local world = helpers.world()
        local c = helpers.client({ name = "Tester", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local L = c.ns.Ledger
        local today = math.floor(L:Now() / L.DAY)
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 20, leader = c.ns:PlayerKey() }))
        assert.is_true(L:Add("team.set", { id = "t1", nights = { { wd = L._weekday(today + 1), start = 1200,
            len = 180 } } }))
        local function said(word)
            for _, line in ipairs(c.printed) do
                if line:find(word, 1, true) then return true end
            end
            return false
        end
        c.printed = {}
        c.ns.UI:LoginSummary()
        assert.is_false(said("Next raid"))
        c.ns.char.loginSummary = true
        c.ns.UI:LoginSummary()
        assert.is_true(said("Next raid"))
        assert.are.same({}, c.errors)
        assert.are.same({}, c.errors)
    end)

    it("runs a list's stripes under the scroll bar", function()
        local c = helpers.client({ skipUI = false, allowMissing = true })
        local UI = c.ns.UI
        local function band(parent, kind)
            local row = c.env.CreateFrame("Button", nil, parent)
            local tex = row:CreateTexture(nil, "BACKGROUND")
            local right
            tex.SetPoint = function(_, point, x) if point == "BOTTOMRIGHT" then right = x end end
            UI.Shade(tex, kind)
            return right
        end
        local list = UI:Scroll(c.env.UIParent, 200)
        assert.is_nil(band(list.content, "stripe"))
        UI.UnderBar(list, 22)
        assert.are.equal(22, band(list.content, "stripe"))
        assert.are.equal(22, band(list.content, "hover"))
        assert.is_nil(band(list.content, "well"))
        list:SetSize(300, 100)
        list:Fit(50)
        assert.are.equal(300, list.content:GetWidth())
        list:Fit(500)
        assert.is_true(list.ScrollBar:IsShown())
        assert.are.equal(278, list.content:GetWidth())
        list.underBarFixed = true
        list:Fit(50)
        assert.are.equal(278, list.content:GetWidth())
        assert.are.same({}, c.errors)
    end)

    it("stands every striped list's bar inside the list", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, officer = true, skipUI = false,
            allowMissing = true }, world)
        world:Advance(30)
        local lists = {}
        for _, key in ipairs({ "overview", "calendar", "crafting", "bank", "officers" }) do
            gm.ns.UI:ShowPage(key)
            world:Advance(1)
        end
        for _, f in ipairs(gm.frames) do
            local page = f.underBar and f.parent
            while page and not (page.key and page.toolbar) do page = page.parent end
            if page then lists[page.key] = (lists[page.key] or 0) + 1 end
        end
        assert.are.same({ overview = 2, calendar = 1, crafting = 2, bank = 2, officers = 6 }, lists)
        assert.are.same({}, gm.errors)
    end)

    it("shows a scroll bar only while the content overflows, on every scroll frame", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        assert.is_true(gm.ns.Ledger:Add("pages.set", { layers = 1, sims = 1, lfg = 1 }))
        for _, key in ipairs({ "overview", "roster", "teams", "calendar", "loot", "crafting", "bank", "games",
            "layers", "officers", "scratchpad", "settings", "lfg", "sims" }) do
            gm.ns.UI:ShowPage(key)
            world:Advance(1)
        end
        gm.ns.UI:CopyText("Copy", "text")
        local scrolls = {}
        for _, f in ipairs(gm.frames) do
            if f.template == "UIPanelScrollFrameTemplate" and not f.barless then scrolls[#scrolls + 1] = f end
        end
        assert.is_true(#scrolls >= 10)
        for _, f in ipairs(scrolls) do
            local child = f:GetScrollChild()
            f:SetHeight((child and child:GetHeight() or 0) + 50)
            assert.is_false(f.ScrollBar:IsShown(), "bar shown with room to spare")
            if child then
                child:SetHeight(f:GetHeight() + 100)
                assert.is_true(f.ScrollBar:IsShown(), "bar hidden over overflow")
                child:SetHeight(1)
                assert.is_false(f.ScrollBar:IsShown(), "bar back after the content shrank")
            end
        end
        assert.are.same({}, gm.errors)
    end)

    it("writes guild log lines as sentences naming who did them, with the time", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local L, UI = gm.ns.Ledger, gm.ns.UI
        assert.is_true(L:Add("alt.set", { m = "Stabby-Realm", main = "Ebonguard-Realm" }))
        assert.is_true(L:Add("loot.rule", { rule = "msos" }))
        local said = {}
        for _, line in ipairs(L:State().log) do said[#said + 1] = UI.LogSentence(line, true) end
        assert.is_truthy(table.concat(said, "|"):find("Gm linked Stabby as an alt of Ebonguard", 1, true))
        assert.is_truthy(table.concat(said, "|"):find("Gm changed the guild loot rule to MS > OS", 1, true))
        assert.is_truthy(UI.LogTime(L:Now()):find("%d:%d%d"))
        assert.are.equal("members", UI.LogKindOf("alt.set"))
        assert.are.equal("loot", UI.LogKindOf("loot.rule"))
        UI:ShowPage("officers")
        UI:ShowOfficersTab("log")
        world:Advance(1)
        assert.are.same({}, gm.errors)
    end)

    it("saves team settings with +1 as a loot system of its own and no class picks", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local L = gm.ns.Ledger
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }))
        assert.is_true(L:Add("team.set", { id = "t1", classes = "WARRIOR" }))
        assert.is_true(L:Add("loot.rule", { team = "t1", rule = "msos", plusOne = "on" }))
        gm.ns.UI:Toggle("teams")
        world:Advance(1)
        local function press(text)
            for i = #gm.frames, 1, -1 do
                local f = gm.frames[i]
                if f.GetText and f:GetText() == text and f.scripts and f.scripts.OnClick and f:IsShown() then
                    f.scripts.OnClick(f, "LeftButton")
                    return true
                end
            end
            return false
        end
        assert.is_true(press("Team settings"))
        assert.is_true(press("Save"))
        local team = L:State().teams.t1
        assert.is_nil(team.classes)
        assert.are.equal("msos", team.lootRule.rule)
        assert.are.equal("on", team.lootRule.plusOne)
        assert.are.same({}, gm.errors)
    end)

    it("counts a team's Active, Standby and Bench members, with Standby and Bench under subheaders", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local L = gm.ns.Ledger
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 10, leader = "Gm-Realm" }))
        assert.is_true(L:Add("team.member", { id = "t1", m = "Ann-Realm", op = "add" }))
        assert.is_true(L:Add("team.member", { id = "t1", m = "Bob-Realm", op = "add", status = "reserve" }))
        assert.is_true(L:Add("team.member", { id = "t1", m = "Cat-Realm", op = "add", status = "bench" }))
        gm.ns.UI:Toggle("teams")
        world:Advance(1)
        local seen = {}
        for _, f in ipairs(gm.frames) do
            local text = f.GetText and f:GetText()
            if type(text) == "string" and f:IsVisible() then seen[text] = true end
        end
        assert.is_true(seen["2/10 Active"])
        assert.is_true(seen["2/10 filled"])
        assert.is_true(seen["|cff40d040Leading|r"])
        assert.is_true(seen["Standby (1)"])
        local logs
        for _, f in ipairs(gm.frames) do
            if f.frameType == "Button" and f.GetText and f:GetText() == "Logs" then logs = f end
        end
        assert.is_false(logs:IsEnabled())
        assert.is_true(seen["Bench (1)"])
        assert.are.same({}, gm.errors)
    end)

    it("keeps a team's requests in an inbox beside Team settings, counted on its button", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        local bob = helpers.client({ name = "Bob", rankIndex = 2 }, world)
        world:Advance(30)
        assert.is_true(gm.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }))
        world:Advance(2)
        assert.is_true(bob.ns.Ledger:Add("team.member", { id = "t1", m = "Bob-Realm", op = "apply" }))
        world:Advance(5)
        gm.ns.UI:Toggle("teams")
        world:Advance(1)
        local button, waiting
        for _, f in ipairs(gm.frames) do
            local text = f.GetText and f:GetText()
            if type(text) == "string" and text:find("Requests (1)", 1, true) and f.scripts.OnClick then button = f end
            if text == "Requests to join" then waiting = f end
        end
        assert.is_not_nil(button)
        assert.is_false(waiting:IsVisible())
        button.scripts.OnClick(button, "LeftButton")
        assert.is_true(waiting:IsVisible())
        assert.are.same({}, gm.errors)
    end)

    it("switches a team's lower section between Loot history and the Audit log", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local L = gm.ns.Ledger
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }))
        assert.is_true(L:Add("loot.rule", { team = "t1", rule = "msos" }))
        gm.ns.UI:Toggle("teams")
        world:Advance(1)
        local function shown(text)
            for _, f in ipairs(gm.frames) do
                if f.GetText and f:GetText() == text and f:IsVisible() then return f end
            end
        end
        local function press(text)
            for i = #gm.frames, 1, -1 do
                local f = gm.frames[i]
                if f.GetText and f:GetText() == text and f.scripts and f.scripts.OnClick and f:IsShown() then
                    f.scripts.OnClick(f, "LeftButton")
                    return true
                end
            end
        end
        assert.is_truthy(shown("No loot yet"))
        assert.is_true(press("Audit log"))
        assert.is_nil(shown("No loot yet"))
        assert.is_true(press("Loot history"))
        assert.is_truthy(shown("No loot yet"))
        assert.are.same({}, gm.errors)
    end)

    it("lists Forever's raids first, then raids the guild uses, and shortens them for the calendar", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local UI = gm.ns.UI
        assert.is_true(gm.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }))
        assert.is_true(gm.ns.Ledger:Add("team.set", { id = "t1",
            nights = { { wd = 3, start = 1200, len = 180, raid = "Some Later Raid" } } }))
        assert.are.same({ "Barrow Deeps", "Hyjal Summit", "Onyxia's Lair", "Some Later Raid" }, UI.KnownRaids())
        assert.are.equal("Ony", UI.RaidShort("Onyxia's Lair"))
        assert.are.equal("SLR", UI.RaidShort("Some Later Raid"))
        assert.are.equal("Short Raid", UI.RaidShort("Short Raid"))
        assert.are.equal("Raid", UI.RaidShort(nil))
        local raid, count = gm.ns.RaidOf({ ["Amethrax"] = 1, ["Chillhowl"] = 2 })
        assert.are.equal("Barrow Deeps", raid.name)
        assert.are.equal(2, count)
        raid, count = gm.ns.RaidOf({ ["Elder Minderei"] = 1, ["Bandalar"] = 1 })
        assert.are.same({ "Hyjal Summit", 2, 13 }, { raid.name, count, #raid.bosses })
        assert.is_nil((gm.ns.RaidOf({ ["Someone Else"] = 1 })))
    end)

    it("names players in their class colour, plain when the class is unknown, and has no Kind column", function()
        local c = helpers.client({ name = "Tester", rankIndex = 0, skipUI = false, allowMissing = true })
        local me = c.ns:PlayerKey()
        local m = c.ns.Roster:Get(me)
        if m then
            m.class = "MAGE"
            assert.is_truthy(c.ns.UI.ColoredName(me):find("^|Hghostname:[^|]+|h|cff%x%x%x%x%x%x"))
        end
        assert.are.equal("|Hghostname:Nobody-Elsewhere|hNobody|h", c.ns.UI.ColoredName("Nobody-Elsewhere"))
        c.ns.UI:Toggle("overview")
        for _, f in ipairs(c.frames) do
            assert.are_not.equal("Kind", f.GetText and f:GetText())
        end
        assert.are.same({}, c.errors)
    end)

    it("picks soft reserves and a wishlist from a raid's loot on the Loot page, glowing until picked", function()
        local world = helpers.world()
        local c = helpers.client({ name = "Tester", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local L = c.ns.Ledger
        local today = math.floor(L:Now() / L.DAY)
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 10, leader = c.ns:PlayerKey() }))
        assert.is_true(L:Add("team.set", { id = "t1", srMax = 2, nights = { { wd = L._weekday(today + 2),
            start = 1200, len = 180, raid = "Barrow Deeps" } } }))
        assert.is_true(L:Add("loot.rule", { team = "t1", rule = "sr" }))
        local UI = c.ns.UI
        assert.is_true(UI.NeedsReserves())
        UI:Toggle("loot")
        local function button(text)
            for i = #c.frames, 1, -1 do
                local f = c.frames[i]
                if f.frameType == "Button" and f.GetText and f:GetText() == text and f:IsShown() then return f end
            end
        end
        local tab = button("Wishlist / Reserves")
        assert.is_true(tab.ghostGlow:IsShown())
        c.ns.char.journal = "Barrow Deeps"
        UI:OpenPlan(nil, "Barrow Deeps|Amethrax")
        local reserve = button("Reserve")
        reserve.scripts.OnClick(reserve, "LeftButton")
        local night = UI.ReserveNights("Barrow Deeps")[1]
        assert.are.equal(1, #L:Reserves(night.id)[c.ns:PlayerKey()])
        assert.is_false(UI.NeedsReserves())
        assert.is_false(tab.ghostGlow:IsShown())
        local star
        for i = #c.frames, 1, -1 do
            local f = c.frames[i]
            if rawget(f, "want") and rawget(f, "itemId") and f:IsShown() then star = f.want end
        end
        star.scripts.OnClick(star, "LeftButton")
        assert.are.equal(1, #c.ns.char.wish["Barrow Deeps"])
        tab.scripts.OnClick(tab, "LeftButton")
        local off
        for i = #c.frames, 1, -1 do
            local f = c.frames[i]
            if rawget(f, "remove") and rawget(f, "itemId") and f:IsShown() and f.right:GetText():find("Reserve") then
                off = f.remove
            end
        end
        off.scripts.OnClick(off, "LeftButton")
        assert.are.equal(0, #(L:Reserves(night.id)[c.ns:PlayerKey()] or {}))
        assert.are.same({}, c.errors)
    end)

    it("draws the Guild and Permissions settings with officer roles and page access", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local L = gm.ns.Ledger
        assert.is_true(L:Add("orole", { id = "o1", op = "add", name = "Banker", m = "Gm-Realm" }))
        assert.is_true(L:Add("page.set", { page = "bank", col = "member", on = 0 }))
        assert.is_true(L:Add("guild.set", { inactiveDays = 60, mlRemind = 0 }))
        gm.ns.UI:Toggle("settings")
        world:Advance(1)
        for _, cat in ipairs({ "guild", "permissions" }) do
            gm.ns.UI:ShowSettings(cat)
            world:Advance(1)
        end
        gm.ns.UI:ShowSettings("guild")
        local labelled = {}
        for _, f in ipairs(gm.frames) do
            local text = f.GetText and f:IsVisible() and f:GetText()
            if text then labelled[text] = true end
        end
        assert.is_true(labelled["In dev"])
        assert.is_true(labelled["Layers page (WIP)"])
        assert.is_true(labelled["LFG page (WIP)"])
        assert.is_true(labelled["Sims page (WIP)"])
        assert.is_false(L:PageAllowed("bank", "member"))
        assert.are.equal(60, L:InactiveDays())
        assert.are.equal("|cffa39e94", gm.ns.UI.Hex("dim"))
        assert.are.same({}, gm.errors)
    end)

    it("opens every tab of the Officers page and the guild log copy", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        assert.is_true(gm.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }))
        for _, key in ipairs({ "dash", "log", "members", "trials", "recruit", "recommended", "lfg", "copy" }) do
            gm.ns.UI:ShowOfficersTab(key)
            world:Advance(1)
        end
        assert.are.same({}, gm.errors)
    end)

    it("turns on every widget, locks them and lists loot to roll", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        gm.ns.Loot:AddToRoll("|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r", 19019, nil, "MC", "Rag")
        for _, def in ipairs(gm.ns.UI.SCREEN_WIDGETS) do gm.ns.UI:SetWidget(def.key, true) end
        gm.ns.UI:LockFloaters(true)
        gm.ns.UI:ResetFloaters()
        gm.ns.UI:ToggleFloaters()
        gm.ns.UI:ToggleFloaters()
        world:Advance(61)
        assert.are.equal(1, #gm.ns.Loot:ToRoll())
        assert.is_true(gm.ns.Loot:Settle(1, nil, { how = "de" }))
        assert.are.equal(0, #gm.ns.Loot:ToRoll())
        assert.are.same({}, gm.errors)
    end)

    it("shows an item's rolls and winner when pointing at Recent loot", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        assert.is_truthy(gm.ns.Ledger:Add("loot.add", { id = gm.ns.Ledger:NewId("l"), item = 19019, to = "Ann-Realm",
            how = "group", roll = 87, spec = "ms", n = 2, rolls = "Ann-Realm,ms,87,0;Bob-Realm,os,99,0" }))
        local lines = {}
        local tip = gm.env.GameTooltip
        tip.AddLine = function(_, text) lines[#lines + 1] = text end
        tip.AddDoubleLine = function(_, a, b) lines[#lines + 1] = a .. " = " .. b end
        local item
        for _, it in pairs(gm.ns.Ledger:State().loot) do item = it end
        gm.ns.UI.LootRollsTip(gm.env.UIParent, item)
        local text = table.concat(lines, "\n")
        assert.is_truthy(text:find("Rolls (2)", 1, true))
        assert.is_truthy(text:find("Need|r = 87", 1, true))
        assert.is_truthy(text:find("Greed|r = 99", 1, true))
        assert.is_truthy(text:find("Winner", 1, true))
        gm.ns.UI:SetWidget("loot", true)
        world:Advance(1)
        assert.are.same({}, gm.errors)
    end)

    it("leaves the guild key alone once Open GHOST has its own key binding", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local bound, own = {}, nil
        gm.env.SetOverrideBindingClick = function(_, _, key, button) bound[key] = button end
        gm.env.ClearOverrideBindings = function() bound = {} end
        gm.env.GetBindingAction = function() return "" end
        gm.env.GetBindingKey = function(action)
            if action == "GHOST_TOGGLE" then return own end
            if action == "TOGGLEGUILDTAB" then return "J" end
        end
        own = "CTRL-G"
        gm.ns.GuildEntry:ApplyBindings()
        assert.is_nil(bound.J)
        assert.is_nil(bound["SHIFT-J"])
        own = nil
        gm.ns.GuildEntry:ApplyBindings()
        assert.are.equal("GHOSTOpenButton", bound.J)
        assert.is_function(gm.env.GHOST_Toggle)
        assert.are.same({}, gm.errors)
    end)

    it("opens the Loot to roll menu outside a raid so an item can be marked as not rolling", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local UI = gm.ns.UI
        gm.ns.Loot:AddToRoll("|cffa335ee|Hitem:17076::::|h[Edge]|h|r", 17076, "e1")
        UI:SetWidget("toroll", true)
        local row
        for _, f in ipairs(gm.frames) do
            if rawget(f, "data") and f.data.item and f:IsShown() then row = f end
        end
        assert.is_truthy(row)
        gm.lastMenu = nil
        row.scripts.OnClick(row, "RightButton")
        local labels = {}
        for _, item in ipairs(gm.lastMenu or {}) do labels[#labels + 1] = item.text end
        assert.is_truthy(table.concat(labels, "|"):find("Not rolling", 1, true))
        for _, item in ipairs(gm.lastMenu) do
            if item.text == "Not rolling" then item.args[#item.args]() end
        end
        assert.are.equal(0, #gm.ns.Loot:ToRoll())
        assert.are.same({}, gm.errors)
    end)

    it("snaps widgets into a group that moves, pushes and scales together", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local UI = gm.ns.UI
        UI:SetWidget("toroll", true)
        UI:SetWidget("loot", true)
        local function find(id)
            for _, f in ipairs(UI.floaters) do
                if f.id == id then return f end
            end
        end
        local top, below = find("w_toroll"), find("w_loot")
        local function corner(f, point)
            local l, b, w, h = f:GetRect()
            return point:find("RIGHT") and l + w or l, point:find("BOTTOM") and b or b + h
        end
        for _, f in ipairs({ top, below }) do
            f.sc = 1
            f.GetScale = function(self) return self.sc end
            f.SetScale = function(self, v) self.sc = v end
            f.SetPoint = function(self, point, rel, relPoint, x, y)
                self.anc = { point, rel, relPoint, x or 0, y or 0 }
            end
            f.GetRect = function(self)
                local point, rel, relPoint, x, y = unpack(self.anc)
                local rx, ry = 0, 0
                if rel ~= gm.env.UIParent then rx, ry = corner(rel, relPoint) end
                local w, h = self.width or 0, self.height or 0
                local px, py = rx + x, ry + y
                local l = point:find("RIGHT") and px - w or px
                local b = point:find("BOTTOM") and py or py - h
                return l, b, w, h
            end
            f.GetLeft = function(self) return (self:GetRect()) end
            f.GetTop = function(self)
                local _, b, _, h = self:GetRect()
                return b + h
            end
        end
        top:SetPoint("TOPLEFT", gm.env.UIParent, "BOTTOMLEFT", 100, 500)
        top:SetSize(200, 60)
        below:SetPoint("TOPLEFT", gm.env.UIParent, "BOTTOMLEFT", 105, 437)
        below:SetSize(200, 60)
        assert.is_false(below.unsnap:IsShown())
        UI._snapGroup(below)
        assert.are.equal("w_toroll", below.saved.snap.to)
        assert.is_true(below.unsnap:IsShown())
        assert.is_true(top.unsnap:IsShown())
        below.titleBar:GetScript("OnEnter")(below.titleBar)
        assert.are.equal("Drag to move the group", gm.env.GameTooltip:GetText())
        assert.are.same({ 100, 440 }, { corner(below, "TOPLEFT") })
        top:SetHeight(120)
        assert.are.same({ 100, 380 }, { corner(below, "TOPLEFT") })
        assert.are.equal(2, #UI._groupOf(top))
        top.sc, below.sc = 1.5, 1.5
        below.reset:GetScript("OnClick")(below.reset)
        assert.are.same({ 1, 1 }, { top.sc, below.sc })
        below.saved.h = 120
        below.onResize()
        assert.are.equal(120, below.height)
        below.unsnap:GetScript("OnClick")(below.unsnap)
        assert.is_nil(below.saved.snap)
        assert.is_false(below.unsnap:IsShown())
        assert.is_false(top.unsnap:IsShown())
        UI._snapGroup(below)
        UI:SetWidget("toroll", false)
        assert.is_nil(below.saved.snap)
        assert.are.same({}, gm.errors)
    end)

    it("draws on a note and pins it to the screen", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local Pad = gm.ns.Scratchpad
        local note = Pad:New("Plan")
        Pad:AddStroke(note, 1, { 0, 0, 500, 500, 1000, 0 })
        Pad:AddLabel(note, 100, 100, "Tanks", 3, 2)
        Pad:Mark(note, 8, 500, 500)
        gm.ns.UI:Toggle("scratchpad")
        world:Advance(1)
        gm.ns.UI:PinNote(note.id, true)
        gm.ns.UI:ShowPinTitle(note.id, false)
        assert.is_true(gm.ns.char.pins[note.id].noTitle)
        gm.ns.UI:ShowPinTitle(note.id, true)
        assert.is_nil(gm.ns.char.pins[note.id].noTitle)
        Pad:Undo(note)
        Pad:Erase(note, 500, 500, 30)
        Pad:EraseAll(note)
        gm.ns.UI:PinNote(note.id, false)
        assert.are.same({}, gm.errors)
    end)

    it("lists Level before Name, no Off spec, and Pts only while the guild's loot system is DKP", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        gm.ns.char.setup = "done"
        gm.ns.UI:Toggle("roster")
        world:Advance(1)
        local cols = table.concat(gm.ns.UI._rosterColumns(), ",")
        assert.are.equal(1, cols:find("level,name", 1, true))
        assert.is_nil(cols:find("off", 1, true))
        assert.is_nil(cols:find("pts", 1, true))
        assert.is_true(gm.ns.Ledger:Add("loot.rule", { rule = "dkp" }))
        world:Advance(1)
        assert.is_truthy(table.concat(gm.ns.UI._rosterColumns(), ","):find("att,pts", 1, true))
        assert.are.same({}, gm.errors)
    end)

    it("opens a member's drawer and sets a main from the picker", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        gm.ns.UI:Toggle("roster")
        world:Advance(1)
        gm.ns.UI:PickMain("Gm-Realm")
        assert.is_true(gm.ns.Ledger:Add("alt.set", { m = "Alt-Realm", main = "Gm-Realm" }))
        gm.ns.UI:ShowMember("Gm-Realm")
        world:Advance(1)
        assert.are.same({}, gm.errors)
    end)

    it("adds several ticked members at once, filling Active places before Standby", function()
        local world = helpers.world()
        for _, n in ipairs({ "Ann", "Bob", "Cat", "Dan", "Eve", "Fay" }) do
            world:AddMember(helpers.GUILD, { name = n .. "-Realm", class = "MAGE" })
        end
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local L = gm.ns.Ledger
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 5, leader = "Gm-Realm" }))
        for _, k in ipairs({ "Eve-Realm", "Fay-Realm" }) do
            assert.is_true(L:Add("team.member", { id = "t1", m = k, op = "add" }))
        end
        gm.ns.UI:ShowPage("teams")
        world:Advance(1)
        local function find(text, from, button)
            for i = #gm.frames, from or 1, -1 do
                local f = gm.frames[i]
                if (not button or f.frameType == "Button") and f.GetText and f:GetText() == text then return f end
            end
        end
        local mark = #gm.frames
        local open = find("Add member", nil, true)
        open.scripts.OnClick(open, "LeftButton")
        local function rowOf(name)
            for i = #gm.frames, mark + 1, -1 do
                local f = gm.frames[i]
                if f.frameType == "Button" and f.name and f.name:GetText() == name and f:IsShown() then return f end
            end
        end
        local function order()
            local out = {}
            for i = mark + 1, #gm.frames do
                local f = gm.frames[i]
                if f.frameType == "Button" and f.name and f:IsShown() then
                    local _, _, _, _, y = f:GetPoint(1)
                    out[#out + 1] = { y = y or 0, n = f.name:GetText() }
                end
            end
            table.sort(out, function(p, q) return p.y > q.y end)
            local names = {}
            for i, r in ipairs(out) do names[i] = r.n end
            return table.concat(names, ",")
        end
        local byName = order()
        local nameHead = find("Name", mark + 1).parent
        nameHead.scripts.OnClick(nameHead, "LeftButton")
        assert.are.equal(byName, order())
        nameHead.scripts.OnClick(nameHead, "LeftButton")
        assert.are_not.equal(byName, order())
        nameHead.scripts.OnClick(nameHead, "LeftButton")
        assert.are.equal(byName, order())
        local search
        for i = mark + 1, #gm.frames do
            if gm.frames[i].frameType == "EditBox" then search = gm.frames[i] break end
        end
        for _, n in ipairs({ "Bob", "Ann" }) do rowOf(n).scripts.OnClick(rowOf(n), "LeftButton") end
        search:SetText("da")
        if search.scripts.OnTextChanged then search.scripts.OnTextChanged(search, true) end
        rowOf("Dan").scripts.OnClick(rowOf("Dan"), "LeftButton")
        search:SetText("")
        if search.scripts.OnTextChanged then search.scripts.OnTextChanged(search, true) end
        local add = find("Add 3", mark + 1, true)
        assert.is_truthy(add)
        add.scripts.OnClick(add, "LeftButton")
        local team = L:State().teams.t1
        assert.are.equal("active", team.members["Bob-Realm"])
        assert.are.equal("active", team.members["Ann-Realm"])
        assert.are.equal("reserve", team.members["Dan-Realm"])
        assert.is_nil(team.members["Cat-Realm"])
        world:Advance(1)
        assert.is_truthy(find("5/5 Active"))

        world:Advance(1)
        local settings = find("Team settings", nil, true)
        settings.scripts.OnClick(settings, "LeftButton")
        mark = #gm.frames
        local pickOfficers = find("Add", nil, true)
        pickOfficers.scripts.OnClick(pickOfficers, "LeftButton")
        assert.is_nil(rowOf("Cat"))
        for _, n in ipairs({ "Ann", "Eve" }) do rowOf(n).scripts.OnClick(rowOf(n), "LeftButton") end
        local make = find("Make officer 2", mark + 1, true)
        make.scripts.OnClick(make, "LeftButton")
        team = L:State().teams.t1
        assert.is_true(team.officers["Ann-Realm"])
        assert.is_true(team.officers["Eve-Realm"])

        local function leadRow(name)
            for i = #gm.frames, 1, -1 do
                local f = gm.frames[i]
                if f.scripts.OnMouseUp and f.label and f:IsVisible() and f.label:GetText()
                    and f.label:GetText():find(name, 1, true) then return f end
            end
        end
        local function choose(label)
            for _, item in ipairs(gm.lastMenu or {}) do
                if item.text == label then return item.args[#item.args]() end
            end
            error("no menu item " .. label)
        end
        world:Advance(1)
        leadRow("Ann").scripts.OnMouseUp(leadRow("Ann"), "RightButton")
        choose("Make co-leader")
        team = L:State().teams.t1
        assert.is_true(team.coleads["Ann-Realm"])
        assert.is_truthy(leadRow("Ann"))

        world:Advance(1)
        mark = #gm.frames
        leadRow("Eve").scripts.OnMouseUp(leadRow("Eve"), "LeftButton")
        choose("Make Leader")
        local passLead = find("Pass lead", mark + 1, true)
        passLead.scripts.OnClick(passLead, "LeftButton")
        team = L:State().teams.t1
        assert.are.equal("Eve-Realm", team.leader)
        assert.is_true(team.coleads["Gm-Realm"])
        assert.is_true(team.officers["Gm-Realm"])
        assert.are.same({}, gm.errors)
    end)

    it("names who is away on the same line of every Calendar day", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local L, UI = gm.ns.Ledger, gm.ns.UI
        UI:ShowPage("calendar")
        local today = L:GuildDay(L:Now())
        assert.is_true(L:Add("away.set", { id = "a1", from = (today + 1) * L.DAY, to = (today + 1) * L.DAY }))
        world:Advance(1)
        local page
        for _, def in ipairs(UI:GetPages()) do if def.key == "calendar" then page = def.page end end
        local said = 0
        for _, cell in ipairs(page.cells) do
            local text = cell.away:GetText() or ""
            assert.are.equal(text ~= "", cell.awayHit:IsShown())
            if text ~= "" then
                said = said + 1
                assert.are.equal("Away|r Gm", text:match("Away|r .+$"))
                assert.are.same({ "Gm-Realm" }, cell.awayKeys)
            end
        end
        assert.are.equal(1, said)
        assert.are.same({}, gm.errors)
    end)

    it("keeps everything in a folded column hidden, even a button the page shows again", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        gm.ns.UI:Toggle("teams")
        world:Advance(1)
        local function find(text)
            for i = #gm.frames, 1, -1 do
                local f = gm.frames[i]
                if f.GetText and f:GetText() == text and f.frameType == "Button" then return f end
            end
        end
        local newTeam = find("New team")
        assert.is_true(newTeam:IsShown())
        local strip
        for _, f in ipairs({ newTeam.parent:GetChildren() }) do
            if f.scripts.OnClick and f.frameType == "Button" and f ~= newTeam then strip = f end
        end
        strip.scripts.OnClick(strip)
        assert.is_false(newTeam:IsShown())
        assert.is_true(gm.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }))
        world:Advance(2)
        assert.is_false(newTeam:IsShown())
        strip.scripts.OnClick(strip)
        assert.is_true(newTeam:IsShown())
        strip.scripts.OnClick(strip)
        assert.are.same({}, gm.errors)
    end)

    it("opens a dropdown's list under the field and picks with a click, keys or Escape", function()
        local c = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true })
        local picked
        local d = c.ns.UI:Dropdown(c.env.UIParent, 120, { { "a", "Apple" }, { "b", "Banana" }, { "c", "Cherry" } },
            function(v) picked = v end)
        d:SetValue("a")
        d.scripts.OnClick(d)
        local list
        for _, f in ipairs(c.frames) do
            if f.GetText and f:GetText() == "Banana" and f:IsVisible() then list = f:GetParent():GetParent() end
        end
        assert.is_not_nil(list)
        list.scripts.OnKeyDown(list, "DOWN")
        list.scripts.OnKeyDown(list, "ENTER")
        assert.are.equal("b", picked)
        assert.are.equal("Banana", d.text:GetText())
        assert.is_false(list:IsShown())
        d.scripts.OnClick(d)
        list.scripts.OnKeyDown(list, "ESCAPE")
        assert.is_false(list:IsShown())
        assert.are.equal("b", picked)
        assert.are.same({}, c.errors)
    end)

    it("takes a dropdown's fixed list as a table or a function", function()
        local c = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true })
        local d = c.ns.UI:Dropdown(nil, 100, { { "a", "Apple" } })
        d:SetValue("a")
        assert.are.equal("Apple", d.text:GetText())
    end)

    it("opens a side menu for a line that carries one", function()
        local c = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true })
        c.ns.UI:Menu(nil, { { "Bob", nil, title = true },
            { "Status", sub = { { "Active", function() end, checked = true }, { "Reserve", function() end } } } })
        local status = c.lastMenu[2]
        assert.are.equal("Status", status.text)
        assert.are.equal(2, #status.items)
        assert.are.equal("radio", status.items[1].kind)
    end)

    it("lists gear with item tooltips and an enchant marker, and professions with their icons", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        helpers.client({ name = "Bob", rankIndex = 2 }, world)
        world:Advance(30)
        local get = gm.ns.Roster.Get
        gm.ns.Roster.Get = function(self, key)
            local m = get(self, key)
            if m and key == "Bob-Realm" then
                m.gear = { [1] = "|cffa335ee|Hitem:12640::::::::60:::::|h[Lionheart Helm]|h|r",
                    [5] = "|cff0070dd|Hitem:12345::::::::60:::::|h[Chest]|h|r" }
                m.professions = { { name = "Mining", skill = 281 }, { name = "Cooking", skill = 5 } }
            end
            return m
        end
        gm.ns.UI:ShowMember("Bob-Realm")
        local tipped, marker, icons, version = false, false, 0, false
        for _, f in ipairs(gm.frames) do
            local text = f.frameType == "FontString" and f.text
            if type(text) == "string" then
                if text:find("ReadyCheck-NotReady", 1, true) and f:IsShown() then marker = true end
                if text:find("|TInterface\\Icons\\", 1, true) then icons = icons + 1 end
                if text:find("GHOST", 1, true) and text:find("dim", 1, true) then version = true end
            end
            if f.frameType == "Button" and f.link and f.scripts.OnEnter then
                f.scripts.OnEnter(f)
                tipped = true
            end
        end
        assert.is_true(marker)
        assert.is_true(tipped)
        assert.are.equal(2, icons)
        assert.is_false(version)
        assert.are.same({}, gm.errors)
    end)

    it("ties an alt to its main from the drawer's Alt character tick and name box", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        helpers.client({ name = "Bob", rankIndex = 2 }, world)
        world:Advance(30)
        local L = gm.ns.Ledger
        gm.ns.UI:ShowMember("Bob-Realm")
        local officerBar = gm.ns.UI._drawerSection("officer").bar
        if officerBar:IsFolded() then officerBar.scripts.OnClick(officerBar, "LeftButton") end
        world:Advance(1)
        local function find(pred)
            for i = #gm.frames, 1, -1 do
                local f = gm.frames[i]
                if pred(f) then return f end
            end
        end
        local label = find(function(f) return f.frameType == "FontString" and f.text == "Alt character" end)
        assert.is_not_nil(label)
        local check = find(function(f) return f.frameType == "CheckButton" and f.parent == label.parent end)
        assert.is_not_nil(check)
        assert.is_false(check:GetChecked())
        check:SetChecked(true)
        check.scripts.OnClick(check, "LeftButton")
        local box = find(function(f) return f.frameType == "EditBox" and f.scripts.OnTextChanged
            and f.parent == check.parent end)
        assert.is_not_nil(box)
        box:SetText("gm")
        box.scripts.OnTextChanged(box, true)
        local pick = find(function(f) return f.parent == check.parent and type(f:GetText()) == "string"
            and f:GetText():match("^Gm  ")
            and f.scripts.OnClick and f:IsShown() end)
        assert.is_not_nil(pick)
        pick.scripts.OnClick(pick, "LeftButton")
        assert.are.equal("Gm-Realm", L:MainOf("Bob-Realm"))
        check:SetChecked(false)
        check.scripts.OnClick(check, "LeftButton")
        assert.is_nil(L:MainOf("Bob-Realm"))
        assert.are.same({}, gm.errors)
    end)

    it("walks the Guild Master through the guild setup, then their own", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        gm.ns.UI:Toggle("overview")
        world:Advance(1)
        local function press(text)
            for i = #gm.frames, 1, -1 do
                local f = gm.frames[i]
                if f.GetText and f:GetText() == text and f.scripts and f.scripts.OnClick then
                    f.scripts.OnClick(f, "LeftButton")
                    return true
                end
            end
            return false
        end
        for _ = 1, 3 do assert.is_true(press("Next")) end
        assert.is_true(press("Finish"))
        assert.is_not_nil(gm.ns.Ledger:State().guildSetup)
        for _ = 1, 3 do assert.is_true(press("Next")) end
        assert.is_true(press("Finish"))
        assert.are.equal("done", gm.ns.char.setup)
        assert.are.same({}, gm.errors)
    end)

    it("asks a member's main role and layer swaps in setup, and Later leaves setup to finish", function()
        local world = helpers.world()
        local ann = helpers.client({ name = "Ann", rankIndex = 4, class = "PRIEST", skipUI = false,
            allowMissing = true }, world)
        world:Advance(30)
        ann.ns.Ledger:State().pagesOn.layers = true
        assert.is_false(ann.ns.Layers.Settings().host)
        assert.is_false(ann.ns.Layers.Settings().accept)
        ann.ns.UI:Toggle("overview")
        world:Advance(1)
        local function visible(text)
            for _, f in ipairs(ann.frames) do
                if f.GetText and f:GetText() == text and f:IsVisible() then return f end
            end
        end
        assert.is_not_nil(visible("Main role"))
        assert.is_not_nil(visible("Help guildmates swap layers"))
        local later = visible("Later")
        assert.is_not_nil(later)
        later.scripts.OnClick(later, "LeftButton")
        assert.is_true(ann.ns.UI.SetupSkipped())
        assert.are.same({}, ann.errors)
    end)

    it("turns layer hosting off once for copies saved before setup asked", function()
        local c = helpers.client({ login = false }):Load()
        c.ns.char = { layers = { host = true, accept = true, leave = true, combat = true } }
        local cfg = c.ns.Layers.Settings()
        assert.is_false(cfg.host)
        assert.is_false(cfg.accept)
        assert.is_true(cfg.leave)
        cfg.host = true
        assert.is_true(c.ns.Layers.Settings().host)
    end)

    it("leaves unreleased Discord rows and Privacy out of Settings", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        gm.ns.char.setup = "done"
        gm.ns.UI:Toggle("settings")
        world:Advance(1)
        local seen = {}
        for _, key in ipairs({ "profile", "general", "guild", "privacy", "changelog" }) do
            gm.ns.UI:ShowSettings(key)
            for _, f in ipairs(gm.frames) do
                local text = f.GetText and f:GetText()
                if type(text) == "string" and f:IsVisible() then seen[text] = (seen[text] or "") .. key end
            end
        end
        for _, gone in ipairs({ "Privacy", "Discord user id", "Link", "Companion", "Night posts", "Report links",
            "Discord message", "Setup again" }) do
            assert.is_nil(seen[gone], gone)
        end
        assert.is_not_nil(seen["Share location"])
        assert.is_not_nil(seen["Player setup"])
        assert.is_not_nil(seen["Guild-wide"])
        assert.are.same({}, gm.errors)
    end)

    it("shows a member their own setup only, never a note about the Guild Master's", function()
        local world = helpers.world()
        local ann = helpers.client({ name = "Ann", rankIndex = 4, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        ann.ns.UI:Toggle("overview")
        world:Advance(1)
        local guildNote, next, discord = false, false, false
        for _, f in ipairs(ann.frames) do
            local text = f.GetText and f:GetText()
            if type(text) == "string" and f:IsVisible() then
                if text:find("Guild Master sets", 1, true) then guildNote = true end
                if text == "Next" then next = true end
                if text:find("Discord name", 1, true) then discord = true end
            end
        end
        assert.is_false(guildNote)
        assert.is_false(discord)
        assert.is_true(next)
        assert.are.same({}, ann.errors)
    end)

    it("pops the deathroll out to its own window and closes the Guild Hub", function()
        local world = helpers.world()
        local ann = helpers.client({ name = "Ann", rankIndex = 4, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        ann.ns.char.setup = "done"
        ann.ns.UI:Toggle("games")
        world:Advance(1)
        local pop
        for _, f in ipairs(ann.frames) do
            if f.GetText and f:GetText() == "Pop out" and f.scripts and f.scripts.OnClick then pop = pop or f end
        end
        pop.scripts.OnClick(pop, "LeftButton")
        local hub, dr
        for _, f in ipairs(ann.frames) do
            if f.name == "GHOSTMainFrame" then hub = f end
            if f.name == "GHOSTDeathrollFrame" then dr = f end
        end
        assert.is_false(hub:IsShown())
        assert.is_true(dr:IsShown())
        assert.are.same({}, ann.errors)
    end)

    it("offers no guild rank menu: promote and demote are the game's own, blocked to addons", function()
        local world = helpers.world()
        local off = helpers.client({ name = "Off", rankIndex = 1, officer = true, skipUI = false,
            allowMissing = true }, world)
        local ann = helpers.client({ name = "Ann", rankIndex = 4 }, world)
        world:Advance(30)
        local row = off.env.CreateFrame("Button")
        row.member = off.ns.Roster:Get(ann:FullName())
        off.ns.UI._memberMenu(row)
        for _, item in ipairs(off.lastMenu) do assert.are_not.equal("Rank", item.text) end
        assert.is_nil(off.ns.GuildPromote)
    end)

    it("removes a member from the guild through a secure /gremove click", function()
        local world = helpers.world()
        local off = helpers.client({ name = "Off", rankIndex = 1, officer = true, skipUI = false,
            allowMissing = true }, world)
        local ann = helpers.client({ name = "Ann", rankIndex = 4 }, world)
        world:Advance(30)
        off.ns.char.setup = "done"
        off.ns.UI:ShowMember(ann:FullName())
        world:Advance(1)
        local ctl = off.ns.UI._officerControls()
        ctl.remove.scripts.OnClick(ctl.remove, "LeftButton")
        local yes
        for _, f in ipairs(off.frames) do
            if f.frameType == "Button" and f.GetText and f:GetText() == "Remove" and f:IsVisible() then yes = f end
        end
        yes.scripts.OnEnter(yes)
        local secure
        for _, f in ipairs(off.frames) do
            if f.template == "SecureActionButtonTemplate" then secure = f end
        end
        assert.are.equal("/gremove Ann-Realm", secure:GetAttribute("macrotext"))
        off:ClickSecure(secure)
        assert.are.same({ "Ann-Realm" }, off.guildRemovals)
        assert.is_false(off.env.GHOSTDialog:IsShown())
        assert.are.same({}, off.errors)
    end)

    it("changes a member's guild rank from the drawer with one secure click on Set rank", function()
        local world = helpers.world()
        local off = helpers.client({ name = "Off", rankIndex = 1, officer = true, skipUI = false,
            allowMissing = true }, world)
        world:Guild(off.guild).ranks = { "Guild Master", "Officer", "Veteran", "Member", "Initiate" }
        local ann = helpers.client({ name = "Ann", rankIndex = 4 }, world)
        world:Advance(30)
        off.ns.char.setup = "done"
        off.ns.UI:ShowMember(ann:FullName())
        local officerBar = off.ns.UI._drawerSection("officer").bar
        if officerBar:IsFolded() then officerBar.scripts.OnClick(officerBar, "LeftButton") end
        world:Advance(1)
        local ctl = off.ns.UI._officerControls()
        assert.is_true(ctl.rankDrop:IsShown())
        local names = {}
        for i, c in ipairs(ctl.rankList) do names[i] = c[2] end
        assert.are.same({ "Veteran", "Member", "Initiate" }, names)
        assert.is_false(ctl.rankSet:IsEnabled())
        ctl.rankDrop.scripts.OnClick(ctl.rankDrop)
        for _, f in ipairs(off.frames) do
            local text = f.GetText and f:GetText()
            if text == "Veteran" and f:IsVisible() and f:GetParent().index then
                f:GetParent().scripts.OnClick(f:GetParent())
                break
            end
        end
        assert.is_true(ctl.rankSet:IsEnabled())
        ctl.rankSet.scripts.OnEnter(ctl.rankSet)
        local secure
        for _, f in ipairs(off.frames) do
            if f.template == "SecureActionButtonTemplate" then secure = f end
        end
        assert.is_true(secure:IsShown())
        assert.are.equal("macro", secure:GetAttribute("type"))
        assert.are.equal("/gpromote Ann-Realm\n/gpromote Ann-Realm", secure:GetAttribute("macrotext"))
        off:ClickSecure(secure)
        local UI = off.ns.UI
        assert.is_true(UI._rankLineHidden("Off Realm has promoted Ann to Member."))
        assert.is_false(UI._rankLineHidden("Off Realm has promoted Ann to Veteran."))
        assert.is_false(UI._rankLineHidden("Off Realm has promoted Bob to Member."))
        assert.is_false(UI._rankLineHidden("Some other line."))
        assert.is_false(secure:IsShown())
        assert.is_false(ctl.rankSet:IsEnabled())
        world:Advance(2)
        local row
        for _, m in ipairs(world:Guild(off.guild).members) do if m.name == ann:FullName() then row = m end end
        assert.are.equal(2, row.rankIndex)
        assert.are.equal("Veteran", off.ns.Roster:Get(ann:FullName()).rank)
        ctl.rankDrop.scripts.OnClick(ctl.rankDrop)
        for _, f in ipairs(off.frames) do
            local text = f.GetText and f:GetText()
            if text == "Member" and f:IsVisible() and f:GetParent().index then
                f:GetParent().scripts.OnClick(f:GetParent())
                break
            end
        end
        ctl.rankSet.scripts.OnEnter(ctl.rankSet)
        assert.is_true(secure:IsShown())
        off:StartEncounter()
        assert.is_false(secure:IsShown())
        assert.is_false(ctl.rankSet:IsEnabled())
        off:EndEncounter(true)
        assert.is_true(ctl.rankSet:IsEnabled())
        assert.are.same({}, off.errors)
    end)

    it("opens the drawer's Rank line from Change rank in an officer's right-click menu, unfolding it", function()
        local world = helpers.world()
        local off = helpers.client({ name = "Off", rankIndex = 1, officer = true, skipUI = false,
            allowMissing = true }, world)
        world:Guild(off.guild).ranks = { "Guild Master", "Officer", "Veteran", "Member", "Initiate" }
        local ann = helpers.client({ name = "Ann", rankIndex = 4 }, world)
        world:Advance(30)
        off.ns.char.setup = "done"
        off.ns.char.folds = { ["roster.drawer.officer"] = true }
        off.ns.UI:Toggle("roster")
        world:Advance(1)
        local row = off.env.CreateFrame("Button")
        row.member = off.ns.Roster:Get(ann:FullName())
        off.ns.UI._memberMenu(row)
        local change
        for _, item in ipairs(off.lastMenu) do
            if item.text == "Change rank…" then change = item end
        end
        assert.is_not_nil(change)
        change.args[1]()
        world:Advance(1)
        local ctl = off.ns.UI._officerControls()
        assert.is_nil(off.ns.char.folds["roster.drawer.officer"])
        assert.is_true(ctl.box:IsShown())
        assert.is_true(ctl.rankDrop:IsShown())
        assert.are.same({}, off.errors)
    end)

    it("offers no rank line for a member at or above the officer's own rank", function()
        local world = helpers.world()
        local off = helpers.client({ name = "Off", rankIndex = 1, officer = true, skipUI = false,
            allowMissing = true }, world)
        local gm = helpers.client({ name = "Gm", rankIndex = 0 }, world)
        world:Advance(30)
        off.ns.char.setup = "done"
        off.ns.UI:ShowMember(gm:FullName())
        local officerBar = off.ns.UI._drawerSection("officer").bar
        if officerBar:IsFolded() then officerBar.scripts.OnClick(officerBar, "LeftButton") end
        world:Advance(1)
        assert.is_nil(off.ns.UI._officerControls().rankList)
        assert.is_false(off.ns.UI._officerControls().rankDrop:IsShown())
        assert.are.same({}, off.errors)
    end)

    it("adds an officer's GHOST choices to the game's own player menu on one right-click", function()
        local world = helpers.world()
        local off = helpers.client({ name = "Off", rankIndex = 1, officer = true, skipUI = false,
            allowMissing = true }, world)
        local ann = helpers.client({ name = "Ann", rankIndex = 4 }, world)
        world:Advance(30)
        off.ns.char.setup = "done"
        off.ns.UI:Toggle("roster")
        world:Advance(1)
        local row = off.env.CreateFrame("Button")
        row.member = off.ns.Roster:Get(ann:FullName())
        row.scripts = { OnClick = function(self) off.ns.UI._memberMenu(self) end }
        row.scripts.OnClick(row, "RightButton")
        local function texts(list)
            local out = {}
            for _, item in ipairs(list) do out[#out + 1] = item.text end
            return table.concat(out, ",")
        end
        assert.is_truthy(texts(off.lastMenu):find("Whisper", 1, true))
        local modifiers, opened = {}, 0
        off.env.Menu = { ModifyMenu = function(tag, fn) modifiers[tag] = fn end }
        local seen = {}
        local root = {
            CreateDivider = function() end,
            CreateTitle = function(_, t) seen[#seen + 1] = t end,
            CreateButton = function(_, t) seen[#seen + 1] = t return { CreateRadio = function() end } end,
        }
        off.env.UnitPopup_OpenMenu = function(which)
            opened = opened + 1
            modifiers["MENU_UNIT_" .. which](nil, root)
        end
        off.lastMenu = nil
        row.scripts.OnClick(row, "RightButton")
        assert.are.equal(1, opened)
        assert.is_nil(off.lastMenu)
        assert.is_truthy(table.concat(seen, ","):find("GHOST,Set as alt of", 1, true))
        assert.are.same({}, off.errors)
    end)

    it("applies the look choices and sends the Discord name with the report", function()
        local world = helpers.world()
        local ann = helpers.client({ name = "Ann", rankIndex = 4, skipUI = false, allowMissing = true }, world)
        local gm = helpers.client({ name = "Gm", rankIndex = 0 }, world)
        world:Advance(30)
        ann.ns.char.setup = "done"
        ann.ns.UI:Toggle("overview")
        ann.ns.char.look = { theme = "midnight", border = "gold", tex = "rock", cb = true, size = 115, fx = "outline",
            anim = false }
        ann.ns.UI:ApplyLook()
        assert.is_true(ann.ns.UI.Good():find("56b4e9") ~= nil)
        assert.is_false(ann.ns.UI.Animate())
        ann.ns.db.discord = "ann#1"
        ann.ns.Self:Send()
        world:Advance(5)
        assert.are.equal("ann#1", gm.ns.Roster:Get("Ann-Realm").discord)
        ann.ns.UI:LoginSummary()
        assert.are.same({}, ann.errors)
    end)

    it("opens the Calendar on all teams with weeks from Monday when the player picked both", function()
        local world = helpers.world()
        local c = helpers.client({ name = "Ann", rankIndex = 4, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        c.ns.char.setup = "done"
        c.ns.char.calAll, c.ns.char.weekMon = true, true
        c.ns.UI:Toggle("calendar")
        world:Advance(1)
        assert.are.same({}, c.errors)
    end)

    local function calendarHeads(c)
        local at = {}
        for _, f in ipairs(c.frames) do
            if f.col and f.GetText and f:IsShown() then at[f.col] = f:GetText() end
        end
        return table.concat(at, " ")
    end

    it("starts Calendar weeks on Tuesday, keeps an earlier Monday pick and takes any day", function()
        local world = helpers.world()
        local c = helpers.client({ name = "Ann", rankIndex = 4, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        c.ns.char.setup = "done"
        local UI = c.ns.UI
        UI:Toggle("calendar")
        assert.are.equal("Tue Wed Thu Fri Sat Sun Mon", calendarHeads(c))
        for weekday = 1, 7 do
            c.ns.char.weekStart = weekday
            for column = 1, 7 do assert.are.equal(column - 1, UI.WeekColumn(UI.WeekdayAt(column))) end
            assert.are.equal(weekday, UI.WeekdayAt(1))
        end
        c.ns.char.weekStart, c.ns.char.weekMon = nil, true
        UI:ShowPage("overview")
        UI:ShowPage("calendar")
        assert.are.equal("Mon Tue Wed Thu Fri Sat Sun", calendarHeads(c))
        assert.are.same({}, c.errors)
    end)

    it("syncs the look with EllesmereUI and gives the own look back when turned off", function()
        local accent
        local eui = {
            GetFontPath = function() return "Interface/AddOns/EllesmereUI/eui.ttf" end,
            GetFontOutlineFlag = function() return "OUTLINE" end,
            GetFontUseShadow = function() return true end,
            GetAccentColor = function() return 0.05, 0.82, 0.62 end,
            RegAccent = function(o) accent = o.fn end,
        }
        local world = helpers.world()
        local c = helpers.client({ name = "Ann", rankIndex = 4, skipUI = false, allowMissing = true,
            globals = { EllesmereUI = eui } }, world)
        world:Advance(30)
        c.ns.char.setup = "done"
        c.ns.UI:Toggle("settings")
        local UI = c.ns.UI
        UI.SavedLook().theme = "midnight"
        UI.SavedLook().bg = 60
        assert.is_false(UI.Synced())
        UI.SavedLook().euiSync = true
        UI:WatchEllesmere()
        UI:ApplyLook()
        assert.is_true(UI.Synced())
        local look = UI.Look()
        assert.are.equal("ellesmere", look.theme)
        assert.are.equal(85, look.bg)
        assert.are.equal("both", look.fx)
        assert.are.equal("none", look.tex)
        assert.are.same({ 0.05, 0.82, 0.62 }, UI.Palette().gold)
        assert.is_function(accent)
        accent()
        UI:ShowSettings("appearance")
        UI.SavedLook().euiSync = nil
        UI:ApplyLook()
        assert.are.equal("midnight", UI.Look().theme)
        assert.are.equal(60, UI.Look().bg)
        assert.are.same({}, c.errors)
    end)

    it("lets a member off the team request a signup for its night", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0 }, world)
        local c = helpers.client({ name = "Tester", rankIndex = 4, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local G = gm.ns.Ledger
        local today = math.floor(G:Now() / G.DAY)
        assert.is_true(G:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }))
        assert.is_true(G:Add("team.set", { id = "t1", nights = { { wd = G._weekday(today + 2), start = 1200,
            len = 180 } } }))
        world:Advance(30)
        local L = c.ns.Ledger
        local night
        for _, ev in ipairs(L:Events(today, 7)) do
            if ev.night then night = ev end
        end
        assert.is_not_nil(night)
        c.ns.UI:Toggle("calendar")
        c.ns.UI:OpenEvent(night)
        local pressed
        for i = #c.frames, 1, -1 do
            local f = c.frames[i]
            if f.GetText and f:GetText() == "Request signup" and f.scripts and f.scripts.OnClick and f:IsShown() then
                f.scripts.OnClick(f, "LeftButton")
                pressed = true
                break
            end
        end
        assert.is_true(pressed)
        assert.are.equal("asked", L:Fills(night.id)[c.ns:PlayerKey()].st)
        assert.are.same({}, c.errors)
    end)

    it("lets an officer mark a member a known absence, excused or not, from the night's list", function()
        local world = helpers.world()
        local c = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local L = c.ns.Ledger
        local today = math.floor(L:Now() / L.DAY)
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 20, leader = c.ns:PlayerKey() }))
        assert.is_true(L:Add("team.member", { id = "t1", m = "Bob-Realm", op = "add" }))
        assert.is_true(L:Add("team.set", { id = "t1", nights = { { wd = L._weekday(today + 2), start = 1200,
            len = 180 } } }))
        local night
        for _, ev in ipairs(L:Events(today, 7)) do
            if ev.night then night = ev end
        end
        c.ns.UI:Toggle("calendar")
        c.ns.UI:OpenEvent(night)
        local function click(match)
            for i = #c.frames, 1, -1 do
                local f = c.frames[i]
                local label = f.text and f.text.GetText and f.text:GetText() or (f.GetText and f:GetText())
                if type(label) == "string" and label:find(match, 1, true) and f.scripts and f.scripts.OnClick
                    and f:IsShown() then
                    f.scripts.OnClick(f, "LeftButton")
                    return true
                end
            end
        end
        local function pick(text)
            for _, item in ipairs(c.lastMenu or {}) do
                if item.text == text then
                    item.args[1]()
                    return true
                end
            end
        end
        assert.is_true(click(c.ns.UI.MemberName("Bob-Realm")))
        assert.is_true(pick("Absent, not excused"))
        assert.is_true(click("Post"))
        local ans, a = L:AnswerFor(night, "Bob-Realm")
        assert.are.equal("absent", ans)
        assert.are.equal(c.ns:PlayerKey(), a.by)
        assert.is_false(L:State().reviews[night.id]["Bob-Realm"].ok)
        c.ns.UI:OpenEvent(night)
        assert.is_true(click(c.ns.UI.MemberName("Bob-Realm")))
        assert.is_true(pick("Mark excused"))
        assert.is_true(L:State().reviews[night.id]["Bob-Realm"].ok)
        assert.are.same({}, c.errors)
    end)

    it("gives drawers a parchment background by default and follows the Drawers setting", function()
        local c = helpers.client({ name = "Tester", rankIndex = 0, skipUI = false, allowMissing = true })
        c.ns.UI:Toggle("roster")
        local grains = {}
        for _, f in ipairs(c.frames) do
            if f.parent and f.parent.grain == f and f.parent.bg then grains[#grains + 1] = f end
        end
        assert.is_true(#grains > 0)
        for _, g in ipairs(grains) do
            assert.is_truthy(tostring(g.texture or (g.GetTexture and g:GetTexture())):find("Parchment", 1, true))
            assert.is_true(g:IsShown())
        end
        c.ns.char.look = c.ns.char.look or {}
        c.ns.char.look.drawer = "flat"
        c.ns.UI:ApplyLook()
        for _, g in ipairs(grains) do assert.is_false(g:IsShown()) end
        assert.are.same({}, c.errors)
    end)

    it("puts the fine grain behind Bank, Calendar and Teams and leaves other pages and picks alone", function()
        local c = helpers.client({ name = "Tester", rankIndex = 0, skipUI = false, allowMissing = true })
        local UI = c.ns.UI
        local shown
        local function uses(name)
            return (tostring(shown.texture or (shown.GetTexture and shown:GetTexture())):find(name, 1, true)) ~= nil
        end
        UI:Toggle("overview")
        shown = UI.frame.grainAll
        assert.is_true(uses("Parchment"))
        for _, key in ipairs({ "bank", "calendar", "teams" }) do
            UI:ShowPage(key)
            assert.is_true(uses("Grain"))
        end
        UI:ShowPage("overview")
        assert.is_true(uses("Parchment"))
        c.ns.char.look = { tex = "slate" }
        UI:ShowPage("bank")
        assert.is_true(uses("Slate"))
        assert.are.same({}, c.errors)
    end)

    it("keeps upcoming days bright in the next month and dims only past days", function()
        local world = helpers.world()
        local c = helpers.client({ name = "Tester", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local L, UI, page = c.ns.Ledger, c.ns.UI
        UI:Toggle("calendar")
        for _, def in ipairs(UI:GetPages()) do
            if def.key == "calendar" then page = def.page end
        end
        local alphas = {}
        for _, cell in ipairs(page.cells) do cell.SetAlpha = function(self, a) alphas[self] = a end end
        UI:ShowPage("overview")
        UI:ShowPage("calendar")
        local today = L:GuildDay(L:Now())
        local past, coming = 0, 0
        for _, cell in ipairs(page.cells) do
            if cell.days < today then
                past = past + 1
                assert.is_true(alphas[cell] < 1)
            else
                coming = coming + 1
                assert.are.equal(1, alphas[cell])
            end
        end
        assert.is_true(past > 0 and coming > 0)
        assert.are.same({}, c.errors)
    end)

    it("names a calendar line once when the team and the raid share a name", function()
        local world = helpers.world()
        local c = helpers.client({ name = "Tester", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local L, title = c.ns.Ledger, c.ns.UI._eventLineTitle
        c.ns.UI:Toggle("calendar")
        for id, name in pairs({ h = "Hyjal", o = "Onyxia", b = "Barrows-1", c = "Core" }) do
            assert.is_true(L:Add("team.create", { id = id, name = name, size = 20, leader = c.ns:PlayerKey() }))
        end
        local function night(raid, team) return { title({ night = true, raid = raid, team = team }) } end
        assert.are.same({ "Hyjal" }, night("Hyjal Summit", "h"))
        assert.are.same({ "Onyxia" }, night("Onyxia's Lair", "o"))
        assert.are.same({ "Barrows-1" }, night("Barrow Deeps", "b"))
        assert.are.same({ "Core" }, night(nil, "c"))
        assert.are.same({ "Hyjal", "Core" }, night("Hyjal Summit", "c"))
        assert.are.same({ "Hyjal Summit" }, { title({ name = "Hyjal Summit", team = "h" }) })
        assert.are.same({ "Reset" }, { title({ game = "reset", name = "Reset" }) })
    end)

    it("hides every event control when the side panel goes back to the day", function()
        local world = helpers.world()
        local c = helpers.client({ name = "Tester", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local L = c.ns.Ledger
        local today = math.floor(L:Now() / L.DAY)
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 20, leader = c.ns:PlayerKey() }))
        assert.is_true(L:Add("team.set", { id = "t1", nights = { { wd = L._weekday(today + 2), start = 1200,
            len = 180 } } }))
        assert.is_true(L:Add("loot.rule", { team = "t1", rule = "sr" }))
        local night
        for _, ev in ipairs(L:Events(today, 7)) do
            if ev.night then night = ev end
        end
        c.ns.UI:Toggle("calendar")
        c.ns.UI:OpenEvent(night)
        local function shown(prefix)
            for _, f in ipairs(c.frames) do
                local text = f.frameType == "Button" and f.GetText and f:GetText()
                if type(text) == "string" and text:sub(1, #prefix) == prefix and f:IsShown() then return f end
            end
        end
        assert.is_not_nil(shown("Reserve "))
        local back = shown("Back")
        back.scripts.OnClick(back, "LeftButton")
        for _, label in ipairs({ "Reserve", "Confirm attendance", "Edit attendance", "Start event", "Invite Going",
            "Invite all", "Cancel event", "Delete", "Edit", "Going", "Late", "Absent", "Back" }) do
            assert.is_nil(shown(label), label .. " still shown on the day")
        end
        assert.are.same({}, c.errors)
    end)

    it("sets Delete event apart and asks again before deleting a night from every week", function()
        local world = helpers.world()
        local c = helpers.client({ name = "Tester", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local L, UI = c.ns.Ledger, c.ns.UI
        local today = L:GuildDay(L:Now())
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 20, leader = c.ns:PlayerKey() }))
        assert.is_true(L:Add("team.set", { id = "t1", nights = { { wd = L._weekday(today + 2), start = 1200,
            len = 180, raid = "Hyjal Summit" } } }))
        local night
        for _, ev in ipairs(L:Events(today, 7)) do
            if ev.night then night = ev end
        end
        UI:Toggle("calendar")
        UI:OpenEvent(night)
        local function shown(label)
            for i = #c.frames, 1, -1 do
                local f = c.frames[i]
                if f.frameType == "Button" and f.GetText and f:GetText() == label and f:IsShown() then return f end
            end
        end
        local function click(label)
            local b = assert(shown(label), label)
            b.scripts.OnClick(b, "LeftButton")
        end
        assert.are.equal("secondary", shown("Edit").kind)
        assert.are.equal("primary", shown("Cancel event").kind)
        assert.are.equal("danger", shown("Delete event").kind)
        click("Delete event")
        assert.are.equal("danger", shown("Delete this night").kind)
        click("Every week")
        assert.are.equal(1, #L:State().teams.t1.nights)
        click("Delete every week")
        assert.are.equal(0, #L:State().teams.t1.nights)
        assert.are.same({}, c.errors)
    end)

    it("cancels a night after a confirmation and keeps it on the calendar", function()
        local world = helpers.world()
        local c = helpers.client({ name = "Tester", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local L, UI = c.ns.Ledger, c.ns.UI
        assert.is_true(L:Add("event.create", { id = "e1", name = "Alt run", at = L:Now() + 86400, len = 60 }))
        local function event()
            for _, ev in ipairs(L:GuildEvents(L:GuildDay(L:Now()), 4)) do
                if ev.id == "e1" then return ev end
            end
        end
        UI:Toggle("calendar")
        UI:OpenEvent(event())
        local function click(label)
            for i = #c.frames, 1, -1 do
                local f = c.frames[i]
                if f.frameType == "Button" and f.GetText and f:GetText() == label and f:IsShown() then
                    return f.scripts.OnClick(f, "LeftButton")
                end
            end
            error(label)
        end
        click("Cancel event")
        assert.is_falsy(event().cancelled)
        click("Cancel event")
        assert.is_truthy(event().cancelled)
        assert.are.same({}, c.errors)
    end)

    it("records attendance for a past night that was never started, from its loot", function()
        local world = helpers.world()
        local c = helpers.client({ name = "Tester", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local L = c.ns.Ledger
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 20, leader = c.ns:PlayerKey() }))
        assert.is_true(L:Add("team.member", { id = "t1", m = "Ann-Realm", op = "add" }))
        assert.is_true(L:Add("team.member", { id = "t1", m = "Bob-Realm", op = "add" }))
        assert.is_true(L:Add("event.create", { id = "e1", name = "Raid", at = L:Now() + 600, len = 60,
            team = "t1" }))
        world:Advance(1200)
        assert.is_true(L:Add("loot.add", { id = "l1", item = 1, to = "Ann-Realm", rolls = "Pug-Other,ms,5,0" }))
        world:Advance(3600)
        local ev
        for _, e in ipairs(L:Events(math.floor(L:Now() / L.DAY) - 1, 2)) do
            if e.id == "e1" then ev = e end
        end
        c.ns.UI:Toggle("calendar")
        c.ns.UI:OpenEvent(ev)
        local function shown(label)
            for _, f in ipairs(c.frames) do
                if f.frameType == "Button" and f.GetText and f:GetText() == label and f:IsShown() then return f end
            end
        end
        assert.is_nil(shown("Cancel event"))
        local record = shown("Record attendance")
        assert.is_not_nil(record)
        record.scripts.OnClick(record, "LeftButton")
        assert.is_true(L:Run("e1").late)
        local marks = L:Marks("e1")
        assert.are.equal("present", marks["Ann-Realm"].mark)
        assert.are.equal("present", marks["Pug-Other"].mark)
        assert.are.equal("absent", marks["Bob-Realm"].mark)
        assert.is_not_nil(L:State().pugs["Pug-Other"].runs.e1)
        assert.is_nil(L:State().pugs["Tester-Realm"])
        assert.is_nil(shown("Record attendance"))
        assert.is_not_nil(shown("Done"))
        assert.are.same({}, c.errors)
    end)

    it("adds guild members and pugs to a past night's attendance and marks them", function()
        local world = helpers.world()
        local c = helpers.client({ name = "Tester", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local L = c.ns.Ledger
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 20, leader = c.ns:PlayerKey() }))
        assert.is_true(L:Add("team.member", { id = "t1", m = "Ann-Realm", op = "add" }))
        assert.is_true(L:Add("event.create", { id = "e1", name = "Raid", at = L:Now() + 600, len = 60,
            team = "t1" }))
        world:Advance(5400)
        local ev
        for _, e in ipairs(L:Events(math.floor(L:Now() / L.DAY) - 1, 2)) do
            if e.id == "e1" then ev = e end
        end
        c.ns.UI:Toggle("calendar")
        c.ns.UI:OpenEvent(ev)
        local function button(label)
            for _, f in ipairs(c.frames) do
                if f.frameType == "Button" and f.GetText and f:GetText() == label and f:IsShown() then return f end
            end
        end
        local record = button("Record attendance")
        record.scripts.OnClick(record, "LeftButton")
        local function line(label)
            for _, f in ipairs(c.frames) do
                local text = type(f.text) == "table" and f.text.GetText and helpers.plain(f.text:GetText())
                if type(text) == "string" and (text == label or text:sub(-#label - 1) == " " .. label) and f:IsShown()
                    and f.scripts.OnClick then
                    return f
                end
            end
        end
        local function choose(label)
            for _, item in ipairs(c.lastMenu) do
                if item.text == label then return item.args[#item.args]() end
            end
            error("no menu item " .. label)
        end
        local picked
        c.ns.UI.PickMembers = function(_, o) picked = o end
        local function addLine()
            for _, f in ipairs(c.frames) do
                if type(f.right) == "table" and f.right.GetText and f.right:GetText() == "+ Add attendees"
                    and f:IsShown() and f.scripts.OnClick then
                    return f
                end
            end
        end
        local add = addLine()
        add.scripts.OnClick(add, "LeftButton")
        choose("Guild members")
        assert.is_true(picked.exclude({ key = "Ann-Realm" }))
        assert.is_false(picked.exclude({ key = "Cid-Realm" }))
        assert.is_nil(picked.onPick({ "Cid-Realm" }))
        assert.are.equal("present", L:Marks("e1")["Cid-Realm"].mark)
        add = addLine()
        add.scripts.OnClick(add, "LeftButton")
        choose("Pug by name")
        local box
        for i = #c.frames, 1, -1 do
            local f = c.frames[i]
            if f.frameType == "EditBox" and f.scripts.OnEnterPressed and f:IsShown() then
                box = f
                break
            end
        end
        box:SetText("Wanderer-Other")
        box.scripts.OnEnterPressed(box)
        assert.are.equal("present", L:Marks("e1")["Wanderer-Other"].mark)
        assert.is_not_nil(L:State().pugs["Wanderer-Other"].runs.e1)
        c.ns.UI:OpenEvent(ev)
        local cid = line(c.ns.UI.MemberName("Cid-Realm"))
        cid.scripts.OnClick(cid, "LeftButton")
        choose("Absent, excused")
        assert.are.same({ mark = "absent", excused = true }, L:Marks("e1")["Cid-Realm"])
        c.ns.UI:OpenEvent(ev)
        cid = line(c.ns.UI.MemberName("Cid-Realm"))
        cid.scripts.OnClick(cid, "LeftButton")
        choose("Absent, not excused")
        assert.are.same({ mark = "absent" }, L:Marks("e1")["Cid-Realm"])
        choose("Remove from this night")
        assert.is_nil(L:Marks("e1")["Cid-Realm"])
        assert.is_nil(picked.onPick({ "Cid-Realm" }))
        assert.are.equal("present", L:Marks("e1")["Cid-Realm"].mark)
        assert.are.same({}, c.errors)
    end)

    it("leaves benched team members out of an event's composition", function()
        local world = helpers.world()
        local c = helpers.client({ name = "Tester", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local L = c.ns.Ledger
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 20, leader = c.ns:PlayerKey() }))
        assert.is_true(L:Add("team.member", { id = "t1", m = "Ann-Realm", op = "add" }))
        assert.is_true(L:Add("team.member", { id = "t1", m = "Ben-Realm", op = "add", status = "bench" }))
        assert.is_true(L:Add("event.create", { id = "e1", name = "Raid", at = L:Now() + 2 * L.DAY, len = 120,
            team = "t1" }))
        assert.is_true(L:Add("answer", { ev = "e1", m = "Ben-Realm", ans = "going" }))
        local ev
        for _, e in ipairs(L:Events(math.floor(L:Now() / L.DAY), 4)) do
            if e.id == "e1" then ev = e end
        end
        c.ns.UI:Toggle("calendar")
        c.ns.UI:OpenEvent(ev)
        local function composition()
            for _, f in ipairs(c.frames) do
                local label = type(f.text) == "table" and f.text.GetText and f.text:GetText()
                if label == "Composition" and f:IsShown() then return f.count:GetText() end
            end
        end
        local field
        for _, f in ipairs(c.frames) do
            local label = type(f.text) == "table" and f.text.GetText and f.text:GetText()
            if label == "Tracked" and f:IsShown() then field = f end
        end
        assert.is_not_nil(field)
        local members = 0
        for _ in pairs(L:State().teams.t1.members) do members = members + 1 end
        assert.are.equal((members - 1) .. " of 20", composition())
        assert.are.same({}, c.errors)
    end)

    it("shows composition and needed roles to a member who does not run the team", function()
        local world = helpers.world()
        local boss = helpers.client({ name = "Boss", rankIndex = 0 }, world)
        local c = helpers.client({ name = "Raider", rankIndex = 5, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local B, L, UI = boss.ns.Ledger, c.ns.Ledger, c.ns.UI
        local at = B:Now() + 2 * B.DAY
        assert.is_true(B:Add("team.create", { id = "t1", name = "Core", size = 20, leader = boss.ns:PlayerKey() }))
        assert.is_true(B:Add("team.set", { id = "t1", tanks = 2, healers = 1 }))
        assert.is_true(B:Add("event.create", { id = "e1", name = "Raid", at = at, len = 120, team = "t1" }))
        assert.is_true(B:Add("event.create", { id = "e2", name = "Social", at = at, len = 120, cap = 10 }))
        assert.is_true(B:Add("pug", { op = "sign", ev = "e1", m = "Healbot-Other", class = "PRIEST",
            role = "healer" }))
        world:Advance(60)
        assert.is_not_nil(L:State().events.e1)
        assert.is_false(L:MayRun("e1") or false)
        local function open(id)
            for _, e in ipairs(L:Events(math.floor(L:Now() / L.DAY), 4)) do
                if e.id == id then UI:OpenEvent(e) end
            end
        end
        local function row(label)
            for _, f in ipairs(c.frames) do
                if f.field and f.count and f:IsShown()
                    and (f.text:GetText() == label or (f.field:IsShown() and f.field:GetText() == label)) then
                    return f
                end
            end
        end
        UI:Toggle("calendar")
        open("e1")
        assert.is_truthy(row("Composition").count:GetText():find("of 20", 1, true))
        assert.is_truthy(row("Tanks").text:GetText():find("0 of 2", 1, true))
        assert.is_truthy(row("Tanks").right:GetText():find("2 needed", 1, true))
        assert.are.equal("1 of 1", row("Healers").text:GetText())
        assert.are.equal("", row("Healers").right:GetText())
        open("e2")
        assert.are.equal("0 of 10", row("Composition").count:GetText())
        assert.are.equal("0", row("Tanks").text:GetText())
        assert.are.equal("", row("Tanks").right:GetText())
        assert.are.same({}, c.errors)
    end)

    it("finds known pugs and recent allies by part of a name when signing a pug up", function()
        local world = helpers.world()
        local c = helpers.client({ name = "Tester", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local L, UI = c.ns.Ledger, c.ns.UI
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 20, leader = c.ns:PlayerKey() }))
        assert.is_true(L:Add("event.create", { id = "e0", name = "Old", at = L:Now() + 60, len = 120, team = "t1" }))
        assert.is_true(L:Add("run.start", { ev = "e0" }))
        assert.is_true(L:Add("pug", { op = "seen", ev = "e0", m = "Zed Outsider", class = "WARRIOR" }))
        assert.is_true(L:Add("event.create", { id = "e1", name = "Raid", at = L:Now() + 2 * L.DAY, len = 120,
            team = "t1" }))
        c.env.C_RecentAllies = { GetRecentAllies = function()
            return { { characterData = { fullName = "Ally Friend", classID = 5 } } }
        end }
        c.env.GetClassInfo = function(id) return id == 5 and "Priest" or nil, id == 5 and "PRIEST" or nil, id end
        local ev = L:State().events.e1
        local keys = {}
        for _, p in ipairs(UI._pugChoices(ev, "zed")) do keys[#keys + 1] = p.key end
        assert.are.same({ "Zed Outsider" }, keys)
        local all = UI._pugChoices(ev, "")
        assert.are.equal(2, #all)
        assert.are.equal("1 run", all[1].info)
        assert.are.same({ key = c.ns:NameKey("Ally Friend"), class = "PRIEST", info = "Recent ally" }, all[2])
        assert.is_true(L:Add("pug", { op = "sign", ev = "e1", m = "Zed Outsider", class = "WARRIOR" }))
        assert.are.equal(1, #UI._pugChoices(ev, ""))
        assert.are.same({}, c.errors)
    end)

    it("signs a pug up for an upcoming night with class, spec and role, and invites them with the team", function()
        local world = helpers.world()
        local c = helpers.client({ name = "Tester", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local L = c.ns.Ledger
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 20, leader = c.ns:PlayerKey() }))
        assert.is_true(L:Add("event.create", { id = "e1", name = "Raid", at = L:Now() + 2 * L.DAY, len = 120,
            team = "t1" }))
        local ev
        for _, e in ipairs(L:Events(math.floor(L:Now() / L.DAY), 4)) do
            if e.id == "e1" then ev = e end
        end
        c.ns.UI:Toggle("calendar")
        c.ns.UI:OpenEvent(ev)
        local function lineWithRight(label)
            for _, f in ipairs(c.frames) do
                if type(f.right) == "table" and f.right.GetText and f.right:GetText() == label
                    and f:IsShown() and f.scripts.OnClick then
                    return f
                end
            end
        end
        local sign = lineWithRight("+ Sign up a pug")
        sign.scripts.OnClick(sign, "LeftButton")
        local find
        for i = #c.frames, 1, -1 do
            local f = c.frames[i]
            if f.frameType == "EditBox" and f.scripts.OnEnterPressed and f:IsShown() then
                find = f
                break
            end
        end
        find:SetText("Wanderer-Other")
        find.scripts.OnEnterPressed(find)
        local box, drops = nil, {}
        for i = #c.frames, 1, -1 do
            local f = c.frames[i]
            if not box and f.frameType == "EditBox" and f.scripts.OnEnterPressed and f:IsShown() then box = f end
            if f.onPick and f.choices and #drops < 3 then table.insert(drops, 1, f) end
        end
        assert.are.equal("Wanderer-Other", box:GetText())
        box.scripts.OnEnterPressed(box)
        assert.is_nil(L:State().pugs["Wanderer-Other"])
        drops[1].onPick("PRIEST")
        drops[2].onPick("Holy")
        assert.are.equal("healer", drops[3].value)
        box.scripts.OnEnterPressed(box)
        local p = L:State().pugs["Wanderer-Other"]
        assert.are.equal("PRIEST", p.class)
        assert.are.equal("Holy", p.spec)
        assert.are.equal("healer", p.signs.e1.role)
        assert.are.same({ { key = "Wanderer-Other", class = "PRIEST", spec = "Holy", role = "healer",
            by = c.ns:PlayerKey() } }, L:SignedPugs("e1"))
        local listed = L:Pugs()[1]
        assert.are.equal("e1", listed.signs[1].ev)
        c.ns.UI:OpenEvent(ev)
        assert.is_not_nil(lineWithRight("+ Sign up a pug"))
        local asked = {}
        c.env.C_PartyInfo = { InviteUnit = function(name) asked[#asked + 1] = name end,
            ConvertToRaid = function() end }
        c.env.GetNumGroupMembers = function() return 0 end
        c.ns.Raid:Invite(ev)
        assert.are.same({ "Wanderer" }, asked)
        local name
        for _, f in ipairs(c.frames) do
            local text = type(f.text) == "table" and f.text.GetText and helpers.plain(f.text:GetText())
            local hit = type(text) == "string" and text:sub(-#"Wanderer") == "Wanderer"
            if hit and f:IsShown() and f.scripts.OnClick then
                name = f
            end
        end
        name.scripts.OnClick(name, "LeftButton")
        for _, item in ipairs(c.lastMenu) do
            if item.text == "Remove from this event" then item.args[#item.args]() end
        end
        assert.is_nil(L:State().pugs["Wanderer-Other"])
        assert.are.same({}, c.errors)
    end)

    it("changes one raid night's start and length from the Calendar", function()
        local world = helpers.world()
        local c = helpers.client({ name = "Tester", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local L = c.ns.Ledger
        local today = math.floor(L:Now() / L.DAY)
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 20, leader = c.ns:PlayerKey() }))
        assert.is_true(L:Add("team.set", { id = "t1", nights = { { wd = L._weekday(today + 2), start = 1200,
            len = 180 } } }))
        local night
        for _, ev in ipairs(L:Events(today, 7)) do
            if ev.night then night = ev end
        end
        c.ns.UI:Toggle("calendar")
        c.ns.UI:OpenEvent(night)
        local pressed
        for i = #c.frames, 1, -1 do
            local f = c.frames[i]
            if f.GetText and f:GetText() == "Edit" and f.scripts and f.scripts.OnClick and f:IsShown() then
                f.scripts.OnClick(f, "LeftButton")
                pressed = true
                break
            end
        end
        assert.is_true(pressed)
        local dlg = c.env.GHOSTDialog
        assert.is_true(dlg:GetWidth() >= 280 and dlg:GetWidth() < 420, "dialog width " .. dlg:GetWidth())
        local menus = 0
        for _, f in ipairs(c.frames) do
            if f.frameType == "Button" and f.scripts.OnClick and f.parent and f.parent.hour == f then
                menus = menus + 1
                assert.are.equal("8", f.text and f.text:GetText())
            end
        end
        assert.are.equal(1, menus)
        assert.is_true(L:Add("night.change", { id = night.id, to = night.at + 1800, len = 120 }))
        assert.is_true(L:Add("night.change", { id = night.id, raid = "" }))
        for _, ev in ipairs(L:Events(today, 7)) do
            if ev.id == night.id then
                assert.are.equal(night.at + 1800, ev.at)
                assert.are.equal(120, ev.len)
            end
        end
        assert.are.same({}, c.errors)
    end)

    it("adds a Warcraft Logs link to a night and shows it in a box to copy", function()
        local world = helpers.world()
        local c = helpers.client({ name = "Tester", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local L = c.ns.Ledger
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 20, leader = c.ns:PlayerKey() }))
        assert.is_true(L:Add("event.create", { id = "e1", name = "Raid", at = L:Now() + 600, len = 60,
            team = "t1" }))
        local ev
        for _, e in ipairs(L:Events(math.floor(L:Now() / L.DAY), 2)) do
            if e.id == "e1" then ev = e end
        end
        c.ns.UI:Toggle("calendar")
        c.ns.UI:OpenEvent(ev)
        local function logLine(right)
            for _, f in ipairs(c.frames) do
                local text = type(f.text) == "table" and f.text.GetText and f.text:GetText()
                local field = type(f.field) == "table" and f.field.GetText and f.field:GetText()
                if type(text) == "string" and field == "Warcraft Logs" and f:IsShown()
                    and f.right:GetText() == right then
                    return f, field .. ": " .. text
                end
            end
        end
        local function lastBox()
            for i = #c.frames, 1, -1 do
                local f = c.frames[i]
                if f.frameType == "EditBox" and f:IsShown() and f.scripts.OnEnterPressed then return f end
            end
        end
        local line = logLine("Add")
        assert.is_not_nil(line)
        line.scripts.OnClick(line, "LeftButton")
        local box = lastBox()
        box:SetText("example.com/reports/abc")
        box.scripts.OnEnterPressed(box)
        assert.is_nil(L:LogLink("e1"))
        box:SetText("  fresh.warcraftlogs.com/reports/aBc123XyZ#fight=3  ")
        box.scripts.OnEnterPressed(box)
        assert.are.equal("https://fresh.warcraftlogs.com/reports/aBc123XyZ#fight=3", L:LogLink("e1").url)
        c.ns.UI:OpenEvent(ev)
        local text
        line, text = logLine("Copy")
        assert.are.equal("Warcraft Logs: report aBc123XyZ", text)
        line.scripts.OnClick(line, "LeftButton")
        local copy
        for _, item in ipairs(c.lastMenu) do
            if item.text == "Copy link" then copy = item end
        end
        copy.args[#copy.args]()
        assert.are.equal("https://fresh.warcraftlogs.com/reports/aBc123XyZ#fight=3", lastBox():GetText())
        assert.are.same({}, c.errors)
    end)

    it("opens the loot rules and reads the rule back in plain words", function()
        local c = helpers.client({ name = "Tester", rankIndex = 0, skipUI = false, allowMissing = true })
        c.ns.UI:Toggle("loot")
        local opened
        for i = #c.frames, 1, -1 do
            local f = c.frames[i]
            if f.GetText and f:GetText() == "Loot rule" and f.scripts and f.scripts.OnClick then
                f.scripts.OnClick(f, "LeftButton")
                opened = true
                break
            end
        end
        assert.is_true(opened)
        assert.is_true(c.env.GHOSTDialog:GetHeight() > 100)
        assert.are.same({}, c.errors)
    end)

    it("opens Recommend Invite and grows it for the professions", function()
        local c = helpers.client({ name = "Tester", skipUI = false, allowMissing = true })
        c.ns.UI:Toggle("overview")
        c.ns.UI:RecommendDialog()
        local dlg = c.env.GHOSTDialog
        local short = dlg:GetHeight()
        for i = #c.frames, 1, -1 do
            local f = c.frames[i]
            if f.frameType == "CheckButton" and f.scripts and f.scripts.OnClick then
                f:SetChecked(true)
                f.scripts.OnClick(f, "LeftButton")
                break
            end
        end
        assert.is_true(dlg:GetHeight() > short)
        assert.are.same({}, c.errors)
    end)

    it("lets a player in no guild list themselves and see guilds recruiting", function()
        local world = helpers.world()
        local solo = helpers.client({ name = "Solo", noGuild = true, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        solo.ns.db.guildsSeen = { Hostiles = { at = solo.ns.Ledger:Now(), from = "Off-Realm",
            d = { open = true, nights = "Tue, Thu 8pm" } } }
        solo.ns.UI:Toggle("overview")
        world:Advance(1)
        solo.ns.UI:ListingDialog()
        for i = #solo.frames, 1, -1 do
            local f = solo.frames[i]
            if f.GetText and f:GetText() == "Save" and f.scripts and f.scripts.OnClick then
                f.scripts.OnClick(f, "LeftButton")
                break
            end
        end
        world:Advance(5)
        assert.are.same({}, solo.errors)
    end)

    it("filters the changelog by type and category", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        gm.ns.char.setup = "done"
        gm.ns.UI:Toggle("settings")
        world:Advance(1)
        gm.ns.UI:ShowSettings("changelog")
        local function visible()
            local seen = {}
            for _, f in ipairs(gm.frames) do
                local text = f.GetText and f:GetText()
                if type(text) == "string" and f:IsVisible() then seen[text] = f end
            end
            return seen
        end
        local function pick(label, choice)
            local drop = visible()[label]:GetParent()
            drop.scripts.OnClick(drop)
            for _, f in ipairs(gm.frames) do
                local text = f.GetText and f:GetText()
                if text == choice and f:IsVisible() and f:GetParent().index then
                    f:GetParent().scripts.OnClick(f:GetParent())
                    break
                end
            end
        end
        local seen = visible()
        assert.is_not_nil(seen["Zone column on the Roster"])
        assert.is_not_nil(seen["Calendar side panel leftovers"])
        pick("All categories", "Calendar")
        seen = visible()
        assert.is_nil(seen["Zone column on the Roster"])
        assert.is_not_nil(seen["Calendar side panel leftovers"])
        assert.is_not_nil(seen["Event spots with automatic Standby"])
        pick("All types", "Fixed")
        seen = visible()
        assert.is_nil(seen["Event spots with automatic Standby"])
        assert.is_not_nil(seen["Calendar side panel leftovers"])
        assert.is_nil(seen["0.14.0"])
        local clear = seen["Clear"]:GetParent()
        clear.scripts.OnClick(clear)
        assert.is_not_nil(visible()["Zone column on the Roster"])
        assert.are.same({}, gm.errors)
    end)

    it("opens every Settings category", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        gm.ns.UI:Toggle("settings")
        world:Advance(1)
        for _, key in ipairs({ "profile", "general", "appearance", "widgets", "bindings", "guild",
            "permissions", "about", "changelog", "general" }) do
            gm.ns.UI:ShowSettings(key)
        end
        assert.are.same({}, gm.errors)
    end)

    it("lists GHOST in the game's AddOns options with the general settings and an open button", function()
        local world = helpers.world()
        local registered = {}
        local settings = {
            RegisterCanvasLayoutCategory = function(frame, name)
                return { frame = frame, name = name }
            end,
            RegisterAddOnCategory = function(category) registered[#registered + 1] = category end,
        }
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true,
            globals = { Settings = settings } }, world)
        world:Advance(30)
        assert.are.equal(1, #registered)
        assert.are.equal("GHOST", registered[1].name)
        local canvas = registered[1].frame
        canvas:Show()
        canvas:Hide()
        gm.ns.char.clock24 = true
        canvas:Show()
        local open, all
        for _, f in ipairs(gm.frames) do
            if f.frameType == "Button" and f.GetText and f:GetText() == "Open GHOST" then open = f end
        end
        assert.truthy(open)
        open.scripts.OnClick(open, "LeftButton")
        world:Advance(1)
        assert.truthy(gm.ns.UI:GetCurrentPage())
        for _, f in ipairs(gm.frames) do
            if f.frameType == "Button" and f.GetText and f:GetText() == "All settings" then all = f end
        end
        all.scripts.OnClick(all, "LeftButton")
        world:Advance(1)
        assert.are.equal("settings", gm.ns.UI:GetCurrentPage())
        assert.are.same({}, gm.errors)
    end)

    it("opens the roll window for a roll and clicks through it", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local Roll = gm.ns.Roll
        local before = #gm.frames
        Roll:_begin({ id = "r1", link = "|cffa335ee|Hitem:17076::::|h[Edge]|h|r", plus = true }, "Gm-Realm")
        Roll:_onRoll("Ann-Realm", 50, 1, 100)
        Roll:_onRoll("Gm-Realm", 70, 1, 99)
        world:Advance(1)
        local failures = {}
        for i = before + 1, #gm.frames do
            local f = gm.frames[i]
            local click = f.scripts and f.scripts.OnClick
            if click then
                local ok, err = pcall(click, f, "LeftButton")
                if not ok then failures[#failures + 1] = tostring(err) end
            end
        end
        assert.are.same({}, failures)
        assert.are.same({}, gm.errors)
    end)

    it("survives a click on every button", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local L = gm.ns.Ledger
        local today = math.floor(L:Now() / L.DAY)
        L:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" })
        L:Add("team.set", { id = "t1",
            nights = { { wd = L._weekday(today + 1), start = 1200, len = 180, raid = "MC" } } })
        L:Add("event.create", { id = "e1", name = "Meeting", at = (today + 2) * L.DAY + 3600 * 20 })
        L:Add("loot.add", { id = "l1", item = 17076, to = "Gm-Realm", boss = "Ragnaros", how = "won", roll = 90 })
        L:Add("craft.add", { id = "c1", item = 7076, name = "Essence", prof = "Alchemy", mats = "req" })
        L:Add("bank.req", { id = "b1", items = "7076:2" })
        for _, key in ipairs({ "overview", "teams", "calendar", "loot", "crafting", "bank", "games", "settings" }) do
            gm.ns.UI:ShowPage(key)
            world:Advance(1)
        end
        local snapshot = {}
        for _, f in ipairs(gm.frames) do snapshot[#snapshot + 1] = f end
        local failures = {}
        for _, f in ipairs(snapshot) do
            local click = f.scripts and f.scripts.OnClick
            if click then
                local ok, err = pcall(click, f, "LeftButton")
                if not ok then failures[#failures + 1] = tostring(err) end
            end
        end
        world:Advance(1)
        assert.are.same({}, failures)
        assert.are.same({}, gm.errors)
    end)

    it("survives a click on every control inside each dialog", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local L = gm.ns.Ledger
        local today = math.floor(L:Now() / L.DAY)
        L:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" })
        L:Add("team.set", { id = "t1",
            nights = { { wd = L._weekday(today + 1), start = 1200, len = 180, raid = "Hyjal Summit" } } })
        local failures = {}
        local function clickNew(from)
            local list = {}
            for i = from + 1, #gm.frames do list[#list + 1] = gm.frames[i] end
            for _, f in ipairs(list) do
                local click = f.scripts and f.scripts.OnClick
                if click and f:GetText() ~= "Delete team" then
                    local ok, err = pcall(click, f, "LeftButton")
                    if not ok then failures[#failures + 1] = tostring(err) end
                end
            end
        end
        for _, key in ipairs({ "teams", "calendar" }) do
            gm.ns.UI:ShowPage(key)
            world:Advance(1)
            local buttons = {}
            for _, f in ipairs(gm.frames) do
                local text = f.GetText and f:GetText()
                if text == "Team settings" or text == "Add member" or text == "New team" or text == "Away" then
                    buttons[#buttons + 1] = f
                end
            end
            for _, b in ipairs(buttons) do
                local mark = #gm.frames
                pcall(b.scripts.OnClick, b, "LeftButton")
                clickNew(mark)
            end
        end
        world:Advance(1)
        assert.are.same({}, failures)
        assert.are.same({}, gm.errors)
    end)

    it("offers New event only to those who can make one", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        local bob = helpers.client({ name = "Bob", rankIndex = 2, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local function newEvent(c)
            c.ns.UI:ShowPage("calendar")
            world:Advance(1)
            for i = 1, #c.frames do
                local f = c.frames[i]
                if f.frameType == "Button" and f.GetText and f:GetText() == "New event" then return f end
            end
        end
        assert.is_true(newEvent(gm):IsShown())
        assert.is_false(newEvent(bob):IsShown())
        assert.is_true(gm.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 10, leader = "Bob-Realm" }))
        world:Advance(2)
        assert.is_true(newEvent(bob):IsShown())
        assert.are.same({}, gm.errors)
        assert.are.same({}, bob.errors)
    end)

    it("counts druid auras only for the druid roles that bring them", function()
        local c = helpers.client({ skipUI = false, allowMissing = true })
        local UI = c.ns.UI
        local people = {
            ["Resto-Realm"] = { class = "DRUID", role = "healer" },
            ["Pal-Realm"] = { class = "PALADIN", role = "healer" },
            ["Sham-Realm"] = { class = "SHAMAN", role = "healer" },
        }
        c.ns.Roster.Get = function(_, key) return people[key] end
        UI.MainRole = function(key) return people[key] and people[key].role end
        local team = { members = { ["Resto-Realm"] = "active", ["Pal-Realm"] = "active", ["Sham-Realm"] = "active" } }
        local function who(name)
            for _, item in ipairs(UI.BuffCasters(team)) do
                if item.buff.name == name then return item.key end
            end
            return nil
        end
        assert.are.equal(false, who("Leader of the Pack"))
        assert.are.equal(false, who("Moonkin Aura"))
        assert.are.equal("Resto-Realm", who("Mark of the Wild"))
        assert.are.equal("Pal-Realm", who("Blessing of Might"))
        assert.are.equal("Pal-Realm", who("Salvation"))
        assert.are.equal("Sham-Realm", who("Windfury Totem"))
        assert.is_nil(who("Curse of Shadow"))
        people["Resto-Realm"].role = "tank"
        assert.are.equal("Resto-Realm", who("Leader of the Pack"))
        people["Resto-Realm"].role = "ranged"
        assert.are.equal("Resto-Realm", who("Moonkin Aura"))
        assert.are.same({}, c.errors)
    end)

    it("moves text made from a game font onto the chosen font before the next frame", function()
        local c = helpers.client({ name = "Tester", rankIndex = 0, skipUI = false, allowMissing = true })
        local UI = c.ns.UI
        UI:Build()
        local fs
        UI:RegisterPage({ key = "fontprobe", label = "Probe", outsideGuild = true, order = -1,
            build = function(page)
                UI.frame:HookScript("OnShow", function()
                    fs = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
                    fs:SetTextColor(0.2, 0.4, 0.6)
                end)
            end })
        UI:Toggle("fontprobe")
        assert.are.equal("GHOSTFontGameFontHighlight", fs:GetFontObject():GetName())
        assert.are.equal("Interface\\AddOns\\GHOST\\Media\\Fonts\\Highway.ttf", (fs:GetFont()))
        assert.are.same({}, c.errors)
    end)

    it("gives every line of text GHOST makes the chosen font as it is made, also rows added later", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, officer = true, skipUI = false, allowMissing = true },
            world)
        world:Advance(30)
        local UI = gm.ns.UI
        assert.is_true(gm.ns.Ledger:Add("pages.set", { layers = 1, sims = 1, lfg = 1 }))
        for _, key in ipairs({ "overview", "roster", "teams", "calendar", "loot", "crafting", "bank", "games",
            "layers", "officers", "scratchpad", "settings", "lfg", "sims" }) do
            UI:ShowPage(key)
            world:Advance(1)
        end
        for _, tab in ipairs({ "dash", "recruit", "trials", "recommended", "pugs" }) do
            UI:ShowOfficersTab(tab)
            world:Advance(1)
        end
        UI:ShowOfficersTab("recruit")
        local clicked = 0
        for _, label in ipairs({ "Specific needs", "Add option", "Add option" }) do
            for _, f in ipairs(gm.frames) do
                if f.frameType == "Button" and f:GetText() == label and f:IsVisible() then
                    f.scripts.OnClick(f, "LeftButton")
                    clicked = clicked + 1
                    break
                end
            end
        end
        assert.are.equal(3, clicked)
        local wrong = {}
        for _, f in ipairs(gm.frames) do
            local own = (f.createdAt or ""):find("GHOST") and not f.createdAt:find("/Libs/")
            if f.frameType == "FontString" and own and not tostring(f.template):find("^GHOSTFont") then
                wrong[#wrong + 1] = f.createdAt .. " " .. tostring(f.template)
            end
            if f.frameType == "EditBox" and f.fontObject and not f.fontObject.name:find("^GHOSTFont") then
                wrong[#wrong + 1] = "edit box " .. f.fontObject.name
            end
        end
        assert.are.same({}, wrong)
        assert.are.same({}, gm.errors)
    end)

    it("changes the font of text already on screen when the look changes, keeping colours set by the page", function()
        local c = helpers.client({ name = "Tester", rankIndex = 0, skipUI = false, allowMissing = true })
        local UI = c.ns.UI
        UI:Build()
        local plain = UI:Text(UI.frame, "GameFontHighlight", "Plain")
        local gold = UI:Text(UI.frame, "GameFontHighlight", "Gold")
        gold:SetTextColor(1, 0.8, 0)
        UI.SavedLook().font = "friz"
        UI:ApplyLook()
        assert.are.equal("Fonts\\FRIZQT__.TTF", (plain:GetFont()))
        assert.are.equal("Fonts\\FRIZQT__.TTF", (gold:GetFont()))
        UI.SavedLook().font = "expressway"
        UI:ApplyLook()
        assert.are.equal("Interface\\AddOns\\GHOST\\Media\\Fonts\\Highway.ttf", (plain:GetFont()))
        assert.are.same({}, c.errors)
    end)

    it("keeps this character's waiting entries from Settings after a confirm", function()
        local world = helpers.world()
        local ann = helpers.client({ name = "Ann", skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        local L = ann.ns.Ledger
        local led = ann.ns:GuildData().ledger
        led.entries["Ann-Realm#5"] = { a = "Ann-Realm", s = 5, t = L:Now() - 60, k = "need", d = { list = "x" },
            prov = true }
        led.entries["Bob-Realm#5"] = { a = "Bob-Realm", s = 5, t = L:Now() - 60, k = "need", d = { list = "y" },
            prov = true }
        L:Changed()
        ann.ns.UI:Toggle("settings")
        world:Advance(1)
        ann.ns.UI:ShowSettings("profile")
        world:Advance(1)
        local function find(text, from)
            for i = #ann.frames, from or 1, -1 do
                local f = ann.frames[i]
                if f.frameType == "Button" and f.GetText and f:GetText() == text and f:IsShown() then return f end
            end
        end
        local keep = find("Keep")
        assert.is_not_nil(keep)
        local mark = #ann.frames
        keep.scripts.OnClick(keep, "LeftButton")
        local yes = find("Keep", mark + 1)
        assert.is_not_nil(yes)
        assert.is_true(led.entries["Ann-Realm#5"].prov)
        yes.scripts.OnClick(yes, "LeftButton")
        world:Advance(1)
        assert.is_nil(led.entries["Ann-Realm#5"].prov)
        assert.is_true(led.entries["Bob-Realm#5"].prov)
        assert.are.equal(0, #L:OwnWaiting())
        assert.are.same({}, ann.errors)
    end)
end)
