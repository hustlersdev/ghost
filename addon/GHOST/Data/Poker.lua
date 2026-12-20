local ADDON, ns = ...

local PK = ns:NewModule("Poker")

PK.RANKS = "23456789TJQKA"
PK.SUITS = "shdc"
PK.ACT_SECONDS = 30
PK.SALT_SECONDS = 3
PK.NEXT_SECONDS = 6
PK.KEEP_SECONDS = 15
PK.AWAY_SECONDS = 40
PK.LIST_SECONDS = 60
PK.LIST_AWAY_SECONDS = 2 * PK.LIST_SECONDS + 15
PK.CANCEL_SECONDS = 300
PK.MAX_CHIPS = 1000000
PK.MIGRATE_SECONDS = 60
PK.PING_SECONDS = 15
PK.MOVE_WAIT = 10
PK.GAP_SECONDS = 30
PK.GAP_KEEP = 180

PK.VARIANTS = {
    holdem = { label = "Texas Hold'em", short = "Hold'em", hole = 2, board = true, minSeats = 2, maxSeats = 9,
        limit = "nl" },
    omaha = { label = "Omaha", short = "Omaha", hole = 4, board = true, omaha = true, minSeats = 2, maxSeats = 9,
        limit = "pl" },
    draw = { label = "Five-card draw", short = "Draw", hole = 5, draw = true, minSeats = 2, maxSeats = 6,
        limit = "nl" },
}
PK.VARIANT_ORDER = { "holdem", "omaha", "draw" }

PK.LIMITS = { nl = "No-limit", pl = "Pot-limit", fl = "Fixed-limit" }
PK.LIMIT_ORDER = { "nl", "pl", "fl" }

local RANK_NAMES = { [2] = "two", [3] = "three", [4] = "four", [5] = "five", [6] = "six", [7] = "seven",
    [8] = "eight", [9] = "nine", [10] = "ten", [11] = "jack", [12] = "queen", [13] = "king", [14] = "ace" }
local RANK_PLURAL = { [6] = "sixes" }

local function plural(r)
    return RANK_PLURAL[r] or (RANK_NAMES[r] .. "s")
end

local function cap(s)
    return s:sub(1, 1):upper() .. s:sub(2)
end

function PK.Rank(card)
    return (PK.RANKS:find(card:sub(1, 1), 1, true) or 0) + 1
end

function PK.Suit(card)
    return card:sub(2, 2)
end

function PK.Deck()
    local deck = {}
    for s = 1, #PK.SUITS do
        for r = 1, #PK.RANKS do deck[#deck + 1] = PK.RANKS:sub(r, r) .. PK.SUITS:sub(s, s) end
    end
    return deck
end

local M1, M2 = 2147483647, 2147483629

local function mulmod(a, b, m)
    local hi, lo = math.floor(b / 65536), b % 65536
    return ((a * hi % m) * 65536 + a * lo) % m
end

function PK.Hash(text)
    text = tostring(text or "")
    local h1, h2 = 1234567, 7654321
    for i = 1, #text do
        local c = text:byte(i)
        h1 = mulmod(h1 + c + 1, h1 + 99991, M1)
        h2 = mulmod(h2 + c * 3 + 7, h2 + 31337, M2)
        h1, h2 = (h1 + h2) % M1, (h2 + h1 * 7) % M2
    end
    for _ = 1, 8 do
        h1 = mulmod(h1 + 1, h1 + h2 + 3, M1)
        h2 = mulmod(h2 + 5, h2 + h1 + 11, M2)
    end
    return string.format("%08x%08x", h1, h2)
end

function PK.Rng(seedText)
    local hex = PK.Hash(seedText)
    local s = tonumber(hex:sub(1, 7), 16) % (M1 - 1) + 1
    local t = tonumber(hex:sub(9, 15), 16) % (M2 - 1) + 1
    return function(n)
        s = mulmod(s, 48271, M1)
        t = mulmod(t, 40692, M2)
        local x = (s - t) % (M1 - 1)
        return x % n + 1
    end
end

function PK.Shuffle(seedText)
    local deck = PK.Deck()
    local rand = PK.Rng(seedText)
    for i = #deck, 2, -1 do
        local j = rand(i)
        deck[i], deck[j] = deck[j], deck[i]
    end
    return deck
end

function PK.SeedText(seed, salts, order)
    local parts = { tostring(seed or "") }
    for _, key in ipairs(order or {}) do parts[#parts + 1] = key .. "=" .. tostring(salts and salts[key] or "") end
    return table.concat(parts, "|")
end

function PK.Score5(cards)
    local ranks, counts, suits = {}, {}, {}
    for i, c in ipairs(cards) do
        local r = PK.Rank(c)
        ranks[i] = r
        counts[r] = (counts[r] or 0) + 1
        suits[PK.Suit(c)] = true
    end
    local flush = next(suits, next(suits)) == nil
    table.sort(ranks, function(a, b) return a > b end)
    local unique = {}
    for r, _ in pairs(counts) do unique[#unique + 1] = r end
    table.sort(unique, function(a, b)
        if counts[a] ~= counts[b] then return counts[a] > counts[b] end
        return a > b
    end)
    local straightHigh
    if #unique == 5 then
        if ranks[1] - ranks[5] == 4 then
            straightHigh = ranks[1]
        elseif ranks[1] == 14 and ranks[2] == 5 then
            straightHigh = 5
        end
    end
    local cat
    local kick = unique
    if straightHigh and flush then
        cat, kick = 9, { straightHigh }
    elseif counts[unique[1]] == 4 then
        cat = 8
    elseif counts[unique[1]] == 3 and counts[unique[2]] == 2 then
        cat = 7
    elseif flush then
        cat, kick = 6, ranks
    elseif straightHigh then
        cat, kick = 5, { straightHigh }
    elseif counts[unique[1]] == 3 then
        cat = 4
    elseif counts[unique[1]] == 2 and counts[unique[2]] == 2 then
        cat = 3
    elseif counts[unique[1]] == 2 then
        cat = 2
    else
        cat, kick = 1, ranks
    end
    local score = cat
    for i = 1, 5 do score = score * 15 + (kick[i] or 0) end
    return score, cat, kick
end

local function combos(list, k, start, picked, out)
    if #picked == k then
        local c = {}
        for i, v in ipairs(picked) do c[i] = v end
        out[#out + 1] = c
        return out
    end
    for i = start, #list do
        picked[#picked + 1] = list[i]
        combos(list, k, i + 1, picked, out)
        picked[#picked] = nil
    end
    return out
end

function PK.Best(variant, hole, board)
    local v = PK.VARIANTS[variant] or PK.VARIANTS.holdem
    local candidates = {}
    if v.omaha then
        for _, h in ipairs(combos(hole, 2, 1, {}, {})) do
            for _, b in ipairs(combos(board or {}, 3, 1, {}, {})) do
                candidates[#candidates + 1] = { h[1], h[2], b[1], b[2], b[3] }
            end
        end
    else
        local all = {}
        for _, c in ipairs(hole) do all[#all + 1] = c end
        for _, c in ipairs(board or {}) do all[#all + 1] = c end
        if #all < 5 then return nil end
        candidates = combos(all, 5, 1, {}, {})
    end
    local bestScore, bestCards, bestCat, bestKick
    for _, five in ipairs(candidates) do
        local s, cat, kick = PK.Score5(five)
        if not bestScore or s > bestScore then bestScore, bestCards, bestCat, bestKick = s, five, cat, kick end
    end
    return bestScore, bestCards, bestCat, bestKick
end

function PK.Made(variant, hole, board)
    local _, five, cat, kick = PK.Best(variant, hole, board)
    if not five then
        five = {}
        for _, c in ipairs(hole or {}) do five[#five + 1] = c end
        if not (PK.VARIANTS[variant] or {}).omaha then
            for _, c in ipairs(board or {}) do five[#five + 1] = c end
        end
        if #five == 0 then return nil end
        local counts, ranks = {}, {}
        for _, c in ipairs(five) do
            local r = PK.Rank(c)
            if not counts[r] then ranks[#ranks + 1] = r end
            counts[r] = (counts[r] or 0) + 1
        end
        table.sort(ranks, function(a, b)
            if counts[a] ~= counts[b] then return counts[a] > counts[b] end
            return a > b
        end)
        local top, second = counts[ranks[1]], ranks[2] and counts[ranks[2]] or 0
        cat = top >= 4 and 8 or top == 3 and 4 or (top == 2 and second == 2) and 3 or top == 2 and 2 or 1
        kick = ranks
    end
    local counts = {}
    for _, c in ipairs(five) do counts[PK.Rank(c)] = (counts[PK.Rank(c)] or 0) + 1 end
    local lit = {}
    for _, c in ipairs(five) do
        local r = PK.Rank(c)
        if cat == 5 or cat == 6 or cat == 9 or (cat == 1 and r == kick[1]) or (cat > 1 and counts[r] >= 2) then
            lit[c] = true
        end
    end
    return cat, kick, lit
end

function PK.HandName(cat, kick)
    if not cat then return "" end
    local a, b = kick[1], kick[2]
    if cat == 9 then return a == 14 and "Royal flush" or (cap(RANK_NAMES[a]) .. "-high straight flush") end
    if cat == 8 then return "Four " .. plural(a) end
    if cat == 7 then return cap(plural(a)) .. " full of " .. plural(b) end
    if cat == 6 then return cap(RANK_NAMES[a]) .. "-high flush" end
    if cat == 5 then return cap(RANK_NAMES[a]) .. "-high straight" end
    if cat == 4 then return "Three " .. plural(a) end
    if cat == 3 then return "Two pair " .. plural(a) .. " and " .. plural(b) end
    if cat == 2 then return "Pair of " .. plural(a) end
    return cap(RANK_NAMES[a]) .. " high"
end

local LEAD = { [1] = 1, [2] = 1, [3] = 2, [4] = 1, [6] = 1, [8] = 1 }
function PK.Kicker(mine, all, won)
    local cat, kick = mine[1], mine[2]
    local lead = LEAD[cat]
    if not lead then return nil end
    for j, other in pairs(all) do
        if (won[j] or 0) <= 0 and other[1] == cat then
            local same = true
            for k = 1, lead do
                if other[2][k] ~= kick[k] then same = false end
            end
            if same then
                for k = lead + 1, #kick do
                    if other[2][k] ~= kick[k] then
                        return (kick[k] or 0) > (other[2][k] or 0) and cap(RANK_NAMES[kick[k]]) or nil
                    end
                end
            end
        end
    end
    return nil
end

PK.CATEGORY_NAMES = { "High card", "Pair", "Two pair", "Three of a kind", "Straight", "Flush", "Full house",
    "Four of a kind", "Straight flush" }

function PK.HandTitle(cat, kick)
    if not cat then return "" end
    if cat == 9 and kick and kick[1] == 14 then return "Royal flush" end
    return PK.CATEGORY_NAMES[cat] or ""
end

local function nextIndex(hand, from, test)
    local n = #hand.players
    for step = 1, n do
        local i = (from + step - 1) % n + 1
        if test(hand.players[i]) then return i end
    end
    return nil
end

local function live(p) return not p.folded end
local function canAct(p) return not p.folded and not p.allin end

function PK.Pot(hand)
    local total = 0
    for _, p in ipairs(hand.players) do total = total + p.total end
    return total
end

local function count(hand, test)
    local n = 0
    for _, p in ipairs(hand.players) do
        if test(p) then n = n + 1 end
    end
    return n
end

local function put(p, amount)
    amount = math.max(0, math.min(amount, p.stack))
    p.stack = p.stack - amount
    p.bet = p.bet + amount
    p.total = p.total + amount
    if p.stack == 0 then p.allin = true end
    return amount
end

function PK.BetUnit(hand)
    if hand.limit ~= "fl" then return hand.bb end
    local big = hand.street == "turn" or hand.street == "river"
    if hand.variant == "draw" then big = hand.street == "after" end
    return big and hand.bb * 2 or hand.bb
end

local STREETS = {
    holdem = { "preflop", "flop", "turn", "river" },
    omaha = { "preflop", "flop", "turn", "river" },
    draw = { "before", "draw", "after" },
}
PK.STREETS = STREETS

function PK.NewHand(opts)
    local hand = {
        variant = opts.variant or "holdem", limit = opts.limit or "nl", sb = opts.sb or 1, bb = opts.bb or 2,
        players = {}, board = {}, street = nil, current = 0, raises = 0, fullRaises = 0, log = {},
    }
    for i, p in ipairs(opts.players) do
        hand.players[i] = { key = p.key, seat = p.seat, stack = p.stack, bet = 0, total = 0, hole = {} }
    end
    hand.button = opts.button or 1
    return hand
end

local function startStreet(hand, street)
    hand.street = street
    for _, p in ipairs(hand.players) do
        p.bet, p.acted, p.seen = 0, nil, nil
    end
    hand.current, hand.raises, hand.fullRaises, hand.minRaise = 0, 0, 0, PK.BetUnit(hand)
    hand.toAct = nextIndex(hand, hand.button, canAct)
    if count(hand, canAct) < 2 and hand.current == 0 then hand.toAct = nil end
end

function PK.PostBlinds(hand)
    local n = #hand.players
    local first = STREETS[hand.variant][1]
    hand.street = first
    for _, p in ipairs(hand.players) do p.bet, p.acted = 0, nil end
    local sbi, bbi
    if n == 2 then
        sbi, bbi = hand.button, hand.button % n + 1
    else
        sbi = hand.button % n + 1
        bbi = sbi % n + 1
    end
    hand.sbIndex, hand.bbIndex = sbi, bbi
    put(hand.players[sbi], hand.sb)
    put(hand.players[bbi], hand.bb)
    hand.current = math.max(hand.players[sbi].bet, hand.players[bbi].bet)
    hand.minRaise = hand.bb
    hand.raises, hand.fullRaises = 1, 0
    hand.toAct = nextIndex(hand, bbi, canAct)
    if hand.toAct and count(hand, canAct) == 1 and hand.players[hand.toAct].bet >= hand.current then
        hand.toAct = nil
    end
    return hand
end

function PK.Legal(hand, i)
    local p = hand.players[i]
    if not p or hand.toAct ~= i or not canAct(p) then return nil end
    local toCall = math.min(hand.current - p.bet, p.stack)
    local out = { fold = toCall > 0, check = toCall == 0, call = toCall > 0 and toCall or nil }
    local reopened = not p.acted or (p.seen or 0) < hand.fullRaises
    local others = 0
    for j, q in ipairs(hand.players) do
        if j ~= i and canAct(q) then others = others + 1 end
    end
    local allIn = p.bet + p.stack
    if reopened and p.stack > toCall and others > 0 then
        local minTo, maxTo
        if hand.limit == "fl" then
            if hand.raises < 4 then
                minTo = hand.current + PK.BetUnit(hand)
                maxTo = minTo
            end
        else
            minTo = hand.current + math.max(hand.minRaise or hand.bb, hand.bb)
            if hand.limit == "pl" then
                maxTo = hand.current + PK.Pot(hand) + (hand.current - p.bet)
            else
                maxTo = allIn
            end
        end
        if minTo then
            maxTo = math.min(maxTo, allIn)
            minTo = math.min(minTo, allIn)
            out.raise = { min = minTo, max = maxTo, bet = hand.current == 0 }
        end
    end
    return out
end

local function streetDone(hand)
    if count(hand, live) <= 1 then return true end
    for _, p in ipairs(hand.players) do
        if canAct(p) and (not p.acted or p.bet < hand.current) then return false end
    end
    return true
end

function PK.Act(hand, i, action, amount)
    local legal = PK.Legal(hand, i)
    if not legal then return false end
    local p = hand.players[i]
    if action == "fold" then
        if not legal.fold then action = "check" else p.folded = true end
    end
    if action == "check" then
        if not legal.check then return false end
    elseif action == "call" then
        if not legal.call then return false end
        put(p, legal.call)
    elseif action == "raise" or action == "bet" then
        local r = legal.raise
        amount = tonumber(amount)
        if not r or not amount then return false end
        amount = math.floor(amount)
        if amount < r.min or amount > r.max then return false end
        local before = hand.current
        put(p, amount - p.bet)
        local size = p.bet - before
        if p.bet > hand.current then
            hand.current = p.bet
            if size >= (hand.minRaise or hand.bb) or hand.limit == "fl" then
                hand.minRaise = math.max(size, hand.bb)
                hand.fullRaises = hand.fullRaises + 1
                hand.raises = hand.raises + 1
            end
        end
    elseif action ~= "fold" then
        return false
    end
    p.acted, p.seen = true, hand.fullRaises
    hand.log[#hand.log + 1] = { key = p.key, a = action, n = p.bet, street = hand.street }
    p.last = action
    if streetDone(hand) then
        hand.toAct = nil
        hand.streetOver = true
    else
        hand.toAct = nextIndex(hand, i, function(q) return canAct(q) and (not q.acted or q.bet < hand.current) end)
    end
    return true
end

function PK.NextStreet(hand)
    local list = STREETS[hand.variant]
    for k, s in ipairs(list) do
        if s == hand.street then return list[k + 1] end
    end
    return nil
end

function PK.Advance(hand)
    hand.streetOver = nil
    if count(hand, live) <= 1 then return "over" end
    local nxt = PK.NextStreet(hand)
    if not nxt then return "showdown" end
    startStreet(hand, nxt)
    if nxt == "draw" then
        hand.toAct = nextIndex(hand, hand.button, function(q) return live(q) end)
        for _, q in ipairs(hand.players) do q.drew = nil end
        return nxt
    end
    if count(hand, canAct) < 2 then hand.toAct = nil end
    return nxt
end

function PK.RunOut(hand)
    return count(hand, live) > 1 and count(hand, canAct) < 2
end

function PK.Pots(hand)
    local levels = {}
    for _, p in ipairs(hand.players) do
        if not p.folded and p.total > 0 then levels[p.total] = true end
    end
    local sorted = {}
    for v in pairs(levels) do sorted[#sorted + 1] = v end
    table.sort(sorted)
    local pots, prev = {}, 0
    for _, level in ipairs(sorted) do
        local amount, eligible = 0, {}
        for i, p in ipairs(hand.players) do
            amount = amount + math.max(0, math.min(p.total, level) - prev)
            if not p.folded and p.total >= level then eligible[#eligible + 1] = i end
        end
        if amount > 0 then pots[#pots + 1] = { amount = amount, eligible = eligible } end
        prev = level
    end
    local extra = 0
    for _, p in ipairs(hand.players) do extra = extra + math.max(0, p.total - prev) end
    if extra > 0 and #pots > 0 then pots[#pots].amount = pots[#pots].amount + extra end
    return pots
end

function PK.Settle(hand, scores)
    local won = {}
    for i in ipairs(hand.players) do won[i] = 0 end
    local n = #hand.players
    for _, pot in ipairs(PK.Pots(hand)) do
        local best, winners = nil, {}
        for _, i in ipairs(pot.eligible) do
            local s = scores and scores[i] or 0
            if not best or s > best then
                best, winners = s, { i }
            elseif s == best then
                winners[#winners + 1] = i
            end
        end
        table.sort(winners, function(a, b)
            return (a - hand.button - 1) % n < (b - hand.button - 1) % n
        end)
        local share = math.floor(pot.amount / #winners)
        local odd = pot.amount - share * #winners
        for k, i in ipairs(winners) do won[i] = won[i] + share + (k <= odd and 1 or 0) end
    end
    for i, p in ipairs(hand.players) do p.stack, p.won = p.stack + won[i], won[i] end
    return won
end

function PK.DealPlan(variant, n)
    local v = PK.VARIANTS[variant]
    local plan, pos = { holes = {} }, 0
    for i = 1, n do plan.holes[i] = {} end
    for c = 1, v.hole do
        for i = 1, n do
            pos = pos + 1
            plan.holes[i][c] = pos
        end
    end
    plan.next = pos + 1
    return plan
end

function PK.Draw(hand, i, discards, deck, pointer)
    local p = hand.players[i]
    if hand.street ~= "draw" or hand.toAct ~= i or not p or p.folded then return false end
    local max = 3
    local keep = {}
    for k = 1, #p.hole do keep[k] = true end
    local n, picked = 0, {}
    for _, k in ipairs(discards or {}) do
        k = tonumber(k)
        if k and keep[k] then
            keep[k] = false
            n = n + 1
            picked[#picked + 1] = k
        end
    end
    table.sort(picked)
    local hasAce = false
    for k, c in ipairs(p.hole) do
        if keep[k] and PK.Rank(c) == 14 then hasAce = true end
    end
    if hasAce and n == 4 then max = 4 end
    if n > max then return false end
    for k = 1, #p.hole do
        if not keep[k] then
            p.hole[k] = deck[pointer]
            pointer = pointer + 1
        end
    end
    p.drew = n
    hand.log[#hand.log + 1] = { key = p.key, a = "draw", n = n, d = table.concat(picked, " "), street = "draw" }
    hand.toAct = nextIndex(hand, i, function(q) return live(q) and q.drew == nil end)
    if not hand.toAct then hand.streetOver = true end
    return true, pointer
end


function PK.Replay(variant, deck, order, log)
    local v = PK.VARIANTS[variant]
    local plan = PK.DealPlan(variant, #order)
    local holes = {}
    for i, key in ipairs(order) do
        holes[key] = {}
        for c, pos in ipairs(plan.holes[i]) do holes[key][c] = deck[pos] end
    end
    local pointer, board = plan.next, {}
    if v.board then
        for k = 0, 4 do board[k + 1] = deck[pointer + k] end
    elseif v.draw then
        for _, e in ipairs(log or {}) do
            if e.a == "draw" and holes[e.key] then
                for k in tostring(e.d or ""):gmatch("%d+") do
                    holes[e.key][tonumber(k)] = deck[pointer]
                    pointer = pointer + 1
                end
            end
        end
    end
    return holes, board
end

function PK.Verify(view, mine)
    local r = view and view.reveal
    if not r then return nil end
    if PK.Hash(r.seed) ~= view.commit then return false, "commit" end
    local order = {}
    for i, p in ipairs(view.players) do order[i] = p.key end
    local deck = PK.Shuffle(PK.SeedText(r.seed, r.salts, order))
    local holes, board = PK.Replay(view.variant, deck, order, view.log)
    for k, c in ipairs(view.board or {}) do
        if board[k] ~= c then return false, "board" end
    end
    for _, p in ipairs(view.players) do
        if p.shown then
            local k = 0
            for c in p.shown:gmatch("%S+") do
                k = k + 1
                if holes[p.key][k] ~= c then return false, "hand" end
            end
        end
    end
    if mine and mine.key and holes[mine.key] and mine.first then
        local k = 0
        for c in mine.first:gmatch("%S+") do
            k = k + 1
            if PK.VARIANTS[view.variant].draw then
                if PK.Replay(view.variant, deck, order, {})[mine.key][k] ~= c then return false, "deal" end
            elseif holes[mine.key][k] ~= c then
                return false, "deal"
            end
        end
    end
    return true
end

PK.BOT_NAMES = { "Thrall", "Sylvanas", "Jaina", "Malfurion", "Tyrande", "Magni", "Vol'jin", "Cairne", "Anduin",
    "Rexxar" }

function PK.IsBot(key)
    return type(key) == "string" and key:sub(1, 1) == "*"
end

function PK.BotName(key)
    return PK.IsBot(key) and key:sub(2) or key
end

function PK.Equity(variant, hole, board, opps, iters, rand)
    rand = rand or math.random
    local v = PK.VARIANTS[variant] or PK.VARIANTS.holdem
    local used = {}
    for _, c in ipairs(hole) do used[c] = true end
    for _, c in ipairs(board or {}) do used[c] = true end
    local rest = {}
    for _, c in ipairs(PK.Deck()) do
        if not used[c] then rest[#rest + 1] = c end
    end
    local wins = 0
    for _ = 1, iters do
        local n = #rest
        local function draw()
            local k = rand(1, n)
            local c = rest[k]
            rest[k], rest[n] = rest[n], rest[k]
            n = n - 1
            return c
        end
        local full = {}
        for k, c in ipairs(board or {}) do full[k] = c end
        if v.board then
            while #full < 5 do full[#full + 1] = draw() end
        end
        local mine = PK.Best(variant, hole, full) or 0
        local share = 1
        for _ = 1, opps do
            local theirs = {}
            for k = 1, v.hole do theirs[k] = draw() end
            local score = PK.Best(variant, theirs, full) or 0
            if score > mine then
                share = 0
                break
            elseif score == mine then
                share = share / 2
            end
        end
        wins = wins + share
    end
    return wins / math.max(1, iters)
end

function PK.BotDiscards(hole)
    local counts = {}
    for _, c in ipairs(hole) do counts[PK.Rank(c)] = (counts[PK.Rank(c)] or 0) + 1 end
    local keep = {}
    for k, c in ipairs(hole) do
        if counts[PK.Rank(c)] >= 2 then keep[k] = true end
    end
    local _, _, cat = PK.Best("draw", hole, {})
    if cat and cat >= 5 then return {} end
    if not next(keep) then
        local order = {}
        for k in ipairs(hole) do order[#order + 1] = k end
        table.sort(order, function(a, b) return PK.Rank(hole[a]) > PK.Rank(hole[b]) end)
        keep[order[1]] = true
        if PK.Rank(hole[order[1]]) ~= 14 then keep[order[2]] = true end
    end
    local out = {}
    for k in ipairs(hole) do
        if not keep[k] then out[#out + 1] = k end
    end
    while #out > 4 do table.remove(out) end
    return out
end

PK.BOT_STYLES = {
    Thrall = { label = "Steady", text = "Plays solid cards and bets them firmly",
        loose = 0.03, bluff = 0.1, trap = 0.08, aggr = 0, size = 0, slip = 0.06 },
    Sylvanas = { label = "Trapper", text = "Checks strong hands and springs raises late",
        loose = 0.02, bluff = 0.12, trap = 0.4, aggr = 0.02, size = 0.1, slip = 0.07 },
    Jaina = { label = "Careful", text = "Folds often and bets only with an edge",
        loose = 0, bluff = 0.04, trap = 0.05, aggr = -0.06, size = 0, slip = 0.05 },
    Malfurion = { label = "Patient", text = "Calls along quietly and rarely raises",
        loose = 0.06, bluff = 0.03, trap = 0.15, aggr = -0.1, size = -0.1, slip = 0.1 },
    Tyrande = { label = "Sharp", text = "Raises well-chosen spots with a mix of bluffs",
        loose = 0.02, bluff = 0.16, trap = 0.1, aggr = 0.04, size = 0, slip = 0.05 },
    Magni = { label = "Stubborn", text = "Calls far too much and hates to fold",
        loose = 0.16, bluff = 0.04, trap = 0.05, aggr = -0.04, size = -0.1, slip = 0.16 },
    ["Vol'jin"] = { label = "Trickster", text = "Bluffs often when checked to",
        loose = 0.05, bluff = 0.32, trap = 0.12, aggr = 0.03, size = 0, slip = 0.1 },
    Cairne = { label = "Rock", text = "Plays very few hands and bets them hard",
        loose = 0, bluff = 0.02, trap = 0.04, aggr = -0.03, size = 0.15, slip = 0.06 },
    Anduin = { label = "Cautious", text = "Avoids big pots and keeps bets small",
        loose = 0.04, bluff = 0.06, trap = 0.06, aggr = -0.05, size = -0.15, slip = 0.1 },
    Rexxar = { label = "Aggressive", text = "Raises often and sizes bets big",
        loose = 0.07, bluff = 0.2, trap = 0.02, aggr = 0.08, size = 0.15, slip = 0.12 },
}

function PK.BotStyle(key)
    local h = PK.Hash("style|" .. tostring(key))
    local a, b, c = tonumber(h:sub(1, 2), 16) / 255, tonumber(h:sub(3, 4), 16) / 255, tonumber(h:sub(5, 6), 16) / 255
    local base = PK.BOT_STYLES[PK.BotName(tostring(key))]
    if not base then
        return { loose = a * 0.08, bluff = 0.06 + b * 0.14, trap = c * 0.2, aggr = 0, size = 0, slip = 0.08 }
    end
    return { label = base.label, text = base.text, loose = base.loose + (a - 0.5) * 0.02,
        bluff = math.max(0, base.bluff + (b - 0.5) * 0.04), trap = math.max(0, base.trap + (c - 0.5) * 0.04),
        aggr = base.aggr, size = base.size, slip = base.slip }
end

function PK.BotChoice(hand, i, hole, rand, style)
    rand = rand or math.random
    style = style or PK.BotStyle(hand.players[i] and hand.players[i].key)
    local legal = PK.Legal(hand, i)
    if not legal then return nil end
    local opps = 0
    for j, q in ipairs(hand.players) do
        if j ~= i and not q.folded and not q.prefold then opps = opps + 1 end
    end
    opps = math.min(5, math.max(1, opps))
    local iters = hand.variant == "omaha" and 40 or 80
    local eq = PK.Equity(hand.variant, hole, hand.board, opps, iters, rand)
    local p = hand.players[i]
    local toCall = legal.call or 0
    local pot = PK.Pot(hand)
    local odds = toCall / math.max(1, pot + toCall)
    local slip = style.slip or 0.08
    eq = eq + (rand(0, 100) - 50) / 1000 * (1 + slip * 20)
    local share = 1 / (opps + 1)
    local edge = eq - share
    local first = hand.street == STREETS[hand.variant][1]
    local bets = (hand.raises or 0) - (first and 1 or 0)
    local need = (bets <= 0 and 0.14 or (bets == 1 and 0.26 or 0.42)) + (first and 0.06 or 0) - (style.aggr or 0)
    local roll = rand(1, 1000) / 1000
    local blunder = rand(1, 1000) / 1000 < slip
    local mix = rand(1, 1000) / 1000
    local bluff = (style.bluff or 0.1) * 1.6 + 0.04
    local river = hand.street == "river"
    local stack = p.stack + (p.bet or 0)
    local function bet(frac, limit)
        local r = legal.raise
        local want = hand.current + math.max(r.min - hand.current, math.floor(pot * frac))
        if limit and want >= stack * limit then return nil end
        return "raise", math.max(r.min, math.min(r.max, want))
    end
    if blunder then
        if legal.check then return "check" end
        if toCall <= p.stack * 0.25 then
            if roll < 0.5 then return "call" end
            return "fold"
        end
    end
    if legal.raise and edge > need and not (legal.check and not first and roll < style.trap) then
        local size = (edge > need + 0.25 and 0.75 or 0.5) + (style.size or 0)
        local want = hand.current + math.max(legal.raise.min - hand.current, math.floor(pot * size))
        if want / math.max(1, stack) < 0.5 or eq > 0.8 or legal.raise.max <= hand.current + pot then
            return bet(size)
        end
    end
    if legal.raise and legal.check and not first then
        if edge > 0 and mix < 0.3 + (style.aggr or 0) * 2 then
            local op, n = bet(0.4 + (style.size or 0) * 0.5, 0.25)
            if op then return op, n end
        end
        if opps <= 3 and mix > 1 - bluff * (river and eq < share and 1.4 or 1) then
            local op, n = bet(river and 0.66 or 0.5, 0.3)
            if op then return op, n end
        end
    end
    if legal.raise and not legal.check and not first and not river and opps <= 2 and eq > 0.22
        and edge <= need and mix > 1 - bluff * 0.45 then
        local op, n = bet(0.9, 0.3)
        if op then return op, n end
    end
    if legal.check then return "check" end
    local heavy = toCall > p.stack * 0.35
    local margin = (heavy and 0.12 or 0.04) - style.loose
    if heavy and eq < 0.45 then margin = 1 end
    if eq >= odds + margin or toCall <= math.floor(p.stack / 40) then return "call" end
    return "fold"
end

function PK.BotView(hand, i)
    local copy = {}
    for k, v in pairs(hand) do copy[k] = v end
    copy.players = {}
    for j, q in ipairs(hand.players) do
        local c = {}
        for k, v in pairs(q) do c[k] = v end
        if j ~= i then c.hole = nil end
        copy.players[j] = c
    end
    copy.deck, copy._deck = nil, nil
    return copy
end

function PK.BotOrder(rand)
    rand = rand or math.random
    local out = {}
    for k, name in ipairs(PK.BOT_NAMES) do out[k] = name end
    for k = #out, 2, -1 do
        local j = rand(1, k)
        out[k], out[j] = out[j], out[k]
    end
    return out
end

function PK._openSeat(tbl, rand)
    rand = rand or math.random
    local taken, open = {}, {}
    for _, s in ipairs(tbl.seats) do taken[s.seat] = true end
    for i = 1, tbl.max do
        if not taken[i] then open[#open + 1] = i end
    end
    if #open == 0 then return nil end
    return open[rand(1, #open)]
end

PK.tables = {}
PK.hosted = {}
PK.holes = {}
PK.checked = {}
PK.moved = {}

local function me() return ns:PlayerKey() end

local function now() return GetTime and GetTime() or 0 end

local function groupChannel()
    if IsInRaid and IsInRaid() then return "RAID" end
    if IsInGroup and IsInGroup() then return "PARTY" end
    return nil
end

local function channelFor(tbl)
    if tbl.where == "solo" then return nil end
    if tbl.where == "guild" then return IsInGuild and IsInGuild() and "GUILD" or nil end
    return groupChannel()
end

local function clampInt(v, lo, hi, default)
    v = tonumber(v)
    if not v then return default end
    return math.max(lo, math.min(hi, math.floor(v)))
end

PK.VALUES = { 0, 1000, 5000, 10000, 50000 }

function PK.Coins(copper)
    copper = math.floor(copper or 0)
    local g, sv = math.floor(copper / 10000), math.floor((copper % 10000) / 100)
    if g > 0 and sv > 0 then return g .. "g " .. sv .. "s" end
    if g > 0 or sv == 0 then return g .. "g" end
    return sv .. "s"
end

local function chipValue(v)
    v = tonumber(v)
    for _, ok in ipairs(PK.VALUES) do
        if v == ok and ok > 0 then return ok end
    end
    return nil
end

PK.RANKED = { variant = "holdem", limit = "nl", sb = 10, bb = 20, buyin = 2000, turn = 30, every = 15 }

function PK._newTable(host, n, opts)
    if opts.ranked then
        local copy = {}
        for k, v in pairs(opts) do copy[k] = v end
        for k, v in pairs(PK.RANKED) do copy[k] = v end
        opts = copy
    end
    local variant = PK.VARIANTS[opts.variant] and opts.variant or "holdem"
    local v = PK.VARIANTS[variant]
    local bb = clampInt(opts.bb, 2, 100000, 20)
    local sb = clampInt(opts.sb, 1, bb, math.max(1, math.floor(bb / 2)))
    return {
        id = host .. "#p" .. n, n = n, host = host, variant = variant,
        limit = PK.LIMITS[opts.limit] and opts.limit or v.limit, sb = sb, bb = bb,
        buyin = clampInt(opts.buyin, bb * 10, PK.MAX_CHIPS, bb * 100),
        max = clampInt(opts.max, v.minSeats, v.maxSeats, v.maxSeats),
        where = (opts.where == "guild" or opts.where == "solo") and opts.where or "group",
        value = opts.where ~= "solo" and (tonumber(opts.ai) or 0) < 1 and chipValue(opts.value) or nil,
        turn = clampInt(opts.turn, 10, 120, PK.ACT_SECONDS),
        ranked = opts.ranked and true or nil,
        every = (tonumber(opts.every) or 0) >= 5 and clampInt(opts.every, 5, 100, 0) or nil,
        state = "open", seats = {}, handNo = 0, button = 0, at = opts.at,
    }
end

function PK._money(tbl, key, field, copper)
    if not tbl.value or (copper or 0) <= 0 then return end
    tbl.bank = tbl.bank or {}
    local b = tbl.bank[key] or { inn = 0, paid = 0, out = 0, back = 0 }
    tbl.bank[key] = b
    b[field] = b[field] + copper
    tbl.flow = tbl.flow or {}
    table.insert(tbl.flow, { key = key, what = field, c = copper, at = time and time() or 0 })
    while #tbl.flow > 60 do table.remove(tbl.flow, 1) end
    if key == tbl.host then
        b.paid, b.back = b.inn, b.out
    end
end

function PK.Balance(b)
    if not b then return 0 end
    return (b.out - b.back) - (b.inn - b.paid)
end

local function tally(tbl, key, field, chips)
    if PK.IsBot(key) then return end
    tbl.res = tbl.res or {}
    local r = tbl.res[key] or { inn = 0, out = 0, free = 0 }
    tbl.res[key] = r
    r[field] = r[field] + chips
end

local function charge(tbl, seat)
    tally(tbl, seat.key, "inn", tbl.buyin)
    if not tbl.value or PK.IsBot(seat.key) then return end
    PK._money(tbl, seat.key, "inn", tbl.buyin * tbl.value)
    local b = tbl.bank[seat.key]
    seat.unpaid = b.paid < b.inn or nil
end

local function cashOut(tbl, seat)
    if seat.stack > 0 then tally(tbl, seat.key, "out", seat.stack) end
    if tbl.value and seat.stack > 0 then PK._money(tbl, seat.key, "out", seat.stack * tbl.value) end
    seat.stack = 0
end

function PK._seatOf(tbl, key)
    for _, s in ipairs(tbl.seats) do
        if s.key == key then return s end
    end
    return nil
end

function PK._sit(tbl, key, seatNo)
    if tbl.state == "closed" or PK._seatOf(tbl, key) or #tbl.seats >= tbl.max then return false end
    local taken = {}
    for _, s in ipairs(tbl.seats) do taken[s.seat] = true end
    seatNo = tonumber(seatNo)
    if not seatNo or taken[seatNo] or seatNo < 1 or seatNo > tbl.max then
        seatNo = nil
        for i = 1, tbl.max do
            if not taken[i] then
                seatNo = i
                break
            end
        end
    end
    if not seatNo then return false end
    local kept = tbl.parked and tbl.parked[key]
    local seat = { seat = seatNo, key = key, stack = kept or tbl.buyin, miss = 0 }
    tbl.seats[#tbl.seats + 1] = seat
    if kept then tbl.parked[key] = nil else charge(tbl, seat) end
    table.sort(tbl.seats, function(a, b) return a.seat < b.seat end)
    return seatNo
end

function PK._taking(tbl, key)
    for _, s in ipairs(tbl.seats) do
        if s.taker == key then return s end
    end
    return nil
end

function PK._botFor(tbl, want, busy)
    local pick
    for k = #tbl.seats, 1, -1 do
        local st = tbl.seats[k]
        if PK.IsBot(st.key) and not st.taker then
            if st.seat == want then return st end
            if not pick or (busy(tbl, pick.key) and not busy(tbl, st.key)) then pick = st end
        end
    end
    return pick
end

local function inHand(tbl, key)
    local hand = tbl._hand
    if not hand or tbl.phase == "done" then return nil end
    for i, p in ipairs(hand.players) do
        if p.key == key then return i, p end
    end
    return nil
end

function PK._fillBot(tbl, seatNo)
    if tbl.value or tbl.state == "closed" or #tbl.seats >= tbl.max then return false end
    local used = {}
    for _, st in ipairs(tbl.seats) do used[st.key] = true end
    for _, name in ipairs(PK.BotOrder()) do
        if not used["*" .. name] then return PK._sit(tbl, "*" .. name, seatNo) and true or false end
    end
    return false
end

local function park(tbl, seat)
    tbl.parked = tbl.parked or {}
    tbl.parked[seat.key] = seat.stack
    tbl.gone = tbl.gone or {}
    tbl.gone[seat.key] = true
    PK._fillBot(tbl, seat.seat)
end

local function unpark(tbl)
    for key, stack in pairs(tbl.parked or {}) do
        cashOut(tbl, { key = key, stack = stack })
        PK:_settle(tbl, key)
    end
    tbl.parked = nil
end
PK._unpark = unpark

function PK._stand(tbl, key, keep)
    local seat = PK._seatOf(tbl, key)
    if not seat then return false end
    keep = keep and not PK.IsBot(key) and seat.stack > 0 or nil
    if inHand(tbl, key) then
        seat.leaving, seat.park = true, keep
        return "later"
    end
    for i, s in ipairs(tbl.seats) do
        if s == seat then table.remove(tbl.seats, i) end
    end
    if keep then
        park(tbl, seat)
        return true
    end
    cashOut(tbl, seat)
    PK:_settle(tbl, key)
    tbl.gone = tbl.gone or {}
    tbl.gone[key] = true
    return true
end

local function holeText(cards)
    return table.concat(cards, " ")
end

local function buildView(tbl)
    local out = {}
    for _, f in ipairs({ "id", "n", "host", "variant", "limit", "sb", "bb", "buyin", "max", "where", "state", "at",
        "handNo", "button", "phase", "commit", "result", "reveal", "value", "turn", "every", "ranked", "ep", "tb",
        "from", "moved", "handoff" }) do
        out[f] = tbl[f]
    end
    out.seats = {}
    for i, s in ipairs(tbl.seats) do
        out.seats[i] = { seat = s.seat, key = s.key, stack = s.stack, sitout = s.sitout, leaving = s.leaving,
            taker = s.taker, rebuys = s.rebuys, unpaid = s.unpaid, mv = s.mv }
    end
    if tbl.parked and next(tbl.parked) then
        out.parked = {}
        for k, v in pairs(tbl.parked) do out.parked[k] = v end
    end
    if tbl.flow then
        out.flow = {}
        for k = math.max(1, #tbl.flow - 19), #tbl.flow do out.flow[#out.flow + 1] = tbl.flow[k] end
    end
    if tbl.bank then
        out.bank = {}
        for k, b in pairs(tbl.bank) do out.bank[k] = { inn = b.inn, paid = b.paid, out = b.out, back = b.back } end
    end
    if tbl.deadline then out.left = math.max(0, math.floor(tbl.deadline - now() + 0.5)) end
    if tbl.vote then
        local v = tbl.vote
        out.vote = { sb = v.sb, bb = v.bb, yes = v.yes, no = v.no, passed = v.passed,
            left = math.max(0, math.floor(v.ends - now() + 0.5)) }
    end
    local hand = tbl._hand
    if hand then
        local h = { variant = hand.variant, limit = hand.limit, sb = hand.sb, bb = hand.bb, street = hand.street,
            current = hand.current, minRaise = hand.minRaise, raises = hand.raises, fullRaises = hand.fullRaises,
            toAct = hand.toAct, button = hand.button, board = hand.board, log = hand.log, players = {},
            sbIndex = hand.sbIndex, bbIndex = hand.bbIndex }
        for i, p in ipairs(hand.players) do
            h.players[i] = { key = p.key, seat = p.seat, stack = p.stack, bet = p.bet, total = p.total,
                folded = p.folded or p.prefold, allin = p.allin, acted = p.acted, seen = p.seen, last = p.last,
                drew = p.drew, shown = p.shown, won = p.won, best = p.best, detail = p.detail, cards = #p.hole }
        end
        out.hand = h
    end
    return out
end
PK._view = buildView

PK.lanes = {}
PK.BUSY_SECONDS = 20
PK.LAG_CAP = 20

local function turnOf(tbl)
    local hand = tbl._hand
    if not hand or not hand.toAct or (tbl.phase ~= "bet" and tbl.phase ~= "draw") then return nil end
    return hand.players[hand.toAct].key, tbl.handNo .. ":" .. #hand.log
end

function PK:_push(tbl, channel, target)
    local lane = PK.lanes[tbl.id] or { wants = {}, seq = 0 }
    PK.lanes[tbl.id] = lane
    local slot = channel .. ":" .. (target or "")
    if not lane.wants[slot] then
        lane.seq = lane.seq + 1
        lane.wants[slot] = { channel = channel, target = target, seq = lane.seq }
    end
    self:_pump(tbl)
    return true
end

function PK:_pump(tbl)
    local lane = PK.lanes[tbl.id]
    if not lane then return end
    if lane.busy and now() - lane.busy < PK.BUSY_SECONDS then return end
    lane.busy = nil
    local acting, sig = turnOf(tbl)
    local pick, slot
    for k, w in pairs(lane.wants) do
        if w.target and w.target == acting then
            pick, slot = w, k
            break
        end
        if not pick or w.seq < pick.seq then pick, slot = w, k end
    end
    if not pick then
        PK.lanes[tbl.id] = nil
        return
    end
    lane.wants[slot] = nil
    local turn = pick.target and pick.target == acting and sig or nil
    local built = now()
    lane.busy = built
    local ok = ns.Comm:Send("PK_STATE", buildView(tbl), pick.channel, pick.target, "ALERT", function()
        if PK.lanes[tbl.id] ~= lane then return end
        lane.busy = nil
        if turn and select(2, turnOf(tbl)) == turn and tbl.stretched ~= turn and tbl.deadline then
            tbl.stretched = turn
            tbl.deadline = tbl.deadline + math.min(PK.LAG_CAP, now() - built)
        end
        PK:_pump(tbl)
    end)
    if not ok then
        lane.busy = nil
        return self:_pump(tbl)
    end
end

function PK:Broadcast(tbl)
    if tbl.host == me() then PK._book(tbl) end
    local view = buildView(tbl)
    self.tables[tbl.id] = view
    view.seenAt = now()
    if tbl.where == "solo" then
        view.leftAt = now()
        ns:Fire("POKER_CHANGED", view)
        return
    end
    if tbl.where == "guild" then
        local acting = turnOf(tbl)
        local order = {}
        for _, s in ipairs(tbl.seats) do
            if s.key ~= me() and not PK.IsBot(s.key) then
                table.insert(order, s.key == acting and 1 or #order + 1, s.key)
            end
            if s.taker and s.taker ~= me() then order[#order + 1] = s.taker end
        end
        for _, key in ipairs(order) do self:_push(tbl, "WHISPER", key) end
        for key in pairs(tbl.gone or {}) do
            if not PK.IsBot(key) then self:_push(tbl, "WHISPER", key) end
        end
        tbl.gone = nil
        local sign = table.concat({ #tbl.seats, tbl.state, tbl.max }, ":")
        local ch = channelFor(tbl)
        if ch and (sign ~= tbl.listed or now() - (tbl.listedAt or 0) > PK.LIST_SECONDS) then
            tbl.listed, tbl.listedAt = sign, now()
            local list = {}
            for _, f in ipairs({ "id", "n", "host", "variant", "limit", "sb", "bb", "buyin", "max", "where", "state",
                "at", "seats", "value", "turn", "every", "ranked", "from", "moved" }) do
                list[f] = view[f]
            end
            list.list = true
            ns.Comm:Send("PK_STATE", list, ch, nil, "NORMAL")
        end
    else
        local ch = channelFor(tbl)
        if ch then self:_push(tbl, ch) end
    end
    view.leftAt = now()
    ns:Fire("POKER_CHANGED", view)
end

local sendHole

function PK._resendHole(tbl, i)
    local p = tbl._hand and tbl._hand.players[i]
    if not p or PK.IsBot(p.key) then return end
    local dealt = {}
    for c, pos in ipairs(tbl._plan and tbl._plan.holes[i] or {}) do dealt[c] = tbl._deck[pos] end
    local copy = {}
    for c, card in ipairs(p.hole) do copy[c] = card end
    sendHole(tbl, p.key, copy, #dealt > 0 and holeText(dealt) or nil)
end

function sendHole(tbl, key, cards, first)
    if PK.IsBot(key) then return end
    if key == me() then
        PK.holes[tbl.id] = { hand = tbl.handNo, cards = cards, first = PK.holes[tbl.id] and
            PK.holes[tbl.id].hand == tbl.handNo and PK.holes[tbl.id].first or first }
        return
    end
    ns.Comm:Send("PK_HOLE", { id = tbl.id, h = tbl.handNo, c = holeText(cards), f = first }, "WHISPER", key, "ALERT")
end

local function randomSalt()
    return tostring(math.random(1, 2147483646)) .. tostring(math.random(1, 2147483646))
end

local function eligible(tbl)
    local out = {}
    for _, s in ipairs(tbl.seats) do
        if s.stack > 0 and not s.sitout and not s.leaving and not s.unpaid then out[#out + 1] = s end
    end
    return out
end

function PK._ready(tbl)
    if tbl.state == "open" and tbl.autostart and not tbl.paused and not tbl.phase and #eligible(tbl) >= 2 then
        tbl.phase, tbl.deadline = "starting", now() + PK.NEXT_SECONDS
    end
end

PK.VOTE_SECONDS = 30
PK.MAX_BB = 100000

local function raiseBlinds(tbl)
    if tbl.bb * 2 > PK.MAX_BB then return false end
    tbl.sb, tbl.bb = tbl.sb * 2, tbl.bb * 2
    tbl.level = (tbl.level or 0) + 1
    return true
end

function PK._votes(tbl)
    local v = tbl.vote
    if not v then return 0, 0, 0 end
    local yes, no, total = 0, 0, 0
    for _, s in ipairs(tbl.seats) do
        total = total + 1
        if v.yes[s.key] then yes = yes + 1 elseif v.no[s.key] then no = no + 1 end
    end
    return yes, no, total
end

local function countVote(tbl)
    local v = tbl.vote
    if not v then return end
    local yes, no, total = PK._votes(tbl)
    if yes * 2 > total then
        v.passed = true
    elseif no * 2 >= total or now() >= v.ends then
        tbl.vote = nil
    end
end

function PK:_begin(tbl)
    if tbl.vote and tbl.vote.passed then
        tbl.vote = nil
        raiseBlinds(tbl)
    elseif tbl.every and tbl.handNo > 0 and tbl.handNo % tbl.every == 0 then
        raiseBlinds(tbl)
    end
    local seats = eligible(tbl)
    if #seats < 2 then
        tbl.phase, tbl._hand, tbl.deadline = nil, nil, nil
        tbl.state = "open"
        return false
    end
    local buttonIndex = 1
    for i, s in ipairs(seats) do
        if s.seat > (tbl.button or 0) then
            buttonIndex = i
            break
        end
    end
    tbl.button = seats[buttonIndex].seat
    local players = {}
    for i, s in ipairs(seats) do players[i] = { key = s.key, seat = s.seat, stack = s.stack } end
    tbl._hand = PK.NewHand({ variant = tbl.variant, limit = tbl.limit, sb = tbl.sb, bb = tbl.bb, players = players,
        button = buttonIndex })
    tbl.handNo = tbl.handNo + 1
    tbl.state, tbl.phase, tbl.result, tbl.reveal = "playing", "shuffle", nil, nil
    tbl._seed = randomSalt() .. "-" .. tbl.handNo .. "-" .. math.floor(now() * 1000)
    tbl.commit = PK.Hash(tbl._seed)
    tbl._salts = { [me()] = randomSalt() }
    for _, p in ipairs(players) do
        if PK.IsBot(p.key) then tbl._salts[p.key] = randomSalt() end
    end
    tbl.deadline = now() + PK.SALT_SECONDS
    return true
end

local function saltsIn(tbl)
    for _, p in ipairs(tbl._hand.players) do
        if not tbl._salts[p.key] then return false end
    end
    return true
end

local function setDeadline(tbl)
    local hand = tbl._hand
    tbl.deadline = hand.toAct and (now() + (tbl.turn or PK.ACT_SECONDS)) or nil
    local p = hand.toAct and hand.players[hand.toAct]
    tbl.botAt = p and PK.IsBot(p.key) and (now() + 1 + math.random() * 1.5) or nil
end

local function dealBoard(tbl)
    local hand = tbl._hand
    local base = tbl._plan.next
    if not PK.VARIANTS[hand.variant].board then return end
    local upto = ({ flop = 3, turn = 4, river = 5 })[hand.street] or 0
    for k = #hand.board + 1, upto do hand.board[k] = tbl._deck[base + k - 1] end
end

local function finish(tbl, showdown)
    local hand = tbl._hand
    local scores, names, details, made = {}, {}, {}, {}
    if showdown then
        if PK.VARIANTS[hand.variant].board then
            for k = #hand.board + 1, 5 do hand.board[k] = tbl._deck[tbl._plan.next + k - 1] end
        end
        for i, p in ipairs(hand.players) do
            if not p.folded then
                local score, _, cat, kick = PK.Best(hand.variant, p.hole, hand.board)
                scores[i], names[i], details[i] = score, PK.HandTitle(cat, kick), PK.HandName(cat, kick)
                made[i] = { cat, kick }
                p.shown, p.best, p.detail = holeText(p.hole), names[i], details[i]
            end
        end
    end
    local won = PK.Settle(hand, showdown and scores or nil)
    for i, m in pairs(made) do
        if won[i] > 0 then
            local kicker = PK.Kicker(m, made, won)
            if kicker then details[i] = details[i] .. " (" .. kicker .. " kicker)" end
        end
    end
    local lines = {}
    local free = false
    if not tbl.value and PK:AiOff() then
        for _, p in ipairs(hand.players) do
            if PK.IsBot(p.key) then free = true end
        end
    end
    for i, p in ipairs(hand.players) do
        local seat = PK._seatOf(tbl, p.key)
        if seat then
            if free then tally(tbl, p.key, "free", p.stack - seat.stack) end
            seat.stack = p.stack
        end
        if won[i] > 0 then lines[#lines + 1] = { key = p.key, won = won[i], best = names[i], detail = details[i] } end
    end
    tbl.result = lines
    tbl.reveal = { seed = tbl._seed, salts = tbl._salts }
    tbl.phase = "done"
    tbl.deadline = now() + PK.NEXT_SECONDS
    for _, s in ipairs(tbl.seats) do
        if s.stack <= 0 and not s.leaving then s.sitout = true end
    end
end

local function progress(tbl)
    local hand = tbl._hand
    for _ = 1, 10 do
        if hand.toAct and not hand.streetOver then break end
        local r = PK.Advance(hand)
        if r == "over" then return finish(tbl, false) end
        if r == "showdown" then return finish(tbl, true) end
        tbl.phase = r == "draw" and "draw" or "bet"
        dealBoard(tbl)
    end
    setDeadline(tbl)
end

function PK:_deal(tbl)
    local hand = tbl._hand
    local order = {}
    for i, p in ipairs(hand.players) do order[i] = p.key end
    tbl._deck = PK.Shuffle(PK.SeedText(tbl._seed, tbl._salts, order))
    tbl._plan = PK.DealPlan(hand.variant, #order)
    tbl._pointer = tbl._plan.next
    for i, p in ipairs(hand.players) do
        for c, pos in ipairs(tbl._plan.holes[i]) do p.hole[c] = tbl._deck[pos] end
        local copy = {}
        for c, card in ipairs(p.hole) do copy[c] = card end
        sendHole(tbl, p.key, copy, holeText(copy))
    end
    PK.PostBlinds(hand)
    tbl.phase = "bet"
    if not hand.toAct then hand.streetOver = true end
    progress(tbl)
end

local function hosting(id)
    local tbl = PK.hosted[id]
    if tbl and tbl.host == me() then return tbl end
    return nil
end

function PK:_apply(tbl, key, op, d, auto)
    local hand = tbl._hand
    local seat = PK._seatOf(tbl, key)
    if op == "salt" then
        if tbl.phase == "shuffle" and inHand(tbl, key) and not tbl._salts[key] and type(d.s) == "string" then
            tbl._salts[key] = d.s:sub(1, 40)
            if saltsIn(tbl) then self:_deal(tbl) end
            return true
        end
        return false
    end
    if op == "trade" then
        local g = tonumber(d.g)
        if not seat or type(d.from) ~= "string" or not PK._seatOf(tbl, d.from) or not g or g <= 0 then return false end
        PK._logTrade(tbl, d.from, key, math.min(g, 1e10))
        return true
    end
    if op == "deposit" then
        local g, row = tonumber(d.g), tbl.bank and tbl.bank[key]
        if not tbl.value or not row or not g or g <= 0 or row.paid >= row.inn then return false end
        PK._money(tbl, key, "paid", math.min(g, row.inn - row.paid))
        tbl.flow[#tbl.flow].what = "deposit"
        if seat and row.paid >= row.inn then seat.unpaid = nil end
        PK._ready(tbl)
        return true
    end
    if op == "vote" then
        if not seat or not tbl.vote or tbl.vote.passed then return false end
        tbl.vote.yes[key], tbl.vote.no[key] = d.y and true or nil, (not d.y) and true or nil
        countVote(tbl)
        return true
    elseif op == "propose" then
        if key ~= tbl.host or tbl.vote or tbl.ranked or tbl.bb * 2 > PK.MAX_BB then return false end
        tbl.vote = { sb = tbl.sb * 2, bb = tbl.bb * 2, yes = { [key] = seat and true or nil }, no = {},
            ends = now() + PK.VOTE_SECONDS }
        countVote(tbl)
        return true
    end
    if op == "sit" then
        if PK._seatOf(tbl, key) or PK._taking(tbl, key) then return false end
        if tbl.ranked and not tbl.value and not (tbl.parked and tbl.parked[key]) and PK._walletKnown(key)
            and PK:Free(key, tbl) < tbl.buyin then
            return false
        end
        local want = tonumber(d.seat)
        if #tbl.seats >= tbl.max then
            local bot = PK._botFor(tbl, want, inHand)
            if not bot then return false end
            if tbl.phase == "shuffle" and inHand(tbl, bot.key) then
                return PK._swapIn(tbl, bot, key)
            end
            if inHand(tbl, bot.key) then
                bot.leaving, bot.taker = true, key
                return true
            end
            want = bot.seat
            PK._stand(tbl, bot.key)
        end
        if not PK._sit(tbl, key, want) then return false end
        PK._ready(tbl)
        return true
    elseif op == "stand" then
        return PK._stand(tbl, key) and true or false
    elseif op == "sitout" then
        if not seat then return false end
        seat.sitout = d.on and true or nil
        if not seat.sitout then seat.miss = 0 end
        return true
    elseif op == "rebuy" then
        if not seat or seat.stack > 0 or inHand(tbl, key) then return false end
        if tbl.ranked and not tbl.value and PK._walletKnown(key) and PK:Free(key, tbl) < tbl.buyin then return false end
        seat.stack, seat.sitout, seat.miss = tbl.buyin, nil, 0
        seat.rebuys = (seat.rebuys or 0) + 1
        charge(tbl, seat)
        PK._ready(tbl)
        return true
    end
    if not hand or (tbl.phase ~= "bet" and tbl.phase ~= "draw") then return false end
    local i = inHand(tbl, key)
    if op == "hole" then
        local p = i and hand.players[i]
        if not p or #p.hole == 0 then return false end
        PK._resendHole(tbl, i)
        return false
    end
    if op == "away" then
        if not i or hand.toAct ~= i or auto then return false end
        return self:_auto(tbl, true)
    end
    if op == "prefold" then
        local p = i and hand.players[i]
        if not p or p.folded or p.allin or p.prefold or tbl.phase ~= "bet" then return false end
        if hand.toAct == i then return self:_apply(tbl, key, "fold", {}, auto) end
        p.prefold = true
        return true
    end
    if not i or hand.toAct ~= i then return false end
    if d.t ~= nil and (d.h ~= tbl.handNo or d.t ~= #hand.log) then return false end
    local ok
    if op == "draw" then
        local list = {}
        for k in tostring(d.d or ""):gmatch("%d+") do list[#list + 1] = tonumber(k) end
        local pointer
        ok, pointer = PK.Draw(hand, i, list, tbl._deck, tbl._pointer)
        if ok then
            tbl._pointer = pointer
            if #list > 0 then
                local copy = {}
                for c, card in ipairs(hand.players[i].hole) do copy[c] = card end
                sendHole(tbl, key, copy)
            end
        end
    else
        ok = PK.Act(hand, i, op, d.n)
    end
    if not ok then return false end
    if seat and not auto then seat.miss = 0 end
    progress(tbl)
    if op == "raise" then PK._botPrefolds(tbl) end
    local next = tbl.phase == "bet" and tbl._hand and tbl._hand.toAct
    local q = next and tbl._hand.players[next]
    if q and q.prefold then self:_apply(tbl, q.key, "fold", {}, true) end
    return true
end

function PK._botPrefolds(tbl, rand)
    rand = rand or math.random
    local hand = tbl._hand
    if not hand or tbl.phase ~= "bet" then return end
    local alive = 0
    for _, q in ipairs(hand.players) do
        if not q.folded and not q.prefold then alive = alive + 1 end
    end
    for j, q in ipairs(hand.players) do
        if PK.IsBot(q.key) and j ~= hand.toAct and not q.folded and not q.allin and not q.prefold
            and (q.bet or 0) < hand.current and alive > 2 then
            local toCall = math.min(q.stack, hand.current - (q.bet or 0))
            local pot = PK.Pot(hand)
            local odds = toCall / math.max(1, pot + toCall)
            local eq = PK.Equity(hand.variant, q.hole, hand.board, math.min(5, alive - 1), 40, rand)
            if eq < odds - 0.08 and rand(1, 100) <= 60 then
                q.prefold = true
                alive = alive - 1
            end
        end
    end
end

function PK._swapIn(tbl, bot, key)
    local _, p = inHand(tbl, bot.key)
    if not p or tbl.state == "closed" then return false end
    for k, s in ipairs(tbl.seats) do
        if s == bot then table.remove(tbl.seats, k) end
    end
    cashOut(tbl, bot)
    PK:_settle(tbl, bot.key)
    tbl.gone = tbl.gone or {}
    tbl.gone[bot.key] = true
    tbl._salts[bot.key] = nil
    PK._sit(tbl, key, bot.seat)
    local seat = PK._seatOf(tbl, key)
    p.key, p.stack = key, seat.stack
    return true
end

function PK:_bot(tbl)
    local hand = tbl._hand
    local i = hand and hand.toAct
    local p = i and hand.players[i]
    if not p or not PK.IsBot(p.key) then return false end
    local seat = PK._seatOf(tbl, p.key)
    if seat and seat.taker then return self:_auto(tbl) end
    if tbl.phase == "draw" then
        local list = PK.BotDiscards(p.hole)
        local text = {}
        for k, n in ipairs(list) do text[k] = tostring(n) end
        return self:_apply(tbl, p.key, "draw", { d = table.concat(text, " ") }, true)
    end
    local op, amount = PK.BotChoice(PK.BotView(hand, i), i, p.hole)
    if not op then return self:_auto(tbl) end
    return self:_apply(tbl, p.key, op, { n = amount }, true)
end

function PK:AddBots(id, n)
    local tbl = hosting(id)
    if not tbl or tbl.value then return 0 end
    local used = {}
    for _, st in ipairs(tbl.seats) do used[st.key] = true end
    local added = 0
    for _, name in ipairs(PK.BotOrder()) do
        if added >= (n or tbl.max) or #tbl.seats >= tbl.max then break end
        if not used["*" .. name] and PK._sit(tbl, "*" .. name, PK._openSeat(tbl)) then added = added + 1 end
    end
    if added > 0 then
        PK._ready(tbl)
        self:Broadcast(tbl)
    end
    return added
end

function PK:RemoveBots(id)
    local tbl = hosting(id)
    if not tbl then return 0 end
    local n = 0
    for k = #tbl.seats, 1, -1 do
        local st = tbl.seats[k]
        if PK.IsBot(st.key) and not st.taker then
            if PK._stand(tbl, st.key) == "later" then
                local _, p = inHand(tbl, st.key)
                if p and not p.folded and not p.allin and tbl.phase == "bet" then p.prefold = true end
            end
            n = n + 1
        end
    end
    local hand = tbl._hand
    local q = tbl.phase == "bet" and hand and hand.toAct and hand.players[hand.toAct]
    if q and q.prefold then self:_apply(tbl, q.key, "fold", {}, true) end
    if n > 0 then self:Broadcast(tbl) end
    return n
end

function PK:_auto(tbl, fold)
    local hand = tbl._hand
    local i = hand and hand.toAct
    local p = i and hand.players[i]
    if not p then return false end
    local seat = PK._seatOf(tbl, p.key)
    if seat and not PK.IsBot(p.key) then seat.miss = (seat.miss or 0) + 1 end
    local ok
    if tbl.phase == "draw" then
        ok = self:_apply(tbl, p.key, "draw", {}, true)
    else
        local legal = PK.Legal(hand, i)
        ok = self:_apply(tbl, p.key, (legal and legal.check and not fold) and "check" or "fold", {}, true)
    end
    if seat and (seat.miss or 0) >= PK.MISSES_TO_STAND then PK._stand(tbl, p.key, true) end
    return ok
end

local function cleanup(tbl)
    local takers = {}
    for k = #tbl.seats, 1, -1 do
        if tbl.seats[k].leaving then
            tbl.gone = tbl.gone or {}
            local seat = table.remove(tbl.seats, k)
            tbl.gone[seat.key] = true
            if seat.park and seat.stack > 0 then
                takers[#takers + 1] = seat
            else
                seat.park = nil
                cashOut(tbl, seat)
                PK:_settle(tbl, seat.key)
                if seat.taker then takers[#takers + 1] = seat end
            end
        end
    end
    for _, seat in ipairs(takers) do
        if seat.park then park(tbl, seat) else PK._sit(tbl, seat.taker, seat.seat) end
    end
end

function PK:_tick(tbl)
    if tbl.state == "closed" then return false end
    if tbl.moving then
        if now() - tbl.moving.at >= PK.MOVE_WAIT then self:_handOff(tbl) end
        return false
    end
    local changed = false
    if tbl.vote and not tbl.vote.passed and now() >= tbl.vote.ends then
        tbl.vote = nil
        changed = true
    end
    local hand = tbl._hand
    if tbl.phase == "shuffle" and tbl.deadline and now() >= tbl.deadline then
        for _, p in ipairs(hand.players) do tbl._salts[p.key] = tbl._salts[p.key] or "" end
        self:_deal(tbl)
        changed = true
    elseif (tbl.phase == "bet" or tbl.phase == "draw") and hand and hand.toAct and tbl.botAt
        and PK.IsBot(hand.players[hand.toAct].key) then
        if now() >= tbl.botAt then
            tbl.botAt = nil
            changed = self:_bot(tbl) or changed
        end
    elseif (tbl.phase == "bet" or tbl.phase == "draw") and hand and hand.toAct then
        local seat = PK._seatOf(tbl, hand.players[hand.toAct].key)
        if (seat and (seat.leaving or seat.sitout)) or (tbl.deadline and now() >= tbl.deadline + PK.GRACE_SECONDS) then
            changed = self:_auto(tbl) or changed
        end
    elseif tbl.handoff and tbl.phase ~= "shuffle" and tbl.phase ~= "bet" and tbl.phase ~= "draw" then
        cleanup(tbl)
        return self:_handOff(tbl)
    elseif (tbl.phase == "done" or tbl.phase == "starting") and tbl.deadline and now() >= tbl.deadline then
        cleanup(tbl)
        if not tbl.paused then self:_begin(tbl) else tbl.phase, tbl.deadline, tbl.state = nil, nil, "open" end
        changed = true
    end
    if tbl.where ~= "solo" and now() - (tbl.sentAt or 0) > PK.KEEP_SECONDS then changed = true end
    if changed then
        tbl.sentAt = now()
        self:Broadcast(tbl)
    end
    return changed
end

local function ensureTicker()
    if PK.ticker or not C_Timer then return end
    PK.lastBeat = now()
    PK.ticker = C_Timer.NewTicker(1, function()
        if now() - (PK.lastBeat or now()) >= PK.GAP_SECONDS then PK.gapAt = now() end
        PK.lastBeat = now()
        local any = false
        for _, tbl in pairs(PK.hosted) do
            if tbl.state ~= "closed" then
                any = true
                PK:_tick(tbl)
            end
        end
        if not any and PK.ticker then
            PK.ticker:Cancel()
            PK.ticker = nil
        end
    end)
end

function PK:Mine()
    local key = me()
    for _, view in pairs(self.tables) do
        if view.state ~= "closed" then
            if view.host == key then return view end
            for _, s in ipairs(view.seats or {}) do
                if s.key == key then return view end
            end
        end
    end
    return nil
end

function PK:List()
    local out = {}
    local t = now()
    for _, view in pairs(self.tables) do
        local fresh = view.host == me() or view.where == "group" or (t - (view.seenAt or 0)) < 180
        if view.state ~= "closed" and fresh then out[#out + 1] = view end
    end
    table.sort(out, function(a, b) return (a.at or 0) > (b.at or 0) end)
    return out
end

function PK:Host(opts)
    if self:Mine() then
        ns:Print("Already at a poker table")
        return nil
    end
    ns.char = ns.char or {}
    ns.char.pkCount = (ns.char.pkCount or 0) + 1
    opts.at = ns.Ledger and ns.Ledger:Now() or time()
    local tbl = PK._newTable(me(), ns.char.pkCount, opts)
    if tbl.where == "group" and not groupChannel() then tbl.where = "solo" end
    tbl.autostart = true
    if opts.announce == nil then tbl.announce = self:Announces() else tbl.announce = opts.announce and true or nil end
    self.hosted[tbl.id] = tbl
    if opts.seat ~= false then PK._sit(tbl, me()) end
    if (tonumber(opts.ai) or 0) > 0 then
        local used = 0
        for _, name in ipairs(PK.BotOrder()) do
            if used >= opts.ai or #tbl.seats >= tbl.max then break end
            if PK._sit(tbl, "*" .. name, PK._openSeat(tbl)) then used = used + 1 end
        end
        PK._ready(tbl)
    end
    tbl.sentAt = now()
    self:Broadcast(tbl)
    ensureTicker()
    PK:_announce(tbl)
    return self.tables[tbl.id]
end

function PK:Close(id)
    local tbl = hosting(id)
    if not tbl then return false end
    tbl.state, tbl.phase, tbl.deadline = "closed", nil, nil
    for _, seat in ipairs(tbl.seats) do cashOut(tbl, seat) end
    unpark(tbl)
    self:Broadcast(tbl)
    self.hosted[id] = nil
    PK:_announceResults(tbl)
    self:_record(tbl)
    return true
end

local shortName

function PK.Successor(view, skip)
    local seats = type(view.seats) == "table" and view.seats or {}
    local max = tonumber(view.max) or 9
    local hostSeat = 0
    for _, s in ipairs(seats) do
        if s.key == view.host then hostSeat = tonumber(s.seat) or 0 end
    end
    local others = 0
    for _, s in ipairs(seats) do
        if s.key ~= view.host and not s.leaving then others = others + 1 end
    end
    if others < 2 then return nil end
    local best, bestD
    for _, s in ipairs(seats) do
        if type(s.key) == "string" and s.key ~= view.host and not PK.IsBot(s.key) and s.mv and not s.leaving
            and not (skip and skip[s.key]) then
            local d = ((tonumber(s.seat) or 0) - hostSeat - 1) % math.max(1, max)
            if not bestD or d < bestD or (d == bestD and s.key < best) then best, bestD = s.key, d end
        end
    end
    return best
end

function PK.CanHandOff(view)
    return view ~= nil and view.where ~= "solo" and not view.value and view.state ~= "closed"
        and PK.Successor(view) ~= nil
end

function PK:HandOff(id)
    local tbl = hosting(id)
    if not tbl or tbl.moving or not PK.CanHandOff(tbl) then return false end
    if tbl.phase == "shuffle" or tbl.phase == "bet" or tbl.phase == "draw" then
        tbl.handoff = true
        tbl.sentAt = now()
        self:Broadcast(tbl)
        return "later"
    end
    cleanup(tbl)
    return self:_handOff(tbl)
end

function PK:_handOff(tbl)
    local tried = tbl.moving and tbl.moving.tried or {}
    if tbl.moving then tried[tbl.moving.to] = true end
    tbl.moving, tbl._hand, tbl.phase, tbl.deadline = nil, nil, nil, nil
    unpark(tbl)
    local seat = PK._seatOf(tbl, me())
    if seat then
        for i, s in ipairs(tbl.seats) do
            if s == seat then table.remove(tbl.seats, i) end
        end
        cashOut(tbl, seat)
        PK:_settle(tbl, seat.key)
    end
    local key = PK.Successor(tbl, tried)
    if not key then
        tbl.handoff = nil
        return self:Close(tbl.id)
    end
    tbl.paused, tbl.state, tbl.handoff = true, "open", true
    local seats = {}
    for i, s in ipairs(tbl.seats) do
        seats[i] = { seat = s.seat, key = s.key, stack = s.stack, sitout = s.sitout, rebuys = s.rebuys, mv = s.mv }
    end
    local res = {}
    for k, r in pairs(tbl.res or {}) do res[k] = { inn = r.inn, out = r.out, free = r.free } end
    ns.Comm:Send("PK_MOVE", { id = tbl.id, tb = tbl.tb or tbl.id, seats = seats, res = res, settled = tbl.settled,
        announce = tbl.announce and 1 or nil, handNo = tbl.handNo, button = tbl.button, sb = tbl.sb, bb = tbl.bb },
        "WHISPER", key, "ALERT")
    tbl.moving = { to = key, at = now(), tried = tried }
    tbl.sentAt = now()
    self:Broadcast(tbl)
    return true
end

local function tableFrom(view, d)
    local where = view.where
    if where == "group" and not groupChannel() then return nil end
    if where == "guild" and not (IsInGuild and IsInGuild()) then return nil end
    ns.char = ns.char or {}
    local tbl = PK._newTable(me(), (ns.char.pkCount or 0) + 1, { variant = view.variant, limit = view.limit,
        sb = view.sb, bb = view.bb, buyin = view.buyin, max = view.max, where = where, turn = view.turn,
        ranked = view.ranked, every = view.every, at = view.at })
    d = d or {}
    tbl.bb = clampInt(d.bb or view.bb, 2, PK.MAX_BB, tbl.bb)
    tbl.sb = clampInt(d.sb or view.sb, 1, tbl.bb, tbl.sb)
    tbl.handNo = clampInt(d.handNo or view.handNo, 0, 1000000, 0)
    tbl.button = clampInt(d.button or view.button, 0, tbl.max, 0)
    local tb = d.tb or view.tb
    tbl.tb = (type(tb) == "string" and #tb <= 60) and tb or view.id
    tbl.from = view.id
    tbl.autostart = true
    tbl.res = {}
    return tbl
end

local function fillSeats(tbl, list, known)
    local used, keys = {}, {}
    for _, s in ipairs(type(list) == "table" and list or {}) do
        if type(s) == "table" and type(s.key) == "string" and known[s.key] and not keys[s.key]
            and #tbl.seats < tbl.max then
            local no = clampInt(s.seat, 1, tbl.max, 1)
            if used[no] then
                for k = 1, tbl.max do
                    if not used[k] then
                        no = k
                        break
                    end
                end
            end
            local stack = clampInt(s.stack, 0, PK.MAX_CHIPS, 0)
            used[no], keys[s.key] = true, true
            tbl.seats[#tbl.seats + 1] = { seat = no, key = s.key, stack = stack, miss = 0,
                rebuys = s.rebuys and clampInt(s.rebuys, 0, 1000, 0) or nil, mv = s.mv and true or nil,
                sitout = (s.sitout or stack <= 0) and true or nil }
        end
    end
    table.sort(tbl.seats, function(a, b) return a.seat < b.seat end)
end

local function hostOthers()
    for _, other in pairs(PK.hosted) do
        if other.state ~= "closed" then return true end
    end
    return false
end

function PK:_adopt(tbl, oldId, oldHost, tell)
    ns.char.pkCount = tbl.n
    self.hosted[tbl.id] = tbl
    self.moved[oldId] = tbl.id
    self.tables[oldId] = nil
    if self.pending and self.pending.id == oldId then self.pending = nil end
    if tell then tbl.gone = { [oldHost] = true } end
    PK._ready(tbl)
    tbl.sentAt = now()
    self:Broadcast(tbl)
    ensureTicker()
    ns:Print("Now hosting poker table #" .. tbl.n)
    ns:Fire("POKER_CHANGED")
end

function PK._took(d, sender)
    if type(d.mv) ~= "string" or d.mv:sub(1, #sender + 1) ~= sender .. "#" then return end
    local tbl = hosting(d.id)
    if not tbl then return end
    if tbl.moving and tbl.moving.to == sender then
        tbl.moving, tbl.handoff = nil, nil
        tbl.state, tbl.phase, tbl.deadline, tbl.moved = "closed", nil, nil, d.mv
        PK:Broadcast(tbl)
        PK.hosted[tbl.id] = nil
        ns:Print("Poker table #" .. tbl.n .. " handed to " .. shortName(sender))
        ns:Fire("POKER_CHANGED")
    elseif PK._mayStandDown(tbl, sender) then
        PK:_standDown(tbl, d.mv)
    end
end

function PK._mayStandDown(tbl, sender)
    local seat = PK._seatOf(tbl, sender)
    return seat ~= nil and seat.mv == true and not tbl.value and PK.gapAt ~= nil and now() - PK.gapAt <= PK.GAP_KEEP
end

function PK:_standDown(tbl, newId)
    tbl._hand, tbl.phase, tbl.deadline, tbl.moving, tbl.handoff = nil, nil, nil, nil, nil
    for _, seat in ipairs(tbl.seats) do cashOut(tbl, seat) end
    unpark(tbl)
    self:_record(tbl)
    tbl.state, tbl.moved = "closed", newId
    self.hosted[tbl.id] = tbl
    self:Broadcast(tbl)
    self.hosted[tbl.id] = nil
    ns:Print("Poker table #" .. tbl.n .. " went on with a new host while away")
    ns:Fire("POKER_CHANGED")
end

function PK._follow(d, sender)
    local from = d.from
    local mine = hosting(from)
    if mine then
        if mine.moving and mine.moving.to == sender then
            PK._took({ id = from, mv = d.id }, sender)
        elseif PK._mayStandDown(mine, sender) then
            PK:_standDown(mine, d.id)
        end
        return
    end
    local old = PK.tables[from]
    if not old or PK.moved[from] or old.host == sender or not PK._seatOf(old, sender) then return end
    if old.moved == d.id or old.handoff or (old.state ~= "closed" and now() - (old.seenAt or 0) >= PK.MIGRATE_SECONDS)
    then
        PK.moved[from] = d.id
        PK.tables[from] = nil
        if PK.pending and PK.pending.id == from then PK.pending = nil end
    end
end

function PK:_takeOver(view)
    if hostOthers() then return false end
    local tbl = tableFrom(view)
    if not tbl then return false end
    local known = {}
    for _, s in ipairs(view.seats or {}) do
        if type(s.key) == "string" and s.key ~= view.host then known[s.key] = true end
    end
    fillSeats(tbl, view.seats, known)
    if not PK._seatOf(tbl, me()) then return false end
    for _, s in ipairs(tbl.seats) do
        if not PK.IsBot(s.key) then tbl.res[s.key] = { inn = s.stack, out = 0, free = 0 } end
    end
    ns:Print("The host of poker table #" .. tostring(view.n) .. " is gone. The hand in play is void and its chips " ..
        "are back in each stack.")
    self:_adopt(tbl, view.id, view.host, false)
    return true
end

function PK:_migrate()
    local due = {}
    for id, view in pairs(self.tables) do
        if view.host ~= me() and view.state ~= "closed" and view.where ~= "solo" and not view.value and not view.list
            and not self.moved[id] and PK._seatOf(view, me())
            and now() - (view.seenAt or now()) >= PK.MIGRATE_SECONDS and PK.Successor(view) == me() then
            due[#due + 1] = view
        end
    end
    for _, view in ipairs(due) do
        if not view.pingAt then
            view.pingAt = now()
            ns.Comm:Send("PK_ACT", { id = view.id, op = "ping", mv = 1 }, "WHISPER", view.host, "ALERT")
        elseif now() - view.pingAt >= PK.PING_SECONDS then
            self:_takeOver(view)
        end
    end
end

function shortName(key)
    if ns.UI and ns.UI.MemberName then return ns.UI.MemberName(key) end
    return (tostring(key):gsub("%-.*$", ""))
end

local function grouped(n)
    local text = tostring(math.floor(math.abs(n)))
    local out = text:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

function PK.TypeText(tbl)
    if tbl.ranked then return tbl.value and "Ranked (Gold)" or "Ranked (Points)" end
    return tbl.value and "Gold" or "Casual"
end

function PK:Announces()
    return not (ns.char and ns.char.pkNoAnnounce)
end

function PK:_say(tbl, text)
    if tbl.where ~= "guild" or not tbl.announce or not (IsInGuild and IsInGuild()) then return false end
    return ns.Comm:Say(text, "GUILD")
end

function PK:_announce(tbl)
    local v = PK.VARIANTS[tbl.variant]
    return self:_say(tbl, "GHOST Poker: " .. shortName(tbl.host) .. " opened a " .. PK.TypeText(tbl) .. " " ..
        (v and v.label or "Poker") .. " table. Join or watch in GHOST under Tools then Games.")
end

function PK.Nets(tbl)
    local nets = {}
    for key, net in pairs(tbl.settled or {}) do nets[key] = net end
    for key, r in pairs(tbl.res or {}) do nets[key] = (nets[key] or 0) + r.out - r.inn - (r.free or 0) end
    local list = {}
    for key, net in pairs(nets) do
        if not PK.IsBot(key) then list[#list + 1] = { key = key, net = net } end
    end
    table.sort(list, function(a, b)
        if a.net ~= b.net then return a.net > b.net end
        return a.key < b.key
    end)
    return list
end

function PK:_announceResults(tbl)
    if (tbl.handNo or 0) < 1 then return false end
    local parts = {}
    for _, r in ipairs(PK.Nets(tbl)) do
        local amount = tbl.value and (grouped(r.net * tbl.value / 10000) .. "g") or grouped(r.net)
        parts[#parts + 1] = shortName(r.key) .. " " .. (r.net > 0 and "+" or (r.net < 0 and "-" or "")) .. amount
    end
    if #parts == 0 then return false end
    local text = "GHOST Poker: " .. shortName(tbl.host) .. "'s table closed after " .. tbl.handNo ..
        (tbl.handNo == 1 and " hand. " or " hands. ") .. table.concat(parts, ", ")
    if #text > 250 then text = text:sub(1, 247) .. "..." end
    return self:_say(tbl, text)
end

function PK._results(tbl, only)
    local list = {}
    for key, r in pairs(tbl.res or {}) do
        if not only or key == only then list[#list + 1] = key .. "=" .. (r.out - r.inn - (r.free or 0)) end
    end
    table.sort(list)
    return list
end

function PK:_settle(tbl, key)
    if not tbl.ranked or tbl.value or not (tbl.res and tbl.res[key]) then return false end
    local r = tbl.res[key]
    local net = r.out - r.inn - (r.free or 0)
    local done = self:_record(tbl, key)
    if done or net == 0 then
        tbl.res[key] = nil
        tbl.settled = tbl.settled or {}
        tbl.settled[key] = (tbl.settled[key] or 0) + net
    end
    return done
end

function PK:_record(tbl, only)
    local list = PK._results(tbl, only)
    local moved = false
    for _, item in ipairs(list) do
        if not item:find("=0$") then moved = true end
    end
    if (tbl.handNo or 0) < 1 or #list < 1 or not moved or not (tbl.ranked or tbl.value) then return false end
    local text = table.concat(list, ",")
    if #text > 400 then return false end
    local data = { id = (ns.Ledger and ns.Ledger:NewId("p")) or tbl.id, n = tbl.n, variant = tbl.variant,
        value = tbl.value or 0, players = text, hands = tbl.handNo, ranked = tbl.ranked and 1 or nil,
        tb = tbl.tb or tbl.id }
    if IsInGuild and IsInGuild() and ns.Ledger then ns.Ledger:Add("pk.game", data) end
    ns.db = ns.db or {}
    ns.db.poker = ns.db.poker or {}
    data.host, data.at = tbl.host, tbl.at
    table.insert(ns.db.poker, data)
    ns:Fire("POKER_CHANGED")
    return true
end

function PK:Games()
    if IsInGuild and IsInGuild() and ns.Ledger and ns.Ledger.PokerGames then return ns.Ledger:PokerGames() end
    local out = {}
    for _, g in ipairs(ns.db and ns.db.poker or {}) do out[#out + 1] = g end
    table.sort(out, function(a, b) return (a.at or 0) > (b.at or 0) end)
    return out
end

function PK:AiOff()
    return ns.Ledger ~= nil and ns.Ledger.GameOn ~= nil and not ns.Ledger:GameOn("ai")
end

PK.START_CHIPS = 10000
PK.DAILY_CHIPS = 1000

local function today()
    local t = (ns.Ledger and ns.Ledger.Now and ns.Ledger:Now()) or (time and time()) or 0
    return math.floor(t / 86400)
end

function PK:Claims(key)
    local st = IsInGuild and IsInGuild() and ns.Ledger and ns.Ledger:State()
    local c = st and st.pokerClaims and st.pokerClaims[key]
    if c then return c.n, c.last end
    ns.char = ns.char or {}
    if key == me() and ns.char.pkClaim then return ns.char.pkClaim.n, ns.char.pkClaim.last end
    return 0, nil
end

function PK:CanClaim()
    local _, last = self:Claims(me())
    return (last or -1) < today()
end

function PK:Claim()
    if not self:CanClaim() then return false end
    local day = today()
    if IsInGuild and IsInGuild() and ns.Ledger then
        if not ns.Ledger:Add("pk.claim", { day = day }) then return false end
    else
        ns.char = ns.char or {}
        local c = ns.char.pkClaim or { n = 0 }
        c.n, c.last = c.n + 1, day
        ns.char.pkClaim = c
    end
    ns:Fire("POKER_CHANGED")
    return true
end

function PK.NetIn(g, key)
    local text = "," .. tostring(g.players or "")
    local net = text:match("," .. key:gsub("(%W)", "%%%1") .. "=(%-?%d+)")
    return net and tonumber(net) or nil
end

function PK:Claimers()
    local st = IsInGuild and IsInGuild() and ns.Ledger and ns.Ledger:State()
    local out = {}
    for k in pairs(st and st.pokerClaims or {}) do out[#out + 1] = k end
    return out
end

function PK:ResetAt(key)
    local st = IsInGuild and IsInGuild() and ns.Ledger and ns.Ledger:State()
    return st and st.pokerReset and st.pokerReset[key] or 0
end

function PK:ResetWallet(key)
    if not (IsInGuild and IsInGuild() and ns.Ledger) then return false end
    return ns.Ledger:Add("pk.reset", { m = key })
end

function PK:Wallet(key, games)
    local total = PK.START_CHIPS + (self:Claims(key)) * PK.DAILY_CHIPS
    local since = self:ResetAt(key)
    for _, g in ipairs(games or self:Games()) do
        if g.ranked == 1 and (g.value or 0) == 0 and (g.at or 0) > since then
            total = total + (PK.NetIn(g, key) or 0)
        end
    end
    return math.max(0, total)
end

function PK:Held(key)
    local held = 0
    for _, v in pairs(self.tables or {}) do
        if v.ranked and not v.value and v.state ~= "closed" and not v.list then
            for _, st in ipairs(v.seats or {}) do
                if st.key == key then held = held + (v.buyin or 0) * (1 + (st.rebuys or 0)) end
            end
            if type(v.parked) == "table" and v.parked[key] then held = held + (v.buyin or 0) end
        end
    end
    return held
end

function PK:Live(key)
    return math.max(0, self:Wallet(key) - self:Held(key))
end

function PK:Free(key, view)
    local wallet = self:Wallet(key)
    local tbl = view and PK.hosted[view.id]
    local r = tbl and tbl.res and tbl.res[key]
    if r then wallet = wallet - (r.inn - r.out) end
    return wallet
end

function PK._walletKnown(key)
    if PK.IsBot(key) or not (IsInGuild and IsInGuild() and ns.Ledger) then return false end
    return key == me() or (ns.Roster and ns.Roster.Get and ns.Roster:Get(key)) ~= nil
end

function PK.Standings(games)
    local by = {}
    for _, g in ipairs(games) do
        for key, net in tostring(g.players or ""):gmatch("([^,=]+)=(%-?%d+)") do
            net = tonumber(net)
            local r = by[key] or { key = key, tables = 0, gold = 0, chips = 0, best = 0, goldTables = 0 }
            by[key] = r
            r.tables = r.tables + 1
            if (g.value or 0) > 0 then
                local c = net * g.value
                r.gold = r.gold + c
                r.goldTables = r.goldTables + 1
                r.best = math.max(r.best, c)
            elseif g.ranked == 1 then
                r.chips = r.chips + net
            end
        end
    end
    local list = {}
    for _, r in pairs(by) do list[#list + 1] = r end
    table.sort(list, function(a, b)
        if a.gold ~= b.gold then return a.gold > b.gold end
        if a.chips ~= b.chips then return a.chips > b.chips end
        return a.key < b.key
    end)
    return list
end

local function book(tbl)
    if not tbl.value or not tbl.bank then return end
    ns.char = ns.char or {}
    ns.char.pkBooks = ns.char.pkBooks or {}
    ns.char.pkBooks[tbl.id] = { id = tbl.id, n = tbl.n, value = tbl.value, at = tbl.at, bank = tbl.bank,
        flow = tbl.flow, host = tbl.host }
end
PK._book = book

function PK:Books()
    local out = {}
    for _, b in pairs(ns.char and ns.char.pkBooks or {}) do out[#out + 1] = b end
    table.sort(out, function(a, b) return (a.at or 0) > (b.at or 0) end)
    return out
end

local function bookFor(id)
    local tbl = hosting(id)
    if tbl then return tbl.bank and tbl or nil, tbl end
    local b = ns.char and ns.char.pkBooks and ns.char.pkBooks[id]
    return b, nil
end

function PK:SettleUp(id, key)
    local b, tbl = bookFor(id)
    local row = b and b.bank and b.bank[key]
    if not row then return false end
    if row.paid < row.inn then PK._money(b, key, "paid", row.inn - row.paid) end
    if row.back < row.out then PK._money(b, key, "back", row.out - row.back) end
    if tbl then
        local seat = PK._seatOf(tbl, key)
        if seat then seat.unpaid = nil end
        PK._ready(tbl)
        self:Broadcast(tbl)
    else
        ns:Fire("POKER_CHANGED")
    end
    return true
end

function PK:_trade(partner, theirs, mine)
    local hit = false
    local function apply(b, tbl)
        local row = b.bank and b.bank[partner]
        if not row then return end
        hit = true
        if (theirs or 0) > 0 then PK._money(b, partner, "paid", theirs) end
        if (mine or 0) > 0 then PK._money(b, partner, "back", mine) end
        if tbl then
            local seat = PK._seatOf(tbl, partner)
            if seat and row.paid >= row.inn then seat.unpaid = nil end
            PK._ready(tbl)
            self:Broadcast(tbl)
        end
    end
    for _, tbl in pairs(self.hosted) do
        if tbl.host == me() and tbl.state ~= "closed" then apply(tbl, tbl) end
    end
    if not hit then
        for _, b in ipairs(self:Books()) do
            if not hit and PK.Balance(b.bank and b.bank[partner]) ~= 0 then apply(b) end
        end
    end
    if not hit and (theirs or 0) > 0 then
        local view = self:Mine()
        if view and view.host ~= me() and view.host ~= partner then
            local seated = false
            for _, st in ipairs(view.seats or {}) do
                if st.key == partner then seated = true end
            end
            if seated then
                self:Send(view, "trade", { from = partner, g = math.floor(theirs) })
                hit = true
            end
        end
    end
    if hit then ns:Fire("POKER_CHANGED") end
    return hit
end

function PK:_deposit(copper)
    copper = math.floor(tonumber(copper) or 0)
    local view = self:Mine()
    if copper <= 0 or not view or not view.value or view.host == me() then return false end
    local net = PK.Balance(view.bank and view.bank[me()])
    if net >= 0 then return false end
    return self:Send(view, "deposit", { g = math.min(copper, -net) })
end

function PK._logTrade(tbl, from, to, copper)
    tbl.flow = tbl.flow or {}
    table.insert(tbl.flow, { key = from, to = to, what = "trade", c = copper, at = time and time() or 0 })
    while #tbl.flow > 60 do table.remove(tbl.flow, 1) end
end

function PK:Pause(id, on)
    local tbl = hosting(id)
    if not tbl then return false end
    tbl.paused = on and true or nil
    if not on and tbl.state == "open" then self:_begin(tbl) end
    self:Broadcast(tbl)
    return true
end

PK.SAT_KEEP = 30 * 86400

function PK._noteSat(view, op)
    if (op ~= "sit" and op ~= "rebuy") or not ns.char or type(view.id) ~= "string" then return end
    local tb = type(view.tb) == "string" and view.tb or view.id
    ns.char.pkSat = ns.char.pkSat or {}
    local sat = ns.char.pkSat[tb] or { max = 0, lost = 0 }
    sat.max = sat.max + math.max(0, tonumber(view.buyin) or 0)
    sat.at = (GetServerTime and GetServerTime()) or (time and time()) or 0
    ns.char.pkSat[tb] = sat
end

function PK:SignGames()
    local L, key = ns.Ledger, me()
    if not (L and L.UnsignedGames and key and ns.char and IsInGuild and IsInGuild()) then return 0 end
    local sats, writes = ns.char.pkSat or {}, {}
    local cut = ((GetServerTime and GetServerTime()) or 0) - PK.SAT_KEEP
    for id, sat in pairs(sats) do
        if (sat.at or 0) < cut then sats[id] = nil end
    end
    for _, item in ipairs(L:UnsignedGames(key)) do
        if item.kind == "pk.ok" then
            local sat = item.game.tb and sats[item.game.tb]
            local loss = math.max(0, -(item.net or 0))
            if sat and not (sat.signed and sat.signed[item.game.id]) and (sat.lost or 0) + loss <= sat.max then
                sat.lost = (sat.lost or 0) + loss
                sat.signed = sat.signed or {}
                sat.signed[item.game.id] = true
                writes[#writes + 1] = { "pk.ok", { id = item.game.id } }
            end
        end
    end
    if #writes > 0 then L:AddMany(writes) end
    return #writes
end

function PK:Send(view, op, extra)
    if not view then return false end
    PK._noteSat(view, op)
    local d = extra or {}
    d.id, d.op, d.mv = view.id, op, 1
    local tbl = hosting(view.id)
    if tbl then
        local ok = self:_apply(tbl, me(), op, d)
        if ok then self:Broadcast(tbl) end
        return ok
    end
    return ns.Comm:Send("PK_ACT", d, "WHISPER", view.host, "ALERT")
end

function PK:Sit(view, seat)
    if view and view.ranked and not view.value and PK._walletKnown(me()) and self:Live(me()) < (view.buyin or 0) then
        ns:Print("Not enough points for this table")
        return false
    end
    if view then ns.Comm:WarnHostNewer(view.host, "poker table") end
    return self:Send(view, "sit", { seat = seat })
end
function PK:Stand(view) return self:Send(view, "stand") end
function PK:SitOut(view, on) return self:Send(view, "sitout", { on = on and true or nil }) end
function PK:Rebuy(view) return self:Send(view, "rebuy") end
function PK:Vote(view, yes) return self:Send(view, "vote", { y = yes and true or nil }) end
function PK:Propose(view) return self:Send(view, "propose") end
PK.RETRY_AFTER = { 8, 16 }
PK.WAIT_SECONDS = 4
PK.RESYNC_SECONDS = 5
PK.GRACE_SECONDS = 2
PK.MISSES_TO_STAND = 2

local function turnSig(view)
    return view.handNo, #(view.hand and view.hand.log or {})
end

function PK:_turn(view, op, d)
    if not view then return false end
    if op ~= "prefold" then d.h, d.t = turnSig(view) end
    local ok = self:Send(view, op, d)
    if ok and op ~= "prefold" and not hosting(view.id) then
        self.pending = { id = view.id, host = view.host, d = d, at = now(), sent = now(), tries = 0, ep = view.ep }
    end
    return ok
end

function PK:Play(view, op, amount) return self:_turn(view, op, { n = amount }) end
function PK:DrawCards(view, list) return self:_turn(view, "draw", { d = table.concat(list or {}, " ") }) end

function PK:Waiting(view)
    local p = self.pending
    return p ~= nil and view ~= nil and p.id == view.id and now() - p.at >= PK.WAIT_SECONDS
end

local function stillMine(view, p)
    if not view or view.state == "closed" then return false end
    local h, t = turnSig(view)
    local i = PK:MyIndex(view)
    return h == p.d.h and t == p.d.t and i ~= nil and view.hand.toAct == i
end

function PK:_resend(p, view)
    p.sent = now()
    ns.Comm:Send("PK_ACT", p.d, "WHISPER", p.host, "ALERT")
    ns:Fire("POKER_CHANGED", view)
end

function PK:_presence()
    local view = self:Mine()
    if not view or view.host == me() or view.where == "solo" then return false end
    local i = self:MyIndex(view)
    local hand = view.hand
    if not i or not hand or hand.toAct ~= i or (view.phase ~= "bet" and view.phase ~= "draw") then return false end
    local looking = ns.UI and ns.UI.PokerLooking
    if not looking or looking(view) then return false end
    local sig = view.id .. ":" .. view.handNo .. ":" .. #(hand.log or {})
    if self.awaySent == sig then return false end
    self.awaySent = sig
    return self:Send(view, "away")
end

function PK:_retry()
    self:_presence()
    local p = self.pending
    if not p then return end
    local view = self.tables[p.id]
    if not stillMine(view, p) then
        self.pending = nil
        ns:Fire("POKER_CHANGED", view)
        return
    end
    local wait = PK.RETRY_AFTER[p.tries + 1]
    if not wait then
        if now() - p.sent >= PK.RETRY_AFTER[#PK.RETRY_AFTER] then
            self.pending = nil
            ns:Fire("POKER_CHANGED", view)
        end
        return
    end
    if now() - p.sent < wait then
        if now() - p.at >= PK.WAIT_SECONDS and not p.shown then
            p.shown = true
            ns:Fire("POKER_CHANGED", view)
        end
        return
    end
    p.tries = p.tries + 1
    self:_resend(p, view)
end

function PK._acked(d, sender)
    local p = PK.pending
    if not p or p.id ~= d.id or p.host ~= sender or p.d.h ~= d.h or p.d.t ~= d.t then return end
    PK.pending = nil
    ns:Fire("POKER_CHANGED", PK.tables[d.id])
end

function PK._hostBack(view)
    local p = PK.pending
    if not p or p.id ~= view.id or view.ep == p.ep then return end
    p.ep = view.ep
    if stillMine(view, p) then PK:_resend(p, view) end
end

function PK._hideMissing(msg)
    local p = PK.pending
    if not p or type(msg) ~= "string" or type(ERR_CHAT_PLAYER_NOT_FOUND_S) ~= "string" then return false end
    local host = tostring(p.host)
    local short = host:gsub("%-.*$", "")
    local first = host:match("^[^%s%-]+")
    for _, n in ipairs({ host, short, (host:gsub(" ", "-")), first }) do
        if msg == ERR_CHAT_PLAYER_NOT_FOUND_S:format(n) then return true end
    end
    return false
end

function PK:MyIndex(view)
    local hand = view and view.hand
    if not hand then return nil end
    for i, p in ipairs(hand.players) do
        if p.key == me() then return i, p end
    end
    return nil
end

function PK:MyLegal(view)
    local i = self:MyIndex(view)
    if not i or not view.hand or view.phase ~= "bet" then return nil end
    return PK.Legal(view.hand, i)
end

function PK:Hole(view)
    local h = view and self.holes[view.id]
    if h and h.hand == view.handNo then return h.cards end
    return nil
end

local function fromGroup(ch)
    return ch == "RAID" or ch == "PARTY" or ch == "INSTANCE_CHAT"
end

local function check(view)
    if not view.reveal or PK.checked[view.id .. "#" .. (view.handNo or 0)] ~= nil then return end
    local h = PK.holes[view.id]
    local mine = h and h.hand == view.handNo and { key = me(), first = h.first } or nil
    local ok = PK.Verify({ reveal = view.reveal, commit = view.commit, variant = view.variant,
        players = view.hand and view.hand.players or {}, board = view.hand and view.hand.board, log = view.hand and
        view.hand.log }, mine)
    PK.checked[view.id .. "#" .. (view.handNo or 0)] = ok and true or false
    if ok == false then
        view.flagged = true
        ns:Print("Poker hand " .. view.handNo .. " at table #" .. view.n .. " failed the deck check")
    end
end
PK._check = check

local function onState(d, sender, ch)
    if type(d) ~= "table" or type(d.id) ~= "string" or d.host ~= sender or type(d.seats) ~= "table" then return end
    if d.id:sub(1, #sender + 1) ~= sender .. "#" or PK.moved[d.id] then return end
    if d.where == "guild" and ch ~= "GUILD" and ch ~= "WHISPER" then return end
    if d.where == "guild" and ch == "WHISPER" and d.list then return end
    if d.where == "guild" and ch == "GUILD" and not d.list then return end
    if d.where ~= "guild" and not fromGroup(ch) and ch ~= "WHISPER" then return end
    if d.where == "guild" and not ns.Comm:IsGuildMember(sender) then return end
    if PK.hosted[d.id] then return end
    if type(d.from) == "string" then PK._follow(d, sender) end
    d.n = tonumber(d.n) or 0
    d.seenAt = now()
    d.leftAt = d.seenAt
    local old = PK.tables[d.id]
    if d.list and old and not old.list and d.state ~= "closed" then
        local seated = false
        for _, st in ipairs(old.seats or {}) do
            if st.key == me() or st.taker == me() then seated = true end
        end
        if seated then
            old.seenAt = d.seenAt
            return
        end
    end
    if old and old.flagged and old.handNo == d.handNo then d.flagged = true end
    if d.cancelled and PK._seatOf(d, me()) then PK._sayCancelled(d) end
    PK.tables[d.id] = d
    PK._hostBack(d)
    if d.phase == "shuffle" and PK:MyIndex(d) and PK.lastSalt ~= d.id .. "#" .. tostring(d.handNo) then
        PK.lastSalt = d.id .. "#" .. tostring(d.handNo)
        PK:Send(d, "salt", { s = randomSalt() })
    end
    check(d)
    if PK.checked[d.id .. "#" .. (d.handNo or 0)] == false then d.flagged = true end
    if (d.phase == "bet" or d.phase == "draw") and PK:MyIndex(d) and not PK:Hole(d) then
        local key = d.id .. "#" .. tostring(d.handNo)
        if PK.asked ~= key or now() - (PK.askedAt or 0) > 10 then
            PK.asked, PK.askedAt = key, now()
            PK:Send(d, "hole")
        end
    end
    ns:Fire("POKER_CHANGED", d)
end

local function onAct(d, sender, ch)
    if ch ~= "WHISPER" or type(d) ~= "table" or type(d.id) ~= "string" then return end
    local tbl = hosting(d.id)
    if not tbl or type(d.op) ~= "string" then return end
    if tbl.where == "guild" and not ns.Comm:IsGuildMember(sender) then return end
    local mySeat = PK._seatOf(tbl, sender)
    if mySeat and d.mv == 1 then mySeat.mv = true end
    if d.op == "ping" then
        if mySeat then ns.Comm:Send("PK_ACK", { id = d.id, ping = 1 }, "WHISPER", sender, "ALERT") end
        return
    end
    if d.op == "sit" then
        for id, other in pairs(PK.hosted) do
            if id ~= d.id and other.state ~= "closed" and PK._seatOf(other, sender) then return end
        end
    end
    local hand = tbl._hand
    local seen = d.t ~= nil and hand and d.h == tbl.handNo and type(d.t) == "number" and d.t < #hand.log
    if PK:_apply(tbl, sender, d.op, d) then
        local sat = PK._seatOf(tbl, sender)
        if sat and d.mv == 1 then sat.mv = true end
        if d.t ~= nil then ns.Comm:Send("PK_ACK", { id = d.id, h = d.h, t = d.t }, "WHISPER", sender, "ALERT") end
        tbl.sentAt = now()
        PK:Broadcast(tbl)
    elseif seen then
        ns.Comm:Send("PK_ACK", { id = d.id, h = d.h, t = d.t }, "WHISPER", sender, "ALERT")
    elseif d.t ~= nil then
        tbl.resync = tbl.resync or {}
        if now() - (tbl.resync[sender] or 0) >= PK.RESYNC_SECONDS then
            tbl.resync[sender] = now()
            PK:_push(tbl, "WHISPER", sender)
        end
    end
end

local function onAck(d, sender, ch)
    if ch ~= "WHISPER" or type(d) ~= "table" or type(d.id) ~= "string" then return end
    if d.ping then
        local view = PK.tables[d.id]
        if view and view.host == sender then view.seenAt, view.pingAt = now(), nil end
        return
    end
    if d.mv then return PK._took(d, sender) end
    PK._acked(d, sender)
end

local function onHole(d, sender, ch)
    if ch ~= "WHISPER" or type(d) ~= "table" or type(d.id) ~= "string" or type(d.c) ~= "string" then return end
    local view = PK.tables[d.id]
    if not view or view.host ~= sender then return end
    local cards = {}
    for c in d.c:gmatch("%S+") do cards[#cards + 1] = c end
    local prev = PK.holes[d.id]
    local first = type(d.f) == "string" and d.f or (prev and prev.hand == d.h and prev.first) or d.c
    PK.holes[d.id] = { hand = d.h, cards = cards, first = first }
    ns:Fire("POKER_CHANGED", view)
end

local function onMove(d, sender, ch)
    if ch ~= "WHISPER" or type(d) ~= "table" or type(d.id) ~= "string" or type(d.seats) ~= "table" then return end
    local view = PK.tables[d.id]
    if not view or view.host ~= sender or sender == me() or view.value or view.state == "closed" then return end
    if view.where == "guild" and not ns.Comm:IsGuildMember(sender) then return end
    if not PK._seatOf(view, me()) or hostOthers() then return end
    local tbl = tableFrom(view, d)
    if not tbl then return end
    local known = {}
    for _, s in ipairs(view.seats or {}) do
        if type(s.key) == "string" and s.key ~= sender then known[s.key] = true end
    end
    fillSeats(tbl, d.seats, known)
    if not PK._seatOf(tbl, me()) then return end
    if type(d.res) == "table" then
        for key, r in pairs(d.res) do
            if PK._seatOf(tbl, key) and type(r) == "table" then
                tbl.res[key] = { inn = clampInt(r.inn, 0, 1e9, 0), out = clampInt(r.out, 0, 1e9, 0),
                    free = clampInt(r.free, -1e9, 1e9, 0) }
            end
        end
    end
    if type(d.settled) == "table" then
        local n = 0
        for key, net in pairs(d.settled) do
            if type(key) == "string" and #key <= 48 and n < 40 and tonumber(net) then
                n = n + 1
                tbl.settled = tbl.settled or {}
                tbl.settled[key] = clampInt(net, -1e9, 1e9, 0)
            end
        end
    end
    tbl.announce = d.announce == 1 or nil
    PK:_adopt(tbl, d.id, sender, true)
    ns.Comm:Send("PK_ACK", { id = d.id, mv = tbl.id }, "WHISPER", sender, "ALERT")
end

local function serverNow() return GetServerTime and GetServerTime() or time() end

function PK:_cancel(tbl)
    tbl.state, tbl.phase, tbl.deadline, tbl._hand = "closed", nil, nil, nil
    tbl.cancelled = true
    for _, b in pairs(tbl.bank or {}) do b.out = b.inn end
    if tbl.ranked and not tbl.value and tbl.settled and next(tbl.settled) then
        for _, seat in ipairs(tbl.seats) do cashOut(tbl, seat) end
        unpark(tbl)
        self:_record(tbl)
    end
    for _, seat in ipairs(tbl.seats) do seat.stack = 0 end
    tbl.res = nil
    self:Broadcast(tbl)
    self.hosted[tbl.id] = nil
end

function PK:_resume(tbl)
    self.hosted[tbl.id] = tbl
    tbl.ep = (tbl.ep or 0) + 1
    local hand = tbl._hand
    if tbl.phase == "shuffle" then
        tbl.deadline = now() + PK.SALT_SECONDS
    elseif (tbl.phase == "bet" or tbl.phase == "draw") and hand and hand.toAct then
        tbl.deadline = now() + (tbl.turn or PK.ACT_SECONDS)
        tbl.botAt = now() + 1
    elseif tbl.phase == "done" or tbl.phase == "starting" then
        tbl.deadline = now() + PK.NEXT_SECONDS
    end
    if tbl.vote then tbl.vote.ends = now() + PK.VOTE_SECONDS end
    if hand and tbl.phase ~= "done" then
        for i in ipairs(hand.players) do PK._resendHole(tbl, i) end
    end
    tbl.sentAt, tbl.listed, tbl.resync = now(), nil, nil
    self:Broadcast(tbl)
    ensureTicker()
end

function PK:_restore()
    self.restored = true
    PK.gapAt = now()
    local saved = ns.char and ns.char.pkHosted
    if type(saved) ~= "table" then return end
    ns.char.pkHosted = nil
    for id, tbl in pairs(saved) do
        if type(tbl) == "table" and tbl.id == id and tbl.host == me() and tbl.state ~= "closed" then
            local away = serverNow() - (tbl.savedAt or 0)
            tbl.savedAt = nil
            if tbl.where ~= "solo" and away > PK.MIGRATE_SECONDS + PK.PING_SECONDS and not tbl.value
                and PK.Successor(tbl) then
                self:_standDown(tbl)
            elseif tbl.where == "solo" or away <= PK.CANCEL_SECONDS then
                self:_resume(tbl)
            else
                self:_cancel(tbl)
            end
        end
    end
    ns:Fire("POKER_CHANGED")
end

function PK:_save()
    if not ns.char or not self.restored then return end
    local out
    for id, tbl in pairs(self.hosted) do
        if tbl.state ~= "closed" then
            out = out or {}
            tbl.savedAt = serverNow()
            out[id] = tbl
        end
    end
    ns.char.pkHosted = out
end

function PK._sayCancelled(view)
    PK.said = PK.said or {}
    if PK.said[view.id] then return end
    PK.said[view.id] = true
    ns:Print("Poker table #" .. tostring(view.n) .. " was cancelled because the host did not return. " ..
        "Buy-ins are refunded.")
end

function PK.HostAway(view)
    if not view or view.host == me() or view.where == "solo" or view.state == "closed" then return nil end
    local gone = now() - (view.seenAt or now())
    if gone < (view.list and PK.LIST_AWAY_SECONDS or PK.AWAY_SECONDS) then return nil end
    return math.max(0, math.floor(PK.CANCEL_SECONDS - gone + 0.5))
end

function PK:_watch()
    self:_migrate()
    local changed = false
    for _, view in pairs(self.tables) do
        if view.host ~= me() and view.state ~= "closed" and view.where ~= "solo"
            and now() - (view.seenAt or now()) > PK.CANCEL_SECONDS then
            view.state, view.cancelled, view.phase = "closed", true, nil
            changed = true
            if PK._seatOf(view, me()) then PK._sayCancelled(view) end
        end
    end
    if changed then ns:Fire("POKER_CHANGED") end
end

function PK:OnInit()
    ns:On("PLAYER_LOGOUT", function() PK:_save() end)
    local signPending = false
    ns.RegisterCallback(PK, "LEDGER_UPDATED", function()
        if signPending or not C_Timer then return end
        signPending = true
        C_Timer.After(3, function()
            signPending = false
            PK:SignGames()
        end)
    end)
    if C_Timer then
        C_Timer.After(5, function() PK:_restore() end)
        C_Timer.NewTicker(5, function() PK:_watch() end)
        C_Timer.NewTicker(1, function() PK:_retry() end)
    end
    if ns.AddMessageEventFilter then
        ns.AddMessageEventFilter("CHAT_MSG_SYSTEM", function(_, _, msg) return PK._hideMissing(msg) end)
    end
    ns.Comm:Register("PK_STATE", onState)
    ns.Comm:Register("PK_ACT", onAct)
    ns.Comm:Register("PK_ACK", onAck)
    ns.Comm:Register("PK_HOLE", onHole)
    ns.Comm:Register("PK_MOVE", onMove)
    local trade = {}
    ns:On("TRADE_SHOW", function()
        trade.partner = ns:UnitKey("NPC")
        trade.theirs, trade.mine = 0, 0
    end)
    local function money()
        if GetTargetTradeMoney then trade.theirs = tonumber(GetTargetTradeMoney()) or 0 end
        if GetPlayerTradeMoney then trade.mine = tonumber(GetPlayerTradeMoney()) or 0 end
    end
    ns:On("TRADE_MONEY_CHANGED", money)
    ns:On("TRADE_ACCEPT_UPDATE", money)
    ns:On("UI_INFO_MESSAGE", function(_, _, msg)
        if msg == ERR_TRADE_COMPLETE and trade.partner then
            PK:_trade(trade.partner, trade.theirs, trade.mine)
            trade.partner = nil
        end
    end)
    if hooksecurefunc and type(_G.DepositGuildBankMoney) == "function" then
        hooksecurefunc("DepositGuildBankMoney", function(copper) PK:_deposit(copper) end)
    end
    ns:On("GROUP_LEFT", function()
        for id, view in pairs(PK.tables) do
            if view.where ~= "guild" and view.host ~= me() then PK.tables[id] = nil end
        end
        for id, tbl in pairs(PK.hosted) do
            if tbl.where == "group" then PK:Close(id) end
        end
        ns:Fire("POKER_CHANGED")
    end)
end
