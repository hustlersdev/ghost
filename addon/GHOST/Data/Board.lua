local ADDON, ns = ...

local Board = {}
ns.Board = Board

Board.SHARE_DELAY = 5

local function L() return ns.Ledger end

local function char()
    ns.char = ns.char or {}
    ns.char.need = ns.char.need or {}
    return ns.char
end

function Board.Mine()
    return char().need
end

function Board.Needs(dkey)
    for i, k in ipairs(char().need) do
        if k == dkey then return i end
    end
    return nil
end

function Board.Note()
    return char().needNote
end

function Board.On()
    return L() ~= nil and L():PageOn("lfg")
end

local token = 0
function Board.Share()
    local ledger = L()
    local me = ns:PlayerKey()
    if not ledger or not me or not Board.On() then return false end
    local list, note = char().need, char().needNote
    local shared = ledger:Needs(me)
    local same = shared and (shared.note == note) and #shared.list == #list
    if same then
        for i, k in ipairs(list) do
            if shared.list[i] ~= k then same = false end
        end
    end
    if same or (not shared and #list == 0 and not note) then return false end
    return ledger:Add("need", { list = #list > 0 and table.concat(list, "|") or nil, note = note })
end

local function shareSoon()
    token = token + 1
    local mine = token
    if not C_Timer then return Board.Share() end
    C_Timer.After(Board.SHARE_DELAY, function()
        if mine == token then Board.Share() end
    end)
end

function Board.ToggleNeed(dkey)
    local list = char().need
    local at = Board.Needs(dkey)
    if at then
        table.remove(list, at)
    elseif #list < (L() and L().NEED_MAX or 12) then
        list[#list + 1] = dkey
    else
        return false
    end
    shareSoon()
    return true
end

function Board.SetNote(text)
    text = text and strtrim(text) or ""
    char().needNote = text ~= "" and text:sub(1, 120) or nil
    shareSoon()
end

local function member(key)
    local m = ns.Roster and ns.Roster:Get(key)
    if m and m.left then return nil end
    return m
end

function Board.Needers(dkey)
    local out = {}
    local me = ns:PlayerKey()
    for key, need in pairs(L() and L():AllNeeds() or {}) do
        if key ~= me and member(key) then
            for _, k in ipairs(need.list) do
                if k == dkey then out[#out + 1] = key end
            end
        end
    end
    if Board.Needs(dkey) and me then out[#out + 1] = me end
    table.sort(out)
    return out
end

function Board.NoteOf(key)
    if key == ns:PlayerKey() then return Board.Note() end
    local need = L() and L():Needs(key)
    return need and need.note or nil
end

function Board.WishesOf(key, instKey)
    if key == ns:PlayerKey() then
        local own = ns.char and ns.char.wish
        return own and own[instKey] or {}
    end
    return L() and L():Wishes(key)[instKey] or {}
end

function Board.Wishers(instKey)
    local out = {}
    local me = ns:PlayerKey()
    for key, lists in pairs(L() and L():State().wishes or {}) do
        if key ~= me and lists[instKey] and member(key) then out[#out + 1] = key end
    end
    local own = ns.char and ns.char.wish
    if me and own and own[instKey] and #own[instKey] > 0 then out[#out + 1] = me end
    table.sort(out)
    return out
end

function Board.Entries(dkey)
    local keys, seen = {}, {}
    for _, k in ipairs(Board.Needers(dkey)) do
        keys[#keys + 1] = k
        seen[k] = true
    end
    for _, k in ipairs(Board.Wishers(dkey)) do
        if not seen[k] then keys[#keys + 1] = k end
    end
    table.sort(keys)
    local out = {}
    for _, k in ipairs(keys) do
        out[#out + 1] = { key = k, needs = seen[k] or false, items = Board.WishesOf(k, dkey), note = Board.NoteOf(k) }
    end
    return out
end

function Board.Count(dkey)
    return #Board.Entries(dkey)
end

Board.SEEN_QUALITY = 2

local function inDungeon()
    if not (IsInInstance and GetInstanceInfo) then return nil end
    local inside, kind = IsInInstance()
    if not inside or kind ~= "party" then return nil end
    local inst = ns.Journal and ns.Journal.Find((GetInstanceInfo()))
    return inst and ns.Dungeon(inst.name) and inst.name or nil
end

local function listed(zone, id)
    for _, items in pairs(ns.DUNGEON_LOOT[zone] or {}) do
        for _, it in ipairs(items) do
            if it[1] == id then return true end
        end
    end
    local seen = L():Seen(zone)
    return seen ~= nil and seen[id] ~= nil
end

function Board.NoteDrop(key, link)
    local zone = inDungeon()
    local Loot = ns.Loot
    if not (zone and key and Loot) then return false end
    local mine = key == ns:PlayerKey()
    if not mine and not (UnitIsGroupLeader and UnitIsGroupLeader("player")) then return false end
    local id, quality = Loot._itemOf(link)
    if not id or (quality or 0) < Board.SEEN_QUALITY or listed(zone, id) then return false end
    local boss = Loot:LastBoss()
    return L():Add("seen", { zone = zone, item = id, boss = boss and boss:sub(1, 40) or nil })
end

ns:On("CHAT_MSG_LOOT", function(_, text)
    if not (ns.Loot and ns.Ledger) then return end
    local key, link = ns.Loot._parse(text)
    if key and link then Board.NoteDrop(key, link) end
end)

ns:On("PLAYER_LOGIN", function()
    if not C_Timer then return end
    C_Timer.After(95, function()
        local ledger = L()
        local me = ns:PlayerKey()
        if ledger and me and #char().need == 0 and not char().needNote then
            local shared = ledger:Needs(me)
            if shared then
                for i, k in ipairs(shared.list) do char().need[i] = k end
                char().needNote = shared.note
            end
        end
        Board.Share()
        local wasOn = Board.On()
        ns.RegisterCallback(Board, "LEDGER_UPDATED", function()
            local on = Board.On()
            if on and not wasOn then shareSoon() end
            wasOn = on
        end)
    end)
end)
