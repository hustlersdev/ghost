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

function UI.ShareWishesSoon() shareSoon() end

local ownedAt, watching = {}, false

local function owned(id)
    if ns.GetItemCount and (ns.GetItemCount(id) or 0) > 0 then return true end
    if GetInventoryItemLink then
        for slot = 1, 19 do
            local link = GetInventoryItemLink("player", slot)
            if link and tonumber(link:match("item:(%d+)")) == id then return true end
        end
    end
    return false
end

function UI.ClearAcquiredWishes()
    if not watching then return 0 end
    local w = char().wish
    local gone = {}
    for place, ids in pairs(w) do
        for i = #ids, 1, -1 do
            local id = ids[i]
            if ownedAt[id] == nil then
                ownedAt[id] = owned(id)
            elseif not ownedAt[id] and owned(id) then
                table.remove(ids, i)
                gone[#gone + 1] = id
            end
        end
        if #ids == 0 then w[place] = nil end
    end
    for _, id in ipairs(gone) do
        ownedAt[id] = nil
        local _, link = ns.GetItemInfo(id)
        ns:Print((link or ("Item " .. id)) .. " came off the wishlist")
    end
    if #gone > 0 then
        shareSoon()
        if UI.RefreshLootPage then UI.RefreshLootPage() end
    end
    return #gone
end

function UI.WatchWishes()
    ownedAt = {}
    watching = true
    for _, ids in pairs(char().wish) do
        for _, id in ipairs(ids) do ownedAt[id] = owned(id) end
    end
end

local clearSoon = false
local function onBags()
    if clearSoon or not C_Timer then return end
    clearSoon = true
    C_Timer.After(1, function()
        clearSoon = false
        UI.ClearAcquiredWishes()
    end)
end
ns:On("BAG_UPDATE_DELAYED", onBags)
ns:On("PLAYER_EQUIPMENT_CHANGED", onBags)

function UI.ToggleWish(raid, id)
    raid = ns.WishKey and ns.WishKey(raid) or raid
    local w = char().wish
    w[raid] = w[raid] or {}
    local at = UI.Wished(raid, id)
    if at then
        table.remove(w[raid], at)
    elseif #w[raid] < WISH_MAX then
        w[raid][#w[raid] + 1] = id
        ownedAt[id] = owned(id)
    end
    if #w[raid] == 0 then w[raid] = nil end
    shareSoon()
end

function UI.DropWish(place, id)
    if not UI.Wished(place, id) then return false end
    UI.ToggleWish(place, id)
    return true
end

function UI.WishMenu(owner, place, id, done)
    if not UI.Wished(place, id) then return false end
    local name = ns.GetItemInfo(id) or (ns.RaidItemName and ns.RaidItemName(id)) or ("Item " .. id)
    UI:Menu(owner, { { name, nil, title = true }, { "Remove from wishlist", function()
        UI.DropWish(place, id)
        if done then done() end
    end } })
    return true
end

ns:On("PLAYER_LOGIN", function()
    C_Timer.After(10, UI.WatchWishes)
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
    if link then return link end
    local plain = "[" .. (name or fallback or ns.RaidItemName(id) or ("Item " .. id)) .. "]"
    return UI.QualityName and UI.QualityName(id, plain, 4) or plain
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

function UI.HardHeldFor(raid, id)
    local L = Ledger()
    if not (L and L.HardReserve) then return nil end
    for _, ev in ipairs(UI.ReserveNights(raid)) do
        local held = L:HardReserve(ev.team, id)
        if held then return held, ev.team end
    end
    return nil
end

function UI.HardText(held)
    if not held then return "" end
    return held.to and ("For " .. UI.ColoredName(held.to)) or "For the guild bank"
end

function UI.ToggleReserve(raid, id)
    local held, allowed, nights = UI.HeldReserves(raid)
    if #nights == 0 then return false end
    local ids, had = {}, false
    for _, v in ipairs(held) do
        if v == id then had = true else ids[#ids + 1] = v end
    end
    if not had then
        if #held >= allowed or UI.HardHeldFor(raid, id) then return false end
        ids[#ids + 1] = id
    end
    return saveReserves(raid, ids)
end

local sources
local function sourceOf(id)
    if not sources then
        sources = {}
        for _, inst in ipairs(ns.Journal and ns.Journal.Instances() or {}) do
            for _, g in ipairs(ns.Journal.Drops(inst.name)) do
                for _, it in ipairs(g[2]) do
                    if not sources[it.id] then sources[it.id] = { inst.name, g[1] } end
                end
            end
        end
    end
    local hit = sources[id]
    if hit then return hit[1], hit[2] end
end

local function wishPlaces()
    local seen, out = {}, {}
    local wishes = char().wish
    for _, raid in ipairs(ns.RAIDS or {}) do
        seen[raid.name] = true
        out[#out + 1] = raid.name
    end
    local rest = {}
    for key in pairs(wishes) do
        if not seen[key] then rest[#rest + 1] = key end
    end
    table.sort(rest)
    for _, key in ipairs(rest) do out[#out + 1] = key end
    return out
end

local function demand()
    local L = Ledger()
    local st = L:State()
    local out = {}
    local function entry(id)
        out[id] = out[id] or { wish = {}, res = {}, hard = {} }
        return out[id]
    end
    for key, places in pairs(st.wishes or {}) do
        for place, ids in pairs(places) do
            for _, id in ipairs(ids) do
                local e = entry(id)
                e.wish[#e.wish + 1] = key
                e.place = e.place or place
            end
        end
    end
    local now = L:Now()
    for _, ev in ipairs(L:Events(math.floor(now / L.DAY), 28)) do
        if not ev.cancelled and ev.at > now then
            for key, ids in pairs(L:Reserves(ev.id)) do
                for _, id in ipairs(ids) do
                    local e = entry(id)
                    local dup = false
                    for _, k in ipairs(e.res) do
                        if k == key then dup = true end
                    end
                    if not dup then e.res[#e.res + 1] = key end
                    e.place = e.place or ev.raid
                end
            end
        end
    end
    for teamId, items in pairs(st.hardres or {}) do
        for id, held in pairs(items) do
            local e = entry(id)
            e.hard[#e.hard + 1] = { team = teamId, to = held.to }
        end
    end
    return out
end

local function teamsIRun()
    local L = Ledger()
    local officer = L:IsOfficerKey(me())
    local out = {}
    for id, team in pairs(L:State().teams) do
        if officer or L:RunsTeam(id) then out[#out + 1] = team end
    end
    table.sort(out, function(a, b) return (a.name or "") < (b.name or "") end)
    return out
end

local function setHard(teamId, id, to)
    return Ledger():Add("hardres", { team = teamId, item = id, to = to })
end

local function hardMenu(owner, id, done)
    local items = { { itemText(id), nil, title = true } }
    for _, team in ipairs(teamsIRun()) do
        local held = Ledger():HardReserve(team.id, id)
        items[#items + 1] = { team.name, nil, title = true }
        items[#items + 1] = { "For a player…", function()
            UI:PickMembers({
                title = "Hard reserve for " .. team.name,
                action = "Hard reserve",
                single = true,
                onPick = function(keys)
                    if not setHard(team.id, id, keys[1]) then return "Not saved" end
                    done()
                end,
            })
        end }
        items[#items + 1] = { "For the guild bank", function()
            setHard(team.id, id, nil)
            done()
        end }
        if held then
            items[#items + 1] = { "Take it off", function()
                Ledger():Add("hardres", { team = team.id, item = id, off = true })
                done()
            end }
        end
    end
    UI:Menu(owner, items)
end

local MODES = { { "mine", "My list" }, { "guild", "Guild" }, { "hard", "Hard reserves" } }
local SUBS = {
    mine = "Wishlist and soft reserves for raids and dungeons. Search above to add items.",
    guild = "What the guild wants, with hard reserves first.",
    hard = "Hard reserves skip the roll and stand on every night of a team until taken off.",
}
local RESULTS_MAX = 15

function UI.BuildReserves(parent)
    local view = CreateFrame("Frame", nil, parent)
    view:SetAllPoints()
    view.title = UI:Text(view, "GameFontNormalLarge", "Wishlist and reserves")
    view.title:SetPoint("TOPLEFT", 4, -4)
    view.modes = UI:Segment(view, 320, MODES, function(v)
        char().resMode = v
        view:Refresh(view.query)
    end)
    view.modes:SetPoint("TOPRIGHT", -4, -2)
    view.sub = UI:Text(view, "GameFontHighlightSmall")
    view.sub:SetPoint("TOPLEFT", view.title, "BOTTOMLEFT", 0, -4)
    view.sub:SetPoint("RIGHT", view.modes, "LEFT", -12, 0)
    view.sub:SetJustifyH("LEFT")
    view.sub:SetWordWrap(false)
    view.group = UI.GroupReserveBar(view)
    view.group:SetPoint("TOPLEFT", 0, -44)
    view.group:SetPoint("TOPRIGHT", 0, -44)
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
    local col = 30 + ITEM_WIDTH
    label("Item", 8)
    label("Boss", col, BOSS_WIDTH - 4)
    label("Slot", col + BOSS_WIDTH, SLOT_WIDTH - 4)
    label("Drops", col + BOSS_WIDTH + SLOT_WIDTH, DROPS_WIDTH - 4, "CENTER")
    label("Status", col + BOSS_WIDTH + SLOT_WIDTH + DROPS_WIDTH + 6)
    view.head = head
    local scroll = UI:Scroll(view, 400)
    scroll:SetPoint("TOPLEFT", 0, -68)
    scroll:SetPoint("BOTTOMRIGHT")
    UI.UnderBar(scroll, 22, true)
    view.scroll = scroll
    view.rows = {}
    view.empty = UI:Text(view, "GameFontDisableLarge", "")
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
        r.tip = CreateFrame("Frame", nil, r)
        r.tip:SetAllPoints(r.right)
        r.tip:EnableMouse(false)
        r.tip:SetScript("OnEnter", function(self)
            if not self.lines then return end
            ns.TipOwner(self)
            for k, line in ipairs(self.lines) do
                if k == 1 then GameTooltip:SetText(line, 1, 0.82, 0) else GameTooltip:AddLine(line, 1, 1, 1) end
            end
            GameTooltip:Show()
        end)
        r.tip:SetScript("OnLeave", GameTooltip_Hide)
        r.up = UI:IconButton(r, "Interface\\ChatFrame\\UI-ChatIcon-ScrollUp-Up", 16, "Higher")
        r.up:SetPoint("RIGHT", -38, 0)
        r.down = UI:IconButton(r, "Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up", 16, "Lower")
        r.down:SetPoint("RIGHT", -22, 0)
        r.remove = UI:IconButton(r, UI.ICON_NO, 14, "Take off")
        r.remove:SetPoint("RIGHT", -4, 0)
        r.act2 = UI:Button(r, "Reserve", 84)
        r.act2:SetHeight(18)
        r.act2:SetPoint("RIGHT", -4, 0)
        r.act1 = UI:Button(r, "Wishlist", 84)
        r.act1:SetHeight(18)
        r.act1:SetPoint("RIGHT", r.act2, "LEFT", -4, 0)
        UI.ItemHover(r, showTip, r.icon, r.text)
        r:SetScript("OnClick", function(self) UI.LinkToChat(self.itemId) end)
        UI:ApplyFonts(r)
        view.rows[i] = r
        return r
    end

    local function plain(r, text, right, raid, id, boss)
        r.text:SetText(text)
        r.head:Hide()
        r.stripe:Show()
        r.itemId = id
        r.icon:SetShown(id ~= nil)
        r.text:ClearAllPoints()
        if id then
            local icon, slot = itemBits(id)
            r.icon:SetTexture(icon)
            r.text:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
            r.slot:SetText(slot)
            r.boss:SetText(boss or (raid and bossFor(raid, id)) or select(2, sourceOf(id)) or "")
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
        r.tip.lines = nil
        r.tip:EnableMouse(false)
        r.up:Hide()
        r.down:Hide()
        r.remove:Hide()
        r.act1:Hide()
        r.act2:Hide()
    end

    local function heading(r, text, right)
        plain(r, UI.Hex("gold") .. text .. "|r", right or "")
        r.head:Show()
        r.stripe:Hide()
    end

    local function namesTip(r, title, keys)
        if #keys == 0 then return end
        local lines = { title }
        local sorted = {}
        for i, k in ipairs(keys) do sorted[i] = k end
        table.sort(sorted)
        for _, k in ipairs(sorted) do lines[#lines + 1] = UI.ColoredName(k) end
        r.tip.lines = lines
        r.tip:EnableMouse(true)
    end

    local function guildStatus(r, d)
        if not d then return "" end
        if #d.hard > 0 then
            local h = d.hard[1]
            local team = Ledger():State().teams[h.team]
            local lines = { "Hard reserve" }
            for _, x in ipairs(d.hard) do
                local t = Ledger():State().teams[x.team]
                lines[#lines + 1] = (t and t.name or "?") .. ": " ..
                    (x.to and UI.ColoredName(x.to) or "Guild bank")
            end
            r.tip.lines = lines
            r.tip:EnableMouse(true)
            return UI.Hex("gold") .. "Hard reserve|r " .. (h.to and UI.ColoredName(h.to) or "Guild bank") ..
                (#d.hard > 1 and (UI.Hex("dim") .. " +" .. (#d.hard - 1) .. "|r") or
                    (team and (UI.Hex("dim") .. " on " .. team.name .. "|r") or ""))
        end
        if #d.res > 0 then
            namesTip(r, "Reserved by", d.res)
            return "Reserved by " .. #d.res .. (#d.wish > 0 and (UI.Hex("dim") .. " and wished by " .. #d.wish .. "|r")
                or "")
        end
        if #d.wish > 0 then
            namesTip(r, "Wished by", d.wish)
            return "Wished by " .. #d.wish
        end
        return ""
    end

    local n
    local function nextRow()
        n = n + 1
        local r = row(n)
        r.stripe:SetShown(n % 2 == 0)
        r:Show()
        return r
    end

    local function mineRows()
        local any = false
        local wishes = char().wish
        for _, name in ipairs(wishPlaces()) do
            local held, allowed, nights = UI.HeldReserves(name)
            local list = wishes[name] or {}
            if #nights > 0 or #list > 0 then
                any = true
                local h = nextRow()
                if #nights > 0 then
                    local team = Ledger():State().teams[nights[1].team]
                    heading(h, name, (UI.NeedsReserves(name) and (UI.Bad() .. "Picks needed|r for ") or "") ..
                        (team and (team.name .. " on ") or "") .. dayText(nights[1]))
                else
                    heading(h, name, "")
                end
                if #nights > 0 then
                    for k = 1, math.max(#held, 1) do
                        local r = nextRow()
                        local id = held[k]
                        if id then
                            plain(r, itemText(id), "Reserve " .. k .. " of " .. allowed, name, id)
                            r.remove:Show()
                            r.remove:SetScript("OnClick", function()
                                UI.ToggleReserve(name, id)
                                view:Refresh(view.query)
                            end)
                        else
                            plain(r, UI.Hex("dim") .. "No reserves yet. Search above or use the Journal.|r",
                                "0 of " .. allowed)
                        end
                    end
                end
                for i, id in ipairs(list) do
                    local r = nextRow()
                    plain(r, i .. ". " .. itemText(id), "Wishlist", name, id)
                    r.up:Show()
                    r.down:Show()
                    r.remove:Show()
                    r.up:SetEnabled(i > 1)
                    r.down:SetEnabled(i < #list)
                    r.up:SetScript("OnClick", function()
                        list[i], list[i - 1] = list[i - 1], list[i]
                        UI.ShareWishesSoon()
                        view:Refresh(view.query)
                    end)
                    r.down:SetScript("OnClick", function()
                        list[i], list[i + 1] = list[i + 1], list[i]
                        UI.ShareWishesSoon()
                        view:Refresh(view.query)
                    end)
                    r.remove:SetScript("OnClick", function()
                        UI.ToggleWish(name, id)
                        view:Refresh(view.query)
                    end)
                end
            end
        end
        return any, "Nothing on the wishlist or reserved yet"
    end

    local function guildRows(want)
        local byPlace, places = {}, {}
        for id, d in pairs(want) do
            local place = d.place or sourceOf(id) or "Other"
            if not byPlace[place] then
                byPlace[place] = {}
                places[#places + 1] = place
            end
            local list = byPlace[place]
            list[#list + 1] = id
        end
        local order = {}
        for i, r in ipairs(ns.RAIDS or {}) do order[r.name] = i end
        table.sort(places, function(a, b)
            local x, y = order[a] or 99, order[b] or 99
            if x ~= y then return x < y end
            return a < b
        end)
        local function weight(d) return #d.hard * 1000 + #d.res * 10 + #d.wish end
        for _, place in ipairs(places) do
            heading(nextRow(), place)
            local list = byPlace[place]
            table.sort(list, function(a, b)
                local x, y = weight(want[a]), weight(want[b])
                if x ~= y then return x > y end
                return a < b
            end)
            for _, id in ipairs(list) do
                local r = nextRow()
                plain(r, itemText(id), "", place, id)
                r.right:SetText(guildStatus(r, want[id]))
            end
        end
        return #places > 0, "Nobody has wished for or reserved anything yet"
    end

    local function hardRows()
        local L = Ledger()
        local st = L:State()
        local mayEdit = {}
        for _, team in ipairs(teamsIRun()) do mayEdit[team.id] = true end
        local teams = {}
        for id, team in pairs(st.teams) do
            if mayEdit[id] or next(st.hardres[id] or {}) then teams[#teams + 1] = team end
        end
        table.sort(teams, function(a, b) return (a.name or "") < (b.name or "") end)
        for _, team in ipairs(teams) do
            local ids = {}
            for id in pairs(st.hardres[team.id] or {}) do ids[#ids + 1] = id end
            table.sort(ids)
            heading(nextRow(), team.name, #ids > 0 and (#ids .. (#ids == 1 and " hard reserve" or " hard reserves"))
                or "")
            if #ids == 0 then
                plain(nextRow(), UI.Hex("dim") .. "No hard reserves. Search above to add one.|r", "")
            end
            for _, id in ipairs(ids) do
                local held = st.hardres[team.id][id]
                local r = nextRow()
                local place, boss = sourceOf(id)
                plain(r, itemText(id), UI.HardText(held), place, id, boss)
                r.tip.lines = { "Hard reserve", "Set by " .. UI.ColoredName(held.by) .. " on " ..
                    UI.LogTime(held.at) }
                r.tip:EnableMouse(true)
                if mayEdit[team.id] then
                    r.remove:Show()
                    r.remove:SetScript("OnClick", function()
                        L:Add("hardres", { team = team.id, item = id, off = true })
                        view:Refresh(view.query)
                    end)
                end
            end
        end
        return #teams > 0, "No teams yet"
    end

    local function resultRows(query, mode, want)
        local hits = ns.Journal and ns.Journal.Search(query, UI.ItemWords) or {}
        local shown = 0
        local runs = mode == "hard" and #teamsIRun() > 0
        heading(nextRow(), "Search results", "")
        for _, g in ipairs(hits) do
            for _, it in ipairs(g.items) do
                if shown < RESULTS_MAX then
                    shown = shown + 1
                    local r = nextRow()
                    local place = g.instance
                    plain(r, itemText(it.id, it.name), "", place, it.id, g.boss)
                    r.right:SetText(guildStatus(r, want[it.id]))
                    r.right:SetPoint("RIGHT", -180, 0)
                    if mode == "mine" then
                        local wished = UI.Wished(place, it.id) ~= nil
                        r.act1:SetText(wished and "Wished" or "Wishlist")
                        r.act1:SetOn(wished)
                        r.act1:Show()
                        r.act1:SetScript("OnClick", function()
                            UI.ToggleWish(place, it.id)
                            view:Refresh(view.query)
                        end)
                        local mine, allowed, nights = UI.HeldReserves(place)
                        if #nights > 0 then
                            local isHeld = false
                            for _, v in ipairs(mine) do
                                if v == it.id then isHeld = true end
                            end
                            local locked = UI.HardHeldFor(place, it.id)
                            r.act2:SetText(locked and "Locked" or (isHeld and "Reserved" or "Reserve"))
                            r.act2:SetOn(isHeld)
                            r.act2:SetEnabled(not locked and (isHeld or #mine < allowed))
                            r.act2:Show()
                            r.act2:SetScript("OnClick", function()
                                UI.ToggleReserve(place, it.id)
                                view:Refresh(view.query)
                            end)
                        end
                        r.act1:ClearAllPoints()
                        if r.act2:IsShown() then
                            r.act1:SetPoint("RIGHT", r.act2, "LEFT", -4, 0)
                        else
                            r.act1:SetPoint("RIGHT", -4, 0)
                        end
                    elseif runs then
                        r.act2:SetText("Hard reserve")
                        r.act2:SetOn(false)
                        r.act2:SetEnabled(true)
                        r.act2:Show()
                        r.act2:SetScript("OnClick", function(self)
                            hardMenu(self, it.id, function() view:Refresh(view.query) end)
                        end)
                    end
                end
            end
        end
        if shown == 0 then plain(nextRow(), UI.Hex("dim") .. "No items match|r", "") end
        heading(nextRow(), mode == "hard" and "Hard reserves" or (mode == "guild" and "Guild" or "My list"), "")
    end

    function view:Refresh(query)
        if query ~= nil then self.query = query end
        local drop = self.group:Refresh() and 30 or 0
        head:SetPoint("TOPLEFT", 0, -46 - drop)
        head:SetPoint("TOPRIGHT", 0, -46 - drop)
        scroll:SetPoint("TOPLEFT", 0, -68 - drop)
        bossOf = {}
        n = 0
        local mode = char().resMode or "mine"
        self.modes:SetSelected(mode)
        local want = demand()
        local q = self.query and self.query:match("^%s*(.-)%s*$") or ""
        if q ~= "" then resultRows(q, mode, want) end
        local any, emptyText
        if mode == "guild" then
            any, emptyText = guildRows(want)
        elseif mode == "hard" then
            any, emptyText = hardRows()
        else
            any, emptyText = mineRows()
        end
        for i = n + 1, #self.rows do self.rows[i]:Hide() end
        scroll:Fit(n * ROW_HEIGHT)
        self.head:SetShown(n > 0)
        self.empty:SetText(emptyText)
        self.empty:SetShown(n == 0 and not any)
        local loose = #UI.ReserveNights("")
        self.sub:SetText(SUBS[mode] .. ((mode == "mine" and loose > 0) and (" " .. UI.Hex("warn") .. loose ..
            " soft reserve night" .. (loose == 1 and " has" or "s have") .. " no raid set.|r") or ""))
    end

    return view
end
