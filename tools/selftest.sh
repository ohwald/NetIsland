#!/bin/zsh
# Runs the in-app self-test. Exit code 0 when every check passed.
#
# The run is hermetic (tools/hermetic-copy.sh): it runs a copy of the app
# with a Settings domain of its own, so nothing it writes reaches the
# NetIsland in the menu bar, and it never asks the system for a capsule. It
# opens no window, so it can run while that NetIsland is running.
#
# NI_APP=<bundle>     test a build that is not the one in ~/Applications
# NI_RESULT=<file>    where the run's log is also written
#                     (default: /tmp/NetIsland-selftest-result.txt)
# NI_KEEP=1           keep the copy after the run
set -u
here=${0:A:h}
app="${NI_APP:-$HOME/Applications/NetIsland.app}"
result="${NI_RESULT:-/tmp/NetIsland-selftest-result.txt}"
work=$(mktemp -d /tmp/netisland-selftest.XXXXXX)
[[ "${NI_KEEP:-0}" == "1" ]] || trap 'rm -rf "$work"' EXIT
copy="$work/NetIsland Automation.app"
bin=$("$here/hermetic-copy.sh" "$app" "$copy") || { echo "SELFTEST FAIL: could not copy $app"; exit 1; }
rm -f "$result"
# The traffic fixtures and the Settings journal stay inside the run's folder.
APP_USAGE_STORE="$work/usage.json" APP_SETTINGS_JOURNAL="$work/settings-journal.plist" \
  APP_SELFTEST_RESULT="$result" "$bin" --selftest
code=$?
if [[ ! -f $result ]]; then
  echo "SELFTEST FAIL: no result log (the app crashed before finishing, or never started)"
  # Left in place, to look at after a crash.
  trap - EXIT
  echo "the copy is at $copy"
  exit 1
fi
exit $(( code == 0 ? 0 : 1 ))
