#!/bin/zsh
# Snapshots of every page in light and dark.
# Usage: tools/snap.sh
#        APP_SNAPSHOT_PAGES=settings tools/snap.sh
#        SNAPSHOT_LANG=en tools/snap.sh   capture in that language (default:
#                                          the system language). The README
#                                          and site captures are in English.
set -u
# NI_APP=<bundle> lets a store or test build be captured instead.
app="${NI_APP:-$HOME/Applications/NetIsland.app}"
shots=/tmp/NetIsland-shots
# The run captures a copy with a Settings domain of its own
# (tools/hermetic-copy.sh): the pages show default settings, and nothing it
# writes reaches the NetIsland in the menu bar — it can run while that one
# is running.
work=$(mktemp -d /tmp/netisland-snapshot.XXXXXX)
trap 'rm -rf "$work"' EXIT
bin=$(${0:A:h}/hermetic-copy.sh "$app" "$work/NetIsland Automation.app")
rm -rf $shots
lang=()
[[ -n "${SNAPSHOT_LANG:-}" ]] && lang=(-AppleLanguages "($SNAPSHOT_LANG)")
# A fixed usage ledger, relative to today: captures show the same numbers
# on every Mac, never this Mac's real history. The run never writes it.
typeset -a ago bytes_in bytes_out
ago=(0 1 2 3 4 5 6 9 13 17 21 25 28)
bytes_in=(1980000000 2640000000 1210000000 2350000000 1870000000 2940000000 1580000000 2200000000 1760000000 2410000000 1390000000 2680000000 1950000000)
bytes_out=(412000000 655000000 287000000 534000000 398000000 702000000 331000000 489000000 376000000 560000000 305000000 618000000 427000000)
ledger='{"days":{'
for i in {1..13}; do
  day=$(date -v-${ago[$i]}d +%F)
  ledger+="\"$day\":{\"day\":\"$day\",\"bytesIn\":${bytes_in[$i]},\"bytesOut\":${bytes_out[$i]}},"
done
ledger="${ledger%,}}}"
printf '%s' "$ledger" > "$shots.usage.json"
APP_USAGE_STORE="$shots.usage.json" APP_SNAPSHOT=$shots $bin $lang
