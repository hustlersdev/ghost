// Package webhook posts and edits messages through one Discord channel webhook.
//
// A webhook URL is a write key to one channel, so it is checked to be Discord's own address before anything is
// sent, and it never appears in an error or a log line. Mentions are limited to the user and role ids a message
// names; @everyone and @here never ping.
package webhook

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"strconv"
	"time"
)

// ErrGone means the message was deleted in Discord; the caller posts it fresh.
var ErrGone = errors.New("webhook: message no longer exists")

// ErrBadURL means the text is not a Discord webhook address.
var ErrBadURL = errors.New("webhook: not a Discord webhook address")

var pathRE = regexp.MustCompile(`^/api(?:/v\d+)?/webhooks/(\d{17,20})/([A-Za-z0-9_-]{30,100})$`)

var hosts = map[string]bool{
	"discord.com": true, "discordapp.com": true, "ptb.discord.com": true, "canary.discord.com": true,
}

// Hook is a parsed webhook. Its token is private to this package.
type Hook struct {
	ID    string
	token string
	base  string // https://discord.com/api/v10, replaced only in tests
	http  *http.Client
}

// Parse checks a pasted webhook address and returns the hook.
func Parse(raw string) (*Hook, error) {
	u, err := url.Parse(raw)
	if err != nil || u.Scheme != "https" || !hosts[u.Hostname()] || u.Port() != "" || u.User != nil {
		return nil, ErrBadURL
	}
	m := pathRE.FindStringSubmatch(u.Path)
	if m == nil {
		return nil, ErrBadURL
	}
	return &Hook{ID: m[1], token: m[2], base: "https://discord.com/api/v10",
		http: &http.Client{Timeout: 20 * time.Second}}, nil
}

// String never shows the token.
func (h *Hook) String() string { return "webhook " + h.ID }

// Message is what gets posted. Users and Roles are the ids allowed to ping.
type Message struct {
	Content string
	Embeds  []Embed
	Users   []string
	Roles   []string
}

// Embed is a Discord embed.
type Embed struct {
	Title       string  `json:"title,omitempty"`
	Description string  `json:"description,omitempty"`
	Color       int     `json:"color,omitempty"`
	Fields      []Field `json:"fields,omitempty"`
	Footer      *Footer `json:"footer,omitempty"`
	Timestamp   string  `json:"timestamp,omitempty"`
}

// Field is one embed field.
type Field struct {
	Name   string `json:"name"`
	Value  string `json:"value"`
	Inline bool   `json:"inline,omitempty"`
}

// Footer is an embed footer.
type Footer struct {
	Text string `json:"text"`
}

func (m Message) body() ([]byte, error) {
	users, roles := m.Users, m.Roles
	if users == nil {
		users = []string{}
	}
	if roles == nil {
		roles = []string{}
	}
	return json.Marshal(map[string]any{
		"content": m.Content,
		"embeds":  m.Embeds,
		"allowed_mentions": map[string]any{
			"parse": []string{}, "users": users, "roles": roles,
		},
	})
}

// Post sends a new message and returns its id.
func (h *Hook) Post(ctx context.Context, m Message) (string, error) {
	var out struct {
		ID string `json:"id"`
	}
	err := h.do(ctx, http.MethodPost, fmt.Sprintf("%s/webhooks/%s/%s?wait=true", h.base, h.ID, h.token), m, &out)
	if err != nil {
		return "", err
	}
	if out.ID == "" {
		return "", errors.New("webhook: Discord returned no message id")
	}
	return out.ID, nil
}

// Edit replaces a message this webhook posted. It returns ErrGone when the message was deleted.
func (h *Hook) Edit(ctx context.Context, id string, m Message) error {
	if !regexp.MustCompile(`^\d{17,20}$`).MatchString(id) {
		return ErrGone
	}
	return h.do(ctx, http.MethodPatch, fmt.Sprintf("%s/webhooks/%s/%s/messages/%s", h.base, h.ID, h.token, id), m, nil)
}

// Upsert edits the message when there is one and posts a new one when there is none or it was deleted.
func (h *Hook) Upsert(ctx context.Context, id string, m Message) (string, error) {
	if id != "" {
		err := h.Edit(ctx, id, m)
		if err == nil {
			return id, nil
		}
		if !errors.Is(err, ErrGone) {
			return id, err
		}
	}
	return h.Post(ctx, m)
}

func (h *Hook) do(ctx context.Context, method, target string, m Message, out any) error {
	body, err := m.body()
	if err != nil {
		return err
	}
	for attempt := 0; attempt < 4; attempt++ {
		req, err := http.NewRequestWithContext(ctx, method, target, bytes.NewReader(body))
		if err != nil {
			return errors.New("webhook: bad request")
		}
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("User-Agent", "GHOST-Companion (https://github.com/hustlersdev/ghost)")
		resp, err := h.http.Do(req)
		if err != nil {
			// The error text from net/http names the URL, which holds the token.
			return fmt.Errorf("%s: Discord unreachable", h)
		}
		data, _ := io.ReadAll(io.LimitReader(resp.Body, 1<<20))
		resp.Body.Close()
		switch {
		case resp.StatusCode == http.StatusTooManyRequests:
			wait := retryAfter(resp.Header.Get("Retry-After"), data)
			select {
			case <-ctx.Done():
				return ctx.Err()
			case <-time.After(wait):
			}
			continue
		case resp.StatusCode == http.StatusNotFound && method == http.MethodPatch:
			return ErrGone
		case resp.StatusCode == http.StatusNotFound || resp.StatusCode == http.StatusUnauthorized:
			return fmt.Errorf("%s: Discord says the webhook no longer exists; paste a new one", h)
		case resp.StatusCode >= 300:
			return fmt.Errorf("%s: Discord answered %d", h, resp.StatusCode)
		}
		if out != nil {
			if err := json.Unmarshal(data, out); err != nil {
				return fmt.Errorf("%s: unreadable answer from Discord", h)
			}
		}
		return nil
	}
	return fmt.Errorf("%s: still rate limited after retries", h)
}

func retryAfter(header string, body []byte) time.Duration {
	var rl struct {
		RetryAfter float64 `json:"retry_after"`
	}
	secs := 1.0
	if json.Unmarshal(body, &rl) == nil && rl.RetryAfter > 0 {
		secs = rl.RetryAfter
	} else if f, err := strconv.ParseFloat(header, 64); err == nil && f > 0 {
		secs = f
	}
	if secs > 60 {
		secs = 60
	}
	return time.Duration(secs * float64(time.Second))
}

// ForTest returns a hook that sends to base, a stand-in for Discord in tests, with the client given. Nothing in
// the companion calls it; a real hook only ever comes from Parse.
func ForTest(base string, client *http.Client) *Hook {
	return &Hook{ID: "123456789012345678", token: "test-token-not-secret-0123456789", base: base, http: client}
}
