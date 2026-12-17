import ActivityKit
import Foundation
import SwiftUI
import WidgetKit

/// The ActivityAttributes conformance + widget views for the system Live
/// Activity. Compiled only by build.sh when the SDK supports Mac Live
/// Activities (Xcode 27.3+); on the 27.2 SDK this file cannot compile —
/// ActivityKit types are explicitly unavailable on macOS there.
///
/// Statics mirror the app-side payload struct: NetIslandKit's
/// NetSpeedActivityAttributesPayload (kept in sync by hand — one file,
/// three fields).
struct LiveNetSpeedAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var down: String
        var up: String
        var unit: String
        var offline: Bool
    }
    var interfaceName: String
}

// The extension's entry point: WidgetBundle's @main synthesizes the _main
// the system's pluginkit loader needs (verified against Tailscale's
// registered .appex — a bare Widget type emits no _main and the extension
// is never discovered). The bundle lists the Live Activity widget; the
// system renders its ActivityConfiguration in the menu bar / island.
@main
@available(macOS 27.3, *)
struct NetSpeedActivityBundle: WidgetBundle {
    var body: some Widget {
        NetSpeedLiveActivity()
    }
}

// On Mac a Live Activity widget's body is the ActivityConfiguration
// (Tech Talk 111467 3:20).
@available(macOS 27.3, *)
struct NetSpeedLiveActivity: Widget {
    private func cluster(_ arrow: String, _ value: String, _ unit: String) -> some View {
        HStack(spacing: 2) {
            Text(arrow).foregroundStyle(.secondary)
            Text(value).monospacedDigit()
            Text(unit).foregroundStyle(.secondary)
        }
    }

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LiveNetSpeedAttributes.self) { context in
            // Menu bar presentation (macOS 27.3+). Kept EMPTY on purpose:
            // the system renders BOTH surfaces when both are configured,
            // which drew the speed twice (menu bar text + island pill,
            // 2026-12-17). The island pill is the product choice, so this
            // body is a 1x1 clear view — invisible, but a real view.
            Color.clear.frame(width: 1, height: 1)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    cluster("↓", context.state.down, context.state.unit)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    cluster("↑", context.state.up, context.state.unit)
                }
                DynamicIslandExpandedRegion(.center) {
                    if context.state.offline {
                        Text("⚠ Offline").foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(context.attributes.interfaceName)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            } compactLeading: {
                if context.state.offline {
                    Text("⚠")
                } else {
                    Text("↓ \(context.state.down)").monospacedDigit()
                }
            } compactTrailing: {
                if context.state.offline {
                    Text("Offline").foregroundStyle(.secondary)
                } else {
                    Text("\(context.state.up) \(context.state.unit)").monospacedDigit()
                }
            } minimal: {
                Text(context.state.offline ? "⚠" : "⇅")
            }
        }
    }
}
