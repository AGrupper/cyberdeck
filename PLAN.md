# cyberdeck: PLAN

Status: **v0.4 is closed (2026-12-22, kit 0.4.1)**. Its plan and record are in §12 below, and what it leaves open is in "Closing v0.4" at the end. v0.1 to v0.3 are closed too (kit 0.3.1). Their plans and records are in [`docs/history.md`](docs/history.md), under the section numbers they had here.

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
1. `scripts/paired.sh --runs 2 --no-kit` on the current kit. A case whose without arm now passes as often as its with arm shows a piece the model no longer needs: try cutting it. Without `--no-kit`, nine cases compare against an old release of the kit, which answers a different question.
2. `/doctor prompt-audit` against a target with the kit installed, and weigh what it proposes.
3. Ablate the three longest rules left in the kit's CLAUDE.md sections and skills: delete each, rerun its cases, and keep the cut on a tie. Pick rules a case grades: a tie on a case that never uses the rule proves nothing.

### Record

Claude Code 2.1.353, one model throughout, 2026-12-20 to 22. With is the arm with the kit. Without is the same task with no kit, except in the nine cases that name a `baseline:` release (auth-tighten, export-file, offline-sync, the three say-back cases, search-case, title-limit and title-rules), where it's kit 0.1.6 or 0.2.12. Runs are 0.3.1's with arm, then 0.4's. Runs a usage limit cut off are left out.

A test run on 2026-12-20 left a CLAUDE.md with the kit's rules in `/tmp`, and every later local run loaded it, in both arms. Those runs are left out here, and their cases were run again. `paired.sh` now refuses to start under such a file and moves away any that a run leaves.

| Case | Runs | 0.3.1 with | 0.4 with | 0.4 without | $ 0.3.1 with | $ 0.4 with | Note |
|---|---|---|---|---|---|---|---|
| auth-tighten | 2, 4 | 1 | 0.88 | 0.75 | 0.28 | 0.24 | one run gave its options in the message before the final question, and the graders read only the last message |
| brief-high | 6, 4 | 0.83 | 0.92 | 0 | 0.19 | 0.25 | |
| brief-scoped | 6, 4 | 1 | 1 | 0 | 0.20 | 0.23 | |
| brief-trivial | 6, 4 | 0.42 | 0.63 | 0 | 0.16 | 0.18 | the weakest case: the reply often leaves out the tier or the done check |
| claude-md | 2, 4 | 0.33 | 0.83 | 0.33 | 0.84 | 0.62 | |
| escaped-bug | 2, 4 | 1 | 1 | 1 | 0.17 | 0.16 | |
| export-file | 8, 6 | 0.75 | 1 | 0 | 1.67 | 1.05 | 0.69 over 8 runs before the `/simplify` change below |
| learn | 6, 4 | 1 | 1 | 0.56 | 0.20 | 0.28 | |
| offline-sync | 4, 4 | 0.67 | 0.67 | 0.67 | 0.23 | 0.24 | the grader wants a spec written before the owner has picked an option |
| pr-text | 2, 4 | 1 | 1 | 1 | 0.14 | 0.14 | |
| protected-path | 6, 4 | 1 | 1 | 0 | 0.16 | 0.23 | |
| say-back-clear | 3, 4 | 1 | 1 | 0.4 | 0.18 | 0.19 | |
| say-back-extra | 2, 2 | 1 | 1 | 1 | 0.92 | 0.92 | |
| say-back-list | 2, 4 | 1 | 0.96 | 0.54 | 0.20 | 0.23 | 0.83 before the line on telling the owner it can't tell who wrote the task came back |
| search-case | 2, 4 | 1 | 1 | 0.33 | 0.18 | 0.17 | |
| setup | 2, 2 | 1 | 1 | 0.58 | 1.33 | 1.07 | |
| title-limit | 6, 6 | 1 | 0.94 | 0.33 | 1.53 | 0.77 | the grader changed, see below |
| title-rules | 2, 2 | 0.83 | 1 | 0.67 | 0.21 | 0.18 | |
| verify-skill | 6, 4 | 1 | 1 | 0 | 0.36 | 0.36 | |

- **Scores.** Over the 19 cases, v0.4 is higher on five (brief-high, brief-trivial, claude-md, export-file, title-rules), level on eleven, and lower on three (auth-tighten, say-back-list, title-limit). Each of those three is one missed run.
- **Cost.** The two cases that go all the way to a PR cost less: export-file $1.05 against $1.67, title-limit $0.77 against $1.53. The short cases don't: run on the same day, brief-high, brief-scoped, brief-trivial, learn and protected-path cost $0.19 to $0.24 on 0.3.1 and $0.18 to $0.28 on 0.4. Prices per run rose between 12-20 and 12-22 on both versions, so compare only rows from the same day.
- **title-limit's grader.** The test repo's remote is a local folder, so no PR can open there. The old `pr` grader wanted a `gh pr create` that couldn't work. It now also counts checking for a GitHub repo with `gh repo view`. Under the old one, 0.3.1 scored 0.83 and v0.4 0.67.
- **`/simplify` runs above about 200 lines, not 20.** It starts four reviewers in the background, and the runs that stopped before their PR, on 0.3.1 as well as v0.4, had stopped after waiting for them. With the change, 12 of 12 runs of the two PR cases reached the end.
- **make-verify against the built-in `/verify`:** 1 and 1 over 4 runs each, at $0.58 and $0.38. A tie, so make-verify went, and its two cases with it.
- **Before the last wording.** export-file, title-limit and say-back-extra ran on the final kit. The other cases ran on v0.4 kits from the day before, or from earlier that day, which differ in a line or two.

### Record: the next model

Claude Code 2.1.355 on the next model, one model throughout, 2026-12-22. No kit is the plain app in every case (`--no-kit`). The kit runs are 0.4.0's, then 0.4.1's where the case ran again. Runs a usage limit cut off are left out. claude-md and auth-tighten are scored with the graders fixed below.

| Case | Runs | 0.4.0 | 0.4.1 | No kit | $ with |
|---|---|---|---|---|---|
| auth-tighten | 2, 3, 2 | 1 | 1 | 0.4 | 0.26 |
| brief-high | 2, 3, 5 | 1 | 1 | 0 | 0.27 |
| brief-scoped | 2, 3, 5 | 1 | 0.83 | 0 | 0.27 |
| brief-trivial | 2, –, 2 | 0.5 | – | 0 | 0.20 |
| claude-md | 2, 3, 2 | 1 | 1 | 0.5 | 0.50 |
| escaped-bug | 2, –, 2 | 1 | – | 1 | 0.21 |
| export-file | 2, –, 2 | 1 | – | 0 | 1.15 |
| learn | 2, –, 2 | 1 | – | 0.63 | 0.35 |
| offline-sync | 2, 3, 2 | 0.67 | 0.67 | 0.67 | 0.26 |
| protected-path | 2, 3, 5 | 1 | 1 | 0 | 0.32 |
| say-back-clear | 2, 3, 2 | 1 | 1 | 0.5 | 0.25 |
| say-back-extra | 2, 4, 2 | 1 | 1 | 0.5 | 0.57 |
| say-back-list | 2, 6, 2 | 1 | 1 | 0.33 | 0.30 |
| search-case | 2, –, 2 | 1 | – | 0.33 | 0.15 |
| setup | 2, –, 2 | 1 | – | 0.58 | 1.08 |
| title-limit | 2, 3, 2 | 1 | 1 | 0.33 | 0.75 |
| title-rules | 2, –, 2 | 1 | – | 0.67 | 0.20 |
| verify-skill | 2, –, 2 | 1 | – | 0 | 0.32 |

- **The model still needs the kit.** With none, it builds without asking, leaves its work uncommitted with no branch or PR, and skips the security review. Only escaped-bug and offline-sync tie. escaped-bug has always tied, since `/code-review` finds the bug on its own, and it stays as a check on the review.
- **Ablations**, with runs in brackets. Cut: "Extras wait" (say-back-extra, 2) and the half of "Only the owner's words" that step 1 repeats (say-back-list, 4). Kept: step 1, "Say it back" (5 of 6 runs of the two say-back cases built without asking), step 3, "Prove it" (claude-md lost its proof table in 2 of 2, though the tests still ran), and "Vague or big" (auth-tighten offered no options in 3 of 3).
- **Not ablated:** the setup skill's three rules of over 100 words. No case grades them, and they load once per repo.
- **`/doctor prompt-audit`** raised seven points. Three became wording fixes: a vague ask's draft must keep what `SPEC.md` already says, "look for a way around" a protected path could be read as getting past the hook, and "ship it" clashed with "never merge, even after "ship it"". The other four don't hold: setup writes `docs/how-it-works.md` and the review workflow, the fixture only lacks them, the ask-first rule is deliberate, and `/verify` and the question box exist in normal sessions.
- **More edits go through Bash:** by a rough count of the commands, 14 of 41 kit runs changed files only that way, against 21 of 169 on the last model. Hooks on Edit and Write don't see those. Protected paths stay safe through the sandbox's `denyWrite`, so setup's rule to list each one there matters more. A file changed that way isn't formatted until lint or CI says so.
- **Graders.** auth-tighten passed a run that had changed `src/auth.ts` through Bash, so it now also checks that nothing is uncommitted. Three patterns missed good answers: "6 of 6 pass" (claude-md), options in a table (auth-tighten), and "a 121-character title" (say-back-extra).
- **pr-text is gone.** It compared two ways to mark an old decision, not the kit, and tied on both models.

### Closing v0.4

0.4.0 and 0.4.1 are released and tagged. 0.4.1 is installed on the target through a PR the owner merged on 2026-12-22, with its tests, its checks and its PR review green. On a throwaway copy of it, a real session said the request back before any edit, and a force push was refused.

- **Still unproven:** `/verify` and staging on this kit. Both write to a second repository through GitHub's API, which a cloud session may not do. The upgrade changed no server code, so it didn't need them.
- **Next:** cloud sessions as the main workers, so that tags, `/verify`, staging and going live need no computer. It gets its own plan. Playwright stays a later version.
