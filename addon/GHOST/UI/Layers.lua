-- The Layers page lists the online members in a column for each layer, with the zone each is in, and marks the
-- player's own. Members whose layer is not known yet are listed apart. Swap here, on another layer's column, asks a
-- host there to invite the player, and the swap panel shows each step as it happens with the latest swaps below.

local ADDON, ns = ...
local UI = ns.UI

local COLUMN_WIDTH = 190
local ROW_HEIGHT = 18

local page, holder, swapText, recentText
local query = ""
local columns = {}
local refresh

local function L() return ns.Layers end
local function me() return ns:PlayerKey() end

local function column(i)
    if columns[i] then return columns[i] end
    local c = CreateFrame("Frame", nil, holder)
    c:SetWidth(COLUMN_WIDTH)
    c:SetPoint("TOPLEFT", (i - 1) * (COLUMN_WIDTH + 8), 0)
    c:SetPoint("BOTTOM")
    local bg = c:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.3)
    c.bar = UI:SectionBar(c, "")
    c.bar:SetPoint("TOPLEFT")
    c.bar:SetPoint("TOPRIGHT")
    c.mine = c:CreateTexture(nil, "BORDER")
    c.mine:SetAllPoints(c.bar)
    c.mine:SetColorTexture(1, 0.82, 0, 0.15)
    c.swap = UI:Button(c, "Swap here", 90, function(self)
        if L():Swap(self.layer) then refresh() end
    end)
    c.swap:SetHeight(20)
    c.swap:SetPoint("TOP", c.bar, "BOTTOM", 0, -4)
    c.scroll = UI:Scroll(c, COLUMN_WIDTH - 24)
    c.scroll:SetPoint("TOPLEFT", c.bar, "BOTTOMLEFT", 0, -28)
    c.scroll:SetPoint("BOTTOMRIGHT", -22, 4)
    c.rows = {}
    columns[i] = c
    return c
end

local function fillColumn(c, title, keys, layer)
    c.bar.title:SetText(title)
    c.bar.right:SetText(tostring(#keys))
    c.layer = layer
    c.swap.layer = layer
    local mineHere = layer and L().mine == layer
    c.mine:SetShown(mineHere and true or false)
    local hosts = layer and not mineHere and #L():Hosts(layer) or 0
    c.swap:SetShown(layer ~= nil and not mineHere)
    c.swap:SetEnabled(hosts > 0)
    for i, key in ipairs(keys) do
        local r = c.rows[i]
        if not r then
            r = CreateFrame("Frame", nil, c.scroll.content)
            r:SetHeight(ROW_HEIGHT)
            r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
            r:SetPoint("RIGHT")
            r.name = UI:Text(r, "GameFontHighlightSmall")
            r.name:SetPoint("LEFT", 6, 0)
            r.zone = UI:Text(r, "GameFontDisableSmall")
            r.zone:SetPoint("RIGHT", -4, 0)
            r.zone:SetPoint("LEFT", r.name, "RIGHT", 4, 0)
            r.zone:SetJustifyH("RIGHT")
            r.zone:SetWordWrap(false)
            c.rows[i] = r
        end
        local m = L().members[key]
        local cr, cg, cb = UI.ClassColor(key)
        r.name:SetText(string.format("|cff%02x%02x%02x%s|r", cr * 255, cg * 255, cb * 255, UI.MemberName(key)) ..
            (key == me() and " |cffffd100·|r" or ""))
        r.zone:SetText(m and m.z or "")
        r:Show()
    end
    for i = #keys + 1, #c.rows do c.rows[i]:Hide() end
    c.scroll:Fit(#keys * ROW_HEIGHT)
    c:Show()
end

refresh = function()
    if not page or not page:IsVisible() then return end
    local byLayer, unknown = {}, {}
    local online = {}
    for _, m in ipairs(ns.Roster and ns.Roster:GetMembers() or {}) do
        if m.online then online[m.key] = true end
    end
    online[me()] = true
    for key in pairs(online) do
        local m = L().members[key]
        local text = (UI.MemberName(key) .. " " .. (m and m.z or "")):lower()
        if query == "" or text:find(query, 1, true) then
            if m and m.l then
                byLayer[m.l] = byLayer[m.l] or {}
                table.insert(byLayer[m.l], key)
            else
                unknown[#unknown + 1] = key
            end
        end
    end
    local layers = {}
    for layer, keys in pairs(byLayer) do
        table.sort(keys, function(a, b) return UI.MemberName(a) < UI.MemberName(b) end)
        layers[#layers + 1] = layer
    end
    -- The player's own layer comes first, then the rest by size.
    table.sort(layers, function(a, b)
        if a == L().mine then return true end
        if b == L().mine then return false end
        if #byLayer[a] ~= #byLayer[b] then return #byLayer[a] > #byLayer[b] end
        return a < b
    end)
    table.sort(unknown, function(a, b) return UI.MemberName(a) < UI.MemberName(b) end)
    local n = 0
    for i, layer in ipairs(layers) do
        n = i
        fillColumn(column(i), "Layer " .. (layer % 10000) .. (layer == L().mine and " · Here" or ""), byLayer[layer],
            layer)
    end
    n = n + 1
    fillColumn(column(n), "Not known", unknown, nil)
    for i = n + 1, #columns do columns[i]:Hide() end
    holder:SetWidth(n * (COLUMN_WIDTH + 8))

    local s = L().swap
    if s then
        swapText:SetText("Swap to layer " .. (s.layer % 10000) .. " · " .. UI.MemberName(s.host) .. " · " ..
            (L().STEP_TEXT[s.step] or s.step))
    else
        swapText:SetText(L().mine and ("Layer " .. (L().mine % 10000) .. " · target a creature after a move")
            or "Layer not known · target any creature")
    end
    local recent = {}
    for _, w in ipairs(L().swaps) do
        recent[#recent + 1] = (w.ok and "|cff40d040" or "|cffff5050") .. (w.from and (w.from % 10000) or "?") ..
            " to " .. (w.to % 10000) .. "|r · " .. UI.MemberName(w.host)
    end
    recentText:SetText(#recent > 0 and ("Latest · " .. table.concat(recent, "  ")) or "")
end

local function build(container)
    page = container
    local search = UI:CreateSearchBox(page, "Search members and zones", function(text)
        query = text
        refresh()
    end)
    swapText = page.toolbar:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    swapText:SetPoint("LEFT", search, "RIGHT", 12, 0)
    recentText = page.toolbar:CreateFontString(nil, "ARTWORK", "GameFontDisableSmall")
    recentText:SetPoint("RIGHT", -10, 0)
    local scroll = CreateFrame("ScrollFrame", nil, page)
    scroll:SetPoint("TOPLEFT", 4, -4)
    scroll:SetPoint("BOTTOMRIGHT", -4, 4)
    holder = CreateFrame("Frame", nil, scroll)
    holder:SetSize(600, 1)
    scroll:SetScrollChild(holder)
    scroll:SetScript("OnSizeChanged", function(_, _, h) holder:SetHeight(h) end)
    -- The columns run sideways, so the mouse wheel scrolls them left and right.
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local max = math.max(0, holder:GetWidth() - self:GetWidth())
        self:SetHorizontalScroll(math.max(0, math.min(max, self:GetHorizontalScroll() - delta * 60)))
    end)
    page:HookScript("OnShow", refresh)
    ns.RegisterCallback(page, "LAYERS_CHANGED", refresh)
    ns.RegisterCallback(page, "ROSTER_UPDATED", refresh)
    refresh()
end

UI:RegisterPage({ key = "layers", label = "Layers", order = 90, build = build })

-- Hosting swaps is on by default, with its own switches for accepting invites, leaving after and combat.
local function toggle(field, label, tip)
    UI:AddSetting("general", "Layers", { kind = "check", label = label, tip = tip,
        get = function() return ns.Layers.Settings()[field] == true end,
        set = function(v) ns.Layers.Settings()[field] = v and true or false end })
end
toggle("host", "Host swaps", "Invite guildmates who ask · six in ten minutes")
toggle("accept", "Accept host invites", "During a swap only")
toggle("leave", "Leave after swap", "Once on the new layer")
toggle("combat", "Pause in combat", "No hosting while fighting")
