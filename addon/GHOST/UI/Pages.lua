-- Every page in the design's table is registered here, in the order its tab appears. The Roster registers itself
-- from its own file, and each page that is still a placeholder shows a short label until its file arrives.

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

    local soon = page:CreateFontString(nil, "ARTWORK", "GameFontDisable")
    soon:SetPoint("TOP", version, "BOTTOM", 0, -18)
    soon:SetText("Settings · coming soon")
end

local PAGES = {
    { key = "overview",   label = "Overview",   order = 10, outsideGuild = true },
    { key = "teams",      label = "Teams",      order = 30 },
    { key = "calendar",   label = "Calendar",   order = 40 },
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
