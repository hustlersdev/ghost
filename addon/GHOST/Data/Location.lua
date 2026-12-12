-- Location shows guildmates who share where they are as dots on the world map, in their class colour with the
-- name on hover. Nothing is sent while nobody is looking: a player with the world map open asks the guild every
-- few seconds, and each guildmate who shares answers that player alone. Nobody answers from inside an instance or
-- during combat, and a player who turns sharing off simply stops answering. Sharing starts on, and turns off in
-- Privacy.
-- With OpenMap installed, its map shows guildmates itself (from its own sharing, over guild chat), so GHOST
-- leaves the map to it: no asking and no dots of its own. It still answers guildmates whose copy asks, so those
-- without OpenMap keep seeing the player.

local ADDON, ns = ...

local Loc = ns:NewModule("Location")

Loc.ASK_GAP = 5
-- The dots are redrawn every ASK_GAP seconds, and the guild is asked again on every third of those.
Loc.ASK_EVERY = 3
Loc.ANSWER_GAP = 4
Loc.STALE = 20
Loc.positions = {}

local answered = {}
local dots = {}

local function now() return GetTime and GetTime() or 0 end

function Loc.Sharing()
    ns.char = ns.char or {}
    return ns.char.shareLocation ~= false
end

function Loc.SetSharing(on)
    ns.char = ns.char or {}
    if on then ns.char.shareLocation = nil else ns.char.shareLocation = false end
end

-- OpenMapLoaded says whether the OpenMap addon is running, read each time so one loaded later counts too.
function Loc.OpenMapLoaded()
    local api = C_AddOns
    return (api and api.IsAddOnLoaded and api.IsAddOnLoaded("OpenMap")) and true or false
end

-- Mine gives the player's map and place on it in thousandths, or nil when there is nothing to share.
function Loc:Mine()
    if not (C_Map and C_Map.GetBestMapForUnit) then return nil end
    if IsInInstance and IsInInstance() then return nil end
    if InCombatLockdown and InCombatLockdown() then return nil end
    local map = C_Map.GetBestMapForUnit("player")
    local pos = map and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(map, "player")
    if not pos then return nil end
    local x, y = pos:GetXY()
    if not x or (x == 0 and y == 0) then return nil end
    return map, math.floor(x * 1000 + 0.5), math.floor(y * 1000 + 0.5)
end

-- An ask names the map being looked at, and only guildmates on that map answer.
local function onAsk(d, sender)
    if sender == ns:PlayerKey() or not Loc.Sharing() then return end
    local t = now()
    if answered[sender] and t - answered[sender] < Loc.ANSWER_GAP then return end
    local map, x, y = Loc:Mine()
    if not map or (type(d.m) == "number" and d.m ~= map) then return end
    answered[sender] = t
    ns.Comm:Send("POS", { m = map, x = x, y = y }, "WHISPER", sender, "BULK")
end

local function onPos(d, sender)
    if type(d.m) ~= "number" or type(d.x) ~= "number" or type(d.y) ~= "number" then return end
    if d.x < 0 or d.x > 1000 or d.y < 0 or d.y > 1000 then return end
    Loc.positions[sender] = { m = d.m, x = d.x / 1000, y = d.y / 1000, at = now() }
    Loc:Draw()
end

------------------------------------------------------------------------------------------------------------
-- The world map
------------------------------------------------------------------------------------------------------------

local function canvas()
    local wm = WorldMapFrame
    return wm and wm.ScrollContainer and wm.ScrollContainer.Child or nil
end

local function dot(i, parent)
    local d = dots[i]
    if not d then
        d = CreateFrame("Frame", nil, parent)
        d:SetSize(14, 14)
        d:SetFrameStrata("HIGH")
        d.tex = d:CreateTexture(nil, "OVERLAY")
        d.tex:SetAllPoints()
        d.tex:SetTexture("Interface\\Minimap\\PartyRaidBlips")
        d.tex:SetTexCoord(0.875, 1, 0, 0.25)
        d:EnableMouse(true)
        d:SetScript("OnEnter", function(self)
            ns.TipOwner(self)
            GameTooltip:SetText(self.name or "", 1, 1, 1)
            GameTooltip:Show()
        end)
        d:SetScript("OnLeave", GameTooltip_Hide)
        dots[i] = d
    end
    return d
end

function Loc:Draw()
    local c = not Loc.OpenMapLoaded() and canvas()
    local shown = c and WorldMapFrame and WorldMapFrame:IsShown() and c
    local map = shown and WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
    local n = 0
    local t = now()
    if map then
        local w, h = c:GetWidth(), c:GetHeight()
        local scale = 1 / (c:GetEffectiveScale() / (UIParent:GetEffectiveScale() or 1))
        for key, p in pairs(self.positions) do
            if t - p.at > Loc.STALE then
                self.positions[key] = nil
            elseif p.m == map then
                n = n + 1
                local d = dot(n, c)
                d:SetSize(14 * scale, 14 * scale)
                d:ClearAllPoints()
                d:SetPoint("CENTER", c, "TOPLEFT", p.x * w, -p.y * h)
                local r, g, b = ns.UI.ClassColor(key)
                d.tex:SetVertexColor(r, g, b)
                d.name = ns.UI.MemberName(key)
                d:Show()
            end
        end
    end
    for i = n + 1, #dots do dots[i]:Hide() end
end

-- While the map is open the player asks every few seconds, and the dots are redrawn as the map changes.
local ticker
local turns, askedMap = 0, nil
local function startAsking()
    if ticker or not (IsInGuild and IsInGuild()) or Loc.OpenMapLoaded() then return end
    local function ask()
        if not (WorldMapFrame and WorldMapFrame:IsShown()) then
            if ticker then ticker:Cancel() end
            ticker = nil
            Loc:Draw()
            return
        end
        local map = WorldMapFrame.GetMapID and WorldMapFrame:GetMapID()
        -- A different map is asked about at once.
        if turns % Loc.ASK_EVERY == 0 or map ~= askedMap then
            turns, askedMap = 0, map
            ns.Comm:Send("POS_ASK", { m = map }, "GUILD", nil, "BULK")
        end
        turns = turns + 1
        Loc:Draw()
    end
    turns = 0
    ask()
    ticker = C_Timer.NewTicker(Loc.ASK_GAP, ask)
end

function Loc:OnInit()
    ns.Comm:Register("POS_ASK", onAsk)
    ns.Comm:Register("POS", onPos)
end

function Loc:OnLogin()
    if not WorldMapFrame then return end
    WorldMapFrame:HookScript("OnShow", startAsking)
    if hooksecurefunc and WorldMapFrame.OnMapChanged then
        hooksecurefunc(WorldMapFrame, "OnMapChanged", function() Loc:Draw() end)
    end
end
