-- SoftRes runs a soft reserve for one group, so a GHOST guild hosting a pickup run can let players from outside the
-- guild reserve too. Guild nights keep their reserves in the ledger; this is the run-scoped path beside it.
--
-- Only the run's soft reserve ever travels, and only on the group's channel: the run's id, how many reserves each
-- player has, whether the list is locked, and each player's item ids keyed by their name. No ledger entry, roster
-- line, note or point total goes with it, and Comm refuses any message type not cleared for group channels.
--
-- The host is the group's leader or loot master. Players send their own picks to the host, the host checks them
-- (one player's own picks only, no more than allowed, not after the lock) and sends the whole list back out, so
-- every copy in the group shows the same reserves. The roll window reads them through Reservers.
--
-- The run's rules, set by Parker: reserves stay open until the host locks them, which happens by itself at the
-- first boss pull if nobody locked sooner. Raid chat is told who has still to pick when the group enters the
-- instance, before the lock and at the lock. The host can unlock, or change one player's reserves even while
-- locked, and every such change is announced in raid chat and kept in the run's log with its time. A player who
-- leaves the group forfeits their reserves, stamped with the time; brought back into the same run, the forfeit
-- clears.

local ADDON, ns = ...
local GetItemInfo = ns.GetItemInfo

local SoftRes = ns:NewModule("SoftRes")

SoftRes.MAX_PLAYERS = 40
SoftRes.MAX_LOG = 20

local function now()
    return (GetServerTime and GetServerTime()) or (time and time()) or 0
end

local function short(key)
    return (type(key) == "string" and key:match("^([^-]+)")) or tostring(key)
end

local function itemText(id)
    local name, link
    if GetItemInfo then name, link = GetItemInfo(id) end
    return link or name or ("item " .. id)
end

local function say(text)
    local ch = IsInRaid and IsInRaid() and "RAID" or (IsInGroup and IsInGroup() and "PARTY") or nil
    if ch then ns.Comm:Say(text, ch) end
end

local function channel()
    if IsInRaid and IsInRaid() then return "RAID" end
    if IsInGroup and IsInGroup() then return "PARTY" end
    return nil
end

local function me() return ns:PlayerKey() end

-- Picks travel as "id,id" strings, which keeps each player's line small and easy to check.
-- CurrentRaid names the Forever raid this character stands in, so the reserve list opens on its bosses.
function SoftRes.CurrentRaid()
    if not GetInstanceInfo then return nil end
    local name = GetInstanceInfo()
    for _, raid in ipairs(ns.RAIDS or {}) do
        if raid.name == name then return name end
    end
    return nil
end

function SoftRes._parse(text, max)
    if type(text) ~= "string" or #text > 40 then return nil end
    local ids = {}
    for id in text:gmatch("%d+") do
        local n = tonumber(id)
        if n and n > 0 and n < 10000000 then ids[#ids + 1] = n end
    end
    if #ids > (max or 1) then return nil end
    return ids
end

function SoftRes._join(ids)
    local parts = {}
    for i, id in ipairs(ids or {}) do parts[i] = tostring(id) end
    return table.concat(parts, ",")
end

-- Clean takes a whole list as it arrived and keeps only well-formed lines, for players in the group.
function SoftRes._clean(d, inGroup)
    if type(d) ~= "table" or type(d.id) ~= "string" or #d.id > 24 then return nil end
    local max = tonumber(d.max)
    if not max or max < 1 or max > 3 then return nil end
    local picks, n = {}, 0
    for key, text in pairs(type(d.picks) == "table" and d.picks or {}) do
        if n >= SoftRes.MAX_PLAYERS then break end
        local ids = type(key) == "string" and #key <= 64 and (not inGroup or inGroup(key)) and SoftRes._parse(text, max)
        if ids and #ids > 0 then
            picks[key] = ids
            n = n + 1
        end
    end
    local forfeit = {}
    for key, at in pairs(type(d.forfeit) == "table" and d.forfeit or {}) do
        if picks[key] and tonumber(at) then forfeit[key] = tonumber(at) end
    end
    local log = {}
    for _, line in ipairs(type(d.log) == "table" and d.log or {}) do
        if #log >= SoftRes.MAX_LOG then break end
        if type(line) == "string" and #line <= 160 then log[#log + 1] = line end
    end
    return { id = d.id, max = max, locked = d.locked and true or false, picks = picks, forfeit = forfeit, log = log }
end

local function wire(s)
    local picks = {}
    for key, ids in pairs(s.picks) do picks[key] = SoftRes._join(ids) end
    return { id = s.id, max = s.max, locked = s.locked or nil, picks = picks, forfeit = s.forfeit, log = s.log }
end

local function inGroup(key)
    return ns.Roll and ns.Roll:Group()[key] ~= nil
end

local function mayHost(key)
    return ns.Roll and ns.Roll:MayRun(key)
end

local function broadcast()
    local s, ch = SoftRes.session, channel()
    if s and ch and s.host == me() then ns.Comm:Send("SR_STATE", wire(s), ch, nil, "NORMAL") end
    ns:Fire("SOFTRES_CHANGED", s)
end

-- Open starts a run's soft reserve with max picks each, for the group's leader or loot master.
function SoftRes:Open(max)
    max = tonumber(max) or 1
    if max < 1 or max > 3 then return false end
    if not channel() then
        ns:Print("Soft reserve needs a party or raid")
        return false
    end
    if not mayHost(me()) then
        ns:Print("Soft reserve is opened by the leader or loot master")
        return false
    end
    local id = ns.Ledger and ns.Ledger.NewId and ns.Ledger:NewId("s") or tostring(GetTime and GetTime() or 0)
    self.session = { id = id, host = me(), max = max, locked = false, picks = {}, forfeit = {}, log = {} }
    broadcast()
    if ns.Comm then
        ns.Comm:Say("GHOST soft reserve open, " .. max .. " each, /ghost sr and shift-click items", channel())
    end
    return true
end

-- Note keeps one line in the run's log, newest last, as "time|who|what".
function SoftRes:_note(text)
    local s = self.session
    if not s then return end
    s.log = s.log or {}
    s.log[#s.log + 1] = now() .. "|" .. short(me()) .. "|" .. text
    while #s.log > SoftRes.MAX_LOG do table.remove(s.log, 1) end
end

-- Missing lists, by name, the group's players who have not reserved anything yet.
function SoftRes:Missing()
    local s, out = self.session, {}
    if not s then return out end
    for key in pairs(ns.Roll and ns.Roll:Group() or {}) do
        if not s.picks[key] then out[#out + 1] = key end
    end
    table.sort(out)
    return out
end

-- Remind tells raid chat who has still to pick, for the host.
function SoftRes:Remind()
    local s = self.session
    if not s or s.host ~= me() or s.locked then return false end
    local missing = self:Missing()
    if #missing == 0 then
        say("GHOST soft reserve, every player has picked")
    else
        local names = {}
        for i, key in ipairs(missing) do names[i] = short(key) end
        say("GHOST soft reserve, still to pick: " .. table.concat(names, ", ") .. ", /ghost sr")
    end
    return true
end

function SoftRes:Lock(on, why)
    local s = self.session
    if not s or s.host ~= me() then return false end
    on = on ~= false
    if s.locked == on then return true end
    if on then
        self:Remind()
        local count = 0
        for key in pairs(s.picks) do
            if not s.forfeit[key] then count = count + 1 end
        end
        say("GHOST soft reserve locked" .. (why and (", " .. why) or "") .. ", " .. count .. " reserving, "
            .. #self:Missing() .. " without")
        self:_note("locked")
    else
        say("GHOST soft reserve unlocked by " .. short(me()))
        self:_note("unlocked")
    end
    s.locked = on
    broadcast()
    return true
end

-- Set is the host changing one player's reserves, allowed even while locked. Raid chat hears of every change and
-- the run's log keeps it, so the raid can see nothing was moved quietly.
function SoftRes:Set(key, ids)
    local s = self.session
    if not s or s.host ~= me() or not key or not ids or #ids > s.max then return false end
    if not s.picks[key] and not inGroup(key) then return false end
    local names = {}
    for i, id in ipairs(ids) do names[i] = itemText(id) end
    local what = #ids > 0 and table.concat(names, ", ") or "nothing"
    s.picks[key] = #ids > 0 and ids or nil
    s.forfeit[key] = nil
    say("GHOST soft reserve, " .. short(me()) .. " changed " .. short(key) .. " to " .. what)
    self:_note(short(key) .. " set to " .. SoftRes._join(ids))
    broadcast()
    return true
end

-- Check runs on the host after the group changes: a player with reserves who left forfeits them, with the time,
-- and one brought back into the same run has the forfeit cleared.
function SoftRes:_check()
    local s = self.session
    if not s or s.host ~= me() then return false end
    local group, changed = ns.Roll and ns.Roll:Group() or {}, false
    for key in pairs(s.picks) do
        if not group[key] and not s.forfeit[key] then
            s.forfeit[key] = now()
            say("GHOST soft reserve, " .. short(key) .. " left the group, reserve forfeit")
            self:_note(short(key) .. " left, forfeit")
            changed = true
        elseif group[key] and s.forfeit[key] then
            s.forfeit[key] = nil
            say("GHOST soft reserve, " .. short(key) .. " is back, forfeit cleared")
            self:_note(short(key) .. " back, forfeit cleared")
            changed = true
        end
    end
    return changed
end

function SoftRes:Close()
    local s = self.session
    if not s then return false end
    if s.host == me() and channel() then ns.Comm:Send("SR_END", { id = s.id }, channel(), nil, "NORMAL") end
    self.session = nil
    ns:Fire("SOFTRES_CHANGED", nil)
    return true
end

-- Take is the host's check of one player's picks, from the player's own copy or the host's own.
function SoftRes:_take(key, ids)
    local s = self.session
    if not s or s.locked or not key or not ids or #ids > s.max then return false end
    if key ~= s.host and not inGroup(key) then return false end
    if s.forfeit[key] then return false end
    s.picks[key] = #ids > 0 and ids or nil
    broadcast()
    return true
end

-- Pick sends the player's own reserves to the host. An empty list takes them back.
function SoftRes:Pick(ids)
    local s = self.session
    if not s then
        ns:Print("No soft reserve open in this group")
        return false
    end
    if s.locked then
        ns:Print("Soft reserve locked")
        return false
    end
    if #ids > s.max then
        ns:Print("Soft reserve, " .. s.max .. " each")
        return false
    end
    if s.host == me() then return self:_take(me(), ids) end
    local ch = channel()
    if not ch then return false end
    ns.Comm:Send("SR_PICK", { id = s.id, items = SoftRes._join(ids) }, ch, nil, "NORMAL")
    return true
end

function SoftRes:Mine()
    local s = self.session
    return s and s.picks[me()] or {}
end

-- Reservers lists, in order, the players who reserved an item in the group's soft reserve.
function SoftRes:Reservers(itemId)
    local s, out = self.session, {}
    if not s then return out end
    for key, ids in pairs(s.picks) do
        if not s.forfeit[key] then
            for _, id in ipairs(ids) do
                if id == itemId then out[#out + 1] = key end
            end
        end
    end
    table.sort(out)
    return out
end

local function fromGroup(ch)
    return ch == "RAID" or ch == "PARTY" or ch == "INSTANCE_CHAT"
end

local function onState(d, sender, ch)
    if not fromGroup(ch) or not mayHost(sender) then return end
    local clean = SoftRes._clean(d, inGroup)
    if not clean then return end
    clean.host = sender
    SoftRes.session = clean
    ns:Fire("SOFTRES_CHANGED", clean)
end

local function onPick(d, sender, ch)
    local s = SoftRes.session
    if not fromGroup(ch) or not s or s.host ~= me() or d.id ~= s.id then return end
    SoftRes:_take(sender, SoftRes._parse(d.items, s.max))
end

local function onEnd(d, sender, ch)
    local s = SoftRes.session
    if not fromGroup(ch) or not s or s.host ~= sender or d.id ~= s.id then return end
    SoftRes.session = nil
    ns:Fire("SOFTRES_CHANGED", nil)
end

-- List prints the run's reserves, forfeits and log to the player's own chat window.
-- Clock reads a time in the 12 or 24 hour form chosen in Settings.
local function clock(at)
    local t = date("*t", at)
    if ns.UI and ns.UI.Clock then return ns.UI.Clock(t.hour * 60 + t.min) end
    return date("%H:%M", at)
end

function SoftRes:List()
    local s = self.session
    if not s then
        ns:Print("No soft reserve open in this group")
        return false
    end
    ns:Print("Soft reserve, " .. s.max .. " each" .. (s.locked and ", locked" or ", open"))
    local keys = {}
    for key in pairs(s.picks) do keys[#keys + 1] = key end
    table.sort(keys)
    for _, key in ipairs(keys) do
        local names = {}
        for i, id in ipairs(s.picks[key]) do names[i] = itemText(id) end
        local line = short(key) .. ", " .. table.concat(names, ", ")
        if s.forfeit[key] then line = line .. ", forfeit " .. clock(s.forfeit[key]) end
        ns:Print(line)
    end
    for _, entry in ipairs(s.log or {}) do
        local at, who, what = entry:match("^(%d+)|([^|]*)|(.*)$")
        if at then ns:Print(clock(tonumber(at)) .. ", " .. who .. ", " .. what) end
    end
    return true
end

-- Slash: "/ghost sr" opens the player's picks, "/ghost sr open 2", "lock", "unlock" and "close" are the host's,
-- and "/ghost sr" followed by item links reserves them straight away.
function SoftRes:Slash(rest)
    rest = strtrim(rest or "")
    local word, arg = rest:lower():match("^(%a*)%s*(.-)$")
    if word == "open" then return self:Open(tonumber(arg) or 1) end
    if word == "lock" then return self:Lock(true) end
    if word == "unlock" then return self:Lock(false) end
    if word == "close" then return self:Close() end
    if word == "remind" then return self:Remind() end
    if word == "list" then return self:List() end
    if word == "set" then
        local who = arg:match("^(%S+)")
        local s = self.session
        if not who or not s or s.host ~= me() then
            ns:Print("/ghost sr set Name, for the leader or loot master")
            return false
        end
        local key = ns:NameKey(who)
        if ns.UI and ns.UI.ReserveDialog then
            ns.UI.ReserveDialog("Soft reserve, " .. short(key), s.max, s.picks[key] or {},
                function(list) return self:Set(key, list) end, SoftRes.CurrentRaid())
        end
        return true
    end
    local ids = {}
    for id in rest:gmatch("|Hitem:(%d+)") do ids[#ids + 1] = tonumber(id) end
    if #ids > 0 then return self:Pick(ids) end
    local s = self.session
    if not s then
        ns:Print("No soft reserve open, the leader starts one with /ghost sr open")
        return false
    end
    if ns.UI and ns.UI.ReserveDialog then
        ns.UI.ReserveDialog("Soft reserve", s.max, self:Mine(), function(list) return self:Pick(list) end,
            SoftRes.CurrentRaid())
    end
    return true
end

function SoftRes:OnInit()
    ns.Comm:Register("SR_STATE", onState)
    ns.Comm:Register("SR_PICK", onPick)
    ns.Comm:Register("SR_END", onEnd)
    -- A player who joins late gets the list from the host's next send, a moment after the group changes.
    local pending = false
    ns:On("GROUP_ROSTER_UPDATE", function()
        local s = SoftRes.session
        if pending or not s or s.host ~= me() or not C_Timer then return end
        pending = true
        C_Timer.After(3, function()
            pending = false
            if SoftRes.session and SoftRes.session.host == me() then
                SoftRes:_check()
                broadcast()
            end
        end)
    end)
    -- The first boss pull locks an open list, and entering the instance reminds the raid who has still to pick.
    ns:On("ENCOUNTER_START", function()
        local s = SoftRes.session
        if s and s.host == me() and not s.locked then SoftRes:Lock(true, "first pull") end
    end)
    local lastInstance
    ns:On("PLAYER_ENTERING_WORLD", function()
        local inside, kind = false, nil
        if IsInInstance then inside, kind = IsInInstance() end
        local s = SoftRes.session
        if inside and (kind == "raid" or kind == "party") and s and s.host == me() and lastInstance ~= s.id then
            lastInstance = s.id
            SoftRes:Remind()
        end
    end)
    ns:On("GROUP_LEFT", function()
        if SoftRes.session then
            SoftRes.session = nil
            ns:Fire("SOFTRES_CHANGED", nil)
        end
    end)
end
