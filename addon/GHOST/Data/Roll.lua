local ADDON, ns = ...

local Roll = ns:NewModule("Roll")

Roll.DURATION = 30
Roll.TIE_DURATION = 15
Roll.MS, Roll.OS = 100, 99
Roll.BID_RESET = 15
Roll.COUNTDOWN = 5
Roll.GRACE = 1.5

local function isSecret(value)
    return issecretvalue and issecretvalue(value) or false
end

function Roll._parseRoll(text)
    if type(text) ~= "string" or isSecret(text) or type(RANDOM_ROLL_RESULT) ~= "string" then return nil end
    local p = RANDOM_ROLL_RESULT:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
    p = "^" .. p:gsub("%%%%s", "(.+)"):gsub("%%%%d", "(%%d+)") .. "$"
    local name, roll, low, high = text:match(p)
    if not name then return nil end
    return name, tonumber(roll), tonumber(low), tonumber(high)
end

function Roll._specOf(low, high)
    if low ~= 1 then return nil end
    if high == Roll.MS then return "ms" end
    if high == Roll.OS then return "os" end
    return nil
end

function Roll._rank(rolls, plusOne, counts)
    local list = {}
    for key, r in pairs(rolls) do
        list[#list + 1] = { key = key, roll = r.roll, spec = r.spec, count = plusOne and (counts and counts[key]) or 0 }
    end
    table.sort(list, function(a, b)
        if a.spec ~= b.spec then return a.spec == "ms" end
        if a.spec == "ms" and a.count ~= b.count then return a.count < b.count end
        if a.roll ~= b.roll then return a.roll > b.roll end
        return a.key < b.key
    end)
    return list
end

local function channel()
    if IsInRaid and IsInRaid() then return "RAID" end
    if IsInGroup and IsInGroup() then return "PARTY" end
    return nil
end

function Roll:Group()
    local out = {}
    if IsInRaid and IsInRaid() and GetRaidRosterInfo then
        for i = 1, (GetNumGroupMembers and GetNumGroupMembers() or 0) do
            local name, rank, _, _, _, _, _, online, _, _, isML = GetRaidRosterInfo(i)
            if type(name) == "string" and not isSecret(name) then
                out[ns:NameKey(name)] = { lead = rank == 2, ml = isML and true or false,
                    online = online and true or false }
            end
        end
        return out
    end
    out[ns:PlayerKey()] = { lead = UnitIsGroupLeader and UnitIsGroupLeader("player") or false }
    for i = 1, 4 do
        local unit = "party" .. i
        local name, realm
        if UnitName then name, realm = UnitName(unit) end
        if type(name) == "string" and not isSecret(name) then
            out[ns:NameKey(name, realm)] = { lead = UnitIsGroupLeader and UnitIsGroupLeader(unit) or false }
        end
    end
    return out
end

function Roll:MayRun(key)
    local group = self:Group()
    local anyML = false
    for _, g in pairs(group) do anyML = anyML or (g.ml and g.online ~= false) end
    local g = group[key]
    if not g then return false end
    if anyML then return g.ml end
    return g.lead
end

local function itemId(link)
    return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

function Roll:_begin(d, lm)
    self.session = {
        id = d.id, link = d.link, item = itemId(d.link), rule = d.rule or "msos", plusOne = d.plus and true or false,
        counts = type(d.pc) == "table" and d.pc or {}, boss = d.boss, lm = lm,
        started = GetTime and GetTime() or 0, duration = tonumber(d.dur) or Roll.DURATION,
        rolls = {}, passed = {}, ignored = {}, again = {}, bids = {}, award = nil, res = {},
        ended = d.ended == true or nil, tie = d.tie == true or nil,
    }
    for _, key in ipairs(type(d.res) == "table" and d.res or {}) do
        if type(key) == "string" then self.session.res[key] = true end
    end
    if type(d.left) == "number" and d.left >= 0 and d.left <= self.session.duration then
        self.session.started = self.session.started - (self.session.duration - d.left)
    end
    if type(d.sofar) == "string" then self:_takeList(d.sofar) end
    for _, key in ipairs(type(d.passed) == "table" and d.passed or {}) do
        if type(key) == "string" and #key <= 64 then self.session.passed[key] = true end
    end
    ns:Fire("ROLL_CHANGED", self.session)
end

function Roll:_takeList(text)
    local s = self.session
    if not s or type(text) ~= "string" or #text > 1300 then return end
    local rolls, bids, n = {}, {}, 0
    for key, spec, roll in text:gmatch("([^,;]+),(%a+),(%d+),%d+") do
        n = n + 1
        if n > 80 then break end
        if s.rule == "dkp" then
            bids[key] = { bid = tonumber(roll), at = n }
        else
            rolls[key] = { roll = tonumber(roll), spec = (spec == "os" or spec == "sr") and spec or "ms" }
        end
    end
    s.rolls, s.bids = rolls, bids
end

function Roll:_onRoll(key, roll, low, high)
    local s = self.session
    if not s or s.award or not key then return false end
    local spec = Roll._specOf(low, high)
    local reserved = s.rule == "sr" and next(s.res) ~= nil
    if reserved then spec = s.res[key] and spec == "ms" and "sr" or nil end
    if s.rolls[key] and not s.ended then
        local again = s.again[key] or { n = 0 }
        again.n, again.roll, again.low, again.high = again.n + 1, roll, low, high
        s.again[key] = again
        ns:Fire("ROLL_CHANGED", s)
        return false
    end
    if not spec or s.ended then
        s.ignored[#s.ignored + 1] = { key = key, roll = roll, low = low, high = high, late = s.ended }
        ns:Fire("ROLL_CHANGED", s)
        return false
    end
    s.rolls[key] = { roll = roll, spec = spec }
    s.passed[key] = nil
    ns:Fire("ROLL_CHANGED", s)
    return true
end

function Roll._rollsText(ranked)
    local parts, size = {}, 0
    for _, r in ipairs(ranked) do
        local part = string.format("%s,%s,%d,%d", r.key, r.spec or "ms", r.roll or 0, r.count or 0)
        if size + #part + 1 > 1200 then break end
        parts[#parts + 1] = part
        size = size + #part + 1
    end
    return #parts > 0 and table.concat(parts, ";") or nil
end

function Roll._rankBids(bids)
    local out = {}
    for key, b in pairs(bids) do out[#out + 1] = { key = key, roll = b.bid, bid = b.bid, at = b.at, spec = "ms",
        count = 0 } end
    table.sort(out, function(x, y)
        if x.bid ~= y.bid then return x.bid > y.bid end
        if x.at ~= y.at then return x.at < y.at end
        return x.key < y.key
    end)
    return out
end

function Roll:Ranked()
    local s = self.session
    if not s then return {} end
    if s.rule == "dkp" then return Roll._rankBids(s.bids) end
    return Roll._rank(s.rolls, s.plusOne, s.counts)
end

function Roll:_onBid(key, bid)
    local s = self.session
    if not s or s.award or s.rule ~= "dkp" or not key then return false end
    bid = tonumber(bid)
    if not bid or bid < 1 or bid ~= math.floor(bid) then return false end
    local held = s.bids[key]
    local balance = ns.Ledger and ns.Ledger:DKP()[key] or 0
    if s.ended or (held and bid <= held.bid) or bid > balance then
        s.ignored[#s.ignored + 1] = { key = key, roll = bid, low = 0, high = balance }
        ns:Fire("ROLL_CHANGED", s)
        return false
    end
    local now = GetTime and GetTime() or 0
    s.bids[key] = { bid = bid, at = now }
    s.passed[key] = nil
    if s.started + s.duration - now < Roll.BID_RESET then s.started = now - (s.duration - Roll.BID_RESET) end
    ns:Fire("ROLL_CHANGED", s)
    return true
end

function Roll:Winner()
    local ranked = self:Ranked()
    local top, second = ranked[1], ranked[2]
    if not top then return nil end
    if self.session.rule ~= "dkp" and second and second.spec == top.spec and second.count == top.count
        and second.roll == top.roll then
        local tied = {}
        for _, r in ipairs(ranked) do
            if r.spec == top.spec and r.count == top.count and r.roll == top.roll then tied[#tied + 1] = r.key end
        end
        return nil, tied
    end
    return top
end

function Roll:Tied()
    local s = self.session
    if not s or not s.ended or s.award then return nil end
    local _, tied = self:Winner()
    if not tied and s.tie and next(s.rolls) == nil then
        tied = {}
        for key in pairs(s.res) do tied[#tied + 1] = key end
        table.sort(tied)
    end
    return tied
end

function Roll:TimeLeft()
    local s = self.session
    if not s or s.award then return 0 end
    return math.max(0, s.started + s.duration - (GetTime and GetTime() or 0))
end

function Roll:Say(text)
    local ch = channel()
    if not ch then return false end
    if ch == "RAID" then
        if (UnitIsGroupLeader and UnitIsGroupLeader("player"))
            or (UnitIsGroupAssistant and UnitIsGroupAssistant("player")) then
            ch = "RAID_WARNING"
        elseif not Roll.toldWarning then
            Roll.toldWarning = true
            ns:Print("Raid warnings need raid lead or assist, so loot calls go to raid chat")
        end
    end
    return ns.Comm:Say(text, ch)
end

local function say(text)
    if Roll.session and Roll.session.test then
        ns:Print("Test roll, " .. text)
        return
    end
    Roll:Say(text)
end

local function send(kind, d, ch)
    if Roll.session and Roll.session.test then return end
    ns.Comm:Send(kind, d, ch, nil, "ALERT")
end

Roll.TEST_RAIDERS = { { "Testtank", "ms" }, { "Testhealer", "os" }, { "Testrogue", "pass" } }
Roll.TEST_TIE = { { "Testtank", "ms", 88 }, { "Testhealer", "ms", 88 }, { "Testrogue", "pass" } }

function Roll:_testRolls(id, raiders)
    if not C_Timer then return end
    for i, t in ipairs(raiders) do
        C_Timer.After(i * 2, function()
            local s = self.session
            if not s or s.id ~= id or s.award then return end
            if t[2] == "pass" then
                s.passed[t[1]] = true
                ns:Fire("ROLL_CHANGED", s)
            else
                local high = t[2] == "ms" and Roll.MS or Roll.OS
                self:_onRoll(t[1], t[3] or math.random(1, high), 1, high)
            end
        end)
    end
end

function Roll:StartTest(link, tie)
    if self:Busy() then
        ns:Print("A real roll is open, finish it first")
        return false
    end
    if not itemId(link) then
        link = GetItemInfo and select(2, GetItemInfo(6948))
        if not itemId(link) then
            ns:Print("/ghost roll test, item link")
            return false
        end
    end
    local id = "test" .. tostring(GetTime and GetTime() or 0)
    self:_begin({ id = id, link = link, rule = "msos", dur = Roll.DURATION }, ns:PlayerKey())
    self.session.test = true
    ns:Print("Test roll, on this copy only. Nothing is sent or recorded.")
    self:_countdown(id)
    self:_testRolls(id, tie and Roll.TEST_TIE or Roll.TEST_RAIDERS)
    return true
end

function Roll:Start(link)
    if ns.Comm and ns.Comm.IsHeld and channel() and ns.Comm:IsHeld(channel()) then
        ns:Print("Roll not started, messages are held until the fight ends")
        return false
    end
    local open = self.session
    if open and open.ended and not open.award and not open.test and open.lm == ns:PlayerKey() then
        ns:Print("Award or cancel " .. open.link .. " first")
        ns:Fire("ROLL_REVIEW", open)
        return false
    end
    local ch = channel()
    if not ch then
        ns:Print("Rolls need a party or raid")
        return false
    end
    if not itemId(link) then
        ns:Print("No item link")
        return false
    end
    if not self:MayRun(ns:PlayerKey()) then
        ns:Print("Rolls are for the loot master")
        return false
    end
    local Ledger = ns.Ledger
    local ev = ns.Loot and ns.Loot:RunNow()
    local team = ev and ev.team
    local rule, plusOne = "msos", false
    if Ledger and Ledger.RuleFor then rule, plusOne = Ledger:RuleFor(team) end
    local held = team and Ledger and Ledger.HardReserve and Ledger:HardReserve(team, itemId(link))
    if held then return self:HardAward(link, held) end
    local counts = (plusOne and ev and Ledger:PlusCounts(ev.id)) or {}
    local boss = ns.Loot and ns.Loot.LastBoss and ns.Loot:LastBoss()
    local group = ns.SoftRes and ns.SoftRes.session
    if group and rule ~= "dkp" then rule = "sr" end
    local res = rule == "sr" and ev and Ledger:Reservers(ev.id, itemId(link)) or {}
    if group then
        local seen = {}
        for _, key in ipairs(res) do seen[key] = true end
        for _, key in ipairs(ns.SoftRes:Reservers(itemId(link))) do
            if not seen[key] then res[#res + 1] = key end
        end
    end
    local d = { id = (Ledger and Ledger.NewId and Ledger:NewId("r")) or tostring(GetTime and GetTime() or 0),
        link = link, rule = rule, plus = plusOne or nil, pc = counts, boss = boss, dur = Roll.DURATION,
        res = res and #res > 0 and res or nil }
    self:_begin(d, ns:PlayerKey())
    ns.Comm:Send("ROLL_START", d, ch, nil, "ALERT")
    local secs = ", " .. Roll.DURATION .. " seconds"
    if rule == "dkp" then
        say("GHOST bids, " .. link .. ", /ghost bid and an amount" .. secs)
    elseif d.res then
        say("GHOST roll, " .. link .. ", reserved by " .. #d.res .. ", reservers /roll 100" .. secs)
    else
        say("GHOST roll, " .. link .. ", /roll 100 MS, /roll 99 OS" .. secs)
    end
    self:_countdown(d.id)
    return true
end

local function listNames(keys)
    local names = {}
    for i, key in ipairs(keys) do names[i] = ns.UI and ns.UI.MemberName and ns.UI.MemberName(key) or key end
    if #names < 2 then return names[1] or "" end
    return table.concat(names, ", ", 1, #names - 1) .. " and " .. names[#names]
end

function Roll:TieBreak()
    local s = self.session
    local tied = s and s.lm == ns:PlayerKey() and self:Tied()
    if not tied then return false end
    return self:TieRoll(s.link, tied, s.first or Roll._rollsText(self:Ranked()), s.boss, s.test and s.id)
end

function Roll:TieRoll(link, tied, first, boss, test)
    local ch = channel()
    if not test then
        if not ch then
            ns:Print("Rolls need a party or raid")
            return false
        end
        if ns.Comm.IsHeld and ns.Comm:IsHeld(ch) then
            ns:Print("Roll not started, messages are held until the fight ends")
            return false
        end
    end
    local id = test and (test .. "t") or (ns.Ledger and ns.Ledger.NewId and ns.Ledger:NewId("r"))
        or tostring(GetTime and GetTime() or 0)
    local d = { id = id, link = link, rule = "sr", boss = boss, dur = Roll.TIE_DURATION, res = tied, tie = true }
    self:_begin(d, ns:PlayerKey())
    self.session.first, self.session.test = first, test and true or nil
    ns:Fire("ROLL_CHANGED", self.session)
    send("ROLL_START", d, ch)
    say("GHOST tiebreaker, " .. link .. ", " .. listNames(tied) .. " /roll 100, " .. Roll.TIE_DURATION .. " seconds")
    self:_countdown(id)
    if test then
        local raiders = {}
        for _, key in ipairs(tied) do
            if key ~= ns:PlayerKey() then raiders[#raiders + 1] = { key, "ms" } end
        end
        self:_testRolls(id, raiders)
    end
    return true
end

function Roll:HardAward(link, held)
    local id = itemId(link)
    local award = { to = held.to, how = held.to and "hr" or "bank", n = 0 }
    local listed = ns.Loot and ns.Loot.IndexOf and ns.Loot:IndexOf(id)
    if listed then
        ns.Loot:Settle(listed, held.to, award)
    elseif ns.Loot then
        ns.Loot:AddPending(id, { to = held.to, any = held.to == nil, how = award.how, n = 0 })
    end
    local name = held.to and (ns.UI and ns.UI.MemberName and ns.UI.MemberName(held.to) or held.to)
    say(link .. (name and (", hard reserved for " .. name) or ", hard reserved for the guild bank"))
    return true
end

function Roll:_countdown(id)
    if not C_Timer then return end
    local function tick()
        local s = self.session
        if not s or s.id ~= id or s.award or s.lm ~= ns:PlayerKey() then return end
        local left = s.started + s.duration - (GetTime and GetTime() or 0)
        if left <= -Roll.GRACE then return self:_finish() end
        local n = math.ceil(left)
        if n > Roll.COUNTDOWN then
            s.called = nil
        elseif n >= 1 and n ~= s.called then
            s.called = n
            say(tostring(n))
        end
        C_Timer.After(0.25, tick)
    end
    C_Timer.After(0.25, tick)
end

function Roll:_finish()
    local s = self.session
    if not s or s.award or s.ended then return end
    s.ended = true
    local ranked = self:Ranked()
    local top, tied = self:Winner()
    local function name(key) return ns.UI and ns.UI.MemberName and ns.UI.MemberName(key) or key end
    if #ranked == 0 then
        say(s.link .. ", no rolls")
    elseif s.rule == "dkp" then
        say(s.link .. ", bidding closed, top bid " .. name(top.key) .. ", " .. top.bid)
    elseif tied then
        local rest = #tied == 2 and name(tied[2]) or ((#tied - 1) .. " more")
        say(s.link .. ", tie between " .. name(tied[1]) .. " and " .. rest .. ", the loot master picks")
    else
        say(s.link .. ", rolls closed, " .. name(top.key) .. " leads (" .. Roll._rollText(top, s.tie) .. ")")
    end
    if not s.test then
        send("ROLL_CLOSED", { id = s.id, list = Roll._rollsText(ranked) }, channel() or "RAID")
    end
    ns:Fire("ROLL_CHANGED", s)
    ns:Fire("ROLL_REVIEW", s)
end

Roll.SPEC_SAY = { ms = "MS", os = "OS", sr = "soft reserve" }

function Roll._rollText(r, tie)
    if tie then return "tiebreaker " .. r.roll end
    return (Roll.SPEC_SAY[r.spec] and (Roll.SPEC_SAY[r.spec] .. " ") or "") .. r.roll
end

function Roll._wonText(link, name, award, tie)
    local why
    if award.cost then
        why = award.cost .. " DKP"
    elseif award.roll then
        why = Roll._rollText(award, tie)
    end
    return link .. " won by " .. name .. (why and (" (" .. why .. ")") or "")
end

function Roll:_firstRoll(award)
    local first = ns.Ledger._rollsOf(self.session.first)
    local out = { to = award.to, how = award.how, n = #first, rolls = self.session.first }
    for _, r in ipairs(first) do
        if r.key == award.to then out.roll, out.spec, out.how = r.roll, r.spec, "won" end
    end
    return out
end

function Roll:Award(key)
    local s = self.session
    if not s or s.award or s.lm ~= ns:PlayerKey() then return false end
    local ranked = self:Ranked()
    local pick
    if key then
        for _, r in ipairs(ranked) do
            if r.key == key then pick = r end
        end
        pick = pick or { key = key }
    else
        pick = s.ended and self:Winner() or (not s.ended and ranked[1]) or nil
    end
    if not pick then return false end
    local award = { to = pick.key, roll = pick.roll, spec = pick.spec, how = pick.roll and "won" or "lm",
        n = #ranked, rolls = Roll._rollsText(ranked), cost = pick.bid }
    self:_settle(award, s.first and self:_firstRoll(award))
    send("ROLL_AWARD", { id = s.id, to = award.to, roll = award.roll, spec = award.spec, how = award.how,
        cost = award.cost, list = award.rolls }, channel() or "RAID")
    local name = ns.UI and ns.UI.MemberName and ns.UI.MemberName(award.to) or award.to
    say(Roll._wonText(s.link, name, award, s.tie))
    return true
end

function Roll:Settle(how)
    local s = self.session
    if not s or s.award or s.lm ~= ns:PlayerKey() then return false end
    if how ~= "de" and how ~= "bank" then return false end
    local award = { how = how, n = #self:Ranked(), rolls = Roll._rollsText(self:Ranked()) }
    if s.first then award.n, award.rolls = #ns.Ledger._rollsOf(s.first), s.first end
    self:_settle(award)
    send("ROLL_AWARD", { id = s.id, how = how }, channel() or "RAID")
    say(s.link .. ", " .. (how == "de" and "disenchanted" or "to the guild bank"))
    return true
end

function Roll:Cancel()
    local s = self.session
    if not s then return false end
    if s.lm == ns:PlayerKey() and not s.award then
        send("ROLL_END", { id = s.id }, channel() or "RAID")
        say(s.link .. ", roll cancelled")
    end
    self.session = nil
    ns:Fire("ROLL_CHANGED", nil)
    return true
end

function Roll:_settle(award, record)
    local s = self.session
    s.award = award
    if s.test then
        ns:Fire("ROLL_CHANGED", s)
        return
    end
    award = record or award
    local listed = s.lm == ns:PlayerKey() and ns.Loot and s.item and ns.Loot.IndexOf and ns.Loot:IndexOf(s.item)
    if listed then
        ns.Loot:Settle(listed, award.to, award)
    elseif s.lm == ns:PlayerKey() and ns.Loot and s.item then
        ns.Loot:AddPending(s.item, { to = award.to, any = award.to == nil, how = award.how, roll = award.roll,
            spec = award.spec, n = award.n, rolls = award.rolls, cost = award.cost })
    end
    ns:Fire("ROLL_CHANGED", s)
end

function Roll:Bid(amount)
    local s = self.session
    if not s or s.award or s.rule ~= "dkp" then return false end
    local me = ns:PlayerKey()
    if not self:_onBid(me, amount) then
        ns:Print("Bid not taken, higher than the last, within " .. tostring(ns.Ledger:DKP()[me] or 0) .. " points")
        return false
    end
    send("ROLL_BID", { id = s.id, bid = tonumber(amount) }, channel() or "RAID")
    return true
end

function Roll:Answer(choice)
    local s = self.session
    if not s or s.award then return false end
    local me = ns:PlayerKey()
    if s.rolls[me] or s.passed[me] then return false end
    if choice == "pass" then
        s.passed[me] = true
        send("ROLL_PASS", { id = s.id }, channel() or "RAID")
        ns:Fire("ROLL_CHANGED", s)
        return true
    end
    local high = choice == "ms" and Roll.MS or (choice == "os" and Roll.OS)
    if not high then return false end
    if s.test then return self:_onRoll(me, math.random(1, high), 1, high) end
    if RandomRoll then
        RandomRoll(1, high)
    elseif C_RandomRoll and C_RandomRoll.RandomRoll then
        C_RandomRoll.RandomRoll(1, high)
    else
        return false
    end
    return true
end

local function fromGroup(channelName)
    return channelName == "RAID" or channelName == "PARTY" or channelName == "INSTANCE_CHAT"
end

local function onStart(d, sender, ch)
    if not fromGroup(ch) or type(d.id) ~= "string" or not itemId(d.link) then return end
    if not Roll:MayRun(sender) then return end
    if Roll.session and Roll.session.id == d.id then return end
    Roll:_begin(d, sender)
end

local lastAsked
local function onAsk(_, sender, ch)
    local s = Roll.session
    if not fromGroup(ch) or not s or s.test or s.award or s.lm ~= ns:PlayerKey() or sender == s.lm then return end
    local t = GetTime and GetTime() or 0
    if lastAsked and t - lastAsked < 3 then return end
    lastAsked = t
    local res, passed = {}, {}
    for key in pairs(s.res) do res[#res + 1] = key end
    for key in pairs(s.passed) do passed[#passed + 1] = key end
    ns.Comm:Send("ROLL_START", { id = s.id, link = s.link, rule = s.rule, plus = s.plusOne or nil, pc = s.counts,
        boss = s.boss, dur = s.duration, res = #res > 0 and res or nil, left = math.floor(Roll:TimeLeft()),
        sofar = Roll._rollsText(Roll:Ranked()), passed = #passed > 0 and passed or nil,
        ended = s.ended, tie = s.tie }, ch, nil, "ALERT")
end

local function onPass(d, sender, ch)
    local s = Roll.session
    if not fromGroup(ch) or not s or s.id ~= d.id or s.award or s.rolls[sender] then return end
    s.passed[sender] = true
    ns:Fire("ROLL_CHANGED", s)
end

local function onBid(d, sender, ch)
    local s = Roll.session
    if not fromGroup(ch) or not s or s.id ~= d.id or sender == ns:PlayerKey() then return end
    Roll:_onBid(sender, d.bid)
end

local function onAward(d, sender, ch)
    local s = Roll.session
    if not fromGroup(ch) or not s or s.id ~= d.id or s.lm ~= sender or s.award then return end
    local how = d.how
    if how ~= "won" and how ~= "lm" and how ~= "de" and how ~= "bank" then return end
    if type(d.list) == "string" then Roll:_takeList(d.list) end
    s.award = { to = type(d.to) == "string" and d.to or nil, roll = tonumber(d.roll), spec = d.spec, how = how,
        cost = tonumber(d.cost) }
    ns:Fire("ROLL_CHANGED", s)
end

local function onClosed(d, sender, ch)
    local s = Roll.session
    if not fromGroup(ch) or not s or s.id ~= d.id or s.lm ~= sender or s.award then return end
    if type(d.list) == "string" then Roll:_takeList(d.list) end
    s.ended = true
    ns:Fire("ROLL_CHANGED", s)
end

local function onEnd(d, sender, ch)
    local s = Roll.session
    if not fromGroup(ch) or not s or s.id ~= d.id or s.lm ~= sender then return end
    Roll.session = nil
    ns:Fire("ROLL_CHANGED", nil)
end

local function onSystem(_, text)
    if not Roll.session then return end
    local name, roll, low, high = Roll._parseRoll(text)
    if not name then return end
    local key = ns:GroupKey(name)
    if not key or not Roll:Group()[key] then return end
    Roll:_onRoll(key, roll, low, high)
end

local function onModifiedClick(link)
    if not (IsAltKeyDown and IsAltKeyDown()) or (IsShiftKeyDown and IsShiftKeyDown())
        or (IsControlKeyDown and IsControlKeyDown()) then return end
    if type(link) ~= "string" or isSecret(link) or not link:find("|Hitem:", 1, true) then return end
    if not Roll:MayRun(ns:PlayerKey()) then return end
    if Roll:Busy() then return end
    Roll:Start(link)
end

function Roll:Busy()
    local s = self.session
    if not s or s.award or s.test then return false end
    return s.lm == ns:PlayerKey() or self:MayRun(s.lm)
end

Roll.KEEP = 3600

function Roll:Save()
    ns.char = ns.char or {}
    local s = self.session
    if not s or s.test or s.award or s.lm ~= ns:PlayerKey() or not ns.Ledger then
        ns.char.roll = nil
        return
    end
    local res, passed = {}, {}
    for key in pairs(s.res) do res[#res + 1] = key end
    for key in pairs(s.passed) do passed[#passed + 1] = key end
    local t = GetTime and GetTime() or 0
    ns.char.roll = { id = s.id, link = s.link, rule = s.rule, plus = s.plusOne or nil, pc = s.counts, boss = s.boss,
        dur = s.duration, res = #res > 0 and res or nil, passed = #passed > 0 and passed or nil,
        sofar = Roll._rollsText(self:Ranked()), ended = s.ended or nil,
        tie = s.tie, first = s.first, at = ns.Ledger:Now() - (t - s.started) }
end

function Roll:Restore()
    ns.char = ns.char or {}
    local d = ns.char.roll
    if type(d) ~= "table" or self.session then return false end
    local now = ns.Ledger and ns.Ledger:Now() or 0
    if not channel() or type(d.at) ~= "number" or now - d.at > Roll.KEEP or not itemId(d.link) then
        ns.char.roll = nil
        return false
    end
    d.left = math.max(0, math.min(tonumber(d.dur) or Roll.DURATION, d.at + (tonumber(d.dur) or Roll.DURATION) - now))
    self:_begin(d, ns:PlayerKey())
    self.session.first = type(d.first) == "string" and d.first or nil
    if d.ended or d.left == 0 then
        self.session.ended = true
        ns:Fire("ROLL_CHANGED", self.session)
        ns:Fire("ROLL_REVIEW", self.session)
    else
        self:_countdown(d.id)
    end
    return true
end

function Roll:OnLogin()
    if not C_Timer then return end
    C_Timer.After(6, function()
        local ch = channel()
        if Roll:Restore() then return end
        if ch and not Roll.session then ns.Comm:Send("ROLL_ASK", {}, ch, nil, "NORMAL") end
    end)
end

function Roll:OnInit()
    ns.RegisterCallback(Roll, "ROLL_CHANGED", function() Roll:Save() end)
    if hooksecurefunc and HandleModifiedItemClick then hooksecurefunc("HandleModifiedItemClick", onModifiedClick) end
    ns.Comm:Register("ROLL_START", onStart)
    ns.Comm:Register("ROLL_PASS", onPass)
    ns.Comm:Register("ROLL_BID", onBid)
    ns.Comm:Register("ROLL_AWARD", onAward)
    ns.Comm:Register("ROLL_END", onEnd)
    ns.Comm:Register("ROLL_CLOSED", onClosed)
    ns.Comm:Register("ROLL_ASK", onAsk)
    ns:On("CHAT_MSG_SYSTEM", onSystem)
    ns:On("GROUP_LEFT", function()
        if Roll.session then
            Roll.session = nil
            ns:Fire("ROLL_CHANGED", nil)
        end
    end)
end
