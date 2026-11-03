# Architecture review — 2026-11-04

Check-in at the end of M2 (S-006–S-010). Survey only; no code changed.

## Survey

- Targets: `NetIsland` (app, main-actor default isolation) → `NetIslandKit`
  (pure logic, no SwiftUI). Tests compile against Kit alone.
- File sizes: nothing over 400 lines; the largest are
  `UI/IslandView.swift` (~205: IslandView + CardView),
  `IslandWindow.swift` (~135), `NetIslandKit/Traffic.swift` (~190).
- Hot spots (git churn): the card files (newest code), no repeat-fix area.
- Pure logic (sampling deltas, formatting, selection, addresses) lives in
  Kit with plain values — the deterministic self-test drives it without
  timers or live traffic.
- No drifted `private struct` copies; no protocol with a single conformer
  that needs a test adapter (Kit functions are static and directly testable);
  no `@unchecked Sendable`, no `nonisolated(unsafe)`.

## Cards

## IslandView / CardView split  [Speculative]
Files: Sources/NetIsland/UI/IslandView.swift (~205 lines, two types).
Signal: file passing ~200 lines, two types in one file.
Problem: none today — CardView is ~95 lines and only IslandView nests it.
Proposal: move `CardView` (+ rows) to `UI/CardView.swift` when M3 region
blocks join and the file passes ~300 lines.
Benefits: pure locality.
Proof of same behavior: snapshots unchanged.
Plan: one move commit.

## Layout state on IslandModel  [Speculative]
Files: Sources/NetIsland/IslandModel.swift (`islandHeight`, `expanded`).
Signal: model mixing sampling state with window-layout state.
Problem: if M3/M4 add more per-screen layout (pill metrics), the sampler
model becomes a layout god model.
Proposal: at the first M4 story, extract an `IslandLayout` @Observable that
owns geometry; model keeps traffic only.
Benefits: layout changes stop touching the sampler's tests.
Proof: selftest geometry checks move with it.
Plan: one commit at M4 start.

## Considered, not recommended
- Wrapping `sysctl` behind a protocol for tests: Kit functions are already
  pure statics taking plain values; a protocol adds a pass-through.
- Splitting a third target for networking: one `PublicIP` function; a
  target would fail the deletion test.

## Top recommendation
None — no `Strong` cards. The codebase is small, layered correctly, and
its logic is testable without the app. Re-check at the end of M3 or when
any file passes 400 lines.

## M3 re-check (2026-11-04)
Region feature added GeoIP.swift (Kit, 45 lines) and ~80 lines across
IslandModel/IslandView. Largest files: IslandView ~260, IslandModel ~250 —
both under the 400-line signal. No new Strong cards. Watch IslandModel:
M4/M5 layout state should move to an IslandLayout type per the M2
Speculative card before it passes 300 lines.

## M4/M5 re-check (2026-11-05)
Fullscreen, pill, hotkey, and idle-dim landed. IslandModel is now ~330
lines (sampler + region + fullscreen + pill + copy state) — over the
watch line, still under the 400 signal. The M2 Speculative card
(IslandLayout extraction) graduates to **Worth exploring** when M6-class
features begin: move `expanded/hovered/pill/islandHeight/fullscreen` into
an IslandLayout @Observable and keep the sampler pure. IslandView ~290
lines (IslandView + CardView) — split CardView to its own file at the next
touch. Otherwise no Strong cards; Kit remains pure and fully unit-tested.
