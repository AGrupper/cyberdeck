# Claude Code adapter

This folder holds everything that only Claude Code reads.
That covers skills that write Claude Code files, and the per-repo kit: `settings.json`, hooks, agents, and `CLAUDE.md` sections.

`core/` stays plain markdown in the open `SKILL.md` format, so another harness can use it as is.
A second harness would get its own `harness/<name>/` folder.
`scripts/check.sh` fails if a Claude Code format shows up under `core/`.

## The kit

`skills/setup/kit/manifest.json` lists each kit file, where it goes in the target repo, and its mode:

- **copy** files are tracked by hash in the target's `.claude/cyberdeck.json`. `skills/setup/scripts/kit.sh` updates them when the kit changes, and keeps a file the repo edited until the owner confirms.
- **seed** files are written once, and from then on the repo owns them.
- **merge** files (`CLAUDE.md`, `.claude/settings.json`) are merged by the setup skill. It fills their `__PLACEHOLDERS__` with the repo's real commands and paths.

Hooks take their settings as arguments in `settings.json`, such as the check command or the protected paths, so the scripts are the same in every repo. `scripts/check.sh` tests them in `hooks`, and tests the manifest in `kit` and `kit-update`.
