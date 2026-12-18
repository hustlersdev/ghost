local helpers = require("helpers")
local Secret = helpers.Secret

local LINK = "|cffa335ee|Hitem:16800::::::::60:::::|h[Arcanist Boots]|h|r"

local function reportsSent(client)
    local list = {}
    for _, env in ipairs(helpers.decodeSent(client)) do
        if env.t == "REPORT" then list[#list + 1] = env end
    end
    return list
end

describe("Self", function()
    local Self
    before_each(function() Self = helpers.client({ login = false }):Load().ns.Self end)

    describe("_assemble", function()
        it("builds the wire report with short keys", function()
            local r = Self._assemble({
                key = "Ann-Realm", class = "MAGE", level = 60, ilvl = 61.43, version = "0.1.0",
                professions = { { name = "Tailoring", skill = 300, max = 300 } },
                gear = { [1] = LINK }, mainKey = "Main-Realm", alts = { "Alt-Realm" }, time = 100,
            })
            assert.are.same({
                key = "Ann-Realm", class = "MAGE", level = 60, ilvl = 61.4, ver = "0.1.0", updated = 100,
                prof = { { name = "Tailoring", skill = 300, max = 300 } }, gear = { [1] = LINK },
                main = "Main-Realm", alts = { "Alt-Realm" },
            }, r)
        end)

        it("leaves out empty parts and a main that is the character itself", function()
            local r = Self._assemble({
                key = "Ann-Realm", class = "MAGE", level = 60, ilvl = 0, professions = {}, gear = {},
                mainKey = "Ann-Realm", alts = {}, time = 100,
            })
            assert.is_nil(r.ilvl)
            assert.is_nil(r.prof)
            assert.is_nil(r.gear)
            assert.is_nil(r.main)
            assert.is_nil(r.alts)
        end)

        it("carries the recipes by profession, and the roster keeps only sound ones", function()
            local r = Self._assemble({ key = "Ann-Realm", time = 1, recipes = { Alchemy = { 7076, 13444 },
                Enchanting = { -20034 } } })
            assert.are.same({ Alchemy = { 7076, 13444 }, Enchanting = { -20034 } }, r.rec)
            local Roster = helpers.client({ login = false }):Load().ns.Roster
            r.rec.Bad = { "x", 0 }
            assert.are.same({ Alchemy = { 7076, 13444 }, Enchanting = { -20034 } }, Roster._sanitize(r).rec)
        end)

        it("copies the lists it is given", function()
            local gear = { [1] = LINK }
            local r = Self._assemble({ key = "Ann-Realm", gear = gear, time = 1 })
            gear[2] = LINK
            assert.is_nil(r.gear[2])
        end)
    end)

    describe("_talentSpec", function()
        local specs = { "Balance", "Feral", "Restoration" }
        it("picks the tree with the most points from either return shape", function()
            local classic = { 5, 31, 15 }
            assert.are.same({ "Feral", 31 }, { Self._talentSpec(specs, function(i)
                return "Tree", "icon", classic[i], "bg"
            end) })
            local cata = { 0, 2, 41 }
            assert.are.same({ "Restoration", 41 }, { Self._talentSpec(specs, function(i)
                return 280 + i, "Tree", "about", 136096, cata[i], "bg"
            end) })
        end)

        it("gives nothing on a tie, with no points or without the game function", function()
            assert.is_nil((Self._talentSpec(specs, function(i) return "T", "i", i == 3 and 0 or 20 end)))
            assert.is_nil((Self._talentSpec(specs, function() return "T", "i", 0 end)))
            assert.is_nil((Self._talentSpec(specs, nil)))
            assert.is_nil((Self._talentSpec(specs, function() error("no talents") end)))
        end)
    end)

    describe("_recordCharacter and _linksFor", function()
        it("makes the first character the main and keeps it", function()
            local db = {}
            Self._recordCharacter(db, "Ann-Realm", { name = "Ann", guild = "G-Realm", level = 60 }, 10)
            Self._recordCharacter(db, "Bob-Realm", { name = "Bob", guild = "G-Realm", level = 20 }, 20)
            assert.are.equal("Ann-Realm", db.main)
            assert.are.equal(20, db.characters["Bob-Realm"].seen)
            assert.are.equal(20, db.characters["Bob-Realm"].level)
        end)

        it("picks a new main when the old one is gone", function()
            local db = { main = "Gone-Realm", characters = {} }
            Self._recordCharacter(db, "Ann-Realm", { name = "Ann" }, 10)
            assert.are.equal("Ann-Realm", db.main)
        end)

        it("links a main and alts in the same guild only, sorted", function()
            local db = {
                main = "Main-Realm",
                characters = {
                    ["Main-Realm"] = { guild = "G-Realm" },
                    ["Zed-Realm"] = { guild = "G-Realm" },
                    ["Alt-Realm"] = { guild = "G-Realm" },
                    ["Away-Realm"] = { guild = "Other-Realm" },
                    ["Me-Realm"] = { guild = "G-Realm" },
                },
            }
            local main, alts = Self._linksFor(db, "Me-Realm", "G-Realm")
            assert.are.equal("Main-Realm", main)
            assert.are.same({ "Alt-Realm", "Main-Realm", "Zed-Realm" }, alts)
        end)

        it("reports no main for the main itself, a main in another guild or no guild", function()
            local db = { main = "Main-Realm", characters = { ["Main-Realm"] = { guild = "Other-Realm" } } }
            assert.is_nil((Self._linksFor(db, "Me-Realm", "G-Realm")))
            assert.is_nil((Self._linksFor(db, "Main-Realm", "Other-Realm")))
            local main, alts = Self._linksFor(db, "Me-Realm", nil)
            assert.is_nil(main)
            assert.are.same({}, alts)
        end)
    end)

    describe("in a client", function()
        local function gear()
            local g = {}
            for _, slot in ipairs({ 1, 5, 16 }) do g[slot] = LINK end
            return g
        end

        it("builds the report from the game", function()
            local c = helpers.client({
                name = "Ann", class = "MAGE", level = 60, ilvl = 58.27, gear = gear(),
                professions = { { name = "Tailoring", skill = 280, max = 300 } },
            })
            local r = c.ns.Self:Build()
            assert.are.equal("Ann-Realm", r.key)
            assert.are.equal("MAGE", r.class)
            assert.are.equal(58.3, r.ilvl)
            assert.are.equal(c.ns.version, r.ver)
            assert.are.same({ { name = "Tailoring", skill = 280, max = 300 } }, r.prof)
            assert.are.same(gear(), r.gear)
            assert.are.equal(c.world:ServerTime(), r.updated)
        end)

        it("skips a gear link that arrives secret", function()
            local g = gear()
            g[5] = Secret.new()
            local c = helpers.client({ gear = g })
            local r = c.ns.Self:Build()
            assert.is_nil(r.gear[5])
            assert.are.equal(LINK, r.gear[1])
        end)

        it("records the character with its guild at login", function()
            local c = helpers.client({ name = "Ann" })
            local entry = c.ns.db.characters["Ann-Realm"]
            assert.are.equal("Ann", entry.name)
            assert.are.equal(c.ns:GuildKey(), entry.guild)
            assert.are.equal("Ann-Realm", c.ns.db.main)
        end)

        it("sends one report to the guild within the login delay and keeps it as its own", function()
            local c, world = helpers.client({ name = "Ann" })
            world:Advance(c.ns.Self.LOGIN_DELAY_MIN - 1)
            assert.are.equal(0, #reportsSent(c))
            world:Advance(c.ns.Self.LOGIN_DELAY_MAX)
            local sent = reportsSent(c)
            assert.are.equal(1, #sent)
            assert.are.equal("GUILD", sent[1].channel)
            assert.are.equal("Ann-Realm", sent[1].d.key)
            local own = c.ns.Roster:Get("Ann-Realm")
            assert.is_true(own.hasGhost)
            assert.is_nil(own.relayed)
            assert.are.same({}, c.errors)
        end)

        it("gathers a burst of gear changes into one report", function()
            local c, world = helpers.client()
            world:Advance(40)
            local before = #reportsSent(c)
            c.level = c.level + 1
            for _ = 1, 4 do
                c:Fire("PLAYER_EQUIPMENT_CHANGED", 1, true)
                world:Advance(1)
            end
            world:Advance(c.ns.Self.DEBOUNCE + 1)
            assert.are.equal(before + 1, #reportsSent(c))
        end)

        it("sends nothing after a gear event that changed nothing, and keeps the report's time", function()
            local c, world = helpers.client()
            world:Advance(40)
            local sent = reportsSent(c)
            local before, updated = #sent, sent[#sent].d.updated
            c:Fire("PLAYER_EQUIPMENT_CHANGED", 1, true)
            world:Advance(c.ns.Self.DEBOUNCE + 1)
            assert.are.equal(before, #reportsSent(c))
            world:Advance(600)
            c.ns.Self:Send()
            sent = reportsSent(c)
            assert.are.equal(updated, sent[#sent].d.updated)
        end)

        it("leaves a newcomer's report unanswered, the roster exchange covers it", function()
            local world = helpers.world()
            local ann = helpers.client({ name = "Ann" }, world)
            world:Advance(60)
            local before = #reportsSent(ann)
            local bob = helpers.client({ name = "Bob" }, world)
            world:Advance(120)
            assert.are.equal(before, #reportsSent(ann))
            assert.is_true(bob.ns.Roster:Get("Ann-Realm").hasGhost)
        end)

        it("answers a request by whisper once per cooldown", function()
            local c, world = helpers.client({ name = "Ann" })
            world:Advance(40)
            c.ns.Comm.heardInGuild["Bob-Realm"] = true
            c.ns.Comm:Receive(helpers.envelope(c, "REPORT_REQ", {}), "WHISPER", "Zed")
            local before = #reportsSent(c)
            c.ns.Comm:Receive(helpers.envelope(c, "REPORT_REQ", {}), "WHISPER", "Bob")
            c.ns.Comm:Receive(helpers.envelope(c, "REPORT_REQ", {}), "WHISPER", "Bob")
            world:Advance(5)
            local sent = reportsSent(c)
            assert.are.equal(before + 1, #sent)
            assert.are.equal("WHISPER", sent[#sent].channel)
            assert.are.equal("Bob-Realm", sent[#sent].target)
            world:Advance(c.ns.Self.REQUEST_COOLDOWN)
            c.ns.Comm:Receive(helpers.envelope(c, "REPORT_REQ", {}), "WHISPER", "Bob")
            world:Advance(5)
            assert.are.equal(before + 2, #reportsSent(c))
        end)

        it("sends nothing outside a guild", function()
            local c, world = helpers.client({ noGuild = true })
            world:Advance(60)
            assert.are.same({}, c:SentOn("GHOST"))
            assert.are.same({}, c.errors)
        end)
    end)
end)
