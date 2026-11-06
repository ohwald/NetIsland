# Architecture review — 2026-11-06

Check-in at the end of M6 (S-021–S-025). Survey only; no code changed in
this step. Supersedes the re-check notes in `architecture-review-2026-11-04.md`.

## Survey

- Targets unchanged: `NetIsland` (app, main-actor default isolation) →
  `NetIslandKit` (pure logic, no SwiftUI/AppKit). Dependency direction is
  still app → Kit only.
- File sizes (was ~260 / ~250 / ~190 at the last review):

  | File | Lines | 30-day commits |
  | --- | --- | --- |
  | `UI/IslandView.swift` | 482 | 24 |
  | `IslandWindow.swift` | 467 | 17 |
  | `IslandModel.swift` | 433 | 24 |
  | `SelfTest.swift` | 305 | 22 |
  | `NetIslandKit/Traffic.swift` | 262 | 8 |

  `IslandWindowController` (~404 lines, 49–452) and `IslandModel` (~415
  lines) both cross the **type over 400 lines** signal. `IslandView.swift`
  holds two types (`IslandView` ~216, `CardView` ~261), neither over 400.
- Churn is concentrated: the card, the model, the window and the self-test
  are the top four files; `Traffic.swift` is comparatively stable.
- **FIXLOG has 4 entries in the geometry/layout area** — coordinate systems
  (line 45), notch-swallowed pixels (73), left-only anchor (102),
  secondary-display overlap (141). That crosses the "same area in 3
  fix-log entries" signal. All four were found by a live probe or a
  screenshot, never by a unit test: the geometry has no test seam.
- No drifted `private struct` copies; no `@unchecked Sendable`, no
  `nonisolated(unsafe)`; no protocol with a single conformer.
- `SelfTest.swift` (305) and `Snapshot.swift` (175) are test hooks inside
  the app target. That is deliberate: a single-instance menu bar app cannot
  launch a second copy with `--selftest`, so the harness must be in-process.
- Found during the M6 final verification: one run of `tools/snap.sh` on a
  two-display Mac lost its 3 region captures (`screencapture -R`, "could not
  create image from rect") while the window captures (`-l`) still worked. A
  later run on the SAME arrangement (main `0..1920`, notched secondary
  `-1496..113`, island at global x `-1112..-828`) produced all 5 pages,
  including all 3 region shots with a NEGATIVE x. So the earlier failure was
  not caused by negative coordinates or by `NSScreen.screens[0].frame.maxY`:
  it is intermittent, most likely display-sleep / window-server state, and
  `Snapshot.swift` already declares an IOPM assertion to wake the display.
  Not an app rendering bug. Full 5-page sets exist for both arrangements
  (`/tmp/ni-shots4/`, `/tmp/NetIsland-shots/`).

## Cards

## CardView into its own file  [Strong]

Files: `Sources/NetIsland/UI/IslandView.swift` (482 lines, two types:
`IslandView` 1–220, `CardView` 222–482).
Signal: the 2026-11-04 review said "split CardView to its own file at the
next touch"; M6 then touched it twice (S-021, S-022) and it grew to 261
lines. 24 of the last 30-day commits land in this one file.
Problem: every card change — a row, a section, a label — edits the same file
as the collapsed island, which has different layout rules (native ink vs
black surface, hover geometry, hit-testing). Two unrelated surfaces share
one diff and one file history.
Proposal: pure move. New `UI/CardView.swift` holds `CardView` and all of its
helpers (`headline`, sections, `interfaceRows`, `row`, `publicRow`,
`regionRow`, `flag`, `copyButton`, `speedLabel`). `IslandView.swift` keeps
`IslandView` + `expandedContent`'s `CardView(model:)` call. Interface is
unchanged: `CardView(model: IslandModel)` stays internal in the same module.

```swift
// UI/CardView.swift
import SwiftUI
import NetIslandKit

struct CardView: View {
    let model: IslandModel
    var body: some View { /* unchanged */ }
    // all existing private helpers, unchanged
}
```

Benefits: pure locality — card work stops touching island code and vice
versa. Leverage is modest but the cost is near zero: no new types, no
changed behavior, no new seam.
Proof of same behavior: `swift test` (33), `tools/selftest.sh` (39),
`grid-lint.sh` + `check-layout.swift`, and `card-light/dark.png` reviewed
by eye (live speed values differ per run, so compare structure, not bytes).
Plan: one move commit, then build and snapshot. No follow-up step needed.

## NotchGeometry as a pure, testable value type  [Worth exploring]

Files: `Sources/NetIsland/IslandWindow.swift` (467 lines;
`IslandWindowController` ~404) and `UI/Layout.swift`.
Signal: type over 400 lines **and** 4 FIXLOG entries in the same area.
Problem: `islandFrame`, `expandedFrame`, `pillFrame`, `collapsedFrame` and
the dodge decision all take `NSScreen` and read `auxiliaryTopLeftArea` /
`safeAreaInsets` directly. They can only be exercised by launching a real
window and measuring it with CGWindowList — which is exactly how all four
geometry bugs slipped through. There is no unit test for the notch math.
Proposal: a plain `NotchGeometry` value in Kit (or a small app-target
struct) that takes plain values — screen frame, left/right area widths,
top inset, slot, dodge, leftOnly — and returns `CGRect`s. The controller
passes `NSScreen`'s numbers in and keeps only the AppKit side
(panel, ordering, screen-change notifications).

```swift
struct NotchGeometry {
    var screenFrame: CGRect
    var leftWidth: CGFloat, rightWidth: CGFloat, topInset: CGFloat
    func islandFrame(slot: CGFloat, dodge: CGFloat, leftOnly: Bool) -> CGRect?
    func expandedFrame() -> CGRect
}
```

Benefits: locality for the fourth geometry bug — a regression becomes a
unit test over numbers instead of a live screen probe. Leverage: the
self-test's frame assertions can be replaced by table tests.
Proof of same behavior: existing self-test geometry checks +
`CGWindowList` frame measurements (487..771 vs cutout 771.5) as a golden
value before and after.
Plan: (1) add the type + table tests, (2) route the controller through it,
(3) delete the old inline math. Three commits.
Risk: medium — screen coordinates are global/negative on secondary displays,
so the value type must keep the exact current arithmetic.

Observation (FIXED 2026-11-06 in S-026, one loop after this check-in):
`layoutDecision`'s `available = screenFrame.width - notchRight - flank`
subtracted a GLOBAL x (`notchRight`) from a RELATIVE width — on this Mac's
secondary notched display that read `1496-(-668)-84=2080` instead of 584,
so the two-sided layout could engage too easily (one contributor to the
secondary-display overlap in FIXLOG). It was deliberately left alone here
because a refactor must not change behavior; the next loop fixed it with
`screenFrame.maxX`, two table tests and a FIXLOG entry.

## IslandLayout out of the sampler model  [Worth exploring]

Files: `Sources/NetIsland/IslandModel.swift` (433 lines), plus
`IslandWindow.swift`, `UI/IslandView.swift`, `SelfTest.swift`.
Signal: type over 400 lines; the M2 Speculative card from 2026-11-04
graduated to "Worth exploring when M6-class features begin" — M6 is done.
Problem: `IslandModel` mixes 6 concerns: sampled traffic (download/upload/
interfaces/totals/addresses/history), region cache, layout state
(`expanded`, `collapsing`, `hovered`, `pill`, `islandHeight`, `dodgeRight`,
`leftOnly`, `fullscreen`), copy feedback, network path verdict, and
snapshot fixtures. 39 self-test assertions all drive one god model; a
layout change edits the sampler's file.
Proposal: extract an `IslandLayout` @Observable holding the layout flags
and the three callbacks (`onExpandedChange`, `onRegionChange`,
`onFullscreenChange`). `IslandModel` keeps traffic, region, copy and path.
Benefits: layout changes stop touching sampler tests; the card and window
each observe the type they actually need.
Proof of same behavior: all 39 self-test checks, snapshots, and the
`left-only frame stays left of the cutout` guard.
Plan: (1) add `IslandLayout`, (2) move flags + callbacks one group at a
time, (3) update the 3 callers. At least three commits.
Risk: high for the benefit — this is the widest diff of the three cards,
and the flags are read from `IslandView`, `CardView`, `IslandWindowController`
and `SelfTest`. Do it before the next big feature, not as a cleanup.

## Considered, not recommended

- **A protocol seam in front of `Traffic.counters()`** — Kit functions are
  already static and take plain values; the self-test injects snapshots
  through `apply(previous:now:elapsed:)`. A protocol would be a
  pass-through and fails the deletion test.
- **A third SwiftPM target for networking** — `GeoIP` is one function; a
  target would spread complexity to every caller.
- **Moving `SelfTest.swift` / `Snapshot.swift` out of the app target** — a
  single-instance menu bar app cannot launch a second copy with
  `--selftest`, so the harness has to run in-process. Keeping it is correct.
- **Splitting `Traffic.swift`** (262 lines, 5 responsibilities) — under both
  size signals and stable (8 commits). Revisit if S-023's latency checker
  ever lands.

## Top recommendation

**CardView into its own file** — the only `Strong` card. It was already
planned in the previous review, the file has since doubled, and it is a
zero-behavior-risk move with a complete proof (tests + snapshots).

Result (2026-11-06): `CardView` was moved to `UI/CardView.swift`, and the
`NotchGeometry` card below was also completed —
`Sources/NetIslandKit/NotchGeometry.swift` now holds all five calculations
with eight table tests pinned to live CGWindowList golden values, and
`IslandWindowController` only converts `NSScreen` into plain values and
delegates. Proof was identical before and after: 41 unit tests, 39
self-test checks, grid-lint, 5 snapshots, and a live window still reading
x=-1112..-828 on the secondary notched display. `IslandLayout` is the one
card left for the user to pick.

## M7 check-in (post-S-026, 2026-11-06)

Re-surveyed after S-026; no code changed in this check-in.

- Sizes moved with the refactors above: `IslandView.swift` 482 → 220
  (`CardView` 264 in its own file), `IslandWindow.swift` 467 → 443, and
  `NetIslandKit/NotchGeometry.swift` is new at 118 lines. No file is over
  600 lines. `IslandModel` (~415) still crosses the type-over-400 signal —
  exactly the open `IslandLayout` card — while `IslandWindowController`
  shrank by ~24 lines when the inline geometry moved to Kit.
- **Survey correction**: the earlier claim "no `@unchecked Sendable`, no
  `nonisolated(unsafe)`" was wrong. `Activity/NetSpeedActivityController.swift`
  has both — `ActivityBox: @unchecked Sendable` and `nonisolated(unsafe)
  static var activity`. They are deliberate and documented in-file: the box
  lets update/end Tasks hold an `Activity` reference under Swift 6 without a
  sending error, and the whole type is `@MainActor @available(macOS 27.3, *)`.
  `App.swift:35` still comments out `install()`, so this v2 path is dormant
  on 27.2. No change needed; revisit when the 27.3 overlay is activated.
- **Signal retired**: the geometry area now has 5 FIXLOG entries, but the
  "no test seam" half of that signal is gone — `NotchGeometryTests.swift`
  has 10 table tests (43 unit tests total) covering every frame, the dodge
  decision and the secondary-display budget. Future regressions land in
  `swift test`, not in a live CGWindowList probe.
- Churn is still concentrated in the card / model / window / self-test,
  unchanged from the M6 survey. No drifted `private struct` copies, no
  single-conformer protocol, no new target boundary.

## M9 check-in (post-S-028/S-029, 2026-11-06)

Re-surveyed after the Card footer, cross-display overflow detection and the
stable signing identity. Survey only; no code changed in this step.

- Sizes: `IslandWindow.swift` 495, `IslandModel.swift` 442, `SelfTest.swift`
  363, `UI/CardView.swift` 293, `AXExtras.swift` 176 (up from ~86 this
  session), `Snapshot.swift` 181. Two types cross the 400-line signal;
  nothing is over 600. Churn is unchanged: story backlog, card, model,
  window, self-test.
- **FIXLOG now has 15 entries, 6 of them in the AX / grant / menu-bar
  layout area** (45, 73, 102, 141, 162, 179, 198, 218, 239). The newest four
  all came from this session's overflow-avoidance work. That crosses the
  "same area in 3 fix-log entries" signal with room to spare.
- No drifted `private struct` copies, no new protocol, no new target. The
  two Swift friction points are the documented dormant `@unchecked
  Sendable` in the ActivityKit overlay and the item below.

## Cards (M9)

## MenuBarOverflow decisions into NetIslandKit  [Strong]

Files: `Sources/NetIsland/AXExtras.swift` (176),
`Sources/NetIsland/IslandWindow.swift` (495),
`Sources/NetIsland/SelfTest.swift` (363).
Signal: pure logic inside an `@MainActor` AppKit type that the unit-test
target cannot compile against; 6 FIXLOG entries in this area.
Problem: `isExpanded`, `anyExpanded`, `shouldHideSpeeds` and the leftmost
icon comparison are plain String/Bool/CGFloat decisions, but they live in
`AXExtras` (`@MainActor`, imports AppKit + ApplicationServices).
`NetIslandKitTests` depends only on Kit, so 11 assertions were pushed into
the in-process SelfTest instead — they need a whole app launch to run. The
pill regression from S-029 (a geometric hint hiding the capsule's speeds
forever) is exactly what a table test would have caught before commit.
Proposal: a plain Kit type with no AppKit dependency:

```swift
public enum MenuBarOverflow {
    public static let identifierPrefix: String
    public static func isOverflowToggle(_ id: String) -> Bool
    public static func isExpanded(identifier: String) -> Bool
    public static func anyExpanded(in ids: [String]) -> Bool
    public static func iconsReachLeft(of threshold: CGFloat,
                                      leftmostIconX: CGFloat?) -> Bool?
    public static func shouldHideSpeeds(toggleExpanded: Bool,
                                        iconsIntrude: Bool?,
                                        isPill: Bool) -> Bool
}
```

`AXExtras` keeps only AX reads and the grant prompt, delegating every
verdict to Kit. Benefits: locality (one place decides), leverage (the
whole matrix is table-tested without launching the app, and SelfTest drops
back to app-only integration checks). Depth is high: five decisions behind
a small interface; deletion would spread them back into an untestable type.
Proof of same behavior: 54 self-test / 43 unit before; after, the moved
assertions become unit tests while SelfTest keeps the UserDefaults -> model,
Settings-opener and live-AX checks; grid-lint, 5 snapshots and the live
window frame are unchanged.
Plan: (1) add the Kit type plus table tests, no caller changes; (2) route
`AXExtras` and its callers through it and delete the 11 shallow assertions.
Two commits.

## IslandLayout out of the sampler model  [Worth exploring]

Files: `Sources/NetIsland/IslandModel.swift` (442), plus callers in
`IslandWindow.swift`, `UI/`, `SelfTest.swift`.
Signal: type over 400 lines; carried over from the M6 review.
Problem: `IslandModel` mixes sampled traffic, region cache, layout flags,
copy feedback, network path verdict and snapshot fixtures. A layout change
edits the sampler's file and its 50+ self-test checks.
Proposal: an `IslandLayout` @Observable holding the layout flags and the
three callbacks; `IslandModel` keeps traffic, region, copy and path.
Benefits: layout stops touching sampler tests. Risk: widest diff of the
three cards (flags are read from four files), so do it before a big feature,
not as a cleanup. Leave for the user.

## Splitting AXExtras again  [Speculative]

Files: `Sources/NetIsland/AXExtras.swift` (176).
Signal: file doubled this session.
Problem: it now holds per-app icon reads, MenuBarAgent window reads, grant
prompting and verdict logic in one type. But once the Strong card above
lands, only AX reads and the grant remain (~130 lines) — two cohesive jobs
for one adapter, and a split would be a pass-through boundary. No action.

## Considered, not recommended

- **Splitting `IslandWindowController`** (495 lines) — it owns panel
  ordering, placement, dodge, overflow polling and screen changes, but each
  is a short method over the same panel; a split needs shared state and
  would add wrappers rather than remove complexity. Revisit with
  `IslandLayout`.
- **Moving `SelfTest.swift` / `Snapshot.swift` out of the app target** — a
  single-instance menu bar app cannot launch a second copy, so the harness
  must stay in-process. Unchanged from M6.
- **A protocol seam in front of `AXExtras`** — the Kit type is already a
  plain-value seam; a protocol would be a pass-through and fails the
  deletion test.

## Top recommendation (M9)

**MenuBarOverflow decisions into NetIslandKit** — the only `Strong` card.
It is a pure move with zero behavior change, and it closes the exact test
seam whose absence let the S-029 pill bug reach a commit.

Result (2026-11-06): DONE in two commits. Step 1 added
`NetIslandKit/MenuBarOverflow.swift` and six table tests with no caller
changes; step 2 routed `AXExtras` and `IslandWindowController` through it,
deleted the three pure functions from `AXExtras` and replaced 11 shallow
SelfTest assertions with the table tests. `AXExtras` is now an adapter
that only reads the AX tree and requests the grant. Proof: 49 unit tests
(8 suites), 42 self-test checks, grid-lint, 5 light/dark snapshots and
`check-layout` 5/5; the live window and snapshots are unchanged.

## Final status: version one is closed (2026-11-06)

No new Strong card, and **no open cards remain for v1**. The two cards still
listed above are declined for version one:
- `IslandLayout` (Worth exploring): a wide, internal refactor of
  `IslandModel`'s six state groups with no user-visible benefit and no
  feature milestone to justify the risk. Reopen only if a v2 feature has to
  touch that state.
- Splitting `AXExtras` again (Speculative): after the Strong card it is a
  ~130-line adapter with two cohesive jobs; a split would be a pass-through
  boundary. No action.

All 29 stories are done; every automatable acceptance line is covered by
tests, self-test, snapshots and grid checks. The code is fine to ship. The
only remaining work is the environment-bound manual checklist in
`docs/STORIES.md`. Nothing here needs another decision.
