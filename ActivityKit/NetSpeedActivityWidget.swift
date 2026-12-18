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
/// ActivityKit/NetSpeedActivityController.swift).
nonisolated struct LiveNetSpeedAttributes: ActivityAttributes {
    struct Row: Codable, Hashable {
        var name: String
        var badge: String
        var ip: String
        var down: String
        var up: String
        var unit: String
    }

    /// The expanded dropdown card (S-040). OPTIONAL on purpose: WidgetKit
    /// re-decodes archived activities with the CURRENT extension code, and
    /// a required new key makes pre-card archives fail to decode — the
    /// whole pill then renders nothing. An optional field decodes as nil
    /// for those, and the views fall back to the compact readout.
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

    struct ContentState: Codable, Hashable {
        var down: String
        var up: String
        var unit: String
        var offline: Bool
        var card: Card?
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
            // macOS 27.3 "menu bar expanded content": the system renders
            // this closure as the menu bar item while collapsed AND in the
            // dropdown container when the compact pill is clicked (Tech
            // Talk 111467, `CurtainActivityMenuBarExpandedContent`).
            // Only the tall container gets the island card; the menu bar
            // row stays empty so the compact pill is the one readout there.
            GeometryReader { proxy in
                if proxy.size.height > 40 {
                    MenuBarExpandedCard(state: context.state)
                } else {
                    Color.clear.frame(width: 0, height: 0)
                }
            }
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

/// The island card, rebuilt for the system's menu-bar dropdown container
/// (S-040). Self-contained: the extension cannot link the app's UI tokens,
/// so the island's documented black-surface palette (Surfaces.swift, the
/// "blend with the hardware notch" exception) is mirrored here, with the
/// default speed-theme direction hues.
@available(macOS 27.3, *)
struct MenuBarExpandedCard: View {
    let state: LiveNetSpeedAttributes.ContentState

    private let ink = Color.white
    private let dim = Color.white.opacity(0.55)
    private let hairline = Color.white.opacity(0.12)
    private let downHue = Color(red: 0x0A / 255, green: 0x84 / 255, blue: 0xFF / 255)
    private let upHue = Color(red: 0xFF / 255, green: 0x9F / 255, blue: 0x0A / 255)

    var body: some View {
        if let card = state.card {
            cardBody(card)
        } else {
            // Archived pre-card state: compact readout, not an empty shell.
            HStack(spacing: 8) {
                Text("↓ \(state.down) \(state.unit)").monospacedDigit()
                Text("↑ \(state.up) \(state.unit)")
                    .foregroundStyle(dim).monospacedDigit()
            }
            .font(.system(size: 12, weight: .medium))
            .padding(8)
        }
    }

    private func cardBody(_ card: LiveNetSpeedAttributes.Card) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            headline
            speedGraph(card)
            interfaces(card)
            addresses(card)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 20))
        .foregroundStyle(ink)
        .environment(\.colorScheme, .dark)
    }

    private var headline: some View {
        HStack(alignment: .top) {
            cluster(arrow: "↓", value: state.down, unit: state.unit,
                    title: "Download", tone: downHue, alignment: .leading)
            Spacer(minLength: 8)
            cluster(arrow: "↑", value: state.up, unit: state.unit,
                    title: "Upload", tone: upHue, alignment: .trailing)
        }
    }

    private func cluster(arrow: String, value: String, unit: String,
                         title: String, tone: Color,
                         alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(arrow).font(.system(size: 15, weight: .semibold)).foregroundStyle(tone)
                Text(value).font(.system(size: 22, weight: .semibold).monospacedDigit())
                Text(unit).font(.system(size: 11, weight: .medium)).foregroundStyle(dim)
            }
            Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(dim)
        }
    }

    private func speedGraph(_ card: LiveNetSpeedAttributes.Card) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Speed").font(.system(size: 11, weight: .semibold)).foregroundStyle(dim)
                Spacer()
                Text("Peak \(card.peak)  60 s")
                    .font(.system(size: 10, weight: .medium)).foregroundStyle(dim)
            }
            let maxValue = max(4, (card.graphDown + card.graphUp).max() ?? 0)
            GeometryReader { geo in
                ZStack {
                    curve(card.graphDown, maxValue: maxValue, in: geo.size)
                        .stroke(downHue, lineWidth: 1.5)
                    curve(card.graphUp, maxValue: maxValue, in: geo.size)
                        .stroke(upHue, lineWidth: 1.5)
                }
            }
            .frame(height: 64)
        }
    }

    private func curve(_ values: [Int], maxValue: Int, in size: CGSize) -> Path {
        var path = Path()
        let count = values.count
        guard count > 1, size.width > 0, size.height > 0 else { return path }
        func point(_ i: Int, _ v: Int) -> CGPoint {
            CGPoint(x: size.width * CGFloat(i) / CGFloat(count - 1),
                    y: size.height * (1 - CGFloat(v) / CGFloat(maxValue)))
        }
        path.move(to: point(0, values[0]))
        for i in 1..<count { path.addLine(to: point(i, values[i])) }
        return path
    }

    private func interfaces(_ card: LiveNetSpeedAttributes.Card) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("Interfaces")
            if card.rows.isEmpty {
                Text("No active interfaces").font(.system(size: 11)).foregroundStyle(dim)
            }
            ForEach(Array(card.rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 8) {
                    Text(row.badge)
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(dim)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(hairline))
                    Text(row.name).font(.system(size: 12, weight: .medium))
                    if !row.ip.isEmpty {
                        Text(row.ip).font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(dim)
                    }
                    Spacer(minLength: 8)
                    Text("↓ \(row.down) ↑ \(row.up) \(row.unit)")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                }
            }
            HStack {
                Text("Connection").font(.system(size: 11)).foregroundStyle(dim)
                Spacer()
                Text(card.connected ? "Connected" : "Disconnected")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(card.connected ? ink : Color.orange)
            }
            totalRow("Total Download", arrow: "↓", value: card.totalDown)
            totalRow("Total Upload", arrow: "↑", value: card.totalUp)
        }
    }

    private func totalRow(_ label: String, arrow: String, value: String) -> some View {
        HStack {
            Text(label).font(.system(size: 11)).foregroundStyle(dim)
            Spacer()
            Text("\(arrow)\(value)").font(.system(size: 11, weight: .medium).monospacedDigit())
        }
    }

    private func addresses(_ card: LiveNetSpeedAttributes.Card) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("Addresses")
            if !card.publicIP.isEmpty { addressRow("Public IPv4", card.publicIP) }
            if !card.region.isEmpty { addressRow("Region", card.region) }
            if !card.mac.isEmpty { addressRow("MAC Address", card.mac) }
            if !card.ipv6.isEmpty { addressRow("IPv6", card.ipv6) }
        }
    }

    private func addressRow(_ label: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            Text(label).font(.system(size: 11)).foregroundStyle(dim)
            Spacer()
            Text(value).font(.system(size: 11, weight: .medium).monospacedDigit())
                .lineLimit(1)
                .truncationMode(.middle)
        }
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(dim)
    }
}
