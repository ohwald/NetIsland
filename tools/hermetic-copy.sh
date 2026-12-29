#!/bin/zsh
# Makes a copy of a built app that shares nothing with the NetIsland in
# the menu bar:
#   - its own bundle identifier, so its own Settings domain and window state;
#   - no netisland:// URL scheme, so the capsule's links still open the real app;
#   - no capsule extension.
# Signed ad hoc, so without entitlements: the copy runs outside the sandbox
# whatever the build was signed with. NI_HERMETIC_ENTITLEMENTS=<plist> signs
# it with entitlements instead, for testing a sandboxed build as the sandbox
# has it. Prints the copy's executable path.
# Usage: tools/hermetic-copy.sh <NetIsland.app> <destination.app>
set -euo pipefail
src=$1; dest=$2
plist="$dest/Contents/Info.plist"
ditto "$src" "$dest"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier com.nux.netisland.automation" "$plist"
/usr/libexec/PlistBuddy -c "Delete :CFBundleURLTypes" "$plist" 2>/dev/null || true
rm -rf "$dest/Contents/PlugIns"
# Editing Info.plist breaks the signature that covers it.
if [[ -n "${NI_HERMETIC_ENTITLEMENTS:-}" ]]; then
  codesign --force --sign - --entitlements "$NI_HERMETIC_ENTITLEMENTS" "$dest" 2>/dev/null
else
  codesign --force --sign - "$dest" 2>/dev/null
fi
exe=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$plist")
echo "$dest/Contents/MacOS/$exe"
