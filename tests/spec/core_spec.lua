local helpers = require("helpers")

describe("Core", function()
    describe("loading", function()
        it("shares one namespace and exposes it as the global GHOST", function()
            local c = helpers.coreClient()
            assert.are.equal(c.ns, c.env.GHOST)
            assert.are.equal("GHOST", c.ns.name)
            assert.are.same({}, c.errors)
        end)

        it("skips an event the client does not have and loads the rest", function()
            local c = helpers.client({ name = "Tester", unknownEvents = { CRAFT_SHOW = true } })
            assert.are.same({}, c.errors)
            assert.is_false(c.ns:On("CRAFT_SHOW", function() end))
            assert.is_true(c.ns:On("TRADE_SKILL_SHOW", function() end))
        end)

        it("reads the version from the TOC and sets protocol 1", function()
            local c = helpers.coreClient()
            assert.are.equal(c.tocMeta.Version, c.ns.version)
            assert.are.equal(1, c.ns.protocol)
        end)

        it("falls back to dev when the TOC has no version", function()
            local c = helpers.coreClient({
                globals = { C_AddOns = { GetAddOnMetadata = function() return nil end } },
            })
            assert.are.equal("dev", c.ns.version)
        end)

        it("keeps one client's globals apart from another's", function()
            local world = helpers.world()
            local a = helpers.coreClient({ name = "Alpha" }, world)
            local b = helpers.coreClient({ name = "Bravo" }, world)
            assert.are_not.equal(a.env.GHOST, b.env.GHOST)
            a.env.GHOSTDB.marker = true
            assert.is_nil(b.env.GHOSTDB.marker)
        end)
    end)

    describe("saved data", function()
        it("creates both saved tables when nothing was saved", function()
            local c = helpers.coreClient()
            assert.are.equal(c.env.GHOSTDB, c.ns.db)
            assert.are.equal(c.env.GHOSTCharDB, c.ns.char)
            assert.are.equal(2, c.ns.db.version)
            assert.are.same({}, c.ns.db.guilds)
            assert.are.same({}, c.ns.db.characters)
        end)

        it("keeps what was saved before", function()
            local c = helpers.coreClient({
                saved = {
                    GHOSTDB = { version = 1, guilds = { ["Old-Realm"] = { x = 1 } } },
                    GHOSTCharDB = { point = "CENTER" },
                },
            })
            assert.are.equal(1, c.ns.db.guilds["Old-Realm"].x)
            assert.are.same({}, c.ns.db.characters)
            assert.are.equal("CENTER", c.ns.char.point)
        end)

        it("survives a reload", function()
            local c = helpers.coreClient()
            c.ns:GuildData().note = "kept"
            c.ns.char.width = 900
            c:Reload()
            assert.are.equal("kept", c.ns:GuildData().note)
            assert.are.equal(900, c.ns.char.width)
        end)

        it("ignores ADDON_LOADED for another addon", function()
            local c = helpers.coreClient({ login = false })
            c:Load()
            local db = c.ns.db
            c:Fire("ADDON_LOADED", "SomethingElse")
            assert.are.equal(db, c.ns.db)
        end)
    end)

    describe("GuildKey and GuildData", function()
        it("is nil outside a guild", function()
            local c = helpers.coreClient({ noGuild = true })
            assert.is_nil(c.ns:GuildKey())
            assert.is_nil(c.ns:GuildData())
        end)

        it("is nil while the game has not sent the guild's name", function()
            local c = helpers.coreClient({ globals = { GetGuildInfo = function() return nil end } })
            assert.is_nil(c.ns:GuildKey())
        end)

        it("joins the guild's name and the normalized realm", function()
            local c = helpers.coreClient({ realm = "Argent Dawn" })
            assert.are.equal("Test Guild-ArgentDawn", c.ns:GuildKey())
        end)

        it("finds the realm through GetRealmName when GetNormalizedRealmName gives nothing", function()
            local c = helpers.coreClient({
                realm = "Argent Dawn",
                globals = {
                    GetNormalizedRealmName = function() return nil end,
                    UnitFullName = function() return "Tester", nil end,
                },
            })
            assert.are.equal("ArgentDawn", c.ns:Realm())
            assert.are.equal("Test Guild-ArgentDawn", c.ns:GuildKey())
        end)

        it("folds data saved under an empty realm into the guild's real table", function()
            local c = helpers.coreClient()
            c.ns.db.guilds["Test Guild-"] = { namesV2 = true, reports = { ["A-B"] = { key = "A-B" } } }
            local t = c.ns:GuildData()
            assert.are.same({ key = "A-B" }, t.reports["A-B"])
            assert.is_nil(c.ns.db.guilds["Test Guild-"])
        end)

        it("drops members and reports saved before names were fixed, once", function()
            local c = helpers.coreClient()
            c.ns.db.guilds[c.ns:GuildKey()] = { members = { x = {} }, reports = { x = {} } }
            local t = c.ns:GuildData()
            assert.is_nil(t.members)
            assert.is_nil(t.reports)
            t.reports = { y = {} }
            assert.are.same({ y = {} }, c.ns:GuildData().reports)
        end)
    end)

    describe("names on a client without realms", function()
        it("reads a unit's surname when the game gives it apart", function()
            local c = helpers.coreClient({ globals = { GetNormalizedRealmName = function() return nil end,
                GetRealmName = function() return "" end,
                UnitName = function(unit) if unit == "NPC" then return "Magic", "Steve" end end } })
            assert.are.equal("Magic Steve", c.ns:UnitKey("NPC"))
            assert.is_nil(c.ns:UnitKey("target"))
        end)

        local function grouped(raid)
            local units = { party1 = { "Magic", "Steve" }, party2 = { "Eric-Pants" }, raid1 = { "Vegas", "Jacksyn" },
                raid2 = { "Sk", "Hunt" } }
            return helpers.coreClient({ globals = { GetNormalizedRealmName = function() return nil end,
                GetRealmName = function() return "" end,
                UnitFullName = function() return "Vegas", "Jacksyn" end,
                IsInRaid = function() return raid end,
                UnitName = function(unit)
                    local u = units[unit]
                    if u then return u[1], u[2] end
                end } })
        end

        it("finds a group member's full name from a first name alone", function()
            local c = grouped(false)
            assert.are.equal("Magic Steve", c.ns:GroupKey("Magic"))
            assert.are.equal("Eric Pants", c.ns:GroupKey("Eric"))
            assert.are.equal("Vegas Jacksyn", c.ns:GroupKey("Vegas"))
            assert.are.equal("Nobody", c.ns:GroupKey("Nobody"))
            assert.are.equal("Sk", c.ns:GroupKey("Sk"))
            assert.are.equal("Sk Hunt", grouped(true).ns:GroupKey("Sk"))
        end)

        it("keeps full names in either spelling as they are", function()
            local c = grouped(false)
            assert.are.equal("Magic Steve", c.ns:GroupKey("Magic Steve"))
            assert.are.equal("Magic Steve", c.ns:GroupKey("Magic-Steve"))
            assert.are.equal("Tsiana Ebonguard", c.ns:GroupKey("Tsiana-Ebonguard"))
            assert.is_nil(c.ns:GroupKey(""))
        end)

        local function forever()
            return helpers.coreClient({
                globals = {
                    GetNormalizedRealmName = function() return nil end,
                    GetRealmName = function() return "" end,
                    UnitFullName = function() return "Vegas", "Jacksyn" end,
                },
            })
        end

        it("has no realm and keys the guild by its name alone", function()
            local c = forever()
            assert.is_nil(c.ns:Realm())
            assert.are.equal("Test Guild", c.ns:GuildKey())
        end)

        it("joins the first name and the surname for the player's own key", function()
            assert.are.equal("Vegas Jacksyn", forever().ns:PlayerKey())
        end)

        it("keeps the last known key while the game hides the player's name", function()
            local Secret = require("wow.secret")
            local hide = false
            local c = helpers.coreClient({
                globals = {
                    GetNormalizedRealmName = function() return nil end,
                    GetRealmName = function() return "" end,
                    UnitFullName = function()
                        if hide then return Secret.new(), Secret.new() end
                        return "Vegas", "Jacksyn"
                    end,
                },
            })
            assert.are.equal("Vegas Jacksyn", c.ns:PlayerKey())
            hide = true
            assert.are.equal("Vegas Jacksyn", c.ns:PlayerKey())
        end)

        it("gives nothing when the name is hidden before it was ever known", function()
            local Secret = require("wow.secret")
            local c = helpers.coreClient({
                globals = {
                    GetNormalizedRealmName = function() return nil end,
                    GetRealmName = function() return "" end,
                    UnitFullName = function() return Secret.new(), nil end,
                },
            })
            c.ns._playerKey = nil
            assert.is_nil(c.ns:PlayerKey())
        end)

        it("drops any realm suffix so every source gives the same key", function()
            local c = forever()
            assert.are.equal("Vegas Jacksyn", c.ns:NameKey("Vegas Jacksyn"))
            assert.are.equal("Vegas Jacksyn", c.ns:NameKey("Vegas Jacksyn-USPVE"))
        end)

        it("makes the guild's table once and hands back the same one", function()
            local c = helpers.coreClient()
            local t = c.ns:GuildData()
            assert.are.equal(t, c.ns:GuildData())
            assert.are.equal(t, c.ns.db.guilds[c.ns:GuildKey()])
        end)
    end)

    describe("game events", function()
        it("calls every handler with the event and its arguments", function()
            local c = helpers.coreClient()
            local calls = {}
            c.ns:On("TEST_EVENT", function(...) calls[#calls + 1] = { "first", ... } end)
            c.ns:On("TEST_EVENT", function(...) calls[#calls + 1] = { "second", ... } end)
            c:Fire("TEST_EVENT", 1, "two")
            assert.are.same({ { "first", "TEST_EVENT", 1, "two" }, { "second", "TEST_EVENT", 1, "two" } }, calls)
        end)

        it("stops calling a handler after Off and unregisters the event when none are left", function()
            local c = helpers.coreClient()
            local n = 0
            local fn = function() n = n + 1 end
            c.ns:On("TEST_EVENT", fn)
            c:Fire("TEST_EVENT")
            c.ns:Off("TEST_EVENT", fn)
            c:Fire("TEST_EVENT")
            assert.are.equal(1, n)
            local registered = false
            for _, frame in ipairs(c.frames) do
                if frame.events.TEST_EVENT then registered = true end
            end
            assert.is_false(registered)
            c.ns:Off("NEVER_REGISTERED", fn)
        end)

        it("reports a failing handler and still runs the next one", function()
            local c = helpers.coreClient()
            local ran = false
            c.ns:On("TEST_EVENT", function() error("boom") end)
            c.ns:On("TEST_EVENT", function() ran = true end)
            c:Fire("TEST_EVENT")
            assert.is_true(ran)
            assert.are.equal(1, #c.errors)
            assert.matches("boom", c.errors[1])
        end)
    end)

    describe("internal messages", function()
        it("delivers a fired message to registered owners until they unregister", function()
            local c = helpers.coreClient()
            local owner, got = {}, {}
            c.ns.RegisterCallback(owner, "ROSTER_UPDATED", function(name, arg) got[#got + 1] = { name, arg } end)
            c.ns:Fire("ROSTER_UPDATED", 5)
            c.ns.UnregisterCallback(owner, "ROSTER_UPDATED")
            c.ns:Fire("ROSTER_UPDATED", 6)
            assert.are.same({ { "ROSTER_UPDATED", 5 } }, got)
        end)
    end)

    describe("modules", function()
        local recorder = [[
            local ADDON, ns = ...
            ns.calls = {}
            for _, name in ipairs({ "First", "Second", "Broken" }) do
                local m = ns:NewModule(name)
                m.OnInit = function(self)
                    ns.calls[#ns.calls + 1] = self.name .. ":init:" .. tostring(ns.db ~= nil)
                    if self.name == "Broken" then error("init failed") end
                end
                m.OnLogin = function(self) ns.calls[#ns.calls + 1] = self.name .. ":login" end
            end
            ns:NewModule("Plain")
        ]]

        it("calls OnInit after the saved data and OnLogin at login, in load order", function()
            local c = helpers.coreClient({ chunks = { recorder } })
            assert.are.same({
                "First:init:true", "Second:init:true", "Broken:init:true",
                "First:login", "Second:login", "Broken:login",
            }, c.ns.calls)
            assert.are.equal(1, #c.errors)
            assert.matches("init failed", c.errors[1])
        end)

        it("puts each module on the namespace and refuses a second module with the same name", function()
            local c = helpers.coreClient({ chunks = { recorder } })
            assert.are.equal(c.ns.modules.First, c.ns.First)
            assert.are.equal("Plain", c.ns.Plain.name)
            assert.has_error(function() c.ns:NewModule("First") end)
        end)
    end)

    describe("printing and the slash command", function()
        it("prints in gold with parts joined by commas", function()
            local c = helpers.coreClient()
            c.ns:Print("a", 2)
            assert.are.equal("|cffd4a017GHOST|r a, 2", c.printed[#c.printed])
        end)

        it("prints what the copy holds and has heard for /ghost status", function()
            local c = helpers.client({ rankIndex = 0 })
            c.ns.Ledger:Store({ a = "Ann-Realm", s = 1, t = 5, k = "team.create",
                d = { id = "t1", name = "Core", size = 10, leader = "Ann-Realm" } })
            local lines = c.ns:StatusLines()
            local text = table.concat(lines, "\n")
            assert.is_truthy(text:find("Guild record, %d+ entries"))
            assert.is_truthy(text:find("1 waiting for their author or an officer to be online, Ann 1", 1, true))
            assert.is_truthy(text:find("messages waiting to send", 1, true))
            c:Slash("/ghost status")
            assert.are.same({}, c.errors)
        end)

        it("answers /ghost version", function()
            local c = helpers.coreClient()
            c:Slash("/ghost  Version ")
            assert.matches("Version " .. c.ns.version:gsub("%p", "%%%0"), c.printed[#c.printed])
            assert.matches("Protocol 1", c.printed[#c.printed])
        end)

        it("hands anything else to the UI, with nil for no argument", function()
            local c = helpers.coreClient()
            local got = {}
            c.ns.UI = { Toggle = function(_, arg) got[#got + 1] = arg or "nil" end }
            c:Slash("/ghost")
            c:Slash("/GHOST Roster")
            assert.are.same({ "nil", "roster" }, got)
        end)

        it("does nothing when there is no UI yet", function()
            local c = helpers.coreClient()
            c:Slash("/ghost roster")
            assert.are.same({}, c.errors)
        end)
    end)

    it("opens tooltips from the hovered thing's corner, growing toward the room", function()
        local c = helpers.coreClient()
        local got
        local function frame(left, right, scale)
            return { GetLeft = function() return left end, GetRight = function() return right end,
                GetEffectiveScale = function() return scale end }
        end
        c.env.UIParent.GetRight = function() return 1000 end
        c.env.UIParent.GetEffectiveScale = function() return 2 end
        c.env.GameTooltip.GetEffectiveScale = function() return 2 end
        c.env.GameTooltip.SetOwner = function(_, _, anchor, x, y) got = { anchor, x, y } end
        local mouse = 0
        c.env.GetCursorPosition = function() return mouse, 0 end
        local function open(...)
            c.ns.TipOwner(frame(...))
            return got
        end
        assert.are.same({ "ANCHOR_LEFT", 0, 0 }, open(1800, 1840, 1))
        assert.are.same({ "ANCHOR_RIGHT", 0, 0 }, open(100, 140, 1))
        mouse = 1600
        assert.are.same({ "ANCHOR_LEFT", 800 - 4 - 200, 0 }, open(400, 1800, 1))
        mouse = 600
        assert.are.same({ "ANCHOR_RIGHT", 300 + 16 - 900, 0 }, open(400, 1800, 1))
        assert.are.same({ "ANCHOR_RIGHT" }, open(nil, nil, 1))
    end)

    it("names a call the game blocked for GHOST once", function()
        local c = helpers.client({ name = "Tester" })
        c:Fire("ADDON_ACTION_BLOCKED", "OtherAddon", "CastSpellByName")
        c:Fire("ADDON_ACTION_FORBIDDEN", "GHOST", "SendChatMessage()")
        c:Fire("ADDON_ACTION_FORBIDDEN", "GHOST", "SendChatMessage()")
        local hits = 0
        for _, line in ipairs(c.printed) do
            if line:find("blocked SendChatMessage", 1, true) then hits = hits + 1 end
            assert.is_nil(line:find("CastSpellByName", 1, true))
        end
        assert.are.equal(1, hits)
    end)
end)
