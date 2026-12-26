#!/bin/zsh
# Runs the in-app self-test. Exit code 0 when every check passed.
#
# macOS 27.3: a process launched directly from a terminal inherits the
# TERMINAL's TCC identity, so the AX reads answer with the terminal's
# (usually ungranted) verdict and every AX check fails. Launch through
# `open` instead — the app then owns its own TCC identity — and read the
# results from the log file the app leaves at the end.
#
# NI_APP=<bundle>     test a build that is not the one in ~/Applications
# NI_RESULT=<file>    where the app writes its result. A sandboxed build
#                     cannot write to /tmp: sign the test copy with a
#                     temporary-exception entitlement for this one file.
# set -u
app="${NI_APP:-$HOME/Applications/NetIsland.app}"
result="${NI_RESULT:-/tmp/NetIsland-selftest-result.txt}"
# The run reads and writes the real Settings domain (SettingsJournal puts
# the person's values back), but its traffic fixtures must not land in the
# real usage history: the ledger goes to a file that is deleted afterwards.
work=$(mktemp -d /tmp/netisland-selftest.XXXXXX)
trap 'rm -rf "$work"' EXIT
# A stale instance would double every window the checks look at.
pkill -x NetIsland 2>/dev/null || true
sleep 0.5
rm -rf ~/Library/Saved\ Application\ State/com.nux.netisland.savedState
rm -f $result
open --env APP_USAGE_STORE="$work/usage.json" --env APP_SELFTEST_RESULT="$result" "$app" --args --selftest
# The app quits after writing the log; if it dies first, stop waiting and
# report the missing log below.
for i in {0..60}; do
  [[ -f $result ]] && break
  pgrep -x NetIsland >/dev/null || break
  sleep 0.5
done
if [[ ! -f $result ]]; then
  echo "SELFTEST FAIL: no result log (the app crashed before finishing, or never started)"
  exit 1
fi
cat $result
grep -q "^SELFTEST PASS" $result && exit 0
exit 1
