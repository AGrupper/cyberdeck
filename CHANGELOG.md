# Changelog

This file lists every notable change to cyberdeck.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Fixed

- claude.ai refused the plugin with "Zip must contain exactly one plugin.json. Found 2." The second was an eval fixture's. `scripts/paired.sh` now writes it into the copy the evals run on, and `check.sh validate` fails if the repo tracks more than one.

## [0.1.6] - 2026-12-02

### Added

- The plugin has an icon, `.claude-plugin/icon.png`, drawn by `scripts/make-icon.py`.

### Fixed

- The install hook now runs in the worktrees `claude -w` makes, under `.claude/worktrees/`, as well as in cloud sessions. Before, such a worktree had no packages of its own, so its tests and typecheck borrowed the main checkout's packages through the parent folder, from a lockfile that could differ. With no packages in the parent, the Stop hook's typecheck failed. Every other local checkout still skips the hook, worktrees made by hand included.
- The "already installed" marker lives in the checkout's own git folder, so a worktree removed and made again at the same path installs again.
- A second session starting in a checkout while the first still installs leaves the install alone and says so, so two `npm ci` runs can't wipe each other.
- The hook keeps its name, `session-start-cloud.sh`, so repos with the parallel group from 0.1.4 or earlier pick up the fix with `kit.sh apply`.

## [0.1.5] - 2026-12-02 [YANKED]

Don't use 0.1.5. It renamed the install hook, which would strand repos on the old name, and its marker could skip a needed install. Use 0.1.6.

### Fixed

- A `claude -w` worktree got no dependencies of its own. It sits inside the main checkout, so its tests and typecheck borrowed the parent's packages through the parent folder, and those could differ from the branch's lockfile. With no packages in the parent, the Stop hook's typecheck failed. The parallel group's install hook now runs in linked git worktrees as well as cloud sessions. The main checkout of a local session still skips it.

### Changed

- The hook is renamed from `session-start-cloud.sh` to `session-start-install.sh`, since it no longer runs only in the cloud.

## [0.1.4] - 2026-12-02

### Fixed

- 0.1.3 broke `@claude` on private repos. The action fetches the PR branch before it sets up its own token, so with no saved credentials it failed with `fatal: could not read Username for 'https://github.com'`. After installing, `claude.yml` now puts the job's token in the remote URL. The action replaces that URL with the Claude app's token before anything is pushed, and the push no longer comes from `github-actions[bot]`.

## [0.1.3] - 2026-12-02

### Fixed

- A commit that `@claude` pushed got its CI held for approval. `actions/checkout@v7` keeps the job's `GITHUB_TOKEN` in a credentials file that the action's own git setup doesn't remove. So git pushed as `github-actions[bot]`, and GitHub holds workflows from that token. The checkout in `claude.yml` now sets `persist-credentials: false`, and `check.sh kit` fails on a writing job whose checkout keeps its credentials. No eval case loads the workflows, so 0.1.2's release run stands for this release.

## [0.1.2] - 2026-12-01

### Fixed

- `protect-paths.sh` 0.1.1 still let three spellings through, all found by `/code-review` on the first repo that adopted it. A line break in the path ended its split early, so `x<newline>/../.github/workflows/ci.yml` was checked as `x`. A symlinked folder before a `..`, such as `h/../settings.json` with `h` linked to `.claude/hooks`, reaches `.claude/settings.json` on disk but collapsed to `settings.json` as text. A chain of more than 8 symlinks went unchecked past the eighth. A relative path was read from the project root, not the session's folder, and a leading `~` was never expanded. The hook now refuses a path with a line break, reads `~` and relative paths as the file tools do, checks both the text-collapsed and the OS-resolved spelling, and refuses a chain it can't follow to the end. `check.sh hooks` tests all five.
- The `@claude` workflow ran on PRs from forks. Such a PR's own `.claude/` hooks would run with the job's secrets and write token once someone commented `@claude`. A first step now asks the API whether the PR comes from a fork, and the other steps are skipped when it does. On a PR it now checks out the PR's head before installing, since a comment event checks out the default branch, and a PR that adds a dependency would otherwise fail the Stop hook's check. A comment from anyone who isn't an owner, member or collaborator no longer starts a runner, so it can't spend Actions minutes before the action refuses it.

## [0.1.1] - 2026-12-01

### Fixed

- The `@claude` workflow had no install step. An `@claude` run that edits a file makes the Stop hook run the repo's fast check, which fails when the dependencies were never installed, so the run was blocked until Claude Code gave up. `claude.yml` now installs them first. It's a merge-mode file, and setup fills its `__INSTALL__`. `check.sh kit` fails on a placeholder in a copy-mode file, and `check.sh kit-update` checks that `kit.sh put` refuses the workflow until it's filled.
- `protect-paths.sh` let two spellings of a protected path through. A `..` after a folder that doesn't exist, such as `missing/../src/auth.ts`, was never collapsed. A project root spelled in another case counted as outside the project, because `pwd -P` keeps the case as typed. The hook now collapses `.` and `..` first, as the file tools do, and compares the root without case. It also follows a symlink in the last part of the path, so an edit through a link to a protected file is refused. `check.sh hooks` tests all three.

### Changed

- The review workflow runs once per PR, on `opened`, `ready_for_review` and `reopened`, and no longer on each push. The plugin skips a PR it has already commented on, so a run per push only spent Actions minutes. Its timeout is 15 minutes, down from 20.
- The kit's sandbox `denyWrite` list includes `.claude/settings.local.json`, and the setup skill adds every protected path to `denyWrite`. The hook only sees file tools, so Bash could still write a protected path.

## [0.1.0] - 2026-11-30

### Added

- The plugin manifest `.claude-plugin/plugin.json` and the marketplace `.claude-plugin/marketplace.json`, with the plugin at the repo root.
- Stub skills `brief`, `make-verify`, `learn`, and `setup`. PLAN.md §2 builds them.
- `scripts/check.sh`, which runs strict manifest validation, a privacy scan, a `core/` neutrality check, a skill name clash check, and a local install check.
- A CI workflow that runs `scripts/check.sh` on every pull request and on every push to `main`.
- The MIT license.
- `core/workflow.md`: the risk tiers, the brief, the 8-step loop, the quality ladder and the throughput rungs, cited to Anthropic's docs and posts.
- The `brief`, `make-verify` and `learn` skills, replacing their stubs.
- The `setup` skill and its kit in `harness/claude-code/skills/setup/kit/`. `scripts/kit.sh` installs and updates kit files, and keeps a file the repo edited until the owner confirms.
- The `parallel` and `github` kit groups.
- An eval fixture in `evals/fixtures/sample-app/`, with the faults it plants listed in `evals/fixtures/sample-app.planted.json`.
- `scripts/check.sh` checks for kit consistency, kit updates, the hook scripts, links to `core/workflow.md`, and out-of-scope commands.
- Eval cases for every PLAN.md §3 piece in `evals/<case>/`, sharing `evals/lib/scaffold.sh`. Cases that need `.claude/` writes, a local port or git run outside `claude plugin eval`'s sandbox.
- `scripts/paired.sh`, which runs each case with and without its piece and prints both scores, Δ and the cost per arm.
- `scripts/check.sh` checks `evals` (each case's files, graders and planted facts) and `blinding` (no telling names in what the agent sees).
- A with/without release run of every piece (PLAN.md §3). Each piece in this release kept its place. The `reviewer` and `log-reader` agents didn't, so the kit has no agents.
- The review rules run `/simplify` only on a diff over about 20 lines. `/code-review` still runs on every change that isn't trivial.
