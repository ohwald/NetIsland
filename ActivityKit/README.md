# ActivityKit overlay (macOS 27.3+)

The system Live Activity that is NetIsland's only surface: the speed
capsule in the menu bar, rendered by the SYSTEM (WidgetKit + ActivityKit),
and the panel that opens under it. This folder is the overlay — **it is not
compiled by `swift build`**. `build.sh` probes the SDK and only when it
supports Mac Live Activities (Xcode 27.3+) does it compile these files into
the app and build the widget extension (`.appex`) into `Contents/PlugIns/`.

On the 27.2 SDK `ActivityAttributes` is explicitly unavailable on macOS, so
these files cannot even type-check there — that is why they live outside
`Sources/`. The Mac API is genuinely 27.3 (the SDK's swiftinterface says
`@available(macOS 27.3, *)`): third-party pills seen on 27.2 come from
iPhone Mirroring, not from a Mac-side request. Do not lower the gate.

Without the overlay a binary starts, says what it needs, and quits
(`App.swift`): the capsule is the app's only surface. `LSMinimumSystemVersion`
is 27.3.

## Files

| File | Goes into | Notes |
| --- | --- | --- |
| NetSpeedActivityWidget.swift | .appex | `@main` WidgetBundle + `ActivityConfiguration`: the panel for the menu bar's dropdown, the compact/minimal/expanded regions |
| NetSpeedActivityController.swift | main app | the app's side: asks for the capsule, pushes into it, replaces it before its limit, recovers or leaves it when it goes away; installs the `SystemIslandHook` closures. `build.sh` copies it to `Sources/NetIsland/Activity/` — edit it here |
| NetIslandActivity-Info.plist | .appex | widget-extension point, `NSSupportsLiveActivities`, minimum system 27.3. Its version is a fixed number `build.sh` fills in: bump it whenever the extension changes |
| NetIslandActivity-entitlements.plist | .appex | `app-sandbox`: pkd refuses unsandboxed plug-ins |

Compiled into the `.appex` from their homes, the same sources the app
uses (one wire format, one panel, no hand-synced copies):

| Source | Why the extension needs it |
| --- | --- |
| `Sources/NetIslandKit/ActivityPayload.swift` | the content state |
| `Sources/NetIslandKit/CapsuleActions.swift` | the URLs the panel's buttons open |
| `Sources/NetIsland/ActivityPanel/*.swift` | the panel and the compact views; the app renders the same views off screen for snapshots |

That last compile is bare `swiftc` in **Swift 5 mode**, while the package
builds the same files in Swift 6 with MainActor default isolation. Its
diagnostics show only in `build.sh`'s output, and `build.sh` exits 0
without the extension ("appex compile failed — extension skipped"): read
the whole build log. To check the extension's sources alone:

```sh
swiftc -parse-as-library -typecheck Sources/NetIslandKit/ActivityPayload.swift \
  Sources/NetIslandKit/CapsuleActions.swift Sources/NetIsland/ActivityPanel/*.swift \
  ActivityKit/NetSpeedActivityWidget.swift -module-name NetIslandActivity \
  -framework SwiftUI -framework WidgetKit -framework ActivityKit
```

## How the capsule is kept alive

`NetIslandKit.LiveActivitySchedule` holds the timing (unit-tested); the
controller acts on it.

- The system ends a Live Activity eight hours after it was asked for and
  takes it off at once. At 7 h 45 min the app asks for the new capsule
  first, and only when the system granted it ends the old one; the new one
  is pushed the content on screen at once. Refused, the old capsule stays
  and the app asks again ten minutes later.
- When the capsule goes away without the app ending it, the clock and the
  last removal say what to do: at its limit, ask again at once and then
  with the usual backoff (30 s … 10 min); before its limit once, the
  system's doing, and it comes back after 30 s; before its limit twice
  within half an hour, a person is hiding it, and it stays hidden until
  Settings > Display > "Show Again".
- While macOS has Live Activities off for the app
  (`ActivityAuthorizationInfo().areActivitiesEnabled`), nothing is asked
  for; the `activityEnablementUpdates` watch asks again when they come
  back on.
- `APP_ACTIVITY_LIFETIME=<seconds>` scales the schedule around another
  lifetime, to watch a replacement happen in a minute.

Do not add a fast request-retry timer: every attempt makes the system
flash a loading pill in the menu bar (seen live, 2026-12-18). The backoff
above starts at 30 seconds for that reason.

## What the payload may hold

`LiveActivityState` is one `Codable` type for both sides. The system caps
a Live Activity's content at 4 KB; `trimmedForBudget()` runs on every push
and `ActivityPayloadBudgetTests` pins the largest state the app can build.
Every field added after the first release is optional — a required one
makes the system's older archives fail to decode, and the whole capsule
renders nothing.

The extension cannot fetch, localize with the app's catalog, or format:
the app sends every word translated and every figure formatted. The panel's
views only lay the payload out.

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
   landed and the pill updates at 1 Hz).

First check on a 27.3 machine after a build:
`pluginkit -m -A -i com.nux.netisland.activity` must list the extension.

Also note: 27.3 attributes a process launched from a terminal to the
TERMINAL's TCC identity, so reads that need permission only answer under
an `open` launch. `tools/selftest.sh` runs the binary directly and reads
its result file; it needs no such permission.

## Menu-bar anatomy on macOS 27.3 (non-Dynamic-Island Macs)

- Compact pill in the menu bar ← the `dynamicIsland` closure's
  `compactLeading` / `compactTrailing` / `minimal` (the island closure IS
  consumed on non-island hardware).
- The FIRST `ActivityConfiguration` closure is the dropdown's content
  (Tech Talk 111467, 3:20, sample `CurtainActivityMenuBarExpandedContent`).
  Return the view directly: wrapping it in a root GeometryReader collapses
  SwiftUI's intrinsic size to something small, clipping the bottom and
  wrapping numbers mid-digit. It now returns `CapsulePanel`.
- Mac compact-region gotcha: SEPARATE children in one compact region stack
  VERTICALLY (the unit wrapped to a second line inside the pill). Keep the
  whole side in ONE HStack child with fixed-width inner fields.
- `Activity.request` failures print the system's own failureReason and
  recoverySuggestion (the `unsupportedTarget` text names the real gate).

## Not yet measured on a real capsule (2026-12-28)

The panel was built to the approved design and reviewed from off-screen
captures, never from the system's own dropdown. Before a release, with a
test build in place of the running NetIsland:

1. **Does the first closure also render as a menu-bar row?** An earlier
   experiment (2026-11) found the first closure rendered both as a row in
   the bar and in the dropdown, which is why it held a one-line readout
   until now. If that is still so, a 690 pt panel in it would break the
   bar, and the panel needs another way in.
2. **How tall may the dropdown get?** The panel is 690 pt on a typical Mac
   and 990 pt with everything at once. Does the container scroll, clip, or
   refuse?
3. **Do the panel's `Link` rows work?** A tap must reach the app as a
   `netisland://` URL and keep the dropdown open; otherwise the buttons
   become `Button(intent:)` (if that works in a hand-built extension) or
   reopen the panel.
4. **What does the system report when a person hides the capsule?** The
   "twice in a row" rule is the conservative reading of an early removal.
   A state or flag that says "hidden" outright would replace it.
5. **What does the replacement look like?** For a moment two capsules
   exist (the new one, then the old one ends).
6. **Largest payload the system accepts in practice**, against the 4 KB
   the documentation names.
7. **Where the per-app Live Activities switch is.** This macOS's System
   Settings only shows "Show Live Activities when locked" (Lock Screen);
   Settings' button opens that pane.
8. **The true Dynamic Island layout** (160 pt expanded) has no hardware to
   run on; it follows the HIG's sizes.
