local ADDON, ns = ...
local GetItemInfo = ns.GetItemInfo
local GetItemIcon = ns.GetItemIcon
local GetItemQualityColor = ns.GetItemQualityColor
local GetItemCount = ns.GetItemCount
local UI = ns.UI

local WIDTH = 360
local PAD = 14
local LM_HEIGHT = 372
local PLAIN_HEIGHT = 318
local FOLDED_HEIGHT = 26
local ROW_HEIGHT = 16
local VISIBLE_ROWS = 8
local HOVER = "Interface\\FriendsFrame\\UI-FriendsFrame-HighlightBar-Blue"
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local RULES = { msos = "MS > OS", dkp = "DKP", sr = "Soft reserve" }
local SPEC = { ms = "MS", os = "OS", sr = "SR" }

local AWARD_LINGER = 4
local frame, rows = nil, {}
local refresh

local function Roll() return ns.Roll end
local function me() return ns:PlayerKey() end

local function savePlace()
    ns.char = ns.char or {}
    local point, _, relPoint, x, y = frame:GetPoint(1)
    ns.char.rollAt = { point, relPoint, x, y }
end

local function hintText(s, reserved)
    if s.tie then return "Tied players roll 100" end
    if s.rule == "dkp" then return "Type a bid and press Enter" end
    if reserved then return "Reservers roll 100" end
    return "/roll 100 for MS and /roll 99 for OS"
end

local function people(names)
    if #names <= 1 then return names[1] or "" end
    if #names == 2 then return names[1] .. " and " .. names[2] end
    return names[1] .. " and " .. (#names - 1) .. " more"
end

local function reserverNames(s)
    local names = {}
    for key in pairs(s.res or {}) do names[#names + 1] = UI.MemberName(key) end
    table.sort(names)
    return people(names)
end

local function againLine(s)
    local names, last = {}, nil
    for key, a in pairs(s.again) do
        names[#names + 1] = UI.MemberName(key)
        last = { key = key, roll = a.roll }
    end
    if #names == 0 then return nil end
    table.sort(names)
    local warn = UI.Hex("warn")
    if #names == 1 then
        return warn .. "Rolled again:|r " .. UI.ColoredName(last.key) .. warn .. " " .. last.roll .. " not counted|r"
    end
    return warn .. "Rolled again: " .. people(names) .. "|r"
end

local function awaiting(s, ranked)
    local top, tied = Roll():Winner()
    if #ranked == 0 then return s.tie and "No tiebreaker rolls" or "No rolls" end
    if tied then
        local names = {}
        for i, key in ipairs(tied) do names[i] = UI.MemberName(key) end
        return "Tie at " .. ranked[1].roll .. " between " .. people(names)
    end
    local with = top.bid and (top.bid .. " DKP") or ns.Roll._rollText(top, s.tie)
    if s.lm == me() then return "Award to " .. UI.ColoredName(top.key) .. " with " .. with .. "?" end
    return UI.ColoredName(top.key) .. " leads with " .. with
end

local function redraw()
    refresh()
    UI.RefreshLootPage()
end

function UI.RollHidden()
    local s = Roll() and Roll().session
    return s ~= nil and frame ~= nil and (frame.closedFor == s.id or frame.foldedFor == s.id)
end

function UI.ShowRoll()
    if not frame then return end
    frame.foldedFor, frame.closedFor = nil, nil
    redraw()
end

local function owns(key, itemId)
    for _, item in pairs(ns.Ledger:State().loot) do
        if item.to == key and item.item == itemId then return true end
    end
    return false
end

local function row(i)
    if rows[i] then return rows[i] end
    local r = CreateFrame("Button", nil, frame.list)
    r:SetHeight(ROW_HEIGHT)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
    r:SetPoint("RIGHT")
    r.lit = r:CreateTexture(nil, "BACKGROUND")
    r.lit:SetAllPoints()
    r.lit:SetColorTexture(1, 0.82, 0, 0.15)
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetAllPoints()
    r.hl:SetTexture(HOVER)
    r.hl:SetBlendMode("ADD")
    r.rank = UI:Text(r, "GameFontDisableSmall")
    r.rank:SetPoint("LEFT", 4, 0)
    r.rank:SetWidth(18)
    r.name = UI:Text(r, "GameFontHighlightSmall")
    r.name:SetPoint("LEFT", 24, 0)
    r.name:SetWidth(150)
    r.name:SetWordWrap(false)
    r.spec = UI:Text(r, "GameFontHighlightSmall")
    r.spec:SetPoint("LEFT", 180, 0)
    r.plus = UI:Text(r, "GameFontDisableSmall")
    r.plus:SetPoint("LEFT", 214, 0)
    r.roll = UI:Text(r, "GameFontHighlightSmall")
    r.roll:SetPoint("RIGHT", -6, 0)
    r.again = UI:Text(r, "GameFontDisableSmall")
    r.again:SetPoint("RIGHT", -40, 0)
    r:RegisterForClicks("RightButtonUp")
    local function awardMenu(self)
        local s = Roll().session
        if not s or s.award or s.lm ~= me() or not self.key then return false end
        UI:NameMenu(self, self.key, {
            { "Award to " .. UI.MemberName(self.key), function() Roll():Award(self.key) end },
        })
        return true
    end
    r:SetScript("OnClick", awardMenu)
    r.linkClick = function(self, button) return button == "RightButton" and awardMenu(self) end
    UI.NameLinks(r)
    rows[i] = r
    return r
end

local function build()
    frame = UI.Adopt(CreateFrame("Frame", "GHOSTRollFrame", UIParent, "BasicFrameTemplateWithInset"))
    frame:SetSize(WIDTH, 300)
    frame:SetFrameStrata("HIGH")
    frame:SetClampedToScreen(true)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        savePlace()
    end)
    local at = ns.char and ns.char.rollAt
    if at then
        frame:SetPoint(at[1], UIParent, at[2], at[3], at[4])
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 300, 60)
    end
    frame.title = frame:CreateFontString(nil, "OVERLAY", UI.Font("GameFontHighlight"))
    frame.title:SetPoint("TOP", 0, -5)
    frame.title:SetPoint("LEFT", 30, 0)
    frame.title:SetPoint("RIGHT", -50, 0)
    frame.title:SetWordWrap(false)
    frame.title:SetText("Loot roll")
    local body = CreateFrame("Frame", nil, frame)
    body:SetAllPoints()
    frame.body = body
    local fill = body:CreateTexture(nil, "BACKGROUND", nil, 7)
    fill:SetPoint("TOPLEFT", 4, -24)
    fill:SetPoint("BOTTOMRIGHT", -4, 4)
    UI.Paint(fill, "bg")
    frame.close = function()
        local s = Roll().session
        local id = s and s.id
        local running = s and not s.award and Roll():TimeLeft() > 0
        if running and frame.foldedFor ~= id then
            frame.foldedFor = id
        else
            frame.closedFor = id
        end
        redraw()
    end
    frame.minimize = function()
        local s = Roll().session
        frame.foldedFor = s and s.id
        redraw()
    end
    if type(frame.CloseButton) == "table" then frame.CloseButton:SetScript("OnClick", frame.close) end
    local mini = CreateFrame("Button", nil, frame)
    mini:SetSize(20, 18)
    if type(frame.CloseButton) == "table" then
        mini:SetPoint("RIGHT", frame.CloseButton, "LEFT", 2, 0)
    else
        mini:SetPoint("TOPRIGHT", -24, -2)
    end
    local dash = mini:CreateFontString(nil, "OVERLAY", UI.Font("GameFontHighlight"))
    dash:SetPoint("CENTER", 0, 3)
    dash:SetText("_")
    local miniHl = mini:CreateTexture(nil, "HIGHLIGHT")
    miniHl:SetAllPoints()
    miniHl:SetTexture(HOVER)
    mini:SetScript("OnClick", frame.minimize)
    mini:SetScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:SetText("Minimize")
        GameTooltip:Show()
    end)
    mini:SetScript("OnLeave", GameTooltip_Hide)
    frame.mini = mini
    local bar = CreateFrame("Button", nil, frame)
    bar:SetPoint("TOPLEFT", 4, -2)
    bar:SetPoint("TOPRIGHT", -48, -2)
    bar:SetHeight(20)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", function() frame:StartMoving() end)
    bar:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        savePlace()
    end)
    bar:SetScript("OnClick", function()
        if frame.foldedFor then
            frame.foldedFor = nil
            redraw()
        end
    end)
    bar:SetScript("OnEnter", function(self)
        if not frame.foldedFor then return end
        ns.TipOwner(self)
        GameTooltip:SetText("Click to show the roll")
        GameTooltip:Show()
    end)
    bar:SetScript("OnLeave", GameTooltip_Hide)

    local iconButton = CreateFrame("Button", nil, body)
    iconButton:SetSize(36, 36)
    iconButton:SetPoint("TOPLEFT", 14, -32)
    frame.icon = iconButton:CreateTexture(nil, "ARTWORK")
    frame.icon:SetAllPoints()
    iconButton:SetScript("OnEnter", function(self)
        local s = Roll().session
        if not s or not s.link then return end
        ns.TipOwner(self)
        GameTooltip:SetHyperlink(s.link)
        GameTooltip:Show()
    end)
    iconButton:SetScript("OnLeave", GameTooltip_Hide)
    frame.name = UI:Text(body, "GameFontNormal")
    frame.name:SetPoint("TOPLEFT", iconButton, "TOPRIGHT", 8, -1)
    frame.owned = UI:Text(body, "GameFontHighlightSmall")
    frame.owned:SetPoint("TOPRIGHT", -14, -33)
    frame.name:SetPoint("RIGHT", frame.owned, "LEFT", -6, 0)
    frame.name:SetWordWrap(false)
    frame.sub = UI:Text(body, "GameFontHighlightSmall")
    frame.sub:SetPoint("TOPLEFT", frame.name, "BOTTOMLEFT", 0, -4)
    frame.sub:SetPoint("RIGHT", -14, 0)
    frame.sub:SetWordWrap(false)

    frame.buttons = CreateFrame("Frame", nil, body)
    frame.buttons:SetHeight(24)
    frame.buttons:SetPoint("TOPLEFT", iconButton, "BOTTOMLEFT", 0, -10)
    frame.buttons:SetPoint("RIGHT", -14, 0)
    local bw = (WIDTH - 28 - 12) / 3
    local ms = UI:Button(frame.buttons, "MS", bw, function() Roll():Answer("ms") end)
    ms:SetPoint("LEFT")
    local os = UI:Button(frame.buttons, "OS", bw, function() Roll():Answer("os") end)
    os:SetPoint("LEFT", ms, "RIGHT", 6, 0)
    local pass = UI:Button(frame.buttons, "Pass", bw, function() Roll():Answer("pass") end)
    frame.passButton = pass
    pass:SetPoint("LEFT", os, "RIGHT", 6, 0)
    frame.rollButtons = { ms, os }
    frame.bidBox = UI:EditBox(frame.buttons, nil, bw, true)
    frame.bidBox:SetPoint("LEFT", 4, 0)
    frame.bidBox:SetMaxLetters(6)
    local function bid()
        if Roll():Bid(tonumber(frame.bidBox:GetText())) then frame.bidBox:SetText("") end
        frame.bidBox:ClearFocus()
    end
    frame.bidBox:SetScript("OnEnterPressed", bid)
    frame.bidButton = UI:Button(frame.buttons, "Bid", bw, bid)
    frame.bidButton:SetPoint("LEFT", ms, "RIGHT", 6, 0)
    frame.status = UI:Text(body, "GameFontNormal")
    frame.status:SetPoint("LEFT", frame.buttons, "LEFT", 2, 0)
    frame.status:SetPoint("RIGHT", frame.buttons, "RIGHT")

    frame.count = UI:Text(body, "GameFontDisableSmall")
    frame.count:SetPoint("TOPLEFT", frame.buttons, "BOTTOMLEFT", 2, -8)
    frame.rule = UI:Text(body, "GameFontDisableSmall")
    frame.rule:SetPoint("TOPRIGHT", frame.buttons, "BOTTOMRIGHT", 0, -8)
    frame.count:SetPoint("RIGHT", frame.rule, "LEFT", -8, 0)
    frame.count:SetJustifyH("LEFT")
    frame.count:SetWordWrap(false)

    local scroll = CreateFrame("ScrollFrame", nil, body, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", frame.count, "BOTTOMLEFT", -2, -4)
    scroll:SetPoint("RIGHT", -32, 0)
    scroll:SetHeight(VISIBLE_ROWS * ROW_HEIGHT)
    frame.scroll = scroll
    frame.list = CreateFrame("Frame", nil, scroll)
    frame.list:SetSize(WIDTH - 46, 1)
    scroll:SetScrollChild(frame.list)
    UI.AutoBar(scroll)
    frame.none = UI:Text(frame.list, "GameFontDisable", "No rolls yet")
    frame.none:SetPoint("TOPLEFT", 4, -2)

    frame.passed = UI:Text(body, "GameFontDisableSmall")
    frame.passed:SetPoint("TOPLEFT", scroll, "BOTTOMLEFT", 2, -4)
    frame.passed:SetPoint("RIGHT", -14, 0)
    frame.passed:SetWordWrap(false)

    frame.timer = CreateFrame("StatusBar", nil, body)
    frame.timer:SetHeight(8)
    frame.timer:SetPoint("TOPLEFT", frame.passed, "BOTTOMLEFT", -2, -6)
    frame.timer:SetPoint("RIGHT", -14, 0)
    frame.timer:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    frame.timer:SetStatusBarColor(1, 0.82, 0)
    frame.timer:SetMinMaxValues(0, 1)
    local timerBg = frame.timer:CreateTexture(nil, "BACKGROUND")
    timerBg:SetAllPoints()
    timerBg:SetColorTexture(0, 0, 0, 0.5)
    frame.hint = UI:Text(body, "GameFontDisableSmall", "/roll 100 for MS and /roll 99 for OS")
    frame.hint:SetPoint("TOPLEFT", frame.timer, "BOTTOMLEFT", 2, -6)

    frame.foot = body:CreateTexture(nil, "BACKGROUND", nil, 7)
    frame.foot:SetPoint("BOTTOMLEFT", 4, 4)
    frame.foot:SetPoint("BOTTOMRIGHT", -4, 4)
    frame.foot:SetHeight(22 + PAD * 2)
    UI.Paint(frame.foot, "th")
    frame.lm = CreateFrame("Frame", nil, body)
    frame.lm:SetHeight(22)
    frame.lm:SetPoint("BOTTOM", 0, 4 + PAD)
    local lw = 60
    local award = UI:Button(frame.lm, "Award", lw, function()
        if Roll():Tied() then Roll():TieBreak() else Roll():Award() end
    end)
    award:SetPoint("LEFT")
    frame.awardButton = award
    local de = UI:Button(frame.lm, "Disenchant", lw, function() Roll():Settle("de") end)
    de:SetPoint("LEFT", award, "RIGHT", 6, 0)
    local bank = UI:Button(frame.lm, "Bank", lw, function() Roll():Settle("bank") end)
    bank:SetPoint("LEFT", de, "RIGHT", 6, 0)
    local cancel = UI:Button(frame.lm, "Cancel roll", lw, function() Roll():Cancel() end)
    cancel:SetPoint("LEFT", bank, "RIGHT", 6, 0)
    frame.lmButtons = { award, de, bank }
    frame.lmRow = { award, de, bank, cancel }

    frame:SetScript("OnUpdate", function(self, elapsed)
        self.tick = (self.tick or 0) + elapsed
        if self.tick < 0.1 then return end
        self.tick = 0
        local s = Roll().session
        if not s then return end
        local left = Roll():TimeLeft()
        self.timer:SetValue(s.duration > 0 and left / s.duration or 0)
        self.timer:SetShown(not s.award)
    end)
    UI:ApplyFonts(frame)
    frame:Hide()
end

local function subLine(s)
    local _, _, _, _, _, _, _, _, equipLoc = GetItemInfo(s.link)
    local slot = equipLoc and equipLoc ~= "" and _G[equipLoc]
    slot = type(slot) == "string" and slot or nil
    if slot and s.boss then return slot .. " from " .. s.boss end
    return slot or (s.boss and ("From " .. s.boss)) or ""
end

local function ruleLine(s)
    if s.tie then return "Tiebreaker" end
    local reservers = 0
    for _ in pairs(s.res or {}) do reservers = reservers + 1 end
    if s.rule == "sr" and reservers > 0 then return "Reserved by " .. reservers end
    if s.rule == "sr" then return "Not reserved: MS > OS" .. (s.plusOne and " +1" or "") end
    return (RULES[s.rule] or s.rule) .. (s.plusOne and " +1" or "")
end

refresh = function()
    local s = Roll().session
    if not s then
        if frame then frame:Hide() end
        return
    end
    if not frame then build() end
    if frame.foldedFor and frame.foldedFor ~= s.id then frame.foldedFor = nil end
    if frame.closedFor and frame.closedFor ~= s.id then frame.closedFor = nil end
    if frame.closedFor == s.id or (s.award and frame.foldedFor == s.id) then
        frame:Hide()
        return
    end
    if s.award and frame.awardedFor ~= s.id and C_Timer then
        frame.awardedFor = s.id
        local id = s.id
        C_Timer.After(AWARD_LINGER, function()
            local now = Roll().session
            if frame and now and now.id == id and now.award then
                frame.closedFor = id
                frame:Hide()
            end
        end)
    end

    local name, _, quality, _, _, _, _, _, _, icon = GetItemInfo(s.link)
    frame.icon:SetTexture(icon or (GetItemIcon and GetItemIcon(s.item)) or QUESTION)
    frame.name:SetText(name or s.link:match("%[(.-)%]") or ("Item " .. tostring(s.item)))
    local r, g, b = 1, 1, 1
    if quality and GetItemQualityColor then r, g, b = GetItemQualityColor(quality) end
    frame.name:SetTextColor(r, g, b)
    frame.sub:SetText(subLine(s))
    frame.rule:SetText(ruleLine(s))
    local owned = s.item and GetItemCount and GetItemCount(s.item, true) > 0
    frame.owned:SetText(owned and (UI.Good() .. "Owned|r") or "")

    local ranked = Roll():Ranked()
    local mine, myRank
    for i, entry in ipairs(ranked) do
        if entry.key == me() then mine, myRank = entry, i end
    end
    local passedMe = s.passed[me()]
    if s.award then
        local a = s.award
        local text
        if a.how == "de" then
            text = "Disenchanted"
        elseif a.how == "bank" then
            text = "To the guild bank"
        else
            text = "Won by " .. UI.ColoredName(a.to) .. (a.roll and (" with " .. a.roll) or "")
        end
        frame.status:SetText(text)
    elseif mine then
        frame.status:SetText("Rank " .. myRank .. " of " .. #ranked .. " with " .. mine.roll .. " on " ..
            (s.tie and "the tiebreaker" or (mine.spec == "ms" and "MS" or "OS")))
    elseif passedMe then
        frame.status:SetText("Passed")
    end
    local dkp = s.rule == "dkp"
    local reserved = s.rule == "sr" and next(s.res or {}) ~= nil
    local reserver = reserved and s.res[me()]
    local watching = reserved and not reserver and not s.award
    if watching then frame.status:SetText((s.tie and "Tie between " or "Reserved by ") .. reserverNames(s)) end
    for _, rb in ipairs(frame.rollButtons) do rb:SetShown(not dkp and (not reserved or reserver)) end
    frame.rollButtons[1]:SetText(s.tie and "Roll 100" or (reserved and "Reserve roll" or "MS"))
    frame.rollButtons[2]:SetShown(not dkp and not reserved)
    frame.passButton:SetShown(not reserved or reserver)
    frame.bidBox:SetShown(dkp)
    frame.bidButton:SetShown(dkp)
    if dkp and mine and not s.award then
        frame.status:SetText("Rank " .. myRank .. " of " .. #ranked .. " with a bid of " .. mine.bid)
    end
    local review = s.ended and not s.award
    if review then frame.status:SetText(awaiting(s, ranked)) end
    local answered = s.award or review or passedMe or (mine and not dkp) or watching
    frame.buttons:SetShown(not answered)
    frame.status:SetShown(answered and true or false)

    local passedNames = {}
    for key in pairs(s.passed) do passedNames[#passedNames + 1] = UI.MemberName(key) end
    table.sort(passedNames)
    local group = Roll():Group()
    local size = 0
    for _ in pairs(s.tie and s.res or group) do size = size + 1 end
    local waiting = math.max(0, size - #ranked - #passedNames)
    frame.count:SetText(#ranked .. (#ranked == 1 and " roll" or " rolls") .. " and " .. waiting .. " to answer")
    frame.passed:SetText(#passedNames > 0 and ("Passed: " .. people(passedNames)) or "")

    for i, entry in ipairs(ranked) do
        local rw = row(i)
        rw.key = entry.key
        UI.HoverTint(rw.hl, entry.key)
        rw.rank:SetText(i)
        rw.name:SetText(UI.ColoredName(entry.key))
        rw.spec:SetText(not s.tie and SPEC[entry.spec] or "")
        rw.plus:SetText(s.plusOne and entry.count > 0 and ("+" .. entry.count) or "")
        local won = s.award and s.award.to == entry.key
        rw.roll:SetText((won and ("|T" .. UI.ICON_YES .. ":12|t ") or "") .. entry.roll)
        local again = s.again[entry.key]
        rw.again:SetText(again and (UI.Hex("warn") .. "rolled " .. (again.n + 1) .. "x|r")
            or (not s.award and s.item and owns(entry.key, s.item) and "owns it") or "")
        rw.lit:SetShown(entry.key == me())
        rw:Show()
    end
    for i = #ranked + 1, #rows do rows[i]:Hide() end
    frame.list:SetHeight(math.max(1, #ranked * ROW_HEIGHT))
    frame.none:SetShown(#ranked == 0)
    frame.scroll:UpdateBar()

    local runs = s.lm == me()
    local tied = runs and Roll():Tied()
    frame.awardButton:SetText(tied and "Tiebreaker" or "Award")
    frame:SetWidth(WIDTH)
    frame.lm:SetShown(runs)
    frame.foot:SetShown(runs)
    if runs then
        local total = 0
        for _, button in ipairs(frame.lmRow) do total = total + (button:GetWidth() or 0) end
        local wide = total + 6 * (#frame.lmRow - 1)
        frame.lm:SetWidth(wide)
        frame:SetWidth(math.max(WIDTH, wide + PAD * 2))
    end
    for _, button in ipairs(frame.lmButtons) do button:SetEnabled(not s.award) end
    local ready = tied or (#ranked > 0 and (not s.ended or Roll():Winner() ~= nil))
    frame.awardButton:SetEnabled(not s.award and ready and true or false)
    local last = s.ignored[#s.ignored]
    local again = not (runs and last and last.late) and againLine(s)
    if again then
        frame.hint:SetText(again)
    elseif runs and last then
        local warn = UI.Hex("warn")
        frame.hint:SetText(warn .. "Ignored:|r " .. UI.ColoredName(last.key) .. warn .. " " .. last.roll .. " (" ..
            last.low .. "-" .. last.high .. ")|r")
    else
        frame.hint:SetText(hintText(s, reserved))
    end
    local folded = frame.foldedFor == s.id
    frame.body:SetShown(not folded)
    frame.mini:SetShown(not folded)
    local title = folded and ("Loot roll for " .. (name or "item")) or "Loot roll"
    frame.title:SetText(title .. (s.test and " (test)" or ""))
    frame:SetHeight(folded and FOLDED_HEIGHT or (runs and LM_HEIGHT or PLAIN_HEIGHT))
    frame:Show()
end

local owner = {}
ns.RegisterCallback(owner, "ROLL_CHANGED", function() refresh() end)
ns.RegisterCallback(owner, "ROLL_REVIEW", function(_, s)
    if not s or s.lm ~= me() then return end
    if frame then frame.foldedFor, frame.closedFor = nil, nil end
    redraw()
end)
ns.RegisterCallback(owner, "LOOK_CHANGED", function() if frame then UI:ApplyFonts(frame) end end)
