-- The Games page holds deathroll, and /dr or /deathroll opens the same games in a window of their own that stands
-- over the game like the roll window. Both are one panel: Lobbies and Leaderboard tabs at the top, a list on the
-- left, and beside it the lobby, the new-lobby form or the picked player's record.

local ADDON, ns = ...
local UI = ns.UI

local CARD_HEIGHT = 78
local ROW_HEIGHT = 18
local STATE = { open = "Open", playing = "Mid-round", done = "Done", closed = "Closed" }
-- A lobby's state in its colour: open follows Colour-blind safe's yes, mid-round its in-between.
local function stateColour(state)
    if state == "open" then return UI.Good() end
    if state == "playing" then return UI.Mid() end
    if state == "done" then return UI.Hex("gold") end
    return UI.Hex("muted")
end

local panels = {}

local function DR() return ns.Deathroll end
local function me() return ns:PlayerKey() end

local function gold(copper)
    return math.floor((copper or 0) / 10000) .. "g"
end

local function stakeText(lobby)
    if lobby.norisk then return "No gold" end
    if lobby.kind == "duel" then return "Bet " .. gold(lobby.bet) end
    local pot = 0
    for _, v in pairs(lobby.paid or {}) do pot = pot + (tonumber(v) or 0) end
    return "Pot " .. gold(pot) .. ", buy-in " .. gold(lobby.bet)
end

local function nameOf(key)
    return UI.MemberName(key)
end

local function colorName(key)
    local r, g, b = UI.ClassColor(key)
    if not (ns.Roster and ns.Roster:Get(key)) and UnitClass then
        local _, token = UnitClass((key:gsub("%-.*$", "")))
        local c = token and RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
        if c then r, g, b = c.r, c.g, c.b end
    end
    return string.format("|cff%02x%02x%02x%s|r", r * 255, g * 255, b * 255, nameOf(key))
end

local function count(t)
    local n = 0
    for _ in pairs(t or {}) do n = n + 1 end
    return n
end

------------------------------------------------------------------------------------------------------------
-- One panel, used by the page and the window
------------------------------------------------------------------------------------------------------------

local function newPanel(parent)
    local P = { tab = "lobbies", pick = nil, cards = {}, seatRows = {}, rollRows = {}, boardRows = {} }
    panels[#panels + 1] = P

    P.left = CreateFrame("Frame", nil, parent)
    P.left:SetPoint("TOPLEFT", 4, -4)
    P.left:SetPoint("BOTTOMLEFT", 4, 4)
    P.left:SetWidth(220)
    local leftBg = P.left:CreateTexture(nil, "BACKGROUND")
    leftBg:SetAllPoints()
    leftBg:SetColorTexture(0, 0, 0, 0.3)
    P.right = CreateFrame("Frame", nil, parent)
    P.right:SetPoint("TOPLEFT", P.left, "TOPRIGHT", 8, 0)
    P.right:SetPoint("BOTTOMRIGHT", -4, 4)

    -- The list: lobby cards under New lobby, or the leaderboard.
    P.newButton = UI:Button(P.left, "New lobby", 200, function()
        P.pick = "new"
        P:Refresh()
    end)
    P.newButton:SetPoint("TOP", 0, -6)
    P.list = UI:Scroll(P.left, 196)
    P.list:SetPoint("TOPLEFT", 4, -34)
    P.list:SetPoint("BOTTOMRIGHT", -22, 4)
    P.list:EdgeToEdge(22, 4)
    P.list.none = UI:Text(P.list.content, "GameFontDisable", "No lobbies")
    P.list.none:SetPoint("TOPLEFT", 6, -4)

    -- The lobby: title and terms, seats and controls on the left, rolls on the right.
    local lobbyFrame = CreateFrame("Frame", nil, P.right)
    lobbyFrame:SetAllPoints()
    P.lobbyFrame = lobbyFrame
    P.title = UI:Text(lobbyFrame, "GameFontNormalLarge")
    P.title:SetPoint("TOPLEFT", 6, -4)
    P.terms = UI:Text(lobbyFrame, "GameFontHighlightSmall")
    P.terms:SetPoint("TOPLEFT", P.title, "BOTTOMLEFT", 0, -4)
    local seatsBar = UI:SectionBar(lobbyFrame, "Seats")
    seatsBar:SetPoint("TOPLEFT", P.terms, "BOTTOMLEFT", -6, -8)
    seatsBar:SetPoint("RIGHT", lobbyFrame, "CENTER", -4, 0)
    P.seatsBar = seatsBar
    P.seats = CreateFrame("Frame", nil, lobbyFrame)
    P.seats:SetPoint("TOPLEFT", seatsBar, "BOTTOMLEFT", 0, -2)
    P.seats:SetPoint("RIGHT", seatsBar, "RIGHT")
    P.seats:SetHeight(1)
    P.watchers = UI:Text(lobbyFrame, "GameFontDisableSmall")
    P.watchers:SetPoint("TOPLEFT", P.seats, "BOTTOMLEFT", 6, -4)
    P.watchers:SetPoint("RIGHT", seatsBar, "RIGHT")
    P.watchers:SetWordWrap(true)
    P.round = UI:Text(lobbyFrame, "GameFontNormal")
    P.round:SetPoint("TOPLEFT", P.watchers, "BOTTOMLEFT", 0, -10)
    P.round:SetPoint("RIGHT", seatsBar, "RIGHT")
    P.controls = CreateFrame("Frame", nil, lobbyFrame)
    P.controls:SetHeight(24)
    P.controls:SetPoint("TOPLEFT", P.round, "BOTTOMLEFT", -2, -8)
    P.controls:SetPoint("RIGHT", seatsBar, "RIGHT")
    P.buttons = {}
    for i = 1, 4 do
        local b = UI:Button(P.controls, "", 70)
        b:SetHeight(22)
        if i == 1 then b:SetPoint("LEFT") else b:SetPoint("LEFT", P.buttons[i - 1], "RIGHT", 4, 0) end
        P.buttons[i] = b
    end
    local rollsBar = UI:SectionBar(lobbyFrame, "Rolls")
    rollsBar:SetPoint("TOPLEFT", lobbyFrame, "TOP", 4, -44)
    rollsBar:SetPoint("RIGHT")
    P.rolls = UI:Scroll(lobbyFrame, 200)
    P.rolls:SetPoint("TOPLEFT", rollsBar, "BOTTOMLEFT", 0, -2)
    P.rolls:SetPoint("BOTTOMRIGHT", -22, 0)
    P.rolls:EdgeToEdge(22, 0)
    P.rolls.none = UI:Text(P.rolls.content, "GameFontDisable", "No rolls yet")
    P.rolls.none:SetPoint("TOPLEFT", 6, -4)

    -- The new-lobby form.
    local form = CreateFrame("Frame", nil, P.right)
    form:SetAllPoints()
    P.form = form
    -- The form is centred in the space beside the list, a little down from the top, so it does not sit in a corner.
    local fp = UI:Panel(form, "New lobby", 400)
    fp:SetPoint("TOP", 0, -24)
    local opts = { kind = "pot", norisk = false, bet = 5, mult = 1000, open = 1000, check = true, announce = true }
    local kindSeg = UI:Segment(nil, 200, { { "pot", "Deathpot" }, { "duel", "1v1" } }, function(v)
        opts.kind = v
        P.kindSeg:SetSelected(v)
    end)
    P.kindSeg = kindSeg
    kindSeg:SetSelected("pot")
    fp:AddRow("Game", kindSeg)
    local norisk = CreateFrame("CheckButton", nil, nil, "UICheckButtonTemplate")
    norisk:SetSize(24, 24)
    fp:AddRow("No-risk", norisk, "No gold, winner only")
    local bet = UI:EditBox(nil, nil, 60, true)
    bet:SetMaxLetters(5)
    bet:SetText("5")
    bet:SetScript("OnTextChanged", function(self) opts.bet = tonumber(self:GetText()) or 0 end)
    local betRow = fp:AddRow("Gold", bet, "Buy-in or bet")
    local mult = UI:EditBox(nil, nil, 60, true)
    mult:SetMaxLetters(5)
    mult:SetText("1000")
    mult:SetScript("OnTextChanged", function(self) opts.mult = tonumber(self:GetText()) or 1000 end)
    local multRow = fp:AddRow("Multiplier", mult, "Gold x multiplier, opening roll")
    local open = UI:EditBox(nil, nil, 60, true)
    open:SetMaxLetters(6)
    open:SetText("1000")
    open:SetScript("OnTextChanged", function(self) opts.open = tonumber(self:GetText()) or 1000 end)
    local openRow = fp:AddRow("Opening", open, "No-risk only")
    -- No-risk plays for no gold, so Gold and Multiplier grey out and the opening roll is typed instead; with gold at
    -- stake the opening roll comes from gold times multiplier and Opening greys out. Parker, 2026-12-10.
    local function usable(row, box, on)
        row:SetAlpha(on and 1 or 0.4)
        box:EnableMouse(on)
        box:EnableKeyboard(on)
        if not on then box:ClearFocus() end
    end
    local function applyRisk()
        usable(betRow, bet, not opts.norisk)
        usable(multRow, mult, not opts.norisk)
        usable(openRow, open, opts.norisk)
    end
    norisk:SetScript("OnClick", function(self)
        opts.norisk = self:GetChecked() and true or false
        applyRisk()
    end)
    applyRisk()
    local announce = CreateFrame("CheckButton", nil, nil, "UICheckButtonTemplate")
    announce:SetSize(24, 24)
    announce:SetChecked(true)
    announce:SetScript("OnClick", function(self) opts.announce = self:GetChecked() and true or false end)
    P.announceRow = fp:AddRow("Announce", announce)
    P.announceBox = announce
    local go = UI:Button(nil, "Open lobby", 120, function()
        local lobby = DR():Open(opts.kind, { norisk = opts.norisk, bet = math.floor((opts.bet or 0) * 10000),
            mult = opts.mult, open = opts.open, announce = opts.announce })
        if lobby then
            P.pick = lobby.id
            P:Refresh()
        end
    end)
    fp:AddRow("", go)

    -- The leaderboard and the picked player's record.
    local board = CreateFrame("Frame", nil, P.right)
    board:SetAllPoints()
    P.board = board
    P.recordTitle = UI:Text(board, "GameFontNormalLarge")
    P.recordTitle:SetPoint("TOPLEFT", 6, -4)
    P.record = UI:Text(board, "GameFontHighlight")
    P.record:SetPoint("TOPLEFT", P.recordTitle, "BOTTOMLEFT", 0, -8)
    P.record:SetPoint("RIGHT", -6, 0)
    P.record:SetJustifyH("LEFT")
    P.record:SetSpacing(3)
    local debtsBar = UI:SectionBar(board, "Open debts")
    debtsBar:SetPoint("TOPLEFT", P.record, "BOTTOMLEFT", -6, -12)
    debtsBar:SetPoint("RIGHT")
    P.debts = UI:Text(board, "GameFontHighlightSmall")
    P.debts:SetPoint("TOPLEFT", debtsBar, "BOTTOMLEFT", 6, -6)
    P.debts:SetPoint("RIGHT", -6, 0)
    P.debts:SetJustifyH("LEFT")
    P.debts:SetSpacing(3)
    local gamesBar = UI:SectionBar(board, "Games")
    gamesBar:SetPoint("TOPLEFT", P.debts, "BOTTOMLEFT", -6, -12)
    gamesBar:SetPoint("RIGHT")
    P.games = UI:Text(board, "GameFontHighlightSmall")
    P.games:SetPoint("TOPLEFT", gamesBar, "BOTTOMLEFT", 6, -6)
    P.games:SetPoint("RIGHT", -6, 0)
    P.games:SetJustifyH("LEFT")
    P.games:SetSpacing(3)
    P.sortBy = "net"

    function P:Refresh()
        if not parent:IsVisible() then return end
        if self.tab == "board" then return self:FillBoard() end
        self.board:Hide()
        self.newButton:Show()
        -- A closed lobby leaves the list; its results stay on the leaderboard.
        local lobbies = {}
        for _, lobby in ipairs(DR():List()) do
            if lobby.state ~= "closed" then lobbies[#lobbies + 1] = lobby end
        end
        local picked = DR().lobbies[self.pick or ""]
        if picked and picked.state == "closed" then self.pick = "new" end
        if self.pick ~= "new" and not DR().lobbies[self.pick or ""] then
            local mine = DR():Mine()
            self.pick = mine and mine.id or (lobbies[1] and lobbies[1].id) or "new"
        end
        self:FillCards(lobbies)
        local lobby = DR().lobbies[self.pick or ""]
        self.form:SetShown(self.pick == "new")
        self.lobbyFrame:SetShown(lobby ~= nil)
        if lobby then self:FillLobby(lobby) end
        if self.pick == "new" then
            local where = (IsInRaid and IsInRaid() and "raid chat") or (IsInGroup and IsInGroup() and "party chat")
            self.announceBox:SetShown(where ~= nil)
            self.announceRow.label:SetText(where and ("Announce, " .. where) or "Announce, in a party or raid")
        end
        DR():Watch(lobby)
    end

    -- Matches says whether a lobby has a host or seated player matching the search.
    function P:Matches(lobby)
        local q = self.query or ""
        if q == "" then return true end
        for _, k in ipairs(lobby.seats) do
            if nameOf(k):lower():find(q, 1, true) then return true end
        end
        return nameOf(lobby.host):lower():find(q, 1, true) ~= nil
    end

    function P:FillCards(all)
        local lobbies = {}
        for _, lobby in ipairs(all) do
            if self:Matches(lobby) then lobbies[#lobbies + 1] = lobby end
        end
        local y = 0
        for i, lobby in ipairs(lobbies) do
            local c = self.cards[i]
            if not c then
                c = CreateFrame("Button", nil, self.list.content)
                c:SetSize(190, CARD_HEIGHT)
                local bg = c:CreateTexture(nil, "BACKGROUND")
                bg:SetAllPoints()
                bg:SetColorTexture(0, 0, 0, 0.4)
                c.sel = c:CreateTexture(nil, "BORDER")
                c.sel:SetAllPoints()
                c.sel:SetColorTexture(1, 0.82, 0, 0.12)
                local hl = c:CreateTexture(nil, "HIGHLIGHT")
                hl:SetAllPoints()
                hl:SetColorTexture(1, 1, 1, 0.05)
                c.num = UI:Text(c, "GameFontNormalHuge")
                c.num:SetPoint("TOPLEFT", 6, -6)
                c.l1 = UI:Text(c, "GameFontHighlightSmall")
                c.l1:SetPoint("TOPLEFT", 46, -6)
                c.l1:SetPoint("RIGHT", -4, 0)
                c.l2 = UI:Text(c, "GameFontHighlightSmall")
                c.l2:SetPoint("TOPLEFT", c.l1, "BOTTOMLEFT", 0, -4)
                c.l2:SetPoint("RIGHT", -4, 0)
                c.l3 = UI:Text(c, "GameFontHighlightSmall")
                c.l3:SetPoint("TOPLEFT", c.l2, "BOTTOMLEFT", 0, -4)
                c.l3:SetPoint("RIGHT", -4, 0)
                c.l4 = UI:Text(c, "GameFontDisableSmall")
                c.l4:SetPoint("TOPLEFT", c.l3, "BOTTOMLEFT", 0, -4)
                c.l4:SetPoint("RIGHT", -4, 0)
                for _, fs in ipairs({ c.l1, c.l2, c.l3, c.l4 }) do fs:SetWordWrap(false) end
                c:SetScript("OnClick", function(btn)
                    self.pick = btn.id
                    self:Refresh()
                end)
                self.cards[i] = c
            end
            c.id = lobby.id
            c:ClearAllPoints()
            c:SetPoint("TOPLEFT", 0, -y)
            y = y + CARD_HEIGHT + 4
            c.num:SetText(lobby.n)
            c.l1:SetText(DR().KindText(lobby) .. ", " .. stateColour(lobby.state) .. (STATE[lobby.state] or lobby.state)
                .. "|r")
            -- The stake, who hosts, who else is seated, then the counts and the player's own place.
            c.l2:SetText(stakeText(lobby) .. ", host " .. colorName(lobby.host))
            local names = {}
            for _, k in ipairs(lobby.seats) do
                if k ~= lobby.host then names[#names + 1] = nameOf(k) end
            end
            c.l3:SetText(#names > 0 and ("With " .. table.concat(names, ", ")) or "Waiting for players")
            local tag = ns.Deathroll._seated(lobby, me()) and ", |cffffd100seated|r" or
                ((lobby.watchers or {})[me()] and ", watching" or "")
            c.l4:SetText(#lobby.seats .. " seated, " .. count(lobby.watchers) .. " watching" .. tag)
            c.sel:SetShown(self.pick == lobby.id)
            c:Show()
        end
        for i = #lobbies + 1, #self.cards do self.cards[i]:Hide() end
        self.list.none:SetShown(#lobbies == 0)
        self.list:Fit(y)
    end

    function P:FillLobby(lobby)
        local D = DR()
        local host = lobby.host == me()
        self.title:SetText("Deathroll #" .. lobby.n .. ", " .. D.KindText(lobby))
        self.terms:SetText("Host " .. colorName(lobby.host) .. ", " .. stakeText(lobby) .. ", opens 1-" ..
            lobby.open .. (lobby.locked and ", Locked" or "") ..
            ((not lobby.tradeCheck and lobby.kind == "pot" and not lobby.norisk) and ", No trade check" or ""))
        local current = D._current(lobby)
        local alive = {}
        for _, k in ipairs(lobby.alive or {}) do alive[k] = true end
        for i, key in ipairs(lobby.seats) do
            local r = self.seatRows[i]
            if not r then
                r = CreateFrame("Button", nil, self.seats)
                r:SetHeight(ROW_HEIGHT)
                r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
                r:SetPoint("RIGHT")
                local hl = r:CreateTexture(nil, "HIGHLIGHT")
                hl:SetAllPoints()
                hl:SetColorTexture(1, 1, 1, 0.05)
                r.name = UI:Text(r, "GameFontHighlight")
                r.name:SetPoint("LEFT", 6, 0)
                r.state = UI:Text(r, "GameFontHighlightSmall")
                r.state:SetPoint("RIGHT", -6, 0)
                r:RegisterForClicks("RightButtonUp")
                self.seatRows[i] = r
            end
            r.name:SetText((current == key and "|TInterface\\ChatFrame\\ChatFrameExpandArrow:12|t " or "") ..
                colorName(key) .. (key == lobby.host and " |cffffd100Host|r" or ""))
            local s
            if lobby.state == "playing" or lobby.state == "done" then
                s = lobby.winner == key and UI.Good() .. "Won|r" or (alive[key] and "In" or UI.Hex("muted") .. "Out|r")
            elseif lobby.kind == "pot" and not lobby.norisk then
                s = lobby.paid[key] and (UI.Good() .. "Paid " .. gold(lobby.paid[key]) .. "|r") or
                    ((lobby.trading or {})[key] and "|cffffd100Trading|r" or UI.Hex("muted") .. "Not in yet|r")
            else
                s = "Seated"
            end
            r.state:SetText(s)
            r:SetScript("OnClick", function(btn)
                if not host or key == lobby.host then return end
                local items = { { nameOf(key), nil, title = true } }
                if lobby.state == "open" and lobby.kind == "pot" and not lobby.norisk and not lobby.paid[key] then
                    items[#items + 1] = { "Mark in", function() D:MarkPaid(lobby.id, key) end }
                end
                items[#items + 1] = { "Remove", function()
                    UI:Confirm("Remove player", "Remove " .. nameOf(key) .. " from the lobby?" ..
                        (lobby.paid[key] and "|nTheir buy-in is owed back." or ""),
                        "Remove", function() D:Remove(lobby.id, key) end)
                end }
                UI:Menu(btn, items)
            end)
            r:Show()
        end
        for i = #lobby.seats + 1, #self.seatRows do self.seatRows[i]:Hide() end
        self.seats:SetHeight(math.max(1, #lobby.seats * ROW_HEIGHT))
        local watching = {}
        for k in pairs(lobby.watchers or {}) do
            if not D._seated(lobby, k) then watching[#watching + 1] = nameOf(k) end
        end
        table.sort(watching)
        self.watchers:SetText(#watching > 0 and ("Watching, " .. table.concat(watching, ", ")) or "")
        if lobby.state == "playing" then
            self.round:SetText("Round " .. lobby.round .. ", " .. nameOf(current) .. " rolls 1-" .. lobby.max)
        elseif lobby.state == "done" then
            self.round:SetText("Won by " .. nameOf(lobby.winner))
        elseif lobby.state == "closed" then
            self.round:SetText("Closed")
        else
            self.round:SetText(#lobby.seats .. " seated, waiting to start")
        end

        -- The controls that apply to this player, left to right.
        local acts = {}
        local seated = D._seated(lobby, me())
        if lobby.state == "playing" and current == me() then
            acts[#acts + 1] = { "Roll 1-" .. lobby.max, function() D:Roll(lobby) end }
        end
        if host then
            if lobby.state == "open" then
                acts[#acts + 1] = { "Start", function() D:Start(lobby.id) end, D._ready(lobby) }
                acts[#acts + 1] = { lobby.locked and "Unlock" or "Lock", function() D:Lock(lobby.id) end }
            elseif lobby.state == "done" then
                acts[#acts + 1] = { "Again", function() D:Again(lobby.id) end }
            end
            if lobby.state ~= "closed" then
                acts[#acts + 1] = { "Close", function()
                    UI:Confirm("Close lobby", "Close Deathroll #" .. lobby.n ..
                        "?|nPlayers who bought in are owed their gold back.", "Close lobby",
                        function() D:Close(lobby.id) end)
                end }
            end
        elseif lobby.state == "open" and not seated and not lobby.locked then
            acts[#acts + 1] = { "Join", function() D:Join(lobby) end, D:Mine() == nil }
        elseif lobby.state == "open" and seated and not (lobby.paid or {})[me()] then
            acts[#acts + 1] = { "Leave", function() D:Leave(lobby) end }
        end
        for i, b in ipairs(self.buttons) do
            local a = acts[i]
            b:SetShown(a ~= nil)
            if a then
                b:SetText(a[1])
                b:SetWidth(math.max(60, (b:GetFontString() and b:GetFontString():GetStringWidth() or 40) + 20))
                b:SetScript("OnClick", a[2])
                b:SetEnabled(a[3] ~= false)
            end
        end

        local rolls = lobby.rolls or {}
        for i = 1, #rolls do
            local roll = rolls[#rolls - i + 1]
            local r = self.rollRows[i]
            if not r then
                r = UI:Text(self.rolls.content, "GameFontHighlightSmall")
                r:SetPoint("TOPLEFT", 6, -(i - 1) * ROW_HEIGHT)
                r:SetPoint("RIGHT", -4, 0)
                r:SetJustifyH("LEFT")
                self.rollRows[i] = r
            end
            r:SetText("|cffaaaaaaR" .. roll.round .. "|r  " .. colorName(roll.key) .. ", " ..
                (roll.roll == 1 and UI.Bad() or "") .. roll.roll .. (roll.roll == 1 and "|r" or "") ..
                " |cffaaaaaa(1-" .. roll.max .. ")|r")
            r:Show()
        end
        for i = #rolls + 1, #self.rollRows do self.rollRows[i]:Hide() end
        self.rolls.none:SetShown(#rolls == 0)
        self.rolls:Fit(#rolls * ROW_HEIGHT)
    end

    function P:FillBoard()
        self.form:Hide()
        self.lobbyFrame:Hide()
        self.newButton:Hide()
        self.board:Show()
        for _, c in ipairs(self.cards) do c:Hide() end
        self.list.none:Hide()
        local list = DR()._standings(DR():Games())
        local key = self.sortBy
        local field = key == "wins" and "wins" or (key == "won" and "won" or "net")
        table.sort(list, function(a, b)
            if a[field] ~= b[field] then return a[field] > b[field] end
            return a.key < b.key
        end)
        local myPlace
        for i, r in ipairs(list) do
            if r.key == me() then myPlace = i end
        end
        local shown = {}
        local q = self.query or ""
        if q ~= "" then
            for i, r in ipairs(list) do
                if nameOf(r.key):lower():find(q, 1, true) and #shown < 20 then shown[#shown + 1] = { i, r } end
            end
        else
            for i = 1, math.min(10, #list) do shown[#shown + 1] = { i, list[i] } end
            if myPlace and myPlace > 10 then shown[#shown + 1] = { myPlace, list[myPlace] } end
        end
        for i, item in ipairs(shown) do
            local row = self.boardRows[i]
            if not row then
                row = CreateFrame("Button", nil, self.list.content)
                row:SetSize(190, ROW_HEIGHT)
                row.lit = row:CreateTexture(nil, "BACKGROUND")
                row.lit:SetAllPoints()
                row.lit:SetColorTexture(1, 0.82, 0, 0.12)
                local hl = row:CreateTexture(nil, "HIGHLIGHT")
                hl:SetAllPoints()
                hl:SetColorTexture(1, 1, 1, 0.05)
                row.text = UI:Text(row, "GameFontHighlightSmall")
                row.text:SetPoint("LEFT", 4, 0)
                row.value = UI:Text(row, "GameFontHighlightSmall")
                row.value:SetPoint("RIGHT", -4, 0)
                row:SetScript("OnClick", function(btn)
                    self.boardPick = btn.key
                    self:FillBoard()
                end)
                self.boardRows[i] = row
            end
            local r = item[2]
            row.key = r.key
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT - (item[1] > 10 and 6 or 0))
            row.text:SetText("#" .. item[1] .. " " .. colorName(r.key) .. " |cffaaaaaa" .. r.wins .. "-" ..
                (r.games - r.wins) .. "|r")
            row.value:SetText(field == "wins" and tostring(r.wins) or gold(r[field]))
            row.lit:SetShown(r.key == me())
            row:Show()
        end
        for i = #shown + 1, #self.boardRows do self.boardRows[i]:Hide() end
        self.list:Fit(#shown * ROW_HEIGHT + 8)
        self.list.none:SetShown(#shown == 0)
        self.list.none:SetText("No games yet")

        local pick = self.boardPick or me()
        local rec
        for _, r in ipairs(list) do
            if r.key == pick then rec = r end
        end
        self.recordTitle:SetText(nameOf(pick) .. (myPlace and pick == me() and (", #" .. myPlace .. " of " .. #list)
            or ""))
        if rec then
            self.record:SetText(string.format(
                "Games %d, Wins %d, Losses %d\nWon %s, Lost %s, Net %s\nBiggest win %s", rec.games, rec.wins,
                rec.games - rec.wins, gold(rec.won), gold(rec.lost), gold(rec.net), gold(rec.best)))
        else
            self.record:SetText("No games yet")
        end
        local debts = {}
        for _, d in ipairs(DR():Debts()) do
            if d.from == pick or d.to == pick then
                debts[#debts + 1] = nameOf(d.from) .. " owes " .. nameOf(d.to) .. " " .. gold(d.amount) ..
                    ", " .. (ns.Ledger and ns.Ledger._civil and "#" .. (d.game.n or "?") or "")
            end
        end
        self.debts:SetText(#debts > 0 and table.concat(debts, "\n") or "None")
        local games = {}
        for _, g in ipairs(DR():Games()) do
            if tostring(g.players):find(pick, 1, true) then
                local winner = tostring(g.players):match("^[^,]+")
                games[#games + 1] = "#" .. (g.n or "?") .. ", " .. (g.kind == "duel" and "1v1" or "Pot") ..
                    (g.norisk and ", no-risk" or (", " .. gold(g.pot))) .. ", won by " .. nameOf(winner)
                if #games >= 12 then break end
            end
        end
        self.games:SetText(#games > 0 and table.concat(games, "\n") or "None")
    end

    return P
end

local function refreshAll()
    for _, P in ipairs(panels) do P:Refresh() end
end

-- The tabs sit in the top bar with no frame of their own, with the leaderboard's sort beside them.
local function addTabs(P, holder, x)
    local seg = UI:Segment(holder, 180, { { "lobbies", "Lobbies" }, { "board", "Leaderboard" } }, function(v)
        P.tab = v
        P.tabSeg:SetSelected(v)
        P.sortPick:SetShown(v == "board")
        P:Refresh()
    end)
    seg:SetSelected("lobbies")
    P.tabSeg = seg
    P.sortPick = UI:Dropdown(holder, 110, function()
        return { { "net", "Net gold" }, { "won", "Gold won" }, { "wins", "Games won" } }
    end, function(v)
        P.sortBy = v
        P:Refresh()
    end)
    P.sortPick:SetValue("net")
    P.sortPick:SetPoint("LEFT", seg, "RIGHT", 8, 0)
    P.sortPick:Hide()
    return seg, x
end

------------------------------------------------------------------------------------------------------------
-- The page and the window
------------------------------------------------------------------------------------------------------------

-- The list of games down the left starts folded, since deathroll is the only game for now, and folds itself away
-- again 15 seconds after it is opened. Once more games arrive it will stay where the player leaves it.
local function gamesColumn(container)
    local col = CreateFrame("Frame", nil, container)
    col:SetPoint("TOPLEFT", 4, -4)
    col:SetPoint("BOTTOMLEFT", 4, 4)
    local bg = col:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.3)
    -- The games are rows down the side, the picked one lit, as on the design: a name and a line under it.
    local list = CreateFrame("Frame", nil, col)
    list:SetPoint("TOPLEFT")
    list:SetPoint("BOTTOMRIGHT", -15, 0)
    local function gameRow(i, title, line, on)
        local r = CreateFrame("Button", nil, list)
        r:SetHeight(40)
        r:SetPoint("TOPLEFT", 0, -(i - 1) * 40)
        r:SetPoint("RIGHT")
        local sel = r:CreateTexture(nil, "BACKGROUND")
        sel:SetAllPoints()
        if on then UI.Gradient(sel, "HORIZONTAL", 0.93, 0.77, 0.25, 0.2, 0.93, 0.77, 0.25, 0.03)
        else sel:SetColorTexture(0, 0, 0, 0) end
        local rule = r:CreateTexture(nil, "BORDER")
        rule:SetPoint("BOTTOMLEFT")
        rule:SetPoint("BOTTOMRIGHT")
        rule:SetHeight(1)
        rule:SetColorTexture(0, 0, 0, 0.55)
        local name = UI:Text(r, "GameFontHighlight", title)
        name:SetPoint("TOPLEFT", 10, -6)
        if not on then name:SetTextColor(0.55, 0.55, 0.55) end
        local sub = UI:Text(r, "GameFontDisableSmall", line)
        sub:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -3)
        return r
    end
    gameRow(1, "Deathroll", "Party, raid, bets", true)
    gameRow(2, "More games", "Later", false)
    ns.char = ns.char or {}
    ns.char.folds = ns.char.folds or {}
    ns.char.folds["games.list"] = true
    local fold
    fold = UI:FoldColumn(col, { key = "games.list", label = "Games", width = 170, hide = { list },
        onChange = function(_, folded)
            if folded or not fold then return end
            C_Timer.After(15, function()
                ns.char.folds["games.list"] = true
                fold:Apply()
            end)
        end })
    local holder = CreateFrame("Frame", nil, container)
    holder:SetPoint("TOPLEFT", col, "TOPRIGHT", 4, 4)
    holder:SetPoint("BOTTOMRIGHT")
    return holder
end

local function build(container)
    local P = newPanel(gamesColumn(container))
    local search = UI:CreateSearchBox(container, "Search players", function(text)
        P.query = text
        P:Refresh()
    end)
    -- The game in play is named in the top bar with a skull, and its tabs sit to its right.
    local title = UI:Text(container.toolbar, "GameFontNormalLarge",
        "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_8:18:18|t Deathroll")
    title:SetPoint("LEFT", search, "RIGHT", 14, 0)
    UI.Accent(title)
    local seg = addTabs(P, container.toolbar)
    seg:SetPoint("LEFT", title, "RIGHT", 14, 0)
    -- A pair of the game's own loot-roll dice sits at the top right, for flair.
    local dice = container.toolbar:CreateTexture(nil, "ARTWORK")
    dice:SetSize(28, 28)
    dice:SetPoint("RIGHT", -10, 0)
    dice:SetTexture("Interface\\Buttons\\UI-GroupLoot-Dice-Up")
    -- Pop out moves the game to its own small window and closes the Guild Hub, so a game can be played with the
    -- big window shut. Parker, 2026-12-10.
    local pop = UI:FlatButton(container.toolbar, "Pop out", 80, function()
        local hub = _G.GHOSTMainFrame
        if hub then hub:Hide() end
        UI:ToggleDeathroll(true)
    end)
    UI.FitButton(pop)
    pop:SetPoint("RIGHT", dice, "LEFT", -8, 0)
    pop:SetScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:SetText("Pop out", 1, 1, 1)
        GameTooltip:AddLine("Deathroll in a small window of its own, also /dr or a key binding", 0.85, 0.85, 0.85,
            true)
        GameTooltip:Show()
    end)
    pop:SetScript("OnLeave", GameTooltip_Hide)
    container:HookScript("OnShow", function() P:Refresh() end)
    P:Refresh()
end

UI:RegisterPage({ key = "games", label = "Games", order = 100, outsideGuild = true, build = build })

local window
-- show true opens the window whatever its state; nil toggles it.
function UI:ToggleDeathroll(show)
    if not window then
        window = CreateFrame("Frame", "GHOSTDeathrollFrame", UIParent, "BasicFrameTemplateWithInset")
        window:SetSize(640, 420)
        window:SetFrameStrata("HIGH")
        window:SetClampedToScreen(true)
        window:EnableMouse(true)
        window:SetMovable(true)
        window:SetResizable(true)
        if window.SetResizeBounds then window:SetResizeBounds(560, 360, 1000, 800) end
        window:RegisterForDrag("LeftButton")
        window:SetScript("OnDragStart", window.StartMoving)
        window:SetScript("OnDragStop", function(self)
            self:StopMovingOrSizing()
            -- The window opens where it was left.
            local point, _, rel, x, y = self:GetPoint()
            ns.char = ns.char or {}
            ns.char.drPlace = { point, rel, x, y }
        end)
        local place = ns.char and ns.char.drPlace
        if place then
            window:SetPoint(place[1], UIParent, place[2], place[3], place[4])
        else
            window:SetPoint("CENTER", 0, 80)
        end
        local title = window:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        title:SetPoint("TOP", 0, -5)
        title:SetText("Deathroll")
        local fill = window:CreateTexture(nil, "BACKGROUND", nil, 7)
        fill:SetPoint("TOPLEFT", 4, -24)
        fill:SetPoint("BOTTOMRIGHT", -4, 4)
        UI.Paint(fill, "bg")
        local top = CreateFrame("Frame", nil, window)
        top:SetPoint("TOPLEFT", 8, -28)
        top:SetPoint("TOPRIGHT", -8, -28)
        top:SetHeight(26)
        local body = CreateFrame("Frame", nil, window)
        body:SetPoint("TOPLEFT", 6, -58)
        body:SetPoint("BOTTOMRIGHT", -6, 18)
        local P = newPanel(body)
        local seg = addTabs(P, top)
        seg:SetPoint("CENTER", -60, 0)
        -- Dragging the corner grip resizes the window, and a double-click puts it back.
        local grip = CreateFrame("Button", nil, window)
        grip:SetSize(14, 14)
        grip:SetPoint("BOTTOMRIGHT", -4, 4)
        grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
        grip:SetScript("OnMouseDown", function() window:StartSizing("BOTTOMRIGHT") end)
        grip:SetScript("OnMouseUp", function()
            window:StopMovingOrSizing()
            ns.char = ns.char or {}
            ns.char.drSize = { window:GetWidth(), window:GetHeight() }
        end)
        grip:SetScript("OnDoubleClick", function()
            window:SetSize(640, 420)
            window:ClearAllPoints()
            window:SetPoint("CENTER", 0, 80)
            if ns.char then ns.char.drSize, ns.char.drPlace = nil, nil end
        end)
        -- Back to the Guild Hub's Games page, closing the small window.
        local hub = UI:FlatButton(top, "Guild Hub", 80, function()
            window:Hide()
            UI:ShowPage("games")
        end)
        UI.FitButton(hub)
        hub:SetPoint("RIGHT", 0, 0)
        local size = ns.char and ns.char.drSize
        if size then window:SetSize(size[1], size[2]) end
        window:SetScript("OnShow", function() P:Refresh() end)
        window:SetScript("OnHide", function() DR():Watch(nil) end)
        tinsert(UISpecialFrames, "GHOSTDeathrollFrame")
        window:Hide()
    end
    window:SetShown(show or not window:IsShown())
end

function GHOST_ToggleDeathroll() UI:ToggleDeathroll() end

local owner = {}
ns.RegisterCallback(owner, "DEATHROLL_CHANGED", refreshAll)
ns.RegisterCallback(owner, "LEDGER_UPDATED", refreshAll)

SLASH_GHOSTDR1 = "/dr"
SLASH_GHOSTDR2 = "/deathroll"
SlashCmdList.GHOSTDR = function() UI:ToggleDeathroll() end
