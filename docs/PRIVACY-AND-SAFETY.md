# Privacy and safety

What GHOST shares, who sees it, and how it protects a guild's data and games. This page describes the protections
at a high level. To report a security problem, follow [SECURITY.md](SECURITY.md) rather than opening a public issue.

Back to the [README](../README.md).

## Nothing leaves the game

- GHOST runs entirely inside WoW: Forever. Addons can't open web connections, and GHOST has no server, account,
  website, analytics or tracking of any kind.
- Data travels only through the game's addon messages, to other players running GHOST.
- Everything is stored on the player's own computer, in the game's SavedVariables in the WTF folder.
- The optional Discord companion (in testing, not yet released) runs on one officer's PC and talks only to
  `discord.com` through a channel webhook. See [companion/README.md](../companion/README.md).

## Who sees what

| Shared with | What |
| --- | --- |
| The whole guild | Each member's characters, class, level, main spec and role, gear, professions and recipes, alts, guild rank changes, raid answers and attendance, loot history, wishlists, craft and bank requests, public bank tabs, plans, pinned notes, game results and leaderboards, imported sim results (only while the Sims page is on, and can be turned off there), layer (only while the Layers page is on), and the Discord name or id if the player entered one |
| The guild, by choice | Where the player is on the map (a dot on guildmates' world maps, hidden in instances and combat). Turn off with Settings > Profile > Share location |
| Officers only | Officer notes, trial reasons, notes on pugs and past members, absence notes marked Officers only, and vault tabs limited to officers |
| The team and officers | Team only notes on the Scratchpad |
| The raid or party | Loot rolls, soft reserves, game tables, and the spec and professions of pugs who run GHOST |
| One player | Craft request notices to a crafter, price check answers, hole cards at a poker table |
| Other guilds | Only LFG posts and recruiting listings, which carry nothing private |

Hiding something in the window is never treated as protection. Officer-only data is sent only on the officer
channel or to officers, and the private parts of a shared entry are removed before it goes out to the guild.

## How messages are checked

Every message GHOST receives goes through the same checks before it is used:

- **The sender is who the game says.** GHOST trusts the sender name the game server attaches to a message, never a
  name written inside it.
- **Rights come from the sender's real rank.** Officer actions count only from players who hold an officer rank (or
  the right team role or permission) at that moment.
- **The right channel for the right message.** Each kind of message is accepted only on the channel it belongs on.
  Whispers must come from a current guildmate, or from a group member for group features. When GHOST can't yet tell
  who is in the guild, it refuses rather than trusts.
- **Only answers that were asked for.** Replies are applied only from the player they were asked of.
- **Values are checked.** Numbers are checked, text is length-capped and stripped of chat codes, and entries dated
  in the future are refused.
- **Messages from outside the guild** are limited to LFG and recruiting, which hold nothing of the guild's and
  cannot replace another guild's listing.

Changes to these rules are guarded in the repository: a new kind of message, a new message open to players outside
the guild, or a new kind of shared entry fails the automated checks until it has been reviewed, and each security
fix ships with a test.

## Fair games

- **Points, gold and debts move only with every player's signature.** A poker or deathroll result counts once each
  human player at the table has signed it from their own copy. Results that don't add up are trimmed.
- **A shuffle every seat can check.** Poker uses a commit-and-reveal shuffle: the host commits to a secret before
  the deal, every seat adds its own randomness, and every seat checks the deal afterwards. See
  [How GHOST works](HOW-IT-WORKS.md#a-shuffle-every-seat-can-check).
- **Hole cards stay private.** They are whispered only to their own seat.
- **Gold games settle by real trades.** GHOST tracks who owes whom and helps fill the trade window, but gold only
  moves when both players accept a trade in the game.
- **Officers stay in control.** They can turn the Games page, any single game or AI players off for the whole guild,
  and reset a member's poker points wallet.

## Playing nicely with the game

- GHOST uses no protected game functions and doesn't break the game's rules on automation. Rank changes run the
  game's own promote and demote commands on an officer's click. Trades, master loot and invites go through the
  game's normal windows and commands.
- GHOST never takes chat channel `/1` and never shifts the player's channel numbers. Its cross-guild LFG channel
  joins only when needed, after the game's own channels.
- Messages are paced so they stay inside the game's limits, and sync waits out boss fights.
- `/ghost api` lists any game function GHOST needs that the client lacks, and GHOST falls back gracefully where it
  can.

## Controls for players

- **Share location** (Settings > Profile) turns the map dot off.
- **Price check** answers are off by default (Settings > General).
- **Login summary and raid reminders** in chat are off until turned on.
- **Layers** are neither read nor shared until an officer turns the Layers page on for the guild. Hosting is then
  opt-in, with separate switches for hosting, accepting invites, leaving the group after a move and pausing in combat.
- Deleting `GHOSTDB` and `GHOSTCharDB` from the WTF folder removes everything GHOST stored on that computer.
