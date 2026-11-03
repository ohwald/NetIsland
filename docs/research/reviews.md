# Reviews

Research for NetIsland. Done 2026-11-03.
[V] verified in a source, [K] from knowledge, [U] unverified, test first.

Sources: Reddit direct access blocked (403/login wall); used HN Algolia, iTunes review RSS, MacUpdate, GitHub issues, and blogs quoting Reddit sentiment.

## Likes and dislikes

| App | People like | People dislike | Sources |
| --- | --- | --- | --- |
| Stats | Free+OSS, no license hassle; glanceable up/down catches leaks; easy per-module config; broad sensors; set-and-forget stable | Not as compact as iStat; higher CPU (bluetoothd 40% spike); confusing onboarding when menu-bar space hides modules | [V](https://news.ycombinator.com/item?id=42881342) |
| MenuMeters (+yujitach fork) | Tiny footprint; text readouts veterans want; decade-loyal users; hotplug-aware | Original abandoned, fork bus-factor 1; dated UI; no per-app attribution | [V](https://github.com/yujitach/MenuMeters) |
| iStat Menus | Most complete/polished; per-app bandwidth; one-time price accepted; glanceable graphs | v7 redesign disliked (MAS 2.5★); light/dark + weather bugs; "pay again each version" sentiment | [V](https://apps.apple.com/us/app/istat-menus-7/id6499559693) |
| NetWorker | Lightweight, cheap; daily/monthly totals; per-adapter pick; fast dev support | Menu-bar rendering bugs; dark-mode illegible; dated UI | [V](https://itunes.apple.com RSS id1163602886) |
| NotchNook | Polished "true island" feel; file tray+widgets+Shortcuts; signed/notarized | Battery drain after updates; "$25 ridiculous"; fullscreen/game conflicts; store disruption Sept 2026 | [V](https://hn.algolia.com 41182051, https://www.imore.com July 2024) |
| DynamicLake | Apple-native design; $16.90 one-time ×3 devices; works non-notch | No free trial; fullscreen conflicts; narrow feature set | [V](https://makerstack.co/reviews/dynamiclake-review) |
| Boring Notch | Free+OSS; best shelf/AirDrop; HUD replacement; zero-height notchless mode | Unsigned → Gatekeeper friction; visualizer CPU cost; rough edges | [V](https://github.com/TheBoredTeam/boring.notch/issues/338) |
| Atoll | Free OSS, everything optional; broad stats incl. network graphs; fast maintainer; notarized, Homebrew; 5k★ | CPU/battery spikes (100% CPU, 20%/h on 2.3.2); DevTools prompt every launch; HUD conflicts; external display/Spaces bugs | [V](https://github.com/Ebullioscopic/Atoll/issues/641, /280, /419, /723) |
| Notchy | macOS 13+, notchless+external support; system stats flyout; native SwiftUI; 4.33/5 in-app | Pricing churn (sub → one-time confusion); small community; self-promo pages, few independent reviews | [V](https://notchy.dev/faqs, https://notchy.dev/reviews) |
| Alcove | Most polished basics/media; reliable pick in comparisons; 72h trial + refund ×3 Macs | Expensive for its feature set; freezes on hover; closed source | [V](https://github.com/henrikruscon/alcove-releases/issues/231) |

## Patterns

Likes that repeat (**must have**):
- Glanceable live up/down speed is the single most requested feature — "can't believe people get by without a bandwidth meter" [V](HN 42881342).
- One-time price or free; subscriptions hated [V](MacRumors iStat 7 thread).
- Lightweight "set and forget" stability.
- Polished island feel + native (non-Electron) rendering [V](notchy.dev).

Dislikes that repeat (**our chance to do better**):
1. **Battery/CPU drain** — most repeated notch-app complaint (NotchNook, Atoll, Boring Notch threads). Collapsed state must cost ~nothing; no live visualizer by default.
2. **Fullscreen + external/mirrored display bugs** — top functional complaint category-wide. Must ship correct in v1.
3. **Menu-bar space silently hiding items** on notched Macs — notch placement sidesteps this entirely [V](HN).
4. **Permission-prompt fatigue** — Atoll's every-launch DevTools prompt; SSID location prompts. Region via geo-IP needs no prompt.
5. **Dark-mode illegibility and jittery digits** — tabular digits + contrast-checked text.
6. **"I basically never look at it" uninstalls** — value = glanceability, calm idle state.

Source quality note: Notchy's row leans on the vendor's own pages ([V] vendor claims — their FAQ, reviews page, and pros/cons list), not independent reviews; treat its praise as marketing until independently confirmed.

## Decisions
1. **Collapsed island is ultra-light: 1 Hz text, no graphs/animations while closed, no visuals by default** — battery complaints kill this category [V](patterns 1). Planned test: Energy impact ≤ "Low" over 30 min idle in Activity Monitor.
2. **Fullscreen auto-hide + notchless pill fallback in v1** — pattern 2; probe test in scaffold self-test.
3. **No startup permission prompts; region from geo-IP (no prompt), SSID deferred** — pattern 4 [V](platform.md).
4. **Tabular digits, 1 decimal, auto units** — pattern 5 [V](design.md).

## Open questions
- [U] Whether 1 Hz collapsed redraw keeps Energy impact at "Low" on battery — Activity Monitor probe on the v1 build.
