# NetIsland

A small macOS app that shows upload and download speeds in the menu bar, as a Live Activity capsule. Click the capsule for a panel: this minute's chart, the traffic breakdowns, each interface's address and speed, your usage, your addresses, and the app's Settings and Quit.

[中文说明](README.zh-CN.md) · [Website](https://ohwald.github.io/NetIsland/)

## Screenshots

The captures use RFC 5737 / 3849 documentation addresses. No real IP, MAC address or location appears in them.

#### Dynamic Island · compact

![Compact Dynamic Island: speeds flanking the camera hole](site/shots/island-compact.png)

#### Dynamic Island · expanded

![Expanded Dynamic Island: black card with app name, region and graph](site/shots/island-expanded.png)

#### Macs without a Dynamic Island

![Menu bar Live Activity pill on a Mac without a Dynamic Island](site/shots/menubar-activity.png)

> These three are spec illustrations, not system captures. They follow Apple's support documentation and the macOS 27.3 Dynamic Island visual spec (Tech Talk 111467, HIG). The capsule is pure black with no stroke, centred on the display, with a gap below the top edge; the camera hole sits off centre, the menu bar stays continuous, and the expanded card gets a soft shadow. Speeds, region and addresses are examples.

#### The capsule's panel

| A typical Mac | App Store build | Everything at once |
| :---: | :---: | :---: |
| ![The capsule's panel: speeds, chart, interfaces, usage, addresses](site/shots/panel.png) | ![The capsule's panel without the breakdown tabs](site/shots/panel-route.png) | ![The capsule's panel with six interfaces, latency, and Wi-Fi details](site/shots/panel-full.png) |

> Drawn by the app from fixed example states. The panel is the system's own popover, which no app can capture, and the system draws it on its own material. The left one is what a Mac on Wi-Fi shows, 690 pt tall; the middle one is the App Store build, which has no per-app traffic breakdown and so no tabs; the right one has six interfaces, the public address, latency, connections and Wi-Fi details all at once. To draw them yourself: `SNAPSHOT_LANG=en APP_SNAPSHOT_PAGES=panel tools/snap.sh`.

#### Settings (light / dark)

| Light | Dark |
| :---: | :---: |
| ![Settings in light mode](site/shots/settings-light.png) | ![Settings in dark mode](site/shots/settings-dark.png) |

## Requirements

- macOS 27.3 or later
- Building from source needs Xcode 27.3 / Swift 6.2 (`xcrun actool` generates the icon, and the SDK must have the Mac Live Activity API)

## Install

1. Download the versioned zip (`NetIsland-<version>.zip`) from [Releases](https://github.com/ohwald/NetIsland/releases/latest) and unzip it.
2. Move `NetIsland.app` into `Applications` (or `~/Applications`) and open it. Releases are signed with a Developer ID Application certificate and notarized by Apple, so Gatekeeper opens the app directly with no right-click-Open or `xattr` workaround.

### Building locally

`build.sh` signs with a Developer ID identity when one is available and falls back to ad-hoc otherwise. If you rebuild often, run `tools/make_signing_identity.sh` once to create a stable local signing identity: macOS ties Location (and other TCC) grants to the app's code signature, so a rebuild-stable identity keeps your existing grant instead of asking you to re-grant it after every build.

### Updates

The app checks GitHub Releases for a signed update at most once a day, or from **Check for Updates** (⌘U). Every update is verified against an Ed25519 signature compiled into the app before anything is installed, and has to be signed by the same developer as the copy you are running: no Sparkle, no telemetry; see `docs/RELEASE.md`.

Releases are cut with `tools/release.sh`. It stops unless Apple has notarized the build, so every package on the Releases page opens without a Gatekeeper warning.

## What it does

- **The capsule**: live upload and download speeds in the menu bar, a system Live Activity, in automatic units with tabular figures. While the network is down it says **Offline**. For three seconds after the network changes it says that instead: *Recovered*, the new network's kind, an orange **Hotspot** on a metered one, a lost VPN, or a Wi-Fi network's new name (the last two are off by default).
- **The panel** (click the capsule): download and upload with the minute's peak; the network and its region; the 60-second chart; the traffic breakdowns by route, app, domain and protocol; a row per interface with its address and what it carries; this session's traffic and a reset for it; today's, this week's and this month's usage; your IPv4, IPv6, public and MAC addresses (click one to copy it), and the Wi-Fi signal when it is on. At the bottom, **Settings** and **Quit**, because the capsule has no menu of its own.
- It stays: the capsule is replaced a quarter of an hour before the system's eight-hour limit ends it, and comes back when the system loses it. macOS refuses a capsule asked for while the screen is locked or off, so after a night's sleep it is asked for again the moment you return. If you remove it twice in a row it stays away; Settings > Display brings it back.
- `⌘,` opens Settings. Opening NetIsland again in Finder or Spotlight opens Settings too.
- Settings: speed unit, refresh interval, which changes the capsule announces, accent and appearance, launch at login, local notifications, and the optional network services below.
- Region refreshes when the network changes. Sampling pauses while a fullscreen app covers the capsule's display, and after a sleep.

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
- **Windows**: `CGWindowListCopyWindowInfo` reads bounds, layer and number, to know when a fullscreen app covers the capsule. It does not read titles or content.
- **Usage history**: one local file with one row per day (the date and the bytes sent and received); no addresses, network names, or app names.
- **Notifications (optional)**: asked for only when you turn on an alert in Settings; alerts are scheduled locally and no push server is involved.
- **Location Services (optional)**: asked for only if you turn on the Wi-Fi network name, in the signal details or in the capsule's "Wi-Fi network name changed" notice. macOS hands out no Wi-Fi name without it. The app requests the authorization but never reads your location.
- **Accessibility**: never requested. The app reads no other app's interface.

## Build from source

```sh
git clone https://github.com/ohwald/NetIsland.git
cd NetIsland
./build.sh          # builds and installs to ~/Applications/NetIsland.app
./build.sh --open   # installs, then relaunches
```

`build.sh` compiles with `swift build -c release`, assembles the `.app` (the icon is generated from `Icon/AppIcon.icon` by `tools/make_icon.sh`), builds the capsule's extension into it, and signs it. Set `SIGN_IDENTITY` to pick a certificate; without one it probes for a local identity and falls back to an ad-hoc signature.

To build the dmg:

```sh
tools/make_dmg.sh   # writes dist/NetIsland-<version>.dmg
```

## Develop

```sh
swift test --disable-sandbox --scratch-path ~/Library/Developer/NetIsland/test-build
tools/selftest.sh             # the app's real functions, on a hermetic copy
tools/check-strings.sh        # both catalogs carry the same keys
tools/grid-lint.sh            # spacing stays on the grid
SNAPSHOT_LANG=en APP_SNAPSHOT_PAGES=panel tools/snap.sh   # the panel, off screen
node tools/check-site.js       # copy and design rules for the site
node tools/check-i18n.js       # language toggle
node tools/check-browser.mjs   # layout, tap targets, reduced motion (--axe adds axe-core)
```

`NetIslandKit` holds the logic with no SwiftUI or AppKit dependency; its tests cover counters, formatting, the capsule's notices, its schedule and its payload budget. `NetIsland` is the app layer, and `Sources/NetIsland/ActivityPanel/` is the capsule's panel, compiled into the app and into the extension from one source. `ActivityKit/` drives the system capsule; `build.sh` compiles it in only when the Mac Live Activity API is in the SDK, and a binary without it refuses to run. `ARCHITECTURE.md` has the rest.

## License

[MIT](LICENSE) © 2026 ohwald
