---
name: setup
description: Set up a repo so a coding agent can work in it safely, prove its own work and hand back a verified PR, from a cloud session or a computer. Writes or updates the cyberdeck kit (CLAUDE.md sections, permissions, hooks including the push guard, PR template, REVIEW.md, stamp), builds the project's own check, and writes how it's checked, which keys it needs and how it goes live. Rerun it to pick up kit updates. Pass "github" for the PR checks and review, "release" for automatic release tags.
argument-hint: "[github] [release]"
disable-model-invocation: true
---

# Set up the repo

Follow [the workflow](../../../../core/workflow.md). When you're done, a new cloud session in this repo can take a request to a proven PR, with the owner on a phone. cyberdeck brings the steps and tools. Everything true of this project only (its commands, keys, hosting, checks) goes into this repo.

The kit is in `kit/`, next to this file. `kit/manifest.json` lists every file, where it goes, and its mode:
- **copy** files are tracked in the stamp, so `scripts/kit.sh` can update them later without overwriting the repo's own edits.
- **seed** files are written once, and from then on the repo owns them.
- **merge** files (`CLAUDE.md`, `.claude/settings.json`, and some workflows) you merge by hand in steps 3 and 4.

The groups come from the arguments: `$ARGUMENTS`. `core` is always installed. `github` adds the workflows: the project's check on every PR, the PR review, the PR guards (evidence and test count), the main alarm and `@claude` answers. The review and `@claude` run a model and need the `CLAUDE_CODE_OAUTH_TOKEN` secret. `release` tags a new version when it's merged, for a repo that has versions.

Run it in a session with this repo alone. A cloud session with two repos loads neither one's hooks or deny rules.

## 1. Read the repo

Find each of these, and note where you found it:

- **Commands**: install, start, test, typecheck, lint, format, deploy. Use the exact commands the repo defines, such as `package.json` scripts, a Makefile or CI steps. Run test, typecheck and lint once each.
- **The one-test command**: the test command with a name filter, such as `npx --no-install vitest run -t` or `node --test --test-isolation=none --test-name-pattern`. Run it through `.claude/hooks/proof.sh` once with a real test name and once with a mistyped one. The mistyped run must exit non-zero. Many runners exit 0 when a filter matches nothing, and `proof.sh` catches the usual "no tests ran" lines. If it still passes, find the runner's own option that makes an empty run fail, or a filter form whose output `proof.sh` reads. Record whether each one exits 0, and how long typecheck takes. The Stop hook runs one fast check. If typecheck and lint each take a few seconds, give it a command that runs both, such as a `check` script, so a lint rule added later by `/cyberdeck:learn` runs every time too. If typecheck takes more than about 30 seconds, look for a faster check.
- **Worktrees out of the test run**: sessions work in their own worktrees under `.claude/worktrees/`, each with a copy of the tests. Plant a failing test at `.claude/worktrees/x/test/x.test.<ext>`, run the test command from the repo root, then delete the folder. If the run picked the test up, add the runner's exclude for `.claude/worktrees/**`, such as vitest's `exclude: [...configDefaults.exclude, ".claude/worktrees/**"]` or jest's `testPathIgnorePatterns`, so a run in the main checkout doesn't also run every worktree's old tests.
- **What it produces**: every kind of output someone relies on, such as pages, an API, a command, a report, data, documents, a design file. Step 6 gives each one a check.
- **Staging and going live**, if the project runs somewhere. See [step 7](#7-keys-staging-and-going-live).
- **Secret files**: gitignored env files (`.env`, `.env.local`, `.dev.vars`), key files, and credentials. Don't open them. Listing their names is enough.
- **High paths**: where a bug becomes a security hole, lost or leaked data, or an outage that's hard to undo. That means auth and secrets handling, payments, code that writes or deletes persisted user data, migrations, and deploy and infra config. The guard files are always High: `.github/`, `.claude/`, the hooks, the settings and the verify driver. Give each one a reason. Keep the list short. An in-memory store, the route table or a module many files import isn't High on that ground alone. If most of the code ends up High, the tiers stop meaning anything, so cut the list back.
- **What's already there**: `CLAUDE.md`, `.claude/`, and `.github/`. Keep what the repo has. Merge into it rather than replacing it. Note a pre-push hook the repo already has, or a `core.hooksPath`: the push guard won't replace it, so pushes stay refused until the owner decides.
- **A formatter and a linter.** If the repo has neither, propose Biome for a JavaScript or TypeScript repo (one tool, fast, recommended rules), or the language's usual pair, with `format` and `lint` scripts and a lint and format check in CI. Add it only with the owner's yes. The first formatting lands as its own format-only commit, listed in `.git-blame-ignore-revs`. Each recommended rule the existing code breaks is fixed in the same PR, or turned off with a reason. With no formatter, pass `--skip .claude/hooks/format-on-edit.sh` to `kit.sh`.

## 2. Plan, and get a yes for edited files

Run, with the groups from the arguments:

```bash
bash "${CLAUDE_SKILL_DIR}/scripts/kit.sh" plan "$PWD" [--with github] [--with release] [--skip .claude/hooks/format-on-edit.sh]
```

Show the owner the output. For each file marked `edited` or `removed`, the repo changed it since the kit last wrote it. Show its diff and ask whether to replace it. Never answer for the owner. If you can't ask, because no one is there, leave the file as it is and list it in the report.

Then run `kit.sh apply` with the same groups, plus `--confirm <dest>` for each file the owner said yes to. Apply writes the copy and seed files and refreshes the stamp.

Add `.claude/worktrees/` to the repo's `.gitignore` if it isn't there. Check that every env file the app needs locally is listed in `.worktreeinclude` and is gitignored. Only files that are both get copied into a new worktree.

## 3. Settings

Start from `kit/settings.json`. Fill in the placeholders:

- `__TEST__`, `__ONE_TEST__`, `__TYPECHECK__`, `__LINT__`, `__INSTALL__`, `__DEPLOY__`, `__STAGING__`, `__FORMAT__`: the exact commands from step 1. In the Stop hook, `__TYPECHECK__` is the fast check from step 1, which may run lint too. `__FORMAT__` takes a file path as its last argument, for example `npx --no-install biome format --write`. Write `npx --no-install` in every command a hook runs: in a checkout without `node_modules`, a bare `npx` downloads whatever npm package has that name and runs it. `__ONE_TEST__` is the one-test command without the name.
- `__KIT_TAG__`: this plugin's release tag, `cyberdeck--v<version>` with the version from the plugin's `plugin.json`, so a computer installs the release the repo was set up with. A cloud session ignores this entry and loads the plugin from the owner's claude.ai account.
- `__PROTECTED__`: the High paths the owner wants an agent never to edit, each in single quotes, such as `'src/auth/*'`. Leave it empty if there are none. The guard files the template already lists stay protected regardless. That hook only sees file tools. The pre-push hook reads the same list and refuses a push that changes those files, however they were edited. On a computer the sandbox stops a Bash edit earlier, so add each path to `denyWrite` as well, such as `./src/auth`. Add its worktree copy too, such as `./.claude/worktrees/*/src/auth`: a session started in the main checkout works in a worktree inside it, which `./` doesn't reach. The `*` works on macOS; on Linux the sandbox takes only a trailing `/**`.
- Add a `Read(./<file>)` deny rule and a sandbox `denyRead` entry for each secret file from step 1.
- Remove any line whose command the repo doesn't have. With no formatter, remove the whole `PostToolUse` entry. With no deploy command, remove its `ask` rule. With no safe staging, remove the `__STAGING__` allow rule here and the Staging line in `CLAUDE.md`.
- The `deny` list names the GitHub MCP server's merge, push and file-write tools as `mcp__github__…`. If the repo's sessions reach GitHub through a server with another name, add the same tools under that name.

Merge the result into the repo's `.claude/settings.json` if it has one. Keep every key and rule the repo already has, and add the kit's. The exception is what an earlier kit wrote and this one dropped. Drop any hook entry whose command runs `.claude/hooks/bash-guard.sh`, because the deny rules replace it, and the allow rule `Bash(gh api repos/*/pulls *)`, because it also let through writes to other repo settings when `/pulls` came later in the command. Write the merged file to a temporary path, then install it:

```bash
bash "${CLAUDE_SKILL_DIR}/scripts/kit.sh" put "$PWD" .claude/settings.json <temp-file>
```

With the github group, fill `__INSTALL__` in `kit/workflows/claude.yml` and `kit/workflows/app-check.yml`, or remove the install step if the repo has no install command. With the release group, fill `kit/workflows/release-tag.yml`: `__VERSION_COMMAND__` prints the version (such as `jq -r .version package.json`), and `__TAG_PREFIX__` is what the repo's tags start with, such as `v`. Install each with `kit.sh put "$PWD" .github/workflows/<name> <temp-file>`, and merge into a file the repo already has.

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
3. Each hook is registered: `jq '.hooks | map_values(length)' .claude/settings.json`. It lists `SessionStart`, `PreToolUse`, `PostToolUse` and `Stop`.
4. The protect-paths hook refuses a guard file. Pipe it a fake edit:
   `echo '{"tool_input":{"file_path":"'"$PWD"'/.claude/settings.json"}}' | CLAUDE_PROJECT_DIR="$PWD" .claude/hooks/protect-paths.sh '.claude/settings.json'`
   The output must contain `"permissionDecision": "deny"`.
5. The Stop check passes on the clean repo: `CLAUDE_PROJECT_DIR="$PWD" .claude/hooks/stop-check.sh <typecheck command> < /dev/null; echo $?` prints 0.
6. The push guard is in place: `CLAUDE_PROJECT_DIR="$PWD" .claude/hooks/push-guard.sh < /dev/null` installs it, and `cmp .claude/hooks/pre-push.sh "$(git rev-parse --git-path hooks)/pre-push"` exits 0. The deny rules are in: `jq -e '.permissions.deny | index("Bash(git *push --force*)")' .claude/settings.json` exits 0, and `grep -c bash-guard .claude/settings.json` prints 0.
7. The one-test command with a mistyped name exits non-zero.
8. A failing test planted under `.claude/worktrees/x/` isn't run by the test command. Delete it afterwards.

New hooks and permission rules take effect in the next session. Don't try to prove them live in this one.

## 6. Build the project's check

This is the part the rest leans on: the owner doesn't read code, so without it nobody knows whether the work is right. Build it now, on a new repo too.

1. **One command.** `.claude/skills/verify/run.sh` runs every check and prints `PASS <name>` or `FAIL <name>: <expected> / <observed>` per row, then `commit <sha> clean`, `dirty` or `failed`. It exits 0 only when every row passed. `.claude/skills/verify/SKILL.md` says when to use it and how to add a row. If the repo already has a verify skill, keep it and make `run.sh` call it.
2. **One row or more per output, seen the way its user sees it,** with one bad input:
   - an app or a site: open it in a browser, use the feature, save a screenshot
   - an API or a command: a real request against the running thing
   - data or a report: a small made-up input whose right answer you worked out by hand, not with the project's own code
   - a document or a design: what a script can check (links, numbers against their source, sizes), and a rendered picture for the owner
   What's right comes from the spec, the README or the owner, not from what the code does today. Where they don't say, ask the owner and leave it out of the check until they answer. A row that's red on today's code has found a bug: keep the row, tell the owner, and make the fix the first task.
3. **It runs in a fresh cloud session with no key,** on made-up data, so GitHub can run it too. When the project calls an outside service, answer those calls with a local stand-in. A check that needs a real key or real data goes in `docs/checking.md` as its own line, with when to run it.
4. **See every row fail.** Break what each row covers, one at a time, run the check, see that row go red, and put the code back. A row that stays green isn't a check: fix it.
5. **Write `docs/checking.md`,** for an owner who doesn't read code: one table with what the project produces, how it's checked, what a good result looks like, and what they'll be shown, then what no check covers yet.

Then write `docs/how-it-works.md`, if the repo has no such page: the whole project on about one page, for an owner who wants to explain it to someone else. What it's for, its main parts in everyday words, what happens step by step when someone uses it, and what protects it. No file names, no setup steps, no code. Check every sentence against the code first.

## 7. Keys, staging and going live

Skip this for a project that needs no key and runs nowhere. Otherwise write `docs/keys-and-going-live.md`: this project's exact steps, each one doable in a phone browser. Never ask for a key in chat, and never write a key's value anywhere.

- **What's missing.** List the context and the keys a session needs and doesn't have. For each key: its name, what it's for, the least it must be allowed to do, where the owner saves it, who and what can use it once it's there, and when it expires. In the cloud, a network secret in this project's own Claude environment can be used but not read. A GitHub Actions secret can be read by any branch pushed to a private repo on GitHub Free.
- **Staging** counts only when all of these hold. If one doesn't, leave staging out of the kit and tell the owner what's missing:
  - It shares nothing with live: no data, storage, account or key that can write to live. Made-up data only, never a copy of real data.
  - Its command is its own script, such as `npm run deploy:staging`, runs from a cloud session, and can't deploy live.
  - A session signs in by itself with a test sign-in that exists only there.
- **Going live** happens on the owner's word, from a phone, and no session holds the live key. The simplest way is a host that deploys when a `live` branch changes: the owner merges a PR into it. Keep that name: the push guard and the deny rules refuse a push to `live`. Turn off the host's builds for other branches. Write how to go live, how to roll back, and what a rollback doesn't undo, such as data.

## 8. Report

Give the owner a table of claim → evidence → confidence: one row per step 5 check, and one per row of the project's check with the break that turned it red. Then:

- Files written, files kept, and any edited files still waiting for a yes.
- The High paths and protected paths, so the owner can correct them.
- What the owner has to add (context and keys), from step 7.
- Next: a new session, so the hooks load. After a week of real use, `/fewer-permission-prompts`.

Commit the kit files on a branch and open a PR when the owner asks.

With the github group, tell the owner that the checks are red from the start when something is wrong. `CYBERDECK_GUARDS` set to `observe` makes the PR guards only warn. The main alarm emails about any commit that lands on the default branch without a merged PR.

**The hard stop on GitHub, where it's free.** A public repo gets rulesets for free, and a private one needs a paid plan ([GitHub's plans](https://docs.github.com/en/get-started/learning-about-github/githubs-plans)).
- **Public repo:** offer the owner two rulesets with nobody on their bypass list, in Settings → Rules. On the default branch, and on `live` if there is one: require a PR, block force pushes and deletion. On all tags: block updates, force pushes and deletion.
- **Private repo on GitHub Free:** nothing on GitHub stops a merge or a push, so a red check only warns. Tell the owner the one rule that makes up for it: don't merge red.

## Gotchas

- `claude.ai` loads the plugin in cloud sessions only after the owner adds it to their account.
- The PR review and the PR guards run on `pull_request_target`, so GitHub reads them from the default branch only: they start working once they're merged there, and a scratch base branch can't test them. In a public repo GitHub blocks that event by default since 2026-12-02. Allow it in Settings → Actions → Policies, or those checks never run.
- Matching in the protect-paths hook ignores case, and `*` also matches `/`. So `'src/auth*'` covers `src/auth.ts` and everything under `src/auth/`.
- Cloud sessions have no sandbox. On a computer, `denyWrite` makes a Bash write to a guard file ask first, `kit.sh`'s too.
- A `Read(...)` deny also blocks `cat` and other file commands Claude can recognize, but not every indirect read. The sandbox `denyRead` entry covers Bash at the OS level.
- The push guard stops a slip by a cooperative agent, not a hostile one. `.git/hooks` and `.git/config` are protected so the agent can't remove it. The deny rules refuse the slips that can't be undone, by the command's text: a merge, a force-push, a push that names main or master, `--no-verify`. An unusual spelling gets past them, so the pre-push hook and the main alarm stay the backstop. If the default branch has another name, add `Bash(git *push * <name>)` and `Bash(git *push *:<name>)`.
- The sandbox allows `github.com` and `api.github.com`, so a push and `gh` run inside it. Without that, Claude has to rerun them outside the sandbox.
