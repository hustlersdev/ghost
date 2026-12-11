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
    local ids, seen = {}, {}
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
            end
        end
    end
    return prof, ids
end

-- Scan reads the open profession window and keeps its recipes when they differ from the ones already kept, in
-- which case the player's report goes out again.
function Crafting:Scan(reader, event)
    local ok, prof, ids, why = pcall(reader)
    if not ok then prof, ids, why = nil, nil, tostring(prof) end
    Crafting._note(event, prof, ids, why)
    if not prof or not ids or #ids == 0 then return false end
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
function Crafting._note(event, prof, ids, why)
    if not ns.db then return end
    ns.db.craftCheck = {
        at = GetServerTime and GetServerTime() or time(),
        event = event,
        prof = prof,
        count = ids and #ids or 0,
        why = why or (not prof and "no profession") or (ids and #ids == 0 and "no recipes") or nil,
    }
end

------------------------------------------------------------------------------------------------------------
-- The guild's recipe list
------------------------------------------------------------------------------------------------------------

-- Index gives every recipe the guild's crafters reported, one entry per thing made, with its profession and the
-- keys of the members who know it. Members without GHOST are counted apart, since they report nothing.
function Crafting:Index()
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

-- The retail window fills after it opens and fills again as it changes, so every change waits a moment and
-- the scans that pile up in that moment run once.
Crafting.SCAN_DELAY = 1
Crafting.EVENTS = { "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED" }

local function readTradeSkill()
    local prof, ids, why = readRetail()
    if prof then return prof, ids end
    local classicProf, classicIds = readClassic()
    if classicProf then return classicProf, classicIds end
    return nil, nil, why
end

function Crafting:OnInit()
    local pending = {}
    local function later(event, reader)
        if pending[reader] then return end
        pending[reader] = true
        C_Timer.After(Crafting.SCAN_DELAY, function()
            pending[reader] = nil
            Crafting:Scan(reader, event)
        end)
    end
    for _, event in ipairs(Crafting.EVENTS) do
        ns:On(event, function() later(event, readTradeSkill) end)
    end
    ns:On("CRAFT_SHOW", function() later("CRAFT_SHOW", readCraft) end)
end
