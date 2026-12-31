# How GHOST works

GHOST has no server. Every guildmate's copy keeps its own record and shares it with the others through the game's
addon messages, the same hidden channel that boss mods and loot addons use. This page explains how that record is
kept, how it travels, and how live features such as loot rolls and games stay fair.

Back to the [README](../README.md).

## The guild ledger

Almost everything a guild changes in GHOST is written as a small **ledger entry**: a member answering Going to a
raid, an officer creating a team, a loot award, a craft request, a pinned note, a poker result. Each entry records
who made it, when, and what changed.

Nothing is ever edited in place. A change is a new entry, and an undo is an entry that voids an earlier one. Each
copy of GHOST replays the ledger in order to build what the pages show: the roster's attendance, the calendar, loot
history, DKP totals, leaderboards and so on. Two copies holding the same entries always show the same thing.

Each entry is checked when it is replayed:

- **Who may do it.** Officer actions count only if the author held an officer rank (or the right team role, or a
  permission the guild granted) when the entry was made. A demoted officer's later entries no longer count as
  officer entries.
- **What it may say.** Values are checked for type and size, text is capped and cleaned, and entries dated too far
  in the future are refused.
- **What it may touch.** A member can change their own answers, wishlist and profile, but not someone else's.

## Sync

GHOST uses three kinds of message:

- **Summaries.** Now and then, and when a player logs in, a copy sends a short summary of what it holds: for each
  author, how many entries and a checksum over them. Summaries are tiny, so they cost almost nothing.
- **Catch-up.** A copy that sees it is behind asks for the missing entries. Guildmates who hold them answer after a
  short random delay, and once one has answered the others stay quiet, so a guild of fifty doesn't answer fifty
  times.
- **New entries.** A fresh entry goes out to the guild at once.

This is how a member who was offline for a week catches up within a minute or so of logging in, and why the record
survives any single player uninstalling: every online copy holds it.

A few rules keep sync light and safe:

- Messages are packed with LibSerialize, compressed with LibDeflate and paced through ChatThrottleLib, so GHOST
  stays within the game's message limits.
- Sync waits during boss fights and sends after combat.
- An entry passed along by someone other than its author waits until the author, or an officer, is online to vouch
  for it. `/ghost status` and Settings > Profile > Waiting entries show what is waiting.
- `/ghost sync` asks for missing entries now. `/ghost resync` drops this character's copy of other players' entries
  (keeping its own) and fetches them again, for the rare case where a copy has gone wrong.

### Versions

Every copy announces its version and its sync protocol number. Copies with the same protocol work together even
when their versions differ. When a newer GHOST changes what is shared, older copies keep receiving, keep any
entries they don't understand yet for later, show an update warning, and pause their own changes until they update,
so nothing gets lost or garbled.

### Where it is stored

Everything lives in the game's SavedVariables in the WTF folder: `GHOSTDB` for the guild record and shared
settings, and `GHOSTCharDB` for each character's own choices (window, loot hand-out rules and so on).
Deleting these files resets GHOST on that computer. The guild record comes back from guildmates on the next login.

## Channels

| Channel | Used for |
| --- | --- |
| Guild | Summaries, catch-up and new entries that every member may see |
| Officer | Entries only officers may see: officer notes, trial reasons, officer-only absence notes, officer-only bank tabs |
| Whisper | Answers to a single player, craft request notices, game moves meant for one seat |
| Raid and party | Loot rolls, soft reserves, game tables, pug reports |
| GHOST's LFG channel | Cross-guild LFG posts and recruiting listings only |

Private parts of an entry are stripped before it goes out on the guild channel, so a member's copy holds the entry
without the private text, and only officers' copies hold the full version.

## Time

Entries store server time. Pages show each player's local time, with the guild's chosen time zone alongside on the
Calendar, Teams and reminders, so a raid at 20:00 guild time reads correctly for everyone.

## Raid nights and attendance

A team's weekly nights become calendar events on their own. When the raid forms on a night, GHOST starts the night
and records who is there, who came late and who was absent, and whether an absence was excused. Optional nights and
events skip the attendance percentage and any DKP absence penalty for no-shows. If a night was never started, an
officer can record its attendance afterwards from that night's loot.

## Loot

- The **loot master** (or a raid leader) links an item, from the Loot to roll list or with `/ghost roll`. Every raid
  member with GHOST gets the roll window. Players without GHOST roll with the game's `/roll`, and those results are
  read from chat.
- Rolls close at the deadline for everyone. The loot master confirms the top roll under the guild's or team's loot
  rule, or calls a tiebreaker roll on a tie. The award becomes a ledger entry, and the winner call goes to raid chat.
- If the loot master has no GHOST or disconnects, another raid member with GHOST keeps recording as a backup. Each
  drop is recorded once.
- **Hand-out** gives an awarded item from the corpse through the game's master loot list while the loot master has
  the corpse open. When the item is already in the loot master's bags, opening a trade with the winner fills the
  trade window with what they won, and the trade still needs both players to accept it.
- **Soft reserves** live with the group's leader and survive a reload. If the leader changes, the list passes to the
  new one.
- **DKP** is calculated from the ledger (kills, attendance, loot costs), so every copy shows the same totals.

## Games

### Hosting

A game table or lobby lives with its host. Players send their moves to the host, the host applies them and shares
the table's state. If the host reloads, the table pauses and picks up where it was. A host can hand a poker table to
another player.

### A shuffle every seat can check

Poker uses a commit-and-reveal shuffle, so neither the host nor any player can stack the deck:

1. Before a hand, the host picks a secret seed and shares only a fingerprint (hash) of it.
2. Each seated player adds their own random salt.
3. The deck is shuffled from the seed and all the salts together.
4. After the hand, the host reveals the seed, and every seat replays the shuffle and checks it against the
   fingerprint shared at the start.

Hole cards are whispered only to the seat that holds them, and community cards are shared as they are dealt. The
host's copy does the dealing, so it holds the deck during a hand. The check above proves the deck was not arranged,
and GHOST never shows a player anyone else's hole cards before showdown.

### Signed results

A result that moves points, gold or debts (a closed Ranked poker table, a deathroll) counts only once every human
player at the table has signed it from their own copy. Each copy signs automatically when it saw its own player sit
or roll. Results that don't add up are trimmed, so nobody can be credited with winnings the other players didn't
sign for. Results from GHOST versions older than 0.18.0 are not signed and stopped counting from 20 December 2026.

### Leaderboards

Leaderboards are built from those signed results in the ledger, so every guildmate sees the same standings.
Minesweeper, Solitaire, FreeCell and Sudoku times, Daily Word results, and Cryptfall and Pinball scores come from each player's own report of their own games.
