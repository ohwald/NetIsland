# Contributing to NetIsland

Thanks for your interest in improving NetIsland. This document covers
building, verifying, and the conventions the codebase follows.

## Prerequisites

- macOS 27.3 or later, with Xcode and the macOS 27.3 SDK. NetIsland is a
  Dynamic Island app and the Live Activity (`ActivityKit/`) is part of that
  SDK. On macOS 26 with the macOS 26 SDK, `build.sh` still builds the notch
  and menu bar styles and leaves the Dynamic Island out.
- Node.js (for the site and i18n checks).

## Build and run

```sh
./build.sh --open
```

This builds with SwiftPM, signs, and installs the app to
`~/Applications/NetIsland.app`, then restarts it. The build may print
warnings; fix them before committing.

### Signing identities

By default `build.sh` falls back to ad-hoc signing. Ad-hoc signatures change
on every rebuild, so macOS treats each rebuild as a different app and you
must re-grant Accessibility (for menu-bar icon dodging) every time.

Run `tools/make_signing_identity.sh` once to create a local self-signed
code-signing identity. `build.sh` prefers it, so every rebuild keeps the
same identity and macOS keeps your Accessibility grant. You never need an
Apple Developer certificate to develop locally.

## Verify your change

```sh
# Unit tests (Kit logic; --disable-sandbox lets one test read the route table)
swift test --disable-sandbox --scratch-path ~/Library/Developer/NetIsland/test-build

# App self-test (real app functions with injected samples, no store)
tools/selftest.sh

# Snapshots + grid checks (after any UI change; writes /tmp/NetIsland-shots/)
tools/snap.sh
tools/grid-lint.sh
swift tools/check-layout.swift /tmp/NetIsland-shots/*-layout.json

# Site and localization checks
node tools/check-i18n.js && node tools/check-site.js
```

After any UI change, open the light and dark snapshots in
`/tmp/NetIsland-shots/` and look at them before calling the change done.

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
  `UI/Layout.swift`, `UI/Radius.swift` and `UI/Motion.swift`. Never hard-code
  colors, radii, or durations in views;
  use `Palette`, `Space`, and system styles.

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

Exporting diagnostics is the way to attach logs: menu bar >
**Export Diagnostics…** saves a zip with the app version, macOS version,
and recent crash reports. Scrubbing removes local user names and device
identifiers before the zip is written. Even so, review anything you attach
to a public issue for IP addresses, Wi-Fi network names, and file paths.

## Releases

Maintainers: release steps live in `docs/RELEASE.md`. Only releases listed
there are official.

## Security issues

Do not open a public issue for security reports. See `SECURITY.md` for
private vulnerability reporting.
