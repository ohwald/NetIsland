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
- macOS refuses a request from an app that is not foreground, with
  `visibility` (the system's sentence: "Target is not foreground"): in the
  first seconds after launch, and for as long as the Mac is asleep. A
  screen that is merely locked does not refuse (measured 2026-12-28/29).
  The backoff keeps asking meanwhile, and the moment the session becomes
  active or a display turns on (`IslandModel.notePersonReturned`, then
  `SystemIslandHook.retryNow`) the capsule still owed is asked for at
  once: after a night's sleep the eight hours are over and every request
  in between was refused. A refused request logs the case and the
  system's sentence (`logRefusal`): the case alone hides the gate.
- The minute check is a run-loop timer, as the sampler's is. A sleeping
  task's minute became four and five with the person away (2026-12-29),
  while run-loop timers kept their second. The retry backoff still sleeps
  in a task: away from the keyboard its 30 s took 155 s, which only
  delays a capsule nobody is looking at.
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

## Trying a new capsule for real

`tools/capsule-test-copy.sh` puts a copy of a built app beside the
installed NetIsland and starts it next to it: `make` (from a bundle, or
from this tree into the state folder), `launch [NAME=value ...]`, `stop`,
`remove`. The installed app is never touched. Three things it encodes,
all measured on 2026-12-28:

- **macOS runs the extension that is registered for the app's identity.**
  A build started from any other folder has the installed app's identity,
  so the system ran the installed app's extension for it (88 launches in
  270 s) and never the new one. The copy has an identity of its own, for
  the app and for its extension.
- **The copy has to be in an Applications folder.** From `/tmp` its
  request was refused with `unsupportedTarget`, because "App does not
  exist".
- **While the copy exists, Launch Services opens `netisland://` with it**,
  as the latest app registered for the scheme. The panel's buttons reach
  the copy; the installed app's own links do not reach the installed app
  again until `remove`.

The copy's files are its own (`APP_USAGE_STORE`, `APP_SETTINGS_JOURNAL`,
its own Settings identifier). Its first request is refused and granted
30 s later, like any launch. `launch APP_ACTIVITY_LIFETIME=60` watches a
replacement happen every minute.

Read the result with `tools/capsule-tree.swift` or with your eyes. The
script lists the capsules on the bar and, for one of them, the panel's
rows with their frames; it presses nothing. A `screencapture` of the menu
bar run from an agent's terminal host came out black while a capsule was
on it (by region and by window, with the installed 0.6 build as with a
new one), while the person's own screenshot showed the bar normally: from
a script, the Accessibility tree is the way to read the bar. To press a
button, click: the Accessibility action on a `Link` answers success and
opens nothing.

## Measured on a real capsule (2026-12-28 and 29)

macOS 27.3, a MacBook with a notch (1728 by 1117 pt), the installed 0.6
build and a copy of this tree on the bar at once.

- **The bar.** The new capsule's item is 108 by 24 pt with two 49 pt
  groups, as the 0.6 build's is. The panel does not render as a row in
  the bar.
- **The dropdown.** Opened by a click. The menu bar agent owns a 409 by
  960 pt window under the capsule; in it an `AXHostedViewSceneWindow`
  holds the panel at scale 0.8: 288 pt wide, 571 pt tall with three
  interfaces, 712 pt with six rows of interfaces and three addresses.
  Nothing was clipped; the hosted window is the panel's own size.
  chronod's variant key for this display names 260 to 408 pt wide, 60 to
  960 pt high, corner radius 24, scale 0.8.
- **The content.** Every section in its order with its text: the speeds
  with the peak, the chips, the graph, the four tabs, the interfaces with
  their addresses and speeds or "Idle", the session with Reset at the
  row's right end, the usage, the addresses with their copy buttons, and
  Settings and Quit. The person at the Mac sent a screenshot that shows
  the same.
- **An Accessibility quirk.** Text reports its frame scaled; buttons (the
  links, the reset pill) and the selected tab report theirs as if the
  panel were not scaled.
- **A button.** A real click on Settings opened the copy's Settings window.
- **Requests.** Refused while the app is not foreground: in the first
  seconds after launch (granted on the retry 30 s later, four times), and
  during a Mac's dark wakes (the installed 0.6 build asked four times
  between 20:51 and 21:19 and was granted at 21:27). Granted three times
  with the screen locked and the display on.
- **The renewal.** With `APP_ACTIVITY_LIFETIME=60` the copy asked for the
  new capsule first and ended the old one after it, every 60 s (00:42,
  00:43). With the check in a sleeping task it had come after 240 s and
  322 s, with the person away.
- **chronod launches the extension process once per push** for a
  third-party extension. Nothing may live in the extension's memory
  between pushes.
- **CPU and memory (2026-12-29).** One capsule costs the system about
  half a second of CPU per push across `WidgetRenderer_Activities` and
  the extension: at the 3 s pace the renderer sat at 16 to 48% of a core
  over a minute, with excursions past 80% when the machine was busy (the
  extension 2 to 13%). The app itself is 1% or less, 46 MB; the long
  lived extension process 47 MB. For scale, on the same Mac doing the
  same job by drawing its own status item: Stats, 0.5 to 1.4% and 38 MB.
  The difference is the mechanism, not the code: every push makes the
  system redraw the capsule. A pace of 6 s halves the cost and was
  measured working, and declined — the numbers stop reading as live.
  Ruled out by experiment, none of which moved the number: the graph's
  slide animation (about 290 animated shapes; removed anyway), the
  dropdown's whole content, the Dynamic Island's regions, the size of
  the payload, a debug against a release build, and a stale render cache
  keyed by the extension's version. What does run hot for a while: after
  an install or an update chronod purges the extension instead of
  caching it ("Requested to add extension, but purging instead because
  we shouldn't cache it", `lastModifiedDate: 1970-`), and the renderer
  then fails its content loads and rebuilds at every push until the
  cache takes — the first two or three minutes after every update.
- **A full menu bar keeps the capsule offscreen.** For the installed
  build's capsule MenuBarAgent logged "Menu bar full: evicting
  liveActivity(...) for better-ranked liveActivity(...)" 37 times between
  21:27 and 23:23, and "keeping liveActivity(...) offscreen" four times,
  for example with Chrome's menus and the Now Playing activity on the
  bar. The app is not told.

## Not yet measured on a real capsule (2026-12-29)

What is left, with the copy from above:

1. **Whether the dropdown stays open after a tap**, and the tabs, the
   reset prompt and the copy rows by real clicks.
2. **What the system reports when a person hides the capsule.** The
   "twice in a row" rule is the conservative reading of an early removal.
   A state or flag that says "hidden" outright would replace it. Whether
   the capsule has a context menu at all is not known.
3. **What the replacement looks like** for the moment two capsules exist
   (the new one, then the old one ends).
4. **Largest payload the system accepts in practice**, against the 4 KB
   the documentation names.
5. **Where the per-app Live Activities switch is.** This macOS's System
   Settings only shows "Show Live Activities when locked" (Lock Screen);
   Settings' button opens that pane.
6. **The true Dynamic Island layout** (160 pt expanded) has no hardware to
   run on; it follows the HIG's sizes.
7. **How soon after launch a request can be granted.** The first is
   refused; 30 s later is granted. Nothing between was tried.
