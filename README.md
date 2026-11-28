# NetIsland

A small macOS app that keeps upload and download speeds in the MacBook notch. Click the strip to open a card with a live graph, per-interface detail and traffic totals.

[中文说明](README.zh-CN.md) · [Website](https://ohwald.github.io/NetIsland/) · [Download](https://github.com/ohwald/NetIsland/releases/latest)

## Screenshots

The captures use RFC 5737 / 3849 documentation addresses. No real IP, MAC address or location appears in them.

**Dynamic Island · compact**

![Compact Dynamic Island: speeds flanking the camera hole](site/shots/island-compact.png)

**Dynamic Island · expanded**

![Expanded Dynamic Island: black card with app name, region and graph](site/shots/island-expanded.png)

**Macs without a Dynamic Island**

![Menu bar Live Activity pill on a Mac without a Dynamic Island](site/shots/menubar-activity.png)

> These three are spec illustrations, not system captures. They follow Apple's support documentation and the macOS 27.3 Dynamic Island visual spec (Tech Talk 111467, HIG): a pure black capsule with no stroke, centred on the display, a gap below the top edge, an off-centre camera hole, a continuous menu bar, and a soft shadow on the expanded card. This machine runs macOS 27.2.1; system Live Activities need 27.3 or later. Speeds, region and addresses are examples.

**Collapsed state (real app rendering)**

![Collapsed island showing live speeds and region](site/shots/island.png)

**Detail card**

![Detail card: graph, interfaces, totals and addresses](site/shots/card.png)

**Settings (light / dark)**

| Light | Dark |
| :---: | :---: |
| ![Settings in light mode](site/shots/settings-light.png) | ![Settings in dark mode](site/shots/settings-dark.png) |

## Requirements

- macOS 26.0 or later
- A MacBook with a notch; on a notchless display the island falls back to a floating capsule
- Building from source needs Xcode 26+ / Swift 6.2 (`xcrun actool` generates the icon)

## Install

1. Download `NetIsland-0.1.dmg` from [Releases](https://github.com/ohwald/NetIsland/releases/latest).
2. Open the dmg and drag `NetIsland.app` into `Applications`.
3. Gatekeeper will block the first launch; see below.

### Signing

The dmg is signed with a local self-signed certificate. It is **not signed with an Apple Developer ID and not notarized**, so macOS says it cannot verify the developer. Two ways past that:

- Right-click `NetIsland.app` in Finder, choose **Open**, then confirm **Open** once.
- Or run `xattr -cr /Applications/NetIsland.app`.

After that the app launches normally. Notarization needs an Apple Developer account.

## What it does

- Collapsed strip: `↑x.x ↓x.x` with automatic units and the current region, in tabular figures. Quiet when idle.
- Detail card: a 60-second graph, per-interface rows (type, IP, speed), totals since boot, public and private IPv4/IPv6 (click to copy), and a reset for the totals.
- `⌥⌘N` expands and collapses; `⌘,` opens Settings.
- Settings: speed source (all interfaces / split / active), notch or main display, accent and appearance, menu bar icon dodging.
- Region refreshes when the network changes. Hides in full screen, follows display changes, and lets you pick a display.
- On macOS 27.3+ the speeds can go to a system Live Activity.

## Privacy

Everything stays on this Mac. There is no account and no analytics; the app ships no third-party SDK.

- **Speeds and totals**: `sysctl NET_RT_IFLIST2` and `getifaddrs` read this Mac's interface counters and addresses.
- **Region and public IP**: one parameter-free HTTPS GET to `https://ipwho.is/` while online. The result is cached in memory only, keyed by network; it is never written to disk, and offline the lookup is skipped.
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
node tools/check-site.js
```

`NetIslandKit` holds the logic with no SwiftUI or AppKit dependency; its tests cover counters, formatting, geometry and menu bar dodging. `NetIsland` is the app layer. `ActivityKit/` is an optional overlay for the macOS 27.3+ system island; `build.sh` probes the SDK and only compiles it in when the Mac Live Activity API is available.

## License

[MIT](LICENSE) © 2026 ohwald
