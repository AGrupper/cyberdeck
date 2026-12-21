---
name: setup
description: Set up a repo so a coding agent can work in it safely, prove its own work and hand back a verified PR. Writes or updates the cyberdeck kit (CLAUDE.md sections, permissions, sandbox, hooks including the push guard, PR template, REVIEW.md, escaped-bugs log, stamp). Rerun it to pick up kit updates. Pass "parallel" or "github" to add those groups.
argument-hint: "[parallel] [github]"
disable-model-invocation: true
---

# Set up the repo

Follow [the workflow](../../../../core/workflow.md). This skill builds its first rung: an agent that can check its own work in this repo. What the agent needs while it works goes into the repo itself, because cloud sessions load no plugins.

The kit is in `kit/`, next to this file. `kit/manifest.json` lists every file, where it goes, and its mode:
- **copy** files are tracked in the stamp, so `scripts/kit.sh` can update them later without overwriting the repo's own edits.
- **seed** files are written once, and from then on the repo owns them.
- **merge** files (`CLAUDE.md`, `.claude/settings.json`, and `.github/workflows/claude.yml` in the github group) you merge by hand in steps 3 and 4.

The groups come from the arguments: `$ARGUMENTS`. `core` is always installed. `parallel` (worktree env files, and the install hook for cloud sessions and `claude -w` worktrees) is installed when the arguments name it. `github` adds the GitHub workflows: `@claude` answers, the PR review (layer 2), the PR guards (evidence and test count) and the main alarm. The two that run a model need the `CLAUDE_CODE_OAUTH_TOKEN` secret.

## 1. Read the repo

Find each of these, and note where you found it:

- **Commands**: install, start, test, typecheck, lint, format, deploy. Use the exact commands the repo defines, such as `package.json` scripts, a Makefile or CI steps. Run test, typecheck and lint once each.
- **The one-test command**: the test command with a name filter, such as `npx --no-install vitest run -t` or `node --test --test-isolation=none --test-name-pattern`. Run it through `.claude/hooks/proof.sh` once with a real test name and once with a mistyped one. The mistyped run must exit non-zero. Many runners exit 0 when a filter matches nothing, and `proof.sh` catches the usual "no tests ran" lines. If it still passes, find the runner's own option that makes an empty run fail, or a filter form whose output `proof.sh` reads. Record whether each one exits 0, and how long typecheck takes. The Stop hook runs one fast check. If typecheck and lint each take a few seconds, give it a command that runs both, such as a `check` script, so a lint rule added later by `/cyberdeck:learn` runs every time too. If typecheck takes more than about 30 seconds, look for a faster check.
- **Worktrees out of the test run**: sessions work in their own worktrees under `.claude/worktrees/`, each with a copy of the tests. Plant a failing test at `.claude/worktrees/x/test/x.test.<ext>`, run the test command from the repo root, then delete the folder. If the run picked the test up, add the runner's exclude for `.claude/worktrees/**`, such as vitest's `exclude: [...configDefaults.exclude, ".claude/worktrees/**"]` or jest's `testPathIgnorePatterns`, so a run in the main checkout doesn't also run every worktree's old tests.
- **Staging**: the command that deploys to staging and the address it serves, if the repo has one. Check three things before you write it down, and show the owner what you found:
  - It can't reach live: another server, another database or data branch, and no shared secret that can write live data. If any of those is shared, leave staging out and tell the owner what's missing.
  - The command is its own script, such as `npm run deploy:staging`, so allowing it doesn't also allow the live deploy, and no `ask` rule matches it.
  - A session can sign in by itself with a test account that works only there. If that's missing, it's the one thing the owner sets up, once. Its secret stays out of the repo and out of the chat.
- **Secret files**: gitignored env files (`.env`, `.env.local`, `.dev.vars`), key files, and credentials. Don't open them. Listing their names is enough.
- **High paths**: where a bug becomes a security hole, lost or leaked data, or an outage that's hard to undo. That means auth and secrets handling, payments, code that writes or deletes persisted user data, migrations, and deploy and infra config. The guard files are always High: `.github/`, `.claude/`, the hooks, the settings and the verify driver. Give each one a reason. Keep the list short. An in-memory store, the route table or a module many files import isn't High on that ground alone. If most of the code ends up High, the tiers stop meaning anything, so cut the list back.
- **What's already there**: `CLAUDE.md`, `.claude/`, and `.github/`. Keep what the repo has. Merge into it rather than replacing it. Note a pre-push hook the repo already has, or a `core.hooksPath`: the push guard won't replace it, so pushes stay refused until the owner decides.
- **A formatter and a linter.** If the repo has neither, propose Biome for a JavaScript or TypeScript repo (one tool, fast, recommended rules), or the language's usual pair, with `format` and `lint` scripts and a lint and format check in CI. Add it only with the owner's yes. The first formatting lands as its own format-only commit, listed in `.git-blame-ignore-revs`. Each recommended rule the existing code breaks is fixed in the same PR, or turned off with a reason. With no formatter, pass `--skip .claude/hooks/format-on-edit.sh` to `kit.sh`.

## 2. Plan, and get a yes for edited files

Run, with the groups from the arguments:

```bash
bash "${CLAUDE_SKILL_DIR}/scripts/kit.sh" plan "$PWD" [--with parallel] [--with github] [--skip .claude/hooks/format-on-edit.sh]
```

Show the owner the output. For each file marked `edited` or `removed`, the repo changed it since the kit last wrote it. Show its diff and ask whether to replace it. Never answer for the owner. If you can't ask, because no one is there, leave the file as it is and list it in the report.

Then run `kit.sh apply` with the same groups, plus `--confirm <dest>` for each file the owner said yes to. Apply writes the copy and seed files and refreshes the stamp.

With the parallel group, add `.claude/worktrees/` to the repo's `.gitignore` if it isn't there, because `claude -w` creates its worktrees in that folder. Check that every env file the app needs locally is listed in `.worktreeinclude` and is gitignored. Only files that are both get copied into a new worktree.

## 3. Settings

Start from `kit/settings.json`, plus `kit/settings.parallel.json` for the parallel group. Fill in the placeholders:

- `__TEST__`, `__ONE_TEST__`, `__TYPECHECK__`, `__LINT__`, `__INSTALL__`, `__DEPLOY__`, `__STAGING__`, `__FORMAT__`: the exact commands from step 1. In the Stop hook, `__TYPECHECK__` is the fast check from step 1, which may run lint too. `__FORMAT__` takes a file path as its last argument, for example `npx --no-install biome format --write`. Write `npx --no-install` in every command a hook runs: in a checkout without `node_modules`, a bare `npx` downloads whatever npm package has that name and runs it. `__ONE_TEST__` is the one-test command without the name.
- `__KIT_TAG__`: this plugin's release tag, `cyberdeck--v<version>` with the version from the plugin's `plugin.json`, so the repo installs the release it was set up with and not whatever `main` holds.
- `__PROTECTED__`: the High paths the owner wants an agent never to edit, each in single quotes, such as `'src/auth/*'`. Leave it empty if there are none. The guard files the template already lists stay protected regardless. The hook only sees file tools, so add each protected path to the sandbox `denyWrite` list as well, such as `./src/auth`, or Bash can still write it. Add its worktree copy too, such as `./.claude/worktrees/*/src/auth`: a session started in the main checkout works in a worktree inside it, which `./` doesn't reach. The `*` works on macOS; on Linux the sandbox takes only a trailing `/**`.
- Add a `Read(./<file>)` deny rule and a sandbox `denyRead` entry for each secret file from step 1.
- Remove any line whose command the repo doesn't have. With no formatter, remove the whole `PostToolUse` entry. With no deploy command, remove its `ask` rule. With no safe staging, remove the `__STAGING__` allow rule here and the Staging line in `CLAUDE.md`.
- The `deny` list names the GitHub MCP server's merge, push and file-write tools as `mcp__github__…`. If the repo's sessions reach GitHub through a server with another name, add the same tools under that name.

Merge the result into the repo's `.claude/settings.json` if it has one. Keep every key and rule the repo already has, and add the kit's. The exception is hooks an earlier kit wrote that this kit no longer has: drop any hook entry whose command runs `.claude/hooks/bash-guard.sh`, because the deny rules replace it. Write the merged file to a temporary path, then install it:

```bash
bash "${CLAUDE_SKILL_DIR}/scripts/kit.sh" put "$PWD" .claude/settings.json <temp-file>
```

With the github group, fill `__INSTALL__` in `kit/workflows/claude.yml` the same way, or remove its install step if the repo has no install command. An `@claude` run edits files, so the Stop hook runs the fast check, and that check fails when nothing was installed. Install it with `kit.sh put "$PWD" .github/workflows/claude.yml <temp-file>`. If the repo already has that file, merge into it.

`put` refuses invalid JSON and any leftover `__PLACEHOLDER__`. The kit's sandbox allows local port binding (`sandbox.network.allowLocalBinding`), because test suites that start a server hang without it. Keep that setting. Use `put` rather than editing the file directly, because the protect-paths hook refuses edits to `.claude/settings.json` once it's installed. If step 2 printed `kept` for a file because the settings still named it, run `kit.sh apply` with the same groups once more now, so it retires that file.

## 4. CLAUDE.md

Merge `kit/CLAUDE.md.sections.md` into the repo's `CLAUDE.md`. Create the file if there isn't one.

- Fill every placeholder with what step 1 found, `__STAGING_URL__` included. List the High paths with their reasons in `__HIGH_PATHS__`, and the protected patterns in `__PROTECTED_LIST__`.
- Replace each section an earlier kit wrote with the kit's current one, and delete the earlier kit's sections this kit no longer has: `How a request goes`, `Verifying a change`, `Risk tiers`, `Review rules`, `The PR is the report`, `Learning from misses`, `The owner's part`, `Risk`, `Protected paths`, `Gotchas`, `Non-goals` and the kit's `Commands`. Show the owner what you removed.
- Keep the repo's own sections. Where one already says the same thing as a kit section, keep one copy.
- Add a line only if an agent couldn't learn it by reading the repo. No directory tours, no restating `package.json`.
- The file must stay under 200 lines.
- If a fact in it turns out to be wrong in step 5, fix the fact rather than adding a caveat.

## 5. Check the result

Run each check, and keep its real output for the report:

1. `wc -l CLAUDE.md` is under 200, and the file has no `__` placeholders left.
2. The test command written in `CLAUDE.md` runs and exits 0.
3. Each hook is registered: `jq '.hooks | map_values(length)' .claude/settings.json`. The core group gives `PreToolUse`, `PostToolUse` and `Stop`, and parallel adds `SessionStart`. Tell the owner they can run `/hooks` to see them.
4. The protect-paths hook refuses a guard file. Pipe it a fake edit:
   `echo '{"tool_input":{"file_path":"'"$PWD"'/.claude/settings.json"}}' | CLAUDE_PROJECT_DIR="$PWD" .claude/hooks/protect-paths.sh '.claude/settings.json'`
   The output must contain `"permissionDecision": "deny"`.
5. The Stop check passes on the clean repo: `CLAUDE_PROJECT_DIR="$PWD" .claude/hooks/stop-check.sh <typecheck command> < /dev/null; echo $?` prints 0.
6. The push guard is in place: `CLAUDE_PROJECT_DIR="$PWD" .claude/hooks/push-guard.sh < /dev/null` installs it, and `cmp .claude/hooks/pre-push.sh "$(git rev-parse --git-path hooks)/pre-push"` exits 0. The deny rules are in: `jq -e '.permissions.deny | index("Bash(git push --force*)")' .claude/settings.json` exits 0, and `grep -c bash-guard .claude/settings.json` prints 0.
7. The one-test command with a mistyped name exits non-zero.
8. A failing test planted under `.claude/worktrees/x/` isn't run by the test command. Delete it afterwards.

New hooks and permission rules take effect in the next session. Don't try to prove them live in this one.

## 6. Build the proof

A new repo gets its proof set up now, not later. If the repo has no `.claude/skills/verify/SKILL.md`, build it with Claude Code's built-in `/verify`: a skill there that starts the app, drives each main route with one bad input, and reports what it saw, ending with `commit <sha> clean` or `commit <sha> failed`. Run it once on the current code and show it catching a broken route before you trust it. If the repo already has one, say so and skip this step.

Then write `docs/how-it-works.md`, if the repo has no such page: the whole project on about one page, for an owner who doesn't read code and wants to explain it to someone else. What it's for, its main parts in everyday words, what happens step by step when someone uses it, and what protects it. No file names, no setup steps, no code. Check every sentence against the code first.

## 7. Report

Give the owner a table of claim → evidence → confidence, one row per step 5 check, then:

- Files written, files kept, and any edited files still waiting for a yes.
- The High paths and protected paths, so the owner can correct them.
- Next steps: start a new session so the hooks load. After a week of real use, run `/fewer-permission-prompts` to pre-allow the safe commands the agent actually runs. Run `/sandbox` to look at the sandbox settings.

Commit the kit files on a branch and open a PR when the owner asks. The guard files are protected, so this is a cyberdeck session's job, with the owner's yes.

With the github group, tell the owner that the PR guards fail red from the start. Setting the repository variable `CYBERDECK_GUARDS` to `observe` makes them only warn and stay green, for an owner who wants to watch them on real PRs first. With no GitHub rule on the default branch, a red check warns but can't stop a merge, so the owner looks before merging. The main alarm emails about any commit that lands on the default branch without a merged PR.

**The hard stop on GitHub, where it's free.** GitHub Free gives a public repo the full feature set, rulesets included. A private repo needs a paid plan for them ([GitHub's plans](https://docs.github.com/en/get-started/learning-about-github/githubs-plans)).
- **Public repo:** offer the owner two rulesets with nobody on their bypass list. One is on the default branch: a PR is required, and force-pushes and deletion are blocked. The other is on all tags: updates, force-pushes and deletion are blocked. The kit's deny rules refuse `gh api` writes to refs and merges, and a ruleset is the owner's to set, so the owner runs these, with their OK:

  ```bash
  gh api repos/<owner>/<repo>/rulesets --input - <<'EOF'
  {"name": "cyberdeck: default branch", "target": "branch", "enforcement": "active", "bypass_actors": [],
   "conditions": {"ref_name": {"include": ["~DEFAULT_BRANCH"], "exclude": []}},
   "rules": [{"type": "deletion"}, {"type": "non_fast_forward"},
     {"type": "pull_request", "parameters": {"required_approving_review_count": 0, "dismiss_stale_reviews_on_push": false,
       "require_code_owner_review": false, "require_last_push_approval": false, "required_review_thread_resolution": false}}]}
  EOF
  ```

  ```bash
  gh api repos/<owner>/<repo>/rulesets --input - <<'EOF'
  {"name": "cyberdeck: tags", "target": "tag", "enforcement": "active", "bypass_actors": [],
   "conditions": {"ref_name": {"include": ["~ALL"], "exclude": []}},
   "rules": [{"type": "deletion"}, {"type": "non_fast_forward"}, {"type": "update", "parameters": {"update_allows_fetch_and_merge": false}}]}
  EOF
  ```

  Then `gh api repos/<owner>/<repo>/rules/branches/<default branch>` lists the rules in force.
- **Private repo on GitHub Free:** there is no GitHub-side stop. The hard stop is the kit's deny rules, the pre-push hook and the main alarm. The first two refuse a slip before it leaves the machine, and the alarm reports anything that lands. Say so in the report, so the owner knows a push from outside Claude Code isn't checked.

## Gotchas

- The PR review and the PR guards run on `pull_request_target`, so GitHub reads them from the default branch only: they start working once they're merged there, and a scratch base branch can't test them. In a public repo GitHub blocks that event by default since 2026-12-02. Allow it in Settings → Actions → Policies, or those checks never run.
- Matching in the protect-paths hook ignores case, and `*` also matches `/`. So `'src/auth*'` covers `src/auth.ts` and everything under `src/auth/`.
- The sandbox `denyWrite` list makes a Bash write to a guard file fail until the owner allows that one command. That's by design, so `kit.sh` writes to those files may ask for permission.
- A `Read(...)` deny also blocks `cat` and other file commands Claude can recognize, but not every indirect read. The sandbox `denyRead` entry covers Bash at the OS level.
- The push guard stops a slip by a cooperative agent, not a hostile one. `.git/hooks` and `.git/config` are protected so the agent can't remove it. In a Bash call that mentions git or gh, the Bash hook allows only git, gh, cd and commands that print or read (echo, grep, cat, jq), and git push, git commit and gh writes take only plain words. It refuses `--no-verify`, `git -c` and other git global options, and code built at run time anywhere. A refused command gets a hint: rewrite it plainly, or run the other part in its own call.
- The sandbox allows `github.com` and `api.github.com`, so a push and `gh` run inside it. Without that, Claude has to rerun them outside the sandbox.
