# Changelog

All notable changes to NetIsland are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added
- Downward notch peek on hover: a live download-speed readout with region
  and a click invite appears below the island while it is collapsed.
  Expanding from the peek reverses the collapse spring mid-flight, the
  frame spring retains velocity across state changes, and an 80 ms
  hover-exit hysteresis prevents flicker. `Esc` dismisses the card.
- The menu bar readout and the Live Activity capsule are localized.
- Opt-in network insights, all OFF by default with no vendor lock-in:
  - A pure-Swift MaxMind DB format v2 reader (`MMDBReader`) so you can
    bring your own offline `.mmdb` file for peer-IP country lookup.
  - Public IP and region via a user-chosen HTTPS endpoint.
  - Reverse DNS and latency RTT probes to a user-specified `host:port`.
  - All optional requests use ephemeral `URLSession` sessions with zero
    disk cache, and the local `nettop` sampler is decoupled from external
    requests.
- Unsolicited `netisland://reset/confirm` URLs are blocked.
- GitHub Actions CI running `swift test`, `grid-lint`, and `check-i18n`.
- `CONTRIBUTING.md` and a refreshed `ARCHITECTURE.md`.
- Site i18n repair and a `make_dmg.sh` version fix.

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

[Unreleased]: https://github.com/ohwald/NetIsland/compare/v0.5...HEAD
[0.5]: https://github.com/ohwald/NetIsland/compare/v0.4...v0.5
[0.4]: https://github.com/ohwald/NetIsland/compare/v0.3...v0.4
[0.3]: https://github.com/ohwald/NetIsland/compare/v0.2...v0.3
[0.2]: https://github.com/ohwald/NetIsland/compare/v0.1...v0.2
[0.1]: https://github.com/ohwald/NetIsland/releases/tag/v0.1
