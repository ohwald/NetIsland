# Changelog

All notable changes to NetIsland are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Fixed
- The collapsed speed readout no longer grows memory for as long as the app
  stays open. Digits update in place, and a sample whose download, upload,
  or totals did not change no longer redraws the island.
- `--selftest` no longer crashes on macOS before 27.3 when the app is not
  yet trusted for Accessibility. The scoped per-app trust check runs only
  on macOS 27.3 or later; earlier releases use the process-level verdict.
- On a Mac without a notch, a display-parameter change no longer drops the
  collapsed capsule and paints the speeds as notch flanks.
- The first speed reading after sleep or after leaving a fullscreen space
  no longer divides traffic by the pause duration.

### Changed
- NetIsland is presented as a Dynamic Island app for macOS 27.3 or later:
  the README, the site, and the repository description say so. The build is
  unchanged and still starts on macOS 26 with the notch and menu bar styles.

### Fixed
- The expanded card is as tall as its content. It was a fixed height, so a
  card with many interfaces (VPN tunnels) overflowed and showed a
  scrollbar; the panel now follows the measured content and stops above
  the Dock, scrolling only past that.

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

[Unreleased]: https://github.com/ohwald/NetIsland/compare/v0.6...HEAD
[0.6]: https://github.com/ohwald/NetIsland/compare/v0.5...v0.6
[0.5]: https://github.com/ohwald/NetIsland/compare/v0.4...v0.5
[0.4]: https://github.com/ohwald/NetIsland/compare/v0.3...v0.4
[0.3]: https://github.com/ohwald/NetIsland/compare/v0.2...v0.3
[0.2]: https://github.com/ohwald/NetIsland/compare/v0.1...v0.2
[0.1]: https://github.com/ohwald/NetIsland/releases/tag/v0.1
