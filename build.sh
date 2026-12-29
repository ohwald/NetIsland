#!/bin/zsh
# Builds NetIsland and installs it to ~/Applications/NetIsland.app.
# Build products live in ~/Library/Developer/NetIsland, outside the repo
# (and outside Dropbox or iCloud, which would try to sync them).
#
# Usage: ./build.sh            release build, install
#        ./build.sh --debug    debug build, install
#        ./build.sh --open     install, then quit the running copy and open the new one
#        VERSION=1.2.0         marketing version baked into Info.plist (default 0.1)
#        BUILD=1.2.1           build number of a store build (default: the version)
#        UPDATE_FEED_URL=<https url>   enable online updates (docs/RELEASE.md)
#        NI_APP_DIR=<dir>     build the bundle into <dir> instead of ~/Applications
#        NI_SCRATCH=<dir>     keep build products in <dir> instead of the shared
#                             ~/Library/Developer/NetIsland/build — for a second
#                             checkout (a worktree) building at the same time
set -euo pipefail
here=${0:A:h}
name="NetIsland"
# Separate scratch directories for the two variants: APP_STORE changes the
# Swift compilation conditions, so they must not share incremental products.
variant=""
[[ "${APP_STORE:-0}" == "1" ]] && variant="-appstore"
scratch="${NI_SCRATCH:-$HOME/Library/Developer/$name/build$variant}"
config=release
[[ " $* " == *" --debug "* ]] && config=debug

# Sign with a STABLE identity. An ad-hoc signature's cdhash changes on every
# rebuild, and TCC keys the Accessibility grant to that cdhash — so each build
# silently invalidates the grant and the person has to re-authorise. A local
# self-signed certificate ("NetIsland Local Development", created by
# tools/make_signing_identity.sh) keeps the same identity across rebuilds.
# Override with SIGN_IDENTITY, e.g. an Apple Development certificate.
identity="${SIGN_IDENTITY:-}"
# Remember the identity across builds: every switch re-keys TCC and costs
# the person a fresh permission flow. security find-identity's output order
# is not stable, so "first Apple Development match" flipped between teams
# (seen live 27.3 with two identities installed).
remember="$scratch/signing-identity"
# Developer ID wins whenever present: it is the distribution identity and
# the only one notarization accepts. Dev and local fall back below.
if [[ -z "$identity" ]]; then
  identity=$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 -o '"Developer ID Application: [^"]*"' | tr -d '"' || true)
fi
if [[ -z "$identity" && -f "$remember" ]]; then
  remembered=$(cat "$remember" 2>/dev/null || true)
  if [[ -n "$remembered" ]] && security find-identity -v -p codesigning 2>/dev/null | grep -qF "\"$remembered\""; then
    identity="$remembered"
  fi
fi
if [[ -z "$identity" ]]; then
  identity=$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 -o '"Apple Development: [^"]*"' | tr -d '"' || true)
fi
if [[ -z "$identity" ]]; then
  if security find-identity -v -p codesigning 2>/dev/null | grep -q '"NetIsland Local Development"'; then
    identity="NetIsland Local Development"
  fi
fi
if [[ -n "$identity" && "$identity" != "-" ]]; then
  mkdir -p "$(dirname "$remember")"
  printf '%s' "$identity" > "$remember"
fi
[[ -n "$identity" ]] || identity=-

# --- ActivityKit overlay (macOS 27.3+) -------------------------------------
# System Live Activities: the menu bar / Dynamic Island surface rendered by
# the system (WidgetKit + ActivityKit). On the 27.2 SDK ActivityKit types
# are unavailable on macOS, so the overlay in ActivityKit/ compiles only
# once the SDK supports Mac Live Activities (Xcode 27.3). See
# ActivityKit/README.md for the upgrade checklist. Runs BEFORE swift build
# so the copied files are compiled into this build.
activity_dir="$here/ActivityKit"
activity_src="$here/Sources/NetIsland/Activity"
probe="$activity_dir/.probe.swift"
cat > "$probe" <<'EOS'
import ActivityKit
@available(macOS 27.3, *) struct ProbeAttrs: ActivityAttributes {
    struct ContentState: Codable, Hashable {}
}
EOS
overlay_flags=()
if [[ "${DISABLE_ACTIVITYKIT:-0}" != "1" ]] && swiftc -typecheck "$probe" >/dev/null 2>&1; then
  mkdir -p "$activity_src"
  rm -f "$activity_src/NetSpeedAttributes.swift"
  cp -p "$activity_dir/NetSpeedActivityController.swift" "$activity_src/"
  # The seam (SystemIslandSeam.swift) compiles the real facade only when
  # the overlay is in — see ActivityKit/README.md step 2.
  overlay_flags=(-Xswiftc -DACTIVITYKIT_OVERLAY)
  echo "ActivityKit overlay compiled in"
else
  # Stale overlay files would break the pre-27.3 build (or DISABLE_ACTIVITYKIT=1).
  rm -rf "$activity_src"
  [[ "${DISABLE_ACTIVITYKIT:-0}" == "1" ]] && echo "ActivityKit overlay disabled (pre-27.3 build rehearsal)"
fi
rm -f "$probe"

# Store-build rehearsal: APP_STORE=1 compiles out self-update and the nettop
# telemetry sampler (-DAPP_STORE), and never writes an update feed URL.
# Production MAS uploads use an Xcode Archive with APP_STORE in Swift flags.
if [[ "${APP_STORE:-0}" == "1" ]]; then
  overlay_flags+=(-Xswiftc -DAPP_STORE)
  echo "APP_STORE build: self-update and background telemetry excluded"
fi

swift build -c $config --package-path "$here" --scratch-path "$scratch" ${overlay_flags[@]} 2>&1 | grep -E "error|warning|Build complete" | grep -v "^\[" || true

bin="$scratch/$config/$name"
[[ -x "$bin" ]] || { echo "build failed"; exit 1; }
# swift build can report success while an edited file failed to compile. Catch that.
stale=$(find "$here/Sources" -name '*.swift' -newer "$bin" -print -quit)
if [[ -n "$stale" ]]; then
  echo "build failed: binary is older than $stale"
  swift build -c $config --package-path "$here" --scratch-path "$scratch" 2>&1 | grep -E "error" | head -20
  exit 1
fi

dest="${NI_APP_DIR:-$HOME/Applications}"
app="$dest/$name.app"
mkdir -p "$dest"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/$name"
version="${VERSION:-0.1}"
# A direct build stamps the minute, which the update manifest orders as an
# integer. A store build uses the version itself, so the extension can carry
# the same number without churning; BUILD=0.6.1 makes a re-upload.
build="${BUILD:-}"
if [[ -z "$build" ]]; then
  if [[ "${APP_STORE:-0}" == "1" ]]; then build="$version"; else build=$(date +%Y%m%d%H%M); fi
fi
sed -e "s/__BUILD__/$build/" -e "s/__VERSION__/$version/" "$here/Info.plist.in" > "$app/Contents/Info.plist"
# The update feed (docs/RELEASE.md): only builds made with UPDATE_FEED_URL
# can check for updates. No key = the updater stays off.
feed="${UPDATE_FEED_URL:-}"
if [[ "${APP_STORE:-0}" == "1" ]]; then
  feed=""
fi
if [[ -n "$feed" ]]; then
  /usr/libexec/PlistBuddy -c "Add :NetIslandUpdateFeedURL string $feed" "$app/Contents/Info.plist"
fi
# The icon: Icon/AppIcon.icon -> Resources/Assets.car + AppIcon.icns, rebuilt when it changed.
if [[ -d "$here/Icon/AppIcon.icon" ]]; then
  car="$here/Resources/Assets.car"
  if [[ ! -f "$car" || -n "$(find "$here/Icon/AppIcon.icon" -newer "$car" | head -1)" ]]; then
    "$here/tools/make_icon.sh"
  fi
  cp -X "$car" "$here/Resources/AppIcon.icns" "$app/Contents/Resources/"
fi
# The widget extension: carries the system Live Activity views. Built only
# when the overlay is active (probe passed). Failures skip the appex —
# the app itself still installs.
if [[ -d "$activity_src" ]]; then
  appex="$app/Contents/PlugIns/NetIslandActivity.appex"
  objdir=$(mktemp -d)
  ok=1
  # Compile what the extension shares with the app, straight from their
  # sources: the wire format and the URLs its buttons open (NetIslandKit),
  # and the panel's views (Sources/NetIsland/ActivityPanel — the app renders
  # them in a window too, for snapshots). One source, zero hand-synced copies.
  # Bare swiftc runs in Swift 5 mode here, so shared code must be warning-free
  # there as well as in the package's Swift 6 build.
  typeset -a shared
  shared=("$here/Sources/NetIslandKit/ActivityPayload.swift"
          "$here/Sources/NetIslandKit/CapsuleActions.swift"
          "$here"/Sources/NetIsland/ActivityPanel/*.swift)
  widget_out="$objdir/NetSpeedActivityWidget.o"
  swiftc -parse-as-library -emit-object \
    "${shared[@]}" "$activity_dir/NetSpeedActivityWidget.swift" \
    -module-name NetIslandActivity -whole-module-optimization \
    -o "$widget_out" \
    -framework SwiftUI -framework WidgetKit -framework ActivityKit 2>&1 | grep -E "error:|warning:" || true
  if [[ ! -f "$widget_out" ]]; then
    echo "appex compile failed — extension skipped"
    ok=0
  fi
  if (( ok )); then
    mkdir -p "$appex/Contents/MacOS"
    mkdir -p "$appex/Contents/Resources"
    if [[ -d "$here/Resources" ]]; then
      for lproj in "$here/Resources"/*.lproj; do
        [[ -d "$lproj" ]] || continue
        cp -R "$lproj" "$appex/Contents/Resources/"
      done
    fi
    # WidgetKit extensions are NOT plain executables: Xcode links them with
    # the Foundation entry point _NSExtensionMain, which enters the XPC
    # bootstrap. Without it WidgetBundle.main() returns on macOS 26+ and the
    # process dies before serving descriptors (CodexBar issue 1095), and
    # NSExtensionPrincipalClass in the plist crashes _EXRunningExtension.
    # Canonical check: bare run prints "An XPC Service cannot be run
    # directly." and nm shows `U _NSExtensionMain`.
    swiftc -emit-executable -application-extension \
      -o "$appex/Contents/MacOS/NetIslandActivity" \
      "$widget_out" \
      -framework SwiftUI -framework WidgetKit -framework ActivityKit \
      -Xlinker -e -Xlinker _NSExtensionMain 2>&1 | grep -E "error:|warning:" || true
    if [[ ! -f "$appex/Contents/MacOS/NetIslandActivity" ]]; then
      echo "appex link failed — extension skipped"
      ok=0
    fi
  fi
  if (( ok )); then
    # Fixed version, not a timestamp: chronod caches descriptors per version
    # and a churning number keeps the extension in a refetch loop. Bump by
    # hand whenever the extension's views or Info.plist change: chronod keys
    # its record on the version, re-reads nothing on a same-version rebuild
    # (seen live 27.3: stale record answered plist checks), and the system
    # may keep showing what it rendered for that version. 3: the capsule's
    # panel.
    sed -e "s/__BUILD__/3/" "$activity_dir/NetIslandActivity-Info.plist" \
      > "$appex/Contents/Info.plist"
    # The store requires the extension to carry the app's version and build
    # numbers (altool 90473).
    if [[ "${APP_STORE:-0}" == "1" ]]; then
      /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $version" \
        -c "Set :CFBundleVersion $build" "$appex/Contents/Info.plist"
    fi
    # The privacy manifest must be inside the appex before it is signed:
    # anything added afterwards invalidates the nested signature.
    if [[ -f "$here/PrivacyInfo.xcprivacy" ]]; then
      cp "$here/PrivacyInfo.xcprivacy" "$appex/Contents/Resources/"
    fi
    # pkd refuses unsandboxed plug-ins (27.3), so the appex carries the
    # app-sandbox entitlement; the payload reaches the widget through
    # ActivityContent, so no app group is needed.
    codesign --force --options runtime --timestamp \
      --entitlements "$activity_dir/NetIslandActivity-entitlements.plist" \
      --sign "$identity" "$appex" 2>/dev/null || true
  else
    rm -rf "$appex"
  fi
  rm -rf "$objdir"
fi
# Localized UI strings (en + zh-Hans), shared by the app and the activity
# extension; the plists advertise both so macOS picks by system language.
if [[ -d "$here/Resources" ]]; then
  for lproj in "$here/Resources"/*.lproj; do
    [[ -d "$lproj" ]] || continue
    cp -R "$lproj" "$app/Contents/Resources/"
  done
fi
# The privacy manifest rides in both bundles: App Store Connect rejects
# uploads that use a required-reason API without declaring it. The appex copy
# is made before the appex is signed, further up.
if [[ -f "$here/PrivacyInfo.xcprivacy" ]]; then
  cp "$here/PrivacyInfo.xcprivacy" "$app/Contents/Resources/"
fi
xattr -cr "$app"
# Hardened runtime + secure timestamp: notarization requires both on every
# piece of code, app and extension alike.
codesign --force --options runtime --timestamp --sign "$identity" "$app" 2>&1 | grep -v "replacing existing signature" || true
# Readable by every account, and done after signing: the App Store rejects
# a package whose files only one user can read (altool error 90255), a 077
# umask produces exactly that, and signing itself writes CodeResources.
chmod -R go+rX,go-w "$app"
echo "installed $app (signed: ${identity})"

if [[ " $* " == *" --open "* ]]; then
  osascript -e "quit app \"$name\"" 2>/dev/null || true
  sleep 0.5
  open "$app"
fi
