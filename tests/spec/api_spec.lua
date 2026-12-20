local helpers = require("helpers")

describe("ApiNames", function()
    it("matches the game globals in .luacheckrc", function()
        local f = assert(io.open(".luacheckrc", "r"))
        local text = f:read("*a")
        f:close()
        local block = text:match("local wow_read_globals = (%b{})")
        local want, seen = {}, {}
        for name in block:gmatch('"([%a_][%w_]*)"') do
            if not seen[name] then
                seen[name] = true
                want[#want + 1] = name
            end
        end
        local c = helpers.client({ login = false }):Load()
        assert.are.same(want, c.ns.API_NAMES)
    end)

    it("notes the game globals this client lacks at login", function()
        local c = helpers.client({})
        assert.is_table(c.ns.db.apiCheck)
        assert.is_table(c.ns.db.apiCheck.missing)
        assert.truthy(table.concat(c.ns.db.apiCheck.missing, ","):find("GetItemInfo", 1, true))
    end)

    it("notes the C_ functions and events this client lacks", function()
        local c = helpers.client({ login = false })
        c.env.C_EventUtils.IsEventValid = function(name) return name ~= "CRAFT_SHOW" end
        c:Login()
        local missing = "," .. table.concat(c.ns.db.apiCheck.missing, ",") .. ","
        assert.truthy(missing:find(",C_UI.Reload,", 1, true))
        assert.truthy(missing:find(",CRAFT_SHOW,", 1, true))
        assert.falsy(missing:find(",C_Timer.After,", 1, true))
        assert.falsy(missing:find(",PLAYER_LOGIN,", 1, true))
    end)

    it("falls back to the C_ functions when the old names are gone", function()
        local c = helpers.client({})
        local env = c.env
        env.GetGuildRosterMOTD, env.GetGuildInfoText, env.IsEncounterInProgress = nil, nil, nil
        env.GetCVar, env.ReloadUI = nil, nil
        env.C_GuildInfo.GetMOTD = function() return "Raid at 8" end
        env.C_GuildInfo.GetInfoText = function() return "Rules" end
        env.C_InstanceEncounter = { IsEncounterInProgress = function() return true end }
        env.C_CVar = { GetCVar = function() return "0" end }
        local reloads = 0
        env.C_UI = { Reload = function() reloads = reloads + 1 end }
        assert.are.equal("Raid at 8", c.ns.GetGuildMOTD())
        assert.are.equal("Rules", c.ns.GetGuildInfoText())
        assert.is_true(c.ns.IsEncounterInProgress())
        assert.are.equal("0", c.ns.GetCVar("Sound_EnableSFX"))
        c.ns.ReloadUI()
        assert.are.equal(1, reloads)
    end)

    it("does nothing when neither name exists", function()
        local c = helpers.client({})
        c.env.ReloadUI, c.env.GetGuildRosterMOTD = nil, nil
        c.env.C_GuildInfo.GetMOTD = nil
        assert.is_nil(c.ns.GetGuildMOTD())
        assert.has_no.errors(function() c.ns.ReloadUI() end)
    end)
end)
