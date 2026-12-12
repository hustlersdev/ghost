-- A trial has a start date, a sponsor and a review date, and GHOST tells officers when the review is due. The
-- ledger holds each trial and what officers decided; this file starts a trial when someone joins and counts the
-- guild chat lines this copy sees from trials.
--
-- A recruit a member recommended and an officer invited starts with that member as sponsor. Anyone else who joins
-- starts a trial too while the guild's Join as trial setting is on, which it is unless the Guild Master turns it
-- off. Only an officer's copy writes the start, and the ledger takes the first one.

local ADDON, ns = ...
local Trials = ns:NewModule("Trials")

Trials.DEFAULT_DAYS = 14
Trials.RECENT_JOIN = 600

local function Ledger() return ns.Ledger end

-- List gives the trials by key that are running or declined, for members still in the guild.
function Trials:List()
    local out = {}
    local st = Ledger():State()
    for key, t in pairs(st.trials) do
        local m = ns.Roster and ns.Roster:Get(key)
        if (t.st == "running" or t.st == "declined") and not (m and m.left) then
            out[#out + 1] = { key = key, t = t }
        end
    end
    table.sort(out, function(a, b) return a.t.review < b.t.review end)
    return out
end

function Trials:Due()
    local now, n = Ledger():Now(), 0
    for _, x in ipairs(self:List()) do
        if x.t.st == "running" and x.t.review <= now then n = n + 1 end
    end
    return n
end

-- FilledIn counts the raid nights a member was given a fill-in spot since a time.
function Trials:FilledIn(key, since)
    local n = 0
    local L = Ledger()
    for evId, byMember in pairs(L:State().fills) do
        local f = byMember[key]
        local at = L:EventAt(evId)
        if f and f.st == "given" and at and at >= since then n = n + 1 end
    end
    return n
end

-- ChatLines gives the guild chat lines this copy has seen from a member.
function Trials:ChatLines(key)
    local counts = ns:GuildData() and ns:GuildData().trialChat
    return counts and counts[key] or 0
end

local function firstName(s)
    return (s or ""):match("^([^%s%-]+)")
end

-- OnJoins starts trials for members who joined in the last few minutes and have no trial record of any kind.
-- A copy that has just logged in waits until the ledger has caught up, so a member whose trial was decided while
-- this officer was away is not put back on trial. Each officer's copy then waits a few seconds of its own and
-- looks again, so of several officers online one writes the start.
Trials.SETTLE = 60
Trials.WRITE_MIN = 1
Trials.WRITE_MAX = 10
local readyAt
local waiting = {}

local function sponsorOf(st, m, key)
    local sponsor
    for _, r in pairs(st.recs) do
        if r.st == "invited" and firstName(r.name) == firstName(m.name or key) then sponsor = r.by end
    end
    return sponsor
end

function Trials:_onJoins()
    local L = Ledger()
    if not L:IsOfficerKey(ns:PlayerKey()) then return end
    if not readyAt or GetTime() < readyAt then return end
    local st, now = L:State(), L:Now()
    -- The saved member list is read as it is, with no record built for each member on every roster update.
    local guild = ns:GuildData()
    for key, m in pairs(guild and guild.members or {}) do
        if not m.left and m.joinedAt and now - m.joinedAt < Trials.RECENT_JOIN and not st.trials[key]
            and not waiting[key] and (sponsorOf(st, m, key) or (st.trialJoin or 1) == 1) then
            waiting[key] = true
            C_Timer.After(Trials.WRITE_MIN + math.random() * (Trials.WRITE_MAX - Trials.WRITE_MIN), function()
                waiting[key] = nil
                local state = L:State()
                if state.trials[key] or not L:IsOfficerKey(ns:PlayerKey()) then return end
                local sponsor = sponsorOf(state, m, key)
                if sponsor or (state.trialJoin or 1) == 1 then
                    L:Add("trial", { m = key, op = "start", sponsor = sponsor })
                end
            end)
        end
    end
end

function Trials:OnLogin()
    readyAt = GetTime() + Trials.SETTLE
    C_Timer.After(Trials.SETTLE + 1, function() Trials:_onJoins() end)
end

function Trials:OnInit()
    ns:On("CHAT_MSG_GUILD", function(_, _, sender)
        local key = sender and ns:NameKey(sender)
        local t = key and Ledger():State().trials[key]
        local g = ns:GuildData()
        if t and t.st == "running" and g then
            g.trialChat = g.trialChat or {}
            g.trialChat[key] = (g.trialChat[key] or 0) + 1
        end
    end)
    ns.RegisterCallback(Trials, "ROSTER_UPDATED", function() Trials:_onJoins() end)
end
