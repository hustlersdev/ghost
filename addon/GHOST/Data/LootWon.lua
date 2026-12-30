local ADDON, ns = ...

local LootWon = ns:NewModule("LootWon")

LootWon.SAME = 60
LootWon.MAX_ROLLS = 25
LootWon.NEED_MAIN, LootWon.LAST_PICK, LootWon.NO_PICK = 0, 3, 4
LootWon.ASK_WAIT = 65
LootWon.CANDIDATES = 40
LootWon.LIST_MAX = 220
LootWon.PICK_SAY = { [0] = "Need", [1] = "Need", [2] = "Transmog", [3] = "Greed" }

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

local function dropId(encounter, drop, item)
    return table.concat({ encounter, plain(drop.lootListKey, "number") or 0, item,
        plain(drop.startTime, "number") or 0 }, ":")
end

local function dropItem(drop)
    local link = plain(drop.itemHyperlink, "string")
    return link and ns.Loot._itemOf(link), link
end

function LootWon:_drop(encounter, drop)
    local winner = plain(drop.winner, "table")
    local item, link = dropItem(drop)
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
    return self:Offer(item, link, { to = to, how = "group", roll = roll, spec = spec, n = n > 0 and n or nil,
        rolls = n > 0 and table.concat(parts, ";") or nil }, dropId(encounter, drop, item))
end

local function asks()
    ns.char = ns.char or {}
    ns.char.lootAsked = ns.char.lootAsked or {}
    return ns.char.lootAsked
end

local function eachDrop(fn)
    if not (C_LootHistory and C_LootHistory.GetAllEncounterInfos and C_LootHistory.GetSortedDropsForEncounter) then
        return
    end
    for _, info in ipairs(C_LootHistory.GetAllEncounterInfos() or {}) do
        local encounter = plain(info.encounterID, "number")
        local drops = encounter and C_LootHistory.GetSortedDropsForEncounter(encounter)
        for _, drop in ipairs(drops or {}) do fn(encounter, drop) end
    end
end

function LootWon._picks(drop)
    local out, waiting, seen = {}, 0, 0
    for _, info in ipairs(plain(drop.rollInfos, "table") or {}) do
        local state = plain(info.state, "number")
        seen = seen + 1
        if not state or state == LootWon.NO_PICK then
            waiting = waiting + 1
        elseif state <= LootWon.LAST_PICK then
            local key = keyOf(info)
            if key then
                out[#out + 1] = { key = key, state = state, tier = math.min(state, 2),
                    roll = plain(info.roll, "number"), spec = state == LootWon.NEED_MAIN and "ms" or "os" }
            end
        end
    end
    table.sort(out, function(a, b)
        if a.tier ~= b.tier then return a.tier < b.tier end
        if (a.roll or -1) ~= (b.roll or -1) then return (a.roll or -1) > (b.roll or -1) end
        return a.key < b.key
    end)
    local missing = false
    for _, p in ipairs(out) do
        if p.tier == out[1].tier and not p.roll then missing = true end
    end
    return out, waiting, seen, missing
end

local function nameOf(key) return ns.UI and ns.UI.MemberName and ns.UI.MemberName(key) or key end

function LootWon:_post(link, picks)
    local line, shown = ns.Loot.POST_TAG .. ", " .. link .. " rolls:", 0
    for _, p in ipairs(picks) do
        if not p.roll or #line > LootWon.LIST_MAX then break end
        line = line .. (shown > 0 and ", " or " ") .. nameOf(p.key) .. " " .. LootWon.PICK_SAY[p.state] .. " " .. p.roll
        shown = shown + 1
    end
    if #picks > shown then line = line .. " and " .. (#picks - shown) .. " more" end
    ns.Comm:Say(line, IsInRaid and IsInRaid() and "RAID" or "PARTY")
end

local function close(ask)
    for i, a in ipairs(asks()) do
        if a == ask then table.remove(asks(), i) end
    end
end

function LootWon:_resolve(ask, encounter, drop, final)
    local picks, waiting, seen, missing = LootWon._picks(drop)
    local won = plain(drop.winner, "table") and keyOf(drop.winner)
    if not won and not final and (waiting > 0 or seen < math.max(ask.n or 1, 1) or missing) then return false end
    if #picks == 0 then
        if seen == 0 or waiting == seen then return false end
        close(ask)
        ns.Comm:Say(ns.Loot.POST_TAG .. ", " .. ask.link .. " rolls: everyone passed",
            IsInRaid and IsInRaid() and "RAID" or "PARTY")
        return true
    end
    local top = picks[1]
    if not top.roll and not won then return false end
    close(ask)
    if top.roll then self:_post(ask.link, picks) end
    local parts, tied, count = {}, {}, 0
    for _, p in ipairs(picks) do
        if p.roll then
            count = count + 1
            if #parts < LootWon.MAX_ROLLS then
                parts[#parts + 1] = p.key .. "," .. p.spec .. "," .. p.roll .. ",0"
            end
            if p.tier == top.tier and p.roll == top.roll then tied[#tied + 1] = p.key end
        end
    end
    local rolls = count > 0 and table.concat(parts, ";") or nil
    if #tied > 1 and not won then
        ns:Fire("LOOT_TIED", { link = ask.link, item = ask.item, tied = tied, roll = top.roll, first = rolls })
        return true
    end
    local to = won or top.key
    for _, p in ipairs(picks) do
        if p.key == to then top = p end
    end
    local offer = self:Offer(ask.item, ask.link, { to = to, how = "group", roll = top.roll, spec = top.spec,
        n = count > 0 and count or nil, rolls = rolls }, dropId(encounter, drop, ask.item))
    if not offer then ns:Print(ask.link .. " won by " .. nameOf(to) .. ", hand it out from the loot window") end
    return true
end

function LootWon:_askFor(encounter, drop)
    local item = dropItem(drop)
    if not item then return nil end
    local id = dropId(encounter, drop, item)
    for _, ask in ipairs(asks()) do
        if ask.drop == id then return ask end
    end
    for _, ask in ipairs(asks()) do
        if ask.item == item and not ask.drop and not ask.old[id] then
            ask.drop = id
            return ask
        end
    end
    return nil
end

function LootWon:_expire(ask)
    local open = false
    for _, a in ipairs(asks()) do open = open or a == ask end
    if not open then return end
    local done = false
    eachDrop(function(encounter, drop)
        if not done and self:_askFor(encounter, drop) == ask then
            done = self:_resolve(ask, encounter, drop, true)
        end
    end)
    if done then return end
    close(ask)
    local miss = { item = ask.item, n = ask.n, at = ask.at, drops = {} }
    eachDrop(function(encounter, drop)
        local item = dropItem(drop)
        if item ~= ask.item or #miss.drops >= 5 then return end
        local picks, waiting, seen = LootWon._picks(drop)
        miss.drops[#miss.drops + 1] = { id = dropId(encounter, drop, item), picks = #picks, waiting = waiting,
            seen = seen, old = ask.old[dropId(encounter, drop, item)] }
    end)
    ns.char.askMiss = miss
    ns:Print("The game gave no roll results for " .. ask.link .. ". Alt-click it to start a GHOST roll.")
end

local function arm(ask)
    if not C_Timer then return end
    local left = math.max(1, LootWon.ASK_WAIT - (ns.Ledger:Now() - ask.at))
    C_Timer.After(left, function() LootWon:_expire(ask) end)
end

function LootWon:Requested(slot)
    if not ns.Loot:IsMasterLooter() then return false end
    local link = plain(GetLootSlotLink and GetLootSlotLink(slot), "string")
    local item = link and ns.Loot._itemOf(link)
    if not item then return false end
    local ask = { item = item, link = link, at = ns.Ledger:Now(), n = 0, old = {} }
    for i = 1, LootWon.CANDIDATES do
        if plain(GetMasterLootCandidate and GetMasterLootCandidate(slot, i), "string") then ask.n = ask.n + 1 end
    end
    eachDrop(function(encounter, drop)
        local picks = LootWon._picks(drop)
        if dropItem(drop) == item and (#picks > 0 or drop.allPassed == true) then
            ask.old[dropId(encounter, drop, item)] = true
        end
    end)
    table.insert(asks(), ask)
    arm(ask)
    return true
end

function LootWon:OnDrop(encounter, listKey)
    encounter, listKey = plain(encounter, "number"), plain(listKey, "number")
    if not encounter or not listKey or not ns.Loot:IsMasterLooter() then return end
    if not (C_LootHistory and C_LootHistory.GetSortedDropsForEncounter) then return end
    for _, drop in ipairs(C_LootHistory.GetSortedDropsForEncounter(encounter) or {}) do
        if plain(drop.lootListKey, "number") == listKey then
            local ask = self:_askFor(encounter, drop)
            if ask then self:_resolve(ask, encounter, drop) else self:_drop(encounter, drop) end
        end
    end
end

function LootWon:OnLogin()
    for i = #asks(), 1, -1 do
        local ask = asks()[i]
        if ns.Ledger:Now() - ask.at > ns.Loot.BOSS_WINDOW then table.remove(asks(), i) else arm(ask) end
    end
end

function LootWon:OnInit()
    if hooksecurefunc and DoMasterLootRoll then
        hooksecurefunc("DoMasterLootRoll", function(slot) LootWon:Requested(slot) end)
    end
    ns:On("LOOT_HISTORY_UPDATE_DROP", function(_, encounter, listKey) LootWon:OnDrop(encounter, listKey) end)
end
