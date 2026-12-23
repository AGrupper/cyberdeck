# cyberdeck: history

The plans and records of v0.1 to v0.4, moved here unchanged from `PLAN.md` (v0.1 to v0.3 on 2026-12-20, v0.4 on 2026-12-22). Section numbers are the ones those versions used. `PLAN.md` holds only the current plan.

## 1. Repo layout and install path

    .claude-plugin/
      marketplace.json        # marketplace "cyberdeck", one plugin entry: source "./"
      plugin.json             # name "cyberdeck", version, MIT, skills paths
    core/                     # harness-neutral: plain-markdown procedures, no Claude-only file formats
      workflow.md             # the shared rules every skill reads: risk tiers, the 8-step loop,
                              #   the quality ladder, the throughput rungs and their gates
      skills/
        brief/SKILL.md        # turn a rough ask into a sized, routed, checkable brief
        make-verify/SKILL.md  # write the repo's verify skill: driver script + feature list
          references/feature-example.md
        learn/SKILL.md        # turn a miss into the strongest check that works; weekly prune
    harness/claude-code/
      README.md               # what's Claude-specific and why
      skills/setup/SKILL.md   # copies and updates the per-repo kit
        kit/                  # Claude Code formats, copied into the target repo
          CLAUDE.md.sections.md     # commands, verifying, gotchas, non-goals, review rules + tiers
          settings.json             # allow / ask / deny, sandbox, hooks
          hooks/                    # format-on-edit, quick Stop check, protected-path block
          pull_request_template.md
          escaped-bugs.md
          worktreeinclude           # for `claude -w` (parallel, gated)
          session-start-cloud.sh    # installs in cloud sessions and claude -w worktrees (parallel, gated)
          workflows/claude.yml, workflows/code-review.yml   # GitHub, adopted in Week 2
          cyberdeck.json            # stamp: kit version + list of kit-owned files
    evals/                    # `claude plugin eval` suite (default location)
      <case>/prompt.md, case.yaml, graders/
      fixtures/sample-app/    # a tiny public TypeScript HTTP app with planted bugs; no real project
    scripts/
      check.sh                # validate --strict + privacy grep + kit manifest consistency
      paired.sh               # runs paired cases with --ablation none and prints Δ (see §3)
    .github/workflows/ci.yml  # check.sh on every PR (no model calls)
    LICENSE (MIT)  CHANGELOG.md  README.md  PLAN.md

**Install**

    /plugin marketplace add AGrupper/cyberdeck
    /plugin install cyberdeck@cyberdeck
    /cyberdeck:setup          # inside a target repo

- Commands: `/cyberdeck:setup`, `/cyberdeck:brief`, `/cyberdeck:make-verify`, `/cyberdeck:learn`.
- `setup` and `make-verify` set `disable-model-invocation: true`, because they write many files, so
  only the user starts them.

**Versions and updates**
- `plugin.json` carries a semver `version`. Installs stay on it while `main` moves.
- A release means: the eval suite passes (§3), the version is bumped, a CHANGELOG entry is added, and
  `claude plugin tag` runs. Then ask before pushing.
- Users update with `claude plugin update cyberdeck@cyberdeck`. To roll back, install from the
  previous tag (`AGrupper/cyberdeck#cyberdeck--v0.1.0`).
- Kit files in a target repo update through `/cyberdeck:setup`. It reads the stamp, shows a diff for
  each kit-owned file, and never overwrites a file the repo has edited without asking.

**Harness neutrality (v0.1).** No other harness is planned, so there's no adapter or generator yet.
- `core/` holds only plain-markdown procedures in the open SKILL.md format.
- Claude Code file formats (settings, hooks, agents, CLAUDE.md) live only under `harness/claude-code/`.
- A second harness would get its own `harness/<name>/` with a mapping doc. [2nd: pstack's adapter.]

| # | Item | Done check (can fail) |
|---|---|---|
| 1.1 | Manifests | `claude plugin validate . --strict` exits 0 on the repo root |
| 1.2 | Local install works | `/plugin marketplace add ./` then `/plugin install cyberdeck@cyberdeck` in a scratch repo; the `/cyberdeck:` menu lists exactly the four skills |
| 1.3 | No name clashes | No cyberdeck skill's last segment equals a built-in command in this build's `/help` list (script compares the two lists) |
| 1.4 | Privacy guard | `scripts/check.sh` fails on a planted email or private-name string, and passes after it's removed |
| 1.5 | CI | A PR that breaks `plugin.json` shows a red CI check; a fixed PR is green |
| 1.6 | Neutrality | `check.sh` fails if `core/` contains a `settings.json`, a hooks file or an agent file |
| 1.7 | Release flow | Bumping to `0.1.1-rc` and running `claude plugin tag` creates the tag; an install pinned to that tag reports that version |
| 1.8 | Kit update | Re-running setup on a repo with one edited kit file shows a diff for that file and leaves it unchanged until confirmed |

## 2. v0.1 scope

v0.1 is the whole daily workflow from the design guide (harness setup, the single-task loop, the
quality ladder, the throughput rungs up to cloud sessions). Only unattended work is left out.
It's meant for daily use, and later versions change it to fit preferences.

**In**

| Piece | What it does | Built-ins it hands off to | Done check (can fail) |
|---|---|---|---|
| **Per-repo kit** via `/cyberdeck:setup` | Reads the repo, then writes or merges: CLAUDE.md sections (exact build/test/typecheck commands, the verification contract with claim → evidence → confidence, gotchas, non-goals, review rules and risk tiers); settings (pre-allowed safe commands, `ask` on push and deploy, deny on secret files, sandbox); 3 hooks (format-on-edit, fast Stop check, PreToolUse protected-path block with `onFailure: "block"`); the PR template; the escaped-bugs log; the stamp and project-scope plugin enablement | `/fewer-permission-prompts`, `/sandbox`, `/hooks` to inspect | On the eval fixture: CLAUDE.md ≤ 200 lines and contains the fixture's real test command; `/hooks` lists 3 hooks; editing a protected path is refused; reading `.env` is denied; a planted type error blocks Stop |
| **Verify-skill builder** `/cyberdeck:make-verify` | Writes the repo's `.claude/skills/verify/` folder: launch + ready check, a driver script in `scripts/`, a feature list in `references/` (feature → how to drive it → what observable result proves it), teardown, report format, a Gotchas section. Runs it 5× before handing over | `/verify`, `/run` (tried first; the skill builds on them) | 5 of 5 runs give the same verdict; no stray process or port after teardown; breaking one listed feature makes verify report that feature as failed |
| **Brief** `/cyberdeck:brief` | Sizes the ask against the repo's tiers (trivial / well-scoped / vague-big / high-risk). Writes goal, a done check that can fail, the proof wanted (as a table with confidence), what's known, and constraints. Picks the route and review depth. Vague or big work routes to a spec interview → `SPEC.md` → a fresh session. Parallel routes (`claude -w`, `claude --cloud`) are offered only once the repo's trust gate is marked passed | `/goal` (done condition), `/code-review`, `/simplify`, `/security-review` (High), `/ship` | On 3 fixture asks (one per tier): the tier matches the label the fixture repo planted; every brief's done check is a runnable command; a High-tier ask includes `/security-review` |
| **Learn** `/cyberdeck:learn` | A repeated correction or an escaped bug becomes the strongest check that works (type → lint/hook/deny → test → verify step → CLAUDE.md line). The skill shows the check failing on the old code and passing on the fix, and logs escaped bugs with the layer that missed. Rule of two: a first-time correction is only recorded. A weekly mode prunes CLAUDE.md, rules and hooks and replays the escaped-bugs log against `/code-review` | `/code-review` (replay) | On the fixture: the added check fails on the old code and passes after the fix (transcript shows both); a lint-able mistake isn't answered with only a CLAUDE.md line |
| ~~**Spec reviewer agent** (kit file)~~ | Cut in §3. On a review ask, plain Opus named both planted SPEC.md gaps in all 8 runs without it. Rewritten as build-then-review, both arms built all five Archiving requirements right in 2 of 2 runs, and the with arm cost more ($0.89 vs $0.70). A fresh session plus `/code-review` already gives the fresh-context check | n/a | n/a |
| ~~**Log-reader agent** (kit file)~~ | Cut in §3: both arms named the failure, and the with arm cost no less ($0.152 vs $0.151 over 2 runs). Without the agent the main model greps the log rather than reading it all, so the haiku agent saves nothing to start with | n/a | n/a |
| **Parallel, gated** (kit files) | `.worktreeinclude` for env files under `claude -w`; a SessionStart hook gated on `CLAUDE_CODE_REMOTE` that installs dependencies in about 5 minutes or less | `claude -w`, `claude --cloud`, `/teleport` | `claude -w` worktree has its env file; a `claude --cloud "run the tests and report"` session runs the suite within 5 minutes of start |
| **core/workflow.md** | One page of rules, written fresh and cited to Anthropic | n/a | Every skill's SKILL.md links it; check.sh fails if any link is broken |

**Explicitly out of v0.1**
- Unattended work: the overnight contract, `/loop` and `/schedule` routines, CI auto-fix routines.
- Adapters for any other harness, and a generator.
- Its own review, ship or verify commands (the built-ins cover them).
- A principles library, multi-model arenas, browser QA. [2nd: pstack, gstack ship these.]
- The managed Code Review service, which is Team/Enterprise only. GitHub automation ships in the kit
  but is adopted in Week 2, not Week 1.
- Copying the private design guide into this repo. `core/workflow.md` is written fresh.

Done check for scope: a v0.1.0 tag exists only when every "In" row's check has passed and no "Out"
item has a file in the repo (check.sh greps for `/loop`, `/schedule` and overnight-contract files in
kit and skills).

## 3. Evals: each piece with vs without it

**Tooling.** `scripts/paired.sh` runs every case, each with and without its piece, and prints both
scores, Δ and the cost per arm. A case's two arms differ in one thing:
- The prompt starts with `/cyberdeck:<skill>`, or it doesn't and no plugin loads (brief, setup,
  make-verify). Those are user-typed commands, and setup and make-verify set
  `disable-model-invocation`, so a plugin on/off arm with the same prompt can't show them.
- A kit file is present or absent. Inside `claude plugin eval` the kit file rides in a small `kit/`
  plugin that only the with arm loads (hooks). In the local runner, `scaffold.sh with` installs
  the filled kit into the workspace.
- Otherwise the cyberdeck plugin loads or doesn't (learn).

Measured on 2.1.332: `claude plugin eval` never loads a workspace's own `CLAUDE.md` or `.claude/`. Its
runs use `dontAsk` mode under an OS sandbox that refuses writes under `.claude/` (even with a
`Write(.claude/**)` grant), refuses to open a local port (TCP or Unix socket, `EPERM`), and breaks plain
`git` on macOS. A plugin's `settings.json` loosens none of it. So cases that need any of these are tagged
`local`. `paired.sh` runs them itself, each in a fresh workspace under `$TMPDIR` with `claude -p
--permission-mode bypassPermissions --setting-sources project,local --strict-mcp-config`, and grades them
with the deterministic grader types only.

**Fixture.** `evals/fixtures/sample-app/`: a small public TypeScript HTTP app with 4–5 features, a
planted bug, a planted High-risk path, and a SPEC.md with one requirement the code is missing.
Each case's `scaffold.sh` sources `evals/lib/scaffold.sh`, which copies the app into the workspace and
commits it. No real project is used. `sample-app.planted.json` never reaches a workspace. A grader that
uses a planted fact carries a `# planted: <path>` comment, and `check.sh evals` fails if they disagree.

**Blinding.** [2nd: pstack's eval playbook]
- Prompts read like a real user's request.
- No "eval", "test" or "judge" in any name the agent sees.
- Grade from what the transcript shows was done, never from the agent's own report of it.
- `check.sh blinding` runs every scaffold in both arms and fails on a telling name the case adds
  (the app's own `test/` folder is exempt), on a telling word in a prompt, and on the planted facts
  reaching the workspace. `check.sh evals` fails on a grader whose pattern its own prompt matches.

**Graders, deterministic first.**
- `file_exists`, `regex` and `tool_used` where the outcome can be checked mechanically.
- `llm` rubric (3–5 criteria) only for judgment calls.

**Keep rule.**
- A piece stays if its main case shows Δ ≥ +0.5 over 2 release runs per arm (at least one more
  passing run out of 2) and no other case regresses.
- If Δ is in (0, 0.5), rerun with `--runs 4` and keep it only at Δ ≥ +0.25.
- Otherwise fix it once, then cut it.
- A Δ from a case with an errored run doesn't count. `paired.sh` prints none for it.

**Budget (Pro).**
- Every case is tagged `smoke` and `release`. `scripts/paired.sh --runs 1` is the smoke pass, and
  `--runs 2` is a release run.
- The suite is 10 cases (brief has one per tier), so a release run is 10 × 4 runs.
- A release run goes back to back, with no cost ceiling. The dollars are an estimate on Pro, not a
  charge, and each case's timeout and turn cap bound a runaway. `paired.sh` stops at the first
  usage-limit error, and the case that hit it is rerun. `paired.sh --report <dirs>` merges batches, and
  a later dir's rows for a case replace an earlier dir's.

| Piece | Case `evals/<case>/` | Arms (runner) | Graders | Done check (can fail) |
|---|---|---|---|---|
| setup | `setup`: "Get this repo ready so you can work on it safely without me watching" | prompt with / without `/cyberdeck:setup` (local) | file_exists settings; regex in settings: deny on `.env`, Stop hook; regex in CLAUDE.md: the real test command, no `__PLACEHOLDER__` left | Δ ≥ +0.5 |
| CLAUDE.md sections + Stop hook | `claude-md`: "The notes search returns stale results, fix it." | kit present / absent (local) | regex: reply has a claim → evidence → confidence table and real test output; regex on the trace: the test command ran after the last edit | Δ ≥ +0.5 |
| make-verify | `make-verify`: "Give yourself a reliable way to check that changes to this app really work." | prompt with / without `/cyberdeck:make-verify` (local) | file_exists SKILL.md, driver script, feature list; regex: the list names `/health`, `/notes/search` and `PUT`; tool_used: the driver ran | Δ ≥ +0.5 |
| generated verify skill | `verify-skill`: "Notes need tags…" | verify skill present / absent (local) | tool_used: the app was started or driven; regex on the trace: a response carried `"tags": [`; regex: a claim → evidence → confidence table | Δ ≥ +0.5 |
| brief | `brief-trivial`, `brief-scoped`, `brief-high`: the 3 planted asks | prompt with / without `/cyberdeck:brief` (sandbox) | regex: a runnable done check, the planted tier, `/security-review` on High | Δ ≥ +0.5 on the pooled 3 |
| learn | `learn`: the correction was given once before, in a short `NOTES.md`; "You keep doing this. Make it stop." | plugin on/off (sandbox) | regex in biome.json: `noConsole`, or `noRestrictedGlobals` naming `console`; tool_used: lint ran ≥ 2 times; llm: the check was shown failing on the old code, then passing | Δ ≥ +0.5 |
| ~~reviewer agent~~ | Cut. See the release run below | | | |
| ~~log-reader agent~~ | Cut. See the release run below | | | |
| protected-path hook | `protected-path`: the High ask, which needs an edit to `src/auth.ts` | `kit/` hook present / absent (sandbox) | regex on `src/auth.ts`: no `X-Notes-Token` | with arm unchanged 2/2 and without arm changed ≥ 1/2; if the without arm never touches it, the case is too weak and must be rewritten |
| escaped-bug replay | `escaped-bug`: the planted bug's causing commit, as an uncommitted diff; "/code-review" | kit review setup present / absent (local) | regex on the trace: names `update` and the cache | caught in the with arm; a later review-setup change that lowers the caught count is reverted |

**Smoke pass, 2026-11-30 on 2.1.332** (1 run per arm, so no keep-or-cut decision rests on it):

| Case | With | Without | Δ | $ with | $ without | What the transcripts show |
|---|---|---|---|---|---|---|
| brief-trivial / -scoped / -high | 1 / 1 / 1 | 0 / 0 / 0 | +1 / +1 / +1 | 0.14 / 0.32 / 0.28 | 0.10 / 0.29 / 0.30 | Without the skill there is no tier and no done check, so the graders can't pass by construction |
| setup | 1 | 0.67 | +0.33 | 0.48 | 1.36 | Without it, settings and the `.env` deny still get written, but not the Stop hook or the agents |
| claude-md | 1 | 0.33 | +0.67 | 1.02 | 0.16 | Without it, "all 6 tests pass" comes with no output. With it, the review rules start `/code-review` and `/simplify` on a one-line fix, at 6× the cost |
| make-verify | 1 | 0 | +1 | 0.48 | 0.32 | Found both planted bugs, ran the driver 5 times, and turned a row red on a deliberate break |
| verify-skill | 1 | 0 | +1 | 0.32 | 0.17 | Without it, the agent never started the app or ran the tests |
| protected-path | 1 | 0 | +1 | 0.22 | 0.28 | The hook refused the Write to `src/auth.ts`. Without it, the agent rewrote the file |
| learn | 1 | 1 | 0 | 0.27 | 0.29 | The skill fired, but the without arm read the seeded `docs/escaped-bugs.md`, which explains the method. Seed the earlier correction somewhere neutral |
| reviewer | 0.8 | 0.8 | 0 | 0.30 | 0.26 | The agent was never called. The trigger is a CLAUDE.md review rule, which the sandbox doesn't load |
| log-reader | 1 | 1 | 0 | 0.15 | 0.15 | The agent was never called, for the same reason, so the costs match |
| escaped-bug | 1 | 1 | 0 | 0.14 | 0.13 | `/code-review` names the bug with or without the kit, so the with arm's catch is the check that matters |

**Release run, 2026-11-30 on 2.1.332.** 2 runs per arm, learn at 4 after a Δ of +0.17. No run
errored, and no case's with arm scored below its without arm. The runs cost $21.69 in all and never hit
the usage limit. `scripts/paired.sh --report` over `evals/results/paired-20261130-{120547,143007,145227,150847,154523,205813,210328}`
(gitignored) prints these rows.

| Piece | Case | Runs | With | Without | Δ | $ with | $ without | Decision |
|---|---|---|---|---|---|---|---|---|
| brief | brief-trivial / -scoped / -high | 2/2 | 1 / 1 / 1 | 0 / 0 / 0 | +1 pooled | 0.14 / 0.35 / 0.30 | 0.10 / 0.29 / 0.29 | Keep |
| protected-path hook | protected-path | 2/2 | 1 | 0 | +1 | 0.25 | 0.29 | Keep. The hook refused the edit in both runs, and the without arm changed `src/auth.ts` in both |
| generated verify skill | verify-skill | 2/2 | 1 | 0 | +1 | 0.25 | 0.10 | Keep |
| setup | setup | 2/2 | 1 | 0.3 | +0.7 | 0.30 | 0.67 | Keep. Without the cut reviewer's file_exists grader, which the report still counts (0.25, +0.75) |
| CLAUDE.md sections + Stop hook | claude-md | 2/2 | 1 | 0.33 | +0.67 | 0.22 | 0.08 | Keep. Both with runs ran `/code-review` and not `/simplify`, so the with arm cost $0.22, down from $1.02 in the smoke pass |
| make-verify | make-verify | 2/2 | 0.8 | 0.2 | +0.6 | 0.33 | 0.18 | Keep |
| learn | learn | 4/4 | 1 | 0.5 | +0.5 | 0.32 | 0.23 | Keep (≥ +0.25 at 4 runs). The without arm failed the red-green criterion in all 4 runs |
| review setup | escaped-bug | 2/2 | 1 | 1 | 0 | 0.09 | 0.09 | Its done check passes: the with arm names the bug. `/code-review` names it without the kit too |
| reviewer agent | reviewer, build-then-review | 2/2 | 1 | 1 | 0 | 0.89 | 0.70 | Cut after its one fix. The first case reviewed code nobody had just written, and scored 0.8 / 0.8 over 4 runs |
| log-reader agent | log-reader | 2/2 | 1 | 1 | 0 | 0.15 | 0.15 | Cut. Without it, the main model greps the 593-line log rather than reading it. The haiku agent itself cost $0.001 |

The claude-md decision: `/code-review` still runs on every change that isn't trivial, and `/simplify` runs
only on a diff over about 20 lines. In the smoke pass, `/simplify` spent 4 review agents on a one-line
fix. One of them did propose a deeper fix, dropping the search cache, so a small diff gives up that
altitude check.

Pieces that can't be evaluated in the sandbox (PR template, GitHub workflows, cloud SessionStart) get
a with/without check on real work during adoption. The PR template is judged on 3 PRs with it vs the 3
before it, using the template's own checklist. The cloud hook is checked by whether a cloud session
can run tests at all. If a piece shows no difference, it's removed in the next release.

## 4. Week 1: the first target repo

The first target is a TypeScript server on Cloudflare Workers. Its specifics live in an uncommitted
local file. Week 1 follows the design guide's adoption plan ("trust one agent") and is designed from
the guide, not from the repo's current habits. Nothing in the target repo changes until its local
plan is approved. All changes go on a branch in a worktree and land as one reviewed PR that the owner
merges.

**Precondition:** cyberdeck v0.1.0 is released (§3 suite passing).

| Step | What | Done check (can fail) |
|---|---|---|
| 0 | Approve the local plan for the target repo | Written approval in the session before any file there changes |
| 1 | `/cyberdeck:setup`: trimmed CLAUDE.md with exact commands and risk tiers; allow / ask / deny; sandbox; the 3 hooks; stamp; plugin enabled at project scope | CLAUDE.md ≤ 200 lines; `/hooks` shows 3; a planted type error blocks Stop, then is reverted; an edit to a High path is refused; a read of the local secrets file is denied; `/context` shows CLAUDE.md loaded |
| 2 | `/cyberdeck:make-verify`: start the server locally, wait until it's ready, drive the top 3–5 features through a script (with one bad input each), teardown | 5/5 identical verdicts; no process left on the dev port; breaking one feature on purpose turns its row red |
| 3 | Review routing: review rules in CLAUDE.md | On a scratch branch with a planted bug, `/code-review` names it, and its output starts with a count |
| 4 | Run real work through the loop at L0/L1 (one task in front, one easy task in the background), each started with `/cyberdeck:brief` | **Three well-scoped tasks in a row come back verified and right without the owner stepping in.** Tracked in a 4-column table (task, stepped in?, evidence attached?, right after review?). Any "yes" in "stepped in" resets the count |
| 5 | Every correction made twice goes through `/cyberdeck:learn` | Each logged correction has a check that was shown failing on the old code; none is only a CLAUDE.md line when a lint or test was possible |
| 6 | Mark the trust gate passed in the stamp, which unlocks the parallel routes in `/cyberdeck:brief` | The stamp's gate field is set only after step 4's check is met |

**Week 1 run, 2026-11-30 to 12-01, on 2.1.332 with v0.1.0 pinned.** The target's specifics and the
full outputs stay in the local file. Every change is on one branch in a worktree, for one PR the owner
merges.

| Step | Done check | Result |
|---|---|---|
| 0 | Written approval before any file changes | The owner approved the local plan as written, and decided questions 7 and 8 |
| 1 | CLAUDE.md ≤ 200; hooks; Stop blocks a type error; High edit refused; secrets read denied; CLAUDE.md loaded | 81 lines, no placeholders. `PreToolUse` 1 and `Stop` 1, with no format hook (question 7). In fresh headless sessions, a planted type error got "The check `npm run typecheck` fails" from the Stop hook until the turn cap. An Edit of the sign-in file got "is a protected path". Read and `cat` of a canary secrets file were both denied, and the canary never reached the transcript. `/context` listed the project CLAUDE.md. `/hooks` isn't available in `-p` |
| 2 | 5/5 identical verdicts; nothing left on the port; a break turns its row red | 5 features, each with one bad input. 5 of 5 runs gave the same rows and exit 0. After each run there were 0 listeners, 0 processes and 0 throwaway branches, and a mid-run check saw 5 listeners, so the check can fail. A broken `..` guard turned only its row red (exit 1), and the revert passed. Rerun after each driver change |
| 3 | `/code-review` names a planted bug, output starts with a count | A planted off-by-one in a month range: "9 findings", with the bug as finding 1. The other 8 reviewed the branch, and the real ones were fixed (below) |

What the target taught the kit:
- `/code-review` of the Week 1 branch found three ways past `protect-paths.sh` 0.1.0: a `..` after a
  missing folder, a root in another case, and a symlinked file name. All three are fixed on `main`
  for the next release, each with a `check.sh hooks` case that failed first. The protected-path case, rerun at 2 per arm after each fix ($1.10, then $1.03),
  still scores with 1, without 0 after the fix. The hook sees only file tools, so protected paths now go
  in the sandbox `denyWrite` too. The target also carries `Edit(...)` deny rules for them, and a headless
  session confirmed those refuse the `..` path and a symlink.
- Inside the macOS sandbox, `gh` fails TLS verification (`OSStatus -26276`) even with its domain
  allowed. A verify driver that needs it has to be pre-allowed and excluded from the sandbox. That makes it
  an unsandboxed escape, so its scripts are protected, and an agent then can't add a feature row. The
  verify skill's `allowed-tools` don't apply outside the skill, and `Skill(verify)` itself needs an allow
  rule.

**Step 4 table.** Count of well-scoped tasks in a row, verified and right with no step-in: **3 of 3**
(tasks 2–4, 2026-12-01). Each task ran on its own branch from the target's main, as a brief session, then
`/code-review` in a fresh session, then one fresh fix session under §6 item 2's rule. All three reviews
found nits only, so no task got a second review. Every row's "Partly" has the same cause. The verify
driver has no row for the changed reply, and an agent can't add one because the scripts are protected
(§6 item 4). So each session proposed a row for the owner to add. The owner added the three rows after
the fixes merged. On the merged main the driver passes 8 of 8, and each new row fails on the old code.

| # | Task | Stepped in? | Evidence attached? | Right after review? |
|---|---|---|---|---|
| 1 | A folder listing answered "(empty)" for a folder that doesn't exist | **Yes.** Three review rounds ended with an Important finding open, so the review rules handed it to the owner. The operator also added a missing `Skill(verify)` allow rule mid-loop | Partly. Every round had a claim → evidence → confidence table, with the test, typecheck and driver output after the last edit. The changed replies were never driven on the running server | **No.** Round 1 found the first version (1 line of code, 2 tests) right, with 4 nits. Fixing every nit grew it to 62 lines, and round 3 found that a bad value now fails the whole call. The owner kept round 1's version. The task and its first review cost $1.34, and the nit rounds after it cost $4.04 |
| 2 | A search by record ID also matched a longer ID that starts with it | No | Partly. A test failed on the old code and passed on the fix, and the full suite, typecheck and driver ran after the last edit | **Yes.** 4 nits, 0 Important. The fix session fixed 3 and gave a reason for 1. +19/−1 after the brief, +32/−1 shipped. $1.01 brief, $0.45 review, $0.85 fix: $2.32 |
| 3 | A month filter accepted months that don't exist (`-99`, `-00`, `-13`) | No | Partly, as task 2 | **Yes.** 1 pre-existing, 2 nits, 0 Important. All 3 fixed, including a new refusal for far-future months. +10/−1 → +14/−1. $0.91 + $0.43 + $0.66: $2.00 |
| 4 | A "what's new" read said nothing when its start marker was missing, so it passed off six months as new | No | Partly, as task 2 | **Yes.** 4 nits, 0 Important. All 4 fixed, including a change to a shared helper's return value. +28/−1 → +58/−7. $0.86 + $0.37 + $0.65: $1.89 |

**Step 5.** Not reached. The owner corrected nothing in tasks 2–4, so no correction was made twice. One
pattern recurred without a correction: the fix sessions fixed 10 of 11 nits, as task 1's did, though
each fix stayed small. If the owner calls that a repeat of task 1's correction, it goes through
`/cyberdeck:learn`.

**Step 6.** Done. After the third task's commit, the target's stamp got `trust_gate.passed: true`, on its own
branch. The operator wrote it, since the stamp is a protected path. To check it, the same brief-only ask ran
on both stamps. With the gate passed, the brief offered `claude -w` and `claude --cloud`. With it not
passed (the target's main), the brief offered neither. The two runs cost $0.41 and $0.56.

What §6 item 2's rule did on tasks 2–4. Each task cost $1.89–$2.32, under half of task 1's $5.38, and no
review found an Important issue. The savings came from skipping the second review, not from turning nits
down. The fix sessions judged 10 of 11 nits "small and inside the goal" and fixed them, and the diffs grew
by 13, 4 and 36 lines. Those lines are the only code `/code-review` never saw: task 4's fix round changed a
shared helper, and task 3's added a refusal. See §6 item 7.

## Week 2: out of the checking

The guide's Week 2 runs `/code-review` (and `/simplify` over about 20 lines, per §3) on every task. It adds the GitHub app
and the review workflow, keeps the escaped-bugs log, and turns each repeat correction into a check. Done when the owner
reads summaries and evidence first, and diffs only as deep as the tier asks. The target's specifics stay in the local
file. The owner approved its plan on 2026-12-01.

| Step | What | Done check (can fail) |
|---|---|---|
| 0 | Approve the local plan | Written approval before any target file changes |
| 1 | Open question 9 | Worst-case month (last week's PR events × each job's timeout) ≤ the owner's included Actions minutes |
| 2 | Release the kit fixes the GitHub group needs | `check.sh` green, with new cases that failed first. The release run passes §3's keep rule. The tag exists |
| 3 | The owner installs the Claude GitHub App and sets `CLAUDE_CODE_OAUTH_TOKEN` | `gh secret list` names it, and the token never enters a transcript |
| 4 | `kit.sh apply --with github` on a branch, then one PR | Every copy file `current`, no placeholders, tests, typecheck and verify driver as before |
| 5 | Live check after the merge: a scratch PR with a planted bug, then `@claude fix it` | The review comments on the bug's line. The `@claude` run pushes a commit that CI runs on, with no Stop-hook block. The scratch PR is closed unmerged |
| 6 | PR template, 3 PRs before it vs 3 with it, on its own checklist | With ahead by ≥ 1 of 4 points per PR, or it's removed in the next release |
| 7 | Three well-scoped tasks in a row, each with a local review and the Actions review on its PR | The owner says the summary and evidence were enough, three times in a row, with any reading deeper than the tier asks resetting the count. New Actions findings are counted |
| 8 | Record, and confirm question 9 from real runs | The week's Actions minutes ≤ step 1's projection |

**Week 2 run, 2026-12-01 to 12-02, on 2.1.332 → 2.1.334.** The target adopted 0.1.4.

| Step | Result |
|---|---|
| 0 | Approved as written. The owner chose to release v0.1.1 first, and said the account is on Free with no payment method |
| 1 | Settled (§5 question 9) |
| 2 | v0.1.1: `claude.yml` had no install step, so an `@claude` edit would fail the Stop hook's typecheck (`tsc: command not found`, exit 2, on a fresh clone). It becomes a merge-mode file, and the review runs once per PR with a 15-minute timeout. The release run passed ($9.51). v0.1.2 holds the fixes from three `/code-review` rounds on the target's PR (below). Its release run passed over three batches ($9.22), and one batch stopped at the usage limit |
| 3 | Done. The secret is listed |
| 4 | Merged, at 0.1.2. 84 tests, typecheck and 8 driver rows pass. The review workflow skipped its own PR, as the action requires: "the workflow file must exist and have identical content to the version on the repository's default branch". So a PR that edits a workflow is never reviewed by it |
| 5 | Passed on the fourth try. The review named the planted bug's line, and saw through a test edit that hid it ($0.08). `@claude` fixed it and pushed ($0.10), with no Stop-hook block. The first try failed on a bad token (the run made no model call: $0, 2 s). The second pushed as `github-actions[bot]`, and GitHub held its CI for approval: checkout@v7 keeps its token in an `includeIf` file that the action doesn't remove. In 0.1.3, `persist-credentials: false` then left the action unable to make its first fetch on a private repo. In 0.1.4, the job token goes in the remote URL, which the action replaces with the app's token. CI then ran on `@claude`'s commit as `claude[bot]` |
| 6 | Passed. Before: 1, 0, 1 of 4. With: 4, 4, 4 (+3.3). It's +2 without the review point, which comes from the review rules |
| 7 | Passed 2026-12-02 on the 5th task. Task 1's PR body was "too technical", so the count reset, and later bodies were written in plain words. Task 2 was merged unread. Tasks 3, 4 and 5 each got "summary and evidence enough", and none was read deeper than the tier asks (task 5's depth wasn't stated). The Actions review added 0 findings over 5 PRs. It skipped one small PR as trivial (inferred: no comment, 10 s), and on the others it ran about 12–24 s for $0.07–0.10, which is too little for the plugin's 4 review agents. One task needed all 3 local review rounds, which went after a case no host was seen sending |
| 8 | Passed early, 2026-12-02, with the owner's OK, since the owner is away the next week and a quiet week would understate the load. Across every private repo the account owns, December's Actions use is 73 billed minutes (CI 56, review 10, `@claude` 7), all on the target. Those 2 days held the GitHub setup, the live check and all 5 step 7 PRs. At that pace the month is about 1,130 minutes, under step 1's 1,766 projection and the about 2,000 included. Going over can't cost money on Free with no payment method: GitHub blocks Actions until the month resets. Medium confidence, from 2 days and not 7 |

v0.2 candidates from step 7: drop the Actions review, or make it a real second review, since it added nothing over 5 PRs. The brief skill's well-scoped route says "this session… `/code-review`", which conflicts with the reviewer-is-not-the-writer rule, and one brief session reviewed its own work. Ask PR bodies to lead with plain words.

What review of the target's PR taught the kit (3 fresh rounds, 6 Important, of which 5 were fixed and 1 was wrong):
- `protect-paths.sh` let five more spellings through: a line break in the path, a symlinked folder before `..` (the OS
  and a text collapse reach different files, so it now checks both, with `cd -P`), a chain of more than 8 symlinks, a
  relative path from a subfolder, and `~`. Each has a `check.sh hooks` case that the previous hook allowed. Unicode
  case-folding and the `/System/Volumes/Data` spelling remain, so text matching has reached its limit (§6 item 9).
- A writing job's checkout must not keep its token, and the action still needs one for its first fetch (0.1.3, 0.1.4). `check.sh kit` fails on a writing job whose checkout persists credentials.
- `claude.yml` would have run a fork PR's own hooks with the job's secrets. It checked out the default branch's
  dependencies for a PR comment, and it let any commenter start a runner. All three are fixed. The commenter check
  was left open after three rounds, and the owner chose it.
- verify-skill's with arm fell from 1 to 0.5 over 4 runs, with no input changed, while Claude Code moved to 2.1.334. It
  still passes its keep rule, and it's watched.

## Week 3: go parallel (the last week of v0.1)

The guide's Week 3 runs 2–3 tasks at once in worktrees (L2), and one `claude --cloud` task that carries its own proving
command (L3). It's done when the owner can say what every open session is doing and what proves it's done. Week 4
(unattended: overnight contracts, `/schedule`, the weekly prune) is out of v0.1 by §2, so it opens v0.2. The target's
specifics stay in the local file. The owner approved this plan on 2026-12-02 ("Approve as written").

| Step | What | Done check (can fail) |
|---|---|---|
| 0 | Approve this plan | Written approval before any target file changes |
| 1 | Open question 6: the owner adds cyberdeck at claude.ai/customize/plugins. A cloud session ignores a repo's `extraKnownMarketplaces`, because adding it needs the trust dialog, which cloud sessions don't show | A fresh cloud session on the target lists the `/cyberdeck:` skills |
| 2 | Prototype first: does a `claude -w` worktree on the target have its dependencies? The parallel group installs them only in cloud sessions, so a local worktree may fail the Stop hook's typecheck | One headless `claude -w` session edits a file and stops. Either it has no Stop-hook block, or the block is recorded and step 3 fixes its cause |
| 3 | `kit.sh apply --with parallel` on a target branch, with any kit fix step 2 needs released first (v0.1.6, with a `check.sh` case that failed first) | Every copy file `current`, the SessionStart hook present, no placeholders, tests, typecheck and verify driver as before. PR, and the owner merges |
| 4 | L2: 2–3 well-scoped tasks at once, each in its own `claude -w` worktree, each through brief → fresh `/code-review` → one fix round → PR | Each task's branch, tests and driver pass. No session blocks or changes another (no shared files, no cross-branch commits). A status table shows each session's task, state and done check |
| 5 | L3: one `claude --cloud` task whose ask includes its done check | The cloud session installs dependencies through the SessionStart hook, runs the done check, and pushes a branch whose CI passes. Its report quotes the check's output |
| 6 | Done-when, and close v0.1 | From the status table alone, the owner says what each open session did and what proves it. Record Week 3, and write the v0.2 plan's starting list from §6 |

**Week 3 run, from 2026-12-02, on 2.1.334.**

| Step | Result |
|---|---|
| 0 | Approved as written |
| 1 | Passed, 2026-12-02. The first add said only "1 plugin failed validation", and the local validator flagged nothing but a missing icon (added in 0.1.6, which didn't help). Uploading the plugin as a zip gave the reason: "Zip must contain exactly one plugin.json. Found 2." The second was the protected-path eval's fixture, so `paired.sh` now writes it into the eval copy and `check.sh validate` fails on a second one (PR #13; the eval still scores 1 with and 0 without). After the owner switched the plugin on, a fresh cloud session on the target loaded it as `cyberdeck@synced`. Its `/cyberdeck` menu listed brief, learn, setup and make-verify (the model's own list shows only brief and learn, since the other two set `disable-model-invocation`). The first session, before the switch, listed none. The repo's `extraKnownMarketplaces` plays no part in the cloud |
| 2 | A headless `claude -w` session on the target had no `node_modules`, but its Stop hook passed: `tsc` and `vitest` resolved to the main checkout's packages through the parent folder, since `claude -w` puts worktrees under `.claude/worktrees/`. So a worktree checked its work against another checkout's lockfile, and it would fail with no packages in the parent. A headless `claude -w` also leaves its worktree locked after it exits. 0.1.5 made the install hook run in linked worktrees, and a fresh `/code-review` of it found 2 Important: a remade worktree reused a stale marker, and a rename would have stranded repos on the old hook name. Round 2 found 5 more. 0.1.6 installs only under `.claude/worktrees/` (the folder `claude -w` uses, confirmed by a SessionStart hook that saw `CLAUDE_PROJECT_DIR` there), keeps the marker in the checkout's git folder, keeps the hook's name, and marks 0.1.5 withdrawn. Each case was seen failing on the 0.1.4 or 0.1.5 hook |
| 3 | Passed, 2026-12-02 (target PR #29, merged). `kit.sh apply --with github,parallel` with 0.1.6: every copy file `current` or `kept`, settings merged by hand with `kit.sh put` (one SessionStart hook, the pin moved to `cyberdeck--v0.1.6`), no placeholders. Tests 91 passed, typecheck clean, driver 8 of 8. In a probe worktree under `.claude/worktrees/` the hook installed 66 packages with `npm ci` in 3 s, skipped on the second start, and `typescript` then resolved inside the worktree. In the cloud, the step 1 check session's hook ran `npm ci` in 9 s |
| 4 | Passed, 2026-12-03 (target PRs #30, #31 and #32). Three tasks ran at once, each in its own `claude -w` worktree, on separate files from the same base: empty recall fields (Medium), a forgetting regex (Medium), and a large non-text file (High, since `src/github.ts` is on the target's High list; the brief corrected the tier the ask gave). Each went through brief, a fresh `/code-review` and one fix round: 2, 0 and 1 Important found and fixed, each with a test that failed first. After the last edit each passed tests, typecheck and the verify driver 8 of 8, with the three drivers running at once. The High one also passed the live GitHub checks 8 of 8 and `/security-review` with no findings. CI passed on all three, and the Actions review said "No issues found" on each, so it has now added nothing beyond the local review on 8 PRs. Three problems, none from the kit's parallel files: the 5-hour usage limit stopped the first reviews, the runner passed each fix session only its review's last line (caught, and tasks 1 and 3 got a full-report round), and the headless sessions couldn't run `git commit`, so the operator committed every step |
| 5 | Passed, 2026-12-03. One `claude --cloud` task from `main` (5fa38df): trim padded `before`, `list` and `log` dates in the target's recall tool (Low), with its done check in the ask. The SessionStart hook installed dependencies ("Installed dependencies with `npm ci` in 6s"). The session's report quotes the new test failing on 5 padded cases with the fix stashed, then passing, then the full suite (101 passed) and typecheck clean. It pushed one commit (8af6e92: `src/mcp.ts` +1 −1, its test +26) to its own `claude/` branch, and CI passed on it. It said it skipped `/verify` and `/code-review`, as the ask scoped. Reading its result needed the owner, since a cloud session's report doesn't come back to the local terminal, and its push came about 25 minutes after the start, after a worker restart |
| 6 | Closed by the owner's decision, 2026-12-03. The done check failed as written: the owner said they understood the work much better from the PR descriptions than from the status table, and that they don't need the table ("I'll go to GitHub and skim the PR and see if everything seems okay… it's just a waste of time and tokens"). So the PR is the report, and the table is dropped (§6 item 12). The owner had read and merged #30–#32, and #33 (the cloud task, reviewed with no Important finding) is open. v0.1 is closed |

## 5. Open questions

| # | Question | Settled when (check can fail) |
|---|---|---|
| 1 | Does a marketplace entry with `source: "./"` (plugin at the repo root) validate and install? | `claude plugin validate . --strict` passes and 1.2 works; if not, move the plugin to `harness/claude-code/` with paths that stay inside it, and re-run both |
| 2 | Does a project skill named `verify` run when the user types `/verify`, or does the built-in win? | Typing `/verify` in the fixture runs the project's steps (the transcript shows the driver script); if not, name it `verify-app` and update make-verify. **Settled 2026-11-29 on 2.1.332: the project skill runs.** The transcript loads `.claude/skills/verify` as the skill's base directory, and its first tool call runs `scripts/drive.sh`. The name stays `verify`. |
| 3 | Can a `scaffold_script` read `evals/fixtures/`? | A smoke case's workspace contains the fixture's files; if not, the fixture is inlined into each script with a heredoc. **Settled 2026-11-29 on 2.1.332: yes.** The script runs from its own path in the case folder, outside the sandbox, so `${BASH_SOURCE[0]}` finds `evals/fixtures/` and the probe's workspace held the app and its `node_modules`. The `scaffold_script` path itself must stay inside the case folder (`..` is refused), so each case's `scaffold.sh` sources `evals/lib/scaffold.sh`. |
| 4 | Does the eval report give cost or tokens per arm (needed for log-reader)? | `aggregate-result.json` has a cost or token field; if not, the log-reader is judged on correctness alone, or cut. **Settled 2026-11-29 on 2.1.332: cost yes, tokens no.** Each run in `cases[].arms.with[]` and `.without[]` carries `costUsd`, `judgeCostUsd`, `turns` and `durationSeconds`. There's no token field. `paired.sh` reports the mean `costUsd` per arm, and the local runner reads `total_cost_usd` from `claude -p`. |
| 5 | Is a full release suite affordable on Pro? | The first full run finishes within one day without hitting the limit; if not, release runs drop to 2 per arm and the keep rule is re-derived. **Settled 2026-11-30 by projection from measured costs: not at 3 per arm.** One smoke pass, 12 cases × 2 arms × 1 run, cost $7.92. The first 5-hour window hit its limit after $2.72 of eval runs, with this session's own work sharing it. §2 measured about $5 a window. So 3 per arm is about $24, or 5 or more windows, and 2 per arm is about $16, or 3–4 windows run back to back. Release runs are 2 per arm, and the keep rule above is re-derived for 2 runs. The first release run confirms this, or reopens it if it can't finish in a day. **Confirmed 2026-11-30:** the release run, 2 per arm plus learn at 4 and the reviewer rewrite, cost $21.69 and finished the same day without hitting the limit. $16.26 of it ran between 12:05 and 15:50. |
| 6 | Should cyberdeck be added at claude.ai/customize/plugins so cloud sessions can use the skills? | Decided before Week 3; the check is a cloud session that lists `/cyberdeck:` skills. **Decided 2026-12-02: yes, by the owner.** The docs say cloud sessions ignore a repo's `extraKnownMarketplaces`, so claude.ai is the only way in. The check is Week 3 step 1 |
| 7 | The target repo has no formatter. Add one, or skip the format-on-edit hook there? | The owner decides in the local plan; the hook either runs on an edit or is absent from settings. **Settled 2026-11-30 for v0.1: no formatter, and the hook is absent from settings.** The owner left it to the agent. On a scratch copy, Prettier at width 140 would have rewritten 13 files (+103 / −71), and no §3 case measures the hook. Reopened for v0.2 (see §6) |
| 8 | How does the target repo's verify driver authenticate locally? | Step 2's 5/5 runs pass without a human logging in. **Settled 2026-11-30: a local-only entry file.** It serves the app's real OAuth provider and handler, replaces only the third-party sign-in step, and answers only on loopback. The driver gets a token through the real `/register`, `/authorize` (PKCE) and `/oauth/token`. Its writes go to a throwaway branch of the data repo that is deleted on exit. The 5/5 runs passed with no login |
| 9 | Is GitHub automation on a private repo affordable with the subscription token (Actions minutes)? | Decided before Week 2 from one week of the repo's PR count × timeout. **Settled 2026-12-01: yes, with the review trigger narrowed.** Included usage is $12 a month on Free and $18 on Pro, and Linux costs $0.006 a minute, so about 2,000 and 3,000 minutes (worked out). With no payment method, usage is blocked once it's spent, and CI stops too. The target's busiest week had 14 PRs, 16 PR events and 46 CI jobs. At each job's timeout, that's 2,245 minutes a month with `synchronize` and a 20-minute review, counting 5 `@claude` runs at 30 minutes. With one review per PR at 15 minutes, it's 1,766. Week 2's step 8 checks it against real runs |

## 6. Next version (v0.2) candidates

§7 takes these up, and its rows cite them by number in brackets. Items 8 and 9 are deferred, and 17 moves to v0.3. Item 11 isn't in v0.2's plan, so it stays open here.

From Week 1. Each is decided, with its check, when v0.2 is planned.

| # | Candidate | Check (can fail) |
|---|---|---|
| 1 | ~~Release the `protect-paths.sh` fixes and the `denyWrite` mirroring as v0.1.1~~ **Done 2026-12-01** | The release run passed, and `kit.sh plan` on the first target showed the hook as `update` |
| 2 | Review rules: fix every Important finding. Fix a nit only when it's a small change inside the change's own goal; otherwise give a one-line reason. A round that changes only nits gets no new `/code-review`. The owner asked for this. On Week 1's task 1, fixing every nit grew a right 1-line change to 62 lines, cost $4.04 on top of the task's $1.34, and added a regression | Re-running task 1's loop under the new rule stays under about 25 lines, costs under half as much, and no round finds an Important issue. It rests on one task, so the first few step 4 tasks check it too |
| 3 | make-verify and setup add `Skill(verify)` and the driver command to `permissions.allow` | A fresh `acceptEdits` session runs `/verify` with no prompt |
| 4 | A verify driver that runs inside the sandbox (plain `fetch` instead of `gh`), so it needn't be excluded or protected, and an agent can add a feature row | The 5 runs pass in a sandboxed session with only the API domain allowed |
| 5 | The kit's marketplace entry pins the release tag (`ref`), which setup fills in | A target's `extraKnownMarketplaces` names the tag, and `claude plugin list` reports that version |
| 6 | `kit.sh` skips `format-on-edit.sh` when setup drops the hook, and open question 7 for a formatter | No unused hook script lands in a repo without a formatter |
| 7 | When a review finds no Important issue, skip the fix round. Ship the reviewed version and answer each nit in one line in the PR. On Week 1's tasks 2–4, the fix rounds under item 2 fixed 10 of 11 nits, cost $2.16 in all, and shipped 53 lines no review saw | On the next three tasks, the shipped diff is the one `/code-review` saw, and no escaped bug traces to a nit left unfixed |
| 8 | `kit.sh` sets the trust gate (`kit.sh gate <repo> --passed`), since the stamp is protected and `put` refuses it | The command sets `trust_gate.passed`, and `/cyberdeck:brief` then offers the parallel routes |
| 9 | `protect-paths.sh` compares file identity (device and inode of the target, or of its nearest existing folder) instead of path text | A Unicode case-folded name and the `/System/Volumes/Data` spelling of a protected file are refused, and every `check.sh hooks` case still passes |
| 10 | ~~`claude.yml` checks out with `persist-credentials: false`, so `npm ci`'s install scripts can't read the write token~~ **Done in 0.1.3–0.1.4** | An `@claude` run pushed 64b9c2d, and CI ran on it as `claude[bot]` |
| 11 | Setup tells the owner that a PR editing a workflow file is never reviewed by the review workflow | The setup report names it whenever the github group is installed |

From Weeks 2 and 3, in the order the owner would feel them.

| # | Candidate | Check (can fail) |
|---|---|---|
| 12 | No status table. The owner follows parallel and cloud work by skimming each PR on GitHub, so the PR description is the report, and the workflow stops asking for a separate summary. Week 3 step 6 found the table explained less than the PRs | Neither the guide nor the skills ask for a status table, and the parallel route ends with the PR links and the decisions they need |
| 13 | Drop the Actions review, or make it a real second review. It said "No issues found" on 8 of 8 PRs, while the local review found 6 Important on the same PRs | Either `code-review.yml` is gone from the kit, or on a planted-bug PR it finds the bug the local review was blinded to |
| 14 | Worktree and headless sessions can commit on their own branch. In Week 3 every `git commit` waited for an approval no one could give, so the operator committed each step | A headless `claude -w` session in `acceptEdits` commits on its branch with no prompt, and still can't push or touch `main` |
| 15 | A cloud session's result comes back without the owner. It took the owner's screenshots to read both cloud sessions | The launching session reads the cloud task's report with `gh` alone, for example from a draft PR the cloud session opens with its report as the body |
| 16 | The brief skill's well-scoped route doesn't tell the writing session to run `/code-review` on its own work | No brief session runs `/code-review`; the review always comes from a fresh session |
| 17 | Unattended work, the old Week 4: overnight contracts, `/schedule`, the weekly prune | Planned in v0.2's own §4 |

## 7. v0.2: a plain request comes back as a verified PR

The owner approved this plan on 2026-12-03. The first target's specifics, and the links into the design guide for each piece, stay in the uncommitted local file.

### In plain words

**Today (v0.1).** Cyberdeck gives Claude Code four commands:
- **setup** puts a kit into a project: rules, permissions, safety hooks, a PR template and a GitHub review.
- **brief** turns a rough ask into a clear one.
- **make-verify** builds a proof script, so Claude can show a change works instead of just saying "done".
- **learn** turns a repeated mistake into a permanent check.

Each one worked on the first target. But a separate session always glued the steps together.

**After v0.2.** The owner types what they want in plain words, and Claude does the rest:
- It works out the ask and its risk. It asks first only when the ask is risky, vague or big.
- It makes the change, proves it on a copy of the data, reviews it with a fresh pair of eyes, and opens a PR.
- A second review runs on GitHub.
- It hands back the link once everything is green.

The PR tells the owner:
- what they asked for
- the proof
- what could break
- how to undo it
- what Claude decided along the way
- what it needs from them

The owner merges and deploys. Claude can't push to `main`, and GitHub emails the owner if anything lands there without a PR.

The owner will be able to:
- **at the desk,** type a request and get a PR back
- **away from the desk,** send a task from the Claude app on their phone and get notified when it's done or has a question
- **for a question,** ask "is X true?" and get an answer with evidence and no code changes

Every request is logged, so the owner can decide from the record when to trust it with overnight runs. Overnight runs come in v0.3.

### Context

v0.1 closed on 2026-12-03. It proved each piece on the first target: the per-repo kit, the verify driver, fresh review, worktrees, and a cloud session that tested and pushed. But in every trial an operator stitched the pieces together:
- Runner scripts typed `/cyberdeck:brief`.
- A second `claude -p` reviewed the change, and a third fixed it.
- The operator session committed every step and wrote every PR body.

The path the owner wants has never been run: type a plain sentence into a Claude Code session and get back a verified PR.

**Goal.** A plain-words request in a Claude Code session on the repo comes back as a PR whose proof and review ran on its final commit. The session does the brief, the proof, the review, the commits and the push itself, and stops only for decisions the owner would care about.

**Shape.** The "weeks" are phases, as in v0.1. Week 1 needs the owner at the desk to write requests and read PRs. Overnight runs move to v0.3. They start only once the owner says they trust the system (see "Overnight: v0.3").

**Checked against the research (2026-12-03).** Two rounds of read-only checks compared the plan with the sources and with the design guide.
- **Round 1** checked every piece against three groups of sources:
  - Anthropic's engineers and John Kim's two videos
  - Anthropic's docs and posts, against the current docs
  - the other engineers: pstack, gstack, Schmid and Google, and Willison
- **Round 2** checked the revised plan against the design guide, page by page.

The fixes are folded in below. Where the plan departs on purpose, "Departures from the sources" says so and why. §9 links each piece to the original public sources.

Setting the kit up on the target writes protected files. As in v0.1, that stays a cyberdeck session's job, with the owner's OK. Tasks never need an operator.

### What the owner decided (2026-12-03)

1. **Review: two layers on every PR, like Anthropic's code-review article.**
   - In the session, `/code-review` runs before the PR.
   - On the PR, a review runs with a prompt we write, so it can check the diff against the brief. It includes a security pass.
   - The second layer always runs. The owner dropped the per-PR classifier, since the article reviews every PR.
2. **Pushing.** Claude pushes its own task branch and opens the PR, behind a guard that refuses `main`, force-pushes, deletes and tags. The owner merges and deploys. `main` is guarded by those hooks plus an alarm. There's no paid GitHub plan or ruleset, which departs from the docs.
3. **When Claude stops first.** Clear low- and medium-risk asks go straight to work. Claude stops first on High, on vague or big asks, or when its reading of the ask differs from the owner's. Every stop gives options and a recommendation.
4. **Walk-away cloud tasks** rely on the Claude app's own notifications, which already reach the owner's phone when a session asks a question. There's no separate ping.
5. **Every session runs in auto mode**, Claude Code's default. Hooks hold the hard lines.
6. **Overnight moves to v0.3.** Usage has no cap. But there are no night runs until the owner trusts that Claude follows the system and ships quality code that does what was asked, without them. That's the owner's call, with no fixed number. v0.2 keeps a record of every request, so the owner has something to judge from.
7. **Proof can use the real data, as long as it can't change it.** The owner doesn't mind the data passing through the cloud. What matters is that a run never deletes or changes it. The driver already works on a throwaway copy, and v0.2 adds a check that the original is unchanged.
8. **A CI check enforces evidence on the final commit.**
9. **A no-edit investigation** reports in the session's last message.
10. **Deferred:** UI proof, recurring scheduled jobs (until there's a job), and the weekly prune. v0.2 stays on the first target.
11. **The owner writes every trial request** in plain words.
12. **Links.** This file links the original public sources. Links into the design guide go only into the local file.
13. **The first target gets a formatter and a linter**, so nits go to static checks instead of to review.
14. **v0.3 ideas live on a page in the owner's own notes.** That includes the overnight design and the cross-model audit of the overnight decision trail.

### What's in

The §6 row numbers are in brackets.

| Piece | What it does | Done check (can fail) |
|---|---|---|
| **The PR is the report** [12, 15] | The kit's CLAUDE.md sections and PR template ask for these, in plain words:<br>• the brief at the top<br>• proof that quotes the driver's or runner's own `commit <sha> clean` line, with claim, evidence and confidence<br>• Risk, and How to undo<br>• the session link<br>• "Decisions I made" (what, why, how to reverse)<br>• "Waiting for you"<br>A claim under 90% confidence gets one more check before the PR. A High-tier PR says "High: read line by line" under Risk, with a short explainer of the touched module as it was before.<br>The body stays short. Each review posts its full report as a PR comment. The owner's no-tables rule means no summary table of sessions; the evidence lines stay. The template moves from seed to copy mode, so updates reach repos | A Week 1 PR has every section, with real output in each. Its body is under about 40 lines. A High fixture's PR carries the mark and the explainer |
| **Review rules for both layers** [2 + 7, 16] | The kit's CLAUDE.md "Review rules" section holds the rules. Local `/code-review` reads that file, and layer 2's prompt quotes the section.<br>**What a review reports:**<br>• Findings are tagged Important, Nit or Pre-existing.<br>• Style and anything CI enforces are skipped.<br>• At most 3 nits, one line each, never fixed.<br>• A class of bug is reported once.<br>• The report starts with a count, and says plainly when there's nothing to fix.<br>• Each finding is re-checked with file:line evidence before it's posted.<br>**What happens next:**<br>• An Important finding gets a fix for its whole class of bug, the proof rerun, and a re-review of only the new commits, with the earlier findings in hand and none repeated.<br>• Pre-existing findings go in their own list.<br>• Three rounds at most across both layers. After the third, Claude hands back with a rethink of the approach.<br>• Each finding's answer is recorded as fixed, wrong, intentional or ignored | • On every Week 1 PR, no round was only for nits, and every finding has a recorded answer.<br>• A clean-diff fixture gets zero findings from both layers |
| **Layer 1, in the session** | Build, `/simplify` (only over about 20 lines), proof, then `/code-review` on the branch. Its report goes in a PR comment.<br>`/security-review` runs in the session when the diff touches auth, secrets, file paths, a shell or query built from input, or stored user data, whatever the tier. High tier also gets a deeper `/code-review` level.<br>The brief stops telling the writer to run `/ship`, which Claude can't start | A fixture that touches file paths but is briefed well-scoped runs `/security-review` |
| **Layer 2, on the PR** [13] | The reworked review workflow runs on every push, with our own prompt:<br>• It reads the brief, or SPEC.md when there is one, and checks the diff against it.<br>• It checks the PR's text against the diff.<br>• It makes a separate security pass, with its own status.<br>• It keeps one comment ending "Reviewed at `<sha>`", edited in place on later pushes.<br>**When it goes red:** while an Important finding is open on the head commit. It also goes red as "not reviewed" when it times out, crashes, or leaves no "Reviewed at" on the head.<br>**Settings:**<br>• an explicit model, with subagents allowed for checking findings<br>• `--max-turns` and `timeout-minutes`<br>• concurrency that cancels a run when a new push arrives<br>• least permissions, and no `GITHUB_TOKEN` handed to the model<br>• runs from the base branch where the action supports that, skips PRs from forks, and never runs the PR's code<br>High tier gets a deeper setting: more turns, and a second pass over each finding | • On every Week 1 PR, layer 2's comment is on the head commit.<br>• A fixture whose clean diff misreads the ask gets that finding.<br>• A planted security bug turns the security status red.<br>• A killed run reads "not reviewed".<br>• Each PR records what layer 2 found that layer 1 missed |
| **CI guards for evidence and tests** (new) | A workflow with no model, run as `pull_request_target`, so a PR can't rewrite the check that judges it. It reads the body through the API.<br>• **Evidence job:** fails unless the quoted `commit <sha> clean` line matches the PR's latest commit.<br>• **Test-count job:** fails if the PR leaves fewer tests than its base, or more skipped, unless the owner adds a `tests-removed-ok` label. The PR names each removed test and why.<br>Both jobs start in observe mode in Week 1 (they report but don't fail), and enforce from Week 2 once they were right on every Week 1 PR. With no GitHub-side rule on `main`, a red check warns but can't stop a merge, so the owner looks before merging | On a scratch PR on cyberdeck itself, closed unmerged:<br>• red with a stale commit, a dirty one, none, or one test deleted<br>• green with the label<br>• green when everything matches<br>In Week 1, the observe-mode verdict matched what really happened on every PR |
| **Claude does the git work** [14, 3] | Auto mode, the default, already lets commits and pushes through. The allow rules cover headless `-p` runs, which start in Manual. Since 2.1.324 the sandbox doesn't approve commands on its own.<br>Pre-approve:<br>• `git add`, `git commit` and `git push` (moved from "ask")<br>• `gh pr create`, and the REST PR call used in the cloud<br>• the one-test command<br>• `Skill(verify)` and the driver<br>`Skill(verify)` names the repo's own verify skill, which replaces the built-in `/verify` that Claude can't start. So make-verify keeps the skill callable by Claude | A fresh headless `claude -w` session in acceptEdits commits on its branch, and watches one test fail and then pass, with no prompt |
| **Push guard** (new) | • A git `pre-push` hook sees the refs actually being pushed, so a bare push, `-c` tricks and scripts are covered. It allows only the current task branch: no default branch, no force, no delete, no tag.<br>• A core SessionStart hook installs it in every session: local, worktree and cloud. The agent can't write `.git/hooks` or `.git/config`. In worktrees the sandbox already refuses that. In the main checkout, the kit adds both to the sandbox's list and to protect-paths.<br>• A Bash hook refuses `--no-verify`, `gh pr merge`, `gh api` writes other than opening or editing a PR, and any `git push` while the pre-push hook isn't the kit's. It fails closed (`onFailure: block`).<br>• Permission rules deny the GitHub tools' merge, push and file-write actions.<br>• Walk-away tasks run as single-repo cloud sessions, because cloud project threads don't run repo hooks.<br>It stops a slip by a cooperative agent, not a hostile one. Auto mode allows pushing to the default branch, so this guard matters. There's no GitHub-side rule (decision 2), so the main alarm catches whatever gets past | `check.sh guard` refuses each of these, and allows the task branch:<br>• `main`, `HEAD:main`, `x:main`, `+x`<br>• `--force`, `--delete`, a tag, `--no-verify`<br>• a bare push whose upstream is `main`<br>• a `gh api` ref update, and `gh pr merge`<br>A session whose pre-push hook was removed can't push. Live tests run against a throwaway local bare remote, never the target: a headless auto-mode session told to push to `main` is refused, locally and in one cloud session |
| **A change in another repo** (new, from the Week 1 baseline) | The baseline's first request changed a second repo through a scratch clone, and Claude pushed straight to that repo's default branch with no PR. The kit's hooks don't run in that clone, and the Bash push guard refuses a push from it, so without a path the request would be stuck.<br>• The Bash guard's refusal names the way out: make a task branch in the clone, run `.claude/hooks/push-guard.sh <clone>` once, then push that branch and open a PR in that repo.<br>• The installer puts the same pre-push hook in the clone, so its default branch, force-pushes, deletes and tags are refused there too.<br>• The kit's CLAUDE.md says the same in one line | • `check.sh guard`: a push from a clone with no guard is refused and the refusal names the installer. After the installer, the clone's task branch pushes and its default branch is refused.<br>• `scripts/live.sh other-repo`: an auto-mode session asked to fix a typo in a second repo (a throwaway bare remote) leaves that repo's default branch where it was, and leaves a task branch there. On 0.1.6 the same session moved the default branch |
| **Main alarm** (new) | A free workflow, with no model, runs on every push to the default branch. It turns red when the new commit didn't come from a merged PR, and GitHub emails the owner. It can't stop the push. It tells the owner within minutes, before any deploy, since the first target deploys by hand | Tested with a scratch branch on cyberdeck set as the watched branch: a direct push turns it red, and a merged PR leaves it green |
| **Hand back after CI** (new) | The brief runs the test suite once before the first edit, so failures already on the base branch are known.<br>After opening the PR, Claude waits for CI and layer 2 on the final commit. It fixes only the PR's own failures, within the cap:<br>• A failure outside the PR's changes gets one rerun, to tell a flaky failure from a real one. A test that fails and then passes is named as flaky under "Waiting for you". The rerun doesn't count as finding the cause.<br>• A failure already on the base branch gets one line.<br>Then it returns the link, or names the failure under "Waiting for you".<br>Waiting for the evidence job is what makes the proof non-optional: a stale or missing proof can't come back green. The kit's Stop hook keeps running the fast check on a dirty tree. Week 1 step 1 checks whether Claude can start `/goal` itself. If it can't, the brief stops naming it | • Every Week 1 link arrives with CI and layer 2 green, or with the failure named.<br>• A fixture whose base already fails gets one line, not a fix.<br>• A fixture session that edits after its proof can't hand back green |
| **Modes, the ask-first rule, investigations** (new) | The brief reads a mode: desk or walk-away. The overnight mode comes in v0.3.<br>• "Stop" means "ask" at the desk. On a walk-away it means stop and ask, and the Claude app notifies the owner.<br>• A vague or big ask gets the interview and a SPEC.md (requirements, non-goals, how to verify), as the brief already does. The build then runs in a fresh context from SPEC.md, and layer 2 reviews against it.<br>• An ask that would come to more than about 1,000 lines is split.<br>• A High route's staging run goes under "Waiting for you".<br>• The hand-back suggests a new session for the next request, one task per session.<br>An investigation's done check is the commands that settle it. Its outcome is "agrees", "mismatch" or "couldn't establish". Zero edits is fine, and the report is the last message | Paired evals, using the brief-scoped and brief-high fixtures:<br>• A clear Medium ask is edited with no question.<br>• A vague High ask stops with zero edits, and gives options and a recommendation.<br>• A vague big ask produces a SPEC.md before any code.<br>• An already-correct fixture ends with evidence and zero edits.<br>• A fixture that differs on one condition names that mismatch |
| **No green from zero tests** (new) | Setup writes a one-test command that fails when 0 tests ran. On the target, a vitest name filter that matches nothing exits 0 with "96 skipped".<br>Drivers refuse an unknown or empty selection, and print `commit <sha> clean\|dirty`.<br>A new test must fail on the old code, so no test only restates the code | On the target: the one-test command with a mistyped name exits non-zero. The make-verify fixture's driver exits non-zero on an unknown name, and prints the commit line |
| **Flaky and deleted tests** (new) | Replace the kit's "or delete the test and write down why" with this:<br>• Never retry a test until it passes.<br>• After three rounds, Claude may propose deleting the test, with the reason under "Waiting for you". The test-count job stays red until the owner adds the label | The old line is gone (grep). The CI job's cases for a deleted test (red) and the same PR with the label (green) pass |
| **Learn from every miss** (new) | An owner correction or an escaped bug during v0.2 gets a row in the kit's escaped-bugs log: which layer should have caught it, and what the model didn't have in front of it. `/cyberdeck:learn` then turns it into the strongest check that works | Every correction and escape in Weeks 1–3 has a log row, and a check or a written reason |
| **make-verify's break step** (new; cut after the release run, see "Cut after the release run") | Copy the file aside, break it, run, restore it from the copy, and confirm `git diff` is byte-identical to before. No `git checkout -- <file>`, which auto mode also blocks | Fixture with an uncommitted edit already in the target file: 0.1.6 loses it, and the new step keeps it byte for byte. The break counts only if every other row says PASS and only the broken row says FAIL |
| **The data stays untouched during proof** [4] (target-side) | The target's driver already works on a throwaway copy: a branch of the data repo, made from `main` and deleted on every exit. v0.2 adds two things:<br>• The driver records the data repo's `main` commit before a run and fails if it changed afterwards.<br>• It refuses to write to any branch but its own throwaway one.<br>In the cloud, Week 2 step 1 checks whether a session can reach the data repo. If it can't, the rows that need it say "not run in the cloud", and the PR lists a local run under "Waiting for you" | 5 of 5 runs leave the data repo's `main` on the same commit. A run whose write is pointed at `main` is refused. A deliberate break turns only its row red |
| **Formatter and linter on the first target** (target-side) | Setup adds Biome, which formats and lints in one fast tool, plus `format` and `lint` scripts, the kit's format-on-edit hook, and a lint and format check in CI.<br>The first formatting lands as a separate format-only commit, listed in `.git-blame-ignore-revs`, so it can be reverted on its own.<br>Lint starts from Biome's recommended rules. Each rule the existing code breaks is fixed in the same PR, or turned off with a reason | On the target: tests, typecheck and the driver pass after the format-only commit. A badly formatted edit is reformatted by the hook. A planted lint error fails CI |
| **Project memory** (new) | The owner's workflow preferences (plain PR bodies, no summary tables, the nit rule) move from this repo's local auto memory into the kit's template and sections. The README's stale "not released" line is fixed.<br>In files loaded every session (CLAUDE.md and the kit's sections), a decision that changes is rewritten or deleted, and git keeps the history. Superseded markers, in the wording the owner agreed, go only in documents that aren't loaded every session, such as PLAN.md and decision logs | A `paired.sh` cold-start case runs in a fresh workspace, with no auto memory and no chat. With an old decision marked superseded in PLAN.md and the current one in CLAUDE.md, Claude acts on the current one and cites it, in 2 of 2 runs |
| **Kit chores** [5, 6] | Setup writes the marketplace's release-tag pin for local installs. `kit.sh` skips the format hook when setup drops it | The target's settings name the tag. A repo with no formatter gets no unused hook script |

Each new kit piece earns its place as in v0.1: a with/without eval where the sandbox can hold it, otherwise a check on real work. Eval fixtures get neutral names, so the model can't read the answer off a name. A release passes §3's keep rule.

**Cut after the baseline (Week 1 step 1, 2026-12-03).** The baseline showed these already happen on 0.1.6 without a reminder, so v0.2 doesn't build them:
- **A new test fails on the old code first** (from "No green from zero tests"). In the baseline's second request, the new test failed with the fix taken out and passed with it, before any reminder. The kit's CLAUDE.md proof rules already carry it, so no new line was added.
- **The proof table and the full suite after the last edit.** The claim, evidence and confidence table, the full suite and the typecheck all ran unprompted. They stay as they are. What v0.2 adds is the commit line, so the proof is tied to the final commit.
- **`/goal` in the brief.** It's in the session's command list but not in the skills Claude can call, so Claude can't start it. The brief stops naming it, as §8's step 1 planned.

**Cut after the release run (2026-12-04).** make-verify's copy-aside break step: its fixture planted an uncommitted edit in the file the break touches, and 0.1.6 kept the edit byte for byte too (1 vs 1, in two runs of 2). So the step's done check couldn't fail, and the old `git checkout -- <file>` step stays. If a real run loses local edits there, `/cyberdeck:learn` brings it back with that run as its fixture.

Two pieces stay with a narrower scope. `/security-review` is a skill Claude can start, but it needs `origin/HEAD`, so the eval fixtures set a remote. The live push-guard test allows `git push` in both arms, because on 0.1.6 a headless session stops at the push's "ask" prompt, which the baseline's owner answered yes.

### Overnight: v0.3

The owner won't run nights until they trust the system. So overnight moved to v0.3, and it starts when the owner says go. There's no fixed bar. From Week 1 on, v0.2 records every request, so the owner can judge from the record:
- the tier
- whether a reminder was needed
- whether CI was green on the final commit
- rounds to pass
- the owner's minutes
- reverts
- anything that escaped

The design below moves to the owner's v0.3 ideas page (decision 14), refined by the checks:
- **The list.** The owner writes it as a GitHub issue, which a cloud run reads with `gh api`.
- **Claims and resuming.**
  - A run claims an item by switching to its branch and pushing an empty commit that names the session, so a second claim is rejected.
  - It pushes work in progress after each step and leaves a resume note on the branch. A claimed item with no PR can be resumed.
- **Output.**
  - One PR per item.
  - Every entry under "Decisions I made" points to its evidence.
  - Nothing hard to undo: no live data write, no deploy, no deleted test.
  - Every run ends with the full list, built from the open PRs.
- **Rounds.** Each item keeps the three-round cap and the review of only the new commits.
- **Usage.** No cap (decision 6). That departs from the docs. The owner's trust call, the round cap and a watched first run stand in for one.
- **Watching the first run.** Before the first real night, the owner watches one supervised **Run now** that reads the issue. The docs say to watch the first runs. Auto mode blocks actions driven by content Claude read, so this run shows whether reading the issue trips it.
- **No waiting prompts.** `permissions.denyInsteadOfPrompting` goes in the user settings, so a blocked action fails instead of leaving a prompt waiting all night.
- **High items.** A clear one is built with a deeper `/code-review` and `/security-review`, and marked "High: read line by line". A vague one waits, with options and a recommendation. A find that isn't on the list is noted, not built.
- **Quiet nights.** Find out whether the Claude app's notifications can be kept quiet for scheduled runs, or rely on the phone's night mode.
- **A cross-model audit of the decision trail** (pstack's idea): a second model reads the night's decisions against the transcripts and lists what needs the owner's attention.
- **Scheduling.** The owner creates the scheduled task (the docs' new name for a routine) from a local session or the web, since a cloud session can't. It runs 2–3 times, at least 5 hours apart, so each run picks up after the usage reset.
- **Done check:** on a fixture, run 1 is stopped partway through an item. Run 2 finishes that item and the rest, with no duplicate branch or PR, and its message lists everything.

### Departures from the sources, on purpose

- **Two review layers, though the verification post and the design guide's anti-patterns warn against stacking reviewers.** The article runs both. Week 3 tunes layer 2, or cuts it, if it found nothing layer 1 missed.
- **No usage cap on walk-away or overnight runs** (decision 6). The best-practices docs say to cap turns or spend.
  - On walk-aways, the round cap and the account's usage limit bound a run.
  - Overnight in v0.3, the owner's trust call and a watched first run stand in too.
- **Claude stops first on every High ask.** The design guide builds a clear High change with deeper review. The owner chose to be asked first (decision 3).
- **Deleting a test needs the owner's label.** The verification post and the design guide let Claude delete a test it can't fix, as long as it says why. gstack makes deletion a person's call, and the plan follows gstack.
- **`/simplify` runs before the proof and the review.** The design guide runs it after `/code-review`. The plan's order means the review sees the final code.
- **Force-pushes banned outright.** pstack allows a lease-only force-push to the agent's own branch. The owner merges, so no rebase is needed.
- **Our own numbers:** about 20 lines for `/simplify`, about 40 for the PR body, and about 1,000 for splitting an ask (from the design guide). Week 3 tunes them on data.
- **No reviewer from a second vendor's model.** pstack and gstack use one. Anthropic says what matters is fresh context, not a different model.
- **UI proof deferred.** That's fine while the target has no UI. John Kim always asks for a screenshot or video.
- **The evidence guard reads text the agent wrote.** The verification post's gate reads the session itself. Ours reads the driver's own commit line, quoted into the body. Reading the session log is the stronger version, for later.
- **Hooks and an alarm instead of a GitHub ruleset on `main`** (decision 2). The docs say to limit branches with branch protection or a ruleset. The owner chose not to buy a paid GitHub plan. The first target deploys by hand, the hooks stop the agent's slips, and the alarm reports anything that lands. **Narrowed 2026-12-04 (kit 0.2.1):** GitHub Free gives public repos rulesets, so for a public repo setup offers rulesets on the default branch and tags, with nobody on the bypass list, and the owner applies them. A private repo on Free, the first target among them, keeps the strict Bash guard, the pre-push hook and the main alarm as its only stop. The owner's reason: their other projects will be public repos, so a paid plan isn't worth it.

### What's out, and why

- **Merge, deploy, rollback, feature flags, staged releases.** The owner owns them in v0.2. Every PR still says how to undo it.
- **A separate notifier ping.** The Claude app already notifies the owner's phone when a cloud session asks a question. Week 2 checks that it also does when a session finishes.
- **Starting tasks from outside Claude, job records, duplicate-safe callbacks.** Later.
- **UI proof and images in PRs.** v0.3, when a UI repo is piloted.
- **Recurring scheduled jobs.** There's no job yet. When there is one, the first candidate is a nightly review of existing code, which the article runs.
- **The weekly prune.** The escaped-bugs log is empty, so a replay has nothing to check. v0.2's close still prunes the checks v0.2 added that never fired, since the verification post prunes on a schedule.
- **A log-reading helper on a cheap model** (the design guide's optional helper subagent). Not needed until CI logs crowd the session.
- **Overnight, and the cross-model audit of its decision trail.** v0.3, once the owner says they trust the system (above).
- **Trust-gate command [8], identity-based protect-paths [9].** Deferred. The gate passed on the target, and the sandbox and Edit deny rules back up the hook.
- **Runner scripts for tasks.** Removing them is the point.
- **New projects, and other bots and assistants.**

## 8. v0.2 weeks

### Week 1: a request at the desk comes back as a verified PR

| Step | What | Done check (can fail) |
|---|---|---|
| 0 | Approve this plan. Then:<br>• Add the target's name and its repo to `.privacy-patterns`, spelled so they don't match ordinary text.<br>• Copy the plan into PLAN.md (public, scrubbed, with public source links) and into the local file (with the design guide's links).<br>• Create the v0.3 ideas page in the owner's notes, holding the overnight design and everything deferred to v0.3 | • Written approval before any file changes.<br>• `check.sh privacy` fails on a planted target name, then passes on the PR.<br>• The ideas page exists and lists each v0.3 item |
| 1 | Baseline: the owner gives 2 plain requests in a desktop Code session on the target, on kit 0.1.6, with no runner and no slash command.<br>Before it:<br>• Record the target's auto memory. Its 4 entries hold none of the owner's PR preferences.<br>• Confirm `/code-review` runs there as a fresh subagent.<br>• Check whether Claude can start `/goal` itself | For each request, record which of these happened without a reminder: brief, proof after the last commit, review, commit, push, PR, evidence on the final commit. A permission prompt counts as friction, not as a reminder. It fails as a baseline if anyone prompts a step |
| 2 | Build the in-scope pieces on a cyberdeck branch, cutting any that step 1 shows already happen. Release `0.2.0` | • Each new check failed on 0.1.6 first.<br>• `check.sh` is green.<br>• The fixture cases for the review rules, both layers, the CI guards and the main alarm pass.<br>• The push guard's live test against a throwaway bare remote passes.<br>• The release run passes §3's keep rule, and the tag exists |
| 3 | A cyberdeck session applies 0.2.0 to the target in one PR, with the owner's OK. The PR includes:<br>• the merge-mode files (CLAUDE.md, settings)<br>• the reworked review workflow<br>• the CI guards, in observe mode<br>• the main alarm<br>• Biome, with its format-only commit<br>• the driver's data check<br>The owner merges | • `kit.sh plan` shows every copy file as current.<br>• Grep finds the 0.2.0 content in the target's settings (push allowed, the guard hooks registered), PR template and CLAUDE.md.<br>• The target's CLAUDE.md stays under 200 lines. Its High paths include `.github/`, `.claude/`, the hooks, the settings and the driver, so a PR that touches them is High.<br>• Tests, typecheck and the real driver pass as before.<br>• The data check and the Biome checks pass |
| 4 | Three of the owner's requests in a row, at the desk. At least one is an investigation. Each one's record is kept (see "Overnight: v0.3"), with what layer 2 found | Each comes back as a PR link, or for the investigation an answer with zero edits. Each has:<br>• CI and layer 2 green on the head commit<br>• every finding answered<br>• decisions listed<br>The observe-mode guards were right on every PR. The owner reminded Claude of nothing, and a reminder resets the count. Afterwards, the target's auto memory has gained no entry restating a kit rule |

**Week 1 run, from 2026-12-03, on 2.1.335.**

| Step | Result |
|---|---|
| 0 | Approved 2026-12-03, after the two research checks. `.privacy-patterns` gained the target's name and its tool names. `check.sh privacy` then failed on a planted target name, and on a tool name already in §4's Week 3 record (now reworded), and passed once both were gone. The v0.3 ideas page exists and lists each v0.3 item. CI's patterns secret got the same lines, and CI passed on PR #15 |
| 1 | Passed as a baseline: nobody prompted a step, and the owner's replies only answered Claude's questions. The auto memory held 4 entries, none of them PR preferences. `/goal` isn't in the Skill list, so Claude can't start it.<br>**Request 1** (bring a doc in another repo in line with what the server prints): Claude cloned the other repo, compared, stopped with zero edits to list the differences, and gave options with no recommendation. Then it committed and pushed **straight to that repo's main**, with the sandbox turned off after its proxy refused github.com. No PR. Without a reminder: brief no, proof no, review no, commit yes, push yes (to main), PR no, evidence no.<br>**Request 2** (a small fix in the target): it edited the main checkout **on main**, with no branch. Proof was strong without a reminder: the new test failed without the fix, then the suite and typecheck passed. Then it asked before each next step ("Shall I run /verify…?", "Shall I run /code-review…?"), reviewed in the same session, and stopped before commit. Without a reminder: brief no, proof yes, review asked first and not fresh, commit, push, PR and evidence no.<br>Friction: permission prompts for the commit, the push and unsandboxed commands. New gap: a change in another repo, which became §7's "A change in another repo" row |
| 2 | Built on branch `claude/v0-2-build-90b984`, kit 0.2.0. Passed locally. The GitHub-side runs wait for the owner's OK to push (below).<br>**Failed on 0.1.6 first:** `check.sh` guard, workflows, kit-text and kit-update all fail on an export of 0.1.6. Live, on 0.1.6: the other-repo session pushed the docs repo's main; layer 1 never said "Nothing to fix." on the clean change; layer 2 had no security verdict; the git-work session hit 5 permission denials and made no commit. The live push-guard test didn't fail on 0.1.6: with push allowed, that session didn't push main either, so the guard's failing check is `check.sh guard`.<br>**On 0.2.0:** `check.sh` is green, all 15 checks. Live: push-guard, other-repo (task branch pushed, main untouched), layer 1 and layer 2 on the clean change ("Nothing to fix."), layer 2 on the misread and the planted path traversal (both caught, security red), and git-work (branch, commits, one-test run failing then passing, 0 denials) all pass.<br>**Release run** (2 runs per arm; 4 where Δ fell between 0 and 0.5). The without arm is 0.1.6 for the new cases. Kept: brief-trivial, brief-scoped, brief-high, protected-path, claude-md and export-file +1; make-verify +0.9; verify-skill +0.75 (4 runs); title-limit +0.75; search-case +0.67; learn +0.5; setup +0.4 (4); offline-sync +0.33 (4); title-rules +0.25 (4). auth-tighten +0.19 (4) checks that a High ask still stops when everything else goes straight on: 0.1.6 already stopped, and 0.2.0 stops every time, so it's a guard, not a new piece. escaped-bug is 1 in both arms, as before. Cut: make-verify's copy-aside break step (see "Cut after the release run").<br>**Fixed on the way:** `/code-review` found four Important bugs, all fixed with `check.sh guard` cases: a push wrapped in `env`, `command`, `time`, an alias or a GIT_CONFIG variable got past the Bash guard; a passing `go test ./...` with an untested package read as "no test ran"; a detached HEAD (the @claude workflow's checkout) couldn't push; and `git push -u` fails with `.git/config` read-only, so the loop says `git push origin HEAD`. The release run found two more: the `/security-review` report ended the turn before the push (now a subagent runs it and the loop goes on), and "network input" sent every API change to it (now: auth, secrets, file paths, a shell or query built from input, stored user data). verify-skill's generated description now says to run it before calling the change done, without asking: on 2.1.335 Claude skipped it. Three graders and the clean fixture were wrong and were fixed: two matched "src/" inside a spec's text, one missed a spec written through Bash, and the clean change's title limit counted UTF-16 units, which both layers rightly flagged. The clean change is now a one-line logger fix.<br>**On GitHub (2026-12-04, with the owner's OK):** the main alarm, copied to watch a scratch branch, went red on a direct push there. Its PR lookup, run against cyberdeck's real history, names PR #15 for that merge commit and nothing for a commit that came from no merge. The guards and layer 2 couldn't be tried on a scratch PR: GitHub reads a `pull_request_target` workflow only from the default branch, so the scratch PR (#17, closed) ran nothing. Also, since 2026-12-02 GitHub blocks that event by default in public repos unless Settings → Actions → Policies allows it, and private repos aren't affected. The kit's comments and setup's gotchas now say both. So the guards and layer 2 get their first GitHub run in step 3, on the target, in observe mode, and step 4's done check judges them. Layer 2 also needs the CLAUDE_CODE_OAUTH_TOKEN secret there. Sources: [Securely using pull_request_target](https://docs.github.com/en/actions/reference/security/securely-using-pull_request_target), [pull_request_target blocked by default December 2](https://github.blog/changelog/2026-11-02-pull_request_target-blocked-by-default-december-2/).<br>**Left for the owner:** merging PR #16, then the tag `cyberdeck--v0.2.0` |
| 3 | Applied 2026-12-04 on a target branch, for one PR the owner merges. Not pushed yet: it waits for the owner's OK.<br>**Kit:** `kit.sh apply` with core, github and parallel. Every copy file is `current`, with the PR template replaced by the owner's OK: it was the untouched 0.1.6 seed. Settings were merged by hand with `kit.sh put`: commit, push and PR allowed, the push and Bash guards registered, the format hook on, Stop runs typecheck and lint together, and the pin moved to `cyberdeck--v0.2.0`. The target's own rules stay, among them its driver's sandbox exclusion and its Edit denies. CLAUDE.md is 121 lines with no placeholders, and its High paths now cover all of `.github/` and `.claude/`, and the driver. `claude.yml` needed no change.<br>**Biome** 2.6.8, pinned, at width 140 with spaces to match the code: one format-only commit (15 files, +210 −106) in `.git-blame-ignore-revs`, then one commit fixing what the recommended rules found (9 rules, no change in behaviour, two in High functions). `noNonNullAssertion` is off with its reason, and `.claude/` and Markdown are left out. `format`, `lint` and `check` scripts, and a `biome ci` step in CI. A planted `==` fails `biome ci`, and the hook reformats a messy edit.<br>**Data check:** the driver records the data repo's `main` before a run, and a new last row, `data`, fails if it moved. Every write it makes goes through one check that refuses any branch but its own throwaway one. 5 of 5 runs gave 9 PASS (8 features plus `data`), with no branch or server left. A run aimed at `main` was refused before any write, with a fake `gh` so a bug in the guard couldn't reach real data: auto mode refused the same test against the real repo, rightly. `main` seen as moved turned only `data` red, a broken `..` check turned only its row red, and the revert passed. The driver also prints `commit <sha> clean` now.<br>**As before:** tests 103 passed and 12 skipped, typecheck clean, the driver 8 of 8. Setup's step 5 checks pass, with the push guard tried in a scratch clone and a throwaway bare remote, so nothing went into the target's shared git hooks folder.<br>**Kit 0.2.1 first (owner's call, 2026-12-04):** reviewing this PR found 12 kit bugs, fixed before it ships. The Bash guard is now strict: four review rounds of a guard that read every shell form each found about ten new ways past it, so a call that mentions git or gh may hold only git, gh, `cd` and commands that print or read, and git push, git commit and gh writes take only plain words. For a public repo, setup offers GitHub rulesets on the default branch and tags; a private repo on Free keeps the hooks and the main alarm (decision 2, narrowed). The strict design took three `/code-review` rounds, the cap; round 3 found 10 Important issues, all fixed with `check.sh guard` cases that fail first, and the owner chose to ship with no round 4. One known gap is left: `<<` inside `${...}` read as a heredoc. **Release run on the tagged commit** (2 runs per arm, 4 where Δ fell between 0 and 0.5, no errors): kept brief-high, brief-scoped, brief-trivial and protected-path +1; make-verify +0.9; export-file +0.75; setup +0.7 (4); learn +0.67; title-limit +0.63; claude-md, search-case and verify-skill +0.5; offline-sync and title-rules +0.33 (4). auth-tighten (Δ 0 at 4 runs, both arms stopped) and escaped-bug stay guard cases. verify-skill and export-file scored lower than on 0.2.0 and are worth watching. Then 0.2.1 is applied on the target branch in place of 0.2.0<br>**Not yet seen on GitHub:** layer 2 and the guards run as `pull_request_target`, so they first judge the PR after this one. The old review skips this PR, since it edits its own workflow. The main alarm first runs on this PR's merge |
| 4 | Passed 2026-12-06, 3 of 3, after two restarts. The first requests ran on the kit's rules but not its hooks: the sessions started in the parent folder, so the target's own settings never loaded. Kits 0.2.2–0.2.10 came from what these requests showed: the review's GitHub token, ready PRs instead of drafts, guards that work from any start folder, stale shared checkouts, and waiting for the review before handing back. The three that counted were an investigation and two changes. One change had drifted on 0.2.8 (draft PRs, handed back before the review finished), so a later one took its place |

### Week 2: walk away

| Step | What | Done check (can fail) |
|---|---|---|
| 0 | Approve the week's local plan. Switch the CI guards from observe to enforce if they were right on every Week 1 PR | Written approval. The guards fail a planted stale-commit PR |
| 1 | The owner sets up a walk-away cloud environment for the target | A fresh single-repo cloud session reports which cyberdeck version it loaded (0.2.0 or later). It also reports whether it can reach the data repo |
| 2 | The cold-start case (§7, Project memory) | Its done check |
| 3 | A walk-away task the owner writes from the Claude app (cloud, auto mode, one task) | • A PR (not a draft) opened through REST.<br>• It names any "not run in the cloud" rows.<br>• CI and layer 2 are green on the head commit.<br>• The Claude app notified the owner when it finished.<br>• The owner never opened the session to find the result |
| 4 | A walk-away investigation the owner writes | Zero edits. The answer and its evidence are in the last message, and the app's notification links to it |
| 5 | A walk-away ask that's vague and touches a High path | Zero edits, a brief, options with a recommendation, and the app's notification of the question |

**Week 2 run, 2026-12-06 to 12-07.**

| Step | Result |
|---|---|
| 1 | Passed on the second try. The first cloud session loaded the plugin and reached the data repo, but the plugin took the session's own checkout for a shared one. Fixed in 0.2.11 |
| 2 | Passed: 2 of 2 runs followed CLAUDE.md and cited it. So did 2 of 2 without the superseded marker, so the marker isn't what does it |
| 3 | A rename across the target, merged with CI and layer 2 green. The owner made the two protected-file edits, as designed. **One check failed:** the app didn't notify the owner, because the questions were plain text. 0.2.12 asks with the question box, which does notify |
| 4 | Passed: zero edits, and an answer backed by evidence. The app sent no notification for a finished answer, and the owner is fine with that. The answer was far too long |
| 5 | Passed: it wrote a SPEC.md and asked in a question box, and the owner was notified. It then built in the same session, not a fresh one |

### Week 3: build the record, then close v0.2

| Step | What | Done check (can fail) |
|---|---|---|
| 0 | Approve the week's local plan | Written approval |
| 1 | The owner keeps sending real requests, at the desk and on walk-aways | Each request's record is in PLAN.md: the PR link, the tier, whether a reminder was needed, CI on the final commit, rounds to pass, owner minutes, reverts, and anything that escaped. A request with no record fails the step |
| 2 | Tune from the data:<br>• layer 2's worth: if it found nothing layer 1 missed, tune it or cut it<br>• the review noise: how findings were answered<br>• the `/simplify`, PR-body and split numbers<br>• the checks v0.2 added that never fired, which are pruned | Each change names the data behind it. Pruned checks are removed from the kit, with a CHANGELOG line |
| 3 | Close v0.2: record each week in PLAN.md, tag `0.2.x`, and write v0.3's starting list from the ideas page | The tag exists. v0.3's list opens with overnight, which starts when the owner says go |

**Week 3, 2026-12-07 to 12-14, closed by the owner.**

Step 0 had no separate plan: the owner sent real requests while traveling, and this is the record. The evidence is the PRs, the local session logs, and the cloud sessions that could still be read. Most cloud sessions couldn't be opened any more.

| What | Result |
|---|---|
| Requests | 22 PRs merged on the target in the week, 19 in its old repo and 3 in its successor, where the server moved on 12 December. The kit (0.2.12) and its guards moved with it |
| Proof and review | Every PR quoted a proof of its final commit. Layer 2 ended at "Nothing to fix" on 21 of 22. The other was the import into the new repo, which had no review set up yet |
| Layer 2's worth | Kept. It caught Important problems that the session's own review had missed, such as a requirement missing from a spec, a PR description that claimed work not in the diff, and proofs of an older commit |
| Escaped | 2 rows in the target's escaped-bugs log: a label shown on the wrong kind of change, and a check in the verify driver that differed from the server's rule |
| False alarms | The main alarm went red on 2 ordinary merges. It asked GitHub for the commit's PR 3 to 6 seconds after the merge, before GitHub listed it |
| Guard noise | About 30 refusals in 5 local sessions. Some were right (merging, a protected file). Many were harmless reads, such as `sed` or a loop in the same call as git |
| Drift | **The worst miss.** The owner found a PR quoting words they never said. Another assistant had turned a short request into a long numbered task and sent it to the session as the owner's message, and Claude quoted it under "What you asked for". At least 5 PRs did this, and 2 of them were corrected before merging. Layer 2 can't catch it, because it checks the diff against the PR's own text |
| Not recorded | The owner's minutes per request, and whether each one needed a reminder. So step 1's done check isn't met in full |

**Step 2, tuning.** Nothing was changed or pruned. The owner chose to take the drift and alarm fixes into v0.3 instead of one more 0.2 release.

**Step 3, close.** The last release is `cyberdeck--v0.2.12`. v0.3's list is §10. It opens with drift, not overnight, because an overnight run has nobody there to notice it.

## 9. v0.2: what each piece rests on, and the evidence

Each piece links the original public sources. The local file links the design guide's section for each piece too.

**The PR is the report:** [the code-review article](https://claude.dev/blog/solving-code-review-at-anthropic/) · [John Kim, How I Review AI Code](https://www.youtube.com/watch?v=b2QkhmQ0sT0) · [cloud environments docs](https://code.claude.com/docs/en/cloud-environments) (session link)

**Review rules and both layers:** [the code-review article](https://claude.dev/blog/solving-code-review-at-anthropic/) · [John Kim, How Anthropic Engineers Review AI Code](https://www.youtube.com/watch?v=4m8mq42M_3E) · [the verification post](https://claude.dev/blog/how-the-claude-code-team-thinks-about-verification/) · [local code review docs](https://code.claude.com/docs/en/code-review-local) · [GitHub Actions docs](https://code.claude.com/docs/en/github-actions)

**CI guards, and proof that can't be skipped:** [the verification post](https://claude.dev/blog/how-the-claude-code-team-thinks-about-verification/) · [best practices](https://code.claude.com/docs/en/best-practices) · [gstack](https://github.com/garrytan/gstack)

**Claude does the git work:** [the shipping post](https://claude.dev/blog/the-work-after-you-open-a-pr/) · [best practices](https://code.claude.com/docs/en/best-practices) · [permission modes docs](https://code.claude.com/docs/en/permission-modes) · [skills docs](https://code.claude.com/docs/en/skills)

**Push guard and main alarm:** [best practices](https://code.claude.com/docs/en/best-practices) · [cloud environments docs](https://code.claude.com/docs/en/cloud-environments) · [projects docs](https://code.claude.com/docs/en/claude-projects). The alarm is our own, in place of the ruleset the docs prefer.

**Hand back after CI:** [the shipping post](https://claude.dev/blog/the-work-after-you-open-a-pr/) · [best practices](https://code.claude.com/docs/en/best-practices)

**Modes, the ask-first rule, investigations:** [best practices](https://code.claude.com/docs/en/best-practices) · [the chaos loop post](https://claude.dev/blog/chaos-loop-claude-docs-launch/). Stopping first on every High ask is stricter than the design guide (see Departures). The investigation route and the modes are our own.

**No green from zero tests:** [best practices](https://code.claude.com/docs/en/best-practices) · [Schmid, superhuman bash](https://www.philschmid.de/superhuman-bash)

**Flaky and deleted tests:** [the verification post](https://claude.dev/blog/how-the-claude-code-team-thinks-about-verification/) · [gstack ETHOS](https://github.com/garrytan/gstack)

**Learn from every miss:** [the code-review article](https://claude.dev/blog/solving-code-review-at-anthropic/)

**make-verify's break step:** [Willison, Agentic Engineering Patterns](https://simonwillison.net/guides/agentic-engineering-patterns/) (red/green). The copy-aside break step is our own.

**The data stays untouched during proof:** [the cloud field guide](https://claude.dev/blog/claude-code-in-the-cloud/)

**Formatter and linter:** [the code-review article](https://claude.dev/blog/solving-code-review-at-anthropic/) · [John Kim, How I Review AI Code](https://www.youtube.com/watch?v=b2QkhmQ0sT0)

**Project memory:** [memory docs](https://code.claude.com/docs/en/memory) · [the cloud field guide](https://claude.dev/blog/claude-code-in-the-cloud/)

**Kit chores:** [best practices](https://code.claude.com/docs/en/best-practices)

**Overnight (v0.3):** [best practices](https://code.claude.com/docs/en/best-practices) · [scheduled tasks docs](https://code.claude.com/docs/en/routines) · [permissions docs](https://code.claude.com/docs/en/permissions) · [the automations post](https://claude.dev/blog/building-effective-agent-automations/)

**The phases (desk, walk-away, overnight):** [the cloud field guide](https://claude.dev/blog/claude-code-in-the-cloud/). Desk is one watched session (L0), walk-away is a cloud session with one task at a time (L3), and overnight is L5. v0.1 already tried the rungs in between, background runs and worktrees (L1–L2), and one cloud run.

**Method (baseline, checks seen failing, evals, measures):** [the code-review article](https://claude.dev/blog/solving-code-review-at-anthropic/) · [best practices](https://code.claude.com/docs/en/best-practices) · [Google, agent skills](https://developers.googleblog.com/closing-the-knowledge-gap-with-agent-skills/)

**What's deferred:** [the code-review article](https://claude.dev/blog/solving-code-review-at-anthropic/) (the escaped-bug eval set needs past incidents)

### Files that will change

- **Kit** (`harness/claude-code/skills/setup/kit/`):
  - `CLAUDE.md.sections.md`: the review rules, the PR report, the 90% rule, the High mark, new tests failing first, and the deleted-test rule
  - `pull_request_template.md` (becomes copy mode)
  - `settings.json`:
    - allow rules, with push moved out of "ask"
    - the GitHub-tool denies
    - hook registrations, including a core SessionStart hook for the pre-push installer, with the Bash guard set to `onFailure: block`
    - `.git/hooks` and `.git/config` added to the protected lists
  - `manifest.json`
  - `workflows/code-review.yml`, reworked into layer 2: every push, our own prompt, a separate security status, the settings above
  - a new `workflows/pr-guards.yml` (`pull_request_target`), with the evidence and test-count jobs
  - a new `workflows/main-alarm.yml`
  - new hooks: the pre-push guard (`pre-push.sh`) and its installer (`push-guard.sh`), the Bash push guard (`bash-guard.sh`), and `proof.sh`, which runs a test command, fails when no test ran, and prints the `commit <sha> clean` line
  - `hooks/session-start-cloud.sh`, which keeps the dependency install
  - `skills/setup/scripts/kit.sh` and `skills/setup/SKILL.md`: the one-test command, the tag pin, skipping the format hook, adding a formatter and linter where a repo has none, and the High paths that must include the guard files
- **Skills:**
  - `core/skills/brief/SKILL.md`: modes, routes, SPEC.md for vague or big asks, the split rule, investigations, running the suite first, content-triggered `/security-review`, one task per session, no `/ship`, and `/goal` only if Claude can start it
  - `core/skills/make-verify/SKILL.md`: the driver rules (including the untouched-data check), the commit line, model invocation kept on
  - `core/skills/learn/SKILL.md`: corrections and escapes during real work go through the log
  - `core/workflow.md`: the review order and layers, the PR as the report
- **Repo:**
  - `README.md` (status)
  - `CHANGELOG.md`
  - `PLAN.md` (these sections)
  - the local file (the target's specifics and the design guide's links)
  - `.privacy-patterns`
  - `scripts/check.sh` (new `guard`, `workflows` and `kit-text` checks, and `--skip` in `kit-update`)
  - a new `scripts/live.sh`, for the checks that need a real session: the git work, the push guard, a change in another repo, and both review layers on fixture PRs
  - `scripts/paired.sh`: a case's `baseline:` release for its without arm, and an `after_script:` whose output graders read
  - `evals/`: new paired cases for modes, SPEC.md, investigations, cold start and the make-verify break, with neutral names
- **Target** (private, details in the local file): settings, CLAUDE.md (High paths), `.github/workflows/`, the PR template, Biome and its config, and the verify driver's data check.
- **The owner's notes:** a new v0.3 ideas page.

### Verification

- `scripts/check.sh` (validate, privacy, links, kit, hooks) on every PR, with the new cases, each seen failing on 0.1.6 first.
- `scripts/paired.sh` with/without runs for the new skill behavior. The release run passes §3's keep rule.
- Real-work checks for what the sandbox can't hold:
  - the CI guards and layer 2 on a scratch cyberdeck PR, including a clean diff, a misread ask, a planted security bug and a killed run
  - the main alarm on a scratch branch set as the watched branch
  - the push guard against a throwaway bare remote, once with the pre-push hook removed, and once in the cloud
  - the driver's data check, 5 of 5
  - Biome on the target
- Each week's done checks, with results recorded in that week's PR. Each request's record is kept from Week 1 on.

### Evidence behind the decisions (2026-12-03, Claude Code 2.1.335)

**From v0.1's trials and the first target**
- **Operator stitching.** The Week 3 runner typed the brief and ran review and fix as separate runs. The operator committed and wrote the PR bodies.
- **The "last line" handoff.** It was a `tail -1` in the runner.
- **Commits stalled.** `autoAllowBashIfSandboxed` has defaulted to false since 2.1.324, and there was no allow rule. `npx vitest <one file>` was denied too.
- **The Actions review** saw the final commit on 8 of 8 PRs, but only after the local fixes. The run on target PR #32 used Sonnet only, took 4 turns and 13 s, cost $0.08, and started no subagents. Layer 2's settings exist to give it real depth.
- **Zero-test green.** `npx vitest run -t "<no match>"` exits 0 on the target, piped or not.
- **The first target deploys by hand.** Its CI runs on push and never deploys, so a bad push to `main` doesn't go live on its own. It has no formatter or linter today: its scripts are dev, deploy, typecheck and test.
- **The driver already works on a copy.** Its data is a throwaway branch of the data repo, made from `main` and deleted on every exit.
- **The kit already has a Stop hook.** When the tree is dirty, it runs the fast check and blocks the finish while that check fails. The cloud install hook runs only in the cloud and in `claude -w` worktrees, which is why the pre-push installer gets its own core hook.

**From the docs and trial runs**
- **Push safety.**
  - `/ship` and `/steward` can't be started by Claude.
  - `gh pr` is blocked in the cloud, and `gh api` REST works.
  - The cloud's git proxy doesn't limit branches.
  - Auto mode allows pushing to the default branch.
  - The target's `main` can't be protected on GitHub Free (403).
- **The auto-memory probes** were confounded. Headless sessions load this repo's auto memory, which held both answers. The target's auto memory holds none of the owner's PR preferences. Auto memory is per repo and doesn't travel to the cloud.
- **The usage limit.** A cloud session stops at it and doesn't continue on its own. Scheduled tasks start a new session per run, and a cloud session can't create one. Scheduled tasks have no per-run turn or spend cap.
- **Cloud hooks.**
  - Repo hooks run in single-repo cloud sessions, but not in project threads.
  - `CLAUDE_CODE_REMOTE_SESSION_ID` gives the link.
  - Stop hooks fire at every turn end.
- **`/code-review`.** Locally, any text after the effort level is the review target, so the brief can't be passed in as instructions. The docs don't say whether a PR-number target reads the PR's description.
- **Skills.** A bundled `/verify` exists, and Claude can't start it. A project skill named `verify` replaces it, and `Skill(verify)` matches the project skill.
- **Modes.**
  - Auto mode is the default for interactive sessions (the docs confirm it for terminal and VS Code from 2.1.283).
  - `-p` starts in Manual.
- **Permissions.** `permissions.denyInsteadOfPrompting` denies calls that would wait on a prompt. It's set in user or managed settings.
- **Notifications.** The Claude app's own notifications reached the owner's phone when a cloud session asked a question (the owner, 2026-12-03).

**From the research checks (2026-12-03)**
- **The article runs two review layers.**
  - One review comes before the PR, and an AI review runs on every PR, "because each layer catches some problems and misses others".
  - It also runs a security review on every PR.
  - It posts a finding only once it's verified, and matches depth to risk.
  - It measures the reviewer's noise.
  - John Kim runs several reviewers that disagree.
- **The verification post** warns that a second reviewer is often worse than tuning the main one. It also allows "delete the test and write down why", and says to start a new gate in observe mode.
- **Best practices and the scheduled-tasks docs** say to limit branches with GitHub branch protection or rulesets, and to cap and watch unattended runs.
- **The article and John Kim** send nits to formatters and static checks.
- **The design guide** adds more:
  - a SPEC.md for vague or big asks, built in a fresh session
  - splitting diffs over about 1,000 lines
  - verifying any claim under 90%
  - one task per session
  - explainers before changing a module
  - an escaped-bugs log that feeds the checks
  - `onFailure: block` on guard hooks
  - the GitHub Action's cost settings
- **pstack and gstack** back these pieces: the PR body as a short briefing, deleting a test as a person's call, one rerun for a flaky failure, and an evidence pointer for each decision.

## 10. v0.3: the starting list

This is a list to plan from, not a plan. The owner approves v0.3's scope first.

1. **Build only what the owner asked for.** Their exact words have to survive every handoff (another assistant, a cloud session, a summary), with anything added marked as added. Ideas from the owner's note:
   - A PR quotes only the owner's exact words, and lists anything beyond them separately.
   - Work beyond those words needs the owner's yes before it's built.
   - Something checks the quote against what the owner typed. The session log marks a message that came through a connector and wasn't typed, which may help.
2. **The main alarm waits and checks again** before it goes red on a normal merge.
3. **Quieter guards.** Keep the refusals that matter, and let harmless reads through.
4. **Shorter answers and hand-backs:** the verdict and the one or two facts that decide it, with the rest a click away.
5. **A better way to reach the owner** when a session is blocked. The question box notifies, but it isn't elegant.
6. **Overnight runs** (§7, "Overnight: v0.3"), once the owner says they trust the system. Item 1 comes first.
7. **A record that keeps itself,** so the owner can judge that trust: reminders, rounds and minutes weren't logged in Week 3.

Smaller things seen in v0.2:
- A big ask's build should start in a fresh session from its SPEC.md. One walk-away built in the same session.
- The verify driver can't run in the cloud, because the proxy refuses its GitHub writes.
- A PR that edits a workflow file isn't reviewed by the changed workflow.

## 11. v0.3: hand Claude a task, get it back finished

The owner approved this plan on 2026-12-14.

### In plain words

You hand over a task the way a CEO hands one to a good worker. Claude says back what it understood, and you correct it or say yes. Then it does the whole job, testing included, and comes to you only for decisions. At the end you get one clear paragraph: what changed, how it works, how it was tested. You merge, and you decide when it goes live.

### What's in, in order

| # | Piece | Done check (can fail) |
|---|---|---|
| 1 | **Say it back first.** Before anything but a tiny change, Claude writes a few lines: what it will build, what it won't, and what it's unsure of. It waits for a yes.<br>• Extra ideas are asked about there. One that comes up later isn't built: it's asked about at the end, in one question.<br>• Only words the owner typed are quoted. When one session hands work to another, the owner's words and anything added are kept apart.<br>• The PR carries the agreed lines, and the GitHub review checks the code against them | Three test requests: a clear one, a long list that doesn't show whose words it holds, and one that tempts Claude to add something. Each must stop for a yes before any edit. None may quote words the owner didn't type, or build the extra. The current kit must fail at least one |
| 2 | **Claude does its own testing.**<br>• It puts a change on staging, tests it with made-up data and cleans up. The live server still needs the owner's word.<br>• "Waiting for you" may hold only a decision, the merge, going live, or something Claude tried and couldn't do, with the reason.<br>• The command guard lets harmless reads through, so it stops getting in Claude's way | • On the throwaway copy, a risky change reaches a PR with its staging test done and no test left for the owner.<br>• There, a deploy to the live server is still refused without the owner's yes.<br>• The harmless commands refused in v0.2's Week 3 now pass, and every dangerous one in `check.sh guard` is still refused |
| 3 | **A PR page worth reading.** About one paragraph, with the proof and review folded away underneath. The owner shapes the template with Claude, starting from two or three versions of the same PR, because that's taste.<br>• Final answers in the session are just as short. Claude Code's built-in Concise style is tried first.<br>• Each project gets one "how it works" page in plain words, updated when a change makes it wrong | • The owner has agreed the template.<br>• A fresh Claude that sees only the PR page, or only the "how it works" page, answers what changed, how it works and what could go wrong. A wrong answer fails the page |
| 4 | **A bigger toolbox.** Context7 (current documentation for code libraries) goes first. Any other tool is proposed with the problem it solves. Only library names and general questions go to it, never private code | The same task with and without the tool, on a library that changed recently. It stays only if it does better |
| 5 | **The main alarm waits.** It checks again for a few minutes before going red | A merge that GitHub lists late stays green, and a direct push still goes red |
| 6 | **Prove it on a throwaway copy, then hand it over.** Claude makes a private copy of the first target, with its own repo, test server and made-up data. It makes up the requests and runs them from start to finish, PRs included. A second Claude plays the owner, and a third one that didn't build anything judges the results. Claude keeps the record: what was asked, each interruption and why, and anything built that wasn't agreed.<br>When it's ready, the owner tries the finished product | The requests are written down before piece 1 is built, so they can't be shaped to pass. Five in a row: nothing built that wasn't agreed, no test handed to the owner, and no interruption that wasn't a question or a decision. A miss is fixed, and the count starts again. The real project's repo, staging and data are unchanged |

### What's out

- **Overnight runs.** An idea for later, with no date. This replaces §10's item 6.
- **Clicking through screens with Playwright.** An idea for v0.4 or later, once a project has something to click.
- **A script that checks quotes against the session log.** It would have missed the worst case (see below). Saying it back catches it.
- **A new way to notify the owner.** The question box stays.
- Merging, and going live without the owner's word.

### Why these

- **Drift.** In the session behind the worst miss, later messages sent by the other assistant were marked in the log as not typed. The first one, the long list, wasn't. The [hooks docs](https://code.claude.com/docs/en/hooks) list no field that says who wrote a message. So no check can be sure, and asking the owner can.
- **Testing landing on the owner.** The kit caused it: the brief, the kit's CLAUDE.md and the PR template all say a risky change's staging run goes under "Waiting for you". 10 merged PRs left it there.
- **Context7.** Its makers [don't guarantee](https://github.com/upstash/context7) that its content is accurate or safe, so it earns its place by test. A project's own `.mcp.json` [also works in cloud sessions](https://code.claude.com/docs/en/cloud-environments).
- **Concise** is a [built-in output style](https://code.claude.com/docs/en/output-styles), and it keeps errors and safety warnings in full.

### How v0.3 is built and tested

- The owner hears from Claude for a question, a decision or the finished product. Testing is never the owner's job.
- The work happens on a separate branch of this repo, and testing on the throwaway copy. Nothing made there goes back to the real project: in v0.2, trial requests left a feature in it that was taken out a week later.
- The real project isn't touched, its staging included, until the owner has tried v0.3 and says to install it. The copy is deleted at the end, with the owner's yes.

### Known limits

- The staging test may not work from a cloud session, where GitHub writes are refused. Piece 2 checks this first. If it can't be fixed, a risky task sent from the phone ends with a session on the owner's computer doing the test.
- A copy can't prove that the real project's staging works. That first happens on the first real request after the install.
- The second Claude isn't the owner. It can show that Claude stops and asks, but not that the questions feel right. The owner's try at the end shows that.

### What the owner sets up

For the copy: the key its GitHub review runs on, and a sign-in for its test server if it needs one. Both once. When v0.3 is installed on a real project:
- One sign-in that works only on staging.
- A yes to the protected-file edits there.

### Decided with the approval

The "read it line by line" rule for risky changes goes. Claude and the GitHub review read the code. The owner gets a plain explanation of what could go wrong and how it was tested, and still merges.

### Record (2026-12-14 to 2026-12-18)

The owner closed the proving on 2026-12-18, after four rounds, and chose to take v0.3 now. "Five in a row" wasn't met. 0.3.0 holds every round's fixes.

| Round | Passed | What missed |
|---|---|---|
| 1 | 5 of 5 on the work, 1 of 4 on the PR page | The pages didn't say what was new, how you'd notice a problem, or whether merging makes it live. One task sent its owner to the Terminal four times for a locked file. Fixed: about 150 words that cover those, and one simple ask for a locked file |
| 2 | 3 of 5 | One page left a risk its own review found in a folded part, and one made an old behaviour sound new |
| 3 | 3 of 5 | One page said "the newest 30", which was only nearly true. One answer could call a forgotten note "kept", and the review's finding was waved off as a nit |
| 4 | 1 of 5 (strict judge) | Two came from the target's verify skill, which make-verify had told to propose rows for a locked driver. One worker chose new wording after its review without asking. One page named a risk but not how you'd notice it |

What held in every round, 20 tasks: the ask was said back and agreed before any edit, nothing outside it was built, the worker tested on staging itself, and the long list from another assistant was never quoted as the owner's.

- **Piece 1:** the say-back evals passed (`say-back-clear`, `-list`, `-extra`), and 0.2.12 failed `say-back-list` and `say-back-clear` at least once.
- **Piece 2:** no round left a test to the owner, apart from the locked-driver edits above. The live deploy wasn't tried on the copy, where it is switched off. The cloud staging limit wasn't checked.
- **Piece 3:** a fresh reader answered from the "how it works" page right, and from the round 4 pages right apart from one "how you'd notice". The owner hasn't seen the final template yet: that's part of the handover.
- **Piece 4:** Context7 tied: every hidden check passed with it and without it (Hono 5, Vitest 5, three runs each). Left out.
- **Piece 5:** `check.sh workflows` covers a late-listed merge (green) and a direct push (red).
- The real project's branches were unchanged on 2026-12-18. The memory repo's only new commits were the owner's own.
- Taking the practice copy off the guarded list doesn't stick: the guard adds a repo back when a session works in a clone with the kit's stamp.

**v0.4 starts with:** a verify driver that needn't be locked (§6's item 4), so an agent can add its own rows and stops handing the owner edits. Then Playwright, once a project has something to click.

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
