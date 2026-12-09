-- Every page in the design's table is registered here, in the order its tab appears. The Roster, Teams and Calendar
-- pages register themselves from their own files, and each page that is still a placeholder shows a short label until
-- its file arrives.

local ADDON, ns = ...
local UI = ns.UI

local function placeholder(page)
    local text = page:CreateFontString(nil, "ARTWORK", "GameFontDisableLarge")
    text:SetPoint("CENTER")
    text:SetText("Coming soon")
end

-- Settings will hold its categories down the left. Until they exist, it shows what About will open with: the
-- icon, the full name and the version.
local function settings(page)
    local icon = page:CreateTexture(nil, "ARTWORK")
    icon:SetSize(64, 64)
    icon:SetPoint("CENTER", 0, 70)
    icon:SetTexture("Interface\\AddOns\\GHOST\\Media\\GHOST")

    local name = page:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge")
    name:SetPoint("TOP", icon, "BOTTOM", 0, -12)
    name:SetText("GHOST")

    local full = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    full:SetPoint("TOP", name, "BOTTOM", 0, -6)
    full:SetText("Guild Hub: Organize, Schedule, Track")

    local version = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    version:SetPoint("TOP", full, "BOTTOM", 0, -6)
    version:SetText("Version " .. tostring(ns.version) .. " · WoW: Forever")

    -- Until the Settings categories and the Permissions table exist, the Guild Master picks the officer ranks here:
    -- every rank from the Guild Master down to the one picked counts as an officer. The choice goes into the
    -- ledger, so every member's copy agrees on it.
    local officers = page:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    officers:SetPoint("TOP", version, "BOTTOM", 0, -24)
    local pick = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
    pick:SetSize(200, 22)
    pick:SetPoint("TOP", officers, "BOTTOM", 0, -6)

    local function rankNames()
        local names = {}
        for _, m in ipairs(ns.Roster and ns.Roster:GetMembers() or {}) do
            if m.rankIndex and m.rank then names[m.rankIndex] = m.rank end
        end
        return names
    end

    local function fill()
        local Ledger = ns.Ledger
        if not Ledger then return end
        local limit = Ledger:State().officerRank or Ledger.DEFAULT_OFFICER_RANK
        local names, list = rankNames(), {}
        for i = 0, limit do list[#list + 1] = names[i] or ("Rank " .. (i + 1)) end
        officers:SetText("Officer ranks · " .. table.concat(list, " · "))
        local me = ns:PlayerKey()
        local m = me and ns.Roster and ns.Roster:Get(me)
        pick:SetShown(m ~= nil and m.rankIndex == 0)
        pick:SetText("Change officer ranks")
    end

    pick:SetScript("OnClick", function(self)
        local names, items = rankNames(), { { "Officers down to", nil, title = true } }
        local limit = ns.Ledger:State().officerRank or ns.Ledger.DEFAULT_OFFICER_RANK
        for i = 0, 9 do
            if names[i] then
                items[#items + 1] = { names[i], function()
                    if not ns.Ledger:Add("guild.set", { officerRank = i }) then ns:Print("Guild Master only") end
                end, checked = limit == i }
            end
        end
        UI:Menu(self, items)
    end)

    page:HookScript("OnShow", fill)
    ns.RegisterCallback(page, "LEDGER_UPDATED", fill)
    fill()
end

local PAGES = {
    { key = "overview",   label = "Overview",   order = 10, outsideGuild = true },
    { key = "loot",       label = "Loot",       order = 50 },
    { key = "crafting",   label = "Crafting",   order = 60 },
    { key = "bank",       label = "Bank",       order = 70 },
    { key = "scratchpad", label = "Scratchpad", order = 80 },
    { key = "layers",     label = "Layers",     order = 90 },
    { key = "games",      label = "Games",      order = 100, outsideGuild = true },
    { key = "officers",   label = "Officers",   order = 110, officer = true },
    { key = "settings",   label = "Settings",   order = 1000, outsideGuild = true, right = true, build = settings },
}

for _, def in ipairs(PAGES) do
    def.build = def.build or placeholder
    UI:RegisterPage(def)
end
