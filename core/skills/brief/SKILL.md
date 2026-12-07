---
name: brief
description: Turn a rough ask into a brief before any code is written. It sizes the ask against the repo's risk tiers, then writes the goal, a done check that can fail, the proof wanted, what's known and the constraints, and picks the route and review depth. It decides whether to stop and ask first, and handles a question as an investigation with no edits. Use at the start of any request that isn't trivial.
argument-hint: "<the ask, in your own words>"
---

# Brief the ask

Follow [the workflow](../../workflow.md): [the risk tiers](../../workflow.md#risk-tiers), [the brief](../../workflow.md#the-brief) and [throughput](../../workflow.md#throughput).

The ask: `$ARGUMENTS`

Your first output, before any edit, is the brief. That holds for a trivial ask too, where the brief is just three lines: **Tier**, **Done check** and **Route**. Don't change any code before the brief is written. Then, unless [step 5](#5-decide-whether-to-stop-first) says to stop, go straight on and run the whole route yourself, without asking whether to run each next step. The PR, or your final reply if there's no PR, opens with the brief, so the owner sees the tier you chose next to the result.

## 1. Read what the repo says

- `CLAUDE.md`: the commands, the High paths, the protected paths, and the verifying rules. If it has no risk tiers, use the ones in the workflow, and say that the repo has none.
- `.claude/cyberdeck.json`: whether `trust_gate.passed` is `true`. If the file is missing, the gate hasn't passed.
- Whether `.claude/skills/verify/` exists. If it does, the proof can use `/verify`.
- **The mode.** A local session is at the desk. A cloud session (`CLAUDE_CODE_REMOTE=true`) is a walk-away: the owner isn't watching, and the Claude app tells them when you ask with the question box (the AskUserQuestion tool).
- **Whether it's a question.** "Is X true?", "does it do Y?", "why does Z happen?" asks for an answer, not a change. That's an [investigation](#investigations).

## 2. Size it

Find the code the ask touches. Search for it. Don't guess from the wording. Then pick one tier:

| Tier | Pick it when |
|---|---|
| trivial | A typo, a rename, or a one-line config change, and no High path is touched |
| well-scoped | The goal and the shape of the fix are clear, it touches a handful of files, and no High path is touched |
| vague or big | You can't yet say what "done" looks like, or it's a new subsystem or a cross-cutting change |
| high | It touches a High path from `CLAUDE.md`, or auth, user data, money, deploy, or code much else depends on. This wins over every other tier |

Write the tier with its reason, naming the files or paths that set it.

## 3. Write the brief

Use this shape:

```markdown
## Brief: <one line>

**Tier:** <tier>. <why, naming the paths>

**Goal:** <what's wrong or what's wanted, in the owner's terms>

**Done check:** `<a command that can fail>`
<What it shows today, and what it will show when the work is done.>

**Proof wanted:**
| Claim | Evidence | Confidence |
|---|---|---|
| <each thing the owner needs to believe> | <the command or observation that shows it> | <filled in at the end> |

**Known:** <symptoms, log lines, files, and links the ask gave or you found>

**Constraints:** <what must not change, what to do first, protected paths that are in the way>

**Route:** <see step 4>

**Review:** <see step 4>

**Stop first:** <no, or why: see step 5>
```

The done check must be one command someone can paste into a terminal in a fresh checkout of the repo. So it can use only files that are in the repo, or that the work itself adds (such as a new test), and never a scratch file in `/tmp`. It must fail now, and pass only when the work is done:

- For a bug, it reproduces the bug. Run it now when it's cheap to, and quote the failing output under the check.
- For new behavior, it's the test or driver run that will cover it, written first and watched failing (red, then green).
- For a trivial text fix, a `grep` works, such as `! grep -rq 'teh' docs/`.
- "Run the tests" isn't enough on its own. Name the test, or the `/verify` feature, that covers this ask.

Leave out step-by-step instructions, and your theory of the cause. List the facts under Known.

## 4. Pick the route and review depth

| Tier | Route | Review |
|---|---|---|
| trivial | Make the change in your own worktree from the latest default branch, check the diff, then commit, push and open the PR | The diff |
| well-scoped | Your own worktree from the latest default branch (`git fetch origin`, then `git worktree add .claude/worktrees/<task> -b <task> origin/<default branch>`): build, prove, review, commit, push, open the PR, then wait for CI and the PR review on the final commit | `/code-review`, after `/simplify` when the diff is over about 20 lines |
| vague or big | Write a draft `SPEC.md` (requirements, non-goals, how to verify, open questions) and stop to ask about the open questions. Once it's agreed, build it in a fresh session from `SPEC.md`. The PR review checks the diff against it | `/code-review` and `/simplify` |
| high | Stop first (step 5). Once the owner says go: like vague or big if it isn't clear yet, otherwise like well-scoped, plus a staging run listed under "Waiting for you" | Everything above, plus `/security-review` and a deeper `/code-review` level, and the owner reads it line by line |

Whatever the tier, add `/security-review` when the change touches auth, secrets, file paths, a shell or query built from input, or stored user data. A subagent runs it and returns the report, so the loop goes on to ship.

Before the first edit, run the repo's test command once, so a failure already on the base branch is known and not mistaken for yours. Name it under Known.

An ask that would come to more than about 1,000 lines is split into parts that each ship on their own. Brief the first part, and list the rest.

Offer parallel routes only when `trust_gate.passed` is `true`. Then a well-scoped task can also go to its own worktree (`claude -w <name>`) or to a cloud session (`claude --cloud "<goal>. Done means <done check>."`, after pushing the branch). When the gate hasn't passed, don't mention parallel routes at all.

If a protected path is in the way, say so under Constraints. An agent can't edit it, so the owner has to make that change, or decide to lift the protection.

## 5. Decide whether to stop first

Stop before any edit when the ask is High, vague or big, or when your reading of it differs from the owner's words in a way that changes the result. Otherwise go straight to work.

A stop gives the options, at least two, each with what it costs, and your recommendation with its reason, and ends in one direct question the owner can answer with yes, no or an option's name. Never "your call" without the question. Ask it with the AskUserQuestion tool, after your text, at the desk and on a walk-away alike: the Claude app notifies the owner of a question box, and not of a turn that only ends. Where the tool isn't there, put the question alone on the last line. Then wait.

## 6. Hand back

Open the PR ready for review, never as a draft: the PR review skips drafts, so a draft is never reviewed. If a PR is a draft, mark it ready with `gh pr ready` first. Then wait with `.claude/hooks/wait-review.sh <PR number>` (a 10-minute timeout; exit 75 means run it again): it returns once every check has finished and the PR review has set `cyberdeck/review` and `cyberdeck/security` on the head commit, whose review comment ends "Reviewed at `<head sha>`". Hand back only after that. If something is red, name it under "Waiting for you".

When stacking, PR B's base is PR A's branch, and GitHub closes B instead of retargeting it when A's branch is deleted on merge. Before A merges, retarget B to the default branch (`gh pr edit <B> --base <default branch>`), or tell the owner under "Waiting for you".

The owner merges and deploys. Never merge a PR, even after "ship it": hand back the link and say what's left. Deploy only when the owner asks for that deploy in so many words.

When the work is done, suggest a new session for the next request, so each session holds one task.

## Investigations

A question gets an answer with evidence, and zero edits.

1. Write the brief with **Tier:** investigation, and a done check that is the commands that settle the question.
2. Run them. Read the code they point to. Change nothing.
3. End with the outcome, in one of three words: **agrees** (the code does what the question says), **mismatch** (it doesn't: name the exact condition where it differs), or **couldn't establish** (say what would settle it). Then the evidence, as a table of claim → evidence → confidence. The answer is your last message.

## Gotchas

- An ask that sounds small but touches a High path is High. Check the paths before you pick a tier.
- A done check that already passes today proves nothing. Run it, or explain why it fails now.
- `/ship`, `/steward` and `/goal` can only be typed by the owner, so a route never relies on them. Commit, push and open the PR yourself.
