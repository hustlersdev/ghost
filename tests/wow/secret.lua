local Secret = {}

local registry = setmetatable({}, { __mode = "k" })

local function refuse(what)
    return function()
        error("attempt to " .. what .. " a secret value", 2)
    end
end

local mt = {
    __index = refuse("index"),
    __newindex = refuse("index"),
    __concat = refuse("concatenate"),
    __eq = refuse("compare"),
    __lt = refuse("compare"),
    __le = refuse("compare"),
    __len = refuse("measure"),
    __call = refuse("call"),
    __unm = refuse("do arithmetic on"),
    __add = refuse("do arithmetic on"),
    __sub = refuse("do arithmetic on"),
    __mul = refuse("do arithmetic on"),
    __div = refuse("do arithmetic on"),
    __mod = refuse("do arithmetic on"),
    __pow = refuse("do arithmetic on"),
    __tostring = function() return "<secret>" end,
    __metatable = "secret",
}

function Secret.new(label)
    local value = newproxy(true)
    local meta = getmetatable(value)
    for k, v in pairs(mt) do meta[k] = v end
    registry[value] = label or true
    return value
end

function Secret.is(value)
    return type(value) == "userdata" and registry[value] ~= nil
end

return Secret
