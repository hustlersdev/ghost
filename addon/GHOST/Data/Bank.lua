-- Bank keeps what the guild bank holds. The original game had no guild bank, so the guild names a bank character
-- and that character's copy reads its bags, its bank when the bank window is open, and its gold, then tells the
-- guild. Comparing one look with the next gives the deposits and withdrawals for the log. When the game does have
-- a guild bank, whoever opens it shares its contents the same way; whether Forever has one still needs checking.
--
-- The contents travel on the guild channel as a BANK message and are kept with the guild's saved data, so a
-- member who logs in later sees the last contents shared.

local ADDON, ns = ...

local Bank = ns:NewModule("Bank")

Bank.DEBOUNCE = 5
Bank.RESEND_COOLDOWN = 300
Bank.LOG_KEEP = 300

local function isSecret(value)
    return issecretvalue and issecretvalue(value) or false
end

local function now()
    return ns.Ledger and ns.Ledger:Now() or (GetServerTime and GetServerTime()) or 0
end

local function store()
    local guild = ns.GuildData and ns:GuildData()
    if not guild then return nil end
    guild.bank = guild.bank or { items = {}, log = {} }
    return guild.bank
end

-- Diff compares two looks at the bank and lists what came in and went out, item by item, with gold apart.
function Bank._diff(old, new)
    local out = {}
    for id, n in pairs(new.items or {}) do
        local was = (old.items or {})[id] or 0
        if n ~= was then out[#out + 1] = { id = id, n = n - was } end
    end
    for id, was in pairs(old.items or {}) do
        if not (new.items or {})[id] then out[#out + 1] = { id = id, n = -was } end
    end
    table.sort(out, function(a, b) return a.id < b.id end)
    local gold = (new.gold or 0) - (old.gold or 0)
    return out, gold
end

-- Read counts the items in the bank character's bags, and in its bank when the bank window is open, by item id.
local function containerApi()
    local C = C_Container
    if C and C.GetContainerNumSlots then
        return C.GetContainerNumSlots, function(bag, slot)
            local info = C.GetContainerItemInfo(bag, slot)
            if type(info) ~= "table" then return nil end
            return info.itemID, info.stackCount
        end
    end
    if GetContainerNumSlots and GetContainerItemInfo then
        return GetContainerNumSlots, function(bag, slot)
            local _, count, _, _, _, _, link = GetContainerItemInfo(bag, slot)
            local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
            return id, count
        end
    end
    return nil
end

function Bank:Read(withBank)
    local numSlots, itemAt = containerApi()
    if not numSlots then return nil end
    local bags = { 0, 1, 2, 3, 4 }
    if withBank then
        bags[#bags + 1] = -1
        for b = 5, 11 do bags[#bags + 1] = b end
    end
    local items = {}
    for _, bag in ipairs(bags) do
        for slot = 1, numSlots(bag) or 0 do
            local id, count = itemAt(bag, slot)
            if id and not isSecret(id) then items[id] = (items[id] or 0) + (count or 1) end
        end
    end
    return items
end

function Bank:IsBankCharacter()
    local st = ns.Ledger and ns.Ledger:State()
    return st and st.bankChar ~= nil and st.bankChar == ns:PlayerKey()
end

-- Look takes a fresh look at the bank. The bank's own slots are read only while its window is open, and the rest
-- of the time the last count of them is kept.
function Bank:Look()
    if not self:IsBankCharacter() then return false end
    local s = store()
    if not s then return false end
    local bags = self:Read(false)
    if not bags then return false end
    local items = {}
    for id, n in pairs(bags) do items[id] = n end
    if self.bankOpen then
        local all = self:Read(true) or bags
        s.vault = {}
        for id, n in pairs(all) do
            local inVault = n - (bags[id] or 0)
            if inVault > 0 then s.vault[id] = inVault end
        end
    end
    for id, n in pairs(s.vault or {}) do items[id] = (items[id] or 0) + n end
    local fresh = { items = items, gold = GetMoney and GetMoney() or 0 }
    local changes, gold = Bank._diff({ items = s.items, gold = s.gold }, fresh)
    if s.at and (#changes > 0 or gold ~= 0) then
        local t = now()
        for _, c in ipairs(changes) do s.log[#s.log + 1] = { at = t, id = c.id, n = c.n } end
        if gold ~= 0 then s.log[#s.log + 1] = { at = t, gold = gold } end
        while #s.log > Bank.LOG_KEEP do table.remove(s.log, 1) end
    elseif s.at and #changes == 0 and gold == 0 then
        return false
    end
    s.items, s.gold, s.at, s.by = fresh.items, fresh.gold, now(), ns:PlayerKey()
    ns:Fire("BANK_UPDATED")
    self:Share()
    return true
end

function Bank:Share()
    local s = store()
    if not s or not s.at then return end
    local log = {}
    for i = math.max(1, #s.log - 99), #s.log do log[#log + 1] = s.log[i] end
    ns.Comm:Send("BANK", { at = s.at, gold = s.gold, items = s.items, log = log, src = s.src }, "GUILD", nil, "BULK")
    self.sharedAt = GetTime and GetTime() or 0
end

-- A BANK message is taken from the named bank character, or from anyone when it reads the game's guild bank.
local function onBank(d, sender)
    local st = ns.Ledger and ns.Ledger:State()
    if not st or (d.src ~= "vault" and st.bankChar ~= sender) then return end
    local s = store()
    if not s or type(d.at) ~= "number" or (s.at and d.at <= s.at) or type(d.items) ~= "table" then return end
    -- A look stamped ahead of now would hold its place against every real one after it.
    if d.at > now() + 300 then return end
    local items = {}
    for id, n in pairs(d.items) do
        if type(id) == "number" and type(n) == "number" and n > 0 and n < 1e6 then items[id] = math.floor(n) end
    end
    local log = {}
    for _, l in ipairs(type(d.log) == "table" and d.log or {}) do
        if type(l) == "table" and type(l.at) == "number" and (type(l.n) == "number" or type(l.gold) == "number") then
            log[#log + 1] = { at = l.at, id = tonumber(l.id), n = tonumber(l.n), gold = tonumber(l.gold) }
        end
    end
    s.items, s.gold, s.at, s.by, s.src = items, tonumber(d.gold) or 0, d.at, sender, d.src
    s.log = log
    ns:Fire("BANK_UPDATED")
end

-- The game's own guild bank, where the client has one, is read tab by tab when anyone opens it.
function Bank:ReadVault()
    if not (GetNumGuildBankTabs and GetGuildBankItemLink and GetGuildBankItemInfo) then return false end
    local items = {}
    for tab = 1, GetNumGuildBankTabs() or 0 do
        for slot = 1, 98 do
            local link = GetGuildBankItemLink(tab, slot)
            local id = type(link) == "string" and not isSecret(link) and tonumber(link:match("item:(%d+)"))
            if id then
                local _, count = GetGuildBankItemInfo(tab, slot)
                items[id] = (items[id] or 0) + (count or 1)
            end
        end
    end
    local s = store()
    if not s then return false end
    s.items, s.gold, s.at, s.by, s.src = items, GetGuildBankMoney and GetGuildBankMoney() or s.gold, now(),
        ns:PlayerKey(), "vault"
    ns:Fire("BANK_UPDATED")
    self:Share()
    return true
end

function Bank:Contents()
    return store() or { items = {}, log = {} }
end

function Bank:OnInit()
    ns.Comm:Register("BANK", onBank)
    local pending = false
    local function soon()
        if pending or not Bank:IsBankCharacter() then return end
        pending = true
        C_Timer.After(Bank.DEBOUNCE, function()
            pending = false
            Bank:Look()
        end)
    end
    ns:On("BAG_UPDATE_DELAYED", soon)
    ns:On("PLAYER_MONEY", soon)
    ns:On("BANKFRAME_OPENED", function()
        Bank.bankOpen = true
        soon()
    end)
    ns:On("BANKFRAME_CLOSED", function()
        Bank:Look()
        Bank.bankOpen = false
    end)
    ns:On("GUILDBANKFRAME_OPENED", function()
        C_Timer.After(1, function() Bank:ReadVault() end)
    end)
    -- A member who just logged in has not heard the bank, so the bank character shares it again, at most once in
    -- a while.
    ns.RegisterCallback(Bank, "MEMBER_ARRIVED", function()
        if not Bank:IsBankCharacter() then return end
        local t = GetTime and GetTime() or 0
        if Bank.sharedAt and t - Bank.sharedAt < Bank.RESEND_COOLDOWN then return end
        C_Timer.After(5 + math.random() * 10, function() Bank:Share() end)
    end)
end

function Bank:OnLogin()
    C_Timer.After(12, function() Bank:Look() end)
end
