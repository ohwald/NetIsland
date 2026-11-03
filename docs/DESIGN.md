# Design plan

NetIsland design per mac-design. Done 2026-11-03. Tokens: `design/DESIGN-SYSTEM.md`.

## Archetype
Overlay notch island (one always-on borderless surface pinned top-center) + a Settings window.
No sidebar, no document window. The toolbar/sidebar rules apply to Settings only.

## Information architecture
Two states, no navigation:
1. **Flanks** (collapsed): ↓download left of the notch, ↑upload right —
   native menu-bar ink, the notch itself never painted over. Hovering
   materializes the black island (with the region in the notch area).
2. **Card** (expanded, click): graph, interface rows, region, public IP,
   totals.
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
**Calm glance.** The flanks are silent native text: no animation, one 1 Hz
value change with a numeric roll only. Hover materializes the island
(a 0.12 s cross-fade — materialize, don't slide). The card is the only
animated moment (critically damped spring expand, staged quiet collapse).
No loops, no pulses, nothing that costs battery.
