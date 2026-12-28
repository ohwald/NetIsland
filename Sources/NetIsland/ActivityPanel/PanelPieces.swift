import SwiftUI

// The import is conditional: these files compile into the capsule's extension
// too (PanelTokens.swift says how).
#if canImport(NetIslandKit)
import NetIslandKit
#endif

extension CapsuleAction {
    /// The URL the capsule's panel opens for this action, carrying the token
    /// the payload brought. Quit and copy need it; the others ignore it.
    func url(in state: LiveActivityState) -> URL {
        url(token: state.panel?.token ?? "")
    }
}

/// The four traffic breakdowns the panel can show, and the order of their tabs.
enum PanelLens {
    static let titles = ["Route", "Apps", "Domains", "Protocols"]
}

/// A pill-shaped label or button on the capsule's dark surface.
struct PanelPill: View {
    let label: String
    var systemImage: String?
    var tint: Color = PanelInk.primary
    var fill: Color = PanelInk.control
    /// True to stretch to the width offered, with the label centred.
    var fillsWidth = false

    var body: some View {
        HStack(spacing: PanelSpace.xs) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(PanelFont.footnote)
            }
            Text(label)
                .font(PanelFont.callout)
                .lineLimit(1)
        }
        .foregroundStyle(tint)
        .frame(maxWidth: fillsWidth ? .infinity : nil)
        .padding(.horizontal, PanelSpace.sm)
        .padding(.vertical, PanelSpace.xs)
        .background(fill, in: Capsule())
    }
}

/// A bar split in proportion, like a stacked progress bar.
struct PanelBar: View {
    let segments: [(weight: Double, color: Color)]

    var body: some View {
        GeometryReader { geo in
            let total = max(1, segments.reduce(0) { $0 + $1.weight })
            HStack(spacing: 1) {
                ForEach(Array(segments.enumerated()), id: \.offset) { _, segment in
                    if segment.weight > 0 {
                        Rectangle()
                            .fill(segment.color)
                            .frame(width: max(2, geo.size.width * CGFloat(segment.weight / total)))
                    }
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: PanelSpace.xs)
    }
}

/// One breakdown as labels over a bar: the top three shares.
struct PanelShareRow: View {
    let items: [LiveActivityShare]
    let emptyText: String
    let accent: Color

    private var palette: [Color] {
        [accent, accent.opacity(0.5), Color.white.opacity(0.26)]
    }

    var body: some View {
        if items.isEmpty {
            VStack(alignment: .leading, spacing: PanelSpace.xs) {
                Text(emptyText)
                    .font(PanelFont.caption)
                    .foregroundStyle(PanelInk.secondary)
                PanelBar(segments: [(100, PanelInk.hairline)])
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            let shown = Array(items.prefix(3))
            VStack(alignment: .leading, spacing: PanelSpace.xs) {
                HStack(spacing: PanelSpace.sm) {
                    ForEach(Array(shown.enumerated()), id: \.offset) { index, item in
                        Text("\(item.label) \(item.percent)%")
                            .font(PanelFont.caption.weight(index == 0 ? .semibold : .medium))
                            .monospacedDigit()
                            .foregroundStyle(index == 0 ? PanelInk.primary : PanelInk.secondary)
                            .lineLimit(1)
                    }
                }
                let colors = palette
                PanelBar(segments: shown.enumerated().map { index, item in
                    (Double(max(1, item.percent)), colors[min(index, colors.count - 1)])
                })
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The tabs that pick a breakdown. Each is a link to the app, which answers
/// with the next payload.
struct PanelLensTabs: View {
    let active: Int
    let token: String

    var body: some View {
        HStack(spacing: PanelSpace.xs) {
            ForEach(Array(PanelLens.titles.enumerated()), id: \.offset) { index, title in
                let isOn = index == active
                Link(destination: CapsuleAction.showLens(index).url(token: token)) {
                    Text(String(localized: String.LocalizationValue(title)))
                        .font(PanelFont.caption.weight(isOn ? .semibold : .medium))
                        .foregroundStyle(isOn ? PanelInk.primary : PanelInk.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, PanelSpace.xs)
                        .background(isOn ? PanelInk.control : Color.clear, in: RoundedRectangle(cornerRadius: PanelSpace.sm))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: PanelSpace.sm))
    }
}

/// Routing label of the session's VPN split, mirrored from
/// `NetIslandKit.VpnRoutingStatus`: the extension cannot link the app.
enum PanelVpnLabel {
    static func badge(net: LiveActivityNetworkIntel?) -> String? {
        guard let net, net.vpnActive, net.vpnPercent > 0 else { return nil }
        if net.vpnPercent >= 95 { return String(localized: "Full VPN · 100%") }
        return String(format: String(localized: "Split · %d%% VPN"), net.vpnPercent)
    }

    static func detail(net: LiveActivityNetworkIntel?) -> String {
        guard let net, net.vpnActive, net.vpnPercent > 0 else { return String(localized: "Direct") }
        let iface = net.vpnInterface.isEmpty ? "utun" : net.vpnInterface
        if net.vpnPercent >= 95 {
            return String(format: String(localized: "100%% via %@"), iface)
        }
        return String(format: String(localized: "%d%% %@ · %d%% direct"),
                      net.vpnPercent, iface, 100 - net.vpnPercent)
    }
}

/// The breakdown on show: the one the active tab picked, or Route alone
/// while there are no tabs to pick with.
struct PanelLensBand: View {
    let net: LiveActivityNetworkIntel?

    var body: some View {
        let accent = PanelHues.accent(net)
        let lens = net?.offersBreakdownTabs == true ? (net?.lens ?? 0) : 0
        switch lens {
        case 1:
            PanelShareRow(items: net?.appShares ?? [], emptyText: String(localized: "Sampling app traffic…"), accent: accent)
        case 2:
            PanelShareRow(items: net?.domainShares ?? [], emptyText: String(localized: "Enable in Settings"), accent: accent)
        case 3:
            PanelShareRow(items: net?.protocolShares ?? [], emptyText: String(localized: "Sampling protocols…"), accent: accent)
        default:
            // The route's own block: how much goes through the VPN. Beside
            // it the shares by country, but only while the app sends them:
            // without the peer-country service there is nothing to show, and
            // a placeholder here read as a stray "Off by default".
            let shares = net?.geoShares ?? []
            HStack(spacing: PanelSpace.md) {
                vpnSplit.frame(maxWidth: shares.isEmpty ? .infinity : 140)
                if !shares.isEmpty {
                    PanelShareRow(items: shares, emptyText: "", accent: accent)
                }
            }
        }
    }

    private var vpnSplit: some View {
        VStack(alignment: .leading, spacing: PanelSpace.xs) {
            Text(PanelVpnLabel.detail(net: net))
                .font(PanelFont.caption)
                .monospacedDigit()
                .foregroundStyle(PanelInk.primary)
                .lineLimit(1)
            let percent = (net?.vpnActive ?? false) ? max(0, min(100, net?.vpnPercent ?? 0)) : 0
            PanelBar(segments: [
                (Double(percent), PanelInk.inkSecondCurve),
                (Double(max(0, 100 - percent)), PanelInk.hairline),
            ])
        }
    }
}

/// "Restart session stats?" with Cancel and Reset, in place of the reset
/// button once it was tapped.
struct PanelResetPrompt: View {
    let token: String

    var body: some View {
        HStack(spacing: PanelSpace.sm) {
            Text("Restart session stats?")
                .font(PanelFont.callout)
                .foregroundStyle(PanelInk.primary)
            Spacer(minLength: PanelSpace.xs)
            Link(destination: CapsuleAction.cancelReset.url(token: token)) {
                PanelPill(label: String(localized: "Cancel"))
            }
            .buttonStyle(.plain)
            Link(destination: CapsuleAction.confirmReset.url(token: token)) {
                PanelPill(label: String(localized: "Reset"), tint: PanelInk.warning, fill: PanelInk.warning.opacity(0.22))
                    .overlay(Capsule().stroke(PanelInk.warning.opacity(0.55), lineWidth: 1))
            }
            .buttonStyle(.plain)
        }
    }
}

/// Download or upload in the Dynamic Island's leading or trailing region:
/// arrow, value and unit on one line, the direction named below.
struct PanelSpeedCluster: View {
    let arrow: String
    let value: String
    let unit: String
    let caption: LocalizedStringKey
    let bold: Bool
    let alignment: HorizontalAlignment
    let arrowColor: Color

    var body: some View {
        VStack(alignment: alignment, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(arrow)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(arrowColor)
                Text(value)
                    .font(.system(size: 19, weight: bold ? .bold : .semibold))
                    .monospacedDigit()
                    .foregroundStyle(PanelInk.primary)
                    .contentTransition(.identity)
                Text(unit)
                    .font(PanelFont.footnote)
                    .foregroundStyle(PanelInk.secondary)
                    .contentTransition(.identity)
            }
            .transaction { $0.animation = nil }
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            Text(caption)
                .font(PanelFont.caption)
                .foregroundStyle(PanelInk.secondary)
                .lineLimit(1)
        }
    }
}

/// The network's name between the two speeds on the Dynamic Island, with
/// the VPN badge when the session used one.
struct PanelBearerBadge: View {
    let state: LiveActivityState

    var body: some View {
        let net = state.network
        let rawBearer = state.offline ? "Offline" : (net?.bearer ?? "Wi-Fi")
        let bearer = String(localized: String.LocalizationValue(rawBearer))
        let metered = net?.bearerMetered ?? false
        let vpnBadge = state.offline ? nil : PanelVpnLabel.badge(net: net)

        HStack(spacing: PanelSpace.xs) {
            Text(bearer)
                .font(PanelFont.caption.weight(metered || state.offline ? .semibold : .medium))
                .foregroundStyle(metered || state.offline ? PanelInk.warning : PanelInk.secondary)
            if let vpnBadge {
                Text(vpnBadge)
                    .font(.system(size: 9, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(PanelInk.inkSecondCurve)
                    .padding(.horizontal, PanelSpace.sm - 2)
                    .padding(.vertical, 2)
                    .background(PanelInk.inkSecondCurve.opacity(0.16), in: Capsule())
                    .lineLimit(1)
            }
        }
    }
}
