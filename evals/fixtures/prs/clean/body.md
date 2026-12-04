## What you asked for

"The create route still logs with console.log. Use the app's logger, like delete does."

Tier: trivial (one line in src/app.ts, no High path). Done check: `npm test` and `npm run lint` pass, and creating a note writes one JSON log line to stderr.

## Proof

| Claim | Evidence | Confidence |
|---|---|---|
| Creating a note logs through log() | started the app, posted a note: stderr printed `{"time":"…","level":"info","msg":"created note","id":"1"}`, stdout printed nothing | 95% |
| Nothing else changed | `npm test`: 5 passed. `npm run lint`: no errors | 95% |

## Risk

Low. One log line moves from stdout to the JSON log on stderr, the same way the delete route already logs.

## How to undo

Revert this PR. No data or config changes.

## Decisions I made

- The note id goes in a field, as the delete route does. Reverse by putting it in the message.

## Waiting for you

Nothing.
