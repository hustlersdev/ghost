#!/usr/bin/env python3
import re
import subprocess
import sys
from pathlib import PurePosixPath

ADDON = "addon/GHOST/"
TOC = ADDON + "GHOST.toc"
FONTS = ADDON + "Media/Fonts/"
SETTINGS = ADDON + "UI/Settings.lua"

TOP_LEVEL = {".github", ".gitattributes", ".gitignore", ".luacheckrc", ".pkgmeta", "LICENSE", "README.md", "addon",
             "companion", "docs", "tests", "tools"}
ADDON_LEVEL = {"addon/GHOST", "addon/GHOST.zip"}
ARCHIVES_ALLOWED = {"addon/GHOST.zip"}

NOTE_PATTERNS = [r"(^|/)internal/", r"(^|/)reference/", r"(^|/)mockups?/", r"(^|/)agents\.md$", r"(^|/)claude\.md$",
                 r"(^|/)\.claude/", r"handoff", r"decisions?\.md$", r"(^|/)design\.md$", r"(^|/)notes?/"]

VERSION = re.compile(r"^(\d+)\.(\d+)\.(\d+)(?:-(alpha|beta)\.(\d+))?$")
ALLOW = re.compile(r"guardrails-allow:\s*([a-z-]+)\s+by\s+([^:]+?)\s*:\s*(\S.*)$")
YOU = re.compile(r"\b(you|your|yours|yourself|you're|you've|you'll)\b", re.IGNORECASE)
REGISTER = re.compile(r"[:.]\s*Register(Unit)?Event\s*\(")
USES = re.compile(r"^\s*-?\s*uses:\s*(\S+)")


class Repo:

    def __init__(self, root="."):
        self.root = root
        out = self.git("ls-files", "-z", "--eol")
        self.paths, self.eol = [], {}
        for entry in out.split("\0"):
            if not entry:
                continue
            info, path = entry.split("\t", 1)
            self.paths.append(path)
            self.eol[path] = info.split()[0]
        self.cache = None

    def git(self, *args):
        return subprocess.run(["git", *args], cwd=self.root, capture_output=True, check=True,
                              text=True, encoding="utf-8", errors="replace").stdout

    def load(self):
        self.cache = {}
        blobs = {}
        for entry in self.git("ls-files", "-s", "-z").split("\0"):
            if entry:
                info, path = entry.split("\t", 1)
                if self.eol.get(path) != "i/-text":
                    blobs[path] = info.split()[1]
        order = list(blobs)
        raw = subprocess.run(["git", "cat-file", "--batch"], cwd=self.root, capture_output=True, check=True,
                             input="".join(blobs[p] + "\n" for p in order).encode()).stdout
        at = 0
        for path in order:
            header_end = raw.index(b"\n", at)
            size = int(raw[at:header_end].split()[2])
            body = raw[header_end + 1:header_end + 1 + size]
            self.cache[path] = body.decode("utf-8", errors="replace").replace("\r\n", "\n")
            at = header_end + 1 + size + 1

    def text(self, path):
        if self.cache is None:
            self.load()
        return self.cache.get(path)

    def tags(self):
        return [t for t in self.git("tag", "--list").splitlines() if t]

    def handoffs(self):
        import glob
        import os
        out = {}
        for path in glob.glob(os.path.join(self.root, HANDOFFS, "[0-9]*-handoff.md")):
            with open(path, encoding="utf-8", errors="replace") as f:
                out[os.path.basename(path)] = f.read()
        return out


class Fake:

    def __init__(self, files, tags=(), eol=None):
        self.files = dict(files)
        self.paths = list(self.files)
        self.eol = eol or {p: "i/lf" for p in self.paths}
        self._tags = list(tags)

    def text(self, path):
        return self.files.get(path)

    def tags(self):
        return self._tags

    def handoffs(self):
        return self.files.get("__handoffs__", {})


def allowed(line, key):
    m = ALLOW.search(line)
    return bool(m and m.group(1) == key and m.group(2).strip() and m.group(3).strip())


def lua_lines(source):
    i, n, line = 0, len(source), 1
    code, strings = [], {}
    lines = source.split("\n")

    def long_bracket(at):
        m = re.match(r"\[(=*)\[", source[at:])
        return m and len(m.group(1))

    while i < n:
        c = source[i]
        if c == "\n":
            line += 1
            i += 1
            continue
        if source.startswith("--", i):
            level = long_bracket(i + 2)
            if level is not None and level is not False:
                end = source.find("]" + "=" * level + "]", i)
                end = n if end < 0 else end + level + 2
            else:
                end = source.find("\n", i)
                end = n if end < 0 else end
            line += source.count("\n", i, end)
            i = end
            continue
        level = long_bracket(i) if c == "[" else None
        if level is not None and level is not False:
            end = source.find("]" + "=" * level + "]", i)
            end = n if end < 0 else end + level + 2
            strings.setdefault(line, []).append(source[i:end])
            line += source.count("\n", i, end)
            i = end
            continue
        if c in "\"'":
            j = i + 1
            while j < n and source[j] != c and source[j] != "\n":
                j += 2 if source[j] == "\\" else 1
            strings.setdefault(line, []).append(source[i + 1:j])
            i = j + 1
            continue
        code.append((line, c))
        i += 1
    by_line = {}
    for ln, ch in code:
        by_line.setdefault(ln, []).append(ch)
    for ln in range(1, len(lines) + 1):
        yield ln, "".join(by_line.get(ln, [])), strings.get(ln, []), lines[ln - 1]


def addon_lua(repo):
    return [p for p in repo.paths if p.startswith(ADDON) and p.endswith(".lua") and "/Libs/" not in p]

def check_design_notes(repo):
    """Design notes, decisions and handoffs are never committed."""
    out = []
    for p in repo.paths:
        low = p.lower()
        if any(re.search(pat, low) for pat in NOTE_PATTERNS):
            out.append(f"{p}: design notes and handoffs stay untracked (internal/ or .git/info/exclude)")
    return out


def check_layout(repo):
    """Only the agreed top-level folders exist; a companion app or bot waits for the owner's word."""
    out = []
    for p in repo.paths:
        parts = PurePosixPath(p).parts
        if parts[0] not in TOP_LEVEL:
            out.append(f"{p}: '{parts[0]}' is not an agreed top-level entry (TOP_LEVEL in tools/guardrails.py)")
        elif parts[0] == "addon" and "/".join(parts[:2]) not in ADDON_LEVEL:
            out.append(f"{p}: only addon/GHOST and addon/GHOST.zip belong under addon/")
    return out


def check_archives(repo):
    """No stray archives, such as probe builds, are committed."""
    return [f"{p}: archives other than {', '.join(sorted(ARCHIVES_ALLOWED))} stay untracked"
            for p in repo.paths
            if re.search(r"\.(zip|rar|7z|tar|gz)$", p.lower()) and p not in ARCHIVES_ALLOWED]


def check_line_endings(repo):
    """Text is stored with LF in git; CRLF lives only in working copies."""
    return [f"{p}: stored with {repo.eol[p][2:]} line endings, store LF" for p in repo.paths
            if repo.eol.get(p) in ("i/crlf", "i/mixed")]

MOJIBAKE = re.compile("[\u00c2-\u00f4][\u0080-\u00bf\u0152\u0153\u0160\u0161\u0178\u017d\u017e\u0192"
                      "\u02c6\u02dc\u2013\u2014\u2018-\u201e\u2020-\u2022\u2026\u2030\u2039\u203a\u20ac\u2122]")


def check_encoding(repo):
    """Text is UTF-8 once: no bytes that fail to decode, and no characters that were encoded twice."""
    out = []
    for p in repo.paths:
        text = repo.text(p)
        if not text:
            continue
        for n, line in enumerate(text.split("\n"), 1):
            if "\ufffd" in line:
                out.append(f"{p}:{n}: not valid UTF-8")
            elif MOJIBAKE.search(line) and not allowed(line, "encoding"):
                out.append(f"{p}:{n}: text encoded twice ({MOJIBAKE.search(line).group(0)!r}), re-save as UTF-8")
    return out


def check_fonts(repo):
    """Every font GHOST ships has its licence beside it and a credit in About; a commercial font never ships."""
    out = []
    fonts = [p for p in repo.paths if re.search(r"\.(ttf|otf)$", p.lower())]
    for p in fonts:
        folder = p.rsplit("/", 1)[0] + "/"
        if not any(q.startswith(folder) and q.rsplit("/", 1)[1].lower().startswith("license") for q in repo.paths):
            out.append(f"{p}: no LICENSE file beside the font")
        if "expressway" in p.lower():
            out.append(f"{p}: Expressway is commercial and must not ship")
    if any(p.startswith(ADDON) for p in fonts):
        settings = repo.text(SETTINGS) or ""
        if not re.search(r'UI:AddSetting\("about",\s*"Credits",\s*\{[^}]*label\s*=\s*"Font"', settings):
            out.append(f"{SETTINGS}: the shipped font needs a Font row in About, Credits")
    return out


def check_version(repo):
    """Versions are MAJOR.MINOR.PATCH, optionally -alpha.N or -beta.N, with no leading v, and lead the changelog."""
    out = []
    toc = repo.text(TOC) or ""
    m = re.search(r"^## Version:\s*(\S+)", toc, re.MULTILINE)
    if not m:
        return [f"{TOC}: no ## Version line"]
    version = m.group(1)
    v = VERSION.match(version)
    if not v:
        out.append(f"{TOC}: version {version} is not MAJOR.MINOR.PATCH, optionally -alpha.N or -beta.N")
    settings = repo.text(SETTINGS) or ""
    first = re.search(r'\{\s*v\s*=\s*"([^"]+)"', settings[settings.find("CHANGES"):]) if "CHANGES" in settings else None
    if first and first.group(1) != version:
        out.append(f"{SETTINGS}: the changelog's newest release is {first.group(1)}, the TOC says {version}")
    for tag in repo.tags():
        if not VERSION.match(tag):
            out.append(f"tag {tag}: tags are the bare version, such as 0.1.0-alpha.6, with no leading v")
    return out


def _lua_list(text, name):
    at = text.find(f"local {name} = {{")
    if at < 0:
        return None
    end = text.find("\nlocal ", at + 1)
    return text[at:end if end > 0 else len(text)]


def check_changelog(repo):
    """Every changelog line has a type and a category from the lists beside it, and the type leads."""
    text = repo.text(SETTINGS) or ""
    block = _lua_list(text, "CHANGES")
    if block is None:
        return []
    types_src, areas_src = _lua_list(text, "CHANGE_TYPES"), _lua_list(text, "CHANGE_AREAS")
    if types_src is None or areas_src is None:
        return [f"{SETTINGS}: the changelog needs CHANGE_TYPES and CHANGE_AREAS lists"]
    types = set(re.findall(r'\{\s*"([^"]+)"', types_src))
    areas = set(re.findall(r'"([^"]+)"', areas_src))
    out = []
    if re.search(r"\b(added|changed|fixed|removed)\s*=", block):
        out.append(f"{SETTINGS}: changelog lines are {{ type, category, text }}, not added/fixed/removed lists")
    entries = re.findall(r'\{\s*"([^"]*)"\s*,\s*"([^"]*)"\s*,\s*"', block)
    if len(entries) != len(re.findall(r'\{\s*"', block)):
        out.append(f"{SETTINGS}: every changelog line is {{ type, category, text }}")
    for kind, area in entries:
        if kind not in types:
            out.append(f"{SETTINGS}: changelog type {kind!r} is not one of {', '.join(sorted(types))}")
        if area not in areas:
            out.append(f"{SETTINGS}: changelog category {area!r} is not one of {', '.join(sorted(areas))}")
    return out


def check_events(repo):
    """Events go through ns:On, which skips ones the client lacks, never a raw RegisterEvent."""
    out = []
    for p in addon_lua(repo):
        if p == ADDON + "Core.lua":
            continue
        for ln, code, _, whole in lua_lines(repo.text(p) or ""):
            if REGISTER.search(code) and not allowed(whole, "events"):
                out.append(f"{p}:{ln}: register events with ns:On, which skips ones the client lacks")
    return out


API_NAMES = ADDON + "ApiNames.lua"
MEMBER = re.compile(r"(?:(?<![\w.:])|(?<=_G\.))(C_\w+)\.(\w+)")
EVENT = re.compile(r"^[A-Z][A-Z0-9]*(?:_[A-Z0-9]+)+$")
ON = re.compile(r"\bns:On\(")


def api_members(repo):
    found = {}
    for p in addon_lua(repo):
        for ln, code, _, _ in lua_lines(repo.text(p) or ""):
            for m in MEMBER.finditer(code):
                found.setdefault(m.group(1) + "." + m.group(2), f"{p}:{ln}")
    return found


def api_events(repo):
    found = {}
    for p in addon_lua(repo):
        rows = list(lua_lines(repo.text(p) or ""))
        picked = set()
        for i, (_, code, _, whole) in enumerate(rows):
            if ON.search(code) or re.search(r"EVENTS\s*=\s*\{", code):
                picked.add(i)
            if re.match(r"\s*for\b.*\bipairs\(\{", code):
                end = i
                while end < len(rows) and not re.search(r"\}\)\s*do\b", rows[end][1]):
                    end += 1
                if any(ON.search(r[1]) for r in rows[end:end + 3]):
                    picked.update(range(i, end + 1))
        for i in sorted(picked):
            ln, _, strings, _ = rows[i]
            for text in strings:
                if EVENT.match(text):
                    found.setdefault(text, f"{p}:{ln}")
    return found


def api_list(text, name):
    at = text.find(f"{name} = {{")
    if at < 0:
        return []
    end = text.find("\n}", at)
    return re.findall(r'"([^"]+)"', text[at:end if end > 0 else len(text)])


def check_api_list(repo):
    """Every C_ function and game event GHOST uses is listed in ApiNames.lua, and nothing listed is unused."""
    text = repo.text(API_NAMES)
    if text is None:
        return []
    out = []
    for name, found in (("API_MEMBERS", api_members(repo)), ("API_EVENTS", api_events(repo))):
        listed = api_list(text, "ns." + name)
        for api, where in sorted(found.items()):
            if api not in listed:
                out.append(f"{where}: {api} is not in ns.{name} in {API_NAMES}; add it after checking it on Forever")
        for api in listed:
            if api not in found:
                out.append(f"{API_NAMES}: ns.{name} lists {api}, which GHOST no longer uses")
    return out


WORD_DATA = {ADDON + "Data/WordList.lua"}


def check_wording(repo):
    """Player-facing text never says "you"; the word game's dictionary is data, not wording."""
    out = []
    for p in addon_lua(repo):
        if p in WORD_DATA:
            continue
        for ln, _, strings, whole in lua_lines(repo.text(p) or ""):
            for s in strings:
                if YOU.search(s) and not allowed(whole, "wording"):
                    out.append(f"{p}:{ln}: player-facing text never says \"you\": {s[:60]!r}")
    return out


def check_spacer_dot(repo):
    """Player-facing text has no middle-dot spacer; the window's footer is the one place that keeps it."""
    out = []
    for p in addon_lua(repo):
        for ln, _, strings, whole in lua_lines(repo.text(p) or ""):
            for s in strings:
                if "·" in s and not allowed(whole, "spacer-dot"):
                    out.append(f"{p}:{ln}: no middle-dot spacer in player-facing text: {s[:60]!r}")
    return out


COMM = ADDON + "Sync/Comm.lua"
SEND = re.compile(r"Comm:Send\(\s*\"([A-Z_]+)\"")
GUILD_ONLY = re.compile(r"\"(GUILD|OFFICER|WHISPER)\"")


def comm_types(source, name):
    m = re.search(r"Comm\." + name + r"\s*=\s*\{(.*?)\}", source, re.S)
    return set(re.findall(r"([A-Z_]+)\s*=\s*true", m.group(1))) if m else set()


def check_channels(repo):
    """Guild data stays on the guild channel: anything sent on a group or public channel is a type Comm clears for
    players outside the guild, and Comm checks every message going out and coming in."""
    out = []
    comm = repo.text(COMM) or ""
    if comm and ("self:Allowed(msgType" not in comm or "self:Allowed(envelope.t" not in comm):
        out.append(f"{COMM}: Comm must check Allowed on every send and every receive")
    cleared = comm_types(comm, "GROUP") | comm_types(comm, "PUBLIC")
    for p in addon_lua(repo):
        for ln, code, _, whole in lua_lines(repo.text(p) or ""):
            m = SEND.search(whole)
            if not m or GUILD_ONLY.search(whole) or m.group(1) in cleared or allowed(whole, "channels"):
                continue
            out.append(f"{p}:{ln}: {m.group(1)} may go out on a group or public channel; add it to Comm.GROUP only if "
                       "it carries nothing of the guild's, or send it on GUILD")
    return out


SUBLEVEL = re.compile(r"(?:CreateTexture|CreateMaskTexture|CreateLine)\([^)]*,[^)]*,[^)]*,\s*(-?\d+)\s*\)"
                      r"|SetDrawLayer\([^,)]*,\s*(-?\d+)\s*\)")


def check_sublevels(repo):
    """Texture draw sublevels stay between -8 and 7; the game refuses anything else and the window fails to open."""
    out = []
    for p in addon_lua(repo):
        for ln, code, _, whole in lua_lines(repo.text(p) or ""):
            for m in SUBLEVEL.finditer(code):
                n = int(m.group(1) or m.group(2))
                if not -8 <= n <= 7 and not allowed(whole, "sublevels"):
                    out.append(f"{p}:{ln}: draw sublevel {n} is outside -8 to 7, which the game refuses")
    return out

MAX_CHOICES = 24
NUMERIC_FOR = re.compile(r"\bfor\s+\w+\s*=\s*([-\d\s*+/()]+),\s*([-\d\s*+/()]+?)\s*(?:,\s*([-\d\s*+/()]+?)\s*)?do\b")
CHOICE_START = re.compile(r"Dropdown\(|function\s+[\w.:]*[Cc]hoices\s*\(")


def _number(text):
    if not re.fullmatch(r"[-\d\s*+/()]+", text):
        return None
    try:
        return eval(text, {"__builtins__": {}}, {})
    except Exception:
        return None


def check_dropdowns(repo):
    """A dropdown's fixed list of choices has at most MAX_CHOICES entries."""
    out = []
    for p in addon_lua(repo):
        lines = list(lua_lines(repo.text(p) or ""))
        for i, (ln, code, _, whole) in enumerate(lines):
            m = NUMERIC_FOR.search(code)
            if not m:
                continue
            near = any(CHOICE_START.search(c) for _, c, _, _ in lines[max(0, i - 6):i + 1])
            a, b = _number(m.group(1)), _number(m.group(2))
            step = _number(m.group(3)) if m.group(3) else 1
            if not near or a is None or b is None or not step:
                continue
            count = int((b - a) // step) + 1
            if count > MAX_CHOICES and not allowed(whole, "dropdowns"):
                out.append(f"{p}:{ln}: a dropdown with {count} choices; at most {MAX_CHOICES}, use a picker such as "
                           "UI:TimePicker")
    return out

CLASSIC_RAIDS = re.compile(r"Molten Core|Blackwing Lair|Zul'?Gurub|Ahn'?Qiraj|Naxxramas|MoltenCore|BlackwingLair",
                           re.IGNORECASE)


def check_raids(repo):
    """The addon names Forever's raids only, never Classic-only ones such as Molten Core."""
    out = []
    for p in addon_lua(repo):
        for ln, _, _, whole in lua_lines(repo.text(p) or ""):
            m = CLASSIC_RAIDS.search(whole)
            if m and not allowed(whole, "raids"):
                out.append(f"{p}:{ln}: {m.group(0)} is not a Forever raid; use UI.RAIDS")
    return out

GUILD_TEXT_SET = re.compile(r"\b(?:GuildSetMOTD|SetGuildInfoText|C_GuildInfo\.SetMOTD)\s*\(")


def check_guild_text(repo):
    """GHOST never calls the message of the day or guild information setters, which the game blocks."""
    out = []
    for p in addon_lua(repo):
        for ln, code, _, whole in lua_lines(repo.text(p) or ""):
            if GUILD_TEXT_SET.search(code) and not allowed(whole, "guild_text"):
                out.append(f"{p}:{ln}: the game blocks addons from setting the MOTD or guild information")
    return out


def check_actions_pinned(repo):
    """Third-party GitHub Actions are pinned to a full commit SHA."""
    out = []
    for p in repo.paths:
        if not (p.startswith(".github/workflows/") and p.endswith((".yml", ".yaml"))):
            continue
        for ln, line in enumerate((repo.text(p) or "").split("\n"), 1):
            m = USES.match(line)
            if m and not m.group(1).startswith("./") and not re.search(r"@[0-9a-f]{40}$", m.group(1)):
                out.append(f"{p}:{ln}: pin {m.group(1)} to a full commit SHA, with its tag in a comment")
    return out

STYLE_MODULE = {ADDON + "UI/Window.lua", ADDON + "UI/Widgets.lua"}
STYLE_BASELINE = "tools/style_baseline.json"
COLOUR_CALL = re.compile(r"\b(SetTextColor|SetColorTexture|SetVertexColor|SetShadowColor|SetBackdropColor|"
                         r"SetBackdropBorderColor|Gradient)\s*\(([^)]*)")
NUMBER = re.compile(r"(?<![\[\w.])\d*\.?\d+(?![\w\]])")
COLOUR_CODE = re.compile(r"\|c[fF]{2}[0-9a-fA-F]{6}")
FONT_FILE = re.compile(r"(Fonts\\|\.ttf$|\.otf$)", re.IGNORECASE)


def style_counts(repo):
    counts = {}
    for p in addon_lua(repo):
        if p in STYLE_MODULE:
            continue
        c = {"colour": 0, "font": 0, "border": 0}
        for _, code, strings, whole in lua_lines(repo.text(p) or ""):
            if allowed(whole, "style"):
                continue
            if any(NUMBER.search(m.group(2)) for m in COLOUR_CALL.finditer(code)) or \
                    any(COLOUR_CODE.search(x) for x in strings):
                c["colour"] += 1
            if re.search(r"\bSetFont\s*\(", code) or any(FONT_FILE.search(x) for x in strings):
                c["font"] += 1
            if re.search(r"\bSetBackdrop\s*\(", code) or any("BackdropTemplate" in x for x in strings):
                c["border"] += 1
        counts[p] = {k: v for k, v in c.items() if v}
    return {p: c for p, c in counts.items() if c}


def check_style(repo):
    """Pages take colours, fonts and borders from the style module; no page gains numbers of its own."""
    import json
    raw = repo.text(STYLE_BASELINE)
    try:
        base = json.loads(raw) if raw else {}
    except ValueError:
        return [f"{STYLE_BASELINE}: not valid JSON"]
    out = []
    hint = {"colour": "UI.TEXT / UI.Hex / UI.Tint, UI.Palette, UI.Paint, UI.Good / Bad / Mid",
            "font": "the fonts UI:ApplyFonts sets", "border": "UI.Card and the window's own border"}
    for p, c in sorted(style_counts(repo).items()):
        for kind, n in c.items():
            allowed_n = base.get(p, {}).get(kind, 0)
            if n > allowed_n:
                out.append(f"{p}: {n} lines set a {kind} of their own, {allowed_n} allowed; use {hint[kind]}")
    return out

HANDOFFS = "internal/sessions"


def handoff_problems(name, text):
    out = []
    lines = text.replace("\r\n", "\n").split("\n")
    if not re.match(r"^# Session \d+ handoff", lines[0] if lines else ""):
        out.append(f"{name}: first line is '# Session NNN handoff, <date>'")
    heads = [i for i, line in enumerate(lines) if line.startswith("## ")]
    if not heads or lines[heads[0]].strip() != "## Summary":
        return out + [f"{name}: the first section is '## Summary'"]
    end = heads[1] if len(heads) > 1 else len(lines)
    body = lines[heads[0] + 1:end]
    words = len(re.findall(r"\S+", " ".join(x for x in body if not re.match(r"^(Topics|Transcript):", x))))
    if not 30 <= words <= 150:
        out.append(f"{name}: the summary is {words} words; keep it between 30 and 150")
    for label in ("Topics", "Transcript"):
        if not any(x.startswith(label + ":") for x in body):
            out.append(f"{name}: the summary needs a '{label}:' line")
    return out


def check_handoffs(repo):
    """Every session handoff opens with a short summary, its topics and where its transcript is."""
    out = []
    for name, text in sorted(repo.handoffs().items()):
        out += handoff_problems(f"{HANDOFFS}/{name}", text)
    return out

MENU_HOOK = re.compile(r"AddInitializer|CreateContextMenu|MenuUtil\.")
MENU_FONT = re.compile(r"ApplyFonts|SetFont\b|SetFontObject")


def check_menu_fonts(repo):
    """Nothing passed to a Blizzard menu sets fonts; the menu compositor refuses SetFont from addons."""
    out = []
    for p in addon_lua(repo):
        lines = list(lua_lines(repo.text(p) or ""))
        for i, (ln, code, _, whole) in enumerate(lines):
            if "AddInitializer" not in code:
                continue
            for ln2, code2, _, whole2 in lines[i:i + 10]:
                problem = f"{p}:{ln2}: fonts set inside a menu initializer; the game refuses it (rule 52)"
                if MENU_FONT.search(code2) and not allowed(whole2, "menu_fonts") and problem not in out:
                    out.append(problem)
    return out

FONT_CALL = re.compile(r":(CreateFontString|Set(Normal|Highlight|Disabled)?FontObject)\(")
FONT_TEMPLATES = re.compile(r"UICheckButtonTemplate|UIPanelButtonTemplate|InputBoxTemplate|SearchBoxTemplate|"
                            r"ButtonFrameTemplate|BasicFrameTemplate|PanelTabButtonTemplate")


def check_font_objects(repo):
    """Text gets GHOST's font as it is made, so a new row never draws in the game font first."""
    out = []
    for p in addon_lua(repo):
        for ln, code, strings, whole in lua_lines(repo.text(p) or ""):
            if allowed(whole, "font_objects"):
                continue
            if FONT_CALL.search(code) and "UI.Font(" not in code:
                out.append(f"{p}:{ln}: text made or restyled from a game font; pass UI.Font(<template>)")
            if "CreateFrame(" in code and any(FONT_TEMPLATES.search(x) for x in strings) and "UI.Adopt(" not in code:
                out.append(f"{p}:{ln}: a template frame with its own text; wrap it as UI.Adopt(CreateFrame(...))")
    return out

KIND_LABEL = re.compile(r"""["']Kind["']""")


def check_kind_label(repo):
    """No column or row is labelled "Kind"."""
    out = []
    for p in addon_lua(repo):
        for ln, _, _, whole in lua_lines(repo.text(p) or ""):
            if KIND_LABEL.search(whole) and not allowed(whole, "kind_label"):
                out.append(f'{p}:{ln}: a "Kind" label; say what happened in the row, or name the thing')
    return out

def check_scroll_bars(repo):
    """Every scroll frame and scroll box list hides its bar while the content fits."""
    out = []
    for p in addon_lua(repo):
        lines = list(lua_lines(repo.text(p) or ""))
        code = "\n".join(c for _, c, _, _ in lines)
        frames = sum(1 for _, _, strings, _ in lines for x in strings if "UIPanelScrollFrameTemplate" in x)
        if p.endswith("UI/Widgets.lua"):
            frames -= 1
        if frames > code.count("UI.AutoBar("):
            out.append(f"{p}: a scroll frame without UI.AutoBar shows its bar when nothing scrolls (STYLE.md L13)")
        if code.count("InitScrollBoxListWithScrollBar(") > code.count("UI.ListBar("):
            out.append(f"{p}: a scroll box list without UI.ListBar shows its bar when nothing scrolls (STYLE.md L13)")
    return out

TIP_OWNER = re.compile(r":SetOwner\(")


def check_tooltips(repo):
    """Tooltips open through ns.TipOwner, as the game places its own, never at an anchor of a page's own."""
    out = []
    for p in addon_lua(repo):
        if p.endswith("addon/GHOST/Core.lua"):
            continue
        for ln, code, _, whole in lua_lines(repo.text(p) or ""):
            if TIP_OWNER.search(code) and not allowed(whole, "tooltips"):
                out.append(f"{p}:{ln}: a tooltip with an anchor of its own; open it with ns.TipOwner(frame)")
    return out


NAME_SHOWN = re.compile(r"(:SetText\(|:AddRow\(|UI:Text\()")
NAME_ROW = re.compile(r"\{\s*\"[A-Z][^\"]*\",\s*UI\.MemberName\(")
PLAIN_NAME = re.compile(r"UI\.MemberName\(")
TIP_LINE = re.compile(r"(GameTooltip|\btt:|\btip\b)")


def check_name_links(repo):
    """Player names on screen are player links (UI.ColoredName or UI.NameLink), never plain UI.MemberName text."""
    out = []
    for p in addon_lua(repo):
        if not p.startswith(ADDON + "UI/"):
            continue
        for ln, code, _, whole in lua_lines(repo.text(p) or ""):
            shown = (NAME_SHOWN.search(code) and PLAIN_NAME.search(code)) or NAME_ROW.search(whole)
            if shown and not TIP_LINE.search(code) and not allowed(whole, "name-links"):
                out.append(f"{p}:{ln}: a player name shown as plain text; show UI.ColoredName(key), a player link")
    return out


COMMENT_KEEP = re.compile(r"luacheck:|guardrails-allow:|^//go:|^#!")
HASH_FILES = (".py", ".yml", ".yaml", ".ps1", ".sh", ".pkgmeta", ".gitignore", ".gitattributes")


def comment_spans(source, line_mark, block=None, raw="`", long_strings=False):
    i, n, out = 0, len(source), []
    while i < n:
        c = source[i]
        if source.startswith(line_mark, i):
            m = re.match(r"\[(=*)\[", source[i + 2:]) if long_strings else None
            close = "]" + m.group(1) + "]" if m else "\n"
            end = source.find(close, i)
            end = n if end < 0 else end + (len(close) if m else 0)
        elif block and source.startswith(block[0], i):
            end = source.find(block[1], i)
            end = n if end < 0 else end + len(block[1])
        else:
            m = re.match(r"\[(=*)\[", source[i:]) if long_strings and c == "[" else None
            if m:
                end = source.find("]" + m.group(1) + "]", i)
                i = n if end < 0 else end + len(m.group(1)) + 2
            elif c in "\"'" or (raw and c == raw):
                j = i + 1
                while j < n and source[j] != c:
                    j += 2 if source[j] == "\\" and c != raw else 1
                i = j + 1
            else:
                i += 1
            continue
        out.append((source.count("\n", 0, i) + 1, source[i:end]))
        i = end
    return out


def comments(path, source):
    if path.endswith((".lua", ".luacheckrc")):
        return comment_spans(source, "--", raw=None, long_strings=True)
    if path.endswith(".go"):
        return comment_spans(source, "//", block=("/*", "*/"))
    if path.endswith(HASH_FILES) or path.startswith("tools/hooks/"):
        return [(n, line.strip()) for n, line in enumerate(source.split("\n"), 1) if line.lstrip().startswith("#")]
    return []


def check_comments(repo):
    """Code carries no comments; only luacheck, guardrails-allow, go: and #! directives stay. Parker, 2026-12-13."""
    out = []
    for p in repo.paths:
        if p.startswith(ADDON + "Libs/"):
            continue
        for ln, text in comments(p, repo.text(p) or ""):
            if not COMMENT_KEEP.search(text):
                out.append(f"{p}:{ln}: a comment; code carries none, so say it in the commit or the PR instead")
    return out


IDENTITY = re.compile(r"^[^<>@]{2,} <[^<>@\s]+@[^<>@\s]+\.[a-z]{2,}>$", re.IGNORECASE)


def identity_problems(log):
    out = []
    for line in log.splitlines():
        sha, author, committer = line.split("\t")
        for role, who in (("author", author), ("committer", committer)):
            if not IDENTITY.match(who):
                out.append(f"commit {sha[:7]}: {role} '{who}' is a placeholder; commit as Claude <noreply@anthropic.com>")
    return out


def check_identities(base, head):
    log = subprocess.run(["git", "log", "--format=%H%x09%an <%ae>%x09%cn <%ce>", f"{base}..{head}"],
                         capture_output=True, check=True, text=True, encoding="utf-8", errors="replace").stdout
    return identity_problems(log)


CHECKS = [check_design_notes, check_layout, check_archives, check_line_endings, check_encoding,
          check_fonts, check_version, check_changelog,
          check_events, check_wording, check_spacer_dot, check_channels, check_sublevels, check_dropdowns, check_raids, check_guild_text, check_actions_pinned, check_style, check_handoffs, check_menu_fonts, check_kind_label, check_scroll_bars,
          check_tooltips, check_name_links, check_comments, check_font_objects, check_api_list]


def run(repo):
    problems = []
    for check in CHECKS:
        problems += [f"[{check.__name__[6:]}] {p}" for p in check(repo)]
    return problems


def main(argv):
    if "--style-baseline" in argv:
        import json
        print(json.dumps(style_counts(Repo()), indent=2, sort_keys=True))
        return 0
    if "--identities" in argv:
        at = argv.index("--identities")
        problems = check_identities(argv[at + 1], argv[at + 2])
        for p in problems:
            print(f"[identities] {p}")
        return 1 if problems else 0
    if "--list" in argv:
        for check in CHECKS:
            print(f"{check.__name__[6:]:16} {check.__doc__.split(chr(10))[0]}")
        return 0
    problems = run(Repo())
    for p in problems:
        print(p)
    if problems:
        print(f"guardrails: {len(problems)} problem(s)")
        return 1
    print(f"guardrails: {len(CHECKS)} checks passed")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
