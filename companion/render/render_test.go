package render

import (
	"strings"
	"testing"

	"github.com/hustlersdev/ghost/companion/export"
)

func block() *export.Block {
	return &export.Block{
		Guild: "Hostiles", At: 1765300000, Wall: 1765300000 - 6*3600,
		Roster: map[string]export.Member{
			"A-Forever": {Name: "Sunmere", DiscordID: "111111111111111111"},
			"B-Forever": {Name: "Kaelis_*@everyone*"},
			"C-Forever": {Name: "Orrin"},
		},
	}
}

func TestEventCountsLikeTheAddon(t *testing.T) {
	b := block()
	e := export.Event{ID: "n1", Title: "Tuesday", TeamName: "Team A", Start: b.Wall + 3600, Size: 20,
		Going: []string{"A-Forever"}, Late: []export.Late{{Key: "C-Forever", ETA: b.Wall + 4000}},
		Unanswered: []string{"B-Forever"}, Roles: map[string][2]int{"tank": {1, 2}}}
	m := Event(b, e)
	d := m.Embeds[0].Description
	if !strings.Contains(d, "**2 of 20**") || !strings.Contains(d, "tanks 1/2") {
		t.Fatalf("headline: %s", d)
	}
	if !strings.Contains(d, "<t:1765303600:F>") {
		t.Fatalf("wall time not converted: %s", d)
	}
	if len(m.Users) != 0 || len(m.Roles) != 0 {
		t.Fatal("an event post pings")
	}
	for _, f := range m.Embeds[0].Fields {
		if strings.Contains(f.Value, "@everyone") || strings.Contains(f.Value, "_*") {
			t.Fatalf("name not escaped: %q", f.Value)
		}
	}
}

func TestReminderPingsRoleAndLinked(t *testing.T) {
	b := block()
	e := export.Event{ID: "n1", Title: "Tuesday", Start: b.Wall + 3600, Role: "222222222222222222",
		Unanswered: []string{"A-Forever", "B-Forever"}}
	m, ok := Reminder(b, e, "starts")
	if !ok || len(m.Users) != 1 || m.Users[0] != "111111111111111111" || m.Roles[0] != "222222222222222222" {
		t.Fatalf("%+v", m)
	}
	if _, ok := Reminder(b, export.Event{Unanswered: []string{"B-Forever"}}, "starts"); ok {
		t.Fatal("reminder with nobody to ping")
	}
}

func TestClipKeepsUTF8(t *testing.T) {
	s := clipN(strings.Repeat("è", 600), 1000)
	if !strings.HasSuffix(s, " …") || strings.ContainsRune(s, '\uFFFD') || len(s) > 1001 {
		t.Fatalf("bad clip %q", s[len(s)-10:])
	}
}
