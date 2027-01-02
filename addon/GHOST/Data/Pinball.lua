local ADDON, ns = ...

local Pinball = ns:NewModule("Pinball")
local Tables = ns.PinballTables

local sqrt, sin, cos, floor, max, min, abs = math.sqrt, math.sin, math.cos, math.floor, math.max, math.min, math.abs

Pinball.W, Pinball.H = Tables.W, Tables.H
Pinball.BALLS = 3
Pinball.BALL_R = 8
Pinball.MOST_BALLS = 2
Pinball.MAX_MULT = 5
Pinball.MOST = 999999990
Pinball.SHARE_DELAY = 30
Pinball.SAVE_TIME = 8
Pinball.POINTS = { bumper = 100, sling = 20, target = 250, lane = 200, lanes = 1000, spell = 2500, well = 500,
    jackpot = 10000, spin = 30, gear = 50, pool = 10 }

local STEP = 1 / 240
local LONGEST = 0.05
local GRAVITY = 560
local DRAG = 0.06
local FASTEST = 1150
local R = Pinball.BALL_R
local LANE_X, REST_Y = Tables.LANE_X, Tables.REST_Y
local LAUNCH_MIN, LAUNCH_MAX, CHARGE_TIME = 480, 1060, 1.1
local FLIP_REST, FLIP_UP = Tables.FLIP_REST, Tables.FLIP_UP
local FLIP_RISE, FLIP_FALL = 19, 11
local FLIP_R = 5
local FLIP_BOUNCE = 0.42
local BUMPER_KICK, SLING_KICK, BOSS_KICK = 330, 300, 300
local GEAR_BOUNCE, GEAR_GRIP = 0.55, 0.8
local SPIN_SLOW, SPIN_LEAST, SPIN_MOST = 1.6, 1.2, 16
local WELL_HOLD, WELL_REST, EXTRA_WAIT = 0.9, 0.9, 0.8
local STUCK_NEAR, STUCK_TIME = 10, 2.5
local CELL = 40

Pinball.FLIPPER = { radius = FLIP_R, rest = FLIP_REST, up = FLIP_UP }
Pinball.PLUNGER = { x = LANE_X, y = REST_Y + R }
Pinball.MACHINES = Tables.LIST
Pinball.FIRST = Tables.LIST[1].key

function Pinball.Machine(key)
    return Tables.BY_KEY[key] or Tables.LIST[1]
end

local COLS, ROWS = math.ceil(Pinball.W / CELL), math.ceil(Pinball.H / CELL) + 1

local function gap(w, cx, cy)
    local t = w.len > 0 and max(0, min(1, ((cx - w.x1) * w.dx + (cy - w.y1) * w.dy) / w.len)) or 0
    local x, y = w.x1 + w.dx * t - cx, w.y1 + w.dy * t - cy
    return sqrt(x * x + y * y)
end

local function nearby(m)
    if m.near then return m.near end
    local near = {}
    for row = 0, ROWS - 1 do
        for col = 0, COLS - 1 do
            local list = {}
            local cx, cy = (col + 0.5) * CELL, (row + 0.5) * CELL
            for _, w in ipairs(m.walls) do
                if gap(w, cx, cy) <= CELL * 0.71 + R + w.r + 6 then list[#list + 1] = w end
            end
            near[row * COLS + col] = list
        end
    end
    m.near = near
    return near
end

local function emit(g, kind, i, x, y, points)
    if g.events >= 32 then return end
    g.events = g.events + 1
    local n = g.events
    g.kinds[n], g.which[n], g.atX[n], g.atY[n], g.won[n] = kind, i or 0, x or 0, y or 0, points or 0
end

local function award(g, points)
    points = points * g.mult * max(1, #g.balls)
    g.score = min(Pinball.MOST, g.score + points)
    return points
end

local function serve(b)
    b.x, b.y, b.vx, b.vy = LANE_X, REST_Y, 0, 0
    b.lane, b.wait, b.slow, b.held, b.rest = true, true, 0, nil, 0
    b.atX, b.atY = b.x, b.y
    return b
end

local function newBall(g)
    for i = #g.balls, 2, -1 do g.balls[i] = nil end
    g.ball = serve(g.balls[1] or { over = {} })
    g.balls[1] = g.ball
    g.charge, g.charging, g.extra = 0, false, nil
end

local function newBoss(g)
    local m = g.machine.boss
    if m then g.boss = { x = m.x, y = m.y, hits = 0, away = 0, clock = 0 } end
end

function Pinball.New(rand, key)
    local m = Pinball.Machine(key)
    local g = { machine = m, state = "play", score = 0, number = 1, mult = 1, lanes = {}, letters = {}, balls = {},
        flip = {}, turn = {}, held = { false, false }, events = 0, kinds = {}, which = {}, atX = {}, atY = {}, won = {},
        rand = rand or math.random, left = 0, clock = 0, jackpot = false, save = nil, saved = false, spin = {},
        phase = {}, gear = {}, near = nearby(m) }
    for i = 1, #m.lanes do g.lanes[i] = false end
    for i = 1, #m.targets do g.letters[i] = false end
    for i = 1, #m.flippers do g.flip[i], g.turn[i] = FLIP_REST, 0 end
    for i = 1, #m.spinners do g.spin[i], g.phase[i] = 0, 0 end
    for i = 1, #m.gears do g.gear[i] = 0 end
    newBoss(g)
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

local function drained(g, i)
    if #g.balls > 1 or g.extra then
        table.remove(g.balls, i)
        if #g.balls == 0 then
            g.extra = 0
        else
            g.ball = g.balls[1]
        end
        return
    end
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

local function full(list)
    for k = 1, #list do
        if not list[k] then return false end
    end
    for k = 1, #list do list[k] = false end
    return true
end

local function target(g, i)
    local n = #g.letters
    while g.letters[i] do i = i % n + 1 end
    local p = g.machine.targets[i]
    g.letters[i] = true
    emit(g, "target", i, p.lx, p.ly, award(g, Pinball.POINTS.target))
    if not full(g.letters) then return end
    g.jackpot = true
    emit(g, "spell", 0, 146, 350, award(g, Pinball.POINTS.spell))
end

local function lane(g, i)
    if g.lanes[i] then return end
    g.lanes[i] = true
    local p = g.machine.lanes[i]
    emit(g, "lane", i, p.x, p.y, award(g, Pinball.POINTS.lane))
    if not full(g.lanes) then return end
    local points = award(g, Pinball.POINTS.lanes)
    g.mult = min(Pinball.MAX_MULT, g.mult + 1)
    emit(g, "mult", g.mult, 146, 384, points)
end

local function hitWall(g, b, w)
    local kind = w.kind
    if kind == "gate" and b.lane or kind == "drop" and g.letters[w.i] then return end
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
    if kind == "sling" and vn < -40 and t > 0.08 and t < 0.92 then
        out = max(out, SLING_KICK + 60 * g.rand())
        emit(g, "sling", w.i, b.x, b.y, award(g, Pinball.POINTS.sling))
    elseif (kind == "target" or kind == "drop") and vn < -30 then
        target(g, w.i)
    end
    b.vx, b.vy = b.vx + (out - vn) * nx, b.vy + (out - vn) * ny
end

local function touch(b, x, y, r)
    local nx, ny = b.x - x, b.y - y
    local reach = R + r
    local d2 = nx * nx + ny * ny
    if d2 >= reach * reach or d2 == 0 then return end
    local d = sqrt(d2)
    nx, ny = nx / d, ny / d
    b.x, b.y = x + nx * reach, y + ny * reach
    local vn = b.vx * nx + b.vy * ny
    if vn < 0 then return nx, ny, vn end
end

local function kick(g, b, nx, ny, vn, least)
    local out = max(-vn * 0.6, least)
    local side = (g.rand() - 0.5) * 80
    b.vx, b.vy = b.vx + (out - vn) * nx - side * ny, b.vy + (out - vn) * ny + side * nx
end

local function hitBumper(g, b, i)
    local p = g.machine.bumpers[i]
    local nx, ny, vn = touch(b, p.x, p.y, p.r)
    if not nx then return end
    kick(g, b, nx, ny, vn, BUMPER_KICK)
    emit(g, "bumper", i, p.x, p.y, award(g, Pinball.POINTS.bumper))
end

local function hitBoss(g, b)
    local m, s = g.machine.boss, g.boss
    if s.away > 0 then return end
    local nx, ny, vn = touch(b, s.x, s.y, m.r)
    if not nx then return end
    kick(g, b, nx, ny, vn, BOSS_KICK)
    s.hits = s.hits + 1
    if s.hits < m.hits then
        emit(g, "boss", s.hits, s.x, s.y, award(g, m.points))
        return
    end
    s.hits, s.away = 0, m.away
    emit(g, "slain", 0, s.x, s.y, award(g, m.bonus))
end

local function hitGear(g, b, i)
    local p = g.machine.gears[i]
    local nx, ny, vn = touch(b, p.x, p.y, p.r)
    if not nx then return end
    local out = -vn * GEAR_BOUNCE
    local tx, ty = -ny, nx
    local pull = (p.turn * p.r * 1.6 - (b.vx * tx + b.vy * ty)) * GEAR_GRIP
    b.vx, b.vy = b.vx + (out - vn) * nx + pull * tx, b.vy + (out - vn) * ny + pull * ty
    if vn < -50 then emit(g, "gear", i, b.x, b.y, award(g, Pinball.POINTS.gear)) end
end

local function hitFlipper(g, b, i)
    local f = g.machine.flippers[i]
    local rx, ry = b.x - f.x, b.y - f.y
    local long = f.length + FLIP_R + R
    if abs(rx) > long or abs(ry) > long then return end
    local a = g.flip[i]
    local dx, dy = cos(a) * f.side, sin(a)
    local s = rx * dx + ry * dy
    if s < 0 then s = 0 elseif s > f.length then s = f.length end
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

local function held(g, i)
    return g.held[g.machine.flippers[i].side == 1 and 1 or 2]
end

local function swing(g, i, dt)
    local a = g.flip[i]
    local goal = held(g, i) and FLIP_UP or FLIP_REST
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

local function eject(g, b)
    local p = g.machine.well
    b.held, b.rest = nil, WELL_REST
    b.vx, b.vy = p.vx + p.wide * g.rand(), p.vy + p.tall * g.rand()
    emit(g, "eject", 0, p.x, p.y)
end

local function well(g, b, dt)
    local p = g.machine.well
    if b.held then
        b.held = b.held - dt
        if b.held > 0 then return true end
        eject(g, b)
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
        emit(g, "jackpot", 0, p.x, p.y, award(g, Pinball.POINTS.jackpot))
        if #g.balls < Pinball.MOST_BALLS and not g.extra then g.extra = WELL_HOLD + EXTRA_WAIT end
    else
        emit(g, "well", 0, p.x, p.y, award(g, Pinball.POINTS.well))
    end
    return true
end

local function extra(g, dt)
    g.extra = g.extra - dt
    if g.extra > 0 then return end
    for _, b in ipairs(g.balls) do
        if b.held then return end
    end
    g.extra = nil
    local p = g.machine.well
    local b = serve({ over = {} })
    b.lane, b.wait, b.x, b.y = false, false, p.x, p.y
    g.balls[#g.balls + 1] = b
    g.ball = g.balls[1]
    eject(g, b)
    if #g.balls > 1 then emit(g, "multi", 0, p.x, p.y) end
end

local function swirl(g, b, dt)
    local p = g.machine.pool
    if b.rest > 0 then return end
    local dx, dy = p.x - b.x, p.y - b.y
    local d2 = dx * dx + dy * dy
    if d2 > p.r * p.r or d2 < 1 then
        b.wet = nil
        return
    end
    local d = sqrt(d2)
    dx, dy = dx / d, dy / d
    local keep = 1 - p.drag * dt
    b.vx = (b.vx + (dx * p.pull - dy * p.swirl) * dt) * keep
    b.vy = (b.vy + (dy * p.pull + dx * p.swirl) * dt) * keep
    b.wet = (b.wet or 0) + dt
    if b.wet > 0.12 then
        b.wet = 0
        award(g, Pinball.POINTS.pool)
    end
end

local function spinners(g, b, was)
    for i, p in ipairs(g.machine.spinners) do
        if b.x > p.x1 and b.x < p.x2 and (was < p.y) ~= (b.y < p.y) then
            g.spin[i] = max(-SPIN_MOST, min(SPIN_MOST, b.vy / 26))
        end
    end
end

local function turning(g, dt)
    for i = 1, #g.spin do
        local v = g.spin[i]
        if v ~= 0 then
            local before = floor(g.phase[i])
            g.phase[i] = g.phase[i] + v * dt
            if floor(g.phase[i]) ~= before then
                local p = g.machine.spinners[i]
                emit(g, "spin", i, (p.x1 + p.x2) / 2, p.y, award(g, Pinball.POINTS.spin))
            end
            v = v * (1 - SPIN_SLOW * dt)
            g.spin[i] = abs(v) > SPIN_LEAST and v or 0
        end
    end
    for i = 1, #g.gear do g.gear[i] = (g.gear[i] + g.machine.gears[i].turn * dt) % (2 * math.pi) end
    local s, m = g.boss, g.machine.boss
    if not s then return end
    if s.away > 0 then
        s.away = s.away - dt
        if s.away <= 0 then
            s.away = 0
            emit(g, "back", 0, s.x, s.y)
        end
        return
    end
    s.clock = s.clock + dt * m.pace
    s.x = m.x + m.sway * sin(s.clock)
end

local function collide(a, b)
    local nx, ny = b.x - a.x, b.y - a.y
    local d2 = nx * nx + ny * ny
    if d2 >= 4 * R * R or d2 == 0 or a.held or b.held then return end
    local d = sqrt(d2)
    nx, ny = nx / d, ny / d
    local push = R - d / 2
    a.x, a.y, b.x, b.y = a.x - nx * push, a.y - ny * push, b.x + nx * push, b.y + ny * push
    local vn = (b.vx - a.vx) * nx + (b.vy - a.vy) * ny
    if vn >= 0 then return end
    vn = vn * 0.95
    a.vx, a.vy, b.vx, b.vy = a.vx + vn * nx, a.vy + vn * ny, b.vx - vn * nx, b.vy - vn * ny
end

local function move(g, i, dt)
    local b, m = g.balls[i], g.machine
    if well(g, b, dt) then return end
    b.vy = b.vy + GRAVITY * dt
    if m.pool then swirl(g, b, dt) end
    local keep = 1 - DRAG * dt
    b.vx, b.vy = b.vx * keep, b.vy * keep
    local speed = sqrt(b.vx * b.vx + b.vy * b.vy)
    if speed > FASTEST then
        b.vx, b.vy = b.vx * FASTEST / speed, b.vy * FASTEST / speed
    end
    local was = b.y
    b.x, b.y = b.x + b.vx * dt, b.y + b.vy * dt
    if b.lane then
        if b.x < 268 then
            b.lane = false
            if not g.save then g.save = Pinball.SAVE_TIME end
        elseif b.y >= REST_Y and b.vy > 0 then
            serve(b)
            return
        end
    end
    spinners(g, b, was)
    local col, row = floor(b.x / CELL), floor(b.y / CELL)
    if col < 0 then col = 0 elseif col >= COLS then col = COLS - 1 end
    if row < 0 then row = 0 elseif row >= ROWS then row = ROWS - 1 end
    local list = g.near[row * COLS + col]
    for k = 1, #list do hitWall(g, b, list[k]) end
    for k = 1, #m.flippers do hitFlipper(g, b, k) end
    if b.y < 360 and not b.lane then
        for k = 1, #m.bumpers do hitBumper(g, b, k) end
        for k = 1, #m.gears do hitGear(g, b, k) end
        if g.boss then hitBoss(g, b) end
        for k = 1, #m.lanes do
            local l = m.lanes[k]
            local on = abs(b.x - l.x) < 11 and abs(b.y - l.y) < 9
            if on and not b.over[k] then lane(g, k) end
            b.over[k] = on
        end
    end
    if b.y > Pinball.H + R then return drained(g, i) end
    if g.held[1] or g.held[2] or abs(b.x - b.atX) + abs(b.y - b.atY) > STUCK_NEAR then
        b.slow, b.atX, b.atY = 0, b.x, b.y
        return
    end
    b.slow = b.slow + dt
    if b.slow > STUCK_TIME then
        b.slow = 0
        b.vx, b.vy = (g.rand() - 0.5) * 300, -200
    end
end

local function step(g, dt)
    for i = 1, #g.flip do swing(g, i, dt) end
    if g.state ~= "play" then return end
    if g.ball.wait then
        if g.charging then g.charge = min(1, g.charge + dt / CHARGE_TIME) end
        return
    end
    if g.save and g.save > 0 then g.save = g.save - dt end
    turning(g, dt)
    if g.extra then extra(g, dt) end
    if #g.balls > 1 then collide(g.balls[1], g.balls[2]) end
    for i = #g.balls, 1, -1 do move(g, i, dt) end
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
    for i = 1, #g.flip do
        if g.flip[i] ~= (held(g, i) and FLIP_UP or FLIP_REST) then return false end
    end
    return g.state == "over" or (g.ball.wait and not g.charging) or false
end

local function cleanOne(pb)
    if type(pb) ~= "table" then return nil end
    local s, n = tonumber(pb.s), tonumber(pb.n)
    if not s or s ~= s or s < 10 or s > Pinball.MOST or s % 10 ~= 0 then return nil end
    if not n or n ~= floor(n) or n < 1 or n > 999999 then return nil end
    return { s = s, n = n }
end

function Pinball.Clean(pb)
    if type(pb) ~= "table" then return nil end
    local out = cleanOne(pb) or {}
    for i = 2, #Tables.LIST do
        local key = Tables.LIST[i].key
        out[key] = cleanOne(pb[key])
    end
    return next(out) and out or nil
end

function Pinball.Format(n)
    local s = tostring(floor(n or 0))
    local out
    repeat
        s, out = s:gsub("^(%d+)(%d%d%d)", "%1,%2")
    until out == 0
    return s
end

local function record(key)
    ns.db = ns.db or {}
    ns.db.pinball = ns.db.pinball or {}
    local all = ns.db.pinball
    if not key or key == Pinball.FIRST then return all end
    if type(all[key]) ~= "table" then all[key] = {} end
    return all[key]
end

function Pinball:Record(key)
    local r = record(key)
    return r.s, r.n or 0, r.last, r.at
end

function Pinball:Shared()
    return Pinball.Clean(record())
end

function Pinball:Finished(g)
    if g.state ~= "over" or g.counted then return false end
    g.counted = true
    local r = record(g.machine.key)
    r.n, r.last = (r.n or 0) + 1, g.score
    local best = g.score >= 10 and g.score > (r.s or 0)
    if best then
        r.s, r.at = g.score, GetServerTime and GetServerTime() or time()
        if ns.Self and ns.Self.Schedule then ns.Self:Schedule(Pinball.SHARE_DELAY, true) end
    end
    ns:Fire("PINBALL_CHANGED")
    return best
end

function Pinball:Board(key)
    key = Pinball.Machine(key).key
    local function pick(pb)
        if not pb then return nil end
        if key ~= Pinball.FIRST then return pb[key] end
        return pb.s and { s = pb.s, n = pb.n } or nil
    end
    return ns.Roster:Standings(function(report) return pick(Pinball.Clean(report.pb)) end,
        function() return pick(self:Shared()) end, function(a, b) return a.s > b.s end)
end
