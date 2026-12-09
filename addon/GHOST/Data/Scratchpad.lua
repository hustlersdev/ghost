-- The Scratchpad keeps notes that hold freehand strokes, typed labels and the eight raid markers, on a board
-- measured 0 to 1000 each way so it draws the same at any size. Every note starts private. Its owner shares it
-- with the guild, and an officer can push it to a team, which puts it in every team member's list.
--
-- A shared note goes out whole on the guild channel at bulk priority each time its owner lifts the pen, with each
-- stroke thinned first to the points that matter. A player logging in tells the guild which shared notes they
-- have, and each owner online sends back the ones missing or older. Officers deleting someone else's note goes
-- through the ledger, so it is recorded in the guild log and reaches everyone.

local ADDON, ns = ...

local Pad = ns:NewModule("Scratchpad")

Pad.MAX_STROKES = 200
Pad.MAX_POINTS = 4000
Pad.MAX_LABELS = 40
Pad.THIN = 4

local function isSecret(value)
    return issecretvalue and issecretvalue(value) or false
end

local function now() return ns.Ledger:Now() end

------------------------------------------------------------------------------------------------------------
-- Pure helpers
------------------------------------------------------------------------------------------------------------

-- Thin drops the points of a stroke that lie within a tolerance of the line between their neighbours
-- (Ramer-Douglas-Peucker). Points come flat, x1, y1, x2, y2, and so do the kept ones.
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

-- Clean takes a note from another player and keeps only well-formed parts within the limits, or returns nil.
function Pad._clean(n)
    if type(n) ~= "table" or type(n.id) ~= "string" or #n.id > 24 or type(n.owner) ~= "string" then return nil end
    local title = type(n.title) == "string" and not isSecret(n.title) and n.title:sub(1, 40) or "Note"
    local out = { id = n.id, owner = n.owner:sub(1, 64), title = title,
        at = clampInt(n.at, 0, 2 ^ 31), share = n.share == "guild" and "guild" or nil,
        team = type(n.team) == "string" and n.team:sub(1, 24) or nil, strokes = {}, labels = {}, marks = {} }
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
    for i = 1, 8 do
        local m = type(n.marks) == "table" and n.marks[i]
        if type(m) == "table" then out.marks[i] = { x = clampInt(m.x, 0, 1000), y = clampInt(m.y, 0, 1000) } end
    end
    return out
end

------------------------------------------------------------------------------------------------------------
-- Stores
------------------------------------------------------------------------------------------------------------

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

local function deleted(id)
    local st = ns.Ledger and ns.Ledger:State()
    return st and st.notesDeleted and st.notesDeleted[id]
end

-- Lists gives the notes in their groups: pushed to the player's teams, shared with the guild, the player's own,
-- and the shared ones the player hid.
function Pad:Lists()
    local hidden = charStore("hiddenNotes")
    local out = { received = {}, shared = {}, mine = {}, hidden = {} }
    for _, n in pairs(mine()) do out.mine[#out.mine + 1] = n end
    for id, n in pairs(theirs()) do
        if not deleted(id) and not mine()[id] then
            local mayTeam = n.team and ns.Ledger:TeamRole(n.team) ~= nil
            if hidden[id] then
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

------------------------------------------------------------------------------------------------------------
-- Changes
------------------------------------------------------------------------------------------------------------

local function send(note, channel, target)
    if not (IsInGuild and IsInGuild()) then return end
    ns.Comm:Send("NOTE", Pad._clean(note), channel or "GUILD", target, "BULK")
end

-- Save stamps the note and, when it is shared or pushed, sends it to the guild two seconds after the last change,
-- so a burst of strokes goes out once. Quiet saves wait for a later one, as the eraser does while dragging.
local pending = {}
function Pad:Save(note, quiet)
    note.at = now()
    if quiet then
        pending[note.id] = pending[note.id] or false
        return
    end
    if mine()[note.id] and (note.share or note.team) then
        if not pending[note.id] then
            pending[note.id] = true
            C_Timer.After(2, function()
                pending[note.id] = nil
                local n = mine()[note.id]
                if n and (n.share or n.team) then send(n) end
            end)
        end
    end
    ns:Fire("SCRATCH_CHANGED", note.id)
end

function Pad:New(title)
    local note = { id = ns.Ledger:NewId("n"), owner = ns:PlayerKey(), title = title or "Note", at = now(),
        strokes = {}, labels = {}, marks = {} }
    mine()[note.id] = note
    ns:Fire("SCRATCH_CHANGED", note.id)
    return note
end

-- Copy makes a private copy of any note the player can see.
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
    if not on and not note.team then ns.Comm:Send("NOTE_DEL", { id = note.id }, "GUILD", nil, "BULK") end
    self:Save(note)
    return true
end

-- Push puts a note in a team's list, for officers and the team's leaders. Nil takes it off again.
function Pad:Push(note, teamId)
    if not mine()[note.id] then return false end
    note.team = teamId
    self:Save(note)
    return true
end

function Pad:AddStroke(note, color, flat)
    if #note.strokes >= Pad.MAX_STROKES then return false end
    local p = Pad._thin(flat, Pad.THIN)
    for i = 1, #p do p[i] = clampInt(p[i], 0, 1000) end
    if #p < 2 then return false end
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

-- Mark places a raid marker, which a note holds once, so placing it again moves it. Nil x takes it off.
function Pad:Mark(note, i, x, y)
    note.marks[i] = x and { x = clampInt(x, 0, 1000), y = clampInt(y, 0, 1000) } or nil
    self:Save(note)
end

function Pad:ClearMarks(note)
    note.marks = {}
    self:Save(note)
end

function Pad:Undo(note)
    local last = note.undo and table.remove(note.undo)
    if last == "s" then table.remove(note.strokes) elseif last == "l" then table.remove(note.labels) end
    if last then self:Save(note) end
end

-- Erase takes away every stroke and label within a radius of a point. While dragging it saves quietly, and the
-- drag's end saves once.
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
    if changed then
        note.undo = nil
        self:Save(note, quiet)
    end
    return changed
end

function Pad:EraseAll(note)
    note.strokes, note.labels, note.marks, note.undo = {}, {}, {}, nil
    self:Save(note)
end

-- Delete removes the player's own note, and an officer's delete of someone else's shared note goes through the
-- ledger so the guild log records it.
function Pad:Delete(note)
    if mine()[note.id] then
        mine()[note.id] = nil
        if note.share or note.team then ns.Comm:Send("NOTE_DEL", { id = note.id }, "GUILD", nil, "BULK") end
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

------------------------------------------------------------------------------------------------------------
-- Messages
------------------------------------------------------------------------------------------------------------

local function onNote(d, sender)
    local n = Pad._clean(d)
    if not n or mine()[n.id] then return end
    if n.owner ~= sender then return end
    if not n.share and not n.team then return end
    local old = theirs()[n.id]
    if old and old.at > n.at then return end
    theirs()[n.id] = n
    -- A note newly pushed to one of the player's teams says so in chat, unless the player turned that off.
    local alerts = not (ns.char and ns.char.pushAlert == false)
    if alerts and n.team and (not old or old.team ~= n.team) and ns.Ledger:TeamRole(n.team) then
        local team = ns.Ledger:State().teams[n.team]
        ns:Print("Note pushed to " .. (team and team.name or "team") .. " · " .. (n.title or "Note") .. " · " ..
            sender:gsub("%-.*$", ""))
    end
    ns:Fire("SCRATCH_CHANGED", n.id)
end

local function onDelete(d, sender)
    local n = type(d.id) == "string" and theirs()[d.id]
    if n and n.owner == sender then
        theirs()[d.id] = nil
        ns:Fire("SCRATCH_CHANGED", d.id)
    end
end

-- A player logging in lists the shared notes they have, and each owner sends back the ones missing or older.
local function onHave(d, sender)
    if sender == ns:PlayerKey() then return end
    local have = {}
    for id, at in tostring(d.h or ""):gmatch("([^:,]+):(%d+)") do have[id] = tonumber(at) end
    for id, n in pairs(mine()) do
        if (n.share or n.team) and (not have[id] or have[id] < n.at) then
            send(n, "WHISPER", sender)
        end
    end
end

function Pad:OnInit()
    ns.Comm:Register("NOTE", onNote)
    ns.Comm:Register("NOTE_DEL", onDelete)
    ns.Comm:Register("NOTE_HAVE", onHave)
end

function Pad:OnLogin()
    C_Timer.After(25, function()
        if not (IsInGuild and IsInGuild()) then return end
        local parts = {}
        for id, n in pairs(theirs()) do
            parts[#parts + 1] = id .. ":" .. n.at
            if #parts >= 30 then break end
        end
        ns.Comm:Send("NOTE_HAVE", { h = table.concat(parts, ",") }, "GUILD", nil, "BULK")
    end)
end
