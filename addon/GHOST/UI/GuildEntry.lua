local ADDON, ns = ...
local UI = ns.UI
local Entry = ns:NewModule("GuildEntry")

local ICON = "Interface\\AddOns\\GHOST\\Media\\GHOST"

local opener = CreateFrame("Button", "GHOSTOpenButton", UIParent)
opener:Hide()
opener:SetScript("OnClick", function() UI:Toggle() end)

local gameOpener = CreateFrame("Button", "GHOSTGameGuildButton", UIParent)
gameOpener:Hide()
gameOpener:SetScript("OnClick", function() UI.OpenGameGuildWindow() end)

local owner = CreateFrame("Frame")
local pending, applied = false, nil

function GHOST_Toggle() UI:Toggle() end

local function guildKeys()
    local keys = { GetBindingKey("TOGGLEGUILDTAB") }
    if #keys == 0 then keys = { "J" } end
    return keys
end

function Entry:ApplyBindings()
    local own = GetBindingKey("GHOST_TOGGLE")
    local keys = (ns.char.gameGuildFirst or own) and {} or guildKeys()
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
        local shifted = "SHIFT-" .. key
        local current = GetBindingAction(shifted)
        if not key:find("-", 1, true) and (current == "" or current == nil or current == "TOGGLEGUILDTAB") then
            SetOverrideBindingClick(owner, false, shifted, "GHOSTGameGuildButton", "LeftButton")
        end
    end
end

local tab

local SIDE_TABS = { "ChatTab", "RosterTab", "GuildBenefitsTab", "GuildInfoTab" }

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

local function buildTab()
    local frame = CommunitiesFrame
    if tab or not frame then return end
    tab = CreateFrame("CheckButton", "GHOSTGuildTab", frame)
    tab:SetSize(32, 32)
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
        ns.TipOwner(self)
        GameTooltip:SetText("GHOST")
        GameTooltip:Show()
    end)
    tab:SetScript("OnLeave", GameTooltip_Hide)
    frame:HookScript("OnShow", refreshTab)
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

function Entry:OnLogin()
    self:ApplyBindings()
    ns:On("UPDATE_BINDINGS", function() Entry:ApplyBindings() end)
    ns:On("PLAYER_REGEN_ENABLED", function() if pending then Entry:ApplyBindings() end end)

    if CommunitiesFrame then
        buildTab()
    else
        ns:On("ADDON_LOADED", function(_, name)
            if name == "Blizzard_Communities" then buildTab() end
        end)
    end
end
