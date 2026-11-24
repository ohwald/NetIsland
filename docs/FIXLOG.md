# Fixlog

## A black rectangle slid across the bar mid-animation
- Symptom: during expand or collapse, an intermediate state showed a black
  strip parked beside the notch (user report 2026-11-24, second
  screenshot: a square-cornered 285 pt strip exactly at the left-only
  frame). Reads as the island sliding across the menu bar instead of
  pulling out of the notch — 不丝滑.
- Cause: the expand/collapse spring interpolated between the COLLAPSED
  frame and the expanded frame. With the two-sided layout the collapsed
  strip contains the notch, so the morph reads as a squeeze; with the
  left-only layout (engaged whenever Live Activity pills are present) the
  strip sits ~200 pt LEFT of the notch, and the expanded card opens
  screen-centred — the black shape visibly travelled. Worse, frame 0 of
  an expand filled the strip-shaped window black before the spring moved.
- Fix: anchor every notch-screen transition at `NotchGeometry.notchFrame()`
  (the cutout band). Expand: snap the panel to the notch band — black on
  the black housing, nothing visible — then spring outward. Collapse:
  spring into the notch band with a snappier response
  (`Motion.retractResponse`, settled inside `collapseDuration`); when the
  model's collapse clock fires the flanks swap, and `onCollapseLanded`
  snaps the panel to the strip in the same run-loop turn — no frame ever
  shows the shape at the strip. Pill screens (no notch) keep the plain
  frame-to-frame spring; Reduce Motion and snapshots snap throughout.
- Rule: a morph between two anchored layouts interpolates everything,
  including position — anchor a pull-out at the surface it pulls out of,
  and hand the panel between anchors only while the shape is invisible.

## The ↑ flank painted under the system's Live Activity pill
- Symptom: with a Live Activity pill in the menu bar (macOS 27.3), the
  collapsed island hugged the notch and its ↑ cluster's unit rendered
  under the pill — "↑ 37.8" then a black pill swallowing "KB/s" (user
  report 2026-11-24, screenshot).
- Cause: the hug branch trusts the leading gap right of the cutout is
  empty. The pill is composited into the menu bar (no own window, so the
  layer-25 scan is blind), and the chain's overlap rule drops its AX frame
  — its trailing edge grazes the parked-hidden pile, same as the overflow
  toggle. Two probe findings made it worse: macOS can render pill sibling
  containers as plain AXGroups with no `live-activity-pill-` identifier
  (a game-score pill showed as a 130 pt group at notchRight+13), and pill
  positions reflow as activities appear, end, and change width.
- Fix: `AXExtras.liveActivityPillFrames()` (identifier prefix
  `live-activity-pill-`) plus a wide-frame rescue — any MenuBarAgent child
  ≥ 90 pt wide starting inside the hug zone
  [cutout.maxX, cutout.maxX + flank) goes through the chain's `keep`, so
  the hug never fires over it. With a pill present the run either dodges
  past it (quiet bar, ≤ two-flank cap) or the island goes left-only
  (immediate, safe); without one, the old layouts return through the
  debounce. Detection rides the existing 5 s dodge poll — a pill popping
  in is fixed within one poll, not instantly.
- Rule: the composite's AX tree hides real UI in dropped populations
  (parked piles, containers, composites). A gap is only provably empty
  for frames you can enumerate — treat anything wide near the cutout as
  an obstacle regardless of identifier.

## The expand was a fade where a pull-out belonged
- Symptom: opening the card crossfaded flanks into card content while the
  window resized, and the hover wing faded in — both read as 渐隐渐出;
  nothing looked like it came out of the notch (user feedback 2026-11-24).
- Cause: the body swapped branches under `.animation(expand,
  value: expanded)` (SwiftUI's default opacity transition), the card
  content rode the window resize (full content re-laid out at every
  intermediate width), the wing materialized via `.opacity`, and the
  window itself moved on an NSAnimationContext ease — no overshoot, so no
  sense of pull.
- Fix: the window frame is display-link spring integrated
  (SpringFrameAnimator, Motion.springResponse/springDamping shared with
  the SwiftUI token — the island grows out of the notch band and retracts
  into it); the card content blooms separately
  (Motion.revealDelay after expand: tucked against the notch, scaled 0.94,
  then springs out — it never rides the resize); the wing wipes instead of
  fading (square right edge glued to the notch housing, width springs
  0 → full, the ear bite travels with the growing edge); the branch
  crossfade is gone. Reduce Motion and snapshot runs snap instead of
  animating.
- Rule: on a shape that grows, animate the shape (width/frame) and stage
  the content behind it — opacity on either side reads as a fade, and an
  ease curve never reads as a pull.

## Route-table parser read the wrong ABI offsets
- Symptom: `Traffic.counters()` returned no interfaces, then wrong speeds.
- Cause: FreeBSD's `KERN_ROUTE` MIB and remembered offsets (`index @10`,
  `if_data64 @24`, `ibytes @+48`) don't match Darwin; macOS uses
  `{CTL_NET, PF_ROUTE, 0, AF_UNSPEC, NET_RT_IFLIST2, 0}` with `RTM_IFINFO2`
  = 0x12, `ifm_index` @12, `if_data64` @32 (`ifi_ibytes` +64, `ifi_obytes`
  +72), and the stream legally contains short messages that must be
  skipped, not aborted on.
- Fix: constants from the macOS SDK headers, verified byte-for-byte against
  `netstat -I en0 -b`; parse guard `msglen >= outOffset + 8`.
- Rule: never reconstruct a C struct ABI from memory — read the SDK header,
  then cross-check the parsed values against a system tool before use.

## Sub-kilobyte speeds were labelled 1000× too large
- Symptom: 500 B/s rendered as "500.0 KB/s".
- Cause: the unit loop only divided at ≥1000, so values under 1000 B/s
  never landed in KB.
- Fix: after the rounding-aware loop, values that never divided get one
  division into KB/s; regression cases at 1/500/999 B/s.
- Rule: every formatting boundary needs a test exactly at and just under
  the transition, including the "loop never ran" case.

## Island silhouette arcs bulged instead of biting
- Symptom: concave ears rendered as black circles above the island; bottom
  corners were bitten in instead of rounded.
- Cause: all four `Path.addArc(clockwise:)` flags inverted for SwiftUI's
  flipped coordinate space.
- Fix: verified against the settings preview snapshot, then the same shape
  checked in the menu-bar strip.
- Rule: for custom paths, review the rendered shape in a snapshot before
  building features on it; arc sweep direction is not derivable by
  reasoning alone in flipped spaces.

## Interface rows showed every idle tunnel
- Symptom: the card grew to 626 pt and listed a dozen idle `utun` rows.
- Cause: a TUN setup (Clash Verge) keeps many utun interfaces alive; the
  row filter only excluded lo/awdl/llw.
- Fix: rows show moving interfaces (>0 B/s), capped at 4, with a single
  fallback row when idle.
- Rule: on a developer Mac with a VPN, "all interfaces" is a trap — filter
  by activity, then cap.

## The dodge collapsed to zero on a secondary-display notch
- Symptom: with the notched MacBook as a secondary display (external
  monitor primary), the ↑ flank hugged the cutout and sat on top of the
  status icons — clicks opened the card instead of the icons.
- Cause: the dodge filters AX/CGWindowList icon frames against
  `screen.frame`. AX and CGWindowList frames are TOP-left-origin global
  coordinates; NSScreen frames are BOTTOM-left-origin. The naive numeric
  intersect only works while the notch screen is the topmost display; any
  other arrangement filters every icon out and the dodge collapses to 0.
- Fix: convert icon frames once (`y = primaryHeight - maxY`) before the
  filter, for both the AX path and the legacy CGWindowList path.
- Rule: two coordinate systems meet wherever window-server/AX frames meet
  NSScreen frames — convert at the boundary and probe on a multi-display
  arrangement, not just the single-screen default.

## Hover went dead when the view mounted under a stationary pointer
- Symptom: the hover material sometimes never appeared right after launch
  or after collapsing the card, until the pointer left the island and came
  back.
- Cause: `mouseEntered` is a boundary-crossing event. A view that mounts
  while the pointer is already inside it (app launch, expand/collapse
  remount) is never sent one, so SwiftUI `.onHover` stays at its initial
  state even though the cursor is over the view.
- Fix: on appear, sync the hover state once from `NSEvent.mouseLocation`
  against the trigger zone (IslandView's flanks).
- Rule: enter/exit events describe crossings, not states — after any
  mount or remount under the cursor, read the cursor once.

## Content painted over the hardware notch never displays
- Symptom: the region text sat centered on the island segment and never
  appeared; the always-on black segment read as a contentless slab, and a
  detached speed chip floated far right — the collapsed island looked
  nothing like the plan.
- Cause: pixels drawn over the notch housing are physically never scanned
  out. `screencapture` composites the panel's hidden pixels into captures,
  so island.png showed the text while the real screen could not — the
  snapshot lied about the one area we painted.
- Fix: the notch area is never painted and never carries content (the
  housing already reads as black); the region rides the visible left flank
  on hover. Verified against a plain `screencapture -R` of the real screen,
  not the panel capture.
- Rule: a capture that includes the notch rectangle proves nothing about
  what is on screen there — judge notch-area content only from the real
  screen, and never place content the housing can swallow.

## The geo payload's country code silently decoded empty
- Symptom: the card's Region row showed only the city; the flag and the
  hover notch text never rendered.
- Cause: ipwho.is returns snake_case keys (`country_code`); the decoder
  declared `countryCode`, so JSONDecoder mapped it to nil without error.
- Fix: explicit `CodingKeys` mapping `country_code`; regression tests
  decode a canned payload and assert country code, short text, and notch
  text (GeoIPTests).
- Rule: for a third-party JSON API, decode against a captured response
  once — a key-name mismatch fails silently through optionals, never as an
  error.

## Left-only island parked the up-cluster inside the notch
- Symptom: on macOS 27.2 only the ↓ cluster was visible; the readout looked
  skewed and the right half had no data. A framebuffer screenshot still
  showed both clusters, so the bug survived a "verified live" commit.
- Cause: `islandFrame` computed `width` per layout mode but reused the
  two-sided `x = left.maxX - flankWidth - slot` for both. In left-only that
  pushed the panel's right edge 144 pt past the cutout's left edge, so the
  ↑ cluster and the clone clearance landed inside the physical notch where
  the housing swallows them. `screencapture` composites those hidden pixels,
  which is why the snapshot lied.
- Fix: left-only anchors the panel's right edge at the cutout's left edge
  (`x = left.maxX - width`), computed inside the same branch as the width;
  added a self-test guard asserting the real `panel.frame.maxX <= cutoutLeft`.
  Verified with CGWindowList: 487..771 vs cutout 771.5..956.5.
- Rule: compute a frame's origin and size in the same layout branch — never
  reuse an anchor across two modes. And never treat a framebuffer capture as
  proof of what the physical notch hides; measure the real window bounds.

## A background utun heartbeat hijacked the speed readout
- Symptom: the island showed `↓1.0 KB/s ↑0.0 KB/s` while two other menu-bar
  widgets on the same Mac showed `79.5K/s` / `132 KB/s` — a ~100x gap.
- Cause: `Traffic.active(in:)` returned the busiest moving tunnel
  unconditionally as soon as any utun exceeded the 1024 B/s floor, without
  comparing magnitudes. macOS keeps system utuns alive, and `NET_RT_IFLIST2`
  byte counters update in 1 KiB batches, so heartbeats of 1024–8192 B/s
  repeatedly crossed the floor while en0 carried 7–40x more real traffic. An
  8-sample live probe showed 5 of 8 samples selecting utun6; three of those
  had en0 far busier (292 KB/s vs 7 KB/s, 73 KB/s vs 7 KB/s, 58 KB/s vs 8 KB/s).
- Fix: a moving tunnel wins only when it reaches 50% of the busiest interface's
  rate (`tunnelDominance`); otherwise the busiest interface wins. Real VPN
  sessions (tunnel ≈ physical) still prefer the tunnel, so encapsulated bytes
  are not double-counted. Updated three TrafficTests expectations, added two
  unit regression cases and two self-test checks. Red/green verified: 3
  assertions failed before the change, 30/30 unit + 37/37 self-test after.
- Rule: a "moving" threshold is not proof that an interface is the primary
  channel — compare magnitudes before letting a special case win. Kernel byte
  counters are 1 KiB-batched, so small readings are quantised, not precise;
  never trust a low-rate tunnel reading as the whole machine's speed.

## Secondary-display menu bar overlapped the island
- Symptom: with an external monitor attached, the built-in notched display
  became secondary; macOS cloned the whole status-item row onto its menu bar
  and the transparent speed text rendered on top of "CPU 20%", arrow icons
  and notification badges. The single-display left-only placement was fine.
- Cause: `notchScreen` always picks the built-in notched display, even when
  it is not the main display. A secondary menu bar has no app-menu gap and is
  filled with cloned items across its full width; the 60 pt `cloneClearance`
  and the dodge logic (unreliable AX on 27.2) cannot avoid them. An
  auto-detection pass tried `CGDisplayIsMain` and `NSScreen.frame` origins,
  but no heuristic covers every arrangement.
- Fix: stop auto-detecting. Settings > Display offers "Notched display"
  (island) or "Main display (pill)" — the opaque capsule owns its surface and
  is centred on a notchless display. `show()`, `screenChanged()` and
  `resize()` all follow one placement decision, and the card opens on the
  panel's own screen. Added a self-test for the picker's read/write path.
- Rule: when the OS owns the layout (menu bar, cloned status items), do not
  guess — expose the choice. And an ad-hoc signed app's preference store is
  not reachable through external `defaults write`; verify settings via the
  in-app UI or a self-test, never the command line.

## Dodge budget mixed global and screen coordinates
- Symptom: on a secondary notched display, a wide status-icon run could
  flip the island to the two-sided layout even though the run did not fit
  right of the cutout — the ↑ flank then landed on cloned menu-bar items.
- Cause: `available = screenFrame.width - notchRight - flank` subtracted a
  GLOBAL x (`notchRight`, from `auxiliaryTopRightArea.minX`) from a RELATIVE
  screen width. On this Mac's secondary display (-1496..0) that reads
  1496-(-668)-84 = 2080 pt; the real space right of the cutout is
  668-84 = 584 pt.
- Fix: measure from the screen's right edge, `screenFrame.maxX - notchRight
  - flank`. Primary displays are unchanged (there `maxX == width`). Added
  two table tests: a 1000 pt run on the secondary display (red/green, 2
  assertions failed before) and primary-display equivalence.
- Rule: AX and window-server frames are GLOBAL; `NSScreen.frame.width` is
  relative to its own origin. Never mix them — convert a global x into the
  screen's coordinate space (or use `maxX`) before computing a budget.

## Declaring AX measurement impossible on 27.2
- Symptom: the island never measured status icons, so it always fell back
  to left-only and the dodge never engaged. A code comment claimed
  MenuBarAgent's whole AX tree was unusable.
- Cause: `AXExtras.iconFrames()` reads per-app `AXExtrasMenuBar`, which
  returns empty on 27.2. The one probe of MenuBarAgent's own tree looked at
  NESTED `AXMenuBar` frames (wrong coordinate space, ~320 pt offset) and
  generalized that to every element. Its DIRECT `AXWindow` children carry
  accurate global frames — live probes show the overflow button at x=-606
  and the icon run moving from -684 to -1310 when expanded.
- Fix: `AXExtras.overflowIdentifier(on:)` reads MenuBarAgent's AXWindows
  direct children and matches the button by `AXIdentifier`; S-027 uses it
  to hide the collapsed speeds when the overflow toggle expands.
- Rule: when one AX path returns empty, probe a DIFFERENT LEVEL of the same
  process's tree before declaring the OS unreadable. A bad coordinate space
  in a nested element does not invalidate its siblings. And `CGWindowList`
  cannot see composited status items — verify that assumption with a live
  expand/collapse pair, not from a single reading.

## Re-signing an ad-hoc build silently drops its Accessibility grant
- Symptom: after the person granted Accessibility, S-027 still did nothing.
  In-app state read `avoid=true`, `screenMinX=-1496`, but the MenuBarAgent
  AX read returned nil and `AXIsProcessTrusted()` was false — while the
  SAME binary run directly from the terminal reported `trusted=true` and
  read the identifier. Settings > Display also showed "Open System
  Settings…".
- Cause: every `./build.sh` / manual install runs `codesign --force --sign -`,
  which changes the ad-hoc signature's cdhash. TCC records the grant against
  the previous signature, so the freshly signed app launched via `open` is a
  different client and is denied. `AXIsProcessTrusted()` is also not a
  reliable gate: the actual AX read can succeed or fail independently of it.
- Fix: `AXExtras.overflowIdentifier(on:)` tries the read directly instead of
  gating on `trusted`; `checkMenuBarOverflow()` asks for the grant once per
  launch (via `AXIsProcessTrustedWithOptions`) when the read is denied, so
  the next 1 Hz poll takes effect without a relaunch.
- Rule: with ad-hoc signing, do not re-sign after the person grants a TCC
  permission — or expect to re-grant. Gate on the actual AX read, never on
  `AXIsProcessTrusted()`, and give the person an in-app path to re-grant.

## Overflow detection watched only the island's own display
- Symptom: after granting Accessibility and enabling S-027, expanding the
  hidden menu-bar icons still left the speeds overlapping `CPU 31%`, keys
  and badges. `AXPress` on the island's (secondary) toggle did flip that
  button's identifier, but the person's `»` is on the other display.
- Cause: `overflowIdentifier(on:)` filtered MenuBarAgent's AXWindows by
  `belongsToScreen(window, panel.screen)`. The two displays' overflow
  toggles are independent (verified: pressing the primary leaves the
  secondary identifier collapsed), while macOS CLONES the status-item row
  onto the secondary menu bar. So expanding the primary spreads icons over
  the island but never changes the identifier the code watched. Third-party
  menu-bar managers replace the system toggle entirely, so no identifier
  matches them either.
- Fix: `overflowIdentifiers()` reads all displays' toggles and
  `anyExpanded(in:)` wins if any is expanded; `iconsReachLeft(of:on:)`
  adds a position fallback — live probe measured `win2 leftmost` -684
  collapsed vs -1310 expanded against the panel at -1112..-828.
- Rule: when the OS clones a row of items across displays, do not scope a
  layout decision to one display. Watch all of them, and keep a geometric
  fallback that does not depend on a particular vendor's identifier.

## Every rebuild silently revoked the Accessibility grant
- Symptom: the person granted Accessibility and restarted the app several
  times, but `AXIsProcessTrusted()` stayed false in the app while probes run
  from the terminal could read the AX tree. Settings showed both
  "Accessibility" rows as "Open System Settings…" even though System Settings
  displayed NetIsland as enabled.
- Cause: `build.sh` signed ad hoc (`--sign -`). An ad-hoc Designated
  Requirement is `cdhash H"…"`, and the cdhash changes with every recompile.
  TCC keys the grant to the DR, so each build invalidated it; the System
  Settings toggle stays blue because it shows the stored entry, not a live
  validation. Restarting the app cannot fix a mismatched DR.
- Fix: `tools/make_signing_identity.sh` creates a local self-signed code
  signing certificate; `build.sh` now prefers it (overridable via
  `SIGN_IDENTITY` or an Apple Development cert). The DR becomes
  `identifier "com.nux.netisland" and certificate root = H"…"` — verified
  byte-identical across two consecutive rebuilds and free of cdhash.
- Rule: never ship a permission-dependent app with an ad-hoc signature.
  A stable signing identity is a prerequisite for any TCC grant; use
  `codesign -d -r-` to check that the DR does not contain `cdhash` before
  asking the person to grant anything.

## The collapsed speeds jumped to another part of the menu bar ~10 s after launch
- Symptom: after Accessibility was granted, `↓ 34.9 KB/s` appeared alone at
  the far left and the ↑ cluster was buried among the right-hand status icons
  and other speed widgets. The user reported it as "漂移到其他地方".
- Cause: `refreshDodge()` runs on a 5 s timer and needs two consecutive
  fitting measurements before applying a two-sided layout. With the grant
  active, `AXExtras.iconFrames()` finally returned real frames (微信
  1048..1123 and Shadowrocket 1197..1295 on a 1728 pt display), giving
  `occupied = 338.5`, `leadingGap = 91.5` (0.5 pt under the hug threshold)
  and `dodge = 346.5`. That widened the panel from 284 to 756 pt
  (631..1387) and moved the ↑ cluster to ~1303 — on top of widgets the AX
  read did not enumerate. Before the grant `occupied = 0` kept left-only
  engaged, so the bug only appeared once permissions started working.
- Fix: cap the dodge at two flanks (168 pt) in
  `NotchGeometry.layoutDecision`; a longer icon run falls back to the stable
  left-only layout, compact runs still dodge. A table test pins the live
  numbers; two live window samples 10 s apart both read x=487..771 w=284
  while the AX probe still reports occupied 338.5.
- Rule: an auto-detect path that was dormant because a permission was missing
  becomes LIVE CODE the moment that permission is granted — treat granting a
  permission as enabling a feature and re-verify its geometry. Never assume
  a partial AX enumeration means the space past the last icon is free; bound
  any displacement derived from it.

## MenuBarAgent's twin windows killed the whole icon chain
- Symptom: the S-031 self-test read 48 composite children and the chain
  filter returned 0 visible icons — the revived two-sided measurement was
  dead on arrival even though the same fixture passed as a table test.
- Cause: MenuBarAgent on 27.2 exposes the SAME bar twice (two identical
  full-width AXWindows whose children differ only in order — live probe
  2026-11-15). Every icon therefore has a cross-window twin at the exact
  same frame, and `MenuBarChain`'s overlap rule — built to drop the
  parked-hidden pile — dropped the visible run with it.
- Fix: merge identical-bar windows at the source
  (`AXExtras.menuBarChildrenFrames`): windows with equal frames contribute
  their children as a value-union; only distinct bars concatenate. Within
  one bar the overlap rule keeps its meaning (parked copies stack, visible
  icons tile), and the 46-check self-test went green on the real bar.
- Rule: a filter keyed on "overlaps another frame" assumes each frame
  appears once — dedupe duplicated SOURCES before deduping frames. The
  table fixture was built from ONE window's children; the defect only
  existed across windows, so only a live check on the real bar could catch
  it — run the self-test before trusting a fixture built from a partial
  read.

## A partial measurement source outvoted the complete one
- Symptom: with the chain measurement live (S-031), the island still hugged
  straight onto the overflow chevron — the ↑ cluster rendered on top of the
  "«" glyphs, double-exposed and unreadable; the user called the hover
  state ugly.
- Cause: two stacked defects. (1) The source LADDER preferred per-app
  `AXExtrasMenuBar` whenever it answered at all, but on 27.2 that source is
  only PARTIALLY alive — third-party apps (微信, live probe: 1173..1248)
  still expose their own status items while every system item lives only in
  the MenuBarAgent composite. The ladder measured 微信 alone, saw a 216 pt
  empty leading gap, and hugged — blind to the toggle at 50 pt that its ↑
  flank painted over. (2) `MenuBarChain` dropped the toggle with the parked
  pile (they overlap by construction), so the hug's leading-gap check never
  knew the gap was occupied.
- Fix: MERGE the sources instead of laddering them — per-app ∪ composite ∪
  toggle-forced chain. The tick aggregates occupied by max and the leading
  gap by min, so a union can only make the verdict more conservative; the
  toggle is forced through the filter's `keep` and leads the chain when it
  exists. Live verdict on the crowded bar went hug → left-only; the wing
  alignment defect (FIXLOG above) was found and fixed by the same
  hover-state snapshot the user reported.
- Rule: when one measurement source is a subset of another, never pick
  between them — union them into the conservative aggregate. And "source X
  is dead on version Y" needs a per-app census before becoming a ladder
  branch: ControlCenter answering empty did not mean every app did.

## The dodge gap's pass-through survived onto the card
- Symptom: with the card open, clicks in the collapsed dodge gap's x-range
  fell straight through; the user could only collapse by clicking the notch
  strip ("点击其他空白区域不会自动缩回去,还要点击刘海处").
- Cause: `resize(expanded:)` never cleared `GapPassThroughContainer.gapRange`
  — the hit-test carve-out computed for the collapsed island kept eating
  hit-tests on the expanded card whenever a dodge offset existed.
- Fix: clear `gapRange` to empty on expand; `updateGapRange()` restores it
  on collapse. The user's dismissal request rides in the same commit: a
  global click monitor (own-app clicks never reach it — the card's tap and
  the Settings window keep working) plus an NSTrackingArea away-timer at
  `CardDismissal.grace` (2.5 s, re-entry cancels), both armed only while
  expanded and never during automation runs; the self-test drives the
  trigger directly with an injectable grace.
- Rule: a hit-test carve-out computed for one window state must be
  explicitly cleared when the surface changes state — state-scoped geometry
  needs state-scoped teardown.

## The away-grace never fired: tracking-area events that never came
- Symptom: the card's pointer-away self-collapse passed the self-test
  (which fires the trigger directly) but never fired live — the user moved
  the pointer off the card and nothing happened.
- Cause: the away trigger was built on NSTrackingArea enter/exit with the
  window CONTROLLER (a plain NSObject) as the owner of an area on the
  container view — with the SwiftUI hosting view under the pointer, the
  exit events simply never arrived. The self-test could not catch it: it
  drives `scheduleCardDismissal` directly, bypassing the event path.
- Fix: poll the cursor instead (2 Hz Timer on the .common run loop, same
  cadence family as the 1 Hz traffic and 5 s dodge polls): each tick
  refreshes the last-inside anchor or collapses once away ≥ grace. Debug
  output goes to stderr behind APP_DEBUG_DISMISSAL=1, and the live path is
  now verified end-to-end with synthetic CGEvents (pointer inside keeps the
  card open 3.5 s; away collapses at ~2.5-3 s; hotkey-expand with the
  pointer elsewhere self-collapses).
- Rule: an event-driven trigger that automation drives directly is
  unverified by that automation — the self-test must either synthesize the
  real event path or the code should use a mechanism simple enough to trust
  (a poll). Prefer the poll when delivery depends on view hierarchy
  details a test cannot see.

## The snapshot run ghosted: two islands in one capture
- Symptom: an island capture showed every speed cluster doubled, as if two
  texts rendered at slightly different x — the fixed-field work (2026-11-15)
  looked broken.
- Cause: `tools/snap.sh`-style direct binary launches with APP_SNAPSHOT do
  not quit the RESIDENT instance first; both panels occupy the same frame
  (same geometry, independent measurements) and the region capture sees
  both layers.
- Fix: kill the resident NetIsland before any snapshot run. Not a code fix
  — an operator rule the harness cannot enforce for ad-hoc captures.
- Rule: a region capture sees EVERY window in the region, not "the app's" —
  for always-running overlays, one instance or none before capturing.

## The fixed flank fields wrapped "120.3" mid-number
- Symptom: the ↓ flank rendered "120." on one line and "3" on the next —
  the value Text wrapped inside its fixed-width field (user report
  2026-11-15).
- Cause: the field widths were ESTIMATED from an em-fraction (32 pt for
  "999.9", 26 pt for "MB/s"); the measured widths at the flank's real font
  (11 pt semibold monospacedDigit) are 32.81 and 27.20 — both fields a
  fraction short, and SwiftUI wraps at a fixed-frame boundary.
- Fix: MEASURE with NSAttributedString at the exact font, then size the
  fields (pair 45, unit 29), plus `.fixedSize(horizontal: true)` on the
  value/unit Texts so a number can never wrap mid-digit even if the
  invariant ever drifts.
- Rule: a fixed field sized from a typographic GUESS is a wrap waiting to
  happen — measure the rendered width at the exact font+weight+modifiers
  (NSAttributedString.size), add ~1.5 pt, and pin fixedSize as the second
  line of defense.
