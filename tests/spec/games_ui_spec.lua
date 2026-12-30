local helpers = require("helpers")

local function games(name)
    local world = helpers.world()
    local c = helpers.client({ name = name or "Ann", rankIndex = 4, skipUI = false, allowMissing = true }, world)
    world:Advance(30)
    c.ns.char.setup = "done"
    c.ns.UI:Toggle("games")
    world:Advance(1)
    return c, world
end

local function visible(c, text)
    for _, f in ipairs(c.frames) do
        if f.GetText and f:GetText() == text and f:IsVisible() then return f end
    end
end

local function shownText(c, pattern)
    for _, f in ipairs(c.frames) do
        if f.GetText and f:IsVisible() and type(f:GetText()) == "string" and f:GetText():find(pattern) then
            return f
        end
    end
end

describe("Games page", function()
    it("opens a lobby from the New lobby dialog and fills the page with it", function()
        local c, world = games()
        local new = visible(c, "New lobby")
        assert.is_truthy(new)
        new.scripts.OnClick(new, "LeftButton")
        world:Advance(1)
        local open = visible(c, "Open lobby")
        assert.is_truthy(open)
        open.scripts.OnClick(open, "LeftButton")
        world:Advance(1)
        local mine = c.ns.Deathroll:Mine()
        assert.is_truthy(mine)
        assert.is_true(mine.tradeCheck)
        assert.is_truthy(shownText(c, "^Deathroll #" .. mine.n .. "$"))
        assert.is_truthy(visible(c, "Start"))
        assert.is_nil(visible(c, "Open lobby"))
        assert.are.same({}, c.errors)
    end)

    it("opens a pot lobby with the trade check off when the host unticks it", function()
        local c, world = games()
        local new = visible(c, "New lobby")
        new.scripts.OnClick(new, "LeftButton")
        world:Advance(1)
        local row
        for _, f in ipairs(c.frames) do
            if f.label and f.label.GetText and f.label:GetText() == "Trade check" and f:IsVisible() then row = f end
        end
        assert.is_truthy(row)
        local box = row.control
        box:SetChecked(false)
        box.scripts.OnClick(box, "LeftButton")
        local open = visible(c, "Open lobby")
        open.scripts.OnClick(open, "LeftButton")
        world:Advance(1)
        assert.is_false(c.ns.Deathroll:Mine().tradeCheck)
        local off
        for _, f in ipairs(c.frames) do
            if f.label and f.value and f:IsVisible() and f.label:GetText() == "Trade check" then
                off = f.value:GetText()
            end
        end
        assert.truthy(tostring(off):find("Off"))
    end)

    it("shows the player's own record and recent games when no lobby is open", function()
        local c, world = games()
        local me = c.ns:PlayerKey()
        c.ns.Ledger:Add("dr.game", { id = "g1", n = 1, kind = "duel", players = me .. ",Bob-Realm", pot = 50000 })
        world:Advance(1)
        c.ns:Fire("DEATHROLL_CHANGED")
        assert.is_truthy(shownText(c, "^Own record$"))
        assert.is_truthy(shownText(c, "^#1 1v1"))
        assert.is_truthy(shownText(c, "^Lobby history$"))
        assert.are.same({}, c.errors)
    end)

    it("ranks players on the Leaderboard tab and lets the player owed mark a debt settled", function()
        local c, world = games()
        local me = c.ns:PlayerKey()
        c.ns.Ledger:Add("dr.game", { id = "g1", n = 1, kind = "duel", players = me .. ",Bob-Realm", pot = 50000,
            owe = "Bob-Realm>" .. me .. ":50000" })
        world:Advance(1)
        local tab = visible(c, "Leaderboard")
        tab.scripts.OnClick(tab, "LeftButton")
        world:Advance(1)
        assert.is_truthy(shownText(c, "^Ranking$"))
        assert.is_truthy(shownText(c, "^Rank 1 of 2$"))
        local debt
        for _, f in ipairs(c.frames) do
            if f.cells and f:IsVisible() and (f.cells[1]:GetText() or ""):find("owes") then debt = f end
        end
        assert.is_truthy(debt)
        local settle = visible(c, "Mark settled")
        assert.is_truthy(settle)
        settle.scripts.OnClick(settle, "LeftButton")
        world:Advance(1)
        assert.are.same({}, c.ns.Deathroll:Debts())
        assert.are.same({}, c.errors)
    end)
    it("keeps the lobby list and New lobby off the Leaderboard tab when the column folds and unfolds", function()
        local c, world = games()
        local tab = visible(c, "Leaderboard")
        tab.scripts.OnClick(tab, "LeftButton")
        world:Advance(1)
        local strip
        for _, f in ipairs(c.frames) do
            if f.scripts and f.scripts.OnClick and f:IsVisible() and f:GetWidth() == 15 then strip = f end
        end
        assert.is_truthy(strip)
        strip.scripts.OnClick(strip, "LeftButton")
        strip.scripts.OnClick(strip, "LeftButton")
        world:Advance(1)
        assert.is_nil(visible(c, "New lobby"))
        assert.is_truthy(shownText(c, "^Ranking$"))
        assert.are.same({}, c.errors)
    end)

    it("tells the group one watched lobby when the page and the pop-out both show", function()
        local c, world = games()
        local DR = c.ns.Deathroll
        local watched = {}
        DR.Watch = function(_, lobby) watched[#watched + 1] = lobby and lobby.id or "" end
        local lobby = DR:Open("pot", { norisk = true, open = 100 })
        world:Advance(1)
        local tab = visible(c, "Leaderboard")
        tab.scripts.OnClick(tab, "LeftButton")
        c.ns.UI:ToggleDeathroll(true)
        world:Advance(1)
        watched = {}
        for _ = 1, 3 do c.ns:Fire("DEATHROLL_CHANGED") end
        assert.are.same({ lobby.id, lobby.id, lobby.id }, watched)
        assert.are.same({}, c.errors)
    end)
end)

describe("Poker page", function()
    local function click(f)
        if not f.scripts.OnClick and f.GetParent then f = f:GetParent() end
        f.scripts.OnClick(f, "LeftButton")
    end

    it("hosts a guild table from the picker and shows the felt and seats", function()
        local c, world = games()
        local poker = visible(c, "Poker")
        assert.is_truthy(poker)
        click(poker)
        world:Advance(1)
        assert.is_nil(visible(c, "New lobby"))
        local host = visible(c, "Host a table")
        assert.is_truthy(host)
        click(host)
        world:Advance(1)
        click(visible(c, "Open table"))
        world:Advance(1)
        local mine = c.ns.Poker:Mine()
        assert.is_truthy(mine)
        assert.are.equal("guild", mine.where)
        assert.is_truthy(shownText(c, "^Texas Hold'em"))
        assert.is_truthy(visible(c, "Seats 9 of 9"))
        assert.is_truthy(visible(c, "Close table"))
        assert.are.same({}, c.errors)
    end)

    it("keeps the Games tab lit while seated and flashes it on the player's turn", function()
        local c, world = games()
        click(visible(c, "Poker"))
        world:Advance(1)
        click(visible(c, "Host a table"))
        world:Advance(1)
        click(visible(c, "Open table"))
        world:Advance(1)
        c.ns.UI:ShowPage("roster")
        world:Advance(1)
        assert.is_true(c.ns.UI:TabLive("games"))
        local flashed = false
        for _ = 1, 240 do
            world:Advance(1)
            if c.ns.UI:TabAlert("games") then
                flashed = true
                break
            end
        end
        assert.is_true(flashed)
        c.ns.UI:ShowPage("games")
        world:Advance(1)
        assert.is_false(c.ns.UI:TabAlert("games"))
        assert.are.same({}, c.errors)
    end)

    it("pops the table out to its own window", function()
        local c, world = games()
        click(visible(c, "Poker"))
        world:Advance(1)
        click(visible(c, "Pop out"))
        world:Advance(1)
        local pop
        for _, f in ipairs(c.frames) do
            if f.name == "GHOSTPokerFrame" then pop = f end
        end
        assert.is_truthy(pop)
        assert.is_true(pop:IsShown())
        click(visible(c, "Guild Hub"))
        world:Advance(1)
        assert.is_true(pop:IsShown())
        assert.is_truthy(visible(c, "Currently popped out."))
        click(visible(c, "Play here"))
        world:Advance(1)
        assert.is_false(pop:IsShown())
        assert.is_nil(visible(c, "Currently popped out."))
        assert.are.same({}, c.errors)
    end)

    it("asks in the host dialog whether to announce the table in guild chat", function()
        local c, world = games()
        local function guildLines()
            local n = 0
            for _, line in ipairs(c.chat) do
                if line.chatType == "GUILD" and line.text:find("GHOST Poker", 1, true) then n = n + 1 end
            end
            return n
        end
        click(visible(c, "Poker"))
        click(visible(c, "Host a table"))
        world:Advance(1)
        assert.is_truthy(visible(c, "Announce in guild"))
        click(visible(c, "Open table"))
        world:Advance(2)
        assert.are.equal(1, guildLines())
        c.ns.Poker:Close(c.ns.Poker:Mine().id)
        world:Advance(2)
        c.ns.char.pkNoAnnounce = true
        click(visible(c, "Host a table"))
        world:Advance(1)
        click(visible(c, "Open table"))
        world:Advance(2)
        assert.are.equal(1, guildLines())
        assert.are.same({}, c.errors)
    end)

    it("shows the leaderboard inside the pop out", function()
        local c, world = games()
        click(visible(c, "Poker"))
        world:Advance(1)
        click(visible(c, "Pop out"))
        world:Advance(1)
        local pop
        for _, f in ipairs(c.frames) do
            if f.name == "GHOSTPokerFrame" then pop = f end
        end
        local function inside(text)
            for _, f in ipairs(c.frames) do
                if f.GetText and f:GetText() == text and f:IsVisible() then
                    local p = f
                    while p and p ~= pop do p = p.GetParent and p:GetParent() end
                    if p == pop then return f end
                end
            end
        end
        assert.is_truthy(inside("Leaderboard"))
        click(inside("Leaderboard"))
        world:Advance(1)
        assert.is_true(pop.page.recordArea:IsVisible())
        assert.is_true(pop.page.left:IsShown())
        click(inside("Table"))
        world:Advance(1)
        assert.is_false(pop.page.recordArea:IsVisible())
        assert.is_false(pop.page.left:IsShown())
        assert.are.same({}, c.errors)
    end)

    it("switches the poker side to the leaderboard and back", function()
        local c, world = games()
        click(visible(c, "Poker"))
        world:Advance(1)
        click(visible(c, "Leaderboard"))
        world:Advance(1)
        assert.is_truthy(visible(c, "Daily claims"))
        assert.is_truthy(visible(c, "Net gold"))
        assert.is_truthy(shownText(c, "^10,000$"))
        assert.is_truthy(shownText(c, "^Points rank 1 of"))
        assert.is_nil(visible(c, "Host a table"))
        click(visible(c, "Tables"))
        world:Advance(1)
        assert.is_truthy(visible(c, "Host a table"))
        assert.are.same({}, c.errors)
    end)

    it("lets a player take an AI seat at a full table", function()
        local c, world = games("Bob")
        local ann = helpers.client({ name = "Ann" }, world)
        world:Advance(5)
        local t = ann.ns.Poker:Host({ variant = "holdem", bb = 20, buyin = 2000, where = "guild", ai = 8 })
        local tbl = ann.ns.Poker.hosted[t.id]
        assert.are.equal(tbl.max, #tbl.seats)
        world:Advance(2)
        click(visible(c, "Poker"))
        world:Advance(1)
        assert.is_truthy(shownText(c, "Click an AI seat to take it"))
        assert.is_nil(visible(c, "Take a seat"))
        local take
        for _, f in ipairs(c.frames) do
            if f.takeBot and f:IsVisible() then take = f end
        end
        assert.is_truthy(take)
        click(take)
        world:Advance(2)
        local bk = c.ns:PlayerKey()
        assert.is_truthy(ann.ns.Poker._seatOf(tbl, bk) or ann.ns.Poker._taking(tbl, bk))
        assert.are.equal(tbl.max, #tbl.seats)
        assert.are.same({}, c.errors)
    end)

    it("keeps the hand history in saved variables so it survives a reload", function()
        local c, world = games()
        click(visible(c, "Poker"))
        click(visible(c, "Host a table"))
        world:Advance(1)
        click(visible(c, "Open table"))
        world:Advance(2)
        local id = c.ns.Poker:Mine().id
        c.ns.Poker:AddBots(id, 2)
        local found
        for _ = 1, 120 do
            world:Advance(2)
            local saved = c.ns.char.pkLogs and c.ns.char.pkLogs[id]
            for _, line in ipairs(saved and saved.lines or {}) do
                if line:find(" wins ") then found = saved end
            end
            if found then break end
        end
        assert.is_truthy(found)
        assert.is_truthy(found.done)
        assert.are.same({}, c.errors)
    end)

    it("deals a hand once a second player sits and offers the actions", function()
        local c, world = games()
        local bob = helpers.client({ name = "Bob" }, world)
        world:Advance(5)
        click(visible(c, "Poker"))
        click(visible(c, "Host a table"))
        world:Advance(1)
        click(visible(c, "Open table"))
        world:Advance(2)
        local id = c.ns.Poker:Mine().id
        bob.ns.Poker:Sit(bob.ns.Poker.tables[id])
        world:Advance(12)
        local view = c.ns.Poker.tables[id]
        assert.are.equal("bet", view.phase)
        local turn = view.hand.players[view.hand.toAct].key == c.ns:PlayerKey()
        if turn then
            assert.is_truthy(shownText(c, "^Call 10$") or shownText(c, "^Check$"))
            assert.is_truthy(visible(c, "Fold"))
        else
            assert.is_truthy(shownText(c, "Waiting on"))
        end
        assert.are.same({}, c.errors)
        click(visible(c, "Deathroll"))
        world:Advance(1)
        assert.is_truthy(visible(c, "New lobby"))
        assert.is_truthy(visible(c, "1 table open"))
        assert.are.same({}, c.errors)
    end)
    it("calls any bet on the player's turn once Call any is ticked", function()
        local c, world = games()
        local bob = helpers.client({ name = "Bob" }, world)
        world:Advance(5)
        click(visible(c, "Poker"))
        click(visible(c, "Host a table"))
        world:Advance(1)
        click(visible(c, "Open table"))
        world:Advance(2)
        local id = c.ns.Poker:Mine().id
        bob.ns.Poker:Sit(bob.ns.Poker.tables[id])
        local me = c.ns:PlayerKey()
        local ticked, box = false, nil
        for _ = 1, 60 do
            world:Advance(1)
            local view = c.ns.Poker.tables[id]
            if view.phase == "bet" and view.hand.players[view.hand.toAct].key ~= me and visible(c, "Call any") then
                local i = c.ns.Poker:MyIndex(view)
                if i and not view.hand.players[i].folded then
                    box = visible(c, "Call any"):GetParent().box
                    click(visible(c, "Call any"))
                    ticked = view.handNo
                    break
                end
            end
        end
        assert.is_truthy(ticked)
        assert.is_truthy(box:GetChecked())
        for _ = 1, 60 do
            world:Advance(1)
            if not box:GetChecked() then break end
        end
        assert.is_falsy(box:GetChecked())
        local view = c.ns.Poker.tables[id]
        local i, p = c.ns.Poker:MyIndex(view)
        if view.handNo == ticked and i then assert.is_falsy(p.folded) end
        assert.are.same({}, c.errors)
    end)

    it("folds on the player's turn when Check/fold is ticked and the other seat raised", function()
        local c, world = games()
        local bob = helpers.client({ name = "Bob" }, world)
        world:Advance(5)
        click(visible(c, "Poker"))
        click(visible(c, "Host a table"))
        world:Advance(1)
        click(visible(c, "Open table"))
        world:Advance(2)
        local id = c.ns.Poker:Mine().id
        bob.ns.Poker:Sit(bob.ns.Poker.tables[id])
        local me = c.ns:PlayerKey()
        local ticked, box = nil, nil
        for _ = 1, 60 do
            world:Advance(1)
            local view = c.ns.Poker.tables[id]
            if view.phase == "bet" and view.hand.players[view.hand.toAct].key ~= me and visible(c, "Check/fold") then
                local i = c.ns.Poker:MyIndex(view)
                if i and not view.hand.players[i].folded then
                    box = visible(c, "Check/fold"):GetParent().box
                    click(visible(c, "Check/fold"))
                    ticked = view.handNo
                    break
                end
            end
        end
        assert.is_truthy(ticked)
        assert.is_truthy(box:GetChecked())
        assert.is_falsy(visible(c, "Call any"):GetParent().box:GetChecked())
        local tbl = c.ns.Poker.tables[id]
        local bi = tbl.hand.toAct
        local legal = c.ns.Poker.Legal(tbl.hand, bi)
        assert.is_truthy(legal and legal.raise)
        c.ns.Poker:_apply(tbl, tbl.hand.players[bi].key, "raise", { n = legal.raise.min })
        for _ = 1, 30 do
            world:Advance(1)
            if not box:GetChecked() then break end
        end
        assert.is_falsy(box:GetChecked())
        local view = c.ns.Poker.tables[id]
        local _, p = c.ns.Poker:MyIndex(view)
        assert.are.equal(ticked, view.handNo)
        assert.is_true(p.folded)
        assert.are.same({}, c.errors)
    end)

    it("shows the rank and suit on every face-up card after it flips", function()
        local c, world = games()
        c.ns.char.pkCalm = nil
        click(visible(c, "Poker"))
        click(visible(c, "Host a table"))
        world:Advance(1)
        click(visible(c, "Open table"))
        world:Advance(2)
        c.ns.Poker:AddBots(c.ns.Poker:Mine().id, 2)
        world:Advance(c.ns.Poker.NEXT_SECONDS + 40)
        local faces = 0
        for _, f in ipairs(c.frames) do
            if f.rank and f.suit and f.code and f.code ~= "back" and f:IsVisible() and not f.flipping then
                faces = faces + 1
                assert.is_true(f.rank:IsShown() and f.suit:IsShown(), f.code)
            end
        end
        assert.is_true(faces > 0)
    end)

    it("plays table sounds unless turned off in Settings or by the game's sound toggle", function()
        local c, world = games()
        local played = {}
        local cvars = { Sound_EnableAllSound = "1", Sound_EnableSFX = "1" }
        c.env.SOUNDKIT = { LOOT_WINDOW_COIN_SOUND = 120, IG_ABILITY_PAGE_TURN = 836, READY_CHECK = 8960,
            IG_QUEST_LIST_COMPLETE = 878 }
        c.env.PlaySound = function(id) played[#played + 1] = id end
        c.env.GetCVar = function(name) return cvars[name] end
        click(visible(c, "Poker"))
        click(visible(c, "Host a table"))
        world:Advance(1)
        click(visible(c, "Open table"))
        world:Advance(2)
        local id = c.ns.Poker:Mine().id
        c.ns.Poker:AddBots(id, 2)
        world:Advance(c.ns.Poker.NEXT_SECONDS + 30)
        assert.is_true(#played > 0)
        local seen = {}
        for _, kit in ipairs(played) do seen[kit] = true end
        assert.is_true(seen[836] or false)
        assert.is_true(seen[235] or seen[1159] or seen[2562] or seen[120] or false)
        world:Advance(25)
        for _, kit in ipairs(played) do seen[kit] = true end
        assert.is_true(seen[8959] or false)
        cvars.Sound_EnableAllSound = "0"
        local n = #played
        world:Advance(40)
        assert.are.equal(n, #played)
        cvars.Sound_EnableAllSound = "1"
        c.ns.char.pkQuiet = true
        world:Advance(40)
        assert.are.equal(n, #played)
        assert.are.same({}, c.errors)
    end)
end)

describe("Game switches", function()
    it("lets officers reset a member's points wallet to the starting chips", function()
        local world = helpers.world()
        local off = helpers.client({ name = "Off", rankIndex = 1, officer = true }, world)
        local ann = helpers.client({ name = "Ann", rankIndex = 4 }, world)
        world:Advance(30)
        local PK = ann.ns.Poker
        local key = ann.ns:PlayerKey()
        assert.is_true(PK:Claim() ~= false)
        ann.ns.Ledger:Add("pk.game", { id = "t-reset", n = 1, variant = "holdem", value = 0, ranked = 1,
            players = key .. "=-4000", hands = 3 })
        world:Advance(30)
        assert.are.equal(PK.START_CHIPS + PK.DAILY_CHIPS - 4000, PK:Wallet(key))
        assert.is_false(PK:ResetWallet(key))
        world:Advance(5)
        assert.is_true(off.ns.Poker:ResetWallet(key))
        world:Advance(30)
        assert.are.equal(PK.START_CHIPS, PK:Wallet(key))
        assert.are.equal(PK.START_CHIPS, off.ns.Poker:Wallet(key))
        assert.is_false(PK:CanClaim())
        assert.are.same({}, ann.errors)
    end)

    it("lets officers turn single games or the whole Games page off for the guild", function()
        local world = helpers.world()
        local off = helpers.client({ name = "Off", rankIndex = 1, officer = true }, world)
        local ann = helpers.client({ name = "Ann", rankIndex = 4, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        ann.ns.char.setup = "done"
        ann.ns.UI:Toggle("games")
        world:Advance(1)
        assert.is_truthy(visible(ann, "Poker"))
        assert.is_false(ann.ns.Ledger:Add("games.set", { poker = 0 }))
        assert.is_true(off.ns.Ledger:Add("games.set", { poker = 0 }))
        world:Advance(30)
        assert.is_false(ann.ns.Ledger:GameOn("poker"))
        assert.is_nil(visible(ann, "Poker"))
        assert.is_truthy(visible(ann, "Deathroll"))
        local def
        for _, d in ipairs(ann.ns.UI:GetPages()) do
            if d.key == "games" then def = d end
        end
        assert.is_true(ann.ns.UI:IsPageVisible(def))
        assert.is_true(off.ns.Ledger:Add("games.set", { page = 0 }))
        world:Advance(30)
        assert.is_false(ann.ns.UI:IsPageVisible(def))
        assert.are.same({}, ann.errors)
    end)
end)
