local ADDON, ns = ...

local Patience = ns:NewModule("Patience")

Patience.MODES = {
    k1 = { key = "k1", game = "solitaire", label = "Draw 1", title = "Solitaire", columns = 7, draw = 1 },
    k3 = { key = "k3", game = "solitaire", label = "Draw 3", title = "Solitaire", columns = 7, draw = 3 },
    fc = { key = "fc", game = "freecell", label = "FreeCell", title = "FreeCell", columns = 8, cells = 4 },
}
Patience.ORDER = { "k1", "k3", "fc" }
Patience.FASTEST = 150
Patience.SLOWEST = 99999
Patience.MOST_WINS = 100000
Patience.SHARE_DELAY = 30
Patience.MAX_LOG = 600
Patience.DEALS = 32000
Patience.UNSOLVABLE = { [11982] = true }

local RANKS = "A23456789TJQK"
local SUITS = "cdhs"

local function now()
    return GetServerTime and GetServerTime() or time()
end

function Patience.Rank(code) return (RANKS:find(code:sub(1, 1), 1, true)) end
function Patience.Suit(code) return code:sub(2, 2) end
function Patience.Red(code)
    local s = code:sub(2, 2)
    return s == "d" or s == "h"
end

local rank, suit, red = Patience.Rank, Patience.Suit, Patience.Red

function Patience.Pack()
    local deck = {}
    for r = 1, 13 do
        for s = 1, 4 do deck[#deck + 1] = RANKS:sub(r, r) .. SUITS:sub(s, s) end
    end
    return deck
end

function Patience.Shuffled(rand)
    rand = rand or math.random
    local deck = Patience.Pack()
    for i = #deck, 2, -1 do
        local j = rand(1, i)
        deck[i], deck[j] = deck[j], deck[i]
    end
    return table.concat(deck)
end

function Patience.Numbered(deal)
    local deck, out, seed = Patience.Pack(), {}, deal
    for left = 52, 1, -1 do
        seed = (seed * 214013 + 2531011) % 2147483648
        local j = math.floor(seed / 65536) % left + 1
        out[#out + 1] = deck[j]
        deck[j] = deck[left]
    end
    return table.concat(out)
end

function Patience.Piles(mode)
    local spec, list = Patience.MODES[mode], {}
    if spec.draw then
        list[1], list[2] = "s", "w"
    else
        for i = 1, spec.cells do list[#list + 1] = "c" .. i end
    end
    for i = 1, 4 do list[#list + 1] = "f" .. i end
    for i = 1, spec.columns do list[#list + 1] = "t" .. i end
    return list
end

local function lay(g)
    local spec = Patience.MODES[g.mode]
    local cards = {}
    for code in g.deck:gmatch("..") do cards[#cards + 1] = code end
    g.piles, g.down, g.log = {}, {}, {}
    for _, p in ipairs(Patience.Piles(g.mode)) do g.piles[p] = {} end
    if spec.draw then
        local n = 0
        for col = 1, spec.columns do
            for _ = 1, col do
                n = n + 1
                table.insert(g.piles["t" .. col], cards[n])
            end
            g.down["t" .. col] = col - 1
        end
        for i = n + 1, #cards do table.insert(g.piles.s, cards[i]) end
    else
        for i, code in ipairs(cards) do table.insert(g.piles["t" .. ((i - 1) % spec.columns + 1)], code) end
    end
end

function Patience.New(mode, deal, rand)
    local spec = Patience.MODES[mode]
    rand = rand or math.random
    local g = { mode = mode, state = "ready", moves = 0, t = 0 }
    if spec.draw then
        g.deck = type(deal) == "string" and deal or Patience.Shuffled(rand)
    else
        while not deal or Patience.UNSOLVABLE[deal] do deal = rand(1, Patience.DEALS) end
        g.deal = deal
        g.deck = Patience.Numbered(deal)
    end
    lay(g)
    return g
end

function Patience.Restart(g)
    if g.state ~= "playing" then return false end
    lay(g)
    return true
end

local function kind(p) return p:sub(1, 1) end

local function follows(under, over)
    return rank(under) == rank(over) + 1 and red(under) ~= red(over)
end

function Patience.Movable(g, from, i)
    local pile = g.piles[from]
    if g.state == "won" or not pile or not pile[i] or from == "s" then return false end
    if kind(from) ~= "t" then return i == #pile end
    if i <= (g.down[from] or 0) then return false end
    for k = i, #pile - 1 do
        if not follows(pile[k], pile[k + 1]) then return false end
    end
    return true
end

function Patience.Reach(g, to)
    local spec = Patience.MODES[g.mode]
    if spec.draw then return 13 end
    local free, empty = 0, 0
    for i = 1, spec.cells do
        if #g.piles["c" .. i] == 0 then free = free + 1 end
    end
    for i = 1, spec.columns do
        local p = "t" .. i
        if #g.piles[p] == 0 and p ~= to then empty = empty + 1 end
    end
    return (free + 1) * 2 ^ empty
end

function Patience.CanDrop(g, from, i, to)
    local target = g.piles[to]
    if not target or from == to or not Patience.Movable(g, from, i) then return false end
    local n, code, top = #g.piles[from] - i + 1, g.piles[from][i], target[#target]
    local k = kind(to)
    if k == "f" then
        if n ~= 1 or kind(from) == "f" then return false end
        if not top then return rank(code) == 1 end
        return suit(top) == suit(code) and rank(code) == rank(top) + 1
    elseif k == "c" then
        return n == 1 and not top
    elseif k == "t" then
        if top then
            if not follows(top, code) then return false end
        elseif Patience.MODES[g.mode].draw and rank(code) ~= 13 then
            return false
        end
        return n <= Patience.Reach(g, to)
    end
    return false
end

local function shift(g, from, to, n, turned)
    local a, b = g.piles[from], g.piles[to]
    if turned then
        for _ = 1, n do b[#b + 1] = table.remove(a) end
        return
    end
    local start = #a - n + 1
    for k = start, #a do b[#b + 1] = a[k] end
    for k = #a, start, -1 do a[k] = nil end
end

local function note(g, from, to, n, mark)
    g.log[#g.log + 1] = from .. ">" .. to .. ":" .. n .. mark
    if #g.log > Patience.MAX_LOG then table.remove(g.log, 1) end
    g.moves = g.moves + 1
end

local function settle(g)
    local home = 0
    for i = 1, 4 do home = home + #g.piles["f" .. i] end
    if home == 52 then g.state = "won" end
end

function Patience.Move(g, from, i, to)
    if not Patience.CanDrop(g, from, i, to) then return false end
    local n = #g.piles[from] - i + 1
    shift(g, from, to, n)
    local flipped = kind(from) == "t" and (g.down[from] or 0) > 0 and g.down[from] == #g.piles[from]
    if flipped then g.down[from] = g.down[from] - 1 end
    note(g, from, to, n, flipped and "+" or "")
    settle(g)
    return true
end

function Patience.Draw(g)
    local spec = Patience.MODES[g.mode]
    if not spec.draw or g.state == "won" then return false end
    local stock, waste = #g.piles.s, #g.piles.w
    if stock > 0 then
        local n = math.min(spec.draw, stock)
        shift(g, "s", "w", n, true)
        note(g, "s", "w", n, "~")
    elseif waste > 0 then
        shift(g, "w", "s", waste, true)
        note(g, "w", "s", waste, "~")
    else
        return false
    end
    return true
end

function Patience.Undo(g)
    if g.state == "won" then return false end
    local last = table.remove(g.log)
    local from, to, n, mark = tostring(last or ""):match("^(%a%d?)>(%a%d?):(%d+)(.?)$")
    if not from then return false end
    if mark == "+" then g.down[from] = (g.down[from] or 0) + 1 end
    shift(g, to, from, tonumber(n), mark == "~")
    g.moves = g.moves + 1
    return true
end

function Patience.HomeFor(g, from, i)
    for k = 1, 4 do
        if Patience.CanDrop(g, from, i, "f" .. k) then return "f" .. k end
    end
end

function Patience.Best(g, from, i)
    if not Patience.Movable(g, from, i) then return nil end
    local spec = Patience.MODES[g.mode]
    local home = Patience.HomeFor(g, from, i)
    if home then return home end
    local empty
    for k = 1, spec.columns do
        local to = "t" .. k
        if Patience.CanDrop(g, from, i, to) then
            if #g.piles[to] > 0 then return to end
            empty = empty or to
        end
    end
    if empty and not (kind(from) == "t" and i == 1) then return empty end
    if spec.cells and kind(from) ~= "c" then
        for k = 1, spec.cells do
            if Patience.CanDrop(g, from, i, "c" .. k) then return "c" .. k end
        end
    end
end

function Patience.Auto(g, from, i)
    local pile = g.piles[from]
    if g.state == "won" or from == "s" or not pile or not pile[i] or i <= (g.down[from] or 0) then return false end
    local to = Patience.Best(g, from, i)
    if to then return Patience.Move(g, from, i, to) end
    g.moves = g.moves + 1
    return true
end

function Patience.Home(g)
    for _, p in ipairs(Patience.Piles(g.mode)) do
        local k = kind(p)
        if k == "w" or k == "c" or k == "t" then
            local i = #g.piles[p]
            local to = i > 0 and Patience.HomeFor(g, p, i)
            if to then return Patience.Move(g, p, i, to) end
        end
    end
    return false
end

function Patience.CanFinish(g)
    if g.state ~= "playing" then return false end
    local spec = Patience.MODES[g.mode]
    if spec.draw and (#g.piles.s > 0 or #g.piles.w > 0) then return false end
    for k = 1, spec.columns do
        local p = "t" .. k
        if (g.down[p] or 0) > 0 then return false end
        local pile = g.piles[p]
        for i = 1, #pile - 1 do
            if rank(pile[i]) < rank(pile[i + 1]) then return false end
        end
    end
    return true
end

function Patience.Stuck(g)
    local spec = Patience.MODES[g.mode]
    if spec.draw or g.state == "won" then return false end
    local piles = Patience.Piles(g.mode)
    for _, from in ipairs(piles) do
        if kind(from) ~= "f" then
            for i = #g.piles[from], 1, -1 do
                if not Patience.Movable(g, from, i) then break end
                for _, to in ipairs(piles) do
                    if Patience.CanDrop(g, from, i, to) then return false end
                end
            end
        end
    end
    return true
end

function Patience.Tenths(g) return math.floor((g.t or 0) * 10) end

function Patience.Format(t)
    if not t then return nil end
    local s = math.floor(t / 10)
    return string.format("%d:%02d", math.floor(s / 60), s % 60)
end

local function whole(v, lo, hi)
    return type(v) == "number" and v == math.floor(v) and v >= lo and v <= hi
end

function Patience.Clean(pt)
    if type(pt) ~= "table" then return nil end
    local out, any = {}, false
    for _, mode in ipairs(Patience.ORDER) do
        local e = pt[mode]
        if type(e) == "table" and whole(e.t, Patience.FASTEST, Patience.SLOWEST)
            and whole(e.w, 1, Patience.MOST_WINS) then
            out[mode] = { t = e.t, w = e.w }
            any = true
        end
    end
    return any and out or nil
end

local function record(mode)
    ns.db = ns.db or {}
    ns.db.patience = ns.db.patience or {}
    ns.db.patience[mode] = ns.db.patience[mode] or {}
    return ns.db.patience[mode]
end

function Patience:Record(mode)
    local r = record(mode)
    return r.t, r.w or 0, r.p or 0, r.at
end

function Patience:Shared()
    local out = {}
    for _, mode in ipairs(Patience.ORDER) do
        local t, w = self:Record(mode)
        out[mode] = { t = t, w = w }
    end
    return Patience.Clean(out)
end

local function whole52(g)
    if type(g.piles) ~= "table" or type(g.down) ~= "table" or type(g.log) ~= "table" or type(g.t) ~= "number"
        or type(g.moves) ~= "number" or type(g.deck) ~= "string" then return false end
    local seen, n = {}, 0
    for _, p in ipairs(Patience.Piles(g.mode)) do
        if type(g.piles[p]) ~= "table" then return false end
        for _, code in ipairs(g.piles[p]) do
            if type(code) ~= "string" or #code ~= 2 or not rank(code) or not SUITS:find(suit(code), 1, true)
                or seen[code] then return false end
            seen[code] = true
            n = n + 1
        end
    end
    return n == 52
end

function Patience:Game(mode)
    ns.char = ns.char or {}
    ns.char.patience = type(ns.char.patience) == "table" and ns.char.patience or {}
    self.sound = self.sound or {}
    local g = ns.char.patience[mode]
    if g and self.sound[mode] == g then return g end
    if type(g) ~= "table" or g.mode ~= mode or not whole52(g) then
        g = Patience.New(mode)
        ns.char.patience[mode] = g
    end
    self.sound[mode] = g
    return g
end

function Patience:Changed(mode)
    ns:Fire("PATIENCE_CHANGED", mode)
end

function Patience:Deal(mode)
    self:Game(mode)
    ns.char.patience[mode] = Patience.New(mode)
    self.best = nil
    self:Changed(mode)
    return self:Game(mode)
end

function Patience:Play(mode, action, ...)
    local g = self:Game(mode)
    if not Patience[action](g, ...) then return false end
    if g.state == "ready" or (g.state == "won" and not g.counted) then
        g.counted = true
        record(mode).p = (record(mode).p or 0) + 1
        if g.state == "ready" then g.state = "playing" end
    end
    if g.state == "won" then self.best = self:Won(g) and mode or nil end
    self:Changed(mode)
    return true
end

function Patience:Won(g)
    local r = record(g.mode)
    r.w = (r.w or 0) + 1
    local t = Patience.Tenths(g)
    if not whole(t, Patience.FASTEST, Patience.SLOWEST) or (r.t and r.t <= t) then return false end
    r.t, r.at = t, now()
    if ns.Self and ns.Self.Schedule then ns.Self:Schedule(Patience.SHARE_DELAY, true) end
    return true
end

function Patience:Tick(mode, clock)
    self.ticks = self.ticks or {}
    local g, last = self:Game(mode), self.ticks[mode]
    self.ticks[mode] = clock
    if g.state == "playing" and last then g.t = g.t + math.max(0, math.min(1, clock - last)) end
    return g
end

function Patience:Board(mode)
    return ns.Roster:Standings(function(report)
        local clean = Patience.Clean(report.pt)
        return clean and clean[mode]
    end, function()
        local shared = self:Shared()
        return shared and shared[mode]
    end, function(a, b)
        if a.t ~= b.t then return a.t < b.t end
        return a.w > b.w
    end)
end
