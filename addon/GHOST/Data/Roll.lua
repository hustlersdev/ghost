-- Roll runs a loot roll in a group. The loot master starts one for an item, every raider with GHOST is shown the
-- roll window, and each raider answers with the game's own /roll: 1-100 for main spec and 1-99 for off spec, so
-- nobody has to trust a number GHOST made up and a raider without GHOST takes part by typing the same commands.
-- Pass sends nothing to chat and only tells the other copies.
--
-- Every copy reads the rolls from the game's system messages itself, so the list is the same everywhere without
-- passing rolls around. The messages that do travel go on the party or raid channel and carry only the roll: the
-- item, the rule, the +1 counts, a pass and the award. A roll is held in memory only and never saved.
--
-- A raider who reloads or joins in the middle of a roll asks for it, and the loot master answers with the roll as
-- it stands. The award carries the final list, so every copy ends on the list the loot master saw.

local ADDON, ns = ...

local Roll = ns:NewModule("Roll")

Roll.DURATION = 30
Roll.MS, Roll.OS = 100, 99
-- Under DKP the roll takes bids instead, and every new bid puts the clock back to this many seconds, so nobody
-- takes an item in the last moment.
Roll.BID_RESET = 15
-- The loot master's copy calls out this many last seconds, then hands the item to the top roll.
Roll.COUNTDOWN = 5

local function isSecret(value)
    return issecretvalue and issecretvalue(value) or false
end

------------------------------------------------------------------------------------------------------------
-- Pure helpers, kept on the module so the specs can reach them
------------------------------------------------------------------------------------------------------------

-- ParseRoll reads a /roll result from the game's system message and returns the name, the roll and its range.
function Roll._parseRoll(text)
    if type(text) ~= "string" or isSecret(text) or type(RANDOM_ROLL_RESULT) ~= "string" then return nil end
    local p = RANDOM_ROLL_RESULT:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
    p = "^" .. p:gsub("%%%%s", "(.+)"):gsub("%%%%d", "(%%d+)") .. "$"
    local name, roll, low, high = text:match(p)
    if not name then return nil end
    return name, tonumber(roll), tonumber(low), tonumber(high)
end

-- SpecOf names the choice a roll's range stands for, or nil for a range the rule does not use.
function Roll._specOf(low, high)
    if low ~= 1 then return nil end
    if high == Roll.MS then return "ms" end
    if high == Roll.OS then return "os" end
    return nil
end

-- Rank orders the rolls the way the rule ranks them. A main spec roll always beats an off spec roll. With +1 on,
-- among main spec rolls the lowest count wins and the roll decides only between equal counts; off spec rolls
-- rank on the roll alone. Each entry is { key, roll, spec, count }.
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

------------------------------------------------------------------------------------------------------------
-- The group
------------------------------------------------------------------------------------------------------------

local function channel()
    if IsInRaid and IsInRaid() then return "RAID" end
    if IsInGroup and IsInGroup() then return "PARTY" end
    return nil
end

-- Group lists the members of the player's party or raid by key, with whether each leads or is the master looter.
function Roll:Group()
    local out = {}
    if IsInRaid and IsInRaid() and GetRaidRosterInfo then
        for i = 1, (GetNumGroupMembers and GetNumGroupMembers() or 0) do
            local name, rank, _, _, _, _, _, _, _, _, isML = GetRaidRosterInfo(i)
            if type(name) == "string" and not isSecret(name) then
                out[ns:NameKey(name)] = { lead = rank == 2, ml = isML and true or false }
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

-- MayRun says whether a player may start and award rolls: the master looter, or the group's leader when nobody is.
function Roll:MayRun(key)
    local group = self:Group()
    local anyML = false
    for _, g in pairs(group) do anyML = anyML or g.ml end
    local g = group[key]
    if not g then return false end
    if anyML then return g.ml end
    return g.lead
end

------------------------------------------------------------------------------------------------------------
-- The session
------------------------------------------------------------------------------------------------------------

local function itemId(link)
    return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

-- Begin opens a roll from a start message, on the loot master's copy and every other.
function Roll:_begin(d, lm)
    self.session = {
        id = d.id, link = d.link, item = itemId(d.link), rule = d.rule or "msos", plusOne = d.plus and true or false,
        counts = type(d.pc) == "table" and d.pc or {}, boss = d.boss, lm = lm,
        started = GetTime and GetTime() or 0, duration = tonumber(d.dur) or Roll.DURATION,
        rolls = {}, passed = {}, ignored = {}, bids = {}, award = nil, res = {},
    }
    -- Under soft reserve only the item's reservers roll on it; with none it falls back to main spec over off spec.
    for _, key in ipairs(type(d.res) == "table" and d.res or {}) do
        if type(key) == "string" then self.session.res[key] = true end
    end
    -- A roll sent to a raider who asked for it comes with what has happened so far.
    if type(d.left) == "number" and d.left >= 0 and d.left <= self.session.duration then
        self.session.started = self.session.started - (self.session.duration - d.left)
    end
    if type(d.sofar) == "string" then self:_takeList(d.sofar) end
    for _, key in ipairs(type(d.passed) == "table" and d.passed or {}) do
        if type(key) == "string" and #key <= 64 then self.session.passed[key] = true end
    end
    ns:Fire("ROLL_CHANGED", self.session)
end

-- TakeList replaces the rolls, or the bids under DKP, with a list in the form the award keeps.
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

-- OnRoll adds a /roll result to the open roll. A roll outside the two ranges, or a second roll from the same
-- player, is kept aside for the loot master to see.
function Roll:_onRoll(key, roll, low, high)
    local s = self.session
    if not s or s.award or not key then return false end
    local spec = Roll._specOf(low, high)
    local reserved = s.rule == "sr" and next(s.res) ~= nil
    if reserved then spec = s.res[key] and spec == "ms" and "sr" or nil end
    if not spec or s.rolls[key] then
        s.ignored[#s.ignored + 1] = { key = key, roll = roll, low = low, high = high }
        ns:Fire("ROLL_CHANGED", s)
        return false
    end
    s.rolls[key] = { roll = roll, spec = spec }
    s.passed[key] = nil
    ns:Fire("ROLL_CHANGED", s)
    return true
end

-- RollsText keeps the ranked rolls with the award, short enough for the ledger.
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

-- RankBids orders DKP bids from the highest; an equal bid keeps the one made first.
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

-- OnBid takes a DKP bid. A bid must beat the bidder's last one and stay within their points, which every copy
-- reads from its own ledger.
function Roll:_onBid(key, bid)
    local s = self.session
    if not s or s.award or s.rule ~= "dkp" or not key then return false end
    bid = tonumber(bid)
    if not bid or bid < 1 or bid ~= math.floor(bid) then return false end
    local held = s.bids[key]
    local balance = ns.Ledger and ns.Ledger:DKP()[key] or 0
    if (held and bid <= held.bid) or bid > balance then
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

function Roll:TimeLeft()
    local s = self.session
    if not s or s.award then return 0 end
    return math.max(0, s.started + s.duration - (GetTime and GetTime() or 0))
end

------------------------------------------------------------------------------------------------------------
-- The loot master's side
------------------------------------------------------------------------------------------------------------

local function say(text)
    if Roll.session and Roll.session.test then
        ns:Print("Test roll, " .. text)
        return
    end
    local ch = channel()
    if not ch then return end
    -- In a raid the loot master's lines go out as a raid warning, which takes the raid's leader or an assistant;
    -- anyone else says them in raid chat.
    if ch == "RAID" and ((UnitIsGroupLeader and UnitIsGroupLeader("player"))
        or (UnitIsGroupAssistant and UnitIsGroupAssistant("player"))) then
        ch = "RAID_WARNING"
    end
    ns.Comm:Say(text, ch)
end

-- Send tells the group about the open roll, except for a test roll, which never leaves this copy.
local function send(kind, d, ch)
    if Roll.session and Roll.session.test then return end
    ns.Comm:Send(kind, d, ch, nil, "ALERT")
end

-- StartTest opens a practice roll that only this copy sees: the same window and buttons, with three made-up
-- raiders who answer over a few seconds. Nothing goes to the group, chat or the ledger, awarding it writes nothing,
-- the player's own Main spec and Off spec roll here without /roll, and a real roll may start over it.
Roll.TEST_RAIDERS = { { "Testtank", "ms" }, { "Testhealer", "os" }, { "Testrogue", "pass" } }

function Roll:StartTest(link)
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
    if C_Timer then
        for i, t in ipairs(Roll.TEST_RAIDERS) do
            C_Timer.After(i * 2, function()
                local s = self.session
                if not s or s.id ~= id or s.award then return end
                if t[2] == "pass" then
                    s.passed[t[1]] = true
                    ns:Fire("ROLL_CHANGED", s)
                else
                    self:_onRoll(t[1], math.random(1, t[2] == "ms" and Roll.MS or Roll.OS), 1,
                        t[2] == "ms" and Roll.MS or Roll.OS)
                end
            end)
        end
    end
    return true
end

-- Start opens a roll for an item and tells the group. The rule and the +1 counts come from the night being run.
function Roll:Start(link)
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
    local counts = (plusOne and ev and Ledger:PlusCounts(ev.id)) or {}
    local boss = ns.Loot and ns.Loot.LastBoss and ns.Loot:LastBoss()
    -- A group's own soft reserve, for a run with players from outside the guild, counts like the night's rule.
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
        say("GHOST roll, " .. link .. ", /roll 100 main spec, /roll 99 off spec" .. secs)
    end
    self:_countdown(d.id)
    return true
end

-- Countdown runs on the loot master's copy: it calls out each of the last seconds, and when the time is up it
-- ends the roll. A DKP bid that puts the clock back starts the count again.
function Roll:_countdown(id)
    if not C_Timer then return end
    local function tick()
        local s = self.session
        if not s or s.id ~= id or s.award or s.lm ~= ns:PlayerKey() then return end
        local left = self:TimeLeft()
        if left <= 0 then return self:_finish() end
        local n = math.ceil(left)
        if n > Roll.COUNTDOWN then
            s.called = nil
        elseif n ~= s.called then
            s.called = n
            say(tostring(n))
        end
        C_Timer.After(0.25, tick)
    end
    C_Timer.After(0.25, tick)
end

-- Finish ends a roll whose time is up. A clear top roll wins and is announced. With no rolls, a tie at the top or
-- DKP bids, the raid is told and the loot master awards it by hand.
function Roll:_finish()
    local s = self.session
    if not s or s.award or s.ended then return end
    s.ended = true
    local ranked = self:Ranked()
    local top, second = ranked[1], ranked[2]
    local function name(key) return ns.UI and ns.UI.MemberName and ns.UI.MemberName(key) or key end
    if not top then
        say(s.link .. ", no rolls")
    elseif s.rule == "dkp" then
        say(s.link .. ", bidding closed, top bid " .. name(top.key) .. ", " .. top.bid)
    elseif second and second.spec == top.spec and second.count == top.count and second.roll == top.roll then
        say(s.link .. ", tie between " .. name(top.key) .. " and " .. name(second.key) .. ", the loot master picks")
    else
        return self:Award(top.key)
    end
    ns:Fire("ROLL_CHANGED", s)
end

-- Award hands the item to a player: the top of the list when no key is given. The award is remembered so the
-- loot recorder writes the roll with the item when the game hands it over.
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
        pick = ranked[1]
    end
    if not pick then return false end
    local award = { to = pick.key, roll = pick.roll, spec = pick.spec, how = pick.roll and "won" or "lm",
        n = #ranked, rolls = Roll._rollsText(ranked), cost = pick.bid }
    self:_settle(award)
    send("ROLL_AWARD", { id = s.id, to = award.to, roll = award.roll, spec = award.spec, how = award.how,
        cost = award.cost, list = award.rolls }, channel() or "RAID")
    local name = ns.UI and ns.UI.MemberName and ns.UI.MemberName(award.to) or award.to
    say(s.link .. ", won by " .. name .. (award.roll and (", " .. award.roll) or ""))
    return true
end

-- Settle hands the item to the guild bank or to disenchanting instead of a player.
function Roll:Settle(how)
    local s = self.session
    if not s or s.award or s.lm ~= ns:PlayerKey() then return false end
    if how ~= "de" and how ~= "bank" then return false end
    self:_settle({ how = how, n = #self:Ranked(), rolls = Roll._rollsText(self:Ranked()) })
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

function Roll:_settle(award)
    local s = self.session
    s.award = award
    if s.test then
        ns:Fire("ROLL_CHANGED", s)
        return
    end
    -- The loot master's recorder writes the item with its roll when the game reports who received it.
    local listed = s.lm == ns:PlayerKey() and ns.Loot and s.item and ns.Loot.IndexOf and ns.Loot:IndexOf(s.item)
    if listed then
        ns.Loot:Settle(listed, award.to, award)
    elseif s.lm == ns:PlayerKey() and ns.Loot and s.item then
        -- Two of the same item may be awarded before either is looted, so the awards for an item wait in a line.
        ns.Loot.pending = ns.Loot.pending or {}
        local line = ns.Loot.pending[s.item] or {}
        ns.Loot.pending[s.item] = line
        line[#line + 1] = { to = award.to, any = award.to == nil, how = award.how, roll = award.roll,
            spec = award.spec, n = award.n, rolls = award.rolls, cost = award.cost }
    end
    ns:Fire("ROLL_CHANGED", s)
end

------------------------------------------------------------------------------------------------------------
-- The raider's side
------------------------------------------------------------------------------------------------------------

-- Bid sends the player's DKP bid to the group, and counts it here at once.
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

-- Answer rolls for the player: main spec and off spec through the game's /roll, and Pass through the group.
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
    -- A test roll rolls here instead of with the game's /roll, which the group would see.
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

------------------------------------------------------------------------------------------------------------
-- Messages
------------------------------------------------------------------------------------------------------------

local function fromGroup(channelName)
    return channelName == "RAID" or channelName == "PARTY" or channelName == "INSTANCE_CHAT"
end

local function onStart(d, sender, ch)
    if not fromGroup(ch) or type(d.id) ~= "string" or not itemId(d.link) then return end
    if not Roll:MayRun(sender) then return end
    -- The answer to another raider's ask is a roll this copy already has.
    if Roll.session and Roll.session.id == d.id then return end
    Roll:_begin(d, sender)
end

-- The loot master answers a raider who has no roll showing with the open roll as it stands.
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
        sofar = Roll._rollsText(Roll:Ranked()), passed = #passed > 0 and passed or nil }, ch, nil, "ALERT")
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
    -- The list the loot master awarded from replaces this copy's own, which may have missed a roll.
    if type(d.list) == "string" then Roll:_takeList(d.list) end
    s.award = { to = type(d.to) == "string" and d.to or nil, roll = tonumber(d.roll), spec = d.spec, how = how,
        cost = tonumber(d.cost) }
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
    -- A roll counts from a member of the group only: a bystander's roll nearby is not seen by the whole raid.
    local key = ns:NameKey(name)
    if not key or not Roll:Group()[key] then return end
    Roll:_onRoll(key, roll, low, high)
end

-- Alt-click on an item in the loot window or the bags starts a roll for it, for the loot master. The game sends
-- every modified click on an item through HandleModifiedItemClick, so one hook covers both.
local function onModifiedClick(link)
    if not (IsAltKeyDown and IsAltKeyDown()) or (IsShiftKeyDown and IsShiftKeyDown())
        or (IsControlKeyDown and IsControlKeyDown()) then return end
    if type(link) ~= "string" or isSecret(link) or not link:find("|Hitem:", 1, true) then return end
    if not Roll:MayRun(ns:PlayerKey()) then return end
    if Roll:Busy() then return end
    Roll:Start(link)
end

-- Busy says whether a roll is open that still has its loot master. A roll left open by a loot master who has gone,
-- or is no longer the loot master, does not stop the new one from starting the next.
function Roll:Busy()
    local s = self.session
    if not s or s.award or s.test then return false end
    return s.lm == ns:PlayerKey() or self:MayRun(s.lm)
end

function Roll:OnLogin()
    if not C_Timer then return end
    C_Timer.After(6, function()
        local ch = channel()
        if ch and not Roll.session then ns.Comm:Send("ROLL_ASK", {}, ch, nil, "NORMAL") end
    end)
end

function Roll:OnInit()
    if hooksecurefunc and HandleModifiedItemClick then hooksecurefunc("HandleModifiedItemClick", onModifiedClick) end
    ns.Comm:Register("ROLL_START", onStart)
    ns.Comm:Register("ROLL_PASS", onPass)
    ns.Comm:Register("ROLL_BID", onBid)
    ns.Comm:Register("ROLL_AWARD", onAward)
    ns.Comm:Register("ROLL_END", onEnd)
    ns.Comm:Register("ROLL_ASK", onAsk)
    ns:On("CHAT_MSG_SYSTEM", onSystem)
    -- Leaving the group drops the roll, which was only ever held in memory.
    ns:On("GROUP_LEFT", function()
        if Roll.session then
            Roll.session = nil
            ns:Fire("ROLL_CHANGED", nil)
        end
    end)
end
