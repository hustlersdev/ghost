-- Players reach GHOST the way they reach the game's guild window: the guild key opens GHOST instead, and the
-- game's Guild & Communities window gets a GHOST tab on its right edge. The key works through an override binding,
-- which the game allows outside combat, so the game's own guild function is never replaced.

local ADDON, ns = ...
local UI = ns.UI
local Entry = ns:NewModule("GuildEntry")

local ICON = "Interface\\AddOns\\GHOST\\Media\\GHOST"

------------------------------------------------------------------------------------------------------------
-- The guild key
------------------------------------------------------------------------------------------------------------

-- An override binding needs a named button to click, so this one exists only to open the window.
local opener = CreateFrame("Button", "GHOSTOpenButton", UIParent)
opener:Hide()
opener:SetScript("OnClick", function() UI:Toggle() end)

-- Shift and the guild key opens the game's own guild window, since the plain key now belongs to GHOST.
local gameOpener = CreateFrame("Button", "GHOSTGameGuildButton", UIParent)
gameOpener:Hide()
gameOpener:SetScript("OnClick", function() UI.OpenGameGuildWindow() end)

local owner = CreateFrame("Frame")
local pending, applied = false, nil

-- The keys come from whatever the player has bound to the game's guild window, so a player who moved it off J
-- keeps their own key, and J is used only when nothing is bound.
local function guildKeys()
    local keys = { GetBindingKey("TOGGLEGUILDTAB") }
    if #keys == 0 then keys = { "J" } end
    return keys
end

-- Setting an override binding can itself fire UPDATE_BINDINGS, so the bindings are only redone when the keys
-- they should cover have actually changed, which keeps the two from calling each other forever.
function Entry:ApplyBindings()
    local keys = ns.char.gameGuildFirst and {} or guildKeys()
    local wanted = table.concat(keys, " ")
    if wanted == applied then return end
    if InCombatLockdown() then
        pending = true
        return
    end
    pending, applied = false, wanted
    ClearOverrideBindings(owner)
    for _, key in ipairs(keys) do
        SetOverrideBindingClick(owner, false, key, "GHOSTOpenButton", "LeftButton")
        -- A key that already carries a modifier gets no shifted twin, and neither does one whose shifted form the
        -- player has bound to something else, so no binding of theirs is ever taken away.
        local shifted = "SHIFT-" .. key
        local current = GetBindingAction(shifted)
        if not key:find("-", 1, true) and (current == "" or current == nil or current == "TOGGLEGUILDTAB") then
            SetOverrideBindingClick(owner, false, shifted, "GHOSTGameGuildButton", "LeftButton")
        end
    end
end

------------------------------------------------------------------------------------------------------------
-- The tab on the game's guild window
------------------------------------------------------------------------------------------------------------

local tab

-- The game's side tabs are named in a list on the frame, and GHOST's tab sits under the lowest one that is
-- showing, so it never lands on a game tab or another addon's.
local SIDE_TABS = { "ChatTab", "RosterTab", "GuildBenefitsTab", "GuildInfoTab" }

-- Forever names some of its side tabs differently from retail, so besides the known names any shown child that
-- hangs off the window's right edge at tab size counts as a side tab too.
local function isSideTab(frame, t)
    if not (t and t ~= tab and t:IsShown() and t:GetBottom() and t:GetLeft()) then return false end
    local right = frame:GetRight()
    local w, h = t:GetSize()
    return right and t:GetLeft() >= right - 12 and w <= 48 and h <= 48 and w >= 20
end

local function lowestTab(frame)
    local lowest
    local function consider(t)
        if isSideTab(frame, t) and (not lowest or t:GetBottom() < lowest:GetBottom()) then lowest = t end
    end
    for _, name in ipairs(SIDE_TABS) do consider(frame[name]) end
    for _, child in ipairs({ frame:GetChildren() }) do consider(child) end
    return lowest
end

local function guildSelected(frame)
    if not (frame.GetSelectedClubId and C_Club and C_Club.GetGuildClubId) then return IsInGuild() end
    local selected, guild = frame:GetSelectedClubId(), C_Club.GetGuildClubId()
    -- Without a club id for the guild there is nothing to compare, so the tab follows guild membership instead.
    if guild == nil then return IsInGuild() end
    return selected == guild
end

local function refreshTab()
    local frame = CommunitiesFrame
    if not (frame and tab) then return end
    if not guildSelected(frame) then
        tab:Hide()
        return
    end
    local above = lowestTab(frame)
    tab:ClearAllPoints()
    if above then
        tab:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -17)
    else
        tab:SetPoint("TOPLEFT", frame, "TOPRIGHT", 0, -60)
    end
    tab:Show()
end

-- The tab copies the look of the spellbook's side tabs, which is the frame the game's own guild tabs are drawn
-- from, so it needs no art beyond the GHOST icon.
local function buildTab()
    local frame = CommunitiesFrame
    if tab or not frame then return end
    tab = CreateFrame("CheckButton", "GHOSTGuildTab", frame)
    tab:SetSize(32, 32)
    -- The guild window's border sits far above the frame itself, so the tab takes a level above it as well.
    local level = frame:GetFrameLevel()
    for _, child in ipairs({ frame.NineSlice, frame.ChatTab, frame.RosterTab }) do
        if type(child) == "table" and child.GetFrameLevel then level = math.max(level, child:GetFrameLevel()) end
    end
    tab:SetFrameLevel(level + 1)
    local back = tab:CreateTexture(nil, "BACKGROUND")
    back:SetTexture("Interface\\SpellBook\\SpellBook-SkillLineTab")
    back:SetSize(64, 64)
    back:SetPoint("TOPLEFT", -3, 11)
    local icon = tab:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    icon:SetTexture(ICON)
    tab:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    tab:SetScript("OnClick", function(self)
        self:SetChecked(false)
        UI:Toggle()
    end)
    tab:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("GHOST")
        GameTooltip:Show()
    end)
    tab:SetScript("OnLeave", GameTooltip_Hide)
    frame:HookScript("OnShow", refreshTab)
    -- The game shows some side tabs only after its own update has run, so GHOST's tab moves whenever one of
    -- them appears or goes, and once more on the next frame after the window opens.
    for _, name in ipairs(SIDE_TABS) do
        local side = frame[name]
        if side then
            side:HookScript("OnShow", refreshTab)
            side:HookScript("OnHide", refreshTab)
        end
    end
    frame:HookScript("OnShow", function() C_Timer.After(0, refreshTab) end)
    if frame.OnClubSelected then hooksecurefunc(frame, "OnClubSelected", refreshTab) end
    if frame.SetDisplayMode then hooksecurefunc(frame, "SetDisplayMode", refreshTab) end
    refreshTab()
end

------------------------------------------------------------------------------------------------------------
-- Start-up
------------------------------------------------------------------------------------------------------------

function Entry:OnLogin()
    self:ApplyBindings()
    ns:On("UPDATE_BINDINGS", function() Entry:ApplyBindings() end)
    ns:On("PLAYER_REGEN_ENABLED", function() if pending then Entry:ApplyBindings() end end)

    -- The guild window loads on demand, so the tab is added when its addon loads, or at once if it already has.
    if CommunitiesFrame then
        buildTab()
    else
        ns:On("ADDON_LOADED", function(_, name)
            if name == "Blizzard_Communities" then buildTab() end
        end)
    end
end
