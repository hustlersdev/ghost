package export

import (
	"errors"
	"math"
	"sort"

	"github.com/hustlersdev/ghost/companion/luasv"
)

const (
	Version = 1
	BotSeq  = 1000000000
)

var ErrVersion = errors.New("export: newer schema, update the companion")

type Entry struct {
	A string         `json:"a"`
	S int64          `json:"s"`
	T int64          `json:"t"`
	K string         `json:"k"`
	D map[string]any `json:"d,omitempty"`
}

type Member struct {
	Name      string
	Class     string
	Rank      int
	Ghost     bool
	Version   string
	Seen      int64
	Discord   string
	DiscordID string
}

type Rank struct {
	Name    string
	Officer bool
}

type Event struct {
	ID, Kind, Team, TeamName, Title string
	Start                           int64
	Minutes, Size                   int
	Locked                          bool
	Going, Absent, Reserve, Bench   []string
	Fill, Unanswered                []string
	Late                            []Late
	Roles                           map[string][2]int
	Role                            string
}

type Late struct {
	Key string
	ETA int64
}

type Night struct {
	ID, Team                     string
	Start                        int64
	Present, Late, Absent, Bench []string
	Loot                         []Loot
}

type Loot struct {
	ID            int64
	Item, To, How string
	At            int64
}

type Block struct {
	V               int
	Addon           string
	Guild           string
	Key             string
	At              int64
	Wall            int64
	By              string
	Officer         bool
	Entries         []Entry
	More            int
	InboxAt         int64
	Roster          map[string]Member
	Ranks           map[int]Rank
	Events          []Event
	Done            []Night
	Publisher, Hook string
	Posts           map[string]Post
}

type Post struct{ Msg, Hook string }

func (b *Block) ToUnix(wall int64) int64 { return wall - (b.Wall - b.At) }

func Read(globals map[string]any) ([]*Block, error) {
	db, _ := globals["GHOSTDB"].(*luasv.Table)
	all, _ := db.Get("export").(*luasv.Table)
	if all == nil {
		return nil, nil
	}
	keys := make([]string, 0, len(all.Str))
	for k := range all.Str {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	var out []*Block
	var verr error
	for _, key := range keys {
		t, ok := all.Str[key].(*luasv.Table)
		if !ok {
			continue
		}
		b, err := readBlock(key, t)
		if err != nil {
			verr = err
			continue
		}
		out = append(out, b)
	}
	return out, verr
}

func readBlock(key string, t *luasv.Table) (*Block, error) {
	v, _ := num(t.Get("v"))
	if v != Version {
		return nil, ErrVersion
	}
	b := &Block{
		V: Version, Key: key,
		Addon: str(t.Get("addon"), 32), Guild: str(t.Get("guild"), 64), By: str(t.Get("by"), 64),
		Officer: t.Get("officer") == true,
		Roster:  map[string]Member{}, Ranks: map[int]Rank{},
	}
	b.At, _ = num(t.Get("at"))
	b.Wall, _ = num(t.Get("wall"))
	if b.Wall == 0 {
		b.Wall = b.At
	}
	more, _ := num(t.Get("more"))
	b.More = int(more)
	b.InboxAt, _ = num(t.Get("inboxAt"))
	if b.Guild == "" || b.At <= 0 {
		return nil, errors.New("export: block without guild or time")
	}
	if list, ok := t.Get("entries").(*luasv.Table); ok {
		for i := 1; i <= list.Len(); i++ {
			if e, ok := readEntry(list.Index(float64(i))); ok {
				b.Entries = append(b.Entries, e)
			}
		}
	}
	if roster, ok := t.Get("roster").(*luasv.Table); ok {
		for k, raw := range roster.Str {
			m, ok := raw.(*luasv.Table)
			if !ok || len(k) > 64 {
				continue
			}
			rank, _ := num(m.Get("r"))
			seen, _ := num(m.Get("seen"))
			b.Roster[k] = Member{
				Name: str(m.Get("n"), 64), Class: str(m.Get("c"), 32), Rank: int(rank), Ghost: m.Get("g") == true,
				Version: str(m.Get("v"), 32), Seen: seen, Discord: str(m.Get("dn"), 40),
				DiscordID: digits(m.Get("did"), 17, 20),
			}
		}
	}
	if ranks, ok := t.Get("ranks").(*luasv.Table); ok {
		for i, raw := range ranks.Num {
			if r, ok := raw.(*luasv.Table); ok && i >= 0 && i < 32 {
				b.Ranks[int(i)] = Rank{Name: str(r.Get("n"), 64), Officer: r.Get("officer") == true}
			}
		}
	}
	if view, ok := t.Get("view").(*luasv.Table); ok {
		b.Events = readEvents(view.Get("events"))
		b.Done = readNights(view.Get("done"))
	}
	if pub, ok := t.Get("publisher").(*luasv.Table); ok {
		b.Publisher, b.Hook = str(pub.Get("cid"), 32), digits(pub.Get("hook"), 17, 20)
	}
	b.Posts = map[string]Post{}
	if posts, ok := t.Get("posts").(*luasv.Table); ok {
		for ev, raw := range posts.Str {
			if p, ok := raw.(*luasv.Table); ok && len(ev) <= 64 {
				if msg := digits(p.Get("msg"), 17, 20); msg != "" {
					b.Posts[ev] = Post{Msg: msg, Hook: digits(p.Get("hook"), 17, 20)}
				}
			}
		}
	}
	return b, nil
}

func readEntry(raw any) (Entry, bool) {
	t, ok := raw.(*luasv.Table)
	if !ok {
		return Entry{}, false
	}
	e := Entry{A: str(t.Get("a"), 64), K: str(t.Get("k"), 32)}
	var ok1, ok2 bool
	e.S, ok1 = num(t.Get("s"))
	e.T, ok2 = num(t.Get("t"))
	if e.A == "" || e.K == "" || !ok1 || !ok2 || e.S < 1 {
		return Entry{}, false
	}
	if d, ok := t.Get("d").(*luasv.Table); ok {
		e.D = plain(d, 0).(map[string]any)
	}
	return e, true
}

func plain(v any, depth int) any {
	t, ok := v.(*luasv.Table)
	if !ok {
		if f, ok := v.(float64); ok && (math.IsNaN(f) || math.IsInf(f, 0)) {
			return nil
		}
		return v
	}
	out := map[string]any{}
	if depth > 16 {
		return out
	}
	for k, x := range t.Str {
		out[k] = plain(x, depth+1)
	}
	for k, x := range t.Num {
		out[luasvKey(k)] = plain(x, depth+1)
	}
	return out
}

func luasvKey(f float64) string {
	b, _ := luasv.Write("k", f)
	return string(b[4 : len(b)-1])
}

func readEvents(raw any) []Event {
	list, _ := raw.(*luasv.Table)
	var out []Event
	for i := 1; i <= list.Len() && i <= 200; i++ {
		t, ok := list.Index(float64(i)).(*luasv.Table)
		if !ok {
			continue
		}
		start, _ := num(t.Get("start"))
		minutes, _ := num(t.Get("minutes"))
		size, _ := num(t.Get("size"))
		e := Event{
			ID: str(t.Get("id"), 64), Kind: str(t.Get("kind"), 16), Team: str(t.Get("team"), 64),
			TeamName: str(t.Get("teamName"), 64), Title: str(t.Get("title"), 120),
			Start: start, Minutes: int(minutes), Size: int(size), Locked: t.Get("locked") == true,
			Going: keys(t.Get("going")), Absent: keys(t.Get("absent")), Reserve: keys(t.Get("reserve")),
			Bench: keys(t.Get("bench")), Fill: keys(t.Get("fill")), Unanswered: keys(t.Get("unanswered")),
			Roles: map[string][2]int{}, Role: digits(t.Get("role"), 17, 20),
		}
		if late, ok := t.Get("late").(*luasv.Table); ok {
			for j := 1; j <= late.Len(); j++ {
				if l, ok := late.Index(float64(j)).(*luasv.Table); ok {
					eta, _ := num(l.Index(2))
					e.Late = append(e.Late, Late{Key: str(l.Index(1), 64), ETA: eta})
				}
			}
		}
		if roles, ok := t.Get("roles").(*luasv.Table); ok {
			for _, role := range []string{"tank", "healer", "damage"} {
				if r, ok := roles.Get(role).(*luasv.Table); ok {
					have, _ := num(r.Index(1))
					want, _ := num(r.Index(2))
					e.Roles[role] = [2]int{int(have), int(want)}
				}
			}
		}
		if e.ID != "" && e.Start > 0 {
			out = append(out, e)
		}
	}
	return out
}

func readNights(raw any) []Night {
	list, _ := raw.(*luasv.Table)
	var out []Night
	for i := 1; i <= list.Len() && i <= 50; i++ {
		t, ok := list.Index(float64(i)).(*luasv.Table)
		if !ok {
			continue
		}
		start, _ := num(t.Get("start"))
		n := Night{
			ID: str(t.Get("id"), 64), Team: str(t.Get("team"), 64), Start: start,
			Present: keys(t.Get("present")), Late: keys(t.Get("late")), Absent: keys(t.Get("absent")),
			Bench: keys(t.Get("bench")),
		}
		if loot, ok := t.Get("loot").(*luasv.Table); ok {
			for j := 1; j <= loot.Len() && j <= 100; j++ {
				if l, ok := loot.Index(float64(j)).(*luasv.Table); ok {
					id, _ := num(l.Get("id"))
					at, _ := num(l.Get("at"))
					n.Loot = append(n.Loot, Loot{ID: id, Item: str(l.Get("item"), 200), To: str(l.Get("to"), 64),
						How: str(l.Get("how"), 64), At: at})
				}
			}
		}
		if n.ID != "" {
			out = append(out, n)
		}
	}
	return out
}

func keys(raw any) []string {
	t, _ := raw.(*luasv.Table)
	var out []string
	for i := 1; i <= t.Len() && i <= 200; i++ {
		if s := str(t.Index(float64(i)), 64); s != "" {
			out = append(out, s)
		}
	}
	return out
}

func digits(v any, lo, hi int) string {
	s, _ := v.(string)
	if len(s) < lo || len(s) > hi {
		return ""
	}
	for i := 0; i < len(s); i++ {
		if s[i] < '0' || s[i] > '9' {
			return ""
		}
	}
	return s
}

func str(v any, max int) string {
	s, _ := v.(string)
	if len(s) > max {
		return ""
	}
	return s
}

func num(v any) (int64, bool) {
	f, ok := v.(float64)
	if !ok || math.IsNaN(f) || math.IsInf(f, 0) || math.Abs(f) > 1<<53 {
		return 0, false
	}
	return int64(f), true
}
