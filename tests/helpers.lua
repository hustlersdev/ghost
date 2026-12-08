-- Small helpers the specs share, so each spec can start a world and a client in one line.

local wow = require("wow")

local helpers = {}

-- These are the TOC's library files followed by Core.lua, for specs that test Core without the modules.
helpers.CORE_FILES = {
    "Libs/LibStub/LibStub.lua",
    "Libs/CallbackHandler-1.0/CallbackHandler-1.0.lua",
    "Libs/AceComm-3.0/ChatThrottleLib.lua",
    "Libs/AceComm-3.0/AceComm-3.0.lua",
    "Libs/LibSerialize/LibSerialize.lua",
    "Libs/LibDeflate/LibDeflate.lua",
    "Core.lua",
}

helpers.GUILD = "Test Guild"

function helpers.world(opts)
    return wow.World.new(opts)
end

-- client makes a world (unless one is given) and a client in the test guild, loaded and logged in unless
-- opts.login is false.
function helpers.client(opts, world)
    opts = opts or {}
    world = world or wow.World.new()
    if opts.guild == nil and opts.noGuild ~= true then opts.guild = helpers.GUILD end
    local client = world:NewClient(opts)
    if opts.login ~= false then client:Login() end
    return client, world
end

function helpers.coreClient(opts, world)
    opts = opts or {}
    opts.files = helpers.CORE_FILES
    return helpers.client(opts, world)
end

-- envelope encodes a GHOST message with the client's own Codec, the way another player's copy would send it.
function helpers.envelope(client, msgType, payload, version)
    local text = client.ns.Codec.Encode({ v = version or client.ns.protocol, t = msgType, d = payload or {} })
    assert(text, "encode failed")
    return text
end

-- decodeSent returns the decoded envelopes a client sent on the GHOST prefix. Each message that AceComm split
-- into parts is joined again first.
function helpers.decodeSent(client)
    local list, parts = {}, {}
    for _, s in ipairs(client:SentOn("GHOST")) do
        local control, rest = s.text:match("^([\001-\003])(.*)$")
        local key = s.chatType .. ":" .. tostring(s.target)
        local text
        if control == "\001" then
            parts[key] = { rest }
        elseif control == "\002" then
            table.insert(parts[key], rest)
        elseif control == "\003" then
            table.insert(parts[key], rest)
            text = table.concat(parts[key])
            parts[key] = nil
        else
            text = s.text
        end
        if text then
            local ok, env = client.ns.Codec.Decode(text)
            if ok then
                env.channel, env.target = s.chatType, s.target
                list[#list + 1] = env
            end
        end
    end
    return list
end

function helpers.sentTypes(client)
    local types = {}
    for _, env in ipairs(helpers.decodeSent(client)) do types[#types + 1] = env.t end
    return types
end

function helpers.report(key, updated, extra)
    local r = { key = key, class = "MAGE", level = 60, ver = "0.1.0-alpha.1", updated = updated }
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
end

helpers.Secret = wow.Secret

return helpers
