#!/usr/bin/env bash
# Waits until a PR's head commit has every check finished and the PR review's statuses (cyberdeck/review and
# cyberdeck/security) set, then prints each result. Exit 0: all green. Exit 1: something is red, or the PR is a draft
# (the review skips drafts). Exit 75: still waiting after the time limit, so run it again. A push restarts the wait on
# the new head commit, since it rereads the PR each round.
# Usage: .claude/hooks/wait-review.sh [PR number]   (default: the open PR from this branch)
# It reads GitHub only through gh api, so it also works where gh pr is blocked (cloud sessions). WAIT_REVIEW_SECONDS
# sets the time limit (default 540, under a Bash call's 10-minute cap), WAIT_REVIEW_POLL the pause between rounds.
set -uo pipefail
gh=${WAIT_REVIEW_GH:-gh}
limit=${WAIT_REVIEW_SECONDS:-540}
poll=${WAIT_REVIEW_POLL:-20}

repo=$(git remote get-url origin 2> /dev/null | sed -E 's#\.git$##; s#/$##; s#^.*[:/]([^/:]+/[^/]+)$#\1#')
[ -n "$repo" ] || { echo "wait-review: this checkout has no origin remote."; exit 1; }
pr=${1:-}
if [ -z "$pr" ]; then
	branch=$(git symbolic-ref --short -q HEAD) || { echo "wait-review: not on a branch. Pass the PR number."; exit 1; }
	pr=$($gh api "repos/$repo/pulls?head=${repo%%/*}:$branch&state=open" --jq '.[0].number // empty' 2> /dev/null)
	[ -n "$pr" ] || { echo "wait-review: no open PR from $branch. Pass the PR number."; exit 1; }
fi
case $pr in *[!0-9]* | "") echo "wait-review: $pr isn't a PR number."; exit 1 ;; esac

start=$(date +%s)
while :; do
	info=$($gh api "repos/$repo/pulls/$pr" --jq '[.head.sha, (.draft | tostring), .state] | @tsv' 2> /dev/null) || info=
	IFS=$'\t' read -r sha draft state <<<"$info"
	if [ -n "${sha:-}" ]; then
		if [ "$draft" = true ]; then
			echo "PR #$pr is a draft, and the PR review skips drafts. Mark it ready for review (gh api -X POST repos/$repo/pulls/$pr/ccr/ready_for_review in the cloud, gh pr ready $pr elsewhere), then run this again."
			exit 1
		fi
		[ "$state" = open ] || { echo "PR #$pr is $state."; exit 1; }
		runs=$($gh api "repos/$repo/commits/$sha/check-runs?per_page=100" --jq '.check_runs[] | [.name, .status, (.conclusion // "")] | @tsv' 2> /dev/null)
		statuses=$($gh api "repos/$repo/commits/$sha/status" --jq '.statuses[] | [.context, .state, (.description // "")] | @tsv' 2> /dev/null)
		review=$(awk -F'\t' '$1 == "cyberdeck/review"' <<<"$statuses")
		security=$(awk -F'\t' '$1 == "cyberdeck/security"' <<<"$statuses")
		running=$(awk -F'\t' 'NF && $2 != "completed"' <<<"$runs")
		pending=$(awk -F'\t' 'NF && $2 == "pending"' <<<"$statuses")
		if [ -n "$review" ] && [ -n "$security" ] && [ -z "$running" ] && [ -z "$pending" ]; then
			echo "PR #$pr, head commit $sha:"
			red=0
			while IFS=$'\t' read -r name _ conclusion; do
				[ -n "$name" ] || continue
				echo "  $name: $conclusion"
				case $conclusion in success | neutral | skipped) ;; *) red=1 ;; esac
			done <<<"$runs"
			while IFS=$'\t' read -r name st desc; do
				[ -n "$name" ] || continue
				echo "  $name: $st${desc:+ ($desc)}"
				[ "$st" = success ] || red=1
			done <<<"$statuses"
			if [ $red = 0 ]; then
				echo "All green, and the PR review ran on the head commit."
				exit 0
			fi
			echo "Something is red. Read the PR review's comment, fix the PR's own failures, push, and run this again."
			exit 1
		fi
	fi
	if [ $(($(date +%s) - start)) -ge "$limit" ]; then
		echo "PR #$pr: still waiting after ${limit}s (head ${sha:-unknown}: review ${review:+set}${review:-not set}, checks running: $(awk -F'\t' 'NF {print $1}' <<<"${running:-}" | tr '\n' ' ')). Run this again."
		exit 75
	fi
	sleep "$poll"
done
