local ADDON, ns = ...
local GetItemInfo = ns.GetItemInfo

local Loot = ns:NewModule("Loot")

Loot.BOSS_WINDOW = 600
Loot.RUN_MARGIN = 3600
Loot.TRADE_WINDOW = 7200
Loot.BACKUP_MIN = 8
Loot.BACKUP_MAX = 25
Loot.BACKUP_MATCH = 180
Loot.MANUAL_WINDOW = 300
Loot.MANUAL_ROLLS = 120
Loot.MANUAL_MAX = 40
Loot.PENDING_KEEP = 6 * 3600
Loot.POST_TAG = "GHOST loot"

local lastBoss, lastBossAt
local manual

local function isSecret(value)
    return issecretvalue and issecretvalue(value) or false
end

function Loot._pattern(format)
    if type(format) ~= "string" then return nil end
    local p = format:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
    p = p:gsub("%%%%s", "(.+)"):gsub("%%%%d", "(%%d+)")
    return "^" .. p .. "$"
end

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
            return ns:GroupKey(a), b
        end
    end
    return nil
end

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

function Loot:IsMasterLooter()
    if not (IsInGroup and IsInGroup()) then return false end
    local method, partyMaster, raidMaster = lootMethod()
    if method ~= "master" and method ~= 2 then return false end
    if raidMaster then return UnitIsUnit and UnitIsUnit("raid" .. raidMaster, "player") or false end
    return partyMaster == 0
end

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

function Loot:Pending()
    if not self.pending then
        ns.char = ns.char or {}
        ns.char.lootPending = ns.char.lootPending or {}
        self.pending = ns.char.lootPending
    end
    return self.pending
end

function Loot:AddPending(id, award)
    local pending = self:Pending()
    local line = pending[id] or {}
    pending[id] = line
    award.at = award.at or ns.Ledger:Now()
    line[#line + 1] = award
    return award
end

local function recorded(loot, id, to, since)
    for _, item in pairs(loot) do
        if item.item == id and item.to == to and (item.at or 0) >= since then return true end
    end
    return false
end

function Loot:PrunePending()
    local pending, now = self:Pending(), ns.Ledger:Now()
    local loot = ns.Ledger:State().loot
    for id, line in pairs(pending) do
        for i = #line, 1, -1 do
            local a = line[i]
            local old = type(a.at) ~= "number" or now - a.at > Loot.PENDING_KEEP
            if old or (a.to and recorded(loot, id, a.to, a.at)) then
                table.remove(line, i)
            end
        end
        if #line == 0 then pending[id] = nil end
    end
end

local function nameOf(key)
    return ns.UI and ns.UI.MemberName and ns.UI.MemberName(key) or (key and key:match("^[^-]+")) or "?"
end

Loot.warned = {}

function Loot:_warn(tag, text)
    if Loot.warned[tag] then return false end
    Loot.warned[tag] = true
    ns:Print(text)
    return true
end

function Loot:Record(key, link)
    local Ledger = ns.Ledger
    local id, quality = Loot._itemOf(link)
    if not id or not key then return false end
    local line = self:Pending()[id]
    local award, awardAt, owedTo
    for i, a in ipairs(line or {}) do
        if a.to == key or a.any then
            award, awardAt = a, i
            break
        end
    end
    if not award and key == ns:PlayerKey() then
        for i, a in ipairs(line or {}) do
            if a.to then
                award, awardAt, owedTo = a, i, a.to
                break
            end
        end
    end
    local held = self:_leftCorpse(id, award ~= nil)
    local low = (quality or 0) < (Ledger:State().lootRule.quality or 4)
    if low and (not held or held.quiet) then return false end
    local ev = self:RunNow()
    if not Ledger:MayRecordLoot(ev and ev.id) then
        if ev then
            self:_warn("record:" .. ev.id, "Loot not recorded: " .. nameOf(ns:PlayerKey())
                .. " may not record loot for this night")
        end
        return false
    end
    local zone = held and held.zone
    if not zone then zone = GetInstanceInfo and GetInstanceInfo() or (GetRealZoneText and GetRealZoneText()) end
    local boss = held and held.boss
    if not boss and lastBoss and lastBossAt and Ledger:Now() - lastBossAt <= Loot.BOSS_WINDOW then boss = lastBoss end
    local evId = held and held.ev or (ev and ev.id)
    if not award then award = self:_manual(id, key) end
    local keep = held and held.skip
    if not award and not keep and key == ns:PlayerKey() and (boss or held) and ns.Roll and ns.Roll:MayRun(key) then
        return self:AddToRoll(link, id, evId, zone, boss)
    end
    local data = { id = Ledger:NewId("l"), item = id, to = owedTo or key, ev = evId, zone = zone, boss = boss,
        how = "looted" }
    if award then
        data.how, data.roll, data.spec, data.n, data.rolls, data.cost = award.how, award.roll, award.spec, award.n,
            award.rolls, award.cost
    end
    if not Ledger:Add("loot.add", data) then return false end
    if awardAt then
        table.remove(line, awardAt)
        if #line == 0 then self:Pending()[id] = nil end
    end
    if award and key == ns:PlayerKey() and ns.Handout and (owedTo or award.any) then
        ns.Handout:Owe(id, owedTo, link, award.how)
    end
    return true
end

function Loot:RecorderKey()
    local group = ns.Roll and ns.Roll:Group() or {}
    local lead
    for key, g in pairs(group) do
        if g.ml then return key, g.online == false end
        if g.lead then lead = key end
    end
    return lead, lead ~= nil and group[lead].online == false
end

function Loot:CheckRecorder()
    local Comm = ns.Comm
    if not (IsInRaid and IsInRaid()) then
        Loot.inGroup, Loot.gone = nil, nil
        return
    end
    local group = ns.Roll and ns.Roll:Group() or {}
    for key in pairs(Loot.inGroup or {}) do
        if not group[key] then Comm.heardInGroup[key] = nil end
    end
    Loot.inGroup = {}
    for key, g in pairs(group) do
        Loot.inGroup[key] = true
        if g.online == false then Comm.heardInGroup[key], Comm.heardInGuild[key] = nil, nil end
    end
    local recorder, offline = self:RecorderKey()
    local me = ns:PlayerKey()
    if not offline or recorder == me then
        Loot.gone = nil
        return
    end
    if Loot.gone == recorder then return end
    Loot.gone = recorder
    local mine = group[me]
    if mine and mine.lead and self:RunNow() then
        local name = nameOf(recorder)
        ns:Print("Loot master " .. name .. " went offline. Backup copies in the raid record loot until "
            .. name .. " returns.")
    end
end

function Loot:_backup(key, link)
    local Ledger = ns.Ledger
    if not (IsInRaid and IsInRaid()) or not C_Timer then return false end
    local id, quality = Loot._itemOf(link)
    if not id or (quality or 0) < (Ledger:State().lootRule.quality or 4) then return false end
    local recorder, offline = self:RecorderKey()
    if not recorder or recorder == ns:PlayerKey() then return false end
    local ev = self:RunNow()
    if not ev or not Ledger:MayRecordLoot(ev.id) then return false end
    local heard = not offline and not ns.Comm.readOnly[recorder]
        and (ns.Comm.heardInGroup[recorder] or ns.Comm.heardInGuild[recorder])
    if heard and Ledger:MayRecordLoot(ev.id, recorder) then return false end
    local zone = GetInstanceInfo and GetInstanceInfo() or (GetRealZoneText and GetRealZoneText())
    local boss = self:LastBoss()
    local seen = Ledger:Now()
    local rolled = self:_manual(id, key)
    C_Timer.After(Loot.BACKUP_MIN + math.random() * (Loot.BACKUP_MAX - Loot.BACKUP_MIN), function()
        for _, item in pairs(Ledger:State().loot) do
            if item.item == id and item.to == key and math.abs((item.at or 0) - seen) <= Loot.BACKUP_MATCH then
                return
            end
        end
        local data = { id = Ledger:NewId("l"), item = id, to = key, ev = ev.id, zone = zone, boss = boss,
            how = "looted" }
        local line = Loot:Pending()[id]
        for i, a in ipairs(line or {}) do
            if a.to == key and a.how == "group" then
                data.how, data.roll, data.spec, data.n, data.rolls = a.how, a.roll, a.spec, a.n, a.rolls
                table.remove(line, i)
                if #line == 0 then Loot:Pending()[id] = nil end
                break
            end
        end
        if data.how == "looted" and rolled then
            data.how, data.roll, data.spec, data.n, data.rolls = rolled.how, rolled.roll, rolled.spec, rolled.n,
                rolled.rolls
        end
        Ledger:Add("loot.add", data)
    end)
    return true
end

function Loot:ToRoll()
    ns.char = ns.char or {}
    ns.char.toRoll = ns.char.toRoll or {}
    local list, now = ns.char.toRoll, ns.Ledger:Now()
    for i = #list, 1, -1 do
        if now - list[i].at > Loot.TRADE_WINDOW then
            local it = table.remove(list, i)
            if not it.corpse then self:_write(it, ns:PlayerKey(), { how = "lm" }) end
        end
    end
    local handed = self:_handed()
    for i = #handed, 1, -1 do
        if now - handed[i].at > Loot.TRADE_WINDOW then table.remove(handed, i) end
    end
    return list
end

function Loot:_handed()
    ns.char.lootHanded = ns.char.lootHanded or {}
    return ns.char.lootHanded
end

function Loot:ReadCorpse()
    if not (GetNumLootItems and GetLootSlotLink) or not self:IsMasterLooter() then return 0 end
    local threshold = GetLootThreshold and tonumber(GetLootThreshold()) or 2
    local list = self:ToRoll()
    local listed = {}
    for _, it in ipairs(list) do
        if it.src then listed[it.src] = (listed[it.src] or 0) + 1 end
    end
    for _, h in ipairs(self:_handed()) do listed[h.src] = (listed[h.src] or 0) + 1 end
    local found, order = {}, {}
    for slot = 1, GetNumLootItems() or 0 do
        local link = GetLootSlotLink(slot)
        local id, quality
        if type(link) == "string" and not isSecret(link) then id, quality = Loot._itemOf(link) end
        if id and (quality or 0) >= threshold then
            local guid = GetLootSourceInfo and GetLootSourceInfo(slot)
            if type(guid) ~= "string" or isSecret(guid) then guid = "?" end
            local src = guid .. ":" .. id
            if not found[src] then
                found[src] = { n = 0, link = link, item = id }
                order[#order + 1] = src
            end
            found[src].n = found[src].n + 1
        end
    end
    local ev, now = self:RunNow(), ns.Ledger:Now()
    local zone = GetInstanceInfo and GetInstanceInfo() or (GetRealZoneText and GetRealZoneText())
    local added = 0
    for _, src in ipairs(order) do
        local f = found[src]
        for _ = 1, f.n - (listed[src] or 0) do
            list[#list + 1] = { link = f.link, item = f.item, ev = ev and ev.id, zone = zone, boss = self:LastBoss(),
                at = now, corpse = true, src = src }
            added = added + 1
        end
    end
    if added > 0 then ns:Fire("LOOT_UPDATED") end
    return added
end

function Loot:_leftCorpse(id, awarded)
    local list, handed = self:ToRoll(), self:_handed()
    if awarded then
        for i, h in ipairs(handed) do
            if h.item == id then
                table.remove(handed, i)
                return h
            end
        end
    end
    for i, it in ipairs(list) do
        if it.item == id and it.corpse then
            table.remove(list, i)
            ns:Fire("LOOT_UPDATED")
            return it
        end
    end
    for i, h in ipairs(handed) do
        if h.item == id then
            table.remove(handed, i)
            return h
        end
    end
    return nil
end

function Loot:DropCorpses()
    local list, gone = self:ToRoll(), false
    for i = #list, 1, -1 do
        if list[i].corpse then
            table.remove(list, i)
            gone = true
        end
    end
    local handed = self:_handed()
    for i = #handed, 1, -1 do handed[i] = nil end
    if gone then ns:Fire("LOOT_UPDATED") end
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

function Loot:Settle(index, to, award)
    local list = self:ToRoll()
    local it = list[index]
    if not it then return false end
    if it.corpse then
        award = award or {}
        self:AddPending(it.item, { to = to, any = to == nil, how = award.how or "lm", roll = award.roll,
            spec = award.spec, n = award.n, rolls = award.rolls, cost = award.cost })
        local handed = self:_handed()
        handed[#handed + 1] = { item = it.item, src = it.src, ev = it.ev, zone = it.zone, boss = it.boss,
            at = ns.Ledger:Now() }
        table.remove(list, index)
        if ns.Handout then ns.Handout:Award(it.item, to, award.how or "lm", it.src, it.link) end
        ns:Fire("LOOT_UPDATED")
        return true
    end
    award = award or {}
    if not self:_write(it, to or ns:PlayerKey(), award) then
        ns:Print("Not recorded, " .. (it.link or ("item " .. it.item)))
        return false
    end
    table.remove(list, index)
    if ns.Handout then ns.Handout:Owe(it.item, to, it.link, award.how) end
    ns:Fire("LOOT_UPDATED")
    return true
end

function Loot:Quiet(index)
    local list = self:ToRoll()
    local it = list[index]
    if not it or not it.corpse then return false end
    table.remove(list, index)
    local handed = self:_handed()
    handed[#handed + 1] = { item = it.item, src = it.src, ev = it.ev, zone = it.zone, boss = it.boss,
        at = ns.Ledger:Now(), quiet = true }
    ns:Fire("LOOT_UPDATED")
    return true
end

Loot.ROUTE_SAY = { de = "disenchanted", bank = "to the guild bank" }

function Loot:Route(index, how, to)
    local it = self:ToRoll()[index]
    if not it then return false end
    local award = { how = how, n = 0 }
    if not self:Settle(index, to, award) then return false end
    local link = it.link or ("item " .. it.item)
    local text = Loot.ROUTE_SAY[how]
    if to then text = "given to " .. nameOf(to) end
    if text and ns.Roll and ns.Roll.Say then ns.Roll:Say(link .. ", " .. text) end
    return true
end

function Loot:Dismiss(index)
    local list = self:ToRoll()
    local it = list[index]
    if not it then return false end
    table.remove(list, index)
    if it.corpse then
        local handed = self:_handed()
        handed[#handed + 1] = { item = it.item, src = it.src, ev = it.ev, zone = it.zone, boss = it.boss,
            at = ns.Ledger:Now(), skip = true }
    else
        self:_write(it, ns:PlayerKey(), { how = "lm" })
    end
    ns:Fire("LOOT_UPDATED")
    return true
end

function Loot:IndexOf(item)
    for i, it in ipairs(self:ToRoll()) do
        if it.item == item then return i end
    end
    return nil
end

local rollPatterns
local groupRolls = {}

local function whoKey(name)
    local own = type(LOOT_ROLL_YOU_WON) == "string" and LOOT_ROLL_YOU_WON:match("^%S+")
    if name == own then return ns:PlayerKey() end
    return ns:GroupKey(name)
end

function Loot._groupLine(text)
    if type(text) ~= "string" or isSecret(text) then return nil end
    if not rollPatterns then
        rollPatterns = {}
        for _, x in ipairs({
            { LOOT_ROLL_ROLLED_NEED_ROLE_BONUS, "need" }, { LOOT_ROLL_ROLLED_NEED, "need" },
            { LOOT_ROLL_ROLLED_GREED, "greed" }, { LOOT_ROLL_WON, "won" }, { LOOT_ROLL_YOU_WON, "youwon" },
        }) do
            local p = type(x[1]) == "string" and not x[1]:find("$", 1, true) and Loot._pattern(x[1])
            if p then rollPatterns[#rollPatterns + 1] = { p, x[2] } end
        end
    end
    for _, x in ipairs(rollPatterns) do
        local a, b, c = text:match(x[1])
        if a then
            if x[2] == "won" then return "won", whoKey(a), b end
            if x[2] == "youwon" then return "won", ns:PlayerKey(), a end
            return x[2], whoKey(c), b, tonumber(a)
        end
    end
    return nil
end

function Loot:GroupRoll(text)
    local kind, key, link, roll = Loot._groupLine(text)
    if not kind or not key then return false end
    local id = Loot._itemOf(link)
    if not id then return false end
    local now = ns.Ledger:Now()
    local held = groupRolls[id]
    if not held or now - held.at > Loot.BOSS_WINDOW then
        held = { at = now, rolls = {} }
        groupRolls[id] = held
    end
    if kind ~= "won" then
        held.rolls[#held.rolls + 1] = { key = key, spec = kind == "need" and "ms" or "os", roll = roll }
        return true
    end
    groupRolls[id] = nil
    local mine
    local parts = {}
    for _, r in ipairs(held.rolls) do
        if r.key == key and not mine then mine = r end
        if #parts < 25 then parts[#parts + 1] = r.key .. "," .. r.spec .. "," .. r.roll .. ",0" end
    end
    local award = { to = key, how = "group", roll = mine and mine.roll, spec = mine and mine.spec,
        n = #held.rolls > 0 and math.min(#held.rolls, 80) or nil,
        rolls = #parts > 0 and table.concat(parts, ";") or nil }
    if not (ns.LootWon and ns.LootWon:Offer(id, link, award)) then self:AddPending(id, award) end
    return true
end

local function onLoot(_, text, _, _, _, name2)
    if Loot:GroupRoll(text) then return end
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

local function announcer(key, event)
    if event == "CHAT_MSG_RAID_WARNING" then return true end
    if key == ns:PlayerKey() and Loot:IsMasterLooter() then return true end
    local g = ns.Roll and ns.Roll:Group()[key]
    return g ~= nil and (g.ml or g.lead)
end

local function rollOpen()
    local s = ns.Roll and ns.Roll.session
    return s ~= nil and not s.award and not s.test
end

function Loot:Announced(text, sender, event)
    if type(text) ~= "string" or isSecret(text) or type(sender) ~= "string" or isSecret(sender) then return false end
    if rollOpen() or text:sub(1, #Loot.POST_TAG) == Loot.POST_TAG then return false end
    local id = Loot._itemOf(text)
    local key = id and ns:NameKey(sender)
    if not key or not announcer(key, event) then return false end
    manual = { item = id, at = ns.Ledger:Now(), rolls = {}, n = 0 }
    return true
end

function Loot:ManualRoll(text)
    if not manual or rollOpen() or not ns.Roll then return false end
    if ns.Ledger:Now() - manual.at > Loot.MANUAL_ROLLS or manual.n >= Loot.MANUAL_MAX then return false end
    local name, roll, low, high = ns.Roll._parseRoll(text)
    if not name or low ~= 1 then return false end
    local key = ns:GroupKey(name)
    if not key or manual.rolls[key] or not ns.Roll:Group()[key] then return false end
    manual.rolls[key] = { roll = roll, spec = ns.Roll._specOf(low, high) or (high >= 100 and "ms" or "os") }
    manual.n = manual.n + 1
    return true
end

function Loot:_manual(id, key)
    local m = manual
    if not m or m.item ~= id or m.n == 0 or ns.Ledger:Now() - m.at > Loot.MANUAL_WINDOW then return nil end
    local ranked = ns.Roll._rank(m.rolls, false)
    local mine
    for _, r in ipairs(ranked) do
        if r.key == key then mine = r end
    end
    if key == ns:PlayerKey() and not mine then return nil end
    manual = nil
    return { how = mine and "won" or "lm", roll = mine and mine.roll, spec = mine and mine.spec, n = #ranked,
        rolls = ns.Roll._rollsText(ranked) }
end

function Loot:LastBoss()
    if lastBoss and lastBossAt and ns.Ledger:Now() - lastBossAt <= Loot.BOSS_WINDOW then return lastBoss end
    return nil
end

local function pugAward(item)
    if item.how == "de" or item.how == "bank" or type(item.to) ~= "string" then return false end
    local L = ns.Ledger
    if L.IsPug and L:IsPug(item.to) then return true end
    local Roster = ns.Roster
    if Roster == nil or #Roster:GetMembers() == 0 or L.InGuild(item.to) then return false end
    return not (Roster.WasMember and Roster:WasMember(item.to, item.at))
end

Loot.IsPugAward = pugAward

local dropsOf, dropsGen, drops

function Loot:Drops()
    local st = ns.Ledger:State()
    if drops and dropsOf == st and dropsGen == st.gen then return drops end
    local list = {}
    for _, item in pairs(st.loot) do
        if type(item.item) == "number" then list[#list + 1] = item end
    end
    table.sort(list, function(x, y)
        if x.at ~= y.at then return (x.at or 0) < (y.at or 0) end
        return tostring(x.id) < tostring(y.id)
    end)
    local total, nth = {}, {}
    for _, item in ipairs(list) do
        local n = (total[item.item] or 0) + 1
        total[item.item] = n
        nth[item.id] = n
    end
    drops, dropsOf, dropsGen = { total = total, nth = nth }, st, st.gen
    return drops
end

function Loot:DropCount(itemId)
    return self:Drops().total[itemId] or 0
end

function Loot:DropNumber(lootId)
    return self:Drops().nth[lootId]
end

local TIP_ITEMS = 5
Loot.RECENT_QUALITY = 4

local function plural(n, one, many) return n .. " " .. (n == 1 and one or many) end

function Loot:Recent(since)
    local out = {}
    local pugRuns, pugOrder = {}, {}
    for _, item in ipairs(ns.Ledger:Loot()) do
        if item.at < since then break end
        local name, _, quality = ns.GetItemInfo(item.item)
        if (quality or 0) >= Loot.RECENT_QUALITY then
            local UI = ns.UI
            local who = UI and UI.ColoredName and UI.ColoredName(item.to) or item.to
            local q = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
            local itemText = "[" .. (name or ("Item " .. item.item)) .. "]"
            if q and q.hex then itemText = q.hex .. itemText .. "|r" end
            local dim = UI and UI.Hex and UI.Hex("dim") or ""
            local close = dim ~= "" and "|r" or ""
            local verb = item.how == "de" and " disenchanted by " or " awarded to "
            local roll = (item.how == "won" or item.how == "roll" or item.how == "group") and item.roll
            local team = item.team and ns.Ledger:State().teams[item.team]
            local id = item.id
            if pugAward(item) then
                local runKey = item.ev or ((item.team or "") .. ":" .. math.floor(item.at / ns.Ledger.DAY))
                local run = pugRuns[runKey]
                if not run then
                    run = { at = item.at, team = team and team.name, items = 0, pugs = {}, pugCount = 0,
                        night = (item.ev and ns.Ledger:EventAt(item.ev)) or item.at,
                        tip = { "Loot awarded to pugs" } }
                    pugRuns[runKey] = run
                    pugOrder[#pugOrder + 1] = run
                end
                run.items = run.items + 1
                if not run.pugs[item.to] then
                    run.pugs[item.to] = true
                    run.pugCount = run.pugCount + 1
                end
                if run.items <= TIP_ITEMS then
                    run.tip[#run.tip + 1] = itemText .. " " .. who
                elseif run.items == TIP_ITEMS + 1 then
                    run.tip[#run.tip + 1] = "& more..."
                end
            else
                local linked = UI and UI.ItemLink and UI.ItemLink(item.item, itemText) or itemText
                if UI and UI.NameLink then who = UI.NameLink(item.to, who) end
                out[#out + 1] = { at = item.at, team = team and team.name, key = item.to,
                    click = UI and UI.OpenLoot and function() UI:OpenLoot(id) end or nil,
                    what = linked .. dim .. verb .. close .. who ..
                        (roll and (dim .. " (roll " .. roll .. ")" .. close) or "") }
            end
        end
    end
    local UI = ns.UI
    for _, run in ipairs(pugOrder) do
        local night = run.night
        out[#out + 1] = { at = run.at, team = run.team, tip = run.tip,
            click = UI and UI.OpenPugLoot and function() UI:OpenPugLoot(night) end or nil,
            what = plural(run.items, "piece", "pieces") .. (run.items == 1 and " dropped and was" or
                " dropped and were") .. " awarded to " .. plural(run.pugCount, "pug", "pugs") }
    end
    table.sort(out, function(x, y) return x.at > y.at end)
    return out
end

function Loot:OnLogin()
    Loot:PrunePending()
    if C_Timer then C_Timer.After(90, function() Loot:PrunePending() end) end
end

function Loot:OnInit()
    Loot.pending = nil
    Loot:Pending()
    ns:On("CHAT_MSG_LOOT", onLoot)
    ns:On("GROUP_ROSTER_UPDATE", function() Loot:CheckRecorder() end)
    ns:On("UNIT_CONNECTION", function() Loot:CheckRecorder() end)
    ns:On("GROUP_LEFT", function() Loot:CheckRecorder() end)
    ns:On("LOOT_OPENED", function() Loot:ReadCorpse() end)
    ns:On("PARTY_LOOT_METHOD_CHANGED", function()
        if not Loot:IsMasterLooter() then Loot:DropCorpses() end
    end)
    for _, event in ipairs({ "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_RAID_WARNING", "CHAT_MSG_PARTY",
        "CHAT_MSG_PARTY_LEADER" }) do
        ns:On(event, function(_, text, sender) Loot:Announced(text, sender, event) end)
    end
    ns:On("CHAT_MSG_SYSTEM", function(_, text) Loot:ManualRoll(text) end)
    ns:On("ENCOUNTER_END", function(_, _, name, _, _, success)
        if success == 1 and type(name) == "string" and not isSecret(name) then
            lastBoss, lastBossAt = name, ns.Ledger:Now()
            for _, a in ipairs(ns.Raid and ns.Raid:Active() or {}) do
                ns.Ledger:Add("run.kill", { ev = a.ev.id, boss = name:sub(1, 40) })
            end
        end
    end)
end
