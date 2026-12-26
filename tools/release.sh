#!/bin/zsh
# Cuts a release: build, notarize, staple, sign. Nothing is published.
#
# A build Apple has not notarized is refused at every step below, so a
# package Gatekeeper would block cannot come out of this script. Signing and
# notarizing run on this Mac only: the Developer ID key and the App Store
# Connect API key never enter CI (docs/RELEASE.md).
#
# Usage: tools/release.sh <version> [notes]
#   NOTARY_PROFILE   keychain profile that holds the App Store Connect API key
#                    for notarytool (default NetIslandNotary; see docs/RELEASE.md)
#   UPDATE_FEED_URL  manifest url (default: the canonical GitHub feed)
#
# Leaves the two release assets in .release/ and prints the command that
# publishes them. It does not run it.
set -euo pipefail
here=${0:A:h}
repo=${here:A:h}
version=${1:?usage: tools/release.sh <version> [notes]}
notes=${2:-}
feed=${UPDATE_FEED_URL:-https://github.com/ohwald/NetIsland/releases/latest/download/latest.json}
profile=${NOTARY_PROFILE:-NetIslandNotary}
app=$HOME/Applications/NetIsland.app

[[ "$version" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || { echo "version must look like 1.2 or 1.2.0"; exit 1 }
[[ "$feed" == https://*/latest.json ]] || { echo "UPDATE_FEED_URL must be the manifest url ending in /latest.json"; exit 1 }
command -v jq >/dev/null || { echo "jq is required"; exit 1 }
xcrun --find notarytool >/dev/null 2>&1 || { echo "notarytool needs Xcode"; exit 1 }

echo "==> build $version"
( cd "$repo" && VERSION="$version" UPDATE_FEED_URL="$feed" ./build.sh )

echo "==> the build has to be release-grade before anything is sent to Apple"
signature=$(codesign -dv --verbose=2 "$app" 2>&1)
[[ "$signature" == *"Authority=Developer ID Application:"* ]] || {
  echo "not signed with a Developer ID Application certificate; Gatekeeper would block this build"; exit 1 }
[[ "$signature" == *"flags=0x10000(runtime)"* ]] || { echo "built without the hardened runtime"; exit 1 }
[[ -d "$app/Contents/PlugIns/NetIslandActivity.appex" ]] || { echo "no Live Activity plug-in in the bundle"; exit 1 }

work=$(mktemp -d "${TMPDIR:-/tmp}/netisland-release.XXXXXX")
trap 'rm -rf "$work"' EXIT
staging="$repo/.release"
mkdir -p "$staging"
zip="$staging/NetIsland-$version.zip"
rm -f "$zip" "$staging/latest.json"
built="$work/NetIsland.app"
ditto "$app" "$built"
xattr -cr "$built"

echo "==> notarize (Apple takes a minute or two)"
submitted="$work/NetIsland-$version-submitted.zip"
ditto -c -k --sequesterRsrc --keepParent "$built" "$submitted"
# With --output-format json the verdict is the only thing on stdout.
xcrun notarytool submit "$submitted" --keychain-profile "$profile" --wait \
  --output-format json > "$work/notary.json" 2> "$work/notary.log" || true
# Not `status`: zsh reserves that name.
notary_status=$(jq -r '.status // "missing"' "$work/notary.json" 2>/dev/null || echo missing)
[[ "$notary_status" == "Accepted" ]] || {
  cat "$work/notary.log"
  echo "notarization ended with status \"$notary_status\"; nothing was produced"
  exit 1
}

echo "==> staple the ticket into the app, so Gatekeeper accepts it offline"
xcrun stapler staple "$built" > "$work/staple.log" 2>&1 || { cat "$work/staple.log"; exit 1 }
verdict=$(spctl -a -t exec -vv "$built" 2>&1 | tr '\n' ' ')
[[ "$verdict" == *accepted* && "$verdict" == *"Notarized Developer ID"* ]] || {
  echo "Gatekeeper does not accept the stapled build: $verdict"; exit 1 }

echo "==> sign the update manifest (the zip is built from the stapled app)"
RELEASE_APP="$built" UPDATE_FEED_URL="$feed" "$here/sign_update.sh" "$version" "$notes" | sed 's/^/    /'

echo "==> verify what will be published"
unpacked="$work/unpacked"
mkdir -p "$unpacked"
ditto -x -k "$zip" "$unpacked"
shipped="$unpacked/NetIsland.app"
shipped_verdict=$(spctl -a -t exec -vv "$shipped" 2>&1 | tr '\n' ' ')
[[ "$shipped_verdict" == *accepted* && "$shipped_verdict" == *"Notarized Developer ID"* ]] || {
  echo "the app inside $zip is not accepted by Gatekeeper: $shipped_verdict"; exit 1 }
shipped_version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$shipped/Contents/Info.plist")
[[ "$shipped_version" == "$version" ]] || { echo "the zip holds $shipped_version, asked for $version"; exit 1 }
[[ $(shasum -a 256 "$zip" | awk '{print $1}') == "$(jq -r .sha256 "$staging/latest.json")" ]] || {
  echo "the manifest's sha256 does not match $zip"; exit 1 }
(cd "$repo" && swift tools/verify_manifest.swift .release/latest.json Sources/NetIslandKit/Updater/UpdateTrust.swift) \
  || { echo "the manifest does not verify against the compiled public keys"; exit 1 }

echo
echo "ready (nothing has been published):"
echo "  $zip"
echo "  $staging/latest.json"
echo "publish with:"
echo "  gh release create v$version '$zip' '$staging/latest.json' --title 'NetIsland $version' --notes '…'"
