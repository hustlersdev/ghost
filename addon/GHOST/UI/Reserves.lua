-- Reserves is the Raids page's Soft reserves tab: the player's own reserves and wishlist across every raid, raid by
-- raid. Items are reserved and wishlisted from the Journal's rows; this tab is where they are reviewed, ranked and
-- taken off. Reserves are the ledger's own "reserve" entries, one set for every soft reserve night of that raid the
-- player is on, so the Calendar, the raid's roll window and the guild all see the same picks. The wishlist is the
-- player's own ranked list of wanted items, kept on the character. The tab glows while a soft reserve night the
-- player is on still has no picks. Parker, 2026-12-10; summary tab, 2026-12-12.

local ADDON, ns = ...
local UI = ns.UI

local ROW_HEIGHT = 22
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

-- ToggleReserve puts an item on the player's reserves for a raid or takes it off, on every open night of the raid.
-- It returns false when the reserves are full or no night is open.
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
    local scroll = UI:Scroll(view, 400)
    scroll:SetPoint("TOPLEFT", 0, -46)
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
        r.text = UI:Text(r, "GameFontHighlight")
        r.text:SetPoint("LEFT", 8, 0)
        r.text:SetPoint("RIGHT", -260, 0)
        r.text:SetJustifyH("LEFT")
        r.text:SetWordWrap(false)
        r.right = UI:Text(r, "GameFontHighlightSmall")
        r.right:SetPoint("RIGHT", -60, 0)
        r.right:SetJustifyH("RIGHT")
        r.up = UI:IconButton(r, "Interface\\ChatFrame\\UI-ChatIcon-ScrollUp-Up", 16, "Higher")
        r.up:SetPoint("RIGHT", -38, 0)
        r.down = UI:IconButton(r, "Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up", 16, "Lower")
        r.down:SetPoint("RIGHT", -22, 0)
        r.remove = UI:IconButton(r, UI.ICON_NO, 14, "Take off")
        r.remove:SetPoint("RIGHT", -4, 0)
        r:SetScript("OnEnter", showTip)
        r:SetScript("OnLeave", GameTooltip_Hide)
        UI:ApplyFonts(r)
        view.rows[i] = r
        return r
    end

    local function plain(r, text, right)
        r.head:Hide()
        r.itemId = nil
        r.text:SetText(text)
        r.right:SetText(right or "")
        r.up:Hide()
        r.down:Hide()
        r.remove:Hide()
    end

    function view:Refresh()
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
                            plain(r, itemText(id), "Reserve " .. k .. " of " .. allowed)
                            r.itemId = id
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
                    plain(r, i .. ". " .. itemText(id), "Wishlist")
                    r.itemId = id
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
        self.empty:SetShown(not any)
        local loose = #UI.ReserveNights("")
        self.sub:SetText("Reserve and wishlist drops on the Journal, most wanted first" ..
            (loose > 0 and (", " .. UI.Hex("warn") .. loose .. " soft reserve night" .. (loose == 1 and "" or "s")
                .. " with no raid set|r") or ""))
    end

    return view
end
