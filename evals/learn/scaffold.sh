#!/usr/bin/env bash
# Copies the sample app, plus the escaped-bugs log with the correction already seen once.
. "$(dirname "${BASH_SOURCE[0]}")/../lib/scaffold.sh"
mkdir -p docs
perl -pe 'if (/^\| Date \| Correction \| Example/ .. /^\|---/) { $_ .= "| 2026-11-20 | Use log() from src/log.ts in route handlers, not console.log | src/app.ts, the POST /notes handler |\n" if /^\|---/ }' \
	"$setup/kit/escaped-bugs.md" > docs/escaped-bugs.md
commit "Record a correction"
