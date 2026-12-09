-- Deathroll runs the Games page's deathroll lobbies in a party or raid. The host's copy keeps each lobby and tells
-- the group its state after every change, and the other copies show it and send their own actions back. Every roll
-- is the game's own /roll, which the host reads from the system messages, so a player without GHOST takes part by
-- typing it, and by typing !drjoin in group chat to join.
--
-- A lobby is a Deathpot, where everyone buys into one pot held by the host, or a 1v1 Deathroll for a fixed bet the
-- loser trades to the winner. Either can be no-risk, with no gold at all. The first player rolls from 1 to the
-- opening number, each next one from 1 to the roll before, and whoever rolls a 1 is out. With more than two the
-- round starts again from the opening number, led by the player who rolled second in the last round.
--
-- Raising into side pots, the overdue reminders and the host's gold check are still to come; a pot today has the
-- one level of the buy-in.

local ADDON, ns = ...

local DR = ns:NewModule("Deathroll")

DR.DEFAULT_MULT = 1000
DR.lobbies = {}

local function isSecret(value)
    return issecretvalue and issecretvalue(value) or false
end

local function me() return ns:PlayerKey() end

local function groupChannel()
    if IsInRaid and IsInRaid() then return "RAID" end
    if IsInGroup and IsInGroup() then return "PARTY" end
    return nil
end

local function say(text, channel)
    channel = channel or groupChannel()
    if channel and SendChatMessage then SendChatMessage(text, channel) end
end

local function gold(copper)
    return math.floor((copper or 0) / 10000) .. "g"
end

------------------------------------------------------------------------------------------------------------
-- The rules, as pure functions on a lobby table
------------------------------------------------------------------------------------------------------------

-- New makes a lobby. Bet and buy-in are in copper; the opening number is the bet in gold times the multiplier, or
-- the number the host sets for a no-risk game.
function DR._new(host, n, kind, opts)
    local open = opts.open
    if not opts.norisk then open = math.max(2, math.floor((opts.bet or 0) / 10000) * (opts.mult or DR.DEFAULT_MULT)) end
    return {
        id = host .. "#" .. n, n = n, host = host, kind = kind, norisk = opts.norisk and true or nil,
        bet = opts.norisk and 0 or (opts.bet or 0), open = math.max(2, open or 1000), seats = { host },
        paid = {}, state = "open", rolls = {}, out = {}, watchers = {}, at = opts.at,
        tradeCheck = not opts.noTradeCheck or nil,
    }
end

function DR._seated(lobby, key)
    for _, k in ipairs(lobby.seats) do
        if k == key then return true end
    end
    return false
end

-- Join seats a player in an open lobby. A 1v1 has two seats and locks itself once both are taken.
function DR._join(lobby, key)
    if lobby.state ~= "open" or lobby.locked or DR._seated(lobby, key) then return false end
    if lobby.kind == "duel" and #lobby.seats >= 2 then return false end
    lobby.seats[#lobby.seats + 1] = key
    if lobby.kind == "duel" and #lobby.seats >= 2 then lobby.locked = true end
    return true
end

-- Leave takes a player out before the game starts. A player who bought in has committed their gold and stays.
function DR._leave(lobby, key)
    if lobby.state ~= "open" or key == lobby.host or lobby.paid[key] then return false end
    for i, k in ipairs(lobby.seats) do
        if k == key then
            table.remove(lobby.seats, i)
            if lobby.kind == "duel" then lobby.locked = nil end
            return true
        end
    end
    return false
end

-- Ready says whether the game can start: two players at least, and in a pot with gold every one bought in.
function DR._ready(lobby)
    if #lobby.seats < 2 then return false end
    if lobby.kind == "pot" and not lobby.norisk then
        for _, k in ipairs(lobby.seats) do
            if not lobby.paid[k] then return false end
        end
    end
    return true
end

function DR._start(lobby)
    if lobby.state ~= "open" or not DR._ready(lobby) then return false end
    lobby.state = "playing"
    lobby.alive = {}
    for i, k in ipairs(lobby.seats) do lobby.alive[i] = k end
    lobby.turn, lobby.max, lobby.round = 1, lobby.open, 1
    lobby.rolledThisRound = {}
    return true
end

function DR._current(lobby)
    return lobby.state == "playing" and lobby.alive[lobby.turn] or nil
end

-- Roll applies a /roll result. It counts only from the player whose turn it is, from 1 to the current number.
-- It returns "out" when the roll knocked the player out, "won" when that ended the game, and true otherwise.
function DR._roll(lobby, key, roll, low, high)
    if lobby.state ~= "playing" or key ~= DR._current(lobby) or low ~= 1 or high ~= lobby.max then return false end
    lobby.rolls[#lobby.rolls + 1] = { key = key, roll = roll, max = high, round = lobby.round }
    table.insert(lobby.rolledThisRound, key)
    if roll > 1 then
        lobby.max = roll
        lobby.turn = lobby.turn % #lobby.alive + 1
        return true
    end
    -- A 1 knocks the player out, and the last one left wins.
    table.remove(lobby.alive, lobby.turn)
    table.insert(lobby.out, 1, key)
    if #lobby.alive == 1 then
        lobby.winner = lobby.alive[1]
        table.insert(lobby.out, 1, lobby.winner)
        lobby.state = "done"
        return "won"
    end
    -- The next round opens again, led by whoever rolled second in this one, or the next player still in.
    local second = lobby.rolledThisRound[2]
    local lead = 1
    for i, k in ipairs(lobby.alive) do
        if k == second then lead = i end
    end
    lobby.turn, lobby.max, lobby.round = lead, lobby.open, lobby.round + 1
    lobby.rolledThisRound = {}
    return "out"
end

-- Pot is the gold held by the host for a Deathpot.
function DR._pot(lobby)
    local total = 0
    for _, amount in pairs(lobby.paid) do total = total + (tonumber(amount) or 0) end
    return total
end

-- Debts lists who owes whom at the end of a game with gold: a pot's host owes the winner the pot, less the
-- winner's own share, and a 1v1's loser owes the winner the bet.
function DR._debts(lobby)
    if lobby.norisk or not lobby.winner then return {} end
    if lobby.kind == "duel" then
        local loser = lobby.out[2]
        return { { from = loser, to = lobby.winner, amount = lobby.bet } }
    end
    local owed = DR._pot(lobby)
    if lobby.winner == lobby.host then return {} end
    return { { from = lobby.host, to = lobby.winner, amount = owed } }
end

------------------------------------------------------------------------------------------------------------
-- Sharing a lobby with the group
------------------------------------------------------------------------------------------------------------

local FIELDS = { "id", "n", "host", "kind", "norisk", "bet", "open", "seats", "paid", "state", "rolls", "out",
    "watchers", "locked", "alive", "turn", "max", "round", "winner", "at", "tradeCheck", "trading" }

local function snapshot(lobby)
    local out = {}
    for _, f in ipairs(FIELDS) do out[f] = lobby[f] end
    return out
end

function DR:Broadcast(lobby)
    local ch = groupChannel()
    if ch then ns.Comm:Send("DR_STATE", snapshot(lobby), ch, nil, "ALERT") end
    ns:Fire("DEATHROLL_CHANGED", lobby)
end

local function hosting(id)
    local lobby = DR.lobbies[id]
    if lobby and lobby.host == me() then return lobby end
    return nil
end

function DR:Mine()
    for _, lobby in pairs(self.lobbies) do
        if lobby.state ~= "closed" and DR._seated(lobby, me()) then return lobby end
    end
    return nil
end

function DR:List()
    local out = {}
    for _, lobby in pairs(self.lobbies) do out[#out + 1] = lobby end
    table.sort(out, function(a, b)
        local x, y = a.state == "closed" and 1 or 0, b.state == "closed" and 1 or 0
        if x ~= y then return x < y end
        return (a.at or 0) > (b.at or 0)
    end)
    return out
end

------------------------------------------------------------------------------------------------------------
-- The host's side
------------------------------------------------------------------------------------------------------------

local function kindText(lobby)
    local k = lobby.kind == "duel" and "1v1 Deathroll" or "Deathpot"
    return lobby.norisk and ("No-risk " .. (lobby.kind == "duel" and "1v1" or "Pot")) or k
end
DR.KindText = kindText

-- Open starts a lobby. The announcement goes to group chat, or to guild chat for a guild member in no group.
function DR:Open(kind, opts)
    if self:Mine() then
        ns:Print("Already in a lobby")
        return nil
    end
    ns.char = ns.char or {}
    ns.char.drCount = (ns.char.drCount or 0) + 1
    opts.at = ns.Ledger and ns.Ledger:Now() or time()
    local lobby = DR._new(me(), ns.char.drCount, kind, opts)
    self.lobbies[lobby.id] = lobby
    if opts.announce then
        local where = groupChannel() or (IsInGuild and IsInGuild() and "GUILD")
        local stake = lobby.norisk and "no gold" or (lobby.kind == "duel" and ("bet " .. gold(lobby.bet))
            or ("buy-in " .. gold(lobby.bet)))
        say("GHOST deathroll #" .. lobby.n .. " · " .. kindText(lobby) .. " · " .. stake .. " · 1-" .. lobby.open ..
            " · !drjoin " .. lobby.n, where)
    end
    if lobby.kind == "pot" and not lobby.norisk then lobby.paid[me()] = lobby.bet end
    self:Broadcast(lobby)
    return lobby
end

local function name(key)
    return ns.UI and ns.UI.MemberName and ns.UI.MemberName(key) or key
end

function DR:HostJoin(lobby, key)
    if DR._join(lobby, key) then
        say(name(key) .. " joins deathroll #" .. lobby.n)
        self:Broadcast(lobby)
        return true
    end
    return false
end

-- MarkPaid counts a buy-in the host has received. With the trade check on, GHOST calls it when the trade completes.
function DR:MarkPaid(id, key, amount)
    local lobby = hosting(id)
    if not lobby or lobby.state ~= "open" or not DR._seated(lobby, key) then return false end
    lobby.paid[key] = amount or lobby.bet
    if lobby.trading then lobby.trading[key] = nil end
    say(name(key) .. " in · " .. gold(lobby.paid[key]) .. (lobby.tradeCheck and "" or " · no trade check"))
    self:Broadcast(lobby)
    return true
end

function DR:Start(id)
    local lobby = hosting(id)
    if not lobby or not DR._start(lobby) then return false end
    if not lobby.tradeCheck and lobby.kind == "pot" and not lobby.norisk then
        say("Deathroll #" .. lobby.n .. " · trade check off · buy-ins not verified")
    end
    say("Deathroll #" .. lobby.n .. " starts · " .. name(DR._current(lobby)) .. " rolls 1-" .. lobby.max)
    self:Broadcast(lobby)
    return true
end

function DR:Lock(id)
    local lobby = hosting(id)
    if not lobby or lobby.state ~= "open" then return false end
    lobby.locked = not lobby.locked or nil
    say("Deathroll #" .. lobby.n .. (lobby.locked and " locked" or " unlocked"))
    self:Broadcast(lobby)
    return true
end

-- Remove takes a player out at the host's choice. Gold they paid is owed back to them, which the host settles.
function DR:Remove(id, key)
    local lobby = hosting(id)
    if not lobby or key == lobby.host or lobby.state == "done" or lobby.state == "closed" then return false end
    for i, k in ipairs(lobby.seats) do
        if k == key then table.remove(lobby.seats, i) end
    end
    if lobby.alive then
        for i, k in ipairs(lobby.alive) do
            if k == key then table.remove(lobby.alive, i) end
        end
    end
    local paid = lobby.paid[key]
    lobby.paid[key] = nil
    if paid and paid > 0 then
        lobby.refunds = lobby.refunds or {}
        lobby.refunds[key] = paid
        say(name(key) .. " removed · host owes " .. gold(paid))
    else
        say(name(key) .. " removed from deathroll #" .. lobby.n)
    end
    -- Removing a player mid-round stops the round, and the host starts it again without them.
    if lobby.state == "playing" then lobby.state = "open" end
    self:Broadcast(lobby)
    return true
end

function DR:Close(id)
    local lobby = hosting(id)
    if not lobby then return false end
    if lobby.state ~= "done" and DR._pot(lobby) > (lobby.paid[me()] or 0) then
        local owed = {}
        for k, amount in pairs(lobby.paid) do
            if k ~= me() then owed[#owed + 1] = name(k) .. " " .. gold(amount) end
        end
        say("Deathroll #" .. lobby.n .. " closed early · owed back · " .. table.concat(owed, ", "),
            IsInGuild and IsInGuild() and "GUILD" or nil)
    else
        say("Deathroll #" .. lobby.n .. " over · lobby closed")
    end
    lobby.state = "closed"
    self:Broadcast(lobby)
    return true
end

-- Again opens the next round of the same lobby, back at the buy-in.
function DR:Again(id)
    local lobby = hosting(id)
    if not lobby or lobby.state ~= "done" then return false end
    lobby.state, lobby.rolls, lobby.out, lobby.alive, lobby.winner = "open", {}, {}, nil, nil
    lobby.paid = {}
    if lobby.kind == "pot" and not lobby.norisk then lobby.paid[me()] = lobby.bet end
    if lobby.kind == "duel" then lobby.locked = #lobby.seats >= 2 or nil end
    self:Broadcast(lobby)
    return true
end

-- Finish records a finished game with gold into the guild's history, and every game into the player's own.
function DR:Finish(lobby)
    local debts = DR._debts(lobby)
    local parts = {}
    for _, d in ipairs(debts) do parts[#parts + 1] = name(d.from) .. " owes " .. name(d.to) .. " " .. gold(d.amount) end
    say("Deathroll #" .. lobby.n .. " · " .. name(lobby.winner) .. " wins" ..
        (#parts > 0 and (" · " .. table.concat(parts, " · ")) or ""))
    local owe = {}
    for _, d in ipairs(debts) do owe[#owe + 1] = d.from .. ">" .. d.to .. ":" .. d.amount end
    local data = { id = (ns.Ledger and ns.Ledger:NewId("d")) or lobby.id, n = lobby.n, kind = lobby.kind,
        norisk = lobby.norisk, players = table.concat(lobby.out, ","), pot = lobby.kind == "pot" and DR._pot(lobby)
        or lobby.bet, owe = #owe > 0 and table.concat(owe, ",") or nil }
    if IsInGuild and IsInGuild() and ns.Ledger then ns.Ledger:Add("dr.game", data) end
    ns.db = ns.db or {}
    ns.db.deathroll = ns.db.deathroll or {}
    data.host, data.at = lobby.host, lobby.at
    table.insert(ns.db.deathroll, data)
end

------------------------------------------------------------------------------------------------------------
-- The players' side
------------------------------------------------------------------------------------------------------------

local function act(lobby, op, extra)
    local d = extra or {}
    d.id, d.op = lobby.id, op
    if lobby.host == me() then return DR:_onAct(d, me()) end
    local ch = groupChannel()
    if ch then ns.Comm:Send("DR_ACT", d, ch, nil, "ALERT") end
    return true
end

function DR:Join(lobby) return act(lobby, "join") end
function DR:Leave(lobby) return act(lobby, "leave") end

-- Roll makes the player's own /roll for their turn.
function DR:Roll(lobby)
    if DR._current(lobby) ~= me() then return false end
    if RandomRoll then
        RandomRoll(1, lobby.max)
    elseif C_RandomRoll and C_RandomRoll.RandomRoll then
        C_RandomRoll.RandomRoll(1, lobby.max)
    else
        return false
    end
    return true
end

-- Watch tells the group which lobby this copy shows, so the host can list the watchers.
function DR:Watch(lobby)
    local id = lobby and lobby.id or ""
    if self.watching == id then return end
    self.watching = id
    local ch = groupChannel()
    if ch then ns.Comm:Send("DR_WATCH", { id = id }, ch, nil, "NORMAL") end
end

------------------------------------------------------------------------------------------------------------
-- Messages and chat
------------------------------------------------------------------------------------------------------------

function DR:_onAct(d, sender)
    local lobby = hosting(d.id)
    if not lobby then return false end
    if d.op == "join" then
        if self:MineOther(sender, lobby) then return false end
        return self:HostJoin(lobby, sender)
    elseif d.op == "leave" then
        if DR._leave(lobby, sender) then
            say(name(sender) .. " leaves deathroll #" .. lobby.n)
            self:Broadcast(lobby)
            return true
        end
    end
    return false
end

-- MineOther says whether a player already sits in another of this host's lobbies, since a player plays in one
-- lobby at a time.
function DR:MineOther(key, except)
    for _, lobby in pairs(self.lobbies) do
        if lobby ~= except and lobby.host == me() and lobby.state ~= "closed" and DR._seated(lobby, key) then
            return true
        end
    end
    return false
end

local function fromGroup(ch)
    return ch == "RAID" or ch == "PARTY" or ch == "INSTANCE_CHAT"
end

local function onState(d, sender, ch)
    if not fromGroup(ch) or type(d.id) ~= "string" or d.host ~= sender or type(d.seats) ~= "table" then return end
    DR.lobbies[d.id] = d
    ns:Fire("DEATHROLL_CHANGED", d)
end

local function onAct(d, sender, ch)
    if fromGroup(ch) and type(d.id) == "string" then DR:_onAct(d, sender) end
end

local function onWatch(d, sender, ch)
    if not fromGroup(ch) then return end
    for _, lobby in pairs(DR.lobbies) do
        if lobby.host == me() then
            local was = lobby.watchers[sender]
            lobby.watchers[sender] = (lobby.id == d.id) or nil
            if was ~= lobby.watchers[sender] then DR:Broadcast(lobby) end
        end
    end
end

-- The host reads every /roll in the group and applies it to the lobby whose turn it is.
local function onSystem(_, text)
    if not ns.Roll or not ns.Roll._parseRoll then return end
    local who, roll, low, high = ns.Roll._parseRoll(text)
    if not who then return end
    local key = ns:NameKey(who)
    for _, lobby in pairs(DR.lobbies) do
        if lobby.host == me() and DR._current(lobby) == key then
            local result = DR._roll(lobby, key, roll, low, high)
            if result == "won" then
                DR:Finish(lobby)
            elseif result == "out" then
                say(name(key) .. " rolls 1 · out · " .. name(DR._current(lobby)) .. " rolls 1-" .. lobby.max)
            end
            if result then DR:Broadcast(lobby) end
        end
    end
end

-- "!drjoin 3" in group chat joins lobby 3, and "!drjoin" alone the newest open one, for players without GHOST.
local function onChat(_, text, author)
    if type(text) ~= "string" or isSecret(text) or type(author) ~= "string" or isSecret(author) then return end
    local n = text:match("^!drjoin%s*(%d*)")
    if not n then return end
    local key = ns:NameKey(author)
    local pick
    for _, lobby in pairs(DR.lobbies) do
        if lobby.host == me() and lobby.state == "open" and not lobby.locked then
            if (n ~= "" and lobby.n == tonumber(n)) or (n == "" and (not pick or (lobby.at or 0) > (pick.at or 0))) then
                pick = lobby
            end
        end
    end
    if pick and not DR:MineOther(key, pick) then DR:HostJoin(pick, key) end
end

------------------------------------------------------------------------------------------------------------
-- Trades, for the buy-ins of a pot with the trade check on
------------------------------------------------------------------------------------------------------------

local trade = {}

local function onTradeShow()
    local who = UnitName and UnitName("NPC")
    trade.partner = type(who) == "string" and not isSecret(who) and ns:NameKey(who) or nil
    trade.theirs, trade.mine = 0, 0
    for _, lobby in pairs(DR.lobbies) do
        if lobby.host == me() and lobby.state == "open" and trade.partner and DR._seated(lobby, trade.partner) then
            lobby.trading = lobby.trading or {}
            lobby.trading[trade.partner] = true
            DR:Broadcast(lobby)
        end
    end
end

local function onTradeMoney()
    if GetTargetTradeMoney then trade.theirs = tonumber(GetTargetTradeMoney()) or 0 end
    if GetPlayerTradeMoney then trade.mine = tonumber(GetPlayerTradeMoney()) or 0 end
end

-- A completed trade announces itself in group chat, and a buy-in it covers counts.
local function onTradeDone()
    local partner = trade.partner
    if not partner then return end
    for _, lobby in pairs(DR.lobbies) do
        if lobby.host == me() and DR._seated(lobby, partner) then
            if trade.theirs > 0 then
                say("Trade · " .. name(partner) .. " to " .. name(me()) .. " · " .. gold(trade.theirs))
                if lobby.state == "open" and lobby.tradeCheck and trade.theirs >= lobby.bet then
                    DR:MarkPaid(lobby.id, partner, trade.theirs)
                end
            end
            if trade.mine > 0 then
                say("Trade · " .. name(me()) .. " to " .. name(partner) .. " · " .. gold(trade.mine))
            end
            if lobby.trading then lobby.trading[partner] = nil end
        end
    end
    trade.partner = nil
end

function DR:OnInit()
    ns.Comm:Register("DR_STATE", onState)
    ns.Comm:Register("DR_ACT", onAct)
    ns.Comm:Register("DR_WATCH", onWatch)
    ns:On("CHAT_MSG_SYSTEM", onSystem)
    for _, ev in ipairs({ "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER" }) do
        ns:On(ev, onChat)
    end
    ns:On("TRADE_SHOW", onTradeShow)
    ns:On("TRADE_MONEY_CHANGED", onTradeMoney)
    ns:On("TRADE_ACCEPT_UPDATE", onTradeMoney)
    ns:On("UI_INFO_MESSAGE", function(_, _, msg)
        if msg == ERR_TRADE_COMPLETE then onTradeDone() end
    end)
    ns:On("TRADE_CLOSED", function()
        C_Timer.After(1, function() trade.partner = nil end)
    end)
    -- Lobbies live in the group, so leaving it drops every lobby but the host's own.
    ns:On("GROUP_LEFT", function()
        for id, lobby in pairs(DR.lobbies) do
            if lobby.host ~= me() then DR.lobbies[id] = nil end
        end
        ns:Fire("DEATHROLL_CHANGED")
    end)
end

------------------------------------------------------------------------------------------------------------
-- The record
------------------------------------------------------------------------------------------------------------

-- Games gives the recorded games: the guild's history for a guild member, the player's own outside a guild.
function DR:Games()
    if IsInGuild and IsInGuild() and ns.Ledger then return ns.Ledger:DeathrollGames() end
    local out = {}
    for _, g in ipairs(ns.db and ns.db.deathroll or {}) do out[#out + 1] = g end
    table.sort(out, function(a, b) return (a.at or 0) > (b.at or 0) end)
    return out
end

-- Standings adds up each player's games, wins, gold won and lost, and biggest win. No-risk games count for nothing.
function DR._standings(games)
    local by = {}
    local function rec(key)
        by[key] = by[key] or { key = key, games = 0, wins = 0, won = 0, lost = 0, best = 0 }
        return by[key]
    end
    for _, g in ipairs(games) do
        if not g.norisk then
            local players = {}
            for k in tostring(g.players or ""):gmatch("[^,]+") do players[#players + 1] = k end
            for i, k in ipairs(players) do
                local r = rec(k)
                r.games = r.games + 1
                if i == 1 then r.wins = r.wins + 1 end
            end
            local winner = players[1]
            local stake = g.kind == "duel" and (g.pot or 0) or math.floor((g.pot or 0) / math.max(1, #players))
            if winner then
                local take = stake * (#players - 1)
                local w = rec(winner)
                w.won = w.won + take
                w.best = math.max(w.best, take)
                for i = 2, #players do
                    local r = rec(players[i])
                    r.lost = r.lost + stake
                end
            end
        end
    end
    local list = {}
    for _, r in pairs(by) do
        r.net = r.won - r.lost
        list[#list + 1] = r
    end
    return list
end

-- Debts lists what is still owed from the recorded games, the player's own first.
function DR:Debts()
    local out = {}
    for _, g in ipairs(self:Games()) do
        local i = 0
        for from, to, amount in tostring(g.owe or ""):gmatch("([^,>]+)>([^,:]+):(%d+)") do
            i = i + 1
            if not (g.paid and g.paid[i]) then
                out[#out + 1] = { game = g, index = i, from = from, to = to, amount = tonumber(amount), at = g.at }
            end
        end
    end
    table.sort(out, function(a, b)
        local x = (a.from == me() or a.to == me()) and 0 or 1
        local y = (b.from == me() or b.to == me()) and 0 or 1
        if x ~= y then return x < y end
        return (a.at or 0) < (b.at or 0)
    end)
    return out
end
