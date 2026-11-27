# ActivityKit overlay (macOS 27.3+)

System Live Activities for NetIsland: the menu bar / Dynamic Island surface
rendered by the system (WidgetKit + ActivityKit), not by our own NSPanel.

This folder is an overlay — **it is not compiled by `swift build`**. `build.sh`
probes the SDK and, only when Mac Live Activities are available (Xcode 27.3+),
copies these files into `Sources/NetIsland/Activity/`, compiles them into the
app and builds the widget extension (`.appex`) into `Contents/PlugIns/`.
On older SDKs `ActivityAttributes` is unavailable on macOS, so the files live
outside `Sources/` and the seam `SystemIslandSeam.swift` compiles as a no-op.

At runtime the feature is gated on macOS 27.3 and enabled in Settings.

## Files

| File | Goes into | Notes |
| --- | --- | --- |
| NetSpeedActivityWidget.swift | .appex | `@main` WidgetBundle + ActivityConfiguration (menu bar view, Dynamic Island regions) |
| NetSpeedActivityController.swift | main app | requests/updates/ends the activity; installs `SystemIslandHook` closures |
| NetIslandActivity-Info.plist | .appex | widget-extension point `com.apple.widgetkit-extension` |
| NetSpeedAttributes.swift | unused at runtime | payload reference copy; the live conformance is in the widget file |

## Notes

- Both copies of the payload struct (this folder's
  `NetSpeedActivityAttributesPayload` and the widget's
  `LiveNetSpeedAttributes.ContentState`) must stay field-identical.
- The system island uses system-owned springs and margins. Our NSPanel island
  keeps running alongside it; a setting to hide it while a Live Activity is
  active is not implemented yet.
- `activity.update` runs at 1 Hz, mirroring the sampler. Update the payload
  only when values change to limit energy impact.
