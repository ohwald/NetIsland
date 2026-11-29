# 003 — Wire the split-flank digit roll

- **Status**: DONE (executed 2026-11-30, isolated worktree off ac91e09)
- **Commit**: ac91e09
- **Severity**: MEDIUM
- **Category**: Cohesion & tokens (§7) — half-wired motion contract
- **Estimated scope**: 1 file, 1 added line

## Problem

The collapsed island has two flank layouts (Settings > Display > "Speeds
show"). In **total/active** mode the digits roll on every 1 Hz change; in
**split** mode the same digits teleport. The split cluster carries the
content transition but is missing the animation that drives it — a
`contentTransition` only presents inside an animation transaction, so the
modifier is currently inert.

The token's own contract (`Sources/NetIsland/UI/Motion.swift:56`) says:
"Apply as `.contentTransition(.numericText())` + `.animation(numberRoll, value:)`".

Working exemplar — total-mode flank, `Sources/NetIsland/UI/IslandView.swift:228-232`:

```swift
// Sources/NetIsland/UI/IslandView.swift:228-232 — current, CORRECT
Text(formatted.value)
    .fontWeight(hot ? .bold : .semibold)
    .foregroundStyle(ink)
    .contentTransition(animating ? .numericText() : .identity)
    .animation(animating ? Motion.numberRoll : nil, value: formatted.value)
```

Broken site — split-mode cluster inside `splitRow`, `Sources/NetIsland/UI/IslandView.swift:294-299`:

```swift
// Sources/NetIsland/UI/IslandView.swift:294-299 — current, MISSING the .animation
Text(formatted.value)
    .fontWeight(hot ? .bold : .semibold)
    .foregroundStyle(dimmed ? mutedInk(materialized: false)
                     : (hot ? direction.adaptive : Surface.islandText))
    .contentTransition(animating ? .numericText() : .identity)
Text(formatted.unit).foregroundStyle(mutedInk(materialized: false))
```

`animating` (= `!reduceMotion && !Snapshot.isActive`) is already computed at
`IslandView.swift:15` and in scope inside `splitRow`.

## Target

```swift
// Sources/NetIsland/UI/IslandView.swift — splitRow's cluster, target
Text(formatted.value)
    .fontWeight(hot ? .bold : .semibold)
    .foregroundStyle(dimmed ? mutedInk(materialized: false)
                     : (hot ? direction.adaptive : Surface.islandText))
    .contentTransition(animating ? .numericText() : .identity)
    .animation(animating ? Motion.numberRoll : nil, value: formatted.value)
Text(formatted.unit).foregroundStyle(mutedInk(materialized: false))
```

`Motion.numberRoll` is `.snappy(duration: 0.25)` (`Motion.swift:57`) — do not
retype the value; use the token.

## Repo conventions to follow

- Every animation goes through `Motion` (`Sources/NetIsland/UI/Motion.swift`);
  never hard-code a duration in a view.
- Exemplar to imitate exactly: `IslandView.swift:231-232` (shown above).
- Units never animate (design rule, `design/DESIGN-SYSTEM.md` §Motion) — the
  `.animation` goes on the VALUE `Text` only, never on the unit `Text`.

## Steps

1. In `Sources/NetIsland/UI/IslandView.swift`, inside `splitRow`'s nested
   `cluster` function, insert
   `.animation(animating ? Motion.numberRoll : nil, value: formatted.value)`
   immediately after the `.contentTransition(animating ? .numericText() : .identity)`
   line (currently line 298). Nothing else changes.

## Boundaries

- Do NOT touch the total-mode flank, the card headline, or `totalRow` — the
  card's calm no-roll treatment is deliberate.
- Do NOT add transitions to split-row membership changes (rows appearing /
  disappearing) — out of scope.
- Do NOT modify `Motion.swift`.
- If the code at the cited lines doesn't match (drift since ac91e09), STOP
  and report instead of improvising.

## Verification

- **Mechanical**: `./build.sh` completes with no errors and no new warnings;
  `tools/selftest.sh` exits 0.
- **Feel check**: run the app (`./build.sh --open`), set Settings > Display >
  "Speeds show" to **Split**, generate traffic (e.g. a large download):
  - Both rows' digits roll exactly like total mode — same 0.25 s snappy roll,
    no smear, units ("KB/s") never move.
  - Switch back to Total: behavior unchanged.
  - System Settings > Accessibility > Display > Reduce motion ON: digits flip
    instantly in both modes (no roll), values stay readable.
- **Done when**: build + self-test pass and split-mode digits visibly roll
  identically to total mode on a live run.