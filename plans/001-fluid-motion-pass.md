# 001 — Fluid motion pass: digit rolls, card spring, smooth graph flow

- **Status**: TODO
- **Commit**: ba45c10 (write-time HEAD)
- **Severity**: MEDIUM (feel polish on the product's primary surfaces)
- **Category**: Easing & duration + Physicality + Missed opportunities
- **Estimated scope**: 3 files, ~80 changed lines (Motion.swift, UI/IslandView.swift, UI/TrafficGraph.swift)

## Problem

Three motion deficiencies on the two always-visible surfaces, reported by the
user: digit changes feel abrupt, the card expand feels stiff ("要更 Q 弹"),
and the graph redraws with a visible one-second jump ("要丝滑").

1. `UI/IslandView.swift` — flank digits animate with
   `.animation(animating ? Motion.numberRoll : nil, value: model.download)`
   where `Motion.numberRoll = .snappy(duration: 0.15)`. Two defects: the
   modifier sits on the whole HStack (a unit swap rolls digits oddly), and
   0.15 s is brisker than the readable roll range (200–250 ms for
   occasional text changes — AUDIT.md §2).

2. `UI/Motion.swift:10` — `expand` uses
   `.spring(response: 0.35, dampingFraction: 1.0)` (critically damped). The
   user explicitly wants visible springiness ("要更 Q 弹") on this
   occasional, high-emotion surface. AUDIT.md §4: bounce 0.1–0.3 is
   appropriate for playful moments; the notch-island category standard
   (docs/research/design.md) is response ≈ 0.35–0.4 with soft bounce.

3. `UI/TrafficGraph.swift` — the curve is a Path rebuilt from the 60-sample
   ring buffer on every 1 Hz poll; each new sample shifts the polyline one
   slot left instantly (a visible 1-second strobe while the card is open).
   There is no sub-second continuity.

## Target

All values below are exact. `Motion.swift` gains/changes:

```swift
// UI/Motion.swift — target
/// Card expand: soft bounce on an occasional, playful surface
/// (AUDIT.md §4 bounce range 0.1–0.3; user requested springy).
static func expand(reduceMotion: Bool) -> Animation? {
    reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.82)
}

/// Speed digits roll: readable without smearing (AUDIT.md §2,
/// occasional text changes 200–250 ms).
static let numberRoll: Animation? = .snappy(duration: 0.25)
```

`UI/IslandView.swift` — scope each value's roll to its own Text (the unit
and arrow texts never animate):

```swift
// target — per-value animation, unit static
Text(formatted.value)
    .contentTransition(animating ? .numericText() : .identity)
    .animation(animating ? Motion.numberRoll : nil, value: formatted.value)
```
Apply inside `flank(...)` for the value Text only (both clusters); remove
the HStack-level `.contentTransition`/`.animation` pair and the
`animating ? Motion.numberRoll : nil, value: model.download/upload`
HStack-level modifiers.

`UI/TrafficGraph.swift` — continuous flow: wrap the curve layer in
`TimelineView(.animation)` and offset the Path horizontally by the elapsed
fraction of the current second, so the polyline translates smoothly instead
of jumping slot-per-second. Reduced Motion or snapshot mode
(`Snapshot.isActive`) renders the current static Path exactly.

```swift
// target — continuous horizontal flow (sketch)
TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !flowing)) { timeline in
    let fraction = flowing
        ? timeline.date.timeIntervalSince(model.lastSampleDate) / 1.0
        : 0
    curve(keyPath, width: size.width, slotWidth: size.width / 59,
          phase: fraction)   // x = (i + 1 - phase) * slotWidth
}
```
`flowing = !reduceMotion && !Snapshot.isActive && history.count >= 2`.
The graph needs the model's last-sample date: expose
`var lastSampleDateForGraph: Date?` on IslandModel (read-only wrapper over
the existing `@ObservationIgnored lastSample`).

## Repo conventions to follow

- All curves/durations live as tokens in `UI/Motion.swift` — this plan only
  edits that file for values (exemplar: the existing `expand` token).
- Reduced Motion already gates via `Motion.expand(reduceMotion:)` and the
  `@Environment(\.accessibilityReduceMotion)` pattern in `UI/IslandView.swift`.
- Snapshot determinism: `Snapshot.isActive` gating exists in
  `UI/IslandView.swift` (`animating` flag) — extend the same flag to the
  graph flow.
- 60-sample ring buffer + `SpeedSample` live in `IslandModel.swift`
  (`recordSample`, `seedHistoryForSnapshot`) — the graph reads
  `model.history` only.

## Steps

1. `UI/Motion.swift`: replace `expand` body and `numberRoll` with the exact
   target values above (keep `dismissShrink`, `quick`, `select`, `appear`,
   `dismissOut` untouched).
2. `UI/IslandView.swift` `flank(...)`: move the animation pair from the
   HStack onto the value `Text` only; add `.contentTransition(animating ?
   .numericText() : .identity)` on that Text; delete the HStack-level
   `.contentTransition`/`.animation(value: model.download/upload)`.
3. `IslandModel.swift`: add the read-only `lastSampleDateForGraph` wrapper.
4. `UI/TrafficGraph.swift`: add the `TimelineView` flow per the sketch; keep
   the hairline baseline for `history.count < 2`; reduced-motion and
   snapshot render static (`flowing == false`).
5. Build, run `tools/selftest.sh` (32 checks), `tools/snap.sh`
   `APP_SNAPSHOT_PAGES=island,card`.

## Boundaries

- Do NOT touch `dismissShrink`/collapse staging (already correct).
- Do NOT animate the unit texts, region, legend, or totals (design rule:
  units never animate).
- Do NOT add dependencies; TimelineView and springs are framework-native.
- Do NOT change the ring buffer semantics (60 samples, 1 Hz).

## Verification

- **Mechanical**: `./build.sh` clean; `tools/selftest.sh` PASS 32;
  `tools/grid-lint.sh` PASS.
- **Feel check** (run the app, card open):
  - Download a large file: digits roll in place; the unit "MB/s" never
    slides; neighboring flanks do not shift width.
  - Click the island: the card springs out with a single soft overshoot at
    the end (not several wiggles); clicking again mid-animation reverses
    smoothly from wherever it is.
  - Card open on idle traffic: the graph flows left at a constant slow
    rate with no per-second jump.
  - Enable Reduce Motion (System Settings): expand becomes a fade; graph
    redraws without continuous scroll.
- **Done when**: all four feel checks pass and the full verification chain
  is green.
