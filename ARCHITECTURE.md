# Architecture

NetIsland, macOS 27.3+, Swift 6, main-actor default isolation in the app
target. The app is one system Live Activity — the speed capsule in the menu
bar, whose panel opens under it — and a Settings window. The ActivityKit
overlay and the capsule's extension compile only against macOS 27.3+ SDKs;
a binary built without them starts, says what it needs, and quits, because
the capsule is the app's only surface.

## Layout

```text
NetIslandKit (no SwiftUI, no AppKit, no third-party code, plain defaults)
  Traffic.swift        sysctl route-table sampling, addresses, selection
  SpeedFormat.swift    auto-unit speed formatting
  NetworkInsights.swift opt-in insights state: public IP, rDNS, RTT, peers,
                       and the VPN split tracker
  NetworkAlertEvaluator.swift  the rules behind the system notifications
  CapsuleNotices.swift the rules behind the capsule's short hints
  CapsuleActions.swift what the panel's buttons ask the app to do, as URLs;
                       the token that makes quit and copy safe
  ActivityPayload.swift single Codable wire format shared by app and appex,
                       the 4 KB budget and the order things are dropped in
  LiveActivitySchedule.swift  when the capsule is replaced, and how one
                       going away is read
  WiFiSignalInfo.swift CoreWLAN signal facts, and the text the panel shows
  UsageHistory.swift    the usage ledger: today, this week, this month
  Fullscreen.swift     fullscreen-space coverage check (CGWindowList)
  WindowList.swift     shared on-screen window-list parse (CGWindowList)
  GeoIP.swift          region lookup for the opt-in public-IP endpoint
  ExternalEndpoints.swift  user-supplied endpoint validation and URLs
  MMDBReader.swift     pure-Swift MaxMind DB v2 reader for BYO .mmdb files
  DiagnosticsReport.swift  local diagnostics bundle builder (scrubbed)
  Updater/
    UpdateManifest.swift   latest.json model and host-pinning rules
    UpdateTrust.swift      Ed25519 signature verification
    UpdateChecker.swift    feed fetch (bare GET, throttled to daily)
    UpdateInstaller.swift  downloaded-zip install/replace flow

NetIsland (app target, depends on Kit only)
  App.swift            the delegate: installs the capsule's driver, opens
                       Settings when the app is opened again, routes the
                       netisland:// URLs the panel's buttons open
  IslandModel.swift    the 1 Hz sampler and all it publishes (@Observable):
                       speeds, the graph ring, totals, usage, region — and
                       the capsule's payload, built on every push
  SystemIslandHook.swift   the seam: the closures the app calls on the
                       capsule, and the ones the driver reports back on
  SystemIslandSeam.swift   the overlay's facade, compiled with or without it
  SettingsOpener.swift opens the Settings scene from code that is not a view
  SettingsView.swift   the only window: one tab per topic, one grouped Form
  SupportSettings.swift  Support section + NetworkServicesSettings (the
                       opt-in network insight toggles)
  NetworkTelemetrySampler.swift  on-demand nettop child process, RTT probes
                       and peer-IP lookups (compiled out of store builds)
  WiFiSignalMonitor.swift CoreWLAN reads and the Location consent flow
  LocalNotifier.swift  the opt-in system notifications
  UpdateCenter.swift / UpdateSettings.swift  (compiled out of store builds)
  LaunchAtLogin.swift, DiagnosticsSupport.swift, LegalSettings.swift
  ActivityPanel/       the capsule in every size: the panel under the menu
                       bar, the compact and minimal slots, the Dynamic
                       Island's regions. SwiftUI over the payload alone,
                       compiled into the app and into the extension
  UI/                  the Settings window's tokens: accent (Theme), grid,
                       radius, window behaviour
  PanelFixtures.swift, Snapshot.swift, SelfTest.swift
                       fixed panel states, the capture run, the self-test
  Activity/            the overlay's copy; build.sh writes it there

ActivityKit/ (macOS 27.3+ SDK only, compiled via build.sh)
  NetSpeedActivityController.swift  the app's side of the capsule: asks for
                       it, renews it before its limit, brings it back when
                       the system loses it, leaves it when a person hides it
  NetSpeedActivityWidget.swift     the extension: compact, minimal, expanded
```

## Invariants

- **Dependency direction: app → Kit only.** Kit never imports SwiftUI,
  AppKit, or third-party code. Pure logic (deltas, selection, formatting,
  addresses, public-IP parse, notice rules, the capsule's schedule and
  budget, MMDB parsing) lives in Kit over plain values; `swift test` covers
  it without the app. App-target behavior (model transitions, copy
  round-trip, what crosses the seam) is covered by `tools/selftest.sh` with
  injected samples.
- **Zero-default-outbound privacy boundary.** With default settings the app
  performs no third-party network requests: counters come from local
  sysctl sampling and optional details from the local `nettop` sampler.
  Every external feature (public IP and region, reverse DNS, latency RTT,
  peer-IP country) is opt-in in `NetworkServicesSettings`, defaults OFF,
  never locked to a single vendor (the user supplies the endpoint or a
  local `.mmdb` file), and runs on ephemeral `URLSession` sessions with no
  disk cache. Store builds compile the telemetry sampler and updater out
  entirely under `APP_STORE`.
- **ActivityKit plain-value seam.** The app and the capsule's extension
  share one `Codable` wire type (`LiveActivityState` in
  `NetIslandKit/ActivityPayload.swift`), compiled into the app via SwiftPM
  and directly into the `.appex` by `build.sh`. The extension never reaches
  into app state and cannot fetch anything: every word the panel shows is
  translated and formatted by the app and carried in the payload. Every
  field added after the first release is optional, so an activity the
  system archived before it still renders.
- **The payload fits 4 KB.** `LiveActivityState.trimmedForBudget()` is
  applied to every push. The largest state the app can build fits untouched
  (pinned by `ActivityPayloadBudgetTests`); anything larger loses its least
  valuable content first, never a speed, the notice, or the graph.
- **The panel's views compile twice.** `Sources/NetIsland/ActivityPanel/`
  goes into the app (Swift 6, default MainActor isolation) and into the
  extension, by bare `swiftc` in Swift 5 mode. Its diagnostics appear only
  in `build.sh`'s output, and `build.sh` still exits 0 without the
  extension: read the whole build log. The folder imports the Kit only
  where there is a Kit module to import (`#if canImport(NetIslandKit)`),
  and uses `PanelTokens` instead of the app's `Space` and `Palette`.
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
- **Tests and captures leave the person's data alone.** `tools/selftest.sh`
  and `tools/snap.sh` run a hermetic copy (`tools/hermetic-copy.sh`): its
  own bundle identifier, so its own Settings domain; no `netisland://`
  scheme; no extension. The self-test journals every Settings key it
  writes (`SettingsJournal`) and the next launch restores them if the run
  dies; its traffic fixtures go to a throwaway usage ledger
  (`APP_USAGE_STORE`). It never asks the system for a capsule, and counts
  anything that would. The panel is the system's popover, which no app can
  capture: a capture run draws it off screen from `PanelFixtures`, which
  hold documentation values only — no real address, location, network name
  or usage history may reach an image that is published.
- **A release is notarized or it does not exist.** `tools/release.sh` is
  the way to produce release assets. It refuses a build that is not signed
  with a Developer ID certificate under the hardened runtime, or that
  Apple did not accept, and verifies the manifest with the keys compiled
  into the app.
- **Nothing identifies a Mac in this repo.** Fixtures and captures use RFC
  5737 and RFC 3849 addresses, a fictional city, and locally administered
  MAC addresses.

## Seams

- Kit's pure functions are the test seam. The capsule's rules are values
  over plain inputs and have table tests: `CapsuleNoticeTracker` (what the
  capsule announces, and when it stays quiet), `LiveActivitySchedule` and
  `CapsuleLossLog` (replacement timing, and the reading of a removal),
  `CapsuleAction.parse` (which URL may do what), `trimmedForBudget` (what
  a state too large loses). `ExternalEndpoints` keeps endpoint parsing
  injectable the same way.
- `SystemIslandHook` is the seam between the model and the capsule's
  driver. The app calls `activate`, `update`, `refresh`, `showAgain` and
  `deactivate`; the driver reports back on `hiddenChanged` and
  `enabledChanged`. A self-test replaces the seam at launch with closures
  that count, so the run can prove what crosses it without a capsule.
- The capsule belongs to the system. It has no menu of its own, so its
  panel's buttons reach the app as `netisland://` URLs (`CapsuleAction`);
  quit and copy carry a token the payload brought, and the app acts only
  when it matches. Settings is the app's only window (`SettingsOpener`
  opens it from the panel, from a reopen, and from the menu).

Design rules live in code: spacing and ink for the capsule in
`ActivityPanel/PanelTokens.swift` (fixed dark, both appearances), spacing
and accent for Settings in `UI/Grid.swift` and `UI/Theme.swift`, radii in
`UI/Radius.swift`. Design rules for people are in `design/DESIGN-SYSTEM.md`.
