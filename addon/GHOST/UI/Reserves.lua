local ADDON, ns = ...
local UI = ns.UI

local ROW_HEIGHT = 22
local ACTIONS = 64
local ITEM_WIDTH = 280
local DROPS_WIDTH = 48
local SLOT_WIDTH = 80
local BOSS_WIDTH = 170
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local WISH_MAX = ns.Ledger and ns.Ledger.WISH_MAX or 15

local function Ledger() return ns.Ledger end
local function me() return ns:PlayerKey() end

local function char()
    ns.char = ns.char or {}
    ns.char.wish = ns.char.wish or {}
    return ns.char
end

function UI.Wished(raid, id)
    raid = ns.WishKey and ns.WishKey(raid) or raid
    for i, v in ipairs(char().wish[raid] or {}) do
        if v == id then return i end
    end
    return nil
end

local function sameList(a, b)
    a, b = a or {}, b or {}
    if #a ~= #b then return false end
    for i = 1, #a do
        if a[i] ~= b[i] then return false end
    end
    return true
end

function UI.ShareWishes()
    local L = Ledger()
    local key = me()
    if not L or not key then return 0 end
    local shared = L:Wishes(key)
    local list = {}
    for raid, ids in pairs(char().wish) do
        if not sameList(ids, shared[raid]) then
            list[#list + 1] = { "wish", { raid = raid, items = table.concat(ids, ",") } }
        end
    end
    for raid in pairs(shared) do
        if not char().wish[raid] then list[#list + 1] = { "wish", { raid = raid, items = "" } } end
    end
    if #list == 0 then return 0 end
    return L:AddMany(list)
end

local shareToken = 0
local function shareSoon()
    shareToken = shareToken + 1
    local token = shareToken
    C_Timer.After(5, function()
        if token == shareToken then UI.ShareWishes() end
    end)
end

function UI.ToggleWish(raid, id)
    raid = ns.WishKey and ns.WishKey(raid) or raid
    local w = char().wish
    w[raid] = w[raid] or {}
    local at = UI.Wished(raid, id)
    if at then
        table.remove(w[raid], at)
    elseif #w[raid] < WISH_MAX then
        w[raid][#w[raid] + 1] = id
    end
    if #w[raid] == 0 then w[raid] = nil end
    shareSoon()
end

ns:On("PLAYER_LOGIN", function()
    C_Timer.After(90, function()
        local L = Ledger()
        local key = me()
        if L and key and not next(char().wish) then
            for raid, ids in pairs(L:Wishes(key)) do
                local copy = {}
                for i, id in ipairs(ids) do copy[i] = id end
                char().wish[raid] = copy
            end
        end
        UI.ShareWishes()
    end)
end)

function UI.ReserveNights(raid)
    local L = Ledger()
    if not L then return {} end
    local now = L:Now()
    local out = {}
    for _, ev in ipairs(L:Events(math.floor(now / L.DAY), 28)) do
        local team = ev.team and L:State().teams[ev.team]
        if team and team.members[me()] and not ev.cancelled and ev.at > now and not L:Run(ev.id)
            and L:RuleFor(ev.team) == "sr" then
            if raid == nil or (ev.raid or "") == raid then out[#out + 1] = ev end
        end
    end
    return out
end

function UI.NeedsReserves(raid)
    for _, ev in ipairs(UI.ReserveNights(raid)) do
        if #(Ledger():Reserves(ev.id)[me()] or {}) == 0 then return true end
    end
    return false
end

function UI.HeldReserves(raid)
    local nights = UI.ReserveNights(raid)
    local allowed
    for _, ev in ipairs(nights) do
        local team = Ledger():State().teams[ev.team]
        allowed = math.min(allowed or 99, team.srMax or 1)
    end
    local held = nights[1] and Ledger():Reserves(nights[1].id)[me()] or {}
    return held, allowed or 0, nights
end

local function saveReserves(raid, ids)
    local writes = {}
    for _, ev in ipairs(UI.ReserveNights(raid)) do
        local team = Ledger():State().teams[ev.team]
        local list = {}
        for i = 1, math.min(#ids, team.srMax or 1) do list[i] = ids[i] end
        local items = table.concat(list, ",")
        if table.concat(Ledger():Reserves(ev.id)[me()] or {}, ",") ~= items then
            writes[#writes + 1] = { "reserve", { ev = ev.id, items = items } }
        end
    end
    if #writes == 0 then return true end
    return Ledger():AddMany(writes) == #writes
end

local function itemText(id, fallback)
    local name, link = ns.GetItemInfo(id)
    return link or name or fallback or ns.RaidItemName(id) or ("Item " .. id)
end

local function itemBits(id)
    local _, _, _, _, _, _, _, _, equipLoc, icon = ns.GetItemInfo(id)
    if not icon and ns.GetItemIcon then icon = ns.GetItemIcon(id) end
    local slot = type(equipLoc) == "string" and equipLoc ~= "" and _G[equipLoc] or ""
    return icon or QUESTION, slot
end

local bossOf = {}
local function bossFor(raid, id)
    local map = bossOf[raid]
    if not map then
        map = {}
        for _, g in ipairs(ns.Journal and ns.Journal.Drops(raid) or {}) do
            for _, it in ipairs(g[2]) do map[it.id] = map[it.id] or g[1] end
        end
        bossOf[raid] = map
    end
    return map[id]
end

local function dayText(ev)
    local L = Ledger()
    local days = math.floor(ev.at / L.DAY)
    local _, m, d = L._civil(days)
    return UI.WEEKDAYS[L._weekday(days)]:sub(1, 3) .. " " .. UI.MONTHS[m]:sub(1, 3) .. " " .. d
end

local function showTip(self)
    if not self.itemId then return end
    ns.TipOwner(self)
    GameTooltip:SetHyperlink("item:" .. self.itemId)
    GameTooltip:Show()
end

function UI.ToggleReserve(raid, id)
    local held, allowed, nights = UI.HeldReserves(raid)
    if #nights == 0 then return false end
    local ids, had = {}, false
    for _, v in ipairs(held) do
        if v == id then had = true else ids[#ids + 1] = v end
    end
    if not had then
        if #held >= allowed then return false end
        ids[#ids + 1] = id
    end
    return saveReserves(raid, ids)
end

function UI.BuildReserves(parent)
    local view = CreateFrame("Frame", nil, parent)
    view:SetAllPoints()
    view.title = UI:Text(view, "GameFontNormalLarge", "Reserves and wishlist")
    view.title:SetPoint("TOPLEFT", 4, -4)
    view.sub = UI:Text(view, "GameFontHighlightSmall")
    view.sub:SetPoint("TOPLEFT", view.title, "BOTTOMLEFT", 0, -4)
    view.sub:SetPoint("RIGHT", -4, 0)
    view.sub:SetJustifyH("LEFT")
    local head = CreateFrame("Frame", nil, view)
    head:SetPoint("TOPLEFT", 0, -46)
    head:SetPoint("TOPRIGHT", 0, -46)
    head:SetHeight(20)
    local headBg = head:CreateTexture(nil, "BACKGROUND")
    headBg:SetAllPoints()
    UI.Paint(headBg, "th")
    local function label(text, left, width, justify)
        local fs = UI:Text(head, "GameFontNormal", text)
        fs:SetPoint("LEFT", left, 0)
        if width then fs:SetWidth(width) end
        fs:SetJustifyH(justify or "LEFT")
        return fs
    end
    local x = 30 + ITEM_WIDTH
    label("Item", 8)
    label("Boss", x, BOSS_WIDTH - 4)
    label("Slot", x + BOSS_WIDTH, SLOT_WIDTH - 4)
    label("Drops", x + BOSS_WIDTH + SLOT_WIDTH, DROPS_WIDTH - 4, "CENTER")
    label("Status", x + BOSS_WIDTH + SLOT_WIDTH + DROPS_WIDTH + 6)
    view.head = head
    local scroll = UI:Scroll(view, 400)
    scroll:SetPoint("TOPLEFT", 0, -68)
    scroll:SetPoint("BOTTOMRIGHT")
    UI.UnderBar(scroll, 22, true)
    view.scroll = scroll
    view.rows = {}
    view.empty = UI:Text(view, "GameFontDisableLarge", "No reserves or wishlist yet")
    view.empty:SetPoint("CENTER", scroll, "CENTER")

    local function row(i)
        local r = view.rows[i]
        if r then return r end
        r = CreateFrame("Button", nil, scroll.content)
        r:SetHeight(ROW_HEIGHT)
        r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
        r:SetPoint("RIGHT")
        r.stripe = r:CreateTexture(nil, "BACKGROUND")
        r.stripe:SetAllPoints()
        UI.Shade(r.stripe, "stripe")
        r.head = r:CreateTexture(nil, "BACKGROUND")
        r.head:SetAllPoints()
        UI.Paint(r.head, "bar")
        UI.RowFill(r.head)
        local hl = r:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        UI.Shade(hl, "hover")
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(18, 18)
        r.icon:SetPoint("LEFT", 6, 0)
        r.text = UI:Text(r, "GameFontHighlight")
        r.text:SetJustifyH("LEFT")
        r.text:SetWordWrap(false)
        local function cell(left, width, justify, font)
            local fs = UI:Text(r, font or "GameFontDisable")
            fs:SetPoint("LEFT", left, 0)
            fs:SetWidth(width - 4)
            fs:SetJustifyH(justify)
            fs:SetWordWrap(false)
            return fs
        end
        local at = 30 + ITEM_WIDTH
        r.boss = cell(at, BOSS_WIDTH, "LEFT")
        r.slot = cell(at + BOSS_WIDTH, SLOT_WIDTH, "LEFT")
        r.drops = cell(at + BOSS_WIDTH + SLOT_WIDTH, DROPS_WIDTH, "CENTER", "GameFontHighlight")
        r.right = UI:Text(r, "GameFontHighlightSmall")
        r.right:SetWordWrap(false)
        r.up = UI:IconButton(r, "Interface\\ChatFrame\\UI-ChatIcon-ScrollUp-Up", 16, "Higher")
        r.up:SetPoint("RIGHT", -38, 0)
        r.down = UI:IconButton(r, "Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up", 16, "Lower")
        r.down:SetPoint("RIGHT", -22, 0)
        r.remove = UI:IconButton(r, UI.ICON_NO, 14, "Take off")
        r.remove:SetPoint("RIGHT", -4, 0)
        UI.ItemHover(r, showTip, r.icon, r.text)
        r:SetScript("OnClick", function(self) UI.LinkToChat(self.itemId) end)
        UI:ApplyFonts(r)
        view.rows[i] = r
        return r
    end

    local function plain(r, text, right, raid, id)
        r.text:SetText(text)
        r.head:Hide()
        r.itemId = id
        r.icon:SetShown(id ~= nil)
        r.text:ClearAllPoints()
        if id then
            local icon, slot = itemBits(id)
            r.icon:SetTexture(icon)
            r.text:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
            r.slot:SetText(slot)
            r.boss:SetText(bossFor(raid, id) or "")
            local dropped = ns.Loot and ns.Loot:DropCount(id) or 0
            r.drops:SetText(dropped > 0 and tostring(dropped) or "")
        else
            r.text:SetPoint("LEFT", 8, 0)
            r.slot:SetText("")
            r.boss:SetText("")
            r.drops:SetText("")
        end
        r.right:ClearAllPoints()
        r.right:SetPoint("RIGHT", -ACTIONS, 0)
        if id then
            r.right:SetPoint("LEFT", 36 + ITEM_WIDTH + BOSS_WIDTH + SLOT_WIDTH + DROPS_WIDTH, 0)
            r.right:SetJustifyH("LEFT")
            r.text:SetWidth(ITEM_WIDTH - 4)
        else
            r.right:SetPoint("LEFT", r.text, "RIGHT", 8, 0)
            r.right:SetJustifyH("RIGHT")
            r.text:SetWidth(math.min(420, (r.text:GetStringWidth() or 0) + 4))
        end
        r.right:SetText(right or "")
        r.up:Hide()
        r.down:Hide()
        r.remove:Hide()
    end

    function view:Refresh()
        bossOf = {}
        local n, any = 0, false
        local wishes = char().wish
        for _, raid in ipairs(ns.RAIDS or {}) do
            local name = raid.name
            local held, allowed, nights = UI.HeldReserves(name)
            local list = wishes[name] or {}
            if #nights > 0 or #list > 0 then
                any = true
                n = n + 1
                local h = row(n)
                plain(h, UI.Hex("gold") .. name .. "|r", "")
                h.head:Show()
                h.stripe:Hide()
                if #nights > 0 then
                    local team = Ledger():State().teams[nights[1].team]
                    h.right:SetText((UI.NeedsReserves(name) and (UI.Bad() .. "Picks needed|r, ") or "") ..
                        (team and (team.name .. ", ") or "") .. dayText(nights[1]))
                else
                    h.right:SetText(UI.Hex("dim") .. "No soft reserve night|r")
                end
                h:Show()
                if #nights > 0 then
                    for k = 1, math.max(#held, 1) do
                        n = n + 1
                        local r = row(n)
                        r.stripe:SetShown(k % 2 == 0)
                        local id = held[k]
                        if id then
                            plain(r, itemText(id), "Reserve " .. k .. " of " .. allowed, name, id)
                            r.remove:Show()
                            r.remove:SetScript("OnClick", function()
                                UI.ToggleReserve(name, id)
                                view:Refresh()
                            end)
                        else
                            plain(r, UI.Hex("dim") .. "No reserves yet, Reserve on the Journal's drops|r",
                                "0 of " .. allowed)
                        end
                        r:Show()
                    end
                end
                for i, id in ipairs(list) do
                    n = n + 1
                    local r = row(n)
                    r.stripe:SetShown(i % 2 == 0)
                    plain(r, i .. ". " .. itemText(id), "Wishlist", name, id)
                    r.up:Show()
                    r.down:Show()
                    r.remove:Show()
                    r.up:SetEnabled(i > 1)
                    r.down:SetEnabled(i < #list)
                    r.up:SetScript("OnClick", function()
                        list[i], list[i - 1] = list[i - 1], list[i]
                        view:Refresh()
                    end)
                    r.down:SetScript("OnClick", function()
                        list[i], list[i + 1] = list[i + 1], list[i]
                        view:Refresh()
                    end)
                    r.remove:SetScript("OnClick", function()
                        table.remove(list, i)
                        view:Refresh()
                    end)
                    r:Show()
                end
            end
        end
        for i = n + 1, #self.rows do self.rows[i]:Hide() end
        scroll:Fit(n * ROW_HEIGHT)
        self.head:SetShown(any)
        self.empty:SetShown(not any)
        local loose = #UI.ReserveNights("")
        self.sub:SetText("Reserve and wishlist drops on the Journal, most wanted first" ..
            (loose > 0 and (", " .. UI.Hex("warn") .. loose .. " soft reserve night" .. (loose == 1 and "" or "s")
                .. " with no raid set|r") or ""))
    end

    return view
end
