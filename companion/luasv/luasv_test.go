package luasv

import (
	"encoding/hex"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

// The shape the game writes, comments on array items included.
const saved = `
GHOSTDB = {
["export"] = {
["Hostiles-Forever"] = {
["v"] = 1,
["guild"] = "Hostiles",
["at"] = 1765300000,
["officer"] = true,
["entries"] = {
{
["a"] = "Sunmere-Forever",
["s"] = 12,
["k"] = "answer",
["d"] = {
["night"] = "n1a2b3",
["answer"] = "late",
["note"] = "Back at 8:15 \"maybe\"\\ \010 ok",
},
}, -- [1]
}, -- [1]
},
},
["ratio"] = 0.75,
["neg"] = -3,
["big"] = 1e+15,
["bad"] = -1.#IND,
}
GHOSTCharDB = nil
`

func TestParseSavedFile(t *testing.T) {
	g, err := Parse([]byte(saved))
	if err != nil {
		t.Fatal(err)
	}
	db := g["GHOSTDB"].(*Table)
	exp := db.Get("export").(*Table).Get("Hostiles-Forever").(*Table)
	if exp.Get("v") != 1.0 || exp.Get("guild") != "Hostiles" || exp.Get("officer") != true {
		t.Fatalf("header: %#v", exp.Str)
	}
	entries := exp.Get("entries").(*Table)
	if entries.Len() != 1 {
		t.Fatalf("entries: %d", entries.Len())
	}
	d := entries.Index(1).(*Table).Get("d").(*Table)
	if got := d.Get("note"); got != "Back at 8:15 \"maybe\"\\ \n ok" {
		t.Fatalf("note: %q", got)
	}
	if db.Get("ratio") != 0.75 || db.Get("neg") != -3.0 || db.Get("big") != 1e15 {
		t.Fatal("numbers")
	}
	if _, ok := g["GHOSTCharDB"]; !ok || g["GHOSTCharDB"] != nil {
		t.Fatal("nil global")
	}
}

func TestParseRefusesCode(t *testing.T) {
	for _, src := range []string{
		`GHOSTDB = os.execute("calc")`,
		`GHOSTDB = { x = loadstring("return 1")() }`,
		`GHOSTDB = function() end`,
		`GHOSTDB = { [[long]] }`,
		`GHOSTDB = "unfinished`,
		`GHOSTDB = ` + strings.Repeat("{", MaxDepth+2) + strings.Repeat("}", MaxDepth+2),
	} {
		if _, err := Parse([]byte(src)); err == nil {
			t.Errorf("accepted %q", src)
		}
	}
}

var hostile = []string{
	``, `plain`, `"`, `\`, `\"`, `"]] .. os.exit() --`, `]]`, `]=]`, "line\nbreak", "cr\rlf\r\n",
	"nul\x00byte", "\x01\x1f\x7f", `\\"\\"`, `--[[ comment`, `'single'`, "tab\there", `%q %s`,
	"Sunmère-Forever", "\xff\xfe broken utf8", `\0123`, "9\x0012", "end\\",
}

func TestWriteRoundTrip(t *testing.T) {
	items := make([]any, len(hostile))
	keyed := map[string]any{}
	for i, s := range hostile {
		items[i] = s
		keyed[s] = s
	}
	src, err := Write("GHOST_INBOX", map[string]any{"v": 1, "list": items, "keyed": keyed, "f": 0.5, "n": -7})
	if err != nil {
		t.Fatal(err)
	}
	if strings.Count(string(src), "\n") != 1 {
		t.Fatalf("output spans lines: %q", src)
	}
	g, err := Parse(src)
	if err != nil {
		t.Fatalf("own output does not parse: %v\n%s", err, src)
	}
	inbox := g["GHOST_INBOX"].(*Table)
	list := inbox.Get("list").(*Table)
	for i, s := range hostile {
		if got := list.Index(float64(i + 1)); got != s {
			t.Errorf("item %d: got %q want %q", i, got, s)
		}
		if got := inbox.Get("keyed").(*Table).Get(s); got != s {
			t.Errorf("key %q: got %q", s, got)
		}
	}
	if len(g) != 1 {
		t.Fatalf("globals: %v", g)
	}
}

func TestWriteRefuses(t *testing.T) {
	if _, err := Write("os.exit", 1); err == nil {
		t.Error("dotted name accepted")
	}
	if _, err := Write("X", struct{}{}); err == nil {
		t.Error("struct accepted")
	}
}

// TestWriteRunsInLua loads the writer's output in a real Lua (LuaJIT, as the game uses) and checks that every
// hostile string comes back byte for byte and that nothing but GHOST_INBOX was defined. It is skipped when no Lua
// is on PATH or in GHOST_LUA.
func TestWriteRunsInLua(t *testing.T) {
	lua := os.Getenv("GHOST_LUA")
	for _, name := range []string{"luajit", "lua"} {
		if lua != "" {
			break
		}
		if p, err := exec.LookPath(name); err == nil {
			lua = p
		}
	}
	if lua == "" {
		if os.Getenv("CI") != "" {
			t.Fatal("CI must run this test against LuaJIT")
		}
		t.Skip("no Lua interpreter found")
	}
	items := make([]any, len(hostile))
	for i, s := range hostile {
		items[i] = s
	}
	src, err := Write("GHOST_INBOX", map[string]any{"list": items})
	if err != nil {
		t.Fatal(err)
	}
	dir := t.TempDir()
	inbox := filepath.Join(dir, "Inbox.lua")
	if err := os.WriteFile(inbox, src, 0o600); err != nil {
		t.Fatal(err)
	}
	script := filepath.Join(dir, "check.lua")
	check := `local before = {} for k in pairs(_G) do before[k] = true end
local f = assert(loadfile(arg[1])) setfenv(f, setmetatable({}, {__index = _G, __newindex = function(t, k, v)
  if k ~= "GHOST_INBOX" then error("defined " .. tostring(k)) end rawset(t, k, v) end})) f()
local env = getfenv(f)
for i, s in ipairs(env.GHOST_INBOX.list) do
  io.write((s:gsub(".", function(c) return string.format("%02x", c:byte()) end)), "\n") end
for k in pairs(_G) do if not before[k] then error("leaked " .. k) end end`
	if err := os.WriteFile(script, []byte(check), 0o600); err != nil {
		t.Fatal(err)
	}
	out, err := exec.Command(lua, script, inbox).CombinedOutput()
	if err != nil {
		t.Fatalf("lua: %v\n%s", err, out)
	}
	lines := strings.Split(strings.TrimRight(strings.ReplaceAll(string(out), "\r", ""), "\n"), "\n")
	if len(lines) != len(hostile) {
		t.Fatalf("lua returned %d strings, want %d:\n%s", len(lines), len(hostile), out)
	}
	for i, s := range hostile {
		if lines[i] != hex.EncodeToString([]byte(s)) {
			t.Errorf("item %d: lua read %s, want %x", i, lines[i], s)
		}
	}
}
