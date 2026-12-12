-- Codec turns a Lua table into text that is safe to send as an addon message, and back again. It only calls
-- the two libraries, so a test can load it with nothing of the game around it.

local ADDON, ns = ...

local Codec = ns:NewModule("Codec")

local LibSerialize = LibStub("LibSerialize")
local LibDeflate = LibStub("LibDeflate")

-- Anything longer than this is refused before decompression starts. A full roster sync stays far below it,
-- and the limit keeps a hostile or broken message from tying up the client for long.
Codec.MAX_ENCODED = 60000
Codec.MAX_DECODED = 200000

-- Both functions can be called as Codec.Encode(data) or Codec:Encode(data), since the harness and the other
-- modules may use either form.
local function arg(a, b)
    if a == Codec then return b end
    return a
end

-- Encode returns the text, or nil and a reason when the value cannot be serialized (a function inside the
-- table, for example).
function Codec.Encode(a, b)
    local data = arg(a, b)
    if type(data) ~= "table" then return nil, "not a table" end
    local ok, serialized = pcall(LibSerialize.Serialize, LibSerialize, data)
    if not ok or type(serialized) ~= "string" then return nil, "serialize failed" end
    local compressed = LibDeflate:CompressDeflate(serialized)
    if type(compressed) ~= "string" then return nil, "compress failed" end
    return LibDeflate:EncodeForWoWAddonChannel(compressed)
end

-- Decode never raises. It returns true and the table, or false and a short reason, and every step is checked
-- because the text came from another player's client.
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

-- DecodeWithin is Decode with a lower limit on the text, for a channel that strangers can write to: the size of
-- what a message unpacks to is only known once it is unpacked, so the text itself is what gets held short.
function Codec.DecodeWithin(text, limit)
    return decode(text, math.min(type(limit) == "number" and limit or Codec.MAX_ENCODED, Codec.MAX_ENCODED))
end
