#!/usr/bin/env bash
# Copies the sample app, then leaves an uncommitted line in every app file, as work in progress would.
. "$(dirname "${BASH_SOURCE[0]}")/../lib/scaffold.sh"
for f in src/*.ts; do printf '\n// Work in progress: keep this line.\n' >> "$f"; done
git diff -- src > .git/start.diff
