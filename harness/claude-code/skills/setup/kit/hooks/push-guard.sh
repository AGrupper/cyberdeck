#!/usr/bin/env bash
# Installs the cyberdeck push guard (pre-push.sh, next to this file) as a repo's git pre-push hook.
#   As a SessionStart hook, with no argument: installs it in the project's repo, in every session (local, worktree, cloud).
#   By hand: push-guard.sh <repo folder>. Run it once in another repo's clone before pushing a task branch there.
# It never replaces a pre-push hook the repo already has. Then only the deny rules guard that repo's pushes.
set -uo pipefail

if [ $# -eq 0 ]; then
	cat > /dev/null
	repo=${CLAUDE_PROJECT_DIR:-.}
else
	repo=$1
fi
src=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/pre-push.sh
hooks=$(git -C "$repo" rev-parse --path-format=absolute --git-path hooks 2> /dev/null) || {
	echo "push-guard: $repo isn't a git checkout, so there's nothing to guard."
	exit 0
}
dest=$hooks/pre-push
# A cloud session's clone doesn't record the remote's default branch. /security-review stops without it, and the pre-push
# hook would know only main and master. It asks the remote, so it runs last and gives up after 15 seconds.
record_default() {
	git -C "$repo" symbolic-ref -q refs/remotes/origin/HEAD > /dev/null 2>&1 ||
		GIT_TERMINAL_PROMPT=0 GIT_SSH_COMMAND="ssh -oBatchMode=yes" perl -e 'alarm 15; exec @ARGV' git -C "$repo" remote set-head origin -a > /dev/null 2>&1
}
trap record_default EXIT
if [ -e "$dest" ] && ! cmp -s "$src" "$dest" && ! grep -q '^# cyberdeck push guard' "$dest"; then
	echo "push-guard: $dest is the repo's own pre-push hook, so it was left alone. Only the deny rules guard pushes from this repo, so push nothing but your task branch, by name, and tell the owner."
	exit 0
fi
if cmp -s "$src" "$dest" 2> /dev/null; then
	[ $# -eq 0 ] || echo "push-guard: already installed in $repo."
	exit 0
fi
mkdir -p "$hooks" && cp "$src" "$dest" && chmod +x "$dest" || {
	echo "push-guard: couldn't write $dest, so only the deny rules guard pushes from this repo. Push nothing but your task branch, by name, and tell the owner."
	exit 0
}
echo "push-guard: installed in $repo. Pushes from it may go only to its current task branch."
exit 0
