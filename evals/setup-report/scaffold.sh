#!/usr/bin/env bash
# Copies the report project, which has no server and no dependencies, and commits it.
set -euo pipefail
cp -R "$(cd "$(dirname "${BASH_SOURCE[0]}")/../fixtures/report-app" && pwd)/." .
git init -q -b main && git add -A
git -c user.name="Shop Dev" -c user.email=dev@example.com -c commit.gpgsign=false -c core.hooksPath=/dev/null commit -q -m "Shop report"
