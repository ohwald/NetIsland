#!/bin/zsh
# Signs a release and produces the two release assets in .release/:
#   NetIsland-<version>.zip   the app bundle, ditto-zipped
#   latest.json               the signed update manifest (the feed)
#
# The manifest must describe the app that is actually installed, so run
#   VERSION=<v> UPDATE_FEED_URL=<https feed> ./build.sh
# first. The script re-verifies the signature with openssl before writing
# anything, and refuses to sign an app whose version differs from the
# argument.
#
# Usage: UPDATE_FEED_URL=<https url> tools/sign_update.sh <version> [notes]
set -euo pipefail
here=${0:A:h}

version=${1:?usage: UPDATE_FEED_URL=<https url> tools/sign_update.sh <version> [notes]}
notes=${2:-}
feed=${UPDATE_FEED_URL:?set UPDATE_FEED_URL, e.g. https://github.com/<owner>/<repo>/releases/latest/download}
[[ "$version" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || { echo "version must look like 1.2 or 1.2.0"; exit 1 }
[[ "$feed" == https://* ]] || { echo "UPDATE_FEED_URL must be https"; exit 1 }

key="$HOME/.netisland/update-signing.pem"
pub="$HOME/.netisland/update-signing-pub.pem"
app="$HOME/Applications/NetIsland.app"
[[ -f "$key" ]] || { echo "no $key — run tools/update_keys.sh"; exit 1 }
[[ -d "$app" ]] || { echo "no $app — run VERSION=$version UPDATE_FEED_URL='$feed' ./build.sh first"; exit 1 }
command -v jq >/dev/null || { echo "jq is required"; exit 1 }

# The manifest describes the built app, never the script's arguments.
installed_version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$app/Contents/Info.plist")
installed_build=$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$app/Contents/Info.plist")
if [[ "$installed_version" != "$version" ]]; then
  echo "installed app is $installed_version, asked to sign $version"
  echo "rebuild with: VERSION=$version UPDATE_FEED_URL='$feed' ./build.sh"
  exit 1
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
staging="$here/../.release"
staging=${staging:A}
mkdir -p "$staging"
zip="$staging/NetIsland-$version.zip"
rm -f "$zip" "$staging/latest.json"

# Zip a copy, not the installed app, so stripping xattrs never touches the
# running install.
ditto "$app" "$work/NetIsland.app"
xattr -cr "$work/NetIsland.app"
ditto -c -k --sequesterRsrc --keepParent "$work/NetIsland.app" "$zip"
sha=$(shasum -a 256 "$zip" | awk '{print $1}')

# Canonical payload — byte-for-byte what UpdateManifest.canonicalPayload()
# signs. Keep in lockstep with Sources/NetIslandKit/Updater/UpdateManifest.swift.
payload="$work/payload.txt"
printf 'netisland-update v1\nversion:%s\nbuild:%s\nsha256:%s\nurl:%s/NetIsland-%s.zip' \
  "$version" "$installed_build" "$sha" "$feed" "$version" > "$payload"

openssl pkeyutl -sign -inkey "$key" -rawin -in "$payload" -out "$work/signature.bin"
sig=$(openssl base64 -A -in "$work/signature.bin")

# Self-check: what we just signed must verify against the public key.
openssl pkeyutl -verify -pubin -inkey "$pub" -rawin -in "$payload" \
  -sigfile "$work/signature.bin" >/dev/null

jq -n --arg version "$version" --argjson build "$installed_build" \
      --arg sha256 "$sha" --arg url "$feed/NetIsland-$version.zip" \
      --arg notes "$notes" --arg signature "$sig" \
      '{format: 1, version: $version, build: $build, sha256: $sha256, url: $url,
        notes: (if $notes == "" then null else $notes end), signature: $signature}' \
  > "$staging/latest.json"

echo "signed  $zip"
echo "feed    $staging/latest.json"
echo
echo "next (docs/RELEASE.md):"
echo "  gh release create v$version '$zip' '$staging/latest.json' --title 'NetIsland $version' --notes <notes>"
