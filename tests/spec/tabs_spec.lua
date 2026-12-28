local helpers = require("helpers")

describe("Page tabs", function()
    local function part(h)
        local r = { h = h, w = 36, a = 1, shown = true }
        function r:GetHeight() return self.h end
        function r:SetHeight(v) self.h = v end
        function r:GetWidth() return self.w end
        function r:SetShown(v) self.shown = v end
        function r:SetAlpha(v) self.a = v end
        function r:SetPoint(_, _, _, _, y) self.y = y end
        return r
    end

    local function setup()
        local world = helpers.world()
        local c = helpers.client({ name = "Gm", rankIndex = 0, officer = true, skipUI = false,
            allowMissing = true }, world)
        world:Advance(30)
        c.ns.char.setup = "done"
        c.env.PanelTemplates_SelectTab = function(tab) tab:Disable() end
        c.env.PanelTemplates_DeselectTab = function(tab) tab:Enable() end
        c.env.PanelTemplates_TabResize = function(tab) tab:SetWidth(120) end
        local UI = c.ns.UI
        UI:ShowPage("overview")
        local tabs = {}
        for _, def in ipairs(UI:GetPages()) do
            local tab = def.tab
            tab.Left, tab.Middle, tab.Right = part(32), part(32), part(32)
            tab.LeftActive, tab.MiddleActive, tab.RightActive = part(40), part(40), part(40)
            tab.MiddleHighlight, tab.Text = part(32), part(0)
            tabs[def.key] = tab
        end
        UI:LayoutTabs()
        return c, UI, tabs
    end

    local function height(tab) return tab.Middle.h end

    it("shows every page the player may open in one row, with no folders", function()
        local c, UI, tabs = setup()
        for _, def in ipairs(UI:GetPages()) do
            assert.are.equal(UI:IsPageVisible(def), tabs[def.key]:IsShown() and true or false, def.key)
        end
        local keys = {}
        for _, def in ipairs(UI:GetPages()) do keys[#keys + 1] = def.key end
        assert.are.same({ "overview", "roster", "officers", "teams" }, { unpack(keys, 1, 4) })
        assert.are.same({}, c.errors)
    end)

    it("passes the raise from the last page to the next through each tab between", function()
        local c, UI, tabs = setup()
        assert.are.equal(40, height(tabs.overview))
        UI:ShowPage("teams")
        assert.are.equal(40, height(tabs.overview))
        assert.are.equal(32, height(tabs.teams))
        local path = { "overview", "roster", "officers", "teams" }
        local peak, peakAt = {}, {}
        for step = 1, 200 do
            UI._stepTabs(nil, 0.005)
            local up = 0
            for _, key in ipairs(path) do
                local h = height(tabs[key])
                if h > 32 then up = up + 1 end
                if h > (peak[key] or 0) then peak[key], peakAt[key] = h, step end
            end
            assert.is_true(up >= 1 and up <= 2)
            assert.is_false(tabs.roster.MiddleActive.shown)
            assert.are.equal(32, height(tabs.calendar))
        end
        assert.is_true(peak.roster > 38 and peak.officers > 38)
        assert.is_true(peakAt.roster < peakAt.officers and peakAt.officers < peakAt.teams)
        assert.are.same({ 32, 32, 32, 40 }, { height(tabs.overview), height(tabs.roster),
            height(tabs.officers), height(tabs.teams) })
        assert.is_true(tabs.teams.MiddleActive.shown)
        assert.is_false(tabs.teams.Middle.shown)
        assert.is_false(tabs.overview.MiddleActive.shown)
        assert.are.equal(-3, tabs.teams.Text.y)
        assert.are.equal(2, tabs.overview.Text.y)
        assert.are.same({}, c.errors)
    end)

    it("turns round from where it is when another page is picked on the way", function()
        local c, UI, tabs = setup()
        UI:ShowPage("bank")
        for _ = 1, 20 do UI._stepTabs(nil, 0.01) end
        local before = {}
        for key, tab in pairs(tabs) do before[key] = height(tab) end
        UI:ShowPage("roster")
        for key, tab in pairs(tabs) do assert.are.equal(before[key], height(tab), key) end
        for _ = 1, 100 do UI._stepTabs(nil, 0.01) end
        for key, tab in pairs(tabs) do assert.are.equal(key == "roster" and 40 or 32, height(tab), key) end
        assert.are.same({}, c.errors)
    end)

    it("switches at once when animations are off", function()
        local c, UI, tabs = setup()
        UI.Animate = function() return false end
        UI:ShowPage("bank")
        assert.are.equal(40, height(tabs.bank))
        assert.are.equal(32, height(tabs.overview))
        assert.are.same({}, c.errors)
    end)

    it("keeps a live page's tab lit and clickable during and after a switch", function()
        local c, UI, tabs = setup()
        UI:ShowPage("roster")
        UI:SetTabLive("games", true)
        UI._stepTabs(nil, 0.05)
        assert.are.equal(40, height(tabs.games))
        assert.is_true(tabs.games:IsEnabled())
        for _ = 1, 100 do UI._stepTabs(nil, 0.01) end
        assert.are.equal(40, height(tabs.games))
        UI:SetTabLive("games", false)
        assert.are.equal(32, height(tabs.games))
        assert.are.same({}, c.errors)
    end)

    it("narrows the tabs to fit the window before the window has to widen", function()
        local c, UI, tabs = setup()
        local shown = 0
        local function total()
            local sum = 0
            shown = 0
            for _, tab in pairs(tabs) do
                if tab:IsShown() then sum, shown = sum + tab:GetWidth(), shown + 1 end
            end
            return sum + 46 + UI.TAB_GAP * shown
        end
        UI.frame:SetWidth(1200)
        UI:LayoutTabs()
        assert.is_true(total() <= 1200.01)
        assert.is_true(tabs.bank:GetWidth() < 120)
        UI.frame:SetWidth(3000)
        UI:LayoutTabs()
        assert.are.equal(120, tabs.bank:GetWidth())
        assert.are.same({}, c.errors)
    end)
end)
