#!/bin/zsh
# Wraps NetIsland.app in a drag-to-install DMG.
# Usage: tools/make_dmg.sh
# The .app is assembled by build.sh into a staging folder via APP_OUT, so
# signing, the icon and the ActivityKit overlay all follow build.sh exactly.
set -euo pipefail
here=${0:A:h}
repo=${here:h}
name="NetIsland"

ver=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$repo/Info.plist.in")
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT

APP_OUT="$stage/$name.app" "$repo/build.sh"
ln -s /Applications "$stage/Applications"

mkdir -p "$repo/dist"
out="$repo/dist/$name-$ver.dmg"
hdiutil create -volname "$name" -srcfolder "$stage" -ov -format UDZO "$out"
echo "wrote $out"
