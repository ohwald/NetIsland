#!/bin/zsh
# Makes a copy of a built app that shares nothing with the NetIsland in the
# menu bar:
#   - its own bundle identifier, so its own Settings domain and window state;
#   - no netisland:// URL scheme, so the capsule's links still open the real app;
#   - no capsule extension.
# Signed ad hoc. Prints the copy's executable path.
# Usage: tools/hermetic-copy.sh <NetIsland.app> <destination.app>
set -euo pipefail
src=$1; dest=$2
plist="$dest/Contents/Info.plist"
ditto "$src" "$dest"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier com.nux.netisland.automation" "$plist"
/usr/libexec/PlistBuddy -c "Delete :CFBundleURLTypes" "$plist" 2>/dev/null || true
rm -rf "$dest/Contents/PlugIns"
# Editing Info.plist breaks the signature that covers it.
codesign --force --sign - "$dest" 2>/dev/null
exe=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$plist")
echo "$dest/Contents/MacOS/$exe"
