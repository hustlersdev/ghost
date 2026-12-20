local ADDON, ns = ...

local DR = ns:NewModule("Deathroll")

DR.DEFAULT_MULT = 1000
DR.lobbies = {}
DR.watching = ""
DR.MAX_ROLL = 1000000
DR.KEEP_SECONDS = 15
DR.AWAY_SECONDS = 40
DR.CANCEL_SECONDS = 300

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
    if channel then ns.Comm:Say(text, channel) end
end

local function gold(copper)
    return math.floor((copper or 0) / 10000) .. "g"
end

function DR._new(host, n, kind, opts)
    local open = opts.open
    if not opts.norisk then open = math.max(2, math.floor((opts.bet or 0) / 10000) * (opts.mult or DR.DEFAULT_MULT)) end
    return {
        id = host .. "#" .. n, n = n, host = host, kind = kind, norisk = opts.norisk and true or nil,
        bet = opts.norisk and 0 or (opts.bet or 0), open = math.min(DR.MAX_ROLL, math.max(2, open or 1000)),
        seats = { host },
        paid = {}, state = "open", rolls = {}, out = {}, watchers = {}, at = opts.at,
        tradeCheck = opts.tradeCheck ~= false,
    }
end

function DR._seated(lobby, key)
    for _, k in ipairs(lobby.seats) do
        if k == key then return true end
    end
    return false
end

function DR._join(lobby, key)
    if lobby.state ~= "open" or lobby.locked or DR._seated(lobby, key) then return false end
    if lobby.kind == "duel" and #lobby.seats >= 2 then return false end
    lobby.seats[#lobby.seats + 1] = key
    if lobby.kind == "duel" and #lobby.seats >= 2 then lobby.locked = true end
    return true
end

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

function DR._roll(lobby, key, roll, low, high)
    if lobby.state ~= "playing" or key ~= DR._current(lobby) or low ~= 1 or high ~= lobby.max then return false end
    lobby.rolls[#lobby.rolls + 1] = { key = key, roll = roll, max = high, round = lobby.round }
    table.insert(lobby.rolledThisRound, key)
    if roll > 1 then
        lobby.max = roll
        lobby.turn = lobby.turn % #lobby.alive + 1
        return true
    end
    table.remove(lobby.alive, lobby.turn)
    table.insert(lobby.out, 1, key)
    if #lobby.alive == 1 then
        lobby.winner = lobby.alive[1]
        table.insert(lobby.out, 1, lobby.winner)
        lobby.state = "done"
        return "won"
    end
    local second = lobby.rolledThisRound[2]
    local lead = 1
    for i, k in ipairs(lobby.alive) do
        if k == second then lead = i end
    end
    lobby.turn, lobby.max, lobby.round = lead, lobby.open, lobby.round + 1
    lobby.rolledThisRound = {}
    return "out"
end

function DR._pot(lobby)
    local total = 0
    for _, amount in pairs(lobby.paid) do total = total + (tonumber(amount) or 0) end
    return total
end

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

local FIELDS = { "id", "n", "host", "kind", "norisk", "bet", "open", "seats", "paid", "state", "rolls", "out",
    "watchers", "locked", "alive", "turn", "max", "round", "winner", "at", "tradeCheck", "trading" }

local function snapshot(lobby)
    local out = {}
    for _, f in ipairs(FIELDS) do out[f] = lobby[f] end
    return out
end

function DR:Broadcast(lobby)
    lobby.sentAt = GetTime and GetTime() or 0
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

local function kindText(lobby)
    local k = lobby.kind == "duel" and "1v1 Deathroll" or "Deathpot"
    return lobby.norisk and ("No-risk " .. (lobby.kind == "duel" and "1v1" or "Pot")) or k
end
DR.KindText = kindText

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
        local where = groupChannel()
        local stake = lobby.norisk and "no gold" or (lobby.kind == "duel" and ("bet " .. gold(lobby.bet))
            or ("buy-in " .. gold(lobby.bet)))
        say("GHOST deathroll #" .. lobby.n .. ", " .. kindText(lobby) .. ", " .. stake .. ", 1-" .. lobby.open ..
            ", !drjoin " .. lobby.n, where)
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

function DR:MarkPaid(id, key, amount)
    local lobby = hosting(id)
    if not lobby or lobby.state ~= "open" or not DR._seated(lobby, key) then return false end
    lobby.paid[key] = amount or lobby.bet
    if lobby.trading then lobby.trading[key] = nil end
    say(name(key) .. " in, " .. gold(lobby.paid[key]) .. (lobby.tradeCheck and "" or ", no trade check"))
    self:Broadcast(lobby)
    return true
end

function DR:Start(id)
    local lobby = hosting(id)
    if not lobby or not DR._start(lobby) then return false end
    if not lobby.tradeCheck and lobby.kind == "pot" and not lobby.norisk then
        say("Deathroll #" .. lobby.n .. ", trade check off, buy-ins not verified")
    end
    say("Deathroll #" .. lobby.n .. " starts, " .. name(DR._current(lobby)) .. " rolls 1-" .. lobby.max)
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
        say(name(key) .. " removed, host owes " .. gold(paid))
    else
        say(name(key) .. " removed from deathroll #" .. lobby.n)
    end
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
        say("Deathroll #" .. lobby.n .. " closed early, owed back, " .. table.concat(owed, ", "))
    else
        say("Deathroll #" .. lobby.n .. " over, lobby closed")
    end
    lobby.state = "closed"
    self:Broadcast(lobby)
    return true
end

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

function DR:Finish(lobby)
    local debts = DR._debts(lobby)
    local parts = {}
    for _, d in ipairs(debts) do parts[#parts + 1] = name(d.from) .. " owes " .. name(d.to) .. " " .. gold(d.amount) end
    say("Deathroll #" .. lobby.n .. ", " .. name(lobby.winner) .. " wins" ..
        (#parts > 0 and (", " .. table.concat(parts, ", ")) or ""))
    local owe = {}
    for _, d in ipairs(debts) do owe[#owe + 1] = d.from .. ">" .. d.to .. ":" .. d.amount end
    local data = { id = (ns.Ledger and ns.Ledger:NewId("d")) or lobby.id, n = lobby.n, kind = lobby.kind,
        norisk = lobby.norisk, players = table.concat(lobby.out, ","), pot = lobby.kind == "pot" and DR._pot(lobby)
        or lobby.bet, owe = #owe > 0 and table.concat(owe, ",") or nil, lb = lobby.id }
    if IsInGuild and IsInGuild() and ns.Ledger then ns.Ledger:Add("dr.game", data) end
    ns.db = ns.db or {}
    ns.db.deathroll = ns.db.deathroll or {}
    data.host, data.at = lobby.host, lobby.at
    table.insert(ns.db.deathroll, data)
end

local function act(lobby, op, extra)
    local d = extra or {}
    d.id, d.op = lobby.id, op
    if lobby.host == me() then return DR:_onAct(d, me()) end
    local ch = groupChannel()
    if ch then ns.Comm:Send("DR_ACT", d, ch, nil, "ALERT") end
    return true
end

function DR:Join(lobby)
    if lobby then ns.Comm:WarnHostNewer(lobby.host, "Deathroll lobby") end
    return act(lobby, "join")
end
function DR:Leave(lobby) return act(lobby, "leave") end

DR.SIGN_WINDOW = 900
DR.SAT_KEEP = 30 * 86400

local function ledgerNow()
    if ns.Ledger and ns.Ledger.Now then return ns.Ledger:Now() end
    return (GetServerTime and GetServerTime()) or (time and time()) or 0
end

function DR._noteRoll(lobby)
    if not ns.char or type(lobby.id) ~= "string" or lobby.host == me() then return end
    ns.char.drSat = ns.char.drSat or {}
    local sat = ns.char.drSat[lobby.id] or { rolls = {} }
    local t = ledgerNow()
    local last = sat.rolls[#sat.rolls]
    if not last or t - last.at > 30 or last.used then
        sat.rolls[#sat.rolls + 1] = { at = t, bet = tonumber(lobby.bet) or 0 }
    end
    while #sat.rolls > 20 do table.remove(sat.rolls, 1) end
    sat.at = t
    ns.char.drSat[lobby.id] = sat
end

function DR:SignGames()
    local L, key = ns.Ledger, me()
    if not (L and L.UnsignedGames and key and ns.char and IsInGuild and IsInGuild()) then return 0 end
    local sats, writes = ns.char.drSat or {}, {}
    local cut = ledgerNow() - DR.SAT_KEEP
    for id, sat in pairs(sats) do
        if (sat.at or 0) < cut then sats[id] = nil end
    end
    for _, item in ipairs(L:UnsignedGames(key)) do
        local g = item.game
        local sat = item.kind == "dr.ok" and g.lb and sats[g.lb]
        for _, r in ipairs(sat and sat.rolls or {}) do
            if not r.used and g.at >= r.at - 60 and g.at <= r.at + DR.SIGN_WINDOW
                and (g.norisk or item.owed <= math.max(r.bet, tonumber(g.pot) or 0)) then
                r.used = true
                writes[#writes + 1] = { "dr.ok", { id = g.id } }
                break
            end
        end
    end
    if #writes > 0 then L:AddMany(writes) end
    return #writes
end

function DR:Roll(lobby)
    if DR._current(lobby) ~= me() then return false end
    DR._noteRoll(lobby)
    if RandomRoll then
        RandomRoll(1, lobby.max)
    elseif C_RandomRoll and C_RandomRoll.RandomRoll then
        C_RandomRoll.RandomRoll(1, lobby.max)
    else
        return false
    end
    return true
end

function DR:Watch(lobby)
    local id = lobby and lobby.id or ""
    if self.watching == id then return end
    self.watching = id
    local ch = groupChannel()
    if ch then ns.Comm:Send("DR_WATCH", { id = id }, ch, nil, "NORMAL") end
end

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
    d.n = tonumber(d.n) or 0
    d.seenAt = GetTime and GetTime() or 0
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

local function onSystem(_, text)
    if not ns.Roll or not ns.Roll._parseRoll then return end
    local who, roll, low, high = ns.Roll._parseRoll(text)
    if not who then return end
    local key = ns:GroupKey(who)
    for _, lobby in pairs(DR.lobbies) do
        if lobby.host == me() and DR._current(lobby) == key then
            local result = DR._roll(lobby, key, roll, low, high)
            if result == "won" then
                DR:Finish(lobby)
            elseif result == "out" then
                say(name(key) .. " rolls 1, out, " .. name(DR._current(lobby)) .. " rolls 1-" .. lobby.max)
            end
            if result then DR:Broadcast(lobby) end
        end
    end
end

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

local trade = {}

DR.settleTrade = true

local function onTradeShow()
    trade.partner = ns:UnitKey("NPC")
    DR.settleTrade = true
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

function DR._settle(debts, from, to, amount, partial)
    local out, left = {}, amount or 0
    for _, d in ipairs(debts) do
        if d.from == from and d.to == to and d.amount and d.amount > 0 and left > 0 then
            if d.amount <= left then
                out[#out + 1] = d
                left = left - d.amount
            elseif partial then
                out[#out + 1] = { game = d.game, index = d.index, from = d.from, to = d.to, amount = left,
                    part = true, at = d.at }
                left = 0
            end
        end
    end
    return out
end

function DR:Between(a, b)
    local owed, n = 0, 0
    for _, d in ipairs(self:Debts()) do
        if d.from == a and d.to == b then
            owed, n = owed + d.amount, n + 1
        end
    end
    return owed, n
end

function DR:SettleByTrade(partner, amount)
    if not (IsInGuild and IsInGuild() and ns.Ledger) or (amount or 0) <= 0 then return 0 end
    if not DR.settleTrade then return 0 end
    local debts = self:Debts()
    table.sort(debts, function(a, b) return (a.at or 0) < (b.at or 0) end)
    local list = DR._settle(debts, partner, me(), amount, true)
    for _, d in ipairs(list) do
        if d.part then
            ns.Ledger:Add("dr.part", { id = d.game.id, i = d.index, amt = d.amount })
            ns:Print("Deathroll #" .. (d.game.n or "?") .. ", " .. name(partner) .. " paid " .. gold(d.amount)
                .. " toward the debt")
        else
            ns.Ledger:Add("dr.paid", { id = d.game.id, i = d.index })
            ns:Print("Deathroll #" .. (d.game.n or "?") .. " settled, " .. name(partner) .. " paid " .. gold(d.amount))
        end
    end
    if #list > 0 then ns:Fire("DEATHROLL_CHANGED") end
    return #list
end

function DR:PaidByTrade(partner, amount)
    if not (IsInGuild and IsInGuild() and ns.Ledger) or (amount or 0) <= 0 then return 0 end
    local debts = self:Debts()
    table.sort(debts, function(a, b) return (a.at or 0) < (b.at or 0) end)
    local list = DR._settle(debts, me(), partner, amount, true)
    for _, d in ipairs(list) do
        ns:Print("Deathroll #" .. (d.game.n or "?") .. (d.part and " part paid, " or " paid, ") .. gold(d.amount)
            .. " to " .. name(partner) .. ". " .. name(partner) .. "'s GHOST records it when Settle debt is ticked.")
    end
    return #list
end

function DR:TradePartner() return trade.partner end

local function onTradeDone()
    local partner = trade.partner
    if not partner then return end
    local buyIn = false
    for _, lobby in pairs(DR.lobbies) do
        if lobby.host == me() and DR._seated(lobby, partner) then
            if trade.theirs > 0 then
                say("Trade, " .. name(partner) .. " to " .. name(me()) .. ", " .. gold(trade.theirs))
                if lobby.state == "open" and lobby.tradeCheck and trade.theirs >= lobby.bet then
                    DR:MarkPaid(lobby.id, partner, trade.theirs)
                    buyIn = true
                end
            end
            if trade.mine > 0 then
                say("Trade, " .. name(me()) .. " to " .. name(partner) .. ", " .. gold(trade.mine))
            end
            if lobby.trading then lobby.trading[partner] = nil end
        end
    end
    if not buyIn and trade.theirs > 0 then DR:SettleByTrade(partner, trade.theirs) end
    if trade.mine > 0 then DR:PaidByTrade(partner, trade.mine) end
    trade.partner = nil
end

local function clock() return GetTime and GetTime() or 0 end
local function serverNow() return GetServerTime and GetServerTime() or time() end

function DR.HostAway(lobby)
    if not lobby or lobby.host == me() or lobby.state == "closed" or lobby.state == "done" then return nil end
    local gone = clock() - (lobby.seenAt or clock())
    if gone < DR.AWAY_SECONDS then return nil end
    return math.max(0, math.floor(DR.CANCEL_SECONDS - gone + 0.5))
end

function DR:_save()
    if not ns.char or not self.restored then return end
    local out
    for id, lobby in pairs(self.lobbies) do
        if lobby.host == me() and lobby.state ~= "closed" and lobby.state ~= "done" then
            out = out or {}
            lobby.savedAt = serverNow()
            out[id] = lobby
        end
    end
    ns.char.drHosted = out
end

function DR:_restore()
    self.restored = true
    local saved = ns.char and ns.char.drHosted
    if type(saved) ~= "table" then return end
    ns.char.drHosted = nil
    for id, lobby in pairs(saved) do
        if type(lobby) == "table" and lobby.id == id and lobby.host == me() then
            local away = serverNow() - (lobby.savedAt or 0)
            lobby.savedAt, lobby.watchers = nil, {}
            self.lobbies[id] = lobby
            if away <= DR.CANCEL_SECONDS and groupChannel() then
                self:Broadcast(lobby)
            else
                lobby.cancelled = true
                self:Close(id)
            end
        end
    end
end

function DR:_keep()
    for _, lobby in pairs(self.lobbies) do
        if lobby.host == me() and lobby.state ~= "closed" and clock() - (lobby.sentAt or 0) >= DR.KEEP_SECONDS then
            self:Broadcast(lobby)
        elseif lobby.host ~= me() and lobby.state ~= "closed" and lobby.state ~= "done"
            and clock() - (lobby.seenAt or clock()) > DR.CANCEL_SECONDS then
            lobby.state, lobby.cancelled = "closed", true
            if DR._seated(lobby, me()) then
                ns:Print("Deathroll #" .. tostring(lobby.n) .. " was cancelled because the host did not return. " ..
                    "Buy-ins are owed back.")
            end
            ns:Fire("DEATHROLL_CHANGED", lobby)
        elseif DR.HostAway(lobby) or lobby.wasAway then
            lobby.wasAway = DR.HostAway(lobby) and true or nil
            ns:Fire("DEATHROLL_CHANGED", lobby)
        end
    end
end

function DR:OnInit()
    ns:On("PLAYER_LOGOUT", function() DR:_save() end)
    if C_Timer then
        C_Timer.After(5, function() DR:_restore() end)
        C_Timer.NewTicker(5, function() DR:_keep() end)
    end
    local signPending = false
    ns.RegisterCallback(DR, "LEDGER_UPDATED", function()
        if signPending or not C_Timer then return end
        signPending = true
        C_Timer.After(3, function()
            signPending = false
            DR:SignGames()
        end)
    end)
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
    ns:On("GROUP_LEFT", function()
        for id, lobby in pairs(DR.lobbies) do
            if lobby.host ~= me() then DR.lobbies[id] = nil end
        end
        ns:Fire("DEATHROLL_CHANGED")
    end)
end

function DR:Games()
    if IsInGuild and IsInGuild() and ns.Ledger then return ns.Ledger:DeathrollGames() end
    local out = {}
    for _, g in ipairs(ns.db and ns.db.deathroll or {}) do out[#out + 1] = g end
    table.sort(out, function(a, b) return (a.at or 0) > (b.at or 0) end)
    return out
end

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

function DR:Debts()
    local out = {}
    for _, g in ipairs(self:Games()) do
        local i = 0
        for from, to, amount in tostring(g.owe or ""):gmatch("([^,>]+)>([^,:]+):(%d+)") do
            i = i + 1
            if not (g.paid and g.paid[i]) then
                local done = g.part and g.part[i] or 0
                out[#out + 1] = { game = g, index = i, from = from, to = to, amount = tonumber(amount) - done,
                    owed = tonumber(amount), at = g.at }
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
