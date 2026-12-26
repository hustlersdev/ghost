# Security policy

GHOST shares guild data between players through the game's addon messages, so a bug that lets someone read data
they shouldn't, impersonate another player, or move points, gold or debts without consent is taken seriously.

## Reporting a problem

Please don't post the details of a security problem in a public issue, a comment or in game chat.

Instead, open a [GitHub issue](https://github.com/hustlersdev/ghost/issues) titled "Security contact request"
with no details, and a maintainer will arrange a private way to share them. Include the details only once a
private channel is agreed.

A useful report says:

- the GHOST version (`/ghost version`) on each side,
- what someone could do, and who could do it (a guildmate, a raid member, anyone on the realm),
- the steps to reproduce it.

## What happens next

The fix is built with a test that proves it, and ships in the next release. Public changelogs and release notes say
what changed without explaining how the problem could be used.

## Supported versions

Only the latest release on CurseForge and GitHub gets security fixes. Older copies may stop syncing with newer ones
when a fix changes what is shared.
