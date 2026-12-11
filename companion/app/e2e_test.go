package app

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/hustlersdev/ghost/companion/luasv"
	"github.com/hustlersdev/ghost/companion/webhook"
)

// fakeDiscord keeps messages the way Discord's webhook endpoints do: POST ?wait=true makes one and returns its
// id, PATCH replaces it, and a deleted message answers 404.
type fakeDiscord struct {
	mu    sync.Mutex
	next  int
	msgs  map[string]map[string]any
	calls []string
}

func (f *fakeDiscord) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	f.mu.Lock()
	defer f.mu.Unlock()
	body, _ := io.ReadAll(r.Body)
	var m map[string]any
	_ = json.Unmarshal(body, &m)
	f.calls = append(f.calls, r.Method)
	const prefix = "/webhooks/123456789012345678/test-token-not-secret-0123456789"
	switch {
	case r.Method == http.MethodPost && r.URL.Path == prefix && r.URL.Query().Get("wait") == "true":
		f.next++
		id := fmt.Sprintf("9%017d", f.next)
		f.msgs[id] = m
		_ = json.NewEncoder(w).Encode(map[string]string{"id": id})
	case r.Method == http.MethodPatch && strings.HasPrefix(r.URL.Path, prefix+"/messages/"):
		id := strings.TrimPrefix(r.URL.Path, prefix+"/messages/")
		if _, ok := f.msgs[id]; !ok {
			w.WriteHeader(http.StatusNotFound)
			return
		}
		f.msgs[id] = m
		_, _ = w.Write([]byte(`{}`))
	default:
		w.WriteHeader(http.StatusBadRequest)
	}
}

func (f *fakeDiscord) count(method string) int {
	f.mu.Lock()
	defer f.mu.Unlock()
	n := 0
	for _, c := range f.calls {
		if c == method {
			n++
		}
	}
	return n
}

// TestRoundTripAgainstFakeDiscord runs the whole Lite path with the real webhook client: saved file in, posts to a
// stand-in Discord, inbox out; then an answer changes, a post is deleted by hand, and another companion takes over.
func TestRoundTripAgainstFakeDiscord(t *testing.T) {
	discord := &fakeDiscord{msgs: map[string]map[string]any{}}
	srv := httptest.NewServer(discord)
	defer srv.Close()

	a, _, file := setup(t, "abc123")
	hook := webhook.ForTest(srv.URL, srv.Client())
	a.Hook, a.HookID = hook, hook.ID
	ctx := context.Background()

	if st, err := a.Pass(ctx); err != nil || st.Role != "publishing" {
		t.Fatalf("%+v %v", st, err)
	}
	if discord.count(http.MethodPost) != 3 || len(discord.msgs) != 3 {
		t.Fatalf("posts %d msgs %d", discord.count(http.MethodPost), len(discord.msgs))
	}
	var eventID string
	for id, m := range discord.msgs {
		if embeds, ok := m["embeds"].([]any); ok && len(embeds) > 0 {
			if title := embeds[0].(map[string]any)["title"]; title == "Tuesday · Team A" {
				eventID = id
			}
		}
		am := m["allowed_mentions"].(map[string]any)
		if len(am["parse"].([]any)) != 0 {
			t.Fatal("a message may ping @everyone")
		}
	}
	if eventID == "" {
		t.Fatal("no event post")
	}
	src, _ := os.ReadFile(InboxPath(a.Config.WoW))
	g, err := luasv.Parse(src)
	if err != nil {
		t.Fatal(err)
	}
	if got := g["GHOST_INBOX"].(*luasv.Table).Get("posts").(*luasv.Table).Get("n1"); got != eventID {
		t.Fatalf("inbox post id %v, want %s", got, eventID)
	}

	// An answer comes in: the event post and the schedule are edited, nothing is posted.
	rewrite(t, file, saved("abc123", `"Sunmere-Forever"`), -40)
	if _, err := a.Pass(ctx); err != nil {
		t.Fatal(err)
	}
	if discord.count(http.MethodPost) != 3 || discord.count(http.MethodPatch) != 2 {
		t.Fatalf("after an answer: posts %d edits %d", discord.count(http.MethodPost), discord.count(http.MethodPatch))
	}
	desc := discord.msgs[eventID]["embeds"].([]any)[0].(map[string]any)["description"].(string)
	if !strings.Contains(desc, "**1 of 20**") {
		t.Fatalf("event post not updated: %s", desc)
	}

	// Someone deletes the event post in Discord: the next change posts it once more.
	discord.mu.Lock()
	delete(discord.msgs, eventID)
	discord.mu.Unlock()
	rewrite(t, file, saved("abc123", ""), -30)
	if _, err := a.Pass(ctx); err != nil {
		t.Fatal(err)
	}
	if discord.count(http.MethodPost) != 4 {
		t.Fatalf("deleted post not replaced: posts %d", discord.count(http.MethodPost))
	}

	// A second companion on another PC, now the publisher, edits the same posts instead of posting them again.
	b, _, file2 := setup(t, "def456")
	b.Config.CID = "def456"
	b.Hook, b.HookID = hook, hook.ID
	// The first companion's inbox carries its post ids; the officer's addon puts them in the ledger and every
	// export, which is all the second companion sees.
	src, _ = os.ReadFile(InboxPath(a.Config.WoW))
	g, _ = luasv.Parse(src)
	var shared []string
	for k, v := range g["GHOST_INBOX"].(*luasv.Table).Get("posts").(*luasv.Table).Str {
		shared = append(shared, fmt.Sprintf(`[%q] = { ["msg"] = %q, ["hook"] = "123456789012345678" }`, k, v))
	}
	if len(shared) != 2 {
		t.Fatalf("inbox shares %d posts, want the event and the schedule", len(shared))
	}
	withPosts := strings.Replace(saved("def456", ""), `["view"]`,
		`["posts"] = { `+strings.Join(shared, ", ")+` }, ["view"]`, 1)
	rewrite(t, file2, withPosts, -20)
	before := discord.count(http.MethodPost)
	if _, err := b.Pass(ctx); err != nil {
		t.Fatal(err)
	}
	// Nothing is posted again: not the event, not the schedule, and not the reminder already sent.
	if got := discord.count(http.MethodPost) - before; got != 0 {
		t.Fatalf("new publisher posted %d messages, want none", got)
	}
}

func rewrite(t *testing.T, file, src string, age time.Duration) {
	t.Helper()
	if err := os.WriteFile(file, []byte(src), 0o644); err != nil {
		t.Fatal(err)
	}
	when := time.Unix(at, 0).Add(age * time.Second)
	_ = os.Chtimes(file, when, when)
}
