-- The bridge carries the guild's record between the game and Discord. An addon cannot reach the internet, so the
-- companion on an officer's computer does the carrying through files. Going out, the companion reads the ledger
-- straight from the saved file the game writes on logout or reload. Coming in, it writes Inbox.lua into the
-- addon's folder, which the game runs at the next login or reload, and the bridge takes from it the entries made
-- in Discord, the bot's summary of what it already holds, and the Discord names of linked members.
--
-- Entries made in Discord carry the member as their author and a sequence number from BOT_SEQ upwards, so they
-- never collide with the numbers the member's own copy of GHOST hands out. The bot's summary counts only the
-- game's numbers, which is how an entry made in game knows it has reached Discord.

local ADDON, ns = ...

local Bridge = ns:NewModule("Bridge")

Bridge.BOT_SEQ = ns.Ledger.BOT_SEQ
Bridge.INBOX_VERSION = 1
Bridge.MAX_IMPORT = 2000
Bridge.LINK_CODE = "^%w%w%w%w%w%w%w?%w?$"

local imported = false

local function data()
    local guild = ns:GuildData()
    if not guild then return nil end
    guild.bridge = guild.bridge or {}
    return guild.bridge
end

-- An entry from Discord is one the bot numbered.
function Bridge.FromDiscord(entry)
    return type(entry.s) == "number" and entry.s >= Bridge.BOT_SEQ
end

-- An entry made in game is on Discord once the bot's summary for its author reaches its number.
function Bridge.Reached(sum, entry)
    if Bridge.FromDiscord(entry) then return true end
    local held = sum and sum[entry.a]
    return type(held) == "number" and held >= entry.s
end

-- Pending counts the entries made in game that the bot does not hold yet, which is what an officer's reload would
-- send.
function Bridge.Pending(entries, sum)
    local n = 0
    for _, e in pairs(entries or {}) do
        if not Bridge.Reached(sum, e) then n = n + 1 end
    end
    return n
end

-- Read checks an inbox the companion wrote and returns its parts, or nil when it is not for this guild or not a
-- version this copy understands.
function Bridge._read(inbox, guildName)
    if type(inbox) ~= "table" or inbox.v ~= Bridge.INBOX_VERSION then return nil end
    if type(inbox.guild) ~= "string" or inbox.guild ~= guildName then return nil end
    local sum = {}
    for a, s in pairs(type(inbox.sum) == "table" and inbox.sum or {}) do
        if type(a) == "string" and type(s) == "number" then sum[a] = s end
    end
    local links = {}
    for key, name in pairs(type(inbox.links) == "table" and inbox.links or {}) do
        if type(key) == "string" and type(name) == "string" and #name <= 40 then links[key] = name end
    end
    local entries = {}
    for i, e in ipairs(type(inbox.entries) == "table" and inbox.entries or {}) do
        if i > Bridge.MAX_IMPORT then break end
        if type(e) == "table" then entries[#entries + 1] = e end
    end
    return { at = tonumber(inbox.at) or 0, sum = sum, links = links, entries = entries }
end

-- Import takes the inbox once per session, as soon as the guild is known. Entries from Discord are stored as
-- confirmed, since the bot vouches for them, and are passed on to the guild so members online see them too.
function Bridge:Import()
    if imported then return end
    local guildName = GetGuildInfo("player")
    local store = data()
    if not guildName or not store then return end
    imported = true
    local inbox = Bridge._read(_G.GHOST_INBOX, guildName)
    if not inbox or inbox.at <= (store.at or 0) then return end
    store.at, store.sum, store.links = inbox.at, inbox.sum, inbox.links
    local fresh = {}
    for _, e in ipairs(inbox.entries) do
        if Bridge.FromDiscord(e) and ns.Ledger:Store(e, true) then fresh[#fresh + 1] = e end
    end
    if #fresh > 0 then ns.Ledger:Broadcast(fresh) end
    ns:Fire("BRIDGE_UPDATED")
end

-- Status says where one of the player's own entries has got to.
function Bridge:Status(entry)
    local store = data()
    if not entry or not store or not store.at then return "waiting" end
    return Bridge.Reached(store.sum, entry) and "discord" or "waiting"
end

function Bridge:PendingCount()
    local store = data()
    local guild = ns:GuildData()
    local led = guild and guild.ledger
    if not store or not led then return 0 end
    return Bridge.Pending(led.entries, store.sum)
end

-- LastSeen is the time the bot wrote the inbox this copy last took, or nil when no companion has written one.
function Bridge:LastSeen()
    local store = data()
    return store and store.at or nil
end

function Bridge:DiscordName(key)
    local store = data()
    return store and store.links and store.links[key] or nil
end

-- Link takes the code a member got from /link in Discord. The code goes into the ledger under the player's own
-- name, and the game's word for who sent it is what lets the bot trust the link.
function Bridge:Link(code)
    code = strtrim(code or ""):upper()
    if not code:match(Bridge.LINK_CODE) then
        ns:Print("Link code · 6 to 8 letters and digits from /link in Discord")
        return false
    end
    if ns.Ledger:Add("link", { code = code }) then
        ns:Print("Link code sent · reaches Discord at the next officer reload")
        return true
    end
    ns:Print("Link code not sent")
    return false
end

function Bridge:OnInit()
    ns.RegisterCallback(self, "ROSTER_UPDATED", function() self:Import() end)
end

function Bridge:OnLogin()
    self:Import()
end
