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

-- Settings builds from its own file, which loads after this one.
local function settings(page, toolbar)
    UI.BuildSettings(page, toolbar)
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
