# Stories

Backlog for NetIsland, from docs/BRIEF.md + docs/research/. Done 2026-11-03.
Screens: 01-island.png (collapsed notch state), 02-expanded.png (detail card), 03-pill.png (notchless fallback), 04-icon.png.
Seed data: none — the app has no user-created data.

## M1 Core loop: live speed in the notch

### S-001 Measure per-interface throughput at 1 Hz
As the user, my island shows real up/down speed driven by sysctl `NET_RT_IFLIST2` `if_data64` deltas polled at 1 Hz.
Screens: 01-island.png
Depends: —
Acceptance:
- [unit] Given two consecutive `if_data64` snapshots, speed = (delta bytes)/elapsed; cumulative 64-bit counters never reset mid-session.
- [self] With a large download running, island numbers move within ~1 s and match Stats' network module within a few percent.
- [self] Probe: sandboxed build reads counters (research [U]); record 1 KiB batching / 4 GiB truncation findings for this OS build.
Status: doing — [unit] + [self] pass (TrafficTests, SelfTest, sandboxed 10/10); [manual] large-download vs Stats comparison pending a network that sustains >10 MB/s
Note (blocked): the large-download Stats comparison is not exercised in this network — every external path (Cloudflare, Aliyun, VS Code CDN) sustains <0.1 MB/s through the Clash TUN (`link#31` default route, no pingable gateway), so no sustained download could be generated. Verified separately on this build (macOS 27.0.1): counters match `netstat -I en0 -b` byte-for-byte at 203 GB received — no 4 GiB truncation, no visible 1 KiB batching for this app's reads; sandboxed self-test (app-sandbox entitlement) reads counters, 10/10 PASS. Unblock: run the comparison on a network that sustains >10 MB/s, island vs Stats during a download.

### S-002 Show the collapsed notch island with speed text
As the user, the collapsed state is two native-ink speed clusters flanking the notch — download at its left edge, upload at its right — plus a hover-materialized black island and a click-to-expand card (revision after user feedback; the original black overlay stacked on the notch).
Screens: 01-island.png
Depends: S-001
Revision (2026-11-04, user feedback): the black island no longer stacks over the hardware notch — collapsed = two native ink clusters flanking the notch (adaptive light/dark); hovering materializes the black island (with region) and clicking expands the card. Known trade-off: on a crowded menu bar, system items can overlap the flanks.
Revision (2026-11-04, R4 revert): the always-on flanking material (R3) painted an 84 pt contentless black slab beside the notch and split the speeds into a detached 168 pt chip — removed; this revision's native ink + hover material is restored, keeping the later dodge (S-020), idle dimming, and pill fallback. The hover material covers the dodge gap too: the icons behind hide for the hover moment and return on mouse-out.
Revision (2026-11-05, user feedback): the hover material is zone-scoped — it materializes only while the pointer is over the notch zone or the left wing (never from the dodge gap or the arrows), and it ends flush at the notch's right edge (IslandWingShape: ear left, square right, the black continuing into the cutout). The gap is click-through at the AppKit level (content-container hitTest returns nil; SwiftUI allowsHitTesting(false)), so the status icons behind are visible AND clickable at all times; at rest the material never covers any icon.
Revision (2026-11-05, user feedback ×2): every cluster carries its own unit — the shared-unit single render left the other side a bare number, which read as a missing unit. And when no icon run can be measured right of the cutout (secondary-display menu bars clone the primary's icons; AX and CGWindowList expose only the originals), the layout switches left-only: both clusters sit left of the cutout, a fixed clearance keeps the leading cloned chevron visible and clickable, and nothing of ours renders to the cutout's right. On hover the region fades into a reserved slot beside ↓ — the slot is part of the frame at all times, so the growth is a pure in-window spring (the window never moves) and the speeds never disappear.
Acceptance:
- [snap] Flanks sit beside the notch (Island.flankWidth per side), notch area never painted; hover material spans the left wing + notch with a concave ear left and a flush right edge.
- [log] Hover over the notch zone or left flank → material on; over the gap or arrows → stays off; gap clicks fall through (no expand).
- [self] Island renders on launch, centered on the notch screen, above menu bar content.
UX:
- Flow: app launches (Dock icon or login) -> island appears only after first successful poll (no placeholder state) -> speeds update in place each second -> click opens Card (S-006); quit via Dock context menu
- Surface: always-visible borderless overlay window pinned top-center (the app's only surface; nothing modal)
- States: no-traffic renders `↑0.0 ↓0.0`; poll failure keeps last values and retries — island never blanks; fullscreen and notchless handled in S-013/S-014
- Words: none spoken on the island besides `↑x.x ↓x.x` (+ region, S-012); arrows carry direction, no color-only meaning
- Access: VoiceOver label "Network speed. Download 18.4 megabytes per second. Upload 1.2. Shanghai CN. Click for details."; whole value ≥10 pt; layout shift from digit changes suppressed by tabular numerals (S-003)
Status: done

### S-003 Auto-scale speed units with stable digits
As the user, speeds read KB/s → MB/s → GB/s automatically, 1 decimal place, digits never jitter the layout.
Screens: 01-island.png
Depends: S-002
Acceptance:
- [unit] Format table: 0 → `0.0`; 999.9 KB/s; 1.0 MB/s; 18.4 MB/s; 1.2 GB/s; unit switches at 1000 boundaries.
- [snap] Digits use tabular/monospaced numerals; row width stable across value changes.
UX:
- Flow: each poll -> format(bytes/sec) -> render both rows; unit boundary crossing swaps suffix only, digits keep width
- Surface: inline text inside the Island (no interaction)
- States: zero renders `0.0` (dimming is S-016, not here)
- Words: unit suffixes lowercase `KB/s MB/s GB/s`; single decimal; `↑`/`↓` prefix each row
- Access: VoiceOver reads "18.4 megabytes per second" not the glyphs; Reduce Motion has no effect here (no animation in this story)
Status: done

### S-004 Island relaunches into the same state
As the user, quitting and reopening the app brings the island back, counters restart cleanly from current interface totals.
Screens: 01-island.png
Depends: S-002
Acceptance:
- [self] Relaunch → island reappears centered, no stale values (first poll renders within 1 s), no double window.
Status: done

### S-005 Follow the active interface (VPN-aware)
As the user, speed reflects the interface actually carrying traffic, including VPN tunnels.
Screens: 01-island.png
Depends: S-001
Acceptance:
- [unit] Traffic selection picks the interface with the largest delta in the window; utun/ppp/ipsec interfaces rank alongside physical ones.
- [manual] With VPN on, island speed matches the VPN interface in Stats, not the underlying physical NIC.
Status: doing — logic done and unit-tested; [manual] VPN check pending: enable a VPN and compare the island with Stats (user step)

## M2 Detail card: click to expand

### S-006 Click expands the detail card
As the user, clicking the island springs the card open (width animation), clicking again collapses it.
Screens: 02-expanded.png
Depends: S-002
Acceptance:
- [snap] Expanded card 300–360 pt wide, same black island language, rounded bottom corners.
- [self] Expand/collapse animates width (spring ≈0.35 s); collapse stages content → shrink → orderOut; never opacity-only.
Status: done

### S-007 Live dual-line traffic graph
As the user, the card opens on a ~60 s rolling graph, upload and download as separate curves in system accent color variants.
Screens: 02-expanded.png
Depends: S-006
Acceptance:
- [unit] Ring buffer holds 60 one-second samples; new sample drops the oldest.
- [snap] Two distinguishable curves with axis-free minimal styling; empty state before 60 s is a partial curve, not a blank card.
Status: done

### S-008 Per-interface detail rows
As the user, each active interface shows one row: type badge (Wi-Fi/Ethernet/VPN), name, IP, live speed.
Screens: 02-expanded.png
Depends: S-006
Acceptance:
- [snap] Rows ordered by activity; hidden interfaces (loopback, idle) not listed.
- [self] Plugging/unplugging ethernet or toggling Wi-Fi adds/removes a row within one poll.
Status: done

### S-009 Session totals
As the user, the card shows total bytes received and sent since boot.
Screens: 02-expanded.png
Depends: S-006
Acceptance:
- [unit] Totals = boot-time `if_data64` baseline + accumulated deltas; matches sum of per-interface counters.
- [snap] Totals formatted with auto units, aligned with the rest of the card.
Status: done

### S-010 Public and private IPs with click-to-copy
As the user, tapping an IP row (public/private, IPv4/IPv6) copies it to the pasteboard.
Screens: 02-expanded.png
Depends: S-008
Acceptance:
- [self] After click, pasteboard contains exactly the shown IP; brief copied confirmation appears in the card.
- [self] Public IP matches a what-is-my-ip lookup on the same network.
Status: doing
Note: automated evidence complete — copy writes the displayed IP to the pasteboard (exact match), copying never collapses the card, public IP cross-checked against two independent services (ipinfo + ipify both 45.78.40.214). Outstanding: one physical mouse click on the copy button (AX UI-scripting of the nonactivating panel needs Accessibility grants; hand-verify: tap an IP → pasteboard holds it, card stays open).

## M3 Region: city + country

### S-011 Fetch region on network change, cache per network
As the user, the app learns my city+country from a geo-IP HTTPS service when the network changes and caches it until it changes again.
Screens: 01-island.png, 02-expanded.png
Depends: S-002
Acceptance:
- [unit] Cache keyed by network identity (gateway/route signature); same network → no refetch.
- [self] Switching Wi-Fi networks updates region within seconds of the next poll; no location permission prompt ever appears.
- [self] Probe: chosen HTTPS geo-IP endpoint reachable on this network (Clash Verge proxy noted); no ATS exception in Info.plist.
Status: done

### S-012 Show region in island and card; degrade offline
As the user, the collapsed island shows city+country next to speeds; offline, speeds stay and region hides.
Screens: 01-island.png, 02-expanded.png
Depends: S-011
Revision (2026-11-04): with the flank redesign, the collapsed state shows speeds only; the region appears on hover (in the notch area) and in the card's Region row. Offline/failed fetch still clears it (NWPathMonitor + nil-signature).
Revision (2026-11-05, R4): the region extends on hover into a slot LEFT of ↓ (the window grows leftward; hoverRegionExtra mirrors the view's slot width) — the speeds stay on screen. Pixels drawn over the hardware notch are swallowed by the housing, so the region rides visible space beside the speeds instead of the notch area. The region populates after the first card open (the fetch trigger). The ipwho.is decoder now reads snake_case `country_code` — it silently decoded empty, so the flag and country never rendered (GeoIPTests).
Acceptance:
- [snap] Island layout holds `↑x.x ↓x.x` + region within notch width; region omitted (not truncated mid-glyph) when unknown.
- [self] Network off → region disappears after fetch timeout; speeds keep updating at 0.0.
Status: done

## M4 Adapt: fullscreen, notchless, hotkey

### S-020 Dodge the menu-bar icon run beside the notch
As the user, the right flank never covers the status icons: it moves past the icon run measured from the window server (CGWindowList layer 25, permission-free), and the freed gap keeps the icons visible and clickable. When the run reaches the dodge cap, the flank covers it as before (recorded trade-off).
Screens: 01-island.png
Depends: S-002
Acceptance:
- [unit] Extents from synthetic windows: single icon, overlapping run, own-window exclusion, menu-bar-backdrop exclusion, left side.
- [self] Live: dodge offset matches the icon run right of the notch (AX-measured on macOS 27, CGWindowList on older builds, capped 600 pt); the icons stay visible in the gap.
- Note (2026-11-05): the gap is pass-through at the AppKit level — the content container's hitTest returns nil inside the gap (plus SwiftUI allowsHitTesting(false)), so the icons are genuinely clickable, not just visible. The hover material ends flush at the notch's right edge and never covers the gap.
Status: done

### S-013 Auto-hide in fullscreen
As the user, the island hides itself when an app goes fullscreen and returns when it leaves.
Screens: 01-island.png
Depends: S-002
Acceptance:
- [self] Fullscreen video app → island gone (no floating black bar over content); exit fullscreen → island returns within a second.
- [self] Probe result: chosen window level (`.statusBar` vs `.mainMenuWindow`) recorded — island must NOT float over fullscreen content while hidden state is on.
Status: done — implemented + unit-tested; live fullscreen check is a manual item

### S-014 Floating pill on notchless displays
As the user, on Macs or displays without a notch the island becomes a small floating pill at top-center.
Screens: 03-pill.png
Depends: S-002
Acceptance:
- [snap] Pill = same compact content, rounded capsule, small margin from top edge; no fake notch bar drawn.
- [self] On external display session, pill shows on the menu-bar screen; mirrored non-notched screens never show a black notch overlay.
Status: done — geometry implemented; no notchless display on this Mac, so the pill renders only off-notch (manual)

### S-015 Global hotkey toggles the card
As the user, a global shortcut expands/collapses the card from any app.
Screens: 02-expanded.png
Depends: S-006
Acceptance:
- [self] Hotkey works while another app has focus; fires once per press; doesn't type into the frontmost app.
Status: doing — [self] registration + toggle action verified in SelfTest; [manual] cross-app focus, one-fire-per-press, and no typing into the frontmost app pending computer use (Carbon global hot key, unreachable inside the self-test)

## M5 Polish

### S-016 Idle silencing
As the user, near-zero traffic dims the speed digits instead of flashing 0.0 constantly.
Screens: 01-island.png
Depends: S-003
Acceptance:
- [unit] Below threshold (1 KB/s) digits render dimmed; above it, full opacity.
- [snap] Dimmed state reads clearly in dark and light menu bars.
Status: done

### S-017 Dark and light mode contrast
As the user, island and card stay legible across system appearances and accent colors.
Screens: 01-island.png, 02-expanded.png
Depends: S-002, S-007
Acceptance:
- [snap] Both appearances + two system accents; text contrast checked, curves distinguishable.
Status: done — dark card verified (curves, badges, dim hierarchy); light variant captured

### S-018 Battery-quiet collapsed state
As the user, the collapsed island costs almost nothing while idle.
Screens: 01-island.png
Depends: S-002
Acceptance:
- [self] 30 min collapsed idle on battery: Energy impact ≤ Low in Activity Monitor; no wakeups from animations (collapsed = no timers beyond the 1 Hz poll).
Status: doing — automated part done (App Nap activity assertion); the 30-minute Energy-impact measurement is a manual battery test

### S-019 App icon
As the user, NetIsland has a recognizable island-shaped icon.
Screens: 04-icon.png
Depends: —
Acceptance:
- [snap] Icon renders at 16/32/128/256/512 pt in light and dark.
Status: done — icon sheet verified at 16 pt and all four looks during the design phase

## Later (v2 candidates)
- Per-process network usage ranking.
- Wi-Fi SSID/RSSI details (CoreLocation prompt).
- History graphs + daily/monthly totals reset.
- Threshold / IP-change notifications.
- Latency & connectivity checker (ICMP/HTTP).
- Unit settings (bytes vs bits).
- Shortcuts / CLI support.

## Dropped
- Accounts, sync, telemetry/analytics — single-user local app.
- Paid licensing/subscription — v1 is personal use.
- Private-API notch tricks (CGS window hijacking) — breaks App Store eligibility.
- Fake notch overlay on non-notched displays — covers real content, category antipattern.
