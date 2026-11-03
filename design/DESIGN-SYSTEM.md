# Design system

NetIsland tokens. The app keeps Apple's look; only the accent is the
person's choice (system accent by default). One rule above all: views use
tokens, never raw colors, radii, or durations.

## Theme.swift — accent
- `ThemeStore.defaultID` stays `"system"`: curves and highlights follow the
  Mac's accent color. People change it in Settings > Appearance.
- Read the accent through `Palette.accent` / `.tint`; accent text through
  `Palette.accentText`; text on accent fills through `Palette.onAccent`.
- Never hard-code an accent hex. The brand shades exist only if a brand
  accent is ever added (v1: none).

## Grid.swift — spacing
- Everything sits on the 4 pt grid: `Space.xs 4, sm 8, md 12, lg 16, xl 20,
  xxl 24, section 32, margin 20`.
- Mark pages and cards with `.gridArea` / `.gridProbe`; run
  `tools/grid-lint.sh` after layout changes.

## Surfaces.swift — surfaces and inks
- **The island exception**: island and card are fixed black in both
  appearances (`Surface.island`), and their text is fixed white
  (`Surface.islandText`, `islandSecondary`, `islandHairline`), because the
  shape must blend with the hardware notch. Nothing outside the island uses
  these tokens; system surfaces use `.primary/.secondary` and system fills.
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
- Island/card shape changes animate **width, never opacity**; collapse is
  staged: content fade → `dismissShrink` 0.25 s → order out at 0.65 s.
- Speed digits roll via `.contentTransition(.numericText())` with
  `Motion.numberRoll`; units ("KB/s") never animate.
- No loops or pulses anywhere: the collapsed island is silent (battery rule,
  docs/research/reviews.md pattern 1). Search-like updates (a new poll
  value) never use a completion animation beyond the numeric roll.

## Layout.swift — fixed dimensions
- Notch size is runtime data (`safeAreaInsets`), never a constant.
- Card: `cardWidth 340`, `cardMaxHeight 480`, `cardPadding 20` (= `Space.xl`).
- Pill fallback: `pillHeight 28`, `pillTopMargin 8`.
- Island overhang: `earOverhang 12` each side of the notch silhouette.
- Every value on the 4 pt grid; change tokens here, not in views.

## Overlay.swift — entrances
- Overlays wait one frame, then animate opacity + scale + a few points of
  travel with `Motion.appear(reduceMotion:)`. Never animate a view's first
  layout.
