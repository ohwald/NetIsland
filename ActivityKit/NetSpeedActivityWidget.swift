import ActivityKit
import Foundation
import os
import SwiftUI
import WidgetKit

/// Widget-side `ActivityAttributes` using `LiveActivityState` compiled directly
/// from `Sources/NetIslandKit/ActivityPayload.swift` — one single wire format.
nonisolated struct LiveNetSpeedAttributes: ActivityAttributes {
    typealias Share = LiveActivityShare
    typealias NetworkIntel = LiveActivityNetworkIntel
    typealias ContentState = LiveActivityState
    var interfaceName: String
}

/// Design tokens mirrored by hand (the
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

    /// Resolves the user-chosen accent from the payload, falling back to Apple
    /// system blue when the accent is "system" or absent in archived payloads.
    static func resolvedAccent(_ hex: UInt32?) -> Color {
        guard let hex else { return accent }
        return Color(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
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

/// System Live Activity, in three tiers:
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
                HStack(spacing: 0) {
                    if let mark = CapsuleMark(context.state) {
                        mark.symbol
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
                }
            } compactTrailing: {
                HStack(spacing: 0) {
                    if let mark = CapsuleMark(context.state) {
                        mark.word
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
                }
            } minimal: {
                // The limited-width circle has room for the mark alone.
                if let mark = CapsuleMark(context.state) {
                    mark.symbol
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

/// What the capsule shows when it shows no speeds: the offline mark, which
/// stays until the network is back, or a notice the app sends for a few
/// seconds. Offline wins over a notice. Meaning never rides on colour
/// alone: every mark has a symbol and a word, except in the minimal circle,
/// which keeps the symbol.
@available(macOS 27.3, *)
private struct CapsuleMark {
    private static let triangle = "exclamationmark.triangle.fill"

    private enum Ink {
        /// Orange, for what needs attention.
        case warning
        /// Dim, for a state that stays: offline.
        case calm
        case primary

        var color: Color {
            switch self {
            case .warning: IslandTokens.warning
            case .calm: IslandTokens.secondary
            case .primary: IslandTokens.ink
            }
        }
    }

    private let symbolName: String
    private let text: String
    private let symbolInk: Ink
    private let wordInk: Ink

    init?(_ state: LiveActivityState) {
        if state.offline {
            symbolName = Self.triangle
            text = String(localized: "Offline")
            symbolInk = .warning
            // It stays until the network is back; a loud word would shout all day.
            wordInk = .calm
        } else if let notice = state.notice {
            text = notice.word
            switch notice.kind {
            case "recovered": symbolName = "checkmark"
            // A hotspot is metered: the triangle, not the switch arrows.
            case "bearer": symbolName = notice.warning ? Self.triangle : "arrow.left.arrow.right"
            case "wifi": symbolName = "wifi"
            case "vpn": symbolName = Self.triangle
            default: return nil
            }
            symbolInk = notice.warning ? .warning : .primary
            wordInk = notice.warning ? .warning : .primary
        } else {
            return nil
        }
    }

    var symbol: some View {
        Image(systemName: symbolName)
            .font(.system(size: symbolName == Self.triangle ? 10 : 11, weight: .semibold))
            .foregroundStyle(symbolInk.color)
    }

    var word: some View {
        Text(text)
            .font(IslandTokens.compactValueFont)
            .monospacedDigit()
            .foregroundStyle(wordInk.color)
            .lineLimit(1)
            .frame(maxWidth: 110, alignment: .leading)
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
        if net.vpnPercent >= 95 { return String(localized: "Full VPN · 100%") }
        return String(format: String(localized: "Split · %d%% VPN"), net.vpnPercent)
    }

    static func detail(net: LiveNetSpeedAttributes.NetworkIntel?) -> String {
        guard let net, net.vpnActive, net.vpnPercent > 0 else { return String(localized: "Direct") }
        let iface = net.vpnInterface.isEmpty ? "utun" : net.vpnInterface
        if net.vpnPercent >= 95 {
            return String(format: String(localized: "100%% via %@"), iface)
        }
        return String(format: String(localized: "%d%% %@ · %d%% direct"),
                      net.vpnPercent, iface, 100 - net.vpnPercent)
    }
}

@available(macOS 27.3, *)
private struct BearerBadgeRow: View {
    let state: LiveNetSpeedAttributes.ContentState

    var body: some View {
        let net = state.network
        let rawBearer = state.offline ? "Offline" : (net?.bearer ?? "Wi-Fi")
        let bearer = String(localized: String.LocalizationValue(rawBearer))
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

    /// Highest sample in the visible minute. A ring payload also carries
    /// samples waiting to enter and ones that already left.
    static func windowPeakKB(down: [Int], up: [Int], tick: Int?) -> Int {
        guard let tick else { return max(0, (down + up).max() ?? 0) }
        let head = (tick - 1) % SparklineView.capacity
        var peak = 0
        for k in 0..<min(SparklineView.capacity, down.count, up.count) {
            let age = (head - k + SparklineView.capacity) % SparklineView.capacity
            if (1...60).contains(age) { peak = max(peak, down[k], up[k]) }
        }
        return peak
    }

    @ViewBuilder
    private func timeSeriesSection(net: LiveNetSpeedAttributes.NetworkIntel?) -> some View {
        let down = net?.graphDown ?? []
        let up = net?.graphUp ?? []
        let peakKB = Self.windowPeakKB(down: down, up: up, tick: net?.graphTick)
        let accent = IslandTokens.resolvedAccent(net?.accentHex)

        VStack(spacing: 4) {
            HStack(spacing: 10) {
                HStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 1)
                        .fill(accent)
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
                Text("Peak \(net?.peakText ?? Self.formatPeak(kbPerSec: peakKB))")
                    .font(.system(size: 10, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(IslandTokens.secondary)
            }

            SparklineView(down: down, up: up, tick: net?.graphTick,
                          step: net?.graphStep, ceilingKB: net?.graphCeiling,
                          intervalSeconds: net?.sampleIntervalSeconds ?? 1,
                          accent: accent)
                .frame(maxWidth: .infinity)
                .frame(height: 60)

            HStack {
                Text(net?.windowLeftLabel ?? "-60 s")
                Spacer()
                Text(net?.windowMidLabel ?? "-30 s")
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
                    Text(String(localized: String.LocalizationValue(title)))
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
        let accent = IslandTokens.resolvedAccent(net?.accentHex)
        switch lens {
        case 1:
            SegmentedShareRow(
                items: net?.appShares ?? [],
                emptyText: String(localized: "Sampling app traffic…"),
                accent: accent
            )
        case 2:
            SegmentedShareRow(
                items: net?.domainShares ?? [],
                emptyText: String(localized: "Enable in Settings"),
                accent: accent
            )
        case 3:
            SegmentedShareRow(
                items: net?.protocolShares ?? [],
                emptyText: String(localized: "Sampling protocols…"),
                accent: accent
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
                    emptyText: String(localized: "Off by default"),
                    accent: accent
                )
            }
        }
    }
}

@available(macOS 27.3, *)
private struct SegmentedShareRow: View {
    let items: [LiveNetSpeedAttributes.Share]
    let emptyText: String
    let accent: Color

    private var palette: [Color] {
        [
            accent,
            accent.opacity(0.50),
            Color.white.opacity(0.26),
        ]
    }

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
                let colors = palette
                let segs = Array(items.prefix(3).enumerated()).map { idx, item in
                    (Double(max(1, item.percent)), colors[min(idx, colors.count - 1)])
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
    /// The model's graph ring: 60 slots visible, one waiting to enter on the
    /// right, and `parkSlots` leaving on the left and as many parked on the
    /// right. Must match `IslandModel.graphRingCapacity`.
    static let capacity = 73
    static let parkSlots = 6
    /// The app paces pushes to one per 3 s. Two pushes in a row stay
    /// seamless while their steps add up to `parkSlots` + 1, so any run of
    /// steps up to this one slides; a larger step is a gap the system
    /// throttled, and redraws in place.
    static let slideLimit = 3

    let down: [Int]
    let up: [Int]
    /// Sample count of the newest sample (the ring head) and the samples
    /// advanced since the previous push. Nil on payloads from older builds,
    /// which carried a plain window: those draw as one static polyline.
    let tick: Int?
    let step: Int?
    /// Sticky axis ceiling in KB/s from the model; nil falls back locally.
    let ceilingKB: Int?
    /// Sampling cadence in seconds (1, 3, or 5) so the conveyor glides at 1 slot
    /// per sampling interval.
    let intervalSeconds: Int
    let accent: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The strip slides only while a push is one slot per second: at most
    /// `slideLimit` samples, and no Reduce Motion.
    private var slide: Bool {
        guard !reduceMotion, let step else { return false }
        return (1...Self.slideLimit).contains(step)
    }

    private var ceiling: Int {
        ceilingKB.map { max($0, 4) } ?? Self.scaledCeiling(max(4, (down + up).max() ?? 0))
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Self.gridlines(in: geo.size)
                    .stroke(Color.white.opacity(0.07), lineWidth: 1)
                if let tick {
                    ring(tick: tick, in: geo.size)
                } else {
                    windowStrip(in: geo.size)
                }
            }
        }
        .clipped()
        // WidgetKit morphs each shape from its previous push and pairs
        // vertices by their place in the path. A window redrawn oldest-first
        // would make every point rise or fall to its neighbour's value; the
        // ring keeps each sample in a segment of its own, so the morph is a
        // rigid slide. A sliding push advanced `step` samples and slides
        // `step * intervalSeconds` seconds: one slot per sampling interval.
        .animation(slide ? .linear(duration: Double((step ?? 1) * max(intervalSeconds, 1))) : nil, value: tick)
    }

    /// One view per ring slot, holding the piece from its sample to the next
    /// younger one. A slot keeps its sample between pushes and moves left by
    /// exactly the step, like every other slot, so peaks keep their height.
    private func ring(tick: Int, in size: CGSize) -> some View {
        let slot = size.width / 59
        let ceiling = ceiling
        let head = (tick - 1) % Self.capacity
        let count = min(down.count, up.count, Self.capacity)
        let sampled = min(tick, Self.capacity)
        // Breaks in the ring, all off the strip's right end: the piece from
        // the last parked slot back to the oldest one still leaving, and on
        // a sliding push the pieces through the slots it moved from leaving
        // to parked. Drawn, those would sweep across the strip; they return
        // next push where they belong, off the right end.
        let parked = slide ? (step ?? 0) : 0
        return ForEach(0..<count, id: \.self) { k in
            let next = (k + 1) % Self.capacity
            let age = (head - k + Self.capacity) % Self.capacity
            let nextAge = age == 0 ? Self.capacity - 1 : age - 1
            let afterHead = (k - head + Self.capacity) % Self.capacity
            if !(Self.parkSlots - max(parked, 1) < afterHead && afterHead <= Self.parkSlots),
               age < sampled, nextAge < sampled {
                ConveyorSegment(
                    downA: Self.point(down[k], age: age, ceiling: ceiling, slot: slot, height: size.height),
                    downB: Self.point(down[next], age: nextAge, ceiling: ceiling, slot: slot, height: size.height),
                    upA: Self.point(up[k], age: age, ceiling: ceiling, slot: slot, height: size.height),
                    upB: Self.point(up[next], age: nextAge, ceiling: ceiling, slot: slot, height: size.height),
                    base: size.height,
                    accent: accent)
            }
        }
    }

    /// Where a sample sits `age` seconds after it was taken: age 0 waits one
    /// slot right of the strip, 1-60 span it, 61-66 leave on the left, and
    /// the oldest six park right of age 0, oldest nearest. A parked slot is
    /// the next to be overwritten, so a multi-sample push moves it by the
    /// same distance as everything else.
    static func x(_ age: Int, slot: CGFloat) -> CGFloat {
        let column = age < capacity - parkSlots ? 60 - age : 60 + capacity - age
        return CGFloat(column) * slot
    }

    private static func point(_ kb: Int, age: Int, ceiling: Int, slot: CGFloat,
                              height: CGFloat) -> CGPoint {
        CGPoint(x: x(age, slot: slot),
                y: height * (1 - CGFloat(min(kb, ceiling)) / CGFloat(ceiling)))
    }

    /// Horizontal reference lines at 25%, 50% and 75%.
    private static func gridlines(in size: CGSize) -> Path {
        Path { p in
            for frac in [0.25, 0.5, 0.75] {
                let y = size.height * frac
                p.move(to: CGPoint(x: 0, y: y))
                p.addLine(to: CGPoint(x: size.width, y: y))
            }
        }
    }

    /// Payloads from before the ring: a window oldest-first, drawn whole.
    private func windowStrip(in size: CGSize) -> some View {
        let maxValue = ceiling
        return ZStack {
            Self.area(down, maxValue: maxValue, in: size)
                .fill(accent.opacity(0.18))
            Self.curve(down, maxValue: maxValue, in: size)
                .stroke(accent, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
            Self.area(up, maxValue: maxValue, in: size)
                .fill(IslandTokens.uplink.opacity(0.15))
            Self.curve(up, maxValue: maxValue, in: size)
                .stroke(IslandTokens.uplink, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        }
    }

    private static func curve(_ values: [Int], maxValue: Int, in size: CGSize) -> Path {
        var path = Path()
        let count = values.count
        guard count > 1, size.width > 0, size.height > 0 else { return path }
        func pt(_ i: Int, _ v: Int) -> CGPoint {
            CGPoint(
                x: size.width * CGFloat(i) / CGFloat(count - 1),
                y: size.height * (1 - CGFloat(v) / CGFloat(maxValue))
            )
        }
        path.move(to: pt(0, values[0]))
        for i in 1..<count { path.addLine(to: pt(i, values[i])) }
        return path
    }

    private static func area(_ values: [Int], maxValue: Int, in size: CGSize) -> Path {
        var path = curve(values, maxValue: maxValue, in: size)
        guard values.count > 1 else { return path }
        path.addLine(to: CGPoint(x: size.width, y: size.height))
        path.addLine(to: CGPoint(x: 0, y: size.height))
        path.closeSubpath()
        return path
    }

    /// Quantized axis ceiling (1/2/5×10ᵏ) for payloads that carry none.
    private static func scaledCeiling(_ raw: Int) -> Int {
        let magnitude = pow(10, floor(log10(Double(raw))))
        let fraction = Double(raw) / magnitude
        let step: Double = fraction <= 1 ? 1 : fraction <= 2 ? 2 : fraction <= 5 ? 5 : 10
        return Int(step * magnitude)
    }
}

/// One slot-to-slot piece of both curves. A view of its own, so WidgetKit
/// pairs it with itself on the next push and the morph only slides it left.
private struct ConveyorSegment: View {
    let downA: CGPoint
    let downB: CGPoint
    let upA: CGPoint
    let upB: CGPoint
    let base: CGFloat
    let accent: Color

    var body: some View {
        ZStack {
            Self.area(downA, downB, base: base).fill(accent.opacity(0.18))
            Self.line(downA, downB)
                .stroke(accent, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
            Self.area(upA, upB, base: base).fill(IslandTokens.uplink.opacity(0.15))
            Self.line(upA, upB)
                .stroke(IslandTokens.uplink, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
        }
        // Segments only ever appear off the strip's right end and disappear
        // off its left; a transition would add nothing but a fade there.
        .transition(.identity)
    }

    private static func line(_ a: CGPoint, _ b: CGPoint) -> Path {
        Path { p in
            p.move(to: a)
            p.addLine(to: b)
        }
    }

    private static func area(_ a: CGPoint, _ b: CGPoint, base: CGFloat) -> Path {
        Path { p in
            p.move(to: a)
            p.addLine(to: b)
            p.addLine(to: CGPoint(x: b.x, y: base))
            p.addLine(to: CGPoint(x: a.x, y: base))
            p.closeSubpath()
        }
    }
}

/// Non-island Mac & external display menu-bar dropdown popover (matching
/// the menu-bar pill & Apple Support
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
