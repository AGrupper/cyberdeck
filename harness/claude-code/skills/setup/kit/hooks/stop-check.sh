#!/usr/bin/env bash
# Stop hook. Usage: stop-check.sh <command> [arg...]
# Keeps Claude from finishing while the working tree has changes and the fast check fails.
# Claude Code ends the turn anyway after eight blocks in a row, so a check that can never pass can't trap a session.
set -uo pipefail

cat > /dev/null
cd "${CLAUDE_PROJECT_DIR:-.}" || exit 0
[ -n "$(git status --porcelain 2>/dev/null)" ] || exit 0

out=$("$@" 2>&1) && exit 0
{
	echo "The check \`$*\` fails, so the work isn't done. Fix the cause, then finish. Its output ends with:"
	tail -n 40 <<<"$out"
} >&2
exit 2
