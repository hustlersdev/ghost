local helpers = require("helpers")

local LINK = "|cff1eff00|Hitem:2589::::::::60:::::|h[Linen Cloth]|h|r"
local LINK2 = "|cffffffff|Hitem:2592::::::::60:::::|h[Wool Cloth]|h|r"

local function tsm(prices)
    return {
        GetCustomPriceValue = function(source, itemString)
            local id = tonumber(itemString:match("^i:(%d+)$"))
            local p = id and prices[id]
            return p and p[source] or nil
        end,
    }
end

local function auctionator(prices, ages)
    return { API = { v1 = {
        GetAuctionPriceByItemID = function(caller, id)
            assert(caller == "GHOST")
            return prices[id]
        end,
        GetAuctionAgeByItemID = function(_, id) return ages and ages[id] end,
    } } }
end

local function whispers(c)
    local out = {}
    for _, line in ipairs(c.chat) do
        if line.chatType == "WHISPER" then out[#out + 1] = line end
    end
    return out
end

local function answerer(world, name, globals, on)
    local c = helpers.client({ name = name, globals = globals }, world)
    if on ~= false then c.ns.PriceCheck:SetEnabled(true) end
    return c
end

local function ask(world, text, sender, ...)
    for _, c in ipairs({ ... }) do c:Fire("CHAT_MSG_GUILD", text, sender) end
    world:Advance(5)
end

describe("Price check", function()
    it("is off by default and prefers TSM", function()
        local c = helpers.client()
        assert.is_false(c.ns.PriceCheck:Enabled())
        assert.are.equal("tsm", c.ns.PriceCheck:Source())
    end)

    it("formats gold, silver and copper", function()
        local PC = helpers.client().ns.PriceCheck
        assert.are.equal("12g 34s", PC.Money(123456))
        assert.are.equal("3s 5c", PC.Money(305))
        assert.are.equal("7c", PC.Money(7))
        assert.are.equal("1g", PC.Money(10001))
    end)

    it("stays quiet when off", function()
        local world = helpers.world()
        local c = answerer(world, "Ann", { TSM_API = tsm({ [2589] = { DBMarket = 500 } }) }, false)
        ask(world, "?" .. LINK, "Zed", c)
        assert.are.equal(0, #whispers(c))
    end)

    it("whispers the asker one TSM price", function()
        local world = helpers.world()
        local c = answerer(world, "Ann", { TSM_API = tsm({ [2589] = { DBMarket = 1250, DBMinBuyout = 990 } }) })
        ask(world, "?" .. LINK, "Zed", c)
        local w = whispers(c)
        assert.are.equal(1, #w)
        assert.are.equal("Zed", w[1].target)
        assert.are.equal("GHOST price: " .. LINK .. " - market 12s 50c - min buyout 9s 90c (TSM)", w[1].text)
    end)

    it("ignores lines that are not asks", function()
        local world = helpers.world()
        local c = answerer(world, "Ann", { TSM_API = tsm({ [2589] = { DBMarket = 500 } }) })
        ask(world, "selling " .. LINK, "Zed", c)
        ask(world, "?anyone around", "Yan", c)
        assert.are.equal(0, #whispers(c))
    end)

    it("falls back to Auctionator when TSM is missing", function()
        local world = helpers.world()
        local c = answerer(world, "Ann", { Auctionator = auctionator({ [2589] = 4200 }, { [2589] = 2 }) })
        ask(world, "?" .. LINK, "Zed", c)
        assert.are.equal("GHOST price: " .. LINK .. " - auction 42s (Auctionator scan 2 days ago)",
            whispers(c)[1].text)
    end)

    it("uses Auctionator first when picked, TSM when it has no price", function()
        local world = helpers.world()
        local c = answerer(world, "Ann", {
            TSM_API = tsm({ [2589] = { DBMarket = 100 }, [2592] = { DBMarket = 300 } }),
            Auctionator = auctionator({ [2589] = 200 }),
        })
        c.ns.PriceCheck:SetSource("auctionator")
        ask(world, "? " .. LINK .. " " .. LINK2, "Zed", c)
        local w = whispers(c)
        assert.are.equal(2, #w)
        assert.truthy(w[1].text:find("auction 2s (Auctionator)", 1, true))
        assert.truthy(w[2].text:find("market 3s (TSM)", 1, true))
    end)

    it("has one of several GHOST users answer", function()
        local world = helpers.world()
        local g = { TSM_API = tsm({ [2589] = { DBMarket = 500 } }) }
        local ann, bob, cat = answerer(world, "Ann", g), answerer(world, "Bob", g), answerer(world, "Cat", g)
        ask(world, "?" .. LINK, "Zed", ann, bob, cat)
        assert.are.equal(1, #whispers(ann) + #whispers(bob) + #whispers(cat))
    end)

    it("lets the user with more prices answer", function()
        local world = helpers.world()
        local ann = answerer(world, "Ann", { TSM_API = tsm({ [2589] = { DBMarket = 500 } }) })
        local both = { [2589] = { DBMarket = 500 }, [2592] = { DBMarket = 9 } }
        local bob = answerer(world, "Bob", { TSM_API = tsm(both) })
        ask(world, "?" .. LINK .. LINK2, "Zed", ann, bob)
        assert.are.equal(0, #whispers(ann))
        assert.are.equal(2, #whispers(bob))
    end)

    it("answers a user with data when another has none", function()
        local world = helpers.world()
        local ann = answerer(world, "Ann", { TSM_API = tsm({}) })
        local bob = answerer(world, "Bob", { TSM_API = tsm({ [2589] = { DBMarket = 500 } }) })
        ask(world, "?" .. LINK, "Zed", ann, bob)
        assert.are.equal(0, #whispers(ann))
        assert.are.equal(1, #whispers(bob))
    end)

    it("ignores the same asker again within the gap", function()
        local world = helpers.world()
        local c = answerer(world, "Ann", { TSM_API = tsm({ [2589] = { DBMarket = 500 } }) })
        ask(world, "?" .. LINK, "Zed", c)
        ask(world, "?" .. LINK, "Zed", c)
        assert.are.equal(1, #whispers(c))
        world:Advance(c.ns.PriceCheck.ASKER_GAP)
        ask(world, "?" .. LINK, "Zed", c)
        assert.are.equal(2, #whispers(c))
    end)

    it("caps whispers per minute", function()
        local world = helpers.world()
        local c = answerer(world, "Ann", { TSM_API = tsm({ [2589] = { DBMarket = 500 } }) })
        for i = 1, c.ns.PriceCheck.PER_MINUTE + 5 do
            c:Fire("CHAT_MSG_GUILD", "?" .. LINK, "Asker" .. i)
            world:Advance(2)
        end
        assert.are.equal(c.ns.PriceCheck.PER_MINUTE, #whispers(c))
    end)

    it("answers at most three items and never echoes the asker's text", function()
        local world = helpers.world()
        local prices = {}
        for id = 1, 5 do prices[id] = { DBMarket = 100 } end
        local c = answerer(world, "Ann", { TSM_API = tsm(prices) })
        local text = "?"
        for id = 1, 5 do text = text .. "|cffffffff|Hitem:" .. id .. "|h[A|Hx]|h|r" end
        ask(world, text, "Zed", c)
        local w = whispers(c)
        assert.are.equal(3, #w)
        for _, line in ipairs(w) do
            assert.is_nil(line.text:find("|Hx", 1, true))
            assert.truthy(line.text:find("^GHOST price: item %d"))
        end
    end)

    it("answers whispered asks from guildmates only", function()
        local world = helpers.world()
        local c = answerer(world, "Ann", { TSM_API = tsm({}) })
        local bob = helpers.client({ name = "Bob" }, world)
        world:Advance(c.ns.Self.LOGIN_DELAY_MAX + 5)
        c:Fire("CHAT_MSG_WHISPER", "?" .. LINK, "Stranger")
        world:Advance(2)
        assert.are.equal(0, #whispers(c))
        c:Fire("CHAT_MSG_WHISPER", "?" .. LINK, bob:FullName())
        world:Advance(2)
        local w = whispers(c)
        assert.are.equal(1, #w)
        assert.are.equal("GHOST price: " .. LINK .. " - no auction data", w[1].text)
    end)

    it("refuses bad claims", function()
        local c = answerer(helpers.world(), "Ann", { TSM_API = tsm({}) })
        local PC = c.ns.PriceCheck
        assert.has_no.errors(function()
            PC:OnClaim({ q = "zz", n = 1 }, "Bob", "GUILD")
            PC:OnClaim({ q = "0000000a", n = 99 }, "Bob", "GUILD")
            PC:OnClaim({ q = "0000000a", n = "x" }, "Bob", "WHISPER")
        end)
    end)

    it("shows its own whispered replies unless hiding is on", function()
        local world = helpers.world()
        local c = answerer(world, "Ann", { TSM_API = tsm({ [2589] = { DBMarket = 500 } }) })
        ask(world, "?" .. LINK, "Zed", c)
        local sent = whispers(c)[1].text
        assert.is_false(c.ns.PriceCheck.HideOwn(sent))
        c.ns.PriceCheck:SetHideReplies(true)
        assert.is_true(c.ns.PriceCheck.HideOwn(sent))
        assert.is_false(c.ns.PriceCheck.HideOwn("hello"))
    end)
end)
