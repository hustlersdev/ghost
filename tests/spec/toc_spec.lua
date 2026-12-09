-- The TOC decides what the game loads and in which order, and a typo in it fails silently in game. These specs
-- read it the way the harness does and check that it still matches the files on disk.

local Client = require("wow.client")

describe("GHOST.toc", function()
    local root = os.getenv("GHOST_ADDON_ROOT") or "addon/GHOST/"
    local meta, files = Client.ReadToc(root .. "GHOST.toc")

    it("targets WoW: Forever and names both saved variables", function()
        assert.are.equal("16001", meta.Interface)
        assert.are.equal("GHOSTDB", meta.SavedVariables)
        assert.are.equal("GHOSTCharDB", meta.SavedVariablesPerCharacter)
        assert.is_string(meta.Version)
    end)

    it("lists only files that exist, each once", function()
        local seen = {}
        for _, file in ipairs(files) do
            assert.is_nil(seen[file], "listed twice: " .. file)
            seen[file] = true
            -- The companion writes Inbox.lua, so it is the one file the repo does not hold.
            if file ~= "Inbox.lua" then
                local f = io.open(root .. file, "r")
                assert.is_not_nil(f, "missing: " .. file)
                if f then f:close() end
            end
        end
    end)

    it("loads the libraries first and Core before any module", function()
        local core
        for i, file in ipairs(files) do
            if file == "Core.lua" then core = i end
        end
        assert.is_not_nil(core)
        for i, file in ipairs(files) do
            if i < core then
                assert.matches("^Libs/", file)
            else
                assert.is_nil(file:match("^Libs/"), file .. " comes after Core")
            end
        end
    end)
end)
