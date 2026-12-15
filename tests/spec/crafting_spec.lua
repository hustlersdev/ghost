local helpers = require("helpers")

local function tradeSkill(prof, recipes, flags)
    flags = flags or {}
    local byId = {}
    for _, r in ipairs(recipes) do byId[r[1]] = r end
    return {
        GetBaseProfessionInfo = function()
            if flags.noBase then return nil end
            return { professionName = prof }
        end,
        GetChildProfessionInfo = function()
            return { parentProfessionName = prof, professionName = "Classic " .. prof }
        end,
        IsTradeSkillReady = function() return flags.ready ~= false end,
        IsTradeSkillLinked = function() return flags.linked or false end,
        IsTradeSkillGuild = function() return false end,
        IsNPCCrafting = function() return false end,
        GetAllRecipeIDs = function()
            local ids = {}
            for _, r in ipairs(recipes) do ids[#ids + 1] = r[1] end
            return ids
        end,
        GetRecipeInfo = function(id) return { recipeID = id, learned = byId[id][2] } end,
        GetRecipeItemLink = function(id)
            local item = byId[id][3]
            return item and ("|cffffffff|Hitem:" .. item .. "::::|h[Thing]|h|r") or nil
        end,
        GetRecipeSchematic = function(id)
            local made = byId[id][5] or 1
            return { reagentSlotSchematics = byId[id][4], quantityMin = made, quantityMax = made }
        end,
    }
end

local function slot(count, kind, ...)
    local reagents = {}
    for i, item in ipairs({ ... }) do reagents[i] = { itemID = item } end
    return { quantityRequired = count, reagentType = kind, required = kind == 1, reagents = reagents }
end

local RECIPES = { { 2660, true, 2862, { slot(1, 1, 2835) }, 2 },
    { 2661, true, 3470, { slot(2, 1, 2840, 2841), slot(1, 2, 999), slot(3, 1, 2880) } },
    { 9999, false, 7955, { slot(9, 1, 1) } }, { 7818, true, nil } }

local function open(flags)
    local c, world = helpers.client({ globals = { C_TradeSkillUI = tradeSkill("Blacksmithing", RECIPES, flags) } })
    world:Advance(c.ns.Self.LOGIN_DELAY_MAX + 1)
    c:Fire("TRADE_SKILL_SHOW")
    c:Fire("TRADE_SKILL_LIST_UPDATE")
    world:Advance(c.ns.Crafting.SCAN_DELAY + 5)
    return c, world
end

describe("Crafting on Forever", function()
    it("keeps the learned recipes of the open profession", function()
        local c = open()
        assert.are.same({ -7818, 2862, 3470 }, c.ns.char.recipes.Blacksmithing)
        assert.are.equal(3, c.ns.db.craftCheck.count)
        assert.are.equal("Blacksmithing", c.ns.db.craftCheck.prof)
    end)

    it("sends the recipes to the guild in the player's report", function()
        local c = open()
        local rec
        for _, env in ipairs(helpers.decodeSent(c)) do
            if env.t == "REPORT" and env.d.rec then rec = env.d.rec end
        end
        assert.are.same({ -7818, 2862, 3470 }, rec and rec.Blacksmithing)
        local list = c.ns.Crafting:Index()
        assert.are.equal(3, #list)
    end)

    it("names the profession from the child profession when the base one is missing", function()
        local c = open({ noBase = true })
        assert.are.same({ -7818, 2862, 3470 }, c.ns.char.recipes.Blacksmithing)
    end)

    it("never keeps a linked profession's recipes", function()
        local c = open({ linked = true })
        assert.is_nil(c.ns.char.recipes)
        assert.are.equal("not own", c.ns.db.craftCheck.why)
    end)

    it("keeps what each recipe takes, without optional reagents", function()
        local c = open()
        local Crafting = c.ns.Crafting
        local plain = Crafting:Mats(3470)
        assert.are.same({ 2840, 2, 2880, 3 }, { plain[1], plain[2], plain[3], plain[4] })
        assert.are.equal(4, #plain)
        assert.is_nil(plain.n)
        assert.are.equal(2, Crafting:Mats(2862).n)
        assert.is_nil(Crafting:Mats(7955))
        assert.is_nil(Crafting:Mats(-7818))
        assert.are.equal(2, c.ns.db.craftCheck.mats)
    end)

    it("tells the guild the materials once, outside the report", function()
        local c, world = open()
        local function sent()
            local n, last = 0, nil
            for _, env in ipairs(helpers.decodeSent(c)) do
                if env.t == "MATS" then n, last = n + 1, env end
                if env.t == "REPORT" then assert.is_nil(env.d.mats) end
            end
            return n, last
        end
        local n, last = sent()
        assert.are.equal(1, n)
        assert.are.equal("GUILD", last.channel)
        assert.are.same({ [2862] = { 2835, 1, n = 2, o = 1 }, [3470] = { 2840, 2, 2880, 3, o = 1 } }, last.d.m)
        c:Fire("TRADE_SKILL_LIST_UPDATE")
        world:Advance(10)
        assert.are.equal(1, (sent()))
    end)

    it("answers a guildmate who lacks the materials, and the answer is kept", function()
        local c, world = open()
        local late = helpers.client({ name = "Late" }, world)
        world:Advance(120)
        assert.is_nil(late.ns.Crafting:Mats(3470))
        assert.is_true(late.ns.Crafting:AskMats({ { id = 3470 }, { id = 2862 }, { id = 12345 } }))
        assert.is_false(late.ns.Crafting:AskMats({ { id = 3470 } }))
        world:Advance(15)
        assert.are.same({ 2840, 2, 2880, 3 }, late.ns.Crafting:Mats(3470))
        assert.are.equal(2, late.ns.Crafting:Mats(2862).n)
        assert.is_nil(late.ns.Crafting:Mats(12345))
        c:Logout()
        local third = helpers.client({ name = "Third" }, world)
        world:Advance(120)
        third.ns.Crafting:AskMats({ { id = 3470 } })
        world:Advance(20)
        assert.are.same({ 2840, 2, 2880, 3 }, third.ns.Crafting:Mats(3470))
    end)

    it("takes only sound materials from others, and never over the player's own", function()
        local c = open()
        local Crafting = c.ns.Crafting
        assert.is_nil(Crafting._cleanMats({ "x", 2 }))
        assert.is_nil(Crafting._cleanMats({ 5, 0 }))
        assert.are.same({ 5, 2 }, Crafting._cleanMats({ 5, 2, 6 }))
        assert.are.same({ 5, 2, n = 2, x = 4 }, Crafting._cleanMats({ 5, 2, n = 2, x = 4, junk = "y" }))
        c.ns.Comm:Receive(helpers.envelope(c, "MATS", { m = { [3470] = { 1, 1 }, [50] = { 7, 8 }, bad = { 1, 1 } } }),
            "GUILD", "Other-Realm")
        assert.are.equal(2840, Crafting:Mats(3470)[1])
        assert.are.same({ 7, 8 }, Crafting:Mats(50))
        assert.is_nil(Crafting:Mats("bad"))
        c.ns.Comm:Receive(helpers.envelope(c, "MATS", { m = { [50] = { 9, 9 } } }), "GUILD", "Other-Realm")
        assert.are.same({ 7, 8 }, Crafting:Mats(50))
        c.ns.Comm:Receive(helpers.envelope(c, "MATS", { m = { [50] = { 9, 9, o = 1 } } }), "GUILD", "Other-Realm")
        assert.are.same({ 9, 9 }, Crafting:Mats(50))
        local before = #helpers.decodeSent(c)
        c.ns.Comm:Receive(helpers.envelope(c, "MATS", { m = { [3470] = { 1, 1, o = 1 } } }), "GUILD", "Other-Realm")
        assert.are.equal(2840, Crafting:Mats(3470)[1])
        c.world:Advance(120)
        local sent = helpers.decodeSent(c)
        assert.is_true(#sent > before)
        assert.are.equal("MATS", sent[#sent].t)
        assert.are.equal(2840, sent[#sent].d.m[3470][1])
    end)

    it("drops the recipes of a profession the character no longer has, when the names can be trusted", function()
        local Self = open().ns.Self
        local recipes = { Alchemy = { 1 }, Cooking = { 2 }, Mining = { 3 } }
        assert.is_false(Self._dropLost(recipes, { { name = "Alchemy" } }, false))
        assert.is_false(Self._dropLost(recipes, { { name = "Alchimie" } }, true))
        assert.is_true(Self._dropLost(recipes, { { name = "Alchemy" }, { name = "Cooking" } }, true))
        assert.are.same({ Alchemy = { 1 }, Cooking = { 2 } }, recipes)
        assert.are.equal(Self._signature({ a = 1, time = 5, b = { 2, 3 } }, "time"),
            Self._signature({ b = { 2, 3 }, a = 1, time = 9 }, "time"))
    end)

    it("opens a recipe's details and a request filled in with it", function()
        local c, world = helpers.client({ skipUI = false, allowMissing = true,
            globals = { C_TradeSkillUI = tradeSkill("Blacksmithing", RECIPES) } })
        world:Advance(c.ns.Self.LOGIN_DELAY_MAX + 1)
        c:Fire("TRADE_SKILL_SHOW")
        world:Advance(10)
        c.ns.UI:ShowPage("crafting")
        world:Advance(1)
        local row
        for _, f in ipairs(c.frames) do
            if f.entry and f.request and f.entry.id == 3470 then row = f end
        end
        local function shownCounts()
            local out = {}
            for _, f in ipairs(c.frames) do
                if f.entry and f.count and f:IsVisible() then out[#out + 1] = f.entry.id .. "x" .. f.count:GetText() end
            end
            table.sort(out)
            return table.concat(out, " ")
        end
        assert.are.equal("", shownCounts())
        row:RunScript("OnClick")
        assert.are.equal("2840x2 2880x3", shownCounts())
        row:RunScript("OnClick")
        world:Advance(2)
        assert.are.equal("", shownCounts())
        row.request:RunScript("OnClick")
        assert.are.equal("2840x2 2880x3", shownCounts())
        local post
        for _, f in ipairs(c.frames) do
            if f:GetText() == "Post" and f:IsVisible() and f.scripts.OnClick then post = f end
        end
        post:RunScript("OnClick")
        local crafts = c.ns.Ledger:Crafts()
        assert.are.equal(3470, crafts[1].item)
        assert.are.equal("req", crafts[1].mats)
        c.ns.UI._craftRequest(nil)
        world:Advance(1)
        assert.are.same({}, c.errors)
    end)

    it("shows crafters in class colour and each thing's slot or type, and finds by it", function()
        local recipes = { { 1, true, 101 }, { 2, true, 102 }, { 3, true, 103 }, { 4, true, 104 }, { 5, true, nil } }
        local items = {
            [101] = { "Runecloth Robe", "Armor", "Cloth", "INVTYPE_ROBE", 4, 1 },
            [102] = { "Healing Potion", "Consumable", "Potion", "", 0, 1 },
            [103] = { "Arcanite Bar", "Trade Goods", "Metal", "INVTYPE_NON_EQUIP_IGNORE", 7, 7 },
            [104] = { "Rough Dynamite", "Trade Goods", "Explosives", "", 7, 2 },
        }
        local c, world = helpers.client({ skipUI = false, allowMissing = true, globals = {
            C_TradeSkillUI = tradeSkill("Tailoring", recipes), INVTYPE_ROBE = "Chest", INVTYPE_WRIST = "Wrist",
            C_Spell = { GetSpellInfo = function() return { name = "Enchant Bracer - Minor Health" } end },
            C_Item = {
                GetItemInfo = function(id)
                    local i = items[id]
                    if i then return i[1], nil, 1, id - 40, 1, i[2], i[3], 1, i[4], 1, 1, i[5], i[6] end
                end,
                GetItemInfoInstant = function(id)
                    local i = items[id]
                    if i then return id, i[2], i[3], i[4], 1, i[5], i[6] end
                end,
            } } })
        world:Advance(c.ns.Self.LOGIN_DELAY_MAX + 1)
        c:Fire("TRADE_SKILL_SHOW")
        world:Advance(10)
        c.ns.UI:ShowPage("crafting")
        world:Advance(1)
        local search
        local function listed()
            local out = {}
            for _, f in ipairs(c.frames) do
                if f.entry and f.request and f:IsVisible() then out[f.entry.id] = f.cells end
            end
            return out
        end
        local cells = listed()
        assert.are.equal("Chest", cells[101].slot:GetText())
        assert.are.equal("Consumable", cells[102].slot:GetText())
        assert.are.equal("Material", cells[103].slot:GetText())
        assert.are.equal("Explosive", cells[104].slot:GetText())
        assert.are.equal("Wrist", cells[-5].slot:GetText())
        local function order()
            local out = {}
            for _, f in ipairs(c.frames) do
                if f.entry and f.request and f:IsVisible() then out[#out + 1] = f.entry.id end
            end
            return out
        end
        local function click(column)
            for _, f in ipairs(c.frames) do
                if f.key == column and f.arrow and f.order and f:IsVisible() then
                    f:RunScript("OnClick")
                    return f
                end
            end
        end
        assert.are.same({ 103, -5, 102, 104, 101 }, order())
        local header = click("slot")
        assert.are.same({ 101, 102, 104, 103, -5 }, order())
        assert.is_true(header.arrow:IsShown())
        click("slot")
        assert.are.same({ -5, 103, 104, 102, 101 }, order())
        click("prof")
        assert.are.same({ -5, 103, 104, 102, 101 }, order())
        click("slot")
        assert.is_false(header.arrow:IsShown())
        click("prof")
        click("prof")
        click("item")
        click("item")
        assert.are.same({ 101, 104, 102, -5, 103 }, order())
        cells = listed()
        assert.are.equal("61", tostring(cells[101].ilvl:GetText()))
        assert.are.equal("", cells[102].ilvl:GetText())
        assert.are.equal("", cells[-5].ilvl:GetText())
        click("item")
        click("ilvl")
        assert.are.same({ 101, 103, -5, 102, 104 }, order())
        click("ilvl")
        assert.are.same({ 101, 103, -5, 102, 104 }, order())
        cells = listed()
        local key = c.ns:PlayerKey()
        local r, g, b = c.ns.UI.ClassColor(key)
        assert.is_false(r == 1 and g == 1 and b == 1)
        local member = c.ns.Roster:Get(key)
        if not member.online then r, g, b = (r + 0.6) / 2, (g + 0.6) / 2, (b + 0.6) / 2 end
        assert.are.equal("|Hghostname:" .. key .. "|h" ..
            string.format("|cff%02x%02x%02x%s|r", r * 255, g * 255, b * 255, member.name) .. "|h",
            cells[101].crafters:GetText())
        for _, f in ipairs(c.frames) do
            if f.ghostTarget and f:IsVisible() then search = f end
        end
        assert.is_truthy(search)
        search:SetText("cloth chest")
        search:RunScript("OnTextChanged")
        world:Advance(2)
        cells = listed()
        assert.is_truthy(cells[101])
        assert.is_nil(cells[102])
        assert.are.same({}, c.errors)
    end)

    it("tells online crafters who know it, or only the named one, with the details, once", function()
        local smith = open()
        local world = smith.world
        local other = helpers.client({ name = "Anvil",
            globals = { C_TradeSkillUI = tradeSkill("Blacksmithing", RECIPES) } }, world)
        world:Advance(other.ns.Self.LOGIN_DELAY_MAX + 1)
        other:Fire("TRADE_SKILL_SHOW")
        world:Advance(other.ns.Crafting.SCAN_DELAY + 5)
        local asker = helpers.client({ name = "Asker" }, world)
        world:Advance(120)
        local function notices(c)
            local out = {}
            for _, line in ipairs(c.printed) do
                if line:find("Craft request from", 1, true) then out[#out + 1] = line end
            end
            c.printed = {}
            return out
        end
        notices(smith)
        notices(other)
        local L = asker.ns.Ledger
        assert.is_truthy(L:Add("craft.add", { id = L:NewId("c"), item = 3470, name = "Thing", mats = "req",
            note = "Two please" }))
        world:Advance(30)
        local seen = notices(smith)
        assert.are.equal(1, #seen)
        assert.is_truthy(seen[1]:find("Craft request from Asker: [Thing], mats from requester. Note: Two please. "
            .. "Open to the guild.", 1, true))
        assert.are.equal(1, #notices(other))
        assert.is_truthy(L:Add("craft.add", { id = L:NewId("c"), item = 3470, name = "Thing", mats = "crafter",
            to = "Tester-Realm" }))
        world:Advance(30)
        seen = notices(smith)
        assert.are.equal(1, #seen)
        assert.is_truthy(seen[1]:find("crafter's mats. Asked by name.", 1, true))
        assert.are.same({}, notices(other))
        asker.ns.Ledger:Add("craft.add", { id = L:NewId("c"), item = 1234, name = "Other", mats = "req" })
        world:Advance(30)
        assert.are.same({}, notices(smith))
        assert.are.same({}, notices(asker))
        for _, c in ipairs({ smith, other, asker }) do
            for _, line in ipairs(c.chat) do assert.are_not.equal("WHISPER", line.chatType) end
        end
        assert.are.same({}, smith.errors)
    end)

    it("flashes the Crafting tab and opens the requests column for a request the player can make", function()
        local world = helpers.world()
        local smith = helpers.client({ name = "Tester", skipUI = false, allowMissing = true,
            globals = { C_TradeSkillUI = tradeSkill("Blacksmithing", RECIPES) } }, world)
        local asker = helpers.client({ name = "Asker", skipUI = false, allowMissing = true }, world)
        world:Advance(smith.ns.Self.LOGIN_DELAY_MAX + 1)
        smith:Fire("TRADE_SKILL_SHOW")
        world:Advance(smith.ns.Crafting.SCAN_DELAY + 30)
        smith.ns.UI:ShowPage("crafting")
        world:Advance(2)
        assert.is_true(smith.ns.char.folds["crafting.requests"])
        smith.ns.UI:ShowPage("overview")
        assert.is_false(smith.ns.UI:TabAlert("crafting"))
        local L = asker.ns.Ledger
        assert.is_truthy(L:Add("craft.add", { id = L:NewId("c"), item = 1234, name = "Other", mats = "req" }))
        world:Advance(10)
        assert.is_false(smith.ns.UI:TabAlert("crafting"))
        assert.is_truthy(L:Add("craft.add", { id = L:NewId("c"), item = 3470, name = "Thing", mats = "req" }))
        world:Advance(10)
        assert.is_true(smith.ns.UI:TabAlert("crafting"))
        assert.is_false(asker.ns.UI:TabAlert("crafting"))
        smith.ns.UI:ShowPage("crafting")
        world:Advance(2)
        assert.is_false(smith.ns.UI:TabAlert("crafting"))
        assert.is_nil(smith.ns.char.folds["crafting.requests"])
        assert.are.same({}, smith.errors)
        assert.are.same({}, asker.errors)
    end)

    it("stops flashing the Crafting tab once the named crafter declines", function()
        local world = helpers.world()
        local smith = helpers.client({ name = "Tester", skipUI = false, allowMissing = true,
            globals = { C_TradeSkillUI = tradeSkill("Blacksmithing", RECIPES) } }, world)
        local asker = helpers.client({ name = "Asker", skipUI = false, allowMissing = true }, world)
        world:Advance(smith.ns.Self.LOGIN_DELAY_MAX + 1)
        smith:Fire("TRADE_SKILL_SHOW")
        world:Advance(smith.ns.Crafting.SCAN_DELAY + 30)
        smith.ns.UI:ShowPage("overview")
        local id = asker.ns.Ledger:NewId("c")
        assert.is_truthy(asker.ns.Ledger:Add("craft.add",
            { id = id, item = 3470, name = "Thing", mats = "req", to = smith.ns:PlayerKey() }))
        world:Advance(10)
        assert.is_true(smith.ns.UI:TabAlert("crafting"))
        assert.is_truthy(smith.ns.Ledger:Add("craft.step", { id = id, op = "decline" }))
        world:Advance(10)
        assert.is_false(smith.ns.UI:TabAlert("crafting"))
        assert.are.same({}, smith.errors)
    end)

    it("tells a crafter at login about requests posted while they were offline", function()
        local smith, world = open()
        local asker = helpers.client({ name = "Asker" }, world)
        world:Advance(120)
        smith:Logout()
        world:Advance(60)
        local L = asker.ns.Ledger
        assert.is_truthy(L:Add("craft.add", { id = L:NewId("c"), item = 3470, name = "Thing", mats = "req",
            to = "Tester-Realm" }))
        assert.is_truthy(L:Add("craft.add", { id = L:NewId("c"), item = 2862, name = "Stone", mats = "talk" }))
        assert.is_truthy(L:Add("craft.add", { id = L:NewId("c"), item = 1234, name = "Other", mats = "talk" }))
        world:Advance(60)
        smith.printed = {}
        smith:Login()
        world:Advance(120)
        local notices = {}
        for _, line in ipairs(smith.printed) do
            if line:find("craft request", 1, true) then notices[#notices + 1] = line end
        end
        assert.are.equal(1, #notices, table.concat(smith.printed, "\n"))
        assert.is_truthy(notices[1]:find("2 craft requests came in while offline", 1, true))
        assert.is_truthy(notices[1]:find("[Thing] for Asker, mats from requester (asked by name)", 1, true))
        assert.is_truthy(notices[1]:find("[Stone] for Asker, mats to discuss", 1, true))
        assert.is_nil(notices[1]:find("Other", 1, true))
        smith:Logout()
        world:Advance(10)
        smith.printed = {}
        smith:Login()
        world:Advance(120)
        for _, line in ipairs(smith.printed) do assert.is_nil(line:find("craft request", 1, true)) end
        smith.ns.char.craftNotice = false
        smith:Logout()
        world:Advance(10)
        assert.is_truthy(L:Add("craft.add", { id = L:NewId("c"), item = 3470, name = "Thing", mats = "req" }))
        world:Advance(60)
        smith.printed = {}
        smith:Login()
        world:Advance(120)
        for _, line in ipairs(smith.printed) do assert.is_nil(line:find("craft request", 1, true)) end
        assert.are.same({}, smith.errors)
        assert.are.same({}, asker.errors)
    end)

    it("stores the crafter a request names, but not the requester themselves", function()
        local c = helpers.client({ name = "Asker" })
        c.world:Advance(30)
        local L = c.ns.Ledger
        L:Add("craft.add", { id = "c1", item = 3470, mats = "req", to = "Tester-Realm" })
        L:Add("craft.add", { id = "c2", item = 3470, mats = "req", to = "Asker-Realm" })
        local byId = {}
        for _, r in ipairs(L:Crafts()) do byId[r.id] = r end
        assert.are.equal("Tester-Realm", byId.c1.to)
        assert.is_nil(byId.c2.to)
    end)

    it("reminds once about a crafting profession whose window was never opened", function()
        local Crafting = helpers.client({}).ns.Crafting
        local profs = { { name = "Blacksmithing", skill = 85 }, { name = "Mining", skill = 282 },
            { name = "Cooking", skill = 5 }, { name = "Tailoring", skill = 0 } }
        local hinted = {}
        assert.are.same({ "Blacksmithing", "Cooking" }, Crafting:Unshared(profs, nil, hinted))
        assert.are.same({ "Cooking" }, Crafting:Unshared(profs, { Blacksmithing = { 1 } }, hinted))
        hinted.Cooking = true
        assert.are.same({}, Crafting:Unshared(profs, { Blacksmithing = { 1 } }, hinted))
    end)

    it("waits until the window's list is ready", function()
        local c = open({ ready = false })
        assert.is_nil(c.ns.char.recipes)
        assert.are.equal("not ready", c.ns.db.craftCheck.why)
    end)
end)
