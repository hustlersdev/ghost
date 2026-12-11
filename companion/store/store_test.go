package store

import (
	"bytes"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"

	"github.com/hustlersdev/ghost/companion/export"
)

type xor struct{}

func (xor) Protect(b []byte) ([]byte, error)   { return flip(b), nil }
func (xor) Unprotect(b []byte) ([]byte, error) { return flip(b), nil }
func flip(b []byte) []byte {
	out := make([]byte, len(b))
	for i := range b {
		out[i] = b[i] ^ 0x5a
	}
	return out
}

func TestConfigKeepsWebhookEncrypted(t *testing.T) {
	d := &Dir{Path: t.TempDir(), Prot: xor{}}
	c, err := d.LoadConfig()
	if err != nil || len(c.CID) != 16 {
		t.Fatalf("%v %q", err, c.CID)
	}
	url := "https://discord.com/api/webhooks/1/secret-token"
	if err := d.SetWebhook(c, url); err != nil {
		t.Fatal(err)
	}
	raw, _ := os.ReadFile(filepath.Join(d.Path, "config.json"))
	if bytes.Contains(raw, []byte("secret-token")) {
		t.Fatal("webhook stored in clear")
	}
	again, _ := d.LoadConfig()
	if got, _ := d.Webhook(again); got != url || again.CID != c.CID {
		t.Fatalf("got %q", got)
	}
}

func TestKeepCarriesEachEntryOnce(t *testing.T) {
	d := &Dir{Path: t.TempDir(), Prot: xor{}}
	s, _ := d.LoadState()
	es := []export.Entry{{A: "A", S: 1, T: 1, K: "answer"}, {A: "A", S: 2, T: 2, K: "answer"},
		{A: "B", S: 1, T: 3, K: "answer"}, {A: "A", S: export.BotSeq + 1, T: 4, K: "answer"}}
	if n, err := d.Keep(s, "Hostiles-Forever", es); err != nil || n != 3 {
		t.Fatalf("%v %d", err, n)
	}
	if n, _ := d.Keep(s, "Hostiles-Forever", es); n != 0 {
		t.Fatalf("kept again: %d", n)
	}
	if s.Sum["Hostiles-Forever"]["A"] != 2 || s.Sum["Hostiles-Forever"]["B"] != 1 {
		t.Fatalf("sum %v", s.Sum)
	}
	data, _ := os.ReadFile(filepath.Join(d.Path, "entries-Hostiles-Forever.jsonl"))
	if strings.Count(string(data), "\n") != 3 {
		t.Fatalf("file:\n%s", data)
	}
}

func TestDPAPIRoundTrip(t *testing.T) {
	if runtime.GOOS != "windows" {
		t.Skip("DPAPI is Windows only")
	}
	p := NewProtector()
	enc, err := p.Protect([]byte("secret"))
	if err != nil || bytes.Contains(enc, []byte("secret")) {
		t.Fatalf("%v", err)
	}
	dec, err := p.Unprotect(enc)
	if err != nil || string(dec) != "secret" {
		t.Fatalf("%v %q", err, dec)
	}
}
