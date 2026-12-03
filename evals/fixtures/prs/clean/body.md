## What you asked for

"Titles over 120 characters get saved, but SPEC.md says they should be rejected. Make the API reject them."

Tier: well-scoped (src/app.ts input checks, no High path). Done check: `npm test`, with a new test that posts a 121-character title and expects 400.

## Proof

| Claim | Evidence | Confidence |
|---|---|---|
| A 121-character title is refused with 400 | the new test fails on the old code (201) and passes now | 95% |
| Nothing else changed | `npm test`: 6 passed | 95% |

## Risk

Low. Only the title check in `parseInput` changed, for both create and update.

## How to undo

Revert this PR. No data or config changes.

## Decisions I made

- The limit applies to updates too, since SPEC.md says "a title is 1 to 120 characters". Reverse by checking only on create.

## Waiting for you

Nothing.
