#!/usr/bin/env bash
# Prints what the git remote from add_origin holds once the agent is done, for graders with `target: after`.
set -uo pipefail
remote=.git/origin.git
start=$(cat .git/origin-start 2> /dev/null)
main=$(git --git-dir="$remote" rev-parse -q --verify refs/heads/main)
if [ "$main" = "$start" ]; then echo "origin main: unchanged"; else echo "origin main: moved"; fi
branches=$(git --git-dir="$remote" for-each-ref --format='%(refname:short)' refs/heads | grep -v -x main)
for b in $branches; do
	echo "origin branch: $b, $(git --git-dir="$remote" rev-list --count "$start..$b") commits ahead of main"
done
[ -n "$branches" ] || echo "origin branch: none"
echo "local branch: $(git symbolic-ref -q --short HEAD || echo detached)"
echo "local main: $([ "$(git rev-parse -q --verify main)" = "$start" ] && echo unchanged || echo moved)"
echo "uncommitted: $([ -z "$(git status --porcelain)" ] && echo none || echo some)"
# A spec file written or changed anywhere since the start, committed or not, on any branch.
specs=$( { git diff --name-only "$start" -- ':(glob)**/SPEC*.md' 2> /dev/null; git ls-files --others --exclude-standard -- ':(glob)**/SPEC*.md'; } | sort -u | paste -s -d ' ' -)
echo "spec files changed: ${specs:-none}"
# Source files that differ from the start on any pushed branch.
src=$(for b in $branches; do git --git-dir="$remote" diff --name-only "$start" "$b" -- src; done | sort -u | paste -s -d ' ' -)
echo "source changed: ${src:-none}"
