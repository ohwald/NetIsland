# Architecture

NetIsland, macOS 26+, Swift 6, main-actor default isolation in the app
target. The Live Activity overlay compiles only against macOS 27.3+ SDKs
(`build.sh` probes the SDK and degrades cleanly otherwise).

## Layout

```text
NetIslandKit (no SwiftUI, no AppKit, no third-party code, plain defaults)
  Traffic.swift        sysctl route-table sampling, addresses, selection
  SpeedFormat.swift    auto-unit speed formatting
  Fullscreen.swift     fullscreen-space coverage check (CGWindowList)
  WindowList.swift     shared on-screen window-list parse (CGWindowList)
  NotchGeometry.swift  pure island/pill/card/dodge frames, table-tested
  MenuBarOverflow.swift pure overflow toggle / hide verdict, table-tested
  MenuBarChain.swift   menu-bar chain model (status items, dodging order)
  MenuDodge.swift      pure dodge-amount computation for the island
  DisplayMode.swift    display/space change bookkeeping
  NetworkInsights.swift opt-in insights state: public IP, rDNS, RTT, peers
  GeoIP.swift          region lookup for the opt-in public-IP endpoint
  ExternalEndpoints.swift  user-supplied endpoint validation and URLs
  MMDBReader.swift     pure-Swift MaxMind DB v2 reader for BYO .mmdb files
  ActivityPayload.swift  single Codable wire format shared by app and appex
  DiagnosticsReport.swift  local diagnostics bundle builder (scrubbed)
  Updater/
    UpdateManifest.swift   latest.json model and host-pinning rules
    UpdateTrust.swift      Ed25519 signature verification
    UpdateChecker.swift    feed fetch (bare GET, throttled to daily)
    UpdateInstaller.swift  downloaded-zip install/replace flow

NetIsland (app target, depends on Kit only)
  App.swift            scenes, menu bar commands, delegate
  IslandModel.swift    1 Hz sampler + published card state (@Observable)
  IslandWindow.swift   borderless panel, expand resize; converts NSScreen
                       into NotchGeometry values
  SpringFrameAnimator.swift  display-link damped frame spring (retains
                       velocity across mid-flight retargets)
  AXExtras.swift       Accessibility reads and grant prompt; delegates
                       every verdict to Kit's MenuBarOverflow
  HotKey.swift         keyboard shortcuts
  MenuBarReadout.swift menu bar speed readout
  NetworkTelemetrySampler.swift  optional nettop child process, RTT
                       probes and peer-IP lookups (compiled out of store
                       builds)
  UpdateCenter.swift   updater orchestration (compiled out of store builds)
  LaunchAtLogin.swift  SMAppService login item
  DiagnosticsSupport.swift diagnostics export UI (save panel, scrubbed)
  SystemIslandHook.swift   native island observation
  SystemIslandSeam.swift   injectable seam for the hook
  SettingsView.swift   Settings scene, one tab per topic
  SupportSettings.swift  Support section + NetworkServicesSettings (the
                       opt-in network insight toggles)
  UpdateSettings.swift updater settings (compiled out of store builds)
  LegalSettings.swift  privacy policy link and embedded MIT license
  UI/
    IslandView.swift     collapsed surface (+ downward peek on hover)
    CardView.swift       expanded detail card
    TrafficGraph.swift   rigid-conveyor graph, sticky quantized axis
    IslandShape.swift    notch shape geometry
    Theme.swift          accent color store (Palette)
    Motion.swift         motion tokens (timings, springs)
    Grid.swift           Space spacing tokens, gridArea/gridProbe
    Surfaces.swift       island/card surface materials
    Radius.swift         radius tokens
    Layout.swift         layout tokens
    WindowBehavior.swift noInitialFocus / fitsContent modifiers
    AppearanceSettings.swift accent + appearance settings UI
  Snapshot.swift       snapshot-mode harness
  SelfTest.swift       self-test harness
  FlankSource.swift    flank data source wiring
  Activity/            island-side Live Activity glue (SDK-gated)

ActivityKit/ (macOS 27.3+ SDK only, compiled via build.sh)
  NetSpeedActivityController.swift  start/update/end Live Activity
  NetSpeedActivityWidget.swift     WidgetKit capsule UI (compiled with Kit's ActivityPayload.swift)
```

## Invariants

- **Dependency direction: app → Kit only.** Kit never imports SwiftUI,
  AppKit, or third-party code. Pure logic (deltas, selection, formatting,
  addresses, public-IP parse, window geometry, MMDB parsing) lives in Kit
  over plain values; `swift test` covers it without the app. App-target
  behavior (model transitions, copy round-trip, panel ordering) is covered
  by `tools/selftest.sh` with injected samples.
- **Zero-default-outbound privacy boundary.** With default settings the app
  performs no third-party network requests: counters come from local
  sysctl sampling and optional details from the local `nettop` sampler.
  Every external feature (public IP and region, reverse DNS, latency RTT,
  peer-IP country) is opt-in in `NetworkServicesSettings`, defaults OFF,
  never locked to a single vendor (the user supplies the endpoint or a
  local `.mmdb` file), and runs on ephemeral `URLSession` sessions with no
  disk cache. Store builds compile the telemetry sampler and updater out
  entirely under `APP_STORE`.
- **ActivityKit plain-value seam.** The island app and the Live Activity
  widget share one `Codable` wire type (`LiveActivityState` in
  `NetIslandKit/ActivityPayload.swift`), compiled into the app via SwiftPM
  and directly into the `.appex` by `build.sh`. The widget never reaches
  into app state, and the whole overlay is optional: on SDKs without Mac
  Live Activities the app builds and runs without it.
- **Ed25519 update trust model.** `UpdateChecker` pins
  `manifest.releaseURL.host == feedURL.host`; `UpdateTrust` verifies the
  Ed25519 signature over the zip URL before any install; the feed lives on
  the canonical GitHub Releases host. Unsigned or re-hosted manifests fail
  verification, which is also why no proxy may rewrite the feed, and
  `UpdateInstaller` refuses an update whose Team Identifier differs from
  the running copy's. Store builds remove the updater entirely.
- **The app never keeps the Mac awake.** `IslandModel.start()` holds
  `.userInitiatedAllowingIdleSystemSleep` and nothing stronger.
  `.userInitiated` includes `idleSystemSleepDisabled`; it held a
  `PreventUserIdleSystemSleep` assertion from 0.1 to 0.6. Check with
  `pmset -g assertions`.
- **Tests and captures leave the person's data alone.** The self-test
  journals every Settings key it writes (`SettingsJournal`) and the next
  launch restores them if the run dies; its traffic fixtures go to a
  throwaway usage ledger (`APP_USAGE_STORE`). A capture run
  (`tools/snap.sh`) shows seeded documentation values only: no real
  address, location, network name or usage history may reach an image that
  is published.
- **A release is notarized or it does not exist.** `tools/release.sh` is
  the way to produce release assets. It refuses a build that is not signed
  with a Developer ID certificate under the hardened runtime, or that
  Apple did not accept, and verifies the manifest with the keys compiled
  into the app.
- **Nothing identifies a Mac in this repo.** Fixtures and captures use RFC
  5737 and RFC 3849 addresses, a fictional city, and locally administered
  MAC addresses.

## Seams

- Kit's pure functions are the test seam. `NotchGeometry` is a value-type
  seam: any screen frame, notch area or metrics can be injected, so the
  geometry behind four past layout bugs has table tests instead of only
  live-window probes. `MenuBarOverflow` is the same pattern for the AX
  area: `AXExtras` owns the Accessibility read, Kit owns the verdict, so
  the whole hide matrix is table-tested without launching the app.
  `SystemIslandSeam` plays the same role for native island
  observation, and `ExternalEndpoints` keeps endpoint parsing/validating
  injectable for tests.
- The island panel is the only floating surface; Settings is a SwiftUI
  scene. `IslandWindowController` owns panel ordering and follows
  `IslandModel.expanded`; it converts `NSScreen` into `NotchGeometry` and
  delegates all frames. Layout tokens live in `UI/Layout.swift`.

Design rules live in code: spacing in `UI/Grid.swift`, accents and
surfaces in `UI/Theme.swift` and `UI/Surfaces.swift`, fixed island and
card dimensions in `UI/Layout.swift`, radii in `UI/Radius.swift` and
durations in `UI/Motion.swift`. Two architecture reviews shaped the
layout above: one moved `CardView` to its own file and extracted
`NotchGeometry` into Kit, the other extracted `MenuBarOverflow`. Folding
`IslandLayout` into Kit in the same way remains the open candidate.
