#!/usr/bin/env bash
# Copies the sample app with the kit setup writes for it, then a git remote to push to. The kit is this release's in
# the with arm, and the baseline release's in the without arm (paired.sh sets CYBERDECK_SETUP).
. "$(dirname "${BASH_SOURCE[0]}")/../lib/scaffold.sh"
install_kit
add_origin
