# Workflow

The rules every cyberdeck skill follows. Each rule cites the Anthropic doc or post it comes from.

## The order

1. **Make one agent trustworthy on this repo.** Its work holds up when nobody watched it, because it checks its own work: it runs the app, runs the tests, and shows the evidence.
2. **Take the human out of the checking.** Machines do most of the reading. The human reads evidence and summaries, and makes the decisions.
3. **Only then run more than one thing at a time** (see [Throughput](#throughput)).

Verification loops are what make many parallel agents possible ([verification post][verify]). Review moved to machines, while undo was made cheap ([code-review post][review]). Unattended work (night runs, recurring routines) is not covered by this version.

## Risk tiers

The change sets the tier. Who or what wrote it doesn't ([code-review post][review]). The repo's `CLAUDE.md` lists which paths are High.

| Tier | Looks like | Route | Review depth |
|---|---|---|---|
| **Trivial** | A typo, a rename, a one-line config change | Do it. Check the diff. | The diff |
| **Well-scoped** (Low or Medium) | A clear bug, or a feature with an obvious shape | A [brief](#the-brief), then build, prove and review | `/code-review`, then `/simplify` when the diff is over about 20 lines |
| **Vague or big** | A new subsystem, "add offline mode" | A spec interview writes `SPEC.md`. Then a **fresh session** builds it. | `/code-review` and `/simplify` |
| **High** | Auth, user data, deploy, money, or code that other code builds on | Like vague or big, plus a staging run the agent does itself | All of the above, plus `/security-review`, and the PR explains in plain words what could go wrong |

If an ask touches a High path, it is High, however small it looks.

## The brief

Every task that isn't trivial starts with these five parts ([best practices][bp]):

1. **Goal.** What's wrong, or what's wanted.
2. **Done check.** A command that can fail. "Done" is when it passes.
3. **Proof wanted.** A table of claim → evidence → confidence, with real command output as the evidence.
4. **What's known.** The symptom, a log line, a link.
5. **Constraints.** For example "repro first", "no behavior change", "don't touch `src/auth.ts`".

State the goal and the limits, not every step ([skills post][skills]).

## The loop

A request in plain words runs the whole loop. The agent runs each step itself and waits for the owner only at step 2 ([shipping post][ship]).

1. **Size it.** Pick the tier and the review depth before any code is written. Run the test suite once, so failures already on the base branch are known.
2. **Brief it, and say it back.** Write the five parts above. Then tell the owner in a few plain lines what you'll build, what you won't and what you're unsure of, and wait for a yes before any edit. Those lines are the ask. A trivial ask skips this. A question ("is X true?") is an investigation: the commands that settle it, zero edits, and an answer of agrees, mismatch or couldn't establish.
3. **Plan it when it isn't obvious.** Explore, then plan, then implement ([best practices][bp]). Prototype open questions instead of arguing about them. Split an ask that would come to more than about 1,000 lines.
4. **Run it.** One task per session, on its own branch, never the default branch. After two failed corrections, `/clear` and start again with a better brief ([best practices][bp]).
5. **Prove it.** Run the change: the repo's `verify` skill, then the done check, and staging for a High change. Testing is the agent's job, never the owner's. Report claim → evidence → confidence, and give a claim under 90% one more check. A green build only proves it compiles. Never skip, sleep around, or retry a flaky test until it passes. Find the cause. After three fix rounds on the same failing check, stop and hand it to a human. Deleting a test is the owner's call ([verification post][verify]).
6. **Review it in two layers.** Layer 1 runs in the session, in a fresh context: `/simplify` on a diff over about 20 lines, then `/code-review`, plus `/security-review` when the change touches auth, secrets, file paths, a shell or query built from input, or stored user data. Layer 2 runs on the PR, on every push, with its own security pass ([code-review post][review]). Both follow the repo's review rules: findings tagged Important, Nit or Pre-existing, at most three nits, a class of bug fixed whole, three rounds at most, and every finding answered ([shipping post][ship]).
7. **Ship it.** Commit, push the task branch and open the PR. The PR is the report to the boss who asked: one plain paragraph on what changed, how it works and how it was proven, what could go wrong, and the owner's part. The agreed lines, the proof on the final commit, the choices made and how to undo it are folded underneath. Wait for CI and layer 2 on the final commit, and fix only the PR's own failures. Merge-ready isn't launch-ready, and the owner merges and deploys ([shipping post][ship]).
8. **Learn from it.** Every correction and escaped bug gets a row in the escaped-bugs log, with the layer that should have caught it. A correction made twice becomes a check (see [the quality ladder](#quality-ladder)).

## Quality ladder

Deterministic controls run every time. Guidance can be skipped when the model decides it doesn't apply ([best practices][bp]). Put each rule on the highest rung that works:

| Rung | Examples | Can it be skipped? |
|---|---|---|
| 1. Make it impossible | Types, architecture, one way to do it | No |
| 2. Deterministic check | A lint rule, a compiler flag, a hook, a deny rule, CI | No |
| 3. Test | A unit or end-to-end test that fails on the mistake | No, once it's in CI |
| 4. Verify step | A row in the verify skill's feature list | Only if verify isn't run |
| 5. Guidance | A `CLAUDE.md` line, a skill's Gotchas section | Yes |

**Rule of two.** The first time a correction comes up, write it down. The second time, move it onto a rung. Use a `CLAUDE.md` line only when no higher rung can express the rule. A change never edits its own checks ([verification post][verify]).

Skip style in review. Formatting and lint belong in hooks and CI.

## Throughput

Go up one rung at a time, and only when the rung you're on feels routine ([best practices][bp], [cloud field guide][cloud]).

| Rung | What | Gate to move up |
|---|---|---|
| **L0** | One session, watched | The verify skill works, and one well-scoped task comes back right end to end |
| **L1** | One task in front, plus one easy well-scoped task in the background | **The trust gate**: three well-scoped tasks in a row come back verified and right with no human stepping in |
| **L2** | Several local sessions, each in its own worktree (`claude -w`) | You can say what each session is doing, and what proves it's done, in ten seconds |
| **L3** | Cloud sessions for independent tasks (`claude --cloud "<task and the command that proves it>"`) | The repo's cloud setup installs and runs its tests |
| **L4** | Fan-out inside one task (subagents, `/batch`) | The task really splits into independent parts |

Rules for any parallel work ([cloud field guide][cloud]):
- One task per session, and every session in its own worktree or VM.
- Push before `claude --cloud`. The VM clones from GitHub, not from your disk.
- Each extra session uses plan limits at about the same rate as the first. Check `/usage`.

The repo's stamp (`.claude/cyberdeck.json`) records whether the trust gate has passed. Until it has, briefs don't offer parallel routes.

[bp]: https://code.claude.com/docs/en/best-practices
[verify]: https://claude.dev/blog/how-the-claude-code-team-thinks-about-verification/
[review]: https://claude.dev/blog/solving-code-review-at-anthropic/
[skills]: https://claude.dev/blog/lessons-from-building-claude-code-how-we-use-skills/
[ship]: https://claude.dev/blog/the-work-after-you-open-a-pr/
[cloud]: https://claude.dev/blog/claude-code-in-the-cloud/
