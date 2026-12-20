local ADDON, ns = ...

local Bank = ns:NewModule("Bank")

Bank.DEBOUNCE = 5
Bank.PUB_KEEP = 7 * 86400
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

function Bank:Look()
    if Bank.HasVault() or not self:IsBankCharacter() then return false end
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

Bank.MAX_GOLD = 1e12
Bank.MAX_TABS = 8
Bank.ASK_DELAY = 25
Bank.ANSWER_MIN = 3
Bank.ANSWER_MAX = 12

local function digest(s)
    local ids = {}
    for id in pairs(s.items or {}) do ids[#ids + 1] = id end
    table.sort(ids)
    local parts = { tostring(s.gold or 0), tostring(#(s.log or {})) }
    for _, id in ipairs(ids) do parts[#parts + 1] = id .. "x" .. s.items[id] end
    return table.concat(parts, ",")
end

function Bank._sameItems(a, b)
    if type(a) ~= "table" or type(b) ~= "table" or next(a) == nil then return false end
    for id, n in pairs(a) do
        if b[id] ~= n then return false end
    end
    for id in pairs(b) do
        if a[id] == nil then return false end
    end
    return true
end

function Bank._isPublic(s, tab)
    local at = s.tabPub and s.tabPub[tab]
    return at ~= nil and now() - at <= Bank.PUB_KEEP
end

local function prove(s, tab, at)
    if type(at) ~= "number" then return end
    s.tabPub = s.tabPub or {}
    s.tabPub[tab] = math.max(s.tabPub[tab] or 0, math.min(at, now()))
end

local function payloadFor(s, officerView)
    local log = {}
    local lines = {}
    for _, l in ipairs(s.log or {}) do
        if officerView ~= false or s.src ~= "vault" or not l.id or (l.tab and Bank._isPublic(s, l.tab)) then
            lines[#lines + 1] = l
        end
    end
    for i = math.max(1, #lines - 99), #lines do log[#log + 1] = lines[i] end
    if s.src ~= "vault" then
        return { at = s.at, gold = s.gold, items = s.items, log = log, src = s.src }, true
    end
    local tabs, stamps, any = {}, {}, false
    local priv = s.tabPriv or {}
    for tab, list in pairs(s.tabs or {}) do
        local open = officerView or (officerView == nil and not priv[tab]) or Bank._isPublic(s, tab)
        if s.tabAt and s.tabAt[tab] and open then
            tabs[tab], stamps[tab], any = list, s.tabAt[tab], true
        end
    end
    local items = officerView and s.items or Bank._total(tabs)
    return { at = s.at, gold = s.gold, items = items, log = log, src = s.src, tabs = tabs, ta = stamps,
        nt = s.tabCount }, any
end

function Bank:Share(force)
    local s = store()
    if not s or not s.at then return false end
    local d = digest(s)
    if not force and Bank.sharedDigest == d then return false end
    Bank.sharedDigest = d
    local officer = ns.Ledger and ns.Ledger:IsOfficerKey(ns:PlayerKey())
    if officer and s.src == "vault" then
        ns.Comm:Send("BANK", (payloadFor(s, true)), "OFFICER", nil, "BULK")
        local public, any = payloadFor(s, false)
        if any then ns.Comm:Send("BANK", public, "GUILD", nil, "BULK") end
    else
        ns.Comm:Send("BANK", (payloadFor(s, nil)), "GUILD", nil, "BULK")
    end
    self.sharedAt = GetTime and GetTime() or 0
    return true
end

local function cleanItems(list)
    local items, n = {}, 0
    for id, count in pairs(type(list) == "table" and list or {}) do
        if type(id) == "number" and type(count) == "number" and count > 0 and count < 1e6 and n < 2000 then
            items[id] = math.floor(count)
            n = n + 1
        end
    end
    return items
end

function Bank._total(tabs)
    local items = {}
    for _, tabItems in pairs(tabs or {}) do
        for id, n in pairs(tabItems) do items[id] = (items[id] or 0) + n end
    end
    return items
end

Bank.AHEAD = 60

local function onBank(d, sender, ch)
    local st = ns.Ledger and ns.Ledger:State()
    if not st or (d.src ~= "vault" and st.bankChar ~= sender) then return end
    if ch ~= "GUILD" and ch ~= "OFFICER" then return end
    local s = store()
    if not s or type(d.at) ~= "number" or type(d.items) ~= "table" then return end
    local limit = now() + Bank.AHEAD
    if d.at > limit then return end
    Bank.heardAt = math.max(Bank.heardAt or 0, d.at)
    local changed = false
    local officer = ch == "OFFICER"
    local fromMember = not officer and not (ns.Ledger and ns.Ledger:IsOfficerKey(sender))
    if d.src == "vault" and type(d.tabs) == "table" then
        s.tabs, s.tabAt, s.tabPriv = s.tabs or {}, s.tabAt or {}, s.tabPriv or {}
        local stamps = type(d.ta) == "table" and d.ta or nil
        for tab, list in pairs(d.tabs) do
            local at = stamps and tonumber(stamps[tab]) or (not stamps and d.at) or nil
            local held = s.tabAt[tab] or 0
            if at and type(tab) == "number" and tab >= 1 and tab <= Bank.MAX_TABS and tab == math.floor(tab)
                and at <= limit then
                local items = cleanItems(list)
                if fromMember and s.tabPriv[tab] and Bank._sameItems(s.tabs[tab], items) then
                    prove(s, tab, at)
                end
                if at > held or (officer and at == held and not s.tabPriv[tab]) then
                    s.tabs[tab], s.tabAt[tab] = items, at
                    if officer then
                        s.tabPriv[tab] = true
                    elseif fromMember then
                        s.tabPriv[tab] = false
                    else
                        s.tabPriv[tab] = nil
                    end
                    changed = true
                end
            end
        end
        local count = tonumber(d.nt)
        if count and d.at > (s.at or 0) then
            s.tabCount = math.max(0, math.min(Bank.MAX_TABS, math.floor(count)))
            for tab in pairs(s.tabs) do
                if tab > s.tabCount then s.tabs[tab], s.tabAt[tab] = nil, nil end
            end
        end
        if changed then
            local items = {}
            for _, tabItems in pairs(s.tabs) do
                for id, n in pairs(tabItems) do items[id] = (items[id] or 0) + n end
            end
            s.items = items
        end
    elseif not s.at or d.at > s.at then
        s.items, s.tabs, s.tabAt = cleanItems(d.items), nil, nil
        changed = true
    end
    if not s.at or d.at > s.at or (officer and d.at == s.at and s.logPub) then
        local log = {}
        for _, l in ipairs(type(d.log) == "table" and d.log or {}) do
            if #log < 100 and type(l) == "table" and type(l.at) == "number" and l.at <= limit
                and (type(l.n) == "number" or type(l.gold) == "number") then
                local tab = tonumber(l.tab)
                tab = tab and tab >= 1 and tab <= Bank.MAX_TABS and math.floor(tab) or nil
                log[#log + 1] = { at = l.at, id = tonumber(l.id), n = tonumber(l.n), gold = tonumber(l.gold), tab = tab,
                    who = type(l.who) == "string" and #l.who <= 48 and l.who or nil }
            end
        end
        local gold = tonumber(d.gold) or 0
        s.gold = math.max(0, math.min(Bank.MAX_GOLD, gold))
        s.at, s.by, s.src, s.log = d.at, sender, d.src, log
        s.logPub = not officer or nil
        changed = true
    end
    if changed then ns:Fire("BANK_UPDATED") end
end

local function onBankAsk(d, sender)
    local s = store()
    if sender == ns:PlayerKey() or not s or not s.at or Bank.answering then return end
    local theirs = type(d.at) == "number" and d.at or 0
    if theirs >= s.at then return end
    Bank.answering = true
    C_Timer.After(Bank.ANSWER_MIN + math.random() * (Bank.ANSWER_MAX - Bank.ANSWER_MIN), function()
        Bank.answering = false
        local held = store()
        if held and held.at and (Bank.heardAt or 0) < held.at then
            Bank.heardAt = held.at
            Bank:Share(true)
        end
    end)
end

Bank.LOG_ITEM, Bank.LOG_GOLD = { deposit = 1, withdraw = -1 }, { deposit = 1, withdraw = -1, repair = -1,
    withdrawForTab = -1, buyTab = -1 }

function Bank.HasVault()
    return GetNumGuildBankTabs ~= nil and GetGuildBankItemLink ~= nil and GetGuildBankItemInfo ~= nil
end

function Bank._ago(t, year, month, day, hour)
    local hours = ((((year or 0) * 12 + (month or 0)) * 30 + (day or 0)) * 24) + (hour or 0)
    return t - hours * 3600
end

local function readTab(tab)
    local items, any = {}, false
    for slot = 1, (MAX_GUILDBANK_SLOTS_PER_TAB or 98) do
        local link = GetGuildBankItemLink(tab, slot)
        local id = type(link) == "string" and not isSecret(link) and tonumber(link:match("item:(%d+)"))
        if id then
            local _, count = GetGuildBankItemInfo(tab, slot)
            items[id] = (items[id] or 0) + (count or 1)
            any = true
        end
    end
    return items, any
end

local function readLogs(hidden)
    local t, log = now(), {}
    local tabs = GetNumGuildBankTabs() or 0
    if GetNumGuildBankTransactions and GetGuildBankTransaction then
        for tab = 1, tabs do
            for i = 1, not hidden[tab] and GetNumGuildBankTransactions(tab) or 0 do
                local kind, who, link, count, _, _, year, month, day, hour = GetGuildBankTransaction(tab, i)
                local sign = Bank.LOG_ITEM[kind]
                local id = type(link) == "string" and not isSecret(link) and tonumber(link:match("item:(%d+)"))
                if sign and id then
                    log[#log + 1] = { at = Bank._ago(t, year, month, day, hour), id = id, n = sign * (count or 1),
                        tab = tab, who = type(who) == "string" and not isSecret(who) and who or nil }
                end
            end
        end
    end
    if GetNumGuildBankMoneyTransactions and GetGuildBankMoneyTransaction then
        for i = 1, GetNumGuildBankMoneyTransactions() or 0 do
            local kind, who, amount, year, month, day, hour = GetGuildBankMoneyTransaction(i)
            local sign = Bank.LOG_GOLD[kind]
            if sign and type(amount) == "number" and amount > 0 then
                log[#log + 1] = { at = Bank._ago(t, year, month, day, hour), gold = sign * amount,
                    who = type(who) == "string" and not isSecret(who) and who or nil }
            end
        end
    end
    local order = {}
    for i, l in ipairs(log) do order[l] = i end
    table.sort(log, function(x, y)
        if x.at ~= y.at then return x.at < y.at end
        return order[x] < order[y]
    end)
    return log
end

function Bank:ReadVault()
    if not Bank.HasVault() then return false end
    local s = store()
    if not s then return false end
    s.tabs, s.tabAt = s.tabs or {}, s.tabAt or {}
    s.tabPriv = s.tabPriv or {}
    local officer = ns.Ledger and ns.Ledger:IsOfficerKey(ns:PlayerKey())
    local tabs = GetNumGuildBankTabs() or 0
    local hidden = {}
    for tab = 1, tabs do
        local viewable = true
        if GetGuildBankTabInfo then viewable = select(3, GetGuildBankTabInfo(tab)) ~= false end
        hidden[tab] = not viewable
        if not viewable then
            if not officer then s.tabs[tab], s.tabAt[tab], s.tabPriv[tab] = nil, nil, nil end
        else
            local items, any = readTab(tab)
            local current = GetCurrentGuildBankTab and GetCurrentGuildBankTab() == tab
            if officer and (any or current) and s.tabPriv[tab] == false and Bank._sameItems(s.tabs[tab], items) then
                prove(s, tab, s.tabAt[tab])
            end
            if any or current or not s.tabs[tab] then s.tabs[tab] = items end
            if any or current then
                s.tabAt[tab] = now()
                s.tabPriv[tab] = officer or false
            end
        end
    end
    s.tabCount = tabs
    for tab in pairs(s.tabs) do
        if tab > tabs then s.tabs[tab], s.tabAt[tab] = nil, nil end
    end
    local items = {}
    for _, tabItems in pairs(s.tabs) do
        for id, n in pairs(tabItems) do items[id] = (items[id] or 0) + n end
    end
    local log = readLogs(hidden)
    s.items, s.at, s.by, s.src = items, now(), ns:PlayerKey(), "vault"
    if GetGuildBankMoney then s.gold = GetGuildBankMoney() or s.gold end
    if #log > 0 then s.log = log end
    ns:Fire("BANK_UPDATED")
    return true
end

function Bank:OpenVault()
    Bank.vaultOpen = true
    if ns.char and ns.char.vaultWindow ~= false and ns.UI and ns.UI.ShowPage and not InCombatLockdown() then
        ns.UI:ShowPage("bank")
    end
    local tabs = GetNumGuildBankTabs and GetNumGuildBankTabs() or 0
    for tab = 1, tabs do
        if QueryGuildBankTab then QueryGuildBankTab(tab) end
        if QueryGuildBankLog then QueryGuildBankLog(tab) end
    end
    if QueryGuildBankLog then QueryGuildBankLog((MAX_GUILDBANK_TABS or 6) + 1) end
    Bank:VaultChanged()
end

function Bank:VaultChanged()
    if Bank.vaultPending then return end
    Bank.vaultPending = true
    C_Timer.After(1, function()
        Bank.vaultPending = false
        if Bank:ReadVault() then
            Bank.shareSeq = (Bank.shareSeq or 0) + 1
            local seq = Bank.shareSeq
            C_Timer.After(Bank.DEBOUNCE, function()
                if seq == Bank.shareSeq then Bank:Share() end
            end)
        end
    end)
end

Bank.NOTE_SLACK = 2 * 3600

function Bank._lineValue(l)
    return l.id or 0, l.n or l.gold or 0
end

function Bank._matchNotes(log, notes)
    local list = {}
    for _, note in pairs(notes or {}) do list[#list + 1] = note end
    table.sort(list, function(x, y)
        if x.at ~= y.at then return x.at < y.at end
        return x.id < y.id
    end)
    local out, taken = {}, {}
    for _, note in ipairs(list) do
        local best, gap
        for i, l in ipairs(log or {}) do
            local item, n = Bank._lineValue(l)
            local d = math.abs((l.at or 0) - note.at)
            if not taken[i] and item == note.item and n == note.n and l.who == note.who and d <= Bank.NOTE_SLACK
                and (not gap or d < gap) then
                best, gap = i, d
            end
        end
        if best then
            taken[best] = true
            out[log[best]] = note
        end
    end
    return out
end

function Bank:Contents()
    return store() or { items = {}, log = {} }
end

function Bank:OnInit()
    ns.Comm:Register("BANK", onBank)
    ns.Comm:Register("BANK_ASK", onBankAsk)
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
    ns:On("GUILDBANKFRAME_OPENED", function() Bank:OpenVault() end)
    local hooked = false
    local function hookFrame()
        local f = _G.GuildBankFrame
        if hooked or type(f) ~= "table" or not f.HookScript then return end
        hooked = true
        f:HookScript("OnShow", function() if not Bank.vaultOpen then Bank:OpenVault() end end)
        f:HookScript("OnHide", function() Bank.vaultOpen = false end)
    end
    ns:On("ADDON_LOADED", hookFrame)
    hookFrame()
    ns:On("GUILDBANKFRAME_CLOSED", function() Bank.vaultOpen = false end)
    for _, event in ipairs({ "GUILDBANKBAGSLOTS_CHANGED", "GUILDBANKLOG_UPDATE", "GUILDBANK_UPDATE_MONEY" }) do
        ns:On(event, function() if Bank.vaultOpen then Bank:VaultChanged() end end)
    end
end

function Bank:OnLogin()
    C_Timer.After(12, function() Bank:Look() end)
    C_Timer.After(Bank.ASK_DELAY, function()
        local s = store()
        if s and IsInGuild and IsInGuild() then
            ns.Comm:Send("BANK_ASK", { at = s.at or 0 }, "GUILD", nil, "BULK")
        end
    end)
end
