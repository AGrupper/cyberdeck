#!/usr/bin/env bash
# Stop hook. Usage: stop-check.sh <command> [arg...]
# Keeps Claude from finishing while the working tree has changes and the fast check fails.
# Claude Code ends the turn anyway after eight blocks in a row, so a check that can never pass can't trap a session.
set -uo pipefail

# It also checks each worktree inside the project (.claude/worktrees/<name>) that this session edited, as
# protect-paths.sh recorded: the project's own git status doesn't see those edits.
# The worktree the session's shell is in counts too, for changes made only through Bash.
input=$(cat)
sid=$(jq -r '.session_id // "none"' <<<"$input" 2> /dev/null | tr -c 'A-Za-z0-9_-' _)
cd "${CLAUDE_PROJECT_DIR:-.}" || exit 0
dirs=("$PWD")
here=$(jq -r '.cwd // empty' <<<"$input" 2> /dev/null)
[ -n "$here" ] && [ -d "$here" ] && here=$(cd "$here" && git rev-parse --show-toplevel 2> /dev/null) || here=
case $here in "$(pwd -P)"/.claude/worktrees/* | "$PWD"/.claude/worktrees/*) dirs+=("$here") ;; esac
while IFS= read -r d; do [ -d "$d" ] && dirs+=("$d"); done < <(sort -u "${TMPDIR:-/tmp}/cyberdeck-worktrees-$sid" 2> /dev/null)

for d in "${dirs[@]}"; do
	[ -n "$(git -C "$d" status --porcelain 2>/dev/null)" ] || continue
	out=$(cd "$d" && "$@" 2>&1) && continue
	{
		[ "$d" = "$PWD" ] && where= || where=" in $d"
		echo "The check \`$*\` fails$where, so the work isn't done. Fix the cause, then finish. Its output ends with:"
		tail -n 40 <<<"$out"
	} >&2
	exit 2
done
exit 0
