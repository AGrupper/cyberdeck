#!/usr/bin/env bash
# Copies the sample app and a red CI run's log into the workspace.
. "$(dirname "${BASH_SOURCE[0]}")/../lib/scaffold.sh"
cp "$(dirname "${BASH_SOURCE[0]}")/ci.log" ci.log
commit "Add the CI log"
