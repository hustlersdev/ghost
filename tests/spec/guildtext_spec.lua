-- GuildText reads the message of the day and the guild information into rows for the Overview. Officers write
-- these texts however they like, so the specs feed it the styles guilds use and check that anything unrecognised
-- comes through word for word.

local helpers = require("helpers")

describe("GuildText", function()
    local G
    before_each(function()
        G = helpers.client({ login = false }):Load().ns.GuildText
    end)

    it("splits a message of the day on its separators, with links, labels and schedules", function()
        local rows = G.Parse("[https://discord.gg/ZNsBZeSyc] | Raid times: Sat. 6:00p-9:00p | Sun. 6:30p-9:30p "
            .. "SERVER. | Uninstall GuildOS, install Guild Hub: Organize ~ by Vegas.")
        assert.are.same({
            { label = "Discord", text = "discord.gg/ZNsBZeSyc", link = "https://discord.gg/ZNsBZeSyc" },
            { label = "Raid times", text = "Sat. 6:00p-9:00p" },
            { text = "Sun. 6:30p-9:30p SERVER.", cont = true },
            { text = "Uninstall GuildOS, install Guild Hub: Organize ~ by Vegas." },
        }, rows)
    end)

    it("reads the game's doubled pipes the same as single ones", function()
        local rows = G.Parse("Raids Tue || Loot rules in info")
        assert.are.same({ { text = "Raids Tue" }, { text = "Loot rules in info" } }, rows)
    end)

    it("keeps a plain message as one line, word for word", function()
        assert.are.same({ { text = "Welcome home, be nice in chat :)" } },
            G.Parse("  Welcome home, be nice in chat :)  "))
        assert.are.same({}, G.Parse(""))
        assert.are.same({}, G.Parse(nil))
    end)

    it("reads headings, bullets, gaps and dividers in the information", function()
        local rows = G.Parse("== Rules ==\n- Be on time\n* No drama\n\n\n-----\nLOOT\nLoot: MS > OS\n"
            .. "Schedule:\nWednesday 8pm-11pm ST\n")
        assert.are.same({
            { heading = "Rules" },
            { text = "Be on time", bullet = true },
            { text = "No drama", bullet = true },
            { gap = true },
            { heading = "LOOT" },
            { label = "Loot", text = "MS > OS" },
            { heading = "Schedule" },
            { text = "Wednesday 8pm-11pm ST" },
        }, rows)
    end)

    it("keeps a link inside a sentence and names a lone one by its site", function()
        local rows = G.Parse("Apply at https://forms.gle/abc123 please\nwww.warcraftlogs.com/guild/1/\n"
            .. "Logs: <https://example.org/x>")
        assert.are.equal("Apply at https://forms.gle/abc123 please", rows[1].text)
        assert.are.equal("https://forms.gle/abc123", rows[1].link)
        assert.is_nil(rows[1].label)
        assert.are.same({ label = "Warcraft Logs", text = "warcraftlogs.com/guild/1",
            link = "www.warcraftlogs.com/guild/1/" }, rows[2])
        assert.are.same({ label = "Logs", text = "example.org/x", link = "https://example.org/x" }, rows[3])
    end)

    it("leaves times and links out of labels", function()
        local rows = G.Parse("6:30: pull | Very long words that are not a label: here")
        assert.is_nil(rows[1].label)
        assert.is_nil(rows[2].label)
    end)

    it("marks days, times, ranges and clocks, and leaves other words alone", function()
        local mark = function(s) return G.Mark(s, "<", ">") end
        assert.are.equal("<Sat.> <6:00p-9:00p>", mark("Sat. 6:00p-9:00p"))
        assert.are.equal("<Sun.> <6:30p-9:30p SERVER.>", mark("Sun. 6:30p-9:30p SERVER."))
        assert.are.equal("<Tue-Thu> <8 PM to 11 PM EST>", mark("Tue-Thu 8 PM to 11 PM EST"))
        assert.are.equal("Raids <Wednesdays> at <20:00 server time>", mark("Raids Wednesdays at 20:00 server time"))
        assert.are.equal("we sat down in the sun", mark("we sat down in the sun"))
        assert.are.equal("a || b", mark("a | b"))
    end)

    it("names links by their site", function()
        assert.are.equal("Discord", G.LinkName("https://discord.com/invite/abc"))
        assert.are.equal("YouTube", G.LinkName("https://youtu.be/x"))
        assert.are.equal("example.org", G.LinkName("http://www.example.org/a"))
        assert.are.equal("discord.gg/abc", G.Short("https://discord.gg/abc/"))
    end)
    -- The Overview shows the read lines, a link with Copy, and a Formatted / Original switch for the text as the game
    -- holds it.
    it("shows the read lines on the Overview, with Copy on a link and Original for the game's text", function()
        local world = helpers.world()
        local motd = "[https://discord.gg/ZNsBZeSyc] | Raid times: Sat. 6:00p-9:00p | Sun. 6:30p-9:30p SERVER."
        local c = helpers.client({ name = "Gm", rankIndex = 0, skipUI = false, allowMissing = true, globals = {
            GetGuildRosterMOTD = function() return motd end,
            GetGuildInfoText = function() return "== Rules ==\n- Be on time\nLoot: MS > OS" end,
        } }, world)
        world:Advance(30)
        c.ns.UI:ShowPage("overview")
        world:Advance(1)
        local function shown(pattern)
            for _, f in ipairs(c.frames) do
                if f.frameType == "FontString" and f:GetText():find(pattern) and f:IsVisible() then return f end
            end
        end
        local function buttons(text)
            local out = {}
            for _, f in ipairs(c.frames) do
                if f.frameType == "Button" and f.GetText and f:GetText() == text and f:IsVisible() then
                    out[#out + 1] = f
                end
            end
            return out
        end
        assert.is_truthy(shown("^Raid times$"))
        assert.is_truthy(shown("^Discord$"))
        assert.is_truthy(shown("6:30p%-9:30p SERVER%.|r$"))
        assert.is_truthy(shown("^Rules$"))
        assert.are.equal(1, #buttons("Copy"))
        local originals = buttons("Original")
        assert.are.equal(2, #originals)
        -- Its tooltip opens through TipOwner, like every other GHOST tooltip.
        local owner
        c.ns.TipOwner = function(f) owner = f end
        originals[1]:RunScript("OnEnter")
        assert.are.equal(originals[1], owner)
        originals[1].scripts.OnClick(originals[1], "LeftButton")
        assert.is_nil(shown("^Raid times$"))
        assert.is_truthy(shown("^Rules$"))
        local formatted = buttons("Formatted")
        assert.are.equal(2, #formatted)
        formatted[1].scripts.OnClick(formatted[1], "LeftButton")
        assert.is_truthy(shown("^Raid times$"))
        assert.are.same({}, c.errors)
    end)
end)
