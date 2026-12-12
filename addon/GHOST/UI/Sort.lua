-- Sortable table heads, shared by every list that sorts the way the Roster does: a click on a heading sorts up, a
-- second click down and a third takes the column out. Sorts stack, and the column clicked last leads. A row with
-- nothing in the sorted column goes last whichever way it sorts, and the list's own settle function breaks the
-- ties that remain, so the order never shuffles between refreshes.
--
--   local sort = UI.NewSort({ name = function(r) return r.name:lower() end, ... }, settle)
--   sort:Header(headFrame, { key = "name", label = "Name", left = 8, width = 120 }, refresh)
--   sort:Apply(list); sort:Update()

local _, ns = ...
local UI = ns.UI

local Sort = {}
Sort.__index = Sort

function UI.NewSort(values, settle, defaults)
    local s = setmetatable({ values = values, settle = settle, sorts = {}, headers = {} }, Sort)
    for _, d in ipairs(defaults or {}) do s.sorts[#s.sorts + 1] = { key = d.key, dir = d.dir or 1 } end
    return s
end

function Sort:Cycle(key)
    for i, s in ipairs(self.sorts) do
        if s.key == key then
            table.remove(self.sorts, i)
            if s.dir > 0 then
                s.dir = -1
                table.insert(self.sorts, 1, s)
            end
            return
        end
    end
    table.insert(self.sorts, 1, { key = key, dir = 1 })
end

function Sort:Apply(list)
    local sorts, values, settle = self.sorts, self.values, self.settle
    local cache = {}
    for _, item in ipairs(list) do
        local v = {}
        for i, s in ipairs(sorts) do v[i] = values[s.key](item) end
        cache[item] = v
    end
    table.sort(list, function(x, y)
        local vx, vy = cache[x], cache[y]
        for i, s in ipairs(sorts) do
            local a, b = vx[i], vy[i]
            if a ~= b then
                if a == nil or b == nil then return b == nil end
                if s.dir > 0 then return a < b end
                return a > b
            end
        end
        if settle then return settle(x, y) end
        return false
    end)
    return list
end

function Sort:Update()
    for _, h in ipairs(self.headers) do
        local place, dir
        for i, s in ipairs(self.sorts) do
            if s.key == h.key then place, dir = i, s.dir end
        end
        h.arrow:SetShown(place ~= nil)
        -- The texture's arrow points down, so an ascending sort flips it to point up.
        if dir == 1 then h.arrow:SetTexCoord(0, 0.5625, 1, 0) else h.arrow:SetTexCoord(0, 0.5625, 0, 1) end
        h.order:SetShown(place ~= nil and #self.sorts > 1)
        h.order:SetText(place or "")
    end
end

local function tooltip(h)
    if not ns.TipOwner then return end
    local self = h.sort
    ns.TipOwner(h)
    GameTooltip:AddLine(h.label)
    local state = "Click, sort"
    for i, s in ipairs(self.sorts) do
        if s.key == h.key then
            state = (s.dir > 0 and "Ascending" or "Descending") .. (#self.sorts > 1 and (", sort " .. i) or "")
        end
    end
    GameTooltip:AddLine(state, 1, 1, 1)
    GameTooltip:Show()
end

-- A heading button over one column. col.left is the column's left edge in the head frame and col.width its width;
-- without a width the heading runs to col.right from the head's right edge. col.justify "RIGHT" right-aligns it.
function Sort:Header(head, col, onChange)
    local h = CreateFrame("Button", nil, head)
    h.key, h.label, h.sort = col.key, col.label, self
    h:SetPoint("TOP")
    h:SetPoint("BOTTOM")
    h:SetPoint("LEFT", head, "LEFT", (col.left or 0) - 4, 0)
    if col.width then h:SetWidth(col.width) else h:SetPoint("RIGHT", head, "RIGHT", -(col.right or 0), 0) end
    h.text = UI:Text(h, "GameFontHighlight", col.label)
    h.arrow = h:CreateTexture(nil, "ARTWORK")
    h.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
    h.arrow:SetSize(9, 8)
    if col.justify == "RIGHT" then
        h.arrow:SetPoint("RIGHT", -4, 0)
        h.text:SetPoint("RIGHT", h.arrow, "LEFT", -2, 0)
    else
        h.text:SetPoint("LEFT", 4, 0)
        h.arrow:SetPoint("LEFT", h.text, "RIGHT", 2, 0)
    end
    h.arrow:Hide()
    h.order = UI:Text(h, "GameFontNormalSmall")
    h.order:SetPoint("LEFT", h.arrow, "RIGHT", 1, -3)
    h.order:Hide()
    local hl = h:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    UI.Shade(hl, "hover")
    h:SetScript("OnClick", function(btn)
        self:Cycle(btn.key)
        self:Update()
        if onChange then onChange() end
        tooltip(btn)
    end)
    h:SetScript("OnEnter", tooltip)
    h:SetScript("OnLeave", GameTooltip_Hide)
    self.headers[#self.headers + 1] = h
    return h
end
