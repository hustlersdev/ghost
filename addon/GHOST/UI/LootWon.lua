local ADDON, ns = ...
local UI = ns.UI

local RETRY = 1
local waiting = false

local function ask()
    waiting = false
    local LootWon = ns.LootWon
    for _, o in ipairs(LootWon:Waiting()) do
        if not o.asked then
            if UI:DialogOpen() then
                waiting = true
                C_Timer.After(RETRY, ask)
                return
            end
            o.asked = true
            local a = o.award
            local with = a.roll and ("\nWon the roll with " .. ns.Roll._rollText(a)) or "\nWon the roll"
            UI:Confirm("Award loot", "Give " .. o.link .. " to " .. UI.ColoredName(o.to) .. "?" .. with, "Award",
                function() LootWon:Accept(o) end, "Not now")
        end
    end
end

local function askTie(t)
    if UI:DialogOpen() then
        C_Timer.After(RETRY, function() askTie(t) end)
        return
    end
    local names = {}
    for i, key in ipairs(t.tied) do names[i] = UI.ColoredName(key) end
    UI:Confirm("Tied roll", t.link .. "\nTied at " .. t.roll .. "\n" .. table.concat(names, "\n"), "Tiebreaker",
        function()
            if ns.Roll:Busy() then
                ns:Print("Finish the open roll first")
                askTie(t)
                return
            end
            ns.Roll:TieRoll(t.link, t.tied, t.first, ns.Loot:LastBoss())
        end, "Not now", true)
end

local owner = {}
ns.RegisterCallback(owner, "LOOT_TIED", function(_, t) C_Timer.After(0, function() askTie(t) end) end)
ns.RegisterCallback(owner, "LOOT_WON", function()
    if waiting then return end
    waiting = true
    C_Timer.After(0, ask)
end)
