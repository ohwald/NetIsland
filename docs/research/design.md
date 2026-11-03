# Design

Research for NetIsland. Done 2026-11-03.
[V] verified in a source, [K] from knowledge, [U] unverified, test first.

## Findings

### Notch apps: compact vs expanded
- NotchNook: panel parked under the notch, expands on pointer reach; expanded holds media controls, file shelf, widgets; notchless/external displays get a floating pill with identical functions [V](https://notchbay.com/blog/notchnook-for-mac).
- Measured notch geometry: 220×38 pt (16″ MBP), 185×32 pt (14″) [V](https://notchbay.com/blog/notchnook-for-mac).
- boring.notch: compact slim notch-shaped bar; hover or click expands to a card; "autohide in fullscreen" setting; hide-entirely option on non-notch displays [V](https://github.com/TheBoredTeam/boring.notch/issues/137, /313).
- Dynamic Lake changelog shows "notch stuck on hover size" — hover-expand needs careful exit handling [V](https://www.dynamiclake.com/changelogoldversions).
- Implementation pattern (open-source reference): black NSPanel, `NotchShape` with concave top "ears" (r≈10) + convex bottom corners (r≈16), frame from `screen.frame` (not `visibleFrame`), collection behavior `.canJoinAllSpaces, .fullScreenAuxiliary`. Expand = spring width animation (response 0.35, damping 0.75); hide = staged collapse (content → 0.25 s shrink → 0.65 s orderOut). Animate width, never opacity [V](https://github.com/fayazara/macos-app-skills/blob/main/notch-ui/SKILL.md).
- Alcove users request disabling hover-expand in fullscreen [V](https://github.com/henrikruscon/alcove-releases/issues/412).

### Network monitor layouts
- OtterStat popover: Download/Upload speeds, historical chart (1h/24h/7d/30d), local+public IP, per-interface rows with type classification (Wi-Fi/Ethernet/VPN) and per-interface IP. Menu bar modes: text / graph / text+graph; auto units recommended [V](https://otterstat.com/docs/network).
- Speed text conventions: ↑/↓ arrows, download listed first, auto-scaling units, 1 decimal, monospaced digits to avoid jitter [K]; Mole/Stats two-line pattern: small 7 pt light label over regular 12 pt value [V](https://mole.fit/blog/mole-menu-bar-redesign).
- HIG: menu bar 24 pt; menu-bar extras may be hidden when space runs out [V](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar).

### Fullscreen / mirroring / notch-less
- Menu bar hides in fullscreen; notch apps commonly auto-hide there, with a setting to keep it [V](boring.notch #137, alcove #412, HIG going-full-screen).
- Notch detection: `screen.safeAreaInsets.top > 0`; notchless → floating pill (NotchNook, NotchBay) [V](fayazara skill, notchbay).
- Mirrored non-notched display: fake black notch overlay would cover real content — treat mirrored screens as notch-less [U/K].

### Keyboard shortcuts
- iStat Menus: user-assignable global hotkeys to open/close dropdowns [V](https://bjango.com/help/istatmenus7/hotkeys). Notch apps are pointer-driven; no documented expand shortcuts [V/K].

## Decisions
1. **Compact state = black notch-shaped bar flush with the notch, one row: `↑x.x ↓x.x` with auto units + tabular digits** [V](category signature, Mole two-line pattern). Planned test: screenshot compare against notch geometry on 14″/16″.
2. **Expand = spring width animation (0.35 s), staged collapse; hover peeks, click pins; width never opacity** [V](fayazara notch-ui skill). Test in v1 probe build.
3. **Expanded card 300–360 pt wide: live dual-line graph, per-interface rows (type, IP, region), session totals** [V](OtterStat layout).
4. **Fullscreen: auto-hide by default; notchless/mirrored displays: floating pill fallback** [V](category complaints). Planned test: fullscreen video app + external display probe.
5. **Global hotkey for expand/collapse in v1** — cheap, iStat-proven pattern [V](iStat hotkeys help).

## Open questions
- [U] Window level that renders above fullscreen spaces without stealing key focus (`.statusBar` vs `CGShieldingWindowLevel`) — probe both in a throwaway window test.
