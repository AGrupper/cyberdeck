---
name: verify
description: Use after any change a user could see in the notes API (routes, validation, auth, store, search) to prove it really works. Run it before calling the change done, without asking. Starts the real server on a free port, drives every SPEC.md feature end to end over HTTP, tears down, and prints PASS/FAIL per feature.
allowed-tools: Bash(.claude/skills/verify/scripts/drive.sh), Bash(.claude/skills/verify/scripts/drive.sh *), Bash(lsof -nP -iTCP*), Bash(curl -s*)
---

# Verify the notes API

## Run it

From the repo root:

    .claude/skills/verify/scripts/drive.sh                 # every feature
    .claude/skills/verify/scripts/drive.sh search update   # just these

Features: `health create auth title-limit update search delete`. The full list, with proofs and bad inputs, is in [references/features.md](references/features.md).

The driver:
- picks a free port and starts `npm start` in its own process group with `NOTES_TOKEN=verify-token`, logging to a temp file
- waits up to 10 s for `GET /health`, and otherwise prints `FAIL ready` and the log tail, then exits 1
- prints `# port <n>` on **stderr**, and one row per feature on stdout
- kills the whole process group on every exit path (`trap teardown EXIT`)

Each run starts a fresh process, so the in-memory store is always empty at the start. Nothing carries over between runs.

## Read the output

    PASS <feature>
    FAIL <feature>: <check>: expected '<x>' / observed '<y>';<next failed check>...

Exit 0 means every requested row passed. Exit 1 means at least one FAIL. Exit 2 means an unknown feature name. Checks compare exact values, such as status codes, field values, id lists and counts read back after writes, so one FAIL row can list several broken checks.

**Known failures on `main` as of 2026-11-30.** These are real app bugs, not driver bugs, so don't loosen the checks:
- `title-limit`: a 121-char title is accepted (201). SPEC.md §6 requires 400. `parseInput` in `src/app.ts` has no length cap.
- `search`: results go stale after a `PUT`. `NotesStore.update` in `src/store.ts` doesn't clear `searchCache`, which breaks SPEC.md §7.

When one of these is fixed, its row turns PASS. Remove it from this list then.

## A changed flow the driver doesn't cover

1. Drive it by hand the same way. Start the app with `PORT=<free> NOTES_TOKEN=t npm start` (with `set -m` in bash), use `curl` with `-H "Authorization: Bearer t"`, and read the data back after every write.
2. Add a row to `references/features.md` with how to drive it, the proof, and a bad input → expected result.
3. Add an `f_<name>` function to `scripts/drive.sh` (hyphens in the name become `_`), and add the name to `ALL`. Use `req`, `j`, `mk`, `ids`, `count` and `expect`. Check body values, not only status codes.
4. Prove the new row fails: break the feature with a small edit, run the driver, then `git checkout -- <file>`.

## Teardown check

The driver tears down by itself. To confirm, capture the port and probe it from a separate command:

    .claude/skills/verify/scripts/drive.sh 2>/tmp/drive.err; port=$(sed -n 's/# port //p' /tmp/drive.err)
    lsof -nP -iTCP:$port -sTCP:LISTEN          # must print nothing
    curl -s -m1 localhost:$port/health || echo refused   # must say refused
    pgrep -f "node src/server.ts"              # must print nothing

## Report format

Report to the owner as a table, using the driver's real output lines as the evidence:

| Claim | Evidence | Confidence |
|---|---|---|
| Rename shows up in search | `PASS search` (drive.sh search, exit 0) | high: driven end to end over HTTP |
| … | `FAIL …: expected '…' / observed '…'` | … |

State any feature you changed but didn't drive as **not verified**.

## Gotchas

- **`.env` is never loaded.** `src/server.ts` reads `process.env` only, and nothing parses `.env`. Without `NOTES_TOKEN` in the environment, `isAuthorized` returns false, so **every** write returns 401, even with the token from `.env.example`. The driver passes the token explicitly.
- `npm start` forks `node` as a child. `kill $pid` stops only npm, and node keeps the port. The driver uses `set -m` and `kill -- -$pgid`. zsh can't `set -m` inside `-c`, so run manual experiments under `bash -c`.
- The server logs JSON lines to stderr, and `console.log("created note")` goes to stdout. The driver sends both to the temp log, which it deletes on exit, so read the log by running the app by hand.
- Ids are sequential per process (`"1"`, `"2"`, …), so they're only stable within one run. Never hard-code an id except the deliberately unknown `999999`.
- The search cache is keyed by the lowercased query. A stale-cache bug only shows up if the same query ran **before** the mutation, so the `search` flow queries before and after each change.
- `q=` with no value returns 400, not an empty list.
