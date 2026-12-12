-- Loot records the items handed out in raids into the ledger. One copy in each raid records, so nothing is
-- written twice: the master looter's under master loot, and the raid leader's otherwise. An item counts when its
-- quality is at or above the guild's threshold, and it is tied to the night being run at the time, with the last
-- boss killed within a few minutes and the instance it dropped in.

local ADDON, ns = ...
local GetItemInfo = ns.GetItemInfo

local Loot = ns:NewModule("Loot")

Loot.BOSS_WINDOW = 600
Loot.RUN_MARGIN = 3600
Loot.TRADE_WINDOW = 7200
-- A copy that may record, in a raid whose recorder shows no sign of GHOST, writes an item itself after a wait of
-- between these many seconds, unless another copy has by then.
Loot.BACKUP_MIN = 8
Loot.BACKUP_MAX = 25
Loot.BACKUP_MATCH = 180

local lastBoss, lastBossAt

local function isSecret(value)
    return issecretvalue and issecretvalue(value) or false
end

-- Pattern turns one of the game's loot message formats into a Lua pattern that captures its %s parts.
function Loot._pattern(format)
    if type(format) ~= "string" then return nil end
    local p = format:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
    p = p:gsub("%%%%s", "(.+)"):gsub("%%%%d", "(%%d+)")
    return "^" .. p .. "$"
end

-- ItemOf reads the item id and quality from a chat link. The quality comes from the game when it knows the item,
-- and from the link's colour otherwise.
local QUALITY_COLOR = { ["9d9d9d"] = 0, ffffff = 1, ["1eff00"] = 2, ["0070dd"] = 3, a335ee = 4, ff8000 = 5,
    e6cc80 = 6 }

function Loot._itemOf(link)
    if type(link) ~= "string" then return nil end
    local id = tonumber(link:match("item:(%d+)"))
    if not id then return nil end
    local quality
    if GetItemInfo then quality = select(3, GetItemInfo(link)) end
    if type(quality) ~= "number" then
        local hex = link:match("|c%x%x(%x%x%x%x%x%x)")
        quality = hex and QUALITY_COLOR[hex:lower()]
    end
    return id, quality
end

-- Parse reads a loot line and returns who received the item and the link, or nil for anything else. The player's
-- own loot reads "You receive loot", and it is given the player's own name.
local patterns
function Loot._parse(text)
    if type(text) ~= "string" or isSecret(text) then return nil end
    if not patterns then
        patterns = {}
        for _, pair in ipairs({
            { LOOT_ITEM_SELF_MULTIPLE, true }, { LOOT_ITEM_SELF, true },
            { LOOT_ITEM_MULTIPLE, false }, { LOOT_ITEM, false },
        }) do
            local p = Loot._pattern(pair[1])
            if p then patterns[#patterns + 1] = { p, pair[2] } end
        end
    end
    for _, pair in ipairs(patterns) do
        local a, b = text:match(pair[1])
        if a then
            if pair[2] then return ns:PlayerKey(), a end
            return ns:NameKey(a), b
        end
    end
    return nil
end

-- Recorder says whether this copy records the raid's loot.
local function lootMethod()
    if C_PartyInfo and C_PartyInfo.GetLootMethod then return C_PartyInfo.GetLootMethod() end
    if GetLootMethod then return GetLootMethod() end
    return nil
end

function Loot:IsRecorder()
    if not (IsInRaid and IsInRaid()) then return false end
    local method, partyMaster, raidMaster = lootMethod()
    if (method == "master" or method == 2) and raidMaster then
        return UnitIsUnit and UnitIsUnit("raid" .. raidMaster, "player") or false
    end
    if (method == "master" or method == 2) and partyMaster == 0 then return true end
    return UnitIsGroupLeader and UnitIsGroupLeader("player") or false
end

-- RunNow finds the night going on now: one started in the ledger whose time covers the present, or failing that
-- one on the calendar that does.
function Loot:RunNow()
    local Ledger = ns.Ledger
    local now = Ledger:Now()
    local best
    for evId, run in pairs(Ledger:State().runs) do
        local evs = run.start > now - Ledger.DAY - Loot.RUN_MARGIN and
            Ledger:Events(math.floor(run.start / Ledger.DAY), 1) or {}
        for _, ev in ipairs(evs) do
            local ends = ev.at + (ev.len or 180) * 60
            if ev.id == evId and now >= ev.at - Loot.RUN_MARGIN and now < ends + Loot.RUN_MARGIN then
                best = ev
            end
        end
    end
    return best
end

function Loot:Record(key, link)
    local Ledger = ns.Ledger
    local id, quality = Loot._itemOf(link)
    if not id or not key then return false end
    if (quality or 0) < (Ledger:State().lootRule.quality or 4) then return false end
    local ev = self:RunNow()
    if not Ledger:MayRecordLoot(ev and ev.id) then return false end
    local zone = GetInstanceInfo and GetInstanceInfo() or (GetRealZoneText and GetRealZoneText())
    local boss
    if lastBoss and lastBossAt and Ledger:Now() - lastBossAt <= Loot.BOSS_WINDOW then boss = lastBoss end
    local line = self.pending and self.pending[id]
    local award, awardAt
    for i, a in ipairs(line or {}) do
        if a.to == key or a.any then
            award, awardAt = a, i
            break
        end
    end
    -- A boss item the loot master gives to themself with no award waiting goes on the list of loot to roll, and
    -- is recorded once it is rolled off, disenchanted or banked.
    if not award and key == ns:PlayerKey() and boss and ns.Roll and ns.Roll:MayRun(key) then
        return self:AddToRoll(link, id, ev and ev.id, zone, boss)
    end
    local data = { id = Ledger:NewId("l"), item = id, to = key, ev = ev and ev.id, zone = zone, boss = boss,
        how = "looted" }
    -- An item awarded through GHOST's roll a moment ago records its roll with it.
    if award then
        data.how, data.roll, data.spec, data.n, data.rolls, data.cost = award.how, award.roll, award.spec, award.n,
            award.rolls, award.cost
        table.remove(line, awardAt)
        if #line == 0 then self.pending[id] = nil end
    end
    return Ledger:Add("loot.add", data)
end

-- RecorderKey names the player whose copy records this raid's loot: the master looter, or else the leader.
function Loot:RecorderKey()
    local group = ns.Roll and ns.Roll:Group() or {}
    local lead
    for key, g in pairs(group) do
        if g.ml then return key end
        if g.lead then lead = key end
    end
    return lead
end

-- Backup is for a raid whose recorder does not run GHOST, where the night's loot would otherwise never be written.
-- A copy that may record loot for the night waits a random while and writes the item unless it is there by then,
-- so of several such copies one writes it. The recorder counts as running GHOST once anything was heard from it.
function Loot:_backup(key, link)
    local Ledger = ns.Ledger
    if not (IsInRaid and IsInRaid()) or not C_Timer then return false end
    local id, quality = Loot._itemOf(link)
    if not id or (quality or 0) < (Ledger:State().lootRule.quality or 4) then return false end
    local recorder = self:RecorderKey()
    if not recorder or recorder == ns:PlayerKey() or ns.Comm.versions[recorder] or ns.Comm.heardInGroup[recorder] then
        return false
    end
    local ev = self:RunNow()
    if not ev or not Ledger:MayRecordLoot(ev.id) then return false end
    local zone = GetInstanceInfo and GetInstanceInfo() or (GetRealZoneText and GetRealZoneText())
    local boss = self:LastBoss()
    local seen = Ledger:Now()
    C_Timer.After(Loot.BACKUP_MIN + math.random() * (Loot.BACKUP_MAX - Loot.BACKUP_MIN), function()
        for _, item in pairs(Ledger:State().loot) do
            if item.item == id and item.to == key and math.abs((item.at or 0) - seen) <= Loot.BACKUP_MATCH then
                return
            end
        end
        Ledger:Add("loot.add", { id = Ledger:NewId("l"), item = id, to = key, ev = ev.id, zone = zone, boss = boss,
            how = "looted" })
    end)
    return true
end

------------------------------------------------------------------------------------------------------------
-- Loot to roll
------------------------------------------------------------------------------------------------------------

-- ToRoll lists the loot master's boss items not yet handed out, kept per character so a reload keeps them. An
-- item stays until it is settled or its trade window closes, and then it is recorded as the loot master's own.
function Loot:ToRoll()
    ns.char = ns.char or {}
    ns.char.toRoll = ns.char.toRoll or {}
    local list, now = ns.char.toRoll, ns.Ledger:Now()
    for i = #list, 1, -1 do
        if now - list[i].at > Loot.TRADE_WINDOW then
            local it = table.remove(list, i)
            self:_write(it, ns:PlayerKey(), { how = "lm" })
        end
    end
    return list
end

function Loot:AddToRoll(link, id, ev, zone, boss)
    local list = self:ToRoll()
    list[#list + 1] = { link = link, item = id, ev = ev, zone = zone, boss = boss, at = ns.Ledger:Now() }
    ns:Fire("LOOT_UPDATED")
    return true
end

function Loot:_write(it, to, award)
    local Ledger = ns.Ledger
    return Ledger:Add("loot.add", { id = Ledger:NewId("l"), item = it.item, to = to, ev = it.ev, zone = it.zone,
        boss = it.boss, how = award.how or "won", roll = award.roll, spec = award.spec, n = award.n,
        rolls = award.rolls, cost = award.cost })
end

-- Settle hands out the item at a place in the list: to a player with the roll that won it, or to the loot master
-- for "de" or "bank".
function Loot:Settle(index, to, award)
    local list = self:ToRoll()
    local it = list[index]
    if not it then return false end
    -- The item leaves the list only once the ledger took it, so a refused write never loses it.
    if not self:_write(it, to or ns:PlayerKey(), award or {}) then
        ns:Print("Not recorded, " .. (it.link or ("item " .. it.item)))
        return false
    end
    table.remove(list, index)
    ns:Fire("LOOT_UPDATED")
    return true
end

-- IndexOf finds an item on the list by its id.
function Loot:IndexOf(item)
    for i, it in ipairs(self:ToRoll()) do
        if it.item == item then return i end
    end
    return nil
end

local function onLoot(_, text, _, _, _, name2)
    local key, link = Loot._parse(text)
    if not key and type(name2) == "string" and name2 ~= "" and not isSecret(name2) then
        key = ns:NameKey(name2)
    end
    if not (key and link) then return end
    if Loot:IsRecorder() then
        Loot:Record(key, link)
    else
        Loot:_backup(key, link)
    end
end

-- LastBoss names the boss killed in the last few minutes, for a roll started now.
function Loot:LastBoss()
    if lastBoss and lastBossAt and ns.Ledger:Now() - lastBossAt <= Loot.BOSS_WINDOW then return lastBoss end
    return nil
end

-- Recent gives the items handed out since a time, for the Overview's activity list.
function Loot:Recent(since)
    local out = {}
    for _, item in ipairs(ns.Ledger:Loot()) do
        if item.at < since then break end
        -- As the design reads it: the item in its quality colour, who took it in their class colour, and how.
        local name, _, quality = ns.GetItemInfo(item.item)
        local UI = ns.UI
        local who = UI and UI.ColoredName and UI.ColoredName(item.to) or item.to
        local q = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
        local itemText = name or ("Item " .. item.item)
        if q and q.hex then itemText = q.hex .. itemText .. "|r" end
        local how = (item.how == "won" or item.how == "roll") and item.roll and ("won with " .. item.roll)
            or (item.how == "de" and "disenchanted") or nil
        local team = item.team and ns.Ledger:State().teams[item.team]
        out[#out + 1] = { at = item.at, team = team and team.name,
            what = itemText .. ", " .. who .. (how and (", " .. how) or "") }
    end
    return out
end

function Loot:OnInit()
    ns:On("CHAT_MSG_LOOT", onLoot)
    ns:On("ENCOUNTER_END", function(_, _, name, _, _, success)
        if success == 1 and type(name) == "string" and not isSecret(name) then
            lastBoss, lastBossAt = name, ns.Ledger:Now()
            -- A kill on a night this copy runs is written down, which is what DKP pays out for.
            for _, a in ipairs(ns.Raid and ns.Raid:Active() or {}) do
                ns.Ledger:Add("run.kill", { ev = a.ev.id, boss = name:sub(1, 40) })
            end
        end
    end)
end
