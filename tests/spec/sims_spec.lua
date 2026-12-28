local helpers = require("helpers")

local SLOTS = { "Head", "Neck", "Shoulder", "Back", "Chest", "Wrist", "Hands", "Waist", "Legs", "Feet", "Finger 1",
    "Finger 2", "Trinket 1", "Trinket 2", "Main Hand", "Off Hand", "Ranged" }
local WORN = { 101, 102, 103, 104, 105, 106, 107, 108, 109, 110, 111, 112, 113, 114, 115, 116, 117 }
local WORN_SLOTS = { 1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12, 13, 14, 16, 17, 18 }

local function quote(v)
    v = tostring(v)
    return v:find('[",\n]') and ('"' .. v:gsub('"', '""') .. '"') or v
end

local function csv(list, metric, encounter)
    metric = metric or "dps"
    local head = { "encounter", "duration", "variation", "rank", "current_gear", metric, metric .. "_margin_95",
        "diff", "diff_pct", "talents", "talents_string", "gear_set", "changed_enchants", "rotation", "settings",
        "bundle" }
    for _, s in ipairs(SLOTS) do
        for _, more in ipairs({ "", " wowhead", " item id", " enchant id" }) do head[#head + 1] = s .. more end
    end
    local out = { table.concat(head, ",") }
    for n, r in ipairs(list) do
        local cells = { r.enc or encounter or "Current", 180, 5, n, r.current and "yes" or "", r.dps, 3.25, r.diff,
            0.5, "Current", "-3030500130", 'My "best", set', "", "Current", "", "" }
        for i in ipairs(SLOTS) do
            local id = r.swap and r.swap[i] or WORN[i]
            if id == 0 then
                for _ = 1, 4 do cells[#cells + 1] = "" end
            else
                cells[#cells + 1] = "Item, of " .. id
                cells[#cells + 1] = "https://www.wowhead.com/forever/item=" .. id
                cells[#cells + 1] = id
                cells[#cells + 1] = i == 1 and 1900 or ""
            end
        end
        for i, v in ipairs(cells) do cells[i] = quote(v) end
        out[#out + 1] = table.concat(cells, ",")
    end
    return table.concat(out, "\n") .. "\n"
end

local RUN = {
    { dps = 1060.04, diff = 60.04, swap = { [1] = 201, [15] = 202 } },
    { dps = 1045.5, diff = 45.5, swap = { [15] = 202 } },
    { dps = 1010, diff = 10 },
    { dps = 1000, diff = 0, current = true },
    { dps = 990, diff = -10, swap = { [3] = 203 } },
}

local function wear(c, ids)
    local gear = {}
    for i, slot in ipairs(WORN_SLOTS) do
        gear[slot] = "|cffa335ee|Hitem:" .. (ids or WORN)[i] .. ":0:0|h[Thing]|h|r"
    end
    c.env.GetInventoryItemLink = function(_, slot) return gear[slot] end
end

describe("Sim results file", function()
    local S
    before_each(function() S = helpers.client({ name = "Ann" }).ns.Sims end)

    it("reads the DPS now, the best set and what changed in each better set", function()
        local sim = S.Parse(csv(RUN), WORN)
        assert.are.equal(1000, sim.d)
        assert.are.equal(1060, sim.b)
        assert.are.equal(180, sim.t)
        assert.are.same({ { g = 60, i = { 201, 202 } }, { g = 45.5, i = { 202 } }, { g = 10, i = {} } }, sim.u)
        assert.are.equal(S.GearHash(WORN), sim.h)
    end)

    it("reads Windows line ends, a byte order mark and tabs from a spreadsheet", function()
        local text = csv(RUN)
        local want = S.Parse(text, WORN)
        assert.are.same(want, S.Parse("\239\187\191" .. text:gsub("\n", "\r\n"), WORN))
        local rows = {}
        for i, r in ipairs(S._rows(text)) do rows[i] = table.concat(r, "\t") end
        assert.are.same(want, S.Parse(table.concat(rows, "\n"):gsub('"', ""), WORN))
    end)

    it("keeps to the first encounter in the file", function()
        local list = { RUN[1], RUN[4], { enc = "Hogger", dps = 5000, diff = 4000, swap = { [1] = 204 } } }
        assert.are.equal(1060, S.Parse(csv(list), WORN).b)
    end)

    it("reads a file cut off in the middle against the gear being worn", function()
        local text = csv(RUN)
        local at = 0
        for _ = 1, 3 do at = text:find("\n", at + 1, true) end
        local sim = S.Parse(text:sub(1, at + 40), WORN)
        assert.are.equal(1000, sim.d)
        assert.are.same({ 201, 202 }, sim.u[1].i)
    end)

    it("says why a file is refused", function()
        local function why(...) return select(2, S.Parse(...)) end
        assert.are.equal("empty", why("  \n"))
        assert.are.equal("empty", why(nil))
        assert.are.equal("format", why("hello"))
        assert.are.equal("format", why('"unclosed'))
        assert.are.equal("format", why((csv({})), WORN))
        assert.are.equal("metric", why(csv(RUN, "tps"), WORN))
        assert.are.equal("current", why(csv({ RUN[5] }), WORN))
        local others = {}
        for i = 1, 17 do others[i] = 900 + i end
        assert.are.equal("other", why(csv(RUN), others))
        for _, key in ipairs({ "empty", "format", "metric", "current", "other" }) do
            assert.is_string(S.ERRORS[key])
        end
    end)
end)

describe("Sim links", function()
    it("points each spec at its own page and names the character", function()
        local S = helpers.client({ name = "Ann" }).ns.Sims
        assert.are.equal("https://www.wowsims.com/forever/rogue/dps/?armory=us/Vegas-Jacksyn",
            S.Link("Vegas Jacksyn", "ROGUE", "Combat", nil, 1))
        assert.are.equal("https://www.wowsims.com/forever/druid/feralbear/?armory=eu/A%C3%AFn-Oak",
            S.Link("A\195\175n-Oak", "DRUID", "Feral", "tank", 3))
        assert.are.equal("druid/feralcat", S.Page("DRUID", "Feral", "melee"))
        assert.are.equal("paladin/protection", S.Page("PALADIN", nil, "tank"))
        assert.are.equal("priest/healer", S.Page("PRIEST", "Discipline"))
        assert.are.equal("shaman/elemental", S.Page("SHAMAN"))
        assert.is_nil(S.Link("Vegas", "ROGUE", nil, nil, 1))
        assert.is_nil(S.Link("Vegas Jacksyn", nil, nil, nil, 1))
        assert.is_nil(S.Link("Vegas Jacksyn", "ROGUE", nil, nil, 5))
        assert.is_false(S.CanSim("PRIEST", "Holy"))
        assert.is_true(S.CanSim("PRIEST", "Shadow"))
    end)
end)

describe("Sim results in the guild", function()
    it("shares them in the member report until sharing or the page is switched off", function()
        local world = helpers.world()
        local ann = helpers.client({ name = "Ann", class = "MAGE", seed = 303, rankIndex = 1, officer = true }, world)
        local bob = helpers.client({ name = "Bob", class = "ROGUE", seed = 404 }, world)
        world:Advance(60)
        wear(ann)
        assert.is_not_nil(ann.ns.Sims:Import(csv(RUN)))
        world:Advance(30)
        assert.is_nil(bob.ns.Sims:Of("Ann-Realm"))
        assert.is_true(ann.ns.Ledger:Add("pages.set", { sims = 1 }))
        world:Advance(90)
        assert.is_true(bob.ns.Ledger:PageOn("sims"))
        local seen = bob.ns.Sims:Of("Ann-Realm")
        assert.are.equal(1000, seen.d)
        assert.are.equal(1060, seen.b)
        assert.are.same({ 201, 202 }, seen.u[1].i)
        assert.is_false(bob.ns.Sims:GearChanged("Ann-Realm", seen))
        local other = { unpack(WORN) }
        other[1] = 201
        wear(ann, other)
        assert.is_true(ann.ns.Sims:GearChanged("Ann-Realm", ann.ns.Sims:Of("Ann-Realm")))
        assert.is_true(ann.ns.Ledger:Add("pages.set", { sims = 0 }))
        world:Advance(90)
        assert.is_nil(bob.ns.Sims:Of("Ann-Realm"))
        assert.is_true(ann.ns.Ledger:Add("pages.set", { sims = 1 }))
        world:Advance(90)
        assert.is_not_nil(bob.ns.Sims:Of("Ann-Realm"))
        ann.ns.Sims:SetSharing(false)
        world:Advance(30)
        assert.is_nil(bob.ns.Sims:Of("Ann-Realm"))
        assert.are.equal(1000, ann.ns.Sims:Of("Ann-Realm").d)
        assert.are.same({}, ann.errors)
        assert.are.same({}, bob.errors)
    end)

    it("drops forged or oversized results from a report", function()
        local c = helpers.client({ name = "Ann" })
        local now = c.env.GetServerTime()
        local function clean(sim)
            return c.ns.Roster._sanitize({ key = "Cat-Realm", updated = 5, sim = sim }).sim
        end
        assert.is_nil(clean("x"))
        assert.is_nil(clean({ d = 1e9, b = 1e9, at = now }))
        assert.is_nil(clean({ d = 100, b = 50, at = now }))
        assert.is_nil(clean({ d = 0 / 0, b = 50, at = now }))
        assert.is_nil(clean({ d = 100, b = 150, at = now + 86400 }))
        local many = {}
        for i = 1, 50 do many[i] = { g = 10, i = {} } end
        for i = 1, 90 do many[1].i[i] = i end
        many[2] = { g = 5000, i = { 1 } }
        many[3] = { g = 10, i = { "|cffff0000", 7 }, note = "hi" }
        local got = clean({ d = 100, b = 150, at = now, u = many, note = "|Hbad|h" })
        assert.is_nil(got.note)
        assert.is_true(#got.u <= c.ns.Sims.MAX_UPGRADES)
        assert.are.equal(c.ns.Sims.MAX_ITEMS, #got.u[1].i)
        assert.are.same({ g = 10, i = { 7 } }, got.u[2])
    end)
end)

describe("Sims page", function()
    local function visible(c, text)
        for _, f in ipairs(c.frames) do
            if f.GetText and helpers.plain(f:GetText()) == text and f:IsVisible() then return f end
        end
    end

    local function click(c, text)
        local f = assert(visible(c, text), "no " .. text)
        while f and not (f.scripts and f.scripts.OnClick) do f = f:GetParent() end
        f.scripts.OnClick(f, "LeftButton")
    end

    local function open(name)
        local world = helpers.world()
        local c = helpers.client({ name = name or "Ann", class = "ROGUE", rankIndex = 4, skipUI = false,
            allowMissing = true }, world)
        world:Advance(30)
        c.ns.char.setup = "done"
        c.ns.Ledger:State().pagesOn.sims = true
        wear(c)
        c.ns.UI:Toggle("sims")
        world:Advance(1)
        return c, world
    end

    it("imports a pasted file and shows the results and upgrades", function()
        local c, world = open()
        assert.is_not_nil(visible(c, "Not simmed yet"))
        click(c, "Import results")
        local dlg = c.env.GHOSTDialog
        dlg.paste:SetText("nonsense")
        click(c, "Import")
        assert.is_true(dlg:IsShown())
        assert.is_not_nil(visible(c, c.ns.Sims.ERRORS.format))
        dlg.paste:SetText(csv(RUN))
        click(c, "Import")
        world:Advance(1)
        assert.is_false(dlg:IsShown())
        assert.is_not_nil(visible(c, "1,060 +6.0%"))
        assert.is_not_nil(visible(c, "+60 DPS"))
        assert.is_not_nil(visible(c, "1 simmed"))
        assert.is_not_nil(visible(c, "Same as simmed"))
        click(c, "Clear")
        assert.is_not_nil(visible(c, "Not simmed yet"))
        assert.are.same({}, c.errors)
    end)

    it("copies the character's link", function()
        local c = open("Vegas Jacksyn")
        click(c, "WoWSims link")
        assert.is_not_nil(visible(c, "https://www.wowsims.com/forever/rogue/dps/?armory=us/Vegas-Jacksyn"))
        assert.are.same({}, c.errors)
    end)

    it("hands the gear to WowSims Exporter only when that addon is loaded", function()
        local c, world = open()
        assert.is_false(c.ns.Sims:OpenExporter())
        local opened
        c.env.C_AddOns.IsAddOnLoaded = function(name) return name == "WowSimsExporter" end
        local ace = c.env.LibStub:NewLibrary("AceAddon-3.0", 1)
        local addon = { CreateWindow = function(_, generate) opened = generate end }
        function ace.GetAddon(_, name) return name == "WowSimsExporter" and addon or nil end
        c.ns:Fire("SIMS_CHANGED")
        world:Advance(1)
        click(c, "Export gear")
        assert.is_true(opened)
        assert.are.same({}, c.errors)
    end)
end)
