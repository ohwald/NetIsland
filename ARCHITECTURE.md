# Architecture

NetIsland, macOS 26+, Swift 6, main-actor default isolation in the app target.

```text
NetIslandKit (no SwiftUI, plain defaults)
  Traffic.swift        sysctl route-table sampling, addresses, selection
  Fullscreen.swift     fullscreen-space coverage check (CGWindowList)
  WindowList.swift     shared on-screen window-list parse (CGWindowList)
  SpeedFormat.swift    auto-unit speed formatting
  GeoIP.swift          keyless HTTPS region + public-IP fetch
  NotchGeometry.swift  pure island/pill/card/dodge frames, table-tested
  MenuBarOverflow.swift pure overflow toggle / hide verdict, table-tested
NetIsland (app, depends on Kit)
  IslandModel          1 Hz sampler + published card state (@Observable)
  IslandWindow         borderless panel, expand resize; converts NSScreen
                       into NotchGeometry values
  AXExtras             Accessibility reads and grant prompt; delegates every
                       verdict to Kit's MenuBarOverflow
  UI/                  IslandView (collapsed surface), CardView (expanded
                       detail, own file), IslandShape, TrafficGraph,
                       Theme/Grid/Surfaces/Radius/Motion/Layout tokens
  Snapshot, SelfTest agent harnesses
```

- Dependency direction: app → Kit only. Kit never imports SwiftUI or AppKit.
- Pure logic (deltas, selection, formatting, addresses, public-IP parse,
  window geometry) lives in Kit over plain values; `swift test` covers it
  without the app. App-target behavior (model transitions, copy round-trip,
  panel ordering) is covered by `tools/selftest.sh` with injected samples.
- The island panel is the only surface; Settings is a SwiftUI scene.
  `IslandWindowController` owns panel ordering and follows
  `IslandModel.expanded`; it converts `NSScreen` into `NotchGeometry` and
  delegates all frames. Layout tokens live in `UI/Layout.swift`.
- Seams: Kit's pure functions are the test seam. `NotchGeometry` is a
  value-type seam — any screen frame, notch areas or metrics can be
  injected, so the geometry that caused four FIXLOG bugs now has table
  tests instead of only live-window probes. `MenuBarOverflow` is the same
  pattern for the AX area: `AXExtras` owns the Accessibility read, Kit owns
  the verdict, so the whole hide matrix is table-tested without launching
  the app (M9 check-in).

Design rules and tokens: `design/DESIGN-SYSTEM.md`. Story backlog:
`docs/STORIES.md`. Bug rules: `docs/FIXLOG.md`. Architecture check-ins:
`docs/architecture-review-2026-11-04.md` and
`docs/architecture-review-2026-11-06.md` — the M6 review moved `CardView`
to its own file and extracted `NotchGeometry` into Kit; the M9 review
extracted `MenuBarOverflow`. `IslandLayout` remains the open
Worth-exploring card.
