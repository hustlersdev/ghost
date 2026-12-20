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

local className = UI.ClassName

local function pugName(p)
    local name = p.key:gsub("%-.*$", "")
    local c = p.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[p.class]
    if not c then return name end
    return string.format("|cff%02x%02x%02x%s|r", c.r * 255, c.g * 255, c.b * 255, name)
end

local function runTitle(run)
    return (run.name or "Raid") .. " on " .. dayText(run.at)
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
    return (parts[1] or "") .. (#parts > 1 and (UI.Hex("dim") .. "  +" .. (#parts - 1) .. "|r") or "")
end

local function historyTip(p)
    local lines = { pugName(p) .. (p.class and (" " .. UI.ClassText(p.class)) or "") }
    if p.spec then
        lines[#lines + 1] = "Spec: " .. UI.SpecText(p.class, p.spec) .. (p.specAuto and " (detected)" or "")
    end
    if p.prof then
        for part in p.prof:gmatch("[^,]+") do
            local name, skill = part:match("^(.-)%s*(%d*)$")
            lines[#lines + 1] = UI.ProfessionText(name, skill ~= "" and skill or nil)
        end
    end
    for _, sign in ipairs(p.signs or {}) do
        local role = sign.role and UI.ROLE_TEXT[sign.role] or (UI.Hex("muted") .. "Role not set|r")
        lines[#lines + 1] = UI.Hex("gold") .. "Signed up|r " .. runTitle(sign) .. " as " .. role
    end
    for _, miss in ipairs(p.missed or {}) do
        lines[#lines + 1] = UI.Bad() .. "No-show|r " .. runTitle(miss)
    end
    for i, run in ipairs(p.runs) do
        if i > MAX_RUNS_SHOWN then
            lines[#lines + 1] = UI.Hex("muted") .. (#p.runs - MAX_RUNS_SHOWN) .. " older raids|r"
            break
        end
        local role = run.role and UI.ROLE_TEXT[run.role] or (UI.Hex("muted") .. "Role not set|r")
        lines[#lines + 1] = runTitle(run) .. " as " .. role
    end
    if p.note then
        lines[#lines + 1] = " "
        lines[#lines + 1] = UI.Hex("gold") .. "Officer note|r " .. p.note
        if p.noteBy then
            lines[#lines + 1] = UI.Hex("muted") .. "By " .. UI.MemberName(p.noteBy) .. " on " ..
                dayText(p.noteAt or 0) .. "|r"
        end
    end
    return table.concat(lines, "\n")
end

local function pugSpecText(p)
    if not p.spec then return "" end
    return UI.SpecText(p.class, p.spec, 12)
end

local function mayEdit(p)
    local L = Ledger()
    for _, run in ipairs(p.runs) do
        if L:MayRun(run.ev) then return true end
    end
    return false
end

local function roleMenu(owner, p)
    local items = {}
    local L = Ledger()
    if p.class and UI.CLASS_SPECS[p.class] and L:MayRun(p.runs[1] and p.runs[1].ev) then
        local spec = Ledger():State().pugs[p.key]
        items[#items + 1] = { "Main spec", sub = UI.SpecMenu(p.class, spec and spec.spec, spec and spec.auto,
            function(v) UI.Write("pug", { op = "spec", m = p.key, ev = p.runs[1] and p.runs[1].ev, spec = v }) end) }
    end
    items[#items + 1] = { "Role filled", nil, title = true }
    for i, run in ipairs(p.runs) do
        if i > MAX_RUNS_SHOWN then break end
        if L:MayRun(run.ev) then
            local sub = {}
            for _, role in ipairs(ROLE_ORDER) do
                sub[#sub + 1] = { UI.ROLE_TEXT[role], function()
                    UI.Write("pug", { op = "role", m = p.key, ev = run.ev, role = role })
                end, checked = run.role == role }
            end
            items[#items + 1] = { runTitle(run), sub = sub }
        end
    end
    UI:Menu(owner, items)
end

function UI:PugNoteDialog(p)
    local dlg = UI:Dialog("Officer note for " .. p.key:gsub("%-.*$", ""), 440, 150)
    local form = UI:Panel(dlg.body, "Pug", 412)
    form:SetPoint("TOPLEFT")
    form:SetFieldWidth(300)
    form:AddRow("Character", UI:Text(form, "GameFontHighlight", p.key))
    local note = UI:EditBox(nil, "Officers only", 300)
    note:SetMaxLetters(200)
    note:SetText(p.note or "")
    UI.Hint(note, "Kept with the pug record")
    form:AddRow("Note", note)
    note.label:ClearAllPoints()
    note.label:SetPoint("RIGHT", form.head, "RIGHT", -8, 0)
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
    UI:FitDialog(dlg, form)
end

function UI.BuildPugs(parent, newTable, openMember)
    local f = CreateFrame("Frame", nil, parent)
    f:SetAllPoints()
    local bar = UI:SectionBar(f, "Pugs and former members")
    bar:SetPoint("TOPLEFT")
    bar:SetPoint("TOPRIGHT")
    bar.right:SetText("Added from GHOST raids and calendar signups")
    f.table = newTable(f, {
        { key = "name", label = "Name", width = 150 }, { key = "class", label = "Class", width = 44 },
        { key = "spec", label = "MS", width = 100 },
        { key = "runs", label = "Raids", width = 50 }, { key = "roles", label = "Roles", width = 150 },
        { key = "last", label = "Last raid", width = 170 }, { key = "note", label = "Officer note" },
    }, {
        name = function(p) return p.key:lower() end,
        class = function(p) return className(p.class):lower() end,
        spec = function(p) return p.spec and p.spec:lower() or nil end,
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
        local soon = p.signs and p.signs[1]
        if Ledger():IsOfficerKey(ns:PlayerKey()) and (#p.runs > 0 or soon or (p.missed and #p.missed > 0)) then
            buttons[#buttons + 1] = { "Note", function() UI:PugNoteDialog(p) end }
        end
        if mayEdit(p) then buttons[#buttons + 1] = { "Role", function(btn) roleMenu(btn, p) end } end
        local last = p.runs[1]
        local open = soon or last
        local click = open and function() UI:OpenEventId(open.ev) end or nil
        local tip = historyTip(p) .. (open and ("\n" .. UI.Hex("muted") .. (soon and "Click to open the signup"
            or "Click to open the last raid") .. "|r") or "")
        if p.left then
            click = openMember and function() openMember(p.key) end or click
            tip = historyTip(p) .. "\n" .. UI.Hex("dim") .. "Left the guild|r\n" .. UI.Hex("muted")
                .. "Click for their profile|r"
        end
        return {
            buttons = buttons,
            name = p.key,
            click = click,
            nameTip = tip,
            cells = {
                name = pugName(p), class = UI.ClassIcon(p.class, 16), spec = pugSpecText(p), runs = tostring(#p.runs),
                roles = UI.PugRolesText(p),
                last = (soon and (UI.Hex("gold") .. "Signed up|r " .. runTitle(soon))) or (last and runTitle(last))
                    or (p.left and (UI.Hex("dim") .. "Left the guild|r")) or "",
                note = p.note or "",
            },
        }
    end
    function f:Refresh(query)
        local items, all, byKey = {}, Ledger():Pugs(), {}
        for _, p in ipairs(all) do byKey[p.key] = p end
        local roster = ns.Roster and ns.Roster.GetMembers and ns.Roster:GetMembers(true) or {}
        for _, m in ipairs(roster) do
            if m.left then
                local p = byKey[m.key]
                if not p then
                    p = { key = m.key, class = m.class, runs = {}, last = 0 }
                    all[#all + 1] = p
                end
                p.left = true
                p.class = p.class or m.class
            end
        end
        for _, p in ipairs(all) do
            local hay = (p.key .. " " .. className(p.class) .. " " .. (p.note or "")):lower()
            if not query or query == "" or hay:find(query, 1, true) then items[#items + 1] = p end
        end
        self.table:Fill(items, line, "No pugs yet")
    end
    return f
end
