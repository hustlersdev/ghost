local ADDON, ns = ...
local GetItemInfo = ns.GetItemInfo

local Loot = ns:NewModule("Loot")

Loot.BOSS_WINDOW = 600
Loot.RUN_MARGIN = 3600
Loot.TRADE_WINDOW = 7200
Loot.BACKUP_MIN = 8
Loot.BACKUP_MAX = 25
Loot.BACKUP_MATCH = 180

local lastBoss, lastBossAt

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
            return ns:NameKey(a), b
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
    if not award and key == ns:PlayerKey() and boss and ns.Roll and ns.Roll:MayRun(key) then
        return self:AddToRoll(link, id, ev and ev.id, zone, boss)
    end
    local data = { id = Ledger:NewId("l"), item = id, to = key, ev = ev and ev.id, zone = zone, boss = boss,
        how = "looted" }
    if award then
        data.how, data.roll, data.spec, data.n, data.rolls, data.cost = award.how, award.roll, award.spec, award.n,
            award.rolls, award.cost
        table.remove(line, awardAt)
        if #line == 0 then self.pending[id] = nil end
    end
    return Ledger:Add("loot.add", data)
end

function Loot:RecorderKey()
    local group = ns.Roll and ns.Roll:Group() or {}
    local lead
    for key, g in pairs(group) do
        if g.ml then return key end
        if g.lead then lead = key end
    end
    return lead
end

function Loot:_backup(key, link)
    local Ledger = ns.Ledger
    if not (IsInRaid and IsInRaid()) or not C_Timer then return false end
    local id, quality = Loot._itemOf(link)
    if not id or (quality or 0) < (Ledger:State().lootRule.quality or 4) then return false end
    local recorder = self:RecorderKey()
    if not recorder or recorder == ns:PlayerKey() then return false end
    local ev = self:RunNow()
    if not ev or not Ledger:MayRecordLoot(ev.id) then return false end
    local heard = ns.Comm.heardInGroup[recorder] or ns.Comm.heardInGuild[recorder]
    if heard and Ledger:MayRecordLoot(ev.id, recorder) then return false end
    local zone = GetInstanceInfo and GetInstanceInfo() or (GetRealZoneText and GetRealZoneText())
    local boss = self:LastBoss()
    local seen = Ledger:Now()
    C_Timer.After(Loot.BACKUP_MIN + math.random() * (Loot.BACKUP_MAX - Loot.BACKUP_MIN), function()
        for _, item in pairs(Ledger:State().loot) do
            if item.item == id and item.to == key and math.abs((item.at or 0) - seen) <= Loot.BACKUP_MATCH then
                return
            end
        end
        local data = { id = Ledger:NewId("l"), item = id, to = key, ev = ev.id, zone = zone, boss = boss,
            how = "looted" }
        local line = Loot.pending and Loot.pending[id]
        for i, a in ipairs(line or {}) do
            if a.to == key and a.how == "group" then
                data.how, data.roll, data.spec, data.n, data.rolls = a.how, a.roll, a.spec, a.n, a.rolls
                table.remove(line, i)
                break
            end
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

function Loot:Settle(index, to, award)
    local list = self:ToRoll()
    local it = list[index]
    if not it then return false end
    if not self:_write(it, to or ns:PlayerKey(), award or {}) then
        ns:Print("Not recorded, " .. (it.link or ("item " .. it.item)))
        return false
    end
    table.remove(list, index)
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
    return ns:NameKey(name)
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
    self.pending = self.pending or {}
    local line = self.pending[id] or {}
    self.pending[id] = line
    line[#line + 1] = { to = key, how = "group", roll = mine and mine.roll, spec = mine and mine.spec,
        n = #held.rolls > 0 and math.min(#held.rolls, 80) or nil,
        rolls = #parts > 0 and table.concat(parts, ";") or nil }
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

function Loot:LastBoss()
    if lastBoss and lastBossAt and ns.Ledger:Now() - lastBossAt <= Loot.BOSS_WINDOW then return lastBoss end
    return nil
end

local function pugAward(item)
    if item.how == "de" or item.how == "bank" or type(item.to) ~= "string" then return false end
    local L = ns.Ledger
    if L.IsPug and L:IsPug(item.to) then return true end
    local Roster = ns.Roster
    return Roster ~= nil and #Roster:GetMembers() > 0 and not L.InGuild(item.to)
end

Loot.IsPugAward = pugAward

local dropsOf, drops

function Loot:Drops()
    local st = ns.Ledger:State()
    if drops and dropsOf == st then return drops end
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
    drops, dropsOf = { total = total, nth = nth }, st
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

function Loot:OnInit()
    ns:On("CHAT_MSG_LOOT", onLoot)
    ns:On("ENCOUNTER_END", function(_, _, name, _, _, success)
        if success == 1 and type(name) == "string" and not isSecret(name) then
            lastBoss, lastBossAt = name, ns.Ledger:Now()
            for _, a in ipairs(ns.Raid and ns.Raid:Active() or {}) do
                ns.Ledger:Add("run.kill", { ev = a.ev.id, boss = name:sub(1, 40) })
            end
        end
    end)
end
