# Contributing to GHOST

Thanks for helping. Bug reports, ideas and pull requests are all welcome.

Back to the [README](../README.md).

## Reporting bugs and asking for features

Open a [GitHub issue](https://github.com/hustlersdev/ghost/issues) with:

- the GHOST version (`/ghost version`),
- what happened and what was expected,
- any Lua error text (BugSack makes copying it easy),
- for sync problems, the output of `/ghost status` from both players.

Security problems follow [SECURITY.md](SECURITY.md) instead, so the details stay private.

## Repository layout

| Folder | What is in it |
| --- | --- |
| `addon/GHOST/` | The addon itself. `Core.lua` loads first, `Sync/` carries messages, `Data/` holds the logic and the ledger, `UI/` builds the window. `GHOST.toc` lists the load order |
| `addon/GHOST/Libs/` | Bundled third-party libraries, kept as their authors ship them |
| `tests/` | Specs run with busted against a small stand-in for the game's API. See [tests/README.md](../tests/README.md) |
| `tools/` | Guardrail checks, the release zip check and helper scripts |
| `companion/` | The Discord companion (in testing) |
| `docs/` | These docs and the brand art |

## Making a change

1. Fork the repository and branch from `main`.
2. Make the change, with specs for any logic it adds or fixes.
3. Run the checks below until they pass.
4. Open a pull request against `main`, saying what changed and why, and how it was tested in game if it touches
   the window or sync.

`main` is protected: every change goes through a pull request, and continuous integration must pass before it can
merge.

## Checks

Continuous integration runs these on every pull request, and they can be run locally from the repository root:

```
python3 tools/guardrails.py
python3 -m unittest discover -s tools -p "test_*.py"
luacheck .
busted --config-file=tests/.busted
```

LuaJIT 2.1 matches the game's Lua 5.1. The rock versions CI uses are listed in `.github/workflows/ci.yml`, and
[tests/README.md](../tests/README.md) explains how the specs simulate a realm with several clients.

## House rules

The guardrails enforce most of these, so a failing check usually names the rule.

- **No comments in code.** Explain the change in the commit message or the pull request. Only tool directives
  (luacheck, guardrails-allow, `go:` and `#!`) stay.
- **Lines of at most 120 characters.**
- **Player-facing text never says "you".** Write "Going to this raid", not "You are going".
- **No comma-separated lists of facts in the window.** Give each fact its own line or label.
- **Use GHOST's own UI helpers** for fonts, buttons, dropdowns, scroll bars and dialogs, so themes and fonts apply
  everywhere.
- **Every game function GHOST calls is listed** in the API list the guardrails check, so a missing function on a
  new client is caught early.
- **Security rules for anything that sends or receives a message, or adds a kind of ledger entry:**
  - trust the sender name the game attaches, never a name inside the payload, and check rights by the sender's
    current rank,
  - accept each message only on the channel it belongs on,
  - keep officer-only data off the guild channel,
  - require each affected player's own signature for anything that moves points, gold or debts,
  - add a spec for each protection.
  The guardrails flag new message types, new messages open to other guilds and new shared ledger kinds until they
  are reviewed.
- **Real commit identities.** Placeholder author names fail CI.
- **Only code and player-facing docs in the repository.** Design notes, plans and decision records stay out of it.
- **Pinned dependencies.** GitHub Actions are pinned to a commit, and the latest secure versions are used.

## Versions and releases

GHOST follows semantic versioning:

- **Patch** (`0.22.1`): fixes and polish only. No new kind of ledger entry and no change to what is shared, so mixed
  patch versions work together.
- **Minor** (`0.23.0`): new features, new kinds of ledger entry, or any change to the sync protocol.
- **Major** (`1.0.0`): the stable launch.

Releases are tagged on `main` with the bare version (no leading `v`), which must match `## Version` in `GHOST.toc`
and the newest entry of the in-game changelog in `UI/Settings.lua`. A tag builds the zip and uploads it to
CurseForge and GitHub Releases. Maintainers cut releases, so contributors don't need to bump versions.

## Licence

By contributing, you agree that your contribution is released under the project's [MIT Licence](../LICENSE).
