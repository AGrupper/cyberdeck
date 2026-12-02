#!/usr/bin/env bash
# SessionStart hook. Usage: session-start-install.sh <install command> [arg...]
# Installs dependencies in cloud sessions (CLAUDE_CODE_REMOTE=true) and in linked git worktrees, such as `claude -w`
# makes. A worktree inside the main checkout would otherwise borrow the parent's packages through the parent folder.
# The main checkout of a local session skips it.
# It skips the install when the command and the lockfiles haven't changed since the last one on this machine.
# What it prints goes into Claude's context, so the session knows whether the install worked.
set -uo pipefail

cat > /dev/null
cd "${CLAUDE_PROJECT_DIR:-.}" || exit 0
if [ "${CLAUDE_CODE_REMOTE:-}" != true ]; then
	gitdir=$(git rev-parse --path-format=absolute --git-dir 2> /dev/null) || exit 0
	[ "$gitdir" != "$(git rev-parse --path-format=absolute --git-common-dir)" ] || exit 0
fi

sha() { if command -v sha256sum > /dev/null; then sha256sum; else shasum -a 256; fi | cut -c1-16; }
key=$({
	printf '%s\n' "$PWD" "$*"
	cat package-lock.json pnpm-lock.yaml yarn.lock bun.lock requirements.txt uv.lock poetry.lock Cargo.lock go.sum 2> /dev/null
} | sha)
marker=${TMPDIR:-/tmp}/cyberdeck-install-$key
if [ -e "$marker" ]; then
	echo "Dependencies are already installed (\`$*\` ran earlier on this machine with the same lockfiles)."
	exit 0
fi

start=$SECONDS
if out=$("$@" 2>&1); then
	touch "$marker"
	echo "Installed dependencies with \`$*\` in $((SECONDS - start))s."
else
	echo "Dependency install \`$*\` failed after $((SECONDS - start))s. Tests may not run. Its output ends with:"
	tail -n 20 <<<"$out"
fi
exit 0
