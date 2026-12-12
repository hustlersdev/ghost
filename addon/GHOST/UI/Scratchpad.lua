-- The Scratchpad page lists the notes on the left, in folding groups for notes pushed to the player's teams,
-- notes shared with the guild, the player's own and the ones they hid. The picked note fills the rest: its header
-- with sharing, pushing, pinning and the grid, the board, and under it the tray of tools.
--
-- A note is drawn the same way on the board and in a pinned floater: each stroke as short line pieces, labels as
-- text, and markers as the game's raid icons, all scaled from the 0 to 1000 board to the frame's size.

local ADDON, ns = ...
local UI = ns.UI

local COLORS = { { 1, 1, 1 }, { 1, 0.25, 0.25 }, { 1, 0.6, 0.1 }, { 1, 0.9, 0.2 }, { 0.3, 0.9, 0.3 },
    { 0.3, 0.6, 1 }, { 0.75, 0.4, 1 }, { 0.1, 0.1, 0.1 } }
local SIZES = { 10, 14, 20, 28 }
local SIZE_NAMES = { "Small", "Medium", "Large", "Huge" }
local MARK = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_"
local ROW_HEIGHT = 18

local function Pad() return ns.Scratchpad end
local function me() return ns:PlayerKey() end

local function charStore(field, default)
    ns.char = ns.char or {}
    if ns.char[field] == nil then ns.char[field] = default end
    return ns.char[field]
end

------------------------------------------------------------------------------------------------------------
-- Drawing a note into any frame
------------------------------------------------------------------------------------------------------------

-- A canvas keeps pools of line pieces, labels and markers, and draws a note into its frame at its size.
local function canvas(frame)
    local c = { frame = frame, lines = {}, labels = {}, marks = {}, grid = {} }
    local function piece(i)
        local l = c.lines[i]
        if not l then
            l = frame.CreateLine and frame:CreateLine(nil, "ARTWORK")
            if l and l.SetStartPoint then
                l:SetThickness(2)
            else
                l = frame:CreateTexture(nil, "ARTWORK")
                l:SetSize(3, 3)
            end
            c.lines[i] = l
        end
        return l
    end
    c.piece = piece
    -- Place sets one piece from a to b, or a dot at b where the client has no line objects.
    function c:Place(l, ax, ay, bx, by, col)
        l:SetColorTexture(col[1], col[2], col[3], 1)
        l:ClearAllPoints()
        if l.SetStartPoint then
            l:SetStartPoint("TOPLEFT", frame, ax, -ay)
            l:SetEndPoint("TOPLEFT", frame, bx, -by)
        else
            l:SetPoint("CENTER", frame, "TOPLEFT", bx, -by)
        end
        l:Show()
    end
    -- Live is a stroke still under the pen, drawn after the saved ones so a sync mid-stroke does not hide it.
    function c:Draw(note, gridPx, live)
        local w, h = frame:GetWidth() or 0, frame:GetHeight() or 0
        local sx, sy = w / 1000, h / 1000
        local n = 0
        local strokes = note and note.strokes or {}
        for i = 1, #strokes + (live and 1 or 0) do
            local s = strokes[i] or live
            local p, col = s.p, COLORS[s.c] or COLORS[1]
            if #p == 2 then
                n = n + 1
                self:Place(piece(n), p[1] * sx, p[2] * sy, p[1] * sx + 1, p[2] * sy, col)
            end
            for j = 3, #p - 1, 2 do
                n = n + 1
                self:Place(piece(n), p[j - 2] * sx, p[j - 1] * sy, p[j] * sx, p[j + 1] * sy, col)
            end
        end
        for i = n + 1, #self.lines do self.lines[i]:Hide() end
        self.used = n
        local scale = math.max(0.5, math.min(1.5, h / 400))
        for i, lab in ipairs(note and note.labels or {}) do
            local fs = self.labels[i]
            if not fs then
                fs = frame:CreateFontString(nil, "OVERLAY")
                self.labels[i] = fs
            end
            fs:SetFont(STANDARD_TEXT_FONT, (SIZES[lab.s] or 14) * scale, "OUTLINE")
            local col = COLORS[lab.c] or COLORS[1]
            fs:SetTextColor(col[1], col[2], col[3])
            fs:ClearAllPoints()
            fs:SetPoint("LEFT", frame, "TOPLEFT", lab.x * sx, -lab.y * sy)
            fs:SetText(lab.t)
            fs:Show()
        end
        for i = #(note and note.labels or {}) + 1, #self.labels do self.labels[i]:Hide() end
        for i = 1, 8 do
            local m = note and note.marks[i]
            local t = self.marks[i]
            if m and not t then
                t = frame:CreateTexture(nil, "OVERLAY")
                t:SetTexture(MARK .. i)
                self.marks[i] = t
            end
            if t then
                t:SetShown(m ~= nil)
                if m then
                    local size = math.max(12, 24 * scale)
                    t:SetSize(size, size)
                    t:ClearAllPoints()
                    t:SetPoint("CENTER", frame, "TOPLEFT", m.x * sx, -m.y * sy)
                end
            end
        end
        -- Grid lines sit behind everything, spaced in pixels.
        local g = 0
        if gridPx and gridPx >= 8 then
            for x = gridPx, w - 1, gridPx do
                g = g + 1
                local t = self.grid[g] or frame:CreateTexture(nil, "BACKGROUND", nil, 1)
                self.grid[g] = t
                t:SetColorTexture(1, 1, 1, 0.06)
                t:ClearAllPoints()
                t:SetPoint("TOPLEFT", x, 0)
                t:SetPoint("BOTTOMLEFT", x, 0)
                t:SetWidth(1)
                t:Show()
            end
            for y = gridPx, h - 1, gridPx do
                g = g + 1
                local t = self.grid[g] or frame:CreateTexture(nil, "BACKGROUND", nil, 1)
                self.grid[g] = t
                t:SetColorTexture(1, 1, 1, 0.06)
                t:ClearAllPoints()
                t:SetPoint("TOPLEFT", 0, -y)
                t:SetPoint("TOPRIGHT", 0, -y)
                t:SetHeight(1)
                t:Show()
            end
        end
        for i = g + 1, #self.grid do self.grid[i]:Hide() end
    end
    return c
end

------------------------------------------------------------------------------------------------------------
-- Pinned notes
------------------------------------------------------------------------------------------------------------

local pinned = {}

local function pins() return charStore("pins", {}) end

local function drawPinned(id)
    local f = pinned[id]
    local note = Pad():Get(id)
    if not f then return end
    if not note or not pins()[id] then
        f:Want(false)
        return
    end
    f.title:SetText(note.title)
    -- A pinned note starts see-through, so only its drawing shows over the game. Pins from before kept 70.
    local pin = pins()[id]
    if not pin.clear then
        if pin.op == 70 then pin.op = 0 end
        pin.clear = true
    end
    f.opacity = (pin.op or 0) / 100
    -- The note's name over the drawing can be hidden, note by note, so only the drawing shows.
    f.title:SetShown(not pin.noTitle)
    f:Want(true)
    f.canvas:Draw(note)
end

function UI:PinNote(id, on)
    if on then
        pins()[id] = pins()[id] or { op = 0, clear = true }
        if not pinned[id] then
            local f = UI:Floater("n_" .. id, "Note", 260, 200, function() UI:PinNote(id, false) end)
            f.canvas = canvas(f.body)
            f:EnableResize(160, 120, 1200, 900)
            f:SetScript("OnSizeChanged", function() drawPinned(id) end)
            pinned[id] = f
        end
    else
        pins()[id] = nil
    end
    drawPinned(id)
    ns:Fire("SCRATCH_CHANGED", id)
end

-- ShowPinTitle shows or hides a pinned note's title on screen, remembered with the pin.
function UI:ShowPinTitle(id, on)
    local pin = pins()[id]
    if not pin then return end
    pin.noTitle = not on or nil
    drawPinned(id)
    ns:Fire("SCRATCH_CHANGED", id)
end

------------------------------------------------------------------------------------------------------------
-- The page
------------------------------------------------------------------------------------------------------------

local page, list, board, boardCanvas, header, tray, planSide
local pick
local query = ""
local tool, color, size, sticker = "pen", 1, 2, nil
local refresh
local drawing

local GROUPS = { { "plans", "Team plans" }, { "received", "Received notes" }, { "shared", "Shared with the guild" },
    { "mine", "My notes" },
    { "hidden", "Hidden" } }

local function current()
    return pick and Pad():Get(pick) or nil
end

local function editable()
    return Pad():MayEdit(current())
end

local function teamName(id)
    local team = id and ns.Ledger:State().teams[id]
    return team and team.name or "Team"
end

local function noteMenu(row, note)
    local items = { { note.title, nil, title = true } }
    items[#items + 1] = { pins()[note.id] and "Unpin" or "Pin to screen",
        function() UI:PinNote(note.id, not pins()[note.id]) end }
    if pins()[note.id] then
        items[#items + 1] = { "Title on screen", function() UI:ShowPinTitle(note.id, pins()[note.id].noTitle) end,
            toggle = function() return pins()[note.id] ~= nil and not pins()[note.id].noTitle end }
    end
    if not Pad():IsMine(note) and not note.plan then
        local hidden = charStore("hiddenNotes", {})[note.id]
        items[#items + 1] = { hidden and "Show" or "Hide", function() Pad():Hide(note, not hidden) end }
        items[#items + 1] = { "Make a copy", function()
            pick = Pad():Copy(note).id
            refresh()
        end }
    end
    if not note.plan and (Pad():IsMine(note) or (ns.Ledger:IsOfficerKey(me()) and (note.share or note.team))) then
        items[#items + 1] = { "Delete", function()
            UI:Confirm("Delete note", "Delete " .. note.title .. "?|nIt is gone for everyone it was shared with.",
                "Delete note", function() Pad():Delete(note) end)
        end }
    end
    UI:Menu(row, items)
end

local function fillList()
    local lists = Pad():Lists()
    local y = 0
    list.rows = list.rows or {}
    list.bars = list.bars or {}
    local r = 0
    for gi, g in ipairs(GROUPS) do
        local notes = {}
        for _, n in ipairs(lists[g[1]]) do
            local text = (n.title .. " " .. (n.plan and teamName(n.team) or UI.MemberName(n.owner))):lower()
            if query == "" or text:find(query, 1, true) then notes[#notes + 1] = n end
        end
        local bar = list.bars[gi]
        if not bar then
            bar = UI:SectionBar(list.content, g[2], "pad." .. g[1], function() refresh() end)
            bar:SetWidth(196)
            list.bars[gi] = bar
        end
        bar.right:SetText(#notes)
        bar:SetShown(#notes > 0 or g[1] == "mine")
        if bar:IsShown() then
            bar:ClearAllPoints()
            bar:SetPoint("TOPLEFT", 0, -y)
            y = y + 24
            if not bar:IsFolded() then
                for _, note in ipairs(notes) do
                    r = r + 1
                    local row = list.rows[r]
                    if not row then
                        row = CreateFrame("Button", nil, list.content)
                        row:SetSize(196, ROW_HEIGHT)
                        row.sel = row:CreateTexture(nil, "BACKGROUND")
                        row.sel:SetAllPoints()
                        row.sel:SetColorTexture(1, 0.82, 0, 0.12)
                        local hl = row:CreateTexture(nil, "HIGHLIGHT")
                        hl:SetAllPoints()
                        hl:SetColorTexture(1, 1, 1, 0.05)
                        row.text = UI:Text(row, "GameFontHighlightSmall")
                        row.text:SetPoint("LEFT", 8, 0)
                        row.text:SetPoint("RIGHT", -4, 0)
                        row.text:SetJustifyH("LEFT")
                        row.text:SetWordWrap(false)
                        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
                        list.rows[r] = row
                    end
                    row:SetScript("OnClick", function(self, button)
                        if button == "RightButton" then return noteMenu(self, note) end
                        pick = note.id
                        refresh()
                    end)
                    row:ClearAllPoints()
                    row:SetPoint("TOPLEFT", 0, -y)
                    y = y + ROW_HEIGHT
                    local who = note.plan and teamName(note.team)
                        or note.owner ~= me() and UI.MemberName(note.owner) or nil
                    row.text:SetText((pins()[note.id] and "|cffffd100•|r " or "") .. note.title ..
                        (who and (" |cff808080" .. who .. "|r") or ""))
                    row.sel:SetShown(pick == note.id)
                    row:Show()
                end
            end
            y = y + 4
        end
    end
    for i = r + 1, #list.rows do list.rows[i]:Hide() end
    list:Fit(y)
end

-- A team's plan shows its texts beside the board; they are edited on the Raids page.
local function fillPlan()
    local n = current()
    local plan = n and n.plan and true or false
    planSide:SetShown(plan)
    board:SetPoint("BOTTOMRIGHT", plan and planSide or tray, plan and "BOTTOMLEFT" or "TOPRIGHT", plan and -6 or 0,
        plan and 0 or 4)
    if not plan then return end
    for _, col in ipairs(planSide.cols) do
        local text = Pad():PlanText(n, col.field)
        col.text:SetText(text and UI.StrategyColour(text) or "Nothing yet")
        UI.Tint(col.text, text and "body" or "dim")
    end
    planSide.title:SetText(teamName(n.team))
end

local function fillHeader()
    local n = current()
    local own = n and Pad():IsMine(n)
    header.title:SetShown(own)
    header.titleText:SetShown(n ~= nil and not own)
    if n then
        if own and not header.title:HasFocus() then header.title:SetText(n.title) end
        header.titleText:SetText(n.title .. ", " .. (n.plan and teamName(n.team) or UI.MemberName(n.owner)))
    end
    local mayShare = own and ns.Ledger:Allowed("sharenotes")
    header.share:SetShown(mayShare)
    header.share:SetChecked(n and n.share == "guild" or false)
    header.shareLabel:SetShown(mayShare)
    local mayPush = own and ns.Ledger:Allowed("pushnotes")
    if own and not mayPush then
        for id in pairs(ns.Ledger:State().teams) do
            if (ns.Ledger:TeamRole(id) == "leader" or ns.Ledger:TeamRole(id) == "officer") then mayPush = true end
        end
    end
    header.push:SetShown(mayPush and true or false)
    header.pushLabel:SetShown(mayPush and true or false)
    if mayPush then header.push:SetValue(n.team or "none") end
    header.pin:SetShown(n ~= nil)
    header.pin:SetText(n and pins()[n.id] and "Unpin" or "Pin")
    local pin = n and pins()[n.id]
    header.op:SetShown(pin ~= nil)
    header.opLabel:SetShown(pin ~= nil)
    header.opBox:SetShown(pin ~= nil)
    header.showTitle:SetShown(pin ~= nil)
    header.showTitleLabel:SetShown(pin ~= nil)
    header.showTitle:SetChecked(pin ~= nil and not pin.noTitle)
    if pin then
        header.op:SetValue(pin.op or 0)
        if not header.opBox:HasFocus() then header.opBox:SetText(tostring(pin.op or 0)) end
    end
end

-- With no note open, or one the player may not change, the tools stay off.
local function fillTray()
    local own = current() ~= nil and editable() and true or false
    tray.tools:SetEnabled(own)
    tray.tools:SetSelected(not sticker and tool or nil)
    for i, b in ipairs(tray.colors) do
        b.lit:SetShown(color == i)
        b:SetEnabled(own)
    end
    local n = current()
    for i, b in ipairs(tray.stickers) do
        b:SetEnabled(own and true or false)
        b.lit:SetShown(sticker == i)
        b.placed:SetShown(n and n.marks[i] ~= nil or false)
    end
    tray.text:SetShown(tool == "text" and own and true or false)
    tray.size:SetShown(tool == "text" and own and true or false)
    for _, b in ipairs({ tray.clear, tray.undo, tray.wipe }) do b:SetEnabled(own and true or false) end
end

refresh = function()
    if not page or not page:IsVisible() then return end
    local lists = Pad():Lists()
    if not current() then
        pick = (lists.mine[1] or lists.plans[1] or lists.received[1] or lists.shared[1] or {}).id
    end
    fillList()
    fillHeader()
    fillPlan()
    fillTray()
    local grid = charStore("padGrid", { on = false, px = 32 })
    header.grid:SetChecked(grid.on)
    boardCanvas:Draw(current(), grid.on and grid.px or nil,
        drawing and drawing.p and { p = drawing.p, c = color } or nil)
    board.none:SetShown(current() == nil)
end

-- Board points come from the cursor, scaled to the 0 to 1000 board.
local function cursorPoint()
    local x, y = GetCursorPosition()
    local s = board:GetEffectiveScale()
    local left, top = board:GetLeft() or 0, board:GetTop() or 0
    local w, h = board:GetWidth(), board:GetHeight()
    if w == 0 or h == 0 then return 0, 0 end
    return math.floor((x / s - left) / w * 1000 + 0.5), math.floor((top - y / s) / h * 1000 + 0.5)
end

local function onBoardDown(_, button)
    local note = current()
    if button ~= "LeftButton" or not editable() then return end
    local x, y = cursorPoint()
    if sticker then
        Pad():Mark(note, sticker, x, y)
        sticker = nil
    elseif tool == "text" then
        local text = strtrim(tray.text:GetText() or "")
        if text == "" then
            tray.text:SetFocus()
            return
        end
        Pad():AddLabel(note, x, y, text, size, color)
        tray.text:SetText("")
        tray.text:ClearFocus()
    elseif tool == "erase" then
        drawing = { erase = true }
        Pad():Erase(note, x, y, 25)
    else
        drawing = { p = { x, y } }
    end
end

local function onBoardUp()
    local d = drawing
    drawing = nil
    if d and d.p and current() then Pad():AddStroke(current(), color, d.p) end
    if d and d.erased and current() then Pad():Save(current()) end
    refresh()
end

-- While the pen is down each move of a few units adds a point and a line piece, drawn straight away.
local function onBoardUpdate()
    if not drawing then return end
    local x, y = cursorPoint()
    if drawing.erase then
        if Pad():Erase(current(), x, y, 25, true) then
            drawing.erased = true
            boardCanvas:Draw(current())
        end
        return
    end
    local p = drawing.p
    local lx, ly = p[#p - 1], p[#p]
    if (x - lx) ^ 2 + (y - ly) ^ 2 < 16 then return end
    p[#p + 1], p[#p + 2] = x, y
    local w, h = board:GetWidth(), board:GetHeight()
    boardCanvas.used = (boardCanvas.used or 0) + 1
    boardCanvas:Place(boardCanvas.piece(boardCanvas.used), lx * w / 1000, ly * h / 1000, x * w / 1000, y * h / 1000,
        COLORS[color])
end

local function build(container)
    page = container
    local newButton = UI:Button(page.toolbar, "New note", 100, function()
        pick = Pad():New("Note").id
        refresh()
    end)
    local search = UI:CreateSearchBox(page, "Search notes", function(text)
        query = text
        refresh()
    end)
    newButton:SetPoint("LEFT", search, "RIGHT", 10, 0)
    -- One switch locks or unlocks every widget and pinned note, the same one as Settings > Widgets.
    local lockLabel = UI:Text(page.toolbar, "GameFontHighlightSmall", "Lock widgets")
    lockLabel:SetPoint("RIGHT", -10, 0)
    local lockAll = CreateFrame("CheckButton", nil, page.toolbar, "UICheckButtonTemplate")
    lockAll:SetSize(22, 22)
    lockAll:SetPoint("RIGHT", lockLabel, "LEFT", -2, 0)
    lockAll:SetScript("OnClick", function(self) UI:LockFloaters(self:GetChecked() and true or false) end)
    lockAll:HookScript("OnShow", function(self) self:SetChecked(UI:FloatersLocked()) end)
    lockAll:SetChecked(UI:FloatersLocked())
    page.lockAll = lockAll
    -- The on-screen widgets can be switched here as well as in Settings > Widgets.
    local widgets = UI:FlatButton(page.toolbar, "Widgets", 80, function(self)
        local items = { { "On screen", nil, title = true } }
        for _, def in ipairs(UI.SCREEN_WIDGETS or {}) do
            items[#items + 1] = { def.label, function() UI:SetWidget(def.key, not UI.WidgetOn(def.key)) end,
                toggle = function() return UI.WidgetOn(def.key) end }
        end
        UI:Menu(self, items)
    end)
    widgets:SetPoint("RIGHT", lockAll, "LEFT", -12, 0)

    -- The note list is a side column that folds into a strip like the others.
    local listCol = CreateFrame("Frame", nil, page)
    listCol:SetPoint("TOPLEFT", 4, -4)
    listCol:SetPoint("BOTTOMLEFT", 4, 4)
    listCol:SetWidth(218)
    list = UI:Scroll(listCol, 196)
    list:SetPoint("TOPLEFT")
    list:SetPoint("BOTTOMLEFT")
    list:SetWidth(200)
    UI:FoldColumn(listCol, { key = "notes.list", label = "Notes", width = 218, hide = { list } })

    header = CreateFrame("Frame", nil, page)
    header:SetPoint("TOPLEFT", listCol, "TOPRIGHT", 10, 0)
    header:SetPoint("RIGHT", -4, 0)
    header:SetHeight(26)
    header.title = UI:EditBox(header, nil, 180)
    header.title:SetMaxLetters(40)
    header.title:SetPoint("LEFT", 4, 0)
    -- A rename is kept on Enter and when the box loses focus, so clicking away never loses it.
    local function rename(self)
        local n = current()
        if n and editable() and self:GetText() ~= "" and self:GetText() ~= n.title then
            n.title = self:GetText()
            Pad():Save(n)
        end
    end
    header.title:SetScript("OnEnterPressed", function(self)
        rename(self)
        self:ClearFocus()
    end)
    header.title:SetScript("OnEditFocusLost", rename)
    header.titleText = UI:Text(header, "GameFontNormal")
    header.titleText:SetPoint("LEFT", 4, 0)
    header.share = CreateFrame("CheckButton", nil, header, "UICheckButtonTemplate")
    header.share:SetSize(22, 22)
    header.share:SetPoint("LEFT", header.title, "RIGHT", 8, 0)
    header.share:SetScript("OnClick", function(self)
        if current() then Pad():Share(current(), self:GetChecked()) end
    end)
    header.shareLabel = UI:Text(header, "GameFontHighlightSmall", "Shared")
    header.shareLabel:SetPoint("LEFT", header.share, "RIGHT", 0, 0)
    header.push = UI:Dropdown(header, 104, function()
        local out = { { "none", "No team" } }
        for id, team in pairs(ns.Ledger:State().teams) do
            local role = ns.Ledger:TeamRole(id)
            if ns.Ledger:IsOfficerKey(me()) or role == "leader" or role == "officer" then
                out[#out + 1] = { id, team.name }
            end
        end
        return out
    end, function(v)
        if current() then Pad():Push(current(), v ~= "none" and v or nil) end
    end)
    header.pushLabel = UI:Text(header, "GameFontHighlightSmall", "Push to")
    header.pushLabel:SetPoint("LEFT", header.shareLabel, "RIGHT", 10, 0)
    header.push:SetPoint("LEFT", header.pushLabel, "RIGHT", 4, 0)
    header.pin = UI:Button(header, "Pin", 60, function()
        if current() then UI:PinNote(current().id, not pins()[current().id]) end
    end)
    header.pin:SetHeight(22)
    header.pin:SetPoint("LEFT", header.push, "RIGHT", 8, 0)
    -- Visibility of the pinned note: the slider and the number box follow each other.
    local op = CreateFrame("Slider", nil, header)
    op:SetSize(56, 14)
    op:SetOrientation("HORIZONTAL")
    op:SetMinMaxValues(0, 100)
    op:SetValueStep(5)
    op:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
    local track = op:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT")
    track:SetPoint("RIGHT")
    track:SetHeight(4)
    track:SetColorTexture(1, 1, 1, 0.2)
    header.opLabel = UI:Text(header, "GameFontHighlightSmall", "Opacity")
    header.opLabel:SetPoint("LEFT", header.pin, "RIGHT", 10, 0)
    op:SetPoint("LEFT", header.opLabel, "RIGHT", 4, 0)
    header.op = op
    header.opBox = UI:EditBox(header, nil, 34, true)
    header.opBox:SetMaxLetters(3)
    header.opBox:SetPoint("LEFT", op, "RIGHT", 6, 0)
    local function setOpacity(v)
        local n = current()
        local pin = n and pins()[n.id]
        if not pin then return end
        pin.op = math.max(0, math.min(100, math.floor(v / 5 + 0.5) * 5))
        drawPinned(n.id)
    end
    op:SetScript("OnValueChanged", function(_, v, user)
        if user == false then return end
        setOpacity(v)
        if not header.opBox:HasFocus() then header.opBox:SetText(tostring(math.floor(v + 0.5))) end
    end)
    header.opBox:SetScript("OnEnterPressed", function(self)
        local v = tonumber(self:GetText())
        if v then
            setOpacity(v)
            op:SetValue(math.max(0, math.min(100, v)))
        end
        self:ClearFocus()
    end)
    -- Whether the pinned note shows its title over the drawing.
    header.showTitle = CreateFrame("CheckButton", nil, header, "UICheckButtonTemplate")
    header.showTitle:SetSize(22, 22)
    header.showTitle:SetPoint("LEFT", header.opBox, "RIGHT", 8, 0)
    header.showTitle:SetScript("OnClick", function(self)
        if current() then UI:ShowPinTitle(current().id, self:GetChecked()) end
    end)
    header.showTitleLabel = UI:Text(header, "GameFontHighlightSmall", "Title")
    header.showTitleLabel:SetPoint("LEFT", header.showTitle, "RIGHT", 0, 0)
    header.grid = CreateFrame("CheckButton", nil, header, "UICheckButtonTemplate")
    header.grid:SetSize(22, 22)
    header.grid:SetPoint("RIGHT", -60, 0)
    header.grid:SetScript("OnClick", function(self)
        charStore("padGrid", { on = false, px = 32 }).on = self:GetChecked() and true or false
        refresh()
    end)
    local gridLabel = UI:Text(header, "GameFontHighlightSmall", "Grid")
    gridLabel:SetPoint("RIGHT", header.grid, "LEFT", -2, 0)
    local gridPx = UI:EditBox(header, nil, 34, true)
    gridPx:SetMaxLetters(3)
    gridPx:SetPoint("LEFT", header.grid, "RIGHT", 4, 0)
    gridPx:SetText(tostring(charStore("padGrid", { on = false, px = 32 }).px))
    gridPx:SetScript("OnEnterPressed", function(self)
        local v = tonumber(self:GetText())
        if v then charStore("padGrid", { on = false, px = 32 }).px = math.max(8, math.min(200, v)) end
        self:ClearFocus()
        refresh()
    end)

    tray = CreateFrame("Frame", nil, page)
    tray:SetPoint("BOTTOMLEFT", list, "BOTTOMRIGHT", 26, 0)
    tray:SetPoint("BOTTOMRIGHT", -4, 4)
    -- The tray is two rows, so nothing overlaps on a narrow window: the tools, colours and text on top with Undo
    -- and Erase all on the right, and the raid markers under them.
    tray:SetHeight(54)
    local trayBg = tray:CreateTexture(nil, "BACKGROUND")
    trayBg:SetAllPoints()
    trayBg:SetColorTexture(0, 0, 0, 0.4)
    -- Pen, Text and Eraser are one choice, a segment with the tool in hand lit.
    tray.tools = UI:Segment(tray, 170, { { "pen", "Pen" }, { "text", "Text" }, { "erase", "Eraser" } }, function(v)
        tool, sticker = v, nil
        refresh()
        -- Picking Text puts the cursor straight in its box.
        if tool == "text" and tray.text:IsShown() then tray.text:SetFocus() end
    end)
    tray.tools:SetPoint("TOPLEFT", 4, -3)
    local last = tray.tools
    tray.colors = {}
    for i, col in ipairs(COLORS) do
        local b = CreateFrame("Button", nil, tray)
        b:SetSize(16, 16)
        b:SetPoint("LEFT", last, "RIGHT", i == 1 and 8 or 2, 0)
        local sw = b:CreateTexture(nil, "ARTWORK")
        sw:SetAllPoints()
        sw:SetColorTexture(col[1], col[2], col[3], 1)
        b.lit = b:CreateTexture(nil, "OVERLAY")
        b.lit:SetPoint("TOPLEFT", -2, 2)
        b.lit:SetPoint("BOTTOMRIGHT", 2, -2)
        b.lit:SetColorTexture(1, 0.82, 0, 0.5)
        b.lit:SetDrawLayer("BACKGROUND")
        b:SetScript("OnClick", function()
            color = i
            refresh()
        end)
        last = b
        tray.colors[i] = b
    end
    -- The text box is wide enough to read what is typed, says what it is for while empty, and Enter keeps the
    -- text ready to place. Parker, 2026-12-10.
    tray.text = UI:EditBox(tray, nil, 200)
    tray.text:SetMaxLetters(80)
    tray.text:SetPoint("LEFT", last, "RIGHT", 12, 0)
    tray.text:SetTextInsets(4, 4, 0, 0)
    UI.Hint(tray.text, "Type, then click the board")
    tray.size = UI:Dropdown(tray, 80, function()
        local out = {}
        for i, name in ipairs(SIZE_NAMES) do out[i] = { i, name } end
        return out
    end, function(v) size = v end)
    tray.size:SetValue(2)
    tray.size:SetPoint("LEFT", tray.text, "RIGHT", 4, 0)
    tray.stickers = {}
    -- The markers have the second row to themselves.
    local anchor = CreateFrame("Frame", nil, tray)
    anchor:SetSize(1, 1)
    anchor:SetPoint("BOTTOMLEFT", 2, 15)
    last = anchor
    for i = 1, 8 do
        local b = CreateFrame("Button", nil, tray)
        b:SetSize(20, 20)
        b:SetPoint("LEFT", last, "RIGHT", 2, 0)
        b:SetNormalTexture(MARK .. i)
        b.lit = b:CreateTexture(nil, "BACKGROUND")
        b.lit:SetPoint("TOPLEFT", -2, 2)
        b.lit:SetPoint("BOTTOMRIGHT", 2, -2)
        b.lit:SetColorTexture(1, 0.82, 0, 0.5)
        b.placed = b:CreateTexture(nil, "OVERLAY")
        b.placed:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 2, -1)
        b.placed:SetPoint("TOPRIGHT", b, "BOTTOMRIGHT", -2, -1)
        b.placed:SetHeight(2)
        b.placed:SetColorTexture(1, 0.82, 0, 1)
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b:SetScript("OnClick", function(_, button)
            if button == "RightButton" then
                if current() and editable() then Pad():Mark(current(), i, nil) end
            else
                sticker = sticker ~= i and i or nil
            end
            refresh()
        end)
        last = b
        tray.stickers[i] = b
    end
    tray.clear = UI:Button(tray, "Clear markers", 100, function()
        if current() then Pad():ClearMarks(current()) end
    end)
    tray.clear:SetHeight(22)
    tray.clear:SetPoint("LEFT", last, "RIGHT", 8, 0)
    tray.wipe = UI:Button(tray, "Erase all", 70, function()
        local n = current()
        if not n then return end
        UI:Confirm("Erase all", "Erase everything on " .. n.title .. "?|nEvery stroke, label and marker goes.",
            "Erase all",
            function() Pad():EraseAll(n) end)
    end)
    tray.wipe:SetHeight(22)
    tray.wipe:SetPoint("TOPRIGHT", -4, -4)
    tray.undo = UI:Button(tray, "Undo", 50, function()
        if current() then Pad():Undo(current()) end
    end)
    tray.undo:SetHeight(22)
    tray.undo:SetPoint("RIGHT", tray.wipe, "LEFT", -2, 0)

    board = CreateFrame("Button", nil, page)
    board:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -4)
    board:SetPoint("BOTTOMRIGHT", tray, "TOPRIGHT", 0, 4)
    board:SetClipsChildren(true)
    local boardBg = board:CreateTexture(nil, "BACKGROUND")
    boardBg:SetAllPoints()
    boardBg:SetColorTexture(0.03, 0.03, 0.03, 0.9)
    board.none = UI:Text(board, "GameFontDisable", "No note, New note to start")
    board.none:SetPoint("CENTER")
    board:RegisterForClicks("LeftButtonUp")
    board:SetScript("OnMouseDown", onBoardDown)
    board:SetScript("OnMouseUp", onBoardUp)
    board:SetScript("OnUpdate", onBoardUpdate)
    board:SetScript("OnSizeChanged", UI.Settled(function() refresh() end))
    boardCanvas = canvas(board)

    planSide = CreateFrame("Frame", nil, page)
    planSide:SetPoint("TOPRIGHT", header, "BOTTOMRIGHT", 0, -4)
    planSide:SetPoint("BOTTOMRIGHT", tray, "TOPRIGHT", 0, 4)
    planSide:SetWidth(240)
    UI.Card(planSide)
    planSide.title = UI:Text(planSide, "GameFontNormal")
    planSide.title:SetPoint("TOPLEFT", 8, -8)
    local raids = UI:FlatButton(planSide, "Edit on Raids", 100, function()
        local n = current()
        if n and n.plan and UI.OpenPlan then UI:OpenPlan(n.team, n.plan) end
    end)
    raids:SetPoint("TOPRIGHT", -6, -4)
    planSide.cols = {}
    local prev
    for i, f in ipairs({ { "strat", "Strategy" }, { "assign", "Assignments" }, { "note", "Notes" } }) do
        local col = {}
        col.field = f[1]
        col.label = UI:Text(planSide, "GameFontNormalSmall", f[2])
        UI.Accent(col.label)
        col.label:SetPoint("TOPLEFT", prev or planSide.title, "BOTTOMLEFT", 0, i == 1 and -12 or -10)
        col.text = UI:Text(planSide, "GameFontHighlightSmall")
        col.text:SetPoint("TOPLEFT", col.label, "BOTTOMLEFT", 0, -4)
        col.text:SetWidth(224)
        col.text:SetJustifyH("LEFT")
        col.text:SetWordWrap(true)
        prev = col.text
        planSide.cols[i] = col
    end
    UI:ApplyFonts(planSide)

    page:HookScript("OnShow", refresh)
    ns.RegisterCallback(page, "SCRATCH_CHANGED", function(_, id)
        if id and pinned[id] then drawPinned(id) end
        refresh()
    end)
    ns.RegisterCallback(page, "LEDGER_UPDATED", refresh)
    refresh()
end

UI:RegisterPage({ key = "scratchpad", label = "Scratchpad", order = 80, build = build })

-- OpenNote shows the Scratchpad on one note, as the Raids page does to draw on a team's plan.
function UI:OpenNote(id)
    pick = id
    self:ShowPage("scratchpad")
    if refresh then refresh() end
end

-- Pinned notes come back where they were at login, and a shared note's change redraws its pin even while the
-- page has never been opened.
local owner = {}
ns.RegisterCallback(owner, "SCRATCH_CHANGED", function(_, id) if id and pinned[id] then drawPinned(id) end end)
ns:On("PLAYER_LOGIN", function()
    if ns.char and ns.char.pinsLogin == false then return end
    for id in pairs(pins()) do UI:PinNote(id, true) end
end)

-- The two key bindings: open the Scratchpad, and show or hide every pinned note and widget.
BINDING_HEADER_GHOST = "GHOST"
BINDING_NAME_GHOST_SCRATCHPAD = "Open Scratchpad"
BINDING_NAME_GHOST_PINNED = "Pinned notes and widgets"
BINDING_NAME_GHOST_DEATHROLL = "Deathroll window"
function GHOST_ToggleScratchpad() UI:Toggle("scratchpad") end
function GHOST_TogglePinned() UI:ToggleFloaters() end
