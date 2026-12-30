# Changelog

All notable changes to NetIsland are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Security
- Diagnostics path scrubbing now collapses full `/Users/<name>` segments
  (usernames with spaces, quotes, or non-ASCII) and the process home
  directory via `NSHomeDirectory()`, so usernames do not leak into issue
  bodies or shared crash archives.
- Update manifests can carry an optional `notesSignature` so release notes
  are Ed25519-covered without invalidating already-published `latest.json`
  files; `tools/sign_update.sh` signs notes on new releases.
- The self-updater refuses oversize manifests, GeoIP bodies, and release
  zips; GeoIP responses must stay on HTTPS after redirects; staged updates
  from Developer ID builds pass `spctl` before replacement; `nettop` samples
  time out and cap stdout size.
- CI/GitHub Pages workflows declare minimal `permissions`; the static site
  sends a Content-Security-Policy and prefers `textContent` over `innerHTML`
  where markup is not required.

### Changed
- README, the site, the string catalogs, the bug-report form, and
  `docs/APP-STORE.md` now describe the 0.6.1 capsule, its panel, and
  macOS 27.3. Unused Settings screenshots and Dynamic Island spec drawings
  that still showed the old notch surfaces are removed from `site/shots/`.

### Fixed
- Settings > More > Updates now shows, in the page itself, that diagnostics
  stay on this Mac and that Report a Problem opens a public GitHub issue.
  The bug-report form, README, and contributing notes point at that path.
  English and Chinese copy for a dirty last session and for the Wi-Fi
  Location prompt now match, and a Chinese system locale gets Chinese
  instructions in the pre-filled issue. The site no longer reads as if the
  local traffic breakdown were off by default. A second launch no longer
  reports that the last session crashed while the first copy is still
  running.

## [0.6.1] - 2026-12-30

NetIsland is now the Live Activity capsule in the menu bar and nothing else.
The notch flanks, the floating pill, the menu-bar icon readout and the
expanded detail card are gone; what they showed moved into the panel that
opens under the capsule. macOS 27.3 or later is required.

### Added
- **The capsule's panel.** Click the capsule: download and upload with the
  minute's peak, the network and its region, the 60-second curve, the
  traffic breakdowns, a row per interface with its address and speed, this
  session's traffic with a reset, today's / this week's / this month's
  usage, and the IPv4, IPv6, public and MAC addresses (click one to copy).
  At the bottom, Settings and Quit — the capsule has no menu of its own.
  Without the traffic sampler (the App Store build, or the nettop option
  off) there is no tab bar, so no tab is a dead end.
- **Capsule notices.** For three seconds after the network changes, the
  capsule says what changed instead of the speeds: "Recovered", the new
  network's kind, an orange "Hotspot" on a metered one, a dropped VPN, a
  Wi-Fi network's new name. Recovery and network change are on by default;
  VPN and Wi-Fi name are off (Settings > Display > Capsule notices). The
  Wi-Fi name notice needs Location permission, which its switch asks for.
- The capsule is replaced a quarter of an hour before the system's
  eight-hour limit would end it, and comes back when the system loses it.
  macOS refuses a capsule asked for while the Mac is asleep, so it is
  asked for again the moment the screen is unlocked or turned on. The
  renewal's minute check keeps its minute while you are away.
  Removed twice in a row, it stays away until Settings > Display says
  "Show Again".
- While macOS has Live Activities off for NetIsland, nothing is asked for,
  and Settings says so with a button to System Settings.
- Opening NetIsland again in Finder or Spotlight opens Settings.
- `tools/selftest.sh` and `tools/snap.sh` run a hermetic copy
  (`tools/hermetic-copy.sh`) that shares nothing with the NetIsland in the
  menu bar and never asks for a capsule. `NI_SANDBOX=1` tests a store build
  inside the sandbox. `APP_SNAPSHOT_PAGES=panel tools/snap.sh` draws the
  panel's states off screen. `tools/check-strings.sh` checks that both
  catalogs carry the same keys.
- `tools/capsule-test-copy.sh` puts a build beside the installed NetIsland
  with an identity of its own, to try its capsule on the real menu bar;
  `tools/capsule-tree.swift` reads the capsule and its panel from the
  Accessibility tree.
- The store build carries the Location entitlement, so a sandboxed install
  can be asked for the Wi-Fi network name.

### Changed
- macOS 27.3 or later is required (`LSMinimumSystemVersion`). A binary
  started by hand on an older system says what it needs and quits.
- Settings loses the display mode, notch layout, dodging and Accessibility
  controls and "Collect only while panel is open".
- The capsule reads "Offline" instead of "Off" while the network is down.
- The app never asks for Accessibility.
- On a Dynamic Island the expanded layout follows Apple's 160 pt: speeds
  either side of the network, the curve with a line of figures, and the
  breakdown tabs.

### Removed
- The notch island with its collapsed and expanded states, the floating
  capsule for displays without a notch, the menu-bar speed readout, the
  expanded detail card, the `⌥⌘N` hotkey, and the menu-bar icon dodging and
  overflow hiding.

### Fixed
- "VPN tunnel disconnected" could never fire on a real Mac: the split
  tracker never forgot a tunnel once it had carried traffic. A tunnel that
  leaves the interface list is now gone; one that stays, idle, is still
  connected.
- The first speed reading after sleep or after leaving a fullscreen space
  no longer divides traffic by the pause duration.

## [0.6] - 2026-12-26

### Added
- `tools/release.sh` cuts a release in one command — build, notarize,
  staple, sign, verify — and stops unless Apple has notarized the build.
- "Report a Problem…" (⌥⌘B) in the app menu and the menu bar menu.
- Issue forms, a pull request template, Dependabot for GitHub Actions, a
  Contributor Covenant, and GitHub Actions pinned by commit.
- Downward notch peek on hover: a live download-speed readout with region
  and a click invite appears below the island while it is collapsed.
  Expanding from the peek reverses the collapse spring mid-flight, the
  frame spring retains velocity across state changes, and a 120 ms
  hover-exit hysteresis prevents flicker; the peek waits 90 ms for the
  pointer to rest, so brushing the notch on the way to a menu bar icon
  does not pop it, and the pointer can move down onto the peeked row and
  click it. `Esc` dismisses the card while NetIsland is the frontmost app.
- The menu bar readout and the Live Activity capsule are localized.
- Opt-in network insights, all OFF by default with no vendor lock-in:
  - A pure-Swift MaxMind DB format v2 reader (`MMDBReader`) so you can
    bring your own offline `.mmdb` file for peer-IP country lookup.
  - Public IP and region via a user-chosen HTTPS endpoint.
  - Reverse DNS and latency RTT probes to a user-specified `host:port`.
  - All optional requests use ephemeral `URLSession` sessions with zero
    disk cache, and the local `nettop` sampler is decoupled from external
    requests.
- Daily, weekly, and monthly traffic history with a configurable billing-cycle
  start day (`UsageHistory`, `UsageLedger`).
- Speed unit choice, including bits per second (`SpeedUnit`, `SpeedFormat`).
- Local notifications for connection changes, public IP changes, and VPN
  drops (`LocalNotifier`).
- Refresh interval choice and an on-demand `nettop` sampler
  (`RefreshInterval`, `NetworkTelemetrySampler`).
- Optional Wi-Fi signal details in the expanded card, off by default
  (`wifiSignalEnabled`, CoreWLAN).
- Notch width tiers and a notch position choice (`widthTier`,
  `notchPosition`).
- Diagnostics zip export from the menu bar and a pre-filled GitHub issue
  (`DiagnosticsSupport`, `DiagnosticsReport`).
- Unsolicited `netisland://reset/confirm` URLs are blocked.
- GitHub Actions CI running `swift test`, `grid-lint`, and `check-i18n` on a
  macOS 26 runner.
- A daily release-download snapshot workflow appending to
  `stats/downloads.csv`.
- `CONTRIBUTING.md` and a refreshed `ARCHITECTURE.md`.
- Site i18n repair and a `make_dmg.sh` version fix.
- The site lists usage history, local alerts, the notch peek, and the
  refresh interval.

### Changed
- NetIsland no longer keeps the Mac awake. Since 0.1 it held a
  `PreventUserIdleSystemSleep` assertion for as long as it ran.
- Lower idle cost: interface names come from the counters read itself,
  addresses are re-read at most every 5 s or when the network changes,
  unchanged values are not re-published, the icon-dodge poll backs off to
  30 s while the menu bar has room, and each icon frame costs one
  Accessibility call instead of two. Measured back to back with the Time
  Profiler, idle CPU is about 0.7 % of one core, down from about 1.3 %.
- An update has to be signed by the same developer as the running copy.
- Crash reports in a diagnostics zip are redacted: local user name, device
  and boot identifiers, and the time zone. A report that cannot be
  redacted is left out, and the note in the zip says so.
- The public IP feature no longer suggests an endpoint.
- The menu bar readout keeps one width, so a changing number never moves
  the icons beside it.
- The dimmed idle ink fades instead of snapping, and no longer flickers
  when a speed hovers at the threshold.
- The expanded card is taller, so every section fits without scrolling.
  Interface rows that carry two units use the short ones (`4.6M`,
  `318.2K`).
- The README captures are made from documentation values only. The seeds
  no longer carry a real location or a real address.
- README install steps name the versioned zip.

### Fixed
- A self-test that was killed before it ended left its Settings writes in
  place, which could switch a network feature on or change the display
  mode. The original values are journalled and restored at the next launch.
- Self-test traffic no longer lands in the real usage history.
- An interface row wrapped the upload speed onto a second line whenever
  the two directions used different units.
- Moving the pointer down onto the peeked row retracted it, and clicking
  the row did nothing.
- VoiceOver: the labels of the live readouts no longer change every
  second; the numbers ride in the value.
- The site never loaded `i18n.js`. The Chinese page showed a stale copy
  from `app.js`: no notarization, a build command as the install step,
  and a DMG that does not exist. The page now has one dictionary, two
  checks fail if a second one returns, and the copy names the Dynamic
  Island for the 3-second cadence, the versioned zip, and when
  Accessibility is used.

## [0.5] - 2026-12-26

### Added
- Simplified Chinese (`zh-Hans`) localization for the app, settings, card,
  and Live Activity capsule.

## [0.4] - 2026-12-26

### Added
- Launch at login via `SMAppService`.
- VPN-aware cumulative totals that avoid double-counting tunnel traffic.
- Menu-bar-only agent behavior (`LSUIElement`, no Dock icon).

### Changed
- The expanded card dismisses on outside clicks only.

## [0.3] - 2026-12-25

### Added
- Developer ID signing, hardened runtime, and Apple notarization.
- Rigid-conveyor traffic graph with a sticky quantized axis in both the
  detail card and the Live Activity capsule.

## [0.2] - 2026-12-23

### Added
- Ed25519-signed in-app updater (`UpdateCenter`, `NetIslandKit/Updater`)
  with a daily background check.

## [0.1] - 2026-11-27

### Added
- Initial public release: notch flanks, expanded detail card, menu bar
  readout.

[Unreleased]: https://github.com/ohwald/NetIsland/compare/v0.6.1...HEAD
[0.6.1]: https://github.com/ohwald/NetIsland/compare/v0.6...v0.6.1
[0.6]: https://github.com/ohwald/NetIsland/compare/v0.5...v0.6
[0.5]: https://github.com/ohwald/NetIsland/compare/v0.4...v0.5
[0.4]: https://github.com/ohwald/NetIsland/compare/v0.3...v0.4
[0.3]: https://github.com/ohwald/NetIsland/compare/v0.2...v0.3
[0.2]: https://github.com/ohwald/NetIsland/compare/v0.1...v0.2
[0.1]: https://github.com/ohwald/NetIsland/releases/tag/v0.1
