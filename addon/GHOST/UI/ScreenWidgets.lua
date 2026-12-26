local ADDON, ns = ...
local GetItemInfo = ns.GetItemInfo
local UI = ns.UI

local ROW = 14
local frames = {}

local function L() return ns.Ledger end
local function me() return ns:PlayerKey() end

local function cfg()
    local at = UI.WidgetLayout()
    at.widgets = at.widgets or { on = {}, lootRows = 5 }
    return at.widgets
end

local function mergeCounts()
    local on, floats = cfg().on, UI.WidgetLayout().floats or {}
    if on.counts and not on.nextraid then
        on.nextraid = true
        floats.w_nextraid = floats.w_counts
        if floats.w_nextraid then floats.w_nextraid.h = nil end
        for _, saved in pairs(floats) do
            if saved.snap and saved.snap.to == "w_counts" then saved.snap.to = "w_nextraid" end
        end
    end
    on.counts, floats.w_counts = nil, nil
    for _, saved in pairs(floats) do
        if saved.snap and saved.snap.to == "w_counts" then saved.snap = nil end
    end
end

local function colored(key)
    local r, g, b = UI.ClassColor(key)
    return UI.NameLink(key, string.format("|cff%02x%02x%02x%s|r", r * 255, g * 255, b * 255, UI.MemberName(key)))
end

local function muted(text) return UI.Hex("muted") .. text .. "|r" end

function UI.TimeLeft(seconds)
    seconds = math.max(0, math.floor(seconds))
    local h, m = math.floor(seconds / 3600), math.floor(seconds / 60) % 60
    if h > 0 then return h .. "h " .. m .. "m left" end
    return m .. "m left"
end

function UI.ToRollWhen(it, now)
    if it.corpse then return "On corpse" end
    return UI.TimeLeft((ns.Loot and ns.Loot.TRADE_WINDOW or 0) - (now - it.at))
end

local function nextRaid()
    local Ledger = L()
    local now = Ledger:Now()
    for _, ev in ipairs(Ledger:Events(math.floor(now / Ledger.DAY), 14)) do
        if ev.team and Ledger:TeamRole(ev.team) ~= nil and not ev.cancelled and ev.at + (ev.len or 180) * 60 > now then
            return ev
        end
    end
    return nil
end

local function whenText(at)
    local Ledger = L()
    at = Ledger:GuildTime(at)
    local on = math.floor(at / Ledger.DAY)
    local days = on - Ledger:GuildDay(Ledger:Now())
    local day = days <= 0 and "Today" or (days == 1 and "Tomorrow") or UI.WEEKDAYS_SHORT[Ledger._weekday(on)]
    if days >= 7 then
        local _, m, d = Ledger._civil(on)
        day = day .. " " .. d .. " " .. UI.MONTHS[m]:sub(1, 3)
    end
    return day .. " " .. UI.Clock((at % Ledger.DAY) / 60)
end

local function age(seconds)
    seconds = math.max(0, seconds)
    if seconds >= 86400 then return math.floor(seconds / 86400) .. "d" end
    if seconds >= 3600 then return math.floor(seconds / 3600) .. "h" end
    return math.floor(seconds / 60) .. "m"
end

local unnamed = {}
local function itemInfo(id)
    if not GetItemInfo then return nil end
    local name, _, quality = GetItemInfo(id)
    if not name then unnamed[id] = true end
    return name, quality
end

local function itemName(id)
    local name, quality = itemInfo(id)
    if not name then return "Item " .. id end
    local c = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    return c and (c.hex or "|cffffffff") .. name .. "|r" or name
end

local function itemLink(id)
    local name, quality = itemInfo(id)
    local c = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    local link = UI.ItemLink(id, name)
    return c and (c.hex or "|cffffffff") .. link .. "|r" or link
end

local function dim(text) return UI.Hex("dim") .. text .. "|r" end

local function answerText(ev)
    local ans = L():AnswerFor(ev)
    if not ans then return UI.Hex("gold") .. "Answer|r" end
    local tint = ans == "going" and UI.Good() or (ans == "late" and UI.Mid())
        or ((ans == "absent" or ans == "notgoing") and UI.Bad()) or UI.Hex("dim")
    return tint .. (UI.ANSWER_TEXT and UI.ANSWER_TEXT[ans] or ans) .. "|r"
end

local function none(text) return { { muted(text) }, empty = true } end

local SPEC_TEXT = { ms = "MS", os = "OS", sr = "Soft reserve" }
local GROUP_TEXT = { ms = "Need", os = "Greed" }
local TIP_ROLLS = 15

function UI.LootRollsTip(owner, item)
    ns.TipOwner(owner)
    local name, quality = itemInfo(item.item)
    local c = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    GameTooltip:SetText(name or ("Item " .. item.item), c and c.r or 1, c and c.g or 1, c and c.b or 1)
    local taken = item.how == "de" or item.how == "bank"
    GameTooltip:AddDoubleLine(taken and "Taken by" or "Winner", colored(item.to), 0.7, 0.7, 0.7)
    if item.how ~= "looted" and UI.LootReason then
        GameTooltip:AddDoubleLine("How", UI.LootReason(item), 0.7, 0.7, 0.7, 1, 1, 1)
    end
    if item.boss then GameTooltip:AddDoubleLine("Boss", item.boss, 0.7, 0.7, 0.7, 1, 1, 1) end
    local rolls = L()._rollsOf(item.rolls)
    GameTooltip:AddLine(" ")
    if #rolls == 0 then
        GameTooltip:AddLine("No rolls recorded", 0.6, 0.6, 0.6)
    else
        GameTooltip:AddLine("Rolls (" .. #rolls .. ")", 1, 0.82, 0)
        local words = item.how == "group" and GROUP_TEXT or SPEC_TEXT
        for i = 1, math.min(TIP_ROLLS, #rolls) do
            local r = rolls[i]
            local label = colored(r.key) .. " " .. muted(words[r.spec] or SPEC_TEXT.ms)
            if (r.count or 0) > 0 then label = label .. muted(" +" .. r.count) end
            local won = r.key == item.to
            GameTooltip:AddDoubleLine(label, tostring(r.roll), 1, 1, 1, won and 0.25 or 1, won and 0.82 or 1,
                won and 0.25 or 1)
        end
        if #rolls > TIP_ROLLS then GameTooltip:AddLine(muted("+" .. (#rolls - TIP_ROLLS) .. " more")) end
    end
    GameTooltip:Show()
end

local answerMenu, rollMenu

local WIDGETS = {
    { key = "nextraid", label = "Next raid", w = 220, tick = true, uses = { LEDGER_UPDATED = true },
        tip = "The next raid of a team this character is on|nThe answer line changes the answer, the rest opens it",
        lines = function()
        local ev = nextRaid()
        if not ev then return none("None planned") end
        local team = L():State().teams[ev.team]
        local n = L():AnswerCounts(ev)
        local function open() UI:OpenEvent(ev) end
        return {
            { ev.raid or ev.name or "Raid night", UI.Hex("body") .. whenText(ev.at) .. "|r", open = open },
            { dim(team and team.name or "Raid team"), answerText(ev), answer = ev, open = answerMenu },
            { UI.Good() .. (n.going or 0) .. " going|r   " .. UI.Mid() .. (n.late or 0) .. " late|r   " ..
                UI.Bad() .. ((n.absent or 0) + (n.notgoing or 0)) .. " absent|r", open = open },
        }
    end },
    { key = "online", label = "Online", tip = "Guildmates online now", w = 180, uses = { ROSTER_UPDATED = true },
        lines = function(cap)
        local names = {}
        for _, m in ipairs(ns.Roster and ns.Roster:GetMembers() or {}) do
            if m.online then names[#names + 1] = { key = m.key, name = UI.MemberName(m.key) } end
        end
        table.sort(names, function(a, b) return a.name < b.name end)
        local out = { { #names .. " online", open = function() UI:ShowPage("roster") end } }
        local room = cap and math.max(1, cap - 2) or 8
        if cap and #names <= cap - 1 then room = #names end
        for i = 1, math.min(room, #names) do out[#out + 1] = { colored(names[i].key) } end
        if #names > room then out[#out + 1] = { muted("+" .. (#names - room) .. " more") } end
        return out
    end },
    { key = "loot", label = "Recent loot", tip = "The guild's latest loot; point at an item for its rolls and winner",
        w = 220, items = true, uses = { LEDGER_UPDATED = true }, lines = function(cap)
        local out = {}
        for _, item in ipairs(L():Loot()) do
            out[#out + 1] = { itemName(item.item), loot = item, open = function()
                if UI.OpenLoot then UI:OpenLoot(item.id) end
            end }
            if #out >= (cap or cfg().lootRows or 5) then break end
        end
        if #out == 0 then return none("Nothing yet") end
        return out
    end },
    { key = "attendance", label = "Attendance", tip = "This character's raid attendance", w = 160,
        uses = { LEDGER_UPDATED = true }, lines = function()
        local got, counted = L():Attendance(me())
        if counted == 0 then return none("No nights yet") end
        return { { dim(got .. " of " .. counted .. (counted == 1 and " night" or " nights")),
            UI.Hex("body") .. math.floor(got / counted * 100 + 0.5) .. "%|r",
            open = function() UI:ShowMember(me()) end } }
    end },
    { key = "feed", label = "Guild feed", tip = "Joins and epic loot from the last week", w = 240, tick = true,
        items = true, uses = { LEDGER_UPDATED = true, ROSTER_UPDATED = true }, lines = function(cap)
        local Ledger = L()
        local now, most = Ledger:Now(), cap or 6
        local since = now - 7 * Ledger.DAY
        local events = {}
        for _, m in ipairs(ns.Roster and ns.Roster:GetMembers(true) or {}) do
            if m.joinedAt and m.joinedAt >= since and not m.left then
                events[#events + 1] = { at = m.joinedAt, who = m.key }
            end
        end
        local wins = 0
        for _, item in ipairs(Ledger:Loot()) do
            if item.at < since or wins >= most then break end
            local _, quality = itemInfo(item.item)
            if (quality or 4) >= 4 then
                wins = wins + 1
                events[#events + 1] = { at = item.at, who = item.to, item = item }
            end
        end
        table.sort(events, function(a, b)
            if a.at ~= b.at then return a.at > b.at end
            return a.who < b.who
        end)
        local out = {}
        for i = 1, math.min(most, #events) do
            local e = events[i]
            local item = e.item
            out[i] = { colored(e.who) .. (item and " won " .. itemLink(item.item) or " joined"), age(now - e.at),
                open = item and function()
                    if UI.OpenLoot then UI:OpenLoot(item.id) end
                end or nil }
        end
        if #out == 0 then return none("Quiet week") end
        return out
    end },
    { key = "bank", label = "Guild bank", tip = "The bank's gold and flasks, as last read", w = 180, items = true,
        uses = { BANK_UPDATED = true }, lines = function()
        local c = ns.Bank and ns.Bank:Contents() or {}
        if not c.at then return none("Not read yet") end
        local flasks = 0
        for id, n in pairs(c.items or {}) do
            local name = itemInfo(id)
            if name and name:find("Flask", 1, true) then flasks = flasks + n end
        end
        local function open() UI:ShowPage("bank") end
        return { { dim("Gold"), UI.Hex("gold") .. math.floor((c.gold or 0) / 10000) .. "g|r", open = open },
            { dim("Flasks"), UI.Hex("body") .. flasks .. "|r", open = open } }
    end },
    { key = "toroll", label = "Loot to roll", tip = "Items the loot master has not rolled out yet", w = 240,
        tick = true, items = true, uses = { LOOT_UPDATED = true, ROLL_CHANGED = true, LEDGER_UPDATED = true },
        lines = function()
        local out = {}
        local now = L():Now()
        for i, it in ipairs(ns.Loot and ns.Loot:ToRoll() or {}) do
            out[#out + 1] = { it.link or itemName(it.item), UI.ToRollWhen(it, now), index = i, item = it,
                open = rollMenu }
        end
        for _, o in ipairs(ns.Handout and ns.Handout:Owed() or {}) do
            local text, right = UI.OwedLine(o)
            out[#out + 1] = { text, right, owed = o, item = { item = o.item, link = o.link }, open = rollMenu }
        end
        if #out == 0 then return none("Nothing waiting") end
        return out
    end },
}
UI.SCREEN_WIDGETS = WIDGETS
function UI.WidgetOn(key) return cfg().on[key] == true end

local function groupNames()
    local keys = {}
    for key in pairs(ns.Roll and ns.Roll:Group() or {}) do keys[#keys + 1] = key end
    table.sort(keys, function(a, b) return UI.MemberName(a) < UI.MemberName(b) end)
    return keys
end

local RULE_ITEMS = { { "de", "Always to the disenchanter" }, { "bank", "Always to the bank holder" },
    { "me", "Always keep" } }

function UI.ToRollMenu(owner, it)
    local Roll, Loot, Handout = ns.Roll, ns.Loot, ns.Handout
    local runs = Roll and Roll:MayRun(me())
    local s = runs and Roll.session
    local function index() return Loot:IndexOf(it.item) end
    local items = { { it.link or itemName(it.item), nil, title = true } }
    for _, o in ipairs(ns.LootWon and ns.LootWon:Waiting() or {}) do
        if o.item == it.item then
            items[#items + 1] = { "Award to " .. UI.MemberName(o.to), function() ns.LootWon:Accept(o) end }
        end
    end
    if not runs then
        items[#items + 1] = { "Roll off needs loot master or raid lead", nil, title = true }
    elseif s and s.item == it.item and not s.award then
        local top, tied = Roll:Ranked()[1], Roll:Tied()
        if tied then items[#items + 1] = { "Tiebreaker roll", function() Roll:TieBreak() end } end
        for _, key in ipairs(tied or { top and top.key }) do
            items[#items + 1] = { "Award to " .. UI.MemberName(key), function() Roll:Award(key) end }
        end
        if top or tied then items[#items + 1] = { "Cancel roll", function() Roll:Cancel() end } end
    elseif not s or s.award then
        items[#items + 1] = { "Roll off", function() Roll:Start(it.link) end }
    end
    local give = {}
    for _, key in ipairs(groupNames()) do
        give[#give + 1] = { UI.MemberName(key), function() Loot:Route(index(), "lm", key) end }
    end
    if #give > 0 then items[#items + 1] = { "Give to", nil, sub = give } end
    items[#items + 1] = { "Disenchant", function() Loot:Route(index(), "de") end }
    items[#items + 1] = { "Bank", function() Loot:Route(index(), "bank") end }
    items[#items + 1] = { "Not rolling", function() Loot:Dismiss(index()) end }
    if Handout then
        local current = Handout:ItemRule(it.item)
        local rules = {}
        for _, r in ipairs(RULE_ITEMS) do
            rules[#rules + 1] = { r[2], function() Handout:SetItemRule(it.item, r[1]) end, checked = current == r[1] }
        end
        rules[#rules + 1] = { "No rule", function() Handout:SetItemRule(it.item, nil) end, checked = current == nil }
        items[#items + 1] = { "Hand-out rule", nil, sub = rules }
    end
    UI:Menu(owner, items)
end

function UI.OwedMenu(owner, o)
    local Handout = ns.Handout
    UI:Menu(owner, {
        { o.link or itemName(o.item), nil, title = true },
        { "Trade " .. UI.MemberName(o.to), function() Handout:Trade(o.to) end },
        { "Already handed over", function()
            for i, x in ipairs(Handout:Owed()) do
                if x == o then return Handout:Forget(i) end
            end
        end },
    })
end

function UI.OwedLine(o)
    return (o.link or itemName(o.item)) .. UI.Hex("dim") .. " to|r " .. colored(o.to),
        ns.Handout:TimeLeftFor(o)
end

function rollMenu(row)
    if row.data.owed then return UI.OwedMenu(row, row.data.owed) end
    UI.ToRollMenu(row, row.data.item)
end

function answerMenu(row)
    local ev = row.data.answer
    UI:Menu(row, {
        { ev.raid or ev.name or "Raid night", nil, title = true },
        { "Going", function()
            if not L():Add("answer", { ev = ev.id, m = me(), ans = "going" }) then ns:Print("Not allowed") end
        end },
        { "Late", function() UI:OpenEvent(ev) end },
        { "Absent", function() UI:OpenEvent(ev) end },
    })
end

local function newRow(f, i)
    local r = CreateFrame("Button", nil, f.body)
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetAllPoints()
    r.hl:SetColorTexture(1, 1, 1, 0.07)
    r.right = UI:Text(r, "GameFontDisableSmall")
    r.right:SetPoint("RIGHT", -2, 0)
    r.text = UI:Text(r, "GameFontHighlightSmall")
    r.text:SetPoint("LEFT", 2, 0)
    r.text:SetPoint("RIGHT", r.right, "LEFT", -6, 0)
    r.text:SetJustifyH("LEFT")
    r.text:SetWordWrap(false)
    UI.NameLinks(r)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r:RegisterForDrag("LeftButton")
    r:SetScript("OnDragStart", function() f:GetScript("OnDragStart")(f) end)
    r:SetScript("OnDragStop", function() f:GetScript("OnDragStop")(f) end)
    r:SetScript("OnClick", function(self)
        local data = self.data
        if not data then return end
        if data.loot and UI.LinkToChat(data.loot.item) then return end
        if data.open then data.open(self) end
    end)
    r:SetScript("OnEnter", function() f:Hover() end)
    UI.ItemHover(r, function(self)
        if self.data and self.data.loot then
            UI.LootRollsTip(self, self.data.loot)
        elseif self.data and self.data.item and self.data.item.link then
            ns.TipOwner(self)
            GameTooltip:SetHyperlink(self.data.item.link)
            GameTooltip:Show()
        end
    end, r.text)
    UI:ApplyFonts(r)
    f.rows[i] = r
    return r
end

local function live(f)
    local look = UI.FloatLook()
    if not (f and f.wanted and look.shown) then return false end
    return not (look.combat == "hide" and InCombatLockdown and InCombatLockdown())
end

local function fill(def)
    local f = frames[def.key]
    if not live(f) or f.filling then return end
    f.filling = true
    f.rows = f.rows or {}
    local rowH = UI._fontHeight((f.rows[1] or newRow(f, 1)).text, ROW, 2)
    local cap = f.saved.h and math.max(1, math.floor((f.saved.h - f.headH - 8) / rowH)) or nil
    local lines = def.lines(cap)
    for i, line in ipairs(lines) do
        local r = f.rows[i] or newRow(f, i)
        r:SetHeight(rowH)
        r:SetPoint("TOPLEFT", 0, -(i - 1) * rowH)
        r:SetPoint("RIGHT")
        r.text:SetText(line[1])
        r.right:SetText(line[2] or "")
        r.data = line
        r.hl:SetAlpha(line.open and 1 or 0)
        r:EnableMouse(line.open ~= nil or line[1]:find("|H", 1, true) ~= nil)
        r:Show()
    end
    for i = #lines + 1, #f.rows do f.rows[i]:Hide() end
    f:SetHeight(math.max(f.headH + #lines * rowH + 8, f.saved.h or 0))
    UI:SetFloaterEmpty(f, lines.empty == true)
    f.filling = false
end

local function refreshAll()
    for _, def in ipairs(WIDGETS) do fill(def) end
end
UI.RefreshScreenWidgets = refreshAll

local function showSaved()
    mergeCounts()
    local on = {}
    for key in pairs(cfg().on) do on[key] = true end
    for _, def in ipairs(WIDGETS) do
        if on[def.key] or frames[def.key] then UI:SetWidget(def.key, on[def.key]) end
    end
end

function UI:SetWidget(key, on)
    cfg().on[key] = on and true or nil
    UI.WidgetLayout().seeded = true
    local def
    for _, d in ipairs(WIDGETS) do
        if d.key == key then def = d end
    end
    if not def then return end
    if on and not frames[key] then
        frames[key] = UI:Floater("w_" .. key, def.label, def.w, 60, function() cfg().on[key] = nil end)
        frames[key].onResize = function() fill(def) end
        frames[key]:HookScript("OnShow", function() fill(def) end)
        frames[key]:EnableScale(0.6, 2.5, { minW = 120, maxW = 600, minH = 24 + ROW + 4, maxH = 600 })
    end
    if frames[key] then frames[key]:Want(on) end
    fill(def)
end

for _, def in ipairs(WIDGETS) do
    UI:AddSetting("widgets", "Widgets", { kind = "check", label = def.label, tip = def.tip,
        get = function() return cfg().on[def.key] == true end,
        set = function(v) UI:SetWidget(def.key, v) end })
end
UI:AddSetting("widgets", "Placement", { kind = "check", label = "Show widgets", tip = "Widgets and pinned notes",
    get = function() return UI.FloatLook().shown ~= false end,
    set = function(v)
        UI.FloatLook().shown = v and true or false
        UI:RefreshFloaters()
    end })
UI:AddSetting("widgets", "Placement", { kind = "check", label = "Lock widgets",
    tip = "Locked widgets and pinned notes stay put, and empty widgets hide|nRows still take clicks",
    get = function() return UI:FloatersLocked() end,
    set = function(v) UI:LockFloaters(v) end })
UI:AddSetting("widgets", "Placement", { kind = "check", label = "Own layout",
    tip = "This character keeps its own widgets, places and look|nOff shares one layout with every character",
    get = function() return ns.char ~= nil and ns.char.ownWidgets == true end,
    set = function(v)
        UI:UseOwnLayout(v)
        showSaved()
    end })
UI:AddSetting("widgets", "Placement", { kind = "button", label = "Places", tip = "Back to their starting spots",
    text = "Reset", run = function() UI:ResetFloaters() end })
UI:AddSetting("widgets", "Look", { kind = "choice", label = "Background", tip = "Behind widgets and pinned notes",
    choices = function() return { { 0, "None" }, { 0.3, "Light" }, { 0.6, "Medium" }, { 0.9, "Solid" } } end,
    get = function() return UI.FloatLook().bg end,
    set = function(v)
        UI.FloatLook().bg = v
        UI:RefreshFloaters()
    end })
UI:AddSetting("widgets", "Look", { kind = "choice", label = "In combat", tip = "Widgets in combat",
    choices = function() return { { "show", "Show" }, { "fade", "Fade" }, { "hide", "Hide" } } end,
    get = function() return UI.FloatLook().combat end,
    set = function(v)
        UI.FloatLook().combat = v
        UI:RefreshFloaters()
    end })
UI:AddSetting("widgets", "Recent loot", { kind = "choice", label = "Rows", tip = "Items the Recent loot widget lists",
    choices = function() return { { 3, "3" }, { 5, "5" }, { 8, "8" }, { 10, "10" } } end,
    get = function() return cfg().lootRows or 5 end,
    set = function(v)
        cfg().lootRows = v
        if frames.loot then frames.loot.saved.h = nil end
        refreshAll()
    end })

local owner = {}
local due, queued = {}, false
local function soon(wants)
    for _, def in ipairs(WIDGETS) do
        if wants(def) then due[def] = true end
    end
    if queued or next(due) == nil then return end
    queued = true
    C_Timer.After(0.5, function()
        local now = due
        due, queued = {}, false
        for def in pairs(now) do fill(def) end
    end)
end
local function usedBy(msg)
    return function(def) return def.uses[msg] end
end
for _, msg in ipairs({ "LEDGER_UPDATED", "LOOT_UPDATED", "BANK_UPDATED", "ROLL_CHANGED" }) do
    ns.RegisterCallback(owner, msg, function() soon(usedBy(msg)) end)
end
ns.RegisterCallback(owner, "LOOK_CHANGED", function() soon(function() return true end) end)
local heldBack = false
ns.RegisterCallback(owner, "ROSTER_UPDATED", function()
    if InCombatLockdown and InCombatLockdown() then
        heldBack = true
    else
        soon(usedBy("ROSTER_UPDATED"))
    end
end)
ns:On("GET_ITEM_INFO_RECEIVED", function(_, id)
    if not unnamed[id] then return end
    unnamed[id] = nil
    soon(function(def) return def.items end)
end)
ns:On("PLAYER_REGEN_ENABLED", function()
    if heldBack then
        heldBack = false
        soon(usedBy("ROSTER_UPDATED"))
    end
end)
ns:On("PLAYER_LOGIN", function()
    showSaved()
    if C_Timer and C_Timer.NewTicker then
        C_Timer.NewTicker(60, function()
            for _, def in ipairs(WIDGETS) do
                if def.tick then fill(def) end
            end
        end)
    end
end)
