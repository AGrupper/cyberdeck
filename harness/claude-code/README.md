# Claude Code adapter

This folder holds everything that only Claude Code reads.
That covers skills that write Claude Code files, and the per-repo kit: `settings.json`, hooks, agents, and `CLAUDE.md` sections.

`core/` stays plain markdown in the open `SKILL.md` format, so another harness can use it as is.
A second harness would get its own `harness/<name>/` folder.
`scripts/check.sh` fails if a Claude Code format shows up under `core/`.
