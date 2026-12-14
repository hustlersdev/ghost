local helpers = require("helpers")

describe("LFG channel", function()
    local function channels(c, preset)
        local list = {}
        for i, n in pairs(preset or {}) do list[i] = n end
        local function find(name)
            for i, n in pairs(list) do
                if n:lower() == tostring(name):lower() then return i end
            end
        end
        c.env.GetChannelName = function(x)
            local i = type(x) == "number" and (list[x] and x) or find(x)
            if i then return i, list[i] end
            return 0
        end
        c.env.JoinTemporaryChannel = function(name)
            local i = 1
            while list[i] do i = i + 1 end
            list[i] = name
        end
        c.env.LeaveChannelByName = function(name)
            local i = find(name)
            if i then list[i] = nil end
        end
        c.env.GetChannelList = function()
            local idx, out = {}, {}
            for i in pairs(list) do idx[#idx + 1] = i end
            table.sort(idx)
            for _, i in ipairs(idx) do
                out[#out + 1] = i
                out[#out + 1] = list[i]
                out[#out + 1] = false
            end
            return unpack(out)
        end
        c.env.C_ChatInfo.SwapChatChannelsByChannelIndex = function(a, b) list[a], list[b] = list[b], list[a] end
        return list
    end

    local function client(opts, preset)
        local world = helpers.world()
        opts.login = false
        local c = helpers.client(opts, world)
        local list = channels(c, preset)
        c:Login()
        return c, world, list
    end

    local DEFAULTS = { "General", "Trade", "LocalDefense" }

    it("keeps guild members who are not recruiting out of the channel and leaves an old join", function()
        local c, world, list = client({ name = "Member" },
            { "GHOSTLFG", "General", "Trade", "LocalDefense" })
        world:Advance(60)
        for _, n in pairs(list) do assert.are_not.equal("GHOSTLFG", n) end
        assert.are.same({}, c.errors)
    end)

    it("leaves officers out until the guild recruits, then joins after the game's own channels", function()
        local c, world, list = client({ name = "Gm", rankIndex = 0, officer = true }, {})
        world:Advance(5)
        list[1], list[2], list[3] = DEFAULTS[1], DEFAULTS[2], DEFAULTS[3]
        world:Advance(60)
        assert.are.equal(0, (c.env.GetChannelName("GHOSTLFG")))
        assert.is_true(c.ns.Ledger:Add("recruit.set", { on = true, open = true }))
        world:Advance(5)
        assert.are.equal(4, (c.env.GetChannelName("GHOSTLFG")))
        assert.are.equal("General", list[1])
        assert.is_true(c.ns.Ledger:Add("recruit.set", { on = false }))
        world:Advance(5)
        assert.are.equal(0, (c.env.GetChannelName("GHOSTLFG")))
        assert.are.same({}, c.errors)
    end)

    it("waits for General before joining, so the channel never takes /1", function()
        local c, world, list = client({ name = "Solo", noGuild = true }, {})
        c.ns.Lfg:Listing().on = true
        world:Advance(40)
        assert.are.equal(0, (c.env.GetChannelName("GHOSTLFG")))
        list[1], list[2] = "General", "LocalDefense"
        world:Advance(20)
        assert.are.equal(3, (c.env.GetChannelName("GHOSTLFG")))
        assert.are.same({}, c.errors)
    end)

    it("moves itself behind channels that joined after it", function()
        local c, world, list = client({ name = "Gm", rankIndex = 0, officer = true },
            { "GHOSTLFG", "General", "Trade" })
        world:Advance(1)
        assert.is_true(c.ns.Ledger:Add("recruit.set", { on = true, open = true }))
        world:Advance(30)
        assert.are.same({ "General", "Trade", "GHOSTLFG" }, { list[1], list[2], list[3] })
        list[1], list[3], list[4] = "General", "Trade", "LocalDefense"
        list[2] = "GHOSTLFG"
        c:Fire("CHANNEL_UI_UPDATE")
        world:Advance(1)
        assert.are.same({ "General", "Trade", "LocalDefense", "GHOSTLFG" }, { list[1], list[2], list[3], list[4] })
        assert.are.same({}, c.errors)
    end)

    it("joins for a player without a guild only once listed or browsing", function()
        local c, world = client({ name = "Solo", noGuild = true }, DEFAULTS)
        world:Advance(60)
        assert.are.equal(0, (c.env.GetChannelName("GHOSTLFG")))
        c.ns.Lfg:Browse()
        world:Advance(1)
        assert.are.equal(4, (c.env.GetChannelName("GHOSTLFG")))
        assert.are.same({}, c.errors)
    end)
end)
