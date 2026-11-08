# Design system

NetIsland tokens. The app keeps Apple's look; only the accent is the
person's choice (system accent by default). One rule above all: views use
tokens, never raw colors, radii, or durations.

## Theme.swift — accent and speed themes
- `ThemeStore.defaultID` stays `"system"`: curves and highlights follow the
  Mac's accent color. People change it in Settings > Appearance.
- Read the accent through `Palette.accent` / `.tint`; accent text through
  `Palette.accentText`; text on accent fills through `Palette.onAccent`.
- Never hard-code an accent hex. The brand shades exist only if a brand
  accent is ever added (v1: none).
- **Speed themes** (`SpeedTheme`, `SpeedThemeStore.defaultSpeedID` = `"ink"`):
  download/upload direction pairs — Ink (monochrome, the shipped look),
  Pulse (blue/orange), Neon (cyan/magenta), Aurora (green/purple). Read
  them through `Palette.down` / `.up` (adaptive, native menu-bar ink) and
  `Palette.downOnIsland` / `.upOnIsland` (dark variants on the fixed black
  surfaces). Hue pairs sit ≥ 150° apart; each direction carries a light and
  a dark value. `APP_SPEEDTHEME=pulse NetIsland` compares themes.
- **Speed tiers** (`SpeedTier`): idle (< 1 KB/s) dims, active keeps native
  ink, hot (≥ 1 MB/s) runs bold in the direction hue. Per direction; weight
  and hue only — never animation.

## Grid.swift — spacing
- Everything sits on the 4 pt grid: `Space.xs 4, sm 8, md 12, lg 16, xl 20,
  xxl 24, section 32, margin 20`.
- Mark pages and cards with `.gridArea` / `.gridProbe`; run
  `tools/grid-lint.sh` after layout changes.

## Surfaces.swift — surfaces and inks
- **The island exception**: the hover material and the expanded card are
  fixed black in both appearances (`Surface.island`) with fixed white ink
  (`Surface.islandText`, `islandSecondary`, `islandHairline`, and the card's
  top-edge light `islandTopGlow`) — the
  material must read as one surface with the hardware notch. The expanded
  card carries the system window shadow; the collapsed island keeps none.
  The **collapsed
  flanks are native**: adaptive `.primary`/`.secondary` ink directly on the
  menu bar, never black-on-black. Nothing outside the island uses the
  island tokens; system surfaces use `.primary/.secondary` and system fills.
- `Surface.hover` for hover fills on system surfaces; `Surface.warning`
  (orange) is the one status color, and it always ships with an icon or word.
- Never redefine a semantic system color.

## Radius.swift — corners
- `islandEar 10` (concave, meets the menu bar), `islandBottom 16` (convex
  bottom of island and card). Chips `xs 6`, controls `sm 8`, row hover
  `row 10`, cards `md 12`, widgets `lg 18`, floating glass `xl 26`.
- Inner corners are concentric: inner radius = outer radius − inset.
- The pill fallback is a capsule: radius = height / 2 (`Island.pillHeight`).

## Motion.swift — motion
- Every animation goes through `Motion`; Reduce Motion must disable each
  one (`Motion.expand(reduceMotion:)`, `appear(reduceMotion:)` return nil).
- Island/card shape changes animate **width, never opacity**; expand is
  critically damped (a click carries no momentum — damping 1.0, response
  0.35); collapse is staged: content fade → `dismissShrink` 0.25 s → order
  out at 0.65 s.
- Hover materializes the island: a 0.12 s opacity cross-fade (`Motion.hover`)
  — materialize, don't slide.
- Speed digits roll via `.contentTransition(.numericText())` with
  `Motion.numberRoll`; units ("KB/s") never animate. Digits settle instantly
  in snapshot mode so captures are deterministic.
- No loops or pulses anywhere: the collapsed state is silent (battery rule,
  docs/research/reviews.md pattern 1). Search-like updates (a new poll
  value) never use a completion animation beyond the numeric roll.

## Layout.swift — fixed dimensions
- Notch size is runtime data (`safeAreaInsets` + auxiliary areas), never a
  constant. The collapsed window spans notch + two flanks
  (`Island.flankWidth 84` each side); the notch itself stays clear.
- Card: `cardWidth 340`, `cardHeight 596`, `cardMaxHeight 600`,
  `cardPadding 20` (= `Space.xl`). Section rhythm: 20 between sections,
  8 between rows.
- Pill fallback: `pillHeight 28`, `pillTopMargin 8`.
- Every value on the 4 pt grid; change tokens here, not in views.

## Overlay.swift — entrances
- Overlays wait one frame, then animate opacity + scale + a few points of
  travel with `Motion.appear(reduceMotion:)`. Never animate a view's first
  layout.
