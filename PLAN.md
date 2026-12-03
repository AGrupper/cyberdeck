# cyberdeck: PLAN

Status: approved. §1 and §2 are built and merged (PR #3). §3 is merged (PR #4 and PR #5): the release run on 2026-11-30 kept 7 pieces and cut the two agents, and v0.1.0 is tagged (`cyberdeck--v0.1.0` at faf8a21). §4 Week 1 on the first target repo is done (2026-12-01): steps 0–4 and 6 passed, and step 5 had no correction made twice. §4 Week 2's plan is approved (2026-12-01), and v0.1.1–v0.1.6 are tagged. Steps 0–8 passed (2026-12-02), step 8 early from 2 busy days, so Week 2 is done. Week 3 is done too (2026-12-03): steps 0–5 passed, and step 6 closed on the owner's decision to follow work from the PRs, not a status table. **v0.1 is closed.** §6 is the v0.2 starting list.

cyberdeck turns one Claude Code workflow into files: make one agent trustworthy through verification,
take the human out of the checking, and only then scale up. The workflow comes from Anthropic's own
Claude Code docs and posts. Other engineers' setups are second opinions, marked [2nd].

**Design rules**
- Built-ins first. cyberdeck never wraps or renames `/code-review`, `/simplify`, `/security-review`,
  `/ship`, `/steward`, `/verify`, `/run`, `/goal`, `/loop`, `/batch` or `/init`. Its skills tell the
  agent when to call them.
- **What an agent needs while it works lives in the target repo.** Cloud sessions load no plugins, and
  `~/.claude` doesn't travel to the VM. The plugin only writes and maintains those files.
- Every piece earns its place with a with/without eval (§3), or it's cut.
- The repo is public. No personal names, private project names, internals or emails in committed
  files. CI enforces this.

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
| 5 | Passed, 2026-12-03. One `claude --cloud` task from `main` (5fa38df): trim padded `before`, `list` and `log` dates in ev_recall (Low), with its done check in the ask. The SessionStart hook installed dependencies ("Installed dependencies with `npm ci` in 6s"). The session's report quotes the new test failing on 5 padded cases with the fix stashed, then passing, then the full suite (101 passed) and typecheck clean. It pushed one commit (8af6e92: `src/mcp.ts` +1 −1, its test +26) to its own `claude/` branch, and CI passed on it. It said it skipped `/verify` and `/code-review`, as the ask scoped. Reading its result needed the owner, since a cloud session's report doesn't come back to the local terminal, and its push came about 25 minutes after the start, after a worker restart |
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

