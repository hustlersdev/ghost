local helpers = require("helpers")

describe("Poker", function()
    local PK
    before_each(function() PK = helpers.client({ login = false }):Load().ns.Poker end)

    local function cards(text)
        local out = {}
        for c in text:gmatch("%S+") do out[#out + 1] = c end
        return out
    end

    it("builds a 52 card deck and shuffles it the same way from the same seed", function()
        local deck = PK.Deck()
        assert.are.equal(52, #deck)
        local a, b = PK.Shuffle("seed|Ann=1"), PK.Shuffle("seed|Ann=1")
        assert.are.same(a, b)
        assert.are_not.same(a, PK.Shuffle("seed|Ann=2"))
        local seen = {}
        for _, c in ipairs(a) do seen[c] = true end
        local n = 0
        for _ in pairs(seen) do n = n + 1 end
        assert.are.equal(52, n)
    end)

    it("hashes to a fixed width and changes with every byte", function()
        local h = PK.Hash("abc")
        assert.are.equal(16, #h)
        assert.are.equal(h, PK.Hash("abc"))
        assert.are_not.equal(h, PK.Hash("abd"))
        assert.are_not.equal(PK.Hash(""), PK.Hash(" "))
    end)

    it("ranks hands in poker order", function()
        local order = {
            "2c 3d 5h 9s Kd", "2c 2d 5h 9s Kd", "2c 2d 5h 5s Kd", "2c 2d 2h 9s Kd", "Ac 2d 3h 4s 5d",
            "2d 6d 9d Jd Kd", "3c 3d 3h 9s 9d", "7c 7d 7h 7s 2d", "9h Th Jh Qh Kh", "Th Jh Qh Kh Ah",
        }
        local last
        for _, hand in ipairs(order) do
            local score = PK.Score5(cards(hand))
            if last then assert.is_true(score > last, hand) end
            last = score
        end
        assert.is_true(PK.Score5(cards("Ac Ad 9h 5s 2d")) < PK.Score5(cards("Ac Ad 9h 5s 3d")))
        assert.is_true(PK.Score5(cards("Ac Ad Kh 5s 2d")) > PK.Score5(cards("Ac Ad Qh Js Td")))
    end)

    it("names the best hand without commas", function()
        local function named(hole, board, variant)
            local _, _, cat, kick = PK.Best(variant or "holdem", cards(hole), cards(board))
            return PK.HandName(cat, kick)
        end
        assert.are.equal("Kings full of sevens", named("Kc Kd", "Kh 7s 7d 2c 3h"))
        assert.are.equal("Royal flush", named("Ah Kh", "Qh Jh Th 2c 3d"))
        assert.are.equal("Five-high straight", named("Ac 2d", "3h 4s 5d 9c Jh"))
        assert.are.equal("Two pair jacks and fives", named("Jc Jd", "5h 5s 2d 9c 3h"))
        assert.are.equal("Pair of sixes", named("6c 6d", "Ah Ks 2d 9c 3h"))
        assert.are.equal("Ace high", named("Ac 7d", "2h 4s 9d Jc Kh"))
    end)

    it("makes Omaha use exactly two hole cards", function()
        local _, _, cat = PK.Best("omaha", cards("Ah Kc 2c 3d"), cards("Qh Jh Th 9h 8s"))
        assert.are.equal(5, cat)
        local _, _, cat2 = PK.Best("omaha", cards("Ah 2c 3d 4s"), cards("Kh Qh Jh Th 8s"))
        assert.are_not.equal(9, cat2)
    end)

    it("marks the cards that make the hand so far", function()
        local cat, _, lit = PK.Made("holdem", cards("Kh Kd"), {})
        assert.are.equal(2, cat)
        assert.is_true(lit.Kh and lit.Kd)
        cat, _, lit = PK.Made("holdem", cards("Ah 7c"), cards("7d 2s 9h"))
        assert.are.equal(2, cat)
        assert.is_true(lit["7c"] and lit["7d"])
        assert.is_nil(lit.Ah)
        cat, _, lit = PK.Made("holdem", cards("Ah Kh"), cards("Qh Jh Th"))
        assert.are.equal(9, cat)
        assert.is_true(lit.Th and lit.Ah)
        cat, _, lit = PK.Made("holdem", cards("Ah 7c"), {})
        assert.are.equal(1, cat)
        assert.is_true(lit.Ah)
        assert.is_nil(lit["7c"])
    end)

    it("shuffles every card into every position evenly", function()
        local counts = {}
        local n = 5200
        for k = 1, n do
            local first = PK.Shuffle("even" .. k)[1]
            counts[first] = (counts[first] or 0) + 1
        end
        local chi, expect = 0, n / 52
        for _, c in ipairs(PK.Deck()) do chi = chi + ((counts[c] or 0) - expect) ^ 2 / expect end
        assert.is_true(chi < 90)
    end)

    it("hides other seats' cards from the AI and decides the same whatever they hold", function()
        local players = {}
        for i = 1, 3 do players[i] = { key = "*B" .. i, seat = i, stack = 2000 } end
        local h = PK.PostBlinds(PK.NewHand({ variant = "holdem", sb = 10, bb = 20, players = players, button = 1 }))
        h.players[1].hole, h.players[2].hole, h.players[3].hole = cards("Ah Kd"), cards("2c 7d"), cards("Qs Qh")
        local seen = PK.BotView(h, h.toAct)
        for j, q in ipairs(seen.players) do
            if j == h.toAct then assert.is_not_nil(q.hole) else assert.is_nil(q.hole) end
        end
        local function fixed()
            local n = 0
            return function(a, b)
                n = n + 1
                return a + (n * 7919) % (b - a + 1)
            end
        end
        local i = h.toAct
        local op1, n1 = PK.BotChoice(PK.BotView(h, i), i, h.players[i].hole, fixed())
        for j = 1, 3 do
            if j ~= i then h.players[j].hole = cards("As Ac") end
        end
        local op2, n2 = PK.BotChoice(PK.BotView(h, i), i, h.players[i].hole, fixed())
        assert.are.equal(op1, op2)
        assert.are.equal(n1, n2)
    end)

    it("names the kicker that decided a tie on the made hand", function()
        local function made(hole, board)
            local _, _, cat, kick = PK.Best("holdem", cards(hole), cards(board))
            return { cat, kick }
        end
        local board = "Kh Kd 7s 4c 2h"
        local all = { made("Qc 9d", board), made("Jc 9s", board) }
        assert.are.equal("Queen", PK.Kicker(all[1], all, { 100, 0 }))
        assert.is_nil(PK.Kicker(made("Ac 7d", board), { made("Ac 7d", board), made("Qs Qd", board) }, { 100, 0 }))
    end)

    it("titles a made hand by its category and keeps the detail apart", function()
        local function titled(hole, board)
            local _, _, cat, kick = PK.Best("holdem", cards(hole), cards(board))
            return PK.HandTitle(cat, kick), PK.HandName(cat, kick)
        end
        local title, detail = titled("Ac Ad", "Ah 6s 6d 2c 3h")
        assert.are.equal("Full house", title)
        assert.are.equal("Aces full of sixes", detail)
        assert.are.equal("Royal flush", (titled("Ah Kh", "Qh Jh Th 2c 3d")))
        assert.are.equal("Straight flush", (titled("9h 8h", "7h 6h 5h 2c 3d")))
        assert.are.equal("High card", (titled("Ac 7d", "2h 4s 9d Jc Kh")))
    end)

    it("gives every AI name its own play style", function()
        local labels = {}
        for _, name in ipairs(PK.BOT_NAMES) do
            local style = PK.BotStyle("*" .. name)
            assert.is_string(style.label, name)
            assert.is_string(style.text, name)
            assert.is_nil(labels[style.label], name)
            labels[style.label] = true
        end
        assert.is_true(PK.BotStyle("*Vol'jin").bluff > PK.BotStyle("*Jaina").bluff * 3)
        assert.is_true(PK.BotStyle("*Magni").loose > PK.BotStyle("*Cairne").loose + 0.1)
    end)

    it("raises more with an aggressive style than a careful one", function()
        local function raises(key)
            math.randomseed(7)
            local n = 0
            for _ = 1, 120 do
                local deck = PK.Shuffle("style" .. math.random(1, 1e9))
                local players = {}
                for i = 1, 3 do players[i] = { key = "P" .. i, seat = i, stack = 2000 } end
                local h = PK.PostBlinds(PK.NewHand({ variant = "holdem", sb = 10, bb = 20, players = players,
                    button = 1 }))
                local i = h.toAct
                h.players[i].key = key
                h.players[i].hole = { deck[1], deck[2] }
                if PK.BotChoice(PK.BotView(h, i), i, h.players[i].hole) == "raise" then
                    n = n + 1
                end
            end
            return n
        end
        local r, j = raises("*Rexxar"), raises("*Jaina")
        assert.is_true(r > j)
    end)

    it("shuffles which AI players sit and where", function()
        local order = PK.BotOrder(function(a) return a end)
        assert.are.equal(#PK.BOT_NAMES, #order)
        local seen = {}
        for _, name in ipairs(order) do seen[name] = true end
        for _, name in ipairs(PK.BOT_NAMES) do assert.is_true(seen[name]) end
        assert.are_not.same(PK.BOT_NAMES, order)
        local tbl = { max = 6, seats = { { seat = 1 }, { seat = 4 } } }
        assert.are.equal(6, PK._openSeat(tbl, function(_, b) return b end))
        assert.are.equal(2, PK._openSeat(tbl, function(a) return a end))
    end)

    local function hand(stacks, opts)
        opts = opts or {}
        local players = {}
        for i, s in ipairs(stacks) do players[i] = { key = "P" .. i, seat = i, stack = s } end
        return PK.PostBlinds(PK.NewHand({ variant = opts.variant, limit = opts.limit, sb = 1, bb = 2,
            players = players, button = opts.button or 1 }))
    end

    it("posts blinds and lets the big blind check its option", function()
        local h = hand({ 100, 100, 100 })
        assert.are.same({ 100, 99, 98 }, { h.players[1].stack, h.players[2].stack, h.players[3].stack })
        assert.are.equal(1, h.toAct)
        assert.is_true(PK.Act(h, 1, "call"))
        assert.is_true(PK.Act(h, 2, "call"))
        assert.are.equal(3, h.toAct)
        assert.is_true(PK.Legal(h, 3).check)
        assert.is_true(PK.Act(h, 3, "check"))
        assert.is_true(h.streetOver)
        assert.are.equal("flop", PK.Advance(h))
        assert.are.equal(2, h.toAct)
    end)

    it("has the button post the small blind and act first heads-up", function()
        local h = hand({ 100, 100 })
        assert.are.equal(99, h.players[1].stack)
        assert.are.equal(98, h.players[2].stack)
        assert.are.equal(1, h.toAct)
    end)

    it("enforces no-limit minimum raises and reopens action after a full raise", function()
        local h = hand({ 200, 200, 200 })
        local legal = PK.Legal(h, 1)
        assert.are.same({ min = 4, max = 200, bet = false }, legal.raise)
        assert.is_false(PK.Act(h, 1, "raise", 3))
        assert.is_true(PK.Act(h, 1, "raise", 10))
        assert.are.equal(18, PK.Legal(h, 2).raise.min)
        assert.is_true(PK.Act(h, 2, "call"))
        assert.is_true(PK.Act(h, 3, "raise", 30))
        assert.is_true(PK.Legal(h, 1).raise ~= nil)
    end)

    it("caps pot-limit raises at the pot", function()
        local h = hand({ 500, 500, 500 }, { limit = "pl" })
        assert.are.equal(7, PK.Legal(h, 1).raise.max)
    end)

    it("uses fixed bet sizes and caps raises at four in fixed-limit", function()
        local h = hand({ 500, 500 }, { limit = "fl" })
        assert.are.same({ min = 4, max = 4, bet = false }, PK.Legal(h, 1).raise)
        PK.Act(h, 1, "raise", 4)
        PK.Act(h, 2, "raise", 6)
        PK.Act(h, 1, "raise", 8)
        assert.is_nil(PK.Legal(h, 2).raise)
    end)

    it("does not reopen raising after a short all-in", function()
        local h = hand({ 200, 200, 13 })
        PK.Act(h, 1, "raise", 10)
        PK.Act(h, 2, "call")
        PK.Act(h, 3, "raise", 13)
        assert.is_nil(PK.Legal(h, 1).raise)
        assert.are.equal(3, PK.Legal(h, 1).call)
    end)

    it("splits side pots by what each player put in", function()
        local h = hand({ 50, 100, 100 })
        PK.Act(h, 1, "raise", 50)
        PK.Act(h, 2, "raise", 100)
        PK.Act(h, 3, "call")
        local pots = PK.Pots(h)
        assert.are.equal(2, #pots)
        assert.are.same({ 150, 100 }, { pots[1].amount, pots[2].amount })
        local won = PK.Settle(h, { 3, 1, 2 })
        assert.are.same({ 150, 0, 100 }, won)
    end)

    it("gives the odd chip of a split pot to the first winner after the button", function()
        local h = hand({ 100, 100, 100 })
        PK.Act(h, 1, "fold")
        PK.Act(h, 2, "call")
        PK.Act(h, 3, "check")
        h.players[1].total = 1
        local won = PK.Settle(h, { 0, 5, 5 })
        assert.are.same({ 0, 3, 2 }, won)
    end)

    it("draws up to three cards or four when keeping an ace", function()
        local h = hand({ 100, 100 }, { variant = "draw" })
        local deck = PK.Shuffle("x")
        h.players[1].hole = cards("Ac 2d 3h 4s 5c")
        h.players[2].hole = cards("Kc Kd 3c 4d 5h")
        PK.Act(h, 1, "call")
        PK.Act(h, 2, "check")
        assert.are.equal("draw", PK.Advance(h))
        assert.are.equal(2, h.toAct)
        assert.is_false(PK.Draw(h, 2, { 2, 3, 4, 5 }, deck, 11))
        local ok, pointer = PK.Draw(h, 2, { 3, 4, 5 }, deck, 11)
        assert.is_true(ok)
        assert.are.equal(14, pointer)
        assert.is_true((PK.Draw(h, 1, { 2, 3, 4, 5 }, deck, pointer)))
        assert.is_true(h.streetOver)
        assert.are.equal("after", PK.Advance(h))
    end)

    it("verifies a revealed hand against the commit and the replayed deal", function()
        local order = { "Ann", "Bob" }
        local salts = { Ann = "1", Bob = "2" }
        local deck = PK.Shuffle(PK.SeedText("seed", salts, order))
        local view = { commit = PK.Hash("seed"), variant = "holdem", reveal = { seed = "seed", salts = salts },
            players = { { key = "Ann", shown = deck[1] .. " " .. deck[3] }, { key = "Bob" } },
            board = { deck[5], deck[6], deck[7] } }
        assert.is_true(PK.Verify(view, { key = "Bob", first = deck[2] .. " " .. deck[4] }))
        view.board[2] = deck[9]
        assert.is_false(PK.Verify(view))
        view.board[2] = deck[6]
        view.reveal.seed = "other"
        assert.is_false(PK.Verify(view))
    end)
end)

describe("Poker tables", function()
    local world, ann, bob

    before_each(function()
        world = helpers.world()
        ann = helpers.client({ name = "Ann", group = 1 }, world)
        bob = helpers.client({ name = "Bob", group = 1 }, world)
        world:Advance(5)
    end)

    local function view(c, id) return c.ns.Poker.tables[id] end

    it("seats players, shuffles with every salt and deals hole cards only to their owner", function()
        local t = ann.ns.Poker:Host({ variant = "holdem", bb = 20, buyin = 2000 })
        world:Advance(2)
        assert.is_not_nil(view(bob, t.id))
        bob.ns.Poker:Sit(view(bob, t.id))
        world:Advance(ann.ns.Poker.NEXT_SECONDS + 4)
        local tbl = ann.ns.Poker.hosted[t.id]
        assert.are.equal(1, tbl.handNo)
        assert.is_not_nil(tbl._salts[bob.ns:PlayerKey()])
        assert.are.equal("bet", tbl.phase)
        local mine = bob.ns.Poker:Hole(view(bob, t.id))
        assert.are.equal(2, #mine)
        local sent = view(bob, t.id)
        for _, p in ipairs(sent.hand.players) do assert.is_nil(p.hole) end
        assert.is_nil(sent._deck)
    end)

    it("lets a seat fold before its turn and folds it when the action arrives", function()
        local cat = helpers.client({ name = "Cat", group = 1 }, world)
        world:Advance(ann.ns.Roster.REFRESH + 5)
        local t = ann.ns.Poker:Host({ variant = "holdem", bb = 20, buyin = 2000 })
        world:Advance(2)
        bob.ns.Poker:Sit(view(bob, t.id))
        cat.ns.Poker:Sit(view(cat, t.id))
        world:Advance(ann.ns.Poker.NEXT_SECONDS + 4)
        local clients = { [ann.ns:PlayerKey()] = ann, [bob.ns:PlayerKey()] = bob, [cat.ns:PlayerKey()] = cat }
        local v = view(ann, t.id)
        assert.are.equal("bet", v.phase)
        local first = clients[v.hand.players[v.hand.toAct].key]
        local waiting
        for k, c in pairs(clients) do
            if c ~= first and v.hand.players[v.hand.toAct % 3 + 1].key == k then waiting = c end
        end
        assert.is_true(waiting.ns.Poker:Play(view(waiting, t.id), "prefold") ~= false)
        world:Advance(1)
        local tbl = ann.ns.Poker.hosted[t.id]
        local wi = waiting.ns.Poker:MyIndex(view(waiting, t.id))
        assert.is_true(view(ann, t.id).hand.players[wi].folded)
        assert.is_falsy(tbl._hand.players[wi].folded)
        first.ns.Poker:Play(view(first, t.id), "call")
        world:Advance(1)
        assert.is_true(tbl._hand.players[wi].folded)
        assert.are_not.equal(wi, tbl._hand.toAct)
    end)

    local function seatedHand()
        local t = ann.ns.Poker:Host({ variant = "holdem", bb = 20, buyin = 2000 })
        world:Advance(2)
        bob.ns.Poker:Sit(view(bob, t.id))
        world:Advance(ann.ns.Poker.NEXT_SECONDS + 4)
        assert.are.equal("bet", view(ann, t.id).phase)
        return t.id
    end

    it("resumes a hosted table after the host reloads and sends hole cards again", function()
        local id = seatedHand()
        local before = ann.ns.Poker:Hole(view(ann, id))
        ann:Reload()
        world:Advance(8)
        local tbl = ann.ns.Poker.hosted[id]
        assert.is_not_nil(tbl)
        assert.are.equal("bet", tbl.phase)
        assert.are.same(before, ann.ns.Poker:Hole(view(ann, id)))
        assert.are.equal(2, #bob.ns.Poker:Hole(view(bob, id)))
    end)

    local function toAct(id, clients)
        local tbl = ann.ns.Poker.hosted[id]
        return clients[tbl._hand.players[tbl._hand.toAct].key]
    end

    local function bobToAct(id)
        local clients = { [ann.ns:PlayerKey()] = ann, [bob.ns:PlayerKey()] = bob }
        if toAct(id, clients) == ann then
            ann.ns.Poker:Play(view(ann, id), "call")
            world:Advance(1)
        end
        assert.are.equal(bob, toAct(id, clients))
        return ann.ns.Poker.hosted[id]
    end

    it("sends a player's action again when the host reloads before it lands", function()
        local id = seatedHand()
        local log = #bobToAct(id)._hand.log
        ann:Reload()
        local legal = bob.ns.Poker:MyLegal(view(bob, id))
        bob.ns.Poker:Play(view(bob, id), legal.check and "check" or "call")
        world:Advance(4.5)
        assert.is_true(bob.ns.Poker:Waiting(view(bob, id)))
        world:Advance(2)
        local tbl = ann.ns.Poker.hosted[id]
        assert.is_not_nil(tbl)
        assert.is_true(#tbl._hand.log > log)
        assert.are.equal(bob.ns:PlayerKey(), tbl._hand.log[log + 1].key)
        assert.is_nil(bob.ns.Poker.pending)
        assert.is_falsy(bob.ns.Poker:Waiting(view(bob, id)))
    end)

    it("acks a player's action and only acks a repeat without sending the table again", function()
        local id = seatedHand()
        local tbl = bobToAct(id)
        local log = #tbl._hand.log
        local legal = bob.ns.Poker:MyLegal(view(bob, id))
        local op = legal.check and "check" or "call"
        bob.ns.Poker:Play(view(bob, id), op)
        world:Advance(0.5)
        assert.are.equal(log + 1, #tbl._hand.log)
        assert.is_nil(bob.ns.Poker.pending)
        local sent = tbl.sentAt
        bob.ns.Poker:Send(view(bob, id), op, { h = tbl.handNo, t = log })
        world:Advance(0.5)
        assert.are.equal(log + 1, #tbl._hand.log)
        assert.are.equal(sent, tbl.sentAt)
        assert.is_nil(tbl.resync)
    end)

    it("refuses an action for a turn the host has not reached and resends the table to that player only", function()
        local id = seatedHand()
        local tbl = bobToAct(id)
        local log = #tbl._hand.log
        local sent = tbl.sentAt
        bob.ns.Poker:Send(view(bob, id), "call", { h = tbl.handNo, t = log + 5 })
        bob.ns.Poker:Send(view(bob, id), "call", { h = tbl.handNo, t = log + 6 })
        world:Advance(0.5)
        assert.are.equal(log, #tbl._hand.log)
        assert.are.equal(sent, tbl.sentAt)
        assert.is_not_nil(tbl.resync[bob.ns:PlayerKey()])
    end)

    it("keeps a hosted table when the host reloads twice in a row", function()
        local id = seatedHand()
        ann:Reload()
        world:Advance(1)
        ann:Reload()
        world:Advance(8)
        local tbl = ann.ns.Poker.hosted[id]
        assert.is_not_nil(tbl)
        assert.are.equal("bet", tbl.phase)
    end)

    it("counts the turn clock from when the table arrived, not from each redraw", function()
        local id = seatedHand()
        local v = view(bob, id)
        assert.is_number(v.leftAt)
        local at = v.leftAt
        world:Advance(3)
        bob.ns:Fire("POKER_CHANGED", v)
        assert.are.equal(at, view(bob, id).leftAt)
    end)

    it("seats a player who takes an AI seat while the deck is shuffled in that same hand", function()
        local PK = ann.ns.Poker
        local t = PK:Host({ variant = "holdem", bb = 20, buyin = 2000, max = 2, ai = 1 })
        local tbl = PK.hosted[t.id]
        local bot = tbl.seats[1].key == ann.ns:PlayerKey() and tbl.seats[2] or tbl.seats[1]
        local bk = bob.ns:PlayerKey()
        for _ = 1, 80 do
            if tbl.phase == "shuffle" then break end
            world:Advance(0.25)
        end
        assert.are.equal("shuffle", tbl.phase)
        assert.is_true(bob.ns.Poker:Sit(view(bob, t.id), bot.seat) ~= false)
        world:Advance(0.25)
        local mine = PK._seatOf(tbl, bk)
        assert.is_truthy(mine)
        assert.are.equal(bot.seat, mine.seat)
        assert.is_nil(PK._seatOf(tbl, bot.key))
        local keys = {}
        for _, p in ipairs(tbl._hand.players) do keys[p.key] = true end
        assert.is_true(keys[bk])
        assert.is_nil(keys[bot.key])
        world:Advance(PK.SALT_SECONDS + 2)
        assert.are.equal("bet", tbl.phase)
        assert.are.equal(2, #bob.ns.Poker:Hole(view(bob, t.id)))
    end)

    it("only checks or folds for an AI seat a player has taken mid-hand", function()
        local PK = ann.ns.Poker
        local t = PK:Host({ variant = "holdem", bb = 20, buyin = 2000, max = 2, ai = 1 })
        local tbl = PK.hosted[t.id]
        local bot = tbl.seats[1].key == ann.ns:PlayerKey() and tbl.seats[2] or tbl.seats[1]
        for _ = 1, 80 do
            if tbl.phase == "bet" then break end
            world:Advance(0.25)
        end
        bob.ns.Poker:Sit(view(bob, t.id), bot.seat)
        world:Advance(0.25)
        assert.are.equal(bob.ns:PlayerKey(), bot.taker)
        tbl.paused = true
        local me = ann.ns:PlayerKey()
        for _ = 1, 200 do
            if tbl.phase ~= "bet" and tbl.phase ~= "draw" then break end
            local hand = tbl._hand
            if hand.toAct and hand.players[hand.toAct].key == me then
                local legal = PK:MyLegal(view(ann, t.id))
                if legal then PK:Play(view(ann, t.id), legal.check and "check" or "call") end
            end
            world:Advance(1)
        end
        for _, e in ipairs(tbl._hand.log) do
            if e.key == bot.key then
                assert.is_true(e.a == "check" or e.a == "fold" or e.a == "sb" or e.a == "bb", e.a)
            end
        end
        local v = view(bob, t.id)
        assert.is_truthy(v)
    end)

    it("sends hole cards again to a player who reloads", function()
        local id = seatedHand()
        local before = bob.ns.Poker:Hole(view(bob, id))
        bob:Reload()
        world:Advance(20)
        assert.are.same(before, bob.ns.Poker:Hole(view(bob, id)))
        assert.is_true(bob.ns.Poker.checked[id .. "#1"] ~= false)
    end)

    it("pauses for players while the host is away and cancels with refunds after five minutes", function()
        local id = seatedHand()
        ann:Logout()
        world:Advance(60)
        assert.is_truthy(bob.ns.Poker.HostAway(view(bob, id)))
        world:Advance(260)
        assert.are.equal("closed", view(bob, id).state)
        assert.is_true(view(bob, id).cancelled)
        ann:Login()
        world:Advance(8)
        assert.is_nil(ann.ns.Poker.hosted[id])
        assert.are.equal(0, #ann.ns.Poker:Games())
    end)

    it("plays a hand to the end and every seat passes the deck check", function()
        local t = ann.ns.Poker:Host({ variant = "holdem", bb = 20, buyin = 2000 })
        world:Advance(2)
        bob.ns.Poker:Sit(view(bob, t.id))
        world:Advance(ann.ns.Poker.NEXT_SECONDS + 4)
        local function actor()
            local v = view(ann, t.id)
            local p = v.hand.players[v.hand.toAct]
            return p.key == ann.ns:PlayerKey() and ann or bob
        end
        for _ = 1, 12 do
            local v = view(ann, t.id)
            if v.phase ~= "bet" then break end
            local c = actor()
            local legal = c.ns.Poker:MyLegal(view(c, t.id))
            c.ns.Poker:Play(view(c, t.id), legal.check and "check" or "call")
            world:Advance(1)
        end
        local done = view(bob, t.id)
        assert.are.equal("done", done.phase)
        assert.are.equal(5, #done.hand.board)
        assert.is_not_nil(done.reveal)
        assert.is_true(bob.ns.Poker.checked[t.id .. "#1"])
        local total = 0
        for _, s in ipairs(done.seats) do total = total + s.stack end
        assert.are.equal(4000, total)
    end)

    it("checks or folds for a seat that runs out of time and sits it out after two misses", function()
        local t = ann.ns.Poker:Host({ variant = "holdem", bb = 20, buyin = 2000 })
        world:Advance(2)
        bob.ns.Poker:Sit(view(bob, t.id))
        world:Advance(ann.ns.Poker.NEXT_SECONDS + 4)
        world:Advance(ann.ns.Poker.ACT_SECONDS + 2)
        local tbl = ann.ns.Poker.hosted[t.id]
        assert.is_true(tbl.handNo >= 1)
        local missed = 0
        for _, s in ipairs(tbl.seats) do missed = missed + (s.miss or 0) end
        assert.is_true(missed >= 1)
    end)

    it("acts at once for a player whose table is closed at their turn and stands them up after two", function()
        local PK = ann.ns.Poker
        local t = PK:Host({ variant = "holdem", bb = 20, buyin = 2000 })
        world:Advance(2)
        bob.ns.Poker:Sit(view(bob, t.id))
        world:Advance(1)
        local bk = bob.ns:PlayerKey()
        assert.is_truthy(ann.ns.Poker._seatOf(ann.ns.Poker.hosted[t.id], bk))
        bob.ns.UI = bob.ns.UI or {}
        bob.ns.UI.PokerLooking = function() return false end
        local tbl = PK.hosted[t.id]
        local started
        for _ = 1, 200 do
            local hand = tbl._hand
            if hand and tbl.phase == "bet" then started = started or world.now end
            if hand and hand.toAct and tbl.phase == "bet" and hand.players[hand.toAct].key == ann.ns:PlayerKey() then
                local legal = PK:MyLegal(view(ann, t.id))
                if legal then PK:Play(view(ann, t.id), legal.check and "check" or "call") end
            end
            if not PK._seatOf(tbl, bk) then break end
            world:Advance(0.5)
        end
        assert.is_nil(PK._seatOf(tbl, bk))
        assert.is_true(world.now - started < PK.ACT_SECONDS)
        local kept = tbl.parked[bk]
        assert.is_true(kept > 0)
        local bot
        for _, s in ipairs(tbl.seats) do
            if PK.IsBot(s.key) then bot = s end
        end
        assert.is_not_nil(bot)
        world:Advance(1)
        assert.are.equal(kept, view(bob, t.id).parked[bk])
        tbl.paused = true
        for _ = 1, 120 do
            if tbl.phase == nil or tbl.phase == "done" then break end
            local hand = tbl._hand
            if hand and hand.toAct and tbl.phase == "bet" and hand.players[hand.toAct].key == ann.ns:PlayerKey() then
                local legal = PK:MyLegal(view(ann, t.id))
                if legal then PK:Play(view(ann, t.id), legal.check and "check" or "call") end
            end
            world:Advance(0.5)
        end
        world:Advance(PK.NEXT_SECONDS + 1)
        kept = tbl.parked[bk]
        bob.ns.Poker:Sit(view(bob, t.id), bot.seat)
        world:Advance(2)
        local back = PK._seatOf(tbl, bk)
        assert.is_not_nil(back)
        assert.are.equal(kept, back.stack)
        assert.is_nil(tbl.parked[bk])
    end)

    it("lets the host sit back down at its own table", function()
        local PK = ann.ns.Poker
        local ak = ann.ns:PlayerKey()
        local t = PK:Host({ variant = "holdem", bb = 20, buyin = 2000, ai = 2 })
        local tbl = PK.hosted[t.id]
        tbl.paused = true
        world:Advance(1)
        PK._stand(tbl, ak, true)
        assert.is_nil(PK._seatOf(tbl, ak))
        assert.are.equal(2000, tbl.parked[ak])
        assert.are.equal(3, #tbl.seats)
        local open
        for n = 1, tbl.max do
            if not (function() for _, s in ipairs(tbl.seats) do if s.seat == n then return true end end end)() then
                open = n
                break
            end
        end
        PK:Sit(view(ann, t.id), open)
        assert.are.equal(2000, PK._seatOf(tbl, ak).stack)
    end)

    it("lists a guild table to the guild and sends the hand only to its seats", function()
        local cid = helpers.client({ name = "Cid" }, world)
        world:Advance(5)
        local t = ann.ns.Poker:Host({ variant = "omaha", bb = 20, buyin = 2000, where = "guild" })
        world:Advance(2)
        assert.is_true(view(cid, t.id).list)
        bob.ns.Poker:Sit(view(bob, t.id))
        world:Advance(ann.ns.Poker.NEXT_SECONDS + 4)
        assert.are.equal("bet", view(bob, t.id).phase)
        assert.are.equal(4, #bob.ns.Poker:Hole(view(bob, t.id)))
        assert.is_nil(view(cid, t.id).hand)
        assert.are.equal(2, #view(cid, t.id).seats)
    end)

    it("answers a refused action at a guild table to its sender alone", function()
        local cid = helpers.client({ name = "Cid" }, world)
        world:Advance(5)
        local t = ann.ns.Poker:Host({ variant = "holdem", bb = 20, buyin = 2000, where = "guild" })
        world:Advance(2)
        bob.ns.Poker:Sit(view(bob, t.id))
        cid.ns.Poker:Sit(view(cid, t.id))
        world:Advance(ann.ns.Poker.NEXT_SECONDS + 4)
        local tbl = ann.ns.Poker.hosted[t.id]
        assert.are.equal("bet", tbl.phase)
        world:Advance(3)
        local bobSeen, cidSeen = view(bob, t.id).seenAt, view(cid, t.id).seenAt
        bob.ns.Poker:Send(view(bob, t.id), "call", { h = tbl.handNo, t = #tbl._hand.log + 5 })
        world:Advance(0.5)
        assert.is_true(view(bob, t.id).seenAt > bobSeen)
        assert.are.equal(cidSeen, view(cid, t.id).seenAt)
    end)

    it("holds a gold seat out of the deal until the buy-in trade lands", function()
        local t = ann.ns.Poker:Host({ variant = "holdem", bb = 20, buyin = 200, value = 10000 })
        world:Advance(2)
        local bk = bob.ns:PlayerKey()
        bob.ns.Poker:Sit(view(bob, t.id))
        world:Advance(ann.ns.Poker.NEXT_SECONDS + 4)
        local tbl = ann.ns.Poker.hosted[t.id]
        assert.are.equal(0, tbl.handNo)
        assert.are.equal(-2000000, ann.ns.Poker.Balance(tbl.bank[bk]))
        assert.are.equal(0, ann.ns.Poker.Balance(tbl.bank[ann.ns:PlayerKey()]))
        assert.is_true(view(bob, t.id).seats[2].unpaid)
        assert.is_true(ann.ns.Poker:_trade(bk, 2000000, 0))
        world:Advance(ann.ns.Poker.NEXT_SECONDS + 4)
        assert.are.equal(1, tbl.handNo)
        assert.are.equal(0, ann.ns.Poker.Balance(view(bob, t.id).bank[bk]))
    end)

    it("settles a gold buy-in when the seat deposits it in the guild bank", function()
        local t = ann.ns.Poker:Host({ variant = "holdem", bb = 20, buyin = 200, value = 10000 })
        world:Advance(2)
        local bk = bob.ns:PlayerKey()
        bob.ns.Poker:Sit(view(bob, t.id))
        world:Advance(2)
        local tbl = ann.ns.Poker.hosted[t.id]
        assert.is_true(bob.ns.Poker:_deposit(5000000))
        world:Advance(ann.ns.Poker.NEXT_SECONDS + 4)
        assert.are.equal(0, ann.ns.Poker.Balance(tbl.bank[bk]))
        assert.are.equal("deposit", tbl.flow[#tbl.flow].what)
        assert.are.equal(2000000, tbl.flow[#tbl.flow].c)
        assert.are.equal(1, tbl.handNo)
        assert.is_false(bob.ns.Poker:_deposit(100))
    end)

    it("cashes out the chips left in front of a seat and books the payback", function()
        local t = ann.ns.Poker:Host({ variant = "holdem", bb = 20, buyin = 200, value = 5000 })
        world:Advance(2)
        local bk = bob.ns:PlayerKey()
        bob.ns.Poker:Sit(view(bob, t.id))
        world:Advance(1)
        ann.ns.Poker:_trade(bk, 1000000, 0)
        world:Advance(ann.ns.Poker.NEXT_SECONDS + 4)
        local tbl = ann.ns.Poker.hosted[t.id]
        assert.are.equal("bet", tbl.phase)
        bob.ns.Poker:Stand(view(bob, t.id))
        world:Advance(ann.ns.Poker.ACT_SECONDS * 2 + ann.ns.Poker.NEXT_SECONDS + 8)
        assert.is_nil(ann.ns.Poker._seatOf(tbl, bk))
        local row = tbl.bank[bk]
        assert.is_true(row.out > 0 and row.out ~= 1000000)
        assert.are.equal(0, row.out % 5000)
        assert.are.equal(row.out, ann.ns.Poker.Balance(row))
        ann.ns.Poker:_trade(bk, 0, row.out)
        assert.are.equal(0, ann.ns.Poker.Balance(row))
        assert.is_truthy(ann.ns.char.pkBooks[t.id])
        assert.is_true(ann.ns.Poker:SettleUp(t.id, bk))
    end)

    it("keeps play-chip tables out of the bank", function()
        local t = ann.ns.Poker:Host({ variant = "holdem", bb = 20, buyin = 2000, value = 777 })
        world:Advance(2)
        bob.ns.Poker:Sit(view(bob, t.id))
        world:Advance(2)
        local tbl = ann.ns.Poker.hosted[t.id]
        assert.is_nil(tbl.value)
        assert.is_nil(tbl.bank)
        assert.is_nil(view(bob, t.id).seats[2].unpaid)
    end)

    it("doubles the blinds on schedule and after a passed vote", function()
        local t = ann.ns.Poker:Host({ variant = "holdem", sb = 10, bb = 20, buyin = 2000, every = 5 })
        local tbl = ann.ns.Poker.hosted[t.id]
        assert.are.equal(5, tbl.every)
        tbl.handNo = 5
        ann.ns.Poker._sit(tbl, bob.ns:PlayerKey())
        ann.ns.Poker:_begin(tbl)
        assert.are.equal(40, tbl.bb)
        assert.are.equal(20, tbl.sb)
        assert.is_true(ann.ns.Poker:Propose(view(ann, t.id)))
        assert.is_falsy(tbl.vote.passed)
        world:Advance(1)
        assert.are.equal(80, view(bob, t.id).vote.bb)
        bob.ns.Poker:Vote(view(bob, t.id), true)
        world:Advance(1)
        assert.is_true(tbl.vote.passed)
        tbl.phase, tbl._hand = nil, nil
        ann.ns.Poker:_begin(tbl)
        assert.are.equal(80, tbl.bb)
        assert.is_nil(tbl.vote)
    end)

    it("drops a blind vote that the seats turn down or let run out", function()
        local t = ann.ns.Poker:Host({ variant = "holdem", bb = 20, buyin = 2000 })
        world:Advance(1)
        bob.ns.Poker:Sit(view(bob, t.id))
        world:Advance(1)
        local tbl = ann.ns.Poker.hosted[t.id]
        ann.ns.Poker:Propose(view(ann, t.id))
        world:Advance(1)
        bob.ns.Poker:Vote(view(bob, t.id), false)
        world:Advance(1)
        assert.is_nil(tbl.vote)
        ann.ns.Poker:Propose(view(ann, t.id))
        world:Advance(ann.ns.Poker.VOTE_SECONDS + 2)
        assert.is_nil(tbl.vote)
        assert.are.equal(20, tbl.bb)
    end)

    it("records each seat's result when the table closes and ranks them", function()
        local t = ann.ns.Poker:Host({ variant = "holdem", bb = 20, buyin = 2000, value = 1000 })
        world:Advance(1)
        local bk = bob.ns:PlayerKey()
        bob.ns.Poker:Sit(view(bob, t.id))
        world:Advance(1)
        ann.ns.Poker:_trade(bk, 2000000, 0)
        world:Advance(ann.ns.Poker.NEXT_SECONDS + 4)
        world:Advance(ann.ns.Poker.ACT_SECONDS * 2 + 4)
        assert.is_true(ann.ns.Poker:Close(t.id))
        local games = ann.ns.Poker:Games()
        assert.are.equal(1, #games)
        local list = ann.ns.Poker.Standings(games)
        assert.are.equal(2, #list)
        assert.are.equal(0, list[1].gold + list[2].gold)
        assert.are.equal(1, list[1].goldTables)
        assert.is_true(list[1].gold >= list[2].gold)
    end)

    it("swaps an idle AI seat for a player when the table is full", function()
        local t = ann.ns.Poker:Host({ variant = "draw", bb = 20, buyin = 2000, max = 2, ai = 1 })
        local tbl = ann.ns.Poker.hosted[t.id]
        assert.are.equal(2, #tbl.seats)
        tbl.paused = true
        tbl.phase, tbl._hand = nil, nil
        world:Advance(1)
        bob.ns.Poker:Sit(view(bob, t.id))
        world:Advance(1)
        assert.is_truthy(ann.ns.Poker._seatOf(tbl, bob.ns:PlayerKey()))
        assert.is_nil(ann.ns.Poker._seatOf(tbl, "*Thrall"))
        assert.are.equal(0, ann.ns.Poker:AddBots(t.id))
    end)

    it("hands an AI seat that is in a hand to a player once the hand ends", function()
        local PK = ann.ns.Poker
        local t = PK:Host({ variant = "holdem", bb = 20, buyin = 2000, max = 2, ai = 1 })
        local tbl = PK.hosted[t.id]
        local bot = tbl.seats[1].key == ann.ns:PlayerKey() and tbl.seats[2] or tbl.seats[1]
        local bk = bob.ns:PlayerKey()
        for _ = 1, 160 do
            if tbl._hand and (tbl.phase == "bet" or tbl.phase == "draw") then break end
            world:Advance(0.25)
        end
        assert.is_truthy(tbl._hand)
        assert.is_true(bob.ns.Poker:Sit(view(bob, t.id), bot.seat) ~= false)
        world:Advance(1)
        assert.are.equal(bk, bot.taker)
        assert.is_true(bot.leaving)
        assert.are.equal(bk, view(bob, t.id).seats[bot.seat == tbl.seats[1].seat and 1 or 2].taker)
        tbl.paused = true
        for _ = 1, 200 do
            if PK._seatOf(tbl, bk) then break end
            world:Advance(2)
        end
        local mine = PK._seatOf(tbl, bk)
        assert.is_truthy(mine)
        assert.are.equal(bot.seat, mine.seat)
        assert.is_nil(PK._seatOf(tbl, bot.key))
    end)

    it("sends a guild table to a player taking an AI seat mid-hand", function()
        local PK = ann.ns.Poker
        local t = PK:Host({ variant = "holdem", bb = 20, buyin = 2000, max = 3, ai = 2, where = "guild" })
        local tbl = PK.hosted[t.id]
        for _ = 1, 160 do
            if tbl._hand and tbl.phase == "bet" then break end
            world:Advance(0.25)
        end
        world:Advance(1)
        assert.is_true(view(bob, t.id).list)
        local bk = bob.ns:PlayerKey()
        bob.ns.Poker:Sit(view(bob, t.id))
        world:Advance(2)
        local v = view(bob, t.id)
        assert.is_nil(v.list)
        local taking = false
        for _, s in ipairs(v.seats) do
            if s.taker == bk then taking = true end
        end
        assert.is_true(taking)
        assert.is_nil(PK.HostAway(v))
    end)

    it("folds AI seats at once when the host removes them mid-hand", function()
        local PK = ann.ns.Poker
        local t = PK:Host({ variant = "holdem", bb = 20, buyin = 2000, max = 4, ai = 3 })
        local tbl = PK.hosted[t.id]
        for _ = 1, 160 do
            if tbl._hand and tbl.phase == "bet" then break end
            world:Advance(0.25)
        end
        tbl.paused = true
        assert.are.equal(3, PK:RemoveBots(t.id))
        for _ = 1, 20 do
            if tbl.phase ~= "bet" then break end
            local hand = tbl._hand
            if hand.toAct and hand.players[hand.toAct].key == ann.ns:PlayerKey() then
                local legal = PK:MyLegal(view(ann, t.id))
                if legal then PK:Play(view(ann, t.id), legal.check and "check" or "call") end
            end
            world:Advance(0.5)
        end
        assert.are.equal("done", tbl.phase)
        world:Advance(PK.NEXT_SECONDS + 1)
        assert.are.equal(1, #tbl.seats)
    end)

    it("waits for the next guild listing before a watcher calls the host away", function()
        local PK = bob.ns.Poker
        local v = { id = "x", host = "Someone", where = "guild", state = "open", list = true,
            seenAt = 0 }
        local now = bob.env.GetTime()
        v.seenAt = now - PK.LIST_SECONDS - 5
        assert.is_nil(PK.HostAway(v))
        v.list = nil
        assert.is_truthy(PK.HostAway(v))
        v.list = true
        v.seenAt = now - PK.LIST_AWAY_SECONDS - 1
        assert.is_truthy(PK.HostAway(v))
    end)

    it("draws AI cards it can keep and folds weak hands to big bets", function()
        local PK = ann.ns.Poker
        assert.are.same({}, PK.BotDiscards({ "As", "Ks", "Qs", "Js", "Ts" }))
        assert.are.same({ 3, 4, 5 }, PK.BotDiscards({ "9s", "9h", "2c", "5d", "7h" }))
        assert.are.equal(4, #PK.BotDiscards({ "Ah", "2c", "5d", "7h", "9s" }))
        local strong = PK.Equity("holdem", { "As", "Ah" }, {}, 1, 200)
        local weak = PK.Equity("holdem", { "7c", "2d" }, {}, 1, 200)
        assert.is_true(strong > 0.7)
        assert.is_true(weak < 0.45)
    end)

    it("plays a table with AI seats and keeps every chip", function()
        local t = ann.ns.Poker:Host({ variant = "holdem", bb = 20, buyin = 2000, ai = 3 })
        local tbl = ann.ns.Poker.hosted[t.id]
        assert.are.equal(4, #tbl.seats)
        for _ = 1, 300 do
            world:Advance(1)
            local hand = tbl._hand
            if hand and hand.toAct and hand.players[hand.toAct].key == ann.ns:PlayerKey() then
                local legal = ann.ns.Poker:MyLegal(view(ann, t.id))
                if legal then ann.ns.Poker:Play(view(ann, t.id), legal.check and "check" or "call") end
            end
        end
        assert.is_true(tbl.handNo >= 3)
        tbl.paused = true
        for _ = 1, 120 do
            if tbl.phase == nil or tbl.phase == "done" then break end
            world:Advance(1)
        end
        local total = 0
        for _, st in ipairs(tbl.seats) do total = total + st.stack end
        assert.are.equal(8000, total)
        assert.are.same({}, ann.errors)
    end)

    it("starts every wallet at the fixed amount and adds one daily claim a day", function()
        local PK = ann.ns.Poker
        local key = ann.ns:PlayerKey()
        assert.are.equal(PK.START_CHIPS, PK:Wallet(key))
        assert.is_true(PK:Claim())
        assert.is_false(PK:Claim())
        assert.are.equal(PK.START_CHIPS + PK.DAILY_CHIPS, PK:Wallet(key))
        world:Advance(86400)
        assert.is_true(PK:CanClaim())
    end)

    it("moves wallet chips by the net of each closed ranked table", function()
        local t = ann.ns.Poker:Host({ variant = "omaha", bb = 50, buyin = 5000, ranked = true })
        local tbl = ann.ns.Poker.hosted[t.id]
        assert.are.equal("holdem", tbl.variant)
        assert.are.equal(ann.ns.Poker.RANKED.buyin, tbl.buyin)
        assert.are.equal(15, tbl.every)
        world:Advance(1)
        local bk = bob.ns:PlayerKey()
        bob.ns.Poker:Sit(view(bob, t.id))
        world:Advance(ann.ns.Poker.NEXT_SECONDS + 4)
        world:Advance(ann.ns.Poker.ACT_SECONDS * 2 + 4)
        ann.ns.Poker:Close(t.id)
        world:Advance(5)
        local a = ann.ns.Poker:Wallet(ann.ns:PlayerKey())
        local b = ann.ns.Poker:Wallet(bk)
        assert.are.equal(2 * ann.ns.Poker.START_CHIPS, a + b)
        assert.are_not.equal(a, b)
    end)

    it("records a ranked table played only against AI seats in the guild ledger", function()
        local gil = helpers.client({ name = "Gil", guild = "Hostiles", group = 2 }, world)
        world:Advance(5)
        local PK = gil.ns.Poker
        local key = gil.ns:PlayerKey()
        local t = PK:Host({ ranked = true, ai = 3 })
        world:Advance(1)
        assert.are.equal(PK.START_CHIPS - PK.RANKED.buyin, PK:Live(key))
        assert.are.equal(PK.START_CHIPS, PK:Wallet(key))
        local tbl = PK.hosted[t.id]
        world:Advance(PK.NEXT_SECONDS + 4)
        assert.is_true(tbl.handNo >= 1)
        tbl.paused = true
        for _ = 1, 120 do
            if tbl.phase == nil or tbl.phase == "done" then break end
            world:Advance(1)
        end
        local seat = PK._seatOf(tbl, key)
        seat.stack = seat.stack + 600
        local stack = seat.stack
        PK:Close(t.id)
        world:Advance(1)
        assert.are.equal(1, #gil.ns.Ledger:PokerGames())
        assert.are.equal(PK.START_CHIPS - PK.RANKED.buyin + stack, PK:Wallet(key))
        assert.are.equal(PK:Wallet(key), PK:Live(key))
    end)

    it("takes the buy-in from live points and credits a player who leaves at once", function()
        local PK = ann.ns.Poker
        local bk = bob.ns:PlayerKey()
        local t = PK:Host({ ranked = true })
        world:Advance(1)
        bob.ns.Poker:Sit(view(bob, t.id))
        world:Advance(1)
        assert.are.equal(PK.START_CHIPS - PK.RANKED.buyin, bob.ns.Poker:Live(bk))
        local tbl = PK.hosted[t.id]
        world:Advance(PK.NEXT_SECONDS + 4)
        tbl.paused = true
        for _ = 1, 120 do
            if tbl.phase == nil or tbl.phase == "done" then break end
            world:Advance(1)
        end
        PK._seatOf(tbl, bk).stack = PK.RANKED.buyin + 300
        bob.ns.Poker:Stand(view(bob, t.id))
        world:Advance(2)
        assert.is_nil(PK._seatOf(tbl, bk))
        assert.is_nil(tbl.res[bk])
        assert.are.equal(PK.START_CHIPS + 300, PK:Wallet(bk))
        assert.are.equal(0, bob.ns.Poker:Held(bk))
        PK:Close(t.id)
        world:Advance(5)
        assert.are.equal(PK.START_CHIPS + 300, PK:Wallet(bk))
    end)

    it("records the players still seated when a ranked table is cancelled after someone left with points", function()
        local PK = ann.ns.Poker
        local ak, bk = ann.ns:PlayerKey(), bob.ns:PlayerKey()
        local t = PK:Host({ ranked = true })
        world:Advance(1)
        bob.ns.Poker:Sit(view(bob, t.id))
        local tbl = PK.hosted[t.id]
        world:Advance(PK.NEXT_SECONDS + 4)
        tbl.paused = true
        for _ = 1, 120 do
            if tbl.phase == nil or tbl.phase == "done" then break end
            world:Advance(1)
        end
        local total = PK._seatOf(tbl, ak).stack + PK._seatOf(tbl, bk).stack
        PK._seatOf(tbl, bk).stack = PK.RANKED.buyin + 300
        PK._seatOf(tbl, ak).stack = total - PK.RANKED.buyin - 300
        bob.ns.Poker:Stand(view(bob, t.id))
        world:Advance(2)
        assert.are.equal(PK.START_CHIPS + 300, PK:Wallet(bk))
        PK:_cancel(tbl)
        world:Advance(5)
        assert.are.equal(2 * PK.START_CHIPS, PK:Wallet(ak) + PK:Wallet(bk))
        assert.are.equal(2 * PK.START_CHIPS, bob.ns.Poker:Wallet(ak) + bob.ns.Poker:Wallet(bk))
    end)

    it("announces a guild table in guild chat and the host alone posts the results", function()
        local hal = helpers.client({ name = "Hal", guild = "Hostiles", group = 3 }, world)
        local ivy = helpers.client({ name = "Ivy", guild = "Hostiles", group = 3 }, world)
        world:Advance(5)
        local PK = hal.ns.Poker
        local function guildLines(c)
            local out = {}
            for _, line in ipairs(c.chat) do
                if line.chatType == "GUILD" then out[#out + 1] = line.text end
            end
            return out
        end
        local t = PK:Host({ variant = "holdem", bb = 20, buyin = 2000, where = "guild" })
        world:Advance(1)
        local opened = guildLines(hal)
        assert.are.equal(1, #opened)
        assert.is_truthy(opened[1]:find("opened a Casual Texas Hold'em table", 1, true))
        assert.is_nil(opened[1]:lower():find("%f[%a]you%f[%A]"))
        ivy.ns.Poker:Sit(ivy.ns.Poker.tables[t.id])
        local tbl = PK.hosted[t.id]
        world:Advance(PK.NEXT_SECONDS + 4)
        tbl.paused = true
        for _ = 1, 120 do
            if tbl.phase == nil or tbl.phase == "done" then break end
            world:Advance(1)
        end
        PK._seatOf(tbl, hal.ns:PlayerKey()).stack = 2500
        PK._seatOf(tbl, ivy.ns:PlayerKey()).stack = 1500
        PK:Close(t.id)
        world:Advance(2)
        local lines = guildLines(hal)
        assert.are.equal(2, #lines)
        assert.is_truthy(lines[2]:find("Hal +500, Ivy -500", 1, true))
        assert.are.equal(0, #guildLines(ivy))
        PK:Host({ variant = "holdem", bb = 20, buyin = 2000, where = "guild", announce = false })
        world:Advance(1)
        assert.are.equal(2, #guildLines(hal))
    end)

    it("leaves wallets alone at casual tables", function()
        local t = ann.ns.Poker:Host({ variant = "holdem", bb = 20, buyin = 2000 })
        world:Advance(1)
        bob.ns.Poker:Sit(view(bob, t.id))
        world:Advance(ann.ns.Poker.NEXT_SECONDS + ann.ns.Poker.ACT_SECONDS * 2 + 8)
        assert.is_false(ann.ns.Poker:_record(ann.ns.Poker.hosted[t.id]))
        assert.are.equal(ann.ns.Poker.START_CHIPS, ann.ns.Poker:Wallet(bob.ns:PlayerKey()))
    end)

    it("refuses a ranked seat the wallet cannot cover", function()
        local t = ann.ns.Poker:Host({ ranked = true })
        ann.ns.Poker.hosted[t.id].buyin = 20000
        ann.ns.Poker:Broadcast(ann.ns.Poker.hosted[t.id])
        world:Advance(1)
        assert.is_false(bob.ns.Poker:Sit(view(bob, t.id)))
        ann.ns.Poker:_apply(ann.ns.Poker.hosted[t.id], bob.ns:PlayerKey(), "sit", {})
        assert.is_nil(ann.ns.Poker._seatOf(ann.ns.Poker.hosted[t.id], bob.ns:PlayerKey()))
    end)

    it("keeps AI hands out of wallets when officers turn that off", function()
        local tbl = ann.ns.Poker._newTable("Ann-Realm", 1, { variant = "holdem", bb = 20, buyin = 2000 })
        tbl.res = { ["Ann-Realm"] = { inn = 2000, out = 2600, free = 600 } }
        assert.are.same({ "Ann-Realm=0" }, ann.ns.Poker._results(tbl))
    end)

    it("shares gold trades between two seats with the whole table", function()
        local cid = helpers.client({ name = "Cid", group = 1 }, world)
        world:Advance(ann.ns.Roster.REFRESH + 5)
        local t = ann.ns.Poker:Host({ variant = "holdem", bb = 20, buyin = 2000 })
        world:Advance(1)
        bob.ns.Poker:Sit(view(bob, t.id))
        cid.ns.Poker:Sit(view(cid, t.id))
        world:Advance(1)
        assert.is_true(bob.ns.Poker:_trade(cid.ns:PlayerKey(), 50000, 0))
        world:Advance(1)
        local flow = view(cid, t.id).flow
        assert.are.equal(1, #flow)
        assert.are.equal(cid.ns:PlayerKey(), flow[1].key)
        assert.are.equal(bob.ns:PlayerKey(), flow[1].to)
        assert.are.equal(50000, flow[1].c)
        assert.is_false(cid.ns.Poker:_trade(bob.ns:PlayerKey(), 0, 50000))
    end)

    local function threeSeated()
        local cal = helpers.client({ name = "Cal", group = 1 }, world)
        world:Advance(6)
        local t = ann.ns.Poker:Host({ variant = "holdem", bb = 20, buyin = 2000 })
        world:Advance(2)
        bob.ns.Poker:Sit(view(bob, t.id), 2)
        cal.ns.Poker:Sit(view(cal, t.id), 3)
        local tbl = ann.ns.Poker.hosted[t.id]
        for _ = 1, 80 do
            if tbl.phase == "bet" then break end
            world:Advance(0.5)
        end
        assert.are.equal("bet", tbl.phase)
        return t.id, tbl, cal
    end

    local function hostedBy(c)
        for _, tbl in pairs(c.ns.Poker.hosted) do
            if tbl.state ~= "closed" then return tbl end
        end
        return nil
    end

    it("hands the table to the next seated player after the hand when the host closes it", function()
        local id, tbl, cal = threeSeated()
        local PK = ann.ns.Poker
        assert.is_true(PK.CanHandOff(view(ann, id)))
        assert.are.equal(bob.ns:PlayerKey(), PK.Successor(view(ann, id)))
        assert.are.equal("later", PK:HandOff(id))
        world:Advance(1)
        assert.is_true(view(cal, id).handoff)
        for _ = 1, 120 do
            if not PK.hosted[id] then break end
            local hand = tbl._hand
            if hand and hand.toAct and (tbl.phase == "bet") then
                local key = hand.players[hand.toAct].key
                local c = ({ [ann.ns:PlayerKey()] = ann, [bob.ns:PlayerKey()] = bob, [cal.ns:PlayerKey()] = cal })[key]
                local legal = c.ns.Poker:MyLegal(view(c, id))
                if legal then c.ns.Poker:Play(view(c, id), legal.check and "check" or "call") end
            end
            world:Advance(0.5)
        end
        assert.is_nil(PK.hosted[id])
        world:Advance(1)
        local stacks = {}
        for _, s in ipairs(tbl.seats) do stacks[s.key] = s.stack end
        local new = hostedBy(bob)
        assert.is_not_nil(new)
        assert.are.equal(id, new.from)
        assert.are.equal(id, new.tb)
        assert.is_nil(bob.ns.Poker._seatOf(new, ann.ns:PlayerKey()))
        assert.are.equal(stacks[bob.ns:PlayerKey()], bob.ns.Poker._seatOf(new, bob.ns:PlayerKey()).stack)
        assert.are.equal(stacks[cal.ns:PlayerKey()], bob.ns.Poker._seatOf(new, cal.ns:PlayerKey()).stack)
        assert.are.equal("closed", view(ann, id).state)
        assert.are.equal(new.id, view(ann, id).moved)
        assert.is_nil(view(cal, id))
        assert.is_not_nil(view(cal, new.id))
        world:Advance(PK.NEXT_SECONDS + 4)
        assert.are.equal("bet", new.phase)
        assert.are.equal(new.id, cal.ns.Poker:Mine().id)
    end)

    it("closes as before when no seated player runs a copy that can host", function()
        local id = seatedHand()
        local PK = ann.ns.Poker
        PK._seatOf(PK.hosted[id], bob.ns:PlayerKey()).mv = nil
        PK:Broadcast(PK.hosted[id])
        assert.is_false(PK.CanHandOff(view(ann, id)))
        assert.is_false(PK:HandOff(id))
    end)

    it("voids the hand and lets the next player host when the host goes missing", function()
        local id, tbl, cal = threeSeated()
        local before = {}
        for _, s in ipairs(tbl.seats) do before[s.key] = s.stack end
        ann:Logout()
        local PK = bob.ns.Poker
        world:Advance(PK.MIGRATE_SECONDS + PK.PING_SECONDS + 12)
        local new = hostedBy(bob)
        assert.is_not_nil(new)
        assert.are.equal(id, new.from)
        assert.is_nil(PK._seatOf(new, ann.ns:PlayerKey()))
        assert.are.equal(before[bob.ns:PlayerKey()], PK._seatOf(new, bob.ns:PlayerKey()).stack)
        assert.are.equal(before[cal.ns:PlayerKey()], PK._seatOf(new, cal.ns:PlayerKey()).stack)
        assert.is_nil(hostedBy(cal))
        assert.is_nil(view(cal, id))
        assert.are.equal(new.id, cal.ns.Poker:Mine().id)
        ann:Login(true)
        world:Advance(8)
        assert.is_nil(hostedBy(ann))
        assert.is_nil(view(cal, id))
        assert.are.equal(new.id, cal.ns.Poker:Mine().id)
    end)

    it("keeps the host when a seat only lost touch for a while", function()
        local id, tbl = threeSeated()
        local PK = bob.ns.Poker
        view(bob, id).seenAt = bob.env.GetTime() - PK.MIGRATE_SECONDS - 1
        PK:_migrate()
        world:Advance(PK.PING_SECONDS + 2)
        assert.is_nil(hostedBy(bob))
        assert.are.equal(tbl, ann.ns.Poker.hosted[id])
    end)

    it("ignores a table handed over by anyone but its host", function()
        local id, _, cal = threeSeated()
        cal.ns.Comm:Send("PK_MOVE", { id = id, seats = { { seat = 2, key = bob.ns:PlayerKey(), stack = 99999 } } },
            "WHISPER", bob.ns:PlayerKey())
        world:Advance(2)
        assert.is_nil(hostedBy(bob))
    end)

    it("ignores table state whose id names another host", function()
        local fake = { id = "Ann#p9", host = bob.ns:PlayerKey(), seats = {}, where = "group", state = "open" }
        bob.ns.Comm:Send("PK_STATE", fake, "RAID")
        world:Advance(1)
        assert.is_nil(view(ann, fake.id))
    end)

    it("ignores table state that does not come from its host", function()
        local fake = { id = "Ann-Realm#p9", host = "Ann-Realm", seats = {}, where = "group" }
        bob.ns.Comm:Send("PK_STATE", fake, "RAID")
        world:Advance(1)
        assert.is_nil(view(ann, fake.id))
    end)
end)

describe("Poker tables under the game's addon message limit", function()
    local world, players

    before_each(function()
        world = helpers.world({ throttle = { burst = 10, rate = 1 } })
        players = {}
        for _, name in ipairs({ "Ann", "Bob", "Cid", "Dee", "Eve" }) do
            players[#players + 1] = helpers.client({ name = name }, world)
        end
        world:Advance(5)
    end)

    local function openTable()
        local host = players[1]
        local t = host.ns.Poker:Host({ variant = "holdem", bb = 20, buyin = 2000, where = "guild" })
        world:Advance(2)
        for k = 2, #players do players[k].ns.Poker:Sit(players[k].ns.Poker.tables[t.id]) end
        for _ = 1, 120 do
            world:Advance(0.5)
            if host.ns.Poker.hosted[t.id].phase == "bet" then break end
        end
        return host.ns.Poker.hosted[t.id]
    end

    local function spyStates(host)
        local sent = {}
        local send = host.ns.Comm.Send
        host.ns.Comm.Send = function(self, kind, payload, channel, target, ...)
            if kind == "PK_STATE" and channel == "WHISPER" then sent[#sent + 1] = target end
            return send(self, kind, payload, channel, target, ...)
        end
        return sent
    end

    it("keeps a remote player's turns flowing while other GHOST traffic fills the main prefix", function()
        local tbl = openTable()
        local host = players[1]
        local worst, seen = 0, 0
        local startedAt = {}
        for step = 1, 600 do
            if step % 4 == 0 then
                local junk = {}
                for k = 1, 60 do junk[k] = ("x"):rep(8) .. step .. k end
                host.ns.Comm:Send("PING", { j = junk }, "GUILD", nil, "BULK")
            end
            local hand = tbl._hand
            if hand and hand.toAct and tbl.phase == "bet" then
                local sig = tbl.handNo .. ":" .. #hand.log
                startedAt[sig] = startedAt[sig] or world.now
                local key = hand.players[hand.toAct].key
                for _, c in ipairs(players) do
                    local v = c.ns.Poker.tables[tbl.id]
                    if v and c.ns:PlayerKey() == key and v.hand and v.handNo .. ":" .. #v.hand.log == sig then
                        local legal = c.ns.Poker:MyLegal(v)
                        if legal and not c.ns.Poker.pending then
                            worst = math.max(worst, world.now - startedAt[sig])
                            seen = seen + 1
                            c.ns.Poker:Play(v, legal.check and "check" or "call")
                        end
                    end
                end
            end
            world:Advance(0.25)
        end
        assert.is_true(seen > 20, "turns played " .. seen)
        assert.is_true(worst < 15, "worst turn lag " .. worst)
        for _, st in ipairs(tbl.seats) do assert.are.equal(0, st.miss or 0) end
    end)

    it("sends table whispers on the game prefix only to copies that listen there", function()
        local host, bob = players[1], players[2]
        local prefixes = {}
        local send = host.ns.Comm.SendCommMessage
        host.ns.Comm.SendCommMessage = function(self, prefix, text, ch, target, ...)
            if ch == "WHISPER" then prefixes[#prefixes + 1] = prefix end
            return send(self, prefix, text, ch, target, ...)
        end
        host.ns.Comm.gameLane[bob.ns:PlayerKey()] = nil
        host.ns.Comm:Send("PK_ACK", { id = "x" }, "WHISPER", bob.ns:PlayerKey(), "ALERT")
        host.ns.Comm.gameLane[bob.ns:PlayerKey()] = true
        host.ns.Comm:Send("PK_ACK", { id = "x" }, "WHISPER", bob.ns:PlayerKey(), "ALERT")
        host.ns.Comm:Send("PING", {}, "WHISPER", bob.ns:PlayerKey(), "ALERT")
        assert.are.same({ "GHOST", "GHOSTGAME", "GHOST" }, prefixes)
    end)

    it("sends one table at a time and only the newest one to each seat", function()
        local tbl = openTable()
        local host = players[1]
        world:Advance(40)
        host.ns.Poker.lanes = {}
        host.buckets = { [host.ns.Comm.PREFIX] = { left = 0, at = world.now },
            [host.ns.Comm.GAME_PREFIX] = { left = 0, at = world.now } }
        local sent = spyStates(host)
        for _ = 1, 6 do host.ns.Poker:Broadcast(tbl) end
        local waiting = 0
        for _ in pairs(host.ns.Poker.lanes[tbl.id] and host.ns.Poker.lanes[tbl.id].wants or {}) do
            waiting = waiting + 1
        end
        assert.are.equal(1, #sent)
        assert.are.equal(#players - 1, waiting)
    end)

    it("sends the table to the seat whose turn it is ahead of the others", function()
        local tbl = openTable()
        local host = players[1]
        local hand = tbl._hand
        if hand.players[hand.toAct].key == host.ns:PlayerKey() then
            local v = host.ns.Poker.tables[tbl.id]
            local legal = host.ns.Poker:MyLegal(v)
            host.ns.Poker:Play(v, legal.check and "check" or "call")
        end
        world:Advance(40)
        local sent = spyStates(host)
        host.ns.Poker.lanes = {}
        host.ns.Poker:Broadcast(tbl)
        assert.are.equal(tbl._hand.players[tbl._hand.toAct].key, sent[1])
    end)

    it("adds the seconds a turn spent waiting in the send queue to that turn's clock", function()
        local tbl = openTable()
        local host = players[1]
        local stretched = false
        for _ = 1, 200 do
            local hand = tbl._hand
            if hand and tbl.phase == "bet" and hand.toAct then
                local key = hand.players[hand.toAct].key
                if key == host.ns:PlayerKey() then
                    local legal = host.ns.Poker:MyLegal(host.ns.Poker.tables[tbl.id])
                    host.ns.Poker:Play(host.ns.Poker.tables[tbl.id], legal.check and "check" or "call")
                else
                    local turn = tbl.handNo .. ":" .. #hand.log
                    local before = tbl.deadline
                    world:Advance(0.25)
                    if tbl.stretched == turn and tbl.deadline > before then stretched = true end
                    for _, c in ipairs(players) do
                        local v = c.ns.Poker.tables[tbl.id]
                        local legal = v and c.ns:PlayerKey() == key and c.ns.Poker:MyLegal(v)
                        if legal then c.ns.Poker:Play(v, legal.check and "check" or "call") end
                    end
                end
            end
            if stretched then break end
            world:Advance(0.5)
        end
        assert.is_true(stretched)
        assert.is_true(tbl.deadline - world.now <= (tbl.turn or 30) + host.ns.Poker.LAG_CAP)
    end)

    it("shows each player the turn within seconds at a five player table", function()
        local tbl = openTable()
        local host = players[1]
        local timeouts = 0
        local auto = host.ns.Poker._auto
        host.ns.Poker._auto = function(self, tb, ...)
            timeouts = timeouts + 1
            return auto(self, tb, ...)
        end
        local due, start, worst, acts = {}, {}, 0, 0
        for _ = 1, 400 do
            world:Advance(0.5)
            local hand = tbl._hand
            if hand and hand.toAct then
                local turn = hand.players[hand.toAct].key .. tbl.handNo .. ":" .. #hand.log
                start[turn] = start[turn] or world.now
            end
            for _, c in ipairs(players) do
                local v = c.ns.Poker.tables[tbl.id]
                local legal = v and v.hand and c.ns.Poker:MyLegal(v)
                if legal then
                    local sig = c.ns:PlayerKey() .. v.handNo .. ":" .. #v.hand.log
                    if not due[sig] then worst = math.max(worst, world.now - (start[sig] or world.now)) end
                    due[sig] = due[sig] or world.now + 3
                    if world.now >= due[sig] and due[sig] > 0 then
                        due[sig] = 0
                        acts = acts + 1
                        c.ns.Poker:Play(v, legal.check and "check" or "call")
                    end
                end
            end
        end
        assert.is_true(acts >= 18)
        assert.is_true(worst <= 15)
        assert.are.equal(0, timeouts)
    end)
end)
