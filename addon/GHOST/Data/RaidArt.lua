local ADDON, ns = ...

local ART = {
    ["Barrow Deeps"] = { file = 7963774, left = 0, right = 1, top = 0.16, bottom = 0.84, aspect = 2.61,
        focus = 0.45, match = "barrow deeps" },
    ["Hyjal Summit"] = { file = 7963778, left = 0, right = 1, top = 0.16, bottom = 0.84, aspect = 2.61,
        focus = 0.4, match = "hyjal summit" },
    ["Onyxia's Lair"] = { file = 131863, left = 0, right = 1, top = 0.24, bottom = 1, aspect = 1.754,
        focus = 0, match = "onyxia" },
}
ns.RAID_ART = ART

ns.BOSS_MODELS = {
    ["Barrow Deeps"] = {
        ["Amethrax"] = 144670, ["Chillhowl"] = 141938, ["Elder Tangleclaw"] = 145087,
        ["Khalith the Dreadspinner"] = 144154, ["Well of Sorrow"] = 144287, ["Ravus and Darlissa"] = 105317,
        ["Del'lynar Songwood"] = 142070, ["Sonya Darkhallow"] = 142071,
    },
    ["Hyjal Summit"] = {
        ["Bandalar"] = 136071, ["Ancient of Decay"] = 137771, ["Time-Lost Battalion"] = 136165,
        ["Sylvestris Dusksong"] = 140306, ["Old Gloomlurker"] = 140148, ["Gharalis the Abyssal"] = 138177,
        ["Kathris the Haunted"] = 136184, ["Anara Chillwind"] = 136065, ["Elder Minderel"] = 138023,
        ["Tracker Stillwind"] = 136167, ["Council of Thorns"] = 136168, ["Nythus the Dreambound"] = 137726,
        ["The Wild King"] = 139660,
    },
    ["Onyxia's Lair"] = { ["Onyxia"] = 8570 },
}

function ns.RaidArt(name)
    if type(name) ~= "string" then return nil end
    if ART[name] then return ART[name] end
    local text = name:lower()
    for _, art in pairs(ART) do
        if text:find(art.match, 1, true) then return art end
    end
    return nil
end

function ns.BossModel(raid, boss)
    local models = ns.BOSS_MODELS[raid]
    return models and models[boss] or nil
end

function ns.RaidArtCrop(art, width, height)
    local left, right, top, bottom = art.left, art.right, art.top, art.bottom
    if not width or not height or width <= 0 or height <= 0 then return left, right, top, bottom end
    local want = width / height
    if want >= art.aspect then
        local full = bottom - top
        local keep = full * art.aspect / want
        top = top + (full - keep) * art.focus
        bottom = top + keep
    else
        local full = right - left
        local keep = full * want / art.aspect
        left = left + (full - keep) / 2
        right = left + keep
    end
    return left, right, top, bottom
end
