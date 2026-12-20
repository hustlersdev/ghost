local helpers = require("helpers")

describe("Open team nights", function()
    local function setup(opts)
        local world = helpers.world()
        local gm = helpers.client({ name = "Gm", rankIndex = 0 }, world)
        local c = helpers.client({ name = "Tester", rankIndex = 4, skipUI = false, allowMissing = true,
            noGuild = opts and opts.noGuild }, world)
        world:Advance(30)
        local G = gm.ns.Ledger
        local today = math.floor(G:Now() / G.DAY)
        assert.is_true(G:Add("team.create", { id = "t1", name = "Core", size = 20, leader = "Gm-Realm" }))
        assert.is_true(G:Add("team.set", { id = "t1", nights = { { wd = G._weekday(today + 2), start = 1200,
            len = 180, raid = "Hyjal Summit" } } }))
        if opts and opts.member then
            assert.is_true(G:Add("team.create", { id = "t2", name = "Alt Run", size = 10, leader = "Gm-Realm" }))
            assert.is_true(G:Add("team.member", { id = "t2", m = c.ns:PlayerKey(), op = "add" }))
        end
        world:Advance(30)
        local night
        for _, ev in ipairs(c.ns.Ledger:Events(today, 7)) do
            if ev.night and ev.team == "t1" then night = ev end
        end
        return c, world, night
    end
    local function shown(c, pattern)
        for _, f in ipairs(c.frames) do
            local text = f.frameType == "FontString" and tostring(f:GetText() or "")
            if text and text:find(pattern) and f:IsVisible() then return f end
        end
    end

    it("shows a guild member on no team the team nights, open to sign up, with Request signup", function()
        local c, world, night = setup()
        local UI = c.ns.UI
        assert.is_not_nil(night)
        assert.is_true(UI.OnNoTeam())
        assert.is_true(UI.OpenNight(night))
        assert.is_true(UI.SeesNight(night))
        assert.are.equal("Open to sign up", UI.OpenNightState(night))
        assert.are.equal(night.id, UI.NextRaid().id)
        c.ns.char.setup = "done"
        UI:ShowPage("overview")
        world:Advance(1)
        assert.is_truthy(shown(c, "^Open to sign up$"))
        assert.is_truthy(shown(c, "Hyjal Summit"))
        UI:ShowPage("calendar")
        world:Advance(1)
        assert.is_truthy(shown(c, "^All teams$"))
        UI:OpenEvent(night)
        world:Advance(1)
        local pressed
        for i = #c.frames, 1, -1 do
            local f = c.frames[i]
            if f.GetText and f:GetText() == "Request signup" and f.scripts and f.scripts.OnClick and f:IsShown() then
                f.scripts.OnClick(f, "LeftButton")
                pressed = true
                break
            end
        end
        assert.is_true(pressed)
        assert.are.equal("Signup requested", UI.OpenNightState(night))
        assert.are.same({}, c.errors)
    end)

    it("keeps a team member on My teams and out of other teams' nights", function()
        local c, world, night = setup({ member = true })
        local UI = c.ns.UI
        assert.is_false(UI.OnNoTeam())
        assert.is_false(UI.OpenNight(night))
        assert.is_false(UI.SeesNight(night))
        c.ns.char.setup = "done"
        UI:ShowPage("calendar")
        world:Advance(1)
        assert.is_truthy(shown(c, "^My teams$"))
        UI:ShowPage("overview")
        world:Advance(1)
        assert.is_nil(shown(c, "^Open to sign up$"))
        assert.are.same({}, c.errors)
    end)

    it("never offers team nights to a player outside the guild", function()
        local c, _, night = setup({ noGuild = true })
        local UI = c.ns.UI
        assert.is_false(UI.OnNoTeam())
        if night then
            assert.is_false(UI.OpenNight(night))
            assert.is_false(UI.SeesNight(night))
        end
        assert.is_nil(UI.NextRaid())
        assert.are.same({}, c.errors)
    end)
end)
