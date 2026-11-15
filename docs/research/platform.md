# Platform

Research for NetIsland. Done 2026-11-03.
[V] verified in a source, [K] from knowledge, [U] unverified, test first.

## Findings

### Throughput measurement
- `sysctl(CTL_KERN, KERN_ROUTE, AF_UNSPEC, NET_RT_IFLIST2)` walks `if_msghdr2` records with `struct if_data64` — cumulative `ifi_ibytes`/`ifi_obytes`; throughput = delta between polls [V](https://milen.me/writings/macos-network-metrics-sysctl-net-rt-iflist2).
- `getifaddrs()` exposes only 32-bit `struct if_data` on macOS — overflows in hours at gigabit speeds; plus `ifi_ibytes` doubling bugs on macOS 11–12 [V](same URL, https://developer.apple.com/forums/thread/712340).
- Caveats: third-party-signed apps get counters batched in 1 KiB units (anti-fingerprinting); Ventura-era kernel bug truncated values at 4 GiB (rdar://106029568, reportedly fixed); `IFMIB_IFDATA` sysctl path avoids both [V](milen.me).
- 1 Hz polling is standard (Stats, iStat Menus); sysctl walk of ~30 interfaces is sub-millisecond [K]. Timer must use `.common` run-loop mode or it stalls while menus are open / App Nap suspends [V](https://nosleeplab.com/notes/menu-bar-app-timer-stops-updating).

### Notch window positioning
- `NSScreen.safeAreaInsets.top > 0` detects notch screens; `auxiliaryTopLeftArea`/`auxiliaryTopRightArea` flank the notch [V](https://developer.apple.com/documentation/appkit/nsscreen/safeareainsets).
- Open-source pattern (NotchKit/Otto): borderless NSWindow, `.canJoinAllSpaces` + `.stationary`, level `.statusBar` (`.mainMenuWindow` also used), centered on top edge [V](https://github.com/duongductrong/NotchKit/blob/master/Sources/NotchKit/NSScreen+Notch.swift).
- Fullscreen: `.statusBar` + `.canJoinAllSpaces` floats over fullscreen spaces [K]; menu bar auto-hides in fullscreen so pinned windows overlap content — apps hide or overlay briefly [K]. Notchless/mirrored/external: `safeAreaInsets.top == 0` → pill fallback or hide [K]. Multi-display: pick the screen with the menu bar / first notch screen [K].
- Private CGS tricks exist (NotchNook-style) but block App Store submission [U].

### MenuBarExtra vs NSStatusItem
- `MenuBarExtra` label re-renders are flaky above 1 Hz; known refresh bugs (FB13683957) [V](https://github.com/feedback-assistant/reports/issues/477).
- `NSStatusItem` custom view updates reliably at multi-Hz; wide text causes item jitter — monospaced digits [V](https://multi.app/blog/pushing-the-limits-nsstatusitem).
- For notch-resident UI the borderless window is the vehicle; keep an NSStatusItem only as notch-less fallback [K].

### Permissions & region
- `CWWiFiClient.interface()?.ssid()` returns nil without Location Services authorization (macOS 14+); needs `NSLocationWhenInUseUsageDescription` + prompt [V](https://developer.apple.com/forums/thread/732431).
- Geo-IP: ip-api.com free = HTTP-only, 45 req/min [V](https://ip-api.com/); ipinfo.io Lite = HTTPS, 50k req/month, key required [V](https://ipinfo.io/developers). Query once per network change, cache per SSID/gateway [K].
- Region via geo-IP needs **no permission prompt** — SSID does [V](above).

### Sandbox
- sysctl network MIB reads are not on the sandbox restricted list; sandboxed App Store monitors exist ("NET Status") [U](https://apps.apple.com/is/app/net-status/id6761996121) — unverified claim, test.
- `.statusBar`/`.mainMenuWindow` levels work sandboxed; private CGS APIs do not [K]. CoreLocation works sandboxed with entitlement [K].

### OLED MacBook Pro / system Dynamic Island (2026-11-05)
- The touchscreen OLED MacBook Pro (shipped 2026-10-27/28) replaces the
  notch with a punch-hole camera wrapped in a pill-shaped Dynamic Island;
  macOS 27 ships MenuBarAgent assets and system compact/minimal views, and
  Siri AI's "droplet" expands from it [V](https://9to5mac.com/2026/10/28/on-the-day-of-the-touchscreen-mac-launch-dynamic-island-elements-found-in-macOS-27).
- There is still no public Dynamic Island API: every third-party island is
  the same borderless NSPanel (level `.statusBar`, `.nonactivatingPanel`,
  `.canJoinAllSpaces`), geometry from `safeAreaInsets` + auxiliary areas,
  drawn in the menu bar BESIDE the cutout — the system pill itself is
  off-limits [V](https://notchbay.com/blog/how-to-build-a-dynamic-island-for-mac).
- Probed on this machine (2026-11-04/05 — it is a 14″-class OLED unit):
  one builtin display 1728×1117 pt, `safeAreaInsets.top` = 32, aux areas
  771.5 pt each → cutout zone 185×32 pt; wallpaper renders up to the punch
  hole (no black housing rectangle); the system pill lives inside the
  Window Server's full-width "Menubar" window (layer 24). NetIsland's panel
  (layer 25) sits above it and coexists by never painting the strip at
  rest.
- Implications: island geometry needs no changes (runtime-read); the hover
  wing ends flush at the cutout's right edge and only covers the system
  pill zone for the hover moment; a system Live Activity expanding
  leftward could collide with our native-ink ↑ flank (unmonitored —
  re-check when such units ship broadly). S-013 fullscreen hide and the
  S-014 pill fallback are unaffected.

### Local collision check
Installed monitor/menu-bar/notch apps on this Mac: `eu.exelban.Stats`, `me.waydabber.BetterDummy`, `me.guillaumeb.MonitorControl`, `com.tw93.MoleApp`, `com.RuoG.Pixiu`, `net.activitywatch.ActivityWatch`, `io.github.clash-verge-rev.clash-verge-rev`, `com.raphaelamorim.canario`. No notch app installed. `com.nux.NetIsland` — no collision.

## Decision table

|Decision|Choice|Basis|
|---|---|---|
|Throughput source|sysctl `NET_RT_IFLIST2` → `if_data64`, 1 Hz|.statusBar poll [V](milen.me); getifaddrs 32-bit overflow|
|Notch detection|`safeAreaInsets.top > 0`|[V](Apple docs)|
|Notch UI vehicle|borderless NSWindow, `.canJoinAllSpaces`, `.fullScreenAuxiliary`, `.statusBar` level|[V](NotchKit) + [U] level probe|
|Notchless fallback|floating pill + optional NSStatusItem|[V](NotchNook/NotchBay pattern)|
|Region|geo-IP (ipinfo Lite HTTPS / ip-api free), cached per network|[V](vendor docs); no prompt|
|SSID|defer; CoreLocation when-in-use if ever shipped|[V](forums 732431)|
|Timer|1 Hz Timer on `.common` run loop|[V](nosleeplab)|

## Open questions (each needs a probe before trusting)
- ~~[U] Sandboxed app + `NET_RT_IFLIST2`~~ **Resolved 2026-11-04, probe PASS**: an app signed with `com.apple.security.app-sandbox` runs the full self-test 10/10 and reads counters. On this build (macOS 27.0.1) the app's counters match `netstat -I en0 -b` byte-for-byte at 203 GB received — no 4 GiB truncation, no visible 1 KiB batching for this app's reads. Re-check batching on release signing before App Store submission.
- [U] Window level that survives fullscreen spaces — partially resolved: `.statusBar` renders above menu bar and Dock (island visible in menu-bar strip captures); fullscreen-space behavior is S-013's probe.
- [U] geo-IP service reachability from this network (Clash Verge installed → proxy may affect results).

## Compatibility matrix (2026-11-05)

Deployment target: **macOS 26.0** (`Package.swift` platforms +
`LSMinimumSystemVersion 26.0`) — older systems refuse to install by
design. The app compiles under both Xcode 27.2 and the 27.3 beta; the
ActivityKit overlay (ActivityKit/) only compiles when the SDK supports
Mac Live Activities, gated by the build.sh probe +
`#available(macOS 27.3, *)`.

| System / config | Behavior | Basis |
| --- | --- | --- |
| macOS 26 (Tahoe) | installs (min target); per-app AX icon reads work → two-sided + dodge expected | [K] pre-27 AX era; [U] not tested |
| macOS 27.0 / 27.1 | two-sided + dodge (per-app AX measurement works) | [V] measured dodge 132/348 pt on 27.0.1 this session |
| macOS 27.2 (this machine, probed) | per-app AX returns 0 (the icons moved into the MenuBarAgent composite; its own AX frames are in a wrong coordinate space, ~320 pt offset from visible) → **left-only layout always**; the icons right of the cutout stay visible and clickable | [V] probed: per-app AX 0, MenuBarAgent frames offset |
| macOS 27.3 (beta) | + system Live Activity rendering in the menu bar / Dynamic Island: the already-requested activity starts rendering on OS update, zero code changes (Settings → System island) | [V] API in the 27.3 SDK + request verified live on 27.2; [U] rendering not tested (device runs 27.2) |
| Notch 14″ / 16″ / OLED 14″ | notch geometry runtime-read (185×32 measured on this OLED 14″-class; 220×38 documented 16″) | [V] docs + live probe |
| Notchless (mini/Studio/Air/old MBP) | `safeAreaInsets.top == 0` → floating pill fallback | [V] code path S-014; [U] live |
| Clamshell (lid closed) | builtin asleep → no notch screen → pill on the external | [K]; [U] live |
| External as primary, builtin secondary | island follows the builtin notch screen; left-only if the icon run is unmeasurable there | [V] live (two-display window 2026-11-05) |
| Scaled resolutions | notch/flank geometry is point-based, runtime-read | [K] |
| AX permission revoked / ungranted | measurement returns empty → left-only (safe default; the icons keep clicks) | [V] behavior observed 2026-11-05 |
| Screen Recording permission | not required (no in-app pixel measurement) | [K] |

Known cross-version wrinkle: **macOS 27.2 broke the per-app AX icon read**
(the 27.0/27.1 measurement path) — the island degrades to left-only there
by design, and the decision re-evaluates every 5 s, so if Apple restores
per-app AX exposure the two-sided layout returns automatically.
**Superseded 2026-11-15**: a usable 27.2 measurement source exists — see
the MenuBarAgent probe below (M11 S-031).

### MenuBarAgent composite probe (2026-11-15, live on this 27.2 Mac)

Context: macOS 27 (Golden Gate) rebuilt the menu bar — status items render
inside a system composite owned by MenuBarAgent; all third-party menu-bar
managers (Ice, Bartender, Hidden Bar, Thaw, Barbee) broke
[V](https://www.reddit.com/r/macapps/comments/1u0mkbu/poor_menu_bar_app_makers_new_macos_breaks_them_all, https://www.reddit.com/r/MacOS/comments/1whshq8/all_menu_bar_managers_ice_thaw_hidden_bar_are). Probe results (CLI swift probe, terminal host holds the AX grant):

- **CGWindowList**: ZERO layer-25 windows on 27.2 — one full-width
  WindowServer "Menubar" window (layer 24, 1728×33) is all that exists. The
  layer-25 legacy scan is dead on 27.2 (still valid on 26–27.1).
- **Per-app `AXExtrasMenuBar`**: nil for Control Center and the system
  items, but NOT universally dead — third-party apps still expose their own
  status items (微信: 1173..1248, live probe 2026-11-15). A dodge source
  ladder that prefers per-app AX therefore measures a PARTIAL run on 27.2
  and can hug straight onto the overflow chevron; the dodge must UNION the
  per-app frames with the composite chain (FIXLOG: a partial source must
  never outvote the complete one).
- **MenuBarAgent `AXWindows`**: 2 identical full-width windows, each with 25
  children — 15 visible icons tiling 1031.5..1708 pt with realistic 8–16 pt
  gaps, the overflow toggle (`AXIdentifier menu-bar-overflow-indicator`,
  AXButton, desc 显示隐藏菜单栏项目) at 1006.5, and 9 HIDDEN items parked at
  913..1023 overlapping the cutout with duplicated positions. The frames are
  TRUE screen coordinates: the tiling chain aligns pixel-for-pixel with a
  screencapture of the strip, and the chain ends 20 pt before the screen
  edge. **The earlier "~320 pt offset" note was a misreading of the parked
  hidden items.** Filter for the dodge: drop frames intersecting the cutout
  zone or overlapping each other; keep the tiling chain right of the
  overflow toggle.
- **Frontmost `AXMenuBar`**: fully readable on 27.2 — menu run measured
  10..335 pt (Apple..帮助). LEFT-flank measurement works on every supported
  version; the left-flank protection card is unblocked.
- Third-party adaptation notes: frequent status-item updates hang
  MenuBarAgent permanently ([V](https://github.com/steipete/CodexBar/issues/2306))
  — keep NSStatusItem (pill) refresh low-frequency; managed apps must live
  in /Applications for LaunchServices allow-listing
  ([V](https://github.com/roypadina/SmartHiddenBar)). `NSStatusItem.Behavior`
  (`removalAllowed` / `terminationOnRemoval`) is Ventura-era, relevant for
  the pill item under Tahoe's Control-Center-managed bar
  ([V](https://developer.apple.com/documentation/appkit/nsstatusitem/behavior-swift.struct)).

Design consequence: every M11 position option (Auto / Straddle / Left) has
a real measurement source per version — 26–27.1 per-app AX + layer-25,
27.2+ MenuBarAgent chain, AXMenuBar left run everywhere. System Live
Activity occupancy of the cutout (27.3+) remains [U] until Xcode 27.3.

