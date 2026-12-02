#!/usr/bin/env bash
# SessionStart hook. Usage: session-start-cloud.sh <install command> [arg...]
# Installs dependencies in cloud sessions (CLAUDE_CODE_REMOTE=true) and in the worktrees `claude -w` makes, under
# .claude/worktrees/. Such a worktree sits inside the main checkout, so without its own install it borrows the parent's
# packages through the parent folder. Every other local checkout skips it, worktrees made by hand included.
# (The name is older than the worktree case.)
# It skips the install when the command and the lockfiles haven't changed since its last install in this checkout.
# The marker lives in the checkout's git folder, so removing a worktree removes its marker too.
set -uo pipefail

cat > /dev/null
cd "${CLAUDE_PROJECT_DIR:-.}" || exit 0
if [ "${CLAUDE_CODE_REMOTE:-}" != true ]; then
	case "$PWD/" in */.claude/worktrees/?*/) ;; *) exit 0 ;; esac
fi

sha() { if command -v sha256sum > /dev/null; then sha256sum; else shasum -a 256; fi | cut -c1-16; }
key=$({
	printf '%s\n' "$PWD" "$*"
	cat package-lock.json pnpm-lock.yaml yarn.lock bun.lock requirements.txt uv.lock poetry.lock Cargo.lock go.sum 2> /dev/null
} | sha)
marker=$(git rev-parse --absolute-git-dir 2> /dev/null || echo "${TMPDIR:-/tmp}")/cyberdeck-install-$key
if [ -e "$marker" ]; then
	echo "Dependencies are already installed (\`$*\` ran earlier in this checkout with the same lockfiles)."
	exit 0
fi

# Two sessions starting in one checkout would each wipe the other's install, so the second one leaves it alone.
# A lock left by a killed install counts as stale after 15 minutes.
lock=$marker.lock
find "$lock" -maxdepth 0 -mmin +15 -exec rmdir {} \; 2> /dev/null
if ! mkdir "$lock" 2> /dev/null; then
	echo "Another session is installing dependencies here with \`$*\`. Wait for it before running tests."
	exit 0
fi
trap 'rmdir "$lock" 2> /dev/null' EXIT
# The session that held the lock may have just finished the install.
[ ! -e "$marker" ] || { echo "Dependencies are already installed (\`$*\` ran earlier in this checkout with the same lockfiles)."; exit 0; }

start=$SECONDS
if out=$("$@" 2>&1); then
	touch "$marker"
	echo "Installed dependencies with \`$*\` in $((SECONDS - start))s."
else
	echo "Dependency install \`$*\` failed after $((SECONDS - start))s. Tests may not run. Its output ends with:"
	tail -n 20 <<<"$out"
fi
exit 0
