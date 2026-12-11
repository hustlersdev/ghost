package webhook

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

const good = "https://discord.com/api/webhooks/123456789012345678/abcdefghijklmnopqrstuvwxyz0123456789_-ABCDEFGHIJ"

func TestParse(t *testing.T) {
	h, err := Parse(good)
	if err != nil || h.ID != "123456789012345678" {
		t.Fatalf("good url: %v", err)
	}
	if strings.Contains(h.String(), h.token) {
		t.Fatal("String shows the token")
	}
	for _, bad := range []string{
		"http://discord.com/api/webhooks/123456789012345678/abcdefghijklmnopqrstuvwxyz0123456789",
		"https://discord.com.evil.example/api/webhooks/123456789012345678/abcdefghijklmnopqrstuvwxyz0123456789",
		"https://evil.example/api/webhooks/123456789012345678/abcdefghijklmnopqrstuvwxyz0123456789",
		"https://discord.com:8443/api/webhooks/123456789012345678/abcdefghijklmnopqrstuvwxyz0123456789",
		"https://user@discord.com/api/webhooks/123456789012345678/abcdefghijklmnopqrstuvwxyz0123456789",
		"https://discord.com/api/webhooks/123/abc",
		"https://discord.com/api/webhooks/123456789012345678/abcdefghijklmnopqrstuvwxyz0123456789/../x",
		"",
	} {
		if _, err := Parse(bad); err == nil {
			t.Errorf("accepted %q", bad)
		}
	}
}

type call struct {
	method, path, query string
	body                map[string]any
}

func fake(t *testing.T, handler func(w http.ResponseWriter, c call)) (*Hook, *[]call) {
	t.Helper()
	var calls []call
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		data, _ := io.ReadAll(r.Body)
		c := call{method: r.Method, path: r.URL.Path, query: r.URL.RawQuery}
		_ = json.Unmarshal(data, &c.body)
		calls = append(calls, c)
		handler(w, c)
	}))
	t.Cleanup(srv.Close)
	h, _ := Parse(good)
	h.base = srv.URL
	h.http = srv.Client()
	return h, &calls
}

func TestUpsertPostsThenEdits(t *testing.T) {
	h, calls := fake(t, func(w http.ResponseWriter, c call) {
		if c.method == http.MethodPost {
			_, _ = w.Write([]byte(`{"id":"999999999999999999"}`))
			return
		}
		_, _ = w.Write([]byte(`{}`))
	})
	ctx := context.Background()
	id, err := h.Upsert(ctx, "", Message{Content: "hi", Users: []string{"111111111111111111"}})
	if err != nil || id != "999999999999999999" {
		t.Fatalf("post: %v %q", err, id)
	}
	if _, err := h.Upsert(ctx, id, Message{Content: "hi again"}); err != nil {
		t.Fatal(err)
	}
	if len(*calls) != 2 || (*calls)[0].query != "wait=true" || (*calls)[1].method != http.MethodPatch ||
		!strings.HasSuffix((*calls)[1].path, "/messages/999999999999999999") {
		t.Fatalf("calls: %+v", *calls)
	}
	am := (*calls)[0].body["allowed_mentions"].(map[string]any)
	if len(am["parse"].([]any)) != 0 || am["users"].([]any)[0] != "111111111111111111" {
		t.Fatalf("allowed_mentions: %v", am)
	}
}

func TestDeletedMessageIsPostedAgain(t *testing.T) {
	h, calls := fake(t, func(w http.ResponseWriter, c call) {
		if c.method == http.MethodPatch {
			w.WriteHeader(http.StatusNotFound)
			return
		}
		_, _ = w.Write([]byte(`{"id":"888888888888888888"}`))
	})
	id, err := h.Upsert(context.Background(), "777777777777777777", Message{Content: "x"})
	if err != nil || id != "888888888888888888" || len(*calls) != 2 {
		t.Fatalf("%v %q %d", err, id, len(*calls))
	}
}

func TestRateLimitWaitsAndRetries(t *testing.T) {
	n := 0
	h, _ := fake(t, func(w http.ResponseWriter, c call) {
		n++
		if n == 1 {
			w.WriteHeader(http.StatusTooManyRequests)
			_, _ = w.Write([]byte(`{"retry_after":0.01}`))
			return
		}
		_, _ = w.Write([]byte(`{"id":"999999999999999999"}`))
	})
	if _, err := h.Post(context.Background(), Message{Content: "x"}); err != nil || n != 2 {
		t.Fatalf("%v after %d calls", err, n)
	}
}

func TestErrorsHideToken(t *testing.T) {
	h, _ := fake(t, func(w http.ResponseWriter, c call) { w.WriteHeader(http.StatusInternalServerError) })
	_, err := h.Post(context.Background(), Message{Content: "x"})
	if err == nil || strings.Contains(err.Error(), h.token) {
		t.Fatalf("error %v", err)
	}
	h.base = "http://127.0.0.1:1"
	_, err = h.Post(context.Background(), Message{Content: "x"})
	if err == nil || strings.Contains(err.Error(), h.token) {
		t.Fatalf("network error %v", err)
	}
}
