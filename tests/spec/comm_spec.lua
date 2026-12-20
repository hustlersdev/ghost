local helpers = require("helpers")
local Secret = helpers.Secret

local COMM_FILES = {}
for i, f in ipairs(helpers.CORE_FILES) do COMM_FILES[i] = f end
COMM_FILES[#COMM_FILES + 1] = "Sync/Codec.lua"
COMM_FILES[#COMM_FILES + 1] = "Sync/Comm.lua"

local function commClient(opts, world)
    opts = opts or {}
    opts.files = COMM_FILES
    return helpers.client(opts, world)
end

describe("Comm", function()
    describe("pure helpers", function()
        local Comm
        before_each(function() Comm = commClient().ns.Comm end)

        it("finds a secret anywhere in a payload", function()
            assert.is_false(Comm._containsSecret({ a = 1, b = { "x", { y = true } } }))
            assert.is_false(Comm._containsSecret("plain"))
            assert.is_true(Comm._containsSecret(Secret.new()))
            assert.is_true(Comm._containsSecret({ a = { b = { Secret.new() } } }))
            assert.is_true(Comm._containsSecret({ [Secret.new()] = 1 }))
        end)

        it("treats a payload nested deeper than eight levels as unsafe", function()
            local deep = {}
            local t = deep
            for _ = 1, 12 do
                t.next = {}
                t = t.next
            end
            assert.is_true(Comm._containsSecret(deep))
        end)

        it("never whispers an AI seat", function()
            assert.is_false(Comm:Send("PK_STATE", {}, "WHISPER", "*Tyrande", "ALERT"))
        end)

        it("puts the realm back on a sender's name", function()
            assert.are.equal("Bob-Realm", Comm._fullName("Bob", "Realm"))
            assert.are.equal("Bob-Other", Comm._fullName("Bob-Other", "Realm"))
            assert.are.equal("Bob", Comm._fullName("Bob", nil))
            assert.is_nil(Comm._fullName("", "Realm"))
            assert.is_nil(Comm._fullName(nil, "Realm"))
        end)

        it("compares protocol numbers", function()
            assert.are.equal("ok", Comm._compareProtocol(1, 1))
            assert.are.equal("newer", Comm._compareProtocol(2, 1))
            assert.are.equal("older", Comm._compareProtocol(0, 1))
            assert.are.equal("older", Comm._compareProtocol("1", 1))
            assert.are.equal("older", Comm._compareProtocol(nil, 1))
        end)
    end)

    describe("sending", function()
        it("wraps the payload in an envelope on the GHOST prefix", function()
            local c, world = commClient()
            assert.is_true(c.ns.Comm:Send("PING", { x = 1 }, "GUILD"))
            world:Advance(5)
            local sent = helpers.decodeSent(c)
            assert.are.equal(1, #sent)
            local want = { v = 1, sv = c.ns.schema, av = c.ns.version, t = "PING", d = { x = 1 }, g = 1,
                channel = "GUILD" }
            assert.are.same(want, sent[1])
        end)

        it("refuses bad arguments and secrets", function()
            local Comm = commClient().ns.Comm
            assert.is_false(Comm:Send(nil, {}, "GUILD"))
            assert.is_false(Comm:Send("PING", {}, nil))
            assert.is_false(Comm:Send("PING", {}, "WHISPER"))
            assert.is_false(Comm:Send("PING", { name = Secret.new() }, "GUILD"))
            assert.is_false(Comm:Send("PING", {}, "WHISPER", Secret.new()))
            assert.is_false(Comm:Send("PING", {}, Secret.new()))
        end)

        it("holds a chat line through a fight and says it once the lock lifts", function()
            local c, world = helpers.client({ name = "Ann", group = 1 })
            world:Advance(40)
            c:StartEncounter()
            assert.is_true(c.ns.Comm:Say("GHOST roll", "RAID"))
            assert.are.equal(0, #c.chat)
            c:EndEncounter(true)
            c.lockdown = false
            world:Advance(10)
            assert.are.equal("GHOST roll", c.chat[#c.chat].text)
        end)

        it("says a guild line at once while an addon lane is refused and never from a timer", function()
            local c, world = helpers.client({ name = "Ann" })
            world:Advance(40)
            c.env.C_ChatInfo.InChatMessagingLockdown = function() return false end
            c:SetLockdown(true)
            c.ns.Comm:Send("PING", {}, "GUILD", nil, "NORMAL")
            world:Advance(5)
            c:SetLockdown(false)
            assert.are.equal("refused", select(2, c.ns.Comm:IsHeld()))
            local before = #c.chat
            assert.is_true(c.ns.Comm:Say("GHOST Poker line", "GUILD"))
            assert.are.equal(before + 1, #c.chat)
            c:StartEncounter()
            assert.is_false(c.ns.Comm:Say("GHOST Poker later", "GUILD"))
            c:EndEncounter(true)
            c.lockdown = false
            world:Advance(10)
            assert.are_not.equal("GHOST Poker later", c.chat[#c.chat].text)
        end)

        it("keeps guild data off group channels and out of whispers to players outside the guild", function()
            local c, world = helpers.client({ name = "Ann" })
            world:Advance(40)
            local Comm = c.ns.Comm
            assert.is_false(Comm:Send("LEDGER", {}, "RAID"))
            assert.is_false(Comm:Send("REPORT", {}, "PARTY"))
            assert.is_true(Comm:Send("ROLL_PASS", {}, "RAID"))
            assert.is_true(Comm:Send("SR_PICK", {}, "PARTY"))
            assert.is_false(Comm:Send("LEDGER", {}, "WHISPER", "Stranger"))
            assert.is_false(Comm:Send("SR_STATE", {}, "WHISPER", "Stranger"))
            assert.is_false(Comm:Send("SR_STATE", {}, "CHANNEL", "5"))
            local got = 0
            Comm:Register("LEDGER", function() got = got + 1 end)
            Comm:Receive(helpers.envelope(c, "LEDGER", { e = {} }), "RAID", "Pug")
            Comm:Receive(helpers.envelope(c, "LEDGER", { e = {} }), "WHISPER", "Pug")
            assert.are.equal(0, got)
            Comm:Receive(helpers.envelope(c, "LEDGER", { e = {} }), "GUILD", "Pal")
            Comm:Receive(helpers.envelope(c, "LEDGER", { e = {} }), "WHISPER", "Pal")
            assert.are.equal(2, got)
        end)

        it("never passes a secret to SendAddonMessage", function()
            local c, world = commClient()
            c.ns.Comm:Send("PING", { a = Secret.new() }, "GUILD")
            world:Advance(5)
            assert.are.same({}, c.sent)
            assert.are.same({}, c.errors)
        end)

        it("splits a long message into parts that arrive whole", function()
            local world = helpers.world()
            local a = commClient({ name = "Alpha" }, world)
            local b = commClient({ name = "Bravo" }, world)
            local got
            b.ns.Comm:Register("BIG", function(payload) got = payload end)
            local words = {}
            for i = 1, 400 do words[i] = ("word%03d-%x"):format(i, i * 7919) end
            a.ns.Comm:Send("BIG", { words = words }, "GUILD")
            world:Advance(30)
            assert.is_true(#a:SentOn("GHOST") > 1)
            assert.are.same(words, got and got.words)
        end)

        it("calls onSent once, after the last part has left", function()
            local c, world = commClient()
            local calls = {}
            local words = {}
            for i = 1, 400 do words[i] = ("word%03d-%x"):format(i, i * 7919) end
            c.ns.Comm:Send("BIG", { words = words }, "GUILD", nil, "BULK", function(didSend)
                calls[#calls + 1] = { didSend = didSend, parts = #c:SentOn("GHOST") }
            end)
            world:Advance(60)
            local parts = #c:SentOn("GHOST")
            assert.is_true(parts > 1)
            assert.are.same({ { didSend = true, parts = parts } }, calls)
        end)

        it("retries a refused message and gives up after the retries", function()
            local c, world = commClient()
            local result
            c.ns.Comm:Send("PING", {}, "GUILD", nil, "NORMAL", function(didSend) result = didSend end)
            world:Advance(5)
            assert.is_true(result)
            local refused
            c.env.C_ChatInfo.InChatMessagingLockdown = function() return false end
            c:SetLockdown(true)
            c.ns.Comm:Send("PING", {}, "GUILD", nil, "NORMAL", function(didSend) refused = didSend end)
            world:Advance(5)
            assert.is_nil(refused)
            assert.are.equal("refused", select(2, c.ns.Comm:IsHeld()))
            world:Advance(120)
            assert.is_false(refused)

            local late
            c.ns.Comm:Send("PING", {}, "GUILD", nil, "NORMAL", function(didSend) late = didSend end)
            world:Advance(5)
            c:SetLockdown(false)
            world:Advance(60)
            assert.is_true(late)
        end)
    end)

    describe("receiving", function()
        local c, got
        before_each(function()
            c = commClient({ name = "Tester" })
            got = {}
            c.ns.Comm:Register("PING", function(payload, sender, channel)
                got[#got + 1] = { payload, sender, channel }
            end)
        end)

        it("hands the payload, the full sender and the channel to every handler", function()
            local second
            c.ns.Comm:Register("PING", function() second = true end)
            c.ns.Comm:Receive(helpers.envelope(c, "PING", { x = 1 }), "GUILD", "Other")
            assert.are.same({ { { x = 1 }, "Other-Realm", "GUILD" } }, got)
            assert.is_true(second)
        end)

        it("keeps a sender from another realm as it is", function()
            c.ns.Comm.heardInGuild["Far-Elsewhere"] = true
            c.ns.Comm:Receive(helpers.envelope(c, "PING", {}), "WHISPER", "Far-Elsewhere")
            assert.are.equal("Far-Elsewhere", got[1][2])
        end)

        it("reads only listing messages from the public channel", function()
            local listed
            c.ns.Comm:Register("LFG", function() listed = true end)
            c.ns.Comm:Receive(helpers.envelope(c, "PING", {}), "CHANNEL", "Stranger")
            c.ns.Comm:Receive(helpers.envelope(c, "LFG", {}), "CHANNEL", "Stranger")
            assert.are.same({}, got)
            assert.is_true(listed)
        end)

        it("drops a player's listing when they take it down", function()
            local world = helpers.world()
            c = helpers.client({ name = "Recruiter", rankIndex = 0 }, world)
            world:Advance(30)
            c.ns.Comm:Receive(helpers.envelope(c, "LFG", { role = "tank" }), "CHANNEL", "Stranger-Realm")
            assert.is_truthy(c.ns.db.lfgSeen["Stranger-Realm"])
            c.ns.Comm:Receive(helpers.envelope(c, "LFG_OFF", {}), "CHANNEL", "Other-Realm")
            assert.is_truthy(c.ns.db.lfgSeen["Stranger-Realm"])
            c.ns.Comm:Receive(helpers.envelope(c, "LFG_OFF", {}), "CHANNEL", "Stranger-Realm")
            assert.is_nil(c.ns.db.lfgSeen["Stranger-Realm"])
        end)

        it("ignores the player's own echo", function()
            c.ns.Comm:Receive(helpers.envelope(c, "PING", {}), "GUILD", "Tester")
            c.ns.Comm:Receive(helpers.envelope(c, "PING", {}), "GUILD", "Tester-Realm")
            assert.are.same({}, got)
        end)

        it("drops broken text, unknown types and envelopes without a type", function()
            c.ns.Comm:Receive("garbage", "GUILD", "Other")
            c.ns.Comm:Receive(helpers.envelope(c, "UNKNOWN", {}), "GUILD", "Other")
            c.ns.Comm:Receive(c.ns.Codec.Encode({ v = 1, d = {} }), "GUILD", "Other")
            assert.are.same({}, got)
            assert.are.same({}, c.errors)
        end)

        it("gives a handler an empty table when the payload is not one", function()
            c.ns.Comm:Receive(c.ns.Codec.Encode({ v = 1, t = "PING", d = "text" }), "GUILD", "Other")
            assert.are.same({}, got[1][1])
        end)

        it("drops an older protocol silently", function()
            local fired = 0
            c.ns.RegisterCallback(got, "UPDATE_NEEDED", function() fired = fired + 1 end)
            c.ns.Comm:Receive(helpers.envelope(c, "PING", {}, 0), "GUILD", "Other")
            assert.are.equal(0, #got)
            assert.are.equal(0, fired)
        end)

        it("drops a newer protocol and announces UPDATE_NEEDED once", function()
            local owner, fired = {}, {}
            c.ns.RegisterCallback(owner, "UPDATE_NEEDED", function(_, v, sender) fired[#fired + 1] = { v, sender } end)
            c.ns.Comm:Receive(helpers.envelope(c, "PING", {}, 2), "GUILD", "Other")
            c.ns.Comm:Receive(helpers.envelope(c, "PING", {}, 3), "GUILD", "Another")
            assert.are.equal(0, #got)
            assert.are.same({ { 2, "Other-Realm" } }, fired)
            assert.are.equal(2, c.ns.Comm.updateNeeded)
        end)

        it("tells the player once for each newer release a guildmate runs", function()
            local owner, fired = {}, {}
            c.ns.version = "0.1.0-alpha.5"
            c.ns.RegisterCallback(owner, "NEWER_VERSION", function(_, v) fired[#fired + 1] = v end)
            for _, av in ipairs({ "0.1.0-alpha.4", "0.1.0-alpha.6", "0.1.0-alpha.6", "0.1.0", "dev" }) do
                for _, who in ipairs({ "Other", "Second" }) do
                    c.ns.Comm:Receive(c.ns.Codec.Encode({ v = c.ns.protocol, av = av, t = "PING", d = {} }), "GUILD",
                        who)
                end
            end
            assert.are.same({ "0.1.0-alpha.6", "0.1.0" }, fired)
            assert.are.equal("0.1.0", c.ns.Comm.newestVersion)
            for _, line in ipairs(c.printed) do assert.is_nil(line:find("is out", 1, true)) end
        end)

        it("orders release versions", function()
            local cmp = c.ns.Comm.CompareVersions
            assert.are.equal(-1, cmp("0.1.0-alpha.5", "0.1.0-alpha.10"))
            assert.are.equal(-1, cmp("0.1.0-alpha.9", "0.1.0"))
            assert.are.equal(1, cmp("1.0.0", "0.9.9"))
            assert.are.equal(-1, cmp("0.1.0-alpha.5", "0.1.0-beta.1"))
            assert.are.equal(0, cmp("dev", "1.0.0"))
        end)

        it("reports a failing handler and still runs the others", function()
            c.ns.Comm:Register("PING", function() error("handler broke") end)
            local after
            c.ns.Comm:Register("PING", function() after = true end)
            c.ns.Comm:Receive(helpers.envelope(c, "PING", {}), "GUILD", "Other")
            assert.is_true(after)
            assert.are.equal(1, #c.errors)
        end)

        it("ignores secret text, senders and channels", function()
            c.ns.Comm:Receive(Secret.new(), "GUILD", "Other")
            c.ns.Comm:Receive(helpers.envelope(c, "PING", {}), "GUILD", Secret.new())
            c.ns.Comm:Receive(helpers.envelope(c, "PING", {}), Secret.new(), "Other")
            assert.are.same({}, got)
            assert.are.same({}, c.errors)
        end)

        it("only listens on its own prefix", function()
            c.ns.Comm:OnCommReceived("OTHER", helpers.envelope(c, "PING", {}), "GUILD", "Other")
            assert.are.same({}, got)
            c.ns.Comm:OnCommReceived("GHOST", helpers.envelope(c, "PING", {}), "GUILD", "Other")
            assert.are.equal(1, #got)
        end)
    end)

    describe("between two clients", function()
        it("delivers a guild message and a whisper", function()
            local world = helpers.world()
            local a = commClient({ name = "Alpha" }, world)
            local b = commClient({ name = "Bravo" }, world)
            local got = {}
            b.ns.Comm:Register("PING", function(payload, sender, channel)
                got[#got + 1] = { payload.n, sender, channel }
            end)
            a.ns.Comm.heardInGuild["Bravo-Realm"] = true
            b.ns.Comm.heardInGuild["Alpha-Realm"] = true
            a.ns.Comm:Send("PING", { n = 1 }, "GUILD")
            a.ns.Comm:Send("PING", { n = 2 }, "WHISPER", "Bravo-Realm")
            world:Advance(5)
            assert.are.same({ { 1, "Alpha-Realm", "GUILD" }, { 2, "Alpha-Realm", "WHISPER" } }, got)
            assert.are.same({}, a.errors)
            assert.are.same({}, b.errors)
        end)
    end)

    describe("the hold during a boss fight", function()
        it("queues during an encounter and sends when it ends", function()
            local c, world = commClient()
            c:StartEncounter()
            assert.is_true((c.ns.Comm:IsHeld()))
            assert.is_true(c.ns.Comm:Send("PING", { n = 1 }, "GUILD"))
            assert.is_true(c.ns.Comm:Send("PING", { n = 2 }, "GUILD"))
            world:Advance(10)
            assert.are.equal(2, c.ns.Comm:QueueSize())
            assert.are.same({}, c.sent)
            c:EndEncounter(true)
            world:Advance(5)
            assert.are.equal(0, c.ns.Comm:QueueSize())
            local sent = helpers.decodeSent(c)
            assert.are.equal(2, #sent)
            assert.are.equal(1, sent[1].d.n)
            assert.are.equal(2, sent[2].d.n)
        end)

        it("names the reason", function()
            local c = commClient()
            assert.is_false(c.ns.Comm:IsHeld())
            c:SetLockdown(true)
            local held, why = c.ns.Comm:IsHeld()
            assert.is_true(held)
            assert.are.equal("lockdown", why)
            c:SetLockdown(false)
            c:StartEncounter()
            held, why = c.ns.Comm:IsHeld()
            assert.is_true(held)
            assert.are.equal("encounter", why)
        end)

        it("flushes on its own once a lockdown lifts", function()
            local c, world = commClient()
            c:SetLockdown(true)
            c.ns.Comm:Send("PING", {}, "GUILD")
            world:Advance(5)
            assert.are.equal(1, c.ns.Comm:QueueSize())
            c:SetLockdown(false)
            world:Advance(5)
            assert.are.equal(0, c.ns.Comm:QueueSize())
            assert.are.equal(1, #helpers.decodeSent(c))
            assert.are.equal(0, c:PendingTimers())
        end)

        it("keeps only the newest messages when the queue is full", function()
            local c, world = commClient()
            c:StartEncounter()
            for i = 1, c.ns.Comm.MAX_QUEUE + 5 do c.ns.Comm:Send("PING", { n = i }, "GUILD") end
            assert.are.equal(c.ns.Comm.MAX_QUEUE, c.ns.Comm:QueueSize())
            c:EndEncounter()
            world:Advance(120)
            local sent = helpers.decodeSent(c)
            assert.are.equal(6, sent[1].d.n)
        end)

        it("tells a message pushed out of a full queue that it was not sent", function()
            local c = helpers.client()
            c:StartEncounter()
            local told
            c.ns.Comm:Send("PING", { n = 0 }, "GUILD", nil, "BULK", function(ok) told = ok end)
            for i = 1, c.ns.Comm.MAX_QUEUE do c.ns.Comm:Send("PING", { n = i }, "GUILD") end
            assert.is_false(told)
            c:EndEncounter()
        end)

        it("refuses a long message from a group or the public channel before unpacking it", function()
            local c = helpers.client()
            local seen = 0
            c.ns.Comm:Register("ROLL_START", function() seen = seen + 1 end)
            local parts = {}
            for i = 1, 4000 do parts[i] = tostring(i * 7919) end
            local long = helpers.envelope(c, "ROLL_START", { junk = table.concat(parts, ",") })
            assert.is_true(#long > c.ns.Comm.MAX_GROUP_TEXT)
            c.ns.Comm:Receive(long, "RAID", "Stranger-Realm")
            assert.are.equal(0, seen)
            c.ns.Comm:Receive(helpers.envelope(c, "ROLL_START", { id = "r" }), "RAID", "Stranger-Realm")
            assert.are.equal(1, seen)
        end)

        it("keeps the held queue when the game refuses the first send after a fight", function()
            local c, world = commClient()
            c.env.C_ChatInfo.InChatMessagingLockdown = function() return false end
            c:Fire("ENCOUNTER_START", 1, "Boss", 9, 40)
            local results = {}
            for i = 1, 7 do
                c.ns.Comm:Send("PING", { i = i }, "GUILD", nil, "NORMAL", function(ok) results[i] = ok end)
            end
            assert.are.equal(7, c.ns.Comm:QueueSize())
            c:SetLockdown(true)
            c:Fire("ENCOUNTER_END", 1, "Boss", 9, 40, 1)
            world:Advance(1)
            assert.are.equal(7, c.ns.Comm:QueueSize())
            assert.are.same({}, results)
            c:SetLockdown(false)
            world:Advance(60)
            assert.are.equal(0, c.ns.Comm:QueueSize())
            for i = 1, 7 do assert.is_true(results[i]) end
        end)

        it("clears a stale encounter when combat ends without ENCOUNTER_END", function()
            local c, world = commClient()
            c:Fire("ENCOUNTER_START", 1, "Boss", 9, 40)
            c.ns.Comm:Send("PING", {}, "GUILD")
            assert.are.equal(1, c.ns.Comm:QueueSize())
            c:Fire("PLAYER_REGEN_ENABLED")
            world:Advance(5)
            assert.are.equal(0, c.ns.Comm:QueueSize())
            assert.is_false(c.ns.Comm:IsHeld())
        end)
    end)

    describe("lobby host on a newer version", function()
        local function said(c, pattern)
            for _, line in ipairs(c.printed) do
                if line:find(pattern) then return line end
            end
        end

        it("tells a player joining a newer host's lobby to update, once per host", function()
            local c = helpers.client({ name = "Ann" })
            c.ns.Comm.versions["Bob-Realm"] = "99.0.0"
            assert.is_true(c.ns.Comm:WarnHostNewer("Bob-Realm", "poker table"))
            local line = said(c, "^GHOST whispers: ")
            assert.is_truthy(line)
            assert.is_truthy(line:find("runs GHOST 99.0.0", 1, true))
            assert.is_nil(line:lower():find("%f[%a]you%f[%A]"))
            assert.is_false(c.ns.Comm:WarnHostNewer("Bob-Realm", "poker table"))
            local n = #c.printed
            c.ns.Deathroll:Join({ id = "Bob-Realm#1", host = "Bob-Realm" })
            assert.are.equal(n, #c.printed)
        end)

        it("stays quiet for an equal, older or malformed host version", function()
            local c = helpers.client({ name = "Ann" })
            c.ns.Comm.versions["Bob-Realm"] = c.ns.version
            c.ns.Comm.versions["Cat-Realm"] = "0.0.1"
            c.ns.Comm.versions["Dan-Realm"] = "9.9.9|cffff0000x"
            assert.is_false(c.ns.Comm:WarnHostNewer("Bob-Realm", "poker table"))
            assert.is_false(c.ns.Comm:WarnHostNewer("Cat-Realm", "poker table"))
            assert.is_false(c.ns.Comm:WarnHostNewer("Dan-Realm", "poker table"))
            assert.is_false(c.ns.Comm:WarnHostNewer("Eve-Realm", "poker table"))
            assert.is_nil(said(c, "^GHOST whispers: "))
        end)
    end)
end)
