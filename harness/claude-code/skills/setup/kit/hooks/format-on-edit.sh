#!/usr/bin/env bash
# PostToolUse hook for Edit|Write. Usage: format-on-edit.sh <formatter> [arg...]
# Runs the formatter on the file Claude just edited, with the file's path as the last argument.
# It never blocks. A file the formatter doesn't handle is left as it was.
# Files under .claude/ are skipped: formatters can rewrite the frontmatter of skills and agents so they no longer load.
set -uo pipefail

path=$(jq -r '.tool_input.file_path // empty')
[ -n "$path" ] && [ -f "$path" ] || exit 0
cd "${CLAUDE_PROJECT_DIR:-.}" || exit 0
case $(cd "$(dirname "$path")" && pwd -P)/ in "$(pwd -P)"/.claude/*) exit 0 ;; "$(pwd -P)"/*) ;; *) exit 0 ;; esac

"$@" "$path" > /dev/null 2>&1
exit 0
