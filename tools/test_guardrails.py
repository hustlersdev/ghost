import unittest

import guardrails as g

TOC = "## Interface: 16001\n## Title: GHOST\n## Version: 0.1.0-alpha.6\n"
SETTINGS = ('UI:AddSetting("about", "Credits", { kind = "text", label = "Font", value = "EUI Highway" })\n'
            'local CHANGE_TYPES = { { "Added", "Good" }, { "Fixed", "Mid" } }\n'
            'local CHANGE_AREAS = { "Roster", "Sync" }\n'
            'local CHANGES = {\n    { v = "0.1.0-alpha.6", { "Added", "Roster", "Zone column" } },\n}\n')


def repo(extra=None, tags=(), eol=None, drop=()):
    files = {"addon/GHOST/GHOST.toc": TOC, "addon/GHOST/UI/Settings.lua": SETTINGS, "README.md": "GHOST\n"}
    files.update(extra or {})
    for p in drop:
        files.pop(p)
    return g.Fake(files, tags, eol)


class Clean(unittest.TestCase):
    def test_a_clean_repository_passes(self):
        self.assertEqual([], g.run(repo()))


class DesignNotes(unittest.TestCase):
    def test_notes_and_handoffs_fail_wherever_they_are(self):
        for path in ["internal/design/design.md", "docs/HANDOFF.md", "AGENTS.md", "CLAUDE.md", "docs/decisions.md",
                     "internal/design/mockups/window.html", "tools/Handoff-2026.txt"]:
            self.assertTrue(g.check_design_notes(repo({path: "x"})), path)

    def test_ordinary_files_pass(self):
        self.assertEqual([], g.check_design_notes(repo({"addon/GHOST/UI/Scratchpad.lua": "x",
                                                        "docs/brand/ghost-logo.svg": "x"})))


class Layout(unittest.TestCase):
    def test_a_new_top_level_folder_fails(self):
        self.assertTrue(g.check_layout(repo({"bot/index.js": "x"})))
        self.assertTrue(g.check_layout(repo({"server/main.go": "x"})))

    def test_the_companion_folder_is_agreed(self):
        self.assertEqual([], g.check_layout(repo({"companion/go.mod": "x"})))

    def test_only_the_addon_and_its_zip_sit_under_addon(self):
        self.assertTrue(g.check_layout(repo({"addon/GHOSTProbe/x.lua": "x"})))
        self.assertEqual([], g.check_layout(repo({"addon/GHOST.zip": ""})))


class Archives(unittest.TestCase):
    def test_a_probe_zip_fails_and_the_release_zip_passes(self):
        self.assertTrue(g.check_archives(repo({"tools/probe/GHOSTProbe.zip": ""})))
        self.assertEqual([], g.check_archives(repo({"addon/GHOST.zip": ""})))


class LineEndings(unittest.TestCase):
    def test_crlf_in_the_index_fails(self):
        r = repo()
        r.eol["README.md"] = "i/crlf"
        self.assertTrue(g.check_line_endings(r))
        r.eol["README.md"] = "i/mixed"
        self.assertTrue(g.check_line_endings(r))


class Encoding(unittest.TestCase):
    def test_text_encoded_twice_fails(self):
        dash = "\u2013".encode("utf-8").decode("cp1252")
        self.assertTrue(g.check_encoding(repo({"addon/GHOST/UI/Roster.lua": f'local DASH = "{dash}"\n'})))
        twice = dash.encode("utf-8").decode("cp1252", errors="replace")
        self.assertTrue(g.check_encoding(repo({"addon/GHOST/UI/Roster.lua": f'local DASH = "{twice}"\n'})))
        self.assertTrue(g.check_encoding(repo({"README.md": "caf\u00c3\u00a9\n"})))

    def test_bytes_that_are_not_utf8_fail(self):
        self.assertTrue(g.check_encoding(repo({"README.md": "bad \ufffd byte\n"})))

    def test_real_utf8_passes(self):
        text = 'local DASH = "\u2013"\n-- Set as alt of\u2026, caf\u00e9, \u00c9clair, \u00a9 2026\n'
        self.assertEqual([], g.check_encoding(repo({"addon/GHOST/UI/Roster.lua": text})))


class Fonts(unittest.TestCase):
    FONT = "addon/GHOST/Media/Fonts/Highway.ttf"

    def test_a_font_with_licence_and_credit_passes(self):
        self.assertEqual([], g.check_fonts(repo({self.FONT: "", "addon/GHOST/Media/Fonts/LICENSE.txt": ""})))

    def test_a_font_without_licence_fails(self):
        self.assertTrue(g.check_fonts(repo({self.FONT: ""})))

    def test_a_font_without_credit_fails(self):
        r = repo({self.FONT: "", "addon/GHOST/Media/Fonts/LICENSE.txt": "",
                  "addon/GHOST/UI/Settings.lua": "local CHANGES = {}\n"})
        self.assertTrue(g.check_fonts(r))

    def test_expressway_never_ships(self):
        r = repo({"addon/GHOST/Media/Fonts/Expressway.ttf": "", "addon/GHOST/Media/Fonts/LICENSE.txt": ""})
        self.assertTrue(any("commercial" in p for p in g.check_fonts(r)))


class Version(unittest.TestCase):
    def toc(self, version):
        return repo({"addon/GHOST/GHOST.toc": TOC.replace("0.1.0-alpha.6", version),
                     "addon/GHOST/UI/Settings.lua": SETTINGS.replace("0.1.0-alpha.6", version)})

    def test_versions(self):
        self.assertEqual([], g.check_version(self.toc("0.1.0-alpha.6")))
        self.assertEqual([], g.check_version(self.toc("1.0.0")))
        self.assertEqual([], g.check_version(self.toc("0.9.0-beta.2")))
        self.assertTrue(g.check_version(self.toc("0.9.0-rc.1")))
        self.assertEqual([], g.check_version(self.toc("0.9.0")))
        self.assertTrue(g.check_version(self.toc("v0.1.0-alpha.6")))
        self.assertTrue(g.check_version(self.toc("0.1-alpha.6")))

    def test_the_changelog_leads_with_the_toc_version(self):
        r = repo({"addon/GHOST/UI/Settings.lua": SETTINGS.replace("0.1.0-alpha.6", "0.1.0-alpha.5")})
        self.assertTrue(g.check_version(r))

    def test_tags_have_no_leading_v(self):
        self.assertEqual([], g.check_version(repo(tags=["0.1.0-alpha.6"])))
        self.assertTrue(g.check_version(repo(tags=["v0.1.0-alpha.6"])))


class Changelog(unittest.TestCase):
    def check(self, line):
        return g.check_changelog(repo({"addon/GHOST/UI/Settings.lua": SETTINGS.replace(
            '{ "Added", "Roster", "Zone column" }', line)}))

    def test_a_typed_and_categorised_line_passes(self):
        self.assertEqual([], self.check('{ "Fixed", "Sync", "Slow catch-up" }'))

    def test_an_unknown_type_or_category_fails(self):
        self.assertTrue(self.check('{ "Tweaked", "Sync", "Slow catch-up" }'))
        self.assertTrue(self.check('{ "Fixed", "Lobby", "Slow catch-up" }'))

    def test_a_line_without_a_category_fails(self):
        self.assertTrue(self.check('{ "Fixed", "Slow catch-up" }'))

    def test_the_old_lists_fail(self):
        self.assertTrue(self.check('added = { "Zone column" }'))

    def test_missing_lists_fail(self):
        r = repo({"addon/GHOST/UI/Settings.lua": SETTINGS.replace("CHANGE_AREAS", "AREAS")})
        self.assertTrue(g.check_changelog(r))


class Channels(unittest.TestCase):
    COMM = ('Comm.PUBLIC = { LFG = true }\nComm.GROUP = {\n    ROLL_START = true, SR_PICK = true,\n}\n'
            'if not self:Allowed(msgType, channel) then end\nif not self:Allowed(envelope.t, channel) then end\n')

    def lua(self, code, comm=None):
        return g.check_channels(repo({"addon/GHOST/Sync/Comm.lua": comm or self.COMM,
                                      "addon/GHOST/Data/Thing.lua": code}))

    def test_guild_data_on_a_group_channel_fails(self):
        self.assertTrue(self.lua('ns.Comm:Send("LEDGER", d, ch, nil, "ALERT")\n'))
        self.assertTrue(self.lua('ns.Comm:Send("REPORT", d, "RAID")\n'))

    def test_cleared_types_and_guild_sends_pass(self):
        self.assertEqual([], self.lua('ns.Comm:Send("SR_PICK", d, ch)\nns.Comm:Send("LFG", d, "CHANNEL", id)\n'
                                      'ns.Comm:Send("LEDGER", d, "GUILD")\nns.Comm:Send("SYNC", d, "WHISPER", who)\n'))

    def test_a_comm_that_skips_the_check_fails(self):
        self.assertTrue(self.lua("", comm="Comm.GROUP = {}\n"))


class Sublevels(unittest.TestCase):
    def lua(self, code):
        return g.check_sublevels(repo({"addon/GHOST/UI/Thing.lua": code}))

    def test_a_sublevel_outside_the_range_fails(self):
        self.assertTrue(self.lua('local t = f:CreateTexture(nil, "BACKGROUND", nil, 8)\n'))
        self.assertTrue(self.lua('t:SetDrawLayer("ARTWORK", -9)\n'))

    def test_sublevels_in_range_pass(self):
        self.assertEqual([], self.lua('f:CreateTexture(nil, "BACKGROUND", nil, -8)\nf:CreateTexture(nil, "BORDER", nil, 7)\n'
                                      't:SetDrawLayer("ARTWORK", 3)\nf:CreateTexture(nil, "ARTWORK")\n'))


class Dropdowns(unittest.TestCase):
    def lua(self, code):
        return g.check_dropdowns(repo({"addon/GHOST/UI/Thing.lua": code}))

    def test_a_long_fixed_dropdown_fails(self):
        self.assertTrue(self.lua('local d = UI:Dropdown(nil, 120, function()\n    local out = {}\n'
                                 '    for m = 0, 23 * 60 + 45, 15 do out[#out + 1] = { m, m } end\n'))
        self.assertTrue(self.lua('local function startChoices()\n    for m = 12 * 60, 23 * 60 + 45, 15 do end\n'))

    def test_short_lists_and_other_loops_pass(self):
        self.assertEqual([], self.lua('local d = UI:Dropdown(nil, 120, function()\n    for h = 1, 12 do end\n'))
        self.assertEqual([], self.lua('local function build()\n    for i = 1, 200 do end\n'))
        self.assertEqual([], self.lua('local d = UI:Dropdown(nil, 1, function()\n    for i = 1, #list do end\n'))


class MenuFonts(unittest.TestCase):
    def lua(self, code):
        return g.check_menu_fonts(repo({"addon/GHOST/UI/Thing.lua": code}))

    def test_fonts_in_a_menu_initializer_fail(self):
        self.assertTrue(self.lua('b:AddInitializer(function(button)\n    UI:ApplyFonts(button)\nend)\n'))
        self.assertTrue(self.lua('b:AddInitializer(function(button)\n    button.fontString:SetFont(f, 12)\nend)\n'))

    def test_other_initializers_and_fonts_pass(self):
        self.assertEqual([], self.lua('b:AddInitializer(function(button)\n    button:SetWidth(90)\nend)\n'))
        self.assertEqual([], self.lua('UI:ApplyFonts(frame)\n'))


class FontObjects(unittest.TestCase):
    def lua(self, code):
        return g.check_font_objects(repo({"addon/GHOST/UI/Thing.lua": code}))

    def test_game_fonts_and_bare_template_frames_fail(self):
        self.assertTrue(self.lua('local fs = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")\n'))
        self.assertTrue(self.lua('box:SetFontObject("ChatFontNormal")\n'))
        self.assertTrue(self.lua('local cb = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")\n'))

    def test_ghost_fonts_and_adopted_frames_pass(self):
        self.assertEqual([], self.lua('local fs = row:CreateFontString(nil, "ARTWORK", UI.Font("GameFontHighlight"))\n'
                                      'box:SetFontObject(UI.Font("ChatFontNormal"))\n'
                                      'local c = UI.Adopt(CreateFrame("CheckButton", nil, f,\n'
                                      '    "UICheckButtonTemplate"))\n'
                                      'local s = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")\n'))


class KindLabel(unittest.TestCase):
    def lua(self, code):
        return g.check_kind_label(repo({"addon/GHOST/UI/Thing.lua": code}))

    def test_a_kind_column_fails(self):
        self.assertTrue(self.lua('local COLS = { { "Date", 58 }, { "Kind", 76 } }\n'))
        self.assertTrue(self.lua("form:AddRow('Kind', seg)\n"))

    def test_other_uses_pass(self):
        self.assertEqual([], self.lua('local kind = "pot"\nform:AddRow("Game", seg)\n'))


class ScrollBars(unittest.TestCase):
    def lua(self, code):
        return g.check_scroll_bars(repo({"addon/GHOST/UI/Thing.lua": code}))

    def test_a_bare_scroll_frame_fails(self):
        self.assertTrue(self.lua('local s = CreateFrame("ScrollFrame", nil, p, "UIPanelScrollFrameTemplate")\n'))
        self.assertTrue(self.lua('ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)\n'))

    def test_scroll_frames_through_autobar_pass(self):
        self.assertEqual([], self.lua('local s = CreateFrame("ScrollFrame", nil, p, "UIPanelScrollFrameTemplate")\n'
                                      'UI.AutoBar(s)\n'))
        self.assertEqual([], self.lua('ScrollUtil.InitScrollBoxListWithScrollBar(box, bar, view)\n'
                                      'UI.ListBar(box, bar, 20)\n'))


class Tooltips(unittest.TestCase):
    def lua(self, code, path="addon/GHOST/UI/Thing.lua"):
        return g.check_tooltips(repo({path: code}))

    def test_an_anchor_of_its_own_fails(self):
        self.assertTrue(self.lua('GameTooltip:SetOwner(self, "ANCHOR_RIGHT")\n'))
        self.assertTrue(self.lua('tip:SetOwner(row, "ANCHOR_CURSOR")\n'))

    def test_tipowner_and_core_pass(self):
        self.assertEqual([], self.lua('ns.TipOwner(self)\nlocal s = "SetOwner(x)"\n'))
        self.assertEqual([], self.lua('GameTooltip:SetOwner(owner, "ANCHOR_CURSOR_RIGHT", 16, 0)\n',
                                      "addon/GHOST/Core.lua"))


class Raids(unittest.TestCase):
    def lua(self, code):
        return g.check_raids(repo({"addon/GHOST/UI/Thing.lua": code}))

    def test_a_classic_raid_fails(self):
        self.assertTrue(self.lua('local r = "Molten Core"\n'))
        self.assertTrue(self.lua('-- the Blackwing Lair banner\n'))

    def test_forever_raids_pass(self):
        self.assertEqual([], self.lua('local R = { "Barrow Deeps", "Hyjal Summit", "Onyxia\'s Lair" }\n'))


class GuildText(unittest.TestCase):
    def lua(self, code):
        return g.check_guild_text(repo({"addon/GHOST/UI/Thing.lua": code}))

    def test_a_setter_call_fails(self):
        self.assertTrue(self.lua('GuildSetMOTD(text)\n'))
        self.assertTrue(self.lua('C_GuildInfo.SetMOTD(text)\n'))
        self.assertTrue(self.lua('SetGuildInfoText(text)\n'))

    def test_reading_and_a_shim_pass(self):
        self.assertEqual([], self.lua('ns.GuildSetMOTD = _G.GuildSetMOTD\nlocal m = GetGuildRosterMOTD()\n'
                                      '-- GuildSetMOTD(x) is blocked\n'))


class Events(unittest.TestCase):
    def lua(self, code, path="addon/GHOST/UI/Thing.lua"):
        return g.check_events(repo({path: code}))

    def test_a_raw_register_fails(self):
        self.assertTrue(self.lua('local f = CreateFrame("Frame")\nf:RegisterEvent("CRAFT_SHOW")\n'))
        self.assertTrue(self.lua('f.RegisterUnitEvent(f, "UNIT_AURA", "player")\n'))

    def test_ns_on_comments_core_and_libraries_pass(self):
        self.assertEqual([], self.lua('ns:On("TRADE_SKILL_SHOW", fn) -- not f:RegisterEvent("X")\n'))
        self.assertEqual([], self.lua('f:RegisterEvent("X")\n', "addon/GHOST/Core.lua"))
        self.assertEqual([], self.lua('f:RegisterEvent("X")\n', "addon/GHOST/Libs/Lib/Lib.lua"))

    def test_an_approved_exception_passes_and_one_without_reason_fails(self):
        self.assertEqual([], self.lua('f:RegisterEvent("X") -- guardrails-allow: events by Owner: secure hook\n'))
        self.assertTrue(self.lua('f:RegisterEvent("X") -- guardrails-allow: events by Owner:\n'))
        self.assertTrue(self.lua('f:RegisterEvent("X") -- guardrails-allow: wording by Owner: wrong key\n'))


class Wording(unittest.TestCase):
    def lua(self, code):
        return g.check_wording(repo({"addon/GHOST/UI/Thing.lua": code}))

    def test_you_in_a_string_fails(self):
        self.assertTrue(self.lua('ns:Print("You are now away")\n'))
        self.assertTrue(self.lua("local t = 'Set your role'\n"))
        self.assertTrue(self.lua('local t = [[Are you sure]]\n'))

    def test_comments_and_other_words_pass(self):
        self.assertEqual([], self.lua('-- the player says "you" here\nlocal t = "Youth · Young"\n'))
        self.assertEqual([], self.lua('--[[ long "you" comment ]]\nlocal t = "Away · 2 days"\n'))
        self.assertEqual([], self.lua('local t = "a \\" you" -- guardrails-allow: wording by Owner: game text\n'))


class SpacerDot(unittest.TestCase):
    def lua(self, code):
        return g.check_spacer_dot(repo({"addon/GHOST/UI/Thing.lua": code}))

    def test_a_middle_dot_in_a_string_fails(self):
        self.assertTrue(self.lua('local t = "Away \u00b7 2 days"\n'))

    def test_comments_and_the_tagged_footer_pass(self):
        self.assertEqual([], self.lua('-- a \u00b7 b\nlocal t = "Away, 2 days"\n'))
        tagged = 't:SetText(a .. " \u00b7 " .. b) -- guardrails-allow: spacer-dot by Owner: footer\n'
        self.assertEqual([], self.lua(tagged))


class Style(unittest.TestCase):
    PAGE = "addon/GHOST/UI/Thing.lua"

    def check(self, code, baseline=None):
        files = {self.PAGE: code}
        if baseline is not None:
            files["tools/style_baseline.json"] = baseline
        return g.check_style(repo(files))

    def test_a_page_may_not_set_colours_fonts_or_borders_of_its_own(self):
        self.assertTrue(self.check("fs:SetTextColor(0.6, 0.6, 0.6)\n"))
        self.assertTrue(self.check('local t = "|cff808080Offline|r"\n'))
        self.assertTrue(self.check("tex:SetColorTexture(0, 0, 0, 0.4)\n"))
        self.assertTrue(self.check('fs:SetFont("Fonts\\\\ARIALN.TTF", 12)\n'))
        self.assertTrue(self.check('local f = CreateFrame("Frame", nil, p, "BackdropTemplate")\n'))

    def test_colours_from_the_style_module_pass(self):
        self.assertEqual([], self.check('UI.Tint(fs, "dim")\nfs:SetTextColor(c[1], c[2], c[3])\n'
                                        'local t = UI.Hex("muted") .. "Offline|r"\n'))

    def test_the_style_module_itself_passes(self):
        self.assertEqual([], g.check_style(repo({"addon/GHOST/UI/Widgets.lua": "fs:SetTextColor(1, 1, 1)\n"})))

    def test_the_baseline_allows_old_lines_but_not_new_ones(self):
        base = '{"addon/GHOST/UI/Thing.lua": {"colour": 1}}'
        self.assertEqual([], self.check("fs:SetTextColor(1, 1, 1)\n", base))
        self.assertTrue(self.check("fs:SetTextColor(1, 1, 1)\nfs:SetTextColor(1, 0, 0)\n", base))

    def test_an_approved_exception_passes(self):
        self.assertEqual([], self.check("fs:SetTextColor(1, 0, 0) -- guardrails-allow: style by Owner: game red\n"))


class Handoffs(unittest.TestCase):
    GOOD = ("# Session 205 handoff, 2026-12-09\n\n## Summary\n\n" + "word " * 40 + "\n\n"
            "Topics: guardrails, settings\nTranscript: session titled '205 | x'\n\n## State\n\n- a\n")

    def check(self, text):
        return g.check_handoffs(repo({"__handoffs__": {"205-handoff.md": text}}))

    def test_a_handoff_with_a_summary_passes(self):
        self.assertEqual([], self.check(self.GOOD))

    def test_a_missing_or_late_summary_fails(self):
        self.assertTrue(self.check(self.GOOD.replace("## Summary", "## Notes")))
        self.assertTrue(self.check("# Session 205 handoff\n\n## State\n\n## Summary\n"))

    def test_a_summary_too_short_or_too_long_fails(self):
        self.assertTrue(self.check(self.GOOD.replace("word " * 40, "word " * 5)))
        self.assertTrue(self.check(self.GOOD.replace("word " * 40, "word " * 200)))

    def test_topics_transcript_and_title_are_needed(self):
        self.assertTrue(self.check(self.GOOD.replace("Topics:", "Subjects:")))
        self.assertTrue(self.check(self.GOOD.replace("Transcript:", "Log:")))
        self.assertTrue(self.check(self.GOOD.replace("# Session 205 handoff", "# Handoff")))


class ActionsPinned(unittest.TestCase):
    def wf(self, uses):
        return g.check_actions_pinned(repo({".github/workflows/ci.yml": f"steps:\n      - uses: {uses}\n"}))

    def test_pins(self):
        self.assertEqual([], self.wf("actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1"))
        self.assertTrue(self.wf("actions/checkout@v4"))
        self.assertEqual([], self.wf("./.github/actions/local"))


class Comments(unittest.TestCase):
    def check(self, path, code):
        return g.check_comments(repo({path: code}))

    def test_lua_comments_fail(self):
        self.assertTrue(self.check("addon/GHOST/Core.lua", "-- why\nlocal x = 1\n"))
        self.assertTrue(self.check("addon/GHOST/Core.lua", "local x = 1 -- why\n"))
        self.assertTrue(self.check("tests/spec/a_spec.lua", "--[[ why ]]\nlocal x = 1\n"))

    def test_lua_directives_and_strings_pass(self):
        self.assertEqual([], self.check("addon/GHOST/Core.lua", 'local s = "a -- b"\nlocal t = [[--x]]\n'))
        self.assertEqual([], self.check("addon/GHOST/Core.lua", "if x then end -- luacheck: ignore 542\n"))
        self.assertEqual([], self.check("addon/GHOST/Core.lua", 'f("you") -- guardrails-allow: wording by Parker: x\n'))

    def test_libraries_keep_their_comments(self):
        self.assertEqual([], self.check("addon/GHOST/Libs/LibStub/LibStub.lua", "-- LibStub licence\n"))

    def test_other_languages(self):
        self.assertTrue(self.check("companion/app/app.go", "package app\n\n// Run starts\nfunc Run() {}\n"))
        self.assertTrue(self.check("companion/app/app.go", "package app\n/* x */\n"))
        self.assertEqual([], self.check("companion/app/app.go", '//go:build windows\n\npackage app\nvar u = "http://x"\n'))
        self.assertTrue(self.check("tools/guardrails.py", "# why\nx = 1\n"))
        self.assertTrue(self.check(".github/workflows/ci.yml", "# why\non: push\n"))
        self.assertEqual([], self.check("tools/hooks/pre-commit", "#!/bin/sh\nexit 0\n"))



class ApiList(unittest.TestCase):
    NAMES = ('ns.API_MEMBERS = {\n    "C_Timer.After",\n}\n\n'
             'ns.API_EVENTS = {\n    "PLAYER_LOGIN", "GUILDBANKLOG_UPDATE",\n}\n')

    def check(self, code, names=None):
        return g.check_api_list(repo({"addon/GHOST/ApiNames.lua": names or self.NAMES,
                                      "addon/GHOST/Data/X.lua": code}))

    USED = ('C_Timer.After(1, fn)\nns:On("PLAYER_LOGIN", fn)\n'
            'for _, e in ipairs({ "GUILDBANKLOG_UPDATE" }) do\n    ns:On(e, fn)\nend\n')

    def test_listed_calls_and_events_pass(self):
        self.assertEqual([], self.check(self.USED))

    def test_an_unlisted_function_fails(self):
        problems = self.check(self.USED + "C_GuildInfo.GetMOTD()\n")
        self.assertEqual(1, len(problems))
        self.assertIn("C_GuildInfo.GetMOTD", problems[0])

    def test_a_function_reached_through_g_counts(self):
        self.assertTrue(self.check(self.USED + "local f = _G.C_UI and _G.C_UI.Reload\n"))

    def test_an_unlisted_event_fails_direct_or_in_a_loop(self):
        self.assertTrue(self.check(self.USED + 'ns:On("GUILD_MOTD", fn)\n'))
        loop = 'for _, e in ipairs({ "CHAT_MSG_RAID",\n    "CHAT_MSG_PARTY" }) do\n    ns:On(e, fn)\nend\n'
        self.assertEqual(2, len(self.check(self.USED + loop)))

    def test_strings_outside_event_code_are_ignored(self):
        code = self.USED + 'local s = "LOOT_ITEM_SELF"\nfor _, k in ipairs({ "ERR_TRADE_COMPLETE" }) do print(k) end\n'
        self.assertEqual([], self.check(code))

    def test_a_listed_name_nothing_uses_fails(self):
        problems = self.check('ns:On("PLAYER_LOGIN", fn)\nns:On("GUILDBANKLOG_UPDATE", fn)\n')
        self.assertEqual(1, len(problems))
        self.assertIn("no longer uses", problems[0])

    def test_libs_are_not_scanned(self):
        files = {"addon/GHOST/ApiNames.lua": self.NAMES, "addon/GHOST/Data/X.lua": self.USED,
                 "addon/GHOST/Libs/L/L.lua": "C_BattleNet.SendGameData()\n"}
        self.assertEqual([], g.check_api_list(repo(files)))


class Identities(unittest.TestCase):
    def test_placeholder_identities_fail(self):
        self.assertTrue(g.identity_problems("abc1234\tc <c@x>\tc <c@x>"))
        self.assertTrue(g.identity_problems("abc1234\tClaude <noreply@anthropic.com>\tc <c@x>"))

    def test_real_identities_pass(self):
        line = "abc1234\tClaude <noreply@anthropic.com>\tvStimmel <49006626+vStimmel@users.noreply.github.com>"
        self.assertEqual([], g.identity_problems(line))


class NameLinks(unittest.TestCase):
    def lua(self, code, path="addon/GHOST/UI/Thing.lua"):
        return g.check_name_links(repo({path: code}))

    def test_plain_name_on_screen_fails(self):
        self.assertTrue(self.lua('row.name:SetText(UI.MemberName(key))\n'))
        self.assertTrue(self.lua('form:AddRow("Name", UI:Text(form, "GameFontHighlight", UI.MemberName(k)))\n'))
        self.assertTrue(self.lua('rows[#rows + 1] = { "Alt of", UI.MemberName(main) }\n'))

    def test_links_tooltips_and_lookups_pass(self):
        self.assertEqual([], self.lua('row.name:SetText(UI.ColoredName(key))\n'))
        self.assertEqual([], self.lua('GameTooltip:SetText(UI.MemberName(key), 1, 1, 1)\n'))
        self.assertEqual([], self.lua('table.sort(keys, function(a, b) return UI.MemberName(a) < UI.MemberName(b) end)\n'))
        self.assertEqual([], self.lua('row.name:SetText(UI.MemberName(key))\n', "addon/GHOST/Data/Thing.lua"))


if __name__ == "__main__":
    unittest.main()
