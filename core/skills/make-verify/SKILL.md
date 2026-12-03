---
name: make-verify
description: Build this repo's verify skill, so an agent can prove a change works by running the app rather than trusting tests or the compiler. Writes .claude/skills/verify/ with a driver script, a feature list and a report format, then runs it five times before handing over.
disable-model-invocation: true
---

# Build the repo's verify skill

Follow [the workflow](../../workflow.md), step 5 of the loop. This skill writes the tool for that step. The result lives in the repo at `.claude/skills/verify/`, so every session can use it, cloud sessions included. Typing `/verify` in the repo runs it in place of the built-in `/verify`.

## What it builds

    .claude/skills/verify/
      SKILL.md              launch and ready check, how to drive, teardown, report format, Gotchas
      scripts/drive.<ext>   starts the app, drives every listed feature, tears down, prints one row per feature
      references/features.md  feature → how to drive it → the observable result that proves it

[references/feature-example.md](references/feature-example.md) shows a finished example for a small HTTP API.

## 1. Learn how the app runs

- Find the start command, the port or other entry point, the env it needs, and a signal that it's ready, such as a health route, a log line or an open port.
- If the built-in `/run` or `/verify` already knows how to launch this app, use what they do as the starting point. Don't wrap them or rename them.
- Start the app once by hand, check that it's ready, then stop it. Record anything that surprised you. Those notes become the Gotchas.

## 2. List the features

Pick the 3 to 7 features a user would notice breaking. Take them from the routes, the CLI, the UI, `SPEC.md` and the README. For each one, write down:

- **How to drive it**: the exact request, command or input.
- **The proof**: an observable result the driver can check mechanically, such as a status code, a field value, an output line or a file. "It didn't crash" isn't proof.
- **One bad input**, and the result it should give.

Write the list to `references/features.md` as a table, in the shape of the example.

## 3. Write the driver

One script in `scripts/`, in whatever the repo already uses (bash with `curl`, node, python). It must:

1. Pick a free port, or use one nothing else uses, and start the app in the background, with its output going to a log file.
2. Wait for the ready signal, with a timeout. If the app never becomes ready, print the log's tail and exit non-zero.
3. Drive each feature and its bad input, checking the proof exactly. Exercise flows that span requests, like create → change → read back, not just single calls.
4. Print one row per feature: `PASS <feature>` or `FAIL <feature>: <what was expected> / <what was observed>`.
5. Tear down on every exit path, using `trap ... EXIT` or its equivalent. Kill the whole process group, and make sure the port is free afterwards.
6. Exit 0 only if every row passed. Accept feature names as arguments, so one feature can be run on its own. An unknown feature name, or a selection that leaves nothing to run, is an error: print the known names and exit non-zero, never a green run of zero rows.
7. Print `commit <sha> clean` as its last line, or `commit <sha> dirty` when the working tree has changes (`git status --porcelain` isn't empty). The PR quotes that line as its evidence, and CI checks it names the PR's latest commit.

Each run must start from a known state. Never depend on what an earlier run left behind.

If the app reads real data, the driver works on a throwaway copy and never writes to the original. When the original is versioned, such as a git repo or a database with a version or checksum, the driver records the original's version before the run and fails if it changed afterwards. It refuses to write anywhere but its own copy.

## 4. Write the skill

`.claude/skills/verify/SKILL.md` needs:

- Frontmatter with a `description` that starts "Use after any change a user could see…", and `allowed-tools` that pre-allows the driver, for example `Bash(${CLAUDE_SKILL_DIR}/scripts/drive.sh *)`. Don't set `disable-model-invocation`: Claude starts this skill itself after a change, and the kit's settings allow `Skill(verify)`.
- How to run the driver, both for all features and for one, and how to read its output.
- What to do for a changed flow the driver doesn't cover yet. Drive it by hand the same way, then add it to the feature list and the driver.
- Teardown, and how to check that nothing is left running.
- The report format: a table of claim → evidence → confidence, using the driver's real output as the evidence.
- A `## Gotchas` section, made from what surprised you in steps 1 and 5.

## 5. Prove it before handing over

Run each of these, and keep the real output:

1. **Five runs, one verdict.** Run the driver five times in a row. All five must give the same rows and the same exit code. If they don't, find the cause and fix the driver or the app, then run five again. Never add retries or sleeps to make the runs agree.
2. **Nothing left behind.** After each run, nothing is listening on the app's port, for example `lsof -nP -iTCP:<port> -sTCP:LISTEN` prints nothing, and no app process is still running.
3. **It catches a break.** Pick a feature whose row passes. Break it on purpose, and put the file back byte for byte, even when it already had uncommitted changes:
   1. Save `git diff` to a scratch file, and copy the app file aside, for example `cp src/x.ts "$TMPDIR/x.ts.before"`.
   2. Make a small edit that breaks the feature. Run the driver. Only that feature's row may say `FAIL`, every other row must still say `PASS`, and the exit code must be non-zero. Otherwise the break doesn't count: pick another.
   3. Restore the file from the copy (`cp "$TMPDIR/x.ts.before" src/x.ts`). Never use `git checkout -- <file>` or `git restore`, which throw away uncommitted work.
   4. Confirm `git diff` is byte-identical to the saved one (`cmp`), then run once more and confirm every row is as before.
4. **Unknown names fail.** Run the driver with a feature name that doesn't exist. It must exit non-zero.

A row that fails on the unchanged app is a finding, not a driver bug. Confirm it by hand, report it to the owner, and keep the row as it is. Never loosen a check so that it passes. The five runs then have to agree on that row's `FAIL`.

If one of these keeps failing after three rounds of fixes, stop and report what you saw.

## 6. Report

Give a table of claim → evidence → confidence for the four checks in step 5, the feature list, and how to run it: `/verify`, or the driver directly.

## Gotchas

- A driver that only checks status codes misses most real bugs. Check the values in the body, and read data back after you write it.
- Background processes started without their own process group survive `kill $pid`. Use `set -m`, `setsid`, or kill the process group.
- Under a sandbox, `pgrep` and `ps` may be blocked, and `lsof` may see only processes started by the same command. Check teardown from a separate command: the port must refuse a new connection, for example `curl` fails to connect.
- Claude Code asks before each write under `.claude/`, even when edits are auto-accepted. Write the skill in place at `.claude/skills/verify/`, and let the owner approve those writes. Don't build it somewhere else and copy it over.
