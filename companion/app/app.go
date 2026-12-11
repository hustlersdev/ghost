// Package app is the companion's work: read what the game saved, post it to Discord, and leave the game an inbox.
package app

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"

	"github.com/hustlersdev/ghost/companion/export"
	"github.com/hustlersdev/ghost/companion/luasv"
	"github.com/hustlersdev/ghost/companion/render"
	"github.com/hustlersdev/ghost/companion/store"
	"github.com/hustlersdev/ghost/companion/webhook"
)

// InboxVersion is the inbox schema this build writes.
const InboxVersion = 1

// Poster is the part of a webhook the companion uses.
type Poster interface {
	Upsert(ctx context.Context, id string, m webhook.Message) (string, error)
	Post(ctx context.Context, m webhook.Message) (string, error)
}

// App holds one companion's settings and state.
type App struct {
	Dir    *store.Dir
	Config *store.Config
	State  *store.State
	Hook   Poster
	HookID string
	Now    func() time.Time
	Log    func(format string, args ...any)

	seen   map[string]stamp // saved file -> size and time when last read
	blocks map[string]*export.Block
}

type stamp struct {
	size int64
	mod  time.Time
}

// Status is a one-line account of the last pass, for the tray or the console.
type Status struct {
	Guild   string
	Role    string // "publishing", "standing by", "no publisher", "no webhook"
	Carried int
	Posted  int
	Problem string
}

// SavedFiles lists every GHOST.lua under the game's WTF\Account folders.
func SavedFiles(wow string) []string {
	files, _ := filepath.Glob(filepath.Join(wow, "WTF", "Account", "*", "SavedVariables", "GHOST.lua"))
	sort.Strings(files)
	return files
}

// InboxPath is where the game loads the inbox from.
func InboxPath(wow string) string {
	return filepath.Join(wow, "Interface", "AddOns", "GHOST", "Inbox.lua")
}

// Pass reads any saved file that changed and has stopped changing, then publishes and writes the inbox. It is
// called every few seconds; a pass with nothing new still sends reminders that have come due.
func (a *App) Pass(ctx context.Context) (Status, error) {
	if a.seen == nil {
		a.seen, a.blocks = map[string]stamp{}, map[string]*export.Block{}
	}
	var st Status
	changed := false
	for _, f := range SavedFiles(a.Config.WoW) {
		info, err := os.Stat(f)
		if err != nil {
			continue
		}
		now := stamp{info.Size(), info.ModTime()}
		if prev, ok := a.seen[f]; ok && prev == now {
			continue
		}
		// The game writes the file in one go on logout or reload; a file younger than two seconds may still be
		// growing, so it waits for the next pass.
		if a.Now().Sub(info.ModTime()) < 2*time.Second {
			continue
		}
		blocks, err := readSaved(f)
		if errors.Is(err, export.ErrVersion) {
			st.Problem = "GHOST is newer than this companion · update the companion"
		} else if err != nil {
			a.Log("%s: %v", filepath.Base(filepath.Dir(filepath.Dir(f))), err)
			continue
		}
		a.seen[f] = now
		for _, b := range blocks {
			if old := a.blocks[b.Key]; old == nil || b.At >= old.At {
				a.blocks[b.Key] = b
			}
			n, err := a.Dir.Keep(a.State, b.Key, b.Entries)
			if err != nil {
				return st, err
			}
			st.Carried += n
			changed = true
		}
	}
	newest := a.newest()
	if newest == nil {
		return st, nil
	}
	st.Guild = newest.Guild
	posted, role, err := a.publish(ctx, newest)
	st.Posted, st.Role = posted, role
	if err != nil {
		st.Problem = err.Error()
	}
	if changed || posted > 0 {
		if err := a.writeInbox(newest); err != nil {
			return st, err
		}
	}
	return st, a.Dir.SaveState(a.State)
}

func (a *App) newest() *export.Block {
	var best *export.Block
	for _, b := range a.blocks {
		if best == nil || b.At > best.At {
			best = b
		}
	}
	return best
}

func readSaved(path string) ([]*export.Block, error) {
	src, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	g, err := luasv.Parse(src)
	if err != nil {
		return nil, err
	}
	return export.Read(g)
}

// publish posts and edits this guild's messages when this companion is the guild's publisher.
func (a *App) publish(ctx context.Context, b *export.Block) (int, string, error) {
	switch {
	case a.Hook == nil:
		return 0, "no webhook", nil
	case b.Publisher == "":
		return 0, "no publisher", nil
	case b.Publisher != a.Config.CID:
		return 0, "standing by", nil
	}
	posts := a.State.Posts[b.Key]
	if posts == nil {
		posts = map[string]store.Post{}
		a.State.Posts[b.Key] = posts
	}
	// A post another publisher made through the same webhook is edited, not posted again.
	// Its reminders already due were sent by that publisher, so they are not sent again.
	adopted := map[string]bool{}
	for shared, p := range b.Posts {
		key := stateKey(shared)
		if _, ok := posts[key]; !ok && p.Hook == a.HookID {
			posts[key] = store.Post{Msg: p.Msg}
			adopted[shared] = true
		}
	}
	n := 0
	upsert := func(key string, m webhook.Message) error {
		h := hash(m)
		old := posts[key]
		if old.Msg != "" && old.Hash == h {
			return nil
		}
		id, err := a.Hook.Upsert(ctx, old.Msg, m)
		if err != nil {
			return err
		}
		posts[key] = store.Post{Msg: id, Hash: h}
		n++
		return nil
	}
	now := a.Now().Unix()
	teams := map[string]string{}
	for _, e := range b.Events {
		teams[e.Team] = e.TeamName
		start := b.ToUnix(e.Start)
		if start < now-86400 {
			continue
		}
		if err := upsert("ev:"+e.ID, render.Event(b, e)); err != nil {
			return n, "publishing", err
		}
		if e.Locked {
			continue
		}
		// A day before and an hour before; each only inside its own window, so a companion started late sends
		// one reminder, not both.
		for _, r := range []struct {
			label         string
			before, until int64
		}{{"starts", 86400, 3600}, {"starts", 3600, 0}} {
			key := fmt.Sprintf("%s/%s/%d", b.Key, e.ID, r.before)
			if a.State.Reminded[key] || now < start-r.before || now >= start-r.until {
				continue
			}
			a.State.Reminded[key] = true
			if adopted[e.ID] {
				continue
			}
			if m, ok := render.Reminder(b, e, r.label); ok {
				if _, err := a.Hook.Post(ctx, m); err != nil {
					return n, "publishing", err
				}
				n++
			}
		}
	}
	for _, night := range b.Done {
		if err := upsert("night:"+night.ID, render.Summary(b, night, teams[night.Team])); err != nil {
			return n, "publishing", err
		}
	}
	if err := upsert("schedule", render.Schedule(b)); err != nil {
		return n, "publishing", err
	}
	return n, "publishing", nil
}

// Post ids travel to the addon keyed by event id. The schedule and the night summaries ride along under keys
// that no event id takes, so a new publisher edits those too instead of posting them again.
const (
	sharedSchedule = "_schedule"
	sharedNight    = "_n:"
)

func stateKey(shared string) string {
	switch {
	case shared == sharedSchedule:
		return "schedule"
	case strings.HasPrefix(shared, sharedNight):
		return "night:" + strings.TrimPrefix(shared, sharedNight)
	}
	return "ev:" + shared
}

func hash(m webhook.Message) string {
	data, _ := json.Marshal(m)
	sum := sha256.Sum256(data)
	return hex.EncodeToString(sum[:8])
}

// writeInbox leaves the game what the companion knows: what it has carried (so the officer's Waiting count
// falls), which companion this is, and the posts it made, so another publisher can take them over.
func (a *App) writeInbox(b *export.Block) error {
	sum := map[string]any{}
	for author, s := range a.State.Sum[b.Key] {
		sum[author] = s
	}
	// Only posts for what the addon still shows go back, which keeps the inbox under the addon's limit of 500.
	posts := map[string]any{}
	share := func(shared string) {
		if p := a.State.Posts[b.Key][stateKey(shared)]; p.Msg != "" && len(posts) < 500 {
			posts[shared] = p.Msg
		}
	}
	share(sharedSchedule)
	for _, e := range b.Events {
		share(e.ID)
	}
	for _, n := range b.Done {
		share(sharedNight + n.ID)
	}
	inbox := map[string]any{
		"v": InboxVersion, "guild": b.Guild, "at": a.Now().Unix(), "cid": a.Config.CID,
		"sum": sum, "links": map[string]any{}, "entries": []any{},
	}
	if a.HookID != "" {
		inbox["hook"] = a.HookID
	}
	if b.Publisher == a.Config.CID {
		inbox["posts"] = posts
	}
	src, err := luasv.Write("GHOST_INBOX", inbox)
	if err != nil {
		return err
	}
	path := InboxPath(a.Config.WoW)
	if _, err := os.Stat(filepath.Dir(path)); err != nil {
		return fmt.Errorf("GHOST is not installed in %s", filepath.Dir(path))
	}
	return store.WriteAtomic(path, src, 0o644)
}
