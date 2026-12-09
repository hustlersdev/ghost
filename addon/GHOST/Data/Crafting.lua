-- Crafting reads the recipes a player knows when the player opens a profession window, keeps them with the
-- character, and hands them to the member report so the guild learns who can make what. It also builds the
-- guild's recipe list from every member's report, for the Crafting page.
--
-- The game has had two ways to read a profession window. The classic one lists the window's lines with
-- GetTradeSkillInfo, and enchanting in the original game opens a craft window read with GetCraftInfo instead.
-- The retail one lists recipe ids through C_TradeSkillUI. Which of them Forever answers still needs checking in
-- game, so each is tried in turn.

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

local function readRetail()
    local T = C_TradeSkillUI
    if not (T and T.GetAllRecipeIDs and T.GetRecipeInfo and T.GetBaseProfessionInfo) then return nil end
    local okInfo, info = pcall(T.GetBaseProfessionInfo)
    local prof = okInfo and type(info) == "table" and info.professionName
    if type(prof) ~= "string" or prof == "" or isSecret(prof) then return nil end
    local ids = {}
    for _, recipeID in ipairs(T.GetAllRecipeIDs() or {}) do
        local recipe = T.GetRecipeInfo(recipeID)
        if recipe and recipe.learned then
            local link = T.GetRecipeItemLink and T.GetRecipeItemLink(recipeID)
            local id = Crafting._idOf(link) or -recipeID
            ids[#ids + 1] = id
        end
    end
    return prof, ids
end

-- Scan reads the open profession window and keeps its recipes when they differ from the ones already kept, in
-- which case the player's report goes out again.
function Crafting:Scan(reader)
    local ok, prof, ids = pcall(reader)
    if not ok or not prof or not ids or #ids == 0 then return false end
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

function Crafting:OnInit()
    -- The window fills a moment after it opens, so the scan waits for the list.
    local function later(reader)
        C_Timer.After(1, function() Crafting:Scan(reader) end)
    end
    ns:On("TRADE_SKILL_SHOW", function()
        later(function()
            local prof, ids = readRetail()
            if prof then return prof, ids end
            return readClassic()
        end)
    end)
    ns:On("CRAFT_SHOW", function() later(readCraft) end)
end
