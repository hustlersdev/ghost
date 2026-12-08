# GHOST: version one design

GHOST stands for Guild Hub: Organize, Schedule, Track. It is a guild addon for WoW: Forever that puts the
roster, the raid calendar, loot, crafting and the bank in one window, and keeps them in step with the guild's
Discord through a bot the guild hosts itself. There is no website.

This is a draft for the owner's review, written 2026-12-05. Nothing is built yet.

## The three pieces

Every guild member installs the addon, which is the window they see in game. Addons share data with each other
through the game's own addon messages, so a member never needs anything else.

The GM or one officer also runs the companion, a small program that sits in the Windows tray and carries data
between the game's files and the bot. One person running it is enough for the whole guild, though more can.

The bot lives wherever the guild hosts it. It posts events to Discord, takes signups, sends reminders and keeps
the guild's record.

```
members' addons  <-- in-game messages -->  officer's addon  <-- files on disk -->  companion  <-- internet -->  bot  <-->  Discord
```

## How fast data moves

An addon cannot use the internet. The game reads an addon's files when a player logs in or types `/reload`, and
writes them when the player logs out or reloads, and that is the only door to the outside. Everything about sync
speed follows from it.

Between members in game, a change arrives in seconds, because any online guildmate with GHOST passes on what it
knows. Inside Discord it is instant: a member who clicks a button on an event post is recorded straight away. The
slow part is crossing between the two. A change made in Discord reaches the game the next time an officer running
the companion logs in or reloads, and spreads to everyone online from there. A change made in game reaches Discord
the next time that officer's game saves.

GHOST shows that delay instead of hiding it. A change made in game says where it has got to, either waiting
because no officer is online or on Discord, and an officer with changes queued sees how many are waiting, next to
a Reload button. The Officers page shows when the companion last checked in, and the bot warns the officers'
channel when a day passes without one.

A late answer on the day of a raid is the most urgent change and the one most likely to miss Discord, so GHOST
also sends it straight to the night's leader in game.

A few rules keep the sync simple:

1. Events exist in GHOST and nowhere else. Version one does not copy them into the game's built-in calendar, so
   there are never two calendars to reconcile.
2. The bot holds the guild's record and the addon holds a copy of it. Every change is stamped with the game
   server's time rather than the player's clock, along with its author and a sequence number, and the bot puts
   them in order. The record is a log that only grows: a correction is a new entry that names the old value, and
   totals such as attendance points are added up from the log instead of stored. When two officers change the
   same thing at once, the guild log shows both as a conflict rather than silently keeping one.
3. Only officers can change events and teams, team leaders can change their own team's nights and members, and
   a member can change only their own answers. Team leader is a role rather than a guild rank, so the list of
   leaders travels with the guild's record, and each addon checks the sender against both the rank and that
   list. A change from an officer or leader is accepted only when it comes from them directly, never passed on by
   another member, and an answer passed on by another member shows as provisional until the bot confirms it.
   Officer records such as awards, bench marks and attendance reach members who were offline the same way: a
   member's addon keeps a relayed copy marked provisional until the bot or the officer confirms it, so nobody
   waits a week for loot history just because they never overlapped with the loot master. A member who holds the
   Run loot permission counts as an officer for the awards they make.
4. Officer-only data, such as officer notes, absence reasons and Discord names kept to officers, is never sent on
   the guild channel. Officers pass it among themselves by whisper, and members' addons never hold it.
5. Answers lock when the raid starts. After that only officers and the team's leader can change a mark, and the
   change shows in the guild log with who made it. The answer buttons in the game and on the Discord post turn grey
   and read "Locked · 8:00". A member who is running late after the lock can still send a "running late" note
   with an arrival time, which reaches the leader without changing any mark.
6. A queued change stays in the saved file until the bot confirms it arrived, so a game crash that skips a save
   loses nothing. A night whose answers have not come back from Discord yet shows its Absent marks as provisional,
   and a night nobody recorded shows as not recorded rather than as everyone absent.
7. Addon messages appear to be blocked during boss fights on Forever, so GHOST holds changes until the fight
   ends. This comes from the reference project's notes and still needs checking in game.
8. Members are tracked as people, not character names. A person record groups a member's characters by the
   game's player ID, so a rename or a transfer keeps the history, and a member who leaves is marked as left rather
   than deleted. A character joins a person only when the member logs in on it or an officer links it, and
   officers always see alts even when a member hides them from the guild.

## What the client allows

The reference project's scan of Forever found that it runs the modern game interface under a classic look, with
the current `C_` function families, the current tooltip and settings systems, and the protections that hide some
values during combat. GHOST is designed for that client, not for the original 2006 one, and its first build task
is a `/ghost probe` command that measures each assumption below in game before anything depends on it.

The owner read the client's build in game on 2026-12-08 with `/run print(GetBuildInfo())`, which printed
`1.60.1 71309 Dec 4 2026 16001`, so the TOC declares `## Interface: 16001`. The same line in a later patch shows
whether that number has moved. `/dump` printed nothing on that client, so checks typed by hand use `/run print(...)`.

Several actions need a real click from the player, because the game refuses them from a timer or an event. Raid
invites, guild invites, rank changes, posts to public channels and messages in guild chat all happen on a click,
so Invite Going sends one batch per click (a party first, then the raid) and the welcome for a new member is a
prompt the officer clicks.

Addon messages share a small budget, roughly 250 bytes a second for each prefix once the server's throttle is
counted. Calendar and roster changes use one prefix and the Scratchpad another at lower priority, drawings are
compressed and capped in size, and a note pushed to a team goes to that team rather than to the whole guild.

During a boss fight some chat and unit details arrive hidden, so GHOST takes attendance snapshots and reads loot
rolls outside encounters, and widgets show when their data was last updated.

Role marks come from each member's own choice or an officer's, with a default worked out from their talents, and
members without GHOST show a question mark until an officer sets one. The Composition section shows which classes
are going rather than which buffs are active, because the addon cannot read buffs it has not seen. A loot row's reason is "Looted" unless the loot
master handed the item out through GHOST, which is the only way GHOST knows about a roll or a disenchant.

## The window

Finding things has to be easy, so GHOST has one window with a single row of pages and no tabs inside them.
Clicking a member, an event or an item opens its details in a panel at the side of the same page, and nothing
opens a second window. Each page has a search box in the same spot.

The game's screen is 768 units tall at a UI scale of 1, so a 1280 by 720 player at that scale has room for a
window of about 600 units plus the tabs below it. The window opens at that size, can be dragged larger, and never
shrinks below about 900 by 560. Window scale in Appearance goes down to 70% for small screens, and text size never
draws below 12 units. Widgets, pinned notes and the roll popup are placed against the screen rather than the
window and are kept inside its edges, so a closed or moved window never pushes them off screen.

A page never scrolls as a whole; the owner ruled this out on 2026-12-08. Each page is laid out to fit the window,
and a long list scrolls inside its own section instead, with its header row held in place. The player can resize
those sections by dragging the grip line beside them, such as the members table on a team's page, the split
between a team's loot history and its log, or the width of the side panel, and a section never grows so far that
the page would need to scroll. Sizes are saved in the player's own settings. Double-clicking a grip puts that one
section back, and Restore under Settings, Appearance, Layout puts them all back.

Clicking a member, an item or anything else that opens details brings them out in a drawer that slides over the
right side of the page and covers it, rather than a panel that pushes the page aside, so no column on the Roster
or anywhere else changes width when the player clicks something. The drawer is clipped to the window's edges while
it slides, so none of it, its border and shadow included, is ever drawn outside the window. The Calendar is the one exception: its detail panel
stays docked beside the month, so the month stays readable beside whatever day or night is open.

Every column that sits beside a page's main content folds away like a drawer, the way the Calendar's detail panel
always has. A thin strip on the column's inner edge holds an arrow, and clicking it folds the column into that strip,
which then shows the column's name written down its length so the player can tell what is folded there. That
covers the team list on Teams, the note list on the Scratchpad, the category list in Settings and the requests
column on Crafting. Each player's folds are saved with their sizes, so a page opens the way they left it.

Drawers and folding columns slide open and shut instead of appearing at once. A Motion panel under Appearance
turns the animations off for players who would rather not have them, and sets their speed to Fast, Normal or Slow.

Popup windows, such as Team settings, New team and the setup dialogs, drag by their title bar like the game's own
frames. A popup stays inside the GHOST window while it moves, and each kind reopens where it was last left.

Officers see extra buttons on the same pages members use, plus one page of their own for the guild log and
recruitment. Slash commands exist as shortcuts, but nothing requires one, and every label a player reads gets
checked by a person before release.

Text in the window is terse. The owner asked on 2026-12-07 that nothing a player reads addresses them as "you" or
reads as a full sentence, so labels are one to three words, facts are joined with a middle dot ("Night Shift ·
20-player"), and tooltips are short phrases. Docs and code comments keep writing in full sentences.

| Page | What everyone sees | What officers also get |
|---|---|---|
| Overview | The guild's message of the day and information, their coming events, the latest joins, loot and raids | Edit the message of the day and the information |
| Roster | Members, class, level, gear, attendance and points, who is online, who is on Discord | Notes, mains and alts, rank changes, invite and remove, inactive list |
| Teams | Every raid team, its size, its nights and who is on it | Create teams, set their size and nights, put members on them |
| Calendar | Raid nights and other events, who is going, their own answers | Create events, fill-in requests, attendance, absence log |
| Loot | Who got what, when, from which boss, and the guild's loot rule | Choose or build the loot rule |
| Crafting | Search for an item and see who can make it | |
| Bank | What the bank holds, searchable | |
| Scratchpad | Their own notes and drawings, notes shared with the guild, notes pushed to their teams | Push a note to a team |
| Layers | Online members grouped by the layer they are on, and swapping to another layer | |
| Games | Deathroll lobbies for the player's party or raid, as Deathpots with side pots, 1v1 Deathrolls or no-risk games, with a leaderboard, game history and debts, open to players outside the guild too | |
| Officers | Hidden from members | Dashboard, guild log, membership record, trials, recruitment message, recommended recruits |

Settings is the last tab in the row of page tabs under the window, set apart at the right end, and it fills the
window the way a page does, with its
categories listed down the left: Profile, General, Appearance, Widgets, Privacy and Key bindings, plus Guild and
Permissions for officers, and About and Changelog last for everyone. The category list is a narrow column, about half the width
of the lists on other pages, since its names are short and the room is better spent on the panels. Each category groups its options into small panels side by side, in the manner of the game's own
Interface options. An option has a short name of one to three words with its control lined up in one column on the
right, and hovering it shows a tooltip that explains what it does.

About is the same for every player, in a guild or not, and it is where the addon describes itself. It opens with
the logo, the full name, the version and the game it runs on. Further panels explain in a few lines how sync works,
link the source on GitHub and the CurseForge and Wago pages once they exist, credit the Hostiles guild for testing
and the contributors approved on the GitHub repo, whose names are added with each release, and list the addons and
libraries whose ideas shaped the design. GHOST takes ideas from them and no code. A one-line panel says GHOST was
built with AI help, from Claude by Anthropic. The game cannot open a web browser, so each link sits in a read-only
box the player can select and copy, as other addons do.

The last panel is a short note on where GHOST came from: it was made by @Vegas on Discord for Hostiles, a Horde guild on
WoW: Forever founded in 2026, which belongs to the Hustlers gaming community, founded in 2019. The guild's name is
followed by a red (H), the way players mark their faction, and the two founding years sit under it. That note is the one place
@Vegas, Hostiles or the community appears in the addon, and it credits the people who made GHOST rather than
branding the window.

The changelog is a Settings page of its own, after About, so releases can be followed over time. Each release is a
card listing what it added, what it fixed and what it removed side by side, newest first, and only the list of
releases scrolls under the page's header.

The General category's Window panel holds the start page, which is the page GHOST shows whenever the window opens. It starts as Overview and can be any page.

A player's profile belongs to the player rather than to one character. GHOST adds each character to it the first
time that character logs in with GHOST, with its class, level and professions, because an addon can only see the
character that is logged in and remembers the rest in its account-wide saved data. The Profile category lists
those characters in a table that fills the wide column from the top, with the Discord name and the times the
player has marked themselves away in a narrow column beside it. Each row of the table has a tick in its Main
column for the character that is the player's main, then its name with its professions underneath, its class and
level, its roles and its spec. The spec is the character's main spec, chosen from its class's specs, and the
main spec loot rules use it. Its column is headed Main spec. The roles
are the ones the player is willing to play on that character. A class with only one role, such as a rogue or a
mage, shows it fixed, and a class with several, such as a druid, paladin, warrior, priest or shaman, has a dropdown
of checkboxes, so a druid can be down for healing and damage but not tanking. Every character keeps at least one
role. The dropdown keeps the same width whatever is ticked, so the table's columns never move. The profile syncs to the guild, so an alt's attendance and loot show with its
main's on the Roster and in the player panel, and officers see the link even when the player keeps their alts
private.

The Discord name is typed in, on the Profile or at first launch, and Link sends it to the bot, which DMs that
Discord account to confirm before the link counts; until then the status reads "Confirm in DM". The player can
change the name the same way or remove it, which unlinks them.

Guilds split officer work differently, so the Guild Master names the guild's officer roles in the Guild category
rather than GHOST assuming one kind of officer. A role is a name and the officer who holds it, such as a raid lead,
a recruiter or a banker, and the Guild Master adds or removes roles with plus and minus buttons. Every change goes
into the guild log.

Permissions is a table of what each role may do, with one row per action. Its columns are the Guild Master, then
each officer role the Guild Master defined, then team leaders, raiders, members and trials, and the team leader
column counts only for the leader's own team. Running a team, meaning its members,
applications, settings and log, is not in the table at all, because it belongs to each team's leader and team
officers alone, and Create teams is shown locked to the Guild Master and the officer roles. Only the Guild Master ticks the boxes, so no
officer can raise their own permissions, and every change goes into the guild log. The Guild Master can always do
everything, and the ranks are the guild's own from the game. When the Guild Master adds or renames a rank in
the game, the table locks until they confirm how the new ranks map.

Not every guild wants to show everything to everyone, such as the bank, the Scratchpad or the loot history to
trials, so the table also has a Pages section with a row for each page. The Guild Master ticks which ranks and
officer roles see each page, and a page a player can't see is simply missing from their row of tabs. A team leader
also sees a page when the Team leader column allows it. Overview and Settings are always shown and are not in the
table. By default every rank sees every page except trials, who don't see the Bank until the Guild Master turns
it on, as the owner decided on 2026-12-08.

### The first launch

The first time a player opens GHOST, a small setup dialog sits over the window and asks four things. The first is
their Discord name, which they type in and confirm by DM, and who may see it: everyone in the guild, officers only,
or nobody, in which case GHOST never links it. The second is the same characters table as the Profile, with the main and each character's roles, and what they share with the guild,
which is their gear, their professions, which characters are their alts and whether guildmates see where they are on
the map. The third is the look: the window style, the font and the background opacity, where a player who runs
EllesmereUI is offered its style first. When EllesmereUI is installed and enabled, the step opens with the same
Sync style option as the Appearance settings, ticked to begin with, and while it is on the style, font and
background opacity come from EllesmereUI and are greyed out, in setup and in the Appearance settings alike. Without EllesmereUI the step shows only GHOST's own style, font and
background. The fourth covers reminders before their raids, a summary in
chat at login, the minimap button, and which page the window opens on. The last step sums up their answers in plain sentences along with their next
raid, and Settings can run the same setup again at any time. A player can skip it, and GHOST then uses the defaults
until they change them.

Sharing is the player's choice. A member who doesn't share their gear shows "not shared" on the Roster rather than
an empty column, and one who keeps their Discord name to officers shows that line only to officers.

### Setting GHOST up for a guild

The first time GHOST runs in a guild, someone has to make the guild-wide choices, and that is the Guild Master's
job. When the Guild Master opens GHOST and the guild has no setup yet, a guild setup dialog walks through five
steps: what GHOST found (the guild, its members and how many already run GHOST), the officer roles and who holds
each, the guild rules (the guild's loot rule, which loot gets recorded, and trial length and inactivity), Discord
(the bot and the companion key, which can wait until later), and a summary. Each answer can be changed later in
Settings.

Anyone else who opens GHOST before the Guild Master has done this sees a short dialog saying the Guild Master has
to set the guild up first, with when the Guild Master was last online. They can still go through their own
first-launch setup, and GHOST uses the defaults for guild-wide settings until the Guild Master finishes.

### Getting to the window

GHOST adds a tab to the right edge of the game's Guild & Communities window, under the tabs the game puts there.
Clicking it opens GHOST's own window and leaves the guild window open beside it. The tab shows only while the
player's guild is selected, because GHOST has nothing to say about a community, and it sits below whichever tab
is last so that it never lands on one of the game's tabs or another addon's.

Players who never open the guild window can reach GHOST from a minimap button or a key binding. The Open GHOST
binding is J by default, the key the game uses for its guild window, so pressing J opens GHOST instead. GHOST does
this with an override binding, which the game allows outside combat, rather than by replacing the game's own
function. A button beside the close button in GHOST's title bar opens the game's guild window for anything GHOST
does not cover. A Game guild window first setting under General, off by default, gives J back to the game for
players who want the game's window first and reach GHOST from its tab.

### The Overview page

Overview is the first page in the row and, unless the player picks another start page, the one the window opens
on. It answers what is going on in the guild at a glance. The left half holds the guild's message of the day and
its information text, the same two the game keeps. Only guild officers can edit them, and each change goes into
the guild log. The message section is as tall as its text, so a longer message makes it taller and leaves less
room for the information below it, and the box an officer types into grows the same way as they type. The right half lists the player's coming events,
both their teams' raid nights and guild-wide events, with the date, time, team and their own answer, and clicking
one opens it on the Calendar. Under that is recent activity, which keeps to members joining and leaving, loot
handed out and raid nights held, newest first. Each of the four sections scrolls on its own, so the page itself
never does.

When an officer edits the message of the day or the information, Enter saves the edit, as it does in the game's
own text boxes, and Shift+Enter starts a new line in the information, which keeps its line breaks when it is
shown. The message of the day is a single line in the game, so it takes no line break.

Below the guild information sits the guild's recruiting status, which every member sees. When the guild is not
recruiting it reads Not recruiting. When it is, it shows either open recruitment, meaning any role and any class,
or the list of what the guild needs, such as two healers who are Holy priests, one tank of any class and one
damage dealer who is a warlock, followed by the raid nights and hours a recruit is expected to make. Officers see
an Edit button there that takes them to the editor on their dashboard.

Officers set the recruiting status in a Recruiting section at the top of the dashboard's right column. A checkbox
turns recruiting on or off, and a choice between open recruitment and specific needs follows. A specific need is
a count and a role, and it can be narrowed to a class that plays that role and then to one of that class's specs;
a guild that only cares about roles leaves the class and spec on Any. Changing a need's role clears a class that
cannot play it, and changing the class clears the spec. Under the needs the officer picks the raid nights and the
hours. Whatever is saved there is what the Overview shows, and the Looking for guild tab uses the same needs and
nights to put the listed players who match first and to mark which need each one fills.

The Recruiting section also has a List publicly checkbox, which starts off. With it on, GHOST players looking for a guild on the same
realm and faction see the guild's recruiting status on their Overview, with its needs, raid nights and raid hours
and a button to whisper an officer. The raid hours are not converted. They appear as the guild set them, with the
guild's time zone named beside them, as the owner decided on 2026-12-08, and a player outside the guild sees that
time zone nowhere else. This listing is the one piece of guild data that reaches players outside the guild, and only because officers
chose to publish it.

Every guild time in GHOST, from events on the Calendar to raid hours on the recruiting status, is in server time
by default, since that is the clock the game itself shows. Guild management can pick a different time zone in the
Guild settings under Time, and the footer of the window names the zone in use on every page so nobody has to
guess which clock a time is on.

The footer starts with the sync status. A green bauble sits beside it while sync is healthy, and it turns amber
while changes are waiting to reach Discord. After the status and the time zone comes the addon's version, so a
player asking for help can read it off any page. The first release is 1.0.0, and the mockup shows a placeholder
until then. How later versions are numbered is decided once the design and the feature scope are finished.

### Players outside the guild

A player with GHOST who is in no guild sees only the Overview, the Games page and Settings. Their Overview lists
what GHOST does once a guild runs it, offers the games, and shows any guild run they are in as a pick-up player:
the guild, the raid, the loot master and the rule. In such a run the player takes part in the loot system exactly
as a guild member does, through the roll window, and in nothing else.

Apart from a recruiting status the officers chose to list publicly, no guild data ever reaches a player outside
the guild, whether they are a pick-up player in a guild run, a member
of another guild in the same party, or just standing nearby. GHOST keeps that strict in four ways. Guild data
travels only on the guild addon channel, and on whispers between two members of the same guild. Every incoming
message is checked against the receiver's own guild roster, and one from a player outside the guild is dropped
unless it is one of the few group messages. Those group messages, sent on the party or raid channel, carry only a
loot roll (the item, the rule's name, the rollers and their numbers) or a game, and never notes, attendance,
answers, the roster, the bank or anything else the guild keeps. A pick-up player's GHOST holds a roll only in
memory, drops it when the item is awarded or they leave the group, and saves nothing from the guild to disk; the
guild's own members record the result in its loot history. Each guild's data is also tagged with the guild and
realm, so two guilds whose members share a group never mix.

## Calendar, teams and absences

Most of the work in version one goes here.

The Calendar opens on the player's own team with its panel shut, so the month has the full width of the window.
Clicking any day opens the panel for that day, whether or not anything is planned on it. The panel lists the
day's events and who is away, and for a day still to come it has an Add section with New event, for officers and
team leaders, and Mark away, for anyone, both starting on that day. Clicking an event opens that event instead,
and clicking the open day again shuts the panel. The picked day is lit in a pale white, like the highlight on
today, and the day under the mouse gets a fainter version of the same light, so the player can see which day a
click will pick. A handle on the panel's edge folds it away as well.

### Teams and raid nights

A team is a name, a size, a list of members and the nights it raids. The size is the raid's player count, so a
guild might run two 10-player teams and one 20-player team. Each raid night has a weekday, a start time, a length
and the raid it is for. A member can be on more than one team, and their calendar shows the nights of every team
they are on.

Teams have a page of their own. Its left side lists the teams with their leader and how many spots each has
filled, and clicking one shows who is on it and when and where it raids. A member can apply to a team there or
leave one they are on, and the same page lists the members who have no team yet. The Apply or Leave team button
sits at the right end of the banner, on the same line as the team's name, with the Team settings button beside it
for the team's leadership, and a member of the team never sees Apply. Leave team asks once more in the same spot,
with Leave and Stay, before the member is taken off the team.

Only guild officers and the Guild Master make teams, and GHOST fixes that rule rather than leaving it to the
Permissions table. A new team needs a name, a size and a leader, and everything after that belongs to the team.
The leader can promote any member of the team to team officer, remove one, and pass the lead to a team officer
when stepping down, after which the old leader stays on as a team officer. The leader and team officers run the
team's nights: they send invites, are the choices for loot master and run the loot session, edit the team's
settings and set members' Active, Reserve or Bench status. Being a guild officer gives no say over a team; a
guild officer who should help run one is made a team officer like anyone else. The leader adds and removes members, answers applications, and sees the
team's audit log, which records attendance for each night, loot handed out on the team's raids, members
joining and leaving, and the late and absent notices members post for its nights along with the reviews of
their excuses. The log can be filtered to one of those four, whose types read Attendance, Loot, Members and Late
and absent, and only the
leader and officers see it by default. The guild sets that default in Settings, and a leader can open their own
team's log to the whole team.

The top of a team's page is a short banner the leader picks from presets named for raids (Molten Core, Blackwing
Lair, Onyxia's Lair, Zul'Gurub, Naxxramas, or plain). The addon draws each from the client's own raid artwork behind
a dark wash, so the text stays readable and GHOST still ships no art of its own. The banner carries the team's
name, size, leader, spots filled, attendance and next raid on one line. Under the team's buttons at its right end,
the leader and team officers can type a short pinned note, such as a reminder about fire resistance gear for
the next Blackwing Lair night, which the rest of the team reads there and which goes into the team's log when it
changes. The sections below it use soft tables
with no row stripes, so a page that is mostly lists doesn't tire the eyes.

Under the banner, the requirements sit in the left column and the schedule in the right one. The raid buffs, or
the approved classes when buff tracking is off, run across the page in one row directly above the members table. Each requirement reads as one line per role, such as "Tanks · 1 of 2", in red when the team is short; the
section's header carries no summary, because the red lines already say it.

Below the members comes the team's loot history: the items from the raids the team runs, each with the date, the
item, who won it and the reason, such as "Won with 94" or "Disenchanted". It shares the rest of the page's height
with the requests and the audit log, side by side, and each scrolls on its own.

The search box on the Teams page narrows the team list to the teams that have a matching member on their roster,
and selects the first of them. The list also marks the team the player leads or helps run, and on a team the
player belongs to it adds a line when they are not expected at that team's next raid: "Benched" with the day when
they posted Absent or were benched for that night, or "Reserve" or "Bench" with the day when that is their
standing on the team. The list is kept narrow so the team's own sections get the width.

Everything a team's leadership can change lives in a team settings window, opened by a Team settings button that
only the leader and the team officers see. The window groups its options in panels of labelled dropdowns: the
team (name and size, which only the leader changes, then the leader with a Pass lead choice, the team officers
with a Promote choice, and the raid nights), loot (the team's rule, and the number of reserves each member gets
under soft reserve), requirements (the minimum gear score), classes (the approved classes and the buff tracking switch), and the page (banner
and who can read the log). Keeping these out of the page leaves the page for reading.

The leader and team officers set the team's role targets right on the page: how many tanks, healers and damage
dealers it wants. For them each target in the Requirements section is a dropdown, and everyone else sees the
plain number beside the count of Active members in that role. The lowest gear score the team accepts is an option
in the team settings window; at 0 it is off and the Requirements section leaves its line out. A member whose gear is under the minimum shows their
score in red on the team's list. The raid-night Composition uses the same targets, so "1/2" in red means one
tank of the two the team asked for.

The leader also approves the classes the team takes. Approved classes are listed for everyone, and a member whose
class is not approved shows it in red. Buff tracking is an option a leader turns on per team: it lists the raid
buffs the approved classes bring (Fortitude, Arcane Intellect, Mark of the Wild, the paladin blessings, Battle
Shout, Trueshot Aura and Healthstones in an Alliance guild) as the game's own spell icons, each with the Active
member who casts it beside it. A buff nobody can cast shows its icon greyed with a red dash, and hovering any
icon names the spell. One paladin counts for one blessing, so three blessings need three paladins. The class list follows the
guild's faction, so a Horde guild sees shamans and their totems in place of paladins.

Each member on a team has a Status column with two parts. The first is an activity light, a small round bauble
that is green if the member was online within the last three days, yellow from three to fourteen days, and red
after fourteen days. Its tooltip gives the last time seen. The second is the member's standing on that team, which
only the leader or a team officer changes:

- Active members hold a core spot and start as Going on every raid night.
- Reserve members are the pool that fills the main roster. On a raid night they wait in their own Reserve list
  instead of Going, and team leadership pulls one in with one click.
- Bench members are held out by team leadership, which can be a disciplinary step. They show in the night's
  Bench list marked "team bench" and stay out until their status changes on the Teams page.

A member who posts Absent for a night is benched for that night on every team it belongs to, without anyone
having to do it. The night's Absent list reads "benched" for the team's leadership, the Going header shows how
many spots are open and how many reserves are waiting, and on the Teams page the member's status gains a
"Benched" note naming the night, for any night in the coming week.

Hovering the column header explains the colours and the three standings. Standing is per team, so a member can be
Active on one team and Reserve on another. Changing it is recorded in the team's audit log.

Once a team has its nights, the calendar fills itself in four weeks ahead, so officers have no weekly chore. They
can still cancel or move a single night.

Only the Guild Master, the officer roles and team leaders can create events, and the Permissions table shows that
row locked. They add anything beyond raid nights with the New event button, such as a guild meeting or an extra
dungeon run. A guild event needs no team: a team leader can make one for the whole guild as easily as for their
own team, and can attach only their own teams. A one-off
event is either open to the whole guild, where members sign up if they want to go and it can have a spot limit, or
belongs to one team, whose members start out going as they do on a raid night. A day can hold several events.

The month reads like a month view in Outlook. Each event is one line with a dot for the player's own answer, the
start time and the name, and a day shows up to three before it shows two and a link that lists the whole day in
the side panel. The cut is worked out from what fits, so no event is ever hidden without the link saying so.

The calendar's month name opens a small picker of the twelve months with arrows for the year, and the arrows
beside it step one month at a time. Each event is a single line: a dot for the player's own answer, the start
hour, the short name raiders use, such as MC, BWL, ZG or Ony, and the team the event belongs to, which shortens
first when a day is narrow. A guild-wide event has no team after its name. The full name, time and team are also in
the tooltip. Months ahead show each team's weekly raid nights in the same way.

### Away schedules

Anyone can share when they are away, from the Away button on the Calendar or the Profile. An away entry has a
start and end date, an optional note, and who may read the note: the whole guild, or officers only. It can repeat
weekly or every other week on chosen weekdays, the way a calendar invite repeats, so someone who works Monday and
Wednesday nights says so once. A repeat runs for two weeks, one month, two months or three months and never
longer, so no entry fills the calendar forever; the player renews it when it runs out. A box that starts ticked also posts Absent for the player's
own raid nights inside the stretch, with the note as the reason.

Away people show at the bottom of each day they cover, under that day's events: one person reads as their name
and "away", and two or more read as a count, such as "3 unavailable". Clicking it opens the side panel with the
day's list, each person's dates or repeat, and the note where the reader may see it.

### Answers and absences

Before a raid, a member's answer is Going, Late or Absent. Everyone on a team starts as Going for that team's
raid nights, so nobody has to answer every week. Absent means the member won't be there and said so ahead of
time; the owner renamed it from Known Out on 2026-12-08. The answer is the same whether it is given in the addon or with a button in Discord.

The night's side panel shows the three answers as a row of buttons, and the one in force is lit with a check mark,
so a member can see their answer at a glance. The other two keep the same bevelled button shape, only darker and
greyer. Choosing Late or Absent lights that button straight away and opens a box for the reason, and that is the
only way to post one. Absent can run through a later date for something like a holiday, and it then covers every
raid night of theirs up to that date. Choosing Going again takes the answer back. GHOST records who posted each
answer and when, and taking one back is recorded as well, so the history stays honest.

On an event open to the whole guild the answers are Going and Not going, and nobody starts as Going.

An absence a member posts is a request until someone reviews it, because an absence only counts as excused once
it is approved. A team's leader and its team officers review the absences on their team's raid nights, and guild
officers can review any absence, on any team's nights or on guild-wide events. Until it is approved, a pending
absence counts as missed in attendance, the same as a declined one (owner, 2026-12-08). Each absence shows "excuse pending" beside the member's name on the
night until then, and the member sees the same tag on their own answer. The reviewer approves or declines it with
a tick or a cross on that row, or from the Absences queue on the Calendar's toolbar, whose button carries the
number waiting. The queue shows each absence as a small card with the member, the night and the reason, and keeps
the ones already decided below the waiting ones. Every decision goes into the team's log. A posted absence that
is changed or posted again goes back to waiting.

### Raid night for the leader

When a team leader or an officer opens a night, a Composition section sits above the answer lists. It counts
tanks, healers and damage among those going or late against the team's targets, names the buff classes nobody
going plays (from the team's approved classes when it tracks buffs), and counts the late, the benched and the
unseen. A role under its target shows red.

Every name on the night carries a small role mark beside it, a shield, a cross or a blade, in the manner of the
game's group finder. Each member picks their main role at first launch and can change it in Settings or in the
Main role column of the Roster. Beside it, an Off spec column holds a second role from those the member's class
can fill, and it starts as N/A, which is also the only choice for a class with one role, such as a rogue or a
mage. The pickers are plain text with a small arrow and no box. A member sees the arrow on their own row; an
officer's arrows on everyone else's rows appear only while the mouse is over that row, so the list stays quiet.
An officer can set anyone's roles from the same columns, which covers members who never
installed GHOST and members whose pick doesn't match what the raid needs. A role an officer set says who set it in
its tooltip and in the guild log. The member can still change it back, and that is logged too. Team leaders don't
set roles; they set how many of each role their team needs.

A late answer carries an arrival time, so the leader knows whether to pull without them. A member who has
neither GHOST nor a linked Discord account shows as unseen under Going, because nobody has asked them and the
default Going may be wrong.

A team can hold more members than its raid size, and the leader benches anyone over the limit from the night
panel. Benching is logged in the team's audit log with who did it, and a benched member still earns attendance credit, which the guild sets beside the other marks in Settings.
A night is started from its panel on the Calendar by the team leader, a team officer or, for a guild event,
its organiser. Start event opens up to an hour before the start, a window the guild can set under Settings,
Guild, Events, so groups can fill early. Starting the night brings out an Invite Going button that sends raid
invites to everyone going and whispers anyone missing. GHOST hands raid lead to the team leader, or to the event's
organiser, and checks the loot method. When it isn't master loot with the night's loot master, the panel says so
with a Set master loot button, and GHOST reminds the raid leader in chat until it is set, every two minutes by
default; the interval, or no reminder at all, is a guild setting beside the start window.

When the night's loot rule is soft reserve, each member's night panel gains a Reserve choice listing that raid's
items, with one picker for each reserve the team allows, and reserves lock when the raid starts. The team leader
sets how many items each member may reserve, from one to three, in the team's Settings section on the Teams page,
and the team banner shows the count beside the rule. The night panel names the rule in force under the team and size.
Whether members see each other's reserves is a setting that appears beside the soft reserve rule in the Loot rules
panel. The default, Whole raid, lists every reserve for the night under the member's own choice, so nobody is
surprised when an item drops. Set to Loot master, a member sees only their own reserve until the reservers roll,
while the loot master, team leaders and officers still see them all.

The leader picks the night's loot master in the same section, from the team leader and officers, and only one
loot session can run per raid. Anyone else who opens the session sees it read only.

A member who is already locked out of a raid shows "saved" beside their name, so an alt run never fills up with
mains who can't enter. Each addon reports its own characters' lockouts, the way it reports gear.

### Filling in

A trial isn't on a team yet, and some full members aren't either, so each raid night gives any of them a button to
ask for a fill-in spot, as the owner decided on 2026-12-08. Officers see the request on that night and either give a
spot or decline. A player with a spot is expected that night like any team member, and for a trial the nights they
fill in also count towards their trial.

### Attendance

On the night, the addon of an officer in the raid notes who is in the group at the start and as the evening goes
on. Afterwards each expected member is marked Present if they attended or Late. A member who didn't come is marked
Absent. The absence is excused when they posted it beforehand and it was approved, and not excused when they never
said or the excuse was declined or is still waiting, as the owner decided on 2026-12-08.

Marks can be corrected by whoever runs the night. A team's leader and team officers correct their team's raid
nights, and guild officers correct guild-wide events, where the expected members are those who signed up as
Going. Edit attendance on a past night's panel puts a small dropdown on every name, and a team's page offers the
same thing per member: clicking a name in the team's member table opens that member's panel with the team's
nights listed, each with its own dropdown for those allowed to change it. Every change goes into the team's log,
or the guild log for a guild-wide event.

A member's attendance is one score built from every night they were expected, their teams' raid nights and the
guild-wide events they signed up for, so a team night counts towards it like any other. Present and Late count as
attended. An approved absence is left out of the count entirely, so it never lowers the score, while an absence
that was declined or is still waiting counts as missed. The Roster shows the overall score, a team's page shows
each member's score for that team, and the member's panel lists the score for each team and for guild events
before the nights themselves.

Attendance can also feed DKP, for a guild that uses it. Most DKP systems award points for each boss killed, so under
the DKP rule every member in the raid earns the amount the guild sets for each kill. The guild can choose to add
points for attendance marks on top of that, for example ten for Present, five for Late, nothing for an approved
absence and minus five for one not excused. Kills and attendance go into one DKP total, which is what loot bids
spend, and the Roster shows each member's total next to their attendance. A guild on any other loot rule sees no
points at all.

Event times are stored once and shown to each player in their own local time, both in game and in Discord.

## Scratchpad

The Scratchpad is a drawing board that everyone in the guild can use. A note can hold freehand lines in a few
colours, typed labels placed anywhere, and the game's own raid marker icons, so a raid leader can sketch where
people stand on a boss and a member can keep a herb route or a list of reminders.

The tools sit in one tray under the board. From the left it holds the Pen, Text and Eraser tools, the pen colours,
which also colour text, and the eight raid markers as stickers. With the Text tool picked, the tray also shows
the box for the label and a size dropdown beside it, with Small, Medium, Large and Huge, so a short note and a big
callout can sit on the same board. Medium is the size to begin with, and each label keeps the size it was placed at. Clicking a sticker picks it, and clicking the board
places it. As in the game each marker can be on a note once, so placing a skull that is already there moves it.
A placed marker is underlined in the tray, a right-click on it there takes it off the note, and a Clear button
beside the stickers takes them all off. At the right end of the tray are Undo and Erase all, which wipes the whole
note after asking first.

Every note starts private. Its owner can share it with the guild whenever they like and stop sharing it again, and
officers can also push a note to a team, which puts it in the list of every member of that team. A pushed note
never pins itself to anyone's screen; each player decides that for themselves. Grid lines behind the board can be turned on or off from the note's header, and the player sets their spacing
in pixels beside the switch. Both are saved with the player's own settings.

The page lists the notes pushed
to the player's teams under Received notes, then the notes shared with the guild and the player's own notes, each group under a header bar
like a side-panel section with its count on the right, so the groups are easy to tell apart. Clicking a group's
header folds it, and the list remembers which groups the player folded. A shared note from someone else can be hidden, which moves it into a Hidden group at the bottom of the list
where it can be shown again, and anyone can make a private copy of a shared note to change it.

Hiding only tidies one player's list; deleting removes a note. A player can delete any note of their own, and
guild officers and the Guild Master can delete any shared or pushed note they can see, which removes it for
everyone and from anyone's pinned overlay. Both ask first, and an officer deleting someone else's note is recorded
in the guild log with the note's title and owner. Nobody but its owner can delete a private note.

A shared note updates for everyone each time its owner lifts the pen. Addon messages carry 255 bytes at a time, so
GHOST thins each stroke to the points that matter before sending it, and a busy drawing takes a few seconds to
reach everyone. Sending waits while a boss fight blocks addon messages. Only players with GHOST see a note, because
an addon can send drawing data but not a picture.

The game has no paint surface for addons, so GHOST builds each stroke from short line pieces as the cursor moves.
That needs checking on Forever before the Scratchpad is built, and the number of pieces on screen has to stay low
enough that drawing doesn't slow the game.

### Pinning a note to the screen

Any note can be pinned to the screen, where it floats over the game with a see-through background at the
visibility the player picks. That visibility is a slider from 10 to 100 percent with a number box beside it, and
moving the slider changes the number while typing a number moves the slider. A newly pinned note starts unlocked, with a dashed outline and a title bar holding
a lock button beside its close button, so the player can drag it into place straight away. Clicking the lock fixes
the note where it is. A locked note's lock and close buttons fade out completely and fade back in while the
pointer is over the note, so a locked note shows only its drawing during play. Clicks still pass through a locked
note to the game: in the addon its frame takes mouse movement for the hover but not clicks, which needs checking
on the Forever client. Lock all and Unlock all on the Scratchpad and in the Widgets settings change every pinned
note and widget at once, and pinned notes stay where they were put between sessions.

A pinned note carries a small gold pushpin beside its title in the Scratchpad's note list, so the player can see
which notes are on their screen without opening each one. Right-clicking a note in the list opens a small menu at
the pointer, in the style of the game's own right-click menus, that pins the note or unpins it, so the player
doesn't have to open a note to change that. Clicking anywhere else or pressing Escape closes the menu.

GHOST offers two key bindings, one that opens the Scratchpad and one that shows or hides every pinned note. It
never takes a key by itself, so the player picks both in the game's Key Bindings menu, under GHOST. Showing a
pinned note works in combat, because nothing about it is protected.

## Guild widgets

A widget is a small read-only panel a player places anywhere on their screen, the way a pinned note is, and each
one shows a single guild fact. Version one offers the next raid with the player's answer, the counts for the next
raid night, who is online, the last few items looted, the player's own attendance, a guild feed of members
joining, promotions and rare or epic loot that guildmates receive, the bank's gold and flasks, and loot to roll.

Loot to roll lists the items the loot master has looted from bosses but not yet rolled off, each with a timer
showing how long until it can no longer be traded. The loot master right-clicks an item there for a small menu:
Roll off, Disenchant or Guild bank, and Award to the winner once a roll has finished. Roll off puts a small window
in front of every raider with GHOST, pick-up players included, with Main spec, Off spec and Pass, and a roll
tracker that lists each roll as it arrives, ranked by the rule, with the time left. The tracker folds to its title
bar or closes for that roll, for players who would rather not watch. Settings has a Widgets category where a player turns each one on, and none is on until the player picks it.
Below the widget cards, a Placement panel and a Look panel always sit side by side in the same place. Placement
shows or hides the widgets, locks or unlocks them all at once and resets their places, and Look chooses how solid
their background is and whether they fade or hide in combat. Each widget the player turns on adds its own small
panel of options below those two, in the order the player picked them, such as which teams the next raid comes from, how many rows the loot list keeps and its
lowest quality, or which kinds of news the feed shows. The chosen widgets, their order and their places are
saved in the player's own settings. A key binding shows or hides every widget along with the pinned notes.

A widget locks the same way a pinned note does. It starts unlocked when placed, with a lock button and a close
button in its header, and once locked those buttons fade out until the pointer is over it. Widgets never act,
apart from the loot master's right-click on Loot to roll, and a locked one lets other clicks through, so they stay
safe in combat.

## Appearance

The Appearance category offers four themes: Classic, which is the game's own colours, Slate, Midnight and High
contrast. It also lets a player scale the window, turn off the row stripes, and switch status colours to a colour-blind safe pair, where good is blue and bad is orange.

A Window panel holds the frame itself. Its background slider runs from 20% to 100% and makes only the panel
colours see-through, so text, icons and class colours stay solid over the game world. The border can be the default
metal frame, a thin line, a gold frame, none at all, or a custom colour. The background texture is picked from a
list built at login out of the game's own art and any background textures other addons have registered with
LibSharedMedia, the same check EllesmereUI and others make for loaded libraries, with None for a flat colour.

A Font panel sets the type, and it applies inside GHOST only. A global font covers everything, and headers and
normal text can each take a different one or follow the global font. The panel also holds the font size, which
never draws below 12 units, and the text effect: none, a shadow, an outline, a thick outline, or a shadow with an
outline. The font lists hold every font the client can draw: the game's own, such as Friz Quadrata, Arial Narrow,
Morpheus and Skurri, plus any font other addons have registered with LibSharedMedia, the way ElvUI and EllesmereUI
build their font lists. GHOST's default is the plainer sans-serif the game ships for numbers, because the owner
found the serif hard to read in a dense calendar. A Reset to defaults button at the bottom puts every Appearance
option back.

When EllesmereUI is installed, Appearance gains an EllesmereUI panel with a Sync style switch, which starts on for
players who have it and is also offered at first launch. While it is on, GHOST reads EllesmereUI's own saved
settings for its colours, fonts, text effect, border and texture, so GHOST looks like the rest of that player's
interface, and those controls in Appearance lock with a "Set by EllesmereUI" tooltip. Window scale, font size,
background opacity and the colour-blind option stay the player's own. Turning the switch off puts back the
player's own GHOST style exactly as they left it. Reading another addon's settings is only reading,
and GHOST never writes to them. Class and quality colours never change, because players read them everywhere else in the
game.

## The other pages

Every column header on the Roster sorts the list. Clicking a header sorts by that column ascending, a second click
makes it descending, and a third takes that column out of the sort. Sorts stack rather than replacing each other,
and the column clicked last always leads, so the list visibly reorders on every click. Clicking Name, then Class,
then Main role groups the roster by role, sorts each role by class, and lists names alphabetically within each
class. Changing a column's direction makes it the leading sort again. Hovering a header names what the column holds,
even where the title already makes it plain. Columns holding a short value of the same width in every row, which
are Class, Level, Gear, Att., Pts, Discord and GHOST, are centred under their headers, while names, roles, rank,
teams and last online read from the left. A header in the sort shows an arrow pointing up or down beside its title,
with a small number for its place in the order once more than one column is sorted. The arrow has space kept for
it in every header, so the columns never move as sorts come and go. Rank sorts in the guild's rank order, Last
online puts those online first, and members on no team sort after those on one. The Roster also has a Class column
beside the name. Every row is one line high: a member on several teams shows as many as fit, cut off with an
ellipsis, and hovering the cell shows them all.

The Roster shows gear without anyone being inspected, because each member's addon reports its own gear, item
level and professions. Clicking a member opens a panel with their name, level, class, rank and when they were last
online at the top. A General section that folds like the others holds three tiles for item level, attendance and
points and a short list of their teams, join date, inviter, Discord name, GHOST and alts, and then come their gear slot by slot, their professions with skill, their last few raid
nights with the mark for each, and their absences. Clicking the same member again, or empty space in the list,
closes the panel and gives the Roster its full width back. It also shows who has linked their Discord account and who has GHOST installed,
and who invited the member, which GHOST reads from the game's message when someone joins.

A member who is not an officer can suggest someone for the guild with Recommend Invite on the Roster. The popup
asks for the character's first and last name, both required because an invite needs the full name, then the class,
a main spec dropdown that lists that class's specs, and the level typed as a number from 1 to 60. A row of
checkboxes says whether they are interested in raiding, PvP and crafting. Ticking crafting shows two dropdowns side
by side, Profession 1 and Profession 2, which start at N/A and never offer the same profession twice. The spec sets
the new member's main role if they are invited, and the professions go onto their roster line. When
recommendations are waiting, officers see a Recommendations section under the Roster list, which scrolls and
resizes like any other section, with Invite and Decline on each. A player invited this way counts as invited by
the member who recommended them, and their panel's Invited by line says so, with the officer who sent the invite
in its tooltip. Each step goes into the guild log.

Characters on Forever have a first and a last name, and GHOST shows both wherever it names a member in full.
An officer can give a member a nickname in the member panel, which then shows in quotes in place of the full
name, with the full name under it, and the change goes into the guild log.

Hovering a member on the Roster opens a tooltip shaped like the one the game shows over a player: their full name
or nickname in class colour, the guild and rank, and their level and class, followed by their attendance score, item level and
join date.

Items everywhere in the window show a small icon framed in their quality colour, and hovering one opens a
tooltip shaped like the game's own. The player panel on the Roster lists the loot that member has won, and its
gear list shows each item's enchant under it in green, with "No enchant" in red on a slot that takes one and has
none, so a raid leader can spot what is missing before a night; the Gear header counts the missing ones. Enchants
are only expected at level 60. Hovering a piece of gear, or the enchant line under it, adds its enchant to the item tooltip, and for a slot an
enchanter can fill it names the enchant and every guildmate who knows it, online ones first. Head, legs and
shoulders take reputation enchants rather than a profession's, so their tooltip names the source instead. Who can
craft a piece of gear is a question for the Crafting page, not for gear someone already wears.

### Members who leave

When a member leaves the guild or is removed, GHOST sees it in the game's guild roster and clears what belonged
to them: their profile, alts, away times, notes, sign-ups and the events they created. The loot they were awarded
stays in loot history and every guild and team log line about them stays, with their name shown in grey. A team
they led passes to its first team officer, or to the Guild Master when it has none, and an officer role they held
goes back to the Guild Master. A trial who leaves takes their trial tracker with them. Officers remove someone from the member panel, which asks once and says what will
be cleared and what is kept.

Loot history is recorded automatically in raids, above a quality threshold the guild sets. Each row shows who
received the item and why, such as "Won with 94" or "Disenchanted", along with the boss, the raid and how many
people rolled. Guild events that aren't a team's raid night, such as a Stratholme baron run or a Dire Maul tribute
run, record their loot the same way under the event's name, and the Loot page's filter has a Guild events choice.

Every roll is kept with the award, not just the winning one. Clicking a row opens the item in the side panel with
its date, event, loot master and rule, the result, and a ranked list of everyone who rolled: their choice (main
spec, off spec or reserve), their +1 count, the number the game rolled, and the reroll when a tie was settled by
one. The winner's row carries a check, and those who passed are listed underneath. An item the loot master hands
out without a roll reads "Awarded by LM". Hovering that reason lists who held authority in the run: the loot
master, the team officers there and any guild officers there. The item's side panel shows the same list in an
"In the run" section in place of rolls. Searching the Loot page finds a player among the rollers as well as the
winners, and the Mine filter shows items a player rolled on as well as items they received, so a raider can see
every time they lost a roll. Officers can correct an award from the item's panel. Edit award opens a popup with
the item, who has it now, a list to pick who it goes to, rollers first, and a reason box. Save stays off until a
different player is picked and a reason is written. The change goes into the team's log, or the guild log for a
guild event, and the item's panel keeps an Edits section listing each change with its reason and who made it.
Officers can also copy an item's history out as text.

Gargul, a popular loot addon, was a reference for which details are worth recording, such as +1 counts, rerolls
and a raider's own roll popup. Its licence reserves all rights, so GHOST takes ideas from it only and none of its
code or art.

### The roll window

When the loot master announces a drop, every raider with GHOST gets a small roll window in GHOST's own frame: the
same metal edge and gold title bar as the main window, placed against the screen so it appears whether the main
window is open or not. Dragging its title bar moves it, as with the game's own frames, and it opens in the same
spot for every later drop. It shows the item's icon and name in its quality colour with
the game's tooltip on hover, the slot, the boss and the rule in force, an "Owned" tag if the player already has
it, and which drop of the boss's loot this is.

Every raider in the group sees every roll live, as each one arrives, in a list ranked the way the rule ranks it,
with a count of rolls in and raiders still to answer, and the names of anyone who passed below it. The list is
there from the moment the drop is announced, so a raider can see what they are up against before choosing, and it
scrolls once it passes about eight rows. Before answering, the window holds three buttons (Main spec, Off spec and
Pass) above the list and a timer bar below it.

Every roll is the game's own /roll, so nobody has to trust a number GHOST made up. Main spec sends `/roll 100` to
chat and Off spec sends `/roll 99`, a Reserve roll is `/roll 100`, and Pass sends nothing and only tells the other
addons. The loot master's addon reads the results from the game's system messages and sorts each roll by its
range, so a 1-100 roll counts as main spec and a 1-99 roll as off spec. That also means a raider without GHOST
takes part by typing the same two commands, and the window's hint line says which is which. A roll outside those
ranges, or a second roll from the same player on the same drop, is ignored and shown to the loot master. After answering, the buttons give way to the player's own roll and
rank, "Main spec · 94 · Rank 1 of 5", and the player's own row in the list is lit. When the loot master awards the
item, the window shows the result, such as "Won by Thornwick · 97", above the same list until it is closed or the
next drop is announced. Rolls typed in chat by players without GHOST join the list the same way.

Under soft reserve, an item somebody reserved is rolled for by its reservers only. A reserver's window offers a
Reserve roll button and Pass, everyone else's shows who reserved it and the reserve rolls as they come in, without
buttons, and the sub line reads "Reserved · 3". An item nobody reserved falls back to main spec over off spec,
which the sub line says.

Officers choose the guild's loot rule once, in a panel on the Loot page. A team leader can give the team its own
rule on the Teams page, where the default is the guild's rule, and the event leader can change it for a single night
in the night's leader section or at the top of the loot session. The night's rule is the one that applies. Each
team's banner carries a Loot tag naming the rule the team plays under, such as MS > OS +1 or Soft reserve, and its
tooltip says whether that is the guild's rule or the team's own choice, so nobody has to open settings to find out.
The night panel names it too. Changes to a team's or night's rule go into the team's audit log.

GHOST's default rule is main spec over off spec. The +1 count is a separate switch beside the rule, which officers
turn on for the guild in the loot rule panel and which starts off, as the owner decided on 2026-12-08. A team leader
can turn it on or off for the team in the team settings whatever the guild has chosen, and the banner's Loot tag
shows +1 whenever it is on. It applies wherever main spec rolls decide an item, so under soft reserve it covers the
items nobody reserved, and DKP ignores it because points decide there. With +1 on, each main spec win adds one to
the winner's count for that run. A main spec roll always beats an off spec
roll, whatever either player's count. Among main spec rolls the lowest count wins and the roll only decides between
equal counts, so a player on +1 wins only when every other main spec roller is on +1 or more. When the highest roller
already has a higher count than someone below them, the item goes to that next player instead, and they take the +1.
A player on +1 who wins again goes to +2. Off spec rolls rank on the roll alone and an off spec win adds nothing to
the count.

Soft reserve and DKP follow once the default rule is out, and both can grow after that. Under soft reserve the raid
still rolls, but only players who reserved the item roll on it. Reserves come from an imported soft-reserve list or
from GHOST's own reserve choice, and only those made before the raid leader locks the reserve list count. Under DKP
the loot master opens bidding on each drop and the highest bid wins. The guild settings choose open bids, where
everyone sees each bid as it arrives, or closed bids, where only the winner and the price are shown. Bidding runs on
a timer, and every new bid puts the timer back to fifteen seconds so nobody can take an item in the last moment.
Loot council is not part of version one and will be built if guilds ask for it. A guild whose rule isn't among those can build its own from the steps the
built-in rules are made of, such as who rolls first, what counts against a player and whether points are spent.
The built-in rules are built first and the builder follows them.

During a raid the loot master runs a loot session from the Loot page. The session lists the boss's drops, and
announcing one puts a small roll popup on every GHOST user's screen with Main spec, Off spec and Pass, while
players without GHOST roll in chat as usual. Answers come back in the order the rule ranks them, and an "owned"
tag marks anyone who already received that item. The top answer has the Award button, and every other row has a
smaller one, so the loot master can skip a winner who already owns it or has left. Three other outcomes cover what
can't be handed over at once: Disenchant sends it to the night's chosen enchanter, Bank sends it to the guild bank,
and Hold keeps it in the loot master's bags with the game's two-hour trade window shown as a deadline. The popup's
timer pauses while a boss fight blocks addon messages. Members who were away get the awards the next time they
overlap with an officer or the bot, marked provisional until confirmed. The Run loot permission decides who may
open a session, and by default officers and team leaders have it.

Under soft reserve, the session's drop list tags each reserved item with its reserve count, and the open item
names its reservers above their rolls, so the loot master knows who may roll before announcing it.

The Officers page replaces what used to be a Recruitment page. It opens on a dashboard that gathers everything
waiting on officers into one view: trials due for review or declined, recommended recruits, absences to approve,
fill-in requests, bank requests to approve and approved ones not yet withdrawn, and changes waiting to reach
Discord. Each line carries its count and opens the tab or page where it is handled. While members' recommended
invites wait for an officer, the Officers tab in the page row and the Recommended tab on the Officers page both
glow gold until that officer opens the Recommended tab, as the owner decided on 2026-12-08. Opening it marks every
recommendation there as seen for the rest of the officer's session, and one made after that lights both tabs again.
The glow never goes dark while something waits; it breathes slowly between a soft and a bright glow, and a player who has turned animations off
sees the bright glow held still. Beside that list the dashboard
shows the latest membership changes and guild log lines, and a Discord sync section that lists every officer
with whether their companion is running, stopped or not set up, when it was last seen, and whether the bot is
connected. Under it, companion setup walks through six steps: download the companion from the Releases page of
GHOST's GitHub repo, run it, give it the bot's address, give it the key the bot hands out in the officers'
channel, let it find the WoW folder, and reload the game so the status turns green. The steps fold away once the
officer's own companion is running.

The next tab is the guild log, which joins every
team's audit log with guild-wide events such as promotions, loot rule changes, notes pushed to teams, bank
deposits and members joining, newest first. Officers filter it by team or by kind and can copy it out as text.
The page's other sections hold the membership record, trials, the recruitment message and the recruits members have
recommended. The six are tabs along the top of the page, like the tabs in the game's own frames, with a count on the ones that
have something waiting. Recommended shows each recommendation as a card with the character's full name in its
header, then labelled lines for level, spec and class, what they are interested in, their professions and who
recommended them, with Invite as trial and Decline at the bottom, the same actions as the Roster's section.

The membership record keeps every join, departure and removal the guild has had, newest first, and it keeps them
after the member and their profile are gone, so officers can see who was here before and why they left. Each line
gives the date, the character and class, whether they joined, left or were removed, and who did it: the officer
who invited a member, or the officer who removed one. A recommended recruit's join also names who recommended them
and who sent the invite. Officers filter the record by kind and search it by name, and a character no longer in
the guild is marked as gone. The addon learns of these changes from the game's own guild messages, which any copy
of GHOST that is online records and shares. A change made while nobody with GHOST was online still shows up,
because the addon compares the roster at the next login, but the record cannot say who made it.

A seventh tab, Looking for guild, lists players outside any guild who run GHOST and have listed themselves as
looking for one. A player with no guild finds a Profile in their settings with the same characters table guild
members have, where they mark their main, the roles they will play on each character and each one's main spec.
Under it they turn on Looking for guild and pick the nights they can raid, their raid hours in server time, the
pace they want, what interests them (raiding, PvP, crafting or a social guild) and a short note. Beside the form
the listing appears exactly as a recruiter will see it, and the no-guild Overview shows whether the player is
listed with a button to edit the listing.

Each listing reaches recruiters through an addon message on a hidden chat channel that every copy of GHOST joins,
so it only travels within one realm and faction, and it has to be checked in game that the Forever client allows
addon messages on a custom channel. A listing is off until the player turns it on, ends on its own when the player
joins a guild, and drops out of recruiters' lists when the player has not been seen for a week. On the Officers
page each listed player is a card with their main, roles, alts, raid nights and hours, interests, pace and note,
and a line showing which of the guild's own raid nights they can make. Players who fit a raid night come first.
An officer can whisper any of them and send a guild invite to one who is online. Applying to a guild from the
player's side is still left for later. The tabs are a shade lighter than the page behind them so they read as tabs.

The recruitment message lives on the Officers page beside the trial list. An officer can post the message to
Trade, Looking for group, General and any number of custom channels the guild uses, added or removed with plus
and minus buttons. Auto post repeats the message on a schedule the officer sets, from every 15 minutes to every
4 hours, and can skip raid nights or keep to them. The game only lets an addon post to a public channel from a
click or key press, so when a post is due GHOST puts up a small prompt that sends it with one click, and a key
binding does the same; the reference project solved it the same way. Nothing is ever posted with no input at all.

The welcome message is the guild's own text, written in the Recruitment tab, where `{name}` becomes the new member
and `{guild}` the guild. When GHOST sees a new member join, it offers to send it in guild chat or as a whisper,
which guild chat allows without the click rule but which still waits for the officer so nobody is greeted twice.

Each trial has a start date, a sponsor and a review date, and GHOST tells officers when the review is due. While
the trial runs it keeps count of the raid nights they filled in, how often they grouped with guildmates and how
active they were in guild chat, so the review rests on more than memory. No officer has to be online for the chat
count. Every member's GHOST counts the guild chat lines it sees from trials and passes those counts along as it syncs
with other members, so the counts wait among whoever is online and reach an officer the next time one logs in.

Each trial is a card in the Trials tab with those numbers, their sponsor and start date, and three actions.
Approve makes them a Raider (owner, 2026-12-08) and ends the tracker. Extend opens a popup to pick one week, two weeks or 30 days, shows
the new review date, and needs a reason before it saves; the extension and its reason stay on the card and go into
the guild log. Decline also needs a reason, and its popup offers to whisper that reason to the trial, ticked by
default. The declining officer is expected to tell the trial why, by that whisper or in person, so the trial has
the facts and can decide whether to stay in the guild. A declined trial's card says so, with the reason and who
declined, until the trial leaves, which removes the card, or an officer keeps them on as a Member, which ends it.

On the Crafting page a member searches for an item or a crafter and sees who in the guild can make it, online
members first, and clicking an online crafter opens a whisper to them. A row of buttons beside the search box,
one per profession plus All, narrows the list to one profession in a single click. The recipe table keeps fixed column widths, so
filtering never shifts its columns. Search boxes accept a shift-clicked item
link, as the game's own search boxes do. The list holds every recipe learned by every crafter who runs GHOST,
which each copy reports after its player opens the profession window, and it stays inside the guild. A crafter
without GHOST shares nothing, so the toolbar counts those crafters, with their names in its tooltip, and nobody
takes a short list for the whole guild. When a crafter leaves, their recipes leave the list with them.

Beside the recipes, a Craft requests column lets a member ask a guild crafter to make something. A Request button
on a recipe's row, or New request at the top of the column, opens the request form as a popup window over the
page, so backing out is one Cancel button, the cross in its title bar or the Escape key. The member
types the item's name or shift-clicks its link in the game, picks it from the guild's known recipes, and sees the
recipe's profession and who knows it before posting. The request also says who brings the materials, chosen
from Requester's Materials, Crafter's Materials and Materials Discussion Needed. The dropdown has no label and
starts on a greyed line reading "Materials Provided by...", and Post stays disabled until both an item and one of
the three are picked. The request can also carry a short note, such as a tip or how many. The form
closes from the cross in its header or its Cancel button, and nothing is posted.

A crafter who knows the recipe claims an open request, which tells the requester who has it, and can drop it
back to open. When the item has been handed over, the crafter marks it Crafted, and the requester confirms with
Received. Until the item is crafted, the requester can cancel the request, claimed or not, after a second click
to confirm, and the log names the crafter who had claimed it. Every step goes into the guild log. The column's
filter shows requests still moving, the player's own, the ones the player can craft right now, or completed ones.

Each request is its own small card, so one is never mistaken for the next. A header bar carries the request's
number, such as #104, and the item link; under it are labelled lines for its status, who asked and when, the
crafter (or how many members can craft it while it is open), the materials and the note, with the buttons that
apply at the bottom right.

Each confirmed craft earns the crafter a point. The column lists the top crafters, and a member's panel on the
Roster shows their count. Only the requester's Received counts, so a crafter cannot score their own work.
Requests belong to the member's profile. When a member leaves or is removed, the requests they made that are not
yet completed are cancelled, and any request they had claimed goes back to open. Completed requests stay on as the
crafter's credit even after the requester has gone, but a crafter who leaves takes their completed crafts and
their points with them.
Crafter points give no loot bonus unless the guild turns one on. They exist to track what each crafter does for
the guild, and a guild that uses DKP can choose to turn them into DKP. Better ways to reward crafters with the points
may come later.

The Bank page shows what the guild bank holds. The original game had no guild bank, and whether Forever turns one
on still needs checking, so GHOST supports two sources. When the game has a guild bank, whoever opens it with GHOST
installed shares its contents and its log. When it doesn't, the guild names a bank character, and that
character's bags, bank and gold are what the page shows, with deposits worked out by comparing one look with the
next.

When a player with GHOST opens the guild vault, GHOST shows its own Bank page in place of the game's vault window.
A Settings switch gives the game's window back for players who prefer it.

The page has two views. Contents lists the items with a Request button on each row, and beside it a Requests
column folds away like the other side columns. Any member who can see the Bank page can ask for one item or
several in a single request, with a count for each and a note on what it is for. Officers approve or decline a
request, though never their own. An approved request is then filled at the vault with Withdraw, which takes the
items out and links that withdrawal to the request, or with Link withdrawal, which ties a withdrawal the officer
already made to it. The requester can cancel while it is still waiting. Each request is a card like a craft
request, with its number, who asked, the items, the note, its status and who withdrew it.

The Log view is the bank's audit trail. Every deposit and withdrawal is listed, newest first, with the date, who
made it, the item or gold, how many, the bank tab and, for a withdrawal, the request it filled, or "Not linked"
when it filled none. Officers filter it to deposits or withdrawals and search it by item or name. Approvals,
declines and links also go into the guild log.

For general guild management, officers get notes on members, links between mains and alts, join dates, and a
list of members who have been inactive for a number of days they choose.

## Layers

Forever runs a zone on several copies, called layers, and guildmates on different layers cannot see each other.
The Layers page lists the online members in a column for each layer, with the zone each is in, and marks the
player's own. GHOST reads a layer from the zone part of a nearby creature's ID, which differs from layer to layer,
and every GHOST copy reports its own to the guild, so a member shows on the page once their GHOST has seen a
creature. Members without GHOST, or who haven't seen one yet, are listed apart.

Swap here, on another layer's column, asks a guildmate on that layer who hosts swaps to invite the player. GHOST
accepts the invite, waits for the game to move the player across, and leaves the group again, and the panel shows
each step as it happens. Hosting is a setting, on by default, with its own switches for accepting hosts' invites,
leaving the group afterwards and pausing in combat, and a host handles at most six swaps in ten minutes. A short
list keeps the latest swaps.

The owner uses LayerSwap, whose licence reserves all rights, so GHOST takes the idea from it only and none of its
code, and nothing in GHOST changes or works around what LayerSwap does. Reading layers from creature IDs, and
whether Forever limits how often a player can change layer, need checking in game.

## Games

The Games page holds small games for guildmates and their group to pass the time, and the first is deathroll. It
is open to players outside the guild as well, and works in a party or across a whole raid. `/dr` or `/deathroll`
opens a deathroll window of its own that stands over the game like the roll window, so a game carries on with
GHOST's main window closed; the same lobbies and games also fill the Games page.

The list of games down the left of the Games page starts folded into its thin strip, because deathroll is the only
game for now. Opening it shows the list, and it folds itself away again after 15 seconds since there is nothing
else in it yet; once more games arrive it will stay where the player leaves it, like every other folding column.

On the Games page the Lobbies and Leaderboard tabs sit in the page's top bar with no frame of their own. Below
them the page is a list on the left and, beside it, whatever the player last picked. Each lobby in the list is a
card of its own, so lobbies can be told apart at a glance: the card shows the lobby's number in large type, its
kind, its state, the host, the stake (the pot so far, the bet, or no gold for a no-risk game) and who is in it, with the state in its own
colour, a tag when the player is in it or watching it, and how many are watching. Each of those sits on its own
line so a card reads top to bottom: number, kind and state; host and stake; the players, trimmed to one line; then
the counts and the tag. A New lobby button heads the
list. Picking a card fills the rest of the page with that lobby, its terms on a line under its title, its seats
and controls and the current round on the left, and the rolls and the group's chat on the right. Picking New lobby
puts the form there instead. On the Leaderboard tab the ranking is the list, and the player picked on it fills the
rest of the page with their record, their open debts and their games.

The deathroll window is laid out in two columns under its two tabs, which sit centred at the top with no frame of
their own. On the Lobbies tab the left column holds the lobby list, the chosen lobby with its seats and controls,
the current round and the form for a new lobby, and the right column holds that game's rolls, newest first. Only
the list of rolls scrolls; everything else in the window is always in view. The Leaderboard tab follows the same
shape, with the player's record and open debts on the left and the top ten players on the right, sorted by games
won, gold won or net gold. The leaderboard's header gives the player's place, such as #6 of 10, and their own row is
lit, and a player outside the top ten has their own row added below it. Under both columns a Game history button
opens a drawer with the recorded games, newest first, two to a row. The drawer grows the window downward instead of
taking room from the leaderboard, only its list scrolls, and it stays shut until the player opens it, so the window
answers where a player stands first. Outside a guild the leaderboard and the drawer hold only the player's own
games, since that is all the history they keep. Dragging the grip in the bottom-right corner resizes the window, and the size is kept in the
player's settings until a double-click on the grip puts it back. The height set this way is a floor, so the window
still grows to fit a lobby with many seats instead of making the left column scroll.

A deathroll starts as a lobby. The host sets a bet in gold and a multiplier, which starts at 1000 and can be
changed, and their product is the opening roll, so a 5 gold bet opens at 1 to 5,000. Opening a lobby can announce
it in party or raid chat, whichever the group is, with the lobby's number. GHOST reads the group from the game when
the lobby opens, so the checkbox names the chat it will use. A guild member who is not in a group announces in guild
chat instead, and a player with neither a group nor a guild is not offered the announcement at all. Several lobbies can run at once, each
with its own number, host, bet and game, and the lobby list shows every one with how many have joined and whether
it is open, mid-round or done. Group members with GHOST join from their window, and members without it type
`!drjoin` and the lobby's number in group chat, or `!drjoin` alone for the newest open lobby, which the host's
GHOST reads. A player plays in one lobby at a time, and anyone can leave a lobby before its game starts.

Watching needs no button. A character is watching a lobby while their GHOST shows it, picked in the deathroll
window or on the Games page, and each copy of GHOST tells the group which lobby it shows whenever that changes or
the window closes. The lobby lists its watchers by character name under its seats, and its card in the list says
how many are watching. A character seated in a Deathpot counts as watching until they buy in, as the owner decided
on 2026-12-08, and becomes a player once their gold is in the pot. In a 1v1 Deathroll or a no-risk lobby the seated
players are the players from the start and never count as watchers.

The first player rolls from 1 to the opening number. Each next player rolls from 1 to the number the player before
them rolled, round the joined players in turn, and the player who rolls a 1 is out. With two players that ends
the game. With more, the round starts again from the opening number, and the player who rolled second in the last
round rolls first, so the lead moves round the table each time someone is knocked out; the last player left wins.
GHOST makes each roll with the game's own `/roll`, so everyone sees it in chat, and a player without GHOST rolls in
chat themselves while GHOST reads the result and checks it used the right range. The page shows the lobby, the
current roll with whose turn it is, the history of the game and the group chat.

A lobby is one of two kinds, chosen when it opens: a Deathpot, where everyone buys into a shared pot, or a 1v1
Deathroll, two players for a fixed bet. In a Deathpot the host sets the minimum buy-in, and every
player commits by trading that much gold to the host, and the game cannot start until everyone in the lobby has
bought in. Raising is only allowed before the start, and once the first roll is made the pots are fixed. Before
then any player can raise above the highest amount paid so far, either with the Raise
button or simply by trading the host more than the buy-in. A raise opens a further pot on top of the first, GHOST
announces the new side pot in group chat with what the others need to call, and each of the other players either
calls it, trading the difference to the host, or stays at what they paid.

A buy-in, call or raise counts only once the host's GHOST sees the trade of that gold complete. Until then the
player shows as trading, and nothing is added to a pot. The host can turn this trade check off when opening a pot
lobby, so players who are not near the host can still play. A player with GHOST then counts as in when they buy
in, and the host marks in a player without it. Each of those is announced as having no trade check, and when the
game starts GHOST posts a plain notice in group chat that the trade check is off and the buy-ins are not verified.

All the gold sits with the host whatever the pots. A pot holds what each player paid between its level and
the one below, so a 5 gold buy-in with one raise to 10 makes a main pot of 5 from everyone and a side pot of 5
from each player who reached 10.

When the game ends the players are placed by how long they lasted, the winner first and the first player out
last. Each pot goes to the highest-placed player who paid into it, so the winner takes every pot they reached,
and a pot they stayed out of goes to the next player down who called it. The result lists each pot with its
winner, the host marks each as paid once the trade goes through, and GHOST announces it. The next round of the
same lobby starts back at the buy-in.

Either kind can be opened as No-risk, which makes it a No-risk Pot or a No-risk 1v1. A no-risk lobby has no buy-in
and no payout, the host sets only the opening number, and GHOST records the winner and nothing else. A no-risk
game shows in the history but counts toward no player's record or place on the leaderboard, and a No-risk 1v1
still has only two seats and locks once both are taken.

A 1v1 Deathroll has two seats and a bet fixed when it opens. It locks itself once both seats are taken, and at the
end the loser trades the bet straight to the winner, with no gold held by the host.

Every trade of gold between the host and a player in a lobby is announced in group chat as it completes, in the
way loot addons such as Gargul announce traded items, so the whole group can see each buy-in, call, payout and
refund go through. The host's GHOST watches its own trade window to see them, and these announcements go out
whether or not the lobby itself was announced. The host's own stake is announced too, as a stake with no trade.

The host has to fund their own stake from their own gold, never from what the other players have traded in.
GHOST works out the host's own gold as everything the host carries less the gold other players have traded in to
the lobby, and announces in group chat whenever that falls short. It checks when the lobby opens, against the
minimum buy-in or the 1v1 bet, when the host buys in, calls or raises, and again when the host starts the game, in
case the host has spent gold since buying in. A stake the host cannot cover is not taken, and the game does not
start until it is covered, so the group knows before anyone rolls.

The host runs the lobby. Locking it stops new players joining, while anyone can still watch, and is announced in
chat. The host can remove a player at any point before the game is won, and GHOST announces that the host owes
the removed player their buy-in because the host removed them. That amount is listed as owed until the host marks
it returned, and it leaves the pots. Removing a player in the middle of a round stops the round, and the host can
start it again without that player. The host can also close the lobby,
either early or after the game, which announces that the game is over and the lobby closed. Closing early while
the host still holds other players' gold posts in guild chat how much each of them is owed, so the debt stays on
record after the group breaks up, and a host outside a guild posts it in group chat instead. The closed lobby
stays in the list showing the gold still owed until the host has traded every amount back, and GHOST announces
when the refunds are done.

A buy-in is committed for the whole game. A player who has bought in cannot leave the lobby, and the only way to
get the gold back is to win it. The host removing a player or closing the lobby early are the only times gold goes
back without a win, because those are the host's decisions and not the player's.

A host who cannot cover the minimum buy-in when opening a lobby can still open it. GHOST announces the shortfall,
and the lobby waits until the host has the gold.

### Deathroll history and leaderboard

Every finished game that a guild member played in goes into the guild's deathroll history, and the history syncs
to every member like the rest of the guild's data. An entry records when the game was played, its lobby number,
kind and host, who played, who won, and who won what from whom. Gold follows the pots, so each player who paid into
a pot lost that layer of their stake to whoever won the pot. A no-risk game records only its winner.

The history also tracks what is still owed. In a pot game with the trade check on, that is each payout the host
has yet to make. In a 1v1 it is the loser's bet. In a game played with the trade check off, each loser owes their
stake straight to the player who won it, and GHOST posts the list in group chat when the game ends. A debt closes
when GHOST sees the trade of that amount from the debtor to the player owed, and that is announced. The player
owed can also mark a debt paid themselves, for gold sent by mail.

A debt left open longer than the guild allows is overdue. Officers set that limit in the guild settings, at three
days, a week, two weeks or never, and it starts at a week. GHOST reminds both the debtor and the player owed of
each overdue debt in their own chat frame, at login and once a day after that, and marks the debt overdue with its
age wherever it is listed. The reminder goes only to those two players and is never posted in a shared channel.

The leaderboard lives on the Deathroll page itself, as a second tab beside the lobbies, and the deathroll window
has the same two tabs. It ranks every player in the history by net gold, gold won or games won, with each player's
wins and losses beside their name. Picking a player shows their games and their record of games, wins, losses,
gold won and lost, net gold and biggest single win, next to the debts still open, with the player's own debts
first. Every guild member can see everyone's record, and no player can hide theirs. Outside a guild the history holds only the player's own games
and stays on their machine.

## Discord

The bot posts one message per event in a channel the guild chooses. It has buttons for Going, Late and Absent, and one for
trials and members without a team to ask for a fill-in spot, and the bot edits that same message as answers change instead of posting again.
The post lists Going, Late and Absent, then Reserve, Bench and fill-in requests, so a member who lives in
Discord learns they are sitting before raid night rather than on it.

The bot and the addon count a night the same way. The headline is everyone going or late against the raid size,
"5 of 20", the Going heading counts only Going, and the role counts compare those going or late with the team's
targets, "tanks 1/2". The missing classes come from the team's approved list.

Reminders go out at times the guild sets, a day before and an hour before for example, and ping the team's role.
Each reminder lists who is late or known out, so the raid leader sees the gaps before the night.

Late and Absent answers, with their reasons, are posted to a channel only officers and team leaders can read.
Reasons never appear anywhere else in Discord. Late and Absent open a short Discord form for the arrival time or
the last night out, so in Discord as in the game an answer counts only once it is submitted.

When a raid ends the bot posts one summary with attendance, the bench and the loot handed out, built from what
GHOST already recorded. It waits until the leader confirms the night's attendance, and a later correction edits the
same post. Its loot lines use the in-game wording, such as "Sunmere · won with 94" and "Kaelis · disenchanted". The officers' channel gets the bot's own health notes: a companion that has been silent
for a day, and any conflict between two officers' edits, which both stay in the record until someone resolves it
in game.

`docs/mockups/discord.html` shows these posts as a clickable page.

To link a Discord name to their characters, a member runs `/link` in Discord, gets a short code and enters it in
the addon. The game vouches for which character sent the code, so the link can be trusted. Officers can also link
someone by hand from the Roster. Once linked, a member is tracked across all their characters.

Role syncing is optional and stays off until a guild turns it on. When it is on, guild rank sets a Discord role
and team membership sets a team role for reminder pings. The game is the source and the bot follows it.

## Sharing location

A player can share where they are with the guild, in Privacy or at first launch. Guildmates then see a dot in
that player's class colour on the world map and minimap, with the name on hover. It works with the game's own map
and with OpenMap, which the owner uses.

GHOST follows what the reference project learned. Positions go out over the guild addon channel only while some
guildmate has a map open and asks for them, so nothing is sent when nobody is looking. Nothing is sent from
inside an instance, during combat or in PvP, and a player who turns sharing off simply stops answering. OpenMap
already shares positions between its own users under its own message prefix, and GHOST reads those messages and
skips drawing a second dot for anyone OpenMap already shows. GHOST also sends its own positions in OpenMap's
format, under the same rules, so guildmates who run only OpenMap see GHOST users too; the owner decided this on
2026-12-08, and it goes further than the reference project, which only reads them.

## Warcraft Logs

The owner wants every raid night logged and the logs easy to find afterwards. Warcraft Logs works from the
combat log file the game writes while combat logging is on, which its own uploader program sends to the site, so
GHOST's part is making sure the log is on and pointing people at the result.

On a raid night, when a player in the raid enters a raid instance, the addon turns combat logging on and says so
in chat, and turns it off when they leave; the guild can switch this off in Settings, Guild. The bot asks the
Warcraft Logs API for the guild's reports and matches each one to the raid night it covers by date and zone, and
the past night's side panel then shows the report address in a box the player can copy from, because the game
cannot open web links. The bot also adds the link to that night's Discord post. A raid night with no report by
the next morning is flagged to the team leader.

Warcraft Logs accepts logs from WoW: Forever, which has its own section on the site and in Archon, its app, as
the owner confirmed on 2026-12-08. Other addons already turn combat logging on by themselves, so the owner expects
GHOST can too, and the build confirms it on Forever. The API needs a free client key, which belongs in the bot's settings file with its other
secrets.

## The look

GHOST should look like part of the game. Its window has the same metal frame, gold title, round portrait and red
buttons as the character sheet or the guild window, and its pages are tabs hanging below the frame, which is where
the game puts them on its own windows. Headings are gold and values are white. A member's name takes their class
colour and an item takes its quality colour, as they do everywhere else in the game.

The addon gets that look by building its window from the frame, button, tab and font templates the client already
ships, so GHOST carries no art or fonts of its own apart from its icon. The reference project uses the same
templates on Forever, which is good evidence they are there. The portrait in the corner shows the GHOST icon by
default. When the player's guild has an emblem set at a tabard vendor, the addon draws that emblem over the icon
instead, so a guild that has designed a tabard sees its own crest and a guild without one, or a player with no
guild, still sees something that belongs there. The title bar reads the guild's name followed by "Ghost Tools".

Hovering a row lights it blue the way the game's lists do, and a selected row or event gets a gold tint. The
header bars in the side panel fold their section away when clicked, with a small box showing a plus or minus the
way the game's own collapsible lists do. The small deathroll window is the exception: everything in it is always
needed, so its headers are plain titles that do not fold. When a section has more than fits, its header stays put
and only the content under it scrolls, as the rolls and the chat on the Games page do. Where a column stacks
several sections, as the officer dashboard does, each section scrolls on its own under its own header and the
sections share the column's height, a long section giving up room before a short one, while the column itself never
scrolls. A folded section shrinks to its header and hands its room to the others. On the officer dashboard the Waiting
section always shows every line, since it is the list officers act on, and Membership and Guild log give up the
room instead. The same holds on the Games page, where a live round never shrinks so the roll button stays in view
below a lobby with many seats, and a player's record on the leaderboard keeps its full height while the debts
scroll. Team loot history, a team's requests and audit log, and the craft and bank request drawers work the same
way. Grids of panels, as in Settings and the officer recruiting view, scroll as a whole page section instead,
because their panels are cards with their own titles rather than sections of a list. Nothing in the window carries a coloured stripe along one edge or a coloured glow around its frame.

The mockup in `docs/mockups/window.html` is a web page, so it can only come close. It draws the frame with plain
CSS and stands Bahnschrift in for the game's sans-serif font, with near matches for the others in the font list.

An earlier draft of the mockup followed EllesmereUI's flat dark style, and the owner chose the game's own look
over it as the default. On 2026-12-08 he asked for EllesmereUI as a style choice for players who run it, which the
Appearance section describes.

## Branding

Nothing about Hustlers is built in. The window takes its name from whichever guild the player is in, and its emblem
too when the guild has set one, so another guild sees its own without setting anything. The GM can pick a highlight colour in Settings, and that
choice reaches every member. The bot's name and avatar are whatever its host sets in Discord.

GHOST's own logo is a wordmark with GH in white and OST in black on a rounded box in the game's own gold, which
the owner chose over orange on 2026-12-08, and the icon shortens it
to a white G and a boxed H on a black rounded square. The icon marks GHOST in the game's addon list, on the minimap
button and on the button that opens GHOST from the guild window, and the wordmark and icon serve the CurseForge,
Wago and Wowhead pages. Both are drawn by `docs/brand/make_logo.py`, which writes PNG and SVG copies and a 64 pixel
TGA for the game, so every size comes from the same measurements. The origin note on the About page
names Hostiles and the Hustlers community as the addon's makers, and it is the only place either appears.

## How it is built

The addon is written in Lua for WoW: Forever only, and uses the standard community libraries for compressing and
sending addon messages.

The companion is written in Go so that it ships as one small Windows program with nothing else to install. It is
open source like the rest of GHOST, and each release is a download on the Releases page of the GitHub repo.
Setting it up takes two fields: the bot's address, and a key the bot hands out in Discord.

The bot is TypeScript with discord.js and stores everything in a single SQLite file. It ships as a Docker image
configured by one settings file. It needs a web address the officers' companions can reach, and the self-hosting
guide will cover doing that with a reverse proxy or a Cloudflare Tunnel.

The repo is public under the MIT licence, with `addon/`, `companion/`, `bot/` and `docs/` folders. The licence is
handled on GitHub alone, and the addon does not mention it in game. The owner kept MIT on 2026-12-08 because it
requires every copy of the code, or of a large part of it, to carry the copyright notice. That notice names
hustlersdev, the GHOST contributors and the repo's address, so any copy credits the team and points back to the
repo.

Addon logic is tested outside the game against a stand-in for the game's functions. Anything on screen is checked
in the real client by the owner. The game runs its own build of Lua 5.1, so the tests run under LuaJIT 2.1, the
one maintained runtime that speaks Lua 5.1, built from its current source rather than taken from an old packaged
build. Tests are written for busted, and luacheck holds the code to Lua 5.1 and the game's own globals.

Every change reaches `main` through a branch and a pull request, docs included, which the owner settled on
2026-12-08. A GitHub Actions check runs luacheck and the tests on each pull request, and it has to pass before the
pull request merges.

## Versions and releases

The owner chose semantic versioning on 2026-12-08. The first release is 1.0.0. After that, a release that only
fixes things raises the last number, as in 1.0.1, and one that adds features raises the middle number, as in 1.1.0.
The first number goes up only when a change breaks saved data or sync with older copies, as in 2.0.0. Before 1.0.0
the guild tests builds marked `-alpha.N` and then `-beta.N`, which CurseForge and Wago sort into their alpha and
beta channels.

The number lives in the TOC's `## Version:` line, and the About page and the window's footer read it from there.
Each release gets a Changelog entry that lists what it added, fixed and removed. Sync messages carry a protocol
number of their own, so when two copies can no longer understand each other, the older one shows "Update needed"
instead of quietly dropping what it cannot read.

## Not in version one

Version one leaves out a website, other WoW clients, alliances between guilds, mirroring into the game's own
calendar, sorting or moving bank items, seasonal events, loot council, and a way for a player outside the guild to apply to it
(players can list themselves as looking for a guild, but the guild makes the first move). If something isn't described above, it isn't in.

## Build order

1. The addon window and the Roster, syncing between members in game.
2. The Calendar with teams, raid nights, answers and absences, working in game only.
3. The bot and the companion, which bring linking, event posts, answers in both directions and reminders.
4. Attendance.
5. Loot history and the default loot rule, main spec over off spec with the +1 switch, then soft reserve and DKP,
   then the loot rule builder.
6. Crafting and the Bank.
7. The Scratchpad and pinned notes.
8. Recruitment, guild management, roles, branding and the self-hosting guide.

## Still to work out

The owner settled the first three open questions on 2026-12-05 and the rest of the first list on 2026-12-08, and
the answers are written into the sections above. On 2026-12-08 the owner also confirmed that Warcraft Logs and its
Archon app both have sections for WoW: Forever, and that addon messages on a custom channel work on Forever, as
GuildOS already sends them. Version numbering was settled on 2026-12-08 and is written up under "Versions and
releases". These remain:

1. How does loot council work? It is planned for after version one and will be listed as a planned feature on the
   addon's pages once they exist.
2. The checks in game that the sections above mention wait for the build, because they need a working addon:
   turning combat logging on automatically, addon messages during boss fights, Scratchpad drawing speed, clicks passing through a locked note, whether
   Forever has a guild bank, and reading layers.
