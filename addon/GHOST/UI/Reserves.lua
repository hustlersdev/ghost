-- Reserves is the Loot page's Soft reserves tab: a drawer of Forever's raids on the left, the picked raid's loot by
-- boss in the middle, and the player's wishlist for that raid on the right. Reserves are the ledger's own "reserve"
-- entries, one set for every soft reserve night of that raid the player is on, so the Calendar, the raid's roll
-- window and the guild all see the same picks. The wishlist is the player's own ranked list of wanted items, kept
-- on the character. The tab glows while a soft reserve night the player is on still has no picks. Parker,
-- 2026-12-10.

local ADDON, ns = ...
local UI = ns.UI

local ROW_HEIGHT = 22
local RAID_WIDTH = 170
local WISH_WIDTH = 230
local WISH_MAX = 15

local function Ledger() return ns.Ledger end
local function me() return ns:PlayerKey() end

local function char()
    ns.char = ns.char or {}
    ns.char.wish = ns.char.wish or {}
    return ns.char
end

-- Wished says where an item stands on the player's wishlist for a raid, or nil; ToggleWish puts it on or takes it
-- off, for the Journal tab as well as this one.
function UI.Wished(raid, id)
    for i, v in ipairs(char().wish[raid] or {}) do
        if v == id then return i end
    end
    return nil
end

function UI.ToggleWish(raid, id)
    local w = char().wish
    w[raid] = w[raid] or {}
    local at = UI.Wished(raid, id)
    if at then
        table.remove(w[raid], at)
    elseif #w[raid] < WISH_MAX then
        w[raid][#w[raid] + 1] = id
    end
end

-- The soft reserve nights the player still picks for: on a team under soft reserve, not cancelled, not started.
-- raid narrows them to one raid; "" is a night with no raid set.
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

-- NeedsReserves says whether a soft reserve night the player is on has no picks yet, for one raid or any.
function UI.NeedsReserves(raid)
    for _, ev in ipairs(UI.ReserveNights(raid)) do
        if #(Ledger():Reserves(ev.id)[me()] or {}) == 0 then return true end
    end
    return false
end

-- The picks held for a raid: those of its first open night, since saving writes the same set to every night.
local function heldFor(raid)
    local nights = UI.ReserveNights(raid)
    local allowed
    for _, ev in ipairs(nights) do
        local team = Ledger():State().teams[ev.team]
        allowed = math.min(allowed or 99, team.srMax or 1)
    end
    local held = nights[1] and Ledger():Reserves(nights[1].id)[me()] or {}
    return held, allowed or 0, nights
end

-- SaveReserves writes the picks to every open night of the raid, each cut to its team's own limit.
local function saveReserves(raid, ids)
    -- One write covers every night whose picks change, and a night that already holds them is left alone.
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

function UI.BuildReserves(parent)
    local view = CreateFrame("Frame", nil, parent)
    view:SetAllPoints()
    local picked = char().srRaid or (ns.RAIDS and ns.RAIDS[1] and ns.RAIDS[1].name)

    -- The raid drawer.
    local side = CreateFrame("Frame", nil, view)
    side:SetPoint("TOPLEFT")
    side:SetPoint("BOTTOMLEFT")
    side:SetWidth(RAID_WIDTH)
    local sideBg = side:CreateTexture(nil, "BACKGROUND")
    sideBg:SetAllPoints()
    UI.Shade(sideBg, "well")
    local raidBar = UI:SectionBar(side, "Raids")
    raidBar:SetPoint("TOPLEFT")
    raidBar:SetPoint("TOPRIGHT", -16, 0)
    local raidList = CreateFrame("Frame", nil, side)
    raidList:SetPoint("TOPLEFT", raidBar, "BOTTOMLEFT", 0, -4)
    raidList:SetPoint("BOTTOMRIGHT", -16, 0)
    view.raidButtons = {}
    for i, raid in ipairs(ns.RAIDS or {}) do
        local b = CreateFrame("Button", nil, raidList)
        b:SetHeight(38)
        b:SetPoint("TOPLEFT", 0, -(i - 1) * 40)
        b:SetPoint("RIGHT")
        b.sel = b:CreateTexture(nil, "BACKGROUND")
        b.sel:SetAllPoints()
        UI.Shade(b.sel, "selected")
        local hl = b:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        UI.Shade(hl, "hover")
        b.name = UI:Text(b, "GameFontNormal", raid.name)
        b.name:SetPoint("TOPLEFT", 8, -5)
        b.sub = UI:Text(b, "GameFontDisableSmall")
        b.sub:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -3)
        b.raid = raid.name
        b:SetScript("OnClick", function()
            picked = raid.name
            char().srRaid = picked
            view:Refresh()
        end)
        view.raidButtons[i] = b
    end
    UI:FoldColumn(side, { key = "loot.raids", label = "Raids", width = RAID_WIDTH, hide = { raidBar, raidList } })

    -- The wishlist.
    local wish = CreateFrame("Frame", nil, view)
    wish:SetPoint("TOPRIGHT")
    wish:SetPoint("BOTTOMRIGHT")
    wish:SetWidth(WISH_WIDTH)
    local wishBar = UI:SectionBar(wish, "Wishlist")
    wishBar:SetPoint("TOPLEFT")
    wishBar:SetPoint("TOPRIGHT")
    local wishHelp = UI:Text(wish, "GameFontDisableSmall", "Most wanted first")
    wishHelp:SetPoint("TOPLEFT", wishBar, "BOTTOMLEFT", 6, -6)
    view.wishRows = {}

    -- The raid's loot.
    local main = CreateFrame("Frame", nil, view)
    main:SetPoint("TOPLEFT", side, "TOPRIGHT", 6, 0)
    main:SetPoint("BOTTOMRIGHT", wish, "BOTTOMLEFT", -8, 0)
    view.title = UI:Text(main, "GameFontNormalLarge")
    view.title:SetPoint("TOPLEFT", 4, -4)
    view.count = UI:Text(main, "GameFontHighlight")
    view.count:SetPoint("TOPRIGHT", -4, -6)
    view.nights = UI:Text(main, "GameFontHighlightSmall")
    view.nights:SetPoint("TOPLEFT", view.title, "BOTTOMLEFT", 0, -4)
    view.nights:SetPoint("RIGHT", -4, 0)
    view.nights:SetJustifyH("LEFT")
    local scroll = UI:Scroll(main, 400)
    scroll:SetPoint("TOPLEFT", 0, -46)
    scroll:SetPoint("BOTTOMRIGHT")
    UI.UnderBar(scroll, 22, true)
    view.scroll = scroll
    view.rows = {}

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
        r.text = UI:Text(r, "GameFontHighlight")
        r.text:SetPoint("LEFT", 8, 0)
        r.text:SetPoint("RIGHT", -170, 0)
        r.text:SetJustifyH("LEFT")
        r.text:SetWordWrap(false)
        r.reserve = UI:FlatButton(r, "Reserve", 80)
        r.reserve:SetHeight(18)
        r.reserve:SetPoint("RIGHT", -4, 0)
        r.want = UI:FlatButton(r, "Wishlist", 80)
        r.want:SetHeight(18)
        r.want:SetPoint("RIGHT", r.reserve, "LEFT", -4, 0)
        r:SetScript("OnEnter", showTip)
        r:SetScript("OnLeave", GameTooltip_Hide)
        view.rows[i] = r
        return r
    end

    local function wishRow(i)
        local r = view.wishRows[i]
        if r then return r end
        r = CreateFrame("Button", nil, wish)
        r:SetHeight(20)
        r:SetPoint("TOPLEFT", wishHelp, "BOTTOMLEFT", -6, -6 - (i - 1) * 20)
        r:SetPoint("RIGHT")
        r.stripe = r:CreateTexture(nil, "BACKGROUND")
        r.stripe:SetAllPoints()
        UI.Shade(r.stripe, "stripe")
        r.stripe:SetShown(i % 2 == 1)
        r.text = UI:Text(r, "GameFontHighlightSmall")
        r.text:SetPoint("LEFT", 6, 0)
        r.text:SetPoint("RIGHT", -52, 0)
        r.text:SetJustifyH("LEFT")
        r.text:SetWordWrap(false)
        r.up = UI:IconButton(r, "Interface\\ChatFrame\\UI-ChatIcon-ScrollUp-Up", 16, "Higher")
        r.up:SetPoint("RIGHT", -34, 0)
        r.down = UI:IconButton(r, "Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up", 16, "Lower")
        r.down:SetPoint("RIGHT", -18, 0)
        r.remove = UI:IconButton(r, UI.ICON_NO, 14, "Take off the wishlist")
        r.remove:SetPoint("RIGHT", -2, 0)
        r:SetScript("OnEnter", showTip)
        r:SetScript("OnLeave", GameTooltip_Hide)
        view.wishRows[i] = r
        return r
    end

    local function wishList()
        local w = char().wish
        w[picked] = w[picked] or {}
        return w[picked]
    end

    function view:Refresh()
        if not picked then return end
        for _, b in ipairs(self.raidButtons) do
            b.sel:SetShown(b.raid == picked)
            local nights = UI.ReserveNights(b.raid)
            local needs = UI.NeedsReserves(b.raid)
            b.sub:SetText(#nights == 0 and "No soft reserve nights"
                or (needs and (UI.Bad() .. "Picks needed|r") or (UI.Good() .. "Reserves picked|r")))
            UI.Glow(b, needs)
        end

        local held, allowed, nights = heldFor(picked)
        local isHeld = {}
        for _, id in ipairs(held) do isHeld[id] = true end
        self.title:SetText(picked)
        self.count:SetText(#nights > 0 and ("Reserves " .. #held .. " of " .. allowed) or "")
        local lines = {}
        for _, ev in ipairs(nights) do
            local team = Ledger():State().teams[ev.team]
            lines[#lines + 1] = team.name .. ", " .. dayText(ev)
        end
        local loose = #UI.ReserveNights("")
        self.nights:SetText((#lines > 0 and ("For " .. table.concat(lines, "; ")) or
            "No soft reserve night for this raid on the calendar; the wishlist still keeps")
            .. (loose > 0 and ("|n" .. UI.Hex("dim") .. loose .. " soft reserve night" .. (loose == 1 and "" or "s")
                .. " with no raid set, its leader sets the raid in Change night|r") or ""))

        local wishes = wishList()
        local wished = {}
        for i, id in ipairs(wishes) do wished[id] = i end

        local n = 0
        for _, entry in ipairs(ns.RaidLoot and ns.RaidLoot(picked) or {}) do
            n = n + 1
            local h = row(n)
            h.head:Show()
            h.stripe:Hide()
            h.text:SetText(UI.Hex("gold") .. entry[1] .. "|r")
            h.itemId = nil
            h.reserve:Hide()
            h.want:Hide()
            h:Show()
            for k, it in ipairs(entry[2]) do
                n = n + 1
                local r = row(n)
                r.head:Hide()
                r.stripe:SetShown(k % 2 == 0)
                r.itemId = it.id
                local unsure = it.unconfirmed and (UI.Hex("dim") .. ", unconfirmed|r") or ""
                r.text:SetText(itemText(it.id, it.name) .. unsure)
                r.reserve:Show()
                r.reserve:SetOn(isHeld[it.id] or false)
                r.reserve:SetEnabled(#nights > 0 and (isHeld[it.id] or #held < allowed))
                r.reserve:SetScript("OnClick", function()
                    local ids = {}
                    for _, id in ipairs(held) do
                        if id ~= it.id then ids[#ids + 1] = id end
                    end
                    if not isHeld[it.id] then ids[#ids + 1] = it.id end
                    saveReserves(picked, ids)
                    view:Refresh()
                end)
                r.want:Show()
                r.want:SetOn(wished[it.id] ~= nil)
                r.want:SetScript("OnClick", function()
                    if wished[it.id] then
                        table.remove(wishes, wished[it.id])
                    elseif #wishes < WISH_MAX then
                        wishes[#wishes + 1] = it.id
                    end
                    view:Refresh()
                end)
                r:Show()
            end
        end
        if n == 0 then
            n = 1
            local r = row(1)
            r.head:Hide()
            r.stripe:Hide()
            r.itemId = nil
            r.text:SetText(UI.Hex("dim") .. "No drops known for this raid yet|r")
            r.reserve:Hide()
            r.want:Hide()
            r:Show()
        end
        for i = n + 1, #self.rows do self.rows[i]:Hide() end
        scroll:Fit(n * ROW_HEIGHT)

        for i, id in ipairs(wishes) do
            local r = wishRow(i)
            r.itemId = id
            r.text:SetText(i .. ". " .. itemText(id))
            r.up:SetEnabled(i > 1)
            r.down:SetEnabled(i < #wishes)
            r.up:SetScript("OnClick", function()
                wishes[i], wishes[i - 1] = wishes[i - 1], wishes[i]
                view:Refresh()
            end)
            r.down:SetScript("OnClick", function()
                wishes[i], wishes[i + 1] = wishes[i + 1], wishes[i]
                view:Refresh()
            end)
            r.remove:SetScript("OnClick", function()
                table.remove(wishes, i)
                view:Refresh()
            end)
            r:Show()
        end
        for i = #wishes + 1, #self.wishRows do self.wishRows[i]:Hide() end
        wishHelp:SetText(#wishes == 0 and "Wishlist an item from the raid's loot" or "Most wanted first")
    end

    return view
end
