-- Forever hands addons "secret values" for some unit and chat data during restricted moments. Addon code may pass
-- one along, but comparing, concatenating, indexing or doing arithmetic with it raises an error. The harness
-- models a secret as a userdata whose metatable raises on every one of those operations, so a test that feeds
-- one into the addon finds any place that touches it.
--
-- Plain Lua 5.1 cannot raise on `secret == "text"`, because equality between values of different types never
-- reaches a metamethod; it simply returns false. Code that only compares a secret for equality therefore passes
-- here even though it would raise in game, and C_ChatInfo.SendAddonMessage in the stub checks its arguments
-- itself for that reason. type() also reports "userdata" where the game would report the hidden value's type.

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
    -- Printing is allowed so that a failing test can still show what it was given.
    __tostring = function() return "<secret>" end,
    __metatable = "secret",
}

-- new returns a fresh secret. The optional label is kept outside the value, for the test's own messages.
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
