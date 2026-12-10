# GHOST Companion

A small Windows program for one guild officer. It reads what GHOST saved when the game logged out or reloaded,
keeps the guild's Discord channel up to date through a webhook, and leaves GHOST an inbox for the next login.

- Nothing to host and nothing to pay for: it posts through a channel webhook.
- Asks for no game account, password or admin rights, opens no port, and talks only to `discord.com`.
- The webhook address is encrypted for the Windows user (DPAPI) and never written to a log.
- Each event is posted once and then edited in place as answers change; the two-week schedule is one message.
- When several officers run it, only the one chosen with **Publish from this PC** on GHOST's Officers page posts.

## Set up

The step-by-step guide for another guild's officer is [GUIDE.md](GUIDE.md). In short:

1. In Discord: channel settings, Integrations, Webhooks, New Webhook, Copy Webhook URL.
2. Run `ghost-companion.exe`. It looks for WoW: Forever where Battle.net installs it, on every drive. The first
   time, a small window shows the folder it found (or the ones it found) and asks for the webhook address. Press
   B there to pick any other install with Windows' folder picker, or paste a path; the World of Warcraft folder
   itself works too. The folder must hold `WTF` and `Interface\AddOns\GHOST`. After that it sits in the
   notification area; right-click the ghost for its status, Set up…, Open GHOST folder, Start with Windows and
   Quit.
3. In game, `/reload`, open the Officers page and press **Publish from this PC**.

`ghost-companion run` does the same work in a console window, `ghost-companion once` does one pass.

Its files live in `%LOCALAPPDATA%\GHOST`: settings, what it posted, every change it carried, and a log.

## Build and test

Go 1.27.5 or newer, no other modules.

```
go test ./...
go build -trimpath -ldflags "-s -w -H windowsgui" -o ghost-companion.exe ./cmd/ghost-companion
```

`go test` also loads the inbox it writes in LuaJIT when `luajit` or `lua` is on `PATH` (or named by `GHOST_LUA`).

Release builds come from the **Companion build** workflow (Actions, run by hand), which attaches a SHA-256
checksum and a build-provenance attestation: `gh attestation verify ghost-companion.exe --repo hustlersdev/ghost`.
