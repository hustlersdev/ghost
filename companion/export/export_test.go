package export

import (
	"errors"
	"testing"

	"github.com/hustlersdev/ghost/companion/luasv"
)

func parse(t *testing.T, src string) map[string]any {
	t.Helper()
	g, err := luasv.Parse([]byte(src))
	if err != nil {
		t.Fatal(err)
	}
	return g
}

func TestNewerSchemaIsRefusedOthersStillRead(t *testing.T) {
	g := parse(t, `GHOSTDB = { ["export"] = {
  ["A-X"] = { ["v"] = 2, ["guild"] = "A", ["at"] = 5 },
  ["B-X"] = { ["v"] = 1, ["guild"] = "B", ["at"] = 5, ["wall"] = 1,
    ["roster"] = { ["k"] = { ["n"] = "Kay", ["did"] = "12ab" } },
    ["entries"] = { { ["a"] = "k", ["s"] = 0, ["t"] = 1, ["k"] = "x" }, { ["a"] = "k", ["s"] = 3, ["t"] = 1, ["k"] = "x" } } },
} }`)
	blocks, err := Read(g)
	if !errors.Is(err, ErrVersion) || len(blocks) != 1 || blocks[0].Guild != "B" {
		t.Fatalf("%v %+v", err, blocks)
	}
	b := blocks[0]
	if len(b.Entries) != 1 || b.Roster["k"].DiscordID != "" || b.ToUnix(1) != 5 {
		t.Fatalf("%+v", b)
	}
}
