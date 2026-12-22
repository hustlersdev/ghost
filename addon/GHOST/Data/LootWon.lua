local ADDON, ns = ...

local LootWon = ns:NewModule("LootWon")

LootWon.SAME = 60
LootWon.MAX_ROLLS = 25
LootWon.NEED_MAIN, LootWon.LAST_PICK = 0, 3

local offers = {}

local function plain(value, kind)
    if issecretvalue and issecretvalue(value) then return nil end
    return type(value) == kind and value or nil
end

local function corpses(item)
    local n, first = 0, nil
    for i, it in ipairs(ns.Loot:ToRoll()) do
        if it.item == item and it.corpse then
            n = n + 1
            first = first or i
        end
    end
    return n, first
end

local function pendingAt(o)
    for i, a in ipairs(ns.Loot:Pending()[o.item] or {}) do
        if a == o.award then return i end
    end
    return nil
end

function LootWon:Waiting()
    local out, room = {}, {}
    for i = #offers, 1, -1 do
        local o = offers[i]
        room[o.item] = room[o.item] or corpses(o.item)
        if not o.done and (room[o.item] < 1 or not pendingAt(o)) then o.done = true end
        if not o.done then
            room[o.item] = room[o.item] - 1
            table.insert(out, 1, o)
        elseif ns.Ledger:Now() - o.award.at > LootWon.SAME then
            table.remove(offers, i)
        end
    end
    return out
end

function LootWon:Offer(item, link, award, drop)
    local source = drop or "chat"
    for _, o in ipairs(offers) do
        if drop and o.drop == drop then return o end
        local other = drop and o.drop == nil or not drop and not o.chat
        if other and o.item == item and o.to == award.to and ns.Ledger:Now() - o.award.at <= LootWon.SAME then
            if drop then o.drop = drop else o.chat = true end
            if not o.done and award.rolls then
                o.award.roll, o.award.spec, o.award.n, o.award.rolls = award.roll, award.spec, award.n, award.rolls
            end
            return o
        end
    end
    if not ns.Loot:IsMasterLooter() or corpses(item) == 0 or not ns.Roll:Group()[award.to] then return nil end
    local o = { item = item, link = link, to = award.to, drop = drop, chat = source == "chat",
        award = ns.Loot:AddPending(item, award) }
    offers[#offers + 1] = o
    ns:Fire("LOOT_WON", o)
    ns:Fire("LOOT_UPDATED")
    return o
end

function LootWon:Accept(o)
    local open = false
    for _, x in ipairs(self:Waiting()) do open = open or x == o end
    if not open then return false end
    local _, index = corpses(o.item)
    local line = ns.Loot:Pending()[o.item]
    table.remove(line, pendingAt(o))
    if #line == 0 then ns.Loot:Pending()[o.item] = nil end
    o.done = true
    local a = o.award
    if not ns.Loot:Settle(index, o.to, { how = a.how, roll = a.roll, spec = a.spec, n = a.n, rolls = a.rolls }) then
        return false
    end
    local name = ns.UI and ns.UI.MemberName and ns.UI.MemberName(o.to) or o.to
    ns.Roll:Say(ns.Roll._wonText(o.link, name, a))
    return true
end

local function keyOf(info)
    if plain(info.isSelf, "boolean") then return ns:PlayerKey() end
    local guid = plain(info.playerGUID, "string")
    if guid and UnitGUID then
        local raid = IsInRaid and IsInRaid()
        for i = 1, raid and 40 or 4 do
            local unit = (raid and "raid" or "party") .. i
            if plain(UnitGUID(unit), "string") == guid then return ns:UnitKey(unit) end
        end
    end
    local name = plain(info.playerName, "string")
    return name and ns:GroupKey(name) or nil
end

local function rollOf(info)
    local roll, state = plain(info.roll, "number"), plain(info.state, "number")
    if not roll or not state or state > LootWon.LAST_PICK then return nil end
    return roll, state == LootWon.NEED_MAIN and "ms" or "os"
end

function LootWon:_drop(encounter, drop)
    local winner, link = plain(drop.winner, "table"), plain(drop.itemHyperlink, "string")
    local item = link and ns.Loot._itemOf(link)
    local to = winner and item and keyOf(winner)
    if not to then return nil end
    local parts, n = {}, 0
    for _, info in ipairs(plain(drop.rollInfos, "table") or {}) do
        local roll, spec = rollOf(info)
        local key = roll and keyOf(info)
        if key then
            n = n + 1
            if #parts < LootWon.MAX_ROLLS then parts[#parts + 1] = key .. "," .. spec .. "," .. roll .. ",0" end
        end
    end
    local roll, spec = rollOf(winner)
    local id = table.concat({ encounter, plain(drop.lootListKey, "number") or 0, item,
        plain(drop.startTime, "number") or 0 }, ":")
    return self:Offer(item, link, { to = to, how = "group", roll = roll, spec = spec, n = n > 0 and n or nil,
        rolls = n > 0 and table.concat(parts, ";") or nil }, id)
end

function LootWon:OnDrop(encounter, listKey)
    encounter, listKey = plain(encounter, "number"), plain(listKey, "number")
    if not encounter or not listKey or not ns.Loot:IsMasterLooter() then return end
    if not (C_LootHistory and C_LootHistory.GetSortedDropsForEncounter) then return end
    for _, drop in ipairs(C_LootHistory.GetSortedDropsForEncounter(encounter) or {}) do
        if plain(drop.lootListKey, "number") == listKey then self:_drop(encounter, drop) end
    end
end

function LootWon:OnInit()
    ns:On("LOOT_HISTORY_UPDATE_DROP", function(_, encounter, listKey) LootWon:OnDrop(encounter, listKey) end)
end
