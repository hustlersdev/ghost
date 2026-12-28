local helpers = require("helpers")

describe("Officers page", function()
    local function shown(c, pattern)
        for _, f in ipairs(c.frames) do
            local text = f.frameType == "FontString" and tostring(f:GetText() or "") or ""
            if text:find(pattern) and f:IsVisible() then return f end
        end
    end

    local function gm()
        local world = helpers.world()
        local c = helpers.client({ name = "Gm", rankIndex = 0, officer = true, skipUI = false,
            allowMissing = true }, world)
        world:Advance(30)
        return c, world
    end

    it("hides Discord sync and the companion's setup until a companion has read the save", function()
        local c, world = gm()
        c.ns.UI:ShowOfficersTab("dash")
        world:Advance(1)
        assert.is_truthy(shown(c, "^Waiting$"))
        assert.is_truthy(shown(c, "^Guild log$"))
        assert.is_nil(shown(c, "^Discord sync$"))
        assert.is_nil(shown(c, "^Companion setup$"))
        assert.is_nil(shown(c, "Changes for Discord"))
        assert.are.same({}, c.errors)
    end)

    it("reads raid nights from the teams' schedules, nights at the same hours together", function()
        local c = gm()
        local L, UI = c.ns.Ledger, c.ns.UI
        assert.is_nil(UI.RaidNightsText())
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }))
        assert.is_true(L:Add("team.set", { id = "t1", nights = { { wd = 3, start = 1200, len = 180 },
            { wd = 5, start = 1200, len = 180 } } }))
        assert.are.equal("Tue/Thu 8:00 PM-11:00 PM", UI.RaidNightsText())
        assert.is_true(L:Add("recruit.set", { on = true, open = true }))
        local lines = UI.RecruitingLines()
        assert.are.equal("Tue/Thu 8:00 PM-11:00 PM", lines[#lines][2])
    end)

    it("reads an old damage need as melee or ranged, keeping its class", function()
        local c = gm()
        local needs = c.ns.UI.ParseNeeds("1:damage:WARLOCK:any;2:damage:WARRIOR:any;1:damage:DRUID:Balance")
        assert.are.equal("ranged", needs[1].role)
        assert.are.equal("WARLOCK", needs[1].class)
        assert.are.equal("melee", needs[2].role)
        assert.are.equal("ranged", needs[3].role)
    end)

    it("reads old per-row needs as open slots that any listed option can fill", function()
        local c = gm()
        local UI = c.ns.UI
        local slots, options = UI.ParseRecruit("2:healer:PRIEST:Holy;1:tank:any:any")
        assert.are.equal(3, slots)
        assert.are.equal(2, #options)
        assert.are.equal("slots:3;1:healer:PRIEST:Holy;1:tank:any:any", UI.JoinRecruit(slots, options))
        slots, options = UI.ParseRecruit("slots:1;1:healer:PRIEST:Holy;1:ranged:DRUID:Balance;1:melee:any:any")
        assert.are.equal(1, slots)
        assert.are.equal(3, #options)
        assert.are.equal("Holy Priest", UI.RecruitOptionText(options[1]):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
        assert.are.equal("Any melee", UI.RecruitOptionText(options[3]))
        assert.are.equal(3, #UI.ParseNeeds("slots:1;1:healer:PRIEST:Holy;1:ranged:DRUID:Balance;1:melee:any:any"))
    end)

    it("shows the open slots and the options on Overview, the status and guild listings", function()
        local c = gm()
        local L, UI = c.ns.Ledger, c.ns.UI
        assert.is_true(L:Add("recruit.set", { on = true, open = false,
            needs = "slots:3;1:healer:PRIEST:Holy;1:melee:any:any" }))
        assert.are.equal("3 open slots", UI.RecruitingStatus():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
        local lines = UI.RecruitingLines()
        assert.are.equal("3", lines[1][2])
        assert.truthy(lines[2][1]:find("Any of"))
        assert.truthy(lines[2][2]:find("Holy"))
        assert.truthy(lines[3][2]:find("^|T.-|t Any melee$"))
        assert.truthy(lines[2][2]:find("Spell_Holy_HolyBolt", 1, true))
        c.ns.Lfg:Guilds()["Hostiles"] = { at = L:Now(), from = "Gm-Realm",
            d = { open = false, needs = "slots:1;1:tank:any:any;1:melee:any:any" } }
        assert.are.equal("Hostiles\n1 slot for any of\nAny tank\nAny melee", UI.GuildListingLines()[1].text)
        c.ns.Lfg:Guilds()["Hostiles"].d.needs = "2:tank:any:any"
        assert.are.equal("Hostiles\n2 slots\nAny tank", UI.GuildListingLines()[1].text)
    end)

    it("saves the open slots and options from the editor", function()
        local c, world = gm()
        local L, UI = c.ns.Ledger, c.ns.UI
        UI:ShowOfficersTab("recruit")
        world:Advance(1)
        local function click(label)
            for _, f in ipairs(c.frames) do
                if f.frameType == "Button" and f:GetText() == label and f:IsVisible() then
                    f.scripts.OnClick(f, "LeftButton")
                    return true
                end
            end
        end
        assert.is_true(click("Specific needs"))
        assert.is_true(click("Add option"))
        assert.is_true(click("Add option"))
        for _, f in ipairs(c.frames) do
            if f.frameType == "EditBox" and f:IsVisible() and f:GetText() == "1" then
                f:SetText("3")
                f.scripts.OnTextChanged(f)
            end
        end
        assert.is_true(click("Save"))
        local r = L:State().recruiting
        assert.are.equal("slots:3;1:melee:any:any;1:melee:any:any", r.needs)
        assert.is_false(r.open)
        assert.are.same({}, c.errors)
    end)

    it("keeps an unsaved recruiting edit when the tab is left and opened again", function()
        local c, world = gm()
        local UI = c.ns.UI
        UI:ShowOfficersTab("recruit")
        world:Advance(1)
        assert.is_truthy(shown(c, "^Raid nights$"))
        for _, f in ipairs(c.frames) do
            if f.frameType == "Button" and f.GetText and f:GetText() == "Specific needs" and f:IsVisible() then
                f.scripts.OnClick(f, "LeftButton")
            end
        end
        assert.is_truthy(shown(c, "Not saved"))
        UI:ShowOfficersTab("trials")
        world:Advance(1)
        UI:ShowOfficersTab("recruit")
        world:Advance(1)
        assert.is_truthy(shown(c, "Not saved"))
        assert.are.same({}, c.errors)
    end)

    it("lists trials and recommendations as tables with their actions on the rows", function()
        local c, world = gm()
        local L, UI = c.ns.Ledger, c.ns.UI
        assert.is_true(L:Add("rec", { id = "rc1", op = "add", name = "Torvald Ironbrew", class = "WARRIOR",
            spec = "Protection", lvl = 58, raid = true }))
        UI:ShowOfficersTab("recommended")
        world:Advance(1)
        assert.is_truthy(shown(c, "Torvald Ironbrew"))
        local invite
        for _, f in ipairs(c.frames) do
            if f.frameType == "Button" and f.GetText and f:GetText() == "Invite" and f:IsVisible() then invite = f end
        end
        assert.is_truthy(invite)
        UI:ShowOfficersTab("trials")
        world:Advance(1)
        assert.is_truthy(shown(c, "^No trials$"))
        assert.are.same({}, c.errors)
    end)

    local function secureButton(c)
        for _, f in ipairs(c.frames) do
            if f.template == "SecureActionButtonTemplate" then return f end
        end
    end

    local function visibleButton(c, text)
        for _, f in ipairs(c.frames) do
            if f.frameType == "Button" and f.GetText and f:GetText() == text and f:IsVisible() then return f end
        end
    end

    local function recommend(c, world)
        local L = c.ns.Ledger
        assert.is_true(L:Add("rec", { id = "rc1", op = "add", name = "Foob Shots", class = "HUNTER", lvl = 43 }))
        assert.is_true(L:Add("rec", { id = "rc2", op = "add", name = "Foob Other", class = "PALADIN", lvl = 1 }))
        c.ns.UI:ShowPage("roster")
        world:Advance(1)
        return L
    end

    local function commandBox(c)
        for _, f in ipairs(c.frames) do
            if f.frameType == "EditBox" and f:IsVisible() and (f:GetText() or ""):find("^/ginvite") then return f end
        end
    end

    it("opens the /ginvite command to copy and marks the recruit once the game confirms", function()
        local c, world = gm()
        local L = recommend(c, world)
        local invite = visibleButton(c, "Invite")
        invite.scripts.OnClick(invite, "LeftButton")
        world:Advance(1)
        local box = commandBox(c)
        assert.are.equal("/ginvite Foob", box:GetText())
        assert.is_nil(secureButton(c))
        c.env.IsControlKeyDown = function() return true end
        box.scripts.OnKeyDown(box, "C")
        world:Advance(1)
        assert.is_false(c.env.GHOSTDialog:IsShown())
        local wanted = c.ns.UI.Recommendations()[1]
        assert.are.equal("waiting", wanted.st)
        c:Fire("CHAT_MSG_SYSTEM", "You have invited " .. wanted.name .. " to join your guild.")
        world:Advance(1)
        for id, r in pairs(L:State().recs) do
            assert.are.equal(id == wanted.id and "invited" or "waiting", r.st)
        end
        c:Fire("CHAT_MSG_SYSTEM", "You have invited Someone Else to join your guild.")
        assert.are.same({}, c.errors)
    end)

    it("keeps the Roster recommendations off the Pugs view when the guild record changes", function()
        local c, world = gm()
        local L = recommend(c, world)
        local UI = c.ns.UI
        assert.is_truthy(shown(c, "^Recommendations$"))
        UI._rosterView("pugs")
        assert.is_true(L:Add("rec", { id = "rc3", op = "add", name = "Bo Lee", class = "MAGE", lvl = 5 }))
        world:Advance(1)
        assert.is_nil(shown(c, "^Recommendations$"))
        UI._rosterView("members")
        world:Advance(1)
        assert.is_truthy(shown(c, "^Recommendations$"))
        assert.is_truthy(shown(c, "Bo Lee"))
        assert.are.same({}, c.errors)
    end)

    it("marks a recruit invited by hand from the invite window", function()
        local c, world = gm()
        local L = recommend(c, world)
        local wanted = c.ns.UI.Recommendations()[1]
        c.ns.UI:InvitePlayer(wanted.name, wanted)
        world:Advance(1)
        local mark = visibleButton(c, "Mark invited")
        mark.scripts.OnClick(mark, "LeftButton")
        assert.are.equal("invited", L:State().recs[wanted.id].st)
        assert.is_false(c.env.GHOSTDialog:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("builds the /ginvite command from a typed name", function()
        local c, world = gm()
        local UI = c.ns.UI
        UI:InvitePlayer()
        world:Advance(1)
        assert.is_nil(commandBox(c))
        for _, f in ipairs(c.frames) do
            if f.frameType == "EditBox" and f:IsVisible() and f.scripts.OnTextChanged and f.scripts.OnEnterPressed
                and not f.scripts.OnKeyDown then
                f:SetText("Bo Lee")
                f.scripts.OnTextChanged(f, true)
            end
        end
        assert.are.equal("/ginvite Bo", commandBox(c):GetText())
        assert.are.equal("/ginvite a", UI.InviteCommand("a;b"))
        assert.is_nil(UI.InviteCommand("/run x"))
        c:Fire("CHAT_MSG_SYSTEM", "You have invited Bo Lee to join your guild.")
        assert.is_false(c.env.GHOSTDialog:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("readies a secure button after a missed click, once combat ends, and when its command changes", function()
        local c, world = gm()
        local UI, text, done = c.ns.UI, "/gremove Ann", nil
        local b = UI:Button(c.env.UIParent, "Remove", 80)
        b:SetScript("OnClick", UI.MacroMissed)
        UI.MacroButton(b, { text = function() return text end, done = function() done = true end })
        c:StartEncounter()
        b.scripts.OnEnter(b)
        b.scripts.OnClick(b, "LeftButton")
        assert.is_nil(secureButton(c))
        c:EndEncounter(true)
        world:Advance(1)
        local secure = secureButton(c)
        assert.is_true(secure:IsShown())
        text = "/gremove Bo"
        world:Advance(1)
        c:ClickSecure(secure)
        assert.are.same({ "Bo" }, c.guildRemovals)
        assert.is_true(done)
        b.scripts.OnLeave(b)
        b.scripts.OnClick(b, "LeftButton")
        assert.is_true(secure:IsShown())
        b:Hide()
        assert.is_false(secure:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("shows who invited each new member, and that inviter as a trial's sponsor", function()
        local c, world = gm()
        local L, UI = c.ns.Ledger, c.ns.UI
        world:AddMember(helpers.GUILD, { name = "Ann-Realm", class = "MAGE" })
        c.ns.Roster:RequestRoster()
        world:Advance(5)
        assert.is_true(L:Add("inviter", { m = "Ann-Realm", by = "Gm-Realm", at = L:Now() }))
        UI:ShowOfficersTab("members")
        world:Advance(1)
        assert.is_truthy(shown(c, "^By$"))
        assert.is_truthy(shown(c, "^Previous rank$"))
        assert.is_truthy(shown(c, "^Status$"))
        assert.is_nil(shown(c, "^Now$"))
        assert.is_truthy(shown(c, "Gm|r|h$"))
        assert.is_true(L:Add("trial", { m = "Ann-Realm", op = "start" }))
        UI:ShowOfficersTab("trials")
        world:Advance(1)
        assert.is_truthy(shown(c, "^|Hghostname:Gm%-Realm|h|cff%x+Gm|r|h$"))
        local remove
        for _, f in ipairs(c.frames) do
            if f.frameType == "Button" and f.GetText and f:GetText() == "Remove" and f:IsVisible() then remove = f end
        end
        assert.is_truthy(remove)
        remove.scripts.OnClick(remove, "LeftButton")
        world:Advance(1)
        assert.is_nil(L:State().trials["Ann-Realm"])
        assert.are.same({}, c.errors)
    end)

    it("keeps officer notes on members in the membership history, even after they leave", function()
        local c, world = gm()
        local L, UI = c.ns.Ledger, c.ns.UI
        world:AddMember(helpers.GUILD, { name = "Ann-Realm", class = "MAGE" })
        c.ns.Roster:RequestRoster()
        world:Advance(5)
        UI:ShowOfficersTab("members")
        world:Advance(1)
        assert.is_truthy(shown(c, "^Officer note$"))
        local hit
        for _, f in ipairs(c.frames) do
            if f.frameType == "Button" and f.item and f.item.key == "Ann-Realm" and f:IsVisible() then hit = f end
        end
        assert.is_truthy(hit)
        hit.scripts.OnClick(hit, "LeftButton")
        assert.is_true(c.env.GHOSTDialog:IsShown())
        local box
        for _, f in ipairs(c.frames) do
            if f.frameType == "EditBox" and f:IsVisible() and f:GetParent() ~= nil and f.scripts.OnEnterPressed then
                box = f
            end
        end
        box:SetText("Left after loot drama")
        box.scripts.OnEnterPressed(box)
        world:Advance(1)
        assert.are.equal("Left after loot drama", L:OfficerNote("Ann-Realm").text)
        assert.is_truthy(shown(c, "^Left after loot drama$"))
        world:RemoveMember(helpers.GUILD, "Ann-Realm")
        c.ns.Roster:RequestRoster()
        world:Advance(5)
        UI:ShowOfficersTab("members")
        world:Advance(1)
        assert.is_truthy(shown(c, "^Left after loot drama$"))
        assert.are.same({}, c.errors)
    end)

    it("keeps the search box in place on every tab", function()
        local c, world = gm()
        local function box()
            for _, f in ipairs(c.frames) do
                if f.frameType == "EditBox" and f:IsVisible() and f:GetWidth() == 160 then return f end
            end
        end
        for _, tab in ipairs({ "dash", "members", "recruit", "trials" }) do
            c.ns.UI:ShowOfficersTab(tab)
            world:Advance(1)
            assert.is_truthy(box(), tab)
        end
        assert.are.same({}, c.errors)
    end)

    it("lists pugs with their raids, roles and officer note, and saves a note from the row", function()
        local c, world = gm()
        local L, UI = c.ns.Ledger, c.ns.UI
        assert.is_true(L:Add("event.create", { id = "e1", name = "Hyjal", at = L:Now() + 60, len = 180 }))
        assert.is_true(L:Add("run.start", { ev = "e1" }))
        assert.is_true(L:Add("pug", { op = "seen", ev = "e1", m = "Zed-Other", class = "PRIEST" }))
        assert.is_true(L:Add("pug", { op = "role", ev = "e1", m = "Zed-Other", role = "healer" }))
        UI:ShowOfficersTab("pugs")
        world:Advance(1)
        assert.is_truthy(shown(c, "^Healer$"))
        assert.is_truthy(shown(c, "^Hyjal on "))
        local note
        for _, f in ipairs(c.frames) do
            if f.frameType == "Button" and f.GetText and f:GetText() == "Note" and f:IsVisible() then note = f end
        end
        assert.is_truthy(note)
        note.scripts.OnClick(note, "LeftButton")
        local box
        for _, f in ipairs(c.frames) do
            if f.frameType == "EditBox" and f:IsVisible() and f.label and f.label:GetText() == "Officers only" then
                box = f
            end
        end
        assert.is_truthy(box)
        box:SetText("Solid healer")
        box.scripts.OnEnterPressed(box)
        world:Advance(1)
        assert.are.equal("Solid healer", L:State().pugs["Zed-Other"].note)
        assert.is_truthy(shown(c, "^Solid healer$"))
        assert.are.same({}, c.errors)
    end)

    it("counts a pug's roles only when a role repeats", function()
        local UI = gm().ns.UI
        local runs = { { role = "tank" }, { role = "tank" }, { role = "healer" }, {} }
        local text = UI.PugRolesText({ runs = runs }):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
        assert.are.equal(UI.ROLE_TEXT.tank .. " (2)  +1", text)
        assert.is_truthy(UI.PugRolesText({ runs = { {} } }):find("Not set|r", 1, true))
    end)
    it("undoes a guild log line after a confirm with a reason and keeps the line dimmed", function()
        local c, world = gm()
        local L, UI = c.ns.Ledger, c.ns.UI
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }))
        world:Advance(1)
        UI:ShowOfficersTab("log")
        world:Advance(1)
        local function visible(text, from)
            for i = #c.frames, from or 1, -1 do
                local f = c.frames[i]
                if f.frameType == "Button" and f.GetText and f:GetText() == text and f:IsVisible() then return f end
            end
        end
        local undo = visible("Undo")
        assert.is_not_nil(undo)
        local mark = #c.frames
        undo.scripts.OnClick(undo, "LeftButton")
        assert.is_true(c.env.GHOSTDialog:IsShown())
        local box
        for i = mark + 1, #c.frames do
            if c.frames[i].frameType == "EditBox" then box = c.frames[i] end
        end
        box:SetText("made by mistake")
        local yes = visible("Undo", mark + 1)
        yes.scripts.OnClick(yes, "LeftButton")
        world:Advance(1)
        assert.is_nil(L:State().teams.t1)
        local first = L:State().log[1]
        assert.are.equal("Gm-Realm", first.voided)
        assert.are.equal("made by mistake", first.why)
        local row = UI.LogRow(first)
        assert.is_nil(row.undo)
        assert.is_truthy(row.tip:find("Voided by", 1, true))
        assert.is_truthy(shown(c, "made by mistake"))
        assert.are.same({}, c.errors)
    end)
end)
