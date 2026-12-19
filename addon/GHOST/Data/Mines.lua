local ADDON, ns = ...

local Mines = ns:NewModule("Mines")

Mines.LEVELS = {
    b = { key = "b", label = "Beginner", w = 9, h = 9, n = 10 },
    i = { key = "i", label = "Intermediate", w = 16, h = 16, n = 40 },
    e = { key = "e", label = "Expert", w = 30, h = 16, n = 99 },
}
Mines.ORDER = { "b", "i", "e" }
Mines.FASTEST = { b = 5, i = 60, e = 240 }
Mines.SLOWEST = 9999
Mines.CUSTOM = { minW = 9, maxW = 30, minH = 9, maxH = 24, minN = 10 }
Mines.SHARE_DELAY = 30

local function now()
    return GetServerTime and GetServerTime() or time()
end

local function clamp(v, lo, hi)
    v = math.floor(tonumber(v) or lo)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

function Mines.MaxMines(w, h)
    return (w - 1) * (h - 1)
end

function Mines.Custom(w, h, n)
    local c = Mines.CUSTOM
    w, h = clamp(w, c.minW, c.maxW), clamp(h, c.minH, c.maxH)
    return w, h, clamp(n, c.minN, Mines.MaxMines(w, h))
end

function Mines.New(w, h, n, level)
    local spec = Mines.LEVELS[level]
    if spec then
        w, h, n = spec.w, spec.h, spec.n
    else
        w, h, n = Mines.Custom(w, h, n)
        level = "c"
    end
    return { w = w, h = h, n = n, level = level, cells = w * h, mine = {}, open = {}, mark = {}, opened = 0,
        flags = 0, state = "ready" }
end

function Mines.XY(g, i)
    return (i - 1) % g.w + 1, math.floor((i - 1) / g.w) + 1
end

function Mines.Index(g, x, y)
    return (y - 1) * g.w + x
end

function Mines.Around(g, i)
    local x, y = Mines.XY(g, i)
    local out = {}
    for dy = -1, 1 do
        for dx = -1, 1 do
            local nx, ny = x + dx, y + dy
            if (dx ~= 0 or dy ~= 0) and nx >= 1 and nx <= g.w and ny >= 1 and ny <= g.h then
                out[#out + 1] = (ny - 1) * g.w + nx
            end
        end
    end
    return out
end

function Mines.Count(g, i)
    local n = 0
    for _, j in ipairs(Mines.Around(g, i)) do
        if g.mine[j] then n = n + 1 end
    end
    return n
end

function Mines.Plant(g, safe, rand)
    rand = rand or math.random
    local pool = {}
    for i = 1, g.cells do
        if i ~= safe then pool[#pool + 1] = i end
    end
    for k = 1, g.n do
        local j = rand(k, #pool)
        pool[k], pool[j] = pool[j], pool[k]
        g.mine[pool[k]] = true
    end
end

function Mines.Over(g)
    return g.state == "won" or g.state == "lost"
end

function Mines.Reveal(g, i, clock, rand)
    if Mines.Over(g) or g.open[i] or g.mark[i] == "flag" then return nil end
    if g.state == "ready" then
        Mines.Plant(g, i, rand)
        g.state, g.started = "playing", clock or 0
    end
    if g.mine[i] then
        g.open[i], g.hit, g.state, g.ended = true, i, "lost", clock or 0
        return "lost"
    end
    local stack = { i }
    while #stack > 0 do
        local j = table.remove(stack)
        if not g.open[j] and g.mark[j] ~= "flag" and not g.mine[j] then
            g.open[j], g.mark[j] = true, nil
            g.opened = g.opened + 1
            if Mines.Count(g, j) == 0 then
                for _, k in ipairs(Mines.Around(g, j)) do
                    if not g.open[k] then stack[#stack + 1] = k end
                end
            end
        end
    end
    if g.opened == g.cells - g.n then
        g.state, g.ended = "won", clock or 0
        for k in pairs(g.mine) do
            if g.mark[k] ~= "flag" then
                g.mark[k] = "flag"
                g.flags = g.flags + 1
            end
        end
        return "won"
    end
    return "open"
end

function Mines.Chord(g, i, clock)
    if g.state ~= "playing" or not g.open[i] then return nil end
    local want = Mines.Count(g, i)
    if want == 0 then return nil end
    local around, flags = Mines.Around(g, i), 0
    for _, j in ipairs(around) do
        if g.mark[j] == "flag" then flags = flags + 1 end
    end
    if flags ~= want then return nil end
    local result, lost
    for _, j in ipairs(around) do
        if not g.open[j] and g.mark[j] ~= "flag" then
            if g.mine[j] then
                g.open[j] = true
                g.hit = g.hit or j
                lost = true
            else
                result = Mines.Reveal(g, j, clock) or result
            end
        end
    end
    if lost then
        g.state, g.ended = "lost", clock or 0
        return "lost"
    end
    return result
end

function Mines.Toggle(g, i, marks)
    if Mines.Over(g) or g.open[i] then return nil end
    local m = g.mark[i]
    if not m then
        g.mark[i] = "flag"
        g.flags = g.flags + 1
    elseif m == "flag" then
        g.flags = g.flags - 1
        g.mark[i] = marks and "?" or nil
    else
        g.mark[i] = nil
    end
    return g.mark[i] or "none"
end

function Mines.Left(g)
    return g.n - g.flags
end

function Mines.Tenths(g, clock)
    if not g.started then return 0 end
    local stop = g.ended or clock or g.started
    return math.max(0, math.floor((stop - g.started) * 10))
end

function Mines.Seconds(g, clock)
    if not g.started then return 0 end
    return math.min(999, math.floor(Mines.Tenths(g, clock) / 10) + 1)
end

function Mines.Plausible(level, t)
    local floor = Mines.FASTEST[level]
    return floor ~= nil and type(t) == "number" and t == math.floor(t) and t >= floor and t <= Mines.SLOWEST
end

function Mines.CleanTimes(ms)
    if type(ms) ~= "table" then return nil end
    local out, any = {}, false
    for _, level in ipairs(Mines.ORDER) do
        local t = tonumber(ms[level])
        if t and Mines.Plausible(level, t) then
            out[level] = t
            any = true
        end
    end
    return any and out or nil
end

function Mines.Format(t)
    if not t then return nil end
    return string.format("%d.%d", math.floor(t / 10), t % 10)
end

local function db()
    ns.db = ns.db or {}
    ns.db.msBest = ns.db.msBest or {}
    ns.db.msStats = ns.db.msStats or {}
    return ns.db
end

function Mines:Best(level)
    local b = db().msBest[level]
    if type(b) ~= "table" then return nil end
    return b.t, b.at
end

function Mines:Stats(level)
    local s = db().msStats[level] or {}
    return s.p or 0, s.w or 0
end

function Mines:Shared()
    local out = {}
    for _, level in ipairs(Mines.ORDER) do out[level] = self:Best(level) end
    return Mines.CleanTimes(out)
end

function Mines:Started(g)
    local stats = db().msStats
    stats[g.level] = stats[g.level] or {}
    stats[g.level].p = (stats[g.level].p or 0) + 1
end

function Mines:Finished(g, clock)
    if g.state ~= "won" then return false end
    local stats = db().msStats
    stats[g.level] = stats[g.level] or {}
    stats[g.level].w = (stats[g.level].w or 0) + 1
    local t = Mines.Tenths(g, clock)
    if not Mines.Plausible(g.level, t) then return false end
    local best = self:Best(g.level)
    if best and best <= t then return false end
    db().msBest[g.level] = { t = t, at = now() }
    ns:Fire("MINES_BEST", g.level, t)
    if ns.Self and ns.Self.Schedule then ns.Self:Schedule(Mines.SHARE_DELAY, true) end
    return true
end

function Mines:Board(level)
    local me = ns:PlayerKey()
    local reports, members = {}, {}
    if ns.Roster and ns.Roster.Reports then reports, members = ns.Roster:Reports() end
    local function owner(key, r)
        if r and r.main and (members[r.main] or reports[r.main]) then return r.main end
        return key
    end
    local best = {}
    local function offer(who, t)
        if t and (not best[who] or t < best[who]) then best[who] = t end
    end
    for key, r in pairs(reports) do
        local times = Mines.CleanTimes(r.ms)
        if times and (members[key] or key == me) then offer(owner(key, r), times[level]) end
    end
    if me then offer(owner(me, reports[me]), self:Best(level)) end
    local list = {}
    for who, t in pairs(best) do list[#list + 1] = { key = who, t = t } end
    table.sort(list, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        return a.key < b.key
    end)
    return list
end
