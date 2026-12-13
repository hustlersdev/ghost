local ADDON, ns = ...

local Codec = ns:NewModule("Codec")

local LibSerialize = LibStub("LibSerialize")
local LibDeflate = LibStub("LibDeflate")

Codec.MAX_ENCODED = 60000
Codec.MAX_DECODED = 200000

local function arg(a, b)
    if a == Codec then return b end
    return a
end

function Codec.Encode(a, b)
    local data = arg(a, b)
    if type(data) ~= "table" then return nil, "not a table" end
    local ok, serialized = pcall(LibSerialize.Serialize, LibSerialize, data)
    if not ok or type(serialized) ~= "string" then return nil, "serialize failed" end
    local compressed = LibDeflate:CompressDeflate(serialized)
    if type(compressed) ~= "string" then return nil, "compress failed" end
    return LibDeflate:EncodeForWoWAddonChannel(compressed)
end

local function decode(text, limit)
    if type(text) ~= "string" or text == "" then return false, "empty" end
    if #text > limit then return false, "too long" end

    local ok, compressed = pcall(LibDeflate.DecodeForWoWAddonChannel, LibDeflate, text)
    if not ok or type(compressed) ~= "string" then return false, "decode failed" end

    local ok2, serialized = pcall(LibDeflate.DecompressDeflate, LibDeflate, compressed)
    if not ok2 or type(serialized) ~= "string" then return false, "decompress failed" end
    if #serialized > Codec.MAX_DECODED then return false, "too large" end

    local ok3, success, data = pcall(LibSerialize.Deserialize, LibSerialize, serialized)
    if not ok3 or not success then return false, "deserialize failed" end
    if type(data) ~= "table" then return false, "not a table" end
    return true, data
end

function Codec.Decode(a, b)
    return decode(arg(a, b), Codec.MAX_ENCODED)
end

function Codec.DecodeWithin(text, limit)
    return decode(text, math.min(type(limit) == "number" and limit or Codec.MAX_ENCODED, Codec.MAX_ENCODED))
end
