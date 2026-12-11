package app

import (
	"context"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/hustlersdev/ghost/companion/luasv"
	"github.com/hustlersdev/ghost/companion/store"
	"github.com/hustlersdev/ghost/companion/webhook"
)

type plain struct{}

func (plain) Protect(b []byte) ([]byte, error)   { return b, nil }
func (plain) Unprotect(b []byte) ([]byte, error) { return b, nil }

type fakeHook struct {
	posts, edits int
	pings        []webhook.Message
}

func (f *fakeHook) Upsert(_ context.Context, id string, m webhook.Message) (string, error) {
	if id != "" {
		f.edits++
		return id, nil
	}
	return f.Post(context.Background(), m)
}

func (f *fakeHook) Post(_ context.Context, m webhook.Message) (string, error) {
	f.posts++
	if len(m.Users)+len(m.Roles) > 0 {
		f.pings = append(f.pings, m)
	}
	return fmt.Sprintf("1000000000000000%03d", f.posts), nil
}

const at = 1765300000

func saved(publisher string, going string) string {
	return fmt.Sprintf(`GHOSTDB = {
["export"] = { ["Hostiles-Forever"] = {
  ["v"] = 1, ["guild"] = "Hostiles", ["at"] = %d, ["wall"] = %d, ["by"] = "Sunmere-Forever", ["officer"] = true,
  ["publisher"] = { ["cid"] = %q, ["hook"] = "123456789012345678" },
  ["entries"] = { { ["a"] = "Sunmere-Forever", ["s"] = 4, ["t"] = 1, ["k"] = "answer", ["d"] = { ["x"] = 1 } } },
  ["roster"] = { ["Sunmere-Forever"] = { ["n"] = "Sunmere", ["did"] = "111111111111111111" } },
  ["view"] = { ["events"] = { {
    ["id"] = "n1", ["kind"] = "night", ["team"] = "t1", ["teamName"] = "Team A", ["title"] = "Tuesday",
    ["start"] = %d, ["size"] = 20, ["going"] = { %s }, ["unanswered"] = { "Sunmere-Forever" },
    ["role"] = "222222222222222222",
  } } },
} },
}
`, at, at, publisher, at+7200, going)
}

func setup(t *testing.T, publisher string) (*App, *fakeHook, string) {
	t.Helper()
	wow := t.TempDir()
	sv := filepath.Join(wow, "WTF", "Account", "ACC", "SavedVariables")
	if err := os.MkdirAll(sv, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.MkdirAll(filepath.Dir(InboxPath(wow)), 0o755); err != nil {
		t.Fatal(err)
	}
	file := filepath.Join(sv, "GHOST.lua")
	if err := os.WriteFile(file, []byte(saved(publisher, "")), 0o644); err != nil {
		t.Fatal(err)
	}
	old := time.Unix(at, 0).Add(-time.Minute)
	_ = os.Chtimes(file, old, old)
	dir := &store.Dir{Path: t.TempDir(), Prot: plain{}}
	cfg, _ := dir.LoadConfig()
	cfg.WoW = wow
	cfg.CID = "abc123"
	st, _ := dir.LoadState()
	hook := &fakeHook{}
	a := &App{Dir: dir, Config: cfg, State: st, Hook: hook, HookID: "123456789012345678",
		Now: func() time.Time { return time.Unix(at, 0) }, Log: t.Logf}
	return a, hook, file
}

func TestPublisherPostsOnceThenEdits(t *testing.T) {
	a, hook, file := setup(t, "abc123")
	st, err := a.Pass(context.Background())
	if err != nil || st.Role != "publishing" || st.Carried != 1 {
		t.Fatalf("%+v %v", st, err)
	}
	// the event post, the day-before reminder (2h out is still in its window), and the schedule
	if hook.posts != 3 || len(hook.pings) != 1 {
		t.Fatalf("posts %d pings %d", hook.posts, len(hook.pings))
	}
	inbox, _ := os.ReadFile(InboxPath(a.Config.WoW))
	g, err := luasv.Parse(inbox)
	if err != nil {
		t.Fatal(err)
	}
	in := g["GHOST_INBOX"].(*luasv.Table)
	if in.Get("cid") != "abc123" || in.Get("sum").(*luasv.Table).Get("Sunmere-Forever") != 4.0 ||
		in.Get("posts").(*luasv.Table).Get("n1") == nil {
		t.Fatalf("inbox %s", inbox)
	}

	// Nothing changed: nothing is sent.
	if _, err := a.Pass(context.Background()); err != nil || hook.posts != 3 || hook.edits != 0 {
		t.Fatalf("idle pass sent: posts %d edits %d", hook.posts, hook.edits)
	}

	// An answer changes: the same messages are edited, not posted again.
	if err := os.WriteFile(file, []byte(saved("abc123", `"Sunmere-Forever"`)), 0o644); err != nil {
		t.Fatal(err)
	}
	old := time.Unix(at, 0).Add(-30 * time.Second)
	_ = os.Chtimes(file, old, old)
	if _, err := a.Pass(context.Background()); err != nil || hook.posts != 3 || hook.edits != 2 {
		t.Fatalf("after change: posts %d edits %d", hook.posts, hook.edits)
	}
}

func TestOtherCompanionStandsBy(t *testing.T) {
	a, hook, _ := setup(t, "someone-else")
	st, err := a.Pass(context.Background())
	if err != nil || st.Role != "standing by" || hook.posts != 0 {
		t.Fatalf("%+v %v posts %d", st, err, hook.posts)
	}
	inbox, _ := os.ReadFile(InboxPath(a.Config.WoW))
	if !strings.Contains(string(inbox), `["sum"]={["Sunmere-Forever"]=4,}`) || strings.Contains(string(inbox), "posts") {
		t.Fatalf("inbox %s", inbox)
	}
}

func TestNoPublisherPostsNothing(t *testing.T) {
	a, hook, _ := setup(t, "")
	st, _ := a.Pass(context.Background())
	if st.Role != "no publisher" || hook.posts != 0 {
		t.Fatalf("%+v", st)
	}
}
