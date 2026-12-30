local ADDON, ns = ...
local UI = ns.UI

local HEAD = 20
local ROW = 22
local SIDE_W = 250
local GAP = 16
local SECTION_GAP = 12
local TOP = 30

local Parts = { HEAD = HEAD, ROW = ROW, SIDE_W = SIDE_W, GAP = GAP }
UI.GameParts = Parts

local function well(frame)
    local tex = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    tex:SetAllPoints()
    UI.Shade(tex, "well")
    return tex
end

local function tip(frame, title, line)
    frame:SetScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:SetText(title, 1, 1, 1)
        if line then GameTooltip:AddLine(line, nil, nil, nil, true) end
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", GameTooltip_Hide)
end

local function section(parent, title)
    local s = CreateFrame("Frame", nil, parent)
    s.bar = UI:SectionBar(s, title)
    s.bar:SetPoint("TOPLEFT")
    s.bar:SetPoint("TOPRIGHT")
    s.body = CreateFrame("Frame", nil, s)
    s.body:SetPoint("TOPLEFT", s.bar, "BOTTOMLEFT", 0, -2)
    s.body:SetPoint("BOTTOMRIGHT")
    well(s.body)
    return s
end

local function newList(parent, cols)
    local t = CreateFrame("Frame", nil, parent)
    t.cols = cols
    local head = CreateFrame("Frame", nil, t)
    head:SetHeight(HEAD)
    head:SetPoint("TOPLEFT")
    head:SetPoint("TOPRIGHT")
    local band = head:CreateTexture(nil, "BACKGROUND")
    band:SetAllPoints()
    UI.Paint(band, "th")
    local function place(region, i, owner)
        local c = cols[i]
        region:ClearAllPoints()
        if c.width then
            local x = 0
            for j = i + 1, #cols do x = x + (cols[j].width or 0) end
            if i == 1 then
                region:SetPoint("LEFT", owner, "LEFT", 6, 0)
            else
                region:SetPoint("RIGHT", owner, "RIGHT", -(x + 6), 0)
            end
            region:SetWidth(c.width - 8)
        else
            region:SetPoint("LEFT", owner, "LEFT", cols[1].width + 6, 0)
            local x = 0
            for j = i + 1, #cols do x = x + (cols[j].width or 0) end
            region:SetPoint("RIGHT", owner, "RIGHT", -(x + 6), 0)
        end
        region:SetJustifyH(c.justify or "LEFT")
    end
    t.labels = {}
    for i, c in ipairs(cols) do
        local fs = UI:Text(head, "GameFontHighlightSmall", c.label)
        fs:SetWordWrap(false)
        place(fs, i, head)
        t.labels[i] = fs
    end
    t.scroll = UI:Scroll(t, 200)
    t.scroll:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -2)
    t.scroll:SetPoint("BOTTOMRIGHT")
    UI.UnderBar(t.scroll, 16)
    t.none = UI:Text(t.scroll.content, "GameFontDisable")
    t.none:SetPoint("TOPLEFT", 6, -6)
    t.none:SetPoint("RIGHT", -6, 0)
    t.none:SetJustifyH("LEFT")
    t.rows = {}
    function t:Fill(data, empty)
        local content = self.scroll.content
        for i, d in ipairs(data) do
            local r = self.rows[i]
            if not r then
                r = CreateFrame("Frame", nil, content)
                r:SetHeight(ROW)
                r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW)
                r:SetPoint("RIGHT")
                r.stripe = r:CreateTexture(nil, "BACKGROUND")
                r.stripe:SetAllPoints()
                UI.Shade(r.stripe, "stripe")
                r.sel = r:CreateTexture(nil, "BACKGROUND", nil, 1)
                r.sel:SetAllPoints()
                UI.Shade(r.sel, "selected")
                UI.RowFill(r.sel)
                r.hl = r:CreateTexture(nil, "HIGHLIGHT")
                r.hl:SetAllPoints()
                UI.RowFill(r.hl)
                r.cells = {}
                for j in ipairs(self.cols) do
                    local fs = UI:Text(r, "GameFontHighlight")
                    fs:SetWordWrap(false)
                    place(fs, j, r)
                    r.cells[j] = fs
                end
                r:EnableMouse(true)
                r:SetScript("OnEnter", function(self)
                    if not self.tip then return end
                    ns.TipOwner(self)
                    self.tip(GameTooltip)
                    GameTooltip:Show()
                end)
                r:SetScript("OnLeave", GameTooltip_Hide)
                self.rows[i] = r
            end
            for j, fs in ipairs(r.cells) do fs:SetText(d[j] or "") end
            if d.key then UI.HoverTint(r.hl, d.key) else UI.Shade(r.hl, "hover") end
            r.stripe:SetShown(i % 2 == 0)
            r.sel:SetShown(d.on == true)
            r.tip = d.tip
            r:Show()
        end
        for i = #data + 1, #self.rows do self.rows[i]:Hide() end
        self.none:SetText(empty or "")
        self.none:SetShown(#data == 0)
        self.scroll:Fit(math.max(#data * ROW, #data == 0 and 30 or 0))
    end
    return t
end

function Parts.Mine(key)
    local me = ns:PlayerKey()
    local own = ns.Roster and ns.Roster:Get(me)
    return key == me or (own ~= nil and own.main == key)
end

function Parts.Side(P, area, opts)
    P.compact = opts.compact
    P.board = section(area, opts.title)
    P.side = CreateFrame("Frame", nil, area)
    P.side:SetPoint("TOPRIGHT", 0, -4)
    P.side:SetPoint("BOTTOMRIGHT", 0, 4)
    P.side:SetWidth(SIDE_W)
    P.lb = section(P.side, "Leaderboard")
    P.lb:SetPoint("TOPLEFT")
    P.lb:SetPoint("TOPRIGHT")
    P.lbList = newList(P.lb.body, opts.cols)
    P.lbList:SetAllPoints()
    P.mine = section(P.side, opts.mineTitle)
    P.mine:SetPoint("BOTTOMLEFT")
    P.mine:SetPoint("BOTTOMRIGHT")
    P.mine:SetHeight(22 + 2 + HEAD + 2 + opts.mineRows * ROW + 6)
    P.lb:SetPoint("BOTTOMRIGHT", P.mine, "TOPRIGHT", 0, SECTION_GAP)
    P.mineList = newList(P.mine.body, opts.mineCols)
    P.mineList:SetAllPoints()
    ns.char = ns.char or {}
    P.showSide = not P.compact or ns.char[opts.sideKey] == true
    function P:PlaceSide()
        self.side:SetShown(self.showSide)
        self.board:ClearAllPoints()
        self.board:SetPoint("TOPLEFT", 0, -4)
        if self.showSide then
            self.board:SetPoint("BOTTOMRIGHT", self.side, "BOTTOMLEFT", -GAP, 0)
        else
            self.board:SetPoint("BOTTOMRIGHT", 0, 4)
        end
    end
    P:PlaceSide()
end

function Parts.SideButton(P, bar, opts)
    P.boardBtn = UI:FlatButton(bar, "Leaderboard", 90, function()
        P.showSide = not P.showSide
        ns.char[opts.sideKey] = P.showSide or nil
        P:PlaceSide()
        P.boardBtn:SetOn(P.showSide)
        P:FillSide()
        P:Fit()
    end)
    UI.FitButton(P.boardBtn)
    P.boardBtn:SetOn(P.showSide)
    tip(P.boardBtn, "Leaderboard", "Guild standings beside the game")
    return P.boardBtn
end

local windows = {}
function Parts.Window(opts, show)
    local window = windows[opts.name]
    if not window then
        window = UI.Adopt(CreateFrame("Frame", opts.name, UIParent, "BasicFrameTemplateWithInset"))
        window:SetSize(360, 360)
        window:SetFrameStrata("HIGH")
        window:SetToplevel(true)
        window:SetClampedToScreen(true)
        window:EnableMouse(true)
        window:SetMovable(true)
        window:RegisterForDrag("LeftButton")
        window:SetScript("OnDragStart", window.StartMoving)
        window:SetScript("OnDragStop", function(self)
            self:StopMovingOrSizing()
            local point, _, rel, x, y = self:GetPoint()
            ns.char = ns.char or {}
            ns.char[opts.place] = { point, rel, x, y }
        end)
        local place = ns.char and ns.char[opts.place]
        if place then
            window:SetPoint(place[1], UIParent, place[2], place[3], place[4])
        else
            window:SetPoint("CENTER", 0, 80)
        end
        local title = window:CreateFontString(nil, "OVERLAY", UI.Font("GameFontHighlight"))
        title:SetPoint("TOP", 0, -5)
        title:SetText(opts.title)
        local fill = window:CreateTexture(nil, "BACKGROUND", nil, 7)
        fill:SetPoint("TOPLEFT", 4, -24)
        fill:SetPoint("BOTTOMRIGHT", -4, 4)
        UI.Paint(fill, "bg")
        local top = CreateFrame("Frame", nil, window)
        top:SetPoint("TOPLEFT", 10, -28)
        top:SetPoint("TOPRIGHT", -10, -28)
        top:SetHeight(24)
        local body = CreateFrame("Frame", nil, window)
        body:SetPoint("TOPLEFT", 8, -(24 + TOP))
        body:SetPoint("BOTTOMRIGHT", -8, 4)
        local hub = UI:Button(top, "Guild Hub", 80, function()
            window:Hide()
            ns.char = ns.char or {}
            ns.char.game = opts.game
            if UI.PickGame then UI.PickGame(opts.game) end
            UI:ShowPage("games")
        end)
        UI.FitButton(hub)
        hub:SetPoint("RIGHT", 0, 0)
        tip(hub, "Guild Hub", opts.title .. " on the Games page")
        window.page = opts.page(body, top, { compact = true, onFit = function(w, h)
            window:SetSize(math.max(w + 16, opts.minWidth), h + 24 + TOP + 4)
        end })
        tinsert(UISpecialFrames, opts.name)
        window:Hide()
        windows[opts.name] = window
    end
    window:SetShown(show or not window:IsShown())
    if window:IsShown() then window.page:FillSide() end
    return window
end

Parts.Tip, Parts.Section, Parts.List = tip, section, newList
