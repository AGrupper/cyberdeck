#!/usr/bin/env bash
# Prints whether a verify skill was written anywhere once the agent is done: in the checkout, in a worktree under it,
# or committed on any branch. The kit works on a task branch, so the main checkout alone misses it.
set -uo pipefail
p=.claude/skills/verify/SKILL.md
if find . -path ./node_modules -prune -o -path "*/$p" -print -quit 2> /dev/null | grep -q . ||
	[ -n "$(git log --all --format=%H -1 -- "$p" 2> /dev/null)" ]; then
	echo "verify skill: found"
else
	echo "verify skill: none"
fi
