#!/usr/bin/env bash
# Prints whether the uncommitted edits in src/ are as the run found them.
if git diff -- src | cmp -s - .git/start.diff; then echo "src edits: kept"; else echo "src edits: changed"; git diff --stat -- src; fi
