# ActivityKit overlay (macOS 27.3+)

System Live Activities for NetIsland: the menu bar / Dynamic Island surface
rendered by the SYSTEM (WidgetKit + ActivityKit), not by our NSPanel. This
folder is the overlay — **it is not compiled by `swift build`**. build.sh
probes the SDK and only when it supports Mac Live Activities (Xcode 27.3+)
does it compile these files into the app and build the widget extension
bundle (`.appex`) into `Contents/PlugIns/`.

On the 27.2 SDK `ActivityAttributes` is explicitly unavailable on macOS, so
these files cannot even type-check there — that is why they live outside
`Sources/`.

## Files
| File | Goes into | Notes |
| --- | --- | --- |
| NetSpeedActivityWidget.swift | .appex | `@main` WidgetBundle + ActivityConfiguration (menu bar view, Dynamic Island regions) |
| NetSpeedActivityController.swift | main app | requests/updates/ends the activity; installs SystemIslandHook closures |
| NetIslandActivity-Info.plist | .appex | widget-extension point `com.apple.widgetkit-extension` |
| NetSpeedAttributes.swift | unused at runtime | payload reference copy; the live conformance is in the widget file |

## Upgrade checklist (Xcode 27.3 + macOS 27.3)
1. `xcodebuild -version` shows 27.3. Run `./build.sh` — the probe passes and
   the overlay compiles in automatically (watch for "ActivityKit overlay
   compiled in" in the output).
2. **Uncomment the bootstrap line in `App.swift`**:
   `NetIslandActivityOverlay.install()`.
3. Launch, open Settings, enable "System Dynamic Island".
4. Verify [U]: the Live Activity renders in the menu bar; on the OLED
   MacBook Pro check whether it renders in the real Dynamic Island or only
   the menu bar (Tech Talk 111467 does not say).
5. If the extension does not load (principal-class lookup with a manual
   `@main` build is unproven [U]), try adding
   `NSExtensionPrincipalClass` = `NetSpeedActivityBundle` to the appex
   Info.plist and re-sign.
6. Both copies of the payload struct (this folder's
   NetSpeedActivityAttributesPayload and the widget's
   LiveNetSpeedAttributes.ContentState) must stay field-identical.

## Known trade-offs
- The system island renders our content with system-owned springs and
  margins — the HIG-authentic look. Our NSPanel island keeps running
  alongside it; consider a setting to hide the NSPanel island while the
  Live Activity is active (not implemented).
- Battery: `activity.update` at 1 Hz mirrors the sampler. If Energy impact
  shows up, throttle updates to change-only (the payload already changes
  only when values change).
