# Architecture

NetIsland, macOS 26+, Swift 6, main-actor default isolation in the app target.

```text
NetIslandKit (no SwiftUI, plain defaults)
  Traffic.swift      sysctl route-table sampling, addresses, selection
  Fullscreen.swift   fullscreen-space coverage check (CGWindowList)
  SpeedFormat.swift  auto-unit speed formatting
  GeoIP.swift        keyless HTTPS region + public-IP fetch
NetIsland (app, depends on Kit)
  IslandModel        1 Hz sampler + published card state (@Observable)
  IslandWindow       borderless panel, notch geometry, expand resize
  UI/                IslandView (collapsed surface), CardView (expanded
                     detail, own file), IslandShape, TrafficGraph,
                     Theme/Grid/Surfaces/Radius/Motion/Layout tokens
  Snapshot, SelfTest agent harnesses
```

- Dependency direction: app → Kit only. Kit never imports SwiftUI or AppKit.
- Pure logic (deltas, selection, formatting, addresses, public-IP parse)
  lives in Kit as static functions over plain values; `swift test` covers it
  without the app. App-target behavior (model transitions, window geometry,
  copy round-trip) is covered by `tools/selftest.sh` with injected samples.
- The island panel is the only surface; Settings is a SwiftUI scene.
  `IslandWindowController` owns panel geometry and follows
  `IslandModel.expanded`; layout tokens live in `UI/Layout.swift`.
- Seams: none needed yet — Kit functions are the test seam (static, pure).
  Revisit when a dependency can't be replaced in a test.

Design rules and tokens: `design/DESIGN-SYSTEM.md`. Story backlog:
`docs/STORIES.md`. Bug rules: `docs/FIXLOG.md`. Architecture check-ins:
`docs/architecture-review-2026-11-04.md` and
`docs/architecture-review-2026-11-06.md` — the M6 review moved `CardView`
to its own file and left `NotchGeometry` / `IslandLayout` as Worth-exploring
cards.
