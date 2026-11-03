# Features

Research for NetIsland. Done 2026-11-03.
[V] verified in a source, [K] from knowledge, [U] unverified, test first.

## Findings

### Stats (exelban/stats, MIT) [V](https://github.com/exelban/stats — Modules/Net/main.swift, settings.swift)
- Menu bar widgets: two-line up/down speed text, chart widget, template text (`$addr.public/V4/V6/private`, `$addr.countryCode`, `$addr.flag`, `$wifi.ssid/RSSI/transmitRate`, `$upload/$download` + totals, `$icmp.latency`).
- Per-interface selection with autodetection; separate rate vs size units (byte/bit, auto).
- VPN mode toggle — auto-detects tap/tun/ppp/ipsec scoped proxy and reads the VPN interface correctly.
- Widget activation threshold: hide speeds below N MB/s (idle silencing).
- Public IP from author's own API, configurable refresh; dropdown: totals, public/private IPs v4+v6, DNS, interface + Wi-Fi details (SSID needs Location Services).
- Connectivity checker (ICMP/HTTP, latency + jitter); top-N processes by network usage (default 8); notifications, usage reset intervals.

### iStat Menus 7 (Bjango) [V](https://bjango.com/mac/istatmenus, https://bjango.com/help/istatmenus6/network)
- Real-time bandwidth text + graphs in menu bar; hide idle interfaces; combined multi-sensor item.
- Dropdown: history graphs, per-app bandwidth breakdown, connection info, public+private IP, connectivity indicator; customizable/reorderable rows and colors.
- Notification rules: public IP change, connection down, throughput thresholds.

### NetWorker [V](https://networker-pro.macupdate.com, https://apps.apple.com/us/app/networker-pro/id1163602886)
- Menu bar modes: speed / traffic totals / both; hideable arrows; refresh interval down to 0.25 s; adapter picker; auto-start.
- Dashboard window: traffic charts with hover values, per-adapter page, traffic history daily/weekly/monthly/yearly.
- Per-process speed measurement (v11+); public IP + connection info window; IPv6.

## Feature matrix

|Feature|Stats|iStat Menus|NetWorker|Version one?|
|---|---|---|---|---|
|Compact live up/down text|✔|✔|✔|**Yes — the product**|
|Notch-area placement|✘|✘|✘|**Yes — the wedge**|
|Auto unit scaling + stable digits|✔|✔|✔|Yes|
|Per-interface auto-select (VPN-aware)|✔|✔(filter)|✔|Yes|
|Public IP + country/region (flag)|✔|✔|✔|Yes (geo-IP region)|
|Click-to-expand detail view|✔ popup|✔ dropdown|window|Yes|
|Per-interface rows in detail view|✔|✔|✔|Yes|
|Live graph in detail view|✔|✔|✔ (dashboard)|Yes|
|Session/daily totals|✔|✔|✔|Yes|
|Top processes by traffic|✔ (8)|✔ per-app|✔|No — v2|
|Wi-Fi SSID/RSSI detail|✔|✔|✘|No — v2 (needs Location prompt)|
|History graphs (d/w/m/y)|✔ totals+reset|✔|✔|No — v2|
|Notifications (thresholds/IP change)|✔|✔ rules|✘|No — v2|
|Connectivity/latency check|✔|✔|✘|No — v2|
|Idle threshold silencing|✔|✔|✘|Yes|
|Fullscreen auto-hide / notchless fallback|✘|✘|✘|**Yes — table stakes for notch apps**|

## Decisions
1. **VPN-aware interface auto-detection in v1** — wrong numbers destroy trust; notch users are VPN-heavy; Stats' tap/tun/ppp/ipsec approach is proven [V](Stats settings). Planned test: enable a VPN, compare NetIsland speed with Stats on same interface.
2. **Idle threshold + auto unit scaling in v1** — keeps notch calm, standard in all three leaders [V](Stats, iStat).
3. **Expanded panel = up/down, totals, public IP + region/flag, per-interface rows, live graph. Top processes deferred to v2** — it is the detail value proposition of all three leaders, but needs per-process APIs (secondary scope) [V](feature table).
4. **Fullscreen auto-hide + notchless fallback ship in v1, not later** — top functional complaint of the notch category [V](reviews.md).

## Open questions
- [U] Per-process traffic in a sandboxed app (for v2) — needs NEFilterDataProvider or private APIs; verify feasibility before promising it.
