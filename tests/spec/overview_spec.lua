local helpers = require("helpers")

describe("Overview", function()
    local function client(motd)
        local world = helpers.world()
        local c = helpers.client({ name = "Gm", rankIndex = 0, officer = true, skipUI = false, allowMissing = true,
            globals = { GetGuildRosterMOTD = function() return motd or "" end } }, world)
        world:Advance(30)
        return c, world
    end
    local function shown(c, pattern)
        for _, f in ipairs(c.frames) do
            if f.frameType == "FontString" and (f:GetText() or ""):find(pattern) and f:IsVisible() then return f end
        end
    end

    it("shows the Discord invite once: not again under a message of the day that carries it", function()
        local c, world = client("Join us at https://discord.gg/abcDEF")
        assert.is_true(c.ns.Ledger:Add("invite.set", { url = "https://discord.gg/abcDEF" }))
        c.ns.UI:ShowPage("overview")
        world:Advance(1)
        assert.is_nil(shown(c, "^Discord$"))
        local d, w2 = client("Raid at eight")
        assert.is_true(d.ns.Ledger:Add("invite.set", { url = "https://discord.gg/abcDEF" }))
        d.ns.UI:ShowPage("overview")
        w2:Advance(1)
        assert.is_truthy(shown(d, "^Discord$"))
        assert.are.same({}, c.errors)
        assert.are.same({}, d.errors)
    end)

    it("shows the pug raid invite on its own row, even when the guild invite is in the message of the day", function()
        local c, world = client("Join us at https://discord.gg/abcDEF")
        assert.is_true(c.ns.Ledger:Add("invite.set", { url = "https://discord.gg/abcDEF" }))
        assert.is_true(c.ns.Ledger:Add("invite.pug", { url = "https://discord.gg/pugRaid" }))
        c.ns.UI:ShowPage("overview")
        world:Advance(1)
        assert.is_truthy(shown(c, "^Discord$"))
        assert.is_truthy(shown(c, "pugRaid"))
        assert.is_nil(shown(c, "^https://discord.gg/abcDEF$"))
        assert.is_nil(shown(c, "^Pug raids$"))
        local d, w2 = client("Raid at eight")
        assert.is_true(d.ns.Ledger:Add("invite.set", { url = "https://discord.gg/abcDEF" }))
        assert.is_true(d.ns.Ledger:Add("invite.pug", { url = "https://discord.gg/pugRaid" }))
        d.ns.UI:ShowPage("overview")
        w2:Advance(1)
        assert.is_truthy(shown(d, "^Guild$"))
        assert.is_truthy(shown(d, "^Pug raids$"))
        assert.is_truthy(shown(d, "^https://discord.gg/abcDEF$"))
        assert.are.same({}, c.errors)
        assert.are.same({}, d.errors)
    end)

    it("opens with the guild, who is online and the next raid, which opens its event", function()
        local c, world = client("Raid at eight")
        local UI, L = c.ns.UI, c.ns.Ledger
        UI:ShowPage("overview")
        world:Advance(1)
        assert.is_truthy(shown(c, "^No raid planned$"))
        local at = math.floor(L:Now() / 60) * 60 + 2 * L.DAY
        assert.is_true(L:Add("event.create", { id = "e1", name = "Onyxia night", at = at, len = 120 }))
        world:Advance(1)
        local name = shown(c, "^Onyxia night$")
        assert.is_truthy(shown(c, "^Next raid"))
        assert.is_truthy(shown(c, "^%d+ online$"))
        assert.is_nil(shown(c, "^No raid planned$"))
        local opened
        UI.OpenEvent = function(_, ev) opened = ev.id end
        for _, f in ipairs(c.frames) do
            if f.ev and f.ev.id == "e1" and f.status and f:IsVisible() then f.scripts.OnClick(f) end
        end
        assert.is_truthy(name)
        assert.are.equal("e1", opened)
        assert.are.same({}, c.errors)
    end)

    it("names who is online and offers Finish setup after setup was left for later", function()
        local c, world = client()
        c.ns.char.setup = "skipped"
        c.ns.UI:ShowPage("overview")
        world:Advance(1)
        assert.is_truthy(shown(c, "online"))
        assert.is_truthy(shown(c, "^Setup not finished$"))
        c.ns.char.setup = "done"
        c.ns:Fire("LEDGER_UPDATED")
        world:Advance(1)
        assert.is_nil(shown(c, "^Setup not finished$"))
        assert.are.same({}, c.errors)
    end)

    it("sets the message of the day with one secure /gmotd click on Save, and only for those allowed", function()
        local world = helpers.world()
        local off = helpers.client({ name = "Off", rankIndex = 1, officer = true, skipUI = false,
            allowMissing = true }, world)
        local ann = helpers.client({ name = "Ann", rankIndex = 2, skipUI = false, allowMissing = true }, world)
        world:Advance(30)
        world:Guild(off.guild).motd = "Raid at eight"
        ann.ns.UI:ShowPage("overview")
        world:Advance(1)
        assert.is_false(ann.ns.UI._motdEdit:IsShown())
        off.ns.UI:ShowPage("overview")
        world:Advance(1)
        assert.is_true(off.ns.UI._motdEdit:IsShown())
        local box, save = off.ns.UI._motdDialog()
        assert.are.equal("Raid at eight", box:GetText())
        box:SetText("Raid at nine; bring [flasks]")
        save.scripts.OnEnter(save)
        local secure
        for _, f in ipairs(off.frames) do
            if f.template == "SecureActionButtonTemplate" then secure = f end
        end
        assert.is_true(secure:IsShown())
        assert.are.equal("macro", secure:GetAttribute("type"))
        assert.are.equal("/gmotd Raid at nine; bring [flasks]", secure:GetAttribute("macrotext"))
        off:ClickSecure(secure)
        assert.are.equal("Raid at nine; bring [flasks]", world:Guild(off.guild).motd)
        assert.is_false(secure:IsShown())
        save.scripts.OnEnter(save)
        off:StartEncounter()
        assert.is_false(secure:IsShown())
        off:EndEncounter(true)
        assert.are.same({}, off.errors)
        assert.are.same({}, ann.errors)
    end)

    it("keeps the /gmotd macro on one line and inside the game's macro size", function()
        local c = helpers.client({ name = "Gm", rankIndex = 0, officer = true, skipUI = false, allowMissing = true },
            helpers.world())
        local UI = c.ns.UI
        assert.are.equal("/gmotd a b", UI._motdMacro("a\nb"))
        assert.are.equal("/gmotd Raids | Sat 8pm", UI._motdMacro("Raids || Sat 8pm"))
        assert.are.equal("/gmotd ", UI._motdMacro(""))
        assert.are.equal(255, #UI._motdMacro(string.rep("x", 400)))
        local long = UI._motdMacro(string.rep("\195\169", 200))
        assert.is_true(#long <= 255)
        assert.is_nil(long:find("[\192-\255]$"))
    end)
end)
