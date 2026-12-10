# Setting up GHOST Companion for a guild

For a guild master or officer who wants GHOST's raid events posted to the guild's Discord. About ten minutes.
One officer is enough; others can install it too as a spare (see "More than one officer").

## What it does, and what it does not

- Reads the file GHOST saves on logout or `/reload`, posts each event to one Discord channel, and edits that
  post as players sign up, answer late or drop. Reminders go out the day before and an hour before.
- Leaves GHOST a small inbox file, so the next login shows which events reached Discord.
- Needs no bot, no server and no payment. It talks only to `discord.com`, opens no port, needs no admin rights,
  and never asks for a game or Battle.net login.
- Never reads chat, bags or anything outside GHOST's own saved file.

## Before starting

- Windows 10 or 11, WoW: Forever with GHOST installed, and an officer rank in game.
- In Discord, the **Manage Webhooks** permission on the channel that should carry the posts.

## 1. Make the webhook

Discord: right-click the channel, **Edit Channel**, **Integrations**, **Webhooks**, **New Webhook**. Name it
"GHOST", then **Copy Webhook URL**. Treat that address like a password: anyone holding it can post in the
channel. If it ever leaks, delete the webhook in Discord and make a new one.

## 2. Get the program

Download `ghost-companion.exe` and `ghost-companion.exe.sha256` from the GHOST release page. To check the file
is the one the GHOST build made, in PowerShell:

```powershell
Get-FileHash .\ghost-companion.exe -Algorithm SHA256
```

The hash must match the `.sha256` file. With the GitHub CLI, `gh attestation verify ghost-companion.exe --repo
hustlersdev/ghost` proves it was built from the public source. Put the exe anywhere, for example
`Documents\GHOST`. It installs nothing.

Windows may show "Windows protected your PC" for a new program: **More info**, **Run anyway**.

## 3. First run

Double-click `ghost-companion.exe`. A setup window opens:

1. **WoW folder.** It finds Forever by itself on any drive. If it found the wrong one, or several, type the
   number of the right one, press **B** to pick a folder, or paste a path. The game folder (`_forever_`) or
   the World of Warcraft folder above it both work; the pick must hold `WTF` and `Interface\AddOns\GHOST`.
2. **Webhook.** Paste the address from step 1 and press Enter. It is stored encrypted for this Windows user.

The window closes and a ghost appears in the notification area by the clock (it may sit under the **^**
arrow). Right-click it for:

- **Set up…** to change the folder or the webhook.
- **Open GHOST folder** for its settings, its record of posts and a log.
- **Start with Windows** to run it at sign-in (off until ticked).
- **Quit**.

## 4. Turn it on in game

Log in, `/reload`, open GHOST's **Officers** page and press **Publish from this PC**. From the next logout or
`/reload` on, events appear in the channel.

## Pings

- **Team role.** On the **Teams** page, edit a team and paste a Discord role ID into **Discord role**.
  Reminders ping that role. (Discord: Settings, Advanced, Developer Mode on; then right-click the role in
  Server Settings, Roles, **Copy Role ID**.)
- **Players.** Each player can paste their own Discord user ID in GHOST's **Settings**, **Profile**, **Discord
  user id**. Reminders then ping the players who signed up, by name. Nobody else gets pinged; edits to a post
  never ping.

## More than one officer

Any officer may run the companion, but only the PC chosen with **Publish from this PC** posts. The others stand
by and keep GHOST's inbox current. To hand over, the new officer presses **Publish from this PC** and
`/reload`s; their companion picks up the existing posts and keeps editing them, with no duplicates.

## When something is off

- **Nothing in Discord.** Was there a logout or `/reload` since the change? Does the Officers page show this PC
  as the publisher? Is the ghost in the tray?
- **"Waiting for Discord" in game.** The inbox comes in on the next login or `/reload` after the companion ran.
- **A post was deleted by hand.** It is posted again on the next pass.
- **The log.** `%LOCALAPPDATA%\GHOST\companion.log` says what it did, and never contains the webhook.

## Removing it

Untick **Start with Windows**, **Quit**, then delete the exe and `%LOCALAPPDATA%\GHOST`. Delete the webhook in
Discord to stop any posting for good.
