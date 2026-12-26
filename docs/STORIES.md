# Stories

Backlog for NetIsland, from docs/BRIEF.md + docs/research/. Done 2026-11-03.
Last audited 2026-11-06: every `done` line below cites its evidence, and every
open acceptance line is a named check under "Manual checks" at the bottom.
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
Status: done — [unit] TrafficTests + [self] counters pass; sandboxed read PASS (docs/research/platform.md); [manual] large-download vs Stats blocked: this network sustains <0.1 MB/s
Note (blocked): the large-download Stats comparison is not exercised in this network — every external path (Cloudflare, Aliyun, VS Code CDN) sustains <0.1 MB/s through the Clash TUN (`link#31` default route, no pingable gateway), so no sustained download could be generated. Verified separately on this build (macOS 27.0.1): counters match `netstat -I en0 -b` byte-for-byte at 203 GB received — no 4 GiB truncation, no visible 1 KiB batching for this app's reads; sandboxed self-test (app-sandbox entitlement) reads counters, 10/10 PASS. Unblock: run the comparison on a network that sustains >10 MB/s, island vs Stats during a download.

### S-002 Show the collapsed notch island with speed text
As the user, the collapsed state is two native-ink speed clusters flanking the notch — download at its left edge, upload at its right — plus a hover-materialized black island and a click-to-expand card (revision after user feedback; the original black overlay stacked on the notch).
Screens: 01-island.png
Depends: S-001
Revision (2026-11-04, user feedback): the black island no longer stacks over the hardware notch — collapsed = two native ink clusters flanking the notch (adaptive light/dark); hovering materializes the black island (with region) and clicking expands the card. Known trade-off: on a crowded menu bar, system items can overlap the flanks.
Revision (2026-11-04, R4 revert): the always-on flanking material (R3) painted an 84 pt contentless black slab beside the notch and split the speeds into a detached 168 pt chip — removed; this revision's native ink + hover material is restored, keeping the later dodge (S-020), idle dimming, and pill fallback. The hover material covers the dodge gap too: the icons behind hide for the hover moment and return on mouse-out.
Revision (2026-11-05, user feedback): the hover material is zone-scoped — it materializes only while the pointer is over the notch zone or the left wing (never from the dodge gap or the arrows), and it ends flush at the notch's right edge (IslandWingShape: ear left, square right, the black continuing into the cutout). The gap is click-through at the AppKit level (content-container hitTest returns nil; SwiftUI allowsHitTesting(false)), so the status icons behind are visible AND clickable at all times; at rest the material never covers any icon.
Revision (2026-11-05, user feedback ×2): every cluster carries its own unit — the shared-unit single render left the other side a bare number, which read as a missing unit. And when no icon run can be measured right of the cutout (secondary-display menu bars clone the primary's icons; AX and CGWindowList expose only the originals), the layout switches left-only: both clusters sit left of the cutout, a fixed clearance keeps the leading cloned chevron visible and clickable, and nothing of ours renders to the cutout's right. On hover the region fades into a reserved slot beside ↓ — the slot is part of the frame at all times, so the growth is a pure in-window spring (the window never moves) and the speeds never disappear.
Revision (2026-11-15, user feedback): the arrow, value and unit each sit in a FIXED-width field (12/36/28 pt, mirrored around the notch — ↓ pins its right edge, ↑ its left), so a longer number grows OUTWARD from the notch-side anchor instead of sliding the cluster; SpeedFormat's ≤ "999.9" invariant means the fields never clip. The card headline anchors download at the leading edge and upload at the trailing edge for the same reason.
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
Status: done — collapsed readout + click-to-expand verified (island.png, SelfTest); [manual] hover wing/zone behaviour and the two-sided flanking layout (27.2 defaults to left-only — see Note)
Note (2026-11-06 audit): the [snap] and [log] lines describe the TWO-SIDED flanking layout. On macOS 27.2 the app defaults to left-only (both clusters left of the cutout) because the status-icon run cannot be measured reliably — see S-020 and commit 0c2bee4. Neither the hover material nor the gap pass-through has a snapshot/log assertion on this OS; both are named manual checks. The collapsed native-ink readout itself is verified by /tmp/NetIsland-shots/island.png.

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
Status: done — [unit] SpeedFormatTests (5 cases) + [self] format table + [snap] monospaced digits in island.png

### S-004 Island relaunches into the same state
As the user, quitting and reopening the app brings the island back, counters restart cleanly from current interface totals.
Screens: 01-island.png
Depends: S-002
Acceptance:
- [self] Relaunch → island reappears centered, no stale values (first poll renders within 1 s), no double window.
Status: done — [self] "island panel exists" after every cold launch (tools/selftest.sh kills then relaunches); [manual] repeated relaunch shows no duplicate window

### S-005 Follow the active interface (VPN-aware)
As the user, speed reflects the interface actually carrying traffic, including VPN tunnels.
Screens: 01-island.png
Depends: S-001
Acceptance:
- [unit] Traffic selection picks the interface with the largest delta in the window; utun/ppp/ipsec interfaces rank alongside physical ones.
- [manual] With VPN on, island speed matches the VPN interface in Stats, not the underlying physical NIC.
Status: done — [unit] TrafficTests selection cases + [self] "background tunnel does not hijack a busier physical NIC" / "real VPN session still prefers the tunnel"; [manual] VPN-on comparison with Stats (user step)
Note (2026-11-06 live probe): the "a moving tunnel always wins" rule mis-selects on real traffic. `NET_RT_IFLIST2` counters update in 1 KiB batches and macOS keeps background utun interfaces alive with small heartbeats, so any tunnel just over the 1024 B/s floor wins unconditionally even when en0 is far busier. Eight 1 Hz samples on this Mac:
  `#1 en0=292864 vs utun6=7168 → ACTIVE=utun6`
  `#4 en0= 73728 vs utun6=7168 → ACTIVE=utun6`
  `#7 en0= 58368 vs utun6=8192 → ACTIVE=utun6`
This is why the island can read `↓1.0 KB/s ↑0.0 KB/s` while other menu-bar widgets show `79.5K/s` / `132 KB/s` — those are the physical interface. Not a counter-reading error (FIXLOG: matches netstat byte-for-byte), and not a unit error (1000- vs 1024-based units differ by 2.4%, not 100x). Resolved 2026-11-06 by S-024.

## M2 Detail card: click to expand

### S-006 Click expands the detail card
As the user, clicking the island springs the card open (width animation), clicking again collapses it.
Screens: 02-expanded.png
Depends: S-002
Acceptance:
- [snap] Expanded card 300–360 pt wide, same black island language, rounded bottom corners.
- [self] Expand/collapse animates width (spring ≈0.35 s); collapse stages content → shrink → orderOut; never opacity-only.
Status: done — [snap] card-light/dark.png + [self] expand/collapse via the hotkey action; [manual] spring feel and staged collapse are not asserted in a test

### S-007 Live dual-line traffic graph
As the user, the card opens on a ~60 s rolling graph, upload and download as separate curves in system accent color variants.
Screens: 02-expanded.png
Depends: S-006
Acceptance:
- [self] The graph buffer holds one ring of samples; a new sample drops the oldest. The graphs read its newest 60.
- [snap] Two distinguishable curves with axis-free minimal styling; empty state before 60 s is a partial curve, not a blank card.
- [self] Axis ceiling is sticky: quantized to 1/2/5×10ᵏ steps, rises instantly on a burst, decays only after 15 s with the window at ≤ ¼ of it — spiky KB↔MB traffic never rescales the curve per second. The card's conveyor slides the frozen path left by the elapsed fraction of the current second (Reduce Motion: per-second steps).
- [self] The capsule panel's strip is a rigid conveyor too: each sample keeps one ring slot (count mod 73), so the system's per-push shape morph only slides segments left by the push's step, one slot per second; peaks never rise or fall in place.
Status: done — [self] "graph history caps at the ring size", "graph ring files each sample under its own slot", "graph axis ceiling quantizes" + [snap] two seeded curves in card-*.png; rigid conveyor in the card and the capsule panel: newest sample enters at the right edge, peaks ride left with time (2026-12-25, user request — no per-redraw morph)

### S-008 Per-interface detail rows
As the user, each active interface shows one row: type badge (Wi-Fi/Ethernet/VPN), name, IP, live speed.
Screens: 02-expanded.png
Depends: S-006
Acceptance:
- [snap] Rows ordered by activity; hidden interfaces (loopback, idle) not listed.
- [self] Plugging/unplugging ethernet or toggling Wi-Fi adds/removes a row within one poll.
Status: done — [self] row order, stability through idle, row cap, address resolution; [manual] plug/unplug ethernet or toggle Wi-Fi adds/removes a row within one poll

### S-009 Session totals
As the user, the card shows total bytes received and sent since boot.
Screens: 02-expanded.png
Depends: S-006
Acceptance:
- [unit] Totals = boot-time `if_data64` baseline + accumulated deltas; matches sum of per-interface counters.
- [snap] Totals formatted with auto units, aligned with the rest of the card.
Status: done — [self] "totals sum cumulative bytes" + [snap] "Since boot" row in card-*.png

### S-010 Public and private IPs with click-to-copy
As the user, tapping an IP row (public/private, IPv4/IPv6) copies it to the pasteboard.
Screens: 02-expanded.png
Depends: S-008
Acceptance:
- [self] After click, pasteboard contains exactly the shown IP; brief copied confirmation appears in the card.
- [self] Public IP matches a what-is-my-ip lookup on the same network.
Status: done — [self] copy→pasteboard exact match, card stays open, public IP cross-checked against ipinfo + ipify (45.78.40.214); [manual] one physical click on the copy button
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
Status: done — [unit] GeoIPTests + [self] cache hit/miss/no-network/offline/recovery + endpoint reachability; [manual] live Wi-Fi switch refreshes region with no Location Services prompt

### S-012 Show region in island and card; degrade offline
As the user, the collapsed island shows city+country next to speeds; offline, speeds stay and region hides.
Screens: 01-island.png, 02-expanded.png
Depends: S-011
Revision (2026-11-04): with the flank redesign, the collapsed state shows speeds only; the region appears on hover (in the notch area) and in the card's Region row. Offline/failed fetch still clears it (NWPathMonitor + nil-signature).
Revision (2026-11-05, R4): the region extends on hover into a slot LEFT of ↓ (the window grows leftward; hoverRegionExtra mirrors the view's slot width) — the speeds stay on screen. Pixels drawn over the hardware notch are swallowed by the housing, so the region rides visible space beside the speeds instead of the notch area. The region populates after the first card open (the fetch trigger). The ipwho.is decoder now reads snake_case `country_code` — it silently decoded empty, so the flag and country never rendered (GeoIPTests).
Acceptance:
- [snap] Island layout holds `↑x.x ↓x.x` + region within notch width; region omitted (not truncated mid-glyph) when unknown.
- [self] Network off → region disappears after fetch timeout; speeds keep updating at 0.0.
Status: done — [self] "no network clears the region" / "offline clears the region despite unchanged signature" / recovery + [snap] Region row in card-*.png; [manual] hover slot rendering (same gap as S-002)

## M4 Adapt: fullscreen, notchless, hotkey

### S-020 Dodge the menu-bar icon run beside the notch
As the user, the right flank never covers the status icons: it moves past the icon run measured from the window server (CGWindowList layer 25, permission-free), and the freed gap keeps the icons visible and clickable. When the run reaches the dodge cap, the flank covers it as before (recorded trade-off).
Screens: 01-island.png
Depends: S-002
Acceptance:
- [unit] Extents from synthetic windows: single icon, overlapping run, own-window exclusion, menu-bar-backdrop exclusion, left side.
- [self] Live: dodge offset matches the icon run right of the notch (AX-measured on macOS 27, CGWindowList on older builds, capped 600 pt); the icons stay visible in the gap.
- Note (2026-11-05): the gap is pass-through at the AppKit level — the content container's hitTest returns nil inside the gap (plus SwiftUI allowsHitTesting(false)), so the icons are genuinely clickable, not just visible. The hover material ends flush at the notch's right edge and never covers the gap.
Status: done — [unit] MenuDodgeTests (7 cases) + [self] "left-only frame stays left of the cutout"; [manual] live dodge past a measured icon run is unexercised on 27.2 (see Note)
Note (2026-11-06 audit): [unit] covers the extents math and the left-only fallback is verified by the self-test guard. The [self] "live dodge offset matches the icon run" line was NOT exercised on 27.2 while Accessibility was ungranted — per-app AX reads returned nothing, so refreshDodge kept left-only engaged. Once the grant became durable (stable signing identity), those reads DID return frames and live dodge activated — exposing a drift that S-030 fixed by capping the displacement. A compact run now dodges; a long run falls back to left-only. Re-test the gap's clickability on an OS/build with reliable icon measurement.

### S-013 Auto-hide in fullscreen
As the user, the island hides itself when an app goes fullscreen and returns when it leaves.
Screens: 01-island.png
Depends: S-002
Acceptance:
- [self] Fullscreen video app → island gone (no floating black bar over content); exit fullscreen → island returns within a second.
- [self] Probe result: chosen window level (`.statusBar` vs `.mainMenuWindow`) recorded — island must NOT float over fullscreen content while hidden state is on.
Status: done — [unit] FullscreenTests (5 cases) + window-level probe recorded in docs/research/platform.md; [manual] fullscreen video app hides then restores the island

### S-014 Floating pill on notchless displays
As the user, on Macs or displays without a notch the island becomes a small floating pill at top-center.
Screens: 03-pill.png
Depends: S-002
Acceptance:
- [snap] Pill = same compact content, rounded capsule, small margin from top edge; no fake notch bar drawn.
- [self] On external display session, pill shows on the menu-bar screen; mirrored non-notched screens never show a black notch overlay.
Status: done — pill geometry implemented and reachable via Settings > Display (S-025); [manual] visual check of the capsule on the external display remains

### S-015 Global hotkey toggles the card
As the user, a global shortcut expands/collapses the card from any app.
Screens: 02-expanded.png
Depends: S-006
Acceptance:
- [self] Hotkey works while another app has focus; fires once per press; doesn't type into the frontmost app.
Status: done — [self] registration + toggle action verified in SelfTest; [manual] cross-app focus, one-fire-per-press, and no typing into the frontmost app pending computer use (Carbon global hot key, unreachable inside the self-test)

## M5 Polish

### S-016 Idle silencing
As the user, near-zero traffic dims the speed digits instead of flashing 0.0 constantly.
Screens: 01-island.png
Depends: S-003
Acceptance:
- [unit] Below threshold (1 KB/s) digits render dimmed; above it, full opacity.
- [snap] Dimmed state reads clearly in dark and light menu bars.
Status: done — [self] idle-flag transitions + dimming logic in IslandView (isIdle); [manual] dimmed digits' legibility in light and dark menu bars on a quiet network

### S-017 Dark and light mode contrast
As the user, island and card stay legible across system appearances and accent colors.
Screens: 01-island.png, 02-expanded.png
Depends: S-002, S-007
Acceptance:
- [snap] Both appearances + two system accents; text contrast checked, curves distinguishable.
Status: done — [snap] card-light/dark.png + settings-light/dark.png; [manual] second system accent (APP_ACCENT=<id>) not captured

### S-018 Battery-quiet collapsed state
As the user, the collapsed island costs almost nothing while idle.
Screens: 01-island.png
Depends: S-002
Acceptance:
- [self] 30 min collapsed idle on battery: Energy impact ≤ Low in Activity Monitor; no wakeups from animations (collapsed = no timers beyond the 1 Hz poll).
Status: done — [self] smoke step exercises the 1 Hz sampler + App Nap activity assertion; [manual] 30-minute Energy-impact measurement on battery

### S-019 App icon
As the user, NetIsland has a recognizable island-shaped icon.
Screens: 04-icon.png
Depends: —
Acceptance:
- [snap] Icon renders at 16/32/128/256/512 pt in light and dark.
Status: done — icon sheet verified at 16 pt and all four looks during the design phase; [manual] 32/128/256/512 pt re-check

## M6 Richer detail card (reference screenshot, 2026-11-06)

Reference: a network detail panel screenshotted on this Mac. It leads with big
headline speeds and groups data under 负载历史 / 连接历史 / 接口 / 地址 /
高占用进程: per-direction totals, a peak-labelled graph, MAC, SSID+RSSI,
latency/Jitter, public IPv6, a connection-history heatmap, and a per-process
ranking.

The BRIEF's "Not in version one" list already excludes per-process ranking,
SSID/RSSI (CoreLocation prompt), daily/monthly history, and latency checks.
S-021/S-022 stay inside v1: no new permission, and no data source beyond what
the sampler already reads. S-023 is a scope decision for the user, not a code
task.

### S-021 Present the data we already have, more fully
As the user, the card leads with big headline ↓/↑ speeds and groups its content, so one glance tells me the numbers.
Screens: 02-expanded.png
Depends: S-006
Acceptance:
- [snap] Headline ↓/↑ values at ≥28 pt with `Download` / `Upload` labels, in the Card's black-surface language.
- [snap] Curve shows a `Peak` label (e.g. `1.0 MB/s`) instead of an unlabelled chart.
- [snap] Totals split into two rows (`Total Download` / `Total Upload`) replacing the single "Since boot" line.
- [snap] Section headers (`Speed`, `Interfaces`, `Addresses`) separate the blocks; no new data source, no new permission.
- [snap] Connection (`Connected` / `Disconnected`) from NWPathMonitor shown in the Interfaces section, as words not color.
- [a11y] Section headers carry `.isHeader`; headline and Curve have spoken labels; VoiceOver reads the same words as the screen.
UX:
- Flow: Click Island / ⌥⌘N / VoiceOver AXPress → Card expands → headline Download/Upload → Speed (Curve + Peak) → Interfaces (rows, Connection, Totals) → Addresses (Public, Region) → click anywhere or ⌥⌘N collapses. Every step's way back is the collapse; Escape is not wired (S-006).
- Surface: inline inside the existing Card. No new window, sheet, popover or inspector — the Card is already the app's only detail surface (table row "changes one value on something already on screen → Inline"; lighter is better).
- States: first open without a region → Region row omitted; Public IP shows `…` while loading and `—` on failure; Peak with no samples reads `0.0 KB/s`; Connection reads `Connected` / `Disconnected`; copy feedback stays `Copied`; interface rows already cap at 8. All are existing behaviours, no new error strings.
- Words: English throughout. docs/GLOSSARY.md fixes UI copy as English (macOS convention); the reference's Chinese labels belong to another app. Title-case section headers `Speed`, `Interfaces`, `Addresses`; labels `Download`, `Upload`, `Peak: 1.0 MB/s`, `Total Download`, `Total Upload`, `Connected`, `Disconnected`; unchanged `Public`, `IPv4`, `Region`, `60 s`, `Copied`. Never "History" (Totals' forbidden alias) or "Offline" (Idle's forbidden alias).
- Hover: no new icon-only controls. The existing copy buttons keep `.help("Copy <value>")`; Peak, Connection and section headers are labels, not controls, so they get no tooltip.
- Access: section headers get `.accessibilityAddTraits(.isHeader)`; headline numbers get spoken labels ("Download 210 kilobytes per second"), not glyphs; the Curve gets a one-line summary as its label; Connection uses words, never color alone; all text ≥10 pt (headline ≥28 pt); Reduce Motion already gates the numeric roll. Verify keyboard-only, VoiceOver and Accessibility Inspector after implementation.
Status: done — [snap] card-light/dark.png show the headline, three sections, Peak, split Totals and Connection; [unit] 30/30 + [self] 37/37; grid-lint PASS; [manual] keyboard-only / VoiceOver / Accessibility Inspector audit remains
Note: zero new data sources — model.download/upload, history, totalsIn/totalsOut, networkSatisfied all exist (`peakSpeed` is derived from history; `networkSatisfied` became observable so the Card can show it). `Island.cardHeight` grew 340 → 468 to fit the new blocks (S-021 + S-022); `expandedFrame` and the snapshot region both read that token. Cheapest path to "more meaningful data"; did this one first.

### S-022 Add locally readable interface/address data
As the user, the card shows the active Interface's MAC Address and any public IPv6 Address alongside the existing IP rows.
Screens: 02-expanded.png
Depends: S-008
Acceptance:
- [unit] MAC formatter groups six octets with colons, lowercase.
- [self] MAC Address for the active Interface matches the chosen source (see Note).
- [self] A public IPv6 Address, when present, is a valid literal and round-trips through click-to-copy.
- [snap] Long IPv6 truncates in the middle; copying still yields the full value.
- [snap] With no public IPv6 the row is omitted entirely — no dash, no placeholder.
Status: done — [snap] card-light/dark.png show MAC Address + IPv6 with middle truncation; [unit] 33/33 + [self] 39/39; grid-lint PASS; [manual] verify the IPv6 row on a network with a real global-unicast v6
Note (live probe 2026-11-06): two surprises on this Mac.
  1. There is NO global-unicast IPv6 right now: `Traffic.addresses()` gives
     en0 `192.168.149.153` + `fe80::…` only; the only non-link-local v6 is
     lo0's `::1`. The reference screenshot's `2409:8a1e:…` was from an
     earlier network. The IPv6 row must degrade by omission and cannot be
     snapshot-verified on this machine — it needs the named manual check.
  2. Three different "MACs" exist: `getifaddrs` AF_LINK →
     `02:00:00:00:00:00` (placeholder), `ifconfig en0` →
     `92:94:ef:7a:1b:0d` (current/private Wi-Fi address), and
     `networksetup -getmacaddress en0` → `f4:d4:88:5f:4a:7c` (hardware
     address, which is exactly what the reference screenshot shows). Swift
     cannot see `SCNetworkInterfaceCopyMACAddress`, so the realistic sources
     are `ifconfig` (current) or `networksetup`/IOKit (hardware). Which one
     is "the MAC Address" was a product decision, now settled below.
  3. Resolved 2026-11-06: the person chose the HARDWARE address
     (`f4:d4:88:5f:4a:7c`), matching the reference screenshot. An IOKit
     probe (`IOEthernetInterface` → parent `IOMACAddress`) returns exactly
     that value plus a MAC for every interface, with no shell, no permission
     and no Swift-visibility problems. Use it; the `getifaddrs` AF_LINK
     placeholder is rejected.
UX:
- Flow: unchanged from S-021 — Click Island / ⌥⌘N → Card expands → Addresses section → MAC Address row → IPv6 row → click a value copies it → click anywhere collapses.
- Surface: two inline rows in the existing Addresses section of the Card; no new surface, no permission prompt.
- States: no MAC Address for an Interface → row omitted; no global-unicast IPv6 → row omitted (never a dash); long IPv6 truncates in the middle with the full value in its tooltip; copy feedback stays `Copied`.
- Words: English, matching GLOSSARY. Labels `MAC Address` and `IPv6`; values are the raw address, no code words. Reuse `Address`, `Interface`, `Public`, `Copied`; do not invent "Physical Address" or "Hardware Address" before the source decision is made.
- Hover: both values use the existing copy button with `.help("Copy <value>")`; the full IPv6 lives in that button's tooltip.
- Access: rows are combined elements with spoken labels ("MAC Address 92:94:ef:7a:1b:0d", "IPv6 2409:8a1e:…"); no color-only meaning; ≥10 pt; verify keyboard-only, VoiceOver and Accessibility Inspector after implementation.

### S-023 Decide the version-one scope for the reference's extra data
As the user, I decide which of the reference panel's extra readings belong in version one, so the BRIEF's boundary stays explicit instead of drifting.
Screens: 02-expanded.png
Depends: S-021
Acceptance:
- [manual] The decision is recorded here: which (if any) of latency/Jitter, SSID/RSSI, connection history and per-process ranking move into v1.
- [manual] docs/BRIEF.md § Not in version one is updated to match, so the brief and the backlog do not disagree.
Status: done — 2026-11-06 decision: all four stay in v2; docs/BRIEF.md reviewed and its boundary left unchanged
Note (probe 2026-11-06, this Mac): all four readings are technically reachable; the blockers are scope, permission and architecture, **not the OS version**. macOS 27.3 only changes the system Live Activity surface — it supplies none of these readings. The "wait for 27.3" reasoning belongs to the multi-display overlap (S-025), not here.

| Reading | Source | Permission | Cost | Fit with v1 | 27.3? |
| --- | --- | --- | --- | --- | --- |
| Latency / Jitter | ICMP `ping 223.5.5.5` → 164 ms; HTTP RTT to apple.com → 57 ms | none | low: a second background timer, extra network traffic; Jitter needs several samples | not one of BRIEF's three main jobs; on this proxy network ~164 ms will not read like the reference's 10 ms | no |
| SSID / RSSI | CoreWLAN `CWWiFiClient` | **Location Services prompt** + `NSLocationWhenInUseUsageDescription` (Info.plist currently has no permission keys) | medium: entitlement, prompt UX, refused state | breaks v1's "no startup permission prompts" (docs/research/platform.md) | no |
| Connection-history heatmap | persisted samples | none | **high**: today only 60 in-memory samples; needs a store, retention, daily/monthly aggregation and reset | BRIEF explicitly excludes daily/monthly history | no |
| Per-process ranking | `nettop -l 1 -J bytes_in,bytes_out` works **without root** (verified) | none | medium-high: poll/parse nettop, map pids to names, sort, keep the 1 Hz sampler cheap | BRIEF explicitly excludes it; also pulls in other processes' data | no |

Decision (2026-11-06): **all four stay in v2**; none moves into version one. v1's three main jobs are all done, and these widen the permission surface and add persistence without serving "现在网速多少、走的哪个网络". docs/BRIEF.md § Not in version one was reviewed and left unchanged — the brief and the backlog already agree. If the scope is ever widened, latency/Jitter is the cheapest first step (no permission, ICMP verified), but its number will read ~164 ms on this network, not the reference's 10 ms.

### S-024 Correct the active-interface selection
As the user, the island shows the interface actually carrying my traffic, not a background VPN heartbeat.
Screens: 01-island.png
Depends: S-005
Acceptance:
- [unit] A tunnel wins only when it is within the same order of magnitude as the busiest physical interface (e.g. ≥ 50%); otherwise the busiest interface wins.
- [unit] A 1 KiB heartbeat tunnel never displaces a physical NIC carrying 10x more traffic.
- [unit] A real VPN session (tunnel ≈ physical) still prefers the tunnel, so encapsulated bytes are not double-counted.
- [self] Live probe: over 8 consecutive 1 Hz samples the selected interface matches the busiest real channel; the displayed value stays within a few percent of Stats.
Status: done — [unit] 3 updated + 2 new TrafficTests cases, [self] 2 checks, and a live 8-sample probe; [manual] sustained-download comparison with Stats remains
Note: three existing TrafficTests cases encoded the old rule; their expectations were updated and two regression cases added (`backgroundTunnelsDoNotHijackBusyPhysical`, `kibHeartbeatDoesNotDisplaceBusyPhysical`), plus `realVpnSessionStillPrefersTheTunnel`. Counter parsing and unit formatting were both correct — the fault was the selection rule in `Traffic.active(in:)`, now gated by `tunnelDominance = 0.5`. Red/green verified: 3 assertions failed before the fix, 30/30 unit + 37/37 self-test after. See FIXLOG.

### S-025 Let the person choose the island's display (multi-display)
As the user, I choose whether the island sits on the notched display or on the main display, because no automatic rule handles every multi-display arrangement.
Screens: 01-island.png, 03-pill.png
Depends: S-002, S-014
Acceptance:
- [self] Settings > Display offers `Notched display` and `Main display (pill)` and persists the choice.
- [self] Changing the choice re-lays out the panel immediately, without a relaunch.
- [self] The layout reads the same store the picker writes (`placement follows the Settings store`).
- [snap] `Main display (pill)` renders the opaque capsule centred on a notchless display; `Notched display` keeps the left-only island.
Status: done — Settings picker + `applyPlacementChange()` + shared placement decision for launch and screen changes; 38/38 self-test; [manual] visually confirm both picker states on this Mac
Note (2026-11-06, user decision): auto-detection was built and reverted. On a multi-display Mac the built-in notched display becomes secondary, macOS clones the whole status-item row onto that menu bar, and the transparent flanks overlap it — `cloneClearance` (60 pt) is nowhere near enough and AX measurement is unreliable on 27.2, so no heuristic can reliably pick a display. The person chooses instead. A real fix likely has to wait for macOS 27.3 / the system Live Activity surface, which owns its own placement. External `defaults write` does not reach this ad-hoc signed app's preference store, so verify through the Settings UI, not the command line.

## M7 Geometry correctness (architecture review follow-up, 2026-11-06)

### S-026 Fix the dodge budget on a secondary notched display
As the user, the two-sided layout engages only when the status-icon run actually fits right of the cutout, on any display arrangement.
Screens: 01-island.png
Depends: S-020
Acceptance:
- [unit] On a secondary notched display (global x -1496..0), a 1000 pt status-icon run does NOT flip the layout to two-sided; the safe left-only state wins.
- [unit] On a primary display the budget is unchanged (744 pt for a 1496 pt screen), so hug / dodge decisions are identical there.
- [unit] The no-icons / hug / dodge / too-wide branches and every frame still match the live CGWindowList golden values.
- [self] The live island window still reads x=-1112..-828 on this two-display Mac.
Status: done — [unit] 2 new NotchGeometryTests cases (red/green: 2 assertions failed before), 43/43 unit, 39/39 self-test, 5 snapshots, live window unchanged
Note: found as an Observation while extracting NotchGeometry (docs/architecture-review-2026-11-06.md). `available = screenFrame.width - notchRight - flank` mixed a GLOBAL x with a RELATIVE width: 1496-(-668)-84 = 2080 pt instead of 584 pt on this Mac's secondary display. Fixed to `screenFrame.maxX - notchRight - flank`. See FIXLOG.

## M8 Menu bar overflow (2026-11-06)

### S-027 Step aside when macOS expands its hidden status icons
As the user, when I expand the menu bar's hidden status icons, the collapsed speeds hide like the app menu does, leaving the expanded icons legible and clickable.
Screens: 01-island.png, settings-light.png
Depends: S-025
Acceptance:
- [probe] `AXPress` on the overflow toggle flips `AXIdentifier` from `menu-bar-overflow-indicator` to `menu-bar-overflow-indicator-expanded`; the secondary display's icon run grows from leftmost -684 to -1310, covering the island at -1112..-828. Primary and secondary displays toggle independently. `CGWindowList` shows no change.
- [self] `AXExtras.isExpanded(identifier:)` parses both states; the Settings switch, model flag and view guard are wired; the app process reads the AX tree (`AX trusted = true`, identifier returned).
- [snap] With the overflow state set, `island.png` shows no speed text; with it clear, both clusters show with units.
Status: done — Settings > Display switch (off by default) + one-time Accessibility prompt + 1 Hz AX poll + `IslandView` guard; 45/45 self-test, 43/43 unit, 5 snapshots, overflow fixture snapshot
UX:
- Flow: Settings > Display > "Hide speeds when menu bar icons expand" -> turning it on prompts once for Accessibility -> expanding the hidden icons hides the collapsed speeds -> collapsing restores them
- Surface: no new window; the collapsed `flanks` simply stop rendering, so the transparent panel leaves the OS's icons visible and clickable
- States: off (default) = unchanged; on + collapsed = speeds shown; on + expanded = speeds hidden; no grant = speeds shown (never hidden on a stale guess)
- Words: English UI copy per GLOSSARY; "Accessibility" reuses the existing DodgeSettings label
Note: this reverses the earlier conclusion that 27.2 cannot detect the expansion. `AXExtras.iconFrames()` reads per-app `AXExtrasMenuBar` (empty on 27.2); the working path is MenuBarAgent's `AXWindows`, whose DIRECT children carry accurate global frames. The old `AXExtras.swift` comment had treated the nested `AXMenuBar`'s wrong-coordinate frames as the whole tree being unusable. `CGWindowList` shows no change on expansion, so AX is required. A 1 Hz poll runs only while the switch is on.
Grant note: re-signing the ad-hoc app drops its Accessibility grant (FIXLOG). `overflowIdentifier(on:)` tries the read directly instead of gating on `AXIsProcessTrusted()`, and `checkMenuBarOverflow()` asks once per launch when the read is denied, so the next poll takes effect without a relaunch.

## M9 App commands + overflow coverage (2026-11-06)

### S-028 Put Settings and Quit on the Card
As the user, I can open Settings and quit the app from the expanded Card, because the island is the only surface and there is no main window or menu bar to reach them from.
Screens: 02-expanded.png
Depends: S-006
Acceptance:
- [snap] Card footer shows `Settings…` and `Quit` with SF Symbols, separated from the data by a hairline, in both light and dark.
- [self] The Settings opener is wired; clicking `Settings…` collapses the Card and opens the Settings scene.
- [self] Clicking `Quit` calls `NSApp.terminate`; the Card's tap-to-collapse gesture does not swallow the buttons.
- [snap] Nothing is clipped at the bottom; the grid checks still pass.
Status: done — inline footer in `UI/CardView.swift`; `Island.cardHeight` 468 → 508
UX:
- Flow: click Island / ⌥⌘N -> Card expands -> `Settings…` collapses the Card and opens Settings; `Quit` ends the app
- Surface: inline footer row in the Card (adds actions to the only surface, not a modal/popover/sheet); `Divider` + two `Label` buttons
- States: same footer in light and dark (`Surface.islandSecondary` ink); no new empty/loading/error states — both commands are immediate
- Words: `Settings…` (ellipsis: opens another window), `Quit` (immediate), tooltips `Open Settings` / `Quit NetIsland`; English per GLOSSARY, Apple's words for system actions
- Access: `Label` supplies the spoken name, `.help` adds hover detail, 11 pt text, meaning not carried by color; buttons take priority over the Card's tap-to-collapse gesture
Note: `GLOSSARY.md` previously said "Quit lives in the Dock context menu" — updated, since the Dock is not discoverable from a menu-bar-only app.

### S-029 Cover overflow on every display, not just the island's
As the user, expanding hidden menu-bar icons hides the speeds whether I click the toggle on the main display, the secondary display, or a third-party menu-bar manager.
Screens: 01-island.png
Depends: S-027
Acceptance:
- [unit/self] `anyExpanded(in:)` is true when any identifier ends in `-expanded`, false when all are collapsed or unrelated.
- [probe] Expanding the PRIMARY toggle does not flip the SECONDARY toggle, but macOS clones the status-item row onto the secondary menu bar, so watching only the island's screen misses the overlap.
- [unit/self] `iconsReachLeft(of:on:)` compares the leftmost status-icon frame with the panel's left edge, so a third-party manager that replaces the system toggle is still detected.
Status: done — `AXExtras.overflowIdentifiers()` reads all MenuBarAgent windows; `iconsReachLeft` position fallback; 1 Hz poll unchanged
Note: live probe measured `win2 leftmost` -684 collapsed vs -1310 expanded (panel at -1112..-828), and the two displays' `menu-bar-overflow-indicator` identifiers toggle independently. See FIXLOG for the ad-hoc re-sign grant pitfall.

## M10 Dodge drift (2026-11-06)

### S-030 Keep the collapsed island from drifting after launch
As the user, the two speed clusters stay where they first appeared; they do
not jump to a different part of the menu bar a few seconds later.
Screens: 01-island.png
Depends: S-020, S-027
Acceptance:
- [unit] `layoutDecision` with the live measured run (occupied 338.5,
  leadingGap 91.5, notchRight 956.5) returns left-only / dodge 0, while a
  compact run (occupied 100) still dodges 108.
- [self] The live window reads `x=487..771 w=284` at 12 s and again at 22 s
  after launch — no drift — while `AXExtras.iconFrames()` still reports the
  same two icons (occupied 338.5), proving the grant and the 5 s dodge poll
  are active rather than silently skipped.
Status: done — cap the dodge at two flanks in `NotchGeometry.layoutDecision`;
  50 unit / 43 self-test / grid-lint; live window stable across two samples
Note: once Accessibility was granted (made durable by the stable signing
  identity), the 5 s `refreshDodge()` finally read per-app `AXExtrasMenuBar`
  frames — 微信 1048..1123 and Shadowrocket 1197..1295 on a 1728 pt display.
  `occupied` became 338.5 and `leadingGap` 91.5 (just under the 92 pt hug
  threshold), so the old rule computed `dodge = 346.5` and a 756 pt panel at
  631..1387, pushing the ↑ cluster onto other menu-bar speed widgets; the
  two-confirmation delay made it appear ~10 s after launch as a "drift".
  The 27.2 AX read only sees SOME of those widgets, so "the space past the
  run" is not actually empty. See FIXLOG.

## M11 Flexible island layout (2026-11-15)

User brief: the island's STYLE must be flexible — position and width are
user-selectable (straddle the notch, left-only, …; wide / medium / narrow),
with the measured-fit logic as the adaptive layer on top. Decisions made
2026-11-15: right-only position deferred to Later (little value); Wide =
values + IP + country + a speed-trend strip; default Auto + Medium, but the
auto width RECOMMENDS by measured room — enough room → Wide, tight →
Compact. Measurement evidence for all of this is the 2026-11-15 live probe
(docs/research/platform.md): on 27.2 the per-item windows are gone, but the
MenuBarAgent AX tree exposes the visible icon run with true screen frames —
so every position option has a real measurement source on every supported
version. ("As the user" phrasing per story.)

### S-031 Measure the icon run from MenuBarAgent's AX tree (27.2+)
As the user, the two-sided layout works again on macOS 27.2 — the ↑ flank
clears the visible icons instead of always retreating left-only.
Screens: 01-island.png
Depends: S-020, S-030
Acceptance:
- [unit] Chain filter (Kit): fed the live 25-child snapshot (15 visible
  icons tiling 1031.5..1708 with 8–16 pt gaps, the `menu-bar-overflow-indicator`
  button at 1006.5, 9 hidden items parked at 913..1023 overlapping the
  cutout), it returns exactly the tiling chain — frames intersecting the
  cutout zone and overlapping/parked frames drop.
- [unit] `MenuDodge.tick` on chain-measured extents: a compact run revives
  the two-sided hug; a run beyond the two-flank cap stays left-only (table
  cases, S-030 live numbers included).
- [self] On this 27.2 Mac with the grant: the dodge re-measures from the
  chain every 5 s; a compact run produces the two-sided frame spanning the
  cutout; expanding hidden icons still hides the speeds (S-027 path).
- [snap] At-rest flanks unchanged in light/dark (left-only default on
  crowded bars is preserved).
Status: done — 80 unit tests (14 new: chain-filter, tick-on-chain, and the
forced-toggle cases), 46 self-test checks (3 new, live on 27.2), release
build + restart. The crowded live bar (toggle gap 50 < flank+8, occupied
751.5) correctly stays left-only — the two-sided revival manifests on
compact runs (table cases from the same probe snapshot). Two defects found
by the live hover-state verification the user reported, both in FIXLOG:
MenuBarAgent's twin windows (source-level value-union merge) and the
partial per-app source outvoting the composite (sources are UNIONED, and
the overflow toggle is forced through the chain filter so the hug's gap
check sees it). The wing's leading-anchor fix rides with S-031's hover
snapshot (APP_SNAPSHOT_HOVER=1).
Note: the source ladder per version — 26 / 27.0–27.1: per-app
`AXExtrasMenuBar` + layer-25 windows (27.0.1 dodge verified live 2026-11-05);
27.2+: MenuBarAgent chain (probe 2026-11-15); left run via frontmost
`AXMenuBar` on every version (read 10..335 live on 27.2). platform.md's
"~320 pt offset" was a misreading of the parked hidden items, corrected
there. Third-party menu-bar managers are broken on 27 — we measure what is
VISIBLE, so managed/hidden icons need no special casing.

### S-032 Flank width tiers: Compact / Medium / Wide
As the user, I choose how much the flanks show: Compact keeps arrow +
number, Medium is today's readout, and Wide turns the bar into a tiny
dashboard — values, country + IP, and a mini speed-trend strip.
Screens: 01-island.png, 03-pill.png
Depends: S-003, S-012, S-016
Acceptance:
- [unit] `SpeedFormat` compact variant (arrow + 1 decimal, no unit) — table
  cases across magnitudes; Medium stays byte-identical to today's output.
- [unit] Wide composes from existing state only: cached GeoIP country/IP
  (no new queries) + the 60-sample ring for the mini strip; slot widths per
  tier are Layout constants feeding `NotchGeometry.islandFrame(slotWidth:)`.
- [snap] Three tiers × light/dark inside the 32 pt band; tabular digits; no
  jitter on digit roll; the pill (notchless) inherits the tiers.
Status: done — implemented 2026-12-26 (`NotchLayout.swift`, `IslandView.swift`
  Compact 56 pt / Medium 84 pt / Wide 128 pt with 12 pt mini sparkline strip
  from `speedWindow`, inherited by notchless pill 148 / 200 / 280 pt).
Note (user decision 2026-11-15): Wide's exact composition (one or two rows,
strip height) finalizes during implementation under the 32 pt budget,
snapshot-verified against the design system's section rhythm.

### S-033 Position picker + fit-based width recommendation
As the user, I pick where the island lives — Auto, Straddle, or Left flank —
and how wide it is; on Auto the app recommends by measured room: enough
space → Wide, tight → Compact, default Medium.
Screens: 05-settings (new), 01-island.png
Depends: S-031, S-032
Acceptance:
- [unit] Ladder verdict in Kit: chosen (position, width) → same position,
  width down one tier → position down (Straddle → Left) → hide-speeds gate
  (S-027/S-029 path); each step only when measurement proves collision; the
  never-cover-menus/icons invariant sits above every choice.
- [unit] Auto width = widest tier whose slot fits the measured flank budget,
  with the two-confirmation debounce governing transitions (enter degraded
  immediate, leave after two identical fits).
- [snap] Settings gains an Island section: Position (Auto / Straddle /
  Left flank) + Width (Auto / Wide / Medium / Compact) with mini previews,
  English copy, same picker style as Theme.
- [self] Crowd the bar → the ladder lands a safe frame; clear it → the
  chosen mode returns after two confirmations; no jumps in between (S-030).
Status: done — implemented 2026-12-26 (`MenuDodge.tick` width+position safety
  ladder with immediate narrow/leftOnly and 2-tick widen debounce, Settings
  Position & Flank width pickers, notchless hides Position picker).
Note (user decisions 2026-11-15): right-only deferred (Later list);
defaults Auto + Medium; notchless screens hide the position picker (pill is
the only position) but keep the width picker.

### S-034 Left-flank menu protection + event-driven remeasure
As the user, a frontmost app with long menus is never covered — the island
yields instead — and position/width re-evaluate the moment I switch apps,
not at the next 5 s poll.
Screens: 01-island.png
Depends: S-031, S-033
Acceptance:
- [unit] Left verdict in Kit: frontmost menu-run end (AXMenuBar) + clearance
  vs the island's left edge → response = width tier down, then the
  hide-speeds gate; table cases incl. the 335 pt ZCode run and a synthetic
  900 pt run.
- [self] Frontmost-change (NSWorkspace) triggers an immediate remeasure;
  screen-parameter changes re-read geometry; an AXObserver on MenuBarAgent
  is probed for push updates ([U] remote observe may be refused) — the 5 s
  poll stays as backstop either way.
- [manual] Rapid switching (Finder → Xcode → Safari) — clusters settle
  without jumping (S-030 stability holds).
Status: done — executed 2026-11-15 BEFORE S-033 by user call (the live
left-flank collision with a long-menu browser frontmost made it the
priority), so the response ladder is v1: the verdict routes to a SUPPRESS
gate (flanks render nothing, the overflow-expand treatment) and the
tier-down rung lands with S-033's ladder. 86 unit tests (6 new menu-guard
table cases incl. the live 335 pt run translated into fixture space and a
synthetic 900 pt run), 50 self-test checks (the frontmost run readable),
suppressed-state snapshot fixture (APP_SNAPSHOT_MENUCOLLIDE=1) captured
empty. The AXObserver push probe is DEFERRED, not refused: the frontmost
switch is the dominant trigger (menu titles rarely change while an app
stays frontmost) and the 5 s poll backstops the rest — revisit only if a
live gap shows. Live-collision report 2026-11-15: the fixed-field flanks
overlapped a browser's 帮助 menu; after this card the speeds yield instead.
Note: keep any NSStatusItem (pill) refresh low-frequency — frequent status
item updates hang MenuBarAgent on 27 (CodexBar#2306).

## M12 Card dismissal (2026-11-15)

### S-035 Dismiss the card without a second island click
As the user, closing the card costs nothing: a click anywhere outside it
collapses it at once — I never have to hunt for the notch strip. The card
stays open while I read it: pointer-away auto-dismiss shipped with this
story and was removed on the user's 2026-12-14 call (ported from
ux-fixes-no-notarize).
Screens: 02-expanded.png
Depends: S-006, S-028
Acceptance:
- [self] An expanded card stays open with no outside click; the real-event
  paths stay unarmed during automation (1 check, replaces the two
  away-grace checks).
- [manual] Click the desktop / another app / dead menu-bar space while the
  card is open — it collapses at once. Moving the pointer off the card does
  nothing, however long.
- [snap] Card fixture unaffected — dismissal never arms in snapshot mode.
Status: done — the report also exposed that the dodge gap's pass-through
stayed armed on the CARD (clicks in its x-range fell through, which is why
collapsing meant hunting for the notch strip); cleared on expand, FIXLOG.
Note: own-app clicks never reach the global monitor by design — the card's
own tap collapses, and the Settings window's controls keep working while
the card is up.

## M13 Flank source + totals reset (2026-11-15)

### S-036 Flank display source: total (default), split, active
As the user, the menu bar defaults to the MOST COMPLETE readout — the sum
across every interface (mixed wired + wireless, several wireless, tunnels:
Traffic measures each independently, so any mix reads as one total) — and
I can configure it in Settings: split by interface (one row per interface,
both directions WITH units + the name) or follow the active interface
alone.
Screens: 01-island.png, 06-settings
Depends: S-001, S-008
Acceptance:
- [unit] `Traffic.total` sums non-hidden interfaces and skips hidden ones
  (lo0/AirDrop never leak into the sum); empty → nil.
- [self] The source defaults to total when never set; the split rows render
  top-2 by current speed, name-ordered; the split snapshot fixture
  (APP_FLANK_MODE=split) captured the live mixed case (en0 + utun6 rows).
- [manual] Settings > Display > "Speeds show": switch total / split /
  follow-active — the flanks and the card headline follow; rapid switching
  settles.
Status: done — 87 unit tests, 51 self-test checks. The split rows forced
left-only (rows cannot straddle the cutout — MenuDodge.Context
.forceLeftOnly), and the S-034 guard verified live during the capture: a
long-menu browser frontmost yields the speeds even in split mode. Badge
fix riding along: multiple wireless interfaces each get the Wi-Fi badge
via the CoreWLAN interface set (previously only the active one did).
Note: split rows cap at two (the 32 pt band); the card keeps the full
stable breakdown. Mode switch applies at the next 1 Hz sample.

### S-037 Totals reset with a persisted baseline
As the user, the card's Total Download/Upload (kernel counters since boot
across non-hidden interfaces — 64-bit, no overflow, VPN traffic counted on
both the tunnel and its physical carrier) can be zeroed with a reset
control, and the count then runs from the reset point.
Screens: 02-expanded.png
Depends: S-001
Acceptance:
- [self] A reset zeroes the displayed totals and stamps the reset date; the
  persisted baseline survives relaunch (52 checks, 1 new).
- [snap] The card shows the Reset row with the "since HH:mm" window chip
  after a reset.
Status: done — raw totals below the baseline (reboot, Wi-Fi off/on, adapter
unplug: the kernel resets those counters) re-anchor the baseline so the
display never goes negative; the reset button sits under the totals rows.

## M14 System island (Live Activities) — 2026-11-30

### S-038 System-island toggle: immediate, one readout, change-only
As the user on macOS 27.3+, I can turn on "Show speeds in the system
island" and the system's menu-bar pill / Dynamic Island takes over the
collapsed readout at once — our flanks go quiet and click-through, the
card still opens (click-through panel, ⌥⌘N, Card footer). Turning it off
restores the flanks immediately. Design decisions and trade-offs:
docs/DESIGN.md "System island"; research: docs/research/system-island-adaptation.md.
Depends: S-001
Acceptance:
- [self] The toggle reaches the model without relaunch; the collapsed
  panel is click-through while active and takes the mouse back for the
  card; unchanged payloads never cross the seam (6 new checks).
- [beta] On macOS 27.3: pluginkit enumerates the extension; the pill
  renders; Energy impact of change-only updates stays Low.
- [hardware] On an OLED MacBook Pro: the activity renders in the real
  Dynamic Island.
Status: code done 2026-11-30 — extension entry fixed (@main WidgetBundle,
executable link, principal class); hosting verification waits for a
27.3 beta machine (this Mac runs 27.2.1).

### S-039 Menu bar speed item (iStat-style)
As the user, I can turn on "Show speeds with the menu bar icons" and get a
compact two-row readout (↓ over ↑) in the system status area beside the
other icons — alongside the island and the optional system-island pill,
never instead of them. Clicking the item opens a small menu (Open Card
⌥⌘N, Settings… ⌘,, Quit NetIsland ⌘Q).
Depends: S-001
Acceptance:
- [self] Toggle on creates the status item and it shows the same formatted
  values the model publishes; toggle off removes it; the item carries the
  action menu (6 new checks).
- [snap] Settings shows the toggle in the Menu bar section.
- [manual] The readout renders legibly in light and dark menu bars; values
  move at 1 Hz with the island.
Status: code done — MenuBarReadout (NSStatusItem + custom two-row view),
Settings toggle `menuBarItem`, model publish on the 1 Hz tick.

### S-040 System-island dropdown: stable compact readout
As the user, the Live Activity pill in the menu bar keeps a FIXED width
(the numbers never shift the row) and shows both directions (↓ and ↑);
clicking it opens the system dropdown with the same readout instead of an
empty container.
Depends: S-038
Acceptance:
- [self] The activity snapshot carries the card payload (graph samples,
  rows, totals, peak) and stays change-only (1 new check; S-038 checks
  updated).
- [manual] The pill width is constant across idle/hot speeds; both arrows
  visible.
Status: delivered (2026-12-18) — compact slots mirror
Island.flankPairWidth/flankUnitWidth (same 11 pt font), fixed width and
both arrows verified on the live menu bar. PARKED: putting the full island
card inside the dropdown is blocked — the first ActivityConfiguration
closure renders both in the menu bar row and in the dropdown with no
reliable way to tell the surfaces apart (a GeometryReader probe never
fires for the menu bar row), so a card there renders clipped. Anatomy and
re-entry conditions: ActivityKit/README.md "Menu-bar anatomy".

### S-041 Out of the system's way: no sleep blocking, fullscreen pauses sampling
As the user, NetIsland must never keep my Mac from sleeping, and while a
fullscreen app owns the screen the sampler pauses entirely — it is a
small widget, not a system service.
Depends: S-001, S-013
Acceptance:
- [self] `beginActivity` no longer carries `.idleSystemSleepDisabled`
  (`.userInitiated` only — App Nap protection for the visible island).
- [self] The activity snapshot seam stays change-only with the fullscreen
  pause in place.
- [manual] The Mac idles to sleep with NetIsland running; a fullscreen
  video session pauses the sampler (no menu-bar re-renders — chronod log
  silent) and the island returns within 1 s of leaving fullscreen.
Status: code done 2026-12-19 — `.idleSystemSleepDisabled` removed; the
fullscreen flip pauses the sampler timer and wakes on
`NSWorkspace.activeSpaceDidChangeNotification` (space switches fire on
fullscreen enter AND exit). Single-display scope: an external display's
pill would freeze during the built-in screen's fullscreen — acceptable
for v1.

## Final manual checklist (v1 code-complete, 2026-11-06)

All 30 stories are done. Every acceptance line that can be automated is
covered by 49 unit tests, 42 self-test checks, 5 light/dark snapshots,
`grid-lint` and `check-layout`. Nothing below is blocked by missing code —
each needs a different network/hardware, a real pointer, time, or an OS
update. **There is no further automated work for version one; it can ship.**

Resolved on this Mac (removed from the checklist; evidence in the log):
- **S-023** scope decision — made and recorded (`47193ae`): all four extra
  readings stay in v2, `docs/BRIEF.md` reviewed. Not an open decision.
- **S-027** grant + live expand/collapse — Accessibility was granted and the
  live AX poll was verified end-to-end: island AX text elements go 1 → 0 → 1
  across collapsed / expanded / restored. Signing now uses a stable local
  identity, so the grant survives `./build.sh` rebuilds (verified).
- **Snapshot harness** — the one-time `could not create image from rect` on a
  two-display Mac was intermittent display/window-server state; the same
  arrangement later produced all 5 pages. Retry, no code fix needed.

### Known limitation (accepted, 2026-11-06; drift fixed by S-030)
In the collapsed state on a crowded menu bar, the two transparent speed
clusters sit immediately beside the frontmost app's trailing menu item and
other menu-bar speed widgets: `帮助 2.3 KB/s  ↑ 10.3 KB/s` with a second
widget's `115.8 KB/s` touching our `↑` cluster. This is the left-only
anchor's inherent trade-off on 27.2 — the OS owns that strip and per-item
extents are not measurable here. S-030 keeps this frame STABLE: the dodge
timer no longer widens the panel, so the clusters no longer jump elsewhere
after launch. Both escapes still apply: expanding the hidden icons hides the
speeds (S-027/S-029, live 1 → 0 → 1), and Settings > Display >
`Main display (pill)` gives the readout its own opaque surface (S-025).

Superseded 2026-11-15: per-item extents ARE measurable on 27.2 — the
MenuBarAgent AX tree exposes the visible run with true screen frames
(docs/research/platform.md probe). M11 (S-031) builds the measurement
source; S-033/S-034 turn this trade-off into the user-selectable ladder.

## M15 Online updates (2026-12-23)

### S-042 Check for and install signed updates
As the user, NetIsland offers newer releases from a signed update feed and installs them with one click — nothing unsigned ever runs.
Screens: settings-light.png / settings-dark.png (Updates section)
Depends: —
Acceptance:
- [unit] Manifest verify: a valid Ed25519 signature passes; a tampered field, wrong key, unknown format, or bad base64 is refused. Version rule: strictly newer only (build breaks version ties). Evaluate: https-only release URL, feed-host pinning, older/equal → nil. Stage/install round-trips against a real ditto zip with ad-hoc codesign.
- [self] SelfTest: a manifest signed by a live key verifies, a tampered one is refused, the version rule holds. Auto-check runs at launch and on a 24h timer while the app stays running, at most once a day, silent on failure.
- [snap] The Updates section renders in Settings light and dark.
UX:
- Flow: Settings > Updates "Check for Updates" (or menu bar item / app menu ⌘U) -> Checking… -> "You're up to date." or "NetIsland X is available." -> Download and Install -> Restart to Install -> app relaunches into the new version
- Surface: inline section in Settings (form row states); menu-triggered results speak through alerts since the Settings window may be closed
- States: unconfigured copy shows one caption line; checking and downloading show a small progress; errors show inline with a warning icon and the same buttons retry
- Words: "Check for Updates", "Download and Install", "Restart to Install", "You're up to date.", "Check for updates automatically"
- Access: every state is text plus standard controls (VoiceOver reads them); errors carry a word, not color alone
Status: done — [unit] UpdateTests + [self] SelfTest update checks + [snap] settings-light/dark.png; live on GitHub Releases, with a real 0.1 -> 0.2 install verified (docs/RELEASE.md)

### A. Needs a different network or hardware (not available on this Mac)
- [ ] **S-001** Large download vs Stats — need a link sustaining >10 MB/s; this Clash TUN tops out at <0.1 MB/s. Start a download; island and Stats must agree within a few percent.
- [ ] **S-005** VPN on — enable a tunnel; island must follow the utun/ppp interface, not the physical NIC.
- [ ] **S-008** Plug/unplug ethernet, toggle Wi-Fi — a row must appear/disappear within one poll.
- [ ] **S-011** Switch Wi-Fi networks — region refreshes within seconds, no Location Services prompt.
- [ ] **S-014 / S-025** In Settings > Display, switch to `Main display (pill)` and confirm the opaque capsule sits centred on the external display with no fake notch bar; switch back to `Notched display` and confirm the island returns.
- [ ] **S-019** Icon at 32/128/256/512 pt — run `tools/icon_review.sh` and eyeball every size.
- [ ] **S-022** On a network that gives a global-unicast IPv6, confirm the IPv6 row appears, truncates in the middle, and copies the full literal — this Mac currently has none, so the row cannot be snapshot-verified here.

### B. Needs a real pointer, computer use, or a different OS build
- [ ] **S-002** Hover wing / zone / gap — hover notch zone and left flank → black material; hover gap and arrows → stays off; gap clicks fall through without expanding.
- [ ] **S-002** Two-sided flanking layout — needs an OS/build where the icon run is measurable (see S-020); 27.2 defaults to left-only.
- [ ] **S-004** Repeated relaunch — quit/open several times; exactly one island window, no stale values.
- [ ] **S-006** Spring feel — expand is a width spring ≈0.4 s; collapse is one piece: the content fade (0.15 s ease-out) rides the 0.35 s shrink, the content never reflows, never opacity-only.
- [ ] **S-007** Partial curve — open the card before 60 s of samples; expect a short curve, not a blank graph (snapshots seed a full minute).
- [ ] **S-010** Physical click on an IP row — pasteboard holds the shown IP, card stays open, "Copied" flashes.
- [ ] **S-012** Hover region slot — same pointer setup as S-002.
- [ ] **S-013** Fullscreen video — island disappears, returns within 1 s on exit.
- [ ] **S-015** ⌥⌘N from another app — fires once per press, never types into the frontmost app (computer use).
- [ ] **S-016** Dimmed digits — legible in both light and dark menu bars on a quiet network.
- [ ] **S-017** Second system accent — `APP_ACCENT=<id> tools/snap.sh`, compare contrast and curves.
- [ ] **S-020** Live dodge — with Accessibility granted, a compact icon run still dodges past it (unit-tested); a long run falls back to the stable left-only layout (S-030). On a build with reliable icon measurement, confirm the ↑ flank clears the run and the gap stays clickable.
- [ ] **S-024** Run a sustained download and compare the island with Stats/iStat — values must agree within a few percent (the 1.0 KB/s vs 132 KB/s gap should be gone).
- [ ] **S-021** Run the Card flow keyboard-only and with VoiceOver, plus Accessibility Inspector — section headers are headings, headline and Curve have spoken labels, Connection does not rely on color.
- [ ] **S-028** Physically click `Settings…` and `Quit` in the Card footer — Quit actually ends the app; the tap-to-collapse gesture does not swallow the buttons.

- [ ] **S-031** On 27.2 with the grant: a compact icon run revives the two-sided hug spanning the cutout; expanding hidden icons still hides the speeds.
- [ ] **S-032** Eyeball all three width tiers light/dark on the island and on the pill.
- [ ] **S-033** Settings Island pickers: exercise every position × width combination; crowd the bar and watch the ladder land safely, then clear it.
- [ ] **S-034** Long-menu frontmost app (Xcode-class menus) — the island yields; menus are never covered.

- [ ] **S-035** Card open: click the desktop or another app → collapses at once; pointer away → collapses after ~2.5 s; returning within the grace keeps it open.

### C. Needs time
- [ ] **S-018** 30 min collapsed idle on battery — Activity Monitor Energy impact ≤ Low, no animation wakeups.

### D. Needs macOS 27.3 (not a v1 acceptance line; informational)
- [ ] System Live Activity rendering — ActivityKit/README.md upgrade checklist. Blocked on the 27.3 hosting surface, and on this Mac (MacBookPro18,2 / M1 Max) lacking OLED Dynamic Island hardware. Not a v1 goal; see docs/research/dynamic-island.md.

## Later (v2 candidates)
- Right-flank-only position — mirror of left-only; deferred 2026-11-15 (little value, geometry + measurement ready if wanted). (S-033)
- Per-process network usage ranking — `nettop` works without root; cost is polling/parsing and pid→name mapping. (S-023)
- Wi-Fi SSID/RSSI details — needs a Location Services prompt and a new Info.plist key; breaks v1's no-prompt rule. (S-023)
- History graphs + daily/monthly totals reset — needs persisted samples; today only 60 live in memory. (S-023)
- Latency & connectivity checker — ICMP 164 ms / HTTP RTT 57 ms both reachable with no permission. (S-023)
- Threshold / IP-change notifications.
- Unit settings (bytes vs bits).
- Shortcuts / CLI support.

## Dropped
- Accounts, sync, telemetry/analytics — single-user local app.
- Paid licensing/subscription — v1 is personal use.
- Private-API notch tricks (CGS window hijacking) — breaks App Store eligibility.
- Fake notch overlay on non-notched displays — covers real content, category antipattern.
# Stories

Backlog for NetIsland, from docs/BRIEF.md + docs/research/. Done 2026-11-03.
Last audited 2026-11-06: every `done` line below cites its evidence, and every
open acceptance line is a named check under "Manual checks" at the bottom.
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
Status: done — [unit] TrafficTests + [self] counters pass; sandboxed read PASS (docs/research/platform.md); [manual] large-download vs Stats blocked: this network sustains <0.1 MB/s
Note (blocked): the large-download Stats comparison is not exercised in this network — every external path (Cloudflare, Aliyun, VS Code CDN) sustains <0.1 MB/s through the Clash TUN (`link#31` default route, no pingable gateway), so no sustained download could be generated. Verified separately on this build (macOS 27.0.1): counters match `netstat -I en0 -b` byte-for-byte at 203 GB received — no 4 GiB truncation, no visible 1 KiB batching for this app's reads; sandboxed self-test (app-sandbox entitlement) reads counters, 10/10 PASS. Unblock: run the comparison on a network that sustains >10 MB/s, island vs Stats during a download.

### S-002 Show the collapsed notch island with speed text
As the user, the collapsed state is two native-ink speed clusters flanking the notch — download at its left edge, upload at its right — plus a hover-materialized black island and a click-to-expand card (revision after user feedback; the original black overlay stacked on the notch).
Screens: 01-island.png
Depends: S-001
Revision (2026-11-04, user feedback): the black island no longer stacks over the hardware notch — collapsed = two native ink clusters flanking the notch (adaptive light/dark); hovering materializes the black island (with region) and clicking expands the card. Known trade-off: on a crowded menu bar, system items can overlap the flanks.
Revision (2026-11-04, R4 revert): the always-on flanking material (R3) painted an 84 pt contentless black slab beside the notch and split the speeds into a detached 168 pt chip — removed; this revision's native ink + hover material is restored, keeping the later dodge (S-020), idle dimming, and pill fallback. The hover material covers the dodge gap too: the icons behind hide for the hover moment and return on mouse-out.
Revision (2026-11-05, user feedback): the hover material is zone-scoped — it materializes only while the pointer is over the notch zone or the left wing (never from the dodge gap or the arrows), and it ends flush at the notch's right edge (IslandWingShape: ear left, square right, the black continuing into the cutout). The gap is click-through at the AppKit level (content-container hitTest returns nil; SwiftUI allowsHitTesting(false)), so the status icons behind are visible AND clickable at all times; at rest the material never covers any icon.
Revision (2026-11-05, user feedback ×2): every cluster carries its own unit — the shared-unit single render left the other side a bare number, which read as a missing unit. And when no icon run can be measured right of the cutout (secondary-display menu bars clone the primary's icons; AX and CGWindowList expose only the originals), the layout switches left-only: both clusters sit left of the cutout, a fixed clearance keeps the leading cloned chevron visible and clickable, and nothing of ours renders to the cutout's right. On hover the region fades into a reserved slot beside ↓ — the slot is part of the frame at all times, so the growth is a pure in-window spring (the window never moves) and the speeds never disappear.
Revision (2026-11-15, user feedback): the arrow, value and unit each sit in a FIXED-width field (12/36/28 pt, mirrored around the notch — ↓ pins its right edge, ↑ its left), so a longer number grows OUTWARD from the notch-side anchor instead of sliding the cluster; SpeedFormat's ≤ "999.9" invariant means the fields never clip. The card headline anchors download at the leading edge and upload at the trailing edge for the same reason.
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
Status: done — collapsed readout + click-to-expand verified (island.png, SelfTest); [manual] hover wing/zone behaviour and the two-sided flanking layout (27.2 defaults to left-only — see Note)
Note (2026-11-06 audit): the [snap] and [log] lines describe the TWO-SIDED flanking layout. On macOS 27.2 the app defaults to left-only (both clusters left of the cutout) because the status-icon run cannot be measured reliably — see S-020 and commit 0c2bee4. Neither the hover material nor the gap pass-through has a snapshot/log assertion on this OS; both are named manual checks. The collapsed native-ink readout itself is verified by /tmp/NetIsland-shots/island.png.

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
Status: done — [unit] SpeedFormatTests (5 cases) + [self] format table + [snap] monospaced digits in island.png

### S-004 Island relaunches into the same state
As the user, quitting and reopening the app brings the island back, counters restart cleanly from current interface totals.
Screens: 01-island.png
Depends: S-002
Acceptance:
- [self] Relaunch → island reappears centered, no stale values (first poll renders within 1 s), no double window.
Status: done — [self] "island panel exists" after every cold launch (tools/selftest.sh kills then relaunches); [manual] repeated relaunch shows no duplicate window

### S-005 Follow the active interface (VPN-aware)
As the user, speed reflects the interface actually carrying traffic, including VPN tunnels.
Screens: 01-island.png
Depends: S-001
Acceptance:
- [unit] Traffic selection picks the interface with the largest delta in the window; utun/ppp/ipsec interfaces rank alongside physical ones.
- [manual] With VPN on, island speed matches the VPN interface in Stats, not the underlying physical NIC.
Status: done — [unit] TrafficTests selection cases + [self] "background tunnel does not hijack a busier physical NIC" / "real VPN session still prefers the tunnel"; [manual] VPN-on comparison with Stats (user step)
Note (2026-11-06 live probe): the "a moving tunnel always wins" rule mis-selects on real traffic. `NET_RT_IFLIST2` counters update in 1 KiB batches and macOS keeps background utun interfaces alive with small heartbeats, so any tunnel just over the 1024 B/s floor wins unconditionally even when en0 is far busier. Eight 1 Hz samples on this Mac:
  `#1 en0=292864 vs utun6=7168 → ACTIVE=utun6`
  `#4 en0= 73728 vs utun6=7168 → ACTIVE=utun6`
  `#7 en0= 58368 vs utun6=8192 → ACTIVE=utun6`
This is why the island can read `↓1.0 KB/s ↑0.0 KB/s` while other menu-bar widgets show `79.5K/s` / `132 KB/s` — those are the physical interface. Not a counter-reading error (FIXLOG: matches netstat byte-for-byte), and not a unit error (1000- vs 1024-based units differ by 2.4%, not 100x). Resolved 2026-11-06 by S-024.

## M2 Detail card: click to expand

### S-006 Click expands the detail card
As the user, clicking the island springs the card open (width animation), clicking again collapses it.
Screens: 02-expanded.png
Depends: S-002
Acceptance:
- [snap] Expanded card 300–360 pt wide, same black island language, rounded bottom corners.
- [self] Expand/collapse animates width (spring ≈0.35 s); collapse stages content → shrink → orderOut; never opacity-only.
Status: done — [snap] card-light/dark.png + [self] expand/collapse via the hotkey action; [manual] spring feel and staged collapse are not asserted in a test

### S-007 Live dual-line traffic graph
As the user, the card opens on a ~60 s rolling graph, upload and download as separate curves in system accent color variants.
Screens: 02-expanded.png
Depends: S-006
Acceptance:
- [self] The graph buffer holds one ring of samples; a new sample drops the oldest. The graphs read its newest 60.
- [snap] Two distinguishable curves with axis-free minimal styling; empty state before 60 s is a partial curve, not a blank card.
- [self] Axis ceiling is sticky: quantized to 1/2/5×10ᵏ steps, rises instantly on a burst, decays only after 15 s with the window at ≤ ¼ of it — spiky KB↔MB traffic never rescales the curve per second. The card's conveyor slides the frozen path left by the elapsed fraction of the current second (Reduce Motion: per-second steps).
- [self] The capsule panel's strip is a rigid conveyor too: each sample keeps one ring slot (count mod 73), so the system's per-push shape morph only slides segments left by the push's step, one slot per second; peaks never rise or fall in place.
Status: done — [self] "graph history caps at the ring size", "graph ring files each sample under its own slot", "graph axis ceiling quantizes" + [snap] two seeded curves in card-*.png; rigid conveyor in the card and the capsule panel: newest sample enters at the right edge, peaks ride left with time (2026-12-25, user request — no per-redraw morph)

### S-008 Per-interface detail rows
As the user, each active interface shows one row: type badge (Wi-Fi/Ethernet/VPN), name, IP, live speed.
Screens: 02-expanded.png
Depends: S-006
Acceptance:
- [snap] Rows ordered by activity; hidden interfaces (loopback, idle) not listed.
- [self] Plugging/unplugging ethernet or toggling Wi-Fi adds/removes a row within one poll.
Status: done — [self] row order, stability through idle, row cap, address resolution; [manual] plug/unplug ethernet or toggle Wi-Fi adds/removes a row within one poll

### S-009 Session totals
As the user, the card shows total bytes received and sent since boot.
Screens: 02-expanded.png
Depends: S-006
Acceptance:
- [unit] Totals = boot-time `if_data64` baseline + accumulated deltas; matches sum of per-interface counters.
- [snap] Totals formatted with auto units, aligned with the rest of the card.
Status: done — [self] "totals sum cumulative bytes" + [snap] "Since boot" row in card-*.png

### S-010 Public and private IPs with click-to-copy
As the user, tapping an IP row (public/private, IPv4/IPv6) copies it to the pasteboard.
Screens: 02-expanded.png
Depends: S-008
Acceptance:
- [self] After click, pasteboard contains exactly the shown IP; brief copied confirmation appears in the card.
- [self] Public IP matches a what-is-my-ip lookup on the same network.
Status: done — [self] copy→pasteboard exact match, card stays open, public IP cross-checked against ipinfo + ipify (45.78.40.214); [manual] one physical click on the copy button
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
Status: done — [unit] GeoIPTests + [self] cache hit/miss/no-network/offline/recovery + endpoint reachability; [manual] live Wi-Fi switch refreshes region with no Location Services prompt

### S-012 Show region in island and card; degrade offline
As the user, the collapsed island shows city+country next to speeds; offline, speeds stay and region hides.
Screens: 01-island.png, 02-expanded.png
Depends: S-011
Revision (2026-11-04): with the flank redesign, the collapsed state shows speeds only; the region appears on hover (in the notch area) and in the card's Region row. Offline/failed fetch still clears it (NWPathMonitor + nil-signature).
Revision (2026-11-05, R4): the region extends on hover into a slot LEFT of ↓ (the window grows leftward; hoverRegionExtra mirrors the view's slot width) — the speeds stay on screen. Pixels drawn over the hardware notch are swallowed by the housing, so the region rides visible space beside the speeds instead of the notch area. The region populates after the first card open (the fetch trigger). The ipwho.is decoder now reads snake_case `country_code` — it silently decoded empty, so the flag and country never rendered (GeoIPTests).
Acceptance:
- [snap] Island layout holds `↑x.x ↓x.x` + region within notch width; region omitted (not truncated mid-glyph) when unknown.
- [self] Network off → region disappears after fetch timeout; speeds keep updating at 0.0.
Status: done — [self] "no network clears the region" / "offline clears the region despite unchanged signature" / recovery + [snap] Region row in card-*.png; [manual] hover slot rendering (same gap as S-002)

## M4 Adapt: fullscreen, notchless, hotkey

### S-020 Dodge the menu-bar icon run beside the notch
As the user, the right flank never covers the status icons: it moves past the icon run measured from the window server (CGWindowList layer 25, permission-free), and the freed gap keeps the icons visible and clickable. When the run reaches the dodge cap, the flank covers it as before (recorded trade-off).
Screens: 01-island.png
Depends: S-002
Acceptance:
- [unit] Extents from synthetic windows: single icon, overlapping run, own-window exclusion, menu-bar-backdrop exclusion, left side.
- [self] Live: dodge offset matches the icon run right of the notch (AX-measured on macOS 27, CGWindowList on older builds, capped 600 pt); the icons stay visible in the gap.
- Note (2026-11-05): the gap is pass-through at the AppKit level — the content container's hitTest returns nil inside the gap (plus SwiftUI allowsHitTesting(false)), so the icons are genuinely clickable, not just visible. The hover material ends flush at the notch's right edge and never covers the gap.
Status: done — [unit] MenuDodgeTests (7 cases) + [self] "left-only frame stays left of the cutout"; [manual] live dodge past a measured icon run is unexercised on 27.2 (see Note)
Note (2026-11-06 audit): [unit] covers the extents math and the left-only fallback is verified by the self-test guard. The [self] "live dodge offset matches the icon run" line was NOT exercised on 27.2 while Accessibility was ungranted — per-app AX reads returned nothing, so refreshDodge kept left-only engaged. Once the grant became durable (stable signing identity), those reads DID return frames and live dodge activated — exposing a drift that S-030 fixed by capping the displacement. A compact run now dodges; a long run falls back to left-only. Re-test the gap's clickability on an OS/build with reliable icon measurement.

### S-013 Auto-hide in fullscreen
As the user, the island hides itself when an app goes fullscreen and returns when it leaves.
Screens: 01-island.png
Depends: S-002
Acceptance:
- [self] Fullscreen video app → island gone (no floating black bar over content); exit fullscreen → island returns within a second.
- [self] Probe result: chosen window level (`.statusBar` vs `.mainMenuWindow`) recorded — island must NOT float over fullscreen content while hidden state is on.
Status: done — [unit] FullscreenTests (5 cases) + window-level probe recorded in docs/research/platform.md; [manual] fullscreen video app hides then restores the island

### S-014 Floating pill on notchless displays
As the user, on Macs or displays without a notch the island becomes a small floating pill at top-center.
Screens: 03-pill.png
Depends: S-002
Acceptance:
- [snap] Pill = same compact content, rounded capsule, small margin from top edge; no fake notch bar drawn.
- [self] On external display session, pill shows on the menu-bar screen; mirrored non-notched screens never show a black notch overlay.
Status: done — pill geometry implemented and reachable via Settings > Display (S-025); [manual] visual check of the capsule on the external display remains

### S-015 Global hotkey toggles the card
As the user, a global shortcut expands/collapses the card from any app.
Screens: 02-expanded.png
Depends: S-006
Acceptance:
- [self] Hotkey works while another app has focus; fires once per press; doesn't type into the frontmost app.
Status: done — [self] registration + toggle action verified in SelfTest; [manual] cross-app focus, one-fire-per-press, and no typing into the frontmost app pending computer use (Carbon global hot key, unreachable inside the self-test)

## M5 Polish

### S-016 Idle silencing
As the user, near-zero traffic dims the speed digits instead of flashing 0.0 constantly.
Screens: 01-island.png
Depends: S-003
Acceptance:
- [unit] Below threshold (1 KB/s) digits render dimmed; above it, full opacity.
- [snap] Dimmed state reads clearly in dark and light menu bars.
Status: done — [self] idle-flag transitions + dimming logic in IslandView (isIdle); [manual] dimmed digits' legibility in light and dark menu bars on a quiet network

### S-017 Dark and light mode contrast
As the user, island and card stay legible across system appearances and accent colors.
Screens: 01-island.png, 02-expanded.png
Depends: S-002, S-007
Acceptance:
- [snap] Both appearances + two system accents; text contrast checked, curves distinguishable.
Status: done — [snap] card-light/dark.png + settings-light/dark.png; [manual] second system accent (APP_ACCENT=<id>) not captured

### S-018 Battery-quiet collapsed state
As the user, the collapsed island costs almost nothing while idle.
Screens: 01-island.png
Depends: S-002
Acceptance:
- [self] 30 min collapsed idle on battery: Energy impact ≤ Low in Activity Monitor; no wakeups from animations (collapsed = no timers beyond the 1 Hz poll).
Status: done — [self] smoke step exercises the 1 Hz sampler + App Nap activity assertion; [manual] 30-minute Energy-impact measurement on battery

### S-019 App icon
As the user, NetIsland has a recognizable island-shaped icon.
Screens: 04-icon.png
Depends: —
Acceptance:
- [snap] Icon renders at 16/32/128/256/512 pt in light and dark.
Status: done — icon sheet verified at 16 pt and all four looks during the design phase; [manual] 32/128/256/512 pt re-check

## M6 Richer detail card (reference screenshot, 2026-11-06)

Reference: a network detail panel screenshotted on this Mac. It leads with big
headline speeds and groups data under 负载历史 / 连接历史 / 接口 / 地址 /
高占用进程: per-direction totals, a peak-labelled graph, MAC, SSID+RSSI,
latency/Jitter, public IPv6, a connection-history heatmap, and a per-process
ranking.

The BRIEF's "Not in version one" list already excludes per-process ranking,
SSID/RSSI (CoreLocation prompt), daily/monthly history, and latency checks.
S-021/S-022 stay inside v1: no new permission, and no data source beyond what
the sampler already reads. S-023 is a scope decision for the user, not a code
task.

### S-021 Present the data we already have, more fully
As the user, the card leads with big headline ↓/↑ speeds and groups its content, so one glance tells me the numbers.
Screens: 02-expanded.png
Depends: S-006
Acceptance:
- [snap] Headline ↓/↑ values at ≥28 pt with `Download` / `Upload` labels, in the Card's black-surface language.
- [snap] Curve shows a `Peak` label (e.g. `1.0 MB/s`) instead of an unlabelled chart.
- [snap] Totals split into two rows (`Total Download` / `Total Upload`) replacing the single "Since boot" line.
- [snap] Section headers (`Speed`, `Interfaces`, `Addresses`) separate the blocks; no new data source, no new permission.
- [snap] Connection (`Connected` / `Disconnected`) from NWPathMonitor shown in the Interfaces section, as words not color.
- [a11y] Section headers carry `.isHeader`; headline and Curve have spoken labels; VoiceOver reads the same words as the screen.
UX:
- Flow: Click Island / ⌥⌘N / VoiceOver AXPress → Card expands → headline Download/Upload → Speed (Curve + Peak) → Interfaces (rows, Connection, Totals) → Addresses (Public, Region) → click anywhere or ⌥⌘N collapses. Every step's way back is the collapse; Escape is not wired (S-006).
- Surface: inline inside the existing Card. No new window, sheet, popover or inspector — the Card is already the app's only detail surface (table row "changes one value on something already on screen → Inline"; lighter is better).
- States: first open without a region → Region row omitted; Public IP shows `…` while loading and `—` on failure; Peak with no samples reads `0.0 KB/s`; Connection reads `Connected` / `Disconnected`; copy feedback stays `Copied`; interface rows already cap at 8. All are existing behaviours, no new error strings.
- Words: English throughout. docs/GLOSSARY.md fixes UI copy as English (macOS convention); the reference's Chinese labels belong to another app. Title-case section headers `Speed`, `Interfaces`, `Addresses`; labels `Download`, `Upload`, `Peak: 1.0 MB/s`, `Total Download`, `Total Upload`, `Connected`, `Disconnected`; unchanged `Public`, `IPv4`, `Region`, `60 s`, `Copied`. Never "History" (Totals' forbidden alias) or "Offline" (Idle's forbidden alias).
- Hover: no new icon-only controls. The existing copy buttons keep `.help("Copy <value>")`; Peak, Connection and section headers are labels, not controls, so they get no tooltip.
- Access: section headers get `.accessibilityAddTraits(.isHeader)`; headline numbers get spoken labels ("Download 210 kilobytes per second"), not glyphs; the Curve gets a one-line summary as its label; Connection uses words, never color alone; all text ≥10 pt (headline ≥28 pt); Reduce Motion already gates the numeric roll. Verify keyboard-only, VoiceOver and Accessibility Inspector after implementation.
Status: done — [snap] card-light/dark.png show the headline, three sections, Peak, split Totals and Connection; [unit] 30/30 + [self] 37/37; grid-lint PASS; [manual] keyboard-only / VoiceOver / Accessibility Inspector audit remains
Note: zero new data sources — model.download/upload, history, totalsIn/totalsOut, networkSatisfied all exist (`peakSpeed` is derived from history; `networkSatisfied` became observable so the Card can show it). `Island.cardHeight` grew 340 → 468 to fit the new blocks (S-021 + S-022); `expandedFrame` and the snapshot region both read that token. Cheapest path to "more meaningful data"; did this one first.

### S-022 Add locally readable interface/address data
As the user, the card shows the active Interface's MAC Address and any public IPv6 Address alongside the existing IP rows.
Screens: 02-expanded.png
Depends: S-008
Acceptance:
- [unit] MAC formatter groups six octets with colons, lowercase.
- [self] MAC Address for the active Interface matches the chosen source (see Note).
- [self] A public IPv6 Address, when present, is a valid literal and round-trips through click-to-copy.
- [snap] Long IPv6 truncates in the middle; copying still yields the full value.
- [snap] With no public IPv6 the row is omitted entirely — no dash, no placeholder.
Status: done — [snap] card-light/dark.png show MAC Address + IPv6 with middle truncation; [unit] 33/33 + [self] 39/39; grid-lint PASS; [manual] verify the IPv6 row on a network with a real global-unicast v6
Note (live probe 2026-11-06): two surprises on this Mac.
  1. There is NO global-unicast IPv6 right now: `Traffic.addresses()` gives
     en0 `192.168.149.153` + `fe80::…` only; the only non-link-local v6 is
     lo0's `::1`. The reference screenshot's `2409:8a1e:…` was from an
     earlier network. The IPv6 row must degrade by omission and cannot be
     snapshot-verified on this machine — it needs the named manual check.
  2. Three different "MACs" exist: `getifaddrs` AF_LINK →
     `02:00:00:00:00:00` (placeholder), `ifconfig en0` →
     `92:94:ef:7a:1b:0d` (current/private Wi-Fi address), and
     `networksetup -getmacaddress en0` → `f4:d4:88:5f:4a:7c` (hardware
     address, which is exactly what the reference screenshot shows). Swift
     cannot see `SCNetworkInterfaceCopyMACAddress`, so the realistic sources
     are `ifconfig` (current) or `networksetup`/IOKit (hardware). Which one
     is "the MAC Address" was a product decision, now settled below.
  3. Resolved 2026-11-06: the person chose the HARDWARE address
     (`f4:d4:88:5f:4a:7c`), matching the reference screenshot. An IOKit
     probe (`IOEthernetInterface` → parent `IOMACAddress`) returns exactly
     that value plus a MAC for every interface, with no shell, no permission
     and no Swift-visibility problems. Use it; the `getifaddrs` AF_LINK
     placeholder is rejected.
UX:
- Flow: unchanged from S-021 — Click Island / ⌥⌘N → Card expands → Addresses section → MAC Address row → IPv6 row → click a value copies it → click anywhere collapses.
- Surface: two inline rows in the existing Addresses section of the Card; no new surface, no permission prompt.
- States: no MAC Address for an Interface → row omitted; no global-unicast IPv6 → row omitted (never a dash); long IPv6 truncates in the middle with the full value in its tooltip; copy feedback stays `Copied`.
- Words: English, matching GLOSSARY. Labels `MAC Address` and `IPv6`; values are the raw address, no code words. Reuse `Address`, `Interface`, `Public`, `Copied`; do not invent "Physical Address" or "Hardware Address" before the source decision is made.
- Hover: both values use the existing copy button with `.help("Copy <value>")`; the full IPv6 lives in that button's tooltip.
- Access: rows are combined elements with spoken labels ("MAC Address 92:94:ef:7a:1b:0d", "IPv6 2409:8a1e:…"); no color-only meaning; ≥10 pt; verify keyboard-only, VoiceOver and Accessibility Inspector after implementation.

### S-023 Decide the version-one scope for the reference's extra data
As the user, I decide which of the reference panel's extra readings belong in version one, so the BRIEF's boundary stays explicit instead of drifting.
Screens: 02-expanded.png
Depends: S-021
Acceptance:
- [manual] The decision is recorded here: which (if any) of latency/Jitter, SSID/RSSI, connection history and per-process ranking move into v1.
- [manual] docs/BRIEF.md § Not in version one is updated to match, so the brief and the backlog do not disagree.
Status: done — 2026-11-06 decision: all four stay in v2; docs/BRIEF.md reviewed and its boundary left unchanged
Note (probe 2026-11-06, this Mac): all four readings are technically reachable; the blockers are scope, permission and architecture, **not the OS version**. macOS 27.3 only changes the system Live Activity surface — it supplies none of these readings. The "wait for 27.3" reasoning belongs to the multi-display overlap (S-025), not here.

| Reading | Source | Permission | Cost | Fit with v1 | 27.3? |
| --- | --- | --- | --- | --- | --- |
| Latency / Jitter | ICMP `ping 223.5.5.5` → 164 ms; HTTP RTT to apple.com → 57 ms | none | low: a second background timer, extra network traffic; Jitter needs several samples | not one of BRIEF's three main jobs; on this proxy network ~164 ms will not read like the reference's 10 ms | no |
| SSID / RSSI | CoreWLAN `CWWiFiClient` | **Location Services prompt** + `NSLocationWhenInUseUsageDescription` (Info.plist currently has no permission keys) | medium: entitlement, prompt UX, refused state | breaks v1's "no startup permission prompts" (docs/research/platform.md) | no |
| Connection-history heatmap | persisted samples | none | **high**: today only 60 in-memory samples; needs a store, retention, daily/monthly aggregation and reset | BRIEF explicitly excludes daily/monthly history | no |
| Per-process ranking | `nettop -l 1 -J bytes_in,bytes_out` works **without root** (verified) | none | medium-high: poll/parse nettop, map pids to names, sort, keep the 1 Hz sampler cheap | BRIEF explicitly excludes it; also pulls in other processes' data | no |

Decision (2026-11-06): **all four stay in v2**; none moves into version one. v1's three main jobs are all done, and these widen the permission surface and add persistence without serving "现在网速多少、走的哪个网络". docs/BRIEF.md § Not in version one was reviewed and left unchanged — the brief and the backlog already agree. If the scope is ever widened, latency/Jitter is the cheapest first step (no permission, ICMP verified), but its number will read ~164 ms on this network, not the reference's 10 ms.

### S-024 Correct the active-interface selection
As the user, the island shows the interface actually carrying my traffic, not a background VPN heartbeat.
Screens: 01-island.png
Depends: S-005
Acceptance:
- [unit] A tunnel wins only when it is within the same order of magnitude as the busiest physical interface (e.g. ≥ 50%); otherwise the busiest interface wins.
- [unit] A 1 KiB heartbeat tunnel never displaces a physical NIC carrying 10x more traffic.
- [unit] A real VPN session (tunnel ≈ physical) still prefers the tunnel, so encapsulated bytes are not double-counted.
- [self] Live probe: over 8 consecutive 1 Hz samples the selected interface matches the busiest real channel; the displayed value stays within a few percent of Stats.
Status: done — [unit] 3 updated + 2 new TrafficTests cases, [self] 2 checks, and a live 8-sample probe; [manual] sustained-download comparison with Stats remains
Note: three existing TrafficTests cases encoded the old rule; their expectations were updated and two regression cases added (`backgroundTunnelsDoNotHijackBusyPhysical`, `kibHeartbeatDoesNotDisplaceBusyPhysical`), plus `realVpnSessionStillPrefersTheTunnel`. Counter parsing and unit formatting were both correct — the fault was the selection rule in `Traffic.active(in:)`, now gated by `tunnelDominance = 0.5`. Red/green verified: 3 assertions failed before the fix, 30/30 unit + 37/37 self-test after. See FIXLOG.

### S-025 Let the person choose the island's display (multi-display)
As the user, I choose whether the island sits on the notched display or on the main display, because no automatic rule handles every multi-display arrangement.
Screens: 01-island.png, 03-pill.png
Depends: S-002, S-014
Acceptance:
- [self] Settings > Display offers `Notched display` and `Main display (pill)` and persists the choice.
- [self] Changing the choice re-lays out the panel immediately, without a relaunch.
- [self] The layout reads the same store the picker writes (`placement follows the Settings store`).
- [snap] `Main display (pill)` renders the opaque capsule centred on a notchless display; `Notched display` keeps the left-only island.
Status: done — Settings picker + `applyPlacementChange()` + shared placement decision for launch and screen changes; 38/38 self-test; [manual] visually confirm both picker states on this Mac
Note (2026-11-06, user decision): auto-detection was built and reverted. On a multi-display Mac the built-in notched display becomes secondary, macOS clones the whole status-item row onto that menu bar, and the transparent flanks overlap it — `cloneClearance` (60 pt) is nowhere near enough and AX measurement is unreliable on 27.2, so no heuristic can reliably pick a display. The person chooses instead. A real fix likely has to wait for macOS 27.3 / the system Live Activity surface, which owns its own placement. External `defaults write` does not reach this ad-hoc signed app's preference store, so verify through the Settings UI, not the command line.

## M7 Geometry correctness (architecture review follow-up, 2026-11-06)

### S-026 Fix the dodge budget on a secondary notched display
As the user, the two-sided layout engages only when the status-icon run actually fits right of the cutout, on any display arrangement.
Screens: 01-island.png
Depends: S-020
Acceptance:
- [unit] On a secondary notched display (global x -1496..0), a 1000 pt status-icon run does NOT flip the layout to two-sided; the safe left-only state wins.
- [unit] On a primary display the budget is unchanged (744 pt for a 1496 pt screen), so hug / dodge decisions are identical there.
- [unit] The no-icons / hug / dodge / too-wide branches and every frame still match the live CGWindowList golden values.
- [self] The live island window still reads x=-1112..-828 on this two-display Mac.
Status: done — [unit] 2 new NotchGeometryTests cases (red/green: 2 assertions failed before), 43/43 unit, 39/39 self-test, 5 snapshots, live window unchanged
Note: found as an Observation while extracting NotchGeometry (docs/architecture-review-2026-11-06.md). `available = screenFrame.width - notchRight - flank` mixed a GLOBAL x with a RELATIVE width: 1496-(-668)-84 = 2080 pt instead of 584 pt on this Mac's secondary display. Fixed to `screenFrame.maxX - notchRight - flank`. See FIXLOG.

## M8 Menu bar overflow (2026-11-06)

### S-027 Step aside when macOS expands its hidden status icons
As the user, when I expand the menu bar's hidden status icons, the collapsed speeds hide like the app menu does, leaving the expanded icons legible and clickable.
Screens: 01-island.png, settings-light.png
Depends: S-025
Acceptance:
- [probe] `AXPress` on the overflow toggle flips `AXIdentifier` from `menu-bar-overflow-indicator` to `menu-bar-overflow-indicator-expanded`; the secondary display's icon run grows from leftmost -684 to -1310, covering the island at -1112..-828. Primary and secondary displays toggle independently. `CGWindowList` shows no change.
- [self] `AXExtras.isExpanded(identifier:)` parses both states; the Settings switch, model flag and view guard are wired; the app process reads the AX tree (`AX trusted = true`, identifier returned).
- [snap] With the overflow state set, `island.png` shows no speed text; with it clear, both clusters show with units.
Status: done — Settings > Display switch (off by default) + one-time Accessibility prompt + 1 Hz AX poll + `IslandView` guard; 45/45 self-test, 43/43 unit, 5 snapshots, overflow fixture snapshot
UX:
- Flow: Settings > Display > "Hide speeds when menu bar icons expand" -> turning it on prompts once for Accessibility -> expanding the hidden icons hides the collapsed speeds -> collapsing restores them
- Surface: no new window; the collapsed `flanks` simply stop rendering, so the transparent panel leaves the OS's icons visible and clickable
- States: off (default) = unchanged; on + collapsed = speeds shown; on + expanded = speeds hidden; no grant = speeds shown (never hidden on a stale guess)
- Words: English UI copy per GLOSSARY; "Accessibility" reuses the existing DodgeSettings label
Note: this reverses the earlier conclusion that 27.2 cannot detect the expansion. `AXExtras.iconFrames()` reads per-app `AXExtrasMenuBar` (empty on 27.2); the working path is MenuBarAgent's `AXWindows`, whose DIRECT children carry accurate global frames. The old `AXExtras.swift` comment had treated the nested `AXMenuBar`'s wrong-coordinate frames as the whole tree being unusable. `CGWindowList` shows no change on expansion, so AX is required. A 1 Hz poll runs only while the switch is on.
Grant note: re-signing the ad-hoc app drops its Accessibility grant (FIXLOG). `overflowIdentifier(on:)` tries the read directly instead of gating on `AXIsProcessTrusted()`, and `checkMenuBarOverflow()` asks once per launch when the read is denied, so the next poll takes effect without a relaunch.

## M9 App commands + overflow coverage (2026-11-06)

### S-028 Put Settings and Quit on the Card
As the user, I can open Settings and quit the app from the expanded Card, because the island is the only surface and there is no main window or menu bar to reach them from.
Screens: 02-expanded.png
Depends: S-006
Acceptance:
- [snap] Card footer shows `Settings…` and `Quit` with SF Symbols, separated from the data by a hairline, in both light and dark.
- [self] The Settings opener is wired; clicking `Settings…` collapses the Card and opens the Settings scene.
- [self] Clicking `Quit` calls `NSApp.terminate`; the Card's tap-to-collapse gesture does not swallow the buttons.
- [snap] Nothing is clipped at the bottom; the grid checks still pass.
Status: done — inline footer in `UI/CardView.swift`; `Island.cardHeight` 468 → 508
UX:
- Flow: click Island / ⌥⌘N -> Card expands -> `Settings…` collapses the Card and opens Settings; `Quit` ends the app
- Surface: inline footer row in the Card (adds actions to the only surface, not a modal/popover/sheet); `Divider` + two `Label` buttons
- States: same footer in light and dark (`Surface.islandSecondary` ink); no new empty/loading/error states — both commands are immediate
- Words: `Settings…` (ellipsis: opens another window), `Quit` (immediate), tooltips `Open Settings` / `Quit NetIsland`; English per GLOSSARY, Apple's words for system actions
- Access: `Label` supplies the spoken name, `.help` adds hover detail, 11 pt text, meaning not carried by color; buttons take priority over the Card's tap-to-collapse gesture
Note: `GLOSSARY.md` previously said "Quit lives in the Dock context menu" — updated, since the Dock is not discoverable from a menu-bar-only app.

### S-029 Cover overflow on every display, not just the island's
As the user, expanding hidden menu-bar icons hides the speeds whether I click the toggle on the main display, the secondary display, or a third-party menu-bar manager.
Screens: 01-island.png
Depends: S-027
Acceptance:
- [unit/self] `anyExpanded(in:)` is true when any identifier ends in `-expanded`, false when all are collapsed or unrelated.
- [probe] Expanding the PRIMARY toggle does not flip the SECONDARY toggle, but macOS clones the status-item row onto the secondary menu bar, so watching only the island's screen misses the overlap.
- [unit/self] `iconsReachLeft(of:on:)` compares the leftmost status-icon frame with the panel's left edge, so a third-party manager that replaces the system toggle is still detected.
Status: done — `AXExtras.overflowIdentifiers()` reads all MenuBarAgent windows; `iconsReachLeft` position fallback; 1 Hz poll unchanged
Note: live probe measured `win2 leftmost` -684 collapsed vs -1310 expanded (panel at -1112..-828), and the two displays' `menu-bar-overflow-indicator` identifiers toggle independently. See FIXLOG for the ad-hoc re-sign grant pitfall.

## M10 Dodge drift (2026-11-06)

### S-030 Keep the collapsed island from drifting after launch
As the user, the two speed clusters stay where they first appeared; they do
not jump to a different part of the menu bar a few seconds later.
Screens: 01-island.png
Depends: S-020, S-027
Acceptance:
- [unit] `layoutDecision` with the live measured run (occupied 338.5,
  leadingGap 91.5, notchRight 956.5) returns left-only / dodge 0, while a
  compact run (occupied 100) still dodges 108.
- [self] The live window reads `x=487..771 w=284` at 12 s and again at 22 s
  after launch — no drift — while `AXExtras.iconFrames()` still reports the
  same two icons (occupied 338.5), proving the grant and the 5 s dodge poll
  are active rather than silently skipped.
Status: done — cap the dodge at two flanks in `NotchGeometry.layoutDecision`;
  50 unit / 43 self-test / grid-lint; live window stable across two samples
Note: once Accessibility was granted (made durable by the stable signing
  identity), the 5 s `refreshDodge()` finally read per-app `AXExtrasMenuBar`
  frames — 微信 1048..1123 and Shadowrocket 1197..1295 on a 1728 pt display.
  `occupied` became 338.5 and `leadingGap` 91.5 (just under the 92 pt hug
  threshold), so the old rule computed `dodge = 346.5` and a 756 pt panel at
  631..1387, pushing the ↑ cluster onto other menu-bar speed widgets; the
  two-confirmation delay made it appear ~10 s after launch as a "drift".
  The 27.2 AX read only sees SOME of those widgets, so "the space past the
  run" is not actually empty. See FIXLOG.

## M11 Flexible island layout (2026-11-15)

User brief: the island's STYLE must be flexible — position and width are
user-selectable (straddle the notch, left-only, …; wide / medium / narrow),
with the measured-fit logic as the adaptive layer on top. Decisions made
2026-11-15: right-only position deferred to Later (little value); Wide =
values + IP + country + a speed-trend strip; default Auto + Medium, but the
auto width RECOMMENDS by measured room — enough room → Wide, tight →
Compact. Measurement evidence for all of this is the 2026-11-15 live probe
(docs/research/platform.md): on 27.2 the per-item windows are gone, but the
MenuBarAgent AX tree exposes the visible icon run with true screen frames —
so every position option has a real measurement source on every supported
version. ("As the user" phrasing per story.)

### S-031 Measure the icon run from MenuBarAgent's AX tree (27.2+)
As the user, the two-sided layout works again on macOS 27.2 — the ↑ flank
clears the visible icons instead of always retreating left-only.
Screens: 01-island.png
Depends: S-020, S-030
Acceptance:
- [unit] Chain filter (Kit): fed the live 25-child snapshot (15 visible
  icons tiling 1031.5..1708 with 8–16 pt gaps, the `menu-bar-overflow-indicator`
  button at 1006.5, 9 hidden items parked at 913..1023 overlapping the
  cutout), it returns exactly the tiling chain — frames intersecting the
  cutout zone and overlapping/parked frames drop.
- [unit] `MenuDodge.tick` on chain-measured extents: a compact run revives
  the two-sided hug; a run beyond the two-flank cap stays left-only (table
  cases, S-030 live numbers included).
- [self] On this 27.2 Mac with the grant: the dodge re-measures from the
  chain every 5 s; a compact run produces the two-sided frame spanning the
  cutout; expanding hidden icons still hides the speeds (S-027 path).
- [snap] At-rest flanks unchanged in light/dark (left-only default on
  crowded bars is preserved).
Status: done — 80 unit tests (14 new: chain-filter, tick-on-chain, and the
forced-toggle cases), 46 self-test checks (3 new, live on 27.2), release
build + restart. The crowded live bar (toggle gap 50 < flank+8, occupied
751.5) correctly stays left-only — the two-sided revival manifests on
compact runs (table cases from the same probe snapshot). Two defects found
by the live hover-state verification the user reported, both in FIXLOG:
MenuBarAgent's twin windows (source-level value-union merge) and the
partial per-app source outvoting the composite (sources are UNIONED, and
the overflow toggle is forced through the chain filter so the hug's gap
check sees it). The wing's leading-anchor fix rides with S-031's hover
snapshot (APP_SNAPSHOT_HOVER=1).
Note: the source ladder per version — 26 / 27.0–27.1: per-app
`AXExtrasMenuBar` + layer-25 windows (27.0.1 dodge verified live 2026-11-05);
27.2+: MenuBarAgent chain (probe 2026-11-15); left run via frontmost
`AXMenuBar` on every version (read 10..335 live on 27.2). platform.md's
"~320 pt offset" was a misreading of the parked hidden items, corrected
there. Third-party menu-bar managers are broken on 27 — we measure what is
VISIBLE, so managed/hidden icons need no special casing.

### S-032 Flank width tiers: Compact / Medium / Wide
As the user, I choose how much the flanks show: Compact keeps arrow +
number, Medium is today's readout, and Wide turns the bar into a tiny
dashboard — values, country + IP, and a mini speed-trend strip.
Screens: 01-island.png, 03-pill.png
Depends: S-003, S-012, S-016
Acceptance:
- [unit] `SpeedFormat` compact variant (arrow + 1 decimal, no unit) — table
  cases across magnitudes; Medium stays byte-identical to today's output.
- [unit] Wide composes from existing state only: cached GeoIP country/IP
  (no new queries) + the 60-sample ring for the mini strip; slot widths per
  tier are Layout constants feeding `NotchGeometry.islandFrame(slotWidth:)`.
- [snap] Three tiers × light/dark inside the 32 pt band; tabular digits; no
  jitter on digit roll; the pill (notchless) inherits the tiers.
Status: done — implemented 2026-12-26 (`NotchLayout.swift`, `IslandView.swift`
  Compact 56 pt / Medium 84 pt / Wide 128 pt with 12 pt mini sparkline strip
  from `speedWindow`, inherited by notchless pill 148 / 200 / 280 pt).
Note (user decision 2026-11-15): Wide's exact composition (one or two rows,
strip height) finalizes during implementation under the 32 pt budget,
snapshot-verified against the design system's section rhythm.

### S-033 Position picker + fit-based width recommendation
As the user, I pick where the island lives — Auto, Straddle, or Left flank —
and how wide it is; on Auto the app recommends by measured room: enough
space → Wide, tight → Compact, default Medium.
Screens: 05-settings (new), 01-island.png
Depends: S-031, S-032
Acceptance:
- [unit] Ladder verdict in Kit: chosen (position, width) → same position,
  width down one tier → position down (Straddle → Left) → hide-speeds gate
  (S-027/S-029 path); each step only when measurement proves collision; the
  never-cover-menus/icons invariant sits above every choice.
- [unit] Auto width = widest tier whose slot fits the measured flank budget,
  with the two-confirmation debounce governing transitions (enter degraded
  immediate, leave after two identical fits).
- [snap] Settings gains an Island section: Position (Auto / Straddle /
  Left flank) + Width (Auto / Wide / Medium / Compact) with mini previews,
  English copy, same picker style as Theme.
- [self] Crowd the bar → the ladder lands a safe frame; clear it → the
  chosen mode returns after two confirmations; no jumps in between (S-030).
Status: done — implemented 2026-12-26 (`MenuDodge.tick` width+position safety
  ladder with immediate narrow/leftOnly and 2-tick widen debounce, Settings
  Position & Flank width pickers, notchless hides Position picker).
Note (user decisions 2026-11-15): right-only deferred (Later list);
defaults Auto + Medium; notchless screens hide the position picker (pill is
the only position) but keep the width picker.

### S-034 Left-flank menu protection + event-driven remeasure
As the user, a frontmost app with long menus is never covered — the island
yields instead — and position/width re-evaluate the moment I switch apps,
not at the next 5 s poll.
Screens: 01-island.png
Depends: S-031, S-033
Acceptance:
- [unit] Left verdict in Kit: frontmost menu-run end (AXMenuBar) + clearance
  vs the island's left edge → response = width tier down, then the
  hide-speeds gate; table cases incl. the 335 pt ZCode run and a synthetic
  900 pt run.
- [self] Frontmost-change (NSWorkspace) triggers an immediate remeasure;
  screen-parameter changes re-read geometry; an AXObserver on MenuBarAgent
  is probed for push updates ([U] remote observe may be refused) — the 5 s
  poll stays as backstop either way.
- [manual] Rapid switching (Finder → Xcode → Safari) — clusters settle
  without jumping (S-030 stability holds).
Status: done — executed 2026-11-15 BEFORE S-033 by user call (the live
left-flank collision with a long-menu browser frontmost made it the
priority), so the response ladder is v1: the verdict routes to a SUPPRESS
gate (flanks render nothing, the overflow-expand treatment) and the
tier-down rung lands with S-033's ladder. 86 unit tests (6 new menu-guard
table cases incl. the live 335 pt run translated into fixture space and a
synthetic 900 pt run), 50 self-test checks (the frontmost run readable),
suppressed-state snapshot fixture (APP_SNAPSHOT_MENUCOLLIDE=1) captured
empty. The AXObserver push probe is DEFERRED, not refused: the frontmost
switch is the dominant trigger (menu titles rarely change while an app
stays frontmost) and the 5 s poll backstops the rest — revisit only if a
live gap shows. Live-collision report 2026-11-15: the fixed-field flanks
overlapped a browser's 帮助 menu; after this card the speeds yield instead.
Note: keep any NSStatusItem (pill) refresh low-frequency — frequent status
item updates hang MenuBarAgent on 27 (CodexBar#2306).

## M12 Card dismissal (2026-11-15)

### S-035 Dismiss the card without a second island click
As the user, closing the card costs nothing: a click anywhere outside it
collapses it at once — I never have to hunt for the notch strip. The card
stays open while I read it: pointer-away auto-dismiss shipped with this
story and was removed on the user's 2026-12-14 call (ported from
ux-fixes-no-notarize).
Screens: 02-expanded.png
Depends: S-006, S-028
Acceptance:
- [self] An expanded card stays open with no outside click; the real-event
  paths stay unarmed during automation (1 check, replaces the two
  away-grace checks).
- [manual] Click the desktop / another app / dead menu-bar space while the
  card is open — it collapses at once. Moving the pointer off the card does
  nothing, however long.
- [snap] Card fixture unaffected — dismissal never arms in snapshot mode.
Status: done — the report also exposed that the dodge gap's pass-through
stayed armed on the CARD (clicks in its x-range fell through, which is why
collapsing meant hunting for the notch strip); cleared on expand, FIXLOG.
Note: own-app clicks never reach the global monitor by design — the card's
own tap collapses, and the Settings window's controls keep working while
the card is up.

## M13 Flank source + totals reset (2026-11-15)

### S-036 Flank display source: total (default), split, active
As the user, the menu bar defaults to the MOST COMPLETE readout — the sum
across every interface (mixed wired + wireless, several wireless, tunnels:
Traffic measures each independently, so any mix reads as one total) — and
I can configure it in Settings: split by interface (one row per interface,
both directions WITH units + the name) or follow the active interface
alone.
Screens: 01-island.png, 06-settings
Depends: S-001, S-008
Acceptance:
- [unit] `Traffic.total` sums non-hidden interfaces and skips hidden ones
  (lo0/AirDrop never leak into the sum); empty → nil.
- [self] The source defaults to total when never set; the split rows render
  top-2 by current speed, name-ordered; the split snapshot fixture
  (APP_FLANK_MODE=split) captured the live mixed case (en0 + utun6 rows).
- [manual] Settings > Display > "Speeds show": switch total / split /
  follow-active — the flanks and the card headline follow; rapid switching
  settles.
Status: done — 87 unit tests, 51 self-test checks. The split rows forced
left-only (rows cannot straddle the cutout — MenuDodge.Context
.forceLeftOnly), and the S-034 guard verified live during the capture: a
long-menu browser frontmost yields the speeds even in split mode. Badge
fix riding along: multiple wireless interfaces each get the Wi-Fi badge
via the CoreWLAN interface set (previously only the active one did).
Note: split rows cap at two (the 32 pt band); the card keeps the full
stable breakdown. Mode switch applies at the next 1 Hz sample.

### S-037 Totals reset with a persisted baseline
As the user, the card's Total Download/Upload (kernel counters since boot
across non-hidden interfaces — 64-bit, no overflow, VPN traffic counted on
both the tunnel and its physical carrier) can be zeroed with a reset
control, and the count then runs from the reset point.
Screens: 02-expanded.png
Depends: S-001
Acceptance:
- [self] A reset zeroes the displayed totals and stamps the reset date; the
  persisted baseline survives relaunch (52 checks, 1 new).
- [snap] The card shows the Reset row with the "since HH:mm" window chip
  after a reset.
Status: done — raw totals below the baseline (reboot, Wi-Fi off/on, adapter
unplug: the kernel resets those counters) re-anchor the baseline so the
display never goes negative; the reset button sits under the totals rows.

## M14 System island (Live Activities) — 2026-11-30

### S-038 System-island toggle: immediate, one readout, change-only
As the user on macOS 27.3+, I can turn on "Show speeds in the system
island" and the system's menu-bar pill / Dynamic Island takes over the
collapsed readout at once — our flanks go quiet and click-through, the
card still opens (click-through panel, ⌥⌘N, Card footer). Turning it off
restores the flanks immediately. Design decisions and trade-offs:
docs/DESIGN.md "System island"; research: docs/research/system-island-adaptation.md.
Depends: S-001
Acceptance:
- [self] The toggle reaches the model without relaunch; the collapsed
  panel is click-through while active and takes the mouse back for the
  card; unchanged payloads never cross the seam (6 new checks).
- [beta] On macOS 27.3: pluginkit enumerates the extension; the pill
  renders; Energy impact of change-only updates stays Low.
- [hardware] On an OLED MacBook Pro: the activity renders in the real
  Dynamic Island.
Status: code done 2026-11-30 — extension entry fixed (@main WidgetBundle,
executable link, principal class); hosting verification waits for a
27.3 beta machine (this Mac runs 27.2.1).

### S-039 Menu bar speed item (iStat-style)
As the user, I can turn on "Show speeds with the menu bar icons" and get a
compact two-row readout (↓ over ↑) in the system status area beside the
other icons — alongside the island and the optional system-island pill,
never instead of them. Clicking the item opens a small menu (Open Card
⌥⌘N, Settings… ⌘,, Quit NetIsland ⌘Q).
Depends: S-001
Acceptance:
- [self] Toggle on creates the status item and it shows the same formatted
  values the model publishes; toggle off removes it; the item carries the
  action menu (6 new checks).
- [snap] Settings shows the toggle in the Menu bar section.
- [manual] The readout renders legibly in light and dark menu bars; values
  move at 1 Hz with the island.
Status: code done — MenuBarReadout (NSStatusItem + custom two-row view),
Settings toggle `menuBarItem`, model publish on the 1 Hz tick.

### S-040 System-island dropdown: stable compact readout
As the user, the Live Activity pill in the menu bar keeps a FIXED width
(the numbers never shift the row) and shows both directions (↓ and ↑);
clicking it opens the system dropdown with the same readout instead of an
empty container.
Depends: S-038
Acceptance:
- [self] The activity snapshot carries the card payload (graph samples,
  rows, totals, peak) and stays change-only (1 new check; S-038 checks
  updated).
- [manual] The pill width is constant across idle/hot speeds; both arrows
  visible.
Status: delivered (2026-12-18) — compact slots mirror
Island.flankPairWidth/flankUnitWidth (same 11 pt font), fixed width and
both arrows verified on the live menu bar. PARKED: putting the full island
card inside the dropdown is blocked — the first ActivityConfiguration
closure renders both in the menu bar row and in the dropdown with no
reliable way to tell the surfaces apart (a GeometryReader probe never
fires for the menu bar row), so a card there renders clipped. Anatomy and
re-entry conditions: ActivityKit/README.md "Menu-bar anatomy".

### S-041 Out of the system's way: no sleep blocking, fullscreen pauses sampling
As the user, NetIsland must never keep my Mac from sleeping, and while a
fullscreen app owns the screen the sampler pauses entirely — it is a
small widget, not a system service.
Depends: S-001, S-013
Acceptance:
- [self] `beginActivity` no longer carries `.idleSystemSleepDisabled`
  (`.userInitiated` only — App Nap protection for the visible island).
- [self] The activity snapshot seam stays change-only with the fullscreen
  pause in place.
- [manual] The Mac idles to sleep with NetIsland running; a fullscreen
  video session pauses the sampler (no menu-bar re-renders — chronod log
  silent) and the island returns within 1 s of leaving fullscreen.
Status: code done 2026-12-19 — `.idleSystemSleepDisabled` removed; the
fullscreen flip pauses the sampler timer and wakes on
`NSWorkspace.activeSpaceDidChangeNotification` (space switches fire on
fullscreen enter AND exit). Single-display scope: an external display's
pill would freeze during the built-in screen's fullscreen — acceptable
for v1.

## Final manual checklist (v1 code-complete, 2026-11-06)

All 30 stories are done. Every acceptance line that can be automated is
covered by 49 unit tests, 42 self-test checks, 5 light/dark snapshots,
`grid-lint` and `check-layout`. Nothing below is blocked by missing code —
each needs a different network/hardware, a real pointer, time, or an OS
update. **There is no further automated work for version one; it can ship.**

Resolved on this Mac (removed from the checklist; evidence in the log):
- **S-023** scope decision — made and recorded (`47193ae`): all four extra
  readings stay in v2, `docs/BRIEF.md` reviewed. Not an open decision.
- **S-027** grant + live expand/collapse — Accessibility was granted and the
  live AX poll was verified end-to-end: island AX text elements go 1 → 0 → 1
  across collapsed / expanded / restored. Signing now uses a stable local
  identity, so the grant survives `./build.sh` rebuilds (verified).
- **Snapshot harness** — the one-time `could not create image from rect` on a
  two-display Mac was intermittent display/window-server state; the same
  arrangement later produced all 5 pages. Retry, no code fix needed.

### Known limitation (accepted, 2026-11-06; drift fixed by S-030)
In the collapsed state on a crowded menu bar, the two transparent speed
clusters sit immediately beside the frontmost app's trailing menu item and
other menu-bar speed widgets: `帮助 2.3 KB/s  ↑ 10.3 KB/s` with a second
widget's `115.8 KB/s` touching our `↑` cluster. This is the left-only
anchor's inherent trade-off on 27.2 — the OS owns that strip and per-item
extents are not measurable here. S-030 keeps this frame STABLE: the dodge
timer no longer widens the panel, so the clusters no longer jump elsewhere
after launch. Both escapes still apply: expanding the hidden icons hides the
speeds (S-027/S-029, live 1 → 0 → 1), and Settings > Display >
`Main display (pill)` gives the readout its own opaque surface (S-025).

Superseded 2026-11-15: per-item extents ARE measurable on 27.2 — the
MenuBarAgent AX tree exposes the visible run with true screen frames
(docs/research/platform.md probe). M11 (S-031) builds the measurement
source; S-033/S-034 turn this trade-off into the user-selectable ladder.

## M15 Online updates (2026-12-23)

### S-042 Check for and install signed updates
As the user, NetIsland offers newer releases from a signed update feed and installs them with one click — nothing unsigned ever runs.
Screens: settings-light.png / settings-dark.png (Updates section)
Depends: —
Acceptance:
- [unit] Manifest verify: a valid Ed25519 signature passes; a tampered field, wrong key, unknown format, or bad base64 is refused. Version rule: strictly newer only (build breaks version ties). Evaluate: https-only release URL, feed-host pinning, older/equal → nil. Stage/install round-trips against a real ditto zip with ad-hoc codesign.
- [self] SelfTest: a manifest signed by a live key verifies, a tampered one is refused, the version rule holds. Auto-check runs at launch and on a 24h timer while the app stays running, at most once a day, silent on failure.
- [snap] The Updates section renders in Settings light and dark.
UX:
- Flow: Settings > Updates "Check for Updates" (or menu bar item / app menu ⌘U) -> Checking… -> "You're up to date." or "NetIsland X is available." -> Download and Install -> Restart to Install -> app relaunches into the new version
- Surface: inline section in Settings (form row states); menu-triggered results speak through alerts since the Settings window may be closed
- States: unconfigured copy shows one caption line; checking and downloading show a small progress; errors show inline with a warning icon and the same buttons retry
- Words: "Check for Updates", "Download and Install", "Restart to Install", "You're up to date.", "Check for updates automatically"
- Access: every state is text plus standard controls (VoiceOver reads them); errors carry a word, not color alone
Status: done — [unit] UpdateTests + [self] SelfTest update checks + [snap] settings-light/dark.png; live on GitHub Releases, with a real 0.1 -> 0.2 install verified (docs/RELEASE.md)

### A. Needs a different network or hardware (not available on this Mac)
- [ ] **S-001** Large download vs Stats — need a link sustaining >10 MB/s; this Clash TUN tops out at <0.1 MB/s. Start a download; island and Stats must agree within a few percent.
- [ ] **S-005** VPN on — enable a tunnel; island must follow the utun/ppp interface, not the physical NIC.
- [ ] **S-008** Plug/unplug ethernet, toggle Wi-Fi — a row must appear/disappear within one poll.
- [ ] **S-011** Switch Wi-Fi networks — region refreshes within seconds, no Location Services prompt.
- [ ] **S-014 / S-025** In Settings > Display, switch to `Main display (pill)` and confirm the opaque capsule sits centred on the external display with no fake notch bar; switch back to `Notched display` and confirm the island returns.
- [ ] **S-019** Icon at 32/128/256/512 pt — run `tools/icon_review.sh` and eyeball every size.
- [ ] **S-022** On a network that gives a global-unicast IPv6, confirm the IPv6 row appears, truncates in the middle, and copies the full literal — this Mac currently has none, so the row cannot be snapshot-verified here.

### B. Needs a real pointer, computer use, or a different OS build
- [ ] **S-002** Hover wing / zone / gap — hover notch zone and left flank → black material; hover gap and arrows → stays off; gap clicks fall through without expanding.
- [ ] **S-002** Two-sided flanking layout — needs an OS/build where the icon run is measurable (see S-020); 27.2 defaults to left-only.
- [ ] **S-004** Repeated relaunch — quit/open several times; exactly one island window, no stale values.
- [ ] **S-006** Spring feel — expand is a width spring ≈0.4 s; collapse is one piece: the content fade (0.15 s ease-out) rides the 0.35 s shrink, the content never reflows, never opacity-only.
- [ ] **S-007** Partial curve — open the card before 60 s of samples; expect a short curve, not a blank graph (snapshots seed a full minute).
- [ ] **S-010** Physical click on an IP row — pasteboard holds the shown IP, card stays open, "Copied" flashes.
- [ ] **S-012** Hover region slot — same pointer setup as S-002.
- [ ] **S-013** Fullscreen video — island disappears, returns within 1 s on exit.
- [ ] **S-015** ⌥⌘N from another app — fires once per press, never types into the frontmost app (computer use).
- [ ] **S-016** Dimmed digits — legible in both light and dark menu bars on a quiet network.
- [ ] **S-017** Second system accent — `APP_ACCENT=<id> tools/snap.sh`, compare contrast and curves.
- [ ] **S-020** Live dodge — with Accessibility granted, a compact icon run still dodges past it (unit-tested); a long run falls back to the stable left-only layout (S-030). On a build with reliable icon measurement, confirm the ↑ flank clears the run and the gap stays clickable.
- [ ] **S-024** Run a sustained download and compare the island with Stats/iStat — values must agree within a few percent (the 1.0 KB/s vs 132 KB/s gap should be gone).
- [ ] **S-021** Run the Card flow keyboard-only and with VoiceOver, plus Accessibility Inspector — section headers are headings, headline and Curve have spoken labels, Connection does not rely on color.
- [ ] **S-028** Physically click `Settings…` and `Quit` in the Card footer — Quit actually ends the app; the tap-to-collapse gesture does not swallow the buttons.

- [ ] **S-031** On 27.2 with the grant: a compact icon run revives the two-sided hug spanning the cutout; expanding hidden icons still hides the speeds.
- [ ] **S-032** Eyeball all three width tiers light/dark on the island and on the pill.
- [ ] **S-033** Settings Island pickers: exercise every position × width combination; crowd the bar and watch the ladder land safely, then clear it.
- [ ] **S-034** Long-menu frontmost app (Xcode-class menus) — the island yields; menus are never covered.

- [ ] **S-035** Card open: click the desktop or another app → collapses at once; pointer away → collapses after ~2.5 s; returning within the grace keeps it open.

### C. Needs time
- [ ] **S-018** 30 min collapsed idle on battery — Activity Monitor Energy impact ≤ Low, no animation wakeups.

### D. Needs macOS 27.3 (not a v1 acceptance line; informational)
- [ ] System Live Activity rendering — ActivityKit/README.md upgrade checklist. Blocked on the 27.3 hosting surface, and on this Mac (MacBookPro18,2 / M1 Max) lacking OLED Dynamic Island hardware. Not a v1 goal; see docs/research/dynamic-island.md.

## Later (v2 candidates)
- Right-flank-only position — mirror of left-only; deferred 2026-11-15 (little value, geometry + measurement ready if wanted). (S-033)
- Per-process network usage ranking — `nettop` works without root; cost is polling/parsing and pid→name mapping. (S-023)
- Wi-Fi SSID/RSSI details — needs a Location Services prompt and a new Info.plist key; breaks v1's no-prompt rule. (S-023)
- History graphs + daily/monthly totals reset — needs persisted samples; today only 60 live in memory. (S-023)
- Latency & connectivity checker — ICMP 164 ms / HTTP RTT 57 ms both reachable with no permission. (S-023)
- Threshold / IP-change notifications.
- Unit settings (bytes vs bits).
- Shortcuts / CLI support.

## Dropped
- Accounts, sync, telemetry/analytics — single-user local app.
- Paid licensing/subscription — v1 is personal use.
- Private-API notch tricks (CGS window hijacking) — breaks App Store eligibility.
- Fake notch overlay on non-notched displays — covers real content, category antipattern.
## M16 Notch peek (2026-12-26)

### S-043 Make the notch read as clickable
As the user, I never noticed the notch island could be clicked at all.
Hovering the notch now slides the strip down one line — the day's totals
on the left, "点击展开" (Click to expand) with a chevron on the right —
and the whole strip becomes clickable; clicking opens the full card.
Moving the pointer away retracts the peek on its own; the expanded card
still closes on outside clicks only (S-035 untouched). While peeking, the
dodge gap pass-through stands down so clicks and hover in its x-range
land on the island.
Depends: S-006, S-031
Acceptance:
- [self] In notchLeft, arming the hover grows the panel by the hint row
  and disarming restores it (2 checks, frame-polled).
- [manual] Park the pointer on the notch — the strip slides down one line
  with the hint; move away — it retracts; click — the full card opens.
  Works while a dodge layout hides icons behind the strip.
- [snap] Collapsed fixtures unchanged — the peek never arms in snapshot
  runs.
Status: done — peek derives from the existing hover state, the frame
springs through Motion.retractResponse in both directions, and the
collapse landing re-derives the peek so a pointer parked on the strip
re-peeks after the card closes.

