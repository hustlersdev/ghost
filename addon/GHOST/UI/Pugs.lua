local ADDON, ns = ...
local UI = ns.UI

local function Ledger() return ns.Ledger end

local ROLE_ORDER = { "tank", "healer", "melee", "ranged" }
local MAX_RUNS_SHOWN = 8

local function dayText(at)
    local L = Ledger()
    local t = L.GuildTime and L:GuildTime(at) or at
    local _, m, d = L._civil(math.floor(t / L.DAY))
    return UI.MONTHS[m]:sub(1, 3) .. " " .. d
end

local function className(class)
    if not class then return "" end
    return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[class]) or
        (class:sub(1, 1) .. class:sub(2):lower())
end

local function pugName(p)
    local name = p.key:gsub("%-.*$", "")
    local c = p.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[p.class]
    if not c then return name end
    return string.format("|cff%02x%02x%02x%s|r", c.r * 255, c.g * 255, c.b * 255, name)
end

local function runTitle(run)
    return (run.name or "Raid") .. ", " .. dayText(run.at)
end

function UI.PugRolesText(p)
    local counts, unset = {}, 0
    for _, run in ipairs(p.runs) do
        if run.role then counts[run.role] = (counts[run.role] or 0) + 1 else unset = unset + 1 end
    end
    local parts = {}
    for _, role in ipairs(ROLE_ORDER) do
        local n = counts[role]
        if n then parts[#parts + 1] = UI.ROLE_TEXT[role] .. (n > 1 and (" (" .. n .. ")") or "") end
    end
    if #parts == 0 and unset > 0 then return UI.Hex("muted") .. "Not set|r" end
    return table.concat(parts, ", ")
end

local function historyTip(p)
    local lines = { pugName(p) .. (p.class and (" " .. className(p.class)) or "") }
    for i, run in ipairs(p.runs) do
        if i > MAX_RUNS_SHOWN then
            lines[#lines + 1] = UI.Hex("muted") .. (#p.runs - MAX_RUNS_SHOWN) .. " older raids|r"
            break
        end
        local role = run.role and UI.ROLE_TEXT[run.role] or (UI.Hex("muted") .. "Role not set|r")
        lines[#lines + 1] = runTitle(run) .. ", " .. role
    end
    if p.note then
        lines[#lines + 1] = " "
        lines[#lines + 1] = UI.Hex("gold") .. "Officer note|r " .. p.note
        if p.noteBy then
            lines[#lines + 1] = UI.Hex("muted") .. UI.MemberName(p.noteBy) .. ", " .. dayText(p.noteAt or 0) .. "|r"
        end
    end
    return table.concat(lines, "\n")
end

local function roleMenu(owner, p)
    local items = { { "Role filled", nil, title = true } }
    for i, run in ipairs(p.runs) do
        if i > MAX_RUNS_SHOWN then break end
        local sub = {}
        for _, role in ipairs(ROLE_ORDER) do
            sub[#sub + 1] = { UI.ROLE_TEXT[role], function()
                UI.Write("pug", { op = "role", m = p.key, ev = run.ev, role = role })
            end, checked = run.role == role }
        end
        items[#items + 1] = { runTitle(run), sub = sub }
    end
    UI:Menu(owner, items)
end

function UI:PugNoteDialog(p)
    local dlg = UI:Dialog("Officer note, " .. p.key:gsub("%-.*$", ""), 440, 150)
    local note = UI:EditBox(dlg.body, "Officers only", 400)
    note:SetMaxLetters(200)
    note:SetPoint("TOPLEFT", 4, -18)
    note:SetText(p.note or "")
    note:SetFocus()
    local function save()
        local text = strtrim(note:GetText() or "")
        if text == (p.note or "") then return UI:CloseDialog() end
        if not Ledger():Add("pug", { op = "note", m = p.key, note = text ~= "" and text or nil }) then
            return UI:DialogError(dlg, "Not saved")
        end
        UI:CloseDialog()
    end
    note:SetScript("OnEnterPressed", save)
    UI:DialogButton(dlg, "Save", save)
    UI:DialogButton(dlg, "Cancel", function() UI:CloseDialog() end)
end

function UI.BuildPugs(parent, newTable)
    local f = CreateFrame("Frame", nil, parent)
    f:SetAllPoints()
    local bar = UI:SectionBar(f, "Pugs in guild raids")
    bar:SetPoint("TOPLEFT")
    bar:SetPoint("TOPRIGHT")
    bar.right:SetText("Added when a raid is started in GHOST")
    f.table = newTable(f, {
        { key = "name", label = "Name", width = 150 }, { key = "class", label = "Class", width = 80 },
        { key = "runs", label = "Raids", width = 50 }, { key = "roles", label = "Roles", width = 150 },
        { key = "last", label = "Last raid", width = 170 }, { key = "note", label = "Officer note" },
    }, {
        name = function(p) return p.key:lower() end,
        class = function(p) return className(p.class):lower() end,
        runs = function(p) return -#p.runs end,
        last = function(p) return -p.last end,
        note = function(p) return p.note and p.note:lower() or nil end,
    }, function(a, b)
        if a.last ~= b.last then return a.last > b.last end
        return a.key < b.key
    end, 130)
    f.table:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -2)
    f.table:SetPoint("BOTTOMRIGHT")

    local function line(p)
        local buttons = {}
        if Ledger():IsOfficerKey(ns:PlayerKey()) then
            buttons[#buttons + 1] = { "Note", function() UI:PugNoteDialog(p) end }
        end
        buttons[#buttons + 1] = { "Role", function(btn) roleMenu(btn, p) end }
        local last = p.runs[1]
        return {
            buttons = buttons,
            tip = historyTip(p),
            cells = {
                name = pugName(p), class = className(p.class), runs = tostring(#p.runs),
                roles = UI.PugRolesText(p), last = last and runTitle(last) or "",
                note = p.note or "",
            },
        }
    end
    function f:Refresh(query)
        local items = {}
        for _, p in ipairs(Ledger():Pugs()) do
            local hay = (p.key .. " " .. className(p.class) .. " " .. (p.note or "")):lower()
            if not query or query == "" or hay:find(query, 1, true) then items[#items + 1] = p end
        end
        self.table:Fill(items, line, "No pugs yet")
    end
    return f
end
