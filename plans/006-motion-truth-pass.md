# 006 — Motion truth pass: docs match code, dead tokens retired

- **Status**: DONE (executed 2026-11-30, isolated worktree off ac91e09)
- **Commit**: ac91e09
- **Severity**: MEDIUM
- **Category**: Cohesion & tokens (§7)
- **Estimated scope**: 4 files (design/DESIGN-SYSTEM.md, docs/DESIGN.md, Sources/NetIsland/UI/Motion.swift, Sources/NetIsland/IslandModel.swift), ~40 changed lines

## Problem

The motion documentation describes an app that shipped two plan-generations
ago; anyone tuning feel from the doc fights the code. Two tokens exist with
zero callers, kept alive only by doc claims. One near-duplicate spring pair
and one raw UI duration round out the drift.

1. `design/DESIGN-SYSTEM.md:56-61` — current, STALE:

```markdown
- Island/card shape changes animate **width, never opacity**; expand is
  critically damped (a click carries no momentum — damping 1.0, response
  0.35); collapse is staged: content fade → `dismissShrink` 0.25 s → order
  out at 0.65 s.
- Hover materializes the island: a 0.12 s opacity cross-fade (`Motion.hover`)
  — materialize, don't slide.
```

   Code reality (`Sources/NetIsland/UI/Motion.swift`): expand is
   `.spring(response: 0.4, dampingFraction: 0.82)` (lines 13-18, user
   requested springy — settled); collapse is ONE PIECE: `dismissFade`
   easeOut 0.15 in parallel with a `retractResponse 0.3` window spring, all
   landed by `collapseDuration 0.35` (lines 26-38, 65-68; plan 002).
   `dismissShrink` and `Motion.hover` do not exist. Hover is a width-WIPE
   spring `hoverGrow` = `.spring(response: 0.3, dampingFraction: 0.8)`
   (lines 40-45) — FIXLOG 2026-11-24 documents the fade→wipe change.

2. `design/DESIGN-SYSTEM.md:79-82` — current, PHANTOM:

```markdown
## Overlay.swift — entrances
- Overlays wait one frame, then animate opacity + scale + a few points of
  travel with `Motion.appear(reduceMotion:)`. Never animate a view's first
  layout.
```

   There is no `Overlay.swift` anywhere in `Sources/`. `Motion.appear`
   (`Motion.swift:59-63`) has zero call sites. NOTE: plan 007 (card-row
   entrances) will USE `Motion.appear` — see Steps for the conditional.

3. `docs/DESIGN.md:34-39` — current, STALE:

```markdown
## Feeling
**Calm glance.** The flanks are silent native text: no animation, one 1 Hz
value change with a numeric roll only. Hover materializes the island
(a 0.12 s cross-fade — materialize, don't slide). The card is the only
animated moment (critically damped spring expand, staged quiet collapse).
No loops, no pulses, nothing that costs battery.
```

4. `Sources/NetIsland/UI/Motion.swift:50-51` — DEAD token:

```swift
/// Selection moving through a live list.
static let select: Animation? = .snappy(duration: 0.2)
```

   Zero callers (grep `Motion.select` across `Sources/`, `Tests/`, `tools/`
   matches only this definition; the app has no live-list selection).

5. Near-duplicate springs: `hoverGrow` damping 0.8 (`Motion.swift:44`) vs
   the shared island damping 0.82 (`Motion.swift:14`, used by the window
   spring for BOTH expand and retract). Same black surface, same response
   0.3 as `retractResponse`, damping hand-typed 0.02 apart — imperceptible
   and unintended.

6. `Sources/NetIsland/IslandModel.swift:269-272` — the one raw UI duration
   outside Motion (the "Copied" flash hold):

```swift
copied = value
Task { [weak self] in
    try? await Task.sleep(for: .seconds(1.5))
    if self?.copied == value { self?.copied = nil }
}
```

## Target

Docs state what the code does; every living token has a caller or a stated
future owner; one damping constant for the island surface.

- DESIGN-SYSTEM.md §Motion bullet 2-3 replacement (exact text):

```markdown
- Island/card shape changes animate **width, never opacity**. Expand is the
  signature pull-out spring (`Motion.springResponse` 0.4,
  `Motion.springDamping` 0.82 — soft bounce, user-requested), shared by the
  AppKit window spring and the SwiftUI content bloom so both read as one
  motion. Collapse is one piece: the content fades ON the shrinking shape
  (`Motion.dismissFade`, ease-out 0.15 s) while the window retracts into the
  notch (`Motion.retractResponse` 0.3), all landed by
  `Motion.collapseDuration` 0.35 s; the flanks swap in exactly then. A
  re-open during the collapse reverses it from the current frame.
- Hover materializes the island as a width WIPE, not a fade: the wing's
  square edge stays glued to the notch housing while its width springs
  0 → full (`Motion.hoverGrow`, response 0.3, shared island damping).
```

  (The reversal sentence assumes plan 005 executed first — see README
  order. If 006 runs before 005, drop that sentence.)

- DESIGN-SYSTEM.md §Overlay: if plan 007 has NOT executed, replace the
  section with:

```markdown
## Entrances
- Views never animate their first layout. Inserted content (card rows,
  feedback swaps) transitions with `Motion.appear(reduceMotion:)` —
  ease-out 0.2 s — gated by the view's `animating` flag.
```

  If plan 007 HAS executed, keep the section but retitle it `## Entrances`
  (drop the phantom filename) and verify the sentence matches 007's actual
  usage.

- docs/DESIGN.md §Feeling replacement (exact text):

```markdown
## Feeling
**Calm glance.** The flanks are silent native text: no animation, one 1 Hz
value change with a numeric roll only. Hover materializes the island as a
width wipe out of the notch (spring, response 0.3). The card pull-out is
the signature animated moment (spring response 0.4, damping 0.82, staged
content bloom); collapse retracts as one piece in 0.35 s. The graph flows
continuously while the card is open. No loops or pulses in the collapsed
state, nothing that costs battery.
```

- `Motion.swift`: DELETE `select` (lines 50-51) entirely. KEEP `appear`
  (plan 007 wires it; if 007 is abandoned, delete `appear` and the
  §Entrances section together). Unify hover damping:

```swift
// Sources/NetIsland/UI/Motion.swift:43-45 — target
static func hoverGrow(reduceMotion: Bool) -> Animation? {
    reduceMotion ? nil : .spring(response: 0.3, dampingFraction: springDamping)
}
```

- `Motion.swift` — new token beside `collapseDuration` (exact value, no
  behavior change):

```swift
/// How long the "Copied" flash holds before the value returns.
static let copiedHold: TimeInterval = 1.5
```

- `IslandModel.swift:270` — target:

```swift
try? await Task.sleep(for: .seconds(Motion.copiedHold))
```

## Repo conventions to follow

- `design/DESIGN-SYSTEM.md` is the living token spec; `docs/DESIGN.md` is
  the feeling prose. Historical records (`docs/STORIES.md`, `docs/FIXLOG.md`,
  `plans/001`, `plans/002`) are evidence, NOT living specs — never edit them.
- Token doc-comment style exemplar: `Motion.swift:26-29` (retractResponse —
  says what it is and what must hold).

## Steps

1. `design/DESIGN-SYSTEM.md` — replace the two stale §Motion bullets and the
   §Overlay section with the Target text (mind the 005/007 conditionals).
2. `docs/DESIGN.md` — replace §Feeling with the Target text.
3. `Sources/NetIsland/UI/Motion.swift` — delete `select` + its comment;
   change `hoverGrow` damping to `springDamping`; add `copiedHold`.
4. `Sources/NetIsland/IslandModel.swift` — swap the raw `1.5` for
   `Motion.copiedHold`.
5. Grep `Motion.select` across the repo: zero hits outside historical
   plans/docs (which stay untouched).

## Boundaries

- Do NOT change any animation VALUE except the 0.8 → 0.82 hover damping
  unification (imperceptible; feel-check below).
- Do NOT delete `Motion.appear` while plan 007 is TODO.
- Do NOT touch `docs/STORIES.md`, `docs/FIXLOG.md`, `plans/001*`,
  `plans/002*`, or anything under `.agents/`.
- Do NOT touch views or the window controller.
- If cited code doesn't match (drift since ac91e09), STOP and report.

## Verification

- **Mechanical**: `./build.sh` clean (no new warnings — an unused-token
  deletion must not leave dangling references); `tools/selftest.sh` exits 0.
- **Feel check**: hover the notch zone repeatedly — the wing wipe must feel
  IDENTICAL to before (0.02 damping delta is below perception; if it reads
  bouncier, STOP and report). Copy an IP in the card: "Copied" still holds
  ~1.5 s and returns.
- **Doc check**: read the rewritten §Motion top to bottom against
  `Motion.swift` — every named token resolves, every number matches.
- **Done when**: build + self-test pass, no token named in the living docs
  is missing from code, and no living code token is undocumented.