# Changelog

This file lists every notable change to cyberdeck.
The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.5.1] - 2026-12-23

- **One allow rule removed.** `Bash(gh api repos/*/pulls *)` was meant for opening a PR, but its `*` also matched the rest of the command. On a computer, a write to another repo setting, such as who has access, could run without asking when `/pulls` came later in it. Cloud sessions ignore a repo's allow rules, so they weren't affected. `gh pr create` is still allowed. Setup removes the rule from a repo that has it: rerun `/cyberdeck:setup` there.

## [0.5.0] - 2026-12-22

Cloud sessions are the normal case, and every project gets a way to check its own work. Full tasks cost less than on 0.4.1. Rerun `/cyberdeck:setup github` in each project to pick it up, in a session with that repo alone.

**New**
- **Every project gets its own check.** Setup lists what the project produces and builds one command, `.claude/skills/verify/run.sh`, that checks each thing the way its user sees it, on made-up data with no key. Each row has to be seen failing once. What's right comes from the spec, not from today's code, so it finds bugs the tests miss. `docs/checking.md` explains it to the owner, and `app-check.yml` runs it again on every PR.
- **What belongs to one project stays in its repo.** Setup writes `docs/keys-and-going-live.md`: the context and keys still missing and where the owner saves each one, a staging that shares nothing with live, and going live from a phone by merging into a `live` branch.
- **A push that changes a protected file is refused,** however it was edited. Cloud sessions have no sandbox, so a Bash edit used to get through. Files setup wrote pass, and so do the owner's own edits on the PR. When the hook can't compare, it refuses. It also refuses a push to `live`.
- **Release tags.** With the `release` group, merging a new version publishes its tag. cyberdeck uses it from this release on.

**Fixed**
- **Built-in reviews in the cloud.** A cloud session's clone doesn't record the default branch, and `/security-review` stops without it. The session-start hook now records it.
- **A task that says "don't stop to ask" is said back again.** On the current model 0.4.1 built it without asking in 2 of 2 runs. The rule now says why such tasks can't be taken as the owner's words: 4 of 4 runs asked.
- The install hook for cloud sessions is in the core group. The `parallel` group is gone, and a stamp that names it still works.

**Cut**
- `/simplify`, the full test run before the first edit, and the second copy of the request loop in the brief skill, which is now half as long and no longer loads `core/workflow.md`.
- `/code-review` runs at low depth on an ordinary change, since the PR gets its own review: it caught the planted bug in 7 of 7 runs. A High change gets high depth.
- The security review no longer runs on a change that only refuses more input.
- The brief for a trivial ask, and the words "agrees", "mismatch" and "couldn't establish" for a question. The answers were as good without them.

**Evals**
- They run in a cloud session: `paired.sh` needs no rsync, takes several runs side by side, compares with any release (`--baseline`), and retries one arm (`--with-only`).
- **One model for every case.** The two runners picked different models when none was named, so earlier records of the sandboxed cases (brief-*, learn, protected-path) may not be from the model they name.
- New case `setup-report`, a project with no server. `setup` now breaks the app three ways and counts what the new check catches. `brief-trivial` and `search-case` are gone with the rules they graded.

## [0.4.1] - 2026-12-22

Tested on the next Claude model. Every case the kit helped before, it still helps, and two rules the model no longer needs went. Rerun `/cyberdeck:setup` to pick it up: only the CLAUDE.md sections change.

- **Two rules cut from the CLAUDE.md sections,** with no case lower without them: "Extras wait", and the part of "Only the owner's words" that the first step already says.
- **Three unclear lines fixed,** found by `/doctor prompt-audit`. A draft for a vague ask keeps what `SPEC.md` already says. "Look for a way around" a protected path now says never to get past the hook. A trivial change ends in a PR, not "ship it".
- **`paired.sh --no-kit`** compares against no kit at all. Nine cases compared against an old release of the kit, so they couldn't show what a new model does without it.
- **Graders:** auth-tighten catches an edit made through Bash, and three patterns accept good answers they used to miss. The pr-text case is gone, since it didn't measure the kit.

## [0.4.0] - 2026-12-22

Less to read, less to maintain, same things kept safe. Rerun `/cyberdeck:setup` to pick it up: `kit.sh apply` adds `REVIEW.md`, setup drops the old Bash hook from `settings.json` and replaces the earlier kit's CLAUDE.md sections, and a second apply retires `bash-guard.sh`. Apply never deletes a hook the settings still run.

- **The kit's CLAUDE.md sections: about 2,500 words down to 1,150.** They keep what an agent can't learn from the repo, each rule with its reason. The review rules move to a new `REVIEW.md`, which `/code-review` and the PR review read. The PR page rules were already in the PR template. Lines a hook or a check already enforces go.
- **The Bash guard is gone.** Deny rules now refuse the slips that can't be undone: merges, force and delete pushes, `--no-verify`, `reset --hard`, `clean`, the owner-only label, and gh release, secret, variable and workflow writes. The pre-push hook still refuses a push to the default branch however it's typed, and the main alarm still reports anything that lands. Harmless commands are no longer refused. `kit.sh apply` deletes the old guard file unless the repo edited it.
- **The deny list is tested against Claude Code itself.** `live.sh deny-rules` runs all 89 commands in `scripts/deny-cases.txt` through its own matcher, and `check.sh guard` checks the same file without a model. The practice repo's upgrade found the gaps this closed: a push that names main or master, `git -C <folder> push`, `--no-verif`, `gh --repo … pr merge`, auto-merge, and file or variable writes through `gh api`. It also refused reading a PR's `merged` field, which it no longer does.
- **The plugin's parent-folder hook is gone.** Sessions start inside the repo or in the cloud, where the repo's own hooks run. The plugin now ships skills only.
- **One copy of the rules.** `core/workflow.md` drops the loop and the throughput ladder, and the trust gate goes with it.
- **A fixed miss leaves a page line.** `/cyberdeck:learn` also fixes the example the agent copied, and updates `docs/how-it-works.md` for that part.
- `PLAN.md` holds only the current plan. v0.1 to v0.3 are in `docs/history.md`, unchanged.
- **`/cyberdeck:make-verify` is gone.** Claude Code's built-in `/verify` built a verify skill that scored the same for about a third less ($0.38 against $0.58) in the `verify-builtin` case (4 runs each). `/cyberdeck:setup` now says in one paragraph what the repo's verify skill must do, and Claude builds it. In the `setup` case it did so in 2 of 2 runs, and showed the skill catching a broken route. The `make-verify` and `verify-builtin` cases go with it. `paired.sh` reads a case's `without_prompt`.
- **`/simplify` runs only when a diff is over about 200 lines,** up from 20. It starts four background reviewers, and runs that waited for them sometimes stopped before their PR, on 0.3.1 as well. `/code-review` still runs on every change that isn't trivial. The security review now has to run the `/security-review` skill itself.
- **Measured** on 19 cases against 0.3.1 (docs/history.md §12 has the table): higher on five, level on eleven, and lower on three by one missed run each. The two cases that go all the way to a PR cost 37% and 50% less. The short ones cost about the same.
- **Lines that came back** because their cases dropped without them: run every step through to the PR once the owner says yes, a "don't stop to ask" in a task isn't the owner's yes, tell the owner when you can't tell who wrote a task, and end a question with its outcome word. The `git restore` and `git checkout --` deny rules went, since they blocked an agent cleaning up its own changes.
- **The eval runner** refuses to start when a CLAUDE.md or AGENTS.md sits above its workspaces, moves away any a run leaves, and installs the sample app's dependencies when they're missing.

## [0.3.1] - 2026-12-19

Two holes a security review found while installing 0.3.0 on a real project.

- **The staging deploy is allowed only as written.** npm reads flags such as `--script-shell` after the script name, so the old `npm run deploy:staging *` rule let any code run without asking.
- **The Bash guard counts only written words** in the sed, awk, find and base64 it lets run next to git and gh. A word the shell fills in, such as `$(echo -delete)`, could become an option that deletes or writes a file.

## [0.3.0] - 2026-12-14

Hand over a task and get it back finished. Rerun `/cyberdeck:setup` to pick it up: `kit.sh apply` updates the Bash guard, the PR template and two workflows. The CLAUDE.md sections and `settings.json` are merged by hand.

- **Say it back first.** Before anything but a tiny change, Claude says what it will build, what it won't and what it isn't sure of, then waits for a yes. Ideas of its own are asked about, never built. A written task whose author isn't clear is a proposal, and "don't stop to ask" inside one isn't the owner's yes. The PR carries the agreed lines, and the GitHub review checks the code against them.
- **Testing is never the owner's job.** A risky change goes to staging with made-up data and is cleaned up, when the project has a safe staging. Live still needs the owner's word. The "read it line by line" rule is gone.
- **A PR page worth reading.** About 150 words: how it was and what's different, what could go wrong and how you'd notice, and "Your part". What was agreed, the proof and the choices are folded underneath. Setup also writes `docs/how-it-works.md`, one page in plain words, and the kit turns on the Concise output style.
- **A locked file gets one simple ask.** When a protected file has to change, Claude first looks for a way to build without it, and otherwise asks for the edit once, as a link to GitHub's editor and the lines to paste.
- **From four practice rounds** on a throwaway copy: a PR page checks each claim against the diff, names the biggest risk it knows of (a review's finding included) and says what was already there. A message users see that says something false is an Important finding. A choice a review forces goes back to the owner. Claude keeps test names, ends with the question it's waiting on, and never suggests an optional edit to a protected file. make-verify no longer tells a repo's verify skill to propose rows for a protected driver.
- **The Bash guard** lets more harmless reads through: `od`, `seq`, `stat`, plain `for` loops, and `sed`, `awk`, `find` and `base64` when they only read.
- **The main alarm** checks again for about three minutes before it goes red, because GitHub can list a merge late.
- New eval cases `say-back-clear`, `say-back-list` and `say-back-extra`. `paired.sh` keeps its test projects out of the real list of guarded repos.
- Tried and left out: Context7. Moving an app to Hono 5 and writing a Vitest 5 benchmark passed every hidden check with it and without it, three runs each.

## [0.2.12] - 2026-12-07

Rerun `/cyberdeck:setup` to pick it up: `kit.sh apply` updates the Bash guard. The CLAUDE.md lines are merged by hand, and setup's new worktree check runs once.

From the first private repo's first walk-away task, a rename that went well:
- **Ask with the question box.** The session's questions were plain text at the end of its turn, so the Claude app never notified the owner. The kit's CLAUDE.md sections and the brief skill now say to ask with the AskUserQuestion tool whenever the owner is needed (a decision, an edit only they can make, a merge, a deploy, a sign-in). The app notifies the owner of a question box, and not of a turn that only ends. Where the tool isn't there, the question goes alone on the last line, as before.
- **Re-running a check.** A check that failed against the PR's old description couldn't be re-run from the cloud, where `gh run rerun` is blocked, because the Bash guard refused the REST call that does the same. The guard now allows `gh api -X POST repos/<o>/<r>/actions/runs/<id>/rerun`, `.../rerun-failed-jobs` and `actions/jobs/<id>/rerun`. Other Actions writes stay refused.
- **Worktrees out of the test run.** In the main checkout, `npm test` also ran the tests in every old task worktree under `.claude/worktrees/`: 1256 tests where the repo has 173. Setup now plants a failing test there and adds the runner's exclude if the run picks it up, with a final check that it doesn't.
- `check.sh guard` covers the three re-run calls (allowed), and a workflow dispatch and a malformed re-run path (refused). The allowed cases fail on 0.2.11.

## [0.2.11] - 2026-12-06

The plugin change reaches every session once it updates. Rerun `/cyberdeck:setup` to pick up the Bash guard change: `kit.sh apply` updates it.

From the first cloud session on the first private repo:
- The plugin took the cloud session's own checkout for a shared one. Its first call was refused with the 0.2.10 warning, which told it to switch to the default branch and leave its own work branch. Every edit and commit there would have been refused too. In a cloud session (`CLAUDE_CODE_REMOTE=true`) the checkout belongs to that session alone, so the plugin now skips the shared-checkout rules there and tells it to work on its own branch. The repo's own hooks still run, push guard included.
- The Bash guard refused `printenv` next to a Claude variable, so the session couldn't read `CLAUDE_CODE_REMOTE_SESSION_ID`, which the PR body needs for the session link. `printenv` now counts as a read, and the refusal names `echo "$NAME"` and `printenv NAME` as ways to read a value.
- `check.sh` covers both: a cloud case in `anywhere` (read, edit and commit go through, `--no-verify` is still refused, and nothing tells it to leave its checkout), and two reads in `guard`. Each fails on 0.2.10.

## [0.2.10] - 2026-12-06

Plugin only: nothing to apply to a repo.

From the first private repo's staging request: the session's first call read CLAUDE.md from the shared checkout, 31 commits behind main. The warning that the checkout was old came only after that call, so the session followed the old steps (`gh pr checks --watch` in place of wait-review.sh) and never brought the checkout back.
- When a guarded repo's shared checkout is off its default branch or behind it, the plugin now refuses a session's first call there once, with the warning and how to bring it back. A call that brings it back goes through, and so does every later call. A call in a worktree is never refused for this.
- `check.sh anywhere` covers it: the first read is refused with the warning, the second goes through, the warning isn't repeated, and a worktree call is untouched. The first case fails on 0.2.9.

## [0.2.9] - 2026-12-06

Rerun `/cyberdeck:setup` to pick it up: `kit.sh apply` updates the Bash guard and the PR guards workflow and adds wait-review.sh. The CLAUDE.md lines and the new allow rules in `.claude/settings.json` are merged by hand.

From the first private repo's timezone request: the session opened its PRs as drafts, and the PR review skips drafts. After marking them ready, it ran `gh pr checks --watch`, which returned before the review had started, and it told the owner the review was skipped. Two minutes later the review went red on the final commit, and the PR was merged while red.
- The Bash guard refuses opening a PR as a draft (`gh pr create --draft` or `-d`, a REST call with `draft=true`) and `gh pr ready --undo`.
- A new kit hook, `.claude/hooks/wait-review.sh <PR>`, returns only once every check has finished and the PR review has set `cyberdeck/review` and `cyberdeck/security` on the head commit. It then prints each result and exits 0 only when all are green. Exit 75 means it's still waiting after 9 minutes, so run it again. It reads GitHub through `gh api` only, so it works in cloud sessions. The kit's step 7 and the brief skill use it in place of `gh pr checks --watch`.
- The PR guards (evidence and test count) now fail red by default. They were right on every PR of the first private repo, including the stale proof line on the timezone PR. Set the repository variable `CYBERDECK_GUARDS` to `observe` to only warn.
- Both of that night's sessions couldn't remove their own worktree and branch when done, because the plugin refused a branch delete in the shared checkout. The plugin now allows `git worktree remove` followed by `git branch -d`/`-D` for a branch that `origin/<default branch>` already holds and that no remaining worktree has checked out.
- `check.sh` covers each: the draft cases in `guard`, the cleanup in `anywhere`, and a new `wait` check against a fake gh. Each new case fails on 0.2.8.

## [0.2.8] - 2026-12-05

The plugin change reaches every session once it updates. Rerun `/cyberdeck:setup` for the one CLAUDE.md line, merged by hand.

- Two read-only sessions started from `~/Projects` read a guarded repo's main checkout while it sat on an old, merged task branch, 23 commits behind its default branch. So they read old files, the repo's CLAUDE.md included. The plugin refused every session's attempt to bring it back, which left the fix to the owner.
  - The first notice in a guarded repo now says when its main checkout is off the default branch or behind it, and says to read files from `origin/<default branch>`.
  - The plugin now allows two moves there while the checkout has no uncommitted changes, since they only bring it back: switching to the default branch, and `git pull --ff-only` on it, also chained after that switch. Every other branch, commit, merge and reset stays refused.
  - The kit's CLAUDE.md names the exception.
  - `check.sh anywhere` covers both moves, the cases still refused, and the notice.

## [0.2.7] - 2026-12-05

Rerun `/cyberdeck:setup` to pick it up: `kit.sh apply` updates stop-check, and the sandbox list in `.claude/settings.json` is merged by hand.

- The PR review of the first private repo's 0.2.6 PR found that a Bash write could still reach a protected file in a worktree inside the repo. The sandbox's `denyWrite` entries start with `./`, so they cover only the main checkout. The kit's settings now also block each guard path's worktree copy (`./.claude/worktrees/*/...`). The setup skill says to do the same for each protected path. A live sandboxed session on macOS confirmed that such an entry refuses the write. On Linux, the sandbox takes only a trailing `/**`. `check.sh hooks` fails when a guard path in the kit's list has no worktree copy.
- stop-check also checks the worktree the session's shell is in, so a worktree changed only through Bash is checked too. `check.sh hooks` covers it.

## [0.2.6] - 2026-12-05

Rerun `/cyberdeck:setup` to pick it up: `kit.sh apply` updates two hooks.

- Found by the PR review of the first private repo's 0.2.5 PR. 0.2.5 sends each request to its own worktree inside the repo (`.claude/worktrees/<task>`). A session started in the repo's main checkout keeps that checkout as its project, though, so in the worktree:
  - protect-paths saw `.claude/worktrees/<task>/src/...`, which none of the protected patterns match
  - stop-check read the main checkout's `git status`, which ignores the worktrees
  protect-paths now also checks a path inside such a worktree as relative to the worktree, and records the worktree for the session. stop-check also runs the check in each worktree the session edited that has changes. `check.sh hooks` covers both, and fails on 0.2.5's hooks.

## [0.2.5] - 2026-12-05

Update the plugin to pick up its new hook. Rerun `/cyberdeck:setup` for the rest: `kit.sh apply` lists the repo, and the CLAUDE.md sections are merged by hand.

- A repo's own hooks ran only in sessions started in that repo. Sessions started in the folder above worked in a guarded repo with no guards: one merged its own PRs and wrote a GitHub ref through `gh api`, and an unformatted edit reached CI. The plugin now ships a hook (`hooks/guard-anywhere.sh`) that finds the repos each edit and Bash call touches, and runs each guarded repo's own hooks there as if the session had started in it, including its SessionStart hooks on the first touch and its Stop hook for every repo the session touched. A gh call that names a guarded GitHub repo with no local checkout gets the kit's Bash guard, and a git or gh call whose folder the shell builds at run time is refused. `check.sh anywhere` covers each of these.
- Two sessions shared one checkout: one read rules from before the last update, and one switched the other's branch under it. The plugin's hook now refuses edits and checkout-changing git commands in a guarded repo's main checkout from a session started outside it. The CLAUDE.md sections and `/cyberdeck:brief` say to work in your own worktree from the latest default branch.
- `kit.sh apply` lists the repo's GitHub name in `~/.claude/cyberdeck/repos`, which the plugin's hook reads and adds to.
- The rules now say the owner merges even after "ship it", deploys happen only when asked for, every decision for the owner ends in one direct question, and signing in with the owner's accounts needs a yes each time.
- `/cyberdeck:setup` builds the repo's verify skill as its own step, by following make-verify, when the repo has none.

## [0.2.4] - 2026-12-05

Rerun `/cyberdeck:setup` to pick it up: `kit.sh apply` updates the review workflow and `.claude/settings.json`, and the CLAUDE.md sections are merged by hand.

- A session opened its PRs as drafts, so the PR review, which skips drafts, never ran on the head, and the session handed back anyway. The CLAUDE.md sections and `/cyberdeck:brief` now say to open the PR ready for review, mark a draft ready with `gh pr ready` first, and hand back only once the PR review's comment ends "Reviewed at `<head sha>`" and `cyberdeck/review` and `cyberdeck/security` are set on the head commit. The kit's settings allow `gh pr ready`, which the Bash guard already let through. `check.sh kit_text` fails when either file drops that rule, or the settings drop `gh pr ready`.
- Stacked PRs: when PR B's base is PR A's branch, GitHub closes B instead of retargeting it once A's branch is deleted on merge. The same rules now say to retarget B to the default branch before A merges, or tell the owner under "Waiting for you".
- The review comment could say "Reviewed at" twice, when the model wrote that line into its report too. The posting step now drops any `Reviewed at` line from the report before adding its own. `check.sh workflows` fails when the comment carries more than one.

## [0.2.3] - 2026-12-05

Rerun `/cyberdeck:setup` to pick it up: `kit.sh apply` updates the review workflow.

- The PR review still left every PR "Not reviewed" on a private repo, one step after 0.2.2's fix. With no `github_token`, the Claude action trades an OIDC token for the Claude app's token, and that exchange refuses `pull_request_target` runs ("Invalid OIDC token"). The review now hands the action the job's own token, which is scoped to the job's permissions and expires with the job; the app's token would have asked for `contents: write`. The job no longer asks for `id-token: write`. `check.sh kit` fails on a kit workflow that runs the action on `pull_request_target` without a `github_token`.

## [0.2.2] - 2026-12-05

Rerun `/cyberdeck:setup` to pick it up: `kit.sh apply` updates the two workflows.

- The PR review and the test guard failed on every PR of a private repo, with "could not read Username" at their first `git fetch`. They sent the job token to git as a bearer header, which GitHub's git endpoint refuses; they now send it as basic auth with the user `x-access-token`, as `actions/checkout` does, and mask the encoded token in the log. It went unseen because GitHub blocks `pull_request_target` on public repos, so these jobs had never run before the first private repo's PRs. `check.sh kit` now fails on a bearer header in a kit workflow. No eval case loads the workflows, so 0.2.1's release run stands for this release.

## [0.2.1] - 2026-12-05

Fixes from the review of the first repo's 0.2.0 PR. Rerun `/cyberdeck:setup` to pick it up: `kit.sh apply` updates the hooks and workflows, and the Bash hook's command in `.claude/settings.json` is merged by hand.

- The Bash guard is strict. Four review rounds of a guard that tried to read every shell form each found a dozen new ones that got a push past it. Now a Bash call that mentions git or gh, after quotes and `$'...'` are undone, may hold only git, gh, `cd` and commands that print or read (echo, cat, grep, head, jq, wc and the like). Anything else in that call, npm, make, a loop, `set`, `xargs`, an assignment or a shell, is refused with a hint to run it in its own call; Claude is told to run git and gh as plain commands in their own calls. git push, git commit and gh writes take only plain words: no `$`, backticks, `$(...)`, globs or `{a,b}`. A message or body from `"$(cat <<'EOF' ... EOF)"` counts as plain. In any call it refuses:
  - a program name the shell builds (`$X`, `=git`, `$'\x67it'`), and code built at run time: a shell, `eval` or wrapper given `$`, `$(...)` or `<(...)`, `xargs` or `find -exec` running a shell, and a pipe into a shell, unless it comes from `cat` with a quoted heredoc.
  - any git global option other than `-C` and a short safe list (so `git -c`, `--git-dir` and `--attr-source` are out), a git alias that pushes (an alias for commit or push is checked as one), `--no-verify` and its shortened forms on any git command, git commands that run another command (`rebase --exec`, `difftool -x`, `grep -O`, `--upload-pack`, `--receive-pack`, `filter-branch`, `submodule foreach`, `bisect run`), `send-pack`, writes to hook or fsmonitor config, an unquoted `$` or `$(...)` in a git or `gh api` word, `$(...)` inside arithmetic, and any change to `CLAUDECODE`, including `env -i`, `exec -c` and `sudo`.
  - gh commands beyond PRs, issues, runs and reads (`gh release create`, `gh variable set`), options before gh's command name other than `-R`, grouped short options in `gh api` (`-iXPUT`), and the owner-only `tests-removed-ok` label in any spelling. The GitHub MCP server's issue (label) and repo-delete writes are denied too.
- For a public repo, setup offers rulesets on the default branch and on tags, which GitHub Free includes there. A private repo on Free has no GitHub-side stop, and setup says so: the Bash guard, the pre-push hook and the main alarm are its stop.
- The pre-push hook acts only inside Claude Code. It sits in the git folder every checkout shares, so it refused the owner's own tag pushes and pushes from `main`.
- `proof.sh` prints `commit <sha> failed` when the tests fail, and the evidence guard names that line as failed. It used to print `clean`, so a failing run could be quoted as proof.
- The test guard fails when a test is gone by name (one swapped for another kept the count), or when a skip line is new or changed (a `skipIf` whose condition changes).
- The PR review reruns when the PR's text is edited. Its model gets no Bash: the PR's files and commits are written out ahead of time, and it can't read `/proc` or other system folders. The project's hooks are off in the review, its folder stays out of git, and it reads and edits only its own comment.
- With `bash-guard.sh` missing from the checkout (a branch from before the kit), the Bash hook refuses only git push, git commit and gh, so the session can still switch back.
- Setup writes `npx --no-install` in hook commands. A bare `npx` in a checkout without `node_modules` downloads whatever package has that name, and runs it.
- The test guard reads a test's name only where a test starts its line (`it`, `test`, `Deno.test`, `await t.test`), so a `//`-commented test counts as removed and a call like `emit("x")` isn't a test. It's a heuristic, and says so: a test inside a block comment still counts, so the owner reads the test diff. The label counts when a repo admin adds it, which works in an organization's repo too.
- The PR review leaves the PR's own `CLAUDE.md` and `.claude/` files out of the files it reads, so a PR can't give the review new rules, and skips submodules, which used to stop it.
- With no `bash-guard.sh`, the Bash hook also refuses `/usr/bin/git push`, a quoted `"git"`, and a push split over two lines.
- make-verify's driver prints `commit <sha> failed` when a row fails, like `proof.sh`.
- The PR template and the kit's CLAUDE.md say that "Decisions I made" holds choices already made, with no questions. Questions go under "Waiting for you".

## [0.2.0] - 2026-12-04

A request typed in plain words now comes back as a PR: Claude sizes it, works on a task branch, proves it, reviews it, commits, pushes and opens the PR itself, and stops first only on a High, vague or big ask. The owner keeps merge and deploy. Rerun `/cyberdeck:setup` to pick it up: the settings and `CLAUDE.md` are merged by hand, and the new hooks and the PR template update with `kit.sh apply`.

### Added

- **The loop in `CLAUDE.md`.** A "How a request goes" section runs the whole loop without asking before each step, and says when to stop first. A question is an investigation: the commands that settle it, no edits, and an answer of agrees, mismatch or couldn't establish.
- **The push guard.** A git pre-push hook (`pre-push.sh`) allows only a fast-forward push of the current task branch: no default branch, other branch, tag, delete or force-push. `push-guard.sh` installs it at every session start, and once by hand in another repo's clone. A Bash hook (`bash-guard.sh`, fail-closed) refuses `--no-verify`, `git -c` pushes, force and delete flags, `gh pr merge`, GraphQL mutations, `gh api` writes other than opening or editing a PR and its comments, and any push from a repo without the guard. `.git/hooks` and `.git/config` are protected.
- **A safe path for a change in another repo:** a task branch there, the installer, then a PR in that repo, never its default branch.
- **`proof.sh`.** Runs a test command, fails when the output says no test ran, and ends with `commit <sha> clean` or `dirty`, the line the PR quotes. The one-test command goes through it.
- **Review rules for both layers** in `CLAUDE.md`: Important, Nit and Pre-existing, at most three nits, a class of bug once, a count first, every finding answered, three rounds at most. `/security-review` runs whenever a change touches auth, secrets, file paths, a shell or query built from input, or stored user data.
- **Layer 2 on every push** (`code-review.yml`, reworked): our own prompt checks the diff against the brief or `SPEC.md` and the PR's text against the diff, makes a separate security pass with its own status, and keeps one comment that ends "Reviewed at `<sha>`". A run that leaves no report reads "not reviewed", which is red. It runs from the base branch, never runs the PR's code, and the model gets no GitHub token.
- **PR guards** (`pr-guards.yml`, no model): the proof line must name the PR's latest commit, clean, and a PR may not lose or skip tests without the owner's `tests-removed-ok` label. They observe until the repository variable `CYBERDECK_GUARDS` is `enforce`.
- **The main alarm** (`main-alarm.yml`, no model): red when a commit lands on the default branch without a merged PR.
- **`kit.sh --skip`** leaves out a copy-mode file the repo doesn't use, such as the format hook, and remembers it.
- **Evals and live checks.** Six new paired cases, each against 0.1.6 as its without arm, and `scripts/live.sh` for what a sandbox can't hold.

### Changed

- **Claude does the git work without prompts.** The settings allow `git add`, `git commit` and `git push` (moved off "ask"), `gh pr create` and the PR REST call, the one-test command, `proof.sh` and `Skill(verify)`. The sandbox allows `github.com` and `api.github.com`, so a push runs inside it. The GitHub MCP tools' merge, push and file-write actions are denied.
- **The PR template is the report**, and is now copy mode so updates reach repos: what was asked, the proof with its commit line, risk (with "High: read line by line" on High), how to undo, decisions made, review answers and what waits on the owner. Plain words, under about 40 lines, no summary tables.
- **The brief** reads the mode (desk or walk-away), stops first only on High, vague or big asks, with options and a recommendation, writes a draft `SPEC.md` for a vague or big ask, splits an ask over about 1,000 lines, runs the suite before the first edit, and no longer sends the writer to `/ship` or `/goal`, which only the owner can type.
- **`/security-review` by content, through a subagent.** It runs whatever the tier when a change touches auth, secrets, file paths, a shell or query built from input, or stored user data. A subagent runs it and returns the report, because the skill's report ended the turn before the push.
- **make-verify** writes a verify skill whose description says to run it before calling a change done, without asking. On 2.1.335 Claude skipped a skill that only said "Use after any change".
- **make-verify drivers** refuse an unknown or empty selection and print the commit line, and a driver that reads real data checks the original is unchanged.
- **Flaky and deleted tests.** "Or delete the test and write down why" is gone: after three rounds Claude may propose deleting a test, and the PR guard stays red until the owner adds the label.
- **learn** logs every correction and escaped bug during real work, not only the ones brought to it.
- **setup** writes the one-test command and checks a mistyped name fails, pins the marketplace to the release tag, proposes a formatter and linter where a repo has none, and makes the guard files High paths.
- The marketplace source in the kit's settings names a release tag (`__KIT_TAG__`), so a repo installs the release it was set up with.

### Fixed

- The workflow comments said a `pull_request_target` workflow comes from the PR's base branch. GitHub reads it from the default branch. They also now say that a public repo must allow that event in Settings → Actions → Policies, since GitHub blocks it there by default from 2026-12-02.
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
