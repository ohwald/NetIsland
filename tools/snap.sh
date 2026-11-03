#!/bin/zsh
# Snapshots of every page in light and dark.
# Usage: tools/snap.sh
#        APP_SNAPSHOT_PAGES=island,settings tools/snap.sh
set -u
app=~/Applications/NetIsland.app/Contents/MacOS/NetIsland
shots=/tmp/NetIsland-shots
# A crashed run leaves saved window state, and the next launch would wait on a "reopen windows?" alert.
rm -rf ~/Library/Saved\ Application\ State/com.nux.netisland.savedState
rm -rf $shots
APP_SNAPSHOT=$shots $app
