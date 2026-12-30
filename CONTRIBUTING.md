# Contributing to NetIsland

Thanks for your interest in improving NetIsland. This document covers
building, verifying, and the conventions the codebase follows.

## Prerequisites

- macOS 27.3 or later, with Xcode and the macOS 27.3 SDK. NetIsland is the
  Live Activity capsule in the menu bar, and the Live Activity
  (`ActivityKit/`) is part of that SDK. A binary built with an older SDK
  starts, says what it needs, and quits: the capsule is the app's only
  surface.
- Node.js (for the site and i18n checks).

## Build and run

```sh
./build.sh --open
```

This builds with SwiftPM, signs, and installs the app to
`~/Applications/NetIsland.app`, then restarts it. The build may print
warnings; fix them before committing. The capsule's extension is compiled
separately, in Swift 5 mode, and `build.sh` exits 0 without it when that
fails — read the whole build log for `appex compile failed` and for the
extension's own warnings.

### Signing identities

By default `build.sh` falls back to ad-hoc signing. Ad-hoc signatures change
on every rebuild, so macOS treats each rebuild as a different app and you
must re-grant Location (for the Wi-Fi network name) every time.

Run `tools/make_signing_identity.sh` once to create a local self-signed
code-signing identity. `build.sh` prefers it, so every rebuild keeps the
same identity and macOS keeps your Location grant. You never need an
Apple Developer certificate to develop locally.

## Verify your change

```sh
# Unit tests (Kit logic; --disable-sandbox lets one test read the route table)
swift test --disable-sandbox --scratch-path ~/Library/Developer/NetIsland/test-build

# App self-test (real app functions with injected samples, no store). It runs
# a hermetic copy and never asks for a capsule, so the NetIsland in the menu
# bar can stay as it is.
tools/selftest.sh

# Both catalogs carry the same keys
tools/check-strings.sh

# The capsule's panel, drawn off screen (after any change to it or to
# Sources/NetIsland/ActivityPanel/; writes /tmp/NetIsland-shots/panel-*.png).
# The settings page opens a window on screen; leave it out while working.
SNAPSHOT_LANG=en APP_SNAPSHOT_PAGES=panel tools/snap.sh

# The extension's sources alone, in the mode build.sh compiles them (Swift 5)
swiftc -parse-as-library -typecheck Sources/NetIslandKit/ActivityPayload.swift \
  Sources/NetIslandKit/CapsuleActions.swift Sources/NetIsland/ActivityPanel/*.swift \
  ActivityKit/NetSpeedActivityWidget.swift -module-name NetIslandActivity \
  -framework SwiftUI -framework WidgetKit -framework ActivityKit

# The capsule on the real menu bar: a copy with an identity of its own
# beside the installed NetIsland, which stays as it is. Read it with the
# next line, or click it yourself. Remove the copy when done: netisland://
# is the copy's while it exists (ActivityKit/README.md).
tools/capsule-test-copy.sh make
swift tools/capsule-tree.swift
tools/capsule-test-copy.sh remove

# Grid
tools/grid-lint.sh

# Site and localization checks
node tools/check-i18n.js && node tools/check-site.js
```

After any UI change, open the snapshots in `/tmp/NetIsland-shots/` (light
and dark for Settings, every state for the panel) and look at them before
calling the change done. Add a check to `SelfTest.swift` for every story
with logic in it.

## Architectural conventions

- **Kit purity.** Everything in `Sources/NetIslandKit/` stays free of
  SwiftUI, AppKit, and third-party dependencies. Pure logic goes in Kit so
  `swift test` can cover it; app-target behavior belongs in
  `Sources/NetIsland/` and `tools/selftest.sh`. See `ARCHITECTURE.md`.
- **Privacy baseline.** The app performs zero third-party network requests
  by default. Optional network features (public IP, reverse DNS, latency
  probe, peer-IP country) are opt-in, never locked to a single vendor, and
  use ephemeral sessions with no disk cache. Do not add hard-coded external
  endpoints or background calls.
- **Design tokens.** Use the tokens from `UI/Grid.swift`, `UI/Theme.swift`,
  `UI/Radius.swift` in the Settings window, and `PanelTokens.swift` for the
  capsule (which is dark in both appearances and compiles into the
  extension too). Never hard-code colors, radii, or durations in views;
  use `Palette`, `Space`, `PanelInk`, `PanelSpace`, and system styles.
- **The capsule's panel.** `Sources/NetIsland/ActivityPanel/` compiles into
  the app and into the extension from one source. It lays the payload out
  and nothing more: the app translates and formats every word, and every
  field added to the payload is optional.

## Propose a change

Bug fixes may come straight as a pull request. For a new feature, open an
issue first and describe the problem you are trying to solve: every feature
has to work inside the project's constraints (below), and it is cheaper to
agree on the shape before code exists. Questions go to GitHub Issues.

## Project constraints

These are the rules every change has to respect:

- The app has no third-party dependencies, SDKs, or vendor endpoints.
- Every outbound network request is either a feature the user turned on
  (all optional network features default to off) or the once-a-day update
  check to the project's own release feed.
- The app stores no personal data.
- The package gains a dependency only after a discussion in an issue.

See `README.md` under "Privacy" for the full data-flow list.

## Commit messages

One line, in the imperative mood, that says what a user can now do:
"Add daily traffic totals", not "Update files".

## Diagnostics and crash reports

Exporting diagnostics is the way to attach logs: **Settings > More >
Updates > Export Diagnostics…** saves a zip with the app version, macOS
version, and recent crash reports. The same command is in the app menu
(⌥⌘R) when a NetIsland window is focused. Scrubbing removes local user
names and device identifiers before the zip is written. Even so, review
anything you attach to a public issue for IP addresses, Wi-Fi network
names, and file paths.

## Releases

Maintainers: release steps live in `docs/RELEASE.md`. Only releases listed
there are official.

## Security issues

Do not open a public issue for security reports. See `SECURITY.md` for
private vulnerability reporting.
