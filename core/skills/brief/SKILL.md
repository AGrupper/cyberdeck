---
name: brief
description: Turn a rough ask into a brief before any code is written. It sizes the ask against the repo's risk tiers, then writes the goal, a done check that can fail, the proof wanted, what's known and the constraints, and picks the route and review depth. Use at the start of any task that isn't trivial.
argument-hint: "<the ask, in your own words>"
---

# Brief the ask

Follow [the workflow](../../workflow.md): [the risk tiers](../../workflow.md#risk-tiers), [the brief](../../workflow.md#the-brief) and [throughput](../../workflow.md#throughput).

The ask: `$ARGUMENTS`

Your first output, before any edit, is the brief. That holds for a trivial ask too, where the brief is just three lines: **Tier**, **Done check** and **Route**. If you go on to do the work, your final reply opens with the brief again, so the owner sees the tier you chose next to the result. Then stop. Don't change any code before the brief is written. Start the work only after the owner says go, or right after the brief if the ask itself said to go ahead (for example "fix it").

## 1. Read what the repo says

- `CLAUDE.md`: the commands, the High paths, the protected paths, and the verifying rules. If it has no risk tiers, use the ones in the workflow, and say that the repo has none.
- `.claude/cyberdeck.json`: whether `trust_gate.passed` is `true`. If the file is missing, the gate hasn't passed.
- Whether `.claude/skills/verify/` exists. If it does, the proof can use `/verify`.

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
| trivial | Make the change in this session, and check the diff | The diff |
| well-scoped | This session. Hold it to the done check with `/goal <done check passes>`, then `/ship` | `/code-review`, then `/simplify` when the diff is over about 20 lines |
| vague or big | Interview the owner, write `SPEC.md`, then build it in a fresh session | `/code-review`, `/simplify`, and the `reviewer` agent against `SPEC.md` |
| high | Like vague or big if it isn't clear yet, otherwise like well-scoped. Plus a staging run before release | Everything above, plus `/security-review`, and the owner reads it line by line |

Offer parallel routes only when `trust_gate.passed` is `true`. Then a well-scoped task can also go to its own worktree (`claude -w <name>`) or to a cloud session (`claude --cloud "<goal>. Done means <done check>."`, after pushing the branch). When the gate hasn't passed, don't mention parallel routes at all.

If a protected path is in the way, say so under Constraints. An agent can't edit it, so the owner has to make that change, or decide to lift the protection.

## Gotchas

- An ask that sounds small but touches a High path is High. Check the paths before you pick a tier.
- A done check that already passes today proves nothing. Run it, or explain why it fails now.
