# Design plan

NetIsland design per mac-design. Done 2026-11-03. Tokens: `design/DESIGN-SYSTEM.md`.

## Archetype
Overlay notch island (one always-on borderless surface pinned top-center) + a Settings window.
No sidebar, no document window. The toolbar/sidebar rules apply to Settings only.

## Information architecture
Two states, no navigation:
1. **Island** (collapsed): speed + region, always visible.
2. **Card** (expanded, click): graph, interface rows, totals, IPs.
No pages, at most one level.

## Command map
| Action | Surface | Shortcut |
| --- | --- | --- |
| Expand / collapse card | click island, click again | global ⌥⌘N |
| Collapse card | Escape (island window key monitor) | Esc |
| Quit | Dock menu + App menu | ⌘Q |
| Settings | App menu | ⌘, |

No other menus in v1: the island is not a menu-bar extra; there is no status item menu.

## Empty states
- Island before first poll: island does not render yet (no placeholder flash).
- Card graph < 60 s: partial curve, never a blank card.
- Region unknown / offline: region omitted, speeds stay.
- No non-hidden interfaces: one quiet row "No active interfaces".

## Feeling
**Calm glance.** Collapsed island is silent: no animation, one 1 Hz value change with a
numeric roll only. The card is the only animated moment (spring expand, staged quiet
collapse). No loops, no pulses, nothing that costs battery.
