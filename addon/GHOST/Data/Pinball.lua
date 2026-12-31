local ADDON, ns = ...

local Pinball = ns:NewModule("Pinball")

local sqrt, sin, cos, floor, max, min, abs = math.sqrt, math.sin, math.cos, math.floor, math.max, math.min, math.abs

Pinball.W, Pinball.H = 320, 550
Pinball.BALLS = 3
Pinball.BALL_R = 8
Pinball.MAX_MULT = 5
Pinball.MOST = 999999990
Pinball.SHARE_DELAY = 30
Pinball.SAVE_TIME = 8
Pinball.POINTS = { bumper = 100, sling = 20, target = 250, lit = 50, lane = 200, lanes = 1000, ghost = 2500, well = 500,
    jackpot = 10000 }
Pinball.LETTERS = { "G", "H", "O", "S", "T" }

local STEP = 1 / 240
local LONGEST = 0.05
local GRAVITY = 560
local DRAG = 0.06
local FASTEST = 1150
local R = Pinball.BALL_R
local CENTER = 146
local LANE_X, REST_Y = 296, 496
local LAUNCH_MIN, LAUNCH_MAX, CHARGE_TIME = 480, 1060, 1.1
local FLIP_REST, FLIP_UP = math.rad(28), math.rad(-30)
local FLIP_RISE, FLIP_FALL = 19, 11
local FLIP_L, FLIP_R = 44, 5
local FLIP_BOUNCE = 0.42
local BUMPER_KICK, SLING_KICK = 330, 300
local WELL_HOLD, WELL_REST = 0.9, 0.7
local STUCK_SPEED, STUCK_TIME = 14, 2.5
local CELL = 40

Pinball.FLIPPERS = { { x = CENTER - 54, y = 478, side = 1 }, { x = CENTER + 54, y = 478, side = -1 } }
Pinball.FLIPPER = { length = FLIP_L, radius = FLIP_R, rest = FLIP_REST, up = FLIP_UP }
Pinball.BUMPERS = { { x = 108, y = 176, r = 18 }, { x = 184, y = 176, r = 18 }, { x = 146, y = 236, r = 18 } }
Pinball.LANES = { { x = 118, y = 90 }, { x = 146, y = 90 }, { x = 174, y = 90 } }
Pinball.WELL = { x = 257, y = 296, r = 11 }
Pinball.TARGETS = {}
Pinball.LAMPS = { { x = 104, y = 400 }, { x = 132, y = 400 }, { x = 160, y = 400 }, { x = 188, y = 400 } }
Pinball.ARROW = { x = 224, y = 296 }
Pinball.PLUNGER = { x = LANE_X, y = REST_Y + R }

local walls = {}
local function wall(x1, y1, x2, y2, r, bounce, kind, i)
    local dx, dy = x2 - x1, y2 - y1
    walls[#walls + 1] = { x1 = x1, y1 = y1, x2 = x2, y2 = y2, dx = dx, dy = dy, len = dx * dx + dy * dy, r = r or 2,
        bounce = bounce or 0.45, kind = kind, i = i }
end

local function mirrored(x1, y1, x2, y2, r, bounce, kind)
    wall(x1, y1, x2, y2, r, bounce, kind, kind and 1)
    wall(2 * CENTER - x1, y1, 2 * CENTER - x2, y2, r, bounce, kind, kind and 2)
end

local DOME_X, DOME_Y, DOME_R, DOME_PARTS = 160, 160, 150, 28
do
    local px, py = DOME_X - DOME_R, DOME_Y
    for i = 1, DOME_PARTS do
        local a = math.pi - math.pi * i / DOME_PARTS
        local x, y = DOME_X + DOME_R * cos(a), DOME_Y - DOME_R * sin(a)
        wall(px, py, x, y, 1, 0.3)
        px, py = x, y
    end
    wall(10, 160, 10, 560, 1, 0.45)
    wall(310, 160, 310, 560, 1, 0.2)
    wall(282, 150, 282, 560, 2, 0.45)
    wall(282, 150, 304, 118, 2, 0.45, "gate")
    for i = 0, 3 do wall(104 + 28 * i, 78, 104 + 28 * i, 102, 3, 0.5) end
    wall(52, 52, 63, 63, 3, 0.55)
    mirrored(10, 350, 25, 376, 1, 0.45)
    mirrored(31, 404, 31, 444, 2, 0.35)
    mirrored(31, 444, 92, 476, 2, 0.2)
    mirrored(59, 392, 59, 434, 3, 0.4)
    mirrored(59, 434, 84, 448, 3, 0.3)
    mirrored(59, 392, 84, 448, 3, 0.4, "sling")
    for i = 1, #Pinball.LETTERS do
        local top = 206 + (i - 1) * 28
        wall(13, top, 13, top + 24, 2, 0.55, "target", i)
        Pinball.TARGETS[i] = { x = 13, y = top + 12 }
    end
    wall(272, 276, 281, 260, 2, 0.4)
    wall(272, 276, 272, 312, 2, 0.4)
    wall(272, 312, 262, 318, 2, 0.4)
end
Pinball.WALLS = walls

local COLS, ROWS = math.ceil(Pinball.W / CELL), math.ceil(Pinball.H / CELL) + 1
local near = {}
do
    local function gap(w, cx, cy)
        local t = w.len > 0 and max(0, min(1, ((cx - w.x1) * w.dx + (cy - w.y1) * w.dy) / w.len)) or 0
        local x, y = w.x1 + w.dx * t - cx, w.y1 + w.dy * t - cy
        return sqrt(x * x + y * y)
    end
    for row = 0, ROWS - 1 do
        for col = 0, COLS - 1 do
            local list = {}
            local cx, cy = (col + 0.5) * CELL, (row + 0.5) * CELL
            for _, w in ipairs(walls) do
                if gap(w, cx, cy) <= CELL * 0.71 + R + w.r + 6 then list[#list + 1] = w end
            end
            near[row * COLS + col] = list
        end
    end
end

local function emit(g, kind, i)
    if g.events >= 32 then return end
    g.events = g.events + 1
    g.kinds[g.events], g.which[g.events] = kind, i or 0
end

local function award(g, points)
    g.score = min(Pinball.MOST, g.score + points * g.mult)
end

local function newBall(g)
    local b = g.ball
    b.x, b.y, b.vx, b.vy = LANE_X, REST_Y, 0, 0
    b.lane, b.wait, b.slow, b.held, b.rest = true, true, 0, nil, 0
    g.charge, g.charging = 0, false
end

function Pinball.New(rand)
    local g = { state = "play", score = 0, number = 1, mult = 1, lanes = {}, letters = {}, over = {}, ball = {},
        flip = { FLIP_REST, FLIP_REST }, turn = { 0, 0 }, held = { false, false }, events = 0, kinds = {}, which = {},
        rand = rand or math.random, left = 0, clock = 0, jackpot = false, save = nil, saved = false }
    for i = 1, #Pinball.LANES do g.lanes[i], g.over[i] = false, false end
    for i = 1, #Pinball.LETTERS do g.letters[i] = false end
    newBall(g)
    return g
end

function Pinball.Over(g)
    return g.state == "over"
end

function Pinball.Flip(g, side, on)
    on = on and true or false
    if g.held[side] == on then return end
    g.held[side] = on
    if not on or g.state == "over" then return end
    emit(g, "flip", side)
    local l, n = g.lanes, #g.lanes
    if side == 1 then
        local first = l[1]
        for i = 1, n - 1 do l[i] = l[i + 1] end
        l[n] = first
    else
        local last = l[n]
        for i = n, 2, -1 do l[i] = l[i - 1] end
        l[1] = last
    end
end

function Pinball.Charge(g, on)
    if g.state ~= "play" or not g.ball.wait then
        g.charging = false
        return false
    end
    if on then
        g.charging = true
        return true
    end
    if not g.charging then return false end
    local b = g.ball
    g.charging, b.wait = false, false
    b.vy = -(LAUNCH_MIN + (LAUNCH_MAX - LAUNCH_MIN) * g.charge)
    b.vx = 0
    g.charge = 0
    emit(g, "launch")
    return true
end

function Pinball.Release(g)
    g.held[1], g.held[2] = false, false
    if g.charging then g.charging, g.charge = false, 0 end
end

local function drained(g)
    if g.save and g.save > 0 and not g.saved then
        g.saved = true
        newBall(g)
        emit(g, "saved")
        return
    end
    emit(g, "drain")
    g.save, g.saved, g.mult = nil, false, 1
    if g.number >= Pinball.BALLS then
        g.state = "over"
        Pinball.Release(g)
        emit(g, "over")
        return
    end
    g.number = g.number + 1
    newBall(g)
end

local function target(g, i)
    if g.letters[i] then
        award(g, Pinball.POINTS.lit)
        emit(g, "tap", i)
        return
    end
    g.letters[i] = true
    award(g, Pinball.POINTS.target)
    emit(g, "target", i)
    for k = 1, #g.letters do
        if not g.letters[k] then return end
    end
    for k = 1, #g.letters do g.letters[k] = false end
    g.jackpot = true
    award(g, Pinball.POINTS.ghost)
    emit(g, "ghost")
end

local function lane(g, i)
    if g.lanes[i] then return end
    g.lanes[i] = true
    award(g, Pinball.POINTS.lane)
    emit(g, "lane", i)
    for k = 1, #g.lanes do
        if not g.lanes[k] then return end
    end
    for k = 1, #g.lanes do g.lanes[k] = false end
    award(g, Pinball.POINTS.lanes)
    g.mult = min(Pinball.MAX_MULT, g.mult + 1)
    emit(g, "mult", g.mult)
end

local function hitWall(g, b, w)
    if w.kind == "gate" and b.lane then return end
    local t = ((b.x - w.x1) * w.dx + (b.y - w.y1) * w.dy) / w.len
    if t < 0 then t = 0 elseif t > 1 then t = 1 end
    local nx, ny = b.x - (w.x1 + w.dx * t), b.y - (w.y1 + w.dy * t)
    local reach = R + w.r
    local d2 = nx * nx + ny * ny
    if d2 >= reach * reach or d2 == 0 then return end
    local d = sqrt(d2)
    nx, ny = nx / d, ny / d
    b.x, b.y = b.x + nx * (reach - d), b.y + ny * (reach - d)
    local vn = b.vx * nx + b.vy * ny
    if vn >= 0 then return end
    local out = -vn * w.bounce
    if out < 12 then out = 0 end
    if w.kind == "sling" and vn < -40 and t > 0.08 and t < 0.92 then
        out = max(out, SLING_KICK + 60 * g.rand())
        award(g, Pinball.POINTS.sling)
        emit(g, "sling", w.i)
    elseif w.kind == "target" and vn < -30 then
        target(g, w.i)
    end
    b.vx, b.vy = b.vx + (out - vn) * nx, b.vy + (out - vn) * ny
end

local function hitBumper(g, b, i)
    local p = Pinball.BUMPERS[i]
    local nx, ny = b.x - p.x, b.y - p.y
    local reach = R + p.r
    local d2 = nx * nx + ny * ny
    if d2 >= reach * reach or d2 == 0 then return end
    local d = sqrt(d2)
    nx, ny = nx / d, ny / d
    b.x, b.y = p.x + nx * reach, p.y + ny * reach
    local vn = b.vx * nx + b.vy * ny
    if vn >= 0 then return end
    local out = max(-vn * 0.6, BUMPER_KICK)
    local side = (g.rand() - 0.5) * 80
    b.vx, b.vy = b.vx + (out - vn) * nx - side * ny, b.vy + (out - vn) * ny + side * nx
    award(g, Pinball.POINTS.bumper)
    emit(g, "bumper", i)
end

local function hitFlipper(g, b, i)
    local f = Pinball.FLIPPERS[i]
    local a = g.flip[i]
    local dx, dy = cos(a) * f.side, sin(a)
    local rx, ry = b.x - f.x, b.y - f.y
    local s = rx * dx + ry * dy
    if s < 0 then s = 0 elseif s > FLIP_L then s = FLIP_L end
    local nx, ny = rx - dx * s, ry - dy * s
    local reach = R + FLIP_R
    local d2 = nx * nx + ny * ny
    if d2 >= reach * reach or d2 == 0 then return end
    local d = sqrt(d2)
    nx, ny = nx / d, ny / d
    b.x, b.y = b.x + nx * (reach - d), b.y + ny * (reach - d)
    local w = g.turn[i] * s
    local sx, sy = -sin(a) * f.side * w, cos(a) * w
    local vn = (b.vx - sx) * nx + (b.vy - sy) * ny
    if vn >= 0 then return end
    local out = -vn * FLIP_BOUNCE
    if out < 12 then out = 0 end
    b.vx, b.vy = b.vx + (out - vn) * nx, b.vy + (out - vn) * ny
end

local function swing(g, i, dt)
    local a = g.flip[i]
    local goal = g.held[i] and FLIP_UP or FLIP_REST
    if a == goal then
        g.turn[i] = 0
        return
    end
    if goal < a then
        g.turn[i] = -FLIP_RISE
        g.flip[i] = max(goal, a - FLIP_RISE * dt)
    else
        g.turn[i] = FLIP_FALL
        g.flip[i] = min(goal, a + FLIP_FALL * dt)
    end
end

local function well(g, b, dt)
    local p = Pinball.WELL
    if b.held then
        b.held = b.held - dt
        if b.held > 0 then return true end
        b.held, b.rest = nil, WELL_REST
        b.vx, b.vy = -(150 + 90 * g.rand()), 40 + 60 * g.rand()
        emit(g, "eject")
        return false
    end
    if b.rest > 0 then
        b.rest = b.rest - dt
        return false
    end
    local dx, dy = b.x - p.x, b.y - p.y
    if dx * dx + dy * dy > 81 or b.vx * b.vx + b.vy * b.vy > 640000 then return false end
    b.held = WELL_HOLD
    b.x, b.y, b.vx, b.vy = p.x, p.y, 0, 0
    if g.jackpot then
        g.jackpot = false
        award(g, Pinball.POINTS.jackpot)
        emit(g, "jackpot")
    else
        award(g, Pinball.POINTS.well)
        emit(g, "well")
    end
    return true
end

local function step(g, dt)
    swing(g, 1, dt)
    swing(g, 2, dt)
    if g.state ~= "play" then return end
    local b = g.ball
    if b.wait then
        if g.charging then g.charge = min(1, g.charge + dt / CHARGE_TIME) end
        return
    end
    if g.save and g.save > 0 then g.save = g.save - dt end
    if well(g, b, dt) then return end
    b.vy = b.vy + GRAVITY * dt
    local keep = 1 - DRAG * dt
    b.vx, b.vy = b.vx * keep, b.vy * keep
    local speed = sqrt(b.vx * b.vx + b.vy * b.vy)
    if speed > FASTEST then
        b.vx, b.vy = b.vx * FASTEST / speed, b.vy * FASTEST / speed
    end
    b.x, b.y = b.x + b.vx * dt, b.y + b.vy * dt
    if b.lane then
        if b.x < 268 then
            b.lane = false
            if not g.save then g.save = Pinball.SAVE_TIME end
        elseif b.y >= REST_Y and b.vy > 0 then
            b.x, b.y, b.vx, b.vy, b.wait = LANE_X, REST_Y, 0, 0, true
            return
        end
    end
    local col, row = floor(b.x / CELL), floor(b.y / CELL)
    if col < 0 then col = 0 elseif col >= COLS then col = COLS - 1 end
    if row < 0 then row = 0 elseif row >= ROWS then row = ROWS - 1 end
    local list = near[row * COLS + col]
    for i = 1, #list do hitWall(g, b, list[i]) end
    if b.y > 130 and b.y < 270 then
        for i = 1, #Pinball.BUMPERS do hitBumper(g, b, i) end
    elseif b.y > 420 then
        hitFlipper(g, b, 1)
        hitFlipper(g, b, 2)
    elseif b.y < 120 then
        for i = 1, #Pinball.LANES do
            local l = Pinball.LANES[i]
            local on = abs(b.x - l.x) < 11 and abs(b.y - l.y) < 9
            if on and not g.over[i] then lane(g, i) end
            g.over[i] = on
        end
    end
    if b.y > Pinball.H + R then return drained(g) end
    if speed < STUCK_SPEED and not g.held[1] and not g.held[2] then
        b.slow = b.slow + dt
        if b.slow > STUCK_TIME then
            b.slow = 0
            b.vx, b.vy = (g.rand() - 0.5) * 260, -160
        end
    else
        b.slow = 0
    end
end

function Pinball.Advance(g, elapsed)
    if elapsed > LONGEST then elapsed = LONGEST end
    g.clock = g.clock + elapsed
    g.left = g.left + elapsed
    while g.left >= STEP do
        g.left = g.left - STEP
        step(g, STEP)
    end
end

function Pinball.Idle(g)
    if g.flip[1] ~= (g.held[1] and FLIP_UP or FLIP_REST) then return false end
    if g.flip[2] ~= (g.held[2] and FLIP_UP or FLIP_REST) then return false end
    return g.state == "over" or (g.ball.wait and not g.charging) or false
end

function Pinball.Clean(pb)
    if type(pb) ~= "table" then return nil end
    local s, n = tonumber(pb.s), tonumber(pb.n)
    if not s or s ~= s or s < 10 or s > Pinball.MOST or s % 10 ~= 0 then return nil end
    if not n or n ~= floor(n) or n < 1 or n > 999999 then return nil end
    return { s = s, n = n }
end

function Pinball.Format(n)
    local s = tostring(floor(n or 0))
    local out
    repeat
        s, out = s:gsub("^(%d+)(%d%d%d)", "%1,%2")
    until out == 0
    return s
end

local function record()
    ns.db = ns.db or {}
    ns.db.pinball = ns.db.pinball or {}
    return ns.db.pinball
end

function Pinball:Record()
    local r = record()
    return r.s, r.n or 0, r.last, r.at
end

function Pinball:Shared()
    local r = record()
    return Pinball.Clean({ s = r.s, n = r.n })
end

function Pinball:Finished(g)
    if g.state ~= "over" or g.counted then return false end
    g.counted = true
    local r = record()
    r.n, r.last = (r.n or 0) + 1, g.score
    local best = g.score >= 10 and g.score > (r.s or 0)
    if best then
        r.s, r.at = g.score, GetServerTime and GetServerTime() or time()
        if ns.Self and ns.Self.Schedule then ns.Self:Schedule(Pinball.SHARE_DELAY, true) end
    end
    ns:Fire("PINBALL_CHANGED")
    return best
end

function Pinball:Board()
    return ns.Roster:Standings(function(report) return Pinball.Clean(report.pb) end,
        function() return self:Shared() end, function(a, b) return a.s > b.s end)
end
