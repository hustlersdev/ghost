local helpers = require("helpers")

describe("Name links", function()
    local function texts(menu)
        local out = {}
        for _, item in ipairs(menu or {}) do out[#out + 1] = item.text end
        return out
    end

    local function choose(c, label)
        for _, item in ipairs(c.lastMenu) do
            if item.text == label then return item.args[#item.args]() end
        end
        error("no menu item " .. label)
    end

    local function setup()
        local world = helpers.world()
        local c = helpers.client({ name = "Gm", rankIndex = 0, officer = true, skipUI = false,
            allowMissing = true }, world)
        local ann = helpers.client({ name = "Ann", rankIndex = 3 }, world)
        world:Advance(30)
        c.ns.char.setup = "done"
        return c, world, ann:FullName()
    end

    it("offers Go to profile, Whisper and Invite for a guildmate, and opens the Roster drawer", function()
        local c, world, key = setup()
        local UI = c.ns.UI
        local owner = c.env.CreateFrame("Button", nil, c.env.UIParent)
        UI:NameMenu(owner, key)
        assert.are.same({ "Ann", "Go to profile", "Whisper", "Invite to group" }, texts(c.lastMenu))
        choose(c, "Go to profile")
        world:Advance(1)
        assert.are.equal("roster", UI:GetCurrentPage())
        assert.is_truthy(UI._drawerSection("notes").box:IsVisible())
        UI:NameMenu(owner, c.ns:PlayerKey())
        assert.are.same({ "Gm", "Go to profile" }, texts(c.lastMenu))
        assert.are.same({}, c.errors)
    end)

    it("opens the name menu from a right-click on an Overview activity line, and the loot from a click", function()
        local c, world, key = setup()
        local UI, L = c.ns.UI, c.ns.Ledger
        c.ns.GetItemInfo = function() return "Arcanist Crown", nil, 4 end
        assert.is_true(L:Add("loot.add", { id = "a", item = 16795, to = key, how = "won", roll = 50 }))
        UI:ShowPage("overview")
        world:Advance(2)
        local row
        for _, f in ipairs(c.frames) do
            if rawget(f, "nameKey") == key and f:IsVisible() then row = f end
        end
        assert.is_truthy(row)
        c.lastMenu = nil
        row.scripts.OnClick(row, "RightButton")
        assert.are.equal("Go to profile", texts(c.lastMenu)[2])
        row.scripts.OnClick(row, "LeftButton")
        assert.are.equal("loot", UI:GetCurrentPage())
        assert.are.same({}, c.errors)
    end)

    it("shows a pug in the Roster's pug list", function()
        local c, world = setup()
        local UI, L = c.ns.UI, c.ns.Ledger
        local pug = "Zed Outsider"
        assert.is_true(L:Add("event.create", { id = "e1", name = "Hyjal", at = L:Now() + 60, len = 180 }))
        assert.is_true(L:Add("run.start", { ev = "e1" }))
        assert.is_true(L:Add("pug", { op = "seen", ev = "e1", m = pug, class = "PRIEST" }))
        local owner = c.env.CreateFrame("Button", nil, c.env.UIParent)
        UI:NameMenu(owner, pug)
        assert.are.same({ "Zed Outsider", "Show in pugs", "Whisper", "Invite to group" }, texts(c.lastMenu))
        choose(c, "Show in pugs")
        world:Advance(1)
        assert.are.equal("pugs", (UI._rosterView()))
        assert.are.same({}, c.errors)
    end)
    it("links names in plan text, and a link click opens the profile or the name menu", function()
        local c, world, key = setup()
        local UI = c.ns.UI
        local text = UI.StrategyColour("Ann tanks the boss", nil, true)
        assert.truthy(text:find("|Hghostname:" .. key .. "|h", 1, true))
        assert.is_nil(UI.StrategyColour("Ann tanks", nil):find("|H", 1, true))
        local owner = c.env.CreateFrame("Frame", nil, c.env.UIParent)
        UI._nameLinkClick(owner, "ghostname:" .. key, "Ann", "RightButton")
        assert.are.equal("Go to profile", texts(c.lastMenu)[2])
        UI._nameLinkClick(owner, "ghostname:" .. key, "Ann", "LeftButton")
        world:Advance(1)
        assert.are.equal("roster", UI:GetCurrentPage())
        assert.are.same({}, c.errors)
    end)
    it("opens a team from a team link and from the Roster drawer's Teams line", function()
        local c, world, key = setup()
        local UI, L = c.ns.UI, c.ns.Ledger
        assert.is_true(L:Add("team.create", { id = "t1", name = "Core", size = 20, leader = c.ns:PlayerKey() }))
        assert.is_true(L:Add("team.member", { id = "t1", m = key, op = "add" }))
        local owner = c.env.CreateFrame("Frame", nil, c.env.UIParent)
        UI._nameLinkClick(owner, "ghostteam:t1", "Core", "LeftButton")
        assert.are.equal("teams", UI:GetCurrentPage())
        UI:ShowMember(key)
        world:Advance(1)
        local hit
        for _, r in ipairs(UI._drawerSection("general").rows) do
            if r.hit:IsShown() and (r.value:GetText() or "") == "Core" then hit = r.hit end
        end
        assert.is_truthy(hit and hit.onClick)
        hit.scripts.OnClick(hit, "LeftButton")
        assert.are.equal("teams", UI:GetCurrentPage())
        assert.are.same({}, c.errors)
    end)
    it("opens a former member on the Pugs tab with their profile drawer", function()
        local c, world, key = setup()
        local UI = c.ns.UI
        world:RemoveMember(helpers.GUILD, key)
        c.ns.Roster:RequestRoster()
        world:Advance(2)
        assert.is_true(c.ns.Roster:Get(key).left)
        local owner = c.env.CreateFrame("Frame", nil, c.env.UIParent)
        UI._nameLinkClick(owner, "ghostname:" .. key, "Ann", "LeftButton")
        world:Advance(1)
        assert.are.equal("roster", UI:GetCurrentPage())
        assert.are.equal("pugs", (UI._rosterView()))
        assert.is_truthy(UI._drawerSection("notes").box:IsVisible())
        local found
        for _, f in ipairs(c.frames) do
            if f.GetText and f:IsVisible() and f:GetText() == "Left the guild" then found = true end
        end
        assert.is_true(found)
        UI:NameMenu(owner, key)
        assert.are.equal("Show in pugs", texts(c.lastMenu)[2])
        assert.are.same({}, c.errors)
    end)

    it("tags a pug winner in loot history with a gray (PuG) and their class colour", function()
        local c, world = setup()
        local UI, L = c.ns.UI, c.ns.Ledger
        local pug = "Zed Outsider"
        assert.is_true(L:Add("event.create", { id = "e1", name = "Hyjal", at = L:Now() + 60, len = 180 }))
        assert.is_true(L:Add("run.start", { ev = "e1" }))
        assert.is_true(L:Add("pug", { op = "seen", ev = "e1", m = pug, class = "WARRIOR" }))
        assert.is_true(L:Add("loot.add", { id = "a", item = 16795, to = pug, how = "won", roll = 50 }))
        assert.are.equal("|cff808080(PuG)|r ", UI.PugTag(pug))
        assert.are.equal("", UI.PugTag(c.ns:PlayerKey()))
        assert.are.equal("|Hghostname:Zed Outsider|h|cffc69b6dZed Outsider|r|h", UI.ColoredName(pug))
        UI:Toggle("loot")
        world:Advance(1)
        UI.FillLootDrawer(L:State().loot.a)
        local cell
        for _, f in ipairs(c.frames) do
            local t = f.GetText and f:GetText()
            local hit = type(t) == "string" and t:find("(PuG)", 1, true) and t:find("ghostname:" .. pug, 1, true)
            if hit then cell = t end
        end
        assert.is_truthy(cell)
        assert.truthy(cell:find("^|cff808080%(PuG%)|r |Hghostname:Zed Outsider|h|cffc69b6dZed Outsider|r|h$"))
        assert.are.same({}, c.errors)
    end)
    it("lists loot rolls as one-line class-coloured name links and keeps the buttons below the list", function()
        local c, world, key = setup()
        local UI, L = c.ns.UI, c.ns.Ledger
        local pug = "Zed Outsider"
        assert.is_true(L:Add("event.create", { id = "e1", name = "Hyjal", at = L:Now() + 60, len = 180 }))
        assert.is_true(L:Add("run.start", { ev = "e1" }))
        assert.is_true(L:Add("pug", { op = "seen", ev = "e1", m = pug, class = "WARRIOR" }))
        assert.is_true(L:Add("loot.add", { id = "a", item = 16795, to = pug, how = "won", roll = 69,
            rolls = pug .. ",ms,69,0;" .. key .. ",ms,61,1;" .. c.ns:PlayerKey() .. ",os,20,0" }))
        UI:Toggle("loot")
        world:Advance(1)
        UI:OpenLoot("a")
        world:Advance(1)
        local names = {}
        for _, f in ipairs(c.frames) do
            local t = f.GetText and f:IsVisible() and f:GetText()
            if type(t) == "string" and t:find("|Hghostname:", 1, true) and f:GetParent()
                and rawget(f:GetParent(), "check") then
                names[#names + 1] = t
            end
        end
        assert.are.equal(3, #names)
        for _, t in ipairs(names) do assert.truthy(t:find("|Hghostname:[^|]+|h|cff%x%x%x%x%x%x", 1)) end
        assert.are.same({}, c.errors)
    end)
end)
