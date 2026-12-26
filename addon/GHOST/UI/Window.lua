local ADDON, ns = ...
local SetPortraitToTexture = ns.SetPortraitToTexture

local UI = ns:NewModule("UI")

local ICON = "Interface\\AddOns\\GHOST\\Media\\GHOST"
local MIN_W, MIN_H = 1000, 560
local DEFAULT_W, DEFAULT_H = 1080, 700

local pages, order = {}, {}
local frame, current
local fitTabs
local tabCount = 0
local folders = {}
local browsing
local raised

local function folderOf(def)
    return def.folder or (UI.FOLDER_OF and UI.FOLDER_OF[def.key])
end

local function hasTemplate(name)
    if not (C_XMLUtil and C_XMLUtil.GetTemplateInfo) then return true end
    local ok, info = pcall(C_XMLUtil.GetTemplateInfo, name)
    return ok and info ~= nil
end
UI.HasTemplate = hasTemplate

local function playSound(name)
    if SOUNDKIT and SOUNDKIT[name] then PlaySound(SOUNDKIT[name]) end
end

function UI:RegisterPage(def)
    assert(type(def) == "table" and def.key and not pages[def.key], "page key missing or already taken")
    pages[def.key] = def
    order[#order + 1] = def
    table.sort(order, function(a, b) return (a.order or 0) < (b.order or 0) end)
    if frame then self:LayoutTabs() end
end

function UI:GetPages()
    return order
end

function UI:IsPageVisible(def)
    if not IsInGuild() then return def.outsideGuild and true or false end
    if def.hidden and def.hidden() then return false end
    if def.officer then
        local L, me = ns.Ledger, ns.PlayerKey and ns:PlayerKey()
        if L and L.IsOfficerKey and me then return L:IsOfficerKey(me) and true or false end
        local roster = ns.Roster
        return roster ~= nil and roster.IsOfficer ~= nil and roster:IsOfficer() and true or false
    end
    if ns.Ledger and ns.Ledger.MaySeePage and not ns.Ledger:MaySeePage(def.key) then return false end
    return true
end

local function firstVisible()
    for _, def in ipairs(order) do
        if UI:IsPageVisible(def) then return def end
    end
end

UI.PAGE_INSET = 2

local function buildPage(def)
    local page = CreateFrame("Frame", nil, frame.body)
    page:SetPoint("TOPLEFT", UI.PAGE_INSET, -UI.PAGE_INSET)
    page:SetPoint("BOTTOMRIGHT", -UI.PAGE_INSET, UI.PAGE_INSET)
    page:SetClipsChildren(true)
    page.key = def.key
    page.toolbar = CreateFrame("Frame", nil, frame.toolbar)
    page.toolbar:SetAllPoints()
    def.page = page
    local ok, err = pcall(def.build, page, page.toolbar)
    if not ok then geterrorhandler()(err) end
end

function UI:ShowPage(key)
    if not frame then self:Build() end
    local def = pages[key]
    if not def or not self:IsPageVisible(def) then def = firstVisible() end
    if not def then return end
    if not def.page then buildPage(def) end
    for _, other in ipairs(order) do
        if other ~= def and other.page then
            other.page:Hide()
            other.page.toolbar:Hide()
        end
    end
    def.page:Show()
    def.page.toolbar:Show()
    current = def.key
    browsing = nil
    local folder = folderOf(def)
    if raised and raised ~= folder then raised = nil end
    if raised then UI:SettleTabs() end
    if folder and not self:FolderOpen(folder) then
        ns.char = ns.char or {}
        ns.char.folder = folder
    end
    self:LayoutTabs()
    if not frame:IsShown() then frame:Show() end
    UI:ApplyFonts(def.page)
    UI:ApplyFonts(def.page.toolbar)
    UI:QueueFonts()
end

function UI:GetCurrentPage()
    return current
end

function UI:Toggle(key)
    if key and not pages[key] then
        ns:Print("Unknown page", key)
        return
    end
    if frame and frame:IsShown() and (not key or key == current) then
        frame:Hide()
        return
    end
    local last = current and pages[current] and self:IsPageVisible(pages[current]) and current
    self:ShowPage(key or last or (ns.char and ns.char.startPage) or "overview")
end

UI.TAB_FADE = 0.17
UI.TAB_WAVE = 0.07
UI.TAB_SLIDE = 0.18
UI.TAB_STEP = 0.09
local fades = {}
local grows = {}
local reveals = {}
local leaving = {}
local tabsReady = false

local function applyReveal(tab, r)
    local k = r.f * r.f * (3 - 2 * r.f)
    tab:SetWidth(math.max(1, r.full * k))
    tab:SetAlpha(k)
end
local fader
local wave = 0
local settling

local function queueSettle(tab, item)
    if not settling then return end
    local entry = settling[tab]
    if not entry then
        entry = {}
        settling[tab] = entry
        settling[#settling + 1] = tab
    end
    entry[#entry + 1] = item
end

local function tabArt(tab)
    local out = {}
    local glow = tab.GetHighlightTexture and tab:GetHighlightTexture()
    for _, r in ipairs({ tab:GetRegions() }) do
        local layer = r.GetDrawLayer and r:GetDrawLayer()
        if r ~= glow and layer ~= "HIGHLIGHT" and r.GetObjectType and r:GetObjectType() == "Texture" then
            out[#out + 1] = r
        end
    end
    return out
end

local function stepFades(_, dt)
    local busy = false
    for tab, fade in pairs(fades) do
        fade.t = math.min(1, fade.t + (dt or 0) / UI.TAB_FADE)
        local p = math.max(0, fade.t)
        local k = p * p * (3 - 2 * p)
        for r in pairs(fade.into) do r:SetAlpha(k) end
        for r in pairs(fade.out) do r:SetAlpha(1 - k) end
        if fade.t >= 1 then
            for r in pairs(fade.out) do
                r:Hide()
                r:SetAlpha(1)
            end
            fades[tab] = nil
        else
            busy = true
        end
    end
    for tab, grow in pairs(grows) do
        grow.t = math.min(1, grow.t + (dt or 0) / UI.TAB_FADE)
        local p = math.max(0, grow.t)
        local k = p * p * (3 - 2 * p)
        grow.apply(grow.from + (grow.to - grow.from) * k)
        if grow.t >= 1 then grows[tab] = nil else busy = true end
    end
    local relayout = false
    for tab, r in pairs(reveals) do
        if r.wait > 0 then
            r.wait = r.wait - (dt or 0)
            busy = true
        else
            local step = (dt or 0) / UI.TAB_SLIDE
            r.f = r.target > r.f and math.min(r.target, r.f + step) or math.max(r.target, r.f - step)
            applyReveal(tab, r)
            if r.f == r.target then
                reveals[tab] = nil
                tab:SetAlpha(1)
                if r.target == 1 then
                    if PanelTemplates_TabResize then PanelTemplates_TabResize(tab, 0) end
                    fitTabs()
                else
                    if r.def then leaving[r.def] = nil end
                    tab:Hide()
                    relayout = true
                end
            else
                busy = true
            end
        end
    end
    if not busy and fader then fader:SetScript("OnUpdate", nil) end
    if relayout then UI:LayoutTabs() end
end

local function startReveal(tab, target, delay, def)
    local r = reveals[tab]
    if not r then
        if PanelTemplates_TabResize then PanelTemplates_TabResize(tab, 0) end
        r = { f = target == 1 and 0 or 1, full = tab:GetWidth() or 0 }
        reveals[tab] = r
    end
    r.target, r.wait, r.def = target, delay, def
    applyReveal(tab, r)
    fader = fader or CreateFrame("Frame")
    fader:SetScript("OnUpdate", stepFades)
end

local function crossfade(tab, before, hold)
    local fade = { t = -(wave * UI.TAB_WAVE + (hold or 0)) / UI.TAB_FADE, into = {}, out = {} }
    for _, r in ipairs(tabArt(tab)) do
        local now = r:IsShown() and true or false
        if now and not before[r] then
            fade.into[r] = true
            r:SetAlpha(0)
        elseif before[r] and not now then
            fade.out[r] = true
            r:Show()
            r:SetAlpha(1)
        end
    end
    if not next(fade.into) and not next(fade.out) then return end
    fades[tab] = fade
    if tab.raisedState == false then queueSettle(tab, fade) end
    wave = wave + 1
    fader = fader or CreateFrame("Frame")
    fader:SetScript("OnUpdate", stepFades)
end

local function tabPart(tab, key)
    local r = tab[key]
    return type(r) == "table" and r or nil
end

local function placeText(tab)
    local text, base, tall = tabPart(tab, "Text"), tab.baseHeight, tab.tallHeight
    if not text or not base or not tall or tall <= base then return end
    local h = tab.growNow or (tab.raisedState and tall or base)
    text:SetPoint("CENTER", tab, "CENTER", 0, 2 - 5 * (h - base) / (tall - base))
end

local function growTab(tab, on)
    local left, active = tabPart(tab, "Left"), tabPart(tab, "LeftActive")
    if not left or not active or not left.GetHeight then return end
    tab.baseHeight = tab.baseHeight or left:GetHeight()
    local base, tall = tab.baseHeight, active:GetHeight()
    if not base or not tall or tall <= base then return end
    tab.tallHeight = tall
    local target = on and tall or base
    if (tab.growTarget or base) == target then return end
    tab.growTarget = target
    local function apply(h)
        for _, key in ipairs({ "Left", "Middle", "Right", "LeftHighlight", "MiddleHighlight", "RightHighlight" }) do
            local r = tabPart(tab, key)
            if r then r:SetHeight(h) end
        end
        tab.growNow = h
        placeText(tab)
    end
    local now = grows[tab] and grows[tab].now or tab.growNow or (on and base or tall)
    tab.growNow = now
    local grow = { t = -wave * UI.TAB_WAVE / UI.TAB_FADE, from = now, to = target }
    grow.apply = function(h)
        grow.now = h
        apply(h)
    end
    grows[tab] = grow
    if not on then queueSettle(tab, grow) end
    wave = wave + 1
    fader = fader or CreateFrame("Frame")
    fader:SetScript("OnUpdate", stepFades)
end
UI._growTab = growTab

local function selectTab(tab, selected, hold)
    local was = tab.raisedState
    local state = selected and true or false
    local before = {}
    if was ~= nil and was ~= state then
        if fades[tab] then
            for r in pairs(fades[tab].out) do r:Hide() end
            for _, r in ipairs(tabArt(tab)) do r:SetAlpha(1) end
            fades[tab] = nil
        end
        for _, r in ipairs(tabArt(tab)) do before[r] = r:IsShown() and true or false end
    end
    if selected and PanelTemplates_SelectTab then
        PanelTemplates_SelectTab(tab)
    elseif not selected and PanelTemplates_DeselectTab then
        PanelTemplates_DeselectTab(tab)
    end
    tab.raisedState = state
    placeText(tab)
    for _, key in ipairs({ "LeftHighlight", "MiddleHighlight", "RightHighlight" }) do
        local hl = tab[key]
        if type(hl) == "table" and hl.SetAlpha then hl:SetAlpha(state and 0 or 0.4) end
    end
    if was ~= nil and was ~= state then
        crossfade(tab, before, hold)
    elseif fades[tab] then
        for r in pairs(fades[tab].out) do r:Show() end
    end
    UI.Adopt(tab)
    if reveals[tab] then
        applyReveal(tab, reveals[tab])
    elseif PanelTemplates_TabResize then
        PanelTemplates_TabResize(tab, 0)
    end
end
UI._stepTabFades = stepFades

local ALERT_GLOW = "Interface\\PaperDollInfoFrame\\UI-Character-Tab-Highlight"

local function pulse(self, elapsed)
    self.clock = (self.clock or 0) + elapsed
    self.glow:SetAlpha(0.45 + 0.45 * math.sin(self.clock * 4))
end

local function applyAlert(def)
    local tab = def.tab
    if not tab then return end
    local on = def.alert and def.key ~= current
    if on and not tab.alert then
        local f = CreateFrame("Frame", nil, tab)
        f:SetAllPoints()
        f.glow = f:CreateTexture(nil, "OVERLAY")
        f.glow:SetTexture(ALERT_GLOW)
        f.glow:SetBlendMode("ADD")
        f.glow:SetVertexColor(1, 0.55, 0.1)
        f.glow:SetPoint("TOPLEFT", 4, -4)
        f.glow:SetPoint("BOTTOMRIGHT", -4, 0)
        tab.alert = f
    end
    if not tab.alert then return end
    tab.alert:SetShown(on)
    tab.alert:SetScript("OnUpdate", on and pulse or nil)
end

function UI:FolderAlerts()
    for _, folder in ipairs(UI.FOLDERS) do
        local f = folders[folder.key]
        if f then
            local alert = false
            for _, def in ipairs(order) do
                if folderOf(def) == folder.key and def.alert and def.key ~= current and self:IsPageVisible(def) then
                    alert = true
                end
            end
            applyAlert({ tab = f.tab, alert = alert and not self:FolderOpen(folder.key) or nil })
        end
    end
end

function UI:SetTabAlert(key, on)
    local def = pages[key]
    if not def then return end
    def.alert = on and true or nil
    applyAlert(def)
    self:FolderAlerts()
end

function UI:SetTabLive(key, on)
    local def = pages[key]
    if not def or (def.live and true or false) == (on and true or false) then return end
    def.live = on and true or nil
    self:LayoutTabs()
end

function UI:TabLive(key)
    return pages[key] ~= nil and pages[key].live == true
end

function UI:TabAlert(key)
    local def = pages[key]
    return def ~= nil and def.tab ~= nil and def.tab.alert ~= nil and def.tab.alert:IsShown()
end

local function createTab(def)
    tabCount = tabCount + 1
    local tab = UI.Adopt(CreateFrame("Button", "GHOSTMainFrameTab" .. tabCount, frame, "PanelTabButtonTemplate"))
    tab.raisedState = def.key == current
    local function label(hover)
        tab:SetText((hover and UI.Hex("gold") or "|cffffffff") .. def.label .. "|r")
    end
    label(false)
    tab:HookScript("OnEnter", function() label(true) end)
    tab:HookScript("OnLeave", function() label(false) end)
    tab:SetScript("OnClick", function()
        playSound("IG_CHARACTER_INFO_TAB")
        UI:ShowPage(def.key)
    end)
    def.tab = tab
end

fitTabs = function()
    local total = 11 + 11 + 24
    for _, def in ipairs(order) do
        if def.tab and def.tab:IsShown() then total = total + (def.tab:GetWidth() or 0) + 3 end
    end
    for _, f in pairs(folders) do
        if f.tab:IsShown() then total = total + (f.tab:GetWidth() or 0) + 3 end
    end
    local minW = math.max(MIN_W, math.ceil(total))
    if frame.SetResizeBounds then
        frame:SetResizeBounds(minW, MIN_H)
    elseif frame.SetMinResize then
        frame:SetMinResize(minW, MIN_H)
    end
    if (frame:GetWidth() or 0) < minW then frame:SetWidth(minW) end
end

UI.FOLDERS = {
    { key = "hub", label = "Guild Hub", lead = { 1, 7 } },
    { key = "organize", label = "Organize", lead = { 1 } },
    { key = "share", label = "Share", lead = { 1 } },
    { key = "tools", label = "Tools", lead = { 1 } },
}
UI.FOLDER_OF = {
    overview = "hub", roster = "hub", officers = "hub",
    teams = "organize", calendar = "organize", loot = "organize",
    crafting = "share", bank = "share",
    lfg = "tools", scratchpad = "tools", layers = "tools", sims = "tools", games = "tools",
}
UI.FOLDER_TINT = { 0.6, 0.68, 0.78 }
local FOLDER_ARROW = "Interface\\ChatFrame\\ChatFrameExpandArrow"

function UI:OpenFolder()
    ns.char = ns.char or {}
    if ns.char.folder == nil then return "hub" end
    return ns.char.folder or nil
end

function UI:FolderOpen(key)
    return self:OpenFolder() == key
end

UI.FOLDER_IDLE = 20
UI.FOLDER_SETTLE = 5
local browseToken = 0
local settleToken = 0

function UI:SettleTabs()
    settleToken = settleToken + 1
    local token = settleToken
    if not C_Timer then return end
    C_Timer.After(UI.FOLDER_SETTLE, function()
        if token ~= settleToken or not raised then return end
        raised = nil
        self:LayoutTabs()
    end)
end

function UI:RaisedFolder()
    return raised
end

function UI:SetFolderOpen(key, open)
    ns.char = ns.char or {}
    if open then
        ns.char.folder = key
    elseif self:OpenFolder() == key then
        ns.char.folder = false
    end
    browseToken = browseToken + 1
    local token = browseToken
    local home = current and pages[current] and folderOf(pages[current]) or nil
    browsing = open and key ~= home and key or nil
    if open then
        raised = key
        if key == home then self:SettleTabs() end
    elseif raised == key then
        raised = nil
    end
    if home and self:OpenFolder() ~= home and C_Timer then
        C_Timer.After(UI.FOLDER_IDLE, function()
            if token ~= browseToken then return end
            local now = current and pages[current] and folderOf(pages[current]) or nil
            browsing = nil
            if raised and raised ~= now then raised = nil end
            if now and self:OpenFolder() ~= now then
                ns.char.folder = now
                self:LayoutTabs()
            end
        end)
    end
    self:LayoutTabs()
end

UI.FolderOf = function(key) return pages[key] and folderOf(pages[key]) or UI.FOLDER_OF[key] end

local function folderTab(key)
    local f = folders[key]
    if f then return f end
    tabCount = tabCount + 1
    local tab = UI.Adopt(CreateFrame("Button", "GHOSTMainFrameTab" .. tabCount, frame, "PanelTabButtonTemplate"))
    tab:SetScript("OnClick", function()
        playSound("IG_CHARACTER_INFO_TAB")
        UI:SetFolderOpen(key, not UI:FolderOpen(key))
    end)
    tab.folder = key
    tab.raisedState = false
    local function relabel(hover)
        tab.hover = hover
        for _, def in ipairs(UI.FOLDERS) do
            if def.key == key then tab:SetText(UI.FolderLabel(def, UI:FolderOpen(key), hover or tab.lit)) end
        end
    end
    tab:HookScript("OnEnter", function() relabel(true) end)
    tab:HookScript("OnLeave", function() relabel(false) end)
    UI.FolderMark(tab, false)
    tab.tinted = true
    f = { key = key, tab = tab }
    folders[key] = f
    UI:ApplyFonts(tab)
    return f
end

function UI.FolderLabel(folder, open, hover)
    local lead = {}
    for _, i in ipairs(folder.lead or {}) do lead[i] = true end
    local out = {}
    local gold, white = UI.Hex("gold"), "|cffffffff"
    for i = 1, #folder.label do
        local ch = folder.label:sub(i, i)
        out[#out + 1] = ((hover or lead[i]) and gold or white) .. ch .. "|r"
    end
    local arrow = open and (" |T" .. FOLDER_ARROW .. ":12:12:0:-1:16:16:16:0:0:16|t")
        or (" |T" .. FOLDER_ARROW .. ":12:12:0:-1|t")
    return table.concat(out) .. arrow
end

UI.FOLDER_MARK = { 1, 0.85, 0.4 }

function UI.FolderMark(tab, shown)
    tab.marked = shown and true or false
    local glow = tab.GetHighlightTexture and tab:GetHighlightTexture()
    local tint = shown and UI.FOLDER_MARK or UI.FOLDER_TINT
    for _, r in ipairs({ tab:GetRegions() }) do
        if r ~= glow and r.GetObjectType and r:GetObjectType() == "Texture" and r.SetVertexColor then
            r:SetVertexColor(unpack(tint))
        end
    end
end

function UI:FolderTab(key)
    return folders[key] and folders[key].tab or nil
end

local function untie(tab)
    if not tab.tied then return end
    tab.tied = nil
    local glow = tab.GetHighlightTexture and tab:GetHighlightTexture()
    for _, r in ipairs({ tab:GetRegions() }) do
        if r ~= glow and r.GetObjectType and r:GetObjectType() == "Texture" and r.SetVertexColor then
            r:SetVertexColor(1, 1, 1)
        end
    end
end

local function tie(tab, folderTabFrame)
    tab:ClearAllPoints()
    tab:SetPoint("TOPLEFT", folderTabFrame, "TOPRIGHT", -2, 0)
    UI.FolderMark(tab, true)
    tab.tied = true
end

function UI:LayoutTabs()
    if not frame then return end
    wave = 0
    settling = {}
    local before = {}
    for _, def in ipairs(order) do
        if def.tab and def.tab:IsShown() then before[def] = true end
    end
    local animate = tabsReady and frame:IsShown()
    if not animate then
        for def in pairs(leaving) do leaving[def] = nil end
    end
    local opening, closing, reopen = {}, {}, {}
    for _, def in ipairs(order) do
        if not def.tab then
            createTab(def)
            UI:ApplyFonts(def.tab)
        end
        def.tab:Hide()
        def.tab:ClearAllPoints()
    end
    for _, f in pairs(folders) do
        f.tab:Hide()
        f.tab:ClearAllPoints()
    end
    local prevLeft, prevRight
    local function left(tab)
        tab:Show()
        if prevLeft then
            tab:SetPoint("TOPLEFT", prevLeft, "TOPRIGHT", 3, 0)
        else
            tab:SetPoint("TOPLEFT", frame, "BOTTOMLEFT", 11, 2)
        end
        prevLeft = tab
    end
    local function place(def)
        local tab = def.tab
        untie(tab)
        if def.right then
            tab:Show()
            if prevRight then
                tab:SetPoint("TOPRIGHT", prevRight, "TOPLEFT", -3, 0)
            else
                tab:SetPoint("TOPRIGHT", frame, "BOTTOMRIGHT", -11, 2)
            end
            prevRight = tab
        else
            left(tab)
        end
        local up = raised and folderOf(def) == raised and def.key ~= current and not def.live
        local sel = def.key == current
        local rising = sel and tab.raisedState == false
        growTab(tab, up or sel or def.live)
        selectTab(tab, sel or def.live, rising and UI.TAB_FADE * 0.8 or 0)
        if def.live and not sel then tab:Enable() end
    end
    for _, folder in ipairs(UI.FOLDERS) do
        local members = {}
        for _, def in ipairs(order) do
            if folderOf(def) == folder.key and self:IsPageVisible(def) then members[#members + 1] = def end
        end
        if #members > 0 then
            local f = folderTab(folder.key)
            local open = self:FolderOpen(folder.key)
            local inside = false
            for _, def in ipairs(members) do
                if def.key == current or (def.live and not open) then inside = true end
            end
            local lit = browsing == folder.key and open
            f.tab.lit = lit
            f.tab:SetText(UI.FolderLabel(folder, open, f.tab.hover or lit))
            left(f.tab)
            local lift = open and raised == folder.key
            growTab(f.tab, lift)
            selectTab(f.tab, lift, lift and f.tab.raisedState == false and UI.TAB_FADE * 0.8 or 0)
            if open and raised ~= folder.key then f.tab:LockHighlight() else f.tab:UnlockHighlight() end
            UI.FolderMark(f.tab, inside)
            f.tab:Enable()
            for _, def in ipairs(members) do
                if open then
                    place(def)
                    if leaving[def] then
                        leaving[def] = nil
                        reopen[#reopen + 1] = def
                    elseif animate and not before[def] then
                        opening[#opening + 1] = def
                    end
                elseif def.live then
                    place(def)
                    tie(def.tab, f.tab)
                else
                    if animate and before[def] and not leaving[def] then
                        leaving[def] = true
                        closing[#closing + 1] = def
                    end
                    if leaving[def] then place(def) end
                end
            end
        end
    end
    for _, def in ipairs(order) do
        if not folderOf(def) and self:IsPageVisible(def) then place(def) end
        applyAlert(def)
    end
    self:FolderAlerts()
    fitTabs()
    for i, def in ipairs(opening) do startReveal(def.tab, 1, (i - 1) * UI.TAB_STEP) end
    for _, def in ipairs(reopen) do startReveal(def.tab, 1, 0) end
    for i, def in ipairs(closing) do startReveal(def.tab, 0, (#closing - i) * UI.TAB_STEP, def) end
    for i, tab in ipairs(settling) do
        local start = -(#settling - i) * UI.TAB_WAVE / UI.TAB_FADE
        for _, item in ipairs(settling[tab]) do item.t = start end
    end
    settling = nil
    tabsReady = true
end

local function updateTitle()
    local guild = IsInGuild() and GetGuildInfo("player")
    local title = guild and ("Guild Hub: |cffffffff" .. guild .. "|r") or "Guild Hub"
    if frame.SetTitle then
        frame:SetTitle(title)
    elseif frame.TitleText then
        frame.TitleText:SetText(title)
    end
end

local function saveGeometry()
    local point, _, relPoint, x, y = frame:GetPoint(1)
    ns.char.window = {
        point = point, relPoint = relPoint, x = x, y = y,
        w = math.floor(frame:GetWidth() + 0.5), h = math.floor(frame:GetHeight() + 0.5),
    }
end

local function restoreGeometry()
    local saved = ns.char.window or {}
    local w = math.max(MIN_W, math.min(saved.w or DEFAULT_W, UIParent:GetWidth()))
    local h = math.max(MIN_H, math.min(saved.h or DEFAULT_H, UIParent:GetHeight() - 40))
    frame:SetSize(w, h)
    frame:ClearAllPoints()
    if saved.point then
        frame:SetPoint(saved.point, UIParent, saved.relPoint or saved.point, saved.x or 0, saved.y or 0)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 20)
    end
end

local function createResizeGrip()
    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -3, 3)
    grip:SetFrameLevel(frame:GetFrameLevel() + 10)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
        frame:StopMovingOrSizing()
        saveGeometry()
    end)
end

local function createTitleDrag()
    local drag = CreateFrame("Frame", nil, frame)
    drag:SetPoint("TOPLEFT", 58, 0)
    drag:SetPoint("TOPRIGHT", -28, 0)
    drag:SetHeight(22)
    drag:EnableMouse(true)
    drag:RegisterForDrag("LeftButton")
    drag:SetScript("OnDragStart", function() frame:StartMoving() end)
    drag:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        saveGeometry()
    end)
end

local function hex(s)
    return { tonumber(s:sub(1, 2), 16) / 255, tonumber(s:sub(3, 4), 16) / 255, tonumber(s:sub(5, 6), 16) / 255 }
end
local function palette(t)
    local p = {}
    for k, v in pairs(t) do p[k] = type(v) == "string" and hex(v) or v end
    return p
end
UI.PALETTES = {
    classic = palette({ frame = "1a1814", bg = "0f0e0c", bar1 = "34302a", bar2 = "1f1c18", th1 = "3b362d",
        th2 = "211e19", card1 = "24211c", card2 = "161411", hd1 = "2c2822", hd2 = "151310", gold = "ecc440" }),
    slate = palette({ frame = "1b1f26", bg = "11141a", bar1 = "2c333f", bar2 = "1a1f27", th1 = "323a47",
        th2 = "1d232c", card1 = "212833", card2 = "151a22", hd1 = "262d38", hd2 = "141820", gold = "ecc440" }),
    midnight = palette({ frame = "12121c", bg = "0b0b12", bar1 = "25233a", bar2 = "16152a", th1 = "2a2840",
        th2 = "18172a", card1 = "1c1b2e", card2 = "12111f", hd1 = "1f1d33", hd2 = "0f0e1c", gold = "ecc440" }),
    bloodmoon = palette({ frame = "1c1012", bg = "120a0b", bar1 = "3a2226", bar2 = "2a1518", th1 = "40282c",
        th2 = "2a1719", card1 = "2e1b1e", card2 = "1f1113", hd1 = "331d20", hd2 = "1c0e10", gold = "ecc440" }),
    greenhouse = palette({ frame = "111a14", bg = "0a120c", bar1 = "233a29", bar2 = "152a1a", th1 = "28402e",
        th2 = "172a1c", card1 = "1b2e20", card2 = "111f15", hd1 = "1d3323", hd2 = "0e1c12", gold = "ecc440" }),
    ocean = palette({ frame = "101820", bg = "0a0f15", bar1 = "21324a", bar2 = "141f30", th1 = "263850",
        th2 = "162232", card1 = "1a2738", card2 = "111a26", hd1 = "1c2b3f", hd2 = "0e1622", gold = "ecc440" }),
    contrast = palette({ frame = "000000", bg = "000000", bar1 = "2a2a2a", bar2 = "161616", th1 = "2e2e2e",
        th2 = "1a1a1a", card1 = "1c1c1c", card2 = "101010", hd1 = "222222", hd2 = "0a0a0a", gold = "ffd100" }),
    ellesmere = palette({ frame = "121212", bg = "0e0e0e", bar1 = "1d1d1d", bar2 = "171717", th1 = "1f1f1f",
        th2 = "191919", card1 = "181818", card2 = "151515", hd1 = "181818", hd2 = "141414", gold = "0cd29d" }),
}
UI.THEMES = { { "classic", "Classic" }, { "slate", "Slate" }, { "midnight", "Midnight" },
    { "bloodmoon", "Bloodmoon" }, { "greenhouse", "Greenhouse" }, { "ocean", "Ocean" },
    { "contrast", "High contrast" } }
UI.BORDERS = { { "default", "Default" }, { "thin", "Thin" }, { "gold", "Gold" }, { "none", "None" },
    { "custom", "Custom" } }
UI.BORDER_COLOURS = { "6b6659", "8a6a22", "3d8bff", "b3261a", "2a2a2a" }
UI.TEXTURES = {
    { "parchment", "Parchment", "Interface\\AddOns\\GHOST\\Media\\Parchment" },
    { "marble", "Marble", "Interface\\AddOns\\GHOST\\Media\\Marble" },
    { "rock", "Rock", "Interface\\AddOns\\GHOST\\Media\\Rock" },
    { "linen", "Linen", "Interface\\AddOns\\GHOST\\Media\\Linen" },
    { "slate", "Slate", "Interface\\AddOns\\GHOST\\Media\\Slate" },
    { "none", "None" },
}
local NARROW = "Fonts\\ARIALN.TTF"
local HIGHWAY = "Interface\\AddOns\\GHOST\\Media\\Fonts\\Highway.ttf"
local function expressway()
    local lsm = LibStub and LibStub("LibSharedMedia-3.0", true)
    return lsm and lsm:Fetch("font", "Expressway", true) or HIGHWAY
end
UI.FONTS = {
    { "expressway", "Expressway" },
    { "friz", "Friz Quadrata", "Fonts\\FRIZQT__.TTF" },
    { "arialn", "Arial Narrow", "Fonts\\ARIALN.TTF" },
    { "morpheus", "Morpheus", "Fonts\\MORPHEUS.TTF" },
    { "skurri", "Skurri", "Fonts\\SKURRI.TTF" },
}
UI.EFFECTS = { { "shadow", "Shadow" }, { "none", "None" }, { "outline", "Outline", "OUTLINE" },
    { "thick", "Thick outline", "THICKOUTLINE" }, { "both", "Shadow and outline", "OUTLINE" } }
UI.SPEEDS = { { "normal", "Normal", 0.15 }, { "fast", "Fast", 0.08 }, { "slow", "Slow", 0.3 } }

local function sharedMedia(kind, list)
    local lsm = LibStub and LibStub("LibSharedMedia-3.0", true)
    if not lsm then return list end
    local out = {}
    for i, v in ipairs(list) do out[i] = v end
    for _, name in ipairs(lsm:List(kind) or {}) do
        local path = lsm:Fetch(kind, name, true)
        if path and name ~= "Expressway" then out[#out + 1] = { "lsm:" .. name, name .. " (SharedMedia)", path } end
    end
    return out
end
function UI.FontChoices()
    local list = sharedMedia("font", UI.FONTS)
    if UI.Synced() then
        list = { { "eui", "From EllesmereUI" } }
    end
    return list
end
function UI.TextureChoices() return sharedMedia("background", UI.TEXTURES) end

local function pick(list, value)
    for _, v in ipairs(list) do
        if v[1] == value then return v end
    end
    return list[1]
end

function UI.EUI()
    local eui = rawget(_G, "EllesmereUI")
    if type(eui) == "table" and type(eui.GetFontPath) == "function" then return eui end
    return nil
end

function UI.Synced()
    local saved = ns.char and ns.char.look
    return saved ~= nil and saved.euiSync == true and UI.EUI() ~= nil
end

local function euiLook(saved)
    local eui = UI.EUI()
    local look = {}
    for k, v in pairs(saved) do look[k] = v end
    look.theme, look.font, look.fontHead, look.fontBody = "ellesmere", "eui", nil, nil
    look.border, look.tex, look.bg = "thin", "none", 85
    local ok, flags = pcall(eui.GetFontOutlineFlag)
    flags = ok and type(flags) == "string" and flags or ""
    local shadowOk, shadow = pcall(eui.GetFontUseShadow)
    if flags:find("THICK") then look.fx = "thick"
    elseif flags:find("OUTLINE") then look.fx = (shadowOk and shadow) and "both" or "outline"
    else look.fx = (shadowOk and shadow == false) and "none" or "shadow" end
    return look
end

function UI.SavedLook()
    ns.char = ns.char or {}
    ns.char.look = ns.char.look or {}
    return ns.char.look
end

function UI.Look()
    local saved = ns.char and ns.char.look or {}
    if UI.Synced() then return euiLook(saved) end
    return saved
end

function UI.Palette()
    local p = UI.PALETTES[UI.Look().theme or "classic"] or UI.PALETTES.classic
    if UI.Synced() then
        local eui = UI.EUI()
        local get = eui.GetAccentColor or eui.ResolveActiveAccent
        local ok, r, g, b = pcall(get)
        if ok and r then
            local q = {}
            for k, v in pairs(p) do q[k] = v end
            q.gold = { r, g, b }
            p = q
        end
    end
    return p
end

function UI.ThemeColor() return UI.Palette().bg end

local painted = setmetatable({}, { __mode = "k" })
local function paint(tex, key, alpha)
    local p = UI.Palette()
    local a = alpha or 1
    if key == "frame" or key == "bg" then
        local c = p[key]
        tex:SetColorTexture(c[1], c[2], c[3], a)
    else
        local top, bottom = p[key .. "1"], p[key .. "2"]
        UI.Gradient(tex, "VERTICAL", bottom[1], bottom[2], bottom[3], a, top[1], top[2], top[3], a)
    end
end
function UI.Paint(tex, key, alpha)
    painted[tex] = { key, alpha }
    paint(tex, key, alpha)
end

local accented = setmetatable({}, { __mode = "k" })
function UI.Accent(fs)
    accented[fs] = true
    local c = UI.Palette().gold
    fs:SetTextColor(c[1], c[2], c[3])
end

function UI.Good() return UI.Look().cb and "|cff56b4e9" or "|cff5ccf5c" end
function UI.Bad() return UI.Look().cb and "|cffe69f00" or "|cffe5584d" end
function UI.Mid() return UI.Look().cb and "|cfff0e442" or "|cffe8c33a" end
local function answerColours()
    local c = UI.ANSWER_COLOR
    if not c then return end
    local cb = UI.Look().cb
    c.going = cb and { 0.34, 0.71, 0.91 } or { 0.36, 0.81, 0.36 }
    c.late = cb and { 0.94, 0.89, 0.26 } or { 0.91, 0.76, 0.23 }
    c.absent = cb and { 0.9, 0.62, 0 } or { 0.9, 0.35, 0.3 }
    c.notgoing = c.absent
end

local function fontPath(key)
    if key == "eui" then
        local eui = UI.EUI()
        local ok, path = pcall(eui and eui.GetFontPath)
        return ok and path or nil
    end
    if key == "expressway" or key == nil then return expressway() end
    return pick(UI.FontChoices(), key)[3]
end

local function fontPlan()
    local look = UI.Look()
    local global = fontPath(look.font)
    local head = look.fontHead and fontPath(look.fontHead) or global
    local body = look.fontBody and fontPath(look.fontBody) or global
    local fx = pick(UI.EFFECTS, look.fx or "shadow")
    local old = look.size and math.floor(12 * look.size / 100 + 0.5) or nil
    local plan = { head = head, body = body, headSize = (look.headPx or old or 12) / 12,
        bodySize = (look.bodyPx or old or 12) / 12, headTint = look.headCol and hex(look.headCol),
        bodyTint = look.bodyCol and hex(look.bodyCol), flags = fx[3] or "",
        shadow = fx[1] == "shadow" or fx[1] == "both" }
    plan.key = table.concat({ tostring(head), tostring(body), plan.headSize, plan.bodySize, look.headCol or "",
        look.bodyCol or "", plan.flags, tostring(plan.shadow) }, "|")
    return plan
end

local TEMPLATE_COLOUR = { head = { 1, 0.82, 0 }, body = { 1, 1, 1 } }
local function near(r, g, b, c)
    return r and math.abs(r - c[1]) < 0.02 and math.abs(g - c[2]) < 0.02 and math.abs(b - c[3]) < 0.02
end
local function tint(region, heading, plan)
    if not region.GetTextColor or not region.SetTextColor then return end
    local want = heading and plan.headTint or (not heading and plan.bodyTint) or nil
    local own = TEMPLATE_COLOUR[heading and "head" or "body"]
    local r, g, b = region:GetTextColor()
    if not r then return end
    local prev = region.ghostTint
    if prev and not near(r, g, b, prev) then
        region.ghostTint = nil
        prev = nil
    end
    if not prev and not near(r, g, b, own) then return end
    local c = want or own
    region:SetTextColor(c[1], c[2], c[3])
    region.ghostTint = want
end

local function isHeading(region)
    local obj = region.GetFontObject and region:GetFontObject()
    local name = obj and obj.GetName and obj:GetName() or ""
    return name:find("Normal") ~= nil
end

local ghostFonts, ghostFontOf = {}, setmetatable({}, { __mode = "k" })

local function styleFont(obj, plan)
    if obj.ghostPlan == plan.key then return end
    obj.ghostPlan = plan.key
    local base = obj.ghostBase
    local path = (base[4] and plan.head or plan.body) or base[1]
    local size = math.max(12, base[2] + (path == NARROW and 1 or 0))
    local scale = base[4] and plan.headSize or plan.bodySize
    obj:SetFont(path, math.floor(size * scale + 0.5), plan.flags ~= "" and plan.flags or base[3])
    local c, own = base[5], TEMPLATE_COLOUR[base[4] and "head" or "body"]
    if c[1] and near(c[1], c[2], c[3], own) then
        local want = (base[4] and plan.headTint or (not base[4] and plan.bodyTint)) or own
        obj:SetTextColor(want[1], want[2], want[3])
    end
    if plan.shadow then obj:SetShadowOffset(1, -1) else obj:SetShadowOffset(0, 0) end
end

function UI.Font(template)
    template = template or "GameFontHighlight"
    if ghostFonts[template] then return ghostFonts[template].ghostName end
    if template:find("^GHOSTFont") then return template end
    local name = "GHOSTFont" .. template
    local obj = CreateFont(name)
    local src = _G[template]
    if type(src) == "table" and src.GetFont then obj:CopyFontObject(src) end
    local path, size, flags = obj:GetFont()
    obj.ghostName = name
    obj.ghostBase = { path or "Fonts\\FRIZQT__.TTF", size or 12, flags or "", template:find("Normal") ~= nil,
        { obj:GetTextColor() } }
    ghostFonts[template] = obj
    ghostFontOf[obj] = template
    styleFont(obj, fontPlan())
    return name
end

function UI.BodyFontPath()
    return fontPlan().body or HIGHWAY
end

local function restyleFonts(plan)
    for _, obj in pairs(ghostFonts) do styleFont(obj, plan) end
end

local STATES = { "Normal", "Highlight", "Disabled" }
local function adopt(region)
    if not region.GetFontObject or not region.SetFontObject then return false end
    local obj = region:GetFontObject()
    if type(obj) ~= "table" then return false end
    if ghostFontOf[obj] then return true end
    local name = obj.GetName and obj:GetName()
    if not name then return false end
    local r, g, b, a
    if region.GetTextColor then r, g, b, a = region:GetTextColor() end
    local or1, og1, ob1 = obj:GetTextColor()
    region:SetFontObject(UI.Font(name))
    if r and or1 and not near(r, g, b, { or1, og1, ob1 }) then region:SetTextColor(r, g, b, a) end
    return true
end

local function adoptStates(button)
    for _, state in ipairs(STATES) do
        local get, set = button["Get" .. state .. "FontObject"], button["Set" .. state .. "FontObject"]
        if type(get) == "function" and type(set) == "function" then
            local obj = get(button)
            local name = type(obj) == "table" and not ghostFontOf[obj] and obj.GetName and obj:GetName()
            if name then set(button, UI.Font(name)) end
        end
    end
end

function UI.Adopt(root)
    local function walk(f)
        if type(f) ~= "table" then return end
        local kind = f.GetObjectType and f:GetObjectType()
        if kind == "EditBox" then adopt(f) end
        if kind == "Button" or kind == "CheckButton" then adoptStates(f) end
        if f.GetRegions then
            for _, r in ipairs({ f:GetRegions() }) do
                if r.GetObjectType and r:GetObjectType() == "FontString" then adopt(r) end
            end
        end
        if f.GetChildren then
            for _, child in ipairs({ f:GetChildren() }) do walk(child) end
        end
    end
    walk(root)
    return root
end

local function setFont(region, plan)
    if adopt(region) then return end
    if not region.GetFont or not region.SetFont then return end
    if not region.ghostFont then
        local path, size, flags = region:GetFont()
        if not path then return end
        region.ghostFont = { path, size, flags, isHeading(region) }
    end
    if region.ghostPlan == plan.key then return end
    region.ghostPlan = plan.key
    local base = region.ghostFont
    local path = (base[4] and plan.head or plan.body) or base[1]
    local size = math.max(12, base[2] + (path == NARROW and 1 or 0))
    local scale = base[4] and plan.headSize or plan.bodySize
    region:SetFont(path, math.floor(size * scale + 0.5), plan.flags ~= "" and plan.flags or base[3])
    tint(region, base[4], plan)
    if region.SetShadowOffset then
        if plan.shadow then region:SetShadowOffset(1, -1) else region:SetShadowOffset(0, 0) end
    end
end

function UI:ApplyFonts(root)
    local plan = fontPlan()
    restyleFonts(plan)
    local function walk(f)
        if not f or type(f) ~= "table" then return end
        if f.GetObjectType and f:GetObjectType() == "EditBox" then setFont(f, plan) end
        if f.GetRegions then
            for _, r in ipairs({ f:GetRegions() }) do
                if r.GetObjectType and r:GetObjectType() == "FontString" then setFont(r, plan) end
            end
        end
        if f.GetChildren then
            for _, child in ipairs({ f:GetChildren() }) do walk(child) end
        end
        if f.ghostFit then f:ghostFit() end
        if f.ghostPlace then f:ghostPlace() end
    end
    walk(root)
end

local function applyBorder(look, win)
    local kind = look.border or "default"
    local nine = type(win.NineSlice) == "table" and win.NineSlice or nil
    if nine and nine.SetShown then nine:SetShown(kind == "default") end
    if not win.edges then
        win.edges = {}
        for _, side in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
            { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }) do
            local t = win:CreateTexture(nil, "OVERLAY")
            t:SetPoint(side[1])
            t:SetPoint(side[2])
            t.horizontal = side[3]
            win.edges[#win.edges + 1] = t
        end
    end
    local c = kind == "gold" and { 0.84, 0.71, 0.38 } or (kind == "custom" and hex(look.bcol or UI.BORDER_COLOURS[1]))
        or (UI.Synced() and { 0, 0, 0 } or { 0.34, 0.32, 0.29 })
    for _, t in ipairs(win.edges) do
        local width = (kind == "gold" or kind == "custom") and 2 or 1
        if t.horizontal then t:SetHeight(width) else t:SetWidth(width) end
        t:SetColorTexture(c[1], c[2], c[3], 1)
        t:SetShown(kind ~= "default" and kind ~= "none")
    end
end

local clearFill = false

local function applyFill(look, win)
    local a = (look.bg or 100) / 100
    local bodyA = (clearFill and win == frame) and 0 or a
    if win.calm then
        local c = UI.Palette().bg
        win.calm:SetColorTexture(c[1], c[2], c[3], bodyA)
    end
    local inset = type(win.Inset) == "table" and win.Inset or nil
    for _, region in ipairs({ win.Bg, inset and inset.Bg, win.TopTileStreaks }) do
        if type(region) == "table" and type(region.SetAlpha) == "function" then region:SetAlpha(bodyA) end
    end
    if type(win.TitleBg) == "table" and type(win.TitleBg.SetAlpha) == "function" then win.TitleBg:SetAlpha(a) end
    if win.calm and not win.grain then
        win.grain = win.body:CreateTexture(nil, "BACKGROUND", nil, 7)
        win.grain:SetAllPoints(win.calm)
    end
    local tex = pick(UI.TextureChoices(), look.tex or "parchment")[3]
    for _, grain in ipairs({ win.grain, win.grainAll }) do
        if tex then
            grain:SetTexture(tex, "REPEAT", "REPEAT")
            if grain.SetHorizTile then
                grain:SetHorizTile(true)
                grain:SetVertTile(true)
            end
            grain:SetAlpha(bodyA)
        end
        grain:SetShown(tex ~= nil)
    end
    if win.header then win.header:SetAlpha(a) end
end

local drawers = {}

function UI:SetClearFill(on)
    on = on and true or false
    if on == clearFill then return end
    clearFill = on
    if frame and UI.dressed and UI.dressed[frame] then applyFill(UI.Look(), frame) end
end

function UI:ApplyLook()
    if UI.Synced() then UI:WatchEllesmere() end
    answerColours()
    for tex, how in pairs(painted) do paint(tex, how[1], how[2]) end
    local gold = UI.Palette().gold
    for fs in pairs(accented) do fs:SetTextColor(gold[1], gold[2], gold[3]) end
    if not frame then return end
    local look = UI.Look()
    for f in pairs(UI.dressed or {}) do
        applyFill(look, f)
        applyBorder(look, f)
        f:SetScale((look.scale or 100) / 100)
    end
    if UI.ApplyDialogLook then UI:ApplyDialogLook() end
    for drawer in pairs(drawers) do UI.ApplyDrawerLook(drawer) end
    if UI.RestyleButtons then UI.RestyleButtons() end
    for f in pairs(UI.dressed or {}) do UI:ApplyFonts(f) end
end

function UI:QueueFonts()
    if UI.fontsQueued then return end
    UI.fontsQueued = true
    C_Timer.After(0.1, function()
        UI.fontsQueued = false
        local def = current and pages[current]
        if frame and frame:IsShown() and def and def.page then
            UI:ApplyFonts(def.page)
            UI:ApplyFonts(def.page.toolbar)
        end
    end)
end
hooksecurefunc(ns, "Fire", function() if frame and frame:IsShown() then UI:QueueFonts() end end)
C_Timer.NewTicker(1, function() if frame and frame:IsShown() then UI:QueueFonts() end end)

function UI.Animate() return UI.Look().anim ~= false end
function UI.SlideTime() return pick(UI.SPEEDS, UI.Look().speed or "normal")[3] end

function UI:WatchEllesmere()
    local eui = UI.EUI()
    if not eui or UI.euiWatched or type(eui.RegAccent) ~= "function" then return end
    UI.euiWatched = true
    pcall(eui.RegAccent, { type = "callback", fn = function() if UI.Synced() then UI:ApplyLook() end end })
end

local function guildColour(results, i)
    local v = results[i]
    if type(v) == "table" then
        if v.GetRGB then return { v:GetRGB() }, i + 1 end
        return { v.r or v[1] or 0, v.g or v[2] or 0, v.b or v[3] or 0 }, i + 1
    end
    if type(v) ~= "number" then return nil, i end
    local c = { results[i], results[i + 1] or 0, results[i + 2] or 0 }
    if c[1] > 1 or c[2] > 1 or c[3] > 1 then c = { c[1] / 255, c[2] / 255, c[3] / 255 } end
    return c, i + 3
end

local EMBLEM_CROP, EMBLEM_MIDDLE = 0.66, 0.56

local function showEmblem(win)
    local container = type(win.PortraitContainer) == "table" and win.PortraitContainer or nil
    local portrait = container and container.portrait or win.portrait
    if type(portrait) ~= "table" or not portrait.GetObjectType then return end
    local setTabard = SetLargeGuildTabardTextures or SetSmallGuildTabardTextures
    if not setTabard then return end
    if not win.emblem then
        local holder = CreateFrame("Frame", nil, portrait:GetParent())
        holder:SetAllPoints(portrait)
        holder:SetFrameLevel((portrait:GetParent():GetFrameLevel() or 0) + 1)
        local function disc(inset, sublevel)
            local mask = holder:CreateMaskTexture()
            mask:SetPoint("TOPLEFT", inset, -inset)
            mask:SetPoint("BOTTOMRIGHT", -inset, inset)
            mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE",
                "CLAMPTOBLACKADDITIVE")
            local tex = holder:CreateTexture(nil, "ARTWORK", nil, sublevel)
            tex:SetAllPoints(mask)
            tex:AddMaskTexture(mask)
            return tex
        end
        local size = math.min(portrait:GetWidth(), portrait:GetHeight())
        local emblem = holder:CreateTexture(nil, "ARTWORK", nil, 3)
        emblem:SetPoint("CENTER")
        emblem:SetSize(size * 0.8, size * 0.8)
        win.emblem = {
            holder = holder, border = disc(0, 1), bg = disc(3, 2), emblem = emblem,
            spareBg = holder:CreateTexture(nil, "BACKGROUND"), spareBorder = holder:CreateTexture(nil, "BACKGROUND"),
        }
        win.emblem.spareBg:Hide()
        win.emblem.spareBorder:Hide()
    end
    local e = win.emblem
    local designed = IsInGuild() and GetGuildTabardFiles and select(3, GetGuildTabardFiles())
    if designed and designed ~= 0 then
        setTabard("player", e.emblem, e.spareBg, e.spareBorder)
        local l, t, _, b, r = e.emblem:GetTexCoord()
        if type(l) == "number" and type(r) == "number" and type(t) == "number" and type(b) == "number" then
            local w, h = (r - l) * EMBLEM_CROP, (b - t) * EMBLEM_CROP
            local cx, cy = (l + r) / 2, t + (b - t) * EMBLEM_MIDDLE
            e.emblem:SetTexCoord(cx - w / 2, cx + w / 2, cy - h / 2, cy + h / 2)
        end
        local bg, border = { 0.14, 0.14, 0.14 }, { 0.06, 0.08, 0.08 }
        if GetGuildLogoInfo then
            local results = { GetGuildLogoInfo() }
            local i = 1
            while i <= #results and type(results[i]) ~= "table" and type(results[i]) ~= "number" do i = i + 1 end
            local c1, c2
            c1, i = guildColour(results, i)
            c2 = guildColour(results, i)
            bg, border = c1 or bg, c2 or border
        end
        e.bg:SetColorTexture(bg[1], bg[2], bg[3], 1)
        e.border:SetColorTexture(border[1], border[2], border[3], 1)
        e.holder:Show()
        portrait:SetAlpha(0)
    else
        e.holder:Hide()
        portrait:SetAlpha(1)
    end
end

function UI.GuildEmblem(tex)
    local setTabard = SetLargeGuildTabardTextures or SetSmallGuildTabardTextures
    local designed = IsInGuild() and GetGuildTabardFiles and select(3, GetGuildTabardFiles())
    if not setTabard or not designed or designed == 0 then
        tex:Hide()
        return false
    end
    if not tex.spares then
        local parent = tex:GetParent()
        tex.spares = { parent:CreateTexture(nil, "BACKGROUND"), parent:CreateTexture(nil, "BACKGROUND") }
        tex.spares[1]:Hide()
        tex.spares[2]:Hide()
    end
    tex:SetTexCoord(0, 1, 0, 1)
    setTabard("player", tex, tex.spares[1], tex.spares[2])
    local l, t, _, b, r = tex:GetTexCoord()
    if type(l) == "number" and type(r) == "number" and type(t) == "number" and type(b) == "number" then
        local w, h = (r - l) * EMBLEM_CROP, (b - t) * EMBLEM_CROP
        local cx, cy = (l + r) / 2, t + (b - t) * EMBLEM_MIDDLE
        tex:SetTexCoord(cx - w / 2, cx + w / 2, cy - h / 2, cy + h / 2)
    end
    tex:Show()
    return true
end

function UI.GuildBackFill(fill, emblem)
    local spare = emblem and emblem.spares and emblem.spares[1]
    if not (spare and spare.GetVertexColor) then return false end
    local r, g, b = spare:GetVertexColor()
    if type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then return false end
    if r > 0.99 and g > 0.99 and b > 0.99 then return false end
    fill:SetColorTexture(r, g, b, 1)
    return true
end

local function createFooter()
    local footer = CreateFrame("Frame", nil, frame)
    footer:SetPoint("TOPLEFT", frame.body, "BOTTOMLEFT")
    footer:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 3)
    frame.footer = footer
    local bauble = footer:CreateTexture(nil, "ARTWORK")
    bauble:SetSize(14, 14)
    bauble:SetPoint("LEFT", 10, 0)
    local version = footer:CreateFontString(nil, "ARTWORK", UI.Font("GameFontDisable"))
    version:SetPoint("LEFT", bauble, "RIGHT", 4, 0)
    frame.version = version
    local function showStatus()
        local comm = ns.Comm
        local held = comm and comm.IsHeld and comm:IsHeld()
        local waiting = comm and comm.QueueSize and comm:QueueSize() or 0
        local newer = comm and comm.newestVersion
        local receiveOnly = comm and comm.receiveOnly
        local stale = newer or (comm and comm.updateNeeded) or receiveOnly
        local L, last = ns.Ledger, comm and comm.lastSync
        local guild = IsInGuild and IsInGuild()
        local light, status
        if stale then
            light, status = "Red", UI.Bad() .. (newer and ("Update to " .. newer) or "Update GHOST") .. "|r"
        elseif not guild then
            light = nil
        elseif held or waiting > 0 then
            light, status = "Yellow", held and "Sync paused" or ("Sending " .. waiting)
        elseif not last then
            light, status = "Yellow", UI.Mid() .. "Not synced yet|r"
        else
            light, status = "Green", UI.Good() .. "Synced|r"
        end
        bauble:SetShown(light ~= nil)
        if light then bauble:SetTexture("Interface\\COMMON\\Indicator-" .. light) end
        footer.paused = receiveOnly and UI.RECEIVE_ONLY_PAUSED or nil
        footer.tip = (receiveOnly and "Guildmates run a newer GHOST that syncs things this copy can't read")
            or (newer and ("A guildmate runs " .. newer .. ", this copy " .. tostring(ns.version)))
            or (stale and "Guildmates run a newer GHOST that this copy can't sync with")
            or (held and "Held during boss fights and chat lockdown, sent after")
            or (waiting > 0 and "Messages waiting to go out")
            or nil
        local when
        if L and last and guild then
            local at = L:GuildTime(last + (L:Now() - GetServerTime()))
            when = "Last sync " .. UI.Clock((at % L.DAY) / 60)
        end
        local upToDate = stale and UI.Bad() .. "Outdated version|r" or "Up-to-date"
        version:ClearAllPoints()
        if light then version:SetPoint("LEFT", bauble, "RIGHT", 4, 0) else version:SetPoint("LEFT", 10, 0) end
        version:SetText(status or upToDate)
        footer.when = when
        footer.status = status
        footer.canSync = guild and L ~= nil and L:IsOfficerKey(ns:PlayerKey()) or false
        footer.outdated = stale and true or false
    end
    local since = 0
    local hit = CreateFrame("Button", nil, footer)
    hit:SetPoint("LEFT", 6, 0)
    hit:SetPoint("RIGHT", version, "RIGHT", 2, 0)
    hit:SetHeight(18)
    hit:EnableMouse(true)
    hit:SetScript("OnEnter", function(self)
        ns.TipOwner(self)
        self = footer
        GameTooltip:AddLine("Sync status")
        local gold = UI.Hex("gold")
        if self.status then GameTooltip:AddLine(gold .. "Status:|r " .. self.status, 1, 1, 1) end
        local when = self.when and self.when:gsub("^Last sync ", "") or "Not yet"
        GameTooltip:AddLine(gold .. "Last sync:|r " .. when, 1, 1, 1)
        if self.tip then GameTooltip:AddLine(self.tip, 0.7, 0.7, 0.7, true) end
        if self.paused then
            GameTooltip:AddLine(gold .. "Paused until GHOST updates:|r")
            for _, line in ipairs(self.paused) do GameTooltip:AddLine(line, 1, 1, 1) end
        end
        GameTooltip:AddLine(gold .. "Addon version:|r " .. tostring(ns.version), 1, 1, 1)
        GameTooltip:AddLine(gold .. "Addon status:|r " .. (self.outdated and (UI.Bad() .. "Outdated|r")
            or (UI.Good() .. "Up-to-date|r")), 1, 1, 1)
        if self.canSync then
            local wait = ns.Ledger:SyncWait()
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(wait > 0 and ("Sync again in " .. math.ceil(wait) .. " s")
                or "Click to sync now", 0.6, 0.8, 1)
            GameTooltip:AddLine("Online guildmates fetch any guild record changes they missed", 0.7, 0.7, 0.7, true)
        end
        GameTooltip:Show()
    end)
    hit:SetScript("OnLeave", GameTooltip_Hide)
    hit:SetScript("OnClick", function(self)
        if not footer.canSync or ns.Ledger:SyncWait() > 0 then return end
        ns:SyncNow()
        self:GetScript("OnEnter")(self)
    end)
    footer:SetScript("OnUpdate", function(_, elapsed)
        since = since + elapsed
        if since < 1 then return end
        since = 0
        showStatus()
    end)
    showStatus()
end

local function openGameGuildWindow()
    if ToggleGuildFrame then
        ToggleGuildFrame()
    elseif ToggleCommunitiesFrame then
        ToggleCommunitiesFrame()
    end
end
UI.OpenGameGuildWindow = openGameGuildWindow

local function createGuildButton()
    local button = UI:Button(frame, "Guild", 50)
    button:SetHeight(18)
    if frame.CloseButton then
        button:SetPoint("RIGHT", frame.CloseButton, "LEFT", -2, 0)
    else
        button:SetPoint("TOPRIGHT", -30, -2)
    end
    local level = frame:GetFrameLevel()
    for _, child in ipairs({ frame.NineSlice, frame.CloseButton, frame.TitleContainer }) do
        if type(child) == "table" and child.GetFrameLevel then level = math.max(level, child:GetFrameLevel()) end
    end
    button:SetFrameLevel(level + 1)
    button:SetScript("OnClick", openGameGuildWindow)
    button:SetScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:SetText("Game guild window")
        GameTooltip:AddLine("Shift and the guild key open it too", 1, 1, 1)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
end

local function dress(win)
    if win.SetPortraitToAsset then
        win:SetPortraitToAsset(ICON)
    elseif win.portrait and SetPortraitToTexture then
        SetPortraitToTexture(win.portrait, ICON)
    elseif win.portrait then
        win.portrait:SetTexture(ICON)
    end

    win.body = win.Inset or win
    if type(win.body) == "table" and win.body.CreateTexture then
        win.calm = win.body:CreateTexture(nil, "BACKGROUND", nil, 6)
        win.calm:SetPoint("TOPLEFT", 2, -2)
        win.calm:SetPoint("BOTTOMRIGHT", -2, 2)
    end
    win.grainAll = win:CreateTexture(nil, "BACKGROUND", nil, 6)
    win.grainAll:SetPoint("TOPLEFT", 2, -22)
    win.grainAll:SetPoint("BOTTOMRIGHT", -2, 2)
    win.header = win:CreateTexture(nil, "BORDER", nil, 1)
    win.header:SetPoint("TOPLEFT", 2, -2)
    win.header:SetPoint("TOPRIGHT", -2, -2)
    win.header:SetHeight(20)
    UI.Paint(win.header, "hd")
    local lip = win:CreateTexture(nil, "BORDER", nil, 2)
    lip:SetPoint("TOPLEFT", win.header)
    lip:SetPoint("TOPRIGHT", win.header)
    lip:SetHeight(1)
    lip:SetColorTexture(1, 1, 1, 0.1)
    local rule = win:CreateTexture(nil, "BORDER", nil, 2)
    rule:SetPoint("TOPLEFT", win.header, "BOTTOMLEFT")
    rule:SetPoint("TOPRIGHT", win.header, "BOTTOMRIGHT")
    rule:SetHeight(1)
    rule:SetColorTexture(0, 0, 0, 1)
end

function UI:DressWindow(f)
    UI.dressed = UI.dressed or {}
    if not UI.dressed[f] then
        dress(f)
        UI.dressed[f] = true
    end
    showEmblem(f)
    local look = UI.Look()
    applyFill(look, f)
    applyBorder(look, f)
    f:SetScale((look.scale or 100) / 100)
end

function UI:Build()
    if frame then return frame end
    local template = hasTemplate("ButtonFrameTemplate") and "ButtonFrameTemplate" or "BasicFrameTemplateWithInset"
    frame = CreateFrame("Frame", "GHOSTMainFrame", UIParent, template)
    frame:Hide()
    frame:SetToplevel(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:SetResizable(true)
    if frame.SetResizeBounds then
        frame:SetResizeBounds(MIN_W, MIN_H)
    elseif frame.SetMinResize then
        frame:SetMinResize(MIN_W, MIN_H)
    end
    frame:SetClampedToScreen(true)
    frame:SetClampRectInsets(0, 0, 0, -32)
    if frame.SetDontSavePosition then frame:SetDontSavePosition(true) end

    UI:DressWindow(frame)
    UI:ApplyLook()
    local body = type(frame.body) == "table" and frame.body.CreateTexture and frame.body or frame
    local shadow = CreateFrame("Frame", nil, body)
    shadow:SetPoint("TOPLEFT", body, "TOPLEFT", 2, body == frame and -58 or -2)
    shadow:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", -2, 2)
    shadow:SetFrameLevel((body:GetFrameLevel() or 0) + 60)
    shadow:EnableMouse(false)
    local top = shadow:CreateTexture(nil, "OVERLAY")
    top:SetPoint("TOPLEFT")
    top:SetPoint("TOPRIGHT")
    top:SetHeight(7)
    UI.Gradient(top, "VERTICAL", 0, 0, 0, 0, 0, 0, 0, 0.35)
    local bottom = shadow:CreateTexture(nil, "OVERLAY")
    bottom:SetPoint("BOTTOMLEFT")
    bottom:SetPoint("BOTTOMRIGHT")
    bottom:SetHeight(7)
    UI.Gradient(bottom, "VERTICAL", 0, 0, 0, 0.35, 0, 0, 0, 0)
    frame.shadow = shadow
    frame.toolbar = CreateFrame("Frame", nil, frame)
    frame.toolbar:SetPoint("TOPLEFT", 62, -28)
    frame.toolbar:SetPoint("TOPRIGHT", -10, -28)
    frame.toolbar:SetHeight(28)

    createTitleDrag()
    createGuildButton()
    createResizeGrip()
    createFooter()
    restoreGeometry()
    UI:ApplyFonts(frame)

    frame:SetScript("OnShow", function()
        playSound("IG_CHARACTER_INFO_OPEN")
        updateTitle()
        UI:LayoutTabs()
    end)
    frame:SetScript("OnHide", function() playSound("IG_CHARACTER_INFO_CLOSE") end)

    tinsert(UISpecialFrames, frame:GetName())

    self.frame = frame
    self:LayoutTabs()
    return frame
end

local function refreshAccess()
    if not (frame and frame:IsShown()) then return end
    updateTitle()
    for f in pairs(UI.dressed or {}) do showEmblem(f) end
    local def = current and pages[current]
    if def and UI:IsPageVisible(def) then
        UI:LayoutTabs()
    else
        UI:ShowPage((ns.char and ns.char.startPage) or "overview")
    end
end

local function preloadFont()
    local probe = UIParent:CreateFontString(nil, "BACKGROUND", UI.Font("GameFontHighlight"))
    probe:SetPoint("TOPLEFT", UIParent, "BOTTOMRIGHT", 100, -100)
    probe:SetAlpha(0)
    if probe:SetFont(expressway(), 12, "") then probe:SetText("GHOST") end
end

UI.RECEIVE_ONLY_PAUSED = {
    "Saving sign-ups and other guild changes",
    "Sharing the guild record",
    "Sharing roster details and the guild bank",
    "Sharing Scratchpad notes",
}
UI.RECEIVE_ONLY_KEPT = {
    "Receiving guild updates",
    "Rolls and games in a group",
}
UI.NOTICE_WAIT = 5

function UI:UpdateNotice()
    local dlg = self:Dialog("Update GHOST", 380, 200)
    local width = 380 - 2 * (UI.DIALOG_PAD + 2)
    local y = -6
    local function add(text, template, gap)
        local line = self:Text(dlg.body, template or "GameFontHighlight", text)
        line:SetPoint("TOPLEFT", 0, y - (gap or 0))
        line:SetWidth(width)
        line:SetWordWrap(true)
        y = y - (gap or 0) - (line:GetStringHeight() or 14) - 3
        return line
    end
    add("Guildmates run a newer GHOST that syncs things this copy can't read.")
    add("Until it updates this copy only receives guild data.")
    UI.Accent(add("Paused until the update", "GameFontNormal", 8))
    for _, text in ipairs(UI.RECEIVE_ONLY_PAUSED) do add(text) end
    UI.Accent(add("Still working", "GameFontNormal", 8))
    for _, text in ipairs(UI.RECEIVE_ONLY_KEPT) do add(text) end
    self:DialogButton(dlg, "Close", function() self:CloseDialog() end, true)
    self:FitDialogHeight(dlg, -y + 6)
    dlg.notice = true
    return dlg
end

local function busy()
    if InCombatLockdown and InCombatLockdown() then return true end
    local open = _G.GHOSTDialog
    if open and open:IsShown() then return true end
    return ns.Comm and ns.Comm:IsHeld() and true or false
end

function UI:ShowUpdateNoticeOnce()
    local saved = ns.db and ns.db.staleSchema
    if type(saved) ~= "table" or saved.shown then return false end
    if busy() then
        if not UI.noticeWaiting then
            UI.noticeWaiting = true
            C_Timer.After(UI.NOTICE_WAIT, function()
                UI.noticeWaiting = nil
                UI:ShowUpdateNoticeOnce()
            end)
        end
        return false
    end
    saved.shown = true
    self:UpdateNotice()
    return true
end

local notice = {}
ns.RegisterCallback(notice, "RECEIVE_ONLY", function() UI:ShowUpdateNoticeOnce() end)

function UI:OnInit()
    preloadFont()
    ns:On("PLAYER_GUILD_UPDATE", refreshAccess)
    ns.RegisterCallback(self, "ROSTER_UPDATED", refreshAccess)
    ns.RegisterCallback(self, "LEDGER_UPDATED", refreshAccess)
end

local function placeDrawer(drawer)
    local x = (1 - drawer.progress) * drawer:GetWidth()
    drawer:ClearAllPoints()
    drawer:SetPoint("TOPRIGHT", drawer:GetParent(), "TOPRIGHT", x, 0)
    drawer:SetPoint("BOTTOMRIGHT", drawer:GetParent(), "BOTTOMRIGHT", x, 0)
end

local function slideDrawer(drawer, elapsed)
    local step = UI.Animate() and elapsed / UI.SlideTime() or 1
    local place = drawer.place or placeDrawer
    if drawer.target > drawer.progress then
        drawer.progress = math.min(drawer.target, drawer.progress + step)
    else
        drawer.progress = math.max(drawer.target, drawer.progress - step)
    end
    place(drawer)
    if drawer.progress == drawer.target then
        drawer:SetScript("OnUpdate", nil)
        if drawer.target == 0 then drawer:Hide() end
    end
end

local Drawer = {}

local function highestLevel(parent, skip, top)
    top = math.max(top or 0, parent:GetFrameLevel())
    for _, child in ipairs({ parent:GetChildren() }) do
        if child ~= skip then top = highestLevel(child, skip, top) end
    end
    return top
end

UI.HighestLevel = highestLevel

local STRATA = { "BACKGROUND", "LOW", "MEDIUM", "HIGH", "DIALOG", "FULLSCREEN", "FULLSCREEN_DIALOG", "TOOLTIP" }

local function strataAbove(region)
    local strata = region:GetFrameStrata()
    for i, name in ipairs(STRATA) do
        if name == strata then return STRATA[math.min(i + 1, #STRATA)] end
    end
    return "HIGH"
end

local function windowOf(region)
    local top = region
    while top:GetParent() and top:GetParent() ~= UIParent do top = top:GetParent() end
    return top
end

local function liftGrip(drawer)
    local grip = drawer.grip
    if not grip then return end
    grip:SetFrameStrata(drawer:GetFrameStrata())
    grip:SetFrameLevel(math.min(highestLevel(drawer, grip) + 2, 9000))
    if drawer.modelStrip then drawer.modelStrip:SetFrameLevel(grip:GetFrameLevel() + 10) end
end

function Drawer:Lift()
    local top = windowOf(self)
    self:SetFrameStrata(strataAbove(top))
    self:SetFrameLevel(math.min(highestLevel(top, self) + 5, 9000))
    liftGrip(self)
    if C_Timer then C_Timer.After(0, function() liftGrip(self) end) end
end

function Drawer:Open()
    if self.key and not self:IsOpen() then
        if UI.Size(self.key) then self:SetDrawerWidth(UI.Size(self.key)) end
        self:QueueFit()
    end
    self.target = 1
    self:Lift()
    self:Show();
    (self.place or placeDrawer)(self)
    self:SetScript("OnUpdate", slideDrawer)
end

function Drawer:Close()
    if self.target == 0 then return end
    self.target = 0
    self:SetScript("OnUpdate", slideDrawer)
    if self.onClose then self.onClose(self) end
end

function Drawer:IsOpen()
    return self.target == 1
end

function Drawer:MaxWidth()
    local room = self:GetParent():GetWidth() or 0
    local most = self.maxW or 600
    if room > 0 then most = math.min(most, math.floor(room - 220)) end
    return math.max(self.minW or 200, most)
end

function Drawer:SetDrawerWidth(w, save)
    w = math.floor(math.max(self.minW or 200, math.min(self:MaxWidth(), w)))
    if save and self.key then UI.Size(self.key, w) end
    if w ~= self:GetWidth() then
        self:SetWidth(w)
        placeDrawer(self)
    end
    if self.onResize then self.onResize(w) end
end

function Drawer:Fit()
    if not self.key or UI.Size(self.key) or not self:IsVisible() then return end
    local sig = UI.TextSig(self.content)
    if sig == self.fitSig then return end
    local w = UI.FitWidth(self.content)
    if not w then return end
    self.fitSig = sig
    w = w + 24
    if math.abs(w - self:GetWidth()) >= 2 then self:SetDrawerWidth(w) end
end

function Drawer:QueueFit()
    if not self.key then return end
    if C_Timer then C_Timer.After(0, function() self:Fit() end) else self:Fit() end
end

UI.DRAWER_STYLES = {
    { "parchment", "Parchment", "Interface\\AddOns\\GHOST\\Media\\Parchment", 1, { 0.19, 0.15, 0.10 } },
    { "stone", "Stone", "Interface\\AddOns\\GHOST\\Media\\Rock", 1, { 0.11, 0.11, 0.11 } },
    { "marble", "Marble", "Interface\\AddOns\\GHOST\\Media\\Marble", 1, { 0.13, 0.13, 0.14 } },
    { "flat", "Flat", nil, nil, { 0.06, 0.06, 0.07 } },
    { "dark", "Dark", nil, nil, { 0.02, 0.02, 0.02 } },
}

function UI.ApplyDrawerLook(drawer)
    local key = UI.Look().drawer or "parchment"
    local style = UI.DRAWER_STYLES[1]
    for _, s in ipairs(UI.DRAWER_STYLES) do
        if s[1] == key then style = s end
    end
    local fill = style[5]
    drawer.bg:SetColorTexture(fill[1], fill[2], fill[3], 1)
    local tex = style[3]
    if tex then
        drawer.grain:SetTexture(tex, "REPEAT", "REPEAT")
        if drawer.grain.SetHorizTile then
            drawer.grain:SetHorizTile(true)
            drawer.grain:SetVertTile(true)
        end
        drawer.grain:SetAlpha(style[4])
    end
    drawer.grain:SetShown(tex ~= nil)
end

function UI:CreateDrawer(page, width, o)
    o = o or {}
    local drawer = CreateFrame("Frame", nil, page)
    for name, fn in pairs(Drawer) do drawer[name] = fn end
    drawer.key, drawer.minW, drawer.maxW, drawer.onResize = o.key, o.min, o.max, o.onResize
    drawer.defaultW = width or 320
    drawer:SetWidth(o.key and UI.Size(o.key) or drawer.defaultW)
    drawer:EnableMouse(true)
    drawer:HookScript("OnShow", function(self) self:Lift() end)

    local bg = drawer:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    drawer.bg = bg
    drawer.grain = drawer:CreateTexture(nil, "BACKGROUND", nil, 1)
    drawer.grain:SetAllPoints()
    drawers[drawer] = true
    UI.ApplyDrawerLook(drawer)
    local edge = drawer:CreateTexture(nil, "BORDER")
    edge:SetPoint("TOPLEFT")
    edge:SetPoint("BOTTOMLEFT")
    edge:SetWidth(2)
    edge:SetColorTexture(0.45, 0.36, 0.16, 1)
    local cast = drawer:CreateTexture(nil, "BACKGROUND", nil, -8)
    cast:SetPoint("TOPRIGHT", drawer, "TOPLEFT")
    cast:SetPoint("BOTTOMRIGHT", drawer, "BOTTOMLEFT")
    cast:SetWidth(7)
    UI.Gradient(cast, "HORIZONTAL", 0, 0, 0, 0, 0, 0, 0, 0.35)

    local close = CreateFrame("Button", nil, drawer, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function() drawer:Close() end)
    drawer.close = close

    drawer.content = CreateFrame("Frame", nil, drawer)
    drawer.content:SetPoint("TOPLEFT", 12, -12)
    drawer.content:SetPoint("BOTTOMRIGHT", -12, 12)

    if o.key then
        drawer.grip = UI:Grip(drawer, "x", function() return -drawer:GetWidth() end, function(v)
            drawer:SetDrawerWidth(-v, true)
        end, function()
            UI.ClearSize(o.key)
            drawer.fitSig = nil
            drawer:SetDrawerWidth(drawer.defaultW)
            drawer:Fit()
        end)
        drawer.grip:SetPoint("TOPLEFT", -2, 0)
        drawer.grip:SetPoint("BOTTOMLEFT", -2, 0)
        drawer:HookScript("OnShow", function(self) self:QueueFit() end)
        drawer:HookScript("OnSizeChanged", function(self, w)
            if self.onResize and not self.ghostSizing then
                self.ghostSizing = true
                self.onResize(w)
                self.ghostSizing = nil
            end
        end)
        ns.RegisterCallback(drawer, "LAYOUT_RESET", function()
            drawer:SetDrawerWidth(drawer.defaultW)
            drawer:QueueFit()
        end)
    end

    drawer.progress, drawer.target = 0, 0
    drawer:Hide()
    placeDrawer(drawer)
    if o.key and UI.Size(o.key) then drawer:SetDrawerWidth(UI.Size(o.key)) end
    return drawer
end

local function placeDropDrawer(drawer)
    local page = drawer:GetParent()
    local x = (drawer.owner:GetLeft() or 0) - (page:GetLeft() or 0)
    drawer:ClearAllPoints()
    drawer:SetPoint("TOPLEFT", page, "TOPLEFT", x, (1 - drawer.progress) * drawer:GetHeight())
end

function UI:CreateDropDrawer(page, owner, width, height)
    local drawer = CreateFrame("Frame", nil, page)
    for name, fn in pairs(Drawer) do drawer[name] = fn end
    drawer.owner, drawer.place = owner, placeDropDrawer
    drawer:SetSize(width, height)
    drawer:EnableMouse(true)
    drawer:HookScript("OnShow", function(self) self:Lift() end)
    drawer:HookScript("OnHide", function(self) self:SetFrameLevel(page:GetFrameLevel() + 1) end)
    drawer.bg = drawer:CreateTexture(nil, "BACKGROUND")
    drawer.bg:SetAllPoints()
    drawer.grain = drawer:CreateTexture(nil, "BACKGROUND", nil, 1)
    drawer.grain:SetAllPoints()
    drawers[drawer] = true
    UI.ApplyDrawerLook(drawer)
    for _, e in ipairs({ { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" },
        { "BOTTOMLEFT", "BOTTOMRIGHT" } }) do
        local edge = drawer:CreateTexture(nil, "BORDER")
        edge:SetPoint(e[1])
        edge:SetPoint(e[2])
        if e[1] == "BOTTOMLEFT" then edge:SetHeight(2) else edge:SetWidth(2) end
        edge:SetColorTexture(0.45, 0.36, 0.16, 1)
    end
    drawer.progress, drawer.target = 0, 0
    drawer:Hide()
    return drawer
end

function UI:CreateSearchBox(page, hint, onChange)
    local box = UI.Adopt(CreateFrame("EditBox", nil, page.toolbar, "SearchBoxTemplate"))
    box:SetSize(230, 20)
    box:SetPoint("LEFT", 8, 0)
    if type(box.Instructions) == "table" then box.Instructions:SetText(hint) end
    box:HookScript("OnTextChanged", function(self)
        onChange(strtrim(self:GetText() or ""):lower())
    end)
    return box
end
