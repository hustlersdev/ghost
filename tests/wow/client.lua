-- A Client is one simulated game client logged in to one character. It owns a separate global environment, so
-- two clients in the same test never share globals, saved data or library state, and it loads addon/GHOST in
-- TOC order the way the game does: each file is a chunk called with the addon's name and a namespace table that
-- all of the addon's files share.
--
-- Options for World:NewClient(opts):
--   name, realm        the character, "Tester" on "Realm" unless given
--   class, level       class file token and level, "WARRIOR" and 60 unless given
--   guild              the guild's name, or nil for a character outside a guild
--   rankIndex, officer the guild rank (0 is the guild master) and whether officer notes are readable
--   group              any value shared by clients in the same party or raid
--   saved              { GHOSTDB = ..., GHOSTCharDB = ... } as the game would load them from disk
--   skipUI             leave out the files under UI\ (true unless given as false)
--   allowMissing       skip files listed in the TOC that do not exist yet instead of failing
--   seed               seed for this client's math.random, so random delays repeat from run to run
--   gear, ilvl, professions   what the character wears and knows, for Data\Self.lua
--   raiseErrors        make geterrorhandler() raise instead of only recording the error
--   files              a list of files to load in place of the TOC's list
--   chunks             Lua source strings run after the files, each as if it were one more file of the addon
--   globals            globals to add or replace in this client's environment

local Secret = require("wow.secret")

local Client = {}
Client.__index = Client

local noop = function() end

local SEND_RESULT = {
    Success = 0,
    InvalidPrefix = 1,
    InvalidMessage = 2,
    AddonMessageThrottle = 3,
    InvalidChatType = 4,
    NotInGroup = 5,
    TargetRequired = 6,
    InvalidChannel = 7,
    ChannelThrottle = 8,
    GeneralError = 9,
    NotInGuild = 10,
    AddOnMessageLockdown = 11,
    TargetOffline = 12,
}

local function deepCopy(value, seen)
    if type(value) ~= "table" then return value end
    seen = seen or {}
    if seen[value] then return seen[value] end
    local copy = {}
    seen[value] = copy
    for k, v in pairs(value) do copy[deepCopy(k, seen)] = deepCopy(v, seen) end
    return copy
end
Client.deepCopy = deepCopy

------------------------------------------------------------------------------------------------------------
-- The TOC
------------------------------------------------------------------------------------------------------------

-- ReadToc returns the metadata fields and the list of files, with the game's backslashes turned into slashes.
function Client.ReadToc(path)
    local f = assert(io.open(path, "r"), "cannot open " .. path)
    local meta, files = {}, {}
    for line in f:lines() do
        line = line:gsub("\r$", "")
        local key, value = line:match("^##%s*([^:]+):%s*(.-)%s*$")
        if key then
            meta[key] = value
        elseif line:match("%S") and not line:match("^#") then
            files[#files + 1] = (line:gsub("^%s+", ""):gsub("%s+$", ""):gsub("\\", "/"))
        end
    end
    f:close()
    return meta, files
end

local function fileExists(path)
    local f = io.open(path, "r")
    if f then f:close() return true end
    return false
end

------------------------------------------------------------------------------------------------------------
-- Construction
------------------------------------------------------------------------------------------------------------

function Client.new(world, opts)
    opts = opts or {}
    local self = setmetatable({}, Client)
    self.world = world
    self.opts = opts
    self.addon = opts.addon or "GHOST"
    self.root = opts.root or world.root
    self.name = opts.name or "Tester"
    self.realm = opts.realm or "Realm"
    self.class = opts.class or "WARRIOR"
    self.level = opts.level or 60
    self.guild = opts.guild
    self.rankIndex = opts.rankIndex or 2
    self.officer = opts.officer or false
    self.group = opts.group
    self.gear = opts.gear or {}
    self.ilvl = opts.ilvl
    self.professions = opts.professions or {}
    self.skipUI = opts.skipUI ~= false
    self.allowMissing = opts.allowMissing or false
    self.raiseErrors = opts.raiseErrors or false
    self.saved = deepCopy(opts.saved) or {}
    self.seed = opts.seed or 12345
    self.online = false
    self:Reset()
    return self
end

function Client:FullName()
    return self.name .. "-" .. self.realm
end

-- Reset clears everything that lives only while the client runs, ready for a fresh load.
function Client:Reset()
    self.frames = {}
    self.timers = {}
    self.prefixes = {}
    self.sent = {}
    self.chat = {}
    self.printed = {}
    self.errors = {}
    self.missing = {}
    self.loaded = {}
    self.lockdown = false
    self.encounter = nil
    self.combat = false
    self.rng = self.seed
    self.ns = {}
    self.env = self:MakeEnv()
end

-- The guild row for this character, created the first time it is asked for.
function Client:GuildRow()
    if not self.guild then return nil end
    local guild = self.world:Guild(self.guild, self.realm)
    for _, m in ipairs(guild.members) do
        if m.name == self:FullName() then return m end
    end
    return self.world:AddMember(self.guild, {
        name = self:FullName(), class = self.class, level = self.level, rankIndex = self.rankIndex,
    })
end

------------------------------------------------------------------------------------------------------------
-- Errors
------------------------------------------------------------------------------------------------------------

function Client:HandleError(err)
    self.errors[#self.errors + 1] = tostring(err)
    if self.raiseErrors then error(err, 0) end
end

------------------------------------------------------------------------------------------------------------
-- Frames
------------------------------------------------------------------------------------------------------------

-- A frame records its scripts and events. Methods the stub does not know do nothing and return nil, so code
-- that also positions or sizes a frame still runs, while the parts that matter to logic (events, scripts and
-- showing) behave like the game's.
local Frame = {}

local function newFrame(client, frameType, name, parent, template, layer)
    local frame = {
        client = client,
        frameType = frameType or "Frame",
        name = name,
        -- A template's child regions come back from the stub as no-op functions, so a frame parented to one
        -- is treated as having no parent.
        parent = type(parent) == "table" and parent or nil,
        scripts = {},
        events = {},
        allEvents = false,
        shown = true,
        seq = client.world:NextSeq(),
    }
    setmetatable(frame, {
        __index = function(_, key)
            local method = Frame[key]
            if method then return method end
            -- Only names shaped like widget methods fall back to a no-op, so a missing field stays nil.
            if type(key) == "string" and key:match("^[A-Z]") then return noop end
            return nil
        end,
    })
    frame.template, frame.layer = template, layer
    client.frames[#client.frames + 1] = frame
    if name and client.env then client.env[name] = frame end
    -- The game's scroll template brings its bar, which it shows again whenever the scroll range changes.
    if template == "UIPanelScrollFrameTemplate" then
        frame.ScrollBar = newFrame(client, "Slider", nil, frame)
    end
    -- A tool that draws the UI from the stub sets OnNewFrame to fill in what a template would have made.
    if Client.OnNewFrame then Client.OnNewFrame(frame) end
    return frame
end

-- A scroll frame's range changes with its child's height or its own; the template then shows its bar unless the
-- frame is marked hideable and has nothing to scroll, as the game's ScrollFrame_OnScrollRangeChanged does.
local function rangeChanged(scroll)
    local child = scroll.scrollChild
    if not child then return end
    local range = math.max(0, (child.height or 0) - (scroll.height or 0))
    local bar = rawget(scroll, "ScrollBar")
    if bar then
        if range == 0 and scroll.scrollBarHideable then bar:Hide() else bar:Show() end
    end
    scroll:RunScript("OnScrollRangeChanged", 0, range)
end

function Frame:GetName() return self.name end
function Frame:GetParent() return self.parent end
function Frame:SetParent(parent) self.parent = parent end
function Frame:GetObjectType() return self.frameType end
function Frame:IsObjectType(t) return self.frameType == t end
-- The game refuses an event its client does not have, as Forever does with CRAFT_SHOW; opts.unknownEvents lists
-- the events a test client refuses.
function Frame:RegisterEvent(event)
    local unknown = self.client.opts.unknownEvents
    if unknown and unknown[event] then
        error('Frame:RegisterEvent(): Attempt to register unknown event "' .. event .. '"')
    end
    self.events[event] = true
end
function Frame:RegisterUnitEvent(event) self.events[event] = true end
function Frame:UnregisterEvent(event) self.events[event] = nil end
function Frame:RegisterAllEvents() self.allEvents = true end
function Frame:UnregisterAllEvents()
    self.events = {}
    self.allEvents = false
end
function Frame:IsEventRegistered(event) return self.events[event] == true or self.allEvents end
function Frame:SetAttribute(key, value)
    if self.template == "SecureActionButtonTemplate" and self.client.combat then
        error("ADDON_ACTION_BLOCKED: SetAttribute on a protected frame in combat", 2)
    end
    self.attributes = self.attributes or {}
    self.attributes[key] = value
end
function Frame:GetAttribute(key) return self.attributes and self.attributes[key] end
function Frame:RegisterForClicks(...)
    self.clicks = {}
    for _, kind in ipairs({ ... }) do self.clicks[kind] = true end
end
function Frame:SetScript(name, fn) self.scripts[name] = fn end
function Frame:GetScript(name) return self.scripts[name] end
function Frame:HasScript() return true end
function Frame:HookScript(name, fn)
    local old = self.scripts[name]
    if not old then
        self.scripts[name] = fn
    else
        self.scripts[name] = function(...)
            old(...)
            fn(...)
        end
    end
end
function Frame:RunScript(name, ...)
    local fn = self.scripts[name]
    if fn then
        local client = self.client
        local ok, err = pcall(fn, self, ...)
        if not ok then client:HandleError(err) end
    end
end
local function guardProtected(frame)
    if frame.template == "SecureActionButtonTemplate" and frame.client.combat then
        error("ADDON_ACTION_BLOCKED: a protected frame changed in combat", 3)
    end
end
function Frame:Show()
    guardProtected(self)
    if not self.shown then
        self.shown = true
        self:RunScript("OnShow")
    end
end
function Frame:Hide()
    guardProtected(self)
    if self.shown then
        self.shown = false
        self:RunScript("OnHide")
    end
end
function Frame:SetShown(shown)
    if shown then self:Show() else self:Hide() end
end
function Frame:IsShown() return self.shown end
-- Buttons and boxes start enabled, as in the game.
function Frame:Enable() self.disabled = nil end
function Frame:Disable() self.disabled = true end
function Frame:SetEnabled(on) self.disabled = not on or nil end
function Frame:IsEnabled() return not self.disabled end
function Frame:IsVisible()
    if not self.shown then return false end
    if self.parent and self.parent.IsVisible then return self.parent:IsVisible() end
    return true
end
function Frame:CreateFontString(name, layer, template)
    return newFrame(self.client, "FontString", name, self, template, layer)
end
-- The game refuses a draw sublevel outside -8 to 7, with the same message as here.
local function checkSublevel(owner, fn, sublevel)
    if sublevel ~= nil and (type(sublevel) ~= "number" or sublevel < -8 or sublevel > 7) then
        error((owner.name or "Frame") .. ":" .. fn .. "(): Sublevel must be between -8 and 7", 3)
    end
end
function Frame:CreateTexture(name, layer, _, sublevel)
    checkSublevel(self, "CreateTexture", sublevel)
    return newFrame(self.client, "Texture", name, self, nil, layer)
end
function Frame:SetTexture(path) self.texture = path; return true end
function Frame:GetTexture() return self.texture end
function Frame:SetDrawLayer(layer, sublevel)
    checkSublevel(self, "SetDrawLayer", sublevel)
    self.layer = layer
end
function Frame:CreateAnimationGroup(name) return newFrame(self.client, "AnimationGroup", name, self) end
-- Frame levels, sizes and text are kept so layout code that reads them back gets numbers and strings.
function Frame:GetFrameLevel() return self.level or 1 end
function Frame:SetFrameLevel(level) self.level = level end
function Frame:SetSize(w, h)
    self.width = w
    self:SetHeight(h)
end
function Frame:SetWidth(w) self.width = w end
function Frame:SetChecked(v) self.checked = v and true or false end
function Frame:GetChecked() return self.checked == true end
function Frame:SetHeight(h)
    self.height = h
    if self.scrollParent then rangeChanged(self.scrollParent) end
    if self.scrollChild then
        rangeChanged(self)
        self:RunScript("OnSizeChanged", self.width or 0, h)
    end
end
function Frame:SetScrollChild(child)
    self.scrollChild = child
    child.scrollParent = self
    rangeChanged(self)
end
function Frame:GetScrollChild() return self.scrollChild end
function Frame:GetVerticalScrollRange()
    return self.scrollChild and math.max(0, (self.scrollChild.height or 0) - (self.height or 0)) or 0
end
function Frame:GetEffectiveScale() return 1 end
function Frame:GetRect() return 100, 100, self.width or 0, self.height or 0 end
local function anchorCheck(frame, relative)
    if frame.template == "SecureActionButtonTemplate" and relative ~= nil and relative ~= frame.client.env.UIParent then
        error("Action[SetPoint] failed because [Cannot anchor protected frames to regions]", 3)
    end
end
function Frame:SetPoint(_, relative)
    if type(relative) == "table" then anchorCheck(self, relative) end
    self.anchored = true
end
function Frame:SetAllPoints(relative)
    anchorCheck(self, relative or self.parent)
    self.anchored = true
end
function Frame:GetWidth() return self.width or 0 end
function Frame:GetHeight() return self.height or 0 end
function Frame:GetSize() return self.width or 0, self.height or 0 end
function Frame:SetText(text) self.text = text end
function Frame:GetText() return self.text or "" end
-- Text measures about seven pixels a letter, colour codes aside, near enough for layout checks.
function Frame:GetStringWidth()
    local text = tostring(self.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    return #text * 7
end
-- Children are the frames made with this one as parent, in the order they were made; font strings and textures
-- are regions, not children.
function Frame:GetChildren()
    local out = {}
    for _, f in ipairs(self.client.frames) do
        if f.parent == self and f.frameType ~= "FontString" and f.frameType ~= "Texture"
            and f.frameType ~= "AnimationGroup" then
            out[#out + 1] = f
        end
    end
    return unpack(out)
end

function Client:RunOnUpdate(dt)
    for _, frame in ipairs(self.frames) do
        if frame.scripts.OnUpdate and frame:IsVisible() then frame:RunScript("OnUpdate", dt) end
    end
end

------------------------------------------------------------------------------------------------------------
-- Timers
------------------------------------------------------------------------------------------------------------

local function newTimer(client, delay, fn, iterations)
    local timer = {
        owner = client,
        due = client.world.now + math.max(delay or 0, 0),
        interval = math.max(delay or 0, 0),
        fn = fn,
        remaining = iterations,
        seq = client.world:NextSeq(),
        cancelled = false,
    }
    timer.handle = {
        Cancel = function() timer.cancelled = true end,
        IsCancelled = function() return timer.cancelled end,
    }
    client.timers[#client.timers + 1] = timer
    return timer
end

function Client:TakeDueTimers(now)
    local due, keep = {}, {}
    for _, t in ipairs(self.timers) do
        -- A cancelled timer is simply dropped.
        if not t.cancelled then
            if t.due <= now + 1e-9 and self.online then
                due[#due + 1] = t
            else
                keep[#keep + 1] = t
            end
        end
    end
    self.timers = keep
    return due
end

function Client:RunTimer(timer)
    if timer.cancelled or not self.online then return end
    local ok, err = pcall(timer.fn, timer.ticker and timer.handle or nil)
    if not ok then self:HandleError(err) end
    if timer.ticker and not timer.cancelled then
        if timer.remaining then timer.remaining = timer.remaining - 1 end
        if not timer.remaining or timer.remaining > 0 then
            timer.due = self.world.now + math.max(timer.interval, self.world.step)
            timer.seq = self.world:NextSeq()
            self.timers[#self.timers + 1] = timer
        end
    end
end

-- PendingTimers counts the timers still waiting, which helps a test see that a module cleaned up after itself.
function Client:PendingTimers()
    local n = 0
    for _, t in ipairs(self.timers) do
        if not t.cancelled then n = n + 1 end
    end
    return n
end

------------------------------------------------------------------------------------------------------------
-- The game API
------------------------------------------------------------------------------------------------------------

local function strtrim(s, chars)
    chars = chars or " \t\r\n"
    local class = "[" .. chars:gsub("[%]%^%-%%]", "%%%0") .. "]"
    s = s:gsub("^" .. class .. "+", "")
    s = s:gsub(class .. "+$", "")
    return s
end

local function strsplit(delimiter, text, pieces)
    local list, start = {}, 1
    local class = "[" .. delimiter:gsub("[%]%^%-%%]", "%%%0") .. "]"
    while true do
        if pieces and #list == pieces - 1 then
            list[#list + 1] = text:sub(start)
            break
        end
        local a, b = text:find(class, start)
        if not a then
            list[#list + 1] = text:sub(start)
            break
        end
        list[#list + 1] = text:sub(start, a - 1)
        start = b + 1
    end
    return unpack(list)
end

local function wipe(t)
    for k in pairs(t) do t[k] = nil end
    return t
end

-- Each client has its own copy of the standard libraries, so that one client's table.wipe or math.random cannot
-- leak into another's.
local function copyLib(lib)
    local copy = {}
    for k, v in pairs(lib) do copy[k] = v end
    return copy
end

function Client:Random(m, n)
    -- A small linear congruential generator keeps each client's random numbers repeatable and independent.
    self.rng = (self.rng * 1103515245 + 12345) % 2147483648
    local r = self.rng / 2147483648
    if not m then return r end
    if not n then m, n = 1, m end
    return m + math.floor(r * (n - m + 1))
end

function Client:MakeEnv()
    local client = self
    local world = self.world
    local env = {}
    env._G = env

    for _, k in ipairs({
        "assert", "error", "ipairs", "next", "pairs", "pcall", "rawequal", "rawget", "rawset", "select",
        "setmetatable", "getmetatable", "tonumber", "tostring", "type", "unpack", "xpcall", "newproxy",
        "loadstring", "setfenv", "getfenv", "collectgarbage", "gcinfo",
    }) do env[k] = _G[k] end
    env.string = copyLib(string)
    env.table = copyLib(table)
    env.table.wipe = wipe
    env.math = copyLib(math)
    env.math.random = function(m, n) return client:Random(m, n) end
    env.math.randomseed = noop
    env.bit = copyLib(require("bit"))
    env.coroutine = copyLib(coroutine)
    env.os = { time = os.time, date = os.date, clock = os.clock, difftime = os.difftime }

    -- The game's global aliases for the standard library.
    env.strtrim, env.strsplit, env.wipe = strtrim, strsplit, wipe
    env.strsub, env.strmatch, env.strfind, env.strlen = string.sub, string.match, string.find, string.len
    env.strlower, env.strupper, env.strrep, env.strbyte = string.lower, string.upper, string.rep, string.byte
    env.strchar, env.strrev, env.format, env.gsub, env.gmatch = string.char, string.reverse, string.format,
        string.gsub, string.gmatch
    env.strjoin = function(sep, ...) return table.concat({ ... }, sep) end
    env.strconcat = function(...) return table.concat({ ... }) end
    env.tinsert, env.tremove, env.sort, env.tContains = table.insert, table.remove, table.sort, function(t, v)
        for _, x in pairs(t) do if x == v then return true end end
        return false
    end
    env.floor, env.ceil, env.abs, env.max, env.min = math.floor, math.ceil, math.abs, math.max, math.min
    env.random = env.math.random
    env.CopyTable = deepCopy
    env.Mixin = function(object, ...)
        for i = 1, select("#", ...) do
            for k, v in pairs((select(i, ...))) do object[k] = v end
        end
        return object
    end
    env.CreateFromMixins = function(...) return env.Mixin({}, ...) end

    env.print = function(...)
        local parts = { ... }
        for i = 1, select("#", ...) do parts[i] = tostring(parts[i]) end
        client.printed[#client.printed + 1] = table.concat(parts, " ")
    end
    env.DEFAULT_CHAT_FRAME = { AddMessage = function(_, text) client.printed[#client.printed + 1] = text end }
    -- The game's tooltip: it records what it was last asked to show.
    env.GameTooltip = newFrame(client, "GameTooltip", "GameTooltip")
    env.GameTooltip.SetHyperlink = function(self, link) self.link = link end
    env.GameTooltip_Hide = function() env.GameTooltip:Hide() end

    -- Errors inside handlers go to the error handler instead of stopping the game, and the stub records them
    -- so a test can assert that none happened.
    local handler = function(err) client:HandleError(err) end
    env.geterrorhandler = function() return handler end
    env.seterrorhandler = function(fn) handler = fn end
    env.securecallfunction = function(fn, ...)
        local results = { xpcall(fn, function(err) return handler(err) end, ...) }
        if results[1] then return unpack(results, 2, table.maxn(results)) end
    end
    env.securecall = function(fn, ...)
        if type(fn) == "string" then fn = env[fn] end
        return env.securecallfunction(fn, ...)
    end
    env.hooksecurefunc = function(a, b, c)
        local tbl, name, hook = a, b, c
        if type(a) == "string" then tbl, name, hook = env, a, b end
        local original = tbl[name]
        assert(type(original) == "function", "hooksecurefunc: " .. tostring(name) .. " is not a function")
        tbl[name] = function(...)
            local results = { original(...) }
            hook(...)
            return unpack(results, 1, table.maxn(results))
        end
    end
    env.issecretvalue = function(value) return Secret.is(value) end
    env.InCombatLockdown = function() return client.combat end

    -- Time
    env.GetTime = function() return world.now end
    env.GetServerTime = function() return world:ServerTime() end
    env.time = function(t)
        if t then return os.time(t) end
        return world:ServerTime()
    end
    env.date = os.date
    env.GetFramerate = function() return 60 end
    env.debugprofilestop = function() return world.now * 1000 end
    env.C_Timer = {
        After = function(delay, fn) newTimer(client, delay, fn) end,
        NewTimer = function(delay, fn) return newTimer(client, delay, fn, 1).handle end,
        NewTicker = function(delay, fn, iterations)
            local t = newTimer(client, delay, fn, iterations)
            t.ticker = true
            return t.handle
        end,
    }

    -- Frames
    env.CreateFrame = function(frameType, name, parent, template)
        return newFrame(client, frameType, name, parent, template)
    end
    -- The few UI globals the window reads as data rather than calls.
    env.UISpecialFrames = {}
    env.RAID_CLASS_COLORS = { WARRIOR = { r = 0.78, g = 0.61, b = 0.43 } }
    env.LOCALIZED_CLASS_NAMES_MALE = { WARRIOR = "Warrior" }
    env.CLOSE = "Close"
    env.LOOT_ITEM = "%s receives loot: %s."
    env.RANDOM_ROLL_RESULT = "%s rolls %d (%d-%d)"
    -- The game has loaded no items in the harness, which is what it answers for one it has not seen yet. Forever
    -- keeps the item functions only in C_Item, with no GetItemInfo global, so the harness does the same.
    env.GetItemInfo = nil
    env.C_Item = env.C_Item or {}
    env.C_Item.GetItemInfo = env.C_Item.GetItemInfo or function() return nil end
    env.C_Item.GetItemIconByID = env.C_Item.GetItemIconByID or function() return nil end
    env.C_Item.GetItemQualityColor = env.C_Item.GetItemQualityColor or function() return 1, 1, 1 end
    env.C_Item.GetItemCount = env.C_Item.GetItemCount or function() return 0 end
    env.LOOT_ITEM_MULTIPLE = "%s receives loot: %sx%d."
    env.LOOT_ITEM_SELF = "You receive loot: %s."
    env.LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d."
    env.GetBindingKey = function() return nil end
    -- The scroll box system is stood in for by objects whose methods do nothing, since the specs only check
    -- that the pages build and fill without errors.
    local function inert()
        return setmetatable({}, { __index = function() return function() end end })
    end
    env.CreateScrollBoxListLinearView = inert
    env.CreateDataProvider = function(list) local p = inert(); p.list = list; return p end
    env.ScrollUtil = inert()
    -- A context menu records what it would list, so a spec can check a menu was built without drawing it.
    env.MenuUtil = {
        CreateContextMenu = function(owner, generator)
            local new
            local function item(kind)
                return function(self, text, ...)
                    local entry = new(kind, text)
                    entry.args = { ... }
                    self.items[#self.items + 1] = entry
                    return entry
                end
            end
            -- Every line can hold lines of its own, as the game's side menus do.
            new = function(kind, text)
                local e = { kind = kind, text = text, items = {} }
                e.CreateTitle, e.CreateButton, e.CreateRadio = item("title"), item("button"), item("radio")
                e.CreateCheckbox = item("checkbox")
                return e
            end
            local root = new("root")
            generator(owner, root)
            client.lastMenu = root.items
        end,
    }
    env.ScrollBoxConstants = { RetainScrollPosition = 1, DiscardScrollPosition = 0 }
    env.GetBindingAction = function() return "" end
    env.SetOverrideBindingClick = function() end
    env.ClearOverrideBindings = function() end
    env.UIParent = newFrame(client, "Frame", "UIParent")
    env.SlashCmdList = {}
    env.C_EventUtils = { IsEventValid = function() return true end }

    -- The player
    env.UnitName = function(unit)
        if unit == "player" then return client.name, nil end
        return nil
    end
    env.UnitFullName = function(unit)
        if unit == "player" then return client.name, client.realm end
        return nil
    end
    env.UnitClass = function(unit)
        if unit == "player" then
            local display = client.class:sub(1, 1) .. client.class:sub(2):lower()
            return display, client.class, 1
        end
        return nil
    end
    env.UnitLevel = function(unit) return unit == "player" and client.level or 0 end
    env.UnitGUID = function(unit)
        if unit == "player" then return ("Player-1-%08X"):format(#client.name * 7919 + client.seed) end
        return nil
    end
    env.UnitExists = function(unit) return unit == "player" end
    env.UnitIsUnit = function(a, b) return a == b end
    env.UnitFactionGroup = function() return "Horde", "Horde" end
    env.UnitRace = function() return "Orc", "Orc", 2 end
    env.GetRealmName = function() return client.realm end
    env.GetNormalizedRealmName = function() return (client.realm:gsub("[%s%-]", "")) end
    env.Ambiguate = function(name, context)
        if type(name) ~= "string" then return name end
        if context == "none" or context == "short" or context == "guild" then
            local short, realm = name:match("^([^%-]+)%-(.+)$")
            if short and (context == "short" or realm == env.GetNormalizedRealmName()) then return short end
        end
        return name
    end
    env.IsInGroup = function() return client.group ~= nil end
    env.IsInRaid = function() return client.group ~= nil end
    env.IsEncounterInProgress = function() return client.encounter ~= nil end
    env.GetInventoryItemLink = function(unit, slot)
        if unit == "player" then return client.gear[slot] end
        return nil
    end
    env.GetAverageItemLevel = function()
        if client.ilvl then return client.ilvl, client.ilvl, client.ilvl end
        return 0, 0, 0
    end
    env.GetProfessions = function()
        local indices = {}
        for i = 1, #client.professions do indices[i] = i end
        return unpack(indices, 1, 6)
    end
    env.GetProfessionInfo = function(index)
        local p = client.professions[index]
        if not p then return nil end
        return p.name, 0, p.skill, p.max
    end

    -- A reload in the stub only counts, since the specs log in again by hand when they need to.
    env.ReloadUI = function() client.reloads = (client.reloads or 0) + 1 end

    -- The guild
    env.IsInGuild = function() return client.guild ~= nil and client.guild ~= false end
    env.GetGuildInfo = function(unit)
        if unit ~= "player" or not client.guild then return nil end
        local row = client:GuildRow()
        return client.guild, row.rank, row.rankIndex, nil
    end
    local function rosterRows()
        if not client.guild then return {} end
        client:GuildRow()
        return world:Guild(client.guild).members
    end
    env.GetNumGuildMembers = function()
        local rows = rosterRows()
        local online = 0
        for _, m in ipairs(rows) do if m.online then online = online + 1 end end
        return #rows, online, online
    end
    env.GetGuildRosterInfo = function(index)
        local m = rosterRows()[index]
        if not m then return nil end
        local display = m.classDisplay or (m.class:sub(1, 1) .. m.class:sub(2):lower())
        local officerNote = client.officer and m.officerNote or ""
        return m.name, m.rank, m.rankIndex, m.level, display, m.zone, m.note, officerNote, m.online and true or false,
            0, m.class, 0, 0, false, false, 4, m.guid or ("Player-1-" .. index)
    end
    env.GetGuildRosterLastOnline = function(index)
        local m = rosterRows()[index]
        if not m or m.online or not m.lastOnline then return nil end
        local s = m.lastOnline
        local years = math.floor(s / (365 * 86400)); s = s - years * 365 * 86400
        local months = math.floor(s / (30 * 86400)); s = s - months * 30 * 86400
        local days = math.floor(s / 86400); s = s - days * 86400
        return years, months, days, math.floor(s / 3600)
    end
    -- The guild event log: a test puts { type, player1, player2, rank, years, months, days, hours } entries in the
    -- world's guild.events, newest first, and a query answers with GUILD_EVENT_LOG_UPDATE.
    local function guildEvents()
        if not client.guild then return {} end
        local g = world:Guild(client.guild)
        g.events = g.events or {}
        return g.events
    end
    env.QueryGuildEventLog = function()
        if client.guild then
            client.eventLogQueries = (client.eventLogQueries or 0) + 1
            newTimer(client, 0.2, function() client:Fire("GUILD_EVENT_LOG_UPDATE") end)
        end
    end
    env.GetNumGuildEvents = function() return #guildEvents() end
    env.GetGuildEventInfo = function(index)
        local e = guildEvents()[index]
        if not e then return nil end
        return e[1], e[2], e[3], e[4], e[5], e[6], e[7], e[8]
    end
    local function requestRoster()
        if client.guild then
            client.rosterRequests = (client.rosterRequests or 0) + 1
            newTimer(client, 0.2, function() client:Fire("GUILD_ROSTER_UPDATE", false) end)
        end
    end
    env.GuildRoster = requestRoster
    env.CanViewOfficerNote = function() return client.officer end
    local function blocked() error("GHOST has been blocked from an action only available to the Blizzard UI", 2) end
    local function rankStep(name, by)
        if not client.officer or not client.guild then return end
        local me = client:GuildRow()
        for _, m in ipairs(rosterRows()) do
            if m.name == name or m.name:gsub("%-.*$", "") == name then
                local to = m.rankIndex + by
                local ranks = world:Guild(client.guild).ranks
                if m.rankIndex > me.rankIndex and to > me.rankIndex and to < #ranks then
                    m.rankIndex = to
                    m.rank = ranks[to + 1]
                end
                return
            end
        end
    end
    env.ERR_GUILD_PROMOTE_SSS = "%s has promoted %s to %s."
    env.ERR_GUILD_DEMOTE_SSS = "%s has demoted %s to %s."
    env.GuildControlGetNumRanks = function() return client.guild and #world:Guild(client.guild).ranks or 0 end
    env.GuildControlGetRankName = function(i) return client.guild and world:Guild(client.guild).ranks[i] end
    env.CanGuildPromote = function() return client.officer and true or false end
    env.CanGuildDemote = function() return client.officer and true or false end
    env.GuildPromote, env.GuildDemote = blocked, blocked
    env.SlashCmdList.GUILD_PROMOTE = function(name) rankStep(name, -1) end
    env.SlashCmdList.GUILD_DEMOTE = function(name) rankStep(name, 1) end
    env.SLASH_GUILD_PROMOTE1, env.SLASH_GUILD_DEMOTE1 = "/gpromote", "/gdemote"
    env.C_GuildInfo = {
        GuildRoster = requestRoster,
        CanViewOfficerNote = function() return client.officer end,
        CanEditOfficerNote = function() return client.officer end,
        Promote = blocked,
        Demote = blocked,
    }

    -- Addon metadata
    env.C_AddOns = {
        GetAddOnMetadata = function(name, field)
            if name == client.addon and client.tocMeta then return client.tocMeta[field] end
            return nil
        end,
        IsAddOnLoaded = function(name) return name == client.addon end,
    }
    env.GetAddOnMetadata = env.C_AddOns.GetAddOnMetadata

    -- Addon messages
    env.Enum = { SendAddonMessageResult = SEND_RESULT, RegisterAddonMessagePrefixResult = {
        Success = 0, DuplicatePrefix = 1, InvalidPrefix = 2, MaxPrefixes = 3,
    } }
    local function sendAddon(prefix, text, chatType, target)
        for i, v in ipairs({ prefix, text, chatType, target or false }) do
            if Secret.is(v) then error("SendAddonMessage: argument " .. i .. " is secret", 2) end
        end
        if type(prefix) ~= "string" or type(text) ~= "string" or type(chatType) ~= "string" then
            error("Usage: C_ChatInfo.SendAddonMessage(prefix, text, chatType[, target])", 2)
        end
        local record = { prefix = prefix, text = text, chatType = chatType, target = target, time = world.now }
        client.sent[#client.sent + 1] = record
        local result
        if #prefix > 16 or prefix == "" then
            result = SEND_RESULT.InvalidPrefix
        elseif #text > 255 then
            result = SEND_RESULT.InvalidMessage
        elseif client.lockdown then
            result = SEND_RESULT.AddOnMessageLockdown
        else
            result = SEND_RESULT[world:Transmit(client, prefix, text, chatType, target)]
        end
        record.result = result
        return result
    end
    env.C_ChatInfo = {
        RegisterAddonMessagePrefix = function(prefix)
            if client.prefixes[prefix] then return 1 end
            client.prefixes[prefix] = true
            return 0
        end,
        IsAddonMessagePrefixRegistered = function(prefix) return client.prefixes[prefix] == true end,
        GetRegisteredAddonMessagePrefixes = function()
            local list = {}
            for p in pairs(client.prefixes) do list[#list + 1] = p end
            return list
        end,
        SendAddonMessage = sendAddon,
        SendAddonMessageLogged = sendAddon,
        InChatMessagingLockdown = function() return client.lockdown end,
        SendChatMessage = function(text, chatType, language, target)
            client.chat[#client.chat + 1] = { text = text, chatType = chatType, language = language, target = target }
        end,
    }
    env.SendChatMessage = env.C_ChatInfo.SendChatMessage
    -- ChatThrottleLib hooks the Battle.net game-data send to count its traffic, so it has to exist.
    env.C_BattleNet = { SendGameData = noop }
    env.BNSendGameData = noop

    -- A test can replace or add any global through opts.globals, for example to make a value secret.
    if self.opts.globals then
        for k, v in pairs(self.opts.globals) do env[k] = v end
    end
    return env
end

------------------------------------------------------------------------------------------------------------
-- Events and loading
------------------------------------------------------------------------------------------------------------

-- Fire delivers a game event to every frame registered for it, in the order the frames were created.
function Client:Fire(event, ...)
    local frames = {}
    for _, frame in ipairs(self.frames) do
        if frame.events[event] or frame.allEvents then frames[#frames + 1] = frame end
    end
    for _, frame in ipairs(frames) do
        if frame.events[event] or frame.allEvents then frame:RunScript("OnEvent", event, ...) end
    end
end

-- LoadFile runs one file the way the game does, with the addon's name and the shared namespace as its varargs.
function Client:LoadFile(relative)
    local path = self.root .. relative
    local chunk, err = loadfile(path)
    if not chunk then error(err, 0) end
    setfenv(chunk, self.env)
    chunk(self.addon, self.ns)
    self.loaded[#self.loaded + 1] = relative
end

-- Load reads the TOC, runs its files in order, puts the saved variables in place and fires ADDON_LOADED.
function Client:Load()
    local meta, files = Client.ReadToc(self.root .. self.addon .. ".toc")
    self.tocMeta = meta
    files = self.opts.files or files
    self.files = files
    self.online = true
    local row = self:GuildRow()
    if row then row.online = true end
    -- The UI files are left out of logic tests, which never draw anything.
    for _, file in ipairs(files) do
        local skipped = self.skipUI and file:match("^UI/")
        if not skipped and not fileExists(self.root .. file) then
            if not self.allowMissing then error("TOC lists a missing file: " .. file, 0) end
            self.missing[#self.missing + 1] = file
        elseif not skipped then
            self:LoadFile(file)
            -- client.inbox stands in for the Inbox.lua a companion wrote over the shipped empty one.
            if file == "Inbox.lua" and self.inbox then self.env.GHOST_INBOX = self.inbox end
        end
    end
    -- A spec can add its own code after the addon's files, for example a module that records when Core calls
    -- it. Each chunk is source text run like a file of the addon.
    for i, source in ipairs(self.opts.chunks or {}) do
        local chunk = assert(loadstring(source, "=chunk" .. i))
        setfenv(chunk, self.env)
        chunk(self.addon, self.ns)
    end
    for _, var in ipairs(self:SavedVariableNames()) do
        self.env[var] = deepCopy(self.saved[var])
    end
    self:Fire("ADDON_LOADED", self.addon, false)
    return self
end

function Client:SavedVariableNames()
    local names = {}
    for _, field in ipairs({ "SavedVariables", "SavedVariablesPerCharacter" }) do
        local value = self.tocMeta and self.tocMeta[field]
        if value then
            for var in value:gmatch("[^,%s]+") do names[#names + 1] = var end
        end
    end
    return names
end

-- Login loads the addon if needed and fires the events the game sends when the character enters the world.
function Client:Login()
    if not self.online then
        -- A client that logged out starts again from nothing but its saved variables.
        if self.tocMeta then self:Reset() end
        self:Load()
    end
    self:Fire("PLAYER_LOGIN")
    self:Fire("PLAYER_ENTERING_WORLD", true, false)
    return self
end

-- Save copies the saved variables out of the environment the way the game writes them to disk.
function Client:Save()
    for _, var in ipairs(self:SavedVariableNames()) do
        self.saved[var] = deepCopy(self.env[var])
    end
    return self.saved
end

function Client:Logout()
    self:Fire("PLAYER_LOGOUT")
    self:Save()
    self.online = false
    local row = self:GuildRow()
    if row then
        row.online = false
        row.lastOnline = 0
    end
end

-- Reload is /reload: the saved variables are written, every global and library state is thrown away, and the
-- addon loads again from its files with the saved variables it just wrote.
function Client:Reload()
    self:Logout()
    return self:Login()
end

------------------------------------------------------------------------------------------------------------
-- Things a test does to the client
------------------------------------------------------------------------------------------------------------

function Client:ClickSecure(button)
    assert(button.template == "SecureActionButtonTemplate", "not a secure button")
    local attrs = button.attributes or {}
    local onDown = attrs.useOnKeyDown
    if onDown == nil then onDown = true end
    for _, down in ipairs({ true, false }) do
        local kind = down and "Down" or "Up"
        local clicks = button.clicks or { LeftButtonUp = true }
        if button:IsShown() and (clicks["LeftButton" .. kind] or clicks["Any" .. kind]) then
            if down == onDown and attrs.type == "macro" then
                for line in (attrs.macrotext or ""):gmatch("[^\n]+") do self:Slash(line) end
            end
            button:RunScript("PostClick", "LeftButton", down)
        end
    end
end

function Client:Slash(line)
    local cmd, rest = line:match("^(/%S+)%s*(.-)$")
    for key, fn in pairs(self.env.SlashCmdList) do
        local i = 1
        while self.env["SLASH_" .. key .. i] do
            if self.env["SLASH_" .. key .. i]:lower() == cmd:lower() then return fn(rest) end
            i = i + 1
        end
    end
    error("no slash command " .. cmd)
end

-- An encounter turns on the chat lockdown, which is what the reference project's notes say happens on
-- Forever. A test can turn the lockdown on alone with SetLockdown.
function Client:StartEncounter(id, name)
    self.encounter = id or 1084
    self.lockdown = true
    self:Fire("PLAYER_REGEN_DISABLED")
    self.combat = true
    self:Fire("ENCOUNTER_START", self.encounter, name or "Boss", 9, 40)
end

function Client:EndEncounter(success)
    local id = self.encounter
    self.encounter = nil
    self.lockdown = false
    self:Fire("ENCOUNTER_END", id, "Boss", 9, 40, success and 1 or 0)
    self.combat = false
    self:Fire("PLAYER_REGEN_ENABLED")
end

function Client:SetLockdown(on)
    self.lockdown = on and true or false
end

-- SentOn lists the messages this client handed to SendAddonMessage on one prefix.
function Client:SentOn(prefix)
    local list = {}
    for _, s in ipairs(self.sent) do
        if s.prefix == prefix then list[#list + 1] = s end
    end
    return list
end

Client.Frame = Frame

return Client
