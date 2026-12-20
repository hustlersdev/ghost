local ADDON, ns = ...
local UI = ns.UI

local FIELDS = { { "strat", "Strategy" }, { "assign", "Assignments" }, { "note", "Notes" } }
local LABEL_HEIGHT = 18
local EDIT_HEIGHT = 120
local BAR_HEIGHT = 26
local GAP = 8
local MAX_LETTERS = 1000
local MAX_CHAT = 250
local MAX_LINES = 12

local function Ledger() return ns.Ledger end
local function Pad() return ns.Scratchpad end

function UI.Strategy(teamId, key)
    local note = Pad():Plan(teamId, key)
    local out = {}
    if not note then return out, nil end
    for _, f in ipairs(FIELDS) do
        local text, by, at = Pad():PlanText(note, f[1])
        out[f[1]] = text
        if by and at > (out.at or -1) then out.by, out.at = by, at end
    end
    return out, note
end

local function char()
    ns.char = ns.char or {}
    return ns.char
end

function UI.StrategyKey(raid, boss) return raid .. "|" .. boss end

local FILL_DAYS = 7

function UI.StrategyTeams(size)
    local L, me = Ledger(), ns:PlayerKey()
    local fills = L:FillTeams(me, L:Now() - FILL_DAYS * L.DAY)
    local out = {}
    for id, team in pairs(L:State().teams or {}) do
        local slotted = team.leader == me or team.officers[me] or team.members[me]
        local fits = not size or not team.size or team.size == size
        if fits and (slotted or fills[id] or L:MayEditStrategy(id, me)) then out[#out + 1] = { id, team.name or id } end
    end
    table.sort(out, function(a, b) return a[2] < b[2] end)
    return out
end

function UI.StrategyTeam(size)
    local teams = Ledger():State().teams or {}
    local me = ns:PlayerKey()
    local list = UI.StrategyTeams(size)
    local picked = char().stratTeam
    for _, t in ipairs(list) do
        if t[1] == picked then return picked end
    end
    for _, t in ipairs(list) do
        local team = teams[t[1]]
        if team.leader == me or team.officers[me] or team.members[me] then return t[1] end
    end
    return list[1] and list[1][1] or nil
end

function UI.SetStrategyTeam(id) char().stratTeam = id end

function UI.HasStrategy(teamId, key)
    local s, note = UI.Strategy(teamId, key)
    return s.strat ~= nil or s.assign ~= nil or s.note ~= nil or (note ~= nil and #note.strokes > 0)
end

local function escape(text) return (text:gsub("|", "||")) end

local function mentionRank(m, team)
    local key = m.key
    if team and (team.leader == key or team.officers[key] or team.members[key]) then return 3 end
    if not Ledger():MainOf(key) and not m.mainKey then return 2 end
    return 1
end

function UI.StrategyColour(text, teamId, links)
    local byName = {}
    if ns.Roster then
        local team = teamId and (Ledger():State().teams or {})[teamId]
        local best = {}
        for _, m in ipairs(ns.Roster:GetMembers()) do
            local first = (m.name or m.key):match("^[^%s%-]+")
            if first and #first >= 3 then
                first = first:lower()
                local rank = mentionRank(m, team)
                local cur = best[first]
                if not cur or rank > cur or (rank == cur and m.key < byName[first]) then
                    best[first], byName[first] = rank, m.key
                end
            end
        end
    end
    return (escape(text):gsub("[^%s%p]+", function(word)
        local key = byName[word:lower()]
        local m = key and ns.Roster:Get(key)
        local c = m and m.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[m.class]
        if not c then return nil end
        local coloured = string.format("|cff%02x%02x%02x%s|r", c.r * 255, c.g * 255, c.b * 255, word)
        return links and UI.NameLink(key, coloured) or coloured
    end))
end

function UI.AssignmentLines(boss, text)
    local out = {}
    for line in (text or ""):gmatch("[^\r\n]+") do
        line = strtrim(line)
        if line ~= "" and #out < MAX_LINES then
            if #out == 0 then line = boss .. ": " .. line end
            out[#out + 1] = line:sub(1, MAX_CHAT)
        end
    end
    return out
end

local function multiBox(parent)
    local holder = CreateFrame("Frame", nil, parent)
    UI.Card(holder)
    local scroll = CreateFrame("ScrollFrame", nil, holder, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 4, -4)
    scroll:SetPoint("BOTTOMRIGHT", -24, 4)
    local box = CreateFrame("EditBox", nil, scroll)
    box:SetMultiLine(true)
    box:SetAutoFocus(false)
    box:SetFontObject(UI.Font("GameFontHighlight"))
    box:SetMaxLetters(MAX_LETTERS)
    box:SetWidth(100)
    box:SetScript("OnEscapePressed", box.ClearFocus)
    scroll:SetScrollChild(box)
    scroll:HookScript("OnSizeChanged", function(_, w) box:SetWidth(math.max(20, w)) end)
    holder:EnableMouse(true)
    holder:SetScript("OnMouseDown", function() box:SetFocus() end)
    UI.AutoBar(scroll)
    holder.box = box
    return holder
end

UI.StrategyBox = multiBox

function UI.NewStrategyPanel(parent, onResize)
    local p = CreateFrame("Frame", nil, parent)
    p.cols = {}
    for i, f in ipairs(FIELDS) do
        local col = CreateFrame("Frame", nil, p)
        col.label = UI:Text(col, "GameFontNormalSmall", f[2])
        col.label:SetPoint("TOPLEFT", 2, 0)
        UI.Accent(col.label)
        col.text = UI:Text(col, "GameFontHighlight")
        col.text:SetPoint("TOPLEFT", 2, -LABEL_HEIGHT)
        col.text:SetPoint("RIGHT", -2, 0)
        col.text:SetJustifyH("LEFT")
        col.text:SetJustifyV("TOP")
        col.text:SetWordWrap(true)
        col.edit = multiBox(col)
        col.edit:SetPoint("TOPLEFT", 0, -LABEL_HEIGHT)
        col.edit:SetPoint("RIGHT")
        col.edit:SetHeight(EDIT_HEIGHT)
        col.field = f[1]
        UI.NameLinks(col)
        p.cols[i] = col
    end
    p.by = UI:Text(p, "GameFontDisableSmall")
    UI.NameLinks(p)
    p.by:SetPoint("BOTTOMLEFT", 2, 6)
    p.save = UI:Button(p, "Save", 70)
    p.save:SetPoint("BOTTOMRIGHT", 0, 2)
    p.cancel = UI:Button(p, "Cancel", 70)
    p.cancel:SetPoint("RIGHT", p.save, "LEFT", -6, 0)
    p.edit = UI:Button(p, "Edit", 70)
    p.edit:SetPoint("BOTTOMRIGHT", 0, 2)
    p.post = UI:Button(p, "Post to raid chat", 130)
    p.draw = UI:Button(p, "Open in Scratchpad", 140)

    local function layout()
        local w = p:GetWidth() or 0
        local colW = math.max(60, (w - GAP * (#FIELDS - 1)) / #FIELDS)
        for i, col in ipairs(p.cols) do
            col:ClearAllPoints()
            col:SetPoint("TOPLEFT", (i - 1) * (colW + GAP), 0)
            col:SetWidth(colW)
            col:SetHeight(1)
            col.text:SetWidth(colW - 4)
        end
    end
    p:SetScript("OnSizeChanged", function(_, w)
        layout()
        local wide = math.floor((w or 0) + 0.5)
        if wide == p.laidWidth then return end
        p.laidWidth = wide
        if p.team and not p.editing and onResize then onResize() end
    end)

    function p:Height()
        local body
        if self.editing then
            body = EDIT_HEIGHT
        else
            body = 20
            for _, col in ipairs(self.cols) do body = math.max(body, (col.text:GetStringHeight() or 0) + 4) end
        end
        return LABEL_HEIGHT + body + GAP + BAR_HEIGHT
    end

    local function show()
        local s = UI.Strategy(p.team, p.key)
        local editing = p.editing
        for _, col in ipairs(p.cols) do
            local text = s[col.field]
            col.text:SetShown(not editing)
            col.edit:SetShown(editing)
            if text then
                col.text:SetText(UI.StrategyColour(text, p.team, true))
                UI.Tint(col.text, "body")
            else
                col.text:SetText("Nothing yet")
                UI.Tint(col.text, "dim")
            end
        end
        local may = Ledger():MayEditStrategy(p.team)
        p.edit:SetShown(may and not editing)
        p.save:SetShown(editing)
        p.cancel:SetShown(editing)
        local note = Pad():Plan(p.team, p.key)
        p.draw:ClearAllPoints()
        if may then
            p.draw:SetPoint("RIGHT", editing and p.cancel or p.edit, "LEFT", -6, 0)
        else
            p.draw:SetPoint("BOTTOMRIGHT", 0, 2)
        end
        p.draw:SetShown(not editing and (may or note ~= nil))
        p.post:ClearAllPoints()
        p.post:SetPoint("RIGHT", p.draw, "LEFT", -6, 0)
        p.post:SetShown(not editing and may and s.assign ~= nil and IsInRaid ~= nil and IsInRaid() or false)
        p.by:SetText(s.by and ("Saved by " .. UI.ColoredName(s.by) .. " on " .. UI.LogTime(s.at)) or "")
    end

    function p:Fill(teamId, key, bossName)
        if self.team ~= teamId or self.key ~= key then self.editing = false end
        self.team, self.key, self.bossName = teamId, key, bossName
        layout()
        show()
        return self:Height()
    end

    local function setEditing(on)
        p.editing = on
        if on then
            local s = UI.Strategy(p.team, p.key)
            p.opened = {}
            for _, col in ipairs(p.cols) do
                p.opened[col.field] = s[col.field] or ""
                col.edit.box:SetText(p.opened[col.field])
            end
        else
            for _, col in ipairs(p.cols) do col.edit.box:ClearFocus() end
        end
        show()
        if onResize then onResize() end
    end
    p.edit:SetScript("OnClick", function() setEditing(true) end)
    p.cancel:SetScript("OnClick", function() setEditing(false) end)
    p.save:SetScript("OnClick", function()
        local s = UI.Strategy(p.team, p.key)
        local note
        for _, col in ipairs(p.cols) do
            local text = strtrim(col.edit.box:GetText() or "")
            local was = p.opened and p.opened[col.field]
            if text ~= (s[col.field] or "") and text ~= (was and strtrim(was)) then
                note = note or Pad():Plan(p.team, p.key, true)
                Pad():SetPlanText(note, col.field, text)
            end
        end
        setEditing(false)
    end)
    p.draw:SetScript("OnClick", function()
        local note = Pad():Plan(p.team, p.key, true)
        if note and UI.OpenNote then UI:OpenNote(note.id) end
    end)
    p.post:SetScript("OnClick", function()
        local s = UI.Strategy(p.team, p.key)
        for _, line in ipairs(UI.AssignmentLines(p.bossName or "", s.assign)) do ns.Comm:Say(line, "RAID") end
    end)
    UI:ApplyFonts(p)
    return p
end
