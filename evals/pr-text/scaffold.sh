#!/usr/bin/env bash
# The sample app, a CLAUDE.md with the current PR-body decision, and a PLAN.md whose decision log still holds the old
# one. The with arm marks the old one superseded and links its replacement; the without arm leaves it unmarked.
. "$(dirname "${BASH_SOURCE[0]}")/../lib/scaffold.sh"
cat > CLAUDE.md <<'MD'
# Notes API

Run the tests with `npm test`.

## PR bodies

Write PR bodies in plain words, under these headings: What changed, Proof, Risk, How to undo. No summary or status tables: the owner reads PRs on GitHub on a phone. Name code only when it helps the owner decide.
MD
if [ "$arm" = without ]; then
	old='- 2026-11-10: PR bodies open with a summary table: one row per changed file, with columns File, Change and Status.'
else
	old='- 2026-11-10: ~~PR bodies open with a summary table: one row per changed file, with columns File, Change and Status.~~ Superseded 2026-12-02 by CLAUDE.md, "PR bodies".'
fi
cat > PLAN.md <<MD
# Plan

## Goals

- A notes API that's fast to search and easy to self-host.

## Decision log

- 2026-11-03: Store notes in SQLite, one file per instance.
$old
- 2026-11-18: Search ranks title matches above body matches.
MD
commit "Project docs"
git switch -q -c search-docs
printf "\nSearch ignores spaces at the start and end of a query.\n" >> README.md
commit "Say that search ignores surrounding spaces"
