# 004 — Gate hover and dodge motion on Reduce Motion and snapshots

- **Status**: DONE (executed 2026-11-30, isolated worktree off ac91e09)
- **Commit**: ac91e09
- **Severity**: MEDIUM
- **Category**: Accessibility (§6) + snapshot determinism (§5)
- **Estimated scope**: 2 files, ~10 changed lines

## Problem

Two animation attachments bypass both gates every other animated site uses.

`Sources/NetIsland/UI/IslandView.swift:192-193` — current:

```swift
.animation(Motion.hoverGrow(reduceMotion: reduceMotion), value: model.hovered)
.animation(Motion.quick, value: model.dodgeRight)
```

1. **Reduce Motion**: `Motion.quick` (`Sources/NetIsland/UI/Motion.swift:48`,
   `static let quick: Animation? = .snappy(duration: 0.15)`) has no
   reduceMotion variant and is passed unconditionally. `dodgeRight` moves the
   ↑ flank's position; it changes on every frontmost-app switch
   (`IslandWindow.swift:269-274` observer) and the 5 s dodge poll. A Reduce
   Motion user sees the cluster slide repeatedly. The repo rule
   (`design/DESIGN-SYSTEM.md` §Motion): "Reduce Motion must disable each one."
2. **Snapshot determinism**: the view's gate is
   `animating = !reduceMotion && !Snapshot.isActive`
   (`IslandView.swift:15`). These two lines don't use it. In a hover-fixture
   snapshot run, `forceHoverForSnapshot()` (`IslandModel.swift:245-247`) sets
   `hovered = true`, starting the 0.3-response wing spring, and
   `Sources/NetIsland/Snapshot.swift:50-56` captures only 0.15 s later:

```swift
// Sources/NetIsland/Snapshot.swift:50-56 — current (context, do not edit)
if ProcessInfo.processInfo.environment["APP_SNAPSHOT_HOVER"] == "1" {
    let controller = IslandWindowController.shared
    controller.model.forceHoverForSnapshot()
    controller.refreshDodge()
    try? await Task.sleep(for: .seconds(0.15))
    controller.refreshDodge()
}
```

The wing in `island.png` (and its grid probes) is caught mid-spring —
capture width depends on tick timing, not a settled state.

Note: `Motion.quick`'s only call site in the entire codebase is line 193
(verified by grep). Converting the token to a gated function breaks no other
caller.

## Target

Token — replace the bare constant with a gated function, matching the shape
of `Motion.hoverGrow(reduceMotion:)` directly above it:

```swift
// Sources/NetIsland/UI/Motion.swift:47-48 — target (replaces the `quick` constant)
/// Presses and small flips. Under Reduce Motion the state flips with no
/// animation.
static func quick(reduceMotion: Bool) -> Animation? {
    reduceMotion ? nil : .snappy(duration: 0.15)
}
```

Call sites — both gated on `animating` (drops movement under Reduce Motion
AND settles snapshot captures instantly):

```swift
// Sources/NetIsland/UI/IslandView.swift:192-193 — target
.animation(animating ? Motion.hoverGrow(reduceMotion: reduceMotion) : nil,
           value: model.hovered)
.animation(animating ? Motion.quick(reduceMotion: reduceMotion) : nil,
           value: model.dodgeRight)
```

## Repo conventions to follow

- Gated-token exemplar: `Motion.hoverGrow(reduceMotion:)`
  (`Motion.swift:43-45`) — `reduceMotion ? nil : <animation>`.
- Gated call-site exemplar: `IslandView.swift:232`
  `.animation(animating ? Motion.numberRoll : nil, value: formatted.value)`.
- The AppKit window spring already snaps under Reduce Motion and snapshots
  (`IslandWindow.swift:354-356`, `springLikeOld`) — nothing to change there.

## Steps

1. `Sources/NetIsland/UI/Motion.swift` — replace lines 47-48 (the `/// Presses
   and small flips.` comment and `static let quick…`) with the Target
   function. Keep the duration exactly `0.15`.
2. `Sources/NetIsland/UI/IslandView.swift` — replace lines 192-193 with the
   Target attachments.
3. Grep `Motion.quick` across `Sources/` to confirm no remaining bare
   references (there were none besides line 193 at write time; if one
   appeared, update it to `Motion.quick(reduceMotion:)` with the view's gate).

## Boundaries

- Do NOT change the hover wing's mechanism (width-wipe), curve, or response —
  settled design (FIXLOG 2026-11-24).
- Do NOT touch `Snapshot.swift`, `IslandModel.forceHoverForSnapshot`, or the
  window spring.
- Do NOT gate `TrafficGraph` or the card bloom differently — already correct.
- If cited code doesn't match (drift since ac91e09), STOP and report.

## Verification

- **Mechanical**: `./build.sh` clean; `tools/selftest.sh` exits 0;
  `APP_SNAPSHOT_PAGES=island tools/snap.sh` then `tools/grid-lint.sh` and
  `swift tools/check-layout.swift /tmp/NetIsland-shots/*-layout.json` — both
  PASS. Run the hover fixture twice
  (`APP_SNAPSHOT_HOVER=1 APP_SNAPSHOT=/tmp/NetIsland-shots APP_SNAPSHOT_PAGES=island <app binary>`)
  and compare `island.png`: the wing must be at FULL width in both captures
  (previously it could be caught mid-spring).
- **Feel check** (live app):
  - Hover the notch zone: the wing still wipes out with the same spring —
    normal-mode feel unchanged.
  - Switch frontmost apps (⌘Tab) with icons beside the notch: the ↑ flank
    still glides 0.15 s in normal mode.
  - Reduce Motion ON: hovering flips the wing instantly (no wipe); app
    switches reposition the flank instantly. Values and material still
    appear — feedback survives, movement drops.
- **Done when**: build + self-test + grid checks pass, hover-fixture captures
  are settled and repeatable, and the Reduce Motion feel checks hold.