# Workflow

The rules behind cyberdeck's skills. The request loop itself is in the `CLAUDE.md` sections setup writes into each repo, and in the brief skill. What is true of one project only (its commands, keys, hosting and checks) is in that project's repo, never here.

## The order

1. **Make one agent trustworthy on this repo.** It checks its own work: it runs the app, runs the tests, and shows the evidence ([verification post][verify]).
2. **Take the human out of the checking.** Machines do most of the reading. The human reads evidence and makes the decisions ([code-review post][review]).
3. **Only then run more than one thing at a time:** one task per session, one repo per session.

## Every project can be checked

A repo is ready for unattended work when all of this is true:

1. `docs/checking.md` lists each thing the project produces, and for each: how it's checked, what a good result looks like, and what the owner is shown.
2. One command, `.claude/skills/verify/run.sh`, runs those checks in a fresh cloud session with no key, on made-up data.
3. Each check has been seen failing on a planted break. A check that has never failed proves nothing.
4. The same command runs again on GitHub for every PR, so a PR doesn't rest on the session's word.

A session without such a check builds it first. What a check can't cover is named in the report, never passed over.

## Quality ladder

Deterministic controls run every time. Guidance can be skipped when the model decides it doesn't apply ([best practices][bp]). Put each rule on the highest rung that works:

| Rung | Examples | Can it be skipped? |
|---|---|---|
| 1. Make it impossible | Types, architecture, one way to do it | No |
| 2. Deterministic check | A lint rule, a compiler flag, a hook, a deny rule, CI | No |
| 3. Test | A unit or end-to-end test that fails on the mistake | No, once it's in CI |
| 4. Verify step | A row in the verify skill | No, once it runs on every PR |
| 5. Guidance | A `CLAUDE.md` line, a skill's Gotchas section | Yes |

**Rule of two.** The first time a correction comes up, write it down. The second time, move it onto a rung. Use a `CLAUDE.md` line only when no higher rung can express the rule. A change never edits its own checks ([verification post][verify]).

[bp]: https://code.claude.com/docs/en/best-practices
[verify]: https://claude.dev/blog/how-the-claude-code-team-thinks-about-verification/
[review]: https://claude.dev/blog/solving-code-review-at-anthropic/
