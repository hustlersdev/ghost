local ADDON, ns = ...

local Crypt = ns:NewModule("Crypt")

Crypt.W, Crypt.H = 9, 18
Crypt.GHOST = 10
Crypt.STONES = 9
Crypt.NEXT = 3
Crypt.PER_LEVEL = 10
Crypt.TOP_SPEED = 15
Crypt.POINTS = { 100, 300, 600, 1000 }
Crypt.MOST_ROWS = 5000
Crypt.LOCK = 0.5
Crypt.SLIDES = 12
Crypt.SOFT = 0.04
Crypt.SHARE_DELAY = 30

local W, H = Crypt.W, Crypt.H

local SHAPES = {
    { box = 3, { 0, 1 }, { 1, 1 }, { 2, 1 } },
    { box = 2, { 0, 0 }, { 0, 1 }, { 1, 1 } },
    { box = 4, { 0, 1 }, { 1, 1 }, { 2, 1 }, { 3, 1 } },
    { box = 2, { 0, 0 }, { 1, 0 }, { 0, 1 }, { 1, 1 } },
    { box = 3, { 1, 0 }, { 0, 1 }, { 1, 1 }, { 2, 1 } },
    { box = 3, { 1, 0 }, { 2, 0 }, { 0, 1 }, { 1, 1 } },
    { box = 3, { 0, 0 }, { 1, 0 }, { 1, 1 }, { 2, 1 } },
    { box = 3, { 2, 0 }, { 0, 1 }, { 1, 1 }, { 2, 1 } },
    { box = 3, { 0, 0 }, { 0, 1 }, { 1, 1 }, { 2, 1 } },
    { box = 1, { 0, 0 } },
}

local TURNS = {}
for id, shape in ipairs(SHAPES) do
    local cells = {}
    for i, c in ipairs(shape) do cells[i] = c end
    TURNS[id] = {}
    for turn = 1, 4 do
        TURNS[id][turn] = cells
        local turned = {}
        for i, c in ipairs(cells) do turned[i] = { shape.box - 1 - c[2], c[1] } end
        cells = turned
    end
end

local NUDGES = { { 0, 0 }, { -1, 0 }, { 1, 0 }, { 0, -1 }, { -2, 0 }, { 2, 0 } }

local function now()
    return GetServerTime and GetServerTime() or time()
end

function Crypt.Cells(id, turn)
    return TURNS[id][turn or 1]
end

local function at(g, x, y)
    return g.grid[(y - 1) * W + x]
end

function Crypt.Gap(g, x)
    if x < 1 or x > W then return nil end
    for y = H, 1, -1 do
        if at(g, x, y) == 0 then return y end
    end
end

function Crypt.Fits(g, id, turn, x, y)
    if id == Crypt.GHOST then
        local gap = Crypt.Gap(g, x)
        return gap ~= nil and y <= gap
    end
    for _, c in ipairs(TURNS[id][turn]) do
        local cx, cy = x + c[1], y + c[2]
        if cx < 1 or cx > W or cy > H then return false end
        if cy >= 1 and at(g, cx, cy) ~= 0 then return false end
    end
    return true
end

function Crypt.Landing(g)
    if g.id == Crypt.GHOST then return Crypt.Gap(g, g.x) or g.y end
    local y = g.y
    while Crypt.Fits(g, g.id, g.turn, g.x, y + 1) do y = y + 1 end
    return y
end

function Crypt.Speed(level)
    return 0.9 * 0.82 ^ (math.min(level, Crypt.TOP_SPEED) - 1)
end

function Crypt.Level(g)
    return 1 + math.floor(g.rows / Crypt.PER_LEVEL)
end

local function draw(g)
    if #g.bag == 0 then
        for id = 1, Crypt.STONES do g.bag[id] = id end
        for i = Crypt.STONES, 2, -1 do
            local j = math.random(1, i)
            g.bag[i], g.bag[j] = g.bag[j], g.bag[i]
        end
    end
    return table.remove(g.bag)
end

local function enter(g, id)
    g.id, g.turn = id, 1
    g.x, g.y = math.floor((W - SHAPES[id].box) / 2) + 1, 1
    g.wait, g.rest, g.slides = 0, 0, 0
    if not Crypt.Fits(g, id, 1, g.x, g.y) then
        g.state = "over"
        return false
    end
    return true
end

local function following(g)
    local id = table.remove(g.queue, 1)
    while #g.queue < Crypt.NEXT do g.queue[#g.queue + 1] = draw(g) end
    g.swapped = nil
    return enter(g, id)
end

function Crypt.New()
    local g = { grid = {}, bag = {}, queue = {}, score = 0, rows = 0, state = "ready" }
    for i = 1, W * H do g.grid[i] = 0 end
    while #g.queue < Crypt.NEXT do g.queue[#g.queue + 1] = draw(g) end
    following(g)
    return g
end

local function grounded(g)
    return not Crypt.Fits(g, g.id, g.turn, g.x, g.y + 1)
end

local function slide(g, raised)
    if raised or g.rest > 0 then
        g.slides = g.slides + 1
        g.rest = 0
    end
end

local function canSlide(g)
    return g.rest == 0 or g.slides < Crypt.SLIDES
end

function Crypt.Move(g, dx)
    if g.state ~= "playing" then return false end
    local x, y = g.x + dx, g.y
    if g.id == Crypt.GHOST then
        local gap = Crypt.Gap(g, x)
        if not gap then return false end
        y = math.min(y, gap)
    end
    if not canSlide(g) or not Crypt.Fits(g, g.id, g.turn, x, y) then return false end
    local raised = y < g.y
    g.x, g.y = x, y
    slide(g, raised)
    return true
end

function Crypt.Turn(g, by)
    if g.state ~= "playing" or g.id == Crypt.GHOST or not canSlide(g) then return false end
    local turn = (g.turn - 1 + by) % 4 + 1
    for _, n in ipairs(NUDGES) do
        local raised = n[2] < 0
        if (not raised or g.slides < Crypt.SLIDES) and Crypt.Fits(g, g.id, turn, g.x + n[1], g.y + n[2]) then
            g.turn, g.x, g.y = turn, g.x + n[1], g.y + n[2]
            slide(g, raised)
            return true
        end
    end
    return false
end

function Crypt.Keep(g)
    if g.state ~= "playing" or g.swapped then return false end
    local kept = g.kept
    g.kept = g.id
    if kept then enter(g, kept) else following(g) end
    g.swapped = true
    return true
end

local function clear(g)
    local gone, kept = {}, {}
    for y = 1, H do
        local full = true
        for x = 1, W do
            if at(g, x, y) == 0 then
                full = false
                break
            end
        end
        if full then
            gone[#gone + 1] = y
        else
            for x = 1, W do kept[#kept + 1] = at(g, x, y) end
        end
    end
    if #gone == 0 then return gone end
    local empty = W * H - #kept
    for i = 1, W * H do g.grid[i] = i <= empty and 0 or kept[i - empty] end
    local level = Crypt.Level(g)
    g.score = g.score + Crypt.POINTS[#gone] * level
    g.rows = g.rows + #gone
    if Crypt.Level(g) > level then table.insert(g.queue, 1, Crypt.GHOST) end
    return gone
end

local function settle(g)
    for _, c in ipairs(TURNS[g.id][g.turn]) do
        local x, y = g.x + c[1], g.y + c[2]
        if y < 1 then
            g.state = "over"
        else
            g.grid[(y - 1) * W + x] = g.id
        end
    end
    if g.state == "over" then return {} end
    local gone = clear(g)
    following(g)
    return gone
end

function Crypt.Drop(g)
    if g.state ~= "playing" then return nil end
    g.y = Crypt.Landing(g)
    return settle(g)
end

function Crypt.Step(g, dt, soft)
    if g.state ~= "playing" then return false end
    if grounded(g) then
        g.wait = 0
        g.rest = g.rest + dt
        if g.rest < Crypt.LOCK then return false end
        return true, settle(g)
    end
    local speed = Crypt.Speed(Crypt.Level(g))
    if soft then speed = math.min(speed, Crypt.SOFT) end
    g.wait = g.wait + dt
    local fell = false
    while g.wait >= speed and not grounded(g) do
        g.wait = g.wait - speed
        g.y, g.rest = g.y + 1, 0
        fell = true
    end
    return fell
end

local function whole(v, lo, hi)
    return type(v) == "number" and v == math.floor(v) and v >= lo and v <= hi
end

function Crypt.Valid(g)
    if type(g) ~= "table" or type(g.grid) ~= "table" or type(g.queue) ~= "table" or type(g.bag) ~= "table" then
        return false
    end
    if g.state ~= "ready" and g.state ~= "playing" and g.state ~= "paused" and g.state ~= "over" then return false end
    for i = 1, W * H do
        if not whole(g.grid[i], 0, Crypt.GHOST) then return false end
    end
    if #g.queue < Crypt.NEXT or #g.queue > Crypt.NEXT + 1 or #g.bag > Crypt.STONES then return false end
    for _, id in ipairs(g.queue) do
        if not whole(id, 1, Crypt.GHOST) then return false end
    end
    for _, id in ipairs(g.bag) do
        if not whole(id, 1, Crypt.STONES) then return false end
    end
    if g.kept ~= nil and not whole(g.kept, 1, Crypt.GHOST) then return false end
    return whole(g.id, 1, Crypt.GHOST) and whole(g.turn, 1, 4) and whole(g.x, -3, W + 3) and whole(g.y, -3, H)
        and whole(g.score, 0, 1e12) and whole(g.rows, 0, 1e6) and type(g.wait) == "number"
        and type(g.rest) == "number" and type(g.slides) == "number"
        and (g.state == "over" or Crypt.Fits(g, g.id, g.turn, g.x, g.y))
end

function Crypt:Game()
    ns.char = ns.char or {}
    local g = ns.char.crypt
    if g ~= self.checked or not g then
        if not Crypt.Valid(g) then g = Crypt.New() end
        if g.state == "playing" then g.state = "paused" end
        ns.char.crypt, self.checked = g, g
    end
    return g
end

local function db()
    ns.db = ns.db or {}
    if type(ns.db.crypt) ~= "table" then ns.db.crypt = {} end
    return ns.db.crypt
end

function Crypt.MostPoints(rows)
    local n = math.floor(rows / Crypt.PER_LEVEL)
    local rest = rows - n * Crypt.PER_LEVEL
    return Crypt.POINTS[4] / 4 * (Crypt.PER_LEVEL * n * (n + 1) / 2 + rest * (n + 1))
end

function Crypt.Clean(cf)
    if type(cf) ~= "table" or not whole(cf.l, 1, Crypt.MOST_ROWS) then return nil end
    if not whole(cf.s, Crypt.POINTS[1] * cf.l, Crypt.MostPoints(cf.l)) or cf.s % 100 ~= 0 then return nil end
    return { s = cf.s, l = cf.l }
end

function Crypt:Best()
    local d = db()
    local best = Crypt.Clean({ s = d.s, l = d.l })
    if best then return best.s, best.l, d.at end
end

function Crypt:Stats()
    local d = db()
    return { played = d.p or 0, rows = d.r or 0, deepest = d.m or 0 }
end

function Crypt:Shared()
    local s, l = self:Best()
    return s and { s = s, l = l } or nil
end

function Crypt:Start()
    local g = self:Game()
    if g.state == "over" then
        g = Crypt.New()
        ns.char.crypt, self.checked = g, g
    end
    if g.state == "ready" then db().p = (db().p or 0) + 1 end
    g.state = "playing"
    ns:Fire("CRYPT_CHANGED")
    return g
end

function Crypt:Pause()
    local g = self:Game()
    if g.state ~= "playing" then return end
    g.state = "paused"
    ns:Fire("CRYPT_CHANGED")
end

function Crypt:Finished(g)
    if g.counted then return false end
    g.counted = true
    local d = db()
    d.r = (d.r or 0) + g.rows
    d.m = math.max(d.m or 0, g.rows)
    local best = self:Best() or 0
    local run = Crypt.Clean({ s = g.score, l = g.rows })
    local better = run ~= nil and run.s > best
    if better then
        d.s, d.l, d.at = run.s, run.l, now()
        g.best = true
        if ns.Self and ns.Self.Schedule then ns.Self:Schedule(Crypt.SHARE_DELAY, true) end
    end
    ns:Fire("CRYPT_CHANGED")
    return better
end

function Crypt:Fresh()
    local g = self:Game()
    if g.state ~= "ready" then
        self:Finished(g)
        g = Crypt.New()
        ns.char.crypt, self.checked = g, g
    end
    return self:Start()
end

function Crypt:Board()
    return ns.Roster:Standings(function(report) return Crypt.Clean(report.cf) end,
        function() return self:Shared() end, function(a, b) return a.s > b.s end)
end

function Crypt.Format(n)
    local text, k = tostring(n), 1
    while k > 0 do text, k = text:gsub("^(%d+)(%d%d%d)", "%1,%2") end
    return text
end
