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
        var loadTier: Int?
        var network: NetworkIntel?

        var resolvedDownUnit: String { downUnit ?? unit }
        var resolvedUpUnit: String { upUnit ?? unit }
        var shortDownUnit: String { compactDownUnit ?? resolvedDownUnit.first.map(String.init) ?? "K" }
        var shortUpUnit: String { compactUpUnit ?? resolvedUpUnit.first.map(String.init) ?? "K" }
        var pillDown: String { compactDown ?? down }
        var pillUp: String { compactUp ?? up }
        var resolvedLoadTier: Int { loadTier ?? 0 }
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
    static let warning = Color(red: 0xFF / 255, green: 0x9F / 255, blue: 0x0A / 255)

    /// System capsule outer keyline tint by speed tier (idle / active / fast).
    static func keylineColor(for tier: Int, offline: Bool) -> Color {
        if offline { return warning.opacity(0.75) }
        switch tier {
        case 2:  return accentLight
        case 1:  return accent.opacity(0.65)
        default: return keyline
        }
    }
    // Compact slot budget matched to Apple's native menu-bar pill scale (13 pt
    // Semibold — matches the adjacent privacy pill's digits). Compact values
    // are at most 3 digits ("999" or "9.9"), so "↓ 999 M" fits cleanly inside
    // 58 pt with zero ellipsis truncation.
    static let compactSlotWidth: CGFloat = 58
    static let compactValueFont = Font.system(size: 13, weight: .semibold)
    static let compactUnitFont = Font.system(size: 11, weight: .semibold)
    static let compactArrowFont = Font.system(size: 11, weight: .bold)
    static let cardURL = URL(string: "netisland://card")!
    static let nextLensURL = URL(string: "netisland://lens/next")!
    static let resetPromptURL = URL(string: "netisland://reset/prompt")!
    static let resetConfirmURL = URL(string: "netisland://reset/confirm")!
    static let resetCancelURL = URL(string: "netisland://reset/cancel")!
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
            MenuBarNetworkPopover(state: context.state)
                .widgetURL(IslandTokens.cardURL)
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
            .widgetURL(IslandTokens.cardURL)
            .keylineTint(IslandTokens.keylineColor(
                for: context.state.resolvedLoadTier,
                offline: context.state.offline
            ))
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

@available(macOS 27.3, *)
private struct BearerBadgeRow: View {
    let state: LiveNetSpeedAttributes.ContentState

    var body: some View {
        let net = state.network
        let bearer = state.offline ? "Offline" : (net?.bearer ?? "Wi-Fi")
        let metered = net?.bearerMetered ?? false
        let vpnOn = net?.vpnActive ?? false

        HStack(spacing: 5) {
            Text(bearer)
                .font(.system(size: 10, weight: metered || state.offline ? .semibold : .medium))
                .foregroundStyle(metered || state.offline ? IslandTokens.warning : IslandTokens.secondary)
            if vpnOn && !state.offline {
                Text("VPN")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(IslandTokens.accentLight)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(IslandTokens.accent.opacity(0.24), in: Capsule())
            }
        }
    }
}

/// Concentric inset block shared by Dynamic Island `.bottom` (r=28/30) and
/// the non-island menu bar dropdown popover (r=16).
@available(macOS 27.3, *)
private struct NetworkExpandedInset: View {
    let state: LiveNetSpeedAttributes.ContentState
    let cornerRadius: CGFloat

    var body: some View {
        let net = state.network
        VStack(spacing: 8) {
            upperBand(net: net)
            Rectangle()
                .fill(IslandTokens.hairline)
                .frame(height: 1)
            if net?.confirmingReset == true {
                resetConfirmRow
            } else {
                Link(destination: IslandTokens.nextLensURL) {
                    lowerLensBand(net: net)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .background(IslandTokens.insetFill, in: RoundedRectangle(cornerRadius: cornerRadius))
        .overlay {
            SpeedRingOverlay(
                tier: state.resolvedLoadTier,
                offline: state.offline,
                cornerRadius: cornerRadius
            )
        }
    }

    @ViewBuilder
    private func upperBand(net: LiveNetSpeedAttributes.NetworkIntel?) -> some View {
        let confirming = net?.confirmingReset ?? false
        HStack(spacing: 10) {
            SparklineView(
                down: net?.graphDown ?? [],
                up: net?.graphUp ?? []
            )
            .frame(width: confirming ? 124 : 92, height: 24)
            Spacer(minLength: 4)

            if confirming {
                VStack(alignment: .trailing, spacing: 1) {
                    Text("↓ \(net?.totalDown ?? "0 KB")  ↑ \(net?.totalUp ?? "0 KB")")
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(IslandTokens.ink)
                    Text("Session since \(net?.sessionSince ?? "boot") · \(net?.activeConnections ?? 0) conn")
                        .font(.system(size: 10, weight: .regular))
                        .monospacedDigit()
                        .foregroundStyle(IslandTokens.secondary)
                }
            } else {
                VStack(alignment: .trailing, spacing: 1) {
                    let pingText = net?.latencyMs.map { "\($0) ms" } ?? "— ms"
                    let conn = net?.activeConnections ?? 0
                    let spike = net?.latencySpike ?? false
                    Text("\(pingText) · \(conn) conn")
                        .font(.system(size: 11, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(spike ? IslandTokens.warning : IslandTokens.ink)
                    let range = net?.latencyRange ?? ""
                    Text(range.isEmpty ? "↓ \(net?.totalDown ?? "0 KB")  ↑ \(net?.totalUp ?? "0 KB")" : range)
                        .font(.system(size: 10, weight: .regular))
                        .monospacedDigit()
                        .foregroundStyle(IslandTokens.secondary)
                }

                Link(destination: IslandTokens.resetPromptURL) {
                    Text("Reset")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(IslandTokens.ink)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(IslandTokens.controlFill, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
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
                    HStack {
                        let iface = (net?.vpnInterface ?? "").isEmpty ? "Direct" : "VPN · \(net!.vpnInterface)"
                        Text(iface)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(IslandTokens.secondary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text("\(net?.vpnPercent ?? 0)%")
                            .font(.system(size: 11, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(IslandTokens.ink)
                    }
                    ProportionalBar(segments: [
                        (Double(net?.vpnPercent ?? 0), IslandTokens.accent),
                        (Double(max(0, 100 - (net?.vpnPercent ?? 0))), IslandTokens.hairline),
                    ])
                }
                .frame(maxWidth: 116)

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

    var body: some View {
        GeometryReader { geo in
            let maxValue = max(4, (down + up).max() ?? 0)
            ZStack {
                curve(up, maxValue: maxValue, in: geo.size)
                    .stroke(IslandTokens.accent.opacity(0.45), lineWidth: 1.5)
                curve(down, maxValue: maxValue, in: geo.size)
                    .stroke(IslandTokens.accent, lineWidth: 1.5)
            }
        }
    }

    private func curve(_ values: [Int], maxValue: Int, in size: CGSize) -> Path {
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
        .overlay {
            SpeedRingOverlay(
                tier: state.resolvedLoadTier,
                offline: state.offline,
                cornerRadius: 20
            )
            .padding(2)
        }
        .foregroundStyle(IslandTokens.ink)
        .environment(\.colorScheme, .dark)
    }
}

/// Concentric inner glow ring signaling live speed tier inside the Live
/// Activity expanded surfaces:
/// - idle (< 10 KB/s): silent hairline
/// - active (10 KB/s–1 MB/s): calm soft accent rim
/// - fast (≥ 1 MB/s): bright luminous gradient rim + subtle inner halo
/// - offline: amber warning rim
@available(macOS 27.3, *)
private struct SpeedRingOverlay: View {
    let tier: Int
    let offline: Bool
    let cornerRadius: CGFloat

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius)
        if offline {
            shape
                .strokeBorder(IslandTokens.warning.opacity(0.65), lineWidth: 1.5)
                .allowsHitTesting(false)
        } else if tier >= 2 {
            ZStack {
                shape
                    .strokeBorder(
                        LinearGradient(
                            colors: [
                                IslandTokens.accentLight.opacity(0.95),
                                IslandTokens.accent.opacity(0.75),
                                IslandTokens.accentLight.opacity(0.90),
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.5
                    )
                shape
                    .strokeBorder(IslandTokens.accent.opacity(0.32), lineWidth: 4)
                    .blur(radius: 3)
            }
            .clipShape(shape)
            .allowsHitTesting(false)
        } else if tier == 1 {
            shape
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            IslandTokens.accentLight.opacity(0.42),
                            IslandTokens.accent.opacity(0.24),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 1.25
                )
                .allowsHitTesting(false)
        } else {
            EmptyView()
        }
    }
}
