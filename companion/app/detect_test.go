package app

import (
	"os"
	"path/filepath"
	"testing"
)

func TestDetectFindsForeverWithGhost(t *testing.T) {
	empty, base := t.TempDir(), t.TempDir()
	if err := os.MkdirAll(filepath.Join(empty, "World of Warcraft", "_retail_", "Interface", "AddOns", "GHOST"), 0o755); err != nil {
		t.Fatal(err)
	}
	if got := detectIn([]string{empty}); got != "" {
		t.Fatalf("found %q in a folder without Forever", got)
	}
	want := filepath.Join(base, "World of Warcraft", "_forever_")
	if err := os.MkdirAll(filepath.Join(want, "Interface", "AddOns", "GHOST"), 0o755); err != nil {
		t.Fatal(err)
	}
	if got := detectIn([]string{empty, base}); got != want {
		t.Fatalf("got %q want %q", got, want)
	}
}
