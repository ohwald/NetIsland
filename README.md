# NetIsland

A small macOS app that shows upload and download speeds in the Dynamic Island. Click the capsule for a 60-second speed chart, VPN routing status, and which apps or domains are using your bandwidth.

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

- macOS 27.3 or later
- A MacBook with a notch; on a notchless display the island falls back to a floating capsule
- Building from source needs Xcode 26+ / Swift 6.2 (`xcrun actool` generates the icon)

## Install

1. Download the versioned zip (`NetIsland-<version>.zip`) from [Releases](https://github.com/ohwald/NetIsland/releases/latest) and unzip it.
2. Move `NetIsland.app` into `Applications` (or `~/Applications`) and open it. Releases are signed with a Developer ID Application certificate and notarized by Apple, so Gatekeeper opens the app directly with no right-click-Open or `xattr` workaround.

### Building locally

`build.sh` signs with a Developer ID identity when one is available and falls back to ad-hoc otherwise. If you rebuild often, run `tools/make_signing_identity.sh` once to create a stable local signing identity: macOS ties Accessibility (and other TCC) grants to the app's code signature, so a rebuild-stable identity keeps your existing Accessibility grant instead of asking you to re-grant it after every build.

### Updates

The app checks GitHub Releases for a signed update at most once a day, or from **Check for Updates** (⌘U). Every update is verified against an Ed25519 signature compiled into the app before anything is installed, and has to be signed by the same developer as the copy you are running: no Sparkle, no telemetry; see `docs/RELEASE.md`.

Releases are cut with `tools/release.sh`. It stops unless Apple has notarized the build, so every package on the Releases page opens without a Gatekeeper warning.

## What it does

- Dynamic Island, the default on macOS 27.3+: a native capsule in the menu bar with live upload and download speeds. Click it for a 60-second speed chart, VPN routing status, connections, and a traffic breakdown by app, domain, and protocol.
- Also a strip beside the notch: `↑x.x ↓x.x` with automatic units, in tabular figures; below 1 KB/s the digits dim.
- Detail card: a 60-second graph, per-interface rows (type, IP, speed), totals since boot, public and private IPv4/IPv6 (click to copy), and a reset for the totals.
- `⌥⌘N` expands and collapses; `⌘,` opens Settings.
- Settings: speed source (all interfaces / split / active), notch or main display, accent and appearance, menu bar icon dodging.
- Region refreshes when the network changes. The island hides in full screen, follows display changes, and lets you pick a display.

## Privacy

Zero third-party network requests by default. Live speeds, totals, VPN split and the per-app/protocol breakdown are all computed on this Mac; the app needs no account, sends no analytics, and the package has no third-party dependencies.

- **Speeds and totals**: `sysctl NET_RT_IFLIST2` and `getifaddrs` read this Mac's interface counters and addresses.
- **Network diagnostics**: a local `nettop` sample computes the per-app, per-domain and per-protocol traffic shares entirely on this Mac. It is fully decoupled from any external request and does not contact the network on its own.
- **Public IP & region (optional, off by default)**: fetches your public IPv4/IPv6 and region over HTTPS from an endpoint you configure (not a fixed vendor). The result is kept in memory only, keyed by network; it is never written to disk, and offline no request is made.
- **Peer IP country breakdown (optional, off by default)**: resolves country codes for remote peer IPs either from your own local `.mmdb` database file (completely offline) or from an HTTPS endpoint you configure. Sessions are ephemeral and results are cached in memory only.
- **Reverse DNS (optional, off by default)**: shows PTR names for remote IPs via your Mac's local DNS resolver.
- **Latency probe (optional, off by default)**: measures RTT with a TCP handshake to a `host:port` target you configure; no user data is sent.
- **Updates (optional, direct builds only)**: checking for updates sends a parameter-free HTTPS GET to `github.com` (`.../releases/latest/download/latest.json`), the project's own release host, with no device identifier and no analytics payload, at most once a day for automatic checks. The manifest is verified against an Ed25519 signature compiled into the app, and the update has to carry the same signing team as the copy you are running. GitHub records standard web access logs (including IP addresses) for these requests; turn off automatic checks to avoid them.
- **App Store builds**: contain no self-updater and no network diagnostics sampler (updates come from the App Store and speeds come from local counters only). Diagnostics zip export and GitHub issue links remain manual and user-initiated, and a Privacy Policy link and the MIT license text are available in Settings.
- **Windows**: `CGWindowListCopyWindowInfo` reads bounds, layer and number. It does not read titles or content.
- **Usage history**: one local file with one row per day (the date and the bytes sent and received); no addresses, network names, or app names.
- **Notifications (optional)**: asked for only when you turn on an alert in Settings; alerts are scheduled locally and no push server is involved.
- **Location Services (optional)**: asked for only if you turn on Wi-Fi signal details and then ask to show the network name; the app requests the authorization but never reads your location.
- **Accessibility**: never requested at launch. Menu bar icon dodging (on by default) and overflow hiding use it to read icon frames; grant it in Settings or switch those features off.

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
