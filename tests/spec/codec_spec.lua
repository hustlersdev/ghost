-- Codec turns tables into text for addon messages and back. Everything it decodes comes from another player's
-- client, so besides round trips these specs feed it broken and hostile input and expect a clean refusal.

local helpers = require("helpers")

describe("Codec", function()
    local c, Codec

    before_each(function()
        c = helpers.client()
        Codec = c.ns.Codec
    end)

    describe("round trips", function()
        it("returns an equal table for nested values of every kind", function()
            local data = {
                n = 42, neg = -7, float = 61.4, big = 4e9, yes = true, no = false,
                text = "Orgrimmar · Valley of Strength",
                list = { "a", "b", { deep = { deeper = { 1, 2, 3 } } } },
                [5] = "five",
                link = "|cffa335ee|Hitem:16800::::::::60:::::|h[Arcanist Boots]|h|r",
            }
            local text = assert(Codec.Encode(data))
            local ok, back = Codec.Decode(text)
            assert.is_true(ok)
            assert.are.same(data, back)
        end)

        it("carries every byte value inside a string", function()
            local bytes = {}
            for i = 0, 255 do bytes[#bytes + 1] = string.char(i) end
            local data = { s = table.concat(bytes) }
            local ok, back = Codec.Decode(Codec.Encode(data))
            assert.is_true(ok)
            assert.are.equal(data.s, back.s)
        end)

        it("produces text the addon channel accepts", function()
            local text = Codec.Encode({ s = "\0\1\2 plain", n = 1 })
            assert.is_nil(text:find("\0", 1, true))
        end)

        it("works with a colon or a dot", function()
            local text = Codec:Encode({ a = 1 })
            assert.are.equal(text, Codec.Encode({ a = 1 }))
            local ok, back = Codec:Decode(text)
            assert.is_true(ok)
            assert.are.same({ a = 1 }, back)
        end)

        it("handles an empty table", function()
            local ok, back = Codec.Decode(Codec.Encode({}))
            assert.is_true(ok)
            assert.are.same({}, back)
        end)
    end)

    describe("encoding refuses", function()
        it("anything that is not a table", function()
            for _, v in ipairs({ "text", 5, true }) do
                local text, err = Codec.Encode(v)
                assert.is_nil(text)
                assert.are.equal("not a table", err)
            end
            assert.is_nil((Codec.Encode(nil)))
        end)

        it("a table holding a function", function()
            local text, err = Codec.Encode({ f = function() end })
            assert.is_nil(text)
            assert.is_string(err)
        end)
    end)

    describe("decoding refuses without raising", function()
        local function refuses(input, reason)
            local ok, err = Codec.Decode(input)
            assert.is_false(ok)
            if reason then assert.are.equal(reason, err) end
        end

        it("nil, empty text and non-strings", function()
            refuses(nil, "empty")
            refuses("", "empty")
            refuses(5, "empty")
            refuses({}, "empty")
        end)

        it("text that is too long before anything else is done", function()
            refuses(string.rep("a", Codec.MAX_ENCODED + 1), "too long")
        end)

        it("garbage and a truncated message, and survives a flipped byte", function()
            refuses("garbage!!")
            local text = Codec.Encode({ a = 1, b = { "x", "y" }, c = string.rep("z", 50) })
            refuses(text:sub(1, #text - 3))
            local mid = math.floor(#text / 2)
            local flipped = text:sub(1, mid - 1) .. string.char((text:byte(mid) % 60) + 40) .. text:sub(mid + 1)
            local ok = Codec.Decode(flipped)
            assert.is_boolean(ok)
        end)

        it("a payload that is not a table", function()
            local LibSerialize = c.env.LibStub("LibSerialize")
            local LibDeflate = c.env.LibStub("LibDeflate")
            local text = LibDeflate:EncodeForWoWAddonChannel(LibDeflate:CompressDeflate(LibSerialize:Serialize("hi")))
            refuses(text, "not a table")
        end)

        it("a message that inflates past the size limit", function()
            local text = Codec.Encode({ s = string.rep("a", Codec.MAX_DECODED + 10) })
            assert.is_true(#text <= Codec.MAX_ENCODED)
            refuses(text, "too large")
        end)

        it("any of a few hundred random strings", function()
            math.randomseed(7)
            for _ = 1, 300 do
                local parts = {}
                for i = 1, math.random(1, 120) do parts[i] = string.char(math.random(1, 255)) end
                local ok, result = pcall(Codec.Decode, table.concat(parts))
                assert.is_true(ok, "Decode raised: " .. tostring(result))
            end
        end)
    end)
end)
