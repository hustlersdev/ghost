local ADDON, ns = ...

local Inspect = ns:NewModule("Inspect")

Inspect.TICK = 5
Inspect.GAP = 4
Inspect.WAIT = 6
Inspect.FRESH = 1800

local done = {}
local busy
local last = -math.huge

local function isSecret(value)
    return issecretvalue ~= nil and issecretvalue(value) and true or false
end

local function unitKey(unit)
    local name, realm = UnitName(unit)
    if type(name) ~= "string" or isSecret(name) or name == "" or name == UNKNOWNOBJECT then return nil end
    return ns:NameKey(name, realm ~= "" and realm or nil)
end

local function units()
    local out = {}
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    if IsInRaid and IsInRaid() then
        for i = 1, n do out[#out + 1] = "raid" .. i end
    elseif IsInGroup and IsInGroup() then
        for i = 1, n - 1 do out[#out + 1] = "party" .. i end
    end
    return out
end

function Inspect._wanted(key)
    local L = ns.Ledger
    local st = L:State()
    if L.InGuild(key) then
        local held = st.roles[key]
        return not (held and held.spec) and not Inspect._reportsOwn(key)
    end
    local p = st.pugs[key]
    return p ~= nil and p.spec == nil
end

Inspect.SELF_SPEC_VERSION = "0.16.0"

function Inspect._reportsOwn(key)
    local m = ns.Roster and ns.Roster:Get(ns:SameKey(key))
    local ver = m and m.ghostVersion
    if type(ver) ~= "string" then return false end
    return ns.Comm.CompareVersions(ver, Inspect.SELF_SPEC_VERSION) >= 0
end

function Inspect.Record(key, spec)
    local L = ns.Ledger
    local st = L:State()
    if L.InGuild(key) then
        local held = st.roles[key]
        if held and (held.spec or held.auto == spec) then return false end
        return L:Add("spec.set", { m = key, spec = spec, auto = true })
    end
    local p = st.pugs[key]
    if not p or p.spec or p.auto == spec then return false end
    return L:Add("pug", { op = "spec", m = key, spec = spec, auto = true })
end

local function canLook(unit)
    if not (UnitExists(unit) and UnitIsPlayer(unit)) or UnitIsUnit(unit, "player") then return false end
    if UnitIsConnected and not UnitIsConnected(unit) then return false end
    if CanInspect and not CanInspect(unit) then return false end
    return not CheckInteractDistance or CheckInteractDistance(unit, 1) and true or false
end

function Inspect:Next()
    if not (NotifyInspect and GetTalentTabInfo and IsInGuild and IsInGuild()) then return end
    local t = GetTime()
    if busy and t - busy.at < Inspect.WAIT then return end
    busy = nil
    if t - last < Inspect.GAP or (InCombatLockdown and InCombatLockdown()) then return end
    if InspectFrame and InspectFrame:IsShown() then return end
    for _, unit in ipairs(units()) do
        local key = unitKey(unit)
        if key and (not done[key] or t - done[key] > Inspect.FRESH) and Inspect._wanted(key) and canLook(unit) then
            busy = { unit = unit, key = key, guid = UnitGUID(unit), at = t }
            last, done[key] = t, t
            NotifyInspect(unit)
            return
        end
    end
end

local function onReady(_, guid)
    local b = busy
    if not b or guid ~= b.guid then return end
    busy = nil
    local same = UnitGUID(b.unit) == guid
    local class = same and select(2, UnitClass(b.unit)) or nil
    local spec, points = ns.Self._talentSpec(ns.Ledger.CLASS_SPECS[class or ""], function(i)
        return GetTalentTabInfo(i, true)
    end)
    if ClearInspectPlayer and not (InspectFrame and InspectFrame:IsShown()) then ClearInspectPlayer() end
    if spec and points >= ns.Self.SPEC_MIN_POINTS then Inspect.Record(b.key, spec) end
end

function Inspect:OnLogin()
    ns:On("INSPECT_READY", onReady)
    C_Timer.NewTicker(Inspect.TICK, function() Inspect:Next() end)
end
