<p align="center"><img src="docs/brand/ghost-logo.png" alt="GHOST" width="320"></p>

# GHOST

**Guild Hub: Organize, Schedule, Track** is a guild addon for WoW: Forever. It puts a guild's roster, raid teams,
calendar, attendance, loot, crafting, guild bank, LFG board and a few guild games in one window, and keeps every
guildmate's copy in step through the game's own addon messages. There is no website to sign up for, no server to
run and nothing to pay for.

Every member installs the addon. The more of the guild that runs it, the more complete the shared picture is, but
GHOST still works for a guild where only the officers have it, and pugs without GHOST can still roll and be recorded.

- **Version:** 0.29.0 (see the changelog under Settings > Changelog in game, or the
  [GitHub releases](https://github.com/hustlersdev/ghost/releases))
- **Game:** WoW: Forever 1.60.1 (Interface 16001)
- **Licence:** MIT

## What GHOST does

The window's pages, grouped by the words behind the addon's name. Each has its own tab along the bottom.

| Group | Pages | In short |
| --- | --- | --- |
| **Guild Hub** | Overview, Roster, Officers | Message of the day, recent activity, the full roster with gear, specs, alts and attendance, and the officers' desk |
| **Organize** | Teams, Calendar, Journal | Raid teams and roles, raid nights and events with sign-ups and attendance, loot tables, loot history and reserves |
| **Share** | Crafting, Bank | Who can craft what, craft requests, a recipe library, and the guild vault with its logs and requests |
| **Tools** | LFG, Scratchpad, Layers, Sims, Games | Boss plans on a drawing board, Deathroll, Poker, Minesweeper, Solitaire, FreeCell, Daily Word, Cryptfall, Pinball and Sudoku. LFG (a dungeon bulletin board), Layers (layer swaps) and Sims (WoWSims results) are off by default |

Some highlights:

- **Raid nights that run themselves.** Teams set weekly nights, the calendar fills itself in, members answer
  Going, Late or Absent, and attendance is recorded when the raid forms, with no button to remember.
- **Loot from roll to trade.** A roll window with MS, OS and soft reserve choices, a countdown, a confirmed award to
  the top roll, master loot handed straight from the corpse, and the trade window filled with what a winner is owed.
  MS > OS, MS > OS +1, soft reserve and DKP are built in.
- **Loot tables for every Forever raid and dungeon**, with 3D boss models, wishlists, soft and hard reserves, and a
  per-player loot history.
- **Crafting that finds the crafter.** Every member's recipes are shared, the recipe library says where to learn
  each one, and a craft request reaches the right crafters as a quiet whisper.
- **Guild games with fair dealing.** Poker tables (Hold'em, Omaha, five-card draw) with a shuffle every seat can
  check, Deathroll with debts settled by trade, Minesweeper, Solitaire, FreeCell, a Daily Word,
  Cryptfall, Pinball and Sudoku, all with guild leaderboards.
- **On-screen widgets** for the next raid, who is online, recent loot, loot to roll, attendance and the guild bank.

The full tour is in [docs/FEATURES.md](docs/FEATURES.md).

## Install

GHOST is on CurseForge as
[Guild Hub: Organize, Schedule, Track](https://www.curseforge.com/projects/1865995).

- **CurseForge app or WowUp:** search for GHOST under WoW: Forever and install. Updates arrive the same way.
- **By hand:** download the latest zip from [Releases](https://github.com/hustlersdev/ghost/releases) and unzip it
  so the folder sits at `World of Warcraft\_forever_\Interface\AddOns\GHOST`. Restart the game or `/reload`.

GHOST needs no other addons. Its libraries are bundled.

## Getting started

1. Log in on a character in the guild and type `/ghost`, click the minimap button, or bind **Open GHOST** under
   the game's Key Bindings (GHOST section).
2. First-time setup asks for a main role, the window's look, and reminders.
   **Later** leaves a "Finish setup" line on the Overview.
3. The Guild Master (or the top officer) runs **Guild setup** once: which ranks count as officers, the guild time
   zone, the loot rule and member rules. It can be run again from Settings > Guild.
4. Officers create teams on the Teams page and set their raid nights. The Calendar fills in from there.

Everything chosen in setup can be changed later under Settings.

## Slash commands

| Command | What it does |
| --- | --- |
| `/ghost` | Opens or closes the window |
| `/ghost <page>` | Opens a page: `overview`, `roster`, `teams`, `calendar`, `loot`, `crafting`, `bank`, `lfg`, `scratchpad`, `layers`, `sims`, `games`, `officers`, `settings` |
| `/ghost status` | Sync details: entries held, entries waiting for their author, copies heard and messages queued |
| `/ghost sync` | Asks online guildmates for anything missing now |
| `/ghost resync` | Rebuilds this character's copy of the guild data from online guildmates (asks to confirm first) |
| `/ghost version` | Shows the addon and sync protocol versions |
| `/ghost roll [item]` | Starts a loot roll for a linked item (loot master) |
| `/ghost roll test [item]` | A practice roll that nobody else sees |
| `/ghost bid <amount>` | Bids DKP in a DKP roll |
| `/ghost sr` | Soft reserve: `open [count]`, `lock`, `unlock`, `close`, `list`, `remind`, `take`, `set <name>`, or `/ghost sr [item]` to reserve |
| `/ghost price [item]` | Looks up the price GHOST's guild price check would answer with |
| `/ghost api` | Lists any game function GHOST needs that this client lacks |
| `/ghost debug` | Turns the sync log in chat on or off |
| `/dr`, `/deathroll` | Opens the Deathroll pop-out |
| `/mines`, `/minesweeper` | Opens the Minesweeper pop-out |
| `/solitaire` | Opens the Solitaire pop-out |
| `/freecell` | Opens the FreeCell pop-out |
| `/dailyword` | Opens the Daily Word pop-out |
| `/cryptfall` | Opens the Cryptfall pop-out |
| `/pinball` | Opens the Pinball pop-out |
| `/sudoku` | Opens the Sudoku pop-out |

Key bindings for **Open GHOST**, the Scratchpad, pinned notes and Deathroll are under the game's Key Bindings, in
the GHOST section. GHOST also shows up in the game's Options > AddOns.

## How it works

GHOST keeps a shared **guild ledger**: a list of small entries, each stamped with who made it, such as "this member answered
Going", "this item was awarded" or "this team's nights moved". Each copy of GHOST replays the ledger to build
the roster, calendar, loot history and the rest. Guildmates who are online swap short summaries of what they hold
and fill each other's gaps, so a member who was away catches up on their next login. Sync waits out boss fights and
sends after combat.

Loot rolls, soft reserves, poker hands and deathrolls run live over raid, party and whisper channels between the
players taking part.

The details are in [docs/HOW-IT-WORKS.md](docs/HOW-IT-WORKS.md).

## Safeguards and privacy

- GHOST talks only to other players' GHOST through the game's addon messages. It makes no web requests (the game
  doesn't allow them), and nothing leaves the game.
- Every message is checked against who really sent it and on which channel. Officer actions count only from players
  who hold an officer rank at that moment.
- Officer-only data (officer notes, trial reasons, excuse notes marked Officers only, officer-only bank tabs) goes
  only to officers. Team-only notes go only to the team.
- Only LFG posts and recruiting listings are shared outside the guild, and those carry nothing private.
- Anything that moves points, gold or debts in a game counts only once every player involved has signed it.
- Poker shuffles are committed before the deal and checked by every seat afterwards.
- GHOST uses no protected game functions. Rank changes go through the game's own promote and demote commands on an
  officer's click, and trades always need both players to accept.

More in [docs/PRIVACY-AND-SAFETY.md](docs/PRIVACY-AND-SAFETY.md). To report a security problem, see
[docs/SECURITY.md](docs/SECURITY.md).

## Compatibility

- Built for **WoW: Forever 1.60.1** (Interface 16001). It is not built for Classic Era, Anniversary or the modern
  game.
- Forever's mega-server names with surnames ("First Surname") are handled everywhere a name is matched.
- Works alongside [OpenMap](https://www.curseforge.com/projects/1735937): when OpenMap is loaded, GHOST leaves the
  world map dots to it and still tells guildmates where the player is.
- Reads prices from TSM or Auctionator for the optional guild price check, when either is installed.
- Follows EllesmereUI's theme, fonts, border and texture when EllesmereUI is installed and Sync style is on under
  Settings > Appearance.

Mixed GHOST versions in one guild work together as long as they share the same sync protocol. When a newer GHOST
changes what is shared, older copies show a clear update warning and pause sharing until they update.

## FAQ

Common questions (does everyone need it, where data lives, what to do when a guildmate doesn't sync, pugs, DKP)
are answered in [docs/FAQ.md](docs/FAQ.md).

## Discord companion

A small Windows companion that posts the guild calendar to a Discord channel through a webhook is in testing and
is not part of the release yet. Its code and guide are in [companion/](companion/README.md).

## Contributing

Bug reports and ideas are welcome as [GitHub issues](https://github.com/hustlersdev/ghost/issues). For code, see
[docs/CONTRIBUTING.md](docs/CONTRIBUTING.md): every change goes through a pull request with tests, lint and the
repository's guardrail checks passing.

## Licence and credits

GHOST is released under the [MIT Licence](LICENSE).

- Tested by the Hostiles guild on WoW: Forever US-PVE.
- Ideas taken from [GuildOS](https://github.com/danielcosta42/GuildOS) by danielcosta42. No code is shared with it.
- The Crafting page's recipe library is built from the recipe data of
  [What's Training?](https://github.com/fusionpit/WhatsTraining) by Sveng, under the MIT License
  (`addon/GHOST/Data/RecipeBookData-LICENSE.txt`).
- Dungeon loot lists were compiled from Wowhead's WoW: Forever database and grow from drops the guild sees.
- Daily Word's dictionary comes from [SCOWL](http://wordlist.sourceforge.net/) by Kevin Atkinson and the public domain
  ENABLE word list (`addon/GHOST/Data/WordList-LICENSE.txt`).
- Font: EUI Highway from EllesmereUI, Blue Highway by Raymond Larabie (CC0 1.0)
  with characters from Roboto (SIL Open Font License 1.1). See `addon/GHOST/Media/Fonts/LICENSE.txt`.
- Bundled libraries: LibStub, CallbackHandler-1.0 and AceComm-3.0 with ChatThrottleLib (Ace3, BSD), LibSerialize
  by Ross Nichols (MIT) and LibDeflate by Haoqian He (zlib). Each keeps its licence in its folder under
  `addon/GHOST/Libs/`.
- Card suits, court figures, Minesweeper art, Cryptfall stones and the pinball machines were drawn for GHOST and are covered by its MIT licence.
- Raid and boss art and 3D models come from the game client at run time. No Blizzard art is bundled.
- Built with Claude by Anthropic.

World of Warcraft and Blizzard Entertainment are trademarks of Blizzard Entertainment, Inc. GHOST is a fan-made
addon and is not affiliated with or endorsed by Blizzard.
