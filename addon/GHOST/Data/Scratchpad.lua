local ADDON, ns = ...

local Pad = ns:NewModule("Scratchpad")

Pad.MAX_STROKES = 200
Pad.MAX_POINTS = 4000
Pad.MAX_LABELS = 40
Pad.MAX_STICKERS = 60
Pad.STICKERS = { "tank", "healer", "melee", "ranged", "boss", "add" }
Pad.SHAPES = { circle = 36, cone = 12, square = 4 }
Pad.CONE_HALF = math.rad(30)
Pad.THIN = 4
Pad.PLAN_PARTS = { "board", "strat", "assign", "note" }
Pad.PLAN_TEXT = 1000
Pad.MAX_HAVE_PLANS = 120
Pad.IDLE = 4
Pad.AHEAD = 300
Pad.ANSWER_STEP = 0.5
Pad.RESEND_GAP = 60
Pad.GONE_KEEP = 200
Pad.MAX_FOREIGN = 300

local function isSecret(value)
    return issecretvalue and issecretvalue(value) or false
end

local function now() return ns.Ledger:Now() end

function Pad._thin(flat, tol)
    local n = #flat / 2
    if n <= 2 then return flat end
    local keep = { [1] = true, [n] = true }
    local function far(a, b)
        local ax, ay, bx, by = flat[a * 2 - 1], flat[a * 2], flat[b * 2 - 1], flat[b * 2]
        local dx, dy = bx - ax, by - ay
        local len = math.sqrt(dx * dx + dy * dy)
        local best, at = 0, nil
        for i = a + 1, b - 1 do
            local px, py = flat[i * 2 - 1], flat[i * 2]
            local d
            if len == 0 then
                d = math.sqrt((px - ax) ^ 2 + (py - ay) ^ 2)
            else
                d = math.abs(dy * px - dx * py + bx * ay - by * ax) / len
            end
            if d > best then best, at = d, i end
        end
        return best, at
    end
    local stack = { { 1, n } }
    while #stack > 0 do
        local seg = table.remove(stack)
        local d, at = far(seg[1], seg[2])
        if at and d > tol then
            keep[at] = true
            stack[#stack + 1] = { seg[1], at }
            stack[#stack + 1] = { at, seg[2] }
        end
    end
    local out = {}
    for i = 1, n do
        if keep[i] then
            out[#out + 1] = flat[i * 2 - 1]
            out[#out + 1] = flat[i * 2]
        end
    end
    return out
end

local function clampInt(v, lo, hi)
    v = math.floor(tonumber(v) or lo)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function bossKey(v)
    return type(v) == "string" and not isSecret(v) and v:find("|", 1, true) and v:sub(1, 80) or nil
end

local function cleanDraft(n, out)
    out.boss = bossKey(n.boss)
    if not out.boss then return out end
    out.parts = {}
    local parts = type(n.parts) == "table" and n.parts or {}
    for _, name in ipairs(Pad.PLAN_PARTS) do
        local part = parts[name]
        if name ~= "board" and type(part) == "table" and type(part.t) == "string" and not isSecret(part.t)
            and part.t ~= "" then
            out.parts[name] = { t = part.t:sub(1, Pad.PLAN_TEXT), at = clampInt(part.at, 0, 2 ^ 31) }
        end
    end
    return out
end

local function cleanPlan(n, out)
    if not bossKey(n.plan) or not out.team then return nil end
    out.plan = n.plan:sub(1, 80)
    out.share = nil
    out.parts = {}
    local parts = type(n.parts) == "table" and n.parts or {}
    for _, name in ipairs(Pad.PLAN_PARTS) do
        local part = parts[name]
        if type(part) == "table" and type(part.by) == "string" and not isSecret(part.by) then
            local clean = { at = clampInt(part.at, 0, 2 ^ 31), by = part.by:sub(1, 64) }
            if name ~= "board" and type(part.t) == "string" and not isSecret(part.t) and part.t ~= "" then
                clean.t = part.t:sub(1, Pad.PLAN_TEXT)
            end
            out.parts[name] = clean
        end
    end
    return out
end

function Pad._clean(n)
    if type(n) ~= "table" or type(n.id) ~= "string" or #n.id > 24 or type(n.owner) ~= "string" then return nil end
    local title = type(n.title) == "string" and not isSecret(n.title) and n.title:sub(1, 40) or "Note"
    local out = { id = n.id, owner = n.owner:sub(1, 64), title = title,
        at = clampInt(n.at, 0, 2 ^ 31), share = n.share == "guild" and "guild" or nil,
        team = type(n.team) == "string" and n.team:sub(1, 24) or nil, strokes = {}, labels = {}, marks = {},
        stickers = {} }
    local points = 0
    for _, s in ipairs(type(n.strokes) == "table" and n.strokes or {}) do
        if #out.strokes >= Pad.MAX_STROKES then break end
        if type(s) == "table" and type(s.p) == "table" then
            local p = {}
            for i = 1, #s.p - (#s.p % 2) do p[i] = clampInt(s.p[i], 0, 1000) end
            points = points + #p / 2
            if points > Pad.MAX_POINTS then break end
            if #p >= 2 then out.strokes[#out.strokes + 1] = { c = clampInt(s.c, 1, 8), p = p } end
        end
    end
    for _, l in ipairs(type(n.labels) == "table" and n.labels or {}) do
        if #out.labels >= Pad.MAX_LABELS then break end
        if type(l) == "table" and type(l.t) == "string" and not isSecret(l.t) then
            out.labels[#out.labels + 1] = { x = clampInt(l.x, 0, 1000), y = clampInt(l.y, 0, 1000), t = l.t:sub(1, 80),
                s = clampInt(l.s, 1, 4), c = clampInt(l.c, 1, 8) }
        end
    end
    for _, k in ipairs(type(n.stickers) == "table" and n.stickers or {}) do
        if #out.stickers >= Pad.MAX_STICKERS then break end
        if type(k) == "table" then
            out.stickers[#out.stickers + 1] = { k = clampInt(k.k, 1, #Pad.STICKERS), x = clampInt(k.x, 0, 1000),
                y = clampInt(k.y, 0, 1000) }
        end
    end
    for i = 1, 8 do
        local m = type(n.marks) == "table" and n.marks[i]
        if type(m) == "table" then out.marks[i] = { x = clampInt(m.x, 0, 1000), y = clampInt(m.y, 0, 1000) } end
    end
    if n.plan ~= nil then return cleanPlan(n, out) end
    return cleanDraft(n, out)
end

local function hash(text, seed)
    local h = seed
    for i = 1, #text do h = (h * 31 + text:byte(i)) % 4294967296 end
    return h
end
function Pad._planId(teamId, boss)
    local text = teamId .. "|" .. boss
    return string.format("p%08x%08x", hash(text, 5381), hash(text, 7919))
end

function Pad._merge(old, new, mayEdit, sender)
    if not old then
        old = { id = new.id, owner = new.owner, title = new.title, team = new.team, plan = new.plan, at = 0,
            strokes = {}, labels = {}, marks = {}, stickers = {}, parts = {} }
    end
    local took = false
    local relayOk = sender == nil or mayEdit(new.team, sender)
    for _, name in ipairs(Pad.PLAN_PARTS) do
        local mine, theirs = old.parts[name], new.parts[name]
        local direct = theirs and (relayOk or theirs.by == sender)
        local newer = theirs and (not mine or (direct and mine.prov) or theirs.at > mine.at)
        if newer and (direct or not mine) and mayEdit(new.team, theirs.by) then
            theirs.prov = not direct or nil
            old.parts[name] = theirs
            if name == "board" then
                old.strokes, old.labels, old.marks = new.strokes, new.labels, new.marks
                old.stickers = new.stickers or {}
            end
            took = true
        end
    end
    local at = 0
    for _, part in pairs(old.parts) do at = math.max(at, part.at) end
    old.at = at
    return old, took
end

local function mine()
    ns.db.notes = ns.db.notes or {}
    return ns.db.notes
end

local function theirs()
    local g = ns:GuildData()
    if not g then return {} end
    g.notes = g.notes or {}
    return g.notes
end

local function charStore(field)
    ns.char = ns.char or {}
    ns.char[field] = ns.char[field] or {}
    return ns.char[field]
end

function Pad:Get(id)
    return mine()[id] or theirs()[id]
end

function Pad:IsMine(note)
    return note and mine()[note.id] ~= nil
end

local function mayEditPlan(teamId, key)
    return ns.Ledger:MayEditStrategy(teamId, key)
end

local function sameOwner(a, b)
    if a == b then return true end
    local L = ns.Ledger
    return (L:MainOf(a) or a) == (L:MainOf(b) or b)
end

local function mayPush(n)
    return n.team ~= nil and (ns.Ledger:IsOfficerKey(n.owner) or ns.Ledger:RunsTeam(n.team, n.owner))
end

local function gone()
    ns.db.notesGone = ns.db.notesGone or {}
    return ns.db.notesGone
end
local function markGone(id)
    local list = gone()
    list[id] = now()
    local n, oldest, oldestAt = 0, nil, nil
    for key, at in pairs(list) do
        n = n + 1
        if not oldestAt or at < oldestAt then oldest, oldestAt = key, at end
    end
    if n > Pad.GONE_KEEP and oldest then list[oldest] = nil end
end

function Pad:MayEdit(note)
    if not note then return false end
    if note.plan then return mayEditPlan(note.team, ns:PlayerKey()) end
    return self:IsMine(note)
end

function Pad:Plan(teamId, boss, make)
    if not teamId then return nil end
    local id = Pad._planId(teamId, boss)
    local note = theirs()[id]
    if note or not make or not mayEditPlan(teamId, ns:PlayerKey()) then return note end
    note = { id = id, owner = ns:PlayerKey(), title = (boss:match("|(.*)$") or boss):sub(1, 40), team = teamId,
        plan = boss, at = 0, strokes = {}, labels = {}, marks = {}, stickers = {}, parts = {} }
    theirs()[id] = note
    return note
end

function Pad:PlanText(note, field)
    local part = note and note.parts and note.parts[field]
    if not part then return nil end
    return part.t, part.by, part.at
end

function Pad:SetPlanText(note, field, text)
    if not note or not (note.plan or self:IsDraft(note)) or not self:MayEdit(note) then return false end
    note.parts = note.parts or {}
    note.parts[field] = { t = text ~= "" and text:sub(1, Pad.PLAN_TEXT) or nil, at = now(), by = ns:PlayerKey() }
    self:Save(note, false, true)
    return true
end

function Pad._hasContent(note)
    if not note then return false end
    local board = #(note.strokes or {}) + #(note.labels or {}) + #(note.stickers or {})
    if board > 0 or next(note.marks or {}) then return true end
    for _, part in pairs(note.parts or {}) do
        if part.t then return true end
    end
    return false
end

function Pad.Fits(boss, teamId)
    local raid = type(boss) == "string" and boss:match("^(.-)|")
    local team = teamId and ns.Ledger:State().teams[teamId]
    if not team then return false end
    for _, r in ipairs(ns.RAIDS or {}) do
        if r.name == raid then return not team.size or team.size == r.size end
    end
    return true
end

function Pad:MayMovePlan(note, teamId)
    return note ~= nil and note.plan ~= nil and teamId ~= nil and teamId ~= note.team and self:MayEdit(note)
        and mayEditPlan(teamId, ns:PlayerKey()) and Pad.Fits(note.plan, teamId)
end

function Pad:MoveTargets(note)
    local out = {}
    for id, team in pairs(ns.Ledger:State().teams) do
        if self:MayMovePlan(note, id) then out[#out + 1] = { id = id, name = team.name or "Team" } end
    end
    table.sort(out, function(a, b) return a.name:lower() < b.name:lower() end)
    return out
end

local function boardOf(note)
    return { strokes = note.strokes, labels = note.labels, marks = note.marks, stickers = note.stickers }
end

local function fillPlan(target, note)
    local at, by = now(), ns:PlayerKey()
    if Pad._hasContent(boardOf(note)) then
        local copy = Pad._clean({ id = "x", owner = by, strokes = note.strokes, labels = note.labels,
            marks = note.marks, stickers = note.stickers })
        target.strokes, target.labels, target.marks, target.undo = copy.strokes, copy.labels, copy.marks, nil
        target.stickers = copy.stickers
        target.parts.board = { at = at, by = by }
    end
    for _, name in ipairs(Pad.PLAN_PARTS) do
        local part = note.parts and note.parts[name]
        if name ~= "board" and part and part.t then target.parts[name] = { t = part.t, at = at, by = by } end
    end
end

local function emptyPlan(note)
    local at, by = now(), ns:PlayerKey()
    for name in pairs(note.parts) do note.parts[name] = { at = at, by = by } end
    note.strokes, note.labels, note.marks, note.stickers, note.undo = {}, {}, {}, {}, nil
    Pad:Save(note)
end

function Pad:IsDraft(note)
    return note ~= nil and note.boss ~= nil and not note.plan and self:IsMine(note)
end

function Pad:MayCopyPlan(note, teamId)
    local boss = note and (note.plan or note.boss)
    return boss ~= nil and teamId ~= nil and teamId ~= note.team and mayEditPlan(teamId, ns:PlayerKey())
        and Pad.Fits(boss, teamId)
end

function Pad:CopyPlan(note, teamId)
    if not self:MayCopyPlan(note, teamId) or not Pad._hasContent(note) then return nil end
    local target = self:Plan(teamId, note.plan or note.boss, true)
    if not target then return nil end
    fillPlan(target, note)
    self:Save(target, false, true)
    return target
end

function Pad:MovePlan(note, teamId)
    if not self:MayMovePlan(note, teamId) then return nil end
    local target = self:CopyPlan(note, teamId)
    if target then emptyPlan(note) end
    return target
end

function Pad:AssignDraft(note, teamId)
    if not self:IsDraft(note) then return nil end
    local target = self:CopyPlan(note, teamId)
    if target then self:Delete(note) end
    return target
end

function Pad:CopyToMine(note)
    if not note or not note.plan or not Pad._hasContent(note) then return nil end
    local copy = Pad._clean({ id = ns.Ledger:NewId("n"), owner = ns:PlayerKey(), title = note.title, at = now(),
        boss = note.plan, parts = note.parts, strokes = note.strokes, labels = note.labels, marks = note.marks,
        stickers = note.stickers })
    if not copy then return nil end
    mine()[copy.id] = copy
    ns:Fire("SCRATCH_CHANGED", copy.id)
    return copy
end

function Pad:Unassign(note)
    if not note or not note.plan or not self:MayEdit(note) then return nil end
    local copy = self:CopyToMine(note)
    if copy then emptyPlan(note) end
    return copy
end

local function deleted(id)
    local st = ns.Ledger and ns.Ledger:State()
    return st and st.notesDeleted and st.notesDeleted[id]
end

function Pad:Lists()
    local hidden = charStore("hiddenNotes")
    local out = { plans = {}, received = {}, shared = {}, mine = {}, hidden = {} }
    for _, n in pairs(mine()) do out.mine[#out.mine + 1] = n end
    for id, n in pairs(theirs()) do
        if not deleted(id) and not mine()[id] then
            local mayTeam = n.team and ns.Ledger:TeamRole(n.team) ~= nil
            if mayTeam and not n.plan and not mayPush(n) then mayTeam = false end
            if n.plan then
                if Pad._hasContent(n) and (mayTeam or mayEditPlan(n.team, ns:PlayerKey())) then
                    out.plans[#out.plans + 1] = n
                end
            elseif hidden[id] then
                out.hidden[#out.hidden + 1] = n
            elseif mayTeam then
                out.received[#out.received + 1] = n
            elseif n.share == "guild" then
                out.shared[#out.shared + 1] = n
            end
        end
    end
    for _, list in pairs(out) do table.sort(list, function(a, b) return a.at > b.at end) end
    return out
end

local lastSent = {}
function Pad.TeamOnly(note)
    return note.team ~= nil and not note.plan and not note.share
end

function Pad.Audience(teamId, key)
    local L = ns.Ledger
    return L:TeamRole(teamId, key) ~= nil or L:MayEditStrategy(teamId, key)
end

local function audience(teamId)
    local out, me = {}, ns:PlayerKey()
    for _, m in ipairs(ns.Roster and ns.Roster:GetMembers() or {}) do
        if m.online and m.key ~= me and Pad.Audience(teamId, m.key) then out[#out + 1] = m.key end
    end
    return out
end

local function send(note, onSent, to)
    if not (IsInGuild and IsInGuild()) then return false end
    if not note.plan and mine()[note.id] then
        note.guild = note.guild or ns:GuildKey()
        if note.guild ~= ns:GuildKey() then return false end
        note.owner = ns:PlayerKey()
    end
    if Pad.TeamOnly(note) then
        local targets = to and (Pad.Audience(note.team, to) and { to } or {}) or audience(note.team)
        if #targets == 0 then return false end
        lastSent[note.id] = { at = note.at, t = GetTime() }
        local clean = Pad._clean(note)
        for i, key in ipairs(targets) do
            ns.Comm:Send("NOTE", clean, "WHISPER", key, "BULK", i == #targets and onSent or nil)
        end
        return true
    end
    lastSent[note.id] = { at = note.at, t = GetTime() }
    ns.Comm:Send("NOTE", Pad._clean(note), "GUILD", nil, "BULK", onSent)
    return true
end

local pending, flying, again = {}, {}, {}
local function sendWhenIdle(id)
    pending[id] = (pending[id] or 0) + 1
    local token = pending[id]
    C_Timer.After(Pad.IDLE, function()
        if pending[id] ~= token then return end
        pending[id] = nil
        if flying[id] then
            again[id] = true
            return
        end
        local n = mine()[id] or theirs()[id]
        if not n or not (n.plan or n.share or n.team) then return end
        flying[id] = true
        if not send(n, function()
            flying[id] = nil
            if again[id] then
                again[id] = nil
                sendWhenIdle(id)
            end
        end) then flying[id] = nil end
    end)
end

function Pad:Save(note, quiet, textOnly)
    note.at = now()
    if note.plan and not textOnly then note.parts.board = { at = note.at, by = ns:PlayerKey() } end
    if quiet then return end
    if note.plan or (mine()[note.id] and (note.share or note.team)) then sendWhenIdle(note.id) end
    ns:Fire("SCRATCH_CHANGED", note.id)
end

function Pad:New(title)
    local note = { id = ns.Ledger:NewId("n"), owner = ns:PlayerKey(), title = title or "Note", at = now(),
        strokes = {}, labels = {}, marks = {}, stickers = {} }
    mine()[note.id] = note
    ns:Fire("SCRATCH_CHANGED", note.id)
    return note
end

function Pad:Copy(note)
    local copy = Pad._clean(note)
    copy.id, copy.owner, copy.share, copy.team = ns.Ledger:NewId("n"), ns:PlayerKey(), nil, nil
    copy.title = (copy.title .. " copy"):sub(1, 40)
    mine()[copy.id] = copy
    self:Save(copy)
    return copy
end

function Pad:Share(note, on)
    if not mine()[note.id] then return false end
    note.share = on and "guild" or nil
    if on then
        note.guild = ns:GuildKey()
        gone()[note.id] = nil
    elseif not note.team then
        markGone(note.id)
        ns.Comm:Send("NOTE_DEL", { id = note.id }, "GUILD", nil, "BULK")
    end
    self:Save(note)
    return true
end

function Pad:Push(note, teamId)
    if not mine()[note.id] then return false end
    note.team = teamId
    if teamId then
        note.guild = ns:GuildKey()
        gone()[note.id] = nil
    end
    self:Save(note)
    return true
end

function Pad:AddStroke(note, color, flat, exact)
    if #note.strokes >= Pad.MAX_STROKES then return false end
    local p = Pad._thin(flat, exact and 0 or Pad.THIN)
    for i = 1, #p do p[i] = clampInt(p[i], 0, 1000) end
    if #p < 2 then return false end
    local points = #p / 2
    for _, stroke in ipairs(note.strokes) do points = points + #stroke.p / 2 end
    if points > Pad.MAX_POINTS then return false end
    note.strokes[#note.strokes + 1] = { c = color, p = p }
    note.undo = note.undo or {}
    note.undo[#note.undo + 1] = "s"
    self:Save(note)
    return true
end

function Pad:AddLabel(note, x, y, text, size, color)
    if #note.labels >= Pad.MAX_LABELS or type(text) ~= "string" or text == "" then return false end
    note.labels[#note.labels + 1] = { x = clampInt(x, 0, 1000), y = clampInt(y, 0, 1000), t = text:sub(1, 80),
        s = size or 2, c = color or 1 }
    note.undo = note.undo or {}
    note.undo[#note.undo + 1] = "l"
    self:Save(note)
    return true
end

function Pad.ShapePoints(kind, x1, y1, x2, y2, aspect)
    local segs = Pad.SHAPES[kind]
    if not segs then return nil end
    aspect = (tonumber(aspect) or 1) > 0 and tonumber(aspect) or 1
    local p = {}
    local function add(x, y)
        p[#p + 1] = clampInt(x + 0.5, 0, 1000)
        p[#p + 1] = clampInt(y + 0.5, 0, 1000)
    end
    if kind == "square" then
        add(x1, y1)
        add(x2, y1)
        add(x2, y2)
        add(x1, y2)
        add(x1, y1)
        return p
    end
    local dx, dy = x2 - x1, (y2 - y1) / aspect
    local r = math.sqrt(dx * dx + dy * dy)
    if kind == "circle" then
        for i = 0, segs do
            local t = i / segs * 2 * math.pi
            add(x1 + r * math.cos(t), y1 + r * math.sin(t) * aspect)
        end
        return p
    end
    local dir = math.atan2(dy, dx)
    add(x1, y1)
    for i = 0, segs do
        local t = dir - Pad.CONE_HALF + i / segs * 2 * Pad.CONE_HALF
        add(x1 + r * math.cos(t), y1 + r * math.sin(t) * aspect)
    end
    add(x1, y1)
    return p
end

function Pad:AddShape(note, kind, color, x1, y1, x2, y2, aspect)
    local p = Pad.ShapePoints(kind, x1, y1, x2, y2, aspect)
    if not p or (math.abs(x2 - x1) < 4 and math.abs(y2 - y1) < 4) then return false end
    return self:AddStroke(note, color, p, true)
end

function Pad:MoveLabel(note, i, x, y)
    local l = note.labels[i]
    if not l then return false end
    l.x, l.y = clampInt(x, 0, 1000), clampInt(y, 0, 1000)
    self:Save(note)
    return true
end

function Pad:EditLabel(note, i, text)
    local l = note.labels[i]
    if not l or type(text) ~= "string" then return false end
    text = text:gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then
        table.remove(note.labels, i)
        note.undo = nil
    elseif text == l.t then
        return false
    else
        l.t = text:sub(1, 80)
    end
    self:Save(note)
    return true
end

function Pad:AddSticker(note, k, x, y)
    note.stickers = note.stickers or {}
    if #note.stickers >= Pad.MAX_STICKERS or not Pad.STICKERS[k] then return false end
    note.stickers[#note.stickers + 1] = { k = k, x = clampInt(x, 0, 1000), y = clampInt(y, 0, 1000) }
    note.undo = note.undo or {}
    note.undo[#note.undo + 1] = "k"
    self:Save(note)
    return true
end

function Pad:MoveSticker(note, i, x, y)
    local k = note.stickers and note.stickers[i]
    if not k then return false end
    k.x, k.y = clampInt(x, 0, 1000), clampInt(y, 0, 1000)
    self:Save(note)
    return true
end

function Pad:RemoveSticker(note, i)
    if not (note.stickers and note.stickers[i]) then return false end
    table.remove(note.stickers, i)
    note.undo = nil
    self:Save(note)
    return true
end

function Pad:Mark(note, i, x, y)
    note.marks[i] = x and { x = clampInt(x, 0, 1000), y = clampInt(y, 0, 1000) } or nil
    self:Save(note)
end

function Pad:ClearMarks(note)
    note.marks, note.stickers = {}, {}
    self:Save(note)
end

function Pad:Undo(note)
    local last = note.undo and table.remove(note.undo)
    if last == "s" then
        table.remove(note.strokes)
    elseif last == "l" then
        table.remove(note.labels)
    elseif last == "k" and note.stickers then
        table.remove(note.stickers)
    end
    if last then self:Save(note) end
end

function Pad:Erase(note, x, y, r, quiet)
    local changed = false
    for i = #note.strokes, 1, -1 do
        local p = note.strokes[i].p
        for j = 1, #p - 1, 2 do
            if (p[j] - x) ^ 2 + (p[j + 1] - y) ^ 2 <= r * r then
                table.remove(note.strokes, i)
                changed = true
                break
            end
        end
    end
    for i = #note.labels, 1, -1 do
        local l = note.labels[i]
        if (l.x - x) ^ 2 + (l.y - y) ^ 2 <= r * r then
            table.remove(note.labels, i)
            changed = true
        end
    end
    for i = #(note.stickers or {}), 1, -1 do
        local k = note.stickers[i]
        if (k.x - x) ^ 2 + (k.y - y) ^ 2 <= r * r then
            table.remove(note.stickers, i)
            changed = true
        end
    end
    if changed then
        note.undo = nil
        self:Save(note, quiet)
    end
    return changed
end

function Pad:EraseAll(note)
    note.strokes, note.labels, note.marks, note.stickers, note.undo = {}, {}, {}, {}, nil
    self:Save(note)
end

function Pad:Delete(note)
    if note.plan then return false end
    if mine()[note.id] then
        mine()[note.id] = nil
        if note.share or note.team then
            markGone(note.id)
            ns.Comm:Send("NOTE_DEL", { id = note.id }, "GUILD", nil, "BULK")
        end
    elseif ns.Ledger:IsOfficerKey(ns:PlayerKey()) then
        ns.Ledger:Add("note.del", { id = note.id, title = note.title, owner = note.owner })
        theirs()[note.id] = nil
    else
        return false
    end
    charStore("pins")[note.id] = nil
    ns:Fire("SCRATCH_CHANGED", note.id)
    return true
end

function Pad:Hide(note, hide)
    charStore("hiddenNotes")[note.id] = hide and true or nil
    ns:Fire("SCRATCH_CHANGED", note.id)
end

local heard, heardWhen = {}, {}
local clock = 0
local function tick()
    clock = clock + 1
    return clock
end

local waiting = {}

local function onPlan(n, sender)
    if n.id ~= Pad._planId(n.team, n.plan) then return end
    local limit = now() + Pad.AHEAD
    for name, part in pairs(n.parts) do
        if part.at > limit then n.parts[name] = nil end
    end
    if n.at > limit then n.at = limit end
    if not ns.Ledger:State().teams[n.team] then
        local w = waiting[n.id]
        if not w or w.at < n.at then
            n.from = sender
            waiting[n.id] = n
        end
        return
    end
    local merged, took = Pad._merge(theirs()[n.id], n, mayEditPlan, sender)
    if n.at >= (heard[n.id] or 0) then heard[n.id], heardWhen[n.id] = n.at, tick() end
    if not took then return end
    theirs()[n.id] = merged
    ns:Fire("SCRATCH_CHANGED", n.id)
end

local function onNote(d, sender)
    local n = Pad._clean(d)
    if not n or mine()[n.id] then return end
    if n.plan then return onPlan(n, sender) end
    if n.owner ~= sender or n.at > now() + Pad.AHEAD then return end
    if not n.share and not n.team then return end
    if Pad.TeamOnly(n) and not Pad.Audience(n.team, ns:PlayerKey()) then return end
    local old = theirs()[n.id]
    if old and (old.at > n.at or not sameOwner(old.owner, n.owner)) then return end
    theirs()[n.id] = n
    if not old then
        local count, oldest = 0, nil
        for _, other in pairs(theirs()) do
            if not other.plan then
                count = count + 1
                if other ~= n and (not oldest or other.at < oldest.at) then oldest = other end
            end
        end
        if count > Pad.MAX_FOREIGN and oldest then
            theirs()[oldest.id] = nil
            charStore("pins")[oldest.id] = nil
        end
    end
    local alerts = ns.char and ns.char.pushAlert == true
    if alerts and n.team and (not old or old.team ~= n.team) and ns.Ledger:TeamRole(n.team) and mayPush(n) then
        local team = ns.Ledger:State().teams[n.team]
        ns:Print("Note pushed to " .. (team and team.name or "team") .. ", " .. (n.title or "Note") .. ", " ..
            sender:gsub("%-.*$", ""))
    end
    ns:Fire("SCRATCH_CHANGED", n.id)
end

local function onDelete(d, sender)
    local n = type(d.id) == "string" and theirs()[d.id]
    if n and not n.plan and sameOwner(n.owner, sender) then
        theirs()[d.id] = nil
        charStore("pins")[d.id] = nil
        if ns.char.floats then ns.char.floats["n_" .. d.id] = nil end
        ns:Fire("SCRATCH_CHANGED", d.id)
    end
end

local function sendInTurn(ids, skip, to)
    local i = 0
    local function step()
        i = i + 1
        local id = ids[i]
        if not id then return end
        local n = mine()[id] or theirs()[id]
        if not n or (skip and skip(id, n)) or not send(n, function() C_Timer.After(Pad.ANSWER_STEP, step) end, to) then
            return step()
        end
    end
    step()
end

local function onHave(d, sender)
    if sender == ns:PlayerKey() then return end
    local have = {}
    for id, at in tostring(d.h or ""):gmatch("([^:,]+):(%d+)") do have[id] = tonumber(at) end
    local own = {}
    for id, n in pairs(mine()) do
        local last = lastSent[id]
        local justSent = not Pad.TeamOnly(n) and last and last.at == n.at and GetTime() - last.t < Pad.RESEND_GAP
        if (n.share or n.team) and (not have[id] or have[id] < n.at) and not justSent then own[#own + 1] = id end
    end
    sendInTurn(own, nil, sender)
    for id in pairs(have) do
        local n = mine()[id]
        if gone()[id] or (n and not n.share and not n.team) then
            ns.Comm:Send("NOTE_DEL", { id = id }, "GUILD", nil, "BULK")
        end
    end
    local plans = {}
    for id, at in tostring(d.p or ""):gmatch("([^:,]+):(%d+)") do plans[id] = tonumber(at) end
    local full = d.full == true
    local asked = tick()
    C_Timer.After(2 + math.random() * 6, function()
        local ids = {}
        for id, n in pairs(theirs()) do
            local theirAt = plans[id]
            if n.plan and ((theirAt and theirAt < n.at) or (not theirAt and full)) then ids[#ids + 1] = id end
        end
        table.sort(ids)
        sendInTurn(ids, function(id, n)
            if (heard[id] or 0) >= n.at and (heardWhen[id] or 0) > asked then return true end
            heard[id], heardWhen[id] = n.at, tick()
            return false
        end)
    end)
end

function Pad._dropHidden(list, me)
    local dropped = 0
    for id, n in pairs(list) do
        if Pad.TeamOnly(n) and n.owner ~= me and ns.Ledger:State().teams[n.team] and not Pad.Audience(n.team, me) then
            list[id] = nil
            dropped = dropped + 1
        end
    end
    return dropped
end

function Pad:OnInit()
    ns.RegisterCallback(Pad, "LEDGER_UPDATED", function()
        local list = waiting
        waiting = {}
        for _, n in pairs(list) do onPlan(n, n.from or false) end
    end)
    ns.Comm:Register("NOTE", onNote)
    ns.Comm:Register("NOTE_DEL", onDelete)
    ns.Comm:Register("NOTE_HAVE", onHave)
end

function Pad:OnLogin()
    C_Timer.After(25, function()
        if not (IsInGuild and IsInGuild()) then return end
        Pad._dropHidden(theirs(), ns:PlayerKey())
        local parts, plans, full = {}, {}, true
        for id, n in pairs(theirs()) do
            if n.plan then
                if #plans < Pad.MAX_HAVE_PLANS then plans[#plans + 1] = id .. ":" .. n.at else full = false end
            elseif #parts < 30 then
                parts[#parts + 1] = id .. ":" .. n.at
            end
        end
        local have = { h = table.concat(parts, ","), p = table.concat(plans, ","), full = full }
        ns.Comm:Send("NOTE_HAVE", have, "GUILD", nil, "BULK")
    end)
end
