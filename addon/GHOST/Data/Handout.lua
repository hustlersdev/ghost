local ADDON, ns = ...

local Handout = ns:NewModule("Handout")

Handout.GIVE_CHECK = 1.5
Handout.FILL_DELAY = 0.3
Handout.TRADE_SLOTS = 6
Handout.CANDIDATES = 40
Handout.BAGS = 4
Handout.ERROR_WINDOW = 2
Handout.LINE_MAX = 255
Handout.RULES = { de = "disenchanter", bank = "bank holder", me = "loot master" }
Handout.GOODS = { [3] = true, [7] = true }

Handout.busy = {}
Handout.told = {}

local trade = { items = {}, gen = 0 }

local function isSecret(value)
    return issecretvalue and issecretvalue(value) or false
end

local function plain(value)
    return type(value) == "string" and value ~= "" and not isSecret(value)
end

local function me() return ns:PlayerKey() end

local function char()
    ns.char = ns.char or {}
    return ns.char
end

local function now() return ns.Ledger:Now() end

local function nameOf(key)
    return ns.UI and ns.UI.MemberName and ns.UI.MemberName(key) or (key and key:match("^[^-]+")) or "?"
end

local function itemOf(link)
    return plain(link) and tonumber(link:match("item:(%d+)")) or nil
end

local function same(a, b)
    return a ~= nil and b ~= nil and (a == b or ns:SameKey(a) == ns:SameKey(b))
end

function Handout:On(field)
    return char()[field] ~= false
end

function Handout:SetOn(field, on)
    if on then char()[field] = nil else char()[field] = false end
end

function Handout:Target(rule)
    if rule == "de" then return char().handDE or me() end
    if rule == "bank" then return char().handBank or me() end
    return me()
end

function Handout:ItemRule(id)
    local rules = char().handItems
    return rules and rules[id] or nil
end

function Handout:SetItemRule(id, rule)
    if not id then return end
    char().handItems = char().handItems or {}
    char().handItems[id] = Handout.RULES[rule] and rule or nil
end

function Handout:RuleCount()
    local n = 0
    for _ in pairs(char().handItems or {}) do n = n + 1 end
    return n
end

local function reserved(id)
    local Ledger = ns.Ledger
    local ev = ns.Loot:RunNow()
    if ev and Ledger.HardReserve and Ledger:HardReserve(ev.team, id) then return true end
    if ev and Ledger.Reservers and #(Ledger:Reservers(ev.id, id) or {}) > 0 then return true end
    local group = ns.SoftRes and ns.SoftRes.session
    return group ~= nil and #(ns.SoftRes:Reservers(id) or {}) > 0
end

function Handout:RuleFor(id, quality)
    local own = self:ItemRule(id)
    if own then return own end
    if reserved(id) then return nil end
    local goods = char().handGoods
    if goods and ns.GetItemInfoInstant then
        local classId = select(6, ns.GetItemInfoInstant(id))
        if Handout.GOODS[classId] then return goods end
    end
    local low = char().handLow
    local record = ns.Ledger:State().lootRule.quality or 4
    if low and type(quality) == "number" and quality < record then return low end
    return nil
end

function Handout:Queue()
    char().handQueue = char().handQueue or {}
    local q, t = char().handQueue, now()
    for i = #q, 1, -1 do
        if t - (q[i].at or 0) > ns.Loot.TRADE_WINDOW then table.remove(q, i) end
    end
    return q
end

function Handout:Owed()
    char().lootOwed = char().lootOwed or {}
    local list, t = char().lootOwed, now()
    for i = #list, 1, -1 do
        if t - (list[i].at or 0) > ns.Loot.TRADE_WINDOW then table.remove(list, i) end
    end
    return list
end

function Handout:Owe(id, to, link, how)
    to = to or self:Target(how == "de" and "de" or (how == "bank" and "bank" or "me"))
    if not id or not to or same(to, me()) then return false end
    local list = self:Owed()
    list[#list + 1] = { item = id, to = to, link = link, at = now() }
    ns:Fire("LOOT_UPDATED")
    return true
end

function Handout:Paid(id, to)
    local list = self:Owed()
    for i, o in ipairs(list) do
        if o.item == id and same(o.to, to) then
            table.remove(list, i)
            ns:Fire("LOOT_UPDATED")
            return true
        end
    end
    return false
end

function Handout:Forget(index)
    local list = self:Owed()
    if not list[index] then return false end
    table.remove(list, index)
    ns:Fire("LOOT_UPDATED")
    return true
end

local function slotHolds(slot, id)
    local link = GetLootSlotLink and GetLootSlotLink(slot)
    return itemOf(link) == id
end

function Handout:SlotOf(id, src)
    if not GetNumLootItems then return nil end
    local loose
    for slot = 1, GetNumLootItems() or 0 do
        if not self.busy[slot] and slotHolds(slot, id) then
            local guid = GetLootSourceInfo and GetLootSourceInfo(slot)
            if not plain(guid) then guid = "?" end
            if not src or guid .. ":" .. id == src then return slot end
            loose = loose or slot
        end
    end
    if src and src:sub(1, 2) == "?:" then return loose end
    return nil
end

function Handout:Candidate(slot, key)
    if not GetMasterLootCandidate then return nil end
    for i = 1, Handout.CANDIDATES do
        local name = GetMasterLootCandidate(slot, i)
        if plain(name) and same(ns:GroupKey(name), key) then return i end
    end
    return nil
end

function Handout:_failed(e, why)
    local err = self.lastError
    if not why and err and GetTime and GetTime() - err.at <= Handout.ERROR_WINDOW then why = err.text end
    ns:Print("Not handed out: " .. (e.link or ("item " .. e.item)) .. " for " .. nameOf(e.to)
        .. (why and (", " .. why) or "") .. ". Loot it and trade it instead.")
end

function Handout:_give(slot, e)
    local cand = self:Candidate(slot, e.to)
    if not cand then
        self:_failed(e, nameOf(e.to) .. " can't take this loot right now")
        return false
    end
    self.busy[slot] = e
    GiveMasterLoot(slot, cand)
    if C_Timer then
        C_Timer.After(Handout.GIVE_CHECK, function()
            if self.busy[slot] ~= e then return end
            self.busy[slot] = nil
            if self.open and slotHolds(slot, e.item) then self:_failed(e) end
        end)
    end
    return true
end

function Handout:Flush()
    if not (self.open and GiveMasterLoot and ns.Loot:IsMasterLooter()) then return 0 end
    local q, given, i = self:Queue(), 0, 1
    while i <= #q do
        local e = q[i]
        local slot = self:SlotOf(e.item, e.src)
        if slot then
            table.remove(q, i)
            if self:_give(slot, e) then given = given + 1 end
        else
            i = i + 1
        end
    end
    return given
end

function Handout:Award(id, to, how, src, link)
    if not id or not self:On("handGive") then return false end
    local target = to or self:Target(how == "de" and "de" or (how == "bank" and "bank" or "me"))
    local q = self:Queue()
    q[#q + 1] = { item = id, to = target, src = src, link = link, at = now() }
    if self.open then
        self:Flush()
    elseif not self.told[id] then
        self.told[id] = true
        ns:Print("Open the corpse again to hand " .. (link or ("item " .. id)) .. " to " .. nameOf(target))
    end
    return true
end

function Handout:ApplyRules()
    local Loot = ns.Loot
    if not Loot:IsMasterLooter() then return 0 end
    local record = ns.Ledger:State().lootRule.quality or 4
    local list, done = Loot:ToRoll(), 0
    for i = #list, 1, -1 do
        local it = list[i]
        if it.corpse then
            local _, quality = Loot._itemOf(it.link)
            local rule = self:RuleFor(it.item, quality)
            if rule then
                local to = self:Target(rule)
                local how = rule == "me" and "lm" or rule
                if (quality or 0) >= record then
                    Loot:Settle(i, rule == "me" and to or nil, { how = how })
                else
                    Loot:Quiet(i)
                    self:Award(it.item, to, how, it.src, it.link)
                end
                if IsInRaid and IsInRaid() and ns.Comm then
                    ns.Comm:Say((it.link or ("item " .. it.item)) .. " to " .. nameOf(to) .. " ("
                        .. Handout.RULES[rule] .. ")", "RAID")
                end
                done = done + 1
            end
        end
    end
    return done
end

local function isBossSource(guid, items)
    for _, it in ipairs(items) do
        if ns.RaidBossItem(it.id) then return true end
    end
    if guid == "?" then return false end
    if guid:sub(1, 10) == "GameObject" and ns.Loot:LastBoss() then return true end
    local target = UnitGUID and UnitGUID("target")
    if not plain(target) or target ~= guid then return false end
    local rank = UnitClassification and UnitClassification("target")
    return plain(rank) and rank == "worldboss"
end

function Handout:_say(boss, items)
    local line = ns.Loot.POST_TAG .. (boss and (", " .. boss) or "") .. ":"
    local empty = true
    for _, it in ipairs(items) do
        if not empty and #line + 1 + #it.link > Handout.LINE_MAX then
            ns.Comm:Say(line, "RAID")
            line = ns.Loot.POST_TAG .. ":"
        end
        line, empty = line .. " " .. it.link, false
    end
    ns.Comm:Say(line, "RAID")
end

function Handout:PostLoot()
    if not (self:On("handPost") and IsInRaid and IsInRaid() and GetNumLootItems and GetLootSlotLink) then return 0 end
    local posted, t = char().lootPosted or {}, now()
    char().lootPosted = posted
    for guid, at in pairs(posted) do
        if t - at > ns.Loot.TRADE_WINDOW then posted[guid] = nil end
    end
    local found, order = {}, {}
    for slot = 1, GetNumLootItems() or 0 do
        local link = GetLootSlotLink(slot)
        local id = itemOf(link)
        if id then
            local guid = GetLootSourceInfo and GetLootSourceInfo(slot)
            if not plain(guid) then guid = "?" end
            if not found[guid] then
                found[guid] = {}
                order[#order + 1] = guid
            end
            table.insert(found[guid], { id = id, link = link })
        end
    end
    local boss, said = ns.Loot:LastBoss(), 0
    for _, guid in ipairs(order) do
        local items = found[guid]
        local tag = guid == "?" and ("?" .. (boss or "")) or guid
        if not posted[tag] and isBossSource(guid, items) then
            posted[tag] = t
            self:_say(boss, items)
            said = said + #items
        end
    end
    return said
end

function Handout:RequestRoll(slot)
    local Roll = ns.Roll
    if Roll:Busy() then
        ns:Print("Finish the roll for " .. Roll.session.link .. " first")
        return false
    end
    return Roll:Start(GetLootSlotLink and GetLootSlotLink(slot))
end

function Handout:TakeRequestRoll()
    local game = DoMasterLootRoll
    if type(game) ~= "function" then return false end
    DoMasterLootRoll = function(slot, ...)
        if not ns.Loot:IsMasterLooter() then return game(slot, ...) end
        Handout:RequestRoll(slot)
    end
    return true
end

function Handout:OnLootOpened()
    self.open = true
    self.busy = {}
    if not ns.Loot:IsMasterLooter() then return end
    self:PostLoot()
    ns.Loot:ReadCorpse()
    self:ApplyRules()
    self:Flush()
end

function Handout:OnLootClosed()
    self.open = false
    self.busy = {}
    self.told = {}
end

local tradePattern
function Handout._tradeLeft(text)
    if not plain(text) then return nil end
    if tradePattern == nil then
        tradePattern = ns.Loot._pattern(BIND_TRADE_TIME_REMAINING) or false
    end
    return tradePattern and text:match(tradePattern) or nil
end

function Handout:TradeLeft(bag, slot)
    if not (C_TooltipInfo and C_TooltipInfo.GetBagItem) then return nil end
    local data = C_TooltipInfo.GetBagItem(bag, slot)
    for _, line in ipairs(data and data.lines or {}) do
        local left = Handout._tradeLeft(line.leftText)
        if left then return left end
    end
    return nil
end

function Handout:FindInBags(id, used)
    local C = C_Container
    if not (C and C.GetContainerNumSlots and C.GetContainerItemID) then return nil end
    local fallback
    for bag = 0, Handout.BAGS do
        for slot = 1, C.GetContainerNumSlots(bag) or 0 do
            local where = bag .. ":" .. slot
            if not used[where] and C.GetContainerItemID(bag, slot) == id then
                local info = C.GetContainerItemInfo and C.GetContainerItemInfo(bag, slot)
                if not (info and info.isLocked) then
                    if self:TradeLeft(bag, slot) then return bag, slot end
                    fallback = fallback or { bag, slot }
                end
            end
        end
    end
    if fallback then return fallback[1], fallback[2] end
    return nil
end

function Handout._seconds(text)
    if not plain(text) then return nil end
    local h, m = tonumber(text:match("(%d+)%s*h")), tonumber(text:match("(%d+)%s*m"))
    if not h and not m then return nil end
    return (h or 0) * 3600 + (m or 0) * 60
end

function Handout:SecondsLeft(o)
    local bag, slot = self:FindInBags(o.item, {})
    local left = bag and Handout._seconds(self:TradeLeft(bag, slot))
    return left or math.max(0, ns.Loot.TRADE_WINDOW - (now() - (o.at or 0)))
end

function Handout:TimeLeftFor(o)
    local left = self:SecondsLeft(o)
    if ns.UI and ns.UI.TimeLeft then return ns.UI.TimeLeft(left) end
    return tostring(left)
end

function Handout:Partner()
    return trade.partner
end

function Handout:Fill()
    local partner = trade.partner
    if not partner or not (ClickTradeButton and C_Container and C_Container.PickupContainerItem) then return 0 end
    if CursorHasItem and CursorHasItem() then return 0 end
    local want = {}
    for _, o in ipairs(self:Owed()) do
        if same(o.to, partner) then want[#want + 1] = o end
    end
    if #want == 0 then return 0 end
    local inTrade, free = {}, {}
    for s = 1, Handout.TRADE_SLOTS do
        local id = itemOf(GetTradePlayerItemLink and GetTradePlayerItemLink(s))
        if id then inTrade[id] = (inTrade[id] or 0) + 1 else free[#free + 1] = s end
    end
    local used, added = {}, 0
    for _, o in ipairs(want) do
        if (inTrade[o.item] or 0) > 0 then
            inTrade[o.item] = inTrade[o.item] - 1
        elseif #free > 0 then
            local bag, slot = self:FindInBags(o.item, used)
            if bag then
                used[bag .. ":" .. slot] = true
                C_Container.PickupContainerItem(bag, slot)
                ClickTradeButton(table.remove(free, 1))
                if CursorHasItem and CursorHasItem() and ClearCursor then ClearCursor() end
                added = added + 1
            end
        end
    end
    if added > 0 then
        ns:Print("Trade filled with " .. added .. (added == 1 and " item" or " items") .. " won by "
            .. nameOf(partner))
    end
    return added
end

function Handout:IsRaidItem(id)
    if not id then return false end
    if ns.RaidItemName and ns.RaidItemName(id) then return true end
    for _, o in ipairs(self:Owed()) do
        if o.item == id then return true end
    end
    local since = now() - ns.Loot.TRADE_WINDOW
    for _, item in pairs(ns.Ledger:State().loot) do
        if item.item == id and (item.at or 0) >= since then return true end
    end
    return false
end

function Handout:Traded(partner, links)
    if not partner then return 0 end
    local said = 0
    for s = 1, Handout.TRADE_SLOTS do
        local link = links[s]
        local id = itemOf(link)
        if id then
            self:Paid(id, partner)
            if self:On("handAnnounce") and IsInRaid and IsInRaid() and self:IsRaidItem(id) then
                ns.Comm:Say(link .. " has been traded to " .. nameOf(partner), "RAID")
                said = said + 1
            end
        end
    end
    return said
end

local function snapshot()
    for s = 1, Handout.TRADE_SLOTS do
        local link = GetTradePlayerItemLink and GetTradePlayerItemLink(s)
        trade.items[s] = plain(link) and link or nil
    end
end

function Handout:OnTradeShow()
    trade.gen = trade.gen + 1
    trade.partner = ns:UnitKey("NPC")
    trade.items = {}
    if trade.partner and self:On("handFill") and C_Timer then
        local gen = trade.gen
        C_Timer.After(Handout.FILL_DELAY, function()
            if trade.gen == gen and trade.partner then
                self:Fill()
                snapshot()
            end
        end)
    end
end

function Handout:UnitOf(key)
    if not UnitName then return nil end
    local prefix, count = "party", 4
    if IsInRaid and IsInRaid() then prefix, count = "raid", Handout.CANDIDATES end
    for i = 1, count do
        local unit = prefix .. i
        local name, realm = UnitName(unit)
        if plain(name) and same(ns:NameKey(name, realm), key) then return unit end
    end
    return nil
end

function Handout:Trade(key)
    local unit = self:UnitOf(key)
    if not unit or not InitiateTrade then
        ns:Print(nameOf(key) .. " is not in the group")
        return false
    end
    InitiateTrade(unit)
    return true
end

function Handout:OnInit()
    self:TakeRequestRoll()
    ns:On("LOOT_OPENED", function() Handout:OnLootOpened() end)
    ns:On("LOOT_CLOSED", function() Handout:OnLootClosed() end)
    ns:On("UI_ERROR_MESSAGE", function(_, _, text)
        if plain(text) and Handout.open then Handout.lastError = { text = text, at = GetTime and GetTime() or 0 } end
    end)
    ns:On("TRADE_SHOW", function() Handout:OnTradeShow() end)
    ns:On("TRADE_PLAYER_ITEM_CHANGED", snapshot)
    ns:On("TRADE_ACCEPT_UPDATE", snapshot)
    ns:On("UI_INFO_MESSAGE", function(_, _, msg)
        if msg == ERR_TRADE_COMPLETE and trade.partner then
            Handout:Traded(trade.partner, trade.items)
            trade.partner, trade.items = nil, {}
        end
    end)
    ns:On("TRADE_CLOSED", function()
        local gen = trade.gen
        if C_Timer then
            C_Timer.After(1, function()
                if trade.gen == gen then trade.partner, trade.items = nil, {} end
            end)
        end
    end)
end
