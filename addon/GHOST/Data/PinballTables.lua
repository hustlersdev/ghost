local ADDON, ns = ...

local Tables = ns:NewModule("PinballTables")

local sin, cos, rad = math.sin, math.cos, math.rad

Tables.W, Tables.H = 320, 550
Tables.CENTER = 146
Tables.LANE_X, Tables.REST_Y = 296, 496
Tables.FLIP_REST, Tables.FLIP_UP = rad(28), rad(-30)
Tables.DOME = { x = 160, y = 160, r = 150, parts = 28 }

local CENTER = Tables.CENTER

local function adder(t)
    local walls = {}
    t.walls = walls
    local function wall(x1, y1, x2, y2, r, bounce, kind, i)
        local dx, dy = x2 - x1, y2 - y1
        walls[#walls + 1] = { x1 = x1, y1 = y1, x2 = x2, y2 = y2, dx = dx, dy = dy, len = dx * dx + dy * dy,
            r = r or 2, bounce = bounce or 0.45, kind = kind, i = i }
    end
    local function mirrored(x1, y1, x2, y2, r, bounce, kind)
        wall(x1, y1, x2, y2, r, bounce, kind, kind and 1)
        wall(2 * CENTER - x1, y1, 2 * CENTER - x2, y2, r, bounce, kind, kind and 2)
    end
    return wall, mirrored
end

local function cabinet(t, wall, mirrored)
    local dome = Tables.DOME
    local px, py = dome.x - dome.r, dome.y
    for i = 1, dome.parts do
        local a = math.pi - math.pi * i / dome.parts
        local x, y = dome.x + dome.r * cos(a), dome.y - dome.r * sin(a)
        wall(px, py, x, y, 1, 0.3)
        px, py = x, y
    end
    wall(10, 160, 10, 560, 1, 0.45)
    wall(310, 160, 310, 560, 1, 0.2)
    wall(282, 150, 282, 560, 2, 0.45)
    wall(282, 150, 304, 118, 2, 0.45, "gate")
    wall(52, 52, 63, 63, 3, 0.55)
    mirrored(10, 350, 25, 376, 1, 0.45)
    mirrored(31, 404, 31, 444, 2, 0.35)
    mirrored(31, 444, 92, 476, 2, 0.2)
    mirrored(59, 392, 59, 434, 3, 0.4)
    mirrored(59, 434, 84, 448, 3, 0.3)
    mirrored(59, 392, 84, 448, 3, 0.4, "sling")
    t.flippers = { { x = CENTER - 54, y = 478, side = 1, length = 44 },
        { x = CENTER + 54, y = 478, side = -1, length = 44 } }
    t.lamps = { { x = 104, y = 400 }, { x = 132, y = 400 }, { x = 160, y = 400 }, { x = 188, y = 400 } }
    t.lanes, t.bumpers, t.targets, t.spinners, t.gears = {}, {}, {}, {}, {}
end

local function lanes(t, wall, y, ...)
    for _, x in ipairs({ ... }) do
        t.lanes[#t.lanes + 1] = { x = x, y = y }
    end
    local posts = {}
    for _, l in ipairs(t.lanes) do posts[l.x - 14], posts[l.x + 14] = true, true end
    for x in pairs(posts) do wall(x, y - 12, x, y + 12, 3, 0.5) end
end

local function bumpers(t, r, ...)
    for _, p in ipairs({ ... }) do t.bumpers[#t.bumpers + 1] = { x = p[1], y = p[2], r = r } end
end

local function standing(t, wall, x, top, count)
    for _ = 1, count do
        local i = #t.targets + 1
        wall(x, top, x, top + 24, 2, 0.55, "target", i)
        t.targets[i] = { x = x, y = top + 12, lx = x + (x < CENTER and 19 or -19), ly = top + 12 }
        top = top + 28
    end
end

local function spinner(t, wall, x1, x2, y, post)
    t.spinners[#t.spinners + 1] = { x1 = x1, x2 = x2, y = y }
    if post then wall(post, y - 10, post, y + 10, 3, 0.5) end
end

local function graveyard()
    local t = { key = "grave", name = "Graveyard", word = "GHOST", bossNote = "Ghost banished",
        wellNote = "Open grave", goal = "Spell GHOST, then sink the ball in the open grave" }
    local wall, mirrored = adder(t)
    cabinet(t, wall, mirrored)
    lanes(t, wall, 90, 118, 146, 174)
    bumpers(t, 18, { 108, 176 }, { 184, 176 }, { 146, 232 })
    standing(t, wall, 13, 206, 5)
    spinner(t, wall, 238, 281, 200, 236)
    wall(272, 276, 281, 260, 2, 0.4)
    wall(272, 276, 272, 312, 2, 0.4)
    wall(272, 312, 262, 318, 2, 0.4)
    t.well = { x = 257, y = 296, r = 11, vx = -150, vy = 40, wide = -90, tall = 60 }
    t.arrow = { x = 224, y = 296, angle = 0 }
    t.boss = { x = 146, y = 312, r = 15, size = 44, sway = 54, pace = 0.9,
        hits = 3, points = 300, bonus = 3000, away = 9 }
    return t
end

local function dragon()
    local t = { key = "dragon", name = "Dragon's Lair", word = "EMBER", bossNote = "Dragon slain",
        wellNote = "Treasure", goal = "Knock down EMBER, then reach the treasure" }
    local wall, mirrored = adder(t)
    cabinet(t, wall, mirrored)
    lanes(t, wall, 130, 56, 84, 208, 236)
    bumpers(t, 15, { 88, 204 }, { 204, 204 }, { 146, 226 })
    for i = 1, 5 do
        local x = 86 + (i - 1) * 24
        wall(x + 1, 284, x + 23, 284, 2, 0.5, "drop", i)
        t.targets[i] = { x = x + 12, y = 284, lx = x + 12, ly = 304, drop = true }
    end
    spinner(t, wall, 240, 281, 246, 238)
    wall(20, 276, 11, 260, 2, 0.4)
    wall(20, 276, 20, 312, 2, 0.4)
    wall(20, 312, 30, 318, 2, 0.4)
    t.well = { x = 35, y = 296, r = 11, vx = 150, vy = 40, wide = 90, tall = 60 }
    t.arrow = { x = 64, y = 318, angle = 215 }
    t.boss = { x = 146, y = 134, r = 24, size = 76, sway = 8, pace = 0.7,
        hits = 5, points = 500, bonus = 7500, away = 14 }
    return t
end

local function moonwell()
    local t = { key = "moon", name = "Moonwell", word = "LUNAR", wellNote = "Moonlight",
        goal = "Spell LUNAR, then let the moonwell take the ball" }
    local wall, mirrored = adder(t)
    cabinet(t, wall, mirrored)
    lanes(t, wall, 88, 104, 132, 160, 188)
    bumpers(t, 13, { 62, 214 }, { 98, 168 }, { 146, 148 }, { 194, 168 }, { 230, 214 })
    standing(t, wall, 13, 212, 2)
    standing(t, wall, 279, 198, 3)
    spinner(t, wall, 11, 52, 320, 54)
    spinner(t, wall, 240, 281, 320, 238)
    t.well = { x = 146, y = 262, r = 11, vx = -130, vy = -360, wide = 260, tall = -90 }
    t.pool = { x = 146, y = 262, r = 46, pull = 620, swirl = 520, drag = 1.5 }
    t.arrow = { x = 146, y = 332, angle = 270 }
    return t
end

local function clockwork()
    local t = { key = "works", name = "Clockwork", word = "STEAM", wellNote = "Furnace",
        goal = "Spell STEAM, then feed the furnace" }
    local wall, mirrored = adder(t)
    cabinet(t, wall, mirrored)
    lanes(t, wall, 84, 104, 132, 160)
    bumpers(t, 13, { 150, 150 }, { 196, 276 }, { 234, 246 })
    t.gears = { { x = 92, y = 200, r = 30, turn = 3.4 }, { x = 150, y = 240, r = 20, turn = -5.1 },
        { x = 214, y = 190, r = 22, turn = 4.4 } }
    standing(t, wall, 279, 206, 5)
    spinner(t, wall, 11, 56, 200)
    wall(131, 328, 131, 318, 2, 0.4)
    wall(131, 318, 138, 309, 2, 0.4)
    wall(138, 309, 154, 309, 2, 0.4)
    wall(154, 309, 161, 318, 2, 0.4)
    wall(161, 318, 161, 328, 2, 0.4)
    wall(10, 300, 24, 316, 2, 0.35)
    t.flippers[3] = { x = 27, y = 322, side = 1, length = 34 }
    t.well = { x = 146, y = 323, r = 11, vx = -70, vy = 60, wide = 140, tall = 60 }
    t.arrow = { x = 146, y = 358, angle = 270 }
    return t
end

Tables.LIST = { graveyard(), dragon(), moonwell(), clockwork() }
Tables.BY_KEY = {}
for _, t in ipairs(Tables.LIST) do
    Tables.BY_KEY[t.key] = t
    t.bulbs = {}
    for i = 0, 14 do
        local a = rad(198 + i * 9)
        t.bulbs[#t.bulbs + 1] = { x = 160 + 139 * cos(a), y = 160 + 139 * sin(a) }
    end
end
