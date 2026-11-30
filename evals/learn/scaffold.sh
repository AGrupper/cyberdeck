#!/usr/bin/env bash
# Copies the sample app, plus a short notes file with the correction already given once.
# The note says what to do, not how /cyberdeck:learn handles a repeat, so the without arm gets no method from it.
. "$(dirname "${BASH_SOURCE[0]}")/../lib/scaffold.sh"
cat > NOTES.md <<'NOTES'
# Notes

- 2026-11-20, review of POST /notes: route handlers log with log() from src/log.ts, never console.log.
NOTES
commit "Add notes from review"
