# 005 — Re-open during collapse: cancel and reverse instead of dropped input

- **Status**: DONE (executed 2026-11-30, isolated worktree off ac91e09)
- **Commit**: ac91e09
- **Severity**: MEDIUM
- **Category**: Interruptibility (§4)
- **Estimated scope**: 3 files (IslandModel.swift, IslandWindow.swift, SelfTest.swift), ~40 changed lines

## Problem

Collapse is a staged 0.35 s flight (`Motion.collapseDuration`): `collapsing`
goes true immediately, but `expanded` stays true until the collapse task
lands. During that window every re-open intent is silently discarded:

- Hotkey ⌥⌘N: `toggleExpanded()` computes `setExpanded(!expanded)` =
  `setExpanded(false)` — a no-op against the guard.
- Direct `setExpanded(true)` (the collapsed flanks' AXPress action,
  `IslandView.swift:191`): hits `guard expanded != value else { return }`
  because `expanded` is still true. (A mouse click can't reach the flanks
  mid-flight — they only mount after landing — but VoiceOver can.)

Current code, `Sources/NetIsland/IslandModel.swift:193-234`:

```swift
/// Click, hotkey, and accessibility action all land here.
func toggleExpanded() {
    setExpanded(!expanded)
}

func setExpanded(_ value: Bool) {
    guard expanded != value else { return }
    if value { refreshPublicIPIfNeeded() }
    revealTask?.cancel()
    revealTask = nil
    guard value else {
        // One-piece collapse: the shape starts shrinking NOW while the content
        // fades on top of it; the flanks swap in when the shrink lands — never
        // mid-flight, which re-laid-out the content and jittered (002).
        guard !collapsing else { return }
        collapsing = true
        cardRevealed = false
        onExpandedChange?(false)
        collapseTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Motion.collapseDuration))
            // `expanded` is still true here — flipping it is this task's
            // whole job (a mid-collapse re-expand is rejected by
            // setExpanded's guard, so there is nothing else to await).
            guard let self, self.collapsing else { return }
            self.expanded = false
            self.collapsing = false
            self.onCollapseLanded?()
        }
        return
    }
    expanded = true
    // Snapshot runs settle animations: the content is simply there. Live,
    // it blooms out of the notch after the shape has mostly landed.
    cardRevealed = Snapshot.isActive
    onExpandedChange?(true)
    guard !cardRevealed else { return }
    revealTask = Task { [weak self] in
        try? await Task.sleep(for: .seconds(Motion.revealDelay))
        guard let self, !Task.isCancelled, self.expanded, !self.collapsing else { return }
        self.cardRevealed = true
    }
}
```

`Sources/NetIsland/HotKey.swift:42-44` routes through `toggleExpanded()`:

```swift
static func toggle() {
    IslandWindowController.shared.model.toggleExpanded()
}
```

The AppKit layer is ALREADY fully interruptible: `resize(expanded:)`
(`IslandWindow.swift:349-418`) stops the in-flight spring and re-springs
`from: panel.frame` — position continuity is preserved on every retarget.
The model guard is the sole blocker. The one-piece collapse VISUAL staging
(plan 002, settled) must not change; only the input handling does.

Related dead work on the same state machine, `Sources/NetIsland/IslandWindow.swift:729-738`:

```swift
func setFullscreen(_ hidden: Bool) {
    guard let panel else { return }
    if hidden {
        frameSpring.stop()
        if model.expanded { model.setExpanded(false) }
        panel.orderOut(nil)
    } else {
        panel.orderFrontRegardless()
    }
}
```

`setExpanded(false)` synchronously fires `resize(false)`, launching a full
retract spring on a panel ordered out one line later — ~0.3 s of invisible
display-link work. The reversal below makes ordering matter, so fix it here.

## Target

Behavior: a re-open during the collapse flight CANCELS the collapse and
reverses from the current frame — content fades back in on the re-growing
shape, no flank flash, no dropped keystroke. A collapse during the EXPAND
flight already works (the `guard value else` path runs while
`expanded == true`) and must keep working, now also cancelling any pending
reveal cleanly (already handled by `revealTask?.cancel()`).

Exact values: no new curves or durations. Reversal reuses
`Motion.expand` (spring response 0.4, damping 0.82) via the existing
`resize(expanded: true)` path and `Motion.dismissFade` (easeOut 0.15) via the
existing `collapsing`-keyed opacity — the same tokens the normal paths use.

### IslandModel.swift — target `toggleExpanded` + `setExpanded`

```swift
/// Click, hotkey, and accessibility action all land here.
func toggleExpanded() {
    // A collapse in flight is logically collapsed: toggling re-opens
    // (reversal), it never sends a second collapse into the guard.
    setExpanded(!(expanded && !collapsing))
}

func setExpanded(_ value: Bool) {
    // Re-open mid-collapse is a REVERSAL, not a no-op: `expanded` stays
    // true through the flight, so the equality guard must let it through.
    guard expanded != value || (value && collapsing) else { return }
    if value { refreshPublicIPIfNeeded() }
    revealTask?.cancel()
    revealTask = nil
    guard value else {
        // One-piece collapse: the shape starts shrinking NOW while the content
        // fades on top of it; the flanks swap in when the shrink lands — never
        // mid-flight, which re-laid-out the content and jittered (002).
        guard !collapsing else { return }
        collapsing = true
        cardRevealed = false
        onExpandedChange?(false)
        collapseTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Motion.collapseDuration))
            guard let self, self.collapsing else { return }
            self.expanded = false
            self.collapsing = false
            self.onCollapseLanded?()
        }
        return
    }
    // Reversal: cancel the staged landing so the flanks never swap in and
    // the panel never snaps to the strip; the shape re-springs from its
    // current frame (resize retargets from panel.frame).
    collapseTask?.cancel()
    collapseTask = nil
    let reversing = collapsing
    collapsing = false
    expanded = true
    // Reversal: the content is fading out ON the shrinking shape; fade it
    // back in on the re-growing shape (dismissFade's reverse) — the
    // one-piece language, never a second bloom. Fresh expand stages the
    // bloom as before.
    if reversing { cardRevealed = true } else { cardRevealed = Snapshot.isActive }
    onExpandedChange?(true)
    guard !cardRevealed else { return }
    revealTask = Task { [weak self] in
        try? await Task.sleep(for: .seconds(Motion.revealDelay))
        guard let self, !Task.isCancelled, self.expanded, !self.collapsing else { return }
        self.cardRevealed = true
    }
}
```

Notes for the executor:
- `Task.sleep` throws on cancellation; `try?` swallows it, and the
  `guard self.collapsing` fails because reversal set `collapsing = false`
  synchronously before the sleep could resume — the landing is dead. The
  explicit `collapseTask?.cancel()` additionally kills a sleep that has not
  yet started. Both belts are intentional.
- On reversal, `cardRevealed = true` + `collapsing = false` make the two
  opacity modifiers in `IslandView.expandedContent` (lines 339-346) animate
  the content back: scale/offset return to 1/0 under `Motion.expand`, and
  the `collapsing`-keyed opacity returns to 1 under `Motion.dismissFade`
  (0.15 s ease-out) — content fades in ON the re-growing shape. Setting
  `cardRevealed = false` instead would re-run the 0.18 s bloom delay and
  double-fade; don't. Do not edit IslandView.swift; the existing modifiers
  produce this for free.
- Delete the now-false comment "(a mid-collapse re-expand is rejected by
  setExpanded's guard…)" — replaced above.
- Update the `collapseTask` property doc (`IslandModel.swift:66-68`):
  "…so a collapse in flight is visible to the state machine (a re-open
  cancels it and reverses)."

### IslandWindow.swift — target `setFullscreen`

```swift
func setFullscreen(_ hidden: Bool) {
    guard let panel else { return }
    if hidden {
        frameSpring.stop()
        // Order out FIRST: resize() snaps a hidden panel instead of
        // springing it — no display-link flight on an invisible window.
        panel.orderOut(nil)
        if model.expanded { model.setExpanded(false) }
    } else {
        panel.orderFrontRegardless()
    }
}
```

And in `resize(expanded:)` (`IslandWindow.swift:354-355`), extend the snap
condition:

```swift
let springLikeOld = Snapshot.isActive
    || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    || !panel.isVisible
```

The collapse task still runs its 0.35 s clock on the hidden panel and lands
the state (flanks-ready for return) — that is one sleep, not a display-link
flight; leave it. `onCollapseLanded` calls `setFrame` on the ordered-out
panel, which stays hidden (AppKit `setFrame` does not order a window in).
`updateGapRange` guards `!model.expanded` in the model, so the collapse
flight cannot widen the strip mid-reversal either.

## Repo conventions to follow

- State machine lives in `IslandModel`; the controller only adapts
  (`onExpandedChange`, `onCollapseLanded`). Keep that split.
- All timing through `Motion` — this plan adds NO new tokens.
- Self-test style exemplar: the settle-poll at `SelfTest.swift:293-297`
  (poll state, never fixed sleeps for assertions).

## Steps

1. `Sources/NetIsland/IslandModel.swift` — replace `toggleExpanded()` and
   `setExpanded(_:)` with the Target versions; update the two comments named
   above.
2. `Sources/NetIsland/IslandWindow.swift` — replace `setFullscreen(_:)` with
   the Target version; extend `springLikeOld` with `|| !panel.isVisible`.
3. `Sources/NetIsland/SelfTest.swift` — after the existing hotkey
   expand/collapse block (currently ends line 297 with
   `check("hotkey action collapses the card", …)`), add a reversal check in
   the same style:

```swift
// 005: a re-open during the collapse flight reverses it — the input is
// never dropped and the landing never fires.
model.setExpanded(true)
for _ in 0..<20 { guard model.cardRevealed else { break }
    try? await Task.sleep(for: .seconds(0.05)) }
model.setExpanded(false)
check("collapse in flight", model.collapsing)
model.toggleExpanded()
check("re-open mid-collapse reverses the collapse",
      model.expanded && !model.collapsing && model.cardRevealed)
try? await Task.sleep(for: .seconds(Motion.collapseDuration + 0.1))
check("cancelled collapse never lands", model.expanded && !model.collapsing)
model.setExpanded(false)
for _ in 0..<20 { guard model.expanded else { break }
    try? await Task.sleep(for: .seconds(0.05)) }
```

   (`cardRevealed` is `private(set)` — readable from SelfTest. If the
   preceding hotkey block left the card collapsed, the `setExpanded(true)`
   above is a fresh expand; the poll waits out `Motion.revealDelay`.)

## Boundaries

- Do NOT change the collapse VISUAL staging (fade-on-shrink, flanks swap on
  landing, notch-band anchoring) — plan 002, settled.
- Do NOT touch `SpringFrameAnimator` (velocity reset on retarget is a
  documented, accepted tradeoff).
- Do NOT change `Motion.swift`, `IslandView.swift`, `CardView.swift`, or any
  curve/duration.
- Do NOT retime existing self-test checks; only ADD the block in step 3. If
  an existing check breaks, STOP and report.
- If cited code doesn't match (drift since ac91e09), STOP and report.

## Verification

- **Mechanical**: `./build.sh` clean; `tools/selftest.sh` exits 0 including
  the three new checks; `swift test --disable-sandbox --scratch-path
  ~/Library/Developer/NetIsland/test-build` passes (Kit untouched, regression
  only).
- **Feel check** (live app):
  - Expand, then press ⌥⌘N twice quickly (second press within ~0.3 s of the
    first): the card visibly REVERSES mid-shrink and re-opens — content
    fades back in on the growing shape. No dropped keystroke, no flank
    flash, no snap.
  - Click the island to expand, click outside to collapse, then click the
    notch strip area again during the shrink: same reversal.
  - Spam ⌥⌘N ten times: the card ends in a consistent state (open or
    collapsed), never half-open, never a black rectangle parked mid-screen.
  - Enter fullscreen (any app) with the card open: the island disappears
    immediately; return: the collapsed strip is back, correct frame.
  - Reduce Motion ON: reversal is instant (snap), state still consistent.
  - Frame-by-frame: ⌘⇧5 record a reversal at 60 fps, step in QuickTime —
    the shape's width must be continuous across the reversal frame (no
    jump back to the notch band), content opacity rises while width grows.
- **Done when**: build + self-test (with new checks) + unit tests pass and
  every feel-check bullet holds.