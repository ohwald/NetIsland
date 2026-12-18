import ActivityKit
import Foundation
import SwiftUI
import WidgetKit

/// The ActivityAttributes conformance + widget views for the system Live
/// Activity. Compiled only by build.sh when the SDK supports Mac Live
/// Activities (Xcode 27.3+); on the 27.2 SDK this file cannot compile —
/// ActivityKit types are explicitly unavailable on macOS there.
///
/// The payload mirrors the app-side struct: the ContentState travels as
/// Codable JSON — the two declarations must stay field-identical (see
/// ActivityKit/NetSpeedActivityController.swift). `card` is OPTIONAL: the
/// system re-decodes archived activities with the CURRENT extension code,
/// and a required new key makes pre-card archives fail to decode — the
/// whole pill then renders nothing. nil falls back to the compact readout.
nonisolated struct LiveNetSpeedAttributes: ActivityAttributes {
    struct Card: Codable, Hashable {
        var graphDown: [Int]
        var graphUp: [Int]
        var peak: String
        var rows: [Row]
        var totalDown: String
        var totalUp: String
        var publicIP: String
        var region: String
        var mac: String
        var ipv6: String
        var connected: Bool
    }

    struct Row: Codable, Hashable {
        var name: String
        var badge: String
        var ip: String
        var down: String
        var up: String
        var unit: String
    }

    struct ContentState: Codable, Hashable {
        var down: String
        var up: String
        var unit: String
        var offline: Bool
        var card: Card?
    }
    var interfaceName: String
}

/// Fixed slots for the menu-bar readout. Mirror of
/// Island.flankPairWidth/flankUnitWidth (UI/Layout.swift, the same 11 pt
/// font: "999.9" = 32.8, "↓"/"↑" = 8.9, "MB/s" = 27.2) — the width never
/// changes with the numbers, so the menu bar row stays put.
private let readoutPairWidth: CGFloat = 45
private let readoutUnitWidth: CGFloat = 29
private let readoutValueFont = Font.system(size: 11, weight: .semibold)
private let readoutUnitFont = Font.system(size: 11, weight: .medium)

/// The extension's entry point: WidgetBundle's @main synthesizes the _main
/// the system's pluginkit loader needs (verified against Tailscale's
/// registered .appex — a bare Widget type emits no _main and the extension
/// is never discovered).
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
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LiveNetSpeedAttributes.self) { context in
            // macOS 27.3 renders this closure BOTH as the menu bar item and
            // inside the dropdown container that opens when the pill is
            // clicked — one view, two surfaces, and no way to tell them
            // apart (a GeometryReader height probe never fires for the
            // menu bar row: that render comes from the archived snapshot
            // without launching the extension). So it stays a compact
            // one-row readout with fixed slots: stable in the menu bar,
            // and the dropdown shows the same line instead of an empty
            // shell. The full island card stays on the NSPanel (S-040 is
            // parked — see ActivityKit/README.md anatomy notes).
            HStack(spacing: 3) {
                if context.state.offline {
                    Text("⚠ Offline")
                        .font(readoutValueFont).foregroundStyle(.secondary)
                } else {
                    Text("↓").font(readoutValueFont)
                    Text(context.state.down)
                        .font(readoutValueFont).monospacedDigit()
                        .frame(width: readoutPairWidth - 12, alignment: .trailing)
                    Text("↑").font(readoutValueFont)
                    Text(context.state.up)
                        .font(readoutValueFont).monospacedDigit()
                        .frame(width: readoutPairWidth - 12, alignment: .trailing)
                    Text(context.state.unit)
                        .font(readoutUnitFont).monospacedDigit()
                        .frame(width: readoutUnitWidth, alignment: .leading)
                }
            }
            .padding(.horizontal, 4)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text("↓ \(context.state.down) \(context.state.unit)")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text("↑ \(context.state.up) \(context.state.unit)")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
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
                    Text("⚠").font(readoutValueFont)
                } else {
                    // Fixed fields sized for the SpeedFormat invariant
                    // (value ≤ "999.9"), mirroring the island's 12/36/28 pt
                    // fields: the pill width never changes with the numbers.
                    HStack(spacing: 3) {
                        Text("↓").font(readoutValueFont)
                            .frame(width: 12, alignment: .leading)
                        Text(context.state.down)
                            .font(readoutValueFont).monospacedDigit()
                            .frame(width: 36, alignment: .trailing)
                    }
                    .frame(width: 51, alignment: .trailing)
                }
            } compactTrailing: {
                if context.state.offline {
                    Text("Offline").font(readoutValueFont)
                        .foregroundStyle(.secondary)
                } else {
                    // ONE child: the Mac compact region stacks separate
                    // children vertically (the unit wrapped to a second
                    // line), so arrow, value and unit share one HStack.
                    HStack(spacing: 3) {
                        Text("↑").font(readoutValueFont)
                            .frame(width: 12, alignment: .leading)
                        Text(context.state.up)
                            .font(readoutValueFont).monospacedDigit()
                            .frame(width: 36, alignment: .leading)
                        Text(context.state.unit)
                            .font(readoutUnitFont).monospacedDigit()
                            .frame(width: 28, alignment: .leading)
                    }
                    .frame(width: 82, alignment: .leading)
                }
            } minimal: {
                Text(context.state.offline ? "⚠" : "⇅").font(readoutValueFont)
            }
        }
    }
}
