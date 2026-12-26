# GHOST FAQ

Back to the [README](../README.md).

## Getting going

**Does every guild member need GHOST?**
No, but the more members run it, the more complete the roster, gear, recipes and attendance are. Members without
GHOST still show on the Roster from the game's guild list, still get recorded at raids, and can roll on loot with
the game's `/roll`.

**Who should run Guild setup?**
The Guild Master, or the top officer. It sets which ranks count as officers, the guild time zone, the loot rule and
member rules such as trials. It can be run again from Settings > Guild.

**How do I open GHOST?**
`/ghost`, the minimap button, the **Open GHOST** key binding (Key Bindings, GHOST section), or the game's Options >
AddOns. `/ghost calendar`, `/ghost roster` and so on open a page directly.

**Is GHOST for Classic Era, Anniversary or the modern game?**
No. It is built for WoW: Forever 1.60.1 and uses Forever's raids, dungeons, guild vault and name rules.

## Sync

**A guildmate's data looks out of date. What can I do?**
1. Both players type `/ghost version` and check the protocol numbers match. A copy with an older protocol shows an
   update warning and pauses its changes until it updates.
2. `/ghost status` shows how many entries this copy holds, what is waiting for its author, and how many messages are
   queued.
3. `/ghost sync` asks online guildmates for anything missing.
4. As a last resort, `/ghost resync` (then `/ghost resync confirm`) rebuilds this character's copy from online
   guildmates. It keeps the character's own entries.

**Why do some entries say they are waiting?**
An entry passed along by someone other than its author waits until its author, or an officer, is online to vouch
for it. It is applied as soon as one of them logs in.

**Does GHOST slow the game down?**
It is built to stay light: summaries are tiny, catch-up is shared between guildmates, messages are paced, and sync
waits until a boss fight ends. `/ghost status` shows if anything is queued.

**I reinstalled the game. Is my guild data gone?**
No. The guild record lives in every guildmate's copy and comes back on the next login. Personal settings such as
window and widget layout are stored on that computer and start fresh.

## Raids and loot

**Do I have to press Start on raid nights?**
No. A night starts on its own when the raid forms, and attendance is recorded from who is in it. Officers can record
attendance for a past night that was never started from that night's loot.

**What loot systems does GHOST support?**
MS > OS, MS > OS +1, soft reserve and DKP, for the whole guild or per team, plus team hard reserves and wishlists.

**Can pugs join in?**
Yes. Pugs roll with `/roll` or GHOST's roll window if they have it, soft reserves work over raid chat for any group,
and pugs can be signed up to upcoming raids. The Pugs list remembers every pug who ran with the guild.

**The loot master doesn't have GHOST. Is loot still recorded?**
Yes. Another raid member with GHOST records it as a backup, and recording carries on if the loot master
disconnects.

**What does hand-out do?**
When the loot master awards an item from a corpse, GHOST gives it to the winner through the master loot list. For
items already in the loot master's bags, GHOST lists who is owed what with the trade time left, and opening a trade
with the winner fills the trade window. Hand-out rules can send chosen items, such as trade goods or gems, to a
disenchanter, a bank holder or the loot master.

## Games

**Is poker gambling with real money?**
No. Ranked (Points) tables use free GHOST points, Casual tables use free chips, and Ranked (Gold) tables use in-game
gold, settled by in-game trades with the guild bank as the house. Officers can turn any game off for the guild.

**How do I know the poker deal is fair?**
The host commits to a secret before the deal, every seat adds its own randomness, and every seat checks the deal
afterwards. Results count only when every human player signs them. Details are in
[How GHOST works](HOW-IT-WORKS.md#a-shuffle-every-seat-can-check).

**Why did my old poker or deathroll results stop counting?**
From 20 December 2026, results count only when every player at the table signs them. GHOST versions before 0.18.0
don't sign, so their games no longer count. Updating fixes it.

## Privacy

**What does GHOST share about me?**
See [Privacy and safety](PRIVACY-AND-SAFETY.md#who-sees-what). In short: the guild sees what a guild roster
normally holds plus gear, recipes, alts and raid answers. Officer notes and officer-only data go only to officers.
Nothing leaves the game.

**How do I stop showing on guildmates' maps?**
Untick Settings > Profile > Share location.

## Problems

**I see a Lua error.**
Please open a [GitHub issue](https://github.com/hustlersdev/ghost/issues) with the error text, the GHOST version
from `/ghost version`, and what was happening. A tool such as BugSack makes copying the error easy.

**GHOST says a game function is missing.**
`/ghost api` lists any function GHOST uses that this client lacks. Please include that list in an issue.
