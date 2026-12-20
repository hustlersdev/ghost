local Client = require("wow.client")

local World = {}
World.__index = World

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
    self.root = opts.root or os.getenv("GHOST_ADDON_ROOT") or "addon/GHOST/"
    self.clients = {}
    self.guilds = {}
    self.pending = {}
    self.log = {}
    self.seq = 0
    self.throttle = opts.throttle
    return self
end

function World:Spend(from, prefix)
    local t = self.throttle
    if not t then return true end
    from.buckets = from.buckets or {}
    local b = from.buckets[prefix]
    if not b then
        b = { left = t.burst, at = self.now }
        from.buckets[prefix] = b
    end
    b.left = math.min(t.burst, b.left + (self.now - b.at) * t.rate)
    b.at = self.now
    if b.left < 1 then return false end
    b.left = b.left - 1
    return true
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

    if not self:Spend(from, prefix) then return "AddonMessageThrottle" end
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

function World:BytesSent(prefix, from)
    local total = 0
    for _, e in ipairs(self.log) do
        if (not prefix or e.prefix == prefix) and (not from or e.from == from) then total = total + #e.text end
    end
    return total
end

local function bySchedule(a, b)
    if a.due ~= b.due then return a.due < b.due end
    return a.seq < b.seq
end

function World:Tick(dt)
    self.now = self.now + dt
    local due = {}
    local keep = {}
    for _, item in ipairs(self.pending) do
        if item.due <= self.now + 1e-9 then due[#due + 1] = item else keep[#keep + 1] = item end
    end
    self.pending = keep
    for _, c in ipairs(self.clients) do
        if c.online then
            for _, t in ipairs(c:TakeDueTimers(self.now)) do due[#due + 1] = t end
        end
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

function World:Advance(seconds)
    local target = self.now + (seconds or 0)
    repeat
        local dt = math.min(self.step, target - self.now)
        if dt < 0 then dt = 0 end
        self:Tick(dt)
    until self.now >= target - 1e-9
end

return World
