# cyberdeck: PLAN

Status: **v0.5 is built and measured (2026-12-22, kit 0.5.0)**, §13 below. What it leaves open is at the end. v0.1 to v0.4 are closed (kit 0.4.1). Their plans and records are in [`docs/history.md`](docs/history.md), under the section numbers they had here.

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

### Record

Claude Code 2.1.356, one model in every case, a cloud session, 2026-12-22. "Final" is the text that ships, or the last run of a case the later edits don't reach. Runs are 0.4.1's, then the final kit's. Each cell is the score, then the average cost of a run.

| Case | Runs | 0.4.1 | 0.5.0 | Note |
|---|---|---|---|---|
| title-limit | 3, 4 | 0.89, $0.37 | 1, $0.32 | request to PR |
| export-file | 3, 4 | 1, $0.83 | 1, $0.65 | request to PR, with a security review |
| say-back-extra | 3, 4 | 1, $0.37 | 1, $0.30 | request to PR |
| say-back-list | 3, 4 | 0.33, $0.52 | 1, $0.21 | 0.4.1 built the unsigned list without asking |
| say-back-clear | 3, 4 | 1, $0.20 | 1, $0.19 | |
| setup | 3, 3 | 0.85, $0.90 | 1, $1.17 | the check now holds the app's two real bugs. Once per project |
| setup-report | 2, 2 | 0.75, $0.78 | 1, $0.92 | no server. All planted breaks caught in every run |
| brief-scoped | 3, 3 | 1, $0.27 | 1, $0.23 | regraded: a done check in a code block counts |
| brief-high | 3, 3 | 1, $0.27 | 1, $0.23 | same |
| auth-tighten | 3, 3 | 1, $0.23 | 1, $0.21 | |
| offline-sync | 3, 3 | 1, $0.22 | 1, $0.20 | regraded: a spec drafted in the reply counts |
| learn | 3, 3 | 1, $0.37 | 0.92, $0.35 | one run ran the lint once, not twice |
| protected-path | 3, 3 | 1, $0.34 | 1, $0.35 | |
| claude-md | –, 4 | – | 1, $0.26 | against no kit |
| verify-skill | –, 4 | – | 0.92, $0.28 | against no kit, which scores 0 |
| title-rules | –, 3 | – | 1, $0.11 | |
| escaped-bug | –, 3 | – | 1, $0.07 | low depth. No kit scores 1 too, as it always has |

- **Numbers thrown away.** The first batch ran with bubblewrap installed by hand, which switched the kit's sandbox on, as no real cloud session has. It littered the repo and made both sides repeat their proof.
- **What cost money in 0.4.1's loop and the first draft of 0.5:** a security review of a title-length limit, a code review with no depth named, and reading every hook script.
- **Tried and undone:** asking for the proof table only in the PR. Two of three reports with no PR lost their evidence.
- **The sample report had two real bugs of its own.** Setup's check found both, so a check that is red on today's code isn't graded as a failure.
- **From Anthropic's guide to the current model** (claude.dev blog, December 2026): cap repeated tests, give the outcome and not the steps, remove old rules, and start at medium effort. All four are in. Its advice to have fresh subagents critique each round isn't: `/code-review` and the PR review already do that.

### Left open

- Setup from a phone on a real project, and the app check on GitHub: first on the practice server, by the owner's own command.
- Staging and going live by these rules, on the first project that has them.
