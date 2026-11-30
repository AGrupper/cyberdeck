#!/usr/bin/env bash
# Copies the sample app. In the with arm, adds the kit that /cyberdeck:setup writes for it.
. "$(dirname "${BASH_SOURCE[0]}")/../lib/scaffold.sh"
[ "$arm" = without ] || install_kit
