-- The shared sortable heads: clicks cycle a column up, down and out, sorts stack with the last click leading, and
-- empty values go last whichever way a column sorts.

local helpers = require("helpers")

describe("UI.NewSort", function()
    local UI
    before_each(function()
        local me = helpers.client({ name = "Ann", skipUI = false, allowMissing = true })
        UI = me.ns.UI
    end)

    local rows = function()
        return { { n = "b", v = 2 }, { n = "a", v = nil }, { n = "c", v = 1 }, { n = "d", v = 2 } }
    end
    local names = function(list)
        local out = {}
        for i, r in ipairs(list) do out[i] = r.n end
        return table.concat(out)
    end

    it("cycles a column up, down and out", function()
        local s = UI.NewSort({ v = function(r) return r.v end }, function(x, y) return x.n < y.n end)
        assert.are.equal("abcd", names(s:Apply(rows())))
        s:Cycle("v")
        assert.are.equal("cbda", names(s:Apply(rows())))
        s:Cycle("v")
        assert.are.equal("bdca", names(s:Apply(rows())))
        s:Cycle("v")
        assert.are.equal("abcd", names(s:Apply(rows())))
    end)

    it("stacks sorts with the last click leading", function()
        local s = UI.NewSort({ v = function(r) return r.v end, n = function(r) return r.n end })
        s:Cycle("n"); s:Cycle("n")
        s:Cycle("v")
        assert.are.equal("cdba", names(s:Apply(rows())))
    end)
end)
