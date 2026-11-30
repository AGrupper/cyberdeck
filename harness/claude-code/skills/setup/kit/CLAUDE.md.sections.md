<!--
cyberdeck kit: the sections setup merges into the repo's CLAUDE.md.
Replace every __PLACEHOLDER__ with a real value, and run each command once to confirm it works.
Delete a line whose command the repo doesn't have. Keep the repo's own sections.
Write only what an agent can't learn by reading the repo. The whole file stays under 200 lines.
Claude Code strips HTML comments like this one before Claude reads the file, so they cost nothing.
-->

## Commands

- Install: `__INSTALL__`
- Start the app: `__START__`
- Test: `__TEST__`
- Typecheck: `__TYPECHECK__`
- Lint: `__LINT__`
- Format one file: `__FORMAT__ <file>` (a hook runs this after every edit)

## Verifying a change

A change is done when its check ran in this session after the last edit and passed. A clean compile isn't proof.

1. For a change a user could see, run the verify skill (`/verify`) and exercise the changed flow, including one bad input.
2. Run `__TEST__` after the last edit.
3. Report the result as a table, with real command output as the evidence:

| Claim | Evidence | Confidence |
|---|---|---|

- Never skip, sleep around or retry a flaky test until it passes. Find the cause, or delete the test and write down why.
- After three fix rounds on the same failing check, stop and ask the owner.
- A Stop hook runs `__TYPECHECK__` and keeps you from finishing while it fails.

## Risk tiers

The change sets the tier, not who wrote it. A change that touches a High path is High, however small it is.

- **High paths:** __HIGH_PATHS__
- **Trivial** (a typo, a rename, a one-line config change): make the change, then check the diff.
- **Well-scoped** (a clear bug, or a feature with an obvious shape): brief it with a done check that can fail, build it, verify it, then `/code-review`. Add `/simplify` when the diff is over about 20 lines.
- **Vague or big**: interview the owner, write `SPEC.md`, and build it in a fresh session.
- **High**: everything above, plus `/security-review`, a staging run, and the owner reads it line by line.

## Review rules

- Review in a fresh context. The session that wrote a change doesn't grade it.
- Run `/code-review` on every change that isn't trivial. Run `/simplify` after it when the diff is over about 20 lines. Add `/security-review` on High.
- When there's a spec, have the `reviewer` agent check the diff against it.
- Skip style. Formatting and lint belong in hooks and CI. Answer every finding with a fix or a reason. Stop after three rounds.
- For test or log output longer than about 100 lines, save it to a file and hand it to the `log-reader` agent.

## Protected paths

A hook refuses edits to __PROTECTED_LIST__. These guard the repo's own checks. If one needs to change, stop and ask the owner.

## Gotchas

<!-- Facts an agent would get wrong from reading the code, one line each. Add them as they come up. -->

## Non-goals

<!-- What this repo deliberately doesn't do, so no one builds it. -->
