#!/bin/zsh
# Builds the App Store variant of NetIsland and, with --pkg, the installer
# package for App Store Connect. Nothing is uploaded.
#
# The store build differs from the direct release: APP_STORE compiles out the
# self-updater and the nettop sampler, the app is signed with
# NetIsland-entitlements.plist (App Sandbox plus what the optional features
# need, Location among them for the Wi-Fi network name), and both bundles
# carry PrivacyInfo.xcprivacy.
#
# Usage: tools/build_store.sh [--pkg]
#   VERSION=0.7                 marketing version (default 0.1)
#   NI_APP_DIR=…                bundle destination (default .build/store)
#   MAS_SIGN_IDENTITY=…         app signing identity. Default: the first
#                               "Apple Distribution" certificate in the
#                               keychain, else the Developer ID one. The
#                               fallback is enough for a local sandbox test,
#                               NOT for App Store Connect.
#   MAS_INSTALLER_IDENTITY=…    package signing identity
#                               ("3rd Party Mac Developer Installer"), for --pkg.
set -euo pipefail
here=${0:A:h}
repo=${here:A:h}
dest="${NI_APP_DIR:-$repo/.build/store}"
app="$dest/NetIsland.app"

identity="${MAS_SIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
  identity=$(security find-identity -v -p codesigning 2>/dev/null \
    | grep -m1 -o '"Apple Distribution: [^"]*"' | tr -d '"' || true)
fi
if [[ -z "$identity" ]]; then
  identity=$(security find-identity -v -p codesigning 2>/dev/null \
    | grep -m1 -o '"Developer ID Application: [^"]*"' | tr -d '"' || true)
  if [[ -n "$identity" ]]; then
    echo "NOTE: no Apple Distribution certificate in the keychain."
    echo "      Signing with $identity, which is fine for a local sandbox"
    echo "      test but not for App Store Connect. docs/APP-STORE.md has the list."
  fi
fi
[[ -n "$identity" ]] || { echo "no signing identity in the keychain"; exit 1 }

echo "==> build (APP_STORE=1)"
( cd "$repo" && NI_APP_DIR="$dest" APP_STORE=1 SIGN_IDENTITY="$identity" ./build.sh )

# TestFlight and the store expect a provisioning profile in the main bundle
# (altool 90889). It is created once through the App Store Connect API and
# kept out of the repository (docs/APP-STORE.md, "Provisioning profile").
profile="$HOME/.netisland/netisland-appstore.provisionprofile"
[[ -f "$profile" ]] || {
  echo "No App Store provisioning profile at $profile."
  echo "Create one with tools/asc.mjs: docs/APP-STORE.md, 'Provisioning profile'."
  exit 1
}
cp "$profile" "$app/Contents/embedded.provisionprofile"
# TestFlight expects the signature to carry the application identifier that
# the profile names (altool 90886). Xcode injects it; a manual signature adds
# it to a copy of the entitlements, so the file in the repository stays valid
# for the Developer ID signed sandbox tests, which have no profile.
# plutil -extract fails to find this key path on this macOS, plistlib reads
# it fine. The profile is a CMS blob, so security cms decodes it first.
app_identifier=$(security cms -D -i "$profile" 2>/dev/null | python3 -c '
import sys, plistlib
print(plistlib.loads(sys.stdin.buffer.read())["Entitlements"].get("com.apple.application-identifier", ""))')
[[ "$app_identifier" == *.* ]] || { echo "the profile names no application identifier"; exit 1; }
team="${app_identifier%%.*}"
store_entitlements=$(mktemp "${TMPDIR:-/tmp}/netisland-entitlements.XXXXXX")
trap 'rm -f "$store_entitlements"' EXIT
python3 - "$repo/NetIsland-entitlements.plist" "$store_entitlements" "$app_identifier" "$team" <<'PY'
import plistlib, sys
src, dest, identifier, team = sys.argv[1:5]
with open(src, 'rb') as f:
    entitlements = plistlib.load(f)
entitlements['com.apple.application-identifier'] = identifier
entitlements['com.apple.developer.team-identifier'] = team
with open(dest, 'wb') as f:
    plistlib.dump(entitlements, f)
PY

echo "==> sign the app with the store entitlements"
codesign --force --options runtime --timestamp \
  --entitlements "$store_entitlements" --sign "$identity" "$app"
# Signing rewrites CodeResources; keep every file readable (build.sh does
# the same after its own signature, for the same App Store rule).
chmod -R go+rX,go-w "$app"

echo "==> verify what the store would receive"
codesign --verify --deep --strict "$app"
# personal-information.location: a sandboxed app is asked for Location
# permission only with this entitlement, and without the permission macOS
# hands out no Wi-Fi network name.
for key in app-sandbox network.client files.user-selected.read-write personal-information.location; do
  codesign -d --entitlements - "$app" | grep -q "com.apple.security.$key" \
    || { echo "missing entitlement: $key"; exit 1; }
done
[[ -f "$app/Contents/Resources/PrivacyInfo.xcprivacy" ]] || { echo "no privacy manifest in the app"; exit 1 }
if /usr/libexec/PlistBuddy -c "Print :NetIslandUpdateFeedURL" "$app/Contents/Info.plist" >/dev/null 2>&1; then
  echo "the store build must not carry an update feed URL"; exit 1
fi
if strings "$app/Contents/MacOS/NetIsland" | grep -q "Check for Updates"; then
  echo "the store build still contains the updater"; exit 1
fi
echo "    OK: sandboxed bundle at $app"
echo "    test it with: NI_APP=\"$app\" tools/selftest.sh   (sign the test copy"
echo "    with the temporary-exception entitlement for the result file first:"
echo "    docs/APP-STORE.md, 'Testing the sandboxed build')"

if [[ " $* " == *" --pkg "* ]]; then
  installer="${MAS_INSTALLER_IDENTITY:-}"
  if [[ -z "$installer" ]]; then
    # The installer certificate signs packages, not code, so it is listed
    # under the basic policy and never under `-p codesigning`.
    installer=$(security find-identity -v -p basic 2>/dev/null \
      | grep -m1 -o '"3rd Party Mac Developer Installer: [^"]*"' | tr -d '"' || true)
  fi
  [[ -n "$installer" ]] || {
    echo "No Mac Installer Distribution certificate in the keychain."
    echo "Create one at developer.apple.com -> Certificates, Identifiers & Profiles"
    echo "-> Certificates -> + -> Mac Installer Distribution, then download and"
    echo "double-click the .cer. The app certificate is separate: Apple Distribution."
    exit 1
  }
  version=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$app/Contents/Info.plist")
  mkdir -p "$repo/.release/store"
  pkg="$repo/.release/store/NetIsland-$version.pkg"
  echo "==> package $pkg"
  productbuild --sign "$installer" --component "$app" /Applications "$pkg"
  pkgutil --check-signature "$pkg" | head -4
  echo
  echo "upload with Transporter: iTMSTransporter -m upload -asset \"$pkg\""
  echo "or drop the package into Transporter.app. Nothing was uploaded."
fi
