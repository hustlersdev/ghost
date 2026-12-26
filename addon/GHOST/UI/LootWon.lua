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

local owner = {}
ns.RegisterCallback(owner, "LOOT_WON", function()
    if waiting then return end
    waiting = true
    C_Timer.After(0, ask)
end)
