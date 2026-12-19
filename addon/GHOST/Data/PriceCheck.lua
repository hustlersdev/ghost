local _, ns = ...

local PC = ns:NewModule("PriceCheck")

PC.CALLER = "GHOST"
PC.PREFIX = "GHOST price: "
PC.MAX_TEXT = 255
PC.MAX_ITEMS = 3
PC.ASKER_GAP = 10
PC.PER_MINUTE = 12
PC.CLAIM_WINDOW = 1.5
PC.WHISPER_DELAY = 0.4
PC.KEEP = 10
PC.MAX_PENDING = 40
PC.SOURCES = { { "tsm", "TSM" }, { "auctionator", "Auctionator" } }

local pending, pendingCount = {}, 0
local lastAsk = {}
local sentAt = {}
local ownReplies = {}

local function now() return GetTime() end

local function char()
    ns.char = ns.char or {}
    return ns.char
end

local function isSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) and true or false
end

function PC:Enabled() return char().priceCheck == true end

function PC:SetEnabled(on)
    char().priceCheck = on and true or nil
end

function PC:Source() return char().priceSource == "auctionator" and "auctionator" or "tsm" end

function PC:SetSource(source)
    char().priceSource = source == "auctionator" and "auctionator" or nil
end

function PC.Has(source)
    if source == "tsm" then
        local api = _G.TSM_API
        return type(api) == "table" and type(api.GetCustomPriceValue) == "function"
    end
    local a = _G.Auctionator
    local v1 = type(a) == "table" and type(a.API) == "table" and a.API.v1
    return type(v1) == "table" and type(v1.GetAuctionPriceByItemID) == "function"
end

function PC:Order()
    local first = self:Source()
    local second = first == "tsm" and "auctionator" or "tsm"
    local out = {}
    if PC.Has(first) then out[#out + 1] = first end
    if PC.Has(second) then out[#out + 1] = second end
    return out
end

function PC:Status()
    local order = self:Order()
    if #order == 0 then return "No TSM or Auctionator found" end
    local label = order[1] == "tsm" and "TSM" or "Auctionator"
    if order[1] ~= self:Source() then return "Using " .. label .. " (the other one is missing)" end
    return "Using " .. label
end

local function positive(v)
    v = tonumber(v)
    if v and v > 0 and v < 1e12 then return math.floor(v) end
    return nil
end

local function tsmValue(source, id)
    local ok, v = pcall(_G.TSM_API.GetCustomPriceValue, source, "i:" .. id)
    return ok and positive(v) or nil
end

function PC.Lookup(source, id)
    if source == "tsm" then
        local market, low = tsmValue("DBMarket", id), tsmValue("DBMinBuyout", id)
        if not (market or low) then return nil end
        return { source = "TSM", market = market, low = low }
    end
    local v1 = _G.Auctionator.API.v1
    local ok, price = pcall(v1.GetAuctionPriceByItemID, PC.CALLER, id)
    price = ok and positive(price) or nil
    if not price then return nil end
    local age
    if type(v1.GetAuctionAgeByItemID) == "function" then
        local okAge, days = pcall(v1.GetAuctionAgeByItemID, PC.CALLER, id)
        days = okAge and tonumber(days) or nil
        if days and days >= 0 and days < 10000 then age = math.floor(days) end
    end
    return { source = "Auctionator", low = price, age = age }
end

function PC:Price(id)
    for _, source in ipairs(self:Order()) do
        local p = PC.Lookup(source, id)
        if p then return p end
    end
    return nil
end

function PC.Money(copper)
    local g = math.floor(copper / 10000)
    local s = math.floor(copper / 100) % 100
    local c = copper % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = g .. "g" end
    if s > 0 then parts[#parts + 1] = s .. "s" end
    if g == 0 and c > 0 then parts[#parts + 1] = c .. "c" end
    if #parts == 0 then return "0c" end
    return table.concat(parts, " ")
end

function PC.IsAsk(text)
    if type(text) ~= "string" or isSecret(text) or #text > PC.MAX_TEXT then return false end
    return text:find("^%s*%?") ~= nil and text:find("|Hitem:%d") ~= nil
end

function PC.Items(text)
    local ids, seen = {}, {}
    for id in text:gmatch("|Hitem:(%d+)") do
        id = tonumber(id)
        if id and id > 0 and id < 10000000 and not seen[id] then
            seen[id] = true
            ids[#ids + 1] = id
            if #ids >= PC.MAX_ITEMS then break end
        end
    end
    return ids
end

function PC.Link(id, text)
    local _, link, _, _, _, _, _, _, _, _, sell = ns.GetItemInfo(id)
    if type(link) ~= "string" or isSecret(link) then
        link = type(text) == "string" and text:match("(|c[^|]+|Hitem:" .. id .. "[%d:%-]*|h%[[^|%]]+%]|h|r)") or nil
    end
    return link or ("item " .. id), positive(sell)
end

function PC.Reply(link, p, sell)
    local bits = { PC.PREFIX .. link }
    if p then
        if p.market then bits[#bits + 1] = "market " .. PC.Money(p.market) end
        if p.low then bits[#bits + 1] = (p.market and "min buyout " or "auction ") .. PC.Money(p.low) end
    else
        bits[#bits + 1] = "no auction data"
    end
    if sell then bits[#bits + 1] = "vendor " .. PC.Money(sell) end
    local text = table.concat(bits, " - ")
    if p then
        local tag = p.source
        if p.age == 0 then
            tag = tag .. " scan today"
        elseif p.age == 1 then
            tag = tag .. " scan 1 day ago"
        elseif p.age then
            tag = tag .. " scan " .. p.age .. " days ago"
        end
        text = text .. " (" .. tag .. ")"
    end
    if #text > PC.MAX_TEXT then text = text:sub(1, PC.MAX_TEXT) end
    return text
end

function PC:Answers(text, withMissing)
    local out, priced = {}, 0
    for _, id in ipairs(PC.Items(text)) do
        local p = self:Price(id)
        if p or withMissing then
            local link, sell = PC.Link(id, text)
            out[#out + 1] = PC.Reply(link, p, sell)
            if p then priced = priced + 1 end
        end
    end
    return out, priced
end

function PC.Hash(text)
    local h = 5381
    for i = 1, #text do h = (h * 33 + text:byte(i)) % 2147483647 end
    return h
end

function PC.QueryId(key, text)
    return string.format("%08x", PC.Hash(key .. "\n" .. text))
end

local function freshAsker(key)
    local t = now()
    for k, at in pairs(lastAsk) do
        if t - at > PC.ASKER_GAP then lastAsk[k] = nil end
    end
    if lastAsk[key] then return false end
    lastAsk[key] = t
    return true
end

local function budget(count)
    local t = now()
    for i = #sentAt, 1, -1 do
        if t - sentAt[i] > 60 then table.remove(sentAt, i) end
    end
    return #sentAt + count <= PC.PER_MINUTE
end

function PC:Whisper(to, lines)
    if not budget(#lines) then return false end
    local t = now()
    for k, at in pairs(ownReplies) do
        if t - at > PC.KEEP then ownReplies[k] = nil end
    end
    for _, text in ipairs(lines) do
        sentAt[#sentAt + 1] = t
        ownReplies[text] = t
        ns.Comm:Say(text, "WHISPER", to)
    end
    return true
end

function PC.Deferred()
    local loaded = C_AddOns and C_AddOns.IsAddOnLoaded or _G.IsAddOnLoaded
    if not loaded then return false end
    local ok, on = pcall(loaded, "GuildPriceCheck")
    return ok and on and true or false
end

local function entry(q)
    local e = pending[q]
    if e then return e end
    if pendingCount >= PC.MAX_PENDING then return nil end
    e = { claims = {}, at = now() }
    pending[q] = e
    pendingCount = pendingCount + 1
    C_Timer.After(PC.KEEP, function()
        if pending[q] == e then
            pending[q] = nil
            pendingCount = pendingCount - 1
        end
    end)
    return e
end

local function wins(q, who, c, best, bestWho)
    if not best then return true end
    if c.n ~= best.n then return c.n > best.n end
    return PC.Hash(q .. who) < PC.Hash(q .. bestWho)
end

function PC:Decide(q)
    local e = pending[q]
    if not e or not e.lines or e.done then return end
    e.done = true
    local me = ns:PlayerKey()
    local best, bestWho
    for who, c in pairs(e.claims) do
        if wins(q, who, c, best, bestWho) then best, bestWho = c, who end
    end
    if bestWho == me then self:Whisper(e.to, e.lines) end
end

function PC:OnGuildAsk(text, sender)
    if not self:Enabled() or not PC.IsAsk(text) or isSecret(sender) or PC.Deferred() then return end
    local key = ns:NameKey(sender)
    local me = ns:PlayerKey()
    if not key or not me or key == me or not freshAsker(key) then return end
    if ns.Comm:IsHeld() then return end
    local lines, priced = self:Answers(text, false)
    if priced == 0 or not budget(#lines) then return end
    local q = PC.QueryId(key, text)
    local e = entry(q)
    if not e or e.lines then return end
    e.to, e.lines = sender, lines
    e.claims[me] = { n = priced }
    ns.Comm:Send("PC_CLAIM", { q = q, n = priced }, "GUILD", nil, "ALERT")
    C_Timer.After(PC.CLAIM_WINDOW, function() PC:Decide(q) end)
end

function PC:OnClaim(payload, sender, channel)
    if channel ~= "GUILD" or not ns.Comm:IsGuildMember(sender) then return end
    local q, n = payload.q, tonumber(payload.n)
    if type(q) ~= "string" or not q:find("^%x%x%x%x%x%x%x%x$") then return end
    if not n or n < 1 or n > PC.MAX_ITEMS then return end
    local e = entry(q)
    if not e or e.done then return end
    e.claims[sender] = { n = math.floor(n) }
end

function PC:OnWhisperAsk(text, sender)
    if not self:Enabled() or not PC.IsAsk(text) or isSecret(sender) then return end
    local key = ns:NameKey(sender)
    if not key or key == ns:PlayerKey() or not ns.Comm:IsGuildMember(key) or not freshAsker(key) then return end
    local lines = self:Answers(text, true)
    if #lines == 0 then return end
    C_Timer.After(PC.WHISPER_DELAY, function() PC:Whisper(sender, lines) end)
end

function PC:HideReplies() return char().priceHide == true end

function PC:SetHideReplies(on)
    char().priceHide = on and true or nil
end

function PC.HideOwn(msg)
    if not PC:HideReplies() then return false end
    local at = type(msg) == "string" and not isSecret(msg) and ownReplies[msg]
    return at ~= nil and at ~= false and now() - at <= PC.KEEP
end

function PC:Check(text)
    local ids = PC.Items(text or "")
    if #ids == 0 then
        ns:Print("/ghost price, then shift-click an item")
        return
    end
    ns:Print(self:Status())
    for _, line in ipairs(self:Answers(text, true)) do ns:Print((line:gsub("^" .. PC.PREFIX, ""))) end
end

function PC:OnInit()
    ns:On("CHAT_MSG_GUILD", function(_, text, sender) PC:OnGuildAsk(text, sender) end)
    ns:On("CHAT_MSG_WHISPER", function(_, text, sender) PC:OnWhisperAsk(text, sender) end)
    ns.Comm:Register("PC_CLAIM", function(payload, sender, channel) PC:OnClaim(payload, sender, channel) end)
    if ns.AddMessageEventFilter then
        ns.AddMessageEventFilter("CHAT_MSG_WHISPER_INFORM", function(_, _, msg) return PC.HideOwn(msg) end)
    end
end
