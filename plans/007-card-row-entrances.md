# 007 — Card rows stop teleporting: entrances and the "Copied" swap animate

- **Status**: DONE (executed 2026-11-30, isolated worktree off ac91e09)
- **Commit**: ac91e09
- **Severity**: MEDIUM (missed opportunity, additive)
- **Category**: Missed opportunities (§8)
- **Estimated scope**: 2 files (Sources/NetIsland/UI/CardView.swift, Sources/NetIsland/UI/Motion.swift if 006 not yet run), ~30 changed lines

## Problem

The expanded card (`Sources/NetIsland/UI/CardView.swift`) has NO animation
anywhere. Real UX seams teleport:

1. **Address rows pop in a beat after open.** The geo fetch lands after the
   card is already visible; MAC/IPv6 rows are conditionally inserted.
   `CardView.swift:155-166` — current:

```swift
private var addressesSection: some View {
    VStack(alignment: .leading, spacing: Space.sm) {
        sectionHeader("Addresses")
        publicRow
        regionRow
        // S-022: both rows are omitted when there is no value — never a
        // dash. The copy button truncates a long IPv6 in the middle but
        // still copies the full literal.
        if let mac = model.macAddress { addressRow("MAC Address", mac) }
        if let ipv6 = model.publicIPv6 { addressRow("IPv6", ipv6) }
    }
}
```

   `regionRow` (`CardView.swift:260-276`) is `@ViewBuilder if let region` —
   same teleport. Every insertion shoves the divider/footer down in one
   frame.

2. **Interface rows pop in.** `CardView.swift:202-208` — current:

```swift
private var interfaceRows: some View {
    VStack(alignment: .leading, spacing: Space.sm) {
        ForEach(model.interfaces, id: \.name) { speed in
            row(speed)
        }
    }
}
```

   Rows join when an interface first carries traffic (VPN connects); the
   set is otherwise stable and name-ordered (`IslandModel.apply`, user
   requirement 按网口固定，不跳动) — insertions are rare, removals
   effectively never.

3. **The "Copied" flash swaps instantly.** `CardView.swift:296-312` —
   current:

```swift
} label: {
    HStack(spacing: Space.xs) {
        if copied {
            Text("Copied")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Palette.accentText)
        } else {
            Text(loading ? "…" : value)
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(Surface.islandSecondary)
            if !loading, value != "—" {
                Image(systemName: "doc.on.doc")
                    .font(.system(size: 9))
                    .foregroundStyle(Surface.islandSecondary)
            }
        }
    }
```

   This is deliberate, occasional feedback — exactly where a small
   transition belongs (AUDIT §1: occasional surfaces get standard
   animation; §8: state changes that teleport).

The app already owns the entrance vocabulary but never wired it:
`Motion.appear(reduceMotion:)` = `.easeOut(duration: 0.2)`
(`Sources/NetIsland/UI/Motion.swift:59-63`, zero callers today; plan 006
keeps it alive for THIS plan). The collapsed island's region text already
uses `.transition(.opacity)` (`IslandView.swift:111`) — the card should
speak the same language.

## Target

Values (all from existing tokens — no new curves):

- Row insert/remove: `.transition(.opacity)` driven by
  `Motion.appear(reduceMotion:)` — **ease-out 0.2 s**, opacity only (no
  scale/offset on rows: the card is a crisp information surface, and the
  bloom already owns the scale language). Removal rides the same 0.2 s.
- "Copied" swap: `.transition(.opacity)` on both branches driven by
  `Motion.quick(reduceMotion:)` — **snappy 0.15 s** (AUDIT §2 button-feedback
  budget 100–160 ms). NOTE: plan 004 converts `Motion.quick` from a constant
  to `quick(reduceMotion:)`. This plan assumes 004 ran (see README order);
  if not, use the constant `Motion.quick` and add the reduceMotion gate
  when 004 lands.
- Everything gated by an `animating` flag identical to IslandView's:
  `!reduceMotion && !Snapshot.isActive` — snapshot captures stay
  deterministic (rows simply present, flash simply swapped).

CardView needs the environment read and gate (it has neither today):

```swift
// Sources/NetIsland/UI/CardView.swift — target additions to the struct
struct CardView: View {
    let model: IslandModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Live-animation gate, same contract as IslandView: Reduce Motion
    /// turns motion off; snapshots settle instantly.
    private var animating: Bool { !reduceMotion && !Snapshot.isActive }
```

## Repo conventions to follow

- Exemplar for the gate: `IslandView.swift:11-15`.
- Exemplar for a gated transition: `IslandView.swift:104-111` (region text
  `.transition(.opacity)` under a value-keyed `.animation`).
- All timing through `Motion`; never a raw duration in a view.
- Value-keyed `.animation(_:value:)`, never `withAnimation` around model
  mutations (the model is shared with AppKit; keep transactions in views).

## Steps

1. `Sources/NetIsland/UI/CardView.swift` — add the `reduceMotion`
   environment property and `animating` computed property (Target above).
2. `addressesSection` — attach the transition to each conditional row and
   animate the section on the values that change membership:

```swift
// CardView.swift addressesSection — target
private var addressesSection: some View {
    VStack(alignment: .leading, spacing: Space.sm) {
        sectionHeader("Addresses")
        publicRow
        regionRow
        // S-022: both rows are omitted when there is no value — never a
        // dash. The copy button truncates a long IPv6 in the middle but
        // still copies the full literal.
        if let mac = model.macAddress {
            addressRow("MAC Address", mac).transition(.opacity)
        }
        if let ipv6 = model.publicIPv6 {
            addressRow("IPv6", ipv6).transition(.opacity)
        }
    }
    .animation(animating ? Motion.appear(reduceMotion: reduceMotion) : nil,
               value: model.macAddress)
    .animation(animating ? Motion.appear(reduceMotion: reduceMotion) : nil,
               value: model.publicIPv6)
    .animation(animating ? Motion.appear(reduceMotion: reduceMotion) : nil,
               value: model.region)
}
```

   (`GeoLocation` is `Equatable` — `Sources/NetIslandKit/GeoIP.swift:5` —
   so keying on `model.region` directly is exact and fires only when the
   region actually changes.)

3. `regionRow` — add `.transition(.opacity)` to the HStack inside the
   `if let region` branch (the section-level animation from step 2 drives
   it).
4. `interfaceRows` — transition + animation keyed to membership only (NOT
   to speeds, which change every second — keying on the full array would
   fire the transaction on every 1 Hz tick):

```swift
// CardView.swift interfaceRows — target
private var interfaceRows: some View {
    VStack(alignment: .leading, spacing: Space.sm) {
        ForEach(model.interfaces, id: \.name) { speed in
            row(speed).transition(.opacity)
        }
    }
    .animation(animating ? Motion.appear(reduceMotion: reduceMotion) : nil,
               value: model.interfaces.map(\.name))
}
```

5. `copyButton` — animate the label swap. Add `.transition(.opacity)` to
   the `Text("Copied")` branch AND to the else-branch content wrapped in a
   `Group`, then key the animation on `copied`:

```swift
// CardView.swift copyButton label — target
} label: {
    HStack(spacing: Space.xs) {
        if copied {
            Text("Copied")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Palette.accentText)
                .transition(.opacity)
        } else {
            Group {
                Text(loading ? "…" : value)
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Surface.islandSecondary)
                if !loading, value != "—" {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 9))
                        .foregroundStyle(Surface.islandSecondary)
                }
            }
            .transition(.opacity)
        }
    }
    .animation(animating ? Motion.quick(reduceMotion: reduceMotion) : nil,
               value: copied)
```

   The existing `.lineLimit(1)`, `.truncationMode(.middle)`,
   `.frame(maxWidth: 128, alignment: .trailing)`, `.contentShape(.rect)`
   modifiers stay exactly where they are, after this HStack.
6. Do NOT animate `totalRow`, `headlineValue`, `connectionRow`, or the
   graph — the card's per-second numbers stay calm (settled §1 treatment).

## Boundaries

- Opacity transitions ONLY — no scale, offset, or slide on card rows (the
  bloom owns the transform language; rows are information, not objects).
- Do NOT touch `IslandView.swift`, `IslandModel.swift`, `IslandWindow.swift`.
- Do NOT add stagger — rows land together; stagger is decorative and this
  is a utility surface.
- Do NOT change the copy hold duration (that is `Motion.copiedHold`, plan
  006's token).
- Do NOT add dependencies.
- If cited code doesn't match (drift since ac91e09), STOP and report.

## Verification

- **Mechanical**: `./build.sh` clean; `tools/selftest.sh` exits 0;
  `tools/snap.sh` then `tools/grid-lint.sh` and
  `swift tools/check-layout.swift /tmp/NetIsland-shots/*-layout.json` — both
  PASS (snapshot mode settles everything, so captures are unchanged).
  Look at `card-light.png` and `card-dark.png`: identical layout to before.
- **Feel check** (live app, open the card on a fresh network):
  - Open the card: the region/MAC/IPv6 rows fade in over ~0.2 s as the geo
    fetch lands — the footer glides down instead of jumping. The fade must
    NOT double-expose two states or read as 渐隐渐出 on the whole card —
    only the arriving rows move.
  - Connect a VPN while the card is open: the new interface row fades in;
    existing rows never re-sort or jiggle.
  - Click an IP: "Copied" crossfades in (~0.15 s), holds, crossfades back.
    Rapid double-click on two different IPs: each flash retargets cleanly,
    no stuck "Copied".
  - The 1 Hz speed numbers in the card do NOT fade or roll — they stay
    instant (only the collapsed flanks roll).
  - Reduce Motion ON: rows and flash appear instantly; all feedback
    survives.
  - Frame-by-frame: ⌘⇧5 record a row arrival at 60 fps — opacity ramps
    0→1 across ~12 frames while position is already final (no slide).
- **Done when**: build + self-test + grid checks pass, snapshots unchanged,
  and every feel-check bullet holds on a live run.