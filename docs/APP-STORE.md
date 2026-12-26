# NetIsland on the Mac App Store

Status as of 2026-12-27. The direct (Developer ID, notarized) release keeps
self-updating through GitHub Releases. The App Store edition is the same app
with the sandbox on and the few features the sandbox forbids removed.

## What the App Sandbox does to this app — measured, not assumed

Each row was run on this Mac (macOS 27.3, Developer ID signed store build)
with `com.apple.security.app-sandbox` plus the two optional-feature
entitlements. The build used is the one `tools/build_store.sh` produces.

| Area | In the sandbox | Evidence |
| --- | --- | --- |
| Interface byte counters (`sysctl`) | Works | `counters carry traffic` passes in the self-test |
| Window list (`CGWindowListCopyWindowInfo`) | **Works** — other apps' windows, bounds, layer, and owner names are returned. Fullscreen detection is unaffected. | A bundled probe: `CGWindowList: 12 on-screen windows, own = 0, layer0 = 6` including Chrome and Window Server |
| **Accessibility reads of other apps** | **Blocked.** `AXUIElementCopyAttributeValue` returns `-25204` (`cannotComplete`) although `AXIsProcessTrusted()` is `true`, for the frontmost app and for MenuBarAgent, in two different bundle locations. | Self-test emits `frontmost Snipaste AXTitle status=-25204; MenuBarAgent AXWindows status=-25204`, where the non-sandboxed build gets `0` |
| External tool that needs a daemon (`ipconfig`) | Blocked: exits 1 with no output | Same probe |
| External tool that only transforms files (`ditto`) | Works | The diagnostics zip is written in the sandboxed self-test |
| `~/Library/Logs/DiagnosticReports` | **Denied** in both the container and the real home path | Probe: `list …: DENIED` |
| CoreWLAN (RSSI, noise, channel, Tx rate) | **Works** | Probe: `rssi: -49, noise: -90, txRate: 648.0, channel: 36` |
| Wi-Fi SSID | `nil` unless Location is granted; same outside the sandbox | Probe: `ssid: nil` |
| `/tmp` read and write | Denied; the app's home is its container | Probe: `list /tmp: DENIED`, `write /tmp: DENIED` |
| Live Activities (Dynamic Island) | `ActivityAuthorizationInfo().areActivitiesEnabled == true` | Self-test emit in the sandboxed run |
| Settings, usage ledger, card, notifications, launch at login, global hotkey | Self-test passes | 124 of 127 checks passed before the sandbox-aware checks were added; the remaining three failures were exactly the AX and `ipconfig` cases below |

No sandbox denial is recorded in the unified log in this environment; the
rows above come from return values, not from log messages.

## What the store edition therefore does not offer

- **Icon dodging and overflow hiding.** Both depend on Accessibility reads
  of other apps, which the sandbox refuses. The toggles are replaced by a
  note in Settings (`StoreSandboxNote`), so there is no control that does
  nothing. The island keeps its safe layout, and the Dynamic Island capsule
  is unaffected because the system renders it.
- **Per-app, per-domain, and per-protocol traffic breakdown.** Already
  compiled out by `APP_STORE=1`: `nettop` needs process information the
  sandbox denies. The Route/Geo lens stays.
- **Self-update.** Forbidden by guideline 2.4.5(vii). `APP_STORE=1` compiles
  out `UpdateCenter` and never writes a feed URL; updates come from the App
  Store.
- **Crash reports in the diagnostics zip.** The folder is not readable from
  the sandbox, so the note in the zip says so instead of implying there were
  no crashes.

Everything else is unchanged: counters, window-list fullscreen detection,
the card, usage history, units, local notifications, launch at login, the
global hotkey, and the Dynamic Island capsule.

## Building

```sh
# The sandboxed app, at .build/store/NetIsland.app by default.
tools/build_store.sh

# The installer package for App Store Connect (needs the installer certificate).
tools/build_store.sh --pkg
```

- `VERSION=0.7` sets the marketing version.
- `NI_APP_DIR=…` puts the bundle somewhere else than `.build/store`.
- `MAS_SIGN_IDENTITY=…` overrides the app signing identity.
- `MAS_INSTALLER_IDENTITY=…` overrides the package signing identity.

The script verifies the entitlements are present, the privacy manifest is in
the bundle, there is no update feed URL and no updater code, and the
signature is valid.

### Testing the sandboxed build

`tools/selftest.sh` supports `NI_APP=<bundle>` and `NI_RESULT=<file>`. A
sandboxed app cannot write its result file to `/tmp`, so sign a **test copy**
with a temporary exception for that one path, then run it:

```sh
codesign --force --options runtime \
  --entitlements /tmp/test-entitlements.plist \
  --sign "Developer ID Application: …" .build/store/NetIsland.app
NI_APP="$PWD/.build/store/NetIsland.app" tools/selftest.sh
```

The test entitlements are `NetIsland-entitlements.plist` plus
`com.apple.security.temporary-exception.files.absolute-path.read-write` with
`/tmp/NetIsland-selftest-result.txt` and
`/private/tmp/NetIsland-selftest-result.txt`. Ship the store entitlements
only, never the exception. The self-test skips the `ipconfig` cross-check in
the sandbox and asserts the AX reads stay empty instead of answering.

## Signing material still needed in this keychain

| Purpose | Identity name | Where it comes from |
| --- | --- | --- |
| Sign the app for the store | `Apple Distribution: Chao Yang (53QUM8BL24)` | developer.apple.com → Certificates → Apple Distribution (or Xcode automatic signing) |
| Sign the installer package | `3rd Party Mac Developer Installer: Chao Yang (53QUM8BL24)` | Same page, Mac Installer Distribution |
| Local sandbox testing | `Developer ID Application: …` | Already present |

A Mac App Store provisioning profile is not needed for these entitlements:
the sandbox, App Group, and hardened-runtime entitlements are unrestricted
(Apple, "Creating distribution-signed code for the Mac").

## Still to do in App Store Connect (the account holder)

1. **Trader status under the EU Digital Services Act.** Required even if the
   app is not offered in the EU. A trader discloses an address, phone number,
   and email on the product page; declaring non-trader means no EU App Store
   distribution. This is a decision, not a formality.
2. **The app record**: name NetIsland, bundle ID `com.nux.netisland`, SKU,
   primary locale (English, with a Simplified Chinese localization),
   category Utilities, privacy policy URL
   `https://ohwald.github.io/NetIsland/privacy.html`, support URL (the
   repository).
3. **Metadata**: description, subtitle (≤ 30), keywords (≤ 100 bytes),
   promotional text (≤ 170), at least one 16:10 screenshot (1280×800,
   1440×900, 2560×1600, or 2880×1800, no alpha), in English and Chinese.
4. **Questionnaires**: app privacy (no data collected), age rating, export
   compliance (`ITSAppUsesNonExemptEncryption` is already `false` in
   `Info.plist.in`).
5. **Notes for Review** (guideline 2.3.1(a)): the Dynamic Island capsule and
   the notch window, the optional Location prompt used only to show the Wi-Fi
   network name, the optional HTTPS endpoint the user types in, and that the
   store build omits icon avoidance and the traffic breakdown because of the
   sandbox.
6. **TestFlight first** (the plan in `docs/ROADMAP.md`): internal testers
   need no Beta review; the first external build goes through Beta App
   Review. Builds expire after 90 days.

## Sources

Apple, verified on 2026-12-26/27: App Sandbox and entitlements
(developer.apple.com/documentation/security/app-sandbox), entitlements for
network client and user-selected files, privacy manifests and required-reason
reason codes (TN3183), "Creating distribution-signed code for the Mac" and
"Packaging Mac software for distribution" (`productbuild` with
`3rd Party Mac Developer Installer`), App Store Connect Help on agreements
(a free app needs no Paid Apps Agreement, banking, or tax), TestFlight, and
the EU DSA trader requirement (developer.apple.com/support/upcoming-requirements/requirement-20250217a).
