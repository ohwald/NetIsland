import ActivityKit
import Foundation
import os
import SwiftUI
import WidgetKit

/// Widget-side twin of `LiveNetSpeedAttributes` (must stay field-identical to
/// `ActivityKit/NetSpeedActivityController.swift`). All new fields beyond the
/// original `down/up/unit/offline` are Optional so archived activities decode
/// cleanly instead of dropping the pill.
nonisolated struct LiveNetSpeedAttributes: ActivityAttributes {
    struct Share: Codable, Hashable {
        var label: String
        var percent: Int
    }

    struct NetworkIntel: Codable, Hashable {
        var bearer: String
        var bearerMetered: Bool
        var vpnActive: Bool
        var vpnInterface: String
        var vpnPercent: Int
        var latencyMs: Int?
        var latencyRange: String
        var latencySpike: Bool
        var activeConnections: Int
        var lens: Int
        var confirmingReset: Bool
        var sessionSince: String
        var totalDown: String
        var totalUp: String
        var graphDown: [Int]
        var graphUp: [Int]
        /// Wall-clock second of the newest sample; the conveyor phase-locks
        /// its slide to it. Optional so archived payloads re-decode.
        var sampleAt: Double?
        /// Sticky axis ceiling in KB/s, computed in the model; the panel
        /// renders with exactly this scale instead of re-deriving its own.
        var graphCeiling: Int?
        var geoShares: [Share]
        var appShares: [Share]
        var domainShares: [Share]
        var protocolShares: [Share]
    }

    struct ContentState: Codable, Hashable {
        var down: String
        var downUnit: String?
        var up: String
        var upUnit: String?
        var compactDown: String?
        var compactDownUnit: String?
        var compactUp: String?
        var compactUpUnit: String?
        var unit: String
        var minimalArrow: String?
        var minimalDigits: String?
        var minimalUnit: String?
        var offline: Bool
        var network: NetworkIntel?

        var resolvedDownUnit: String { downUnit ?? unit }
        var resolvedUpUnit: String { upUnit ?? unit }
        var shortDownUnit: String { compactDownUnit ?? resolvedDownUnit.first.map(String.init) ?? "K" }
        var shortUpUnit: String { compactUpUnit ?? resolvedUpUnit.first.map(String.init) ?? "K" }
        var pillDown: String { compactDown ?? down }
        var pillUp: String { compactUp ?? up }
    }
    var interfaceName: String
}

/// Design tokens mirrored from `design/tokens/{colors,lengths}.elyx` (the
/// widget extension cannot link the app target directly). Ink monochrome +
/// system accent blue + `Surface.warning` amber only for 5G/spike/reset.
private enum IslandTokens {
    static let ink = Color.white
    static let secondary = Color.white.opacity(0.55)
    static let hairline = Color.white.opacity(0.12)
    static let keyline = Color.white.opacity(0.16)
    static let insetFill = Color.white.opacity(0.08)
    static let controlFill = Color.white.opacity(0.14)
    static let arrowInk = Color(red: 0xA8 / 255, green: 0xA8 / 255, blue: 0xAD / 255)
    static let accent = Color(red: 0x0A / 255, green: 0x84 / 255, blue: 0xFF / 255)
    static let accentLight = Color(red: 0x7C / 255, green: 0xC0 / 255, blue: 0xFF / 255)
    static let uplink = Color(red: 0x5A / 255, green: 0xD8 / 255, blue: 0xA6 / 255)
    static let warning = Color(red: 0xFF / 255, green: 0x9F / 255, blue: 0x0A / 255)
    // Compact slot budget matched to Apple's native menu-bar pill scale (13 pt
    // Semibold — matches the adjacent privacy pill's digits). Compact values
    // are at most 3 digits ("999" or "9.9"), so "↓ 999 M" fits cleanly inside
    // 58 pt with zero ellipsis truncation.
    static let compactSlotWidth: CGFloat = 58
    static let compactValueFont = Font.system(size: 13, weight: .semibold)
    static let compactUnitFont = Font.system(size: 11, weight: .semibold)
    static let compactArrowFont = Font.system(size: 11, weight: .bold)
    static let nextLensURL = URL(string: "netisland://lens/next")!
    static let resetPromptURL = URL(string: "netisland://reset/prompt")!
    static let resetConfirmURL = URL(string: "netisland://reset/confirm")!
    static let resetCancelURL = URL(string: "netisland://reset/cancel")!
    static func lensURL(_ index: Int) -> URL {
        URL(string: "netisland://lens/\(index)")!
    }
}

@main
@available(macOS 27.3, *)
struct NetSpeedActivityBundle: WidgetBundle {
    var body: some Widget {
        NetSpeedLiveActivity()
    }
}

/// System Live Activity matching `design/screens/liveActivity.elyx`:
/// - Compact: balanced 54 pt flanks with per-direction short units (↓ 18.6M | ↑ 3.1K)
/// - Minimal: live dominant speed (↓19M), never a static glyph
/// - Expanded: wraps around camera (no forehead), concentric inset with 60 s
///   sparkline, Ping + active connections, 4 switchable network lenses
///   (VPN/Geo, Apps, Domains, Protocols), and inline Reset confirmation
/// - Menu Bar Dropdown (non-island Macs & external displays): unified 360×160
///   network-focused popover matching the Expanded layout.
@available(macOS 27.3, *)
struct NetSpeedLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LiveNetSpeedAttributes.self) { context in
            // Tech Talk 111467 (3:20): return the menu-bar expanded popover
            // view directly — wrapping it in a root GeometryReader collapses
            // SwiftUI's intrinsic sizeThatFits to ~200×68 pt, clipping the
            // bottom inset and wrapping numbers mid-digit.
            // Do NOT attach `.widgetURL(cardURL)`: clicking non-button space
            // inside the system popover must keep the popover calm instead of
            // opening the legacy NSPanel card over the menu bar.
            MenuBarNetworkPopover(state: context.state)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    ExpandedDirectionCluster(
                        arrow: "↓",
                        value: context.state.down,
                        unit: context.state.resolvedDownUnit,
                        caption: "Download",
                        bold: true,
                        alignment: .leading
                    )
                }
                DynamicIslandExpandedRegion(.trailing) {
                    ExpandedDirectionCluster(
                        arrow: "↑",
                        value: context.state.up,
                        unit: context.state.resolvedUpUnit,
                        caption: "Upload",
                        bold: false,
                        alignment: .trailing
                    )
                }
                DynamicIslandExpandedRegion(.center) {
                    BearerBadgeRow(state: context.state)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    NetworkExpandedInset(state: context.state, cornerRadius: 28)
                }
            } compactLeading: {
                // ONE HStack child per compact region (macOS stacks separate
                // children vertically inside the pill).
                if context.state.offline {
                    HStack(spacing: 0) {
                        Text("⚠")
                            .font(IslandTokens.compactValueFont)
                            .foregroundStyle(IslandTokens.warning)
                    }
                } else {
                    HStack(spacing: 2) {
                        Text("↓")
                            .font(IslandTokens.compactArrowFont)
                            .foregroundStyle(IslandTokens.arrowInk)
                        Text(context.state.pillDown)
                            .font(IslandTokens.compactValueFont)
                            .monospacedDigit()
                            .foregroundStyle(IslandTokens.ink)
                            .contentTransition(.identity)
                            .fixedSize(horizontal: true, vertical: false)
                        Text(context.state.shortDownUnit)
                            .font(IslandTokens.compactUnitFont)
                            .foregroundStyle(IslandTokens.secondary)
                            .contentTransition(.identity)
                    }
                    .transaction { $0.animation = nil }
                    .frame(width: IslandTokens.compactSlotWidth, alignment: .trailing)
                }
            } compactTrailing: {
                if context.state.offline {
                    HStack(spacing: 0) {
                        Text("Off")
                            .font(IslandTokens.compactValueFont)
                            .foregroundStyle(IslandTokens.secondary)
                    }
                } else {
                    HStack(spacing: 2) {
                        Text("↑")
                            .font(IslandTokens.compactArrowFont)
                            .foregroundStyle(IslandTokens.arrowInk)
                        Text(context.state.pillUp)
                            .font(IslandTokens.compactValueFont)
                            .monospacedDigit()
                            .foregroundStyle(IslandTokens.ink)
                            .contentTransition(.identity)
                            .fixedSize(horizontal: true, vertical: false)
                        Text(context.state.shortUpUnit)
                            .font(IslandTokens.compactUnitFont)
                            .foregroundStyle(IslandTokens.secondary)
                            .contentTransition(.identity)
                    }
                    .transaction { $0.animation = nil }
                    .frame(width: IslandTokens.compactSlotWidth, alignment: .leading)
                }
            } minimal: {
                if context.state.offline {
                    Text("⚠")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(IslandTokens.warning)
                } else {
                    HStack(spacing: 1) {
                        Text(context.state.minimalArrow ?? "↓")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(IslandTokens.arrowInk)
                        Text(context.state.minimalDigits ?? "0")
                            .font(.system(size: 11, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(IslandTokens.ink)
                        Text(context.state.minimalUnit ?? context.state.shortDownUnit)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(IslandTokens.secondary)
                    }
                }
            }
            .keylineTint(IslandTokens.keyline)
        }
    }
}

// MARK: - Shared Expanded Subviews (Dynamic Island & Menu Bar Popover)

@available(macOS 27.3, *)
private struct ExpandedDirectionCluster: View {
    let arrow: String
    let value: String
    let unit: String
    let caption: String
    let bold: Bool
    let alignment: HorizontalAlignment

    var body: some View {
        VStack(alignment: alignment, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(arrow)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(IslandTokens.arrowInk)
                Text(value)
                    .font(.system(size: 19, weight: bold ? .bold : .semibold))
                    .monospacedDigit()
                    .foregroundStyle(IslandTokens.ink)
                    .contentTransition(.identity)
                Text(unit)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(IslandTokens.secondary)
                    .contentTransition(.identity)
            }
            .transaction { $0.animation = nil }
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            Text(caption)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(IslandTokens.secondary)
                .lineLimit(1)
        }
    }
}

/// Pure routing label formatter mirrored from `NetIslandKit.VpnRoutingStatus`
/// (the widget extension cannot link the app target directly).
@available(macOS 27.3, *)
private enum WidgetVpnLabel {
    static func badge(net: LiveNetSpeedAttributes.NetworkIntel?) -> String? {
        guard let net, net.vpnActive, net.vpnPercent > 0 else { return nil }
        if net.vpnPercent >= 95 { return "Full VPN · 100%" }
        return "Split · \(net.vpnPercent)% VPN"
    }

    static func detail(net: LiveNetSpeedAttributes.NetworkIntel?) -> String {
        guard let net, net.vpnActive, net.vpnPercent > 0 else { return "Direct" }
        let iface = net.vpnInterface.isEmpty ? "utun" : net.vpnInterface
        if net.vpnPercent >= 95 { return "100% via \(iface)" }
        return "\(net.vpnPercent)% \(iface) · \(100 - net.vpnPercent)% direct"
    }
}

@available(macOS 27.3, *)
private struct BearerBadgeRow: View {
    let state: LiveNetSpeedAttributes.ContentState

    var body: some View {
        let net = state.network
        let bearer = state.offline ? "Offline" : (net?.bearer ?? "Wi-Fi")
        let metered = net?.bearerMetered ?? false
        let vpnBadge = state.offline ? nil : WidgetVpnLabel.badge(net: net)

        HStack(spacing: 5) {
            Text(bearer)
                .font(.system(size: 10, weight: metered || state.offline ? .semibold : .medium))
                .foregroundStyle(metered || state.offline ? IslandTokens.warning : IslandTokens.secondary)
            if let vpnBadge {
                Text(vpnBadge)
                    .font(.system(size: 9, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(IslandTokens.uplink)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(IslandTokens.uplink.opacity(0.16), in: Capsule())
                    .lineLimit(1)
            }
        }
    }
}

/// Concentric inset block shared by Dynamic Island `.bottom` (r=28/30) and
/// the non-island menu bar dropdown popover (r=16). Prioritizes the full-width
/// 60 s download/upload time-series chart above secondary RTT/connection stats
/// and the four direct breakdown lenses.
@available(macOS 27.3, *)
private struct NetworkExpandedInset: View {
    let state: LiveNetSpeedAttributes.ContentState
    let cornerRadius: CGFloat

    private static let lensTitles = ["Route", "Apps", "Domains", "Protocols"]

    var body: some View {
        let net = state.network
        VStack(spacing: 8) {
            timeSeriesSection(net: net)
            secondaryStatusRow(net: net)
            Rectangle()
                .fill(IslandTokens.hairline)
                .frame(height: 1)
            if net?.confirmingReset == true {
                resetConfirmRow
            } else {
                lensTabBar(active: net?.lens ?? 0)
                lowerLensBand(net: net)
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity)
        .background(IslandTokens.insetFill, in: RoundedRectangle(cornerRadius: cornerRadius))
    }

    @ViewBuilder
    private func timeSeriesSection(net: LiveNetSpeedAttributes.NetworkIntel?) -> some View {
        let down = net?.graphDown ?? []
        let up = net?.graphUp ?? []
        let peakKB = max(0, (down + up).max() ?? 0)

        VStack(spacing: 4) {
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(IslandTokens.accent)
                        .frame(width: 8, height: 2.5)
                    Text("Down")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(IslandTokens.ink)
                }
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(IslandTokens.uplink)
                        .frame(width: 8, height: 2.5)
                    Text("Up")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(IslandTokens.ink)
                }
                Spacer(minLength: 4)
                Text("Peak \(Self.formatPeak(kbPerSec: peakKB))")
                    .font(.system(size: 10, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(IslandTokens.secondary)
            }

            SparklineView(down: down, up: up,
                          sampleAt: net?.sampleAt, ceilingKB: net?.graphCeiling)
                .frame(maxWidth: .infinity)
                .frame(height: 60)

            HStack {
                Text("-60 s")
                Spacer()
                Text("-30 s")
                Spacer()
                Text("Now")
            }
            .font(.system(size: 9, weight: .regular))
            .monospacedDigit()
            .foregroundStyle(IslandTokens.secondary.opacity(0.8))
        }
    }

    private static func formatPeak(kbPerSec: Int) -> String {
        if kbPerSec >= 1024 * 1024 {
            return String(format: "%.1f GB/s", Double(kbPerSec) / (1024 * 1024))
        }
        if kbPerSec >= 1024 {
            return String(format: "%.1f MB/s", Double(kbPerSec) / 1024.0)
        }
        return "\(kbPerSec) KB/s"
    }

    @ViewBuilder
    private func secondaryStatusRow(net: LiveNetSpeedAttributes.NetworkIntel?) -> some View {
        let confirming = net?.confirmingReset ?? false
        let pingText = net?.latencyMs.map { "\($0) ms" } ?? "— ms"
        let conn = net?.activeConnections ?? 0
        let spike = net?.latencySpike ?? false

        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Text("RTT \(pingText)")
                    .foregroundStyle(spike ? IslandTokens.warning : IslandTokens.secondary)
                Text("\(conn) conn")
                    .foregroundStyle(IslandTokens.secondary)
            }
            .font(.system(size: 10, weight: .medium))
            .monospacedDigit()
            .lineLimit(1)

            Spacer(minLength: 4)

            if confirming {
                Text("↓ \(net?.totalDown ?? "0 KB")  ↑ \(net?.totalUp ?? "0 KB")")
                    .font(.system(size: 10, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(IslandTokens.ink)
            } else {
                Text("↓ \(net?.totalDown ?? "0 KB") · ↑ \(net?.totalUp ?? "0 KB")")
                    .font(.system(size: 10, weight: .regular))
                    .monospacedDigit()
                    .foregroundStyle(IslandTokens.secondary)
                    .lineLimit(1)

                Link(destination: IslandTokens.resetPromptURL) {
                    Text("Reset")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(IslandTokens.ink)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(IslandTokens.controlFill, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func lensTabBar(active: Int) -> some View {
        HStack(spacing: 4) {
            ForEach(Array(Self.lensTitles.enumerated()), id: \.offset) { idx, title in
                let isOn = idx == active
                Link(destination: IslandTokens.lensURL(idx)) {
                    Text(title)
                        .font(.system(size: 10, weight: isOn ? .semibold : .medium))
                        .foregroundStyle(isOn ? IslandTokens.ink : IslandTokens.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .background(
                            isOn ? IslandTokens.controlFill : Color.clear,
                            in: RoundedRectangle(cornerRadius: 6)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
    }

    private var resetConfirmRow: some View {
        HStack(spacing: 8) {
            Text("Restart session stats?")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(IslandTokens.ink)
            Spacer(minLength: 4)
            Link(destination: IslandTokens.resetCancelURL) {
                Text("Cancel")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(IslandTokens.ink)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(IslandTokens.controlFill, in: Capsule())
            }
            .buttonStyle(.plain)
            Link(destination: IslandTokens.resetConfirmURL) {
                Text("Reset")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(IslandTokens.warning)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(IslandTokens.warning.opacity(0.22), in: Capsule())
                    .overlay(Capsule().stroke(IslandTokens.warning.opacity(0.55), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }

    @ViewBuilder
    private func lowerLensBand(net: LiveNetSpeedAttributes.NetworkIntel?) -> some View {
        let lens = net?.lens ?? 0
        switch lens {
        case 1:
            SegmentedShareRow(
                items: net?.appShares ?? [],
                emptyText: "Sampling app traffic…"
            )
        case 2:
            SegmentedShareRow(
                items: net?.domainShares ?? [],
                emptyText: "Sampling domain traffic…"
            )
        case 3:
            SegmentedShareRow(
                items: net?.protocolShares ?? [],
                emptyText: "Sampling protocols…"
            )
        default:
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(WidgetVpnLabel.detail(net: net))
                        .font(.system(size: 10, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(IslandTokens.ink)
                        .lineLimit(1)
                    let pct = (net?.vpnActive ?? false) ? max(0, min(100, net?.vpnPercent ?? 0)) : 0
                    ProportionalBar(segments: [
                        (Double(pct), IslandTokens.uplink),
                        (Double(max(0, 100 - pct)), IslandTokens.hairline),
                    ])
                }
                .frame(maxWidth: 140)

                SegmentedShareRow(
                    items: net?.geoShares ?? [],
                    emptyText: "Region pending"
                )
            }
        }
    }
}

@available(macOS 27.3, *)
private struct SegmentedShareRow: View {
    let items: [LiveNetSpeedAttributes.Share]
    let emptyText: String

    private static let palette: [Color] = [
        IslandTokens.accent,
        IslandTokens.accent.opacity(0.50),
        Color.white.opacity(0.26),
    ]

    var body: some View {
        if items.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text(emptyText)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(IslandTokens.secondary)
                ProportionalBar(segments: [(100, IslandTokens.hairline)])
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    ForEach(Array(items.prefix(3).enumerated()), id: \.offset) { idx, item in
                        Text("\(item.label) \(item.percent)%")
                            .font(.system(size: 10, weight: idx == 0 ? .semibold : .medium))
                            .monospacedDigit()
                            .foregroundStyle(idx == 0 ? IslandTokens.ink : IslandTokens.secondary)
                            .lineLimit(1)
                        if idx < min(items.count, 3) - 1 {
                            Spacer(minLength: 2)
                        }
                    }
                }
                let segs = Array(items.prefix(3).enumerated()).map { idx, item in
                    (Double(max(1, item.percent)), Self.palette[min(idx, Self.palette.count - 1)])
                }
                ProportionalBar(segments: segs)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

@available(macOS 27.3, *)
private struct ProportionalBar: View {
    let segments: [(weight: Double, color: Color)]

    var body: some View {
        GeometryReader { geo in
            let total = max(1, segments.reduce(0) { $0 + $1.weight })
            HStack(spacing: 1) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, seg in
                    if seg.weight > 0 {
                        Rectangle()
                            .fill(seg.color)
                            .frame(width: max(2, geo.size.width * CGFloat(seg.weight / total)))
                    }
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: 4)
    }
}

@available(macOS 27.3, *)
private struct SparklineView: View {
    let down: [Int]
    let up: [Int]
    /// Wall-clock second of the newest sample; drives the conveyor phase.
    let sampleAt: Double?
    /// Sticky axis ceiling in KB/s from the model. Nil on payloads from
    /// older builds: fall back to a local quantized estimate.
    let ceilingKB: Int?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Rigid conveyor like the card graph: between payloads the path is
    /// frozen and only the offset moves, phase-locked to the sample time.
    private var flowing: Bool {
        !reduceMotion && sampleAt != nil && down.count >= 2
    }

    var body: some View {
        GeometryReader { geo in
            let maxValue = ceilingKB.map { max($0, 4) }
                ?? Self.scaledCeiling(max(4, (down + up).max() ?? 0))
            // 60 one-second samples span the strip; the newest enters at the
            // right edge ("Now") and the oldest exits clipped on the left.
            let slot = geo.size.width / 59
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !flowing)) { timeline in
                let phase = flowing
                    ? min(max(CGFloat(timeline.date.timeIntervalSince1970 - (sampleAt ?? 0)), 0), 1)
                    : 0
                ZStack {
                    // Subtle horizontal reference gridlines (25%, 50%, 75%)
                    Path { p in
                        for frac in [0.25, 0.5, 0.75] {
                            let y = geo.size.height * frac
                            p.move(to: CGPoint(x: 0, y: y))
                            p.addLine(to: CGPoint(x: geo.size.width, y: y))
                        }
                    }
                    .stroke(Color.white.opacity(0.07), lineWidth: 1)

                    area(down, maxValue: maxValue, slot: slot, in: geo.size)
                        .fill(IslandTokens.accent.opacity(0.18))
                    curve(down, maxValue: maxValue, slot: slot, in: geo.size)
                        .stroke(IslandTokens.accent, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))

                    area(up, maxValue: maxValue, slot: slot, in: geo.size)
                        .fill(IslandTokens.uplink.opacity(0.15))
                    curve(up, maxValue: maxValue, slot: slot, in: geo.size)
                        .stroke(IslandTokens.uplink, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
                }
                .offset(x: -phase * slot) // grid: ok conveyor slide — continuous time flow, not a layout nudge
            }
        }
        .clipped()
        // A payload swap is a ring-buffer shift, not a shape change: the
        // system's default content animation would morph every peak upward.
        // Same transaction kill the capsule rows above already use.
        .transaction { $0.animation = nil }
    }

    private func x(_ i: Int, count: Int, slot: CGFloat, width: CGFloat) -> CGFloat {
        width - CGFloat(count - 1 - i) * slot
    }

    private func curve(_ values: [Int], maxValue: Int, slot: CGFloat, in size: CGSize) -> Path {
        var path = Path()
        let count = values.count
        guard count > 1, slot > 0, size.height > 0 else { return path }
        func pt(_ i: Int, _ v: Int) -> CGPoint {
            CGPoint(
                x: x(i, count: count, slot: slot, width: size.width),
                y: size.height * (1 - CGFloat(v) / CGFloat(maxValue))
            )
        }
        path.move(to: pt(0, values[0]))
        for i in 1..<count { path.addLine(to: pt(i, values[i])) }
        return path
    }

    private func area(_ values: [Int], maxValue: Int, slot: CGFloat, in size: CGSize) -> Path {
        var path = curve(values, maxValue: maxValue, slot: slot, in: size)
        let count = values.count
        guard count > 1, slot > 0, size.height > 0 else { return path }
        path.addLine(to: CGPoint(x: x(count - 1, count: count, slot: slot, width: size.width), y: size.height))
        path.addLine(to: CGPoint(x: x(0, count: count, slot: slot, width: size.width), y: size.height))
        path.closeSubpath()
        return path
    }

    /// Quantized axis ceiling (1/2/5×10ᵏ, KB/s): the scale changes only when
    /// a sample crosses a step, instantly — an animated rescale would move
    /// data the user is reading.
    private static func scaledCeiling(_ raw: Int) -> Int {
        let magnitude = pow(10, floor(log10(Double(raw))))
        let fraction = Double(raw) / magnitude
        let step: Double = fraction <= 1 ? 1 : fraction <= 2 ? 2 : fraction <= 5 ? 5 : 10
        return Int(step * magnitude)
    }
}

/// Non-island Mac & external display menu-bar dropdown popover (matching
/// `design/screens/liveActivity.elyx` `menuBarLiveActivity` & Apple Support
/// 120684: content sits directly on the system's translucent dark popover
/// surface with no double-bezel inner black box).
@available(macOS 27.3, *)
private struct MenuBarNetworkPopover: View {
    let state: LiveNetSpeedAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                ExpandedDirectionCluster(
                    arrow: "↓",
                    value: state.down,
                    unit: state.resolvedDownUnit,
                    caption: "Download",
                    bold: true,
                    alignment: .leading
                )
                Spacer(minLength: 4)
                BearerBadgeRow(state: state)
                Spacer(minLength: 4)
                ExpandedDirectionCluster(
                    arrow: "↑",
                    value: state.up,
                    unit: state.resolvedUpUnit,
                    caption: "Upload",
                    bold: false,
                    alignment: .trailing
                )
            }
            .padding(.horizontal, 4)

            NetworkExpandedInset(state: state, cornerRadius: 16)
        }
        .padding(14)
        .frame(minWidth: 320, idealWidth: 348, maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(IslandTokens.ink)
        .environment(\.colorScheme, .dark)
    }
}
