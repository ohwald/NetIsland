import ActivityKit
import Foundation
import os.log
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

/// Fixed fields for the menu-bar readout. Mirror of the island's 12/36/28 pt
/// fields (UI/Layout.swift) at the same 11 pt font — the width never changes
/// with the numbers, so the menu bar row stays put.
private let readoutArrowWidth: CGFloat = 12
private let readoutValueWidth: CGFloat = 36
private let readoutUnitWidth: CGFloat = 28
private let readoutValueFont = Font.system(size: 11, weight: .semibold)
private let readoutUnitFont = Font.system(size: 11, weight: .medium)

/// Temporary render probe (remove once the menu-bar/container anatomy is
/// pinned): logs the proposed size each surface gets, so the height guard
/// can be set from data instead of guesses. Debug level — invisible in
/// normal console output.
@available(macOS 27.3, *)
enum RenderProbe {
    private static let logger = Logger(
        subsystem: "com.nux.netisland.activity", category: "probe")

    static func hit(_ surface: String, _ size: CGSize, hasCard: Bool) {
        logger.debug("surface=\(surface, privacy: .public) w=\(size.width, format: .fixed(precision: 1)) h=\(size.height, format: .fixed(precision: 1)) card=\(hasCard, format: .default)")
    }
}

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
            // macOS 27.3 "menu bar expanded content": the system renders
            // this closure as the menu bar item while collapsed AND in the
            // dropdown container when the compact pill is clicked (Tech
            // Talk 111467, `CurtainActivityMenuBarExpandedContent`). The
            // tall dropdown container gets the island card; the menu bar
            // row (≤ 45 pt) stays the compact one-row readout so the
            // compact pill is the single readout there.
            GeometryReader { proxy in
                let _ = RenderProbe.hit("menuBarClosure", proxy.size,
                                        hasCard: context.state.card != nil)
                if proxy.size.height > 45, let card = context.state.card {
                    MenuBarExpandedCard(card: card, state: context.state)
                } else if proxy.size.height > 45 {
                    // Archived pre-card state: compact readout, not empty.
                    compactReadout(context.state)
                } else {
                    Color.clear.frame(width: 0, height: 0)
                }
            }
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text("").font(.system(size: 1)).onAppear {
                        RenderProbe.hit("island.leading", .zero,
                                        hasCard: context.state.card != nil)
                    }
                    Text("↓ \(context.state.down) \(context.state.unit)")
                        .font(.system(size: 11, weight: .semibold).monospacedDigit())
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text("").font(.system(size: 1)).onAppear {
                        RenderProbe.hit("island.trailing", .zero,
                                        hasCard: context.state.card != nil)
                    }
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
                    HStack(spacing: 3) {
                        Text("↓").font(readoutValueFont)
                            .frame(width: readoutArrowWidth, alignment: .leading)
                        Text(context.state.down)
                            .font(readoutValueFont).monospacedDigit()
                            .frame(width: readoutValueWidth, alignment: .trailing)
                    }
                }
            } compactTrailing: {
                if context.state.offline {
                    Text("Offline")
                        .font(readoutValueFont).foregroundStyle(.secondary)
                } else {
                    // ONE child: the Mac compact region stacks separate
                    // children vertically (the unit wrapped to a second
                    // line), so arrow, value and unit share one HStack.
                    HStack(spacing: 3) {
                        Text("↑").font(readoutValueFont)
                            .frame(width: readoutArrowWidth, alignment: .leading)
                        Text(context.state.up)
                            .font(readoutValueFont).monospacedDigit()
                            .frame(width: readoutValueWidth, alignment: .leading)
                        Text(context.state.unit)
                            .font(readoutUnitFont).monospacedDigit()
                            .frame(width: readoutUnitWidth, alignment: .leading)
                    }
                }
            } minimal: {
                Text(context.state.offline ? "⚠" : "⇅").font(readoutValueFont)
            }
        }
    }

    /// The collapsed menu-bar row: one line, fixed fields, both directions.
    private func compactReadout(_ state: LiveNetSpeedAttributes.ContentState)
        -> some View {
        HStack(spacing: 6) {
            if state.offline {
                Text("⚠ Offline").font(readoutValueFont).foregroundStyle(.secondary)
            } else {
                Text("↓").font(readoutValueFont)
                Text(state.down).font(readoutValueFont).monospacedDigit()
                Text("↑").font(readoutValueFont)
                Text(state.up).font(readoutValueFont).monospacedDigit()
                Text(state.unit).font(readoutUnitFont).monospacedDigit()
            }
        }
        .padding(.horizontal, 4)
    }
}

/// The island card, rebuilt for the system's menu-bar dropdown container
/// (S-040). Self-contained: the extension cannot link the app's UI tokens,
/// so the island's documented black-surface palette (Surfaces.swift, the
/// "blend with the hardware notch" exception) is mirrored here, with the
/// default speed-theme direction hues.
@available(macOS 27.3, *)
struct MenuBarExpandedCard: View {
    let card: LiveNetSpeedAttributes.Card
    let state: LiveNetSpeedAttributes.ContentState

    private let ink = Color.white
    private let dim = Color.white.opacity(0.55)
    private let hairline = Color.white.opacity(0.12)
    private let downHue = Color(red: 0x0A / 255, green: 0x84 / 255, blue: 0xFF / 255)
    private let upHue = Color(red: 0xFF / 255, green: 0x9F / 255, blue: 0x0A / 255)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            headline
            speedGraph
            interfaces
            addresses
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

    private var speedGraph: some View {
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

    private var interfaces: some View {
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
                Text(state.connected ? "Connected" : "Disconnected")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(state.connected ? ink : Color.orange)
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

    private var addresses: some View {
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
