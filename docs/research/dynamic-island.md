# Dynamic Island design language

Research for NetIsland. Done 2026-11-05.
[V] verified in a source, [K] from knowledge, [U] unverified, test first.

Question: which iPhone Dynamic Island / Live Activities design principles
should NetIsland adopt for live network-speed monitoring? Decision it
informs: the next round of presentation/animation/interaction upgrades,
and whether an official API replaces the NSPanel illusion.

## Findings

### Apple design language (HIG + WWDC 2023-10194)
- Three presentations: **compact** (one activity; leading + trailing
  elements flank the sensor and must read as ONE design — same
  color/typography, snug against the sensor, no added padding, balanced
  widths via shortened units or less precision), **minimal** (multiple
  activities; small detached pill that still conveys data), **expanded**
  (touch-and-hold; an enlarged version of compact/minimal with the same
  relative element placement, wrapped tightly around the camera — no
  "forehead" of empty space; height grows/shrinks with content) [V](https://developer.apple.com/design/human-interface-guidelines/live-activities).
- Interaction: tap → open the app at the relevant detail (deep-link, never
  make people navigate); touch-and-hold → expanded; essential controls
  live in expanded only, at most one interactive element; the system owns
  dismissal [V](same + https://developer.apple.com/videos/play/wwdc2023/10194).
- Surface important events by expanding the island from compact rather
  than sending a notification [V](WWDC23 10194).
- Motion: animations ≤ 2 s; numeric content transitions for count
  up/down (explicitly ideal for speeds); content-replace for text swaps;
  animate elements to NEW POSITIONS instead of remove/re-add; never
  opacity-only morphs; no decorative motion — animation reinforces
  communicated information [V](HIG transitions section + WWDC23 10194).
  No official spring parameters; community reverse-engineering suggests a
  stiff ~520 stiffness spring with slight overshoot [U](https://godui.design/docs/lab/overlays/dynamic-island/learn).
- Glanceability: black opaque background fixed; bold accent for identity;
  medium-weight-or-heavier text, small text sparingly; update only when
  content actually changes; avoid sensitive data in the glanceable surface
  — innocuous summary, detail on tap [V](HIG).
- Don'ts: don't draw attention to the island or use it as advertising/nav;
  don't pad around the camera; content must not poke into rounded corners
  (be concentric — rounded shapes nest with even margins); separate blocks
  with inset pills or thick lines, never edge-to-edge lines; don't
  replicate notification layouts [V](HIG).

### Real apps: network/data monitoring on the island
- Device Status⁺: upload on compact-leading, download on compact-trailing
  in KB/s–MB/s; expanding reveals a speed chart (chart also on Lock
  Screen); warns the island may freeze under background limits and points
  rapid-change needs to the in-app chart [V](https://www.makerneo.com/en/doc/ios-dynamic-island-network-speed-device-status.html).
- Speedify: Live Activity with real-time connection info in the island
  without opening the app [V](https://support.speedify.com/article/962-live-activities-dynamic-island).
- "Stats on island" is an established category (Dynamic X, NetSpeed Live
  Monitor) [V](https://apps.apple.com/us/app/dynamic-x-live-activity-tool/id1661398454,
  https://apps.apple.com/jp/app/netspeed-live-monitor/id6759777357).
- Mac notch apps praised as "feels like Apple made it" / "natural extension
  of macOS" (NotchNook): click a tab that blends into the notch, swipe
  down, hover auto-open; haptics; widgets + file tray most-praised [V](https://www.theverge.com/2024/7/21/24202914/notchnook-mac-app-dynamic-island-iphone,
  https://getdroppy.app/blog/notchnook-reviews).
- boring.notch review: default hover delay felt slow until tuned — hover
  latency must be short/tunable; near-zero CPU collapsed; always-on
  visualizer costs sustained battery [V](https://www.stylethatmatters.com/blog/boring-notch-review-three-weeks-with-the-free-app-that-finally-makes-the-macbook-notch-useful).
- #1 uninstall reason in the category: sustained CPU/battery drain from
  always-on animation; display switching leaving the panel offset erodes
  trust [V](same reviews).

### Platform: macOS 27 / OLED MacBook Pro
- **ActivityKit lands on macOS in 27.3 beta** (docs metadata; probed
  2026-11-05 evening with the Xcode 27.3 beta toolchain — corrected): the
  macOS slice of the 27.3 SDK DOES compile — the full pipeline (overlay in
  the app, signed .appex, controller requesting an activity) builds and
  runs without errors on macOS 27.2. Apple Tech Talk "Bring Live
  Activities to Mac" (111467) shows `ActivityAttributes`,
  `ActivityConfiguration(for:)` with a `dynamicIsland:` closure
  (`DynamicIslandExpandedRegion(.leading/.trailing/.center/.bottom)`,
  `compactLeading/compactTrailing/minimal`, App Intent buttons,
  `activity.update/end`) — "how Live Activities appear in the menu bar
  **and Dynamic Island**" [V](https://developer.apple.com/videos/play/tech-talks/111467;
  platforms metadata in the ActivityKit docs JSON).
  [U→tested] **macOS 27.2 does not HOST Mac-app Live Activities yet**: the
  running activity produced no rendering (no menu-bar/island content), no
  errors. The hosting surface ships with macOS 27.3 — the already-running
  activity will start rendering on OS update with zero code changes
  (Settings → System island; defaults key `systemIsland`).
- Before 27.3: active iPhone Live Activities appear in a paired Mac's menu
  bar and clicking opens iPhone Mirroring — iPhone-owned, not
  app-creatable [V](HIG live-activities, Mac row).
- The system island on OLED units is MenuBarAgent's (compact/minimal
  views, Siri droplet aperture) — third parties reach it only through
  Live Activities, never raw aperture access; no documented third-party
  overlap policy [V reporting](https://9to5mac.com/2026/10/28/on-the-day-of-the-touchscreen-mac-launch-dynamic-island-elements-found-in-macos-27), [U] policy.
- NSScreen unchanged in macOS 27 (no new cutout API); MenuBarExtra got no
  island upgrade; ActivityKit-for-Mac ships in the 27.3 SDK (Xcode 27.3),
  not 27.0 [V](https://developer.apple.com/documentation/appkit/nsscreen/safeareainsets;
  macOS 27 release notes).
- Local probe (2026-11-05, this Mac): Xcode 27.2 — `import ActivityKit`
  compiles, `#available(macOS 27.3, *)` false → the Mac ActivityKit path
  needs Xcode 27.3 + macOS 27.3. [V tested]

## Likes and dislikes
| App | People like | People dislike | Sources |
| --- | --- | --- | --- |
| NotchNook | "feels native/Apple-made"; notch-blending tab; swipe-down; widgets, file tray, haptics | always-on visualizer drains battery; display-switch panel offset | theverge.com, getdroppy.app |
| boring.notch | slim notch-shaped bar; near-zero idle CPU; fullscreen auto-hide setting | default hover delay too slow; bugs blocking screen top | stylethatmatters.com, GitHub issues |
| Device Status⁺ | speeds in the island + chart on expand/Lock Screen | island freezes under iOS background limits | makerneo.com |

Patterns: hover-expand must be instant and tunable; near-zero idle cost is
table stakes; anything always-animating gets uninstalled; "blends into the
notch" (concentric corners, materials) is what earns "feels native".

## Decisions
1. **Compact clusters stay balanced + minimal**: shorten units (K/M/G, one
   decimal, drop " /s") so both flanks read equal-width — HIG explicitly
   recommends shortened units/precision to balance sides. Planned test:
   snapshot compare of flank widths at 3 speed pairs.
2. **Keep numeric content transitions** (numberRoll) and add position
   morphs on expand — animate elements to new positions, never cross-fade
   containers; ≤ 2 s. Already partially shipped; keep under Reduce Motion.
3. **Expanded card = enlarged compact**: keep the speed row's relative
   placement at the card's top (summary → chart → detail hierarchy), wrap
   content tight (no empty forehead), height tracks content.
4. **Idle collapse candidate**: when both speeds sit at ~0 for a while,
   fade values to arrows-only (height/content tracks content per HIG);
   calm by default. Planned test: idle 5 min → width/height shrinks;
   traffic → restores.
5. **Alert-by-expansion candidate**: on a threshold event (connection
   down, public-IP change), expand the island briefly instead of posting a
   notification — HIG pattern [V](WWDC23 10194).
6. **Concentric detail pass**: card content inside an inset rounded
   container concentric with the island shape; separators as inset pills
   or thick lines, never edge-to-edge.
7. **ActivityKit migration path (prepared, not active)**: a Mac Live Activity would
   render in the menu bar and the REAL Dynamic Island on OLED hardware
   with system-owned springs — the authentic look. Blocked on Xcode 27.3
   + macOS 27.3 (local: 27.2/27.0.1). The scaffold is in place
   (2026-11-05): `ActivityKit/` holds the widget bundle, payload, and
   app-side controller; build.sh probes the SDK and conditionally compiles
   them in (on 27.2 the probe fails and the build is untouched — verified
   both paths, including a stub pass through the whole .appex assembly).
   When Xcode 27.3 lands: run ./build.sh, uncomment the bootstrap line in
   App.swift, enable the Settings toggle, and test [U]. Planned test: Xcode 27.3 build + `Activity.request` from the
   app process; check whether menu-bar hosting needs notch hardware [U].
8. **Hover latency**: keep instant (already zone-scoped, zero-gate); add a
   tunable delay only if users report accidental triggers [V pattern](
   boring.notch review).

## Open questions
- [U] Does the macOS 27.3 Live Activity island presentation require the
  OLED notch hardware, or does menu-bar hosting work on any Mac? Test when
  Xcode 27.3 ships.
- [U] System island content (Siri droplet, mirrored iPhone activities)
  colliding with our NSPanel on OLED units — no documented policy; observe
  on 27.3.
- [U] Shortened units ("K", "M") hurt legibility for non-technical users?
  Snapshot + user call.
