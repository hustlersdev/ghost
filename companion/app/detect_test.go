package app

import (
	"os"
	"path/filepath"
	"testing"
)

func game(t *testing.T, dir string, ghost bool) {
	t.Helper()
	for _, p := range []string{filepath.Join(dir, "WTF"), filepath.Join(dir, "Interface", "AddOns")} {
		if err := os.MkdirAll(p, 0o755); err != nil {
			t.Fatal(err)
		}
	}
	if ghost {
		if err := os.MkdirAll(filepath.Join(dir, "Interface", "AddOns", "GHOST"), 0o755); err != nil {
			t.Fatal(err)
		}
	}
}

func TestDetectFindsEveryForeverWithGhost(t *testing.T) {
	a, b, c := t.TempDir(), t.TempDir(), t.TempDir()
	game(t, filepath.Join(a, "World of Warcraft", "_retail_"), true)
	game(t, filepath.Join(b, "World of Warcraft", "_forever_"), true)
	game(t, filepath.Join(c, "World of Warcraft", "_forever_"), true)
	got := detectIn([]string{a, b, c, b})
	if len(got) != 2 || got[0] != filepath.Join(b, "World of Warcraft", "_forever_") {
		t.Fatalf("got %v", got)
	}
}

func TestResolveCustomLocations(t *testing.T) {
	root := t.TempDir()
	custom := filepath.Join(root, "My Games", "WoW")
	game(t, filepath.Join(custom, "_forever_"), true)
	for _, pick := range []string{custom, filepath.Join(custom, "_forever_")} {
		got, err := Resolve(pick)
		if err != nil || got != filepath.Join(custom, "_forever_") {
			t.Fatalf("%s: %q %v", pick, got, err)
		}
	}
	noGhost := filepath.Join(root, "bare")
	game(t, noGhost, false)
	if _, err := Resolve(noGhost); err != ErrNoGhost {
		t.Fatalf("no GHOST: %v", err)
	}
	if _, err := Resolve(root); err != ErrNotGame {
		t.Fatalf("not a game: %v", err)
	}
	if _, err := Resolve(filepath.Join(root, "missing")); err != ErrNotFound {
		t.Fatalf("missing: %v", err)
	}
}
