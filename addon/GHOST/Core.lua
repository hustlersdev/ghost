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

-- Forever moved the item functions into C_Item, and GetItemInfo is gone from the globals there. GHOST reads them
-- through these, which take the global where a client still has it.
local C_Item = _G.C_Item or {}
ns.GetItemInfo = _G.GetItemInfo or C_Item.GetItemInfo or function() return nil end
ns.GetItemIcon = _G.GetItemIcon or C_Item.GetItemIconByID

ns.GetItemQualityColor = _G.GetItemQualityColor or C_Item.GetItemQualityColor
ns.GetItemCount = _G.GetItemCount or C_Item.GetItemCount
ns.GetItemInfoInstant = C_Item.GetItemInfoInstant

-- TipOwner opens GameTooltip the way the game's own bags do: from the hovered thing's top corner, growing left on
-- the right half of the screen and right on the left half, so it grows toward the room. A wide row has its corner
-- far from the mouse, so there the tooltip's corner sits above the mouse instead. It keeps the game's own
-- ANCHOR_LEFT and ANCHOR_RIGHT, which the game reads to put the Equipped tooltips on the far side of this one.
-- Every GHOST tooltip opens through here (rule 78, guardrails tooltips). Parker, 2026-12-12.
local TIP_WIDE, TIP_GAP_LEFT, TIP_GAP_RIGHT = 100, 4, 16
function ns.TipOwner(owner)
    local left, right, screen = owner:GetLeft(), owner:GetRight(), UIParent:GetRight()
    if not (left and right and screen and GetCursorPosition) then
        GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
        return
    end
    -- All in the tooltip's own units, since the window and the tooltip can be scaled apart.
    local tip = GameTooltip:GetEffectiveScale()
    local scale = owner:GetEffectiveScale() / tip
    left, right = left * scale, right * scale
    local middle = screen * UIParent:GetEffectiveScale() / tip / 2
    local wide = right - left > TIP_WIDE
    local at = wide and GetCursorPosition() / tip or (left + right) / 2
    if at >= middle then
        GameTooltip:SetOwner(owner, "ANCHOR_LEFT", wide and at - TIP_GAP_LEFT - left or 0, 0)
    else
        GameTooltip:SetOwner(owner, "ANCHOR_RIGHT", wide and at + TIP_GAP_RIGHT - right or 0, 0)
    end
end

-- The same for chat, party and guild calls a newer client keeps only under C_ChatInfo, C_PartyInfo, C_GuildInfo
-- or ChatFrameUtil. Each is nil only when the client has neither, and every caller checks for that.
local C_ChatInfo, C_PartyInfo, C_GuildInfo = _G.C_ChatInfo or {}, _G.C_PartyInfo or {}, _G.C_GuildInfo or {}
local ChatFrameUtil = _G.ChatFrameUtil or {}
ns.SendChatMessage = _G.SendChatMessage or C_ChatInfo.SendChatMessage
ns.SetLootMethod = _G.SetLootMethod or C_PartyInfo.SetLootMethod
ns.PromoteToLeader = _G.PromoteToLeader or C_PartyInfo.PromoteToLeader
ns.GuildInvite = _G.GuildInvite or C_GuildInfo.Invite
ns.GuildUninvite = _G.GuildUninvite or C_GuildInfo.Uninvite
ns.GuildSetMOTD = _G.GuildSetMOTD or C_GuildInfo.SetMOTD
ns.CanEditMOTD = _G.CanEditMOTD or C_GuildInfo.CanEditMOTD
ns.ChatFrame_SendTell = _G.ChatFrame_SendTell or ChatFrameUtil.SendTell
ns.AddMessageEventFilter = _G.ChatFrame_AddMessageEventFilter or ChatFrameUtil.AddMessageEventFilter
ns.SetPortraitToTexture = _G.SetPortraitToTexture

local GOLD = "|cffd4a017"

function ns:Print(...)
    local parts = { ... }
    for i = 1, #parts do parts[i] = tostring(parts[i]) end
    DEFAULT_CHAT_FRAME:AddMessage(GOLD .. "GHOST|r " .. table.concat(parts, ", "))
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
-- registered once per event. An event this client does not have, such as CRAFT_SHOW on Forever, is skipped and On
-- returns false, so one missing event never stops the rest of a file from loading.
local unknownEvents = {}
function ns:On(event, handler)
    if unknownEvents[event] then return false end
    if not handlers[event] then
        if not pcall(eventFrame.RegisterEvent, eventFrame, event) then
            unknownEvents[event] = true
            return false
        end
        handlers[event] = {}
    end
    table.insert(handlers[event], handler)
    return true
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
local DB_VERSION = 2

local function initSaved()
    GHOSTDB = GHOSTDB or {}
    GHOSTCharDB = GHOSTCharDB or {}
    local db = GHOSTDB
    -- Version 1 keyed the player's characters with the surname in the realm's place, so that list starts over
    -- and fills again as each character logs in.
    if (db.version or DB_VERSION) < 2 then
        db.characters, db.main = nil, nil
    end
    db.version = DB_VERSION
    db.guilds = db.guilds or {}
    db.characters = db.characters or {}
    ns.db = db
    ns.char = GHOSTCharDB
end

-- Forever runs mega-servers without realm names: the owner's client on 2026-12-08 returned nothing from both
-- GetRealmName and GetNormalizedRealmName, UnitFullName gave the first name and the surname as two values, and
-- the guild roster named members as "First Surname" with no realm. Realm returns nil on such a client, and
-- every name GHOST keeps is then the full name alone.
function ns:Realm()
    local realm = GetNormalizedRealmName and GetNormalizedRealmName()
    if (type(realm) ~= "string" or realm == "") and GetRealmName then
        realm = (GetRealmName() or ""):gsub("[%s%-]", "")
    end
    if type(realm) == "string" and realm ~= "" then return realm end
    return nil
end

-- NameKey turns a character name from anywhere in the game into the one key GHOST stores it under. With a realm
-- the key is "Name-Realm" as on other clients; without one any "-suffix" the game adds is dropped, so a name
-- from the roster, an addon message and the player's own client all come out the same.
function ns:NameKey(name, realm)
    if type(name) ~= "string" or name == "" then return nil end
    if realm == nil then realm = self:Realm() end
    if not realm or realm == "" then return (name:gsub("%-.*$", "")) end
    if name:find("-", 1, true) then return name end
    return name .. "-" .. realm
end

-- The player's own key is built from UnitFullName, whose second value is the realm on clients that have one
-- and the surname on Forever.
function ns:PlayerKey()
    local first, second = UnitFullName("player")
    if type(first) ~= "string" or first == "" or (issecretvalue and issecretvalue(first)) then return nil end
    local realm = self:Realm()
    if realm then return self:NameKey(first, realm) end
    if type(second) == "string" and second ~= "" and not first:find(" ", 1, true) then
        first = first .. " " .. second
    end
    return self:NameKey(first, false)
end

-- A guild is keyed by its name, plus the realm on clients that have one, because two guilds on different
-- realms may share a name. It returns nil outside a guild and until the game has sent the guild's name.
function ns:GuildKey()
    if not IsInGuild() then return nil end
    local guild = GetGuildInfo("player")
    if not guild then return nil end
    local realm = self:Realm()
    return realm and (guild .. "-" .. realm) or guild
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
    -- Names saved before 0.1.0-alpha.2 carried the surname as if it were a realm, and they cannot be told apart
    -- reliably, so that data is dropped once; the roster scan and members' next reports rebuild it in seconds.
    if not guild.namesV2 then
        guild.members, guild.reports, guild.namesV2 = nil, nil, true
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

-- MissingApi lists the game globals GHOST reads that this client does not have, from ApiNames.lua.
function ns:MissingApi()
    local out = {}
    for _, name in ipairs(ns.API_NAMES or {}) do
        if _G[name] == nil then out[#out + 1] = name end
    end
    return out
end

ns:On("PLAYER_LOGIN", function()
    -- Kept in the saved file, so the list can be read after a /reload without anyone copying it from chat.
    if ns.db then ns.db.apiCheck = { at = GetServerTime and GetServerTime() or 0, missing = ns:MissingApi() } end
    callAll("OnLogin")
end)

-- PrintStatus says what this copy holds and has heard, so a sync problem can be read without the sync log: the
-- footer's "Synced" only means nothing waits to be sent.
function ns:StatusLines()
    local lines = { "Version " .. ns.version .. ", protocol " .. ns.protocol }
    local led = ns.Ledger and ns.Ledger:Status()
    if not led then
        lines[#lines + 1] = "No guild data yet"
        return lines
    end
    lines[#lines + 1] = "Guild record, " .. led.entries .. " entries"
    if led.waiting > 0 then
        local names = {}
        for i = 1, math.min(#led.authors, 5) do
            local a = led.authors[i]
            names[i] = (a.key:gsub("%-.*$", "")) .. " " .. a.n
        end
        lines[#lines + 1] = led.waiting .. " waiting for their author or an officer to be online, "
            .. table.concat(names, ", ")
    else
        lines[#lines + 1] = "Nothing waiting for its author"
    end
    if led.unknown > 0 then lines[#lines + 1] = led.unknown .. " from a newer GHOST, kept until this copy updates" end
    local Comm = ns.Comm
    local copies, newest = 0, ns.version
    for _, v in pairs(Comm.versions) do
        copies = copies + 1
        if Comm.CompareVersions(newest, v) < 0 then newest = v end
    end
    lines[#lines + 1] = copies .. " other copies heard this session, newest " .. tostring(newest)
    local heard = Comm.lastSync and (GetServerTime() - Comm.lastSync) or nil
    lines[#lines + 1] = heard and ("Guild channel last active " .. heard .. " seconds ago")
        or "Nothing heard on the guild channel yet"
    local held, why = Comm:IsHeld()
    lines[#lines + 1] = Comm:QueueSize() .. " messages waiting to send" .. (held and (", held, " .. why) or "")
    return lines
end

function ns:PrintStatus()
    for _, line in ipairs(self:StatusLines()) do self:Print(line) end
end

SLASH_GHOST1 = "/ghost"
SlashCmdList.GHOST = function(text)
    local raw = strtrim(text or "")
    local cmd = raw:lower()
    if cmd:find("^roll") then
        -- "/ghost roll" with an item link starts a roll for it, and "/ghost roll" alone reopens the open one.
        local link = raw:match("|c%x+|Hitem:.-|h.-|h|r")
        if cmd:find("^roll%s+test") and ns.Roll then
            ns.Roll:StartTest(link)
        elseif link and ns.Roll then
            ns.Roll:Start(link)
        elseif ns.Roll and ns.Roll.session then
            ns:Fire("ROLL_CHANGED", ns.Roll.session)
        else
            ns:Print("/ghost roll, item link")
        end
    elseif cmd == "version" then
        ns:Print("Version " .. ns.version, "Protocol " .. ns.protocol)
    elseif cmd == "status" then
        ns:PrintStatus()
    elseif cmd == "debug" then
        -- The sync log lasts until the next reload, so it never stays on by accident.
        ns.debug = not ns.debug
        ns:Print("Sync log " .. (ns.debug and "on" or "off"))
    elseif cmd == "api" then
        local missing = ns:MissingApi()
        ns:Print(#missing == 0 and "Every game function GHOST uses is here"
            or ("Missing on this client, " .. table.concat(missing, ", ")))
    elseif cmd == "sr" or cmd:match("^sr%s") then
        if ns.SoftRes then ns.SoftRes:Slash(raw:match("^%S+%s*(.-)$")) end
    elseif cmd:match("^bid%s") then
        if ns.Roll then ns.Roll:Bid(tonumber(cmd:match("^bid%s+(%d+)"))) end
    elseif cmd:match("^link%s") or cmd == "link" then
        ns.Bridge:Link(text:match("^%s*%S+%s*(.-)%s*$"))
    elseif ns.UI and ns.UI.Toggle then
        ns.UI:Toggle(cmd ~= "" and cmd or nil)
    end
end
