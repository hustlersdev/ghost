# GHOST Companion

A small Windows program for one guild officer. It reads what GHOST saved when the game logged out or reloaded,
keeps the guild's Discord channel up to date through a webhook, and leaves GHOST an inbox for the next login.

- Nothing to host and nothing to pay for: it posts through a channel webhook.
- Asks for no game account, password or admin rights, opens no port, and talks only to `discord.com`.
- The webhook address is encrypted for the Windows user (DPAPI) and never written to a log.
- Each event is posted once and then edited in place as answers change; the two-week schedule is one message.
- When several officers run it, only the one chosen with **Publish from this PC** on GHOST's Officers page posts.

## Set up

1. In Discord: channel settings, Integrations, Webhooks, New Webhook, Copy Webhook URL.
2. Run `ghost-companion setup` and give it the game folder (the one holding `WTF` and `Interface`) and the
   webhook address.
3. Run `ghost-companion`, then `/reload` in game and press **Publish from this PC** on the Officers page.

## Build and test

Go 1.27.5 or newer, no other modules.

```
go test ./...
go build -trimpath -ldflags "-s -w" -o ghost-companion.exe ./cmd/ghost-companion
```

`go test` also loads the inbox it writes in LuaJIT when `luajit` or `lua` is on `PATH` (or named by `GHOST_LUA`).
