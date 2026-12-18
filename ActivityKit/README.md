# ActivityKit overlay (macOS 27.3+)

System Live Activities for NetIsland: the menu bar / Dynamic Island surface
rendered by the SYSTEM (WidgetKit + ActivityKit), not by our NSPanel. This
folder is the overlay — **it is not compiled by `swift build`**. build.sh
probes the SDK and only when it supports Mac Live Activities (Xcode 27.3+)
does it compile these files into the app and build the widget extension
bundle (`.appex`) into `Contents/PlugIns/`.

On the 27.2 SDK `ActivityAttributes` is explicitly unavailable on macOS, so
these files cannot even type-check there — that is why they live outside
`Sources/`.

## Files
| File | Goes into | Notes |
| --- | --- | --- |
| NetSpeedActivityWidget.swift | .appex | `@main` WidgetBundle + ActivityConfiguration (menu bar view, Dynamic Island regions) |
| NetSpeedActivityController.swift | main app | requests/updates/ends the activity; installs SystemIslandHook closures |
| NetIslandActivity-Info.plist | .appex | widget-extension point `com.apple.widgetkit-extension` |
| NetSpeedAttributes.swift | unused at runtime | payload reference copy; the live conformance is in the widget file |

## Upgrade checklist (Xcode 27.3 + macOS 27.3)
1. `xcodebuild -version` shows 27.3. Run `./build.sh` — the probe passes and
   the overlay compiles in automatically (watch for "ActivityKit overlay
   compiled in" in the output). ✓ DONE 2026-11-16.
2. ~~Uncomment the bootstrap line in `App.swift`~~ — DONE 2026-11-16: the
   call is wired through the permanent seam `SystemIslandSeam.swift`
   (`NetIslandActivityOverlay.install()`), which build.sh arms with
   `-DACTIVITYKIT_OVERLAY` when the probe passes and compiles as a no-op
   otherwise. At RUNTIME it is gated on macOS 27.3 — on a 27.2 machine it
   sleeps (verified live 2026-11-16: launch with `systemIsland` on, no
   request, no crash).
3. Launch, open Settings, enable "System Dynamic Island".
4. Verify [U] **on macOS 27.3**: the Live Activity renders in the menu bar;
   on the OLED MacBook Pro check whether it renders in the real Dynamic
   Island or only the menu bar (Tech Talk 111467 does not say). Rendering
   was CONFIRMED to work on this machine for third parties (2026-11-16:
   an NBA app's compact pills in the bar + an expanded card — screen
   capture), so the surface itself is live on 27.2; our own request waits
   for the 27.3 availability gate. **The gate matches the SDK**: the
   27.3 SDK's `ActivityKit` swiftinterface annotates the Mac APIs
   `@available(iOS 16.2, macOS 27.3, macCatalyst 27.3, *)` — the third-
   party pills render on 27.2 via IPHONE MIRRORING (macOS 26 feature: iOS
   apps' Live Activities appear in the Mac menu bar; the iOS API exists
   since 16.2), not via a Mac-side request. Our Mac app must use the Mac
   API, which is genuinely 27.3 — do not lower the gate.
5. Extension entry FIXED 2026-11-30: the old `-emit-library -bundle` link
   produced a Mach-O bundle with no `_main` — pluginkit never discovered
   it (verified: Tailscale's registered .appex is an executable with
   LC_MAIN). Now `@main WidgetBundle` + `-emit-executable` +
   `NSExtensionPrincipalClass` = `NetIslandActivity.NetSpeedActivityBundle`
   in the appex Info.plist. First check on a 27.3 machine:
   `pluginkit -m -A -i com.nux.netisland.activity` must list it.
6. Both copies of the payload struct (this folder's
   NetSpeedActivityAttributesPayload and the widget's
   LiveNetSpeedAttributes.ContentState) must stay field-identical.

## 27.3 machine verification (2026-12-17)

Four gates discovered live, in the order the system applies them:

1. **pkd rejects unsandboxed plug-ins** — "Ignoring mis-configured plugin:
   plug-ins must be sandboxed". The appex signs with
   `NetIslandActivity-entitlements.plist` (`app-sandbox`). FIXED.
2. **The appex is not a plain executable.** Xcode links app extensions
   through `-Xlinker -e _NSExtensionMain`; without it `WidgetBundle.main()`
   returns on 26+ and the process dies before serving descriptors
   (CodexBar issue 1095), and `NSExtensionPrincipalClass` in the plist
   crashes `_EXRunningExtension` (removed). Canonical checks:
   `nm` shows `U _NSExtensionMain`; a bare run prints
   "An XPC Service cannot be run directly.". FIXED.
3. **`NSSupportsLiveActivities` must also sit in the APPEX plist**, not
   only the container app's — `Activity.request` throws
   `unsupportedTarget` with that exact reason otherwise. ADDED.
4. **chronod's identity gate is a cold-start window, not a wall.** Logs
   show "purging instead because we shouldn't cache it ... isApple? false"
   after every rebuild (and a free Apple Development certificate does not
   make it immediate either), then the extension is served and requests
   start succeeding after a warm-up (observed 2026-12-18: the request
   landed and the pill updates at 1 Hz). Do NOT
   add a request-retry timer: every attempt makes the system flash a
   loading pill in the menu bar; re-try by toggling the Settings switch.

Also note: 27.3 attributes a process launched from a terminal to the
TERMINAL's TCC identity, so AX reads only answer under an `open` launch;
`tools/selftest.sh` runs through `open` and reads
`/tmp/NetIsland-selftest-result.txt`.

## Menu-bar anatomy on macOS 27.3 (non-Dynamic-Island Macs)

- Compact pill in the menu bar ← `dynamicIsland` closure's
  `compactLeading`/`compactTrailing`/`minimal` (the island closure IS
  consumed on non-island hardware).
- The FIRST `ActivityConfiguration` closure ("menu bar expanded content",
  Tech Talk 111467 sample `CurtainActivityMenuBarExpandedContent`) renders
  BOTH as a menu bar row while collapsed AND inside the dropdown container
  that opens when the pill is clicked — one view, two surfaces, and no
  reliable way to tell them apart: a GeometryReader height probe never
  fires for the menu bar row (that render comes from the archived snapshot
  without launching the extension), and the archived render itself is
  cached, so a live view probe does not fire either.
- Consequence (S-040 outcome): the first closure stays a COMPACT one-row
  readout with the island's fixed-width fields (12/36/28 pt, value ≤
  "999.9") — stable in the menu bar, and the dropdown shows the same line
  instead of an empty shell. The full island card is NOT put in the first
  closure: it would render clipped in the menu bar row. The card content
  in the dropdown stays parked until a reliable expanded-context
  discriminator appears (or a Dynamic Island MacBook, where the island
  closure is consumed properly).
- Mac compact-region gotcha: SEPARATE children in one compact region stack
  VERTICALLY (the unit wrapped to a second line inside the pill). Keep the
  whole side in ONE HStack child with fixed-width inner fields.
- The card payload still travels in ContentState (`card`, OPTIONAL — a
  required key makes pre-card archives fail to decode and the whole pill
  render nothing; nil falls back to the compact readout).
- `Activity.request` failures print the system's own failureReason and
  recoverySuggestion (the `unsupportedTarget` text names the real gate).

## Known trade-offs (decided — docs/DESIGN.md "System island")
- Dual-track: the NSPanel island stays the primary surface (26.0+ cover,
  full card interactions, no 8 h limit). The system activity is an
  enhancement behind the Settings toggle, never a replacement.
- One readout: while the toggle is on, the collapsed flanks render
  nothing AND the panel is click-through (`passThroughAll`) — the system
  pill and the icons behind stay clickable. The expanded card always
  takes the mouse back (S-038, implemented 2026-11-30).
- Battery: `publishSystemIsland` is change-only — identical payloads
  never cross the seam. If Energy impact still shows up on 27.3,
  throttle further.
- 8 h activity limit: no keep-alive re-request for now; when the system
  ends the activity the NSPanel readout is the fallback story. Revisit
  after beta testing.
