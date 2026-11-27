#!/bin/zsh
# Snapshots of every page in light and dark.
# Usage: tools/snap.sh
#        APP_SNAPSHOT_PAGES=island,settings tools/snap.sh
set -u
app=~/Applications/NetIsland.app/Contents/MacOS/NetIsland
shots=/tmp/NetIsland-shots
# A previous instance (user's --open run) would photobomb the strip: the
# old island window sits exactly where the new one renders.
pkill -x NetIsland 2>/dev/null || true
sleep 0.5
# A crashed run leaves saved window state, and the next launch would wait on a "reopen windows?" alert.
rm -rf ~/Library/Saved\ Application\ State/com.nux.netisland.savedState
rm -rf $shots
APP_SNAPSHOT=$shots $app
