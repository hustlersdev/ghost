local helpers = require("helpers")

describe("Ledger void entries", function()
    local L
    before_each(function() L = helpers.client({ login = false }):Load().ns.Ledger end)
    local seq = 0
    local function entry(a, t, k, d)
        seq = seq + 1
        return L._clean({ a = a, s = seq, t = t, k = k, d = d })
    end
    local ranks = { ["Gm-Realm"] = 0, ["Off-Realm"] = 1, ["Ann-Realm"] = 4, ["Bob-Realm"] = 4 }
    local function rankOf(k) return ranks[k] end
    local function team(a, t, id)
        return entry(a, t, "team.create", { id = id, name = id, size = 10, leader = a })
    end

    it("skips a voided entry and keeps both lines in the log", function()
        local t = team("Off-Realm", 10, "core")
        local v = entry("Off-Realm", 20, "void", { id = L._id(t), why = "made by mistake" })
        local s = L._replay({ v, t }, rankOf)
        assert.is_nil(s.teams.core)
        assert.are.equal(v, s.voided[L._id(t)])
        local first, last = s.log[1], s.log[#s.log]
        assert.are.equal("Off-Realm", first.voided)
        assert.are.equal(t, first.src)
        assert.are.equal("void", last.k)
        assert.is_truthy(last.text:find("made by mistake", 1, true))
    end)

    it("ignores a member's void and a void of a signed game or a void", function()
        local t = team("Off-Realm", 10, "core")
        local game = entry("Ann-Realm", L.SIGN_FROM + 5, "pk.game", { id = "p1", variant = "holdem",
            players = "Ann-Realm=50,Bob-Realm=-50" })
        local ok = entry("Bob-Realm", L.SIGN_FROM + 6, "pk.ok", { id = "p1" })
        local byMember = entry("Bob-Realm", 20, "void", { id = L._id(t) })
        local onGame = entry("Off-Realm", L.SIGN_FROM + 10, "void", { id = L._id(game) })
        local onOk = entry("Off-Realm", L.SIGN_FROM + 11, "void", { id = L._id(ok) })
        local onVoid = entry("Gm-Realm", L.SIGN_FROM + 12, "void", { id = L._id(onGame) })
        local s = L._replay({ t, game, ok, byMember, onGame, onOk, onVoid }, rankOf)
        assert.is_not_nil(s.teams.core)
        assert.is_not_nil(s.poker.p1)
        assert.is_true(s.pokerOk.p1["Bob-Realm"])
        assert.are.same({}, s.voided)
        local nets = {}
        for _, g in ipairs(L._countedPoker(s)) do nets[g.id] = g.players end
        assert.are.equal("Ann-Realm=50,Bob-Realm=-50", nets.p1)
    end)

    it("lets only the Guild Master void a Guild Master kind", function()
        local set = entry("Gm-Realm", 10, "guild.set", { officerRank = 2 })
        local byOfficer = entry("Off-Realm", 20, "void", { id = L._id(set) })
        local s = L._replay({ set, byOfficer }, rankOf)
        assert.are.equal(2, s.officerRank)
        assert.are.same({}, s.voided)
        local byGm = entry("Gm-Realm", 30, "void", { id = L._id(set) })
        s = L._replay({ set, byOfficer, byGm }, rankOf)
        assert.is_nil(s.officerRank)
        assert.are.equal(byGm, s.voided[L._id(set)])
    end)

    it("judges a void by the rank its author held before it", function()
        local t = team("Off-Realm", 10, "core")
        local before = entry("Gm-Realm", 15, "rank", { r = { ["Bob-Realm"] = 4 } })
        local v = entry("Bob-Realm", 20, "void", { id = L._id(t) })
        local after = entry("Gm-Realm", 30, "rank", { r = { ["Bob-Realm"] = 1 } })
        local plan = L._replay({ t, before, v, after }, function(k) return k == "Bob-Realm" and 1 or ranks[k] end)
        assert.is_not_nil(plan.teams.core)
        assert.are.same({}, plan.voided)
    end)

    it("applies the target again when its only void turns out not to count", function()
        local t = team("Off-Realm", 10, "core")
        local gone = { ["Off-Realm"] = 1 }
        local v = entry("Old-Realm", 20, "void", { id = L._id(t) })
        local rec = entry("Gm-Realm", 5, "rank", { r = { ["Old-Realm"] = 1 } })
        local down = entry("Gm-Realm", 15, "rank", { r = { ["Old-Realm"] = 5 } })
        local s = L._replay({ t, v, rec, down }, function(k) return gone[k] or ranks[k] end)
        assert.is_not_nil(s.teams.core)
        assert.are.same({}, s.voided)
    end)

    it("leaves the counted poker memo and the derived state of a replay alone", function()
        local game = entry("Ann-Realm", 10, "pk.game", { id = "p1", variant = "holdem",
            players = "Ann-Realm=50,Bob-Realm=-50" })
        local t = team("Off-Realm", 11, "core")
        local v = entry("Off-Realm", 20, "void", { id = L._id(t) })
        local s = L._replay({ game, t, v }, rankOf)
        assert.are.equal(1, #L._countedPoker(s))
        assert.is_false(L._extend(s, entry("Off-Realm", 30, "void", { id = L._id(game) })))
        local again = team("Off-Realm", 31, "again")
        again.s = t.s
        assert.is_false(L._extend(s, again))
    end)
end)

describe("Ledger void and resync between clients", function()
    local world
    before_each(function() world = helpers.world() end)

    local function login(name, opts)
        opts = opts or {}
        opts.name = name
        opts.seed = opts.seed or #name * 101
        return (helpers.client(opts, world))
    end

    local function idOf(client, kind)
        for id, e in pairs(client.ns:GuildData().ledger.entries) do
            if e.k == kind then return id end
        end
    end

    local function setRank(client, rank)
        client:GuildRow().rankIndex = rank
        client.rankIndex = rank
        for _, c in ipairs(world:Online()) do c:Fire("GUILD_ROSTER_UPDATE", true) end
        world:Advance(2)
    end

    it("voids a wrong loot award and every copy takes the points back", function()
        local gm = login("Gm", { rankIndex = 0, officer = true })
        local off = login("Off", { rankIndex = 1, officer = true })
        local bob = login("Bob", { rankIndex = 4 })
        world:Advance(30)
        assert.is_true(off.ns.Ledger:Add("loot.add", { id = "l1", item = 19019, to = "Bob-Realm", cost = 50 }))
        world:Advance(10)
        assert.are.equal(-50, bob.ns.Ledger:DKP()["Bob-Realm"])
        assert.are.equal(-50, gm.ns.Ledger:DKP()["Bob-Realm"])
        local id = idOf(off, "loot.add")
        assert.is_false(bob.ns.Ledger:MayVoid(id))
        assert.is_false(bob.ns.Ledger:Void(id))
        assert.is_true(off.ns.Ledger:MayVoid(id))
        assert.is_true(off.ns.Ledger:Void(id, "went to the wrong player"))
        world:Advance(10)
        for _, c in ipairs({ gm, off, bob }) do
            assert.is_nil(c.ns.Ledger:DKP()["Bob-Realm"])
            assert.is_nil(c.ns.Ledger:State().loot.l1)
            assert.is_not_nil(c.ns.Ledger:State().voided[id])
            assert.are.same({}, c.errors)
        end
        assert.is_false(off.ns.Ledger:MayVoid(id))
    end)

    it("refuses a member's void sent over the wire", function()
        login("Gm", { rankIndex = 0, officer = true })
        local off = login("Off", { rankIndex = 1, officer = true })
        local bob = login("Bob", { rankIndex = 4 })
        world:Advance(30)
        assert.is_true(off.ns.Ledger:Add("loot.add", { id = "l1", item = 19019, to = "Bob-Realm", cost = 50 }))
        world:Advance(10)
        local id = idOf(off, "loot.add")
        local led = bob.ns:GuildData().ledger
        bob.ns.Comm:Send("LEDGER", { e = { { a = "Bob-Realm", s = (led.seq or 0) + 1, t = bob.ns.Ledger:Now(),
            k = "void", d = { id = id } } } }, "GUILD", nil, "NORMAL")
        world:Advance(10)
        assert.are.equal(-50, off.ns.Ledger:DKP()["Bob-Realm"])
        assert.is_not_nil(off.ns.Ledger:State().loot.l1)
        assert.are.same({}, off.errors)
    end)

    it("hides the target of a void that arrived before it", function()
        local gm = login("Gm", { rankIndex = 0, officer = true })
        login("Off", { rankIndex = 1, officer = true })
        world:Advance(30)
        local L = gm.ns.Ledger
        local now = L:Now()
        L:State()
        assert.is_true(L:Store({ a = "Off-Realm", s = 90, t = now - 10, k = "void", d = { id = "Off-Realm#80" } },
            true))
        assert.is_not_nil(L:State().voidOf["Off-Realm#80"])
        assert.is_true(L:Store({ a = "Off-Realm", s = 80, t = now - 20, k = "loot.add",
            d = { id = "l9", item = 19019, to = "Bob-Realm", cost = 20 } }, true))
        assert.is_nil(L:State().loot.l9)
        assert.is_not_nil(L:State().voided["Off-Realm#80"])
        assert.are.same({}, gm.errors)
    end)

    it("keeps this character's own entries on a resync and catches the rest up from peers", function()
        local gm = login("Gm", { rankIndex = 0, officer = true })
        local ann = login("Ann", { rankIndex = 4 })
        world:Advance(30)
        assert.is_true(gm.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }))
        assert.is_true(ann.ns.Ledger:Add("need", { list = "19019" }))
        world:Advance(20)
        local led = ann.ns:GuildData().ledger
        local mine = idOf(ann, "need")
        led.entries["Ann-Realm#999999"] = { a = "Ann-Realm", s = 999999, t = ann.ns.Ledger:Now(), k = "need",
            d = { list = "1" }, prov = true }
        local total = 0
        for _ in pairs(led.entries) do total = total + 1 end
        local dropped = ann.ns.Ledger:Resync()
        assert.are.equal(total - 2, dropped)
        assert.is_not_nil(led.entries[mine])
        assert.is_not_nil(led.entries["Ann-Realm#999999"])
        assert.is_nil(ann.ns.Ledger:State().teams.t1)
        world:Advance(60)
        assert.is_not_nil(ann.ns.Ledger:State().teams.t1)
        local after = 0
        for _ in pairs(led.entries) do after = after + 1 end
        assert.are.equal(total, after)
        assert.are.same({}, ann.errors)
    end)

    it("leaves nothing doubted or waiting after a resync of an honest copy", function()
        local gm = login("Gm", { rankIndex = 0, officer = true })
        local off = login("Off", { rankIndex = 1, officer = true })
        local bob = login("Bob", { rankIndex = 4 })
        login("Cy", { rankIndex = 4 })
        world:Advance(30)
        assert.is_true(off.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Off-Realm" }))
        world:Advance(10)
        setRank(off, 3)
        world:Advance(60)
        assert.are.equal(3, bob.ns.Ledger:State().ranks["Off-Realm"])
        gm:Logout()
        world:Advance(5)
        local before = bob.ns.Ledger:Status().entries
        assert.is_not_nil(bob.ns.Ledger:State().teams.t1)
        bob.ns.Ledger:Resync()
        world:Advance(120)
        local st = bob.ns.Ledger:State()
        assert.is_not_nil(st.teams.t1)
        assert.are.same({}, st.doubted)
        assert.are.equal(0, bob.ns.Ledger:Status().waiting)
        assert.are.equal(before, bob.ns.Ledger:Status().entries)
        assert.are.equal(3, st.ranks["Off-Realm"])
        assert.are.same({}, bob.errors)
    end)
    it("resyncs from /ghost resync only after the confirm, and from Settings after a confirm", function()
        local gm = login("Gm", { rankIndex = 0, officer = true })
        local ann = login("Ann", { rankIndex = 4, skipUI = false, allowMissing = true })
        world:Advance(30)
        assert.is_true(gm.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }))
        world:Advance(20)
        local led = ann.ns:GuildData().ledger
        ann.env.SlashCmdList.GHOST("resync")
        assert.is_not_nil(led.entries[idOf(gm, "team.create")])
        ann.env.SlashCmdList.GHOST("resync confirm")
        assert.is_nil(led.entries[idOf(gm, "team.create")])
        world:Advance(60)
        assert.is_not_nil(ann.ns.Ledger:State().teams.t1)
        ann.ns.UI:Toggle("settings")
        world:Advance(1)
        ann.ns.UI:ShowSettings("profile")
        world:Advance(1)
        local function find(text, from)
            for i = #ann.frames, from or 1, -1 do
                local f = ann.frames[i]
                if f.frameType == "Button" and f.GetText and f:GetText() == text and f:IsShown() then return f end
            end
        end
        local button = find("Resync")
        assert.is_not_nil(button)
        local mark = #ann.frames
        button.scripts.OnClick(button, "LeftButton")
        local yes = find("Resync", mark + 1)
        assert.is_not_nil(yes)
        assert.is_not_nil(led.entries[idOf(gm, "team.create")])
        yes.scripts.OnClick(yes, "LeftButton")
        assert.is_nil(ann.ns.Ledger:State().teams.t1)
        world:Advance(60)
        assert.is_not_nil(ann.ns.Ledger:State().teams.t1)
        assert.are.same({}, ann.errors)
    end)
    it("gives no trust from before a resync to a relayed copy that differs from the one held", function()
        local gm = login("Gm", { rankIndex = 0, officer = true })
        local ann = login("Ann", { rankIndex = 4 })
        world:Advance(30)
        assert.is_true(gm.ns.Ledger:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }))
        world:Advance(20)
        local id = idOf(gm, "team.create")
        local real = gm.ns:GuildData().ledger.entries[id]
        gm:Logout()
        world:Advance(5)
        local L = ann.ns.Ledger
        local led = ann.ns:GuildData().ledger
        L:Resync()
        assert.is_not_nil(led.resync.memo[id])
        assert.is_true(L:Store({ a = real.a, s = real.s, t = real.t, k = real.k,
            d = { id = "t1", name = "Forged", size = 20, leader = "Gm-Realm" } }, false))
        assert.is_true(led.entries[id].prov)
        assert.is_not_nil(led.resync.memo[id])
        led.entries[id] = nil
        L:Changed()
        assert.is_true(L:Store({ a = real.a, s = real.s, t = real.t, k = real.k, d = real.d }, false))
        assert.is_nil(led.entries[id].prov)
        assert.is_nil(led.resync.memo[id])
        assert.are.equal("Core", L:State().teams.t1.name)
        assert.are.same({}, ann.errors)
    end)
end)
