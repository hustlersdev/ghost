-- The Layers page, as the design draws it: a column for each layer with the online members on it, their role, name
-- and zone, and Swap here under every layer but the player's own. A side panel on the right folds into a strip and
-- holds the swap in progress, the player's hosting switches, the members whose layer is not known, and the latest
-- swaps. The toolbar names the player's own layer and zone, and how long ago a creature showed it.

local ADDON, ns = ...
local UI = ns.UI

local SIDE_WIDTH = 260
local MIN_COLUMN = 180
local MAX_COLUMN = 280
local ROW_HEIGHT = 20
local GAP = 8

local page, holder, scroll, side, sideBody, header, headerNote, onlineText
local query = ""
local columns = {}
local sections = {}
local refresh

local function L() return ns.Layers end
local function me() return ns:PlayerKey() end
local function short(layer) return layer and tostring(layer % 10000) or "?" end

local function coloured(key)
    local r, g, b = UI.ClassColor(key)
    return string.format("|cff%02x%02x%02x%s|r", r * 255, g * 255, b * 255, UI.MemberName(key))
end

local function role(key)
    local r = UI.RoleOf(key)
    return r and r.main and (UI.RoleIcon(r.main, 13) .. " ") or ""
end

local function ago(at)
    if not at or not GetTime then return "" end
    local s = math.max(0, GetTime() - at)
    if s < 60 then return "just now" end
    return math.floor(s / 60) .. "m ago"
end

-- A swap's time of day, from the session clock it was kept by.
local function clock(at)
    if not at or not GetTime or not time or not date then return "" end
    local t = time() - math.floor(GetTime() - at)
    local d = date("*t", t)
    return UI.Clock(d.hour * 60 + d.min)
end

------------------------------------------------------------------------------------------------------------
-- Layer columns
------------------------------------------------------------------------------------------------------------

local function column(i)
    if columns[i] then return columns[i] end
    local c = CreateFrame("Frame", nil, holder)
    local bg = c:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.25)
    c.edge = {}
    for _, p in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
        { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local t = c:CreateTexture(nil, "BORDER")
        t:SetPoint(p[1])
        t:SetPoint(p[2])
        if p[3] then t:SetHeight(1) else t:SetWidth(1) end
        c.edge[#c.edge + 1] = t
    end
    c.bar = UI:SectionBar(c, "")
    c.bar:SetPoint("TOPLEFT", 1, -1)
    c.bar:SetPoint("TOPRIGHT", -1, -1)
    c.bar.right:SetFontObject("GameFontDisableSmall")
    c.swap = UI:Button(c, "Swap here", 100, function(self)
        if L():Swap(self.layer) then refresh() end
    end)
    c.swap:SetHeight(22)
    c.swap:SetPoint("BOTTOMLEFT", 8, 8)
    c.scroll = UI:Scroll(c, 200)
    c.scroll:SetPoint("TOPLEFT", c.bar, "BOTTOMLEFT", 0, -4)
    c.scroll:SetPoint("BOTTOMRIGHT", -22, 38)
    c.scroll:SetScript("OnSizeChanged", function(self, w) self.content:SetWidth(w) end)
    c.scroll:EdgeToEdge(22, 38, true)
    c.none = UI:Text(c.scroll.content, "GameFontDisable", "Nobody seen")
    c.none:SetPoint("TOPLEFT", 8, -4)
    UI.Tint(c.none, "dim")
    c.rows = {}
    columns[i] = c
    return c
end

local function fillColumn(c, layer, keys)
    local mine = layer == L().mine
    -- The player's own layer says so in its bar, beside its number.
    c.bar.title:SetText("Layer " .. short(layer) .. (mine and (", " .. UI.Good() .. "here|r") or ""))
    c.bar.right:SetText(#keys .. " online")
    for _, t in ipairs(c.edge) do
        if mine then t:SetColorTexture(0.84, 0.71, 0.38, 0.9) else t:SetColorTexture(0, 0, 0, 1) end
    end
    local hosts = L():Hosts(layer)
    c.swap.layer = layer
    c.swap:SetShown(not mine)
    local running = L().swap and L().swap.step ~= "done" and L().swap.step ~= "failed"
    c.swap:SetEnabled(#hosts > 0 and not running)
    c.swap.tip = running and "Swap running" or (#hosts == 0 and "No host on this layer")
        or ("Host, " .. UI.MemberName(hosts[1]))
    c.swap:SetScript("OnEnter", function(self)
        ns.TipOwner(self)
        GameTooltip:SetText(self.tip)
        GameTooltip:Show()
    end)
    c.swap:SetScript("OnLeave", GameTooltip_Hide)
    for i, key in ipairs(keys) do
        local r = c.rows[i]
        if not r then
            r = CreateFrame("Frame", nil, c.scroll.content)
            r:SetHeight(ROW_HEIGHT)
            r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
            r:SetPoint("RIGHT")
            r.name = UI:Text(r, "GameFontHighlight")
            r.name:SetPoint("LEFT", 8, 0)
            r.name:SetWordWrap(false)
            r.zone = UI:Text(r, "GameFontDisableSmall")
            r.zone:SetPoint("RIGHT", -4, 0)
            r.zone:SetPoint("LEFT", r.name, "RIGHT", 6, 0)
            r.zone:SetJustifyH("RIGHT")
            r.zone:SetWordWrap(false)
            c.rows[i] = r
        end
        local m = L().members[key]
        r.name:SetText(role(key) .. coloured(key))
        r.zone:SetText(m and m.z or "")
        r:Show()
    end
    for i = #keys + 1, #c.rows do c.rows[i]:Hide() end
    c.none:SetShown(#keys == 0)
    c.scroll:Fit(#keys * ROW_HEIGHT)
    c.want = 24 + 4 + math.max(1, #keys) * ROW_HEIGHT + 6 + 38
    c:Show()
end

-- Each layer is a card as tall as its members and no wider than a name and its zone need; when there are more
-- than fit, they run sideways and the mouse wheel scrolls them. It gives back the tallest card's height.
local function placeColumns(n)
    local width = scroll:GetWidth() or 0
    local height = scroll:GetHeight() or 0
    local each = math.min(MAX_COLUMN, math.max(MIN_COLUMN, math.floor((width - (n - 1) * GAP) / math.max(1, n))))
    local tallest = 0
    for i = 1, n do
        local c = columns[i]
        local h = height > 0 and math.min(c.want or 120, height) or (c.want or 120)
        tallest = math.max(tallest, h)
        c:ClearAllPoints()
        c:SetPoint("TOPLEFT", (i - 1) * (each + GAP), 0)
        c:SetSize(each, h)
    end
    holder:SetWidth(math.max(1, n * (each + GAP) - GAP))
    return tallest
end

------------------------------------------------------------------------------------------------------------
-- Side panel
------------------------------------------------------------------------------------------------------------

local function relayout()
    local y = 0
    for _, s in ipairs(sections) do
        s.bar:ClearAllPoints()
        s.bar:SetPoint("TOPLEFT", sideBody, "TOPLEFT", 0, -y)
        s.bar:SetPoint("RIGHT", sideBody, "RIGHT")
        y = y + 24
        local open = not s.bar:IsFolded()
        s.body:SetShown(open)
        if open then
            s.body:ClearAllPoints()
            s.body:SetPoint("TOPLEFT", s.bar, "BOTTOMLEFT", 0, -2)
            s.body:SetPoint("RIGHT", sideBody, "RIGHT")
            y = y + s.body:GetHeight() + 6
        end
    end
end

local function section(key, title)
    local s = {}
    s.bar = UI:SectionBar(sideBody, title, "layers." .. key, relayout)
    s.body = CreateFrame("Frame", nil, sideBody)
    s.body:SetHeight(1)
    s.lines = {}
    sections[#sections + 1] = s
    return s
end

-- Lines fills a section with rows of a left and a right text, reusing the rows it made before.
local function lines(s, list, startY)
    local y = startY or 4
    for i, item in ipairs(list) do
        local r = s.lines[i]
        if not r then
            r = CreateFrame("Frame", nil, s.body)
            r:SetHeight(20)
            r.left = UI:Text(r, "GameFontHighlight")
            r.left:SetPoint("LEFT", 8, 0)
            r.left:SetWordWrap(false)
            r.right = UI:Text(r, "GameFontDisableSmall")
            r.right:SetPoint("RIGHT", -6, 0)
            r.left:SetPoint("RIGHT", r.right, "LEFT", -4, 0)
            s.lines[i] = r
        end
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -y)
        r:SetPoint("RIGHT")
        r.left:SetText(item[1])
        r.right:SetText(item[2] or "")
        r:Show()
        y = y + 20
    end
    for i = #list + 1, #s.lines do s.lines[i]:Hide() end
    return y
end

local SWAP_STEPS = { "Asking hosts", "Invited", "Accepted, phasing", "Moved, left group" }
local STEP_INDEX = { asking = 1, invited = 2, joined = 3, moved = 4, done = 5 }

local swapSec, hostSec, unknownSec, recentSec
local DIM = UI.Hex("dim")

-- Cancel drops the swap being asked for, so another can start; a host's late invite is simply declined.
local function cancelSwap()
    L().swap = nil
    ns:Fire("LAYERS_CHANGED")
end

local function fillSwap()
    local s = L().swap
    local list = {}
    local failed = s and s.step == "failed"
    local running = s and not failed and s.step ~= "done"
    if not s then
        swapSec.bar.right:SetText(DIM .. "Idle|r")
        list[1] = { DIM .. "Pick Swap here on a layer to join it|r" }
    elseif failed then
        swapSec.bar.right:SetText(UI.Bad() .. "No swap|r")
        list[1] = { UI.Bad() .. "No invite from " .. UI.MemberName(s.host) .. "|r" }
    else
        local at = STEP_INDEX[s.step] or 1
        swapSec.bar.right:SetText(SWAP_STEPS[math.min(at, 4)])
        for i, text in ipairs(SWAP_STEPS) do
            local colour = i < at and UI.Good() or (i == at and UI.Hex("gold") or DIM)
            local mark = i < at and "+ " or (i == at and "> " or "- ")
            list[#list + 1] = { colour .. mark .. text .. (i == 1 and (", " .. UI.MemberName(s.host)) or "") .. "|r" }
        end
    end
    local y = lines(swapSec, list)
    -- A failed swap can try the layer again, which picks a host at random, or be put away; a running one cancelled.
    swapSec.retry:SetShown(failed and true or false)
    swapSec.cancel:SetShown((failed or running) and true or false)
    if failed then
        swapSec.retry.layer = s.layer
        swapSec.retry:ClearAllPoints()
        swapSec.retry:SetPoint("TOPLEFT", 8, -(y + 2))
        swapSec.cancel:ClearAllPoints()
        swapSec.cancel:SetPoint("LEFT", swapSec.retry, "RIGHT", 6, 0)
    elseif running then
        swapSec.cancel:ClearAllPoints()
        swapSec.cancel:SetPoint("TOPLEFT", 8, -(y + 2))
    end
    swapSec.body:SetHeight(y + ((failed or running) and 28 or 0) + 2)
end

local function buildSwap()
    swapSec.retry = UI:Button(swapSec.body, "Try another host", 120, function(self)
        if self.layer and L():Swap(self.layer) then refresh() end
    end)
    swapSec.retry:SetHeight(22)
    swapSec.cancel = UI:FlatButton(swapSec.body, "Cancel", 70, cancelSwap)
    swapSec.retry:Hide()
    swapSec.cancel:Hide()
end

local function fillHosting()
    local cfg = L().Settings()
    local status = not cfg.host and (DIM .. "Off|r") or (L().Grouped() and (UI.Mid() .. "Paused, in a group|r")
        or (UI.Good() .. "On|r"))
    hostSec.bar.right:SetText(status)
    for _, cb in ipairs(hostSec.checks) do cb:SetChecked(cfg[cb.field] == true) end
    hostSec.count:SetText("Hosted, " .. L():HostedCount() .. " of " .. L().HOST_LIMIT .. " per " ..
        math.floor(L().HOST_WINDOW / 60) .. " min")
end

local function buildHosting()
    hostSec.checks = {}
    local y = 2
    for _, o in ipairs({ { "host", "Host swaps", "Invite guildmates asking for this layer, paused while in a group" },
        { "accept", "Accept host invites", "Guild hosts only" }, { "leave", "Leave group after", "Once moved" },
        { "combat", "Pause in combat", "No hosting while fighting" } }) do
        local cb = CreateFrame("CheckButton", nil, hostSec.body, "UICheckButtonTemplate")
        cb:SetSize(22, 22)
        cb:SetPoint("TOPLEFT", 4, -y)
        cb.field = o[1]
        local label = UI:Text(hostSec.body, "GameFontHighlight", o[2])
        label:SetPoint("LEFT", cb, "RIGHT", 2, 0)
        cb:SetScript("OnClick", function(self)
            L().Settings()[self.field] = self:GetChecked() and true or false
            fillHosting()
            if self.field == "host" then L():Reshare() end
        end)
        cb:SetScript("OnEnter", function(self)
            ns.TipOwner(self)
            GameTooltip:SetText(o[3])
            GameTooltip:Show()
        end)
        cb:SetScript("OnLeave", GameTooltip_Hide)
        hostSec.checks[#hostSec.checks + 1] = cb
        y = y + 24
    end
    hostSec.count = UI:Text(hostSec.body, "GameFontDisableSmall")
    hostSec.count:SetPoint("TOPLEFT", 8, -(y + 4))
    hostSec.body:SetHeight(y + 22)
end

------------------------------------------------------------------------------------------------------------
-- Refresh
------------------------------------------------------------------------------------------------------------

refresh = function()
    if not page or not page:IsVisible() then return end
    local byLayer, unknown = {}, {}
    local online, count = {}, 0
    for _, m in ipairs(ns.Roster and ns.Roster:GetMembers() or {}) do
        if m.online then online[m.key] = m end
    end
    online[me()] = online[me()] or { key = me(), hasGhost = true }
    for key, m in pairs(online) do
        count = count + 1
        local seen = L().members[key]
        local text = (UI.MemberName(key) .. " " .. (seen and seen.z or m.zone or "")):lower()
        if query == "" or text:find(query, 1, true) then
            if seen and seen.l then
                byLayer[seen.l] = byLayer[seen.l] or {}
                table.insert(byLayer[seen.l], key)
            else
                unknown[#unknown + 1] = { key, m.hasGhost }
            end
        end
    end
    local layers = {}
    for layer, keys in pairs(byLayer) do
        table.sort(keys, function(a, b) return UI.MemberName(a) < UI.MemberName(b) end)
        layers[#layers + 1] = layer
    end
    if L().mine and not byLayer[L().mine] then
        byLayer[L().mine] = {}
        layers[#layers + 1] = L().mine
    end
    table.sort(layers, function(a, b) return a < b end)
    for i, layer in ipairs(layers) do fillColumn(column(i), layer, byLayer[layer]) end
    for i = #layers + 1, #columns do columns[i]:Hide() end
    local tallest = placeColumns(#layers)
    page.empty:SetShown(#layers == 0)
    -- With few layers known, a line under the cards says where the rest come from.
    local quiet = 0
    for _, u in ipairs(unknown) do
        if not u[2] then quiet = quiet + 1 end
    end
    page.hint:ClearAllPoints()
    page.hint:SetPoint("TOPLEFT", scroll, "TOPLEFT", 4, -(tallest + 12))
    page.hint:SetPoint("RIGHT", scroll, "RIGHT", -4, 0)
    page.hint:SetText("Other layers show as members with GHOST target creatures." ..
        (quiet > 0 and ("|n" .. quiet .. " online without GHOST, never placed on a layer.") or ""))
    page.hint:SetShown(#layers > 0 and #layers < 3)

    -- The toolbar: the player's layer and zone, how it was found, and how many are online.
    local mine = L().members[me()]
    if L().mine then
        header:SetText("Layer " .. short(L().mine) .. ", " .. (mine and mine.z or GetRealZoneText and
            GetRealZoneText() or ""))
        local seen = ago(mine and mine.at)
        headerNote:SetText("From targeted creatures" .. (seen ~= "" and (", " .. seen) or ""))
    else
        header:SetText("Layer not known")
        headerNote:SetText("Target any creature")
    end
    onlineText:SetText(count .. " online")

    fillSwap()
    fillHosting()
    table.sort(unknown, function(a, b) return UI.MemberName(a[1]) < UI.MemberName(b[1]) end)
    local list = {}
    for _, u in ipairs(unknown) do
        list[#list + 1] = { role(u[1]) .. coloured(u[1]), u[2] and "No NPC seen" or "No GHOST" }
    end
    if #list == 0 then list[1] = { DIM .. "None|r" } end
    unknownSec.bar.right:SetText(tostring(#unknown))
    unknownSec.body:SetHeight(lines(unknownSec, list) + 2)
    list = {}
    for _, w in ipairs(L().swaps) do
        list[#list + 1] = { (w.ok and "" or UI.Bad()) .. UI.MemberName(w.who or me()) .. " " .. DIM ..
            short(w.from) .. " > " .. short(w.to) .. ", " .. UI.MemberName(w.host) .. "|r", clock(w.at) }
    end
    if #list == 0 then list[1] = { DIM .. "None yet|r" } end
    recentSec.bar.right:SetText(tostring(#L().swaps))
    recentSec.body:SetHeight(lines(recentSec, list) + 2)
    relayout()
end

local function build(container)
    page = container
    local search = UI:CreateSearchBox(page, "Search members and zones", function(text)
        query = text
        refresh()
    end)
    header = UI:Text(page.toolbar, "GameFontNormalLarge")
    header:SetPoint("LEFT", search, "RIGHT", 14, 0)
    UI.Accent(header)
    headerNote = UI:Text(page.toolbar, "GameFontDisable")
    headerNote:SetPoint("LEFT", header, "RIGHT", 10, -1)
    onlineText = UI:Text(page.toolbar, "GameFontHighlight")
    onlineText:SetPoint("RIGHT", -10, 0)

    side = CreateFrame("Frame", nil, page)
    side:SetPoint("TOPRIGHT", -4, -4)
    side:SetPoint("BOTTOMRIGHT", -4, 4)
    side:SetWidth(SIDE_WIDTH)
    local sbg = side:CreateTexture(nil, "BACKGROUND")
    sbg:SetAllPoints()
    sbg:SetColorTexture(0, 0, 0, 0.25)
    sideBody = CreateFrame("Frame", nil, side)
    sideBody:SetPoint("TOPLEFT", 16, 0)
    sideBody:SetPoint("BOTTOMRIGHT")
    swapSec = section("swap", "Swap")
    buildSwap()
    hostSec = section("hosting", "Hosting")
    buildHosting()
    unknownSec = section("unknown", "Not reported")
    recentSec = section("recent", "Recent swaps")
    UI:FoldColumn(side, { key = "layers.side", label = "Layers", width = SIDE_WIDTH, side = "right",
        hide = { sideBody } })

    scroll = CreateFrame("ScrollFrame", nil, page)
    scroll:SetPoint("TOPLEFT", 4, -4)
    scroll:SetPoint("BOTTOMRIGHT", side, "BOTTOMLEFT", -GAP, 0)
    holder = CreateFrame("Frame", nil, scroll)
    holder:SetSize(600, 1)
    scroll:SetScrollChild(holder)
    scroll:SetScript("OnSizeChanged", function(_, _, h)
        holder:SetHeight(h)
        refresh()
    end)
    -- The columns run sideways, so the mouse wheel scrolls them left and right.
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local max = math.max(0, holder:GetWidth() - self:GetWidth())
        self:SetHorizontalScroll(math.max(0, math.min(max, self:GetHorizontalScroll() - delta * 60)))
    end)
    page.empty = UI:Text(page, "GameFontDisable", "No layers seen yet, target any creature")
    page.empty:SetPoint("TOPLEFT", scroll, "TOPLEFT", 10, -10)
    UI.Tint(page.empty, "dim")
    page.hint = UI:Text(page, "GameFontDisable")
    page.hint:SetJustifyH("LEFT")
    page.hint:SetSpacing(3)

    page:HookScript("OnShow", refresh)
    -- Layer messages come in bursts as guildmates move; the page is drawn once per burst.
    local soon = UI.Settled(function() refresh() end, 0.3)
    ns.RegisterCallback(page, "LAYERS_CHANGED", soon)
    ns.RegisterCallback(page, "ROSTER_UPDATED", soon)
    refresh()
end

UI:RegisterPage({ key = "layers", label = "Layers", order = 90, build = build })
