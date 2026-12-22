# cyberdeck: PLAN

Status: **v0.5 is being built (2026-12-22)**, §13 below. v0.1 to v0.4 are closed (kit 0.4.1). Their plans and records are in [`docs/history.md`](docs/history.md), under the section numbers they had here.

cyberdeck turns one Claude Code workflow into files: make one agent trustworthy through verification,
take the human out of the checking, and only then scale up. The workflow comes from Anthropic's own
Claude Code docs and posts. Other engineers' setups are second opinions, marked [2nd].

**Design rules**
- Built-ins first. cyberdeck never wraps or renames `/code-review`, `/simplify`, `/security-review`,
  `/ship`, `/steward`, `/verify`, `/run`, `/goal`, `/loop`, `/batch` or `/init`. Its skills tell the
  agent when to call them.
- **What is true of one project lives in that project's repo:** its commands, checks, keys and hosting. cyberdeck holds
  only the steps and tools every project shares.
- **A cloud session with one repo is the normal case.** `~/.claude` doesn't travel to it, and a repo's own hooks and deny
  rules load there only when no second repo is attached.
- Every piece earns its place with a with/without eval, or it's cut. The method and the keep rule are in [`docs/history.md`](docs/history.md) §3.
- The repo is public. No personal names, private project names, internals or emails in committed
  files. CI enforces this.

## 13. v0.5: cloud first, and every project checkable

The owner's words, 2026-12-22: "I want the cloud agents to be my main workers", "this should just provide the general steps and tools globally for every project", "a clear process on how to make sure that in each project there is a clear way to verify and check the outputs of each session and pr", and "only add things that actually help and even remove some things that arent needed".

| # | Piece | Done check (can fail) |
|---|---|---|
| 1 | **Every project gets its own check.** Setup builds one command, `run.sh`, on made-up data with no key, breaks each row once to see it fail, and writes `docs/checking.md` for the owner. GitHub runs it again on every PR | `setup` and `setup-report`: three planted breaks each, all caught |
| 2 | **Cloud is the normal case.** The install hook is core, the loop uses commands that work there, and one repo per session | `scripts/check.sh`, and the suite runs in a cloud session |
| 3 | **Keys, staging and going live** are written per project, with rules any host can meet | setup's text, and the first real project |
| 4 | **A push that changes a protected file is refused,** however it was edited | `check.sh guard` |
| 5 | **Release tags** made by the merge of a new version | `check.sh workflows`, then the 0.5.0 merge |
| 6 | **Cuts:** `/simplify`, the test run before the first edit, and the second copy of the loop in the brief skill | No case lower than 0.4.1, for less money |
