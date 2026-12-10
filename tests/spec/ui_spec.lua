-- The UI draws nothing outside the game, but loading it against the stub still catches a misspelt name, a nil
-- call or a page that fails to build, which would otherwise only show up as an error in game.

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
            "layers", "officers", "scratchpad", "settings" }) do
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

    -- The game's scroll template shows its bar again on every scroll range change, which left a bar beside a Layers
    -- card holding one member. Every scroll frame, on every page and in the roll window, keeps its bar hidden once
    -- it has room for its content, and shows it again when the content outgrows it.
    it("shows a scroll bar only while the content overflows, on every scroll frame", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        for _, key in ipairs({ "overview", "roster", "teams", "calendar", "loot", "crafting", "bank", "games",
            "layers", "officers", "scratchpad", "settings" }) do
            gm.ns.UI:ShowPage(key)
            world:Advance(1)
        end
        gm.ns.UI:CopyText("Copy", "text")
        local scrolls = {}
        for _, f in ipairs(gm.frames) do
            if f.template == "UIPanelScrollFrameTemplate" then scrolls[#scrolls + 1] = f end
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
            assert.is_truthy(c.ns.UI.ColoredName(me):find("^|cff%x%x%x%x%x%x"))
        end
        assert.are.equal("Nobody", c.ns.UI.ColoredName("Nobody-Elsewhere"))
        c.ns.UI:Toggle("overview")
        for _, f in ipairs(c.frames) do
            assert.are_not.equal("Kind", f.GetText and f:GetText())
        end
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
        Pad:Undo(note)
        Pad:Erase(note, 500, 500, 30)
        Pad:EraseAll(note)
        gm.ns.UI:PinNote(note.id, false)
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
        for _ = 1, 4 do assert.is_true(press("Next")) end
        assert.is_true(press("Finish"))
        assert.are.equal("done", gm.ns.char.setup)
        assert.are.same({}, gm.errors)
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

    it("opens every Settings category", function()
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        gm.ns.UI:Toggle("settings")
        world:Advance(1)
        for _, key in ipairs({ "profile", "general", "appearance", "widgets", "privacy", "bindings", "guild",
            "permissions", "about", "changelog", "general" }) do
            gm.ns.UI:ShowSettings(key)
        end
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

    -- Clicking every button the pages made, once each, walks most of the code behind them: menus, dialogs, the
    -- calendar's day panel and the answer buttons. Buttons made by those clicks are left alone.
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

    -- Each dialog's own controls get a click too: dropdowns, the night rows, the member picker and the reason form.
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
end)
