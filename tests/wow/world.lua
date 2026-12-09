-- A World holds what several game clients share: one clock, the guild rosters the server knows about, and the
-- network that carries addon messages between clients. Every client made from the same World sees the same
-- time, so a test can log two characters in, advance the clock and watch a sync run end to end.

local Client = require("wow.client")

local World = {}
World.__index = World

-- The clock starts at an arbitrary GetTime() value, and server time starts at a fixed date in late 2025 so that
-- stamps in a test are stable from one run to the next.
local DEFAULTS = {
    start = 1000,
    serverTime = 1765000000,
    step = 0.1,
    latency = 0.05,
}

function World.new(opts)
    opts = opts or {}
    local self = setmetatable({}, World)
    self.start = opts.start or DEFAULTS.start
    self.now = self.start
    self.serverStart = opts.serverTime or DEFAULTS.serverTime
    self.step = opts.step or DEFAULTS.step
    self.latency = opts.latency or DEFAULTS.latency
    -- GHOST_ADDON_ROOT lets a contributor run the specs against another copy of the addon, such as a patched one.
    self.root = opts.root or os.getenv("GHOST_ADDON_ROOT") or "addon/GHOST/"
    self.clients = {}
    self.guilds = {}
    self.pending = {}
    self.log = {}
    self.seq = 0
    return self
end

function World:Time()
    return self.now
end

function World:ServerTime()
    return self.serverStart + math.floor(self.now - self.start)
end

function World:NextSeq()
    self.seq = self.seq + 1
    return self.seq
end

------------------------------------------------------------------------------------------------------------
-- Guilds
------------------------------------------------------------------------------------------------------------

-- A guild here is what the server would return from the roster functions. Members are plain rows, and a client
-- that logs in to a character in the guild is marked online in its row automatically.
--   member = { name = "Name-Realm", rank, rankIndex, level, class, classDisplay, zone, note, officerNote,
--              online, lastOnline = seconds since last seen }
function World:Guild(name, realm)
    local guild = self.guilds[name]
    if not guild then
        guild = { name = name, realm = realm or "Realm", ranks = { "Guild Master", "Officer", "Member" }, members = {} }
        self.guilds[name] = guild
    end
    return guild
end

function World:AddMember(guildName, member)
    local guild = self:Guild(guildName)
    for _, m in ipairs(guild.members) do
        if m.name == member.name then
            for k, v in pairs(member) do m[k] = v end
            return m
        end
    end
    member.rankIndex = member.rankIndex or 2
    member.rank = member.rank or guild.ranks[member.rankIndex + 1] or "Member"
    member.level = member.level or 60
    member.class = member.class or "WARRIOR"
    member.note = member.note or ""
    member.officerNote = member.officerNote or ""
    guild.members[#guild.members + 1] = member
    return member
end

function World:RemoveMember(guildName, fullName)
    local guild = self:Guild(guildName)
    for i, m in ipairs(guild.members) do
        if m.name == fullName then
            table.remove(guild.members, i)
            return true
        end
    end
    return false
end

------------------------------------------------------------------------------------------------------------
-- Clients
------------------------------------------------------------------------------------------------------------

-- NewClient makes a client for one character. See wow/client.lua for the options.
function World:NewClient(opts)
    local client = Client.new(self, opts)
    self.clients[#self.clients + 1] = client
    return client
end

function World:Online()
    local list = {}
    for _, c in ipairs(self.clients) do
        if c.online then list[#list + 1] = c end
    end
    return list
end

function World:FindClient(fullName)
    for _, c in ipairs(self.clients) do
        if c.online and c:FullName() == fullName then return c end
    end
    return nil
end

------------------------------------------------------------------------------------------------------------
-- The network
------------------------------------------------------------------------------------------------------------

-- Transmit is called by a client's C_ChatInfo.SendAddonMessage once the stub has accepted a message. It works
-- out who hears it the way the server would: everyone online in the guild for GUILD (the sender included,
-- since the game echoes guild messages back), officers for OFFICER, one character for WHISPER and the
-- sender's group for PARTY and RAID. A recipient only gets CHAT_MSG_ADDON when it registered the prefix.
function World:Transmit(from, prefix, text, chatType, target)
    local recipients = {}
    local whisperTarget
    if chatType == "GUILD" or chatType == "OFFICER" then
        if not from.guild then return "NotInGuild" end
        for _, c in ipairs(self:Online()) do
            if c.guild == from.guild and (chatType == "GUILD" or c.officer) then recipients[#recipients + 1] = c end
        end
    elseif chatType == "WHISPER" then
        if type(target) ~= "string" or target == "" then return "TargetRequired" end
        whisperTarget = target:find("-", 1, true) and target or (target .. "-" .. from.realm)
        local c = self:FindClient(whisperTarget)
        if c then recipients[1] = c end
    elseif chatType == "PARTY" or chatType == "RAID" or chatType == "INSTANCE_CHAT" then
        if not from.group then return "NotInGroup" end
        for _, c in ipairs(self:Online()) do
            if c.group == from.group then recipients[#recipients + 1] = c end
        end
    elseif chatType ~= "CHANNEL" then
        return "InvalidChatType"
    end

    local entry = {
        time = self.now, from = from:FullName(), prefix = prefix, text = text, chatType = chatType,
        target = whisperTarget, delivered = {},
    }
    self.log[#self.log + 1] = entry

    for _, c in ipairs(recipients) do
        if c.prefixes[prefix] then
            entry.delivered[#entry.delivered + 1] = c:FullName()
            self.pending[#self.pending + 1] = {
                due = self.now + self.latency,
                seq = self:NextSeq(),
                client = c,
                args = { prefix, text, chatType, from:FullName(), whisperTarget and c.name or "", 0, 0, "", 0 },
            }
        end
    end
    return "Success"
end

-- BytesSent adds up the text sent on a prefix, optionally from one sender, which lets a test check that a sync
-- stays inside the bandwidth the design allows.
function World:BytesSent(prefix, from)
    local total = 0
    for _, e in ipairs(self.log) do
        if (not prefix or e.prefix == prefix) and (not from or e.from == from) then total = total + #e.text end
    end
    return total
end

------------------------------------------------------------------------------------------------------------
-- Running time forward
------------------------------------------------------------------------------------------------------------

local function bySchedule(a, b)
    if a.due ~= b.due then return a.due < b.due end
    return a.seq < b.seq
end

-- Each tick runs what was due by its end, in the order it was scheduled, then gives every shown frame its
-- OnUpdate. Anything scheduled during a tick waits for the next one, the way C_Timer.After(0) waits for the
-- next frame in game.
function World:Tick(dt)
    self.now = self.now + dt
    local due = {}
    local keep = {}
    for _, item in ipairs(self.pending) do
        if item.due <= self.now + 1e-9 then due[#due + 1] = item else keep[#keep + 1] = item end
    end
    self.pending = keep
    for _, c in ipairs(self.clients) do
        for _, t in ipairs(c:TakeDueTimers(self.now)) do due[#due + 1] = t end
    end
    table.sort(due, bySchedule)
    for _, item in ipairs(due) do
        if item.client then
            if item.client.online then item.client:Fire("CHAT_MSG_ADDON", unpack(item.args, 1, 9)) end
        else
            item.owner:RunTimer(item)
        end
    end
    for _, c in ipairs(self.clients) do
        if c.online then c:RunOnUpdate(dt) end
    end
end

-- Advance moves the clock forward by the given number of seconds in steps of World.step.
function World:Advance(seconds)
    local target = self.now + (seconds or 0)
    repeat
        local dt = math.min(self.step, target - self.now)
        if dt < 0 then dt = 0 end
        self:Tick(dt)
    until self.now >= target - 1e-9
end

return World
