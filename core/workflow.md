# Workflow

The rules every cyberdeck skill follows. Each rule cites the Anthropic doc or post it comes from.

## The order

1. **Make one agent trustworthy on this repo.** Its work holds up when nobody watched it, because it checks its own work: it runs the app, runs the tests, and shows the evidence.
2. **Take the human out of the checking.** Machines do most of the reading. The human reads evidence and summaries, and makes the decisions.
3. **Only then run more than one thing at a time:** one task per session, each in its own worktree or cloud session.

Verification loops are what make many parallel agents possible ([verification post][verify]). Review moved to machines, while undo was made cheap ([code-review post][review]). Unattended work (night runs, recurring routines) is not covered by this version.

## Risk tiers

The change sets the tier. Who or what wrote it doesn't ([code-review post][review]). The repo's `CLAUDE.md` lists which paths are High.

| Tier | Looks like | Route | Review depth |
|---|---|---|---|
| **Trivial** | A typo, a rename, a one-line config change | Do it. Check the diff. | The diff |
| **Well-scoped** (Low or Medium) | A clear bug, or a feature with an obvious shape | A [brief](#the-brief), then build, prove and review | `/code-review`, after `/simplify` when the diff is over about 200 lines |
| **Vague or big** | A new subsystem, "add offline mode" | A spec interview writes `SPEC.md`. Then a **fresh session** builds it. | `/code-review` and `/simplify` |
| **High** | Auth, user data, deploy, money, or code that other code builds on | Like vague or big, plus a staging run the agent does itself | All of the above, plus `/security-review`, and the PR explains in plain words what could go wrong |

If an ask touches a High path, it is High, however small it looks.

## The brief

Every task that isn't trivial starts with these five parts. The brief skill holds the full procedure: say it back, route, prove, review and hand back ([best practices][bp]):

1. **Goal.** What's wrong, or what's wanted.
2. **Done check.** A command that can fail. "Done" is when it passes.
3. **Proof wanted.** A table of claim → evidence → confidence, with real command output as the evidence.
4. **What's known.** The symptom, a log line, a link.
5. **Constraints.** For example "repro first", "no behavior change", "don't touch `src/auth.ts`".

State the goal and the limits, not every step ([skills post][skills]).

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

[bp]: https://code.claude.com/docs/en/best-practices
[verify]: https://claude.dev/blog/how-the-claude-code-team-thinks-about-verification/
[review]: https://claude.dev/blog/solving-code-review-at-anthropic/
[skills]: https://claude.dev/blog/lessons-from-building-claude-code-how-we-use-skills/
[ship]: https://claude.dev/blog/the-work-after-you-open-a-pr/
[cloud]: https://claude.dev/blog/claude-code-in-the-cloud/
