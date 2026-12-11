-- Forever has only the retail profession functions (C_TradeSkillUI), so these specs open a made-up retail
-- profession window and check that the player's recipes are kept, reported to the guild, and never taken from
-- someone else's linked profession.

local helpers = require("helpers")

-- tradeSkill builds a C_TradeSkillUI with the given recipes: { id, learned, item } where item is what it makes.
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
    }
end

local RECIPES = { { 2660, true, 2862 }, { 2661, true, 3470 }, { 9999, false, 7955 }, { 7818, true, nil } }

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

    it("waits until the window's list is ready", function()
        local c = open({ ready = false })
        assert.is_nil(c.ns.char.recipes)
        assert.are.equal("not ready", c.ns.db.craftCheck.why)
    end)
end)
