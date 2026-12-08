# GHOST (Guild Hostile Operating Systems & Tracking)

GHOST is a World of Warcraft guild addon for the Hustlers gaming community, with a companion program and a
self-hosted Discord bot it syncs with. The repo is public and will live at `hustlersdev/ghost`.

Read `docs/design.md` before doing anything. It is the shape of version one and lists the open questions.

## How to write here (owner's hard rule, 2026-12-05)

The owner reviews every doc and code comment for one pattern and rejects it: a short label or statement, then
its explanation. He reads it as machine-written at a glance. All of these are the pattern:

```
**Teams.** A team has a name and a list of members.
One calendar. Events exist in GHOST and nowhere else.
- Addon: Lua, Forever only.
-- Sync queue. Holds changes until the fight ends.
```

Write the way a person explains something to a colleague instead:

```
A team is a name, a list of members and the nights it raids.
Events exist in GHOST and nowhere else.
The addon is written in Lua for WoW: Forever only.
-- Changes wait here until the fight ends, because the game blocks addon messages during one.
```

In practice that means full sentences with the subject inside the sentence, a heading and a paragraph where a
bolded lead-in would have gone, and a list only when the content really is a list. Vary how sentences and
paragraphs open. This applies to docs, code comments and commit messages.

Text shown to players in the addon follows the opposite rule (owner, 2026-12-07): it never addresses the player as
"you" and never reads as a full sentence. Labels are one to three words, facts are joined with a middle dot, and
tooltips are short phrases.

## What the owner wants

GHOST is our own addon, built fresh. It borrows ideas from GuildOS and is not a fork of it.

Ease of use comes before feature count. The owner's two priorities are navigation that is easy to follow and
calendar sync that can be trusted, so GHOST has one window with one row of pages, and one calendar. When a
feature would need a sub-menu, prefer cutting the feature.

There is no website. Discord is the only thing outside the game, reached through a bot that anyone can
self-host, and only a GM or officer has to run the companion. Because the repo is public, the docs explain how
another guild connects its own bot, and branding is a guild setting with nothing about Hustlers built in.

For now GHOST supports WoW: Forever only.

## Layout

The addon (Lua) goes in `addon/`, the tray program (Go) in `companion/`, the Discord bot (TypeScript) in `bot/`,
and the design and guides in `docs/`.

## The reference copy

`reference/GuildOS/` is a shallow clone of https://github.com/danielcosta42/GuildOS (MIT), taken at v2.9.18. It
is listed in `.gitignore` and is not part of this repo.

Read it for ideas, and for what it learned about the Forever client in its `docs/forever/README.md`. Those
findings are that author's, so check one in game before relying on it. Never edit the clone or load code from
it, and don't copy its structure, because GHOST stays small on purpose. If code is ever copied from it, its MIT
copyright notice goes with that code.

## An addon cannot reach the network

A WoW addon talks to other players through in-game addon messages. Its only route to the outside world is files
on disk, which the game reads at login or `/reload` and writes at logout or `/reload`. Every sync design follows
from that.

The game overwrites an addon's saved-variables file whenever it saves, so the companion never writes to that
file. Data coming in goes in a separate file inside the addon's folder.

## Public repo

Nothing private goes in this repo: no secrets, no personal details, and no remarks about other projects.
