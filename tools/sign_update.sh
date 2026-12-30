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
# Usage: UPDATE_FEED_URL=<manifest https url> tools/sign_update.sh <version> [notes]
#
# UPDATE_FEED_URL is the MANIFEST url the app fetches (…/latest.json); the
# zip asset url is derived from its directory. Same contract as build.sh.
# UPDATE_SIGNING_KEY selects the private key (default update-signing.pem;
# point it at update-signing.previous.pem while rotating).
set -euo pipefail
here=${0:A:h}

version=${1:?usage: UPDATE_FEED_URL=<manifest https url> tools/sign_update.sh <version> [notes]}
notes=${2:-}
feed=${UPDATE_FEED_URL:?set UPDATE_FEED_URL to the manifest url, e.g. https://github.com/<owner>/<repo>/releases/latest/download/latest.json}
[[ "$version" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || { echo "version must look like 1.2 or 1.2.0"; exit 1 }
[[ "$feed" == https://*/latest.json ]] || { echo "UPDATE_FEED_URL must be the manifest url ending in /latest.json"; exit 1 }
feed_dir=${feed:h}

key="${UPDATE_SIGNING_KEY:-$HOME/.netisland/update-signing.pem}"
# RELEASE_APP packages another copy than the installed one — tools/release.sh
# points it at the stapled build.
app="${RELEASE_APP:-$HOME/Applications/NetIsland.app}"
[[ -f "$key" ]] || { echo "no $key — run tools/update_keys.sh"; exit 1 }
# The key's public half must be compiled into the app, or every installed
# copy would refuse the manifest we are about to sign.
raw=$(openssl pkey -in "$key" -pubout -outform DER 2>/dev/null | tail -c 32 | base64)
trust="$here/../Sources/NetIslandKit/Updater/UpdateTrust.swift"
if ! grep -qF "\"$raw\"" "$trust"; then
  echo "this key's public key is not in UpdateTrust.swift — every app would refuse the manifest"
  echo "paste it into rawPublicKeys: \"$raw\","
  exit 1
fi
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
  "$version" "$installed_build" "$sha" "$feed_dir" "$version" > "$payload"

openssl pkeyutl -sign -inkey "$key" -rawin -in "$payload" -out "$work/signature.bin"
sig=$(openssl base64 -A -in "$work/signature.bin")

notes_sig=""
if [[ -n "$notes" ]]; then
  notes_payload="$work/notes-payload.txt"
  printf 'netisland-update-notes v1\n%s' "$notes" > "$notes_payload"
  openssl pkeyutl -sign -inkey "$key" -rawin -in "$notes_payload" -out "$work/notes-signature.bin"
  notes_sig=$(openssl base64 -A -in "$work/notes-signature.bin")
fi

# Self-check: what we just signed must verify against the key's public half.
openssl pkey -in "$key" -pubout -out "$work/pub.pem"
openssl pkeyutl -verify -pubin -inkey "$work/pub.pem" -rawin -in "$payload" \
  -sigfile "$work/signature.bin" >/dev/null
if [[ -n "$notes" ]]; then
  openssl pkeyutl -verify -pubin -inkey "$work/pub.pem" -rawin -in "$work/notes-payload.txt" \
    -sigfile "$work/notes-signature.bin" >/dev/null
fi

jq -n --arg version "$version" --argjson build "$installed_build" \
      --arg sha256 "$sha" --arg url "$feed_dir/NetIsland-$version.zip" \
      --arg notes "$notes" --arg signature "$sig" --arg notes_signature "$notes_sig" \
      '{format: 1, version: $version, build: $build, sha256: $sha256, url: $url,
        notes: (if $notes == "" then null else $notes end),
        notesSignature: (if $notes_signature == "" then null else $notes_signature end),
        signature: $signature}' \
  > "$staging/latest.json"

echo "signed  $zip"
echo "feed    $staging/latest.json"
echo
echo "next (docs/RELEASE.md):"
echo "  gh release create v$version '$zip' '$staging/latest.json' --title 'NetIsland $version' --notes <notes>"
