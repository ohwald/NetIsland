#!/bin/zsh
# Tries a new capsule for real without touching the NetIsland that is
# installed: a copy of a built app with an identity of its own, placed beside
# it in ~/Applications and started next to it.
#
# Why a copy with its own identity, and why in an Applications folder
# (both measured on macOS 27.3, 2026-12-28):
#   - macOS runs the extension that is REGISTERED for the requesting app's
#     identity. A build started from any other folder shares the installed
#     app's identity, so the system kept running the installed app's
#     extension and never the new one.
#   - With an identity of its own, the request is refused ("unsupportedTarget",
#     because "App does not exist") unless the copy is in an Applications
#     folder.
#   - While the copy exists, Launch Services opens netisland:// with it (the
#     latest app registered for the scheme): remove it when done, and the
#     installed app has its links back.
# The copy's files stay out of the real app's: it is started with
# APP_USAGE_STORE and APP_SETTINGS_JOURNAL pointing into a state folder of its
# own, and its Settings live under its own identifier.
#
# Read the result with tools/capsule-tree.swift or with your own eyes: a
# screen capture of the menu bar comes out black while a capsule is on it.
set -euo pipefail

id=com.nux.netisland.capsuletest
name=NetIslandCapsuleTest
here=${0:a:h}
dest=$HOME/Applications/$name.app
state=${TMPDIR:-/tmp}/netisland-capsule-test
P=/usr/libexec/PlistBuddy
LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

usage() {
  cat <<'EOF'
Usage:
  tools/capsule-test-copy.sh make [<NetIsland.app>]   install the copy (built from this tree when no bundle is given)
  tools/capsule-test-copy.sh launch [NAME=value ...]  start it beside the installed NetIsland
  tools/capsule-test-copy.sh stop                     quit it, keep it installed
  tools/capsule-test-copy.sh remove                   quit it and delete it
NAME=value pairs reach the app as environment (APP_ACTIVITY_LIFETIME=60 to
watch a replacement happen in a minute). SIGN_IDENTITY names the signing
identity, as for build.sh.
EOF
}

quit_copy() {
  pgrep -f "$dest/Contents/MacOS/" >/dev/null || return 0
  osascript -e "tell application id \"$id\" to quit" >/dev/null 2>&1 || true
  for _ in {1..20}; do
    pgrep -f "$dest/Contents/MacOS/" >/dev/null || return 0
    sleep 0.5
  done
  echo "the copy did not quit; nothing else was changed"
  exit 1
}

cmd=${1:-}
[[ $# -gt 0 ]] && shift

case $cmd in
make)
  # Without a bundle to copy, the tree is built into the state folder. Never
  # the installed app: it is the old build this copy is meant to try beside.
  src=${1:-$state/build/NetIsland.app}
  if [[ ! -d $src && $# -eq 0 ]]; then
    mkdir -p "$state"
    (cd "$here/.." && NI_SCRATCH="$state/scratch" NI_APP_DIR="$state/build" ./build.sh --debug)
  fi
  app_plist=$src/Contents/Info.plist
  ext=$src/Contents/PlugIns/NetIslandActivity.appex
  [[ -f $ext/Contents/Info.plist ]] || { echo "no capsule extension in $src (build.sh skipped it: read its log)"; exit 1; }
  if [[ -e $dest ]]; then
    [[ $("$P" -c 'Print :CFBundleIdentifier' "$dest/Contents/Info.plist" 2>/dev/null) == "$id" ]] \
      || { echo "$dest exists and is not a capsule test copy; left alone"; exit 1; }
    quit_copy
    rm -rf "$dest"
  fi
  ditto "$src" "$dest"
  ext_plist=$dest/Contents/PlugIns/NetIslandActivity.appex/Contents/Info.plist
  app_plist=$dest/Contents/Info.plist
  for pair in "CFBundleIdentifier $id" "CFBundleName $name" "CFBundleDisplayName NetIsland Capsule Test"; do
    "$P" -c "Set :${pair%% *} ${pair#* }" "$app_plist"
  done
  for pair in "CFBundleIdentifier $id.activity" "CFBundleName $name" "CFBundleDisplayName NetIsland Capsule Test"; do
    "$P" -c "Set :${pair%% *} ${pair#* }" "$ext_plist"
  done
  # chronod caches what it rendered by the extension's version: a copy of
  # a rebuilt extension with the same version kept showing the previous
  # build's views (2026-12-29). Every copy gets a version of its own.
  stamp=$(( $(date +%s) / 60 ))
  "$P" -c "Set :CFBundleShortVersionString $stamp" "$ext_plist"
  "$P" -c "Set :CFBundleVersion $stamp" "$ext_plist"
  # Editing an Info.plist breaks the signature that covers it.
  identity=${SIGN_IDENTITY:-}
  if [[ -z $identity ]]; then
    for kind in "Developer ID Application" "Apple Development"; do
      found=$(security find-identity -v -p codesigning 2>/dev/null | grep -m1 -o "\"$kind: [^\"]*\"" | tr -d '"' || true)
      if [[ -n $found ]]; then identity=$found; break; fi
    done
  fi
  [[ -n $identity ]] || identity=-
  codesign --force --options runtime --entitlements "$here/../ActivityKit/NetIslandActivity-entitlements.plist" \
    --sign "$identity" "$dest/Contents/PlugIns/NetIslandActivity.appex" 2>&1 | grep -v "replacing existing" || true
  codesign --force --options runtime --sign "$identity" "$dest" 2>&1 | grep -v "replacing existing" || true
  codesign --verify --deep --strict "$dest"
  echo "installed $dest (signed: $identity)"
  ;;
launch)
  [[ -d $dest ]] || { echo "no copy installed; run: tools/capsule-test-copy.sh make"; exit 1; }
  mkdir -p "$state"
  args=(--env "APP_USAGE_STORE=$state/usage.json" --env "APP_SETTINGS_JOURNAL=$state/settings-journal.json")
  for pair in "$@"; do
    [[ $pair == *=* ]] || { echo "not NAME=value: $pair"; exit 2; }
    args+=(--env "$pair")
  done
  open -n "${args[@]}" "$dest"
  echo "started beside the installed NetIsland. The system refuses the first"
  echo "request (\"visibility\") and grants the one 30 s later."
  ;;
stop)
  quit_copy
  echo "quit"
  ;;
remove)
  quit_copy
  pluginkit -r "$dest/Contents/PlugIns/NetIslandActivity.appex" 2>/dev/null || true
  "$LSREG" -u "$dest" 2>/dev/null || true
  rm -rf "$dest" "$state"
  defaults delete "$id" >/dev/null 2>&1 || true
  echo "removed. netisland:// is the installed app's again."
  ;;
*)
  usage
  exit 2
  ;;
esac
