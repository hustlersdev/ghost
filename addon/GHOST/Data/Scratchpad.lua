-- The Scratchpad keeps notes that hold freehand strokes, typed labels and the eight raid markers, on a board
-- measured 0 to 1000 each way so it draws the same at any size. Every note starts private. Its owner shares it
-- with the guild, and an officer can push it to a team, which puts it in every team member's list.
--
-- A shared note goes out whole on the guild channel at bulk priority each time its owner lifts the pen, with each
-- stroke thinned first to the points that matter. A player logging in tells the guild which shared notes they
-- have, and each owner online sends back the ones missing or older. Officers deleting someone else's note goes
-- through the ledger, so it is recorded in the guild log and reaches everyone.
--
-- A team's plan for a raid boss is a note of its own kind that no one owns: one per team and boss, edited by the
-- team's leader and team officers and whoever the Permissions table's Edit strategy row allows, and read by all.
-- It holds the board and three texts (Strategy, Assignments, Notes), each of the four parts stamped with who saved
-- it and when, so the newest wins part by part and someone typing never undoes someone drawing. A part is taken
-- only when its saver may edit the team's plans. Every copy that holds a plan answers a guildmate logging in, so a
-- plan reaches them while its writers are offline. The Raids page edits the texts; the Scratchpad draws on the
-- board. Parker, 2026-12-12.

local ADDON, ns = ...

local Pad = ns:NewModule("Scratchpad")

Pad.MAX_STROKES = 200
Pad.MAX_POINTS = 4000
Pad.MAX_LABELS = 40
Pad.THIN = 4
Pad.PLAN_PARTS = { "board", "strat", "assign", "note" }
Pad.PLAN_TEXT = 1000
Pad.MAX_HAVE_PLANS = 120
-- A changed note goes out once the pen has rested this long, and a stamp further ahead of now than AHEAD is refused.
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
local function cleanPlan(n, out)
    if type(n.plan) ~= "string" or isSecret(n.plan) or not n.plan:find("|", 1, true) or not out.team then
        return nil
    end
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
    if n.plan ~= nil then return cleanPlan(n, out) end
    return out
end

-- PlanId names a team's plan for a boss the same on every copy, so two leaders starting it at once make one note.
local function hash(text, seed)
    local h = seed
    for i = 1, #text do h = (h * 31 + text:byte(i)) % 4294967296 end
    return h
end
function Pad._planId(teamId, boss)
    local text = teamId .. "|" .. boss
    return string.format("p%08x%08x", hash(text, 5381), hash(text, 7919))
end

-- Merge takes, part by part, whichever of two copies of a plan was saved later, when its saver may edit the plan.
-- mayEdit(team, key) answers that. It gives the merged note and whether anything of the newer copy was taken.
function Pad._merge(old, new, mayEdit)
    if not old then
        old = { id = new.id, owner = new.owner, title = new.title, team = new.team, plan = new.plan, at = 0,
            strokes = {}, labels = {}, marks = {}, parts = {} }
    end
    local took = false
    for _, name in ipairs(Pad.PLAN_PARTS) do
        local mine, theirs = old.parts[name], new.parts[name]
        if theirs and (not mine or theirs.at > mine.at) and mayEdit(new.team, theirs.by) then
            old.parts[name] = theirs
            if name == "board" then old.strokes, old.labels, old.marks = new.strokes, new.labels, new.marks end
            took = true
        end
    end
    local at = 0
    for _, part in pairs(old.parts) do at = math.max(at, part.at) end
    old.at = at
    return old, took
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

local function mayEditPlan(teamId, key)
    return ns.Ledger:MayEditStrategy(teamId, key)
end

-- Notes are kept for the whole account, so the same note is edited from a main and its alts. SameOwner says whether
-- two characters are one player as far as the guild knows: the same character, or an alt and its main.
local function sameOwner(a, b)
    if a == b then return true end
    local L = ns.Ledger
    return (L:MainOf(a) or a) == (L:MainOf(b) or b)
end

-- MayPush says whether a note's owner may put it in the team's list: an officer, or someone who runs the team.
local function mayPush(n)
    return n.team ~= nil and (ns.Ledger:IsOfficerKey(n.owner) or ns.Ledger:RunsTeam(n.team, n.owner))
end

-- The notes this account deleted or stopped sharing, so a guildmate who was offline then is told when they next
-- list what they hold.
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

-- MayEdit says whether the player may change a note: their own, or a plan of a team they may plan for.
function Pad:MayEdit(note)
    if not note then return false end
    if note.plan then return mayEditPlan(note.team, ns:PlayerKey()) end
    return self:IsMine(note)
end

-- Plan gives a team's plan for a boss ("Raid|Boss"), making an empty one when make is set and the player may edit.
function Pad:Plan(teamId, boss, make)
    if not teamId then return nil end
    local id = Pad._planId(teamId, boss)
    local note = theirs()[id]
    if note or not make or not mayEditPlan(teamId, ns:PlayerKey()) then return note end
    note = { id = id, owner = ns:PlayerKey(), title = (boss:match("|(.*)$") or boss):sub(1, 40), team = teamId,
        plan = boss, at = 0, strokes = {}, labels = {}, marks = {}, parts = {} }
    theirs()[id] = note
    return note
end

-- PlanText gives one of a plan's texts ("strat", "assign", "note") and who saved it when, or nil.
function Pad:PlanText(note, field)
    local part = note and note.parts and note.parts[field]
    if not part then return nil end
    return part.t, part.by, part.at
end

-- SetPlanText saves one of a plan's texts; an empty text clears it.
function Pad:SetPlanText(note, field, text)
    if not note or not note.plan or not self:MayEdit(note) then return false end
    note.parts[field] = { t = text ~= "" and text or nil, at = now(), by = ns:PlayerKey() }
    self:Save(note, false, true)
    return true
end

local function deleted(id)
    local st = ns.Ledger and ns.Ledger:State()
    return st and st.notesDeleted and st.notesDeleted[id]
end

-- Lists gives the notes in their groups: pushed to the player's teams, shared with the guild, the player's own,
-- and the shared ones the player hid.
function Pad:Lists()
    local hidden = charStore("hiddenNotes")
    local out = { plans = {}, received = {}, shared = {}, mine = {}, hidden = {} }
    for _, n in pairs(mine()) do out.mine[#out.mine + 1] = n end
    for id, n in pairs(theirs()) do
        if not deleted(id) and not mine()[id] then
            local mayTeam = n.team and ns.Ledger:TeamRole(n.team) ~= nil
            -- A note lists under a team only when its owner may push to that team.
            if mayTeam and not n.plan and not mayPush(n) then mayTeam = false end
            if n.plan then
                -- A team's plans list for its members and whoever may edit them; the rest find them on Raids.
                if mayTeam or mayEditPlan(n.team, ns:PlayerKey()) then out.plans[#out.plans + 1] = n end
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

------------------------------------------------------------------------------------------------------------
-- Changes
------------------------------------------------------------------------------------------------------------

-- A note the player owns goes out under the character playing now, and only to the guild it was shared in.
local lastSent = {}
local function send(note, onSent)
    if not (IsInGuild and IsInGuild()) then return false end
    if not note.plan and mine()[note.id] then
        note.guild = note.guild or ns:GuildKey()
        if note.guild ~= ns:GuildKey() then return false end
        note.owner = ns:PlayerKey()
    end
    lastSent[note.id] = { at = note.at, t = GetTime() }
    ns.Comm:Send("NOTE", Pad._clean(note), "GUILD", nil, "BULK", onSent)
    return true
end

-- Save stamps the note and, when it is shared or pushed, sends it to the guild once the pen has rested for IDLE
-- seconds, so a drawing goes out when it pauses instead of every two seconds. One copy of a note is on its way at
-- a time: a change made meanwhile goes out after it. Quiet saves wait for a later one, as the eraser does while
-- dragging.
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
        flying[id] = send(n, function()
            flying[id] = nil
            if again[id] then
                again[id] = nil
                sendWhenIdle(id)
            end
        end) or nil
    end)
end

function Pad:Save(note, quiet, textOnly)
    note.at = now()
    -- A change to a plan that is not one of its texts is a change to its board.
    if note.plan and not textOnly then note.parts.board = { at = note.at, by = ns:PlayerKey() } end
    if quiet then return end
    if note.plan or (mine()[note.id] and (note.share or note.team)) then sendWhenIdle(note.id) end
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

-- Push puts a note in a team's list, for officers and the team's leaders. Nil takes it off again.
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

function Pad:AddStroke(note, color, flat)
    if #note.strokes >= Pad.MAX_STROKES then return false end
    local p = Pad._thin(flat, Pad.THIN)
    for i = 1, #p do p[i] = clampInt(p[i], 0, 1000) end
    if #p < 2 then return false end
    -- The board is full at the number of points a guildmate's copy keeps, so nothing drawn here is lost there.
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

------------------------------------------------------------------------------------------------------------
-- Messages
------------------------------------------------------------------------------------------------------------

-- Each plan's newest copy heard and when, so a copy answering a guildmate's login stays quiet when another copy
-- sent the same or newer after the guildmate asked.
local heard, heardWhen = {}, {}
local clock = 0
local function tick()
    clock = clock + 1
    return clock
end

-- A plan can arrive before the ledger that names its team, as at a first login; it waits for the ledger then.
local waiting = {}

local function onPlan(n)
    if n.id ~= Pad._planId(n.team, n.plan) then return end
    -- A part stamped ahead of now would win over every real save after it.
    local limit = now() + Pad.AHEAD
    for name, part in pairs(n.parts) do
        if part.at > limit then n.parts[name] = nil end
    end
    if n.at > limit then n.at = limit end
    if not ns.Ledger:State().teams[n.team] then
        local w = waiting[n.id]
        if not w or w.at < n.at then waiting[n.id] = n end
        return
    end
    local merged, took = Pad._merge(theirs()[n.id], n, mayEditPlan)
    if n.at >= (heard[n.id] or 0) then heard[n.id], heardWhen[n.id] = n.at, tick() end
    if not took then return end
    theirs()[n.id] = merged
    ns:Fire("SCRATCH_CHANGED", n.id)
end

local function onNote(d, sender)
    local n = Pad._clean(d)
    if not n or mine()[n.id] then return end
    if n.plan then return onPlan(n) end
    if n.owner ~= sender or n.at > now() + Pad.AHEAD then return end
    if not n.share and not n.team then return end
    local old = theirs()[n.id]
    if old and (old.at > n.at or not sameOwner(old.owner, n.owner)) then return end
    theirs()[n.id] = n
    -- Guildmates' notes are kept up to a number; past it the one changed longest ago makes room.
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
    -- A note newly pushed to one of the player's teams says so in chat, unless the player turned that off.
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

-- A player logging in lists the shared notes they have. Each owner sends back the ones missing or older, and
-- tells them of the ones deleted or no longer shared. Answers go on the guild channel one at a time, so a note
-- several guildmates asked for at once is sent once.
local function sendInTurn(ids, skip)
    local i = 0
    local function step()
        i = i + 1
        local id = ids[i]
        if not id then return end
        local n = mine()[id] or theirs()[id]
        if not n or (skip and skip(id, n)) or not send(n, function() C_Timer.After(Pad.ANSWER_STEP, step) end) then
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
        local justSent = last and last.at == n.at and GetTime() - last.t < Pad.RESEND_GAP
        if (n.share or n.team) and (not have[id] or have[id] < n.at) and not justSent then own[#own + 1] = id end
    end
    sendInTurn(own)
    for id in pairs(have) do
        local n = mine()[id]
        if gone()[id] or (n and not n.share and not n.team) then
            ns.Comm:Send("NOTE_DEL", { id = id }, "GUILD", nil, "BULK")
        end
    end
    -- Plans have no owner, so every copy may answer: after a short random wait, one plan at a time, and only with
    -- what no other copy sent meanwhile. A list cut short says so, and then only plans it named as older are sent.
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

function Pad:OnInit()
    ns.RegisterCallback(Pad, "LEDGER_UPDATED", function()
        local list = waiting
        waiting = {}
        for _, n in pairs(list) do onPlan(n) end
    end)
    ns.Comm:Register("NOTE", onNote)
    ns.Comm:Register("NOTE_DEL", onDelete)
    ns.Comm:Register("NOTE_HAVE", onHave)
end

function Pad:OnLogin()
    C_Timer.After(25, function()
        if not (IsInGuild and IsInGuild()) then return end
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
