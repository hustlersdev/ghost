local ADDON, ns = ...
local UI = ns.UI

local function placeholder(page)
    local text = page:CreateFontString(nil, "ARTWORK", UI.Font("GameFontDisableLarge"))
    text:SetPoint("CENTER")
    text:SetText("Coming soon")
end

local function settings(page, toolbar)
    UI.BuildSettings(page, toolbar)
end

local PAGES = {
    { key = "settings",   label = "Settings",   order = 1000, outsideGuild = true, right = true, build = settings },
}

for _, def in ipairs(PAGES) do
    def.build = def.build or placeholder
    UI:RegisterPage(def)
end
