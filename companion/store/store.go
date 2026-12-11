// Package store keeps the companion's own files in %LOCALAPPDATA%\GHOST: its settings, with the webhook
// encrypted for the Windows user, what it has posted, and every ledger entry it has carried, for the bot to take
// later. Nothing here goes into the game's folders.
package store

import (
	"bufio"
	"crypto/rand"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"

	"github.com/hustlersdev/ghost/companion/export"
)

// Protector encrypts secrets at rest. On Windows it is DPAPI for the current user.
type Protector interface {
	Protect([]byte) ([]byte, error)
	Unprotect([]byte) ([]byte, error)
}

// Config is what setup asks for.
type Config struct {
	WoW     string `json:"wow"`     // the game's folder, holding WTF and Interface
	CID     string `json:"cid"`     // this companion's id, random, made once
	Webhook string `json:"webhook"` // encrypted, base64
}

// Post is one message this companion keeps up to date.
type Post struct {
	Msg  string `json:"msg"`
	Hash string `json:"hash"`
}

// State is what the companion has done, per guild key.
type State struct {
	Posts    map[string]map[string]Post  `json:"posts"`    // guild -> event, night or "schedule" -> post
	Reminded map[string]bool             `json:"reminded"` // guild/event/label
	Sum      map[string]map[string]int64 `json:"sum"`      // guild -> author -> highest number carried
}

// Dir is the companion's folder.
type Dir struct {
	Path string
	Prot Protector
}

// Default returns %LOCALAPPDATA%\GHOST.
func Default(p Protector) (*Dir, error) {
	base, err := os.UserCacheDir() // %LOCALAPPDATA% on Windows
	if err != nil {
		return nil, err
	}
	d := &Dir{Path: filepath.Join(base, "GHOST"), Prot: p}
	return d, os.MkdirAll(d.Path, 0o700)
}

// LoadConfig reads the settings, making a companion id the first time.
func (d *Dir) LoadConfig() (*Config, error) {
	c := &Config{}
	if err := readJSON(filepath.Join(d.Path, "config.json"), c); err != nil && !errors.Is(err, os.ErrNotExist) {
		return nil, err
	}
	if c.CID == "" {
		b := make([]byte, 8)
		if _, err := rand.Read(b); err != nil {
			return nil, err
		}
		c.CID = hex.EncodeToString(b)
		if err := d.SaveConfig(c); err != nil {
			return nil, err
		}
	}
	return c, nil
}

// SaveConfig writes the settings.
func (d *Dir) SaveConfig(c *Config) error { return writeJSON(filepath.Join(d.Path, "config.json"), c) }

// SetWebhook encrypts and stores the webhook address.
func (d *Dir) SetWebhook(c *Config, url string) error {
	enc, err := d.Prot.Protect([]byte(url))
	if err != nil {
		return err
	}
	c.Webhook = base64.StdEncoding.EncodeToString(enc)
	return d.SaveConfig(c)
}

// Webhook decrypts the stored webhook address, or returns "" when there is none.
func (d *Dir) Webhook(c *Config) (string, error) {
	if c.Webhook == "" {
		return "", nil
	}
	raw, err := base64.StdEncoding.DecodeString(c.Webhook)
	if err != nil {
		return "", err
	}
	plain, err := d.Prot.Unprotect(raw)
	return string(plain), err
}

// LoadState reads what the companion has done.
func (d *Dir) LoadState() (*State, error) {
	s := &State{}
	if err := readJSON(filepath.Join(d.Path, "state.json"), s); err != nil && !errors.Is(err, os.ErrNotExist) {
		return nil, err
	}
	if s.Posts == nil {
		s.Posts = map[string]map[string]Post{}
	}
	if s.Reminded == nil {
		s.Reminded = map[string]bool{}
	}
	if s.Sum == nil {
		s.Sum = map[string]map[string]int64{}
	}
	return s, nil
}

// SaveState writes it back.
func (d *Dir) SaveState(s *State) error { return writeJSON(filepath.Join(d.Path, "state.json"), s) }

// Keep appends entries the companion has not carried before to entries-<guild>.jsonl and raises the guild's sum.
// It returns how many were new.
func (d *Dir) Keep(s *State, guild string, entries []export.Entry) (int, error) {
	sum := s.Sum[guild]
	if sum == nil {
		sum = map[string]int64{}
		s.Sum[guild] = sum
	}
	var fresh []export.Entry
	for _, e := range entries {
		if e.S >= export.BotSeq || e.S <= sum[e.A] {
			continue
		}
		fresh = append(fresh, e)
	}
	if len(fresh) == 0 {
		return 0, nil
	}
	f, err := os.OpenFile(filepath.Join(d.Path, "entries-"+safe(guild)+".jsonl"),
		os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0o600)
	if err != nil {
		return 0, err
	}
	w := bufio.NewWriter(f)
	enc := json.NewEncoder(w)
	for _, e := range fresh {
		if err := enc.Encode(e); err != nil {
			f.Close()
			return 0, err
		}
	}
	if err := w.Flush(); err != nil {
		f.Close()
		return 0, err
	}
	if err := f.Close(); err != nil {
		return 0, err
	}
	for _, e := range fresh {
		if e.S > sum[e.A] {
			sum[e.A] = e.S
		}
	}
	return len(fresh), nil
}

func safe(s string) string {
	out := []byte(s)
	for i, c := range out {
		if !(c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' || c == '-' || c == '_') {
			out[i] = '_'
		}
	}
	return string(out)
}

func readJSON(path string, v any) error {
	data, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	return json.Unmarshal(data, v)
}

// WriteAtomic writes a file through a temporary file in the same folder and a rename, so a reader never sees half.
func WriteAtomic(path string, data []byte, perm os.FileMode) error {
	tmp, err := os.CreateTemp(filepath.Dir(path), ".ghost-*")
	if err != nil {
		return err
	}
	name := tmp.Name()
	if _, err := tmp.Write(data); err != nil {
		tmp.Close()
		os.Remove(name)
		return err
	}
	if err := tmp.Close(); err != nil {
		os.Remove(name)
		return err
	}
	if err := os.Chmod(name, perm); err != nil {
		os.Remove(name)
		return err
	}
	if err := os.Rename(name, path); err != nil {
		os.Remove(name)
		return err
	}
	return nil
}

func writeJSON(path string, v any) error {
	data, err := json.MarshalIndent(v, "", "  ")
	if err != nil {
		return err
	}
	return WriteAtomic(path, data, 0o600)
}
