local ADDON, ns = ...

local Self = ns:NewModule("Self")

Self.LOGIN_DELAY_MIN = 8
Self.LOGIN_DELAY_MAX = 30
Self.DEBOUNCE = 10
Self.SKILL_DEBOUNCE = 60
Self.REQUEST_COOLDOWN = 30
Self.SPEC_MIN_POINTS = 11
Self.GROUP_INFO_GAP = 60

Self.SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }

local function isSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) and true or false
end

local function now()
    return GetServerTime and GetServerTime() or time()
end

function Self._assemble(raw)
    local report = {
        key = raw.key,
        class = raw.class,
        level = raw.level,
        ver = raw.version,
        updated = raw.time,
    }
    if type(raw.race) == "number" and raw.race > 0 then report.race = math.floor(raw.race) end
    if raw.sex == 2 or raw.sex == 3 then report.sex = raw.sex end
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
    if type(raw.discord) == "string" and raw.discord ~= "" then report.dc = raw.discord end
    if ns.Ledger._snowflake(raw.discordId) then report.did = raw.discordId end
    if ns.Mines then report.ms = ns.Mines.CleanTimes(raw.ms) end
    if ns.Patience then report.pt = ns.Patience.Clean(raw.pt) end
    if ns.Words then report.wd = ns.Words.Clean(raw.wd) end
    if ns.Crypt then report.cf = ns.Crypt.Clean(raw.cf) end
    if ns.Pinball then report.pb = ns.Pinball.Clean(raw.pb) end
    if ns.Sudoku then report.su = ns.Sudoku.Clean(raw.su) end
    if ns.Sims then report.sim = ns.Sims.Clean(raw.sim) end
    return report
end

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

function Self:Key()
    return ns.Comm:PlayerKey()
end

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
        race = UnitRace and select(3, UnitRace("player")),
        sex = UnitSex and UnitSex("player"),
        version = ns.version,
        mainKey = mainKey,
        alts = alts,
        recipes = ns.char and ns.char.recipes,
        discord = ns.db and ns.db.discord,
        discordId = ns.db and ns.db.discordId,
        ms = ns.Mines and ns.Mines:Shared(),
        pt = ns.Patience and ns.Patience:Shared(),
        wd = ns.Words and ns.Words:Shared(),
        cf = ns.Crypt and ns.Crypt:Shared(),
        pb = ns.Pinball and ns.Pinball:Shared(),
        su = ns.Sudoku and ns.Sudoku:Shared(),
        sim = ns.Sims and ns.Sims:Shared(),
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

function Self:Send(target, onlyIfChanged)
    if not IsInGuild() then return end
    local report = self:Build()
    if not report then return end
    local sig = Self._signature(report, "updated")
    if ns.char then
        if ns.char.reportSig == sig and type(ns.char.reportAt) == "number" and ns.char.reportAt <= report.updated then
            report.updated = ns.char.reportAt
        else
            ns.char.reportSig, ns.char.reportAt = sig, report.updated
        end
    end
    if onlyIfChanged and not target and sig == self.sentSig then return false end
    if not target then self.sentSig = sig end
    self.lastReport = report
    if ns.Roster and ns.Roster.AcceptOwn then ns.Roster:AcceptOwn(report) end
    if target then
        ns.Comm:Send("REPORT", report, "WHISPER", target, "BULK")
    else
        ns.Comm:Send("REPORT", report, "GUILD", nil, "BULK", function(sent)
            if sent and ns.char then ns.char.reportSent = sig end
        end)
    end
end

function Self._talentSpec(specs, read)
    if not specs or not read then return nil, 0 end
    local best, most, tie = nil, 0, false
    for i = 1, #specs do
        local ok, a, _, c, _, e = pcall(read, i)
        local points = ok and (type(a) == "number" and e or c) or nil
        if type(points) == "number" and not isSecret(points) then
            if points > most then
                best, most, tie = specs[i], points, false
            elseif points == most and points > 0 then
                tie = true
            end
        end
    end
    if tie then return nil, most end
    return best, most
end

function Self:TalentSpec()
    local _, class = UnitClass("player")
    local spec, points = Self._talentSpec(ns.Ledger.CLASS_SPECS[class or ""], GetTalentTabInfo)
    return spec, points
end

function Self:SuggestSpec()
    local key = self:Key()
    local L = ns.Ledger
    if not key or not IsInGuild() or not L then return end
    local held = L:State().roles[key]
    if held and held.spec then return end
    local spec, points = self:TalentSpec()
    if spec and points >= Self.SPEC_MIN_POINTS and not (held and held.auto == spec) then
        L:Add("spec.set", { m = key, spec = spec, auto = true })
    end
end

function Self._professionText(list)
    local parts = {}
    for _, p in ipairs(list or {}) do
        if type(p.name) == "string" then parts[#parts + 1] = p.name .. (p.skill and (" " .. p.skill) or "") end
    end
    return table.concat(parts, ","):sub(1, 120)
end

local groupSize, lastGroupInfo, groupInfoWaiting = 0, -math.huge, false
function Self:SendGroupInfo()
    if not (IsInGroup and IsInGroup()) then
        groupSize = 0
        return
    end
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    local grew = n > groupSize
    groupSize = n
    if not grew and not groupInfoWaiting then return end
    local wait = Self.GROUP_INFO_GAP - (GetTime() - lastGroupInfo)
    if wait > 0 then
        if not groupInfoWaiting then
            groupInfoWaiting = true
            C_Timer.After(wait, function() Self:SendGroupInfo() end)
        end
        return
    end
    groupInfoWaiting = false
    lastGroupInfo = GetTime()
    local key = self:Key()
    local held = key and ns.Ledger and ns.Ledger:State().roles[key]
    local spec = held and (held.spec or held.auto) or self:TalentSpec()
    local prof = Self._professionText((readProfessions()))
    if not spec and prof == "" then return end
    ns.Comm:Send("PUG_INFO", { spec = spec, prof = prof ~= "" and prof or nil }, IsInRaid() and "RAID" or "PARTY")
end

local pending
function Self:Schedule(delay, onlyIfChanged, login)
    if pending then return end
    pending = true
    C_Timer.After(delay or Self.DEBOUNCE, function()
        pending = false
        Self:RecordCharacter()
        if login and ns.reloaded and ns.char and not Self.sentSig then
            Self.sentSig = ns.char.reportSent
            onlyIfChanged = true
        end
        Self:Send(nil, onlyIfChanged)
        Self:SuggestSpec()
    end)
end

local lastAnswered = {}
local function onRequest(_, sender)
    local t = GetTime()
    if lastAnswered[sender] and t - lastAnswered[sender] < Self.REQUEST_COOLDOWN then return end
    lastAnswered[sender] = t
    Self:Send(sender)
end

function Self:OnInit()
    ns.Comm:Register("REPORT_REQ", onRequest)
end

function Self:OnLogin()
    self:RecordCharacter()
    self:Schedule(math.random(Self.LOGIN_DELAY_MIN, Self.LOGIN_DELAY_MAX), nil, true)

    local wait = { SKILL_LINES_CHANGED = Self.SKILL_DEBOUNCE }
    for _, event in ipairs({ "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP", "SKILL_LINES_CHANGED",
        "CHARACTER_POINTS_CHANGED" }) do
        if not C_EventUtils or not C_EventUtils.IsEventValid or C_EventUtils.IsEventValid(event) then
            ns:On(event, function() Self:Schedule(wait[event] or Self.DEBOUNCE, true) end)
        end
    end
    ns:On("PLAYER_GUILD_UPDATE", function() Self:RecordCharacter() end)
    ns:On("GROUP_ROSTER_UPDATE", function() Self:SendGroupInfo() end)
end
