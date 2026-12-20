local wow = require("wow")

local helpers = {}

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

function helpers.plain(text)
    if type(text) ~= "string" then return text end
    return (text:gsub("|H.-|h", ""):gsub("|h", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

function helpers.world(opts)
    return wow.World.new(opts)
end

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

function helpers.envelope(client, msgType, payload, version)
    local text = client.ns.Codec.Encode({ v = version or client.ns.protocol, t = msgType, d = payload or {} })
    assert(text, "encode failed")
    return text
end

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
