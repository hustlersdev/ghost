-- Crafting reads the recipes a player knows when the player opens a profession window, keeps them with the
-- character, and hands them to the member report so the guild learns who can make what. It also builds the
-- guild's recipe list from every member's report, for the Crafting page.
--
-- The game has had two ways to read a profession window. The classic one lists the window's lines with
-- GetTradeSkillInfo, and enchanting in the original game opens a craft window read with GetCraftInfo instead.
-- The retail one lists recipe ids through C_TradeSkillUI. Forever has only the retail one (its login check
-- finds every classic function missing), so it comes first and the others stay for clients that have them.

local ADDON, ns = ...

local Crafting = ns:NewModule("Crafting")

local function isSecret(value)
    return issecretvalue and issecretvalue(value) or false
end

-- IdOf turns a recipe's link into what it makes: the item id, or the negative spell id of an enchant.
function Crafting._idOf(link)
    if type(link) ~= "string" or isSecret(link) then return nil end
    local item = tonumber(link:match("item:(%d+)"))
    if item then return item end
    local spell = tonumber(link:match("enchant:(%d+)") or link:match("spell:(%d+)"))
    if spell then return -spell end
    return nil
end

local function readClassic()
    if not (GetTradeSkillLine and GetNumTradeSkills and GetTradeSkillInfo and GetTradeSkillItemLink) then return nil end
    local prof = GetTradeSkillLine()
    if type(prof) ~= "string" or prof == "" or prof == "UNKNOWN" or isSecret(prof) then return nil end
    local ids = {}
    for i = 1, GetNumTradeSkills() or 0 do
        local _, kind = GetTradeSkillInfo(i)
        if kind and kind ~= "header" and kind ~= "subheader" then
            local id = Crafting._idOf(GetTradeSkillItemLink(i))
            if id then ids[#ids + 1] = id end
        end
    end
    return prof, ids
end

local function readCraft()
    if not (GetCraftDisplaySkillLine and GetNumCrafts and GetCraftInfo) then return nil end
    local prof = GetCraftDisplaySkillLine()
    if type(prof) ~= "string" or prof == "" or isSecret(prof) then return nil end
    local ids = {}
    for i = 1, GetNumCrafts() or 0 do
        local _, _, kind = GetCraftInfo(i)
        if kind and kind ~= "header" then
            local link = (GetCraftItemLink and GetCraftItemLink(i)) or (GetCraftRecipeLink and GetCraftRecipeLink(i))
            local id = Crafting._idOf(link)
            if id then ids[#ids + 1] = id end
        end
    end
    return prof, ids
end

-- A profession window can show someone else's recipes: a linked profession from chat, the guild's crafters list
-- or a crafting order's crafter. Those are not the player's own and are never kept.
local function notOwn(T)
    for _, name in ipairs({ "IsTradeSkillLinked", "IsTradeSkillGuild", "IsNPCCrafting", "IsTradeSkillGuildMember" }) do
        local fn = T[name]
        if fn then
            local ok, yes = pcall(fn)
            if ok and yes and not isSecret(yes) then return true end
        end
    end
    return false
end

-- ProfessionName reads the open window's profession, from the base profession first and the child (the
-- expansion's tier) after, since one of them is missing on some clients.
local function professionName(T)
    for _, name in ipairs({ "GetBaseProfessionInfo", "GetChildProfessionInfo" }) do
        local fn = T[name]
        if fn then
            local ok, info = pcall(fn)
            if ok and type(info) == "table" then
                local prof = info.parentProfessionName or info.professionName
                if type(prof) == "string" and prof ~= "" and not isSecret(prof) then return prof end
            end
        end
    end
    return nil
end

-- CleanMats copies a recipe's materials with every value checked, since they also arrive from other players. They are
-- kept flat, { item, count, item, count, ... }, which is the leanest on the wire, with n as how many one craft
-- makes when that is more than one and x as the most when it varies.
function Crafting._cleanMats(raw)
    if type(raw) ~= "table" then return nil end
    local function whole(v, hi)
        if type(v) ~= "number" or isSecret(v) or v ~= v or v < 1 or v > hi then return nil end
        return math.floor(v)
    end
    local out = {}
    for i = 1, math.min(#raw, 24), 2 do
        local item, count = whole(raw[i], 10000000), whole(raw[i + 1], 10000)
        if item and count then
            out[#out + 1] = item
            out[#out + 1] = count
        end
    end
    if #out == 0 then return nil end
    local n, x = whole(raw.n, 1000), whole(raw.x, 1000)
    if n and n > 1 then out.n = n end
    if x and x > (n or 1) then out.x = x end
    -- "o" marks a list its sender read from their own profession window.
    if raw.o == 1 or raw.o == true then out.o = 1 end
    return out
end

-- ReadMats reads what one recipe takes from its schematic. A slot lists its item once for each quality, so the first
-- one stands for it. Basic slots (type 1) are what the recipe always takes; optional ones are left out.
local function readMats(T, recipeID)
    local schematic = T.GetRecipeSchematic(recipeID, false)
    if type(schematic) ~= "table" then return nil end
    local basic, required = {}, {}
    for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
        local reagent = slot.reagents and slot.reagents[1]
        if reagent and reagent.itemID then
            local list
            if slot.required ~= false and (slot.reagentType == nil or slot.reagentType == 1) then
                list = basic
            elseif slot.required then
                list = required
            end
            if list then
                list[#list + 1] = reagent.itemID
                list[#list + 1] = slot.quantityRequired or 1
            end
        end
    end
    local mats = #basic > 0 and basic or required
    mats.n, mats.x = schematic.quantityMin, schematic.quantityMax
    return Crafting._cleanMats(mats)
end

local function readRetail()
    local T = C_TradeSkillUI
    if not (T and T.GetAllRecipeIDs and T.GetRecipeInfo) then return nil, nil, "no C_TradeSkillUI" end
    if T.IsTradeSkillReady then
        local ok, ready = pcall(T.IsTradeSkillReady)
        if ok and ready == false then return nil, nil, "not ready" end
    end
    if notOwn(T) then return nil, nil, "not own" end
    local prof = professionName(T)
    if not prof then return nil, nil, "no profession name" end
    local ids, seen, mats = {}, {}, {}
    local okAll, all = pcall(T.GetAllRecipeIDs)
    for _, recipeID in ipairs(okAll and type(all) == "table" and all or {}) do
        local okRecipe, recipe = pcall(T.GetRecipeInfo, recipeID)
        -- A client that leaves out learned lists only what the player knows.
        if okRecipe and type(recipe) == "table" and recipe.learned ~= false and not recipe.isDummyRecipe then
            local link = T.GetRecipeItemLink and select(2, pcall(T.GetRecipeItemLink, recipeID))
            local id = Crafting._idOf(link) or -recipeID
            if not seen[id] then
                seen[id] = true
                ids[#ids + 1] = id
                local okMats, found = pcall(readMats, T, recipeID)
                if okMats then mats[id] = found end
            end
        end
    end
    return prof, ids, nil, mats
end

-- Scan reads the open profession window and keeps its recipes when they differ from the ones already kept, in
-- which case the player's report goes out again.
function Crafting:Scan(reader, event)
    local ok, prof, ids, why, mats = pcall(reader)
    if not ok then prof, ids, why = nil, nil, tostring(prof) end
    Crafting._note(event, prof, ids, why, mats)
    if not prof or not ids or #ids == 0 then return false end
    -- The materials are kept even when the recipes are the same as before, since an older copy kept none.
    Crafting:KeepOwn(mats)
    table.sort(ids)
    ns.char = ns.char or {}
    ns.char.recipes = ns.char.recipes or {}
    local old = ns.char.recipes[prof]
    if old and #old == #ids then
        local same = true
        for i = 1, #ids do
            if old[i] ~= ids[i] then same = false end
        end
        if same then return false end
    end
    ns.char.recipes[prof] = ids
    if ns.Self and ns.Self.Schedule then ns.Self:Schedule(3) end
    ns:Fire("RECIPES_CHANGED")
    return true
end

-- Note keeps the last scan's outcome in the saved data (GHOSTDB.craftCheck), so a profession window that yields
-- nothing on a client can be told apart from one that was never opened.
function Crafting._note(event, prof, ids, why, mats)
    local withMats = 0
    for _ in pairs(mats or {}) do withMats = withMats + 1 end
    if not ns.db then return end
    ns.db.craftCheck = {
        at = GetServerTime and GetServerTime() or time(),
        event = event,
        prof = prof,
        count = ids and #ids or 0,
        mats = withMats,
        why = why or (not prof and "no profession") or (ids and #ids == 0 and "no recipes") or nil,
    }
end

------------------------------------------------------------------------------------------------------------
-- Materials
------------------------------------------------------------------------------------------------------------

-- What a recipe takes is the same for everyone who knows it, so it stays out of the member reports, which go out on
-- every change of gear. Each copy keeps one account-wide list (GHOSTDB.mats) by what the recipe makes. A crafter tells
-- the guild once when a scan finds something new, and a copy that opens the Crafting page without some recipe's
-- materials asks for just those; whoever has them answers on the guild channel, so one answer serves everyone.
Crafting.CHUNK = 60        -- recipes in one message
Crafting.ASK_MAX = 400     -- recipes asked for at once
Crafting.ASK_GAP = 300     -- seconds between this copy's questions
Crafting.ANSWER_GAP = 60   -- seconds before the same recipe is sent again
Crafting.MATS_MAX = 6000   -- recipes kept

local function matStore()
    if not ns.db then return {} end
    ns.db.mats = type(ns.db.mats) == "table" and ns.db.mats or {}
    return ns.db.mats
end

-- Mats gives a recipe's materials, { item, count, ..., n = made }, or nil while nobody has shared them.
function Crafting:Mats(id)
    return matStore()[id]
end

local function sameMats(a, b)
    if not a or not b or #a ~= #b or a.n ~= b.n or a.x ~= b.x then return false end
    for i = 1, #a do
        if a[i] ~= b[i] then return false end
    end
    return true
end

local sentAt = {}

-- ShareMats sends the materials of the given recipes to the guild, a chunk at a time.
function Crafting:ShareMats(ids)
    local store, chunk, n = matStore(), {}, 0
    local function send()
        if n > 0 then ns.Comm:Send("MATS", { m = chunk }, "GUILD", nil, "BULK") end
        chunk, n = {}, 0
    end
    for _, id in ipairs(ids) do
        local mats = store[id]
        if mats then
            local out = { n = mats.n, x = mats.x, o = mats.own and 1 or nil }
            for i = 1, #mats do out[i] = mats[i] end
            chunk[id], n = out, n + 1
            sentAt[id] = GetTime()
            if n >= Crafting.CHUNK then send() end
        end
    end
    send()
end

-- KeepOwn keeps what the player's own window showed, which outranks anything heard, and shares what was new.
function Crafting:KeepOwn(mats)
    local store, new = matStore(), {}
    for id, found in pairs(mats or {}) do
        if not sameMats(store[id], found) then new[#new + 1] = id end
        found.own = true
        store[id] = found
    end
    if #new == 0 then return end
    table.sort(new)
    if IsInGuild() then self:ShareMats(new) end
    ns:Fire("RECIPES_CHANGED")
end

local askedAt, askGap, gotSinceAsk
-- AskMats asks the guild for the materials of the recipes this copy knows of but has none for. A question nobody
-- could answer doubles the wait before the next one, up to ASK_GAP_MAX, and an answer puts it back.
Crafting.ASK_GAP_MAX = 3600
function Crafting:AskMats(index)
    if not IsInGuild() or (askedAt and GetTime() - askedAt < (askGap or Crafting.ASK_GAP)) then return false end
    local store, ids = matStore(), {}
    for _, entry in ipairs(index or self:Index()) do
        if not store[entry.id] and #ids < Crafting.ASK_MAX then ids[#ids + 1] = entry.id end
    end
    if #ids == 0 then return false end
    if askedAt and not gotSinceAsk then
        askGap = math.min((askGap or Crafting.ASK_GAP) * 2, Crafting.ASK_GAP_MAX)
    else
        askGap = Crafting.ASK_GAP
    end
    askedAt, gotSinceAsk = GetTime(), false
    return ns.Comm:Send("MATS_REQ", { i = ids }, "GUILD", nil, "NORMAL")
end

-- An answer waits a few seconds, longer for a copy that only heard of the recipes, and leaves out what somebody else
-- answers first.
local owed, answering = {}, false
local function onAsk(payload)
    if type(payload.i) ~= "table" then return end
    local store, any, own = matStore(), false, false
    for i = 1, math.min(#payload.i, Crafting.ASK_MAX) do
        local id = payload.i[i]
        local mats = type(id) == "number" and store[id]
        if mats and (not sentAt[id] or GetTime() - sentAt[id] >= Crafting.ANSWER_GAP) then
            owed[id], any = true, true
            own = own or mats.own
        end
    end
    if not any or answering then return end
    answering = true
    C_Timer.After((own and 1 or 6) + math.random() * 4, function()
        answering = false
        local ids = {}
        for id in pairs(owed) do ids[#ids + 1] = id end
        owed = {}
        table.sort(ids)
        Crafting:ShareMats(ids)
    end)
end

local corrected = {}
local function onMats(payload)
    if type(payload.m) ~= "table" then return end
    local store, kept, read, changed = matStore(), 0, 0, false
    local correct = {}
    for _ in pairs(store) do kept = kept + 1 end
    for id, raw in pairs(payload.m) do
        read = read + 1
        if read > 200 or kept >= Crafting.MATS_MAX then break end
        if type(id) == "number" and id ~= 0 and id == math.floor(id) and math.abs(id) <= 10000000 then
            local mats = Crafting._cleanMats(raw)
            if mats then
                local own = mats.o == 1
                mats.o = nil
                local held = store[id]
                if not held then
                    owed[id], sentAt[id] = nil, GetTime()
                    store[id], kept, changed = mats, kept + 1, true
                elseif sameMats(held, mats) then
                    owed[id], sentAt[id] = nil, GetTime()
                elseif held.own then
                    -- What this player's own window showed is right, so a different list is answered with it,
                    -- once a session for each recipe: two crafters whose windows differ do not argue.
                    if not corrected[id] then
                        corrected[id] = true
                        correct[#correct + 1] = id
                        sentAt[id] = nil
                    end
                elseif own then
                    -- A crafter's own reading replaces a list that was only passed along.
                    owed[id], sentAt[id] = nil, GetTime()
                    store[id], changed = mats, true
                end
            end
        end
    end
    if changed then
        gotSinceAsk = true
        ns:Fire("RECIPES_CHANGED")
    end
    if #correct > 0 then onAsk({ i = correct }) end
end

------------------------------------------------------------------------------------------------------------
-- The guild's recipe list
------------------------------------------------------------------------------------------------------------

-- Index gives every recipe the guild's crafters reported, one entry per thing made, with its profession and the
-- keys of the members who know it. Members without GHOST are counted apart, since they report nothing.
-- The index walks every member's every recipe, so it is kept until the roster's records or a recipe list change.
function Crafting:Index()
    local c = Crafting.indexed
    local version = ns.Roster and ns.Roster.version
    if c and c.version == version then return c[1], c[2], c[3] end
    local byId, list = {}, {}
    local without = {}
    for _, m in ipairs(ns.Roster and ns.Roster:GetMembers() or {}) do
        if m.recipes then
            for prof, ids in pairs(m.recipes) do
                for _, id in ipairs(ids) do
                    local entry = byId[id]
                    if not entry then
                        entry = { id = id, prof = prof, crafters = {} }
                        byId[id] = entry
                        list[#list + 1] = entry
                    end
                    entry.crafters[#entry.crafters + 1] = m.key
                end
            end
        elseif not m.hasGhost and not m.left then
            without[#without + 1] = m.key
        end
    end
    Crafting.indexed = { list, byId, without, version = ns.Roster and ns.Roster.version }
    return list, byId, without
end

-- CanCraft says whether a member knows how to make a thing.
function Crafting:CanCraft(key, id)
    local m = ns.Roster and ns.Roster:Get(key)
    for _, ids in pairs(m and m.recipes or {}) do
        for _, x in ipairs(ids) do
            if x == id then return true end
        end
    end
    return false
end

------------------------------------------------------------------------------------------------------------
-- Telling crafters about a request
------------------------------------------------------------------------------------------------------------

-- A new request is whispered once, from the requester's own copy as they post it, so an edit or a sync never sends it
-- again. It goes to the crafter the requester picked, or else to every online crafter who knows the recipe, and never
-- to anyone offline or to the requester. A recipe with many crafters stops at WHISPER_MAX, online ones by name.
Crafting.WHISPER_MAX = 8
Crafting.WHISPER_MATS = { req = "mats from requester", crafter = "crafter's mats", talk = "mats to discuss" }

-- RequestLink is a recipe's thing as a chat link where the game gives one, or its name in brackets.
function Crafting._requestLink(id, name)
    local link
    if id > 0 then
        link = select(2, ns.GetItemInfo(id))
    elseif C_Spell and C_Spell.GetSpellLink then
        link = C_Spell.GetSpellLink(-id)
    end
    if type(link) == "string" and link ~= "" and not isSecret(link) then return link end
    return "[" .. (name or (id > 0 and ("Item " .. id) or ("Spell " .. -id))) .. "]"
end

function Crafting._requestText(link, mats, note)
    local text = "[GHOST] Craft request: " .. link .. ", " .. (Crafting.WHISPER_MATS[mats] or "mats to discuss")
    if note and note ~= "" then text = text .. ". Note: " .. note end
    return text
end

-- WhisperRequest tells the crafters about a request just posted and gives the keys it whispered.
function Crafting:WhisperRequest(id, name, mats, note, crafter)
    local me = ns:PlayerKey()
    local _, byId = self:Index()
    local entry = byId[id]
    local targets = {}
    local function add(key)
        local m = ns.Roster and ns.Roster:Get(key)
        if key ~= me and m and m.online and not m.left and #targets < Crafting.WHISPER_MAX then
            targets[#targets + 1] = key
        end
    end
    if crafter then
        if self:CanCraft(crafter, id) then add(crafter) end
    elseif entry then
        local keys = {}
        for _, k in ipairs(entry.crafters) do keys[#keys + 1] = k end
        table.sort(keys)
        for _, k in ipairs(keys) do add(k) end
    end
    if #targets == 0 then return targets end
    local text = Crafting._requestText(Crafting._requestLink(id, name), mats, note)
    -- The name goes out as the drawer's Whisper button sends it, the roster's name for the member.
    for _, key in ipairs(targets) do
        local m = ns.Roster:Get(key)
        ns.Comm:Say(text, "WHISPER", (m and m.name) or (key:gsub("%-.*$", "")))
    end
    return targets
end

------------------------------------------------------------------------------------------------------------
-- Requests that came in while the crafter was offline
------------------------------------------------------------------------------------------------------------

-- A whisper reaches only crafters online when a request is posted. Every request is in the ledger, which reaches a
-- crafter's copy at login from whoever is online, so the crafter's own copy names the open requests posted while they
-- were away: those meant for them, and those for anyone that their recipes can make. Each is told once per
-- character (GHOSTCharDB.craftTold), and none older than TOLD_DAYS.
Crafting.TOLD_DAYS = 14
Crafting.TOLD_MAX = 5

local function knowsOwn(id)
    for _, ids in pairs(ns.char and ns.char.recipes or {}) do
        for _, x in ipairs(ids) do
            if x == id then return true end
        end
    end
    return false
end

-- Waiting gives the requests to tell about now and marks every open request that concerns the player as told.
-- sessionStart is when this login began: a request posted after it was whispered when it was posted.
function Crafting:Waiting(crafts, me, told, sessionStart, nowTime)
    local out, open = {}, {}
    for _, c in ipairs(crafts) do
        if c.status == "open" or c.status == "claimed" then open[c.id] = true end
        local mine = c.to == me or (not c.to and knowsOwn(c.item))
        if c.status == "open" and c.by ~= me and not told[c.id] and mine then
            told[c.id] = true
            if c.at < sessionStart and c.at >= nowTime - Crafting.TOLD_DAYS * 86400 then out[#out + 1] = c end
        end
    end
    -- Requests that are closed or gone need no mark any more.
    for id in pairs(told) do
        if not open[id] then told[id] = nil end
    end
    table.sort(out, function(x, y) return x.at < y.at end)
    return out
end

function Crafting:TellWaiting(sessionStart)
    local L = ns.Ledger
    local me = ns:PlayerKey()
    if not (L and L.Crafts and ns.char and me) then return end
    ns.char.craftTold = type(ns.char.craftTold) == "table" and ns.char.craftTold or {}
    local nowTime = GetServerTime and GetServerTime() or time()
    local list = self:Waiting(L:Crafts(), me, ns.char.craftTold, sessionStart, nowTime)
    -- The notice is on unless the player turned it off in Settings; the requests are still marked told.
    if #list == 0 or ns.char.craftNotice == false then return end
    local parts = {}
    for i = 1, math.min(#list, Crafting.TOLD_MAX) do
        local c = list[i]
        local who = ns.Roster and ns.Roster:Get(c.by)
        local text = Crafting._requestLink(c.item, c.name) .. " for " .. ((who and who.name) or c.by)
        if c.to == me then text = text .. " (asked by name)" end
        parts[#parts + 1] = text
    end
    if #list > Crafting.TOLD_MAX then parts[#parts + 1] = (#list - Crafting.TOLD_MAX) .. " more" end
    local head = #list == 1 and "A craft request came in while offline: "
        or (#list .. " craft requests came in while offline: ")
    ns:Print(head .. table.concat(parts, ", ") .. ". The Crafting page has them.")
end

-- The retail window fills after it opens and fills again as it changes, so every change waits a moment and
-- the scans that pile up in that moment run once.
Crafting.SCAN_DELAY = 1
-- While the window stays open and keeps changing, as it does with every craft, it is read again this often.
Crafting.SCAN_GAP = 8
Crafting.EVENTS = { "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED" }

local function readTradeSkill()
    local prof, ids, why, mats = readRetail()
    if prof then return prof, ids, nil, mats end
    local classicProf, classicIds = readClassic()
    if classicProf then return classicProf, classicIds end
    return nil, nil, why
end

function Crafting:OnInit()
    ns.RegisterCallback(Crafting, "RECIPES_CHANGED", function() Crafting.indexed = nil end)
    ns.Comm:Register("MATS", onMats)
    ns.Comm:Register("MATS_REQ", onAsk)
    local pending, scanned = {}, {}
    local function later(event, reader)
        if pending[reader] then return end
        pending[reader] = true
        local since = scanned[reader] and GetTime() - scanned[reader] or Crafting.SCAN_GAP
        C_Timer.After(math.max(Crafting.SCAN_DELAY, Crafting.SCAN_GAP - since), function()
            pending[reader] = nil
            scanned[reader] = GetTime()
            Crafting:Scan(reader, event)
        end)
    end
    for _, event in ipairs(Crafting.EVENTS) do
        ns:On(event, function() later(event, readTradeSkill) end)
    end
    ns:On("CRAFT_SHOW", function() later("CRAFT_SHOW", readCraft) end)
end

-- A crafter's recipes are read only from their own profession window, so a character with a crafting profession and
-- no recipes kept is reminded once, per profession, to open it.
Crafting.CRAFTS = { Alchemy = true, Blacksmithing = true, Enchanting = true, Engineering = true, Leatherworking = true,
    Tailoring = true, Cooking = true, ["First Aid"] = true, Jewelcrafting = true, Inscription = true }
Crafting.HINT_DELAY = 45

function Crafting:Unshared(professions, recipes, hinted)
    local out = {}
    for _, p in ipairs(professions or {}) do
        local kept = recipes and recipes[p.name]
        if Crafting.CRAFTS[p.name] and (p.skill or 0) > 0 and not kept and not hinted[p.name] then
            out[#out + 1] = p.name
        end
    end
    table.sort(out)
    return out
end

function Crafting:HintUnshared()
    local me = ns:PlayerKey()
    local own = me and ns.Roster and ns.Roster:Get(me)
    if not (own and ns.char) or ns.char.recipeHintOn == false then return end
    ns.char.recipeHint = type(ns.char.recipeHint) == "table" and ns.char.recipeHint or {}
    local list = self:Unshared(own.professions, ns.char.recipes, ns.char.recipeHint)
    if #list == 0 then return end
    for _, name in ipairs(list) do ns.char.recipeHint[name] = true end
    ns:Print(table.concat(list, ", ") .. " recipes are not shared with the guild yet. Opening each profession window "
        .. "once shares them.")
end

-- The ledger fills in over the first minute after login and changes in bursts, so the check waits for a quiet moment.
Crafting.TELL_DELAY = 20

function Crafting:OnLogin()
    local sessionStart = GetServerTime and GetServerTime() or time()
    local waiting = false
    local function later()
        if waiting then return end
        waiting = true
        C_Timer.After(Crafting.TELL_DELAY, function()
            waiting = false
            Crafting:TellWaiting(sessionStart)
        end)
    end
    ns.RegisterCallback(Crafting, "LEDGER_UPDATED", later)
    later()
    C_Timer.After(Crafting.HINT_DELAY, function() Crafting:HintUnshared() end)
end
