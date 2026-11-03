# Market

Research for NetIsland. Done 2026-11-03.
[V] verified in a source, [K] from knowledge, [U] unverified, test first.

## Findings

Two adjacent categories; nobody owns the combination.

### Network speed / system monitors
- **Stats** (exelban) — free, open source (MIT), GitHub/direct. Menu-bar CPU/GPU/mem/disk/network/sensors; network module: live up/down, public IP, per-interface detail. macOS 26 requires manually allowing menu-bar items in System Settings [V](https://mac-stats.com/faq, https://github.com/exelban/stats).
- **iStat Menus 7** (Bjango) — $11.99 single / $14.99 family, App Store + direct. Polished, per-interface bandwidth [V](https://bjango.com/mac/istatmenus).
- **MenuMeters** — original abandoned; yujitach fork (3k★, GPL-2), Tim-the-tinkerer 2.1.14 for macOS 12+/Tahoe [V](https://github.com/yujitach/MenuMeters).
- **NetWorker** — App Store, freemium/paid tiers; menu-bar speed monitor [K].
- **NetPulse** — menu bar/floating panel speed monitor with click-through detail (latency, per-process traffic). Pattern validation, not a notch app [V](https://net-pulse.app).
- Long tail of single-purpose OSS menu-bar speed apps (elegracer/NetSpeedMonitor 229★, oxcod/netspeed with per-app traffic) shows steady demand [V](github).

### Notch / Dynamic Island style apps
- **NotchNook** (lo.cafe) — $25 one-time or $3/mo, 48h trial. File tray, widgets, drop zone; no live net speed [V](https://notchmind.com/compare, https://macnative.io).
- **Atoll** (Ebullioscopic) — free, GPL-3, 5.1k★; live system insight incl. **network graphs**, per-interface throughput, IPs. Strongest existing notch+network combo, but as a general island app [V](https://github.com/Ebullioscopic/Atoll).
- **Boring Notch** — free, GPL-3; music/file shelf; no network [V](https://notchmind.com/compare).
- **Notchy** — $4.99/mo, $34.99/yr, $79 lifetime; network stats flyout; notchless/external support, macOS 13+ [V](https://notchy.dev).
- **DynamicLake Pro** ($16.90), **Alcove** ($14.99), **OneNotch**, **NotchBay**, **Droppy**, **MediaMate** — media/files/clipboard focus; no live net speed [V](https://notchmind.com/compare).

|App|Price|Dist.|Net speed|Notch UI|Both combined|
|---|---|---|---|---|---|
|Stats|Free|OSS/direct|✔ live|✘|✘|
|iStat Menus 7|$11.99|AS/direct|✔|✘|✘|
|MenuMeters fork|Free|OSS|✔|✘|✘|
|NetWorker|$2.99|App Store|✔|✘|✘|
|NetPulse|freemium|direct|✔|✘|✘|
|NotchNook|$25|$3/mo|✘|✔|✘|
|Atoll|Free|OSS|✔ expanded|✔|partial|
|Boring Notch|Free|OSS|✘|✔|✘|
|Notchy|to $79|direct|✔ flyout|✔|partial|
|Alcove|$14.99|direct|✘|✔|✘|

## Decisions
1. **Positioning: compact live up/down + region inside the closed notch state; click expands details.** Within the surveyed set, no mainstream notch app does this — the closed state is unused everywhere except Notchy's flyout and Atoll's expanded panel [V](market table). This is a claim about the surveyed apps only [U] beyond them. No planned test needed (positioning, not claim).
2. **Compact state must be glanceable and calm** (speed + region), expanded view carries detail [V](NetPulse, Atoll, Notchy patterns).
3. **Privacy/efficiency/local-only measurement + macOS-26 compat are differentiators** — battery-drain and CPU complaints dominate notch apps [V](reviews.md patterns).

Long tail not reviewed in depth (pattern references only): NetPulse, OneNotch, NotchBay, Droppy, MediaMate.

## Open questions
- [U] Whether the closed-notch compact readout is sustainable at 1 Hz redraw with negligible CPU — test with the v1 probe build (Energy impact in Activity Monitor).
