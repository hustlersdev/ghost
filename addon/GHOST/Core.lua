-- Core sets up the GHOST namespace that every other file shares: saved data, game events, internal messages,
-- modules and the slash command. Files after this one in the TOC reach it through the second value the game
-- passes to each file, and the global GHOST exists only so that /run and the tests can find it.

local ADDON, ns = ...
_G.GHOST = ns

ns.name = ADDON
ns.version = (C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata)(ADDON, "Version") or "dev"

-- The protocol number changes only when a sync message stops being readable by older copies, which is also
-- when the major version goes up. A copy that hears a higher number shows "Update needed".
ns.protocol = 1

local GOLD = "|cffd4a017"

function ns:Print(...)
    local parts = { ... }
    for i = 1, #parts do parts[i] = tostring(parts[i]) end
    DEFAULT_CHAT_FRAME:AddMessage(GOLD .. "GHOST|r " .. table.concat(parts, " · "))
end

-- Internal messages such as ROSTER_UPDATED go through CallbackHandler, so a page can listen with
-- ns.RegisterCallback(self, "ROSTER_UPDATED", handler) and stop with ns.UnregisterCallback(self, name).
ns.callbacks = LibStub("CallbackHandler-1.0"):New(ns)

function ns:Fire(message, ...)
    self.callbacks:Fire(message, ...)
end

------------------------------------------------------------------------------------------------------------
-- Game events
------------------------------------------------------------------------------------------------------------

local eventFrame = CreateFrame("Frame")
local handlers = {}

-- Several files may want the same game event, so each event keeps a list of handlers and the frame is
-- registered once per event.
function ns:On(event, handler)
    if not handlers[event] then
        handlers[event] = {}
        eventFrame:RegisterEvent(event)
    end
    table.insert(handlers[event], handler)
end

function ns:Off(event, handler)
    local list = handlers[event]
    if not list then return end
    for i = #list, 1, -1 do
        if list[i] == handler then table.remove(list, i) end
    end
    if #list == 0 then
        handlers[event] = nil
        eventFrame:UnregisterEvent(event)
    end
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    if not list then return end
    for i = 1, #list do
        local ok, err = pcall(list[i], event, ...)
        if not ok then geterrorhandler()(err) end
    end
end)

------------------------------------------------------------------------------------------------------------
-- Modules
------------------------------------------------------------------------------------------------------------

-- A module is a plain table. Core calls its OnInit once the saved data is loaded and its OnLogin when the
-- character is in the world, in the order the files were loaded.
ns.modules = {}
local order = {}

function ns:NewModule(name)
    assert(not self.modules[name], "module already exists: " .. name)
    local module = { name = name }
    self.modules[name] = module
    self[name] = module
    order[#order + 1] = module
    return module
end

local function callAll(method)
    for _, module in ipairs(order) do
        if module[method] then
            local ok, err = pcall(module[method], module)
            if not ok then geterrorhandler()(err) end
        end
    end
end

------------------------------------------------------------------------------------------------------------
-- Saved data
------------------------------------------------------------------------------------------------------------

-- GHOSTDB is shared by every character on the account and holds guild data keyed by guild, plus the player's
-- own characters. GHOSTCharDB holds settings that belong to one character, such as where the window sits.
local DB_VERSION = 1

local function initSaved()
    GHOSTDB = GHOSTDB or {}
    GHOSTCharDB = GHOSTCharDB or {}
    local db = GHOSTDB
    db.version = db.version or DB_VERSION
    db.guilds = db.guilds or {}
    db.characters = db.characters or {}
    ns.db = db
    ns.char = GHOSTCharDB
end

-- Forever's GetNormalizedRealmName returned nothing at login in the owner's first test, which left every
-- roster name without a realm, so the realm is taken from whichever of the game's three sources answers first.
-- It is cached once found, and nil means none has answered yet.
local realmCache
function ns:Realm()
    if realmCache then return realmCache end
    local realm = GetNormalizedRealmName and GetNormalizedRealmName()
    if type(realm) ~= "string" or realm == "" then
        realm = select(2, UnitFullName("player"))
    end
    if (type(realm) ~= "string" or realm == "") and GetRealmName then
        realm = (GetRealmName() or ""):gsub("[%s%-]", "")
    end
    if type(realm) == "string" and realm ~= "" then
        realmCache = realm
        return realm
    end
    return nil
end

-- A guild is keyed by its name and the realm of the player who sees it, because two guilds on different
-- realms may share a name. It returns nil outside a guild and until the game has sent the guild's name and
-- the realm.
function ns:GuildKey()
    if not IsInGuild() then return nil end
    local guild = GetGuildInfo("player")
    local realm = self:Realm()
    if not guild or not realm then return nil end
    return guild .. "-" .. realm
end

-- The guild's table is made the first time it is asked for, so modules never test for it first. Version
-- 0.1.0-alpha.1 saved some data under the guild's name with an empty realm, and that table is folded into the
-- right one the first time it is found.
function ns:GuildData()
    local key = self:GuildKey()
    if not key then return nil end
    local guilds = self.db.guilds
    local guild = guilds[key] or {}
    guilds[key] = guild
    local old = guilds[(GetGuildInfo("player")) .. "-"]
    if old and old ~= guild then
        for field, value in pairs(old) do
            if type(value) == "table" and type(guild[field]) == "table" then
                for k, v in pairs(value) do
                    if guild[field][k] == nil then guild[field][k] = v end
                end
            elseif guild[field] == nil then
                guild[field] = value
            end
        end
        guilds[(GetGuildInfo("player")) .. "-"] = nil
    end
    return guild
end

------------------------------------------------------------------------------------------------------------
-- Start-up and the slash command
------------------------------------------------------------------------------------------------------------

ns:On("ADDON_LOADED", function(_, name)
    if name ~= ADDON then return end
    initSaved()
    callAll("OnInit")
end)

ns:On("PLAYER_LOGIN", function()
    callAll("OnLogin")
end)

SLASH_GHOST1 = "/ghost"
SlashCmdList.GHOST = function(text)
    local cmd = strtrim(text or ""):lower()
    if cmd == "version" then
        ns:Print("Version " .. ns.version, "Protocol " .. ns.protocol)
    elseif ns.UI and ns.UI.Toggle then
        ns.UI:Toggle(cmd ~= "" and cmd or nil)
    end
end
