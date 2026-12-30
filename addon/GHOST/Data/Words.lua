local ADDON, ns = ...

local Words = ns:NewModule("Words")

Words.TRIES = 6
Words.LETTERS = 5
Words.MISSED = 7
Words.LAUNCH = 20817
Words.KEEP = 400
Words.SHARE_DELAY = 30
Words.STEP = 6

local LIST = ns.WordList
local LORE = ns.WarcraftWords

local function now()
    return GetServerTime and GetServerTime() or time()
end

local function flat(text)
    return (text:gsub("%s+", " "):gsub("^ ", ""):gsub("([^ ])$", "%1 "))
end

local answers, guesses, lore
local function load()
    if answers then return end
    answers, guesses, lore = flat(LIST.answers), " " .. flat(LIST.guesses), flat(LORE.answers)
end

local function at(list, i)
    return list:sub((i - 1) * Words.STEP + 1, (i - 1) * Words.STEP + Words.LETTERS)
end

function Words.Count()
    load()
    return #answers / Words.STEP
end

function Words.Answer(i)
    load()
    return at(answers, i)
end

function Words.LoreCount()
    load()
    return #lore / Words.STEP
end

function Words.Lore(i)
    load()
    return at(lore, i)
end

function Words.Known(word, endless)
    if type(word) ~= "string" or not word:find("^%l%l%l%l%l$") then return false end
    load()
    local spaced = " " .. word .. " "
    return ((" " .. answers):find(spaced, 1, true) or guesses:find(spaced, 1, true)
        or (endless and (" " .. lore):find(spaced, 1, true))) ~= nil
end

local function shuffled(n, seed)
    local list = {}
    for i = 1, n do list[i] = i end
    for i = n, 2, -1 do
        seed = (seed * 214013 + 2531011) % 2147483648
        local j = math.floor(seed / 65536) % i + 1
        list[i], list[j] = list[j], list[i]
    end
    return list
end

local orders = {}
function Words.Order(round)
    if orders.round ~= round then
        orders.round, orders.list = round, shuffled(Words.Count(), (round * 7919 + 20261230) % 2147483648)
    end
    return orders.list
end

function Words.For(day)
    local n = Words.Count()
    local k = day - Words.LAUNCH
    return Words.Answer(Words.Order(math.floor(k / n))[k % n + 1])
end

function Words:Clock()
    return ns.Ledger and ns.Ledger:Now() or now()
end

function Words:Day()
    return math.floor(self:Clock() / 86400)
end

function Words:Left()
    return 86400 - self:Clock() % 86400
end

function Words.Number(day) return day - Words.LAUNCH + 1 end

function Words.Score(guess, answer)
    local out, spare = {}, {}
    for i = 1, Words.LETTERS do
        local a, b = guess:sub(i, i), answer:sub(i, i)
        if a == b then
            out[i] = "hit"
        else
            spare[b] = (spare[b] or 0) + 1
        end
    end
    for i = 1, Words.LETTERS do
        local a = guess:sub(i, i)
        if not out[i] then
            if (spare[a] or 0) > 0 then
                out[i] = "near"
                spare[a] = spare[a] - 1
            else
                out[i] = "miss"
            end
        end
    end
    return out
end

local WORTH = { miss = 1, near = 2, hit = 3 }
function Words.Keys(tries, answer)
    local keys = {}
    for _, guess in ipairs(tries) do
        for i, mark in ipairs(Words.Score(guess, answer)) do
            local letter = guess:sub(i, i)
            if not keys[letter] or WORTH[mark] > WORTH[keys[letter]] then keys[letter] = mark end
        end
    end
    return keys
end

local function db()
    ns.db = ns.db or {}
    if type(ns.db.words) ~= "table" then ns.db.words = {} end
    return ns.db.words
end

function Words:Today()
    local d, day = db(), self:Day()
    if type(d.today) ~= "table" or type(d.today.tries) ~= "table" or (d.today.day or 0) < day
        or (d.today.day > day + 1) or d.today.v ~= LIST.version then
        d.today = { day = day, v = LIST.version, tries = {} }
    end
    return d.today
end

local function deal(e)
    e.seed, e.at, e.tries, e.done = math.random(1, 1000000000), 1, {}, nil
end

function Words:Endless()
    local d = db()
    local e = d.endless
    if type(e) ~= "table" or type(e.tries) ~= "table" or type(e.seed) ~= "number" or type(e.at) ~= "number" then
        e = { won = 0 }
        d.endless = e
    end
    if e.v ~= LORE.version then
        deal(e)
        e.v = LORE.version
    end
    return e
end

function Words:NextEndless()
    local e = self:Endless()
    if not e.done then return end
    if e.at >= Words.LoreCount() then deal(e) else e.at, e.tries, e.done = e.at + 1, {}, nil end
    ns:Fire("WORDS_CHANGED")
end

function Words:Game(endless)
    if endless then return self:Endless() end
    return self:Today()
end

local bag = {}
function Words:AnswerTo(t)
    if t.day then return Words.For(t.day) end
    if bag.seed ~= t.seed then bag.seed, bag.list = t.seed, shuffled(Words.LoreCount(), t.seed) end
    return Words.Lore(bag.list[t.at])
end

function Words:Guess(word, endless)
    word = tostring(word or ""):lower()
    local t = self:Game(endless)
    if t.done then return nil, "done" end
    if #word < Words.LETTERS then return nil, "short" end
    if not Words.Known(word, endless) then return nil, "unknown" end
    for _, old in ipairs(t.tries) do
        if old == word then return nil, "again" end
    end
    t.tries[#t.tries + 1] = word
    if word == self:AnswerTo(t) then
        t.done = #t.tries
    elseif #t.tries >= Words.TRIES then
        t.done = Words.MISSED
    end
    if t.done and endless then
        if t.done <= Words.TRIES then t.won = (t.won or 0) + 1 end
    elseif t.done then
        self:Finished(t)
    end
    ns:Fire("WORDS_CHANGED")
    return t.done and (t.done <= Words.TRIES and "won" or "lost") or "next"
end

function Words:Finished(t)
    local d = db()
    local won = t.done <= Words.TRIES
    d.p = (d.p or 0) + 1
    d.w = (d.w or 0) + (won and 1 or 0)
    d.s = won and ((d.last == t.day - 1 and d.lastWon and d.s or 0) + 1) or 0
    d.b = math.max(d.b or 0, d.s)
    d.last, d.lastWon, d.lastTries, d.lastV = t.day, won, t.done, t.v
    if ns.Self and ns.Self.Schedule then ns.Self:Schedule(Words.SHARE_DELAY, true) end
end

local function whole(v, lo, hi)
    return type(v) == "number" and v == math.floor(v) and v >= lo and v <= hi
end

function Words.Clean(wd, today)
    if type(wd) ~= "table" then return nil end
    if not whole(wd.d, Words.LAUNCH - 1, (today or Words:Day()) + 1) or not whole(wd.n, 1, Words.MISSED) then
        return nil
    end
    local days = wd.d - Words.LAUNCH + 2
    if not whole(wd.v, 1, 1000) or not whole(wd.w, 0, days) or not whole(wd.s, 0, wd.w) then return nil end
    if (wd.n == Words.MISSED) ~= (wd.s == 0) then return nil end
    return { d = wd.d, n = wd.n, v = wd.v, w = wd.w, s = wd.s }
end

function Words:Shared()
    local d = db()
    if not d.last then return nil end
    return Words.Clean({ d = d.last, n = d.lastTries, v = d.lastV, w = d.w, s = d.s })
end

function Words:Stats()
    local d = db()
    local s = d.s or 0
    if (d.last or 0) < self:Day() - 1 then s = 0 end
    return { played = d.p or 0, won = d.w or 0, streak = s, best = d.b or 0 }
end

function Words:Board(which)
    local day = self:Day()
    local function pick(wd)
        if not wd then return nil end
        if which == "today" then
            return wd.d == day and wd.v == LIST.version and wd or nil
        end
        if wd.w == 0 then return nil end
        return { d = wd.d, n = wd.n, w = wd.w, s = wd.d >= day - 1 and wd.s or 0 }
    end
    return ns.Roster:Standings(function(report) return pick(Words.Clean(report.wd, day)) end,
        function() return pick(self:Shared()) end, function(a, b)
            if which == "today" and a.n ~= b.n then return a.n < b.n end
            if a.s ~= b.s then return a.s > b.s end
            return a.w > b.w
        end)
end
