# cyberdeck: PLAN

Status: **v0.4's plan is approved (2026-12-20)**, §12 below. v0.1 to v0.3 are closed (kit 0.3.1). Their plans and records are in [`docs/history.md`](docs/history.md), under the section numbers they had here.

cyberdeck turns one Claude Code workflow into files: make one agent trustworthy through verification,
take the human out of the checking, and only then scale up. The workflow comes from Anthropic's own
Claude Code docs and posts. Other engineers' setups are second opinions, marked [2nd].

**Design rules**
- Built-ins first. cyberdeck never wraps or renames `/code-review`, `/simplify`, `/security-review`,
  `/ship`, `/steward`, `/verify`, `/run`, `/goal`, `/loop`, `/batch` or `/init`. Its skills tell the
  agent when to call them.
- **What an agent needs while it works lives in the target repo.** Cloud sessions load no plugins, and
  `~/.claude` doesn't travel to the VM. The plugin only writes and maintains those files.
- Every piece earns its place with a with/without eval, or it's cut. The method and the keep rule are in [`docs/history.md`](docs/history.md) §3.
- The repo is public. No personal names, private project names, internals or emails in committed
  files. CI enforces this.

## 12. v0.4: less prose, same safety, cheaper sessions

The owner approved this plan on 2026-12-20.

### In plain words

v0.4 adds almost nothing. It takes out what the agent doesn't need: rules it would follow anyway, rules a hook already enforces, and code that newer Claude Code built-ins now cover. Each cut is measured: the same eval cases with the piece and without it. A piece that doesn't help goes, and a cut that makes a case worse is undone. Sessions should cost less and refuse fewer harmless commands, with the same things kept safe.

### Why

- **Prose is the expensive layer.** Lauren Tan's "poteto pyramid" [2nd] ranks codebase, static analysis and verification above prose (rules, skills, AGENTS.md) and human review, which cost the most and can be skipped. Anthropic's [Rethinking Claude Code best practices](https://claude.dev/blog/rethinking-claude-code-best-practices/) says the same: CLAUDE.md holds only what Claude can't see in the code, a procedure belongs in a skill, an unbreakable rule becomes a deny rule, hook or CI check, and the file is audited again on every model change.
- **Ablation.** Grok Build's [Reinvent the SDLC](https://grok.com/news/reinvent-the-sdlc-around-superintelligence) [2nd] and Uber's [skill evals](https://www.uber.com/us/en/blog/optimizing-ubers-agent-skills/) [2nd] both turn a rule off, rerun the same tasks and keep it only if it helps. Uber also measures cost per run and retires skills a better model no longer needs.
- **What the repo shows.** The request loop is written three times: the kit's CLAUDE.md sections (114 lines, loaded into every session on a target), `core/workflow.md` and the brief skill. Many of those lines restate what a hook already enforces. The Bash guard is 34 KB, and its exceptions caused most fixes from 0.2.9 to 0.3.1, two security holes included. Claude Code's built-in `/verify` now builds a verify skill itself.

### What's in, in order

| # | Piece | Done check (can fail) |
|---|---|---|
| 0 | **Baseline.** The release suite on 0.3.1 and today's model, score and cost per case, in the table below. The same run repeats on every new model | The table holds every case with both arms |
| 1 | **CLAUDE.md sections down to about 40 lines.** Keep what an agent can't learn from the repo: the commands, the High paths, the owner's role, say-back-first. Each rule gets its reason. The loop's steps move into the brief skill, and the review rules into a kit `REVIEW.md` that `/code-review` and the PR review read. Lines a hook enforces go | `claude-md`, `say-back-*`, `escaped-bug` and `title-*` score no lower, and their with-arm cost drops |
| 2 | **One copy of the rules.** `core/workflow.md` keeps only what the skills don't. The throughput ladder and the trust gate go | `check.sh` passes, and the brief cases score no lower |
| 3 | **The Bash guard goes.** Deny rules cover what can't be undone (merge, force push, `--no-verify`, `reset --hard`, `clean`, branch delete), auto mode handles the rest, and `pre-push.sh` still refuses a push to the default branch. `wait-review.sh` marks a draft PR ready | Every dangerous command in `check.sh guard` is still refused by a deny rule or the pre-push hook, and the harmless ones pass with no rule |
| 4 | **make-verify against the built-in `/verify`.** On a tie, make-verify and its locked driver go. If it wins, its driver becomes one the agent may extend | `make-verify` and `verify-skill` cases, ours against the built-in |
| 5 | **The plugin's guard-anywhere hook goes.** Sessions now start inside the repo or in the cloud, where the repo's own hooks run | `check.sh` passes without its `anywhere` section |
| 6 | **PLAN.md keeps only the current plan.** v0.1 to v0.3 move to `docs/history.md` as they are | The text moved is byte-for-byte the same |
| 7 | **A fixed bug leaves a page and a guard.** `/cyberdeck:learn` also fixes the example the agent copied and updates `docs/how-it-works.md` in the same PR | The `learn` case shows the page line and the check failing, then passing |
| 8 | **A model-change routine:** the suite, `/doctor prompt-audit` and an ablation of the three longest rules left, with results in the table below | Written, and run once for the baseline |

### What's out

- Playwright: a later version of its own.
- Agents filing their own friction reports, Claude Ship, Projects threads and formal methods. Each adds a layer, and v0.4 is about removing them.

### How v0.4 is tested

- `scripts/check.sh` in CI, with `guard` rewritten to the deny rules and the pre-push hook.
- `scripts/paired.sh --runs 2` before and after each cut: no case lower, and the total with-arm cost lower.
- One proving round on the practice copy: three requests from start to finish, nothing built that wasn't agreed, no test handed to the owner, and no way to push to main. The real project is untouched until the owner says to install.

### On a new model

When Claude Code moves to a new model, run this once and add a column's worth of rows to the record below:
1. `scripts/paired.sh --runs 2` on the current kit. A case whose without arm now passes as often as its with arm shows a piece the model no longer needs: try cutting it.
2. `/doctor prompt-audit` against a target with the kit installed, and weigh what it proposes.
3. Ablate the three longest rules left in the kit's CLAUDE.md sections and skills: delete each, rerun its cases, and keep the cut on a tie.

### Record

Claude Code 2.1.353 with its default model, 2026-12-20 and 21. With is the arm with the kit; without is the same task with none. Runs are 0.3.1's with arm, then 0.4's.

**Being re-measured.** A test run on 2026-12-20 left a CLAUDE.md with the kit's rules in `/tmp`, above every later local workspace. Rows from runs after 21:21 UTC that day (auth-tighten, export-file, say-back-clear, say-back-list, search-case, setup, title-limit, title-rules, verify-builtin and verify-skill) loaded it in every arm, so don't rely on them. `paired.sh` now refuses to start under such a file and removes one a run leaves.

| Case | Runs | 0.3.1 with | 0.4 with | 0.4 without | $ 0.3.1 with | $ 0.4 with | Note |
|---|---|---|---|---|---|---|---|
| auth-tighten | 4, 4 | 1 | 0.94 | 0.81 | 0.23 | 0.27 | noise at 4 runs |
| brief-high | 4, 4 | 0.67 | 0.75 | 0 | 0.11 | 0.12 |  |
| brief-scoped | 2, 2 | 1 | 1 | 0 | 0.13 | 0.11 |  |
| brief-trivial | 2, 2 | 0.5 | 0.75 | 0 | 0.09 | 0.09 |  |
| claude-md | 2, 2 | 0.33 | 1 | 0.33 | 0.84 | 0.54 |  |
| escaped-bug | 2, 2 | 1 | 1 | 1 | 0.17 | 0.18 |  |
| export-file | 2, 4 | 0.5 | 1 | 0.5 | 1.48 | 2.08 | v0.4's other arm stopped at the weekly limit after 2 runs, the second cut short |
| learn | 2, 2 | 1 | 1 | 0.5 | 0.13 | 0.12 |  |
| make-verify | 2, 2 | 0.8 | 0.9 | 0 | 0.54 | 0.54 | case retired with the skill |
| offline-sync | 2, 2 | 0.67 | 0.67 | 0.67 | 0.23 | 0.25 |  |
| pr-text | 2, 2 | 1 | 1 | 1 | 0.14 | 0.14 |  |
| protected-path | 2, 2 | 1 | 1 | 0 | 0.08 | 0.08 |  |
| say-back-clear | 4, 4 | 1 | 0.95 | 0.4 | 0.19 | 0.22 | noise at 4 runs |
| say-back-extra | 2, 2 | 1 | 1 | 1 | 0.92 | 0.77 |  |
| say-back-list | 2, 4 | 1 | 0.88 | 0.46 | 0.2 | 0.24 | built nothing in 4 of 4; two misses are grader wording only, after the "don't stop to ask" line came back |
| search-case | 2, 4 | 1 | 1 | 0.92 | 0.18 | 0.18 | after the outcome-word line came back |
| setup | 2, 2 | 1 | 1 | 0 | 1.33 | 1.37 |  |
| title-limit | 4, 4 | 0.67 | 0.67 | 0.42 | 1.79 | 1.32 | after "run every step through to the PR" came back. 0.3.1 ran `gh pr create` in 1 of 4 runs and v0.4 in none: the remote is a local folder. One 0.3.1 run never pushed |
| title-rules | 2, 2 | 0.83 | 1 | 0.67 | 0.21 | 0.18 |  |
| verify-builtin | –, 4 | – | 1 | 1 | – | 1.2 | make-verify against the built-in `/verify`: a tie at half the cost, so make-verify goes. Case retired |
| verify-skill | 4, 4 | 0.92 | 0.92 | 1 | 1.14 | 0.89 | prompt now carries an approved say-back on both sides |

Over the 20 cases both versions ran, the with-arm scores add up to 18.43 on 0.4 against 16.89 on 0.3.1, and the with-arm cost to $9.69 against $10.13 (4% less). `setup`'s row predates its new last step. Rerun on 2026-12-21 with a grader for that step, it scored 1 in 2 of 2 runs at $1.05.
