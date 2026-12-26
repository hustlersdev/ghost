local ADDON, ns = ...
_G.GHOST = ns

ns.name = ADDON
ns.version = (C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata)(ADDON, "Version") or "dev"

ns.protocol = 1
ns.schema = 1

local C_Item = _G.C_Item or {}
ns.GetItemInfo = _G.GetItemInfo or C_Item.GetItemInfo or function() return nil end
ns.GetItemIcon = _G.GetItemIcon or C_Item.GetItemIconByID

ns.GetItemQualityColor = _G.GetItemQualityColor or C_Item.GetItemQualityColor
ns.GetItemCount = _G.GetItemCount or C_Item.GetItemCount
ns.GetItemInfoInstant = C_Item.GetItemInfoInstant

local TIP_WIDE, TIP_GAP_LEFT, TIP_GAP_RIGHT = 100, 4, 16
function ns.TipOwner(owner)
    local left, right, screen = owner:GetLeft(), owner:GetRight(), UIParent:GetRight()
    if not (left and right and screen and GetCursorPosition) then
        GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
        return
    end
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

local C_ChatInfo, C_PartyInfo, C_GuildInfo = _G.C_ChatInfo or {}, _G.C_PartyInfo or {}, _G.C_GuildInfo or {}
local ChatFrameUtil = _G.ChatFrameUtil or {}
ns.SendChatMessage = _G.SendChatMessage or C_ChatInfo.SendChatMessage
ns.SetLootMethod = _G.SetLootMethod or C_PartyInfo.SetLootMethod
ns.PromoteToLeader = _G.PromoteToLeader or C_PartyInfo.PromoteToLeader
ns.GuildSetMOTD = _G.GuildSetMOTD or C_GuildInfo.SetMOTD
ns.CanEditMOTD = _G.CanEditMOTD or C_GuildInfo.CanEditMOTD
ns.ChatFrame_SendTell = _G.ChatFrame_SendTell or ChatFrameUtil.SendTell
ns.AddMessageEventFilter = _G.ChatFrame_AddMessageEventFilter or ChatFrameUtil.AddMessageEventFilter
ns.SetPortraitToTexture = _G.SetPortraitToTexture

local function late(find)
    return function(...)
        local fn = find()
        if fn then return fn(...) end
    end
end
ns.GetGuildMOTD = late(function() return _G.GetGuildRosterMOTD or C_GuildInfo.GetMOTD end)
ns.GetGuildInfoText = late(function() return _G.GetGuildInfoText or C_GuildInfo.GetInfoText end)
ns.IsEncounterInProgress = late(function()
    return _G.IsEncounterInProgress or (_G.C_InstanceEncounter and _G.C_InstanceEncounter.IsEncounterInProgress)
end)
ns.GetCVar = late(function() return _G.GetCVar or (_G.C_CVar and _G.C_CVar.GetCVar) end)
ns.ReloadUI = late(function() return _G.ReloadUI or (_G.C_UI and _G.C_UI.Reload) end)

local GOLD = "|cffd4a017"

function ns:Print(...)
    local parts = { ... }
    for i = 1, #parts do parts[i] = tostring(parts[i]) end
    DEFAULT_CHAT_FRAME:AddMessage(GOLD .. "GHOST|r " .. table.concat(parts, ", "))
end

function ns:FakeWhisper(text)
    local info = ChatTypeInfo and ChatTypeInfo.WHISPER
    local r, g, b = info and info.r or 1, info and info.g or 0.5, info and info.b or 1
    local line = "GHOST whispers: " .. text
    local sent = false
    if ChatFrame_ContainsMessageGroup then
        for i = 1, NUM_CHAT_WINDOWS or 10 do
            local frame = _G["ChatFrame" .. i]
            if frame and frame.AddMessage and ChatFrame_ContainsMessageGroup(frame, "WHISPER") then
                frame:AddMessage(line, r, g, b)
                sent = true
            end
        end
    end
    if not sent then DEFAULT_CHAT_FRAME:AddMessage(line, r, g, b) end
end

ns.callbacks = LibStub("CallbackHandler-1.0"):New(ns)

function ns:Fire(message, ...)
    self.callbacks:Fire(message, ...)
end

local eventFrame = CreateFrame("Frame")
local handlers = {}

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

local DB_VERSION = 2

local function initSaved()
    GHOSTDB = GHOSTDB or {}
    GHOSTCharDB = GHOSTCharDB or {}
    local db = GHOSTDB
    if (db.version or DB_VERSION) < 2 then
        db.characters, db.main = nil, nil
    end
    db.version = DB_VERSION
    db.guilds = db.guilds or {}
    db.characters = db.characters or {}
    ns.db = db
    ns.char = GHOSTCharDB
end

function ns:Realm()
    local realm = GetNormalizedRealmName and GetNormalizedRealmName()
    if (type(realm) ~= "string" or realm == "") and GetRealmName then
        realm = (GetRealmName() or ""):gsub("[%s%-]", "")
    end
    if type(realm) == "string" and realm ~= "" then return realm end
    return nil
end

function ns:NameKey(name, realm)
    if type(name) ~= "string" or name == "" then return nil end
    local own = self:Realm()
    if realm == nil then realm = own end
    if not own then
        if type(realm) == "string" and realm ~= "" and not name:find("[%s%-]") then return name .. " " .. realm end
        local first, last = name:match("^([^%s%-]+)%-([^%s%-]+)$")
        if first then return first .. " " .. last end
        return (name:gsub("%-.*$", ""))
    end
    if not realm or realm == "" then return (name:gsub("%-.*$", "")) end
    if name:find("-", 1, true) then return name end
    return name .. "-" .. realm
end

function ns:SameKey(key)
    if type(key) ~= "string" or self:Realm() then return key end
    return self:NameKey(key, false) or key
end

local function hidden(value)
    return issecretvalue ~= nil and issecretvalue(value) and true or false
end

function ns:PlayerKey()
    local first, second = UnitFullName("player")
    if type(first) ~= "string" or first == "" or hidden(first) then return self._playerKey end
    if hidden(second) then second = nil end
    local realm = self:Realm()
    local key
    if realm then
        key = self:NameKey(first, realm)
    else
        if type(second) == "string" and second ~= "" and not first:find(" ", 1, true) then
            first = first .. " " .. second
        end
        key = self:NameKey(first, false)
    end
    if key then self._playerKey = key end
    return key or self._playerKey
end

function ns:UnitKey(unit)
    if not UnitName then return nil end
    local name, realm = UnitName(unit)
    if type(name) ~= "string" or name == "" or hidden(name) then return nil end
    if type(realm) ~= "string" or realm == "" or hidden(realm) then realm = nil end
    return self:NameKey(name, realm)
end

function ns:GroupKey(name)
    local key = self:NameKey(name)
    if not key or self:Realm() or key:find("[%s%-]") then return key end
    local me = self:PlayerKey()
    if me and me:sub(1, #key + 1) == key .. " " then return me end
    local raid = IsInRaid and IsInRaid()
    for i = 1, raid and 40 or 4 do
        local unit = self:UnitKey((raid and "raid" or "party") .. i)
        if unit and unit:sub(1, #key + 1) == key .. " " then return unit end
    end
    return key
end

function ns:GuildKey()
    if not IsInGuild() then return nil end
    local guild = GetGuildInfo("player")
    if not guild then return nil end
    local realm = self:Realm()
    return realm and (guild .. "-" .. realm) or guild
end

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
    if not guild.namesV2 then
        guild.members, guild.reports, guild.namesV2 = nil, nil, true
    end
    return guild
end

ns:On("ADDON_LOADED", function(_, name)
    if name ~= ADDON then return end
    initSaved()
    callAll("OnInit")
end)

local function blocked(_, addon, fn)
    if addon ~= ADDON then return end
    ns.blockedCalls = ns.blockedCalls or {}
    if ns.blockedCalls[fn or "?"] then return end
    ns.blockedCalls[fn or "?"] = true
    ns:Print("The game blocked " .. tostring(fn or "an action") .. "; please report this to the GHOST team")
end
ns:On("ADDON_ACTION_BLOCKED", blocked)
ns:On("ADDON_ACTION_FORBIDDEN", blocked)

function ns:MissingApi()
    local out = {}
    for _, name in ipairs(ns.API_NAMES or {}) do
        if _G[name] == nil then out[#out + 1] = name end
    end
    for _, name in ipairs(ns.API_MEMBERS or {}) do
        local space, fn = name:match("^([%w_]+)%.([%w_]+)$")
        if not (space and type(_G[space]) == "table" and _G[space][fn] ~= nil) then out[#out + 1] = name end
    end
    local valid = C_EventUtils and C_EventUtils.IsEventValid
    if valid then
        for _, name in ipairs(ns.API_EVENTS or {}) do
            if not valid(name) then out[#out + 1] = name end
        end
    end
    return out
end

ns:On("PLAYER_ENTERING_WORLD", function(_, _, reloading)
    if ns.reloaded == nil then ns.reloaded = reloading == true end
end)

ns:On("PLAYER_LOGIN", function()
    if ns.db then ns.db.apiCheck = { at = GetServerTime and GetServerTime() or 0, missing = ns:MissingApi() } end
    callAll("OnLogin")
end)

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
    if Comm.receiveOnly then
        lines[#lines + 1] = "Receive only until GHOST updates"
        lines[#lines + 1] = "Guild changes from this copy are paused"
    end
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

function ns:SyncNow()
    local L = self.Ledger
    if not L or not (IsInGuild and IsInGuild()) then
        self:Print("Not in a guild")
        return false
    end
    if L:SyncNow() then
        self:Print("Sync sent, online guildmates catch up in a few seconds")
        return true
    end
    local wait = L:SyncWait()
    self:Print(wait > 0 and ("Sync sent already, again in " .. wait .. "s") or "No guild data yet")
    return false
end

function ns:GuildmatesOnline()
    local me, n = self:PlayerKey(), 0
    for _, m in ipairs(self.Roster and self.Roster:GetMembers() or {}) do
        if m.online and m.key ~= me then n = n + 1 end
    end
    return n
end

function ns:Resync(confirmed)
    local L = self.Ledger
    if not L or not (IsInGuild and IsInGuild()) then
        self:Print("Not in a guild")
        return false
    end
    if self:GuildmatesOnline() == 0 then
        self:Print("No guildmates online to rebuild from")
        return false
    end
    if not confirmed then
        self:Print("Resync drops every guild entry on this character except its own and fetches them again")
        self:Print("Type /ghost resync confirm to go ahead")
        return false
    end
    local n = L:Resync()
    if not n then
        self:Print("No guild data yet")
        return false
    end
    self:Print("Resync started: " .. n .. " entries dropped, online guildmates send them again")
    return true
end

SLASH_GHOST1 = "/ghost"
local timing
function ns:Timing()
    if timing then
        local list = {}
        for name, t in pairs(timing) do
            if t.total >= 1 then list[#list + 1] = { name, t } end
        end
        table.sort(list, function(a, b) return a[2].total > b[2].total end)
        ns:Print("Slowest GHOST calls since /ghost timing:")
        for i = 1, math.min(12, #list) do
            local t = list[i][2]
            ns:Print(string.format("%s: %d ms in %d calls, longest %d ms", list[i][1], t.total, t.calls, t.most))
        end
        if #list == 0 then ns:Print("Nothing took over 1 ms") end
        for _, t in pairs(timing) do t.total, t.calls, t.most = 0, 0, 0 end
        return
    end
    timing = {}
    local function wrap(owner, prefix)
        if type(owner) ~= "table" then return end
        for k, fn in pairs(owner) do
            if type(fn) == "function" and type(k) == "string" then
                local name, t = prefix .. k, { total = 0, calls = 0, most = 0 }
                timing[name] = t
                owner[k] = function(...)
                    local start = debugprofilestop()
                    local a, b, c, d, e = fn(...)
                    local took = debugprofilestop() - start
                    t.total, t.calls, t.most = t.total + took, t.calls + 1, math.max(t.most, took)
                    return a, b, c, d, e
                end
            end
        end
    end
    wrap(ns.Art, "Art.")
    wrap(ns.Journal, "Journal.")
    local view = ns.UI and ns.UI.journalView
    wrap(view, "Journal page:")
    wrap(view and view.viewer, "Boss viewer:")
    ns:Print("Timing on: open the slow page, then type /ghost timing again")
end

SlashCmdList.GHOST = function(text)
    local raw = strtrim(text or "")
    local cmd = raw:lower()
    if cmd:find("^roll") then
        local link = raw:match("|c%x+|Hitem:.-|h.-|h|r")
        if cmd:find("^roll%s+test") and ns.Roll then
            ns.Roll:StartTest(link, cmd:find("^roll%s+test%s+tie") ~= nil)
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
    elseif cmd == "sync" then
        ns:SyncNow()
    elseif cmd == "resync" or cmd == "resync confirm" then
        ns:Resync(cmd == "resync confirm")
    elseif cmd == "debug" then
        ns.debug = not ns.debug
        ns:Print("Sync log " .. (ns.debug and "on" or "off"))
    elseif cmd == "api" then
        local missing = ns:MissingApi()
        ns:Print(#missing == 0 and "Every game function GHOST uses is here"
            or ("Missing on this client, " .. table.concat(missing, ", ")))
    elseif cmd == "art" then
        for _, line in ipairs(ns.Art and ns.Art.Report() or {}) do ns:Print(line) end
        if ns.UI and ns.UI.BossModelReport then ns:Print(ns.UI.BossModelReport()) end
        if ns.UI and ns.UI.BossModelSizes then
            for _, line in ipairs(ns.UI.BossModelSizes()) do ns:Print(line) end
        end
    elseif cmd == "faces" then
        if ns.UI and ns.UI.Portrait then ns.UI.Portrait.Gallery() end
    elseif cmd == "timing" then
        ns:Timing()
    elseif cmd:match("^bosssize%s") then
        local fill = tonumber(cmd:match("^bosssize%s+([%d%.]+)"))
        if ns.UI and ns.UI.BossModelResize and ns.UI.BossModelResize(fill) then
            ns:Print("Boss model size " .. ns.UI.BossModelFill())
        end
    elseif cmd == "sr" or cmd:match("^sr%s") then
        if ns.SoftRes then ns.SoftRes:Slash(raw:match("^%S+%s*(.-)$")) end
    elseif cmd == "price" or cmd:match("^price%s") then
        if ns.PriceCheck then ns.PriceCheck:Check(raw) end
    elseif cmd:match("^bid%s") then
        if ns.Roll then ns.Roll:Bid(tonumber(cmd:match("^bid%s+(%d+)"))) end
    elseif cmd:match("^link%s") or cmd == "link" then
        ns.Bridge:Link(text:match("^%s*%S+%s*(.-)%s*$"))
    elseif ns.UI and ns.UI.Toggle then
        ns.UI:Toggle(cmd ~= "" and cmd or nil)
    end
end
