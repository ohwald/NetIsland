# NetIsland

A small macOS app that keeps upload and download speeds in the MacBook notch. Click the strip to open a card with a live graph, per-interface detail and traffic totals.

[中文说明](README.zh-CN.md) · [Website](https://ohwald.github.io/NetIsland/)

## Screenshots

The captures use RFC 5737 / 3849 documentation addresses. No real IP, MAC address or location appears in them.

#### Dynamic Island · compact

![Compact Dynamic Island: speeds flanking the camera hole](site/shots/island-compact.png)

#### Dynamic Island · expanded

![Expanded Dynamic Island: black card with app name, region and graph](site/shots/island-expanded.png)

#### Macs without a Dynamic Island

![Menu bar Live Activity pill on a Mac without a Dynamic Island](site/shots/menubar-activity.png)

> These three are spec illustrations, not system captures. They follow Apple's support documentation and the macOS 27.3 Dynamic Island visual spec (Tech Talk 111467, HIG). The capsule is pure black with no stroke, centred on the display, with a gap below the top edge; the camera hole sits off centre, the menu bar stays continuous, and the expanded card gets a soft shadow. This machine runs macOS 27.2.1; system Live Activities need 27.3 or later. Speeds, region and addresses are examples.

#### Collapsed state (real app rendering)

![Collapsed island showing live speeds and region](site/shots/island.png)

#### Detail card

![Detail card: graph, interfaces, totals and addresses](site/shots/card.png)

#### Settings (light / dark)

| Light | Dark |
| :---: | :---: |
| ![Settings in light mode](site/shots/settings-light.png) | ![Settings in dark mode](site/shots/settings-dark.png) |

## Requirements

- macOS 26.0 or later
- A MacBook with a notch; on a notchless display the island falls back to a floating capsule
- Building from source needs Xcode 26+ / Swift 6.2 (`xcrun actool` generates the icon)

## Install

1. Download `NetIsland.zip` from [Releases](https://github.com/ohwald/NetIsland/releases/latest) and unzip it.
2. Move `NetIsland.app` into `Applications` (or `~/Applications`) and open it.
3. Gatekeeper blocks the first launch of an unnotarized build; see below.

### Signing

Current releases are signed with a local development certificate and are not notarized yet, so macOS reports that it cannot verify the developer. Two ways past that:

- Right-click `NetIsland.app` in Finder, choose **Open**, then confirm **Open** once.
- Or run `xattr -cr /Applications/NetIsland.app`.

Notarized Developer ID builds are planned; see `docs/ROADMAP.md`.

### Updates

The app checks GitHub Releases for a signed update at most once a day, or from **Check for Updates** (⌘U). Every update is verified against an Ed25519 signature compiled into the app before anything is installed: no Sparkle, no telemetry; see `docs/RELEASE.md`.

## What it does

- Collapsed strip: `↑x.x ↓x.x` with automatic units and the current region, in tabular figures; below 1 KB/s the digits dim.
- Detail card: a 60-second graph, per-interface rows (type, IP, speed), totals since boot, public and private IPv4/IPv6 (click to copy), and a reset for the totals.
- `⌥⌘N` expands and collapses; `⌘,` opens Settings.
- Settings: speed source (all interfaces / split / active), notch or main display, accent and appearance, menu bar icon dodging.
- Region refreshes when the network changes. The island hides in full screen, follows display changes, and lets you pick a display.
- On macOS 27.3+ the speeds can go to a system Live Activity.

## Privacy

Speeds are computed on this Mac. The app needs no account and sends no analytics, and the package has no third-party dependencies.

- **Speeds and totals**: `sysctl NET_RT_IFLIST2` and `getifaddrs` read this Mac's interface counters and addresses.
- **Region and public IP**: one parameter-free HTTPS GET to `https://ipwho.is/` while online. The result is cached in memory, keyed by network; it is never written to disk, and offline no request is made.
- **Network diagnostics (optional, direct builds only)**: when enabled (default on in GitHub builds; switchable in **Settings > General > Background network diagnostics**), a background loop every 5 s runs the local `nettop` tool to compute per-app/protocol/domain traffic shares, opens TCP handshakes to `1.1.1.1:443` (fallback `223.5.5.5:443`) to measure latency without sending user data, and queries `https://ipwho.is/<ip>` for country codes of the busiest remote peer IPs (at most 4 new lookups per cycle, cached in memory only). Turning the switch off stops nettop polling, latency probes and peer-IP lookups immediately. None of this code is compiled into App Store builds.
- **Updates (direct builds only)**: checking for updates sends a parameter-free HTTPS GET to `github.com` (`.../releases/latest/download/latest.json`) with no device identifier and no analytics payload. Downloading an update fetches the zip from the same host. GitHub records standard web access logs (including IP addresses) for these requests; turn off automatic checks to avoid them.
- **App Store builds**: contain no self-updater and no background network diagnostics sampler (updates come from the App Store and speeds come from local counters only). Diagnostics zip export and GitHub issue links remain manual and user-initiated, and a Privacy Policy link and the MIT license text are available in Settings.
- **Windows**: `CGWindowListCopyWindowInfo` reads bounds, layer and number. It does not read titles or content.
- **Accessibility**: requested only when you turn on menu bar icon dodging, and used only to read icon frames.

## Build from source

```sh
git clone https://github.com/ohwald/NetIsland.git
cd NetIsland
./build.sh          # builds and installs to ~/Applications/NetIsland.app
./build.sh --open   # installs, then relaunches
```

`build.sh` compiles with `swift build -c release`, assembles the `.app` (the icon is generated from `Icon/AppIcon.icon` by `tools/make_icon.sh`), and signs it locally. Set `SIGN_IDENTITY` to pick a certificate; without one it probes for a local identity and falls back to an ad-hoc signature.

To build the dmg:

```sh
tools/make_dmg.sh   # writes dist/NetIsland-<version>.dmg
```

## Develop

```sh
swift test --disable-sandbox --scratch-path ~/Library/Developer/NetIsland/test-build
tools/selftest.sh
node tools/check-site.js       # copy and design rules for the site
node tools/check-i18n.js       # language toggle
node tools/check-browser.mjs   # layout, tap targets, reduced motion (--axe adds axe-core)
```

`NetIslandKit` holds the logic with no SwiftUI or AppKit dependency; its tests cover counters, formatting, geometry and menu bar dodging. `NetIsland` is the app layer. `ActivityKit/` is an optional overlay for the macOS 27.3+ system island; `build.sh` probes the SDK and only compiles it in when the Mac Live Activity API is available.

## License

[MIT](LICENSE) © 2026 ohwald
