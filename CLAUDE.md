# NetIsland

A native macOS menu-bar app in SwiftUI. It runs on this Mac only; settings
live in UserDefaults, with no database and no server.

## Layout

- `Sources/NetIsland/` the app. `App.swift` has the scenes and the delegate.
  `IslandWindow.swift` the borderless island panel; `IslandModel.swift` the
  1 Hz sampler; `UI/IslandShape.swift` + `UI/IslandView.swift` the notch look.
  `UpdateCenter.swift` + `UpdateSettings.swift` the online-update flow
  (verification in `NetIslandKit/Updater/`, runbook in `docs/RELEASE.md`).
- `Sources/NetIslandKit/` rules and data logic with no SwiftUI (`Traffic.swift`
  sysctl sampling, `SpeedFormat.swift`, `Fullscreen.swift`, `WindowList.swift`
  shared window-list parse, `GeoIP.swift`, `NotchGeometry.swift`, `Updater/`
  the signed update pipeline). Tests in `Tests/NetIslandKitTests/`.
- `Package.swift` a Swift package. There is no Xcode project.
- `build.sh` builds, signs, and installs `~/Applications/NetIsland.app`.
- `Icon/AppIcon.icon` the app icon, an Icon Composer file (JSON plus SVG layers). `build.sh` compiles it with `tools/make_icon.sh`; `tools/icon_review.sh` renders every look into one PNG.
  `tools/update_keys.sh` + `tools/sign_update.sh` make and sign releases (docs/RELEASE.md).
- `docs/` the brief, the design plan, the user stories, and `RELEASE.md`
  (release + signing runbook).

## Build and check

- Build and install: `./build.sh`. Add `--open` to restart the app with the new build. The build shows warnings; fix them.
- Unit tests: `swift test --disable-sandbox --scratch-path ~/Library/Developer/NetIsland/test-build`.
  (`--disable-sandbox` lets the live-counter test read the route table.)
- Self-test (the app's real functions, no store): `tools/selftest.sh`. Exit 0 when every check passes. Add a check for every story with logic in `SelfTest.swift`.
- After every UI change, take snapshots and look at them: `tools/snap.sh`.
  It writes `/tmp/NetIsland-shots/island.png`, `card-light.png`,
  `card-dark.png`, `settings-light.png` and `settings-dark.png`, then quits.
  `APP_SNAPSHOT_PAGES=island,card,settings tools/snap.sh` limits the pages.
- Then check the grid: `tools/grid-lint.sh` and `swift tools/check-layout.swift /tmp/NetIsland-shots/*-layout.json`. Both print PASS.
- A change is done when the build has no errors, the grid checks pass, and you looked at the light and dark snapshots.

## Design rules

- Design rules: `design/DESIGN-SYSTEM.md`. Use its tokens; never raw colors,
  radii, or durations. The island/card black surface and white ink
  (`UI/Surfaces.swift`) are a documented exception: they must blend with the
  hardware notch.
- Use Apple's controls and system styles. Only the accent color is custom: `UI/Theme.swift` (`ThemeStore.defaultID`). People change it, and light or dark mode, in Settings > Appearance.
- Views use `.tint`, `Palette.accent`, `Palette.accentText` (accent-colored text), and `Palette.onAccent` (text on an accent fill). Never hard-code colors, radii, or durations in views.
- Compare accents: add `APP_ACCENT=<id>` to the snapshot command.
- Spacing comes from `Space` in `UI/Grid.swift`, on a 4 pt grid. Mark custom pages and cards with `.gridArea` and `.gridProbe`.
- Windows open calm: `.noInitialFocus()` on every window and sheet (no focus ring or selected text on open), `.fitsContent()` on sheets and Settings tabs (no scroll bar with nothing to scroll). System scroll bars. Both in `UI/WindowBehavior.swift`.
- Settings: one tab per topic in `SettingsView.swift`, one grouped Form per tab. Add a case to `SettingsTab` for a new tab.
- Window chrome (title bar, toolbar, sidebar, menus, sheets) stays system. Buttons use system styles, like `.borderedProminent`.
- Colors: `.primary`, `.secondary`, `.tint`, and system colors. Never fixed grays or white for text.
- Every action has a menu bar item and a keyboard shortcut.
- `Label` for icon and text pairs. SF Symbols for icons.
- `ContentUnavailableView` for empty states.
- Liquid Glass belongs to floating controls only, never to content.

## Skills

The bama plugin has a skill for each step: `mac-design` (design rules),
`design-system` (accent and tokens), `layout-grid`, `ux-design`,
`swift-swiftui`, `os-integrations`, `performance`, `build-and-verify`,
`test-mac-app`, `app-icon`, `user-stories`, and `improve-loop`. Use them.

## Git

- Commit after each working change, with a message that says what the user can now do.
