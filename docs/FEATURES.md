# GHOST features

A page-by-page tour of GHOST 0.29.0. Each page has its own tab in one row along the bottom
of the window, with **Settings** on its own at the right. Officer-only pages and buttons are hidden from members.

Back to the [README](../README.md).

- [Across the whole window](#across-the-whole-window)
- [Overview](#overview)
- [Roster](#roster)
- [Officers](#officers)
- [Teams](#teams)
- [Calendar](#calendar)
- [Journal (raids and loot)](#journal)
- [Loot rolls and hand-out](#loot-rolls-and-hand-out)
- [Crafting](#crafting)
- [Bank](#bank)
- [LFG](#lfg)
- [Scratchpad](#scratchpad)
- [Layers](#layers)
- [Games](#games)
- [Screen widgets](#screen-widgets)
- [Chat features](#chat-features)
- [Settings](#settings)

## Across the whole window

- **Player names are links.** Every name is class coloured. Hovering the name shows the player's card, clicking
  opens their Roster profile, and right-clicking opens one menu with the game's own player options and GHOST's:
  Go to profile, Whisper, Invite, Loot history and, for officers, Change rank.
- **Item links everywhere.** Hover an item for its tooltip, Shift-click to link it in chat, Ctrl-click to try it on
  in the dressing room.
- **Resizable side lists and drawers.** Fold strips double as drag handles, and every drawer opens at the narrowest
  width that clips nothing.
- **Sortable tables** on Teams, Officers, the Bank and Loot history.
- **Themes and looks:** several colour themes (including Bloodmoon, Greenhouse and Ocean), window scale, font and
  font colour, button styles (Square, Blizzard or EllesmereUI), colour-blind friendly colours, and an option to
  follow EllesmereUI's look.
- **Tab alerts:** a page tab flashes when something waits for the player, such as a craft request they can
  make, a bank request for officers, or their turn at a game table.
- **Works outside a guild:** the Overview, Games and Settings pages stay open for players without a guild.

## Overview

The guild's front page.

- **Guild banner** with the guild's emblem and name, who is online, and the next raid. A click on the raid opens it.
- **Message of the day** shown as readable lines, with links that can be copied, and a Formatted or Original view.
- **Guild information** and the guild's **Discord invite** and pug raid Discord invite, ready to copy.
- **Recruiting** summary when the guild is recruiting.
- **Upcoming**: the next raids and events for the player's teams, with their answer.
- **Recent activity**: epic and better drops, guild joins and leaves, and one row per night for loot awarded to pugs.
- **Pinned notes** that officers can pin for the guild, with or without a title.
- A **Finish setup** line when first-time setup was put off.

## Roster

Every member and their alts, with more than the game's guild window shows.

- Columns for level, name, class, main role, main spec, rank, average item level, teams, zone, attendance, DKP
  (only when the guild uses DKP), Discord link, whether GHOST is installed, and last online. Rows hover in the
  player's class colour, with a gold line between online and offline members.
- **Main spec** comes from each player's own talents. Pugs who run GHOST report their spec and professions to the
  raid.
- **Character drawer** for each member:
  - An animated 3D portrait. It uses the live model when the player is nearby or in the group, and a model dressed
    from their shared race, gender and gear otherwise.
  - Gear with enchant marks, and a shared wishlist.
  - General details, alts with a Main line, professions (which open their recipes), attendance, and loot history.
  - GHOST notes and the game's own public and officer notes.
  - For officers: **Set rank** changes the member's guild rank in one click through the game's own promote and
    demote commands.
- **Status and role menus** for members, and officers can tie alts to a main from the right-click menu.
- **Pugs view**: every pug who has joined a guild raid, with raids run, roles filled, their next sign-up, missed
  nights and an officer note.
- **Membership history** keeps left members' attendance, loot, rank and scores, and officers can keep notes on past
  members.
- **Recommendations**: members can recommend a player for an invite, and officers see them waiting.
  **Invite** opens the `/ginvite` command ready to copy into chat, because the game stops addons from sending guild
  invites. The recruit is marked Invited once the game confirms the invite.
- **Map dots**: guildmates who share their location show on the world map. When OpenMap is installed, GHOST leaves
  the dots to OpenMap. Location sharing can be turned off on the Profile settings page.

## Officers

Shown only to officer ranks.

- **Dashboard** of everything waiting: trials due for review, recommended recruits, absences, fill-in requests, bank
  requests and withdrawals, and craft requests.
- **Log**: the full guild log with filters by who, what and when. Officers can undo a ledger entry.
- **Members**: joins, leaves, rank changes, who invited each member, and officer notes, including for past members.
- **Trials**: new members can join as trials for a set length, with trial reasons kept among officers.
- **Recruiting**: an open recruitment or specific-needs post that other guilds' GHOST users see on their LFG board.
- **Recommended**: players recommended by members.
- **Pugs**: every pug in the guild's raids, with notes that stay among officers.
- **LFG**: players looking for a guild.
- **Time off for others**: officers can set time off for any member, and mark a known absence on a night as excused
  or not excused.

## Teams

Raid teams with their own members, roles, leaders and loot.

- Teams have a **Leader**, **Co-leaders** and team **Officers**, plus a loot master and a disenchanter. Team lead can
  be passed to any member.
- Members are **Active**, **Standby** or **Bench**, with counts on the Members bar. Members sort tanks, healers,
  melee, ranged, and show status, gear, attendance and other teams.
- The **member picker** adds several members at once and sorts by level, name, role or rank.
- **Weekly raid nights** with start times in the guild's time zone, which fill the Calendar automatically.
- **Composition**: classes, roles and raid buffs for the team, with Forever's rules (both factions have paladins and
  shamans).
- **Team settings**: loot rule for the team, who may edit plans, and more.
- **Team inbox**, a combined **audit log** and the team's **loot history**.

## Calendar

Raid nights, guild events and game events in one month view.

- **Raid nights** come from team schedules. Each day cell shows the art of that day's biggest raid.
- Weeks start on **Tuesday**, raid reset day. Settings > General picks another first day.
- **Events** with spots, automatic **Standby** once spots fill, and an **Optional** box for nights that don't count
  toward attendance.
- **Answers**: Going, Late, Absent or Not going, from the event drawer or the Next raid widget. Members can mark
  themselves away for a stretch of days.
- **Absence notes** can be marked Officers only, and then only officers receive them.
- **Invite all** invites everyone going plus signed pugs, skipping anyone marked Absent or Not going. **Start
  invites** does the same and turns on the combat log for Warcraft Logs.
- **Attendance** is recorded on its own when the raid forms. Past nights that were never started can be recorded
  from that night's loot, and missed attendees can be added later.
- **Pug sign-ups**: sign pugs up for an upcoming raid with class, spec and role, searching known pugs and recent
  allies.
- **Game events**: Darkmoon Faire weeks and the weekly raid reset.
- A **Warcraft Logs** link can be added to events and raid nights.
- **Composition**: everyone who opens an event sees its role counts and how many of each role are still needed.
- **Time zones**: event tooltips and the event drawer show the start in six US time zones, and a toolbar button
  opens a small clock drawer.
- Times are stored in server time and shown in each player's local time, with the guild time zone alongside.

## Journal

The raid and dungeon journal, and the guild's loot.

- **Loot table** for every WoW: Forever raid (Barrow Deeps, Hyjal Summit, Onyxia's Lair and the rest) and every
  Forever dungeon, by boss, with Slot and Type filters and search by part of a name. **Only show wearable** hides
  everything the character's class cannot equip, and the dropdown beside it picks any mix of armor types, weapon hands
  and slots. Clicking a tier token lists the set pieces it turns into for each class and spec.
- **Boss viewer** with official raid and boss art, an animated 3D boss model, and the encounter's abilities. It is a
  drawer that folds to the side, and dragging its edge changes its width.
- **Misc** section with reputation rewards and the wares of Pix Xizzix.
- New drops recorded by the guild on Forever are added to the tables as they are seen.
- **Loot history**: every recorded drop with winner, reason, rolls, team, boss, raid and night, one roll per line in
  class colours.
- **Wishlist / Reserves**: a personal wishlist and soft reserves for raids and dungeons, the guild's combined list,
  and team hard reserves. Wishlist stars show on items across GHOST.
- **Strategy & Assignments** sits above a raid boss's drops in a drawer that folds up or drags to a shorter height.
- **Plan** link beside each boss, opening the team's plan on the Scratchpad.

## Loot rolls and hand-out

For the loot master, raid leaders and everyone rolling.

- **Loot to roll**: items left on a corpse in master loot are listed until they are rolled out. A right-click menu
  starts a roll, gives an item to a player, sets a hand-out rule, sends it to the disenchanter or bank holder, or
  takes it off the list (Not rolling). The menu also works outside a raid.
- **Roll window** for raid members: MS, OS or soft reserve, with a countdown whose last five seconds go out as a
  raid warning. When the countdown ends, the loot master confirms the winner. The window can be minimised or folded,
  and closes a few seconds after the award.
- **Ties and repeat rolls**: tied players can be sent to a 15-second tiebreaker roll. Only a first roll counts, and
  extra rolls are shown.
- **Request Roll**: the game's own Need, Greed or Pass window reaches the whole raid, with or without GHOST. GHOST
  reads the picks for the loot master, posts the rolls in raid chat and asks before the winner gets the item. Ties
  can go to a tiebreaker.
- **Boss loot in raid chat**: the first time the loot master opens a boss's loot, everything in it is listed.
- **Loot rules**: MS > OS, MS > OS +1, soft reserve or DKP, set for the guild or per team, with a minimum quality
  to record.
- **DKP**: points for kills, being on time and showing up, less loot, with bids through the roll window or
  `/ghost bid`. Excused absences and optional nights are handled.
- **Players without GHOST** can still take part: plain `/roll` results after the loot master links an item are
  saved with that loot. When the loot master has no GHOST, another raid member records loot as a backup, and
  recording carries on if the loot master disconnects.
- **Soft reserve for any group**, including pug runs over raid chat. The leader opens it, players pick items, the
  list survives the host's reload and passes to a new leader.
- **Winner calls** name the spec and roll, or the DKP paid, in raid warning when the loot master leads or assists.
- **Hand-out**: awarded master loot goes from the corpse straight to the winner. Items awarded from the loot
  master's bags show the winner and the trade time left, and trading the winner fills the trade window with what
  they won.
- **Hand-out rules** send chosen items (for example trade goods, gems, or anything under the recorded quality) to a
  disenchanter, a bank holder or the loot master without a roll.
- **Trade announcements**: raid items traded away get a raid chat line naming who got them.
- **Group loot**: Need and Greed wins are recorded in loot history too.
- **Practice roll** with `/ghost roll test`, seen by nobody else.

## Crafting

- **Guild recipes**: every member's professions and recipes, including offline crafters, with materials, item
  levels and sorting. Search takes several comma-separated terms.
- **Recipe library**: every Forever recipe, where to learn it, and who in the guild knows it. **Find** sets a map
  waypoint to the trainer or vendor.
- **Craft requests** open to the guild or to one chosen crafter, filled in from the recipe. Crafters hear about a
  request as a GHOST whisper in their whisper colour, never a pop-up, including requests made while they were
  away. Crafters can decline one. The Crafting tab flashes while a request waits that the player can make.

## Bank

- **Contents** of the real guild vault, tab by tab, with gold and item counts, as last read by someone who opened it.
- **Log** of deposits, withdrawals and money in the game's own order, with who did it and notes.
- **Bank requests** from members, with a requests drawer and a tab alert for officers.
- Tabs limited to officers are shared only with officers. Members see the public tabs.

## LFG

A bulletin board for dungeons and raids. The page is a work in progress and off by default. Officers turn it on for the
guild in Settings > Guild > In dev. Wishlists, dungeon loot in the Journal and recruiting work either way.

- Mark the dungeons a character needs and star drops to farm. The guild's wishes and raid wishlists show alongside.
- A loot library for every Forever dungeon, by boss.
- Places list sorted from the highest level down, with the guild's own posts and other guilds' public LFG posts.

## Scratchpad

Boss plans and a drawing board.

- **Plans per team and boss**: Strategy, Assignments and Notes, edited in the plan panel. Plans can be copied to
  another team or to My notes, or moved a whole raid at a time.
- **Drawing board** with pen, text, eraser, Tank, Healer, Melee, Ranged, Boss and Add stickers, and circle, cone and
  square outlines. Text drags to a new spot and edits in place.
- **See-through** mode clears the backgrounds so the board can sit over the game.
- **Team only** notes are shared only with the team and officers.

## Layers

Help for Forever's layered zones. The page is a work in progress and off by default. Officers turn it on for the
guild in Settings > Guild > In dev, and it then gets its own tab. While off, GHOST neither reads nor shares layers.

- GHOST works out which layer the player is on from targeted creatures and shares it with the guild.
- The page lists guildmates by layer and zone. **Swap here** asks a guildmate on that layer to invite the player,
  then leaves the group once moved.
- Hosting is opt-in: Host swaps, Accept host invites, Leave group after, and Pause in combat are separate switches,
  and hosting pauses while the host is in a group.

## Sims

Works with [WoWSims](https://github.com/wowsims/forever). The page is a work in progress and off by default. Officers
turn it on for the guild in Settings > Guild > In dev. While off, GHOST shares no sim results.

- **WoWSims link** copies a link that loads a member's character on wowsims.com, on the page for their spec.
- **Export gear** opens the WowSims Exporter addon with the current gear, when that addon is installed.
- **Import results** reads the CSV from the sim's Upgrades tab and shows DPS, the best set and the upgrades.
- **Guild list** of every member's results. While the page is on, sharing is on by default and can be turned off per
  character.

## Games

Guild games with guild-wide leaderboards and compact pop-out windows. Officers can turn the Games page, or any one
game, off for the guild in Settings > Games.

A small window offers to open Games when a flight path starts, and goes away on landing. Its Don't show this again
box turns it off, and Settings > Games > Offer games on flights turns it back on.

The minimize button on a pop-out window shrinks it to a small ghost with the game's icon. A click opens the window
again, dragging moves the ghost, and a right-click closes it. The ghost remembers its place for each game. It bounces
when a Poker or Deathroll turn is waiting, and a minimized Poker table counts as being at the table.

Opening or clicking a pop-out window selects it. Escape lets go of a selected window and leaves it open, so the next
Escape works as usual in the game. The X closes the window.

### Deathroll

- Deathpot lobbies for a group, or 1v1 duels, with a stake in gold.
- Debts are settled by trade: a panel beside the trade window shows the player who is owed what they are due, and
  debts can be paid in part.
- Lobby history, leaderboard, and a pop-out window (`/dr`).

### Poker

- **Texas Hold'em** (no limit), **Omaha** (pot limit) and **five-card draw**.
- **Table types**:
  - **Ranked (Points)**: fixed rules, played from a points wallet. Every member starts with 10,000 points and can
    claim 1,000 more once a day.
  - **Ranked (Gold)**: the same fixed rules with gold per chip. The guild bank is the house.
  - **Casual**: the host sets everything, chips are free, and nothing is recorded.
- **AI players** with lore names fill open seats on Points and Casual tables, each with its own style. A player can
  take an AI's seat at a full table. Officers decide whether points won from AI count.
- Turn clock with a raid warning sound for the last ten seconds, Call any, Check/fold, early fold, hand rankings,
  hand history that survives a reload, sounds with a mute button, and a host handover to another player.
- A player away at their turn acts at once and stands up after two misses, keeping their chips.
- Leaderboard, and a pop-out window that shows only the chosen table.

### Minesweeper

- Beginner, Intermediate, Expert and Custom boards.
- The timer stops while the game is closed or minimized.
- Leaderboards for each board, shared with the guild.
- Pop-out window (`/mines`).

### Solitaire and FreeCell

- Solitaire deals one or three cards at a time. FreeCell deals the classic numbered hands.
- Cards move by dragging. A double-click plays a card by itself and always counts as a move, even when the card has
  nowhere to go. A right-click sends every card that can go to the foundations.
- Undo, Restart (same cards, the clock keeps running), and a sorted game finishes by itself.
- An unfinished game is kept for next time, and the clock stops while the game is closed.
- Leaderboards of best times and wins, shared with the guild.
- Pop-out windows (`/solitaire`, `/freecell`).

### Daily Word

- One five-letter word a day, the same for the whole guild, with six tries. It changes at midnight server time.
- Green letters are in the right spot, yellow ones are in the word at another spot, and dark gray ones are not used.
- Letters come from the keyboard or the on-screen keys. A click on a letter in the current row removes it, and Try? or
  Enter submits a full word.
- The Warcraft words tab keeps going after the daily word: names, places and terms from the game, one after another, never
  ranked. An unfinished word is kept.
- One daily word per account, shared by all of its characters.
- Leaderboards for today's tries and for streaks. The word itself is never sent.
- Pop-out window (`/dailyword`).

### Cryptfall

- Carved stones fall into a crypt 9 wide and 18 deep. A full row clears, and clearing more rows at once scores more.
- The speed and the points per row go up every 10 rows, and a ghost arrives that slips through the stones to fill a
  buried gap.
- The next three stones are shown, and one stone can be kept for later.
- Played with the arrow keys, Z, Space, C and P. Other keys still work as usual while playing.
- Pauses in combat, when chat opens, when the window closes and when Escape lets go of the pop-out window. An
  unfinished game is kept for next time.
- Leaderboard of best scores, shared with the guild.
- Pop-out window (`/cryptfall`).

### Pinball

- Four machines of GHOST's own, each with its own layout and art, three balls a game:
  - Graveyard: pumpkin bumpers under a full moon, and a ghost that wanders the hill until it is banished.
  - Dragon's Lair: a dragon guarding its gold. Its drop targets fall when hit, and five hits slay the dragon.
  - Moonwell: a pool that swirls the ball in and throws it back up through an arc of glowing mushrooms.
  - Clockwork: turning gears that fling the ball, a furnace to feed and a third flipper.
- The Games page lists the machines beside the table, and the arrows in the pop-out window switch between them. Switching
  pauses a game, and each machine keeps its own until the next reload.
- A and D (or the arrow keys, or the left and right mouse buttons) work the flippers. Holding Space or the left button
  pulls the plunger, and letting go launches the ball.
- Spelling the machine's word (GHOST, EMBER, LUNAR or STEAM) lights the jackpot in its well. The jackpot also brings a
  second ball, and points are doubled while both are in play. Lighting all the lanes raises the score multiplier, up to
  5x, until the ball is lost. A ball lost in its first seconds comes back once.
- Escape, combat, typing in chat or closing the window pauses the game. The keyboard goes back to the character then.
- A leaderboard of best scores for each machine, shared with the guild.
- Pop-out window (`/pinball`).

### Sudoku

- Easy, Medium and Hard. Every puzzle has one answer and can be solved by reasoning, with no guessing.
- Three undos per puzzle. The Undo button, erasing a number and writing over one each use one. Notes are free.
- Numbers come from the keyboard or the number row, and the arrow keys move between squares. N or a right-click on a
  square switches notes on and off.
- A wrong number shows in red as soon as it is placed. Squares it repeats in its row, column or box get a red
  background.
- The clock starts with the puzzle and stops while the game is closed. An unfinished puzzle is kept for next time.
- Leaderboards of best times and wins for each level, shared with the guild.
- Pop-out window (`/sudoku`).

## Screen widgets

Small windows that stay on screen outside the GHOST window:

- **Next raid** with its counts (click to answer), **Online**, **Recent loot** (hover for rolls and winner),
  **Attendance**, **Guild feed**, **Guild bank** and **Loot to roll**.
- Widgets snap together into groups that move and scale as one. Shift-drag or the chain-link button pulls one out.
  Edge dots change only the width or height.
- One layout is shared by every character, and a character can keep its own.
- Background and in-combat behaviour are set under Settings > Widgets, and widgets can be locked or returned to their
  starting places.

## Chat features

- **Guild price check** (off by default): a guildmate typing `?[item]` in guild chat gets a whispered TSM or
  Auctionator price. Only one GHOST in the guild answers each ask, and the asker's rate is limited.
- **Login summary** and **raid reminders** in chat, each off until turned on.
- **Craft request whispers** reach crafters marked as GHOST whispers.
- GHOST's cross-guild LFG channel joins only when needed, after the game's own channels, and never takes `/1` or
  shifts channel numbers.

## Settings

| Category | What is there |
| --- | --- |
| Profile | Discord name and user id, location sharing, and sync tools (Rebuild from guild, Waiting entries) |
| General | Start page, clock, minimap button, login summary, reminders, loot hand-out rules, price check |
| Appearance | Theme, scale, fonts, button styles, EllesmereUI sync |
| Widgets | Show, lock, background and in-combat behaviour of screen widgets |
| Key bindings | Open GHOST, Scratchpad, pinned notes, Deathroll |
| Games | The offer on flight paths, personal animations, and officer switches for each game and for AI |
| Guild | Officer ranks, guild time zone, loot recording, trials, combat logging, In dev page switches, Guild setup (officers only) |
| Permissions | Which ranks and team roles may do which actions (officers only) |
| About | Version, sync facts, source link and credits |
| Changelog | Every change by version, filterable by type and area |
