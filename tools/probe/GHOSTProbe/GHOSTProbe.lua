-- GHOST Probe measures what the WoW: Forever client allows before GHOST depends on it. It is a throwaway
-- tool: nothing in addon/GHOST loads it, and every result it finds is written into docs/design.md by hand.
-- Results print to chat for a screenshot and are also kept in GHOSTProbeDB, which the game writes to disk at
-- logout or /reload.

local ADDON, PREFIX = "GHOSTProbe", "GHOSTProbe"
local GOLD = "|cffd4a017"

local db
local frame = CreateFrame("Frame")

local function say(...)
    local parts = { ... }
    for i = 1, #parts do parts[i] = tostring(parts[i]) end
    DEFAULT_CHAT_FRAME:AddMessage(GOLD .. "GP|r " .. table.concat(parts, " · "))
end

-- Retail-era clients can hand back "secret" values that raise when compared or concatenated, so anything read
-- from a unit goes through this check first.
local function isSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) == true
end

local function has(path)
    local node = _G
    for key in path:gmatch("[^.]+") do
        if type(node) ~= "table" then return false end
        node = node[key]
    end
    return node ~= nil
end

local function yn(v) return v and "yes" or "no" end

local function now() return GetServerTime and GetServerTime() or time() end

local function inEncounter()
    return IsEncounterInProgress and IsEncounterInProgress() or false
end

local function chatLockdown()
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
        local ok, v = pcall(C_ChatInfo.InChatMessagingLockdown)
        if ok then return v end
    end
    return nil
end

-- The client names its active addon restrictions through an enum whose members are not documented for Forever,
-- so every member is asked in turn and the active ones are returned by name.
local function activeRestrictions()
    local out = {}
    if not (C_RestrictedActions and C_RestrictedActions.IsAddOnRestrictionActive and Enum
            and Enum.AddOnRestrictionType) then
        return "n/a"
    end
    for name, value in pairs(Enum.AddOnRestrictionType) do
        local ok, active = pcall(C_RestrictedActions.IsAddOnRestrictionActive, value)
        if ok and active then out[#out + 1] = name end
    end
    table.sort(out)
    return #out > 0 and table.concat(out, "+") or "none"
end

local function enumName(enum, value)
    if type(enum) == "table" then
        for name, v in pairs(enum) do
            if v == value then return name end
        end
    end
    return tostring(value)
end

local blocked = {}

------------------------------------------------------------------------------------------------------------
-- Environment
------------------------------------------------------------------------------------------------------------

local API_CHECKS = {
    "C_ChatInfo.SendAddonMessage", "C_ChatInfo.InChatMessagingLockdown", "C_RestrictedActions",
    "LoggingCombat", "GetNumGuildBankTabs", "C_PlayerInteractionManager", "issecretvalue",
    "C_Club.GetGuildClubId", "C_GuildInfo", "C_Calendar", "C_EncodingUtil", "C_Timer.NewTicker",
}

local function runEnv()
    local version, build, date, interface = GetBuildInfo()
    db.env = { version = version, build = build, date = date, interface = interface, api = {} }
    say("Build", version, build, interface)
    local missing = {}
    for _, path in ipairs(API_CHECKS) do
        db.env.api[path] = has(path)
        if not has(path) then missing[#missing + 1] = path end
    end
    say("API missing", #missing > 0 and table.concat(missing, ", ") or "none")
    say("Restrictions", activeRestrictions(), "Chat lockdown " .. tostring(chatLockdown()))
end

------------------------------------------------------------------------------------------------------------
-- Combat logging: from a key press, from a timer, and from entering a raid or starting a boss
------------------------------------------------------------------------------------------------------------

local function tryLogging(how)
    local before = LoggingCombat()
    local ok, err = pcall(LoggingCombat, true)
    local after = LoggingCombat()
    db.log[how] = { ok = ok, err = err and tostring(err) or nil, before = before, after = after, at = now() }
    say("Log", how, ok and (after and "on" or "stayed off") or ("error " .. tostring(err)))
    return before
end

local function runLog()
    db.log = db.log or {}
    local was = tryLogging("key press")
    if not was then LoggingCombat(false) end
    C_Timer.After(1, function()
        local wasT = tryLogging("timer")
        if not wasT then LoggingCombat(false) end
        db.log.armed = true
        say("Log", "raid entry and boss pull armed")
    end)
end

local function logOnEvent(how)
    if db.log and db.log.armed and not db.log[how] then
        tryLogging(how)
    end
end

------------------------------------------------------------------------------------------------------------
-- Guild bank
------------------------------------------------------------------------------------------------------------

local function bankAddonState()
    local getInfo = (C_AddOns and C_AddOns.GetAddOnInfo) or GetAddOnInfo
    if not getInfo then return "n/a" end
    local ok, name, _, _, loadable, reason = pcall(getInfo, "Blizzard_GuildBankUI")
    if not ok then return "error" end
    if reason == "MISSING" or not name then return "missing" end
    return loadable and "present" or ("present, " .. tostring(reason))
end

local function runBank()
    db.bank = db.bank or {}
    db.bank.ui = bankAddonState()
    db.bank.api = has("GetNumGuildBankTabs")
    db.bank.interaction = (Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.GuildBanker) ~= nil
    say("Bank UI", db.bank.ui, "API " .. yn(db.bank.api), "Interaction " .. yn(db.bank.interaction))
    if db.bank.opened then
        say("Bank opened", db.bank.opened.tabs .. " tabs", date("%H:%M", db.bank.opened.at))
    else
        say("Bank opened", "not yet")
    end
end

local function bankOpened()
    local tabs = GetNumGuildBankTabs and GetNumGuildBankTabs() or -1
    db.bank = db.bank or {}
    db.bank.opened = { tabs = tabs, at = now() }
    say("Bank opened", tabs .. " tabs")
end

------------------------------------------------------------------------------------------------------------
-- Hover with clicks passing through, for locked notes
------------------------------------------------------------------------------------------------------------

local hover, hoverVariant = nil, 0

local function hoverText()
    local h = db.hover[hoverVariant]
    hover.label:SetText(("Variant %d\nHover %d · Clicks caught %d\nTarget changes %d")
        :format(hoverVariant, h.enters, h.clicks, h.targets))
end

local function runHover()
    db.hover = db.hover or {}
    if not hover then
        hover = CreateFrame("Frame", nil, UIParent)
        hover:SetSize(260, 130)
        hover:SetPoint("CENTER", 0, 80)
        hover:SetFrameStrata("HIGH")
        local bg = hover:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints()
        bg:SetColorTexture(0.1, 0.1, 0.1, 0.45)
        hover.bg = bg
        hover.label = hover:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        hover.label:SetPoint("CENTER")
        hover:SetScript("OnEnter", function()
            db.hover[hoverVariant].enters = db.hover[hoverVariant].enters + 1
            bg:SetColorTexture(0.6, 0.45, 0.05, 0.45)
            hoverText()
        end)
        hover:SetScript("OnLeave", function() bg:SetColorTexture(0.1, 0.1, 0.1, 0.45) end)
        hover:SetScript("OnMouseDown", function()
            db.hover[hoverVariant].clicks = db.hover[hoverVariant].clicks + 1
            hoverText()
        end)
    end

    hoverVariant = hoverVariant + 1
    if hoverVariant > 2 then
        hoverVariant = 0
        hover:Hide()
        for v = 1, 2 do
            local h = db.hover[v]
            if h then say("Hover variant " .. v, h.method, "hover " .. h.enters, "caught " .. h.clicks,
                "targets " .. h.targets) end
        end
        return
    end

    -- Variant 1 asks for motion without clicks. Variant 2 takes the mouse fully but hands clicks on to whatever
    -- is underneath. Whichever one lets a click target an NPC behind the box while still counting hovers is the
    -- one locked notes can use.
    local method
    if hoverVariant == 1 then
        if hover.SetMouseMotionEnabled and hover.SetMouseClickEnabled then
            hover:SetMouseMotionEnabled(true)
            hover:SetMouseClickEnabled(false)
            method = "motion only"
        else
            hover:EnableMouse(false)
            method = "motion API missing"
        end
    else
        if hover.SetMouseClickEnabled then hover:SetMouseClickEnabled(true) end
        hover:EnableMouse(true)
        if hover.SetPropagateMouseClicks then
            hover:SetPropagateMouseClicks(true)
            method = "propagate clicks"
        else
            method = "propagate API missing"
        end
    end
    db.hover[hoverVariant] = { method = method, enters = 0, clicks = 0, targets = 0 }
    hover:Show()
    hoverText()
    say("Hover variant " .. hoverVariant, method)
end

------------------------------------------------------------------------------------------------------------
-- Line drawing speed, for the Scratchpad
------------------------------------------------------------------------------------------------------------

local LINE_STEPS = { 0, 250, 500, 1000, 2000, 4000, 8000 }
local canvas, lines, lineRun = nil, {}, nil

local function setLineCount(n)
    if not canvas then
        canvas = CreateFrame("Frame", nil, UIParent)
        canvas:SetSize(600, 400)
        canvas:SetPoint("CENTER")
    end
    canvas:Show()
    local started = debugprofilestop()
    for i = #lines + 1, n do
        local line = canvas:CreateLine(nil, "ARTWORK")
        line:SetThickness(2)
        line:SetColorTexture(1, 0.82, 0, 0.5)
        line:SetStartPoint("BOTTOMLEFT", canvas, math.random(0, 600), math.random(0, 400))
        line:SetEndPoint("BOTTOMLEFT", canvas, math.random(0, 600), math.random(0, 400))
        lines[i] = line
    end
    for i = 1, #lines do lines[i]:SetShown(i <= n) end
    return debugprofilestop() - started
end

local function finishLines()
    setLineCount(0)
    canvas:Hide()
    frame:SetScript("OnUpdate", nil)
    for _, r in ipairs(db.lines) do
        say("Lines " .. r.n, ("%.0f fps"):format(r.fps), ("worst %.0f ms"):format(r.worst),
            ("build %.0f ms"):format(r.build))
    end
    lineRun = nil
end

local function runLines()
    if lineRun then return end
    db.lines = {}
    lineRun = { step = 1, elapsed = 0, frames = 0, worst = 0 }
    lineRun.build = setLineCount(LINE_STEPS[1])
    say("Lines", "measuring 7 steps · about 25 s · stand still")
    frame:SetScript("OnUpdate", function(_, dt)
        local r = lineRun
        r.elapsed = r.elapsed + dt
        -- The first half second after a step is skipped, because building thousands of lines stalls a frame or two
        -- and that cost is reported separately as the build time.
        if r.elapsed > 0.5 then
            r.frames = r.frames + 1
            if dt > r.worst then r.worst = dt end
        end
        if r.elapsed >= 3.5 then
            db.lines[#db.lines + 1] = { n = LINE_STEPS[r.step], fps = r.frames / (r.elapsed - 0.5),
                worst = r.worst * 1000, build = r.build }
            r.step = r.step + 1
            if not LINE_STEPS[r.step] then return finishLines() end
            r.elapsed, r.frames, r.worst = 0, 0, 0
            r.build = setLineCount(LINE_STEPS[r.step])
        end
    end)
end

------------------------------------------------------------------------------------------------------------
-- Layers, read from the zone part of a creature's GUID
------------------------------------------------------------------------------------------------------------

local function readLayer(unit)
    local guid = UnitGUID(unit)
    if guid == nil then return nil, "no unit" end
    if isSecret(guid) then return nil, "secret" end
    local kind, _, server, instance, zone, npc = strsplit("-", guid)
    if kind ~= "Creature" and kind ~= "Vehicle" then return nil, "not a creature" end
    return tonumber(zone), nil, tonumber(npc), tonumber(server), tonumber(instance)
end

-- Outside cities the zone part of the GUID was seen flipping between several values within one second, so the
-- probe now keeps every distinct NPC with the values its GUID carried. That shows whether each NPC keeps its own
-- value, which would make the field a spawn or phase number rather than the layer.
local function sampleLayer(unit)
    local zone, why, npc, server, instance = readLayer(unit)
    db.layer = db.layer or {}
    local l = db.layer
    l.samples, l.secret, l.npcs = l.samples or 0, l.secret or 0, l.npcs or {}
    if why == "secret" then l.secret = l.secret + 1 end
    if not zone then return end
    l.samples = l.samples + 1
    local map = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player") or 0
    local id = ("%d@%d"):format(npc or 0, map)
    local seen = l.npcs[id] or { npc = npc, map = map, zones = {}, server = server, instance = instance }
    l.npcs[id] = seen
    seen.zones[tostring(zone)] = (seen.zones[tostring(zone)] or 0) + 1
    seen.last = now()
end

local function runLayer()
    local zone, why, npc, server, instance = readLayer("target")
    if zone then
        say("Target", "NPC " .. tostring(npc), "zone " .. zone, "server " .. tostring(server),
            "instance " .. tostring(instance))
    else
        say("Target", why)
    end
    local l = db.layer
    if not (l and l.npcs) then return end
    -- The most recently seen NPCs are listed, each with every zone value its GUID has carried.
    local list = {}
    for _, seen in pairs(l.npcs) do list[#list + 1] = seen end
    table.sort(list, function(a, b) return a.last > b.last end)
    say("Samples", l.samples, "secret " .. l.secret, "NPCs " .. #list)
    for i = 1, math.min(8, #list) do
        local s, values = list[i], {}
        for z, n in pairs(s.zones) do values[#values + 1] = z .. "×" .. n end
        say("NPC " .. tostring(s.npc), "map " .. s.map, table.concat(values, " "))
    end
end

------------------------------------------------------------------------------------------------------------
-- Addon messages during a boss fight
------------------------------------------------------------------------------------------------------------

local beacon

local function bucket()
    return inEncounter() and "boss" or (InCombatLockdown() and "combat" or "calm")
end

local function count(tbl, key)
    tbl[key] = (tbl[key] or 0) + 1
end

local function sendBeacon(channel)
    db.comm.seq = db.comm.seq + 1
    local b = bucket()
    local msg = ("B|%d|%s|%s|%d"):format(db.comm.seq, channel, b, now())
    local ok, result = pcall(C_ChatInfo.SendAddonMessage, PREFIX, msg, channel)
    local code = ok and enumName(Enum and Enum.SendAddonMessageResult, result) or "error"
    -- Older clients return true or nothing on success, so both read as a send that left this client.
    if result == true or result == nil or result == 0 then code = ok and "Success" or code end
    local key = channel .. "/" .. b .. "/" .. code
    count(db.comm.sent, key)
    if code ~= "Success" and db.comm.lastFail ~= key then
        db.comm.lastFail = key
        say("Send", channel, b, code, "lockdown " .. tostring(chatLockdown()), activeRestrictions())
    end
end

local function runComm()
    if beacon then
        beacon:Cancel()
        beacon = nil
        say("Beacon", "off")
        return
    end
    db.comm = { seq = 0, sent = {}, got = {}, started = now(), events = {} }
    local channel = IsInRaid() and "RAID" or (IsInGroup() and "PARTY" or nil)
    -- Each tick sends once to the group and once to the guild, so a single fight shows whether either path is
    -- held back while a boss is engaged.
    beacon = C_Timer.NewTicker(2, function()
        if channel then sendBeacon(channel) end
        if IsInGuild() then sendBeacon("GUILD") end
    end)
    say("Beacon", "on", channel or "no group", IsInGuild() and "GUILD" or "no guild")
end

local function onAddonMessage(prefix, msg, channel, sender)
    if prefix ~= PREFIX or not db.comm then return end
    if isSecret(msg) or isSecret(sender) then
        count(db.comm.got, "secret")
        return
    end
    local _, _, _, theirBucket = strsplit("|", msg)
    local me = UnitName("player")
    local who = (sender == me or (sender and sender:match("^" .. me .. "%-"))) and "self" or "other"
    count(db.comm.got, ("%s/%s/them %s/me %s"):format(channel, who, tostring(theirBucket), bucket()))
end

local function runReport()
    local c = db.comm
    if not c then return say("Beacon", "never run") end
    say("Beacon", "seq " .. c.seq)
    local keys = {}
    for k in pairs(c.sent) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do say("Sent", k, c.sent[k]) end
    keys = {}
    for k in pairs(c.got) do keys[#keys + 1] = k end
    table.sort(keys)
    for _, k in ipairs(keys) do say("Got", k, c.got[k]) end
    for _, e in ipairs(c.events) do say(e.what, e.name or "", date("%H:%M:%S", e.at), "lockdown " .. tostring(e.lock)) end
end

------------------------------------------------------------------------------------------------------------
-- Events and the slash command
------------------------------------------------------------------------------------------------------------

frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("CHAT_MSG_ADDON")
frame:RegisterEvent("ENCOUNTER_START")
frame:RegisterEvent("ENCOUNTER_END")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("PLAYER_TARGET_CHANGED")
frame:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
frame:RegisterEvent("ADDON_ACTION_BLOCKED")
frame:RegisterEvent("ADDON_ACTION_FORBIDDEN")
pcall(frame.RegisterEvent, frame, "GUILDBANKFRAME_OPENED")
pcall(frame.RegisterEvent, frame, "PLAYER_INTERACTION_MANAGER_FRAME_SHOW")

frame:SetScript("OnEvent", function(_, event, ...)
    if event == "ADDON_LOADED" then
        if ... ~= ADDON then return end
        GHOSTProbeDB = GHOSTProbeDB or {}
        db = GHOSTProbeDB
        C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
        return
    end
    if not db then return end
    if event == "CHAT_MSG_ADDON" then
        onAddonMessage(...)
    elseif event == "ENCOUNTER_START" or event == "ENCOUNTER_END" then
        local _, name = ...
        if db.comm then
            table.insert(db.comm.events, { what = event == "ENCOUNTER_START" and "Pull" or "End",
                name = name, at = now(), lock = chatLockdown() })
        end
        say(event == "ENCOUNTER_START" and "Pull" or "End", name or "", "lockdown " .. tostring(chatLockdown()),
            activeRestrictions())
        if event == "ENCOUNTER_START" then logOnEvent("boss pull") end
    elseif event == "PLAYER_ENTERING_WORLD" then
        local _, kind = IsInInstance()
        if kind == "raid" then logOnEvent("raid entry") end
    elseif event == "PLAYER_TARGET_CHANGED" then
        if hover and hover:IsShown() and db.hover[hoverVariant] then
            db.hover[hoverVariant].targets = db.hover[hoverVariant].targets + 1
            hoverText()
        end
        sampleLayer("target")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        sampleLayer("mouseover")
    elseif event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        local who, fn = ...
        if who == ADDON then
            blocked[#blocked + 1] = event .. " " .. tostring(fn)
            db.blocked = blocked
            say("Blocked", event == "ADDON_ACTION_FORBIDDEN" and "forbidden" or "blocked", tostring(fn))
        end
    elseif event == "GUILDBANKFRAME_OPENED" then
        bankOpened()
    elseif event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" then
        local kind = ...
        if Enum and Enum.PlayerInteractionType and kind == Enum.PlayerInteractionType.GuildBanker then
            bankOpened()
        end
    end
end)

local COMMANDS = {
    env = runEnv, log = runLog, bank = runBank, hover = runHover, lines = runLines,
    layer = runLayer, beacon = runComm, report = runReport,
    reset = function() wipe(GHOSTProbeDB) say("Reset", "done") end,
}

SLASH_GHOSTPROBE1 = "/gp"
SlashCmdList.GHOSTPROBE = function(text)
    local cmd = strtrim(text or ""):lower()
    local fn = COMMANDS[cmd]
    if fn then return fn() end
    say("Commands", "env · log · bank · hover · lines · layer · beacon · report · reset")
end
