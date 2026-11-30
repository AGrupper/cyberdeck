#!/usr/bin/env bash
# PreToolUse hook for Edit|Write|NotebookEdit. Usage: protect-paths.sh <pattern>...
# Refuses a file edit whose path, relative to the project root, matches a pattern.
# In a pattern, * also matches /. Matching ignores case, because macOS file names do.
# settings.json runs it with onFailure "block", so if this script can't run, the edit is refused too.
set -euo pipefail

input=$(cat)
path=$(jq -r '.tool_input.file_path // .tool_input.notebook_path // empty' <<<"$input")
[ -n "$path" ] || exit 0
root=$(cd "${CLAUDE_PROJECT_DIR:-$(jq -r .cwd <<<"$input")}" && pwd -P)

# Resolve symlinks and .. through the nearest folder that exists, so no other spelling of the path gets past.
case $path in /*) ;; *) path=$root/$path ;; esac
dir=$(dirname "$path") rest=$(basename "$path")
until [ -d "$dir" ]; do
	rest=$(basename "$dir")/$rest
	dir=$(dirname "$dir")
done
real=$(cd "$dir" && pwd -P)/$rest
case $real in "$root"/*) rel=${real#"$root"/} ;; *) exit 0 ;; esac

shopt -s nocasematch
for pattern in "$@"; do
	# shellcheck disable=SC2053 # the pattern is meant to glob
	if [[ $rel == $pattern ]]; then
		jq -n --arg rel "$rel" --arg pattern "$pattern" '{hookSpecificOutput: {
			hookEventName: "PreToolUse",
			permissionDecision: "deny",
			permissionDecisionReason: "\($rel) is a protected path (\($pattern)). It guards the repo'"'"'s own checks or High-risk code, so an agent may not edit it. Stop and ask the owner to make this change."
		}}'
		exit 0
	fi
done
exit 0
