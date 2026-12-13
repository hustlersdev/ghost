-- The roll window shows a loot roll to every raider with GHOST, against the screen so it appears whether the main
-- window is open or not. It carries the item with its slot, boss and rule, three buttons to answer, a live list
-- of the rolls ranked by the rule with the passes below it, and a timer bar. After answering, the buttons give way
-- to the player's own roll and rank, and once the loot master awards the item the window shows who won. The loot
-- master also sees Award, Disenchant, Bank and Cancel roll, and can right-click a row to award the item to that
-- player. The close button closes the window until the next drop, or minimizes it while the roll still runs; the
-- minimize button beside it folds it to its title bar, and a click on the bar opens it.

local ADDON, ns = ...
local GetItemInfo = ns.GetItemInfo
local GetItemIcon = ns.GetItemIcon
local GetItemQualityColor = ns.GetItemQualityColor
local GetItemCount = ns.GetItemCount
local UI = ns.UI

local WIDTH = 340
local FOLDED_HEIGHT = 26
local ROW_HEIGHT = 16
local VISIBLE_ROWS = 8
local HOVER = "Interface\\FriendsFrame\\UI-FriendsFrame-HighlightBar-Blue"
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local RULES = { msos = "MS > OS", dkp = "DKP", sr = "Soft reserve" }
local SPEC = { ms = "MS", os = "OS", sr = "SR" }

local frame, rows = nil, {}
local refresh

local function Roll() return ns.Roll end
local function me() return ns:PlayerKey() end

-- A pick-up player is not on the guild roster, so a name the roster lacks takes its colour from the group.
local function classColor(key)
    local m = ns.Roster and ns.Roster:Get(key)
    if not m and UnitClass then
        local _, token = UnitClass((key:gsub("%-.*$", "")))
        local c = token and RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
        if c then return c.r, c.g, c.b end
    end
    return UI.ClassColor(key)
end

local function savePlace()
    ns.char = ns.char or {}
    local point, _, relPoint, x, y = frame:GetPoint(1)
    ns.char.rollAt = { point, relPoint, x, y }
end

-- The hint under the timer says how to answer under the drop's rule.
local function hintText(s, reserved)
    if s.rule == "dkp" then return "Type a bid, Enter" end
    if reserved then return "Reservers roll 100" end
    return "/roll 100 main spec, /roll 99 off spec"
end

local function reserverNames(s)
    local names = {}
    for key in pairs(s.res or {}) do names[#names + 1] = UI.MemberName(key) end
    table.sort(names)
    return table.concat(names, ", ")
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
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetTexture(HOVER)
    hl:SetBlendMode("ADD")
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
    r:RegisterForClicks("RightButtonUp")
    r:SetScript("OnClick", function(self)
        local s = Roll().session
        if not s or s.award or s.lm ~= me() or not self.key then return end
        UI:Menu(self, {
            { UI.MemberName(self.key), nil, title = true },
            { "Award to " .. UI.MemberName(self.key), function() Roll():Award(self.key) end },
        })
    end)
    rows[i] = r
    return r
end

local function build()
    frame = CreateFrame("Frame", "GHOSTRollFrame", UIParent, "BasicFrameTemplateWithInset")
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
    frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    frame.title:SetPoint("TOP", 0, -5)
    frame.title:SetPoint("LEFT", 30, 0)
    frame.title:SetPoint("RIGHT", -50, 0)
    frame.title:SetWordWrap(false)
    frame.title:SetText("Loot roll")
    -- Everything under the title bar sits in the body, so folding the window is hiding the body.
    local body = CreateFrame("Frame", nil, frame)
    body:SetAllPoints()
    frame.body = body
    local fill = body:CreateTexture(nil, "BACKGROUND", nil, 7)
    fill:SetPoint("TOPLEFT", 4, -24)
    fill:SetPoint("BOTTOMRIGHT", -4, 4)
    UI.Paint(fill, "bg")
    -- The close button closes the window until the next drop, except while the roll is still running, when it
    -- minimizes it to its title bar instead so the roll is not lost; a close on that bar closes it. The minimize
    -- button beside it folds the window at any time, and a click on the bar opens it again.
    frame.close = function()
        local s = Roll().session
        local id = s and s.id
        local running = s and not s.award and Roll():TimeLeft() > 0
        if running and frame.foldedFor ~= id then
            frame.foldedFor = id
        else
            frame.closedFor = id
        end
        refresh()
    end
    frame.minimize = function()
        local s = Roll().session
        frame.foldedFor = s and s.id
        refresh()
    end
    if type(frame.CloseButton) == "table" then frame.CloseButton:SetScript("OnClick", frame.close) end
    local mini = CreateFrame("Button", nil, frame)
    mini:SetSize(20, 18)
    if type(frame.CloseButton) == "table" then
        mini:SetPoint("RIGHT", frame.CloseButton, "LEFT", 2, 0)
    else
        mini:SetPoint("TOPRIGHT", -24, -2)
    end
    local dash = mini:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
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
            refresh()
        end
    end)
    bar:SetScript("OnEnter", function(self)
        if not frame.foldedFor then return end
        ns.TipOwner(self)
        GameTooltip:SetText("Click, show the roll")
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
    frame.name:SetPoint("RIGHT", -14, 0)
    frame.name:SetWordWrap(false)
    frame.sub = UI:Text(body, "GameFontHighlightSmall")
    frame.sub:SetPoint("TOPLEFT", frame.name, "BOTTOMLEFT", 0, -4)
    frame.sub:SetPoint("RIGHT", -14, 0)
    frame.sub:SetWordWrap(false)

    -- The answer buttons, and the line that takes their place once answered.
    frame.buttons = CreateFrame("Frame", nil, body)
    frame.buttons:SetHeight(24)
    frame.buttons:SetPoint("TOPLEFT", iconButton, "BOTTOMLEFT", 0, -10)
    frame.buttons:SetPoint("RIGHT", -14, 0)
    local bw = (WIDTH - 28 - 12) / 3
    local ms = UI:Button(frame.buttons, "Main spec", bw, function() Roll():Answer("ms") end)
    ms:SetPoint("LEFT")
    local os = UI:Button(frame.buttons, "Off spec", bw, function() Roll():Answer("os") end)
    os:SetPoint("LEFT", ms, "RIGHT", 6, 0)
    local pass = UI:Button(frame.buttons, "Pass", bw, function() Roll():Answer("pass") end)
    frame.passButton = pass
    pass:SetPoint("LEFT", os, "RIGHT", 6, 0)
    -- Under DKP the first two buttons give way to a bid box, and the player can raise a bid until the clock runs out.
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
    frame.count:SetPoint("RIGHT", -14, 0)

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

    -- The timer bar runs down to the end of the roll.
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
    frame.hint = UI:Text(body, "GameFontDisableSmall", "/roll 100 main spec, /roll 99 off spec")
    frame.hint:SetPoint("TOPLEFT", frame.timer, "BOTTOMLEFT", 2, -6)

    -- The loot master's own row of buttons.
    frame.lm = CreateFrame("Frame", nil, body)
    frame.lm:SetHeight(22)
    frame.lm:SetPoint("TOPLEFT", frame.hint, "BOTTOMLEFT", -2, -8)
    frame.lm:SetPoint("RIGHT", -14, 0)
    local lw = 60
    local award = UI:Button(frame.lm, "Award", lw, function() Roll():Award() end)
    award:SetPoint("LEFT")
    frame.awardButton = award
    local de = UI:Button(frame.lm, "Disenchant", lw, function() Roll():Settle("de") end)
    de:SetPoint("LEFT", award, "RIGHT", 6, 0)
    local bank = UI:Button(frame.lm, "Bank", lw, function() Roll():Settle("bank") end)
    bank:SetPoint("LEFT", de, "RIGHT", 6, 0)
    local cancel = UI:Button(frame.lm, "Cancel roll", lw, function() Roll():Cancel() end)
    cancel:SetPoint("LEFT", bank, "RIGHT", 6, 0)
    frame.lmButtons = { award, de, bank }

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
    local parts = {}
    local _, _, _, _, _, _, _, _, equipLoc = GetItemInfo(s.link)
    local slot = equipLoc and equipLoc ~= "" and _G[equipLoc]
    if type(slot) == "string" then parts[#parts + 1] = slot end
    if s.boss then parts[#parts + 1] = s.boss end
    local reservers = 0
    for _ in pairs(s.res or {}) do reservers = reservers + 1 end
    if s.rule == "sr" and reservers > 0 then
        parts[#parts + 1] = "Reserved, " .. reservers
    elseif s.rule == "sr" then
        parts[#parts + 1] = "Not reserved, MS > OS" .. (s.plusOne and " +1" or "")
    else
        parts[#parts + 1] = (RULES[s.rule] or s.rule) .. (s.plusOne and " +1" or "")
    end
    if s.item and GetItemCount and GetItemCount(s.item, true) > 0 then parts[#parts + 1] = UI.Good() .. "Owned|r" end
    return table.concat(parts, ", ")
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
    -- A closed roll, or a folded one that has been awarded, has nothing left to show.
    if frame.closedFor == s.id or (s.award and frame.foldedFor == s.id) then
        frame:Hide()
        return
    end

    local name, _, quality, _, _, _, _, _, _, icon = GetItemInfo(s.link)
    frame.icon:SetTexture(icon or (GetItemIcon and GetItemIcon(s.item)) or QUESTION)
    frame.name:SetText(name or s.link:match("%[(.-)%]") or ("Item " .. tostring(s.item)))
    local r, g, b = 1, 1, 1
    if quality and GetItemQualityColor then r, g, b = GetItemQualityColor(quality) end
    frame.name:SetTextColor(r, g, b)
    frame.sub:SetText(subLine(s))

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
            text = "Won by " .. UI.MemberName(a.to) .. (a.roll and (", " .. a.roll) or "")
        end
        frame.status:SetText(text)
    elseif mine then
        frame.status:SetText((mine.spec == "ms" and "Main spec" or "Off spec") .. ", " .. mine.roll .. ", Rank " ..
            myRank .. " of " .. #ranked)
    elseif passedMe then
        frame.status:SetText("Passed")
    end
    local dkp = s.rule == "dkp"
    -- A reserved item is rolled by its reservers only: they get Reserve roll and Pass, everyone else just watches.
    local reserved = s.rule == "sr" and next(s.res or {}) ~= nil
    local reserver = reserved and s.res[me()]
    local watching = reserved and not reserver and not s.award
    if watching then frame.status:SetText("Reserved by " .. reserverNames(s)) end
    for _, rb in ipairs(frame.rollButtons) do rb:SetShown(not dkp and (not reserved or reserver)) end
    frame.rollButtons[1]:SetText(reserved and "Reserve roll" or "Main spec")
    frame.rollButtons[2]:SetShown(not dkp and not reserved)
    frame.passButton:SetShown(not reserved or reserver)
    frame.bidBox:SetShown(dkp)
    frame.bidButton:SetShown(dkp)
    if dkp and mine and not s.award then
        frame.status:SetText("Bid " .. mine.bid .. ", Rank " .. myRank .. " of " .. #ranked)
    end
    local answered = s.award or passedMe or (mine and not dkp) or watching
    frame.buttons:SetShown(not answered)
    frame.status:SetShown(answered and true or false)

    local passedNames = {}
    for key in pairs(s.passed) do passedNames[#passedNames + 1] = UI.MemberName(key) end
    table.sort(passedNames)
    local group = Roll():Group()
    local size = 0
    for _ in pairs(group) do size = size + 1 end
    local waiting = math.max(0, size - #ranked - #passedNames)
    frame.count:SetText(#ranked .. (#ranked == 1 and " roll" or " rolls") .. ", " .. waiting .. " to answer")
    frame.passed:SetText(#passedNames > 0 and ("Passed, " .. table.concat(passedNames, ", ")) or "")

    for i, entry in ipairs(ranked) do
        local rw = row(i)
        rw.key = entry.key
        rw.rank:SetText(i)
        rw.name:SetText(UI.MemberName(entry.key))
        rw.name:SetTextColor(classColor(entry.key))
        rw.spec:SetText(SPEC[entry.spec] or "")
        rw.plus:SetText(s.plusOne and entry.count > 0 and ("+" .. entry.count) or "")
        local won = s.award and s.award.to == entry.key
        rw.roll:SetText((won and ("|T" .. UI.ICON_YES .. ":12|t ") or "") .. entry.roll)
        rw.lit:SetShown(entry.key == me())
        rw:Show()
    end
    for i = #ranked + 1, #rows do rows[i]:Hide() end
    frame.list:SetHeight(math.max(1, #ranked * ROW_HEIGHT))
    frame.none:SetShown(#ranked == 0)
    frame.scroll:UpdateBar()

    local runs = s.lm == me()
    frame.lm:SetShown(runs)
    for _, button in ipairs(frame.lmButtons) do button:SetEnabled(not s.award) end
    -- Rolls outside the two ranges and second rolls are shown to the loot master only.
    if runs and #s.ignored > 0 then
        local last = s.ignored[#s.ignored]
        frame.hint:SetText(UI.Hex("warn") .. "Ignored, " .. UI.MemberName(last.key) .. " " .. last.roll .. " (" ..
            last.low .. "-" .. last.high .. ")|r")
    else
        frame.hint:SetText(hintText(s, reserved))
    end
    -- Folded, only the title bar shows, naming the item so the roll is not lost from sight.
    local folded = frame.foldedFor == s.id
    frame.body:SetShown(not folded)
    frame.mini:SetShown(not folded)
    frame.title:SetText((folded and ("Loot roll, " .. (name or "item")) or "Loot roll") .. (s.test and ", test" or ""))
    frame:SetHeight(folded and FOLDED_HEIGHT or (runs and 330 or 300))
    frame:Show()
end

local owner = {}
ns.RegisterCallback(owner, "ROLL_CHANGED", function() refresh() end)
ns.RegisterCallback(owner, "LOOK_CHANGED", function() if frame then UI:ApplyFonts(frame) end end)
