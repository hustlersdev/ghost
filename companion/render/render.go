// Package render turns the addon's view of the guild into Discord messages. It counts a night the way the addon
// does: the headline is everyone going or late against the size, roles compare going plus late with the team's
// targets, and reasons never appear.
package render

import (
	"fmt"
	"sort"
	"strings"

	"github.com/hustlersdev/ghost/companion/export"
	"github.com/hustlersdev/ghost/companion/webhook"
)

// Colours: open, locked, finished.
const (
	colourOpen   = 0x3BA55C
	colourLocked = 0x747F8D
	colourDone   = 0x5865F2
	maxField     = 1000
)

// Event renders one upcoming night or event. Edits never ping in Discord, so the post names people without
// mentioning them; reminders are what ping.
func Event(b *export.Block, e export.Event) webhook.Message {
	start := b.ToUnix(e.Start)
	title := e.Title
	if title == "" {
		title = e.TeamName
	}
	if e.TeamName != "" && e.Title != "" && e.TeamName != e.Title {
		title = e.Title + " · " + e.TeamName
	}
	head := fmt.Sprintf("<t:%d:F> · <t:%d:R>", start, start)
	if e.Size > 0 {
		head += fmt.Sprintf("\n**%d of %d**", len(e.Going)+len(e.Late), e.Size)
	}
	if roles := roleLine(e.Roles); roles != "" {
		head += " · " + roles
	}
	state := "Answer in game with GHOST"
	colour := colourOpen
	if e.Locked {
		state = fmt.Sprintf("Locked · <t:%d:t>", start)
		colour = colourLocked
	}
	emb := webhook.Embed{Title: title, Description: head + "\n" + state, Color: colour,
		Footer: &webhook.Footer{Text: "GHOST"}}
	add := func(name string, keys []string) {
		if len(keys) > 0 {
			emb.Fields = append(emb.Fields, webhook.Field{Name: fmt.Sprintf("%s (%d)", name, len(keys)),
				Value: names(b, keys), Inline: true})
		}
	}
	add("Going", e.Going)
	if len(e.Late) > 0 {
		lines := make([]string, 0, len(e.Late))
		for _, l := range e.Late {
			line := name(b, l.Key)
			if l.ETA > 0 {
				line += fmt.Sprintf(" · <t:%d:t>", b.ToUnix(l.ETA))
			}
			lines = append(lines, line)
		}
		emb.Fields = append(emb.Fields, webhook.Field{Name: fmt.Sprintf("Late (%d)", len(e.Late)),
			Value: clip(strings.Join(lines, "\n")), Inline: true})
	}
	add("Absent", e.Absent)
	add("Reserve", e.Reserve)
	add("Bench", e.Bench)
	add("Fill-in requests", e.Fill)
	add("No answer yet", e.Unanswered)
	return webhook.Message{Embeds: []webhook.Embed{emb}}
}

// Reminder renders a short new message that pings the team role and the members still unanswered whose Discord
// ids are known. It returns false when there is nobody to tell.
func Reminder(b *export.Block, e export.Event, label string) (webhook.Message, bool) {
	var users, mentions []string
	for _, k := range e.Unanswered {
		if id := b.Roster[k].DiscordID; id != "" {
			users = append(users, id)
			mentions = append(mentions, "<@"+id+">")
		}
	}
	var roles []string
	text := fmt.Sprintf("**%s** %s <t:%d:R>.", titleOf(e), label, b.ToUnix(e.Start))
	if e.Role != "" {
		roles = []string{e.Role}
		text = "<@&" + e.Role + "> " + text
	}
	if len(e.Unanswered) > 0 {
		text += fmt.Sprintf(" Still no answer: %s", names(b, e.Unanswered))
		if len(mentions) > 0 {
			text += "\n" + strings.Join(mentions, " ")
		}
	}
	if e.Role == "" && len(users) == 0 {
		return webhook.Message{}, false
	}
	return webhook.Message{Content: clipN(text, 1900), Users: users, Roles: roles}, true
}

// Summary renders a finished night: attendance, bench and loot, with the loot lines in the game's wording.
func Summary(b *export.Block, n export.Night, teamName string) webhook.Message {
	start := b.ToUnix(n.Start)
	emb := webhook.Embed{Title: strings.TrimSpace(teamName + " · raid summary"),
		Description: fmt.Sprintf("<t:%d:F>", start), Color: colourDone, Footer: &webhook.Footer{Text: "GHOST"}}
	add := func(label string, keys []string) {
		if len(keys) > 0 {
			emb.Fields = append(emb.Fields, webhook.Field{Name: fmt.Sprintf("%s (%d)", label, len(keys)),
				Value: names(b, keys), Inline: true})
		}
	}
	add("Present", n.Present)
	add("Late", n.Late)
	add("Absent", n.Absent)
	add("Bench", n.Bench)
	if len(n.Loot) > 0 {
		lines := make([]string, 0, len(n.Loot))
		for _, l := range n.Loot {
			item := l.Item
			if item == "" {
				item = fmt.Sprintf("Item %d", l.ID)
			}
			lines = append(lines, fmt.Sprintf("%s · %s · %s", escape(item), name(b, l.To), escape(l.How)))
		}
		emb.Fields = append(emb.Fields, webhook.Field{Name: fmt.Sprintf("Loot (%d)", len(n.Loot)),
			Value: clip(strings.Join(lines, "\n"))})
	}
	return webhook.Message{Embeds: []webhook.Embed{emb}}
}

// Schedule renders the one pinned message listing what is coming in the next two weeks.
func Schedule(b *export.Block) webhook.Message {
	events := append([]export.Event(nil), b.Events...)
	sort.Slice(events, func(i, j int) bool { return events[i].Start < events[j].Start })
	var lines []string
	for _, e := range events {
		if b.ToUnix(e.Start) < b.At-3600 {
			continue
		}
		line := fmt.Sprintf("<t:%d:f> · **%s**", b.ToUnix(e.Start), escape(titleOf(e)))
		if e.Size > 0 {
			line += fmt.Sprintf(" · %d of %d", len(e.Going)+len(e.Late), e.Size)
		}
		lines = append(lines, line)
	}
	desc := "Nothing planned."
	if len(lines) > 0 {
		desc = clipN(strings.Join(lines, "\n"), 4000)
	}
	return webhook.Message{Embeds: []webhook.Embed{{Title: escape(b.Guild) + " · next two weeks",
		Description: desc, Color: colourOpen, Footer: &webhook.Footer{Text: "GHOST"}}}}
}

func titleOf(e export.Event) string {
	if e.Title != "" {
		return e.Title
	}
	return e.TeamName
}

func roleLine(roles map[string][2]int) string {
	var parts []string
	for _, r := range []struct{ key, label string }{{"tank", "tanks"}, {"healer", "healers"}, {"damage", "damage"}} {
		if v, ok := roles[r.key]; ok && v[1] > 0 {
			parts = append(parts, fmt.Sprintf("%s %d/%d", r.label, v[0], v[1]))
		}
	}
	return strings.Join(parts, " · ")
}

func name(b *export.Block, key string) string {
	m, ok := b.Roster[key]
	n := key
	if ok && m.Name != "" {
		n = m.Name
	}
	if i := strings.IndexByte(n, '-'); i > 0 && !ok {
		n = n[:i]
	}
	return escape(n)
}

func names(b *export.Block, keys []string) string {
	out := make([]string, 0, len(keys))
	for _, k := range keys {
		out = append(out, name(b, k))
	}
	return clip(strings.Join(out, ", "))
}

// escape keeps names from being read as Discord markdown or mentions.
func escape(s string) string {
	r := strings.NewReplacer(`\`, `\\`, `*`, `\*`, `_`, `\_`, "~", `\~`, "`", "\\`", `|`, `\|`, `>`, `\>`,
		`@`, "@​", `<`, `\<`, `#`, `\#`, `[`, `\[`, `]`, `\]`)
	return r.Replace(s)
}

func clip(s string) string { return clipN(s, maxField) }

func clipN(s string, n int) string {
	if len(s) <= n {
		return s
	}
	cut := s[:n-2]
	for len(cut) > 0 && cut[len(cut)-1]&0xC0 == 0x80 {
		cut = cut[:len(cut)-1]
	}
	if len(cut) > 0 && cut[len(cut)-1] >= 0xC0 {
		cut = cut[:len(cut)-1]
	}
	return cut + " …"
}
