# 002 — Card collapse reads as one piece: fade rides the shrink, content never reflows

- **Status**: DONE (executed 2026-11-15, verdict APPROVE)
- **Commit**: 448a3f9 (write-time HEAD)
- **Severity**: HIGH (the product's primary surface; every collapse shows it)
- **Category**: Easing & duration (§2) + Interruptibility (§4) + Performance/reflow (§5)
- **Estimated scope**: 5 files, ~50 changed lines (UI/Motion.swift, IslandModel.swift, UI/IslandView.swift, IslandWindow.swift, SelfTest.swift)

## Problem

The user reports (2026-11-15): collapsing the card shows all the INFO vanish
first while the black background lingers, then the background hides — a
two-beat, disjointed move — and the layout inside the panel JITTERS during
the transition. Apple's notch-island language (and AUDIT.md) wants the card
to read as ONE object: content and shape move together.

Three concrete defects produce that:

1. **Dead beat between content and shape.** `IslandModel.swift:122-131` —
   the collapse hides content by flipping `collapsing = true`, then sleeps
   0.15 s, and only THEN fires `onExpandedChange?(false)`, which starts the
   window shrink:

   ```swift
   // IslandModel.swift:122-131 — current
   guard value else {
       // Staged collapse: content fades first, then the panel shrinks.
       collapsing = true
       Task { [weak self] in
           try? await Task.sleep(for: .seconds(0.15))
           self?.expanded = false
           self?.collapsing = false
           self?.onExpandedChange?(false)
       }
       return
   }
   ```

2. **The content hide is INSTANT, not a fade.** `UI/IslandView.swift:241-245`
   keys the opacity off `collapsing`, but the only `.animation` on this
   branch is keyed to `model.expanded` (`UI/IslandView.swift:30`), so the
   `collapsing` flip drops opacity 1→0 in a single frame. Combined with (1)
   the user sees: content vanishes → 0.15 s of bare black card → shrink.

   ```swift
   // UI/IslandView.swift:241-245 — current
   CardView(model: model)
       .padding(.top, model.islandHeight)
       .opacity(model.collapsing ? 0 : 1)
       .accessibilityElement(children: .contain)
       .accessibilityAction(named: "Collapse") { model.setExpanded(false) }
   ```

3. **The card content REFLOWS during the shrink.** `UI/CardView.swift`'s
   root is `VStack { … }.frame(maxWidth: .infinity, maxHeight: .infinity,
   alignment: .top)` — it fills the hosting view, so while the window frame
   animates (340×596 → 284..409×32) the VStack re-lays-out at every
   intermediate size: rows re-wrap and stretch, which is the jitter. The
   content must be PINNED to its design size so the shrink CROPS it instead
   of reflowing it.

Also stale: `UI/Motion.swift:14-16` (`dismissShrink`) and `UI/Motion.swift:
43-45` (`dismissOut`) are unused leftovers of an older three-stage design —
retire them so the tokens don't lie.

## Target

One-piece collapse: the shape starts shrinking the moment collapse is
requested, the content fades ON the moving shape (parallel, not sequential),
the content is frozen at its design size (cropped, never reflowed), and the
collapsed flanks swap in exactly when the shrink lands.

Every value (from AUDIT.md §2: exits ease-out; on-screen morph ease-in-out;
UI budget ≤ 300–500 ms):

- Content fade: **ease-out, 0.15 s**, running IN PARALLEL with the shrink.
- Shape shrink: **ease-in-out, 0.35 s** (unchanged curve/duration — now the
  TOTAL collapse duration, not the second half of 0.5 s).
- Content mounted until **0.35 s** (the shrink's landing), then the flanks
  swap in on the settled island.
- Dead 0.15 s beat: deleted.

```swift
// UI/Motion.swift — target (replaces dismissShrink and dismissOut)
/// Card content fade during the one-piece collapse: the content fades ON
/// the shrinking shape (parallel), never before it (AUDIT.md §2 — exits
/// ease-out). Under Reduce Motion the hide is instant; opacity feedback
/// survives.
static func dismissFade(reduceMotion: Bool) -> Animation? {
    reduceMotion ? nil : .easeOut(duration: 0.15)
}

/// The one-piece collapse clock: the window shrink (AppKit) and the
/// card-mounted hold (model) share this single duration, so the flanks
/// swap in exactly as the shape lands.
static let collapseDuration: TimeInterval = 0.35
```

```swift
// IslandModel.swift:122-131 — target
guard value else {
    // One-piece collapse: the shape starts shrinking NOW while the content
    // fades on top of it; the flanks swap in when the shrink lands — never
    // mid-flight, which re-laid-out the content and jittered (002).
    guard !collapsing else { return }
    collapsing = true
    onExpandedChange?(false)
    collapseTask = Task { [weak self] in
        try? await Task.sleep(for: .seconds(Motion.collapseDuration))
        self?.expanded = false
        self?.collapsing = false
    }
    return
}
```

with a stored task beside the existing state (`IslandModel.swift`, next to
`private(set) var collapsing`):

```swift
/// The staged-collapse completion, so a collapse in flight is visible to
/// the state machine (re-entry is rejected while it runs).
private var collapseTask: Task<Void, Never>?
```

```swift
// UI/IslandView.swift:241-245 — target
CardView(model: model)
    .frame(width: Island.cardWidth,
           height: Island.cardHeight - model.islandHeight,
           alignment: .top)
    .padding(.top, model.islandHeight)
    .opacity(model.collapsing ? 0 : 1)
    .animation(animating ? Motion.dismissFade(reduceMotion: reduceMotion) : nil,
               value: model.collapsing)
    .accessibilityElement(children: .contain)
    .accessibilityAction(named: "Collapse") { model.setExpanded(false) }
```

The pinned `.frame(width:height:)` proposes the design size to CardView's
`maxWidth/maxHeight: .infinity` root, so the VStack stops reflowing: the
shrink crops a frozen card.

```swift
// IslandWindow.swift:243-248 — target (token swap only; same value)
NSAnimationContext.runAnimationGroup { context in
    context.duration = Motion.collapseDuration
    context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    context.allowsImplicitAnimation = true
    panel.setFrame(target, display: true)
}
```

```swift
// SelfTest.swift:289-294 — target (adjudicated amendment, 2026-11-15:
// the first execution run proved the fixed 0.3 s sleep reads `expanded`
// 50 ms before the new 0.35 s flip — the assertion's BEHAVIOR (hotkey
// collapses) is unchanged, so the fixed sleep becomes the same settle poll
// the dismissal checks use; the assertion itself is untouched)
let wasExpanded = model.expanded
HotKey.toggle()
check("hotkey action expands the card", model.expanded != wasExpanded)
HotKey.toggle()
// Collapse completes at Motion.collapseDuration (002): poll the flip — a
// fixed 0.3 s sleep read mid-flight.
for _ in 0..<20 { guard model.expanded != wasExpanded else { break }
    try? await Task.sleep(for: .seconds(0.05)) }
check("hotkey action collapses the card", model.expanded == wasExpanded)
```

## Repo conventions to follow

- ALL durations/curves live in `UI/Motion.swift` ("Never hard-code a
  duration or spring in a view") — the new tokens go there, nothing
  hard-coded at a call site.
- Per-value animation attachment, keyed to the exact state that changed —
  exemplar `UI/IslandView.swift:198-199` (digit roll):
  `.contentTransition(...)` + `.animation(animating ? Motion.numberRoll :
  nil, value: formatted.value)`. The fade above copies this shape.
- Reduce Motion branches through the Motion token returning `nil`
  (exemplar `Motion.expand(reduceMotion:)`); `animating` (=
  `!reduceMotion && !Snapshot.isActive`) is already computed at
  `UI/IslandView.swift:15`.
- `Motion` is `nonisolated` and referenced from `IslandModel` /
  `IslandWindow` freely today — no access changes needed.

## Steps

1. `UI/Motion.swift` — delete `dismissShrink` (lines 14-16) and `dismissOut`
   (lines 43-45) with their doc comments; add `dismissFade(reduceMotion:)`
   and `collapseDuration` exactly as in Target.
2. `IslandModel.swift` — add `private var collapseTask: Task<Void, Never>?`
   beside `collapsing`; replace the `guard value else { … }` block inside
   `setExpanded` with the Target version (fires `onExpandedChange?(false)`
   synchronously; Task sleeps `Motion.collapseDuration`; re-entry rejected
   while `collapsing`).
3. `UI/IslandView.swift` — replace the `CardView(model: model)` block with
   the Target version (pinned design-size frame + animated fade).
4. `IslandWindow.swift` — in `resize(expanded:)`, replace the literal
   `context.duration = 0.35` with `Motion.collapseDuration`.
5. `SelfTest.swift` — in the hotkey block (lines 289-294), replace the
   fixed `0.3` s sleep before the collapse assertion with the settle poll
   from the Target block. The assertion line itself must not change.

## Boundaries

- Do NOT touch the EXPAND path (`Motion.expand`, the grow animation, the
  card fade-in on expand) — separate opportunity, not this plan.
- Do NOT change `resize(expanded:)`'s curve or any other value; the only
  edit there is the token swap.
- Do NOT touch Snapshot fixtures or SelfTest EXCEPT for step 5 (the
  adjudicated hotkey-check amendment); if any OTHER self-test check breaks,
  STOP and report instead of retiming the test to pass.
- Do NOT add dependencies, do not restructure CardView internals.

## Verification

- **Mechanical**: `./build.sh` completes clean; `tools/selftest.sh` prints
  `SELFTEST PASS 49 checks` (the dismissal checks poll for settle and pass
  unmodified; the hotkey check is polled per step 5); `APP_SNAPSHOT=/tmp/
  shots APP_SNAPSHOT_PAGES=card,settings <app binary>` captures normally.
- **Feel check** (run the app, click the island to expand, then collapse by
  clicking outside AND by moving the pointer away):
  - The content fades WHILE the shape moves — there is no beat where the
    info is gone but the background sits still.
  - The card's rows never re-wrap, stretch, or jiggle during the shrink;
    the shrinking background CROPS a frozen card.
  - The collapsed flanks appear exactly as the shape lands — no flash of
    mid-flight layout, no bare-black frame.
  - Rapid re-click during the 0.35 s window is a calm no-op (no glitch, no
    half-open state).
  - Toggle Reduce Motion (System Settings) and collapse: content hides
    instantly, the shape still settles — feedback survives, movement drops.
  - For frame-by-frame: record the collapse with ⌘⇧5 screen recording at
    60 fps and step through in QuickTime — content opacity and shape size
    must change on the SAME frames, content never reflows.
- **Done when**: build + 49 self-test checks pass and every feel-check
  bullet holds on a live run.
