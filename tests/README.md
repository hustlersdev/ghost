# Tests

The addon's logic is tested outside the game with [busted](https://lunarmodules.github.io/busted/) and linted
with [luacheck](https://github.com/lunarmodules/luacheck), both running under LuaJIT 2.1 because the game's
Lua is 5.1. Continuous integration runs the same two steps on every pull request, using
`.github/workflows/ci.yml`.

## Running them

On Windows, `tests/run.ps1` runs luacheck and then busted from the repository's root. It expects LuaJIT,
LuaRocks and the rocks under `C:\Claude\tools`, and a different location can be given in the `GHOST_TOOLS`
environment variable. Anything after the script's name goes to busted, so `.\tests\run.ps1 --filter=Codec`
runs only the specs whose names mention Codec.

On Linux or macOS, install LuaJIT 2.1 and LuaRocks, then the rocks at the versions the workflow lists, and run
these two commands from the repository's root:

```
luacheck .
busted --config-file=tests/.busted
```

## How the specs see the game

The specs never touch a real client. `tests/wow/` is a small stand-in for the parts of the game's API that
GHOST uses, written so that a whole client can run inside one Lua state.

A `World` holds what every client on a realm shares: one clock, the guild rosters and the network that carries
addon messages. `world:NewClient{ name = "Ann", guild = "Test Guild" }` makes a client with its own global
table, and `client:Login()` loads `addon/GHOST` in the order `GHOST.toc` gives, calling each file with the
addon's name and a shared namespace the way the game does, then fires `ADDON_LOADED`, `PLAYER_LOGIN` and
`PLAYER_ENTERING_WORLD`. The UI files are skipped unless the client is made with `skipUI = false`, since the
logic specs draw nothing.

Time only moves when a spec calls `world:Advance(seconds)`. Timers, `OnUpdate` scripts and message deliveries
all run inside that call, in the order they were due, which keeps every run the same. Each client also has its
own seeded `math.random`, so the random delays in the sync land at the same moments each time.

Addon messages go through the real AceComm and ChatThrottleLib bundled with the addon. When one client sends on
`GUILD` or by whisper, the world delivers `CHAT_MSG_ADDON` to the clients that would receive it in game,
including the sender's own echo on the guild channel. Each client records what it sent in `client.sent`, and
`world.log` keeps every message with its size, which lets a spec follow a sync from start to finish.
`helpers.world({ throttle = { burst = 10, rate = 1 } })` adds the game's per-prefix addon message limit: each
client may send `burst` messages at once and earns back `rate` a second, and a send over the limit gets
`AddonMessageThrottle` so ChatThrottleLib holds it.

A boss fight is `client:StartEncounter()` and `client:EndEncounter()`, which also switch the chat lockdown
that `C_ChatInfo.InChatMessagingLockdown` reports. `client:Reload()` writes the saved variables, throws the
client's state away and loads it again from those saved variables, just like `/reload`.

Forever hides some values as secrets. `require("wow").Secret.new()` makes one that raises when it is indexed,
concatenated, compared with `<` or used in arithmetic, and `issecretvalue` recognises it. Plain Lua cannot raise
when a secret is compared with `==` against a value of another type, so the stub's `SendAddonMessage` checks
its arguments itself, as the game does.

Errors that the game would send to its error handler are collected in `client.errors` instead of stopping the
spec, so most specs end by checking that the list is empty.

## Writing a spec

Specs live in `tests/spec/` and end in `_spec.lua`. `tests/helpers.lua` makes a world and a logged-in client in
one line and can decode what a client sent, and the existing specs show the usual shapes: the pure functions
each module exposes with a leading underscore are called directly, and anything that depends on timing or on a
second player runs whole clients side by side.

When the addon starts using a game function the stub does not have yet, add it to `MakeEnv` in
`tests/wow/client.lua` and list it in `.luacheckrc`. To try the specs against another copy of the addon, set
`GHOST_ADDON_ROOT` to that copy's folder, ending in a slash.
