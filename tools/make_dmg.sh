#!/bin/zsh
# Wraps NetIsland.app in a drag-to-install DMG.
# Usage: tools/make_dmg.sh
# The .app is assembled by build.sh into a staging folder via APP_OUT, so
# signing, the icon and the ActivityKit overlay all follow build.sh exactly.
set -euo pipefail
here=${0:A:h}
repo=${here:h}
name="NetIsland"

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT

# build.sh assembles and installs ~/Applications/NetIsland.app (VERSION env
# passes through if set). Copy that built bundle into the staging folder.
"$repo/build.sh"
built="$HOME/Applications/$name.app"
[[ -d "$built" ]] || { echo "build did not produce $built" >&2; exit 1; }
cp -R "$built" "$stage/$name.app"
# Read the version from the built app bundle; Info.plist.in still holds the
# literal placeholder __VERSION__ until build.sh substitutes it.
ver=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$stage/$name.app/Contents/Info.plist")
ln -s /Applications "$stage/Applications"

mkdir -p "$repo/dist"
out="$repo/dist/$name-$ver.dmg"
hdiutil create -volname "$name" -srcfolder "$stage" -ov -format UDZO "$out"
echo "wrote $out"
