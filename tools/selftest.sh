#!/bin/zsh
# Runs the in-app self-test. Exit code 0 when every check passed.
set -u
rm -rf ~/Library/Saved\ Application\ State/com.nux.netisland.savedState
# A stale instance would double every window the checks look at.
pkill -x NetIsland 2>/dev/null || true
sleep 0.5
~/Applications/NetIsland.app/Contents/MacOS/NetIsland --selftest
