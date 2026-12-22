---
name: learn
description: Turn a repeated correction or an escaped bug into the strongest check that works (a type, a lint rule, a hook or deny rule, a test, a verify step, and only last a CLAUDE.md line), and show the check failing on the old code and passing on the fix. Use when the owner says "you keep doing this", when a bug got past review, or weekly with "weekly" to prune the checks and replay escaped bugs.
argument-hint: "<what went wrong> | weekly"
---

# Learn from a miss

Follow [the workflow](../../workflow.md) and its [quality ladder](../../workflow.md#quality-ladder). A fixed miss leaves two things behind: a check, so it can't come back, and a line in `docs/how-it-works.md`, so the next agent and the owner know how that part works.

What happened: `$ARGUMENTS`

If that's `weekly`, skip to [Weekly](#weekly). Otherwise, start at step 1.

The log is `docs/escaped-bugs.md`. If it's missing, create it with the three tables that `/cyberdeck:setup` seeds: Escaped bugs, Corrections seen once, and Corrections turned into checks.

Every miss during real work gets its row, not only the ones the owner brings here. When the owner corrects you mid-task, or a bug turns up that got past every check, add the row in that session, with the layer that should have caught it and what you didn't have in front of you. Then this skill decides the check.

## 1. Name the miss

Write one sentence saying what the agent did wrong, and point to one real example: a `file:line`, a commit, or a quote from the session. If you can't point to an example, ask for one.

Then find what the agent copied. Agents extend the patterns they read, so a mistake often has a source: an old example, a suppressed lint rule, a second way to do the same thing. Name the file it most likely followed. Fixing that source is part of step 5.

Decide which kind of miss it is:
- An **escaped bug** got past every check and was found later. It always gets a check and a log row.
- A **correction** is the owner fixing the agent's behavior.

## 2. Apply the rule of two to corrections

Look for the correction in "Corrections seen once".

- **Not there, and the owner didn't say it's happened before**: add a row, tell the owner it's recorded, and stop.
- **Already there, or the owner says it's a repeat** ("again", "you keep…"): go on to step 3, and move the row to "Corrections turned into checks" when you're done.

## 3. Pick the strongest rung that works

Go down this list and stop at the first rung that can catch the mistake mechanically:

1. **Make it impossible**: a type, a narrower API, or deleting the second way to do it.
2. **Lint, compiler or hook**: a lint rule (built in, or a small custom one), a stricter compiler flag, a hook, or a permission deny rule.
3. **A test** that fails when the mistake is present.
4. **A verify step**: a row in the check that `.claude/skills/verify/run.sh` runs, and its line in `docs/checking.md`.
5. **A `CLAUDE.md` line**, only when nothing above can express the rule.

For each rung above the one you pick, write one line on why it can't catch this mistake. A mistake a linter can see never ends as only a `CLAUDE.md` line.

## 4. Red: show it failing on the old code

Make the check, then run it against code that still has the mistake. That's the code from the example if it's still there. Otherwise, check out the causing commit in a scratch worktree (`git worktree add <tmp> <commit>`). The check must fail, and the failure must name the mistake. Keep the command and its output.

If the check passes on the old code, it doesn't catch the mistake. Change the check, not the code.

## 5. Green: fix it, and show it passing

Fix every instance the check found, not just the example, and the source the agent copied. Run the check again, and keep the passing output. Then run the repo's test command, to confirm nothing else broke.

Update `docs/how-it-works.md` where it covers this part: how it's meant to be used, in plain words, and the trap the miss fell into. Add the part if the page doesn't cover it yet. Keep it to a few lines.

## 6. Make it run every time

The check has to run without anyone remembering it. Put it in the lint or test command that CI and the Stop hook already run, or in `.claude/settings.json` for a hook or deny rule. Hooks and settings are protected paths, so the owner has to approve that edit. Give them the exact change to make.

## 7. Log and report

Add the row to the right table in `docs/escaped-bugs.md`. For an escaped bug, record the layer that should have caught it and what the model didn't have in front of it.

Report as a table of claim → evidence → confidence. It needs these rows: the check fails on the old code (with the output), the check passes after the fix (with the output), the full tests still pass, the check runs every time (say where it's wired in), and the `docs/how-it-works.md` lines that changed.

## Weekly

1. **Prune `CLAUDE.md`.** Run `/doctor prompt-audit` when the build has it, and weigh what it proposes. For each line, ask: is it still true, could an agent infer it from the repo, and has a check replaced it? Cut the lines that fail. Keep the file under 200 lines.
2. **Prune the checks.** For each hook, rule and custom lint rule, ask whether it has caught anything, or whether it only adds noise. Propose cuts to the owner, and don't make them yourself.
3. **Replay escaped bugs.** For each row in "Escaped bugs" that has a causing commit, add a scratch worktree at the commit's parent (`git worktree add <tmp> <commit>^`), and apply the commit there without committing it (`git cherry-pick -n <commit>`). Run `/code-review` on that diff, and record whether it named the bug. Remove the worktree afterwards.
4. **Report** the cuts proposed, and the replay's caught count (caught / replayed). If the count went down since last week, say what changed in the review setup.

## Gotchas

- A check that passes on the old code proves nothing. Always run it on the old code first.
- Don't weaken an existing check to make the fix pass, by deleting tests, widening timeouts or skipping rules. That decision belongs to the owner.
