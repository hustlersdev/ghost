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
end)
