local ADDON, ns = ...

local Sudoku = ns:NewModule("Sudoku")

Sudoku.LEVELS = {
    e = { key = "e", label = "Easy", fastest = 300 },
    m = { key = "m", label = "Medium", fastest = 450 },
    h = { key = "h", label = "Hard", fastest = 600 },
}
Sudoku.ORDER = { "e", "m", "h" }
Sudoku.UNDOS = 3
Sudoku.SLOWEST = 99999
Sudoku.MOST_WINS = 100000
Sudoku.SHARE_DELAY = 30

local LIST = ns.SudokuList
local CELLS = 81
local GIVEN, OPEN = 48, 96

local function now()
    return GetServerTime and GetServerTime() or time()
end

local function box(i)
    local row, col = math.floor((i - 1) / 9), (i - 1) % 9
    return math.floor(row / 3) * 3 + math.floor(col / 3)
end

local peers = {}
function Sudoku.Peers(i)
    if peers[i] then return peers[i] end
    local out = {}
    for j = 1, CELLS do
        if j ~= i and ((j - 1) % 9 == (i - 1) % 9 or math.floor((j - 1) / 9) == math.floor((i - 1) / 9)
            or box(i) == box(j)) then out[#out + 1] = j end
    end
    peers[i] = out
    return out
end

local function shuffled(n, rand)
    local list = {}
    for i = 1, n do list[i] = i end
    for i = n, 2, -1 do
        local j = rand(1, i)
        list[i], list[j] = list[j], list[i]
    end
    return list
end

local function lines(rand)
    local out = {}
    for _, band in ipairs(shuffled(3, rand)) do
        for _, line in ipairs(shuffled(3, rand)) do out[#out + 1] = (band - 1) * 3 + line - 1 end
    end
    return out
end

function Sudoku.Mix(text, rand)
    rand = rand or math.random
    local digits, rows, cols, turn = shuffled(9, rand), lines(rand), lines(rand), rand(1, 2) == 2
    local out = {}
    for r = 1, 9 do
        for c = 1, 9 do
            local row, col = rows[r], cols[c]
            if turn then row, col = col, row end
            local b = text:byte(row * 9 + col + 1)
            local base = b > OPEN and OPEN or GIVEN
            out[#out + 1] = string.char(base + digits[b - base])
        end
    end
    return table.concat(out)
end

function Sudoku.New(level, rand)
    rand = rand or math.random
    local list = LIST[level]
    return { level = level, p = Sudoku.Mix(list[rand(1, #list)], rand), put = {}, notes = {}, order = {},
        undos = Sudoku.UNDOS, t = 0, state = "ready" }
end

function Sudoku.Given(g, i) return g.p:byte(i) < OPEN end

function Sudoku.Answer(g, i)
    local b = g.p:byte(i)
    return b > OPEN and b - OPEN or b - GIVEN
end

function Sudoku.Value(g, i)
    if Sudoku.Given(g, i) then return Sudoku.Answer(g, i) end
    return g.put[i]
end

function Sudoku.Seen(g, i, d)
    for _, j in ipairs(Sudoku.Peers(i)) do
        if Sudoku.Value(g, j) == d then return true end
    end
    return false
end

function Sudoku.Clash(g, i)
    local d = Sudoku.Value(g, i)
    return d ~= nil and Sudoku.Seen(g, i, d)
end

function Sudoku.Wrong(g, i)
    return g.put[i] ~= nil and g.put[i] ~= Sudoku.Answer(g, i)
end

function Sudoku.Left(g, d)
    local n = 9
    for i = 1, CELLS do
        if Sudoku.Value(g, i) == d then n = n - 1 end
    end
    return math.max(0, n)
end

function Sudoku.Empty(g)
    local n = 0
    for i = 1, CELLS do
        if not Sudoku.Value(g, i) then n = n + 1 end
    end
    return n
end

function Sudoku.HasNote(g, i, d)
    local s = g.notes[i]
    return s ~= nil and not g.put[i] and s:find(d, 1, true) ~= nil and not Sudoku.Seen(g, i, d)
end

local function solved(g)
    for i = 1, CELLS do
        if Sudoku.Value(g, i) ~= Sudoku.Answer(g, i) then return false end
    end
    return true
end

local function takeBack(g, i)
    if g.undos <= 0 then return false, "undos" end
    g.undos = g.undos - 1
    g.put[i] = nil
    for k = #g.order, 1, -1 do
        if g.order[k] == i then table.remove(g.order, k) end
    end
    return true
end

function Sudoku.Place(g, i, d)
    if Sudoku.Given(g, i) or g.put[i] == d then return false end
    if g.put[i] then
        local ok, why = takeBack(g, i)
        if not ok then return false, why end
    end
    g.put[i] = d
    g.order[#g.order + 1] = i
    if solved(g) then g.state = "won" end
    return true
end

function Sudoku.Note(g, i, d)
    if Sudoku.Value(g, i) then return false end
    if Sudoku.Seen(g, i, d) then return false, "seen" end
    local s = g.notes[i] or ""
    if s:find(d, 1, true) then s = s:gsub(tostring(d), "") else s = s .. d end
    g.notes[i] = s ~= "" and s or nil
    return true
end

function Sudoku.Clear(g, i)
    if g.put[i] then return takeBack(g, i) end
    if not g.notes[i] then return false end
    g.notes[i] = nil
    return true
end

function Sudoku.Undo(g)
    local i = g.order[#g.order]
    if not i then return false end
    local ok, why = takeBack(g, i)
    return ok, ok and i or why
end

function Sudoku.Restart(g)
    g.put, g.notes, g.order = {}, {}, {}
    return true
end

function Sudoku.Tenths(g) return math.floor((g.t or 0) * 10) end

function Sudoku.Format(t)
    if not t then return nil end
    local s = math.floor(t / 10)
    return string.format("%d:%02d", math.floor(s / 60), s % 60)
end

local function whole(v, lo, hi)
    return type(v) == "number" and v == math.floor(v) and v >= lo and v <= hi
end

function Sudoku.Clean(su)
    if type(su) ~= "table" then return nil end
    local out, any = {}, false
    for _, level in ipairs(Sudoku.ORDER) do
        local e = su[level]
        if type(e) == "table" and whole(e.t, Sudoku.LEVELS[level].fastest, Sudoku.SLOWEST)
            and whole(e.w, 1, Sudoku.MOST_WINS) then
            out[level] = { t = e.t, w = e.w }
            any = true
        end
    end
    return any and out or nil
end

local function record(level)
    ns.db = ns.db or {}
    ns.db.sudoku = ns.db.sudoku or {}
    ns.db.sudoku[level] = ns.db.sudoku[level] or {}
    return ns.db.sudoku[level]
end

function Sudoku:Record(level)
    local r = record(level)
    return r.t, r.w or 0, r.p or 0, r.at
end

function Sudoku:Shared()
    local out = {}
    for _, level in ipairs(Sudoku.ORDER) do
        local t, w = self:Record(level)
        out[level] = { t = t, w = w }
    end
    return Sudoku.Clean(out)
end

local STATES = { ready = true, playing = true, won = true }
local function sound(g, level)
    if type(g) ~= "table" or g.level ~= level or type(g.p) ~= "string" or #g.p ~= CELLS
        or not g.p:find("^[1-9a-i]+$") or not STATES[g.state] or type(g.t) ~= "number"
        or not whole(g.undos, 0, Sudoku.UNDOS) or type(g.put) ~= "table" or type(g.notes) ~= "table"
        or type(g.order) ~= "table" then return false end
    for i, d in pairs(g.put) do
        if not whole(i, 1, CELLS) or not whole(d, 1, 9) or Sudoku.Given(g, i) then return false end
    end
    for i, s in pairs(g.notes) do
        if not whole(i, 1, CELLS) or type(s) ~= "string" then return false end
    end
    for _, i in ipairs(g.order) do
        if not g.put[i] then return false end
    end
    return true
end

function Sudoku:Game(level)
    ns.char = ns.char or {}
    ns.char.sudoku = type(ns.char.sudoku) == "table" and ns.char.sudoku or {}
    self.known = self.known or {}
    local g = ns.char.sudoku[level]
    if g and self.known[level] == g then return g end
    if not sound(g, level) then
        g = Sudoku.New(level)
        ns.char.sudoku[level] = g
    end
    self.known[level] = g
    return g
end

function Sudoku:Changed(level)
    ns:Fire("SUDOKU_CHANGED", level)
end

function Sudoku:Start(level)
    local g = self:Game(level)
    if g.state ~= "ready" then return false end
    g.state = "playing"
    record(level).p = (record(level).p or 0) + 1
    self:Changed(level)
    return true
end

function Sudoku:Deal(level)
    self:Game(level)
    ns.char.sudoku[level] = Sudoku.New(level)
    self.best = nil
    self:Start(level)
    return self:Game(level)
end

function Sudoku:Play(level, action, ...)
    local g = self:Game(level)
    if g.state ~= "playing" then return false end
    local ok, why = Sudoku[action](g, ...)
    if not ok then return false, why end
    if g.state == "won" then self.best = self:Won(g) and level or nil end
    self:Changed(level)
    return true, why
end

function Sudoku:Won(g)
    local r, t = record(g.level), Sudoku.Tenths(g)
    r.w = (r.w or 0) + 1
    local best = whole(t, Sudoku.LEVELS[g.level].fastest, Sudoku.SLOWEST) and (not r.t or t < r.t)
    if best then r.t, r.at = t, now() end
    if ns.Self and ns.Self.Schedule then ns.Self:Schedule(Sudoku.SHARE_DELAY, true) end
    return best
end

function Sudoku:Tick(level, clock)
    self.ticks = self.ticks or {}
    local g, last = self:Game(level), self.ticks[level]
    self.ticks[level] = clock
    if g.state == "playing" and last then g.t = g.t + math.max(0, math.min(1, clock - last)) end
    return g
end

function Sudoku:Board(level)
    return ns.Roster:Standings(function(report)
        local clean = Sudoku.Clean(report.su)
        return clean and clean[level]
    end, function()
        local shared = self:Shared()
        return shared and shared[level]
    end, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        return a.w > b.w
    end)
end
