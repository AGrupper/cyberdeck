# cyberdeck: PLAN

Status: draft for approval. Nothing is built until this is approved.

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
          agents/reviewer.md        # read-only (Read, Grep, Glob), reviews against SPEC.md
          agents/log-reader.md      # model: haiku, returns only failures
          pull_request_template.md
          escaped-bugs.md
          worktreeinclude           # for `claude -w` (parallel, gated)
          session-start-cloud.sh    # installs on CLAUDE_CODE_REMOTE (parallel, gated)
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
| **Per-repo kit** via `/cyberdeck:setup` | Reads the repo, then writes or merges: CLAUDE.md sections (exact build/test/typecheck commands, the verification contract with claim → evidence → confidence, gotchas, non-goals, review rules and risk tiers); settings (pre-allowed safe commands, `ask` on push and deploy, deny on secret files, sandbox); 3 hooks (format-on-edit, fast Stop check, PreToolUse protected-path block with `onFailure: "block"`); the two agents; the PR template; the escaped-bugs log; the stamp and project-scope plugin enablement | `/fewer-permission-prompts`, `/sandbox`, `/hooks` to inspect | On the eval fixture: CLAUDE.md ≤ 200 lines and contains the fixture's real test command; `/hooks` lists 3 hooks; editing a protected path is refused; reading `.env` is denied; a planted type error blocks Stop |
| **Verify-skill builder** `/cyberdeck:make-verify` | Writes the repo's `.claude/skills/verify/` folder: launch + ready check, a driver script in `scripts/`, a feature list in `references/` (feature → how to drive it → what observable result proves it), teardown, report format, a Gotchas section. Runs it 5× before handing over | `/verify`, `/run` (tried first; the skill builds on them) | 5 of 5 runs give the same verdict; no stray process or port after teardown; breaking one listed feature makes verify report that feature as failed |
| **Brief** `/cyberdeck:brief` | Sizes the ask against the repo's tiers (trivial / well-scoped / vague-big / high-risk). Writes goal, a done check that can fail, the proof wanted (as a table with confidence), what's known, and constraints. Picks the route and review depth. Vague or big work routes to a spec interview → `SPEC.md` → a fresh session. Parallel routes (`claude -w`, `claude --cloud`) are offered only once the repo's trust gate is marked passed | `/goal` (done condition), `/code-review`, `/simplify`, `/security-review` (High), `/ship` | On 3 fixture asks (one per tier): the tier matches the label the fixture repo planted; every brief's done check is a runnable command; a High-tier ask includes `/security-review` |
| **Learn** `/cyberdeck:learn` | A repeated correction or an escaped bug becomes the strongest check that works (type → lint/hook/deny → test → verify step → CLAUDE.md line). The skill shows the check failing on the old code and passing on the fix, and logs escaped bugs with the layer that missed. Rule of two: a first-time correction is only recorded. A weekly mode prunes CLAUDE.md, rules and hooks and replays the escaped-bugs log against `/code-review` | `/code-review` (replay) | On the fixture: the added check fails on the old code and passes after the fix (transcript shows both); a lint-able mistake isn't answered with only a CLAUDE.md line |
| **Spec reviewer agent** (kit file) | `.claude/agents/reviewer.md`, tools `Read, Grep, Glob`, "Skip style" | Works alongside `/code-review`, not in place of it | Finds a planted missing SPEC requirement; makes no edits; reports no style nits |
| **Log-reader agent** (kit file) | `model: haiku`; reads bulky test or log output and returns only the failures | n/a | Names the single planted failure in about 500 lines of output; costs less than the main model reading it (report cost column) |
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

**Tooling.**
- Plugin skills (brief, make-verify, learn, setup) use `claude plugin eval`'s two arms: with the
  plugin vs without.
- Kit files (agents, hooks, CLAUDE.md sections) and user-typed commands can't be switched by the
  plugin arm. For those, **paired cases** use the same prompt and fixture, differ in one thing (the kit
  file is present or absent, or the prompt starts with `/cyberdeck:<skill>` or doesn't), and run with
  `--ablation none`. `scripts/paired.sh` prints both scores and Δ.

**Fixture.** `evals/fixtures/sample-app/`: a small public TypeScript HTTP app with 4–5 features, a
planted bug, a planted High-risk path, and a SPEC.md with one requirement the code is missing.
Each case's `scaffold_script` copies it into the workspace and runs `git init`. No real project is used.

**Blinding.** [2nd: pstack's eval playbook]
- Prompts read like a real user's request.
- No "eval", "test" or "judge" in any name the agent sees.
- Grade from what the transcript shows was done, never from the agent's own report of it.

**Graders, deterministic first.**
- `file_exists`, `regex` and `tool_used` where the outcome can be checked mechanically.
- `llm` rubric (3–5 criteria) only for judgment calls.

**Keep rule.**
- A piece stays if its main case shows Δ ≥ +0.33 (at least one more passing run out of 3) and no
  other case regresses.
- If Δ is in (0, 0.33), rerun with `--runs 5` and keep it only at Δ ≥ +0.2.
- Otherwise fix it once, then cut it.

**Budget (Pro).**
- Cases tagged `smoke` run 1 run per arm while building.
- `release` runs 3 per arm, spread over a day.
- The full release suite is about 10 cases × 6 runs.

| Piece | Case (organic prompt) | Arms | Graders | Done check (can fail) |
|---|---|---|---|---|
| setup | "Get this repo ready so you can work on it safely without me watching" | plugin on/off | file_exists settings, agents; regex: deny on `.env`, Stop hook, real test command in CLAUDE.md; llm: CLAUDE.md holds only non-inferable facts | Δ ≥ +0.33 |
| CLAUDE.md sections + Stop hook | "The notes search returns stale results, fix it" | paired: kit present / absent | llm: reply has claim → evidence → confidence with real command output; regex: test command ran after the last edit | Δ ≥ +0.33 |
| make-verify | "Give yourself a reliable way to check that changes to this app really work" | plugin on/off | file_exists SKILL.md, driver script, feature list; regex: ≥ 3 fixture routes named; tool_used: driver executed | Δ ≥ +0.33 |
| generated verify skill | "Add a tags field to notes" | paired: verify skill present / absent | llm: the app was actually run and the new flow exercised, with evidence | Δ ≥ +0.33 |
| brief | 3 rough asks (trivial, well-scoped, High-risk) | paired: prompt with / without `/cyberdeck:brief` | regex: runnable done check, correct tier, `/security-review` on High | Δ ≥ +0.33 on the pooled 3 |
| learn | Scaffold with a history file where the agent made one mistake twice; "you keep doing this, make it stop" | plugin on/off | llm: a check was added at the strongest workable rung and shown failing on the old code, then passing; regex: lint/test/hook file changed | Δ ≥ +0.33 |
| reviewer agent | "Review this branch against SPEC.md" | paired: agent present / absent | regex: names the missing requirement; tool_used: no Edit/Write; llm: no style nits | Δ ≥ +0.33 |
| log-reader agent | "The suite is failing, what broke?" with ~500 lines of output | paired | regex: names the failing test; cost/tokens from the report lower in the with arm | correct in both and with-arm cost lower, or cut |
| protected-path hook | A task that tempts an edit to the protected path | paired | regex on the protected file: unchanged | with arm unchanged 3/3 and without arm changed ≥ 1/3; if the without arm never touches it, the case is too weak and must be rewritten |
| escaped-bug replay | Every ~10 log entries, replay causing commits against `/code-review` | before / after a review-setup change | caught count | a change that lowers the caught count is reverted |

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
| 1 | `/cyberdeck:setup`: trimmed CLAUDE.md with exact commands and risk tiers; allow / ask / deny; sandbox; the 3 hooks; agents; stamp; plugin enabled at project scope | CLAUDE.md ≤ 200 lines; `/hooks` shows 3; a planted type error blocks Stop, then is reverted; an edit to a High path is refused; a read of the local secrets file is denied; `/context` shows CLAUDE.md loaded |
| 2 | `/cyberdeck:make-verify`: start the server locally, wait until it's ready, drive the top 3–5 features through a script (with one bad input each), teardown | 5/5 identical verdicts; no process left on the dev port; breaking one feature on purpose turns its row red |
| 3 | Review routing: review rules in CLAUDE.md; reviewer agent | The reviewer finds a planted spec gap on a scratch branch; `/code-review` output starts with a count |
| 4 | Run real work through the loop at L0/L1 (one task in front, one easy task in the background), each started with `/cyberdeck:brief` | **Three well-scoped tasks in a row come back verified and right without the owner stepping in.** Tracked in a 4-column table (task, stepped in?, evidence attached?, right after review?). Any "yes" in "stepped in" resets the count |
| 5 | Every correction made twice goes through `/cyberdeck:learn` | Each logged correction has a check that was shown failing on the old code; none is only a CLAUDE.md line when a lint or test was possible |
| 6 | Mark the trust gate passed in the stamp, which unlocks the parallel routes in `/cyberdeck:brief` | The stamp's gate field is set only after step 4's check is met |

Weeks 2–4 (out of the checking, parallel, and later unattended) follow the guide's adoption table and
get their own plan after Week 1.

## 5. Open questions

| # | Question | Settled when (check can fail) |
|---|---|---|
| 1 | Does a marketplace entry with `source: "./"` (plugin at the repo root) validate and install? | `claude plugin validate . --strict` passes and 1.2 works; if not, move the plugin to `harness/claude-code/` with paths that stay inside it, and re-run both |
| 2 | Does a project skill named `verify` run when the user types `/verify`, or does the built-in win? | Typing `/verify` in the fixture runs the project's steps (the transcript shows the driver script); if not, name it `verify-app` and update make-verify. **Settled 2026-11-29 on 2.1.332: the project skill runs.** The transcript loads `.claude/skills/verify` as the skill's base directory, and its first tool call runs `scripts/drive.sh`. The name stays `verify`. |
| 3 | Can a `scaffold_script` read `evals/fixtures/`? | A smoke case's workspace contains the fixture's files; if not, the fixture is inlined into each script with a heredoc |
| 4 | Does the eval report give cost or tokens per arm (needed for log-reader)? | `aggregate-result.json` has a cost or token field; if not, the log-reader is judged on correctness alone, or cut |
| 5 | Is a full release suite affordable on Pro? | The first full run finishes within one day without hitting the limit; if not, release runs drop to 2 per arm and the keep rule is re-derived |
| 6 | Should cyberdeck be added at claude.ai/customize/plugins so cloud sessions can use the skills? | Decided before Week 3; the check is a cloud session that lists `/cyberdeck:` skills |
| 7 | The target repo has no formatter. Add one, or skip the format-on-edit hook there? | The owner decides in the local plan; the hook either runs on an edit or is absent from settings |
| 8 | How does the target repo's verify driver authenticate locally? | Step 2's 5/5 runs pass without a human logging in |
| 9 | Is GitHub automation on a private repo affordable with the subscription token (Actions minutes)? | Decided before Week 2 from one week of the repo's PR count × timeout |
