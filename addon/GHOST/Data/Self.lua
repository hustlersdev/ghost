-- Self builds the report a player's own copy of GHOST sends about its character: class, level, item level,
-- professions, gear and the account's other characters, so that the Roster can show all of it without anyone
-- being inspected. Reading the game is kept apart from assembling the report, which is a pure function the
-- test harness can call with made-up values.

local ADDON, ns = ...

local Self = ns:NewModule("Self")

-- The report waits a few seconds after login, at a random point so that a guild logging in for raid night
-- does not send every report in the same second.
Self.LOGIN_DELAY_MIN = 8
Self.LOGIN_DELAY_MAX = 30
-- Changing gear comes in bursts of several events, so the first change starts this wait and every change
-- inside it ends up in the same report.
Self.DEBOUNCE = 10
Self.SKILL_DEBOUNCE = 60
-- One player can ask for a report at most this often, which keeps a spammed request from using the budget.
Self.REQUEST_COOLDOWN = 30
Self.ANSWER_DELAY_MIN = 2
Self.ANSWER_DELAY_MAX = 8
Self.ANSWER_COOLDOWN = 120

-- The equipped slots worth reporting. The shirt (4) and the tabard (19) say nothing about readiness.
Self.SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }

local function isSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) and true or false
end

local function now()
    return GetServerTime and GetServerTime() or time()
end

------------------------------------------------------------------------------------------------------------
-- Pure functions
------------------------------------------------------------------------------------------------------------

-- Assemble takes plain values and returns the report as it goes on the wire. The keys are short because every
-- byte of a report costs bandwidth on the shared prefix.
--   raw = { key, class, level, ilvl, professions = { {name, skill, max} }, gear = { [slot] = link },
--           version, mainKey, alts = { key, ... }, time }
function Self._assemble(raw)
    local report = {
        key = raw.key,
        class = raw.class,
        level = raw.level,
        ver = raw.version,
        updated = raw.time,
    }
    if type(raw.ilvl) == "number" and raw.ilvl > 0 then
        report.ilvl = math.floor(raw.ilvl * 10 + 0.5) / 10
    end
    if raw.professions and #raw.professions > 0 then
        local list = {}
        for i, p in ipairs(raw.professions) do
            list[i] = { name = p.name, skill = p.skill, max = p.max }
        end
        report.prof = list
    end
    if raw.gear and next(raw.gear) then
        local gear = {}
        for slot, link in pairs(raw.gear) do gear[slot] = link end
        report.gear = gear
    end
    -- Recipes go by profession as the ids of what each one makes: an item id, or a negative spell id for an
    -- enchant, which makes no item.
    if type(raw.recipes) == "table" and next(raw.recipes) then
        local rec = {}
        for prof, ids in pairs(raw.recipes) do
            local list = {}
            for i, id in ipairs(ids) do list[i] = id end
            rec[prof] = list
        end
        report.rec = rec
    end
    if raw.mainKey and raw.mainKey ~= raw.key then report.main = raw.mainKey end
    if raw.alts and #raw.alts > 0 then report.alts = raw.alts end
    -- The player's Discord name travels with the report, so the guild's bot can match it once it runs.
    if type(raw.discord) == "string" and raw.discord ~= "" then report.dc = raw.discord end
    -- The Discord user id lets the companion ping the player; only a real id (17 to 20 digits) travels.
    if ns.Ledger._snowflake(raw.discordId) then report.did = raw.discordId end
    return report
end

-- RecordCharacter notes a character in the account-wide list and makes the first one ever recorded the
-- default main, until the player picks another. It works on whatever table it is given.
function Self._recordCharacter(db, key, info, when)
    db.characters = db.characters or {}
    local entry = db.characters[key] or {}
    entry.name = info.name
    entry.realm = info.realm
    entry.class = info.class
    entry.level = info.level
    entry.guild = info.guild
    entry.seen = when
    db.characters[key] = entry
    if not db.main or not db.characters[db.main] then db.main = key end
    return entry
end

-- The main is reported only when it is in the same guild, since a main in another guild means nothing to this
-- guild's roster. Alts are the account's other characters in this guild, sorted so the report stays stable.
function Self._linksFor(db, key, guildKey)
    local mainKey, alts = nil, {}
    if not guildKey or not db.characters then return nil, alts end
    local main = db.main and db.characters[db.main]
    if main and main.guild == guildKey and db.main ~= key then mainKey = db.main end
    for other, entry in pairs(db.characters) do
        if other ~= key and entry.guild == guildKey then alts[#alts + 1] = other end
    end
    table.sort(alts)
    return mainKey, alts
end

------------------------------------------------------------------------------------------------------------
-- Reading the game
------------------------------------------------------------------------------------------------------------

function Self:Key()
    return ns.Comm:PlayerKey()
end

-- Forever runs retail's GetAverageItemLevel, whose second value is the equipped average. If the function is
-- missing, the item levels of the equipped slots are averaged instead.
local function readItemLevel(gear)
    if GetAverageItemLevel then
        local ok, _, equipped = pcall(GetAverageItemLevel)
        if ok and type(equipped) == "number" and not isSecret(equipped) and equipped > 0 then return equipped end
    end
    local getLevel = C_Item and C_Item.GetDetailedItemLevelInfo or GetDetailedItemLevelInfo
    if not getLevel then return nil end
    local total, count = 0, 0
    for _, link in pairs(gear) do
        local ok, level = pcall(getLevel, link)
        if ok and type(level) == "number" then
            total, count = total + level, count + 1
        end
    end
    if count == 0 then return nil end
    return total / count
end

-- Retail's GetProfessions returns spell-book indices for up to five professions, read through
-- GetProfessionInfo. The classic skill list is the fallback, keeping lines the player can abandon, which are the
-- primary professions. Both need checking on a Forever character with professions.
local function readProfessions()
    local list = {}
    if GetProfessions and GetProfessionInfo then
        local ok, a, b, c, d, e, f = pcall(GetProfessions)
        if ok then
            for _, index in ipairs({ a or false, b or false, c or false, d or false, e or false, f or false }) do
                if index then
                    local okInfo, name, _, skill, maxSkill = pcall(GetProfessionInfo, index)
                    if okInfo and type(name) == "string" and not isSecret(name) then
                        list[#list + 1] = { name = name, skill = tonumber(skill), max = tonumber(maxSkill) }
                    end
                end
            end
        end
        -- This list names every profession the character has, secondary ones too.
        if #list > 0 then return list, true end
    end
    if GetNumSkillLines and GetSkillLineInfo then
        local okCount, count = pcall(GetNumSkillLines)
        if okCount and type(count) == "number" then
            for i = 1, count do
                local ok, name, isHeader, _, rank, _, _, maxRank, abandonable = pcall(GetSkillLineInfo, i)
                if ok and not isHeader and abandonable and type(name) == "string" then
                    list[#list + 1] = { name = name, skill = tonumber(rank), max = tonumber(maxRank) }
                end
            end
        end
    end
    return list, false
end

-- A profession the character dropped takes its recipes with it. That is only safe to judge from the full list of
-- professions, and when that list and the kept recipes agree on at least one name, so a client that names its
-- professions differently loses nothing.
function Self._dropLost(recipes, professions, full)
    if not full or type(recipes) ~= "table" then return false end
    local has, agree = {}, false
    for _, p in ipairs(professions) do has[p.name] = true end
    for prof in pairs(recipes) do
        if has[prof] then agree = true end
    end
    if not agree then return false end
    local dropped = false
    for prof in pairs(recipes) do
        if not has[prof] then
            recipes[prof] = nil
            dropped = true
        end
    end
    return dropped
end

-- Signature is a text that is the same for two reports that say the same, whatever the time they were built.
function Self._signature(value, skip)
    local t = type(value)
    if t ~= "table" then return t:sub(1, 1) .. tostring(value) end
    local keys = {}
    for k in pairs(value) do
        if k ~= skip then keys[#keys + 1] = k end
    end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local parts = {}
    for i, k in ipairs(keys) do parts[i] = tostring(k) .. "=" .. Self._signature(value[k]) end
    return "{" .. table.concat(parts, ",") .. "}"
end

local function readGear()
    local gear = {}
    for _, slot in ipairs(Self.SLOTS) do
        local link = GetInventoryItemLink("player", slot)
        if type(link) == "string" and not isSecret(link) then gear[slot] = link end
    end
    return gear
end

local function readIdentity()
    local key = ns:PlayerKey()
    local realm = ns:Realm()
    local name = key and realm and key:match("^(.-)%-") or key
    local _, class = UnitClass("player")
    local level = UnitLevel("player")
    return name, realm, class, level
end

-- Build reads everything from the game and returns the finished report, or nil before the player's name is
-- known.
function Self:Build()
    local key = self:Key()
    if not key then return nil end
    local _, _, class, level = readIdentity()
    local gear = readGear()
    local guildKey = ns:GuildKey()
    local mainKey, alts = Self._linksFor(ns.db, key, guildKey)
    local professions, full = readProfessions()
    if Self._dropLost(ns.char and ns.char.recipes, professions, full) then ns:Fire("RECIPES_CHANGED") end
    return Self._assemble({
        key = key,
        class = class,
        level = level,
        ilvl = readItemLevel(gear),
        professions = professions,
        gear = gear,
        version = ns.version,
        mainKey = mainKey,
        alts = alts,
        recipes = ns.char and ns.char.recipes,
        discord = ns.db and ns.db.discord,
        discordId = ns.db and ns.db.discordId,
        time = now(),
    })
end

function Self:RecordCharacter()
    local key = self:Key()
    if not key then return end
    local name, realm, class, level = readIdentity()
    Self._recordCharacter(ns.db, key, {
        name = name, realm = realm, class = class, level = level, guild = ns:GuildKey(),
    }, now())
end

------------------------------------------------------------------------------------------------------------
-- Sending
------------------------------------------------------------------------------------------------------------

-- Send builds a fresh report, hands it to the Roster as the player's own, and sends it to the guild, or to one
-- player when target is given.
-- A send that only follows a change in the game is skipped when the report reads as the last one sent did, which
-- is most of them: the game reports gear and skill changes that leave the report as it was.
function Self:Send(target, onlyIfChanged)
    if not IsInGuild() then return end
    local report = self:Build()
    if not report then return end
    local sig = Self._signature(report, "time")
    if onlyIfChanged and not target and sig == self.sentSig then return false end
    if not target then self.sentSig = sig end
    self.lastReport = report
    if ns.Roster and ns.Roster.AcceptOwn then ns.Roster:AcceptOwn(report) end
    if target then
        ns.Comm:Send("REPORT", report, "WHISPER", target, "BULK")
    else
        ns.Comm:Send("REPORT", report, "GUILD", nil, "BULK")
    end
end

local pending
function Self:Schedule(delay, onlyIfChanged)
    if pending then return end
    pending = true
    C_Timer.After(delay or Self.DEBOUNCE, function()
        pending = false
        Self:RecordCharacter()
        Self:Send(nil, onlyIfChanged)
    end)
end

local lastAnswered = {}
local function onRequest(_, sender)
    local t = GetTime()
    if lastAnswered[sender] and t - lastAnswered[sender] < Self.REQUEST_COOLDOWN then return end
    lastAnswered[sender] = t
    Self:Send(sender)
end

-- A member who logs in after the player hears nothing from the player's login broadcast, so the first report from
-- a newcomer is answered with the player's own. The answer goes to the whole guild rather than as a whisper,
-- because the sync whispers never reached the other player in the first two-player test on Forever. One answer
-- every ANSWER_COOLDOWN seconds covers everyone who arrived in that time.
local lastAnswer, answerPending = -math.huge, false
local function onArrival()
    if answerPending or GetTime() - lastAnswer < Self.ANSWER_COOLDOWN then return end
    answerPending = true
    local delay = Self.ANSWER_DELAY_MIN + math.random() * (Self.ANSWER_DELAY_MAX - Self.ANSWER_DELAY_MIN)
    C_Timer.After(delay, function()
        answerPending = false
        lastAnswer = GetTime()
        Self:Send()
    end)
end

function Self:OnInit()
    ns.Comm:Register("REPORT_REQ", onRequest)
    ns.RegisterCallback(Self, "MEMBER_ARRIVED", onArrival)
end

function Self:OnLogin()
    self:RecordCharacter()
    self:Schedule(math.random(Self.LOGIN_DELAY_MIN, Self.LOGIN_DELAY_MAX))

    -- Skill points come one at a time while crafting, so they wait longer and go out as one report.
    local wait = { SKILL_LINES_CHANGED = Self.SKILL_DEBOUNCE }
    for _, event in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "SKILL_LINES_CHANGED" }) do
        if not C_EventUtils or not C_EventUtils.IsEventValid or C_EventUtils.IsEventValid(event) then
            ns:On(event, function() Self:Schedule(wait[event] or Self.DEBOUNCE, true) end)
        end
    end
    -- The guild's name can arrive after login, so the character's guild is written again once it is known.
    ns:On("PLAYER_GUILD_UPDATE", function() Self:RecordCharacter() end)
end
