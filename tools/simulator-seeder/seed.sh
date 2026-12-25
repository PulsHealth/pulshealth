#!/bin/bash
# seed.sh SIMULATOR WHAT, for example: seed.sh PulsHealth-servers 71.5kg
# WHAT: first | month | heart | run | 71.5kg | delete-71.5kg (see README.md)
set -eu
[ $# -eq 2 ] || { sed -n 2,3p "$0"; exit 1; }
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
exec xcrun simctl openurl "$1" "pulsseed://$2"
