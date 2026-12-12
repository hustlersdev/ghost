-- GuildText reads the guild's message of the day and information text into rows the Overview can lay out: a
-- labelled line ("Raid times: Sat 6:00p-9:00p"), a line that carries on the one above (the next raid night), a
-- link to copy, a heading, a bullet, or a gap. Officers write these texts by hand in whatever style they like, so
-- the reading is generic and forgiving: anything it does not recognise stays a plain line, word for word. Nothing
-- here ever changes the texts themselves; the game keeps those to its own guild window.

local _, ns = ...

local GuildText = {}
ns.GuildText = GuildText

-- Day names, full or short. A short one counts only when capitalised, so "sat down" stays plain.
local DAYS = {
    monday = "mon", tuesday = "tue", wednesday = "wed", thursday = "thu", friday = "fri", saturday = "sat",
    sunday = "sun", mon = "mon", tue = "tue", tues = "tue", wed = "wed", weds = "wed", thu = "thu", thur = "thu",
    thurs = "thu", fri = "fri", sat = "sat", sun = "sun",
}
local FULL_DAYS = { monday = true, tuesday = true, wednesday = true, thursday = true, friday = true,
    saturday = true, sunday = true }

-- Words that say which clock a time is on, kept with the time they follow.
local ZONES = { ST = true, EST = true, EDT = true, CST = true, CDT = true, MST = true, MDT = true, PST = true,
    PDT = true, ET = true, CT = true, MT = true, PT = true, GMT = true, UTC = true, CET = true, CEST = true,
    BST = true, AEST = true, AEDT = true }
local ZONE_WORDS = { server = true, realm = true, st = true }

local TIMES = {
    "%f[%d]%d%d?:%d%d%s?[aApP]%.?[mM]%.?",
    "%f[%d]%d%d?:%d%d%s?[aApP]%f[%A]",
    "%f[%d]%d%d?:%d%d%f[%D]",
    "%f[%d]%d%d?%s?[aApP]%.?[mM]%.?",
    "%f[%d]%d%d?[aApP]%f[%A]",
}

local LINKS = {
    "https?://[^%s%]%)>|\"']+",
    "www%.[^%s%]%)>|\"']+",
    "discord%.gg/[%w%-_]+",
    "discord%.com/invite/[%w%-_]+",
}

-- Known sites read by name; anything else reads by its host.
local SITES = {
    { "discord", "Discord" }, { "youtu", "YouTube" }, { "twitch%.tv", "Twitch" },
    { "warcraftlogs", "Warcraft Logs" }, { "wowhead", "Wowhead" }, { "raid%-helper", "Raid-Helper" },
    { "docs%.google", "Google Docs" }, { "forms%.gle", "Google Forms" },
}

local BULLET = "\226\128\162" -- the bullet character, as officers paste it from elsewhere
local MIDDOT = "\194\183"
local EN_DASH = "\226\128\147"

local function trim(s)
    s = s:gsub("^%s+", "")
    s = s:gsub("%s+$", "")
    return s
end

------------------------------------------------------------------------------------------------------------
-- Days and times
------------------------------------------------------------------------------------------------------------

local function isZone(word)
    return ZONES[word] or ZONE_WORDS[word:lower()]
end

-- Spans finds the days and times in a line, as start and end positions in order, with ranges ("6:00p-9:00p",
-- "Tue-Thu") and a clock that follows ("9pm server") joined into one.
function GuildText.Spans(s)
    local spans = {}
    for a, word, b in s:gmatch("()(%a+)()") do
        local low = word:lower()
        local day = DAYS[low] or (low:sub(-1) == "s" and FULL_DAYS[low:sub(1, -2)] and low)
        if day and (FULL_DAYS[low] or FULL_DAYS[low:sub(1, -2)] or word:find("^%u")) then
            local last = b - 1
            if s:sub(b, b) == "." then last = b end
            spans[#spans + 1] = { a, last, time = false }
        end
    end
    for _, pattern in ipairs(TIMES) do
        local init = 1
        while true do
            local a, b = s:find(pattern, init)
            if not a then break end
            spans[#spans + 1] = { a, b, time = true }
            init = b + 1
        end
    end
    table.sort(spans, function(x, y)
        if x[1] ~= y[1] then return x[1] < y[1] end
        return x[2] > y[2]
    end)
    local out = {}
    for _, sp in ipairs(spans) do
        local last = out[#out]
        if not last or sp[1] > last[2] then
            out[#out + 1] = { sp[1], sp[2], time = sp.time }
        end
    end
    -- A clock word after a time belongs to it.
    for _, sp in ipairs(out) do
        if sp.time then
            local gap, word = s:sub(sp[2] + 1):match("^(%s*)(%a+)")
            if word and isZone(word) then
                sp[2] = sp[2] + #gap + #word
                local more, after = s:sub(sp[2] + 1):match("^(%s+)(%a+)")
                if after and after:lower() == "time" then sp[2] = sp[2] + #more + #after end
                if s:sub(sp[2] + 1, sp[2] + 1) == "." then sp[2] = sp[2] + 1 end
            end
        end
    end
    -- Ranges join: "6:00p - 9:00p", "Tue to Thu".
    local joined = {}
    for _, sp in ipairs(out) do
        local last = joined[#joined]
        local between = last and s:sub(last[2] + 1, sp[1] - 1)
        if last and last.time == sp.time and (between:match("^%s*%-%s*$") or between:match("^%s+to%s+$")
            or between:match("^%s*" .. EN_DASH .. "%s*$")) then
            last[2] = sp[2]
        else
            joined[#joined + 1] = sp
        end
    end
    return joined
end

-- Mark wraps each day and time in open and close, and doubles any stray "|" so the game prints it as itself.
function GuildText.Mark(s, open, close)
    local out, at = {}, 1
    for _, sp in ipairs(GuildText.Spans(s)) do
        out[#out + 1] = s:sub(at, sp[1] - 1):gsub("|", "||")
        out[#out + 1] = open .. s:sub(sp[1], sp[2]):gsub("|", "||") .. close
        at = sp[2] + 1
    end
    out[#out + 1] = s:sub(at):gsub("|", "||")
    return table.concat(out)
end

function GuildText.HasSchedule(s)
    return #GuildText.Spans(s) > 0
end

------------------------------------------------------------------------------------------------------------
-- Links
------------------------------------------------------------------------------------------------------------

-- FindLink gives the first web link in a line and where it sits, without the punctuation that ends a sentence.
function GuildText.FindLink(s)
    local low = s:lower()
    local best
    for _, pattern in ipairs(LINKS) do
        local a, b = low:find(pattern)
        if a and (not best or a < best[1]) then best = { a, b } end
    end
    if not best then return nil end
    local a, b = best[1], best[2]
    while b > a and s:sub(b, b):find("[%.,;:!%?]") do b = b - 1 end
    return s:sub(a, b), a, b
end

-- Short is a link as people read it: no scheme, no "www.", no slash at the end.
function GuildText.Short(url)
    local s = url:gsub("^%a+://", "")
    s = s:gsub("^www%.", "")
    s = s:gsub("/$", "")
    return s
end

function GuildText.LinkName(url)
    local host = (GuildText.Short(url):lower():match("^[^/:%?#]+")) or ""
    for _, site in ipairs(SITES) do
        if host:find(site[1]) then return site[2] end
    end
    return host
end

------------------------------------------------------------------------------------------------------------
-- Rows
------------------------------------------------------------------------------------------------------------

-- A label is a few words before a colon and a space: "Raid times: ...". Times ("6:00") and links ("https://")
-- have no space after their colon, so they never read as one.
local function splitLabel(s)
    local label, rest = s:match("^([^:]-):%s+(.*)$")
    if not label then
        label = s:match("^([^:]-):$")
        if label then rest = "" end
    end
    if not label then return nil, s end
    label = trim(label)
    local words = select(2, label:gsub("%S+", ""))
    if label == "" or #label > 24 or words > 3 or not label:find("^%a") or label:find("[,%.!%?]") then
        return nil, s
    end
    return label, rest
end

local function linkRow(row, text)
    local url, a, b = GuildText.FindLink(text)
    if not url then return end
    row.link = url
    -- The link alone, maybe in brackets, reads as the site's name and the short link.
    local rest = trim(text:sub(1, a - 1):gsub("[%[%(<{]+%s*$", "") .. " " .. text:sub(b + 1):gsub("^%s*[%]%)>}]+", ""))
    if rest == "" or rest:match("^[%p%s]*$") then
        row.label = row.label or GuildText.LinkName(url)
        row.text = GuildText.Short(url)
    end
end

local function segmentRow(seg, bullet)
    local row = { bullet = bullet or nil }
    local label, rest = splitLabel(seg)
    if label and rest == "" then
        return { heading = label }
    end
    row.label = label
    row.text = trim(rest)
    linkRow(row, row.text)
    return row
end

-- Decoration around a heading, "== Rules ==" or "-- Raids --"; brackets are left alone, since links sit in them.
local DECOR = "[=%-%*~#_<>%s]"

local function headingOf(line)
    local core = line:match("^" .. DECOR .. "+(.-)" .. DECOR .. "+$")
    local decorated = line:match("^[=%*~#_<>]") or line:match("^%-%-")
    if core and decorated then
        core = trim(core)
        if core ~= "" and #core <= 40 and not GuildText.FindLink(core) then return core end
    end
    -- A short line in capitals, with no time, link or separator in it, heads what follows.
    if #line <= 32 and line:find("%u%u") and not line:find("%l") and not line:find("%d")
        and not line:find("|", 1, true) and not GuildText.FindLink(line) then
        return line
    end
end

-- Parse reads a message of the day or information text into rows. Each row is one of:
--   { gap = true }                       a blank line or a divider
--   { heading = "Rules" }
--   { label = "Raid times", text = "Sat 6:00p-9:00p" }
--   { text = "Sun 6:30p-9:30p", cont = true }   carries on the labelled row above it
--   { label = "Discord", text = "discord.gg/abc", link = "https://discord.gg/abc" }
--   { text = "Be on time", bullet = true }
-- Any row may carry a link; text is the officer's own words, never changed but for trimming.
function GuildText.Parse(text)
    local rows = {}
    if type(text) ~= "string" then return rows end
    local function gap()
        if #rows > 0 and not rows[#rows].gap then rows[#rows + 1] = { gap = true } end
    end
    text = text:gsub("\r\n?", "\n")
    for line in (text .. "\n"):gmatch("([^\n]*)\n") do
        line = trim(line)
        if line == "" then
            gap()
        elseif #line >= 3 and line:match("^[%p%s]+$") and not line:find("[%a%d]") then
            gap()
        else
            local heading = headingOf(line)
            if heading then
                rows[#rows + 1] = { heading = heading }
            else
                local bullet = false
                local rest = line:match("^[%-%*>]%s+(.+)$") or line:match("^" .. BULLET .. "%s*(.+)$")
                if rest then
                    bullet = true
                    line = rest
                end
                line = line:gsub(BULLET, "|"):gsub(MIDDOT, "|")
                local first = true
                for seg in line:gmatch("[^|]+") do
                    seg = trim(seg)
                    if seg ~= "" then
                        rows[#rows + 1] = segmentRow(seg, first and bullet)
                        first = false
                    end
                end
            end
        end
    end
    if rows[#rows] and rows[#rows].gap then rows[#rows] = nil end
    -- A plain line with a day or time in it, right after a labelled schedule, carries that schedule on.
    for i = 2, #rows do
        local row, prev = rows[i], rows[i - 1]
        if row.text and not row.label and not row.link and not row.bullet and prev.text and not prev.link
            and (prev.label or prev.cont) and GuildText.HasSchedule(prev.text)
            and GuildText.HasSchedule(row.text) then
            row.cont = true
        end
    end
    return rows
end
