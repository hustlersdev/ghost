-- Layers works out which copy of a zone, or layer, each online member is on, and moves the player to another
-- one. A creature's GUID carries the zone part that differs between layers, so the player's layer is read from any
-- creature the player targets, mouses over or sees a nameplate for, and each copy tells the guild its own.
--
-- A swap asks a guildmate on the other layer who hosts swaps to invite the player. The player's copy accepts the
-- invite, waits until a creature shows the new layer, and leaves the group again. Reading layers this way, and
-- whether Forever limits how often a player can change layer, still need checking in game.

local ADDON, ns = ...

local Layers = ns:NewModule("Layers")

Layers.SHARE_GAP = 60
Layers.SWAP_TIMEOUT = 90
Layers.HOST_LIMIT = 6
Layers.HOST_WINDOW = 600
-- A guildmate's layer is forgotten after this long without word from them: nobody says when they change zone, enter
-- an instance or log off, and a swap asked of a host who has moved on only fails.
Layers.STALE = 900
Layers.ASK_DELAY = 20
Layers.members = {}
Layers.swaps = {}

local function isSecret(value)
    return issecretvalue and issecretvalue(value) or false
end

local function now() return GetTime and GetTime() or 0 end

-- LayerOf reads the zone part of a creature's GUID, "Creature-0-server-instance-zone-npc-spawn", and its NPC id.
function Layers._layerOf(guid)
    if type(guid) ~= "string" or isSecret(guid) then return nil end
    local kind, _, _, _, zone, npc = strsplit("-", guid)
    if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
    return tonumber(zone), tonumber(npc)
end

-- A single creature can carry another zone part than the layer the player stands on: one that wandered in from
-- the next zone, or one spawned on the other side of a layer change. In game two creatures a moment apart in
-- Orgrimmar read as two layers (Parker, 2026-12-10). So the first reading in a zone is taken, and a change to
-- another layer only once CONFIRM different creatures agree on it within CONFIRM_WINDOW seconds.
Layers.CONFIRM = 2
Layers.CONFIRM_WINDOW = 120
Layers.readings = {}

function Layers._read(layer, npc, t)
    if not layer then return false end
    if not Layers.mine then return true end
    if layer == Layers.mine then
        -- Every creature seen on the player's own layer lands here, so the table is only replaced when it holds
        -- something.
        if next(Layers.readings) then Layers.readings = {} end
        return false
    end
    local r = Layers.readings[layer]
    if not r or t - r.at > Layers.CONFIRM_WINDOW then
        r = { at = t, npcs = {}, n = 0 }
        Layers.readings[layer] = r
    end
    local id = npc or 0
    if not r.npcs[id] then
        r.npcs[id] = true
        r.n = r.n + 1
    end
    if r.n >= Layers.CONFIRM then
        Layers.readings = {}
        return true
    end
    return false
end

local function zoneName()
    return GetRealZoneText and GetRealZoneText() or nil
end

-- Hosting swaps and accepting a host's invite are off until the player turns them on, which setup asks once.
-- Copies saved before that question came in had both on without asking, so they are turned off once (optIn).
local function settings()
    ns.char = ns.char or {}
    local s = ns.char.layers
    if not s then
        s = { host = false, accept = false, leave = true, combat = true, optIn = true }
        ns.char.layers = s
    elseif not s.optIn then
        s.host, s.accept, s.optIn = false, false, true
    end
    return s
end
Layers.Settings = settings

-- Hosting pauses by itself while the player is in a party or raid, and comes back once they leave.
function Layers.Grouped()
    return (IsInGroup and IsInGroup()) and true or false
end

function Layers.Hosting()
    return settings().host == true and not Layers.Grouped()
end

local function share()
    if not (IsInGuild and IsInGuild()) or not Layers.mine then return end
    if IsInInstance and IsInInstance() then return end
    local t = now()
    local hosting = Layers.Hosting()
    if Layers.sharedAt and t - Layers.sharedAt < Layers.SHARE_GAP and Layers.sharedLayer == Layers.mine
        and Layers.sharedHost == hosting then return end
    Layers.sharedAt, Layers.sharedLayer, Layers.sharedHost = t, Layers.mine, hosting
    -- Hosting goes with the layer, so the list knows whom to ask for a swap.
    ns.Comm:Send("LAYER", { l = Layers.mine, z = zoneName(), h = hosting or nil }, "GUILD", nil, "NORMAL")
end

-- Reshare tells the guild at once when the player turns hosting on or off.
function Layers:Reshare()
    Layers.sharedAt = nil
    share()
end

local function saw(unit)
    if not UnitGUID or (IsInInstance and IsInInstance()) then return end
    -- Pets, totems and guardians follow their owner between layers, so only the world's own creatures count.
    if UnitPlayerControlled and UnitPlayerControlled(unit) then return end
    local layer, npc = Layers._layerOf(UnitGUID(unit))
    if not Layers._read(layer, npc, now()) then return end
    local was = Layers.mine
    Layers.mine = layer
    Layers.members[ns:PlayerKey()] = { l = layer, z = zoneName(), at = now() }
    share()
    ns:Fire("LAYERS_CHANGED")
    -- A swap in progress ends once the player is seen on a different layer.
    local s = Layers.swap
    if s and was and layer ~= was and s.step ~= "done" then Layers:_swapStep("moved") end
end

------------------------------------------------------------------------------------------------------------
-- Swapping
------------------------------------------------------------------------------------------------------------

local STEP_TEXT = { asking = "Asking host", invited = "Invited", joined = "In the group, waiting to move",
    moved = "Moved", done = "Done", failed = "No swap" }
Layers.STEP_TEXT = STEP_TEXT

-- Hosts lists the guildmates on a layer who can host a swap, those who reported hosting.
-- Prune forgets the layers of guildmates not heard from within STALE seconds.
function Layers:Prune()
    local t, me = now(), ns:PlayerKey()
    for key, m in pairs(self.members) do
        if key ~= me and t - (m.at or 0) > Layers.STALE then self.members[key] = nil end
    end
end

function Layers:Hosts(layer)
    self:Prune()
    local out = {}
    for key, m in pairs(self.members) do
        if m.l == layer and m.host and key ~= ns:PlayerKey() then
            -- A host the roster shows offline cannot invite anyone.
            local member = ns.Roster and ns.Roster.Get and ns.Roster:Get(key)
            if not member or member.online ~= false then out[#out + 1] = key end
        end
    end
    table.sort(out)
    return out
end

function Layers:Swap(layer)
    if self.swap and self.swap.step ~= "done" and self.swap.step ~= "failed" then return false end
    if IsInGroup and IsInGroup() then
        ns:Print("Leave the group first")
        return false
    end
    local hosts = self:Hosts(layer)
    if #hosts == 0 then return false end
    local host = hosts[math.random(#hosts)]
    self.swap = { layer = layer, host = host, from = self.mine, step = "asking", at = now() }
    ns.Comm:Send("SWAP_REQ", { l = layer }, "WHISPER", host, "ALERT")
    ns:Fire("LAYERS_CHANGED")
    C_Timer.After(Layers.SWAP_TIMEOUT, function()
        local s = Layers.swap
        if s and s.host == host and s.step ~= "done" and s.step ~= "failed" then Layers:_swapStep("failed") end
    end)
    return true
end

function Layers:_swapStep(step)
    local s = self.swap
    if not s then return end
    s.step = step
    if step == "moved" then
        if settings().leave and IsInGroup and IsInGroup() then
            if C_PartyInfo and C_PartyInfo.LeaveParty then
                C_PartyInfo.LeaveParty()
            elseif LeaveParty then
                LeaveParty()
            end
        end
        s.step = "done"
    end
    if s.step == "done" or s.step == "failed" then
        table.insert(self.swaps, 1, { from = s.from, to = s.layer, host = s.host, ok = s.step == "done", at = now() })
        while #self.swaps > 5 do table.remove(self.swaps) end
    end
    ns:Fire("LAYERS_CHANGED")
end

-- A host invites a guildmate who asked, at most six in ten minutes, and not in combat when the player said so.
local hosted = {}
function Layers:HostedCount()
    local t = now()
    local n = 0
    for _, at in ipairs(hosted) do
        if t - at <= Layers.HOST_WINDOW then n = n + 1 end
    end
    return n
end
local function onSwapRequest(d, sender, ch)
    local cfg = settings()
    -- A swap is a favour between guildmates, asked in a whisper. The message type may travel outside the guild, so
    -- the asker is checked here.
    if ch ~= "WHISPER" or not ns.Comm:IsGuildMember(sender) then return end
    if not Layers.Hosting() or d.l ~= Layers.mine then return end
    if cfg.combat and InCombatLockdown and InCombatLockdown() then return end
    local t = now()
    while hosted[1] and t - hosted[1] > Layers.HOST_WINDOW do table.remove(hosted, 1) end
    if #hosted >= Layers.HOST_LIMIT then return end
    hosted[#hosted + 1] = t
    local target = sender:gsub("%-.*$", "")
    if C_PartyInfo and C_PartyInfo.InviteUnit then
        C_PartyInfo.InviteUnit(target)
    elseif InviteUnit then
        InviteUnit(target)
    end
end

local function onInvite(_, inviter)
    local s = Layers.swap
    if not s or s.step ~= "asking" or not settings().accept or type(inviter) ~= "string" or isSecret(inviter) then
        return
    end
    if ns:NameKey(inviter) ~= s.host then return end
    Layers:_swapStep("invited")
    if AcceptGroup then AcceptGroup() end
    if StaticPopup_Hide then StaticPopup_Hide("PARTY_INVITE") end
end

local function onGroupJoined()
    local s = Layers.swap
    if s and s.step == "invited" then Layers:_swapStep("joined") end
end

------------------------------------------------------------------------------------------------------------
-- Start-up
------------------------------------------------------------------------------------------------------------

local function onLayer(d, sender)
    if type(d.l) ~= "number" then return end
    Layers.members[sender] = { l = d.l, z = type(d.z) == "string" and d.z:sub(1, 40) or nil, at = now(),
        host = d.h and true or nil }
    Layers:Prune()
    ns:Fire("LAYERS_CHANGED")
end

-- A copy that logs in knows nobody's layer, and nobody says theirs again until it changes. So it asks once, and
-- each copy that knows its own layer answers the guild a few seconds later, once for everyone who asked meanwhile.
local answerPending = false
local function onLayerAsk(_, sender)
    if sender == ns:PlayerKey() or answerPending or not Layers.mine or not C_Timer then return end
    answerPending = true
    C_Timer.After(2 + math.random() * 8, function()
        answerPending = false
        Layers:Reshare()
    end)
end

function Layers:OnLogin()
    if not C_Timer then return end
    C_Timer.After(Layers.ASK_DELAY, function()
        if IsInGuild and IsInGuild() then ns.Comm:Send("LAYER_ASK", {}, "GUILD", nil, "BULK") end
    end)
end

function Layers:OnInit()
    ns.Comm:Register("LAYER_ASK", onLayerAsk)
    ns.Comm:Register("LAYER", function(d, sender) onLayer(d, sender) end)
    ns.Comm:Register("SWAP_REQ", onSwapRequest)
    ns:On("PLAYER_TARGET_CHANGED", function() saw("target") end)
    ns:On("UPDATE_MOUSEOVER_UNIT", function() saw("mouseover") end)
    ns:On("NAME_PLATE_UNIT_ADDED", function(_, unit) saw(unit) end)
    ns:On("PARTY_INVITE_REQUEST", onInvite)
    ns:On("GROUP_JOINED", onGroupJoined)
    -- Joining or leaving a group pauses or resumes hosting, and the guild hears it.
    ns:On("GROUP_ROSTER_UPDATE", function()
        if Layers.sharedHost ~= Layers.Hosting() then
            share()
            ns:Fire("LAYERS_CHANGED")
        end
    end)
    -- A new zone has its own layer, unknown until a creature there is seen.
    ns:On("ZONE_CHANGED_NEW_AREA", function()
        Layers.mine = nil
        Layers.readings = {}
        Layers.members[ns:PlayerKey()] = nil
        ns:Fire("LAYERS_CHANGED")
    end)
end

