import SwiftUI

// The import is conditional: these files compile into the capsule's extension
// too (PanelTokens.swift says how).
#if canImport(NetIslandKit)
import NetIslandKit
#endif

/// The capsule's panel: what opens under the capsule in the menu bar. One
/// page, read from top to bottom — the speeds and the network, the minute's
/// curve, the traffic breakdowns, the interfaces, this session's traffic,
/// the usage, the addresses — and at the bottom the two things the app's old
/// menu offered: Settings and Quit.
///
/// A section shows only when it has something to show: offline, there is no
/// traffic to break down; a Mac on Ethernet has no Wi-Fi row, and the public
/// address appears only while the opt-in lookup is on. The payload carries
/// every word already translated and formatted; the extension only lays it
/// out.
struct CapsulePanel: View {
    /// The panel's width, matched to the approved design.
    static let width: CGFloat = 360

    let state: LiveActivityState

    var body: some View {
        let net = state.network
        let panel = state.panel
        let token = panel?.token
        let chips = PanelNetworkChips.chips(for: state)
        VStack(alignment: .leading, spacing: PanelSpace.md) {
            PanelHeader(state: state)
            if !chips.isEmpty {
                PanelNetworkChips(chips: chips)
            }
            PanelGraphCard(net: net)
            if !state.offline {
                PanelLensBlock(net: net, token: token ?? "")
            }
            if let panel, !panel.interfaces.isEmpty {
                PanelSection("Interfaces") {
                    PanelInterfaceCard(rows: panel.interfaces, net: net)
                }
            }
            PanelSessionRow(net: net, token: token ?? "")
            if let usage = panel?.usage {
                PanelSection("Usage") {
                    PanelUsageTiles(usage: usage, net: net)
                }
            }
            if let panel, let card = PanelAddressCard(state: state, panel: panel) {
                PanelSection("Addresses") { card }
            }
            PanelFooter(token: token)
        }
        .padding(PanelSpace.lg)
        .frame(width: Self.width)
        .foregroundStyle(PanelInk.primary)
        .environment(\.colorScheme, .dark)
    }
}

/// A titled group of the panel.
struct PanelSection<Content: View>: View {
    let title: LocalizedStringKey
    @ViewBuilder let content: () -> Content

    init(_ title: LocalizedStringKey, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: PanelSpace.sm) {
            Text(title)
                .font(PanelFont.callout)
                .foregroundStyle(PanelInk.secondary)
            content()
        }
    }
}

/// Download large on the left; upload on the right, with the minute's peak
/// in the room the large figure leaves under it.
struct PanelHeader: View {
    let state: LiveActivityState

    var body: some View {
        let net = state.network
        HStack(alignment: .firstTextBaseline, spacing: PanelSpace.sm) {
            Text("↓")
                .font(PanelFont.arrowLarge)
                .foregroundStyle(PanelHues.arrowDown(net))
            Text(state.down)
                .font(PanelFont.title)
                .monospacedDigit()
                .foregroundStyle(PanelInk.primary)
                .contentTransition(.identity)
                .fixedSize(horizontal: true, vertical: false)
            Text(state.resolvedDownUnit)
                .font(PanelFont.unitLarge)
                .foregroundStyle(PanelInk.secondary)
                .contentTransition(.identity)
            Spacer(minLength: PanelSpace.sm)
            VStack(alignment: .trailing, spacing: PanelSpace.xs) {
                HStack(alignment: .firstTextBaseline, spacing: PanelSpace.sm) {
                    Text("↑")
                        .font(PanelFont.arrowSmall)
                        .foregroundStyle(PanelHues.arrowUp(net))
                    Text(state.up)
                        .font(PanelFont.emphasis)
                        .monospacedDigit()
                        .foregroundStyle(PanelInk.primary)
                        .contentTransition(.identity)
                        .fixedSize(horizontal: true, vertical: false)
                    Text(state.resolvedUpUnit)
                        .font(PanelFont.footnote)
                        .foregroundStyle(PanelInk.secondary)
                        .contentTransition(.identity)
                }
                if let peak = net?.peakText {
                    Text("Peak \(peak)")
                        .font(PanelFont.caption)
                        .monospacedDigit()
                        .foregroundStyle(PanelInk.secondary)
                }
            }
        }
        .lineLimit(1)
    }
}

/// One chip of the row under the speeds.
struct PanelNetworkChip: Hashable {
    let label: String
    var systemImage: String? = nil
    var tint: Color = PanelInk.secondary
}

/// The network's name and the region, then latency and connections when
/// there are any. One row while that holds everything; otherwise the network
/// keeps its row and the live figures take the one under it. No chip is ever
/// cut short to make a row fit.
struct PanelNetworkChips: View {
    let chips: [PanelNetworkChip]

    var body: some View {
        let first = chips.first.map { [$0] } ?? []
        let second = chips.count > 1 ? [chips[1]] : []
        let rest = Array(chips.dropFirst(2))
        ViewThatFits(in: .horizontal) {
            Self.row(chips)
            Self.stack([Array(chips.prefix(2)), rest])
            Self.stack([first, second + rest])
            Self.stack([first, second, rest])
        }
    }

    private static func stack(_ rows: [[PanelNetworkChip]]) -> some View {
        VStack(alignment: .leading, spacing: PanelSpace.sm) {
            ForEach(rows.filter { !$0.isEmpty }, id: \.self) { row($0) }
        }
    }

    private static func row(_ chips: [PanelNetworkChip]) -> some View {
        HStack(spacing: PanelSpace.sm) {
            ForEach(chips, id: \.self) { chip in
                PanelPill(label: chip.label, systemImage: chip.systemImage, tint: chip.tint, fill: PanelInk.card)
            }
        }
    }

    /// The chips for a state, in the order they matter.
    static func chips(for state: LiveActivityState) -> [PanelNetworkChip] {
        let net = state.network
        let panel = state.panel
        let needsAttention = state.offline || (panel?.metered ?? false)
        var chips: [PanelNetworkChip] = []
        if let link = panel?.link {
            chips.append(PanelNetworkChip(
                label: link,
                systemImage: symbol(for: net?.bearer, offline: state.offline),
                tint: needsAttention ? PanelInk.warning : PanelInk.secondary))
        }
        if let region = panel?.region {
            chips.append(PanelNetworkChip(label: region, systemImage: "globe"))
        }
        if let ms = net?.latencyMs {
            chips.append(PanelNetworkChip(
                label: String(format: String(localized: "RTT %@"), "\(ms) ms"),
                tint: (net?.latencySpike ?? false) ? PanelInk.warning : PanelInk.secondary))
        }
        if let count = net?.activeConnections, count > 0 {
            chips.append(PanelNetworkChip(label: String(format: String(localized: "%@ conn"), String(count))))
        }
        return chips
    }

    /// The bearer's symbol, by the raw name the payload carries.
    private static func symbol(for bearer: String?, offline: Bool) -> String? {
        guard !offline else { return nil }
        return switch bearer {
        case "Wi-Fi": "wifi"
        case "Ethernet": "network"
        case "5G Hotspot": "personalhotspot"
        default: nil
        }
    }
}

/// The breakdown on show, and — only while the Apps, Domains and Protocols
/// ones have data behind them — the tabs that pick it. Offline there is
/// nothing to break down, and the panel leaves the block out.
struct PanelLensBlock: View {
    let net: LiveActivityNetworkIntel?
    let token: String

    var body: some View {
        VStack(alignment: .leading, spacing: PanelSpace.sm) {
            if net?.offersBreakdownTabs == true {
                PanelLensTabs(active: net?.lens ?? 0, token: token)
            }
            PanelLensBand(net: net)
        }
    }
}

/// One card with a row per interface: what it is, its address, and what it
/// carries right now. A row with nothing moving reads "Idle".
struct PanelInterfaceCard: View {
    let rows: [LiveActivityInterfaceRow]
    let net: LiveActivityNetworkIntel?

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                if index > 0 {
                    Rectangle()
                        .fill(PanelInk.hairline)
                        .frame(height: 1)
                }
                HStack(alignment: .center, spacing: PanelSpace.sm) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(row.name) · \(row.kind)")
                            .font(PanelFont.body)
                            .foregroundStyle(PanelInk.primary)
                            .lineLimit(1)
                        if let address = row.address {
                            Text(address)
                                .font(PanelFont.callout.weight(.regular))
                                .monospacedDigit()
                                .foregroundStyle(PanelInk.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    Spacer(minLength: PanelSpace.sm)
                    if row.down == nil, row.up == nil {
                        Text("Idle")
                            .font(PanelFont.callout)
                            .foregroundStyle(PanelInk.tertiary)
                    } else {
                        VStack(alignment: .trailing, spacing: 2) {
                            if let down = row.down {
                                PanelSpeedLine(arrow: "↓", text: down, color: PanelHues.arrowDown(net))
                            }
                            if let up = row.up {
                                PanelSpeedLine(arrow: "↑", text: up, color: PanelHues.arrowUp(net))
                            }
                        }
                    }
                }
                .padding(.horizontal, PanelSpace.md)
                .padding(.vertical, PanelSpace.sm)
            }
        }
        .background(PanelInk.card, in: RoundedRectangle(cornerRadius: PanelSpace.md))
    }
}

/// An arrow and a figure on one line.
struct PanelSpeedLine: View {
    let arrow: String
    let text: String
    let color: Color

    var body: some View {
        HStack(spacing: 2) {
            Text(arrow)
                .font(PanelFont.arrowSmall)
                .foregroundStyle(color)
            Text(text)
                .font(PanelFont.callout)
                .monospacedDigit()
                .foregroundStyle(PanelInk.primary)
                .lineLimit(1)
        }
    }
}

/// What this session moved, and the reset button beside it. Once that was
/// tapped, the same row asks whether to restart the stats: the question is
/// answered where the button was, and the rest of the panel stays put.
struct PanelSessionRow: View {
    let net: LiveActivityNetworkIntel?
    let token: String

    var body: some View {
        if net?.confirmingReset == true {
            PanelResetPrompt(token: token)
        } else {
            HStack(spacing: PanelSpace.sm) {
                Text("This session")
                    .font(PanelFont.callout)
                    .foregroundStyle(PanelInk.secondary)
                PanelSpeedLine(arrow: "↓", text: net?.totalDown ?? "", color: PanelHues.arrowDown(net))
                PanelSpeedLine(arrow: "↑", text: net?.totalUp ?? "", color: PanelHues.arrowUp(net))
                Spacer(minLength: PanelSpace.xs)
                Link(destination: CapsuleAction.promptReset.url(token: token)) {
                    PanelPill(label: String(localized: "Reset"), systemImage: "arrow.clockwise")
                }
                .buttonStyle(.plain)
            }
            .font(PanelFont.callout.weight(.semibold))
        }
    }
}

/// Today, this week and this month, each with a bar under its figure.
struct PanelUsageTiles: View {
    let usage: LiveActivityUsage
    let net: LiveActivityNetworkIntel?

    var body: some View {
        let color = PanelHues.curveDown(net)
        let bars = usage.bars ?? []
        HStack(spacing: PanelSpace.sm) {
            tile("Today", usage.today, bars.count > 0 ? bars[0] : nil, color)
            tile("This Week", usage.week, bars.count > 1 ? bars[1] : nil, color)
            tile("This Month", usage.month, bars.count > 2 ? bars[2] : nil, color)
        }
    }

    private func tile(_ title: LocalizedStringKey, _ value: String, _ fill: Int?, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: PanelSpace.xs) {
            Text(title)
                .font(PanelFont.footnote)
                .foregroundStyle(PanelInk.secondary)
            Text(value)
                .font(PanelFont.emphasis)
                .monospacedDigit()
                .foregroundStyle(PanelInk.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let fill {
                PanelBar(segments: [(Double(fill), color), (Double(max(0, 100 - fill)), PanelInk.hairline)])
            }
        }
        .padding(PanelSpace.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PanelInk.card, in: RoundedRectangle(cornerRadius: PanelSpace.md))
    }
}

/// One card with a row per address. Tapping a row asks the app to copy it;
/// the row then reads "Copied" until the app says the moment is over. The
/// Wi-Fi signal is the last row when the details are on.
struct PanelAddressCard: View {
    let state: LiveActivityState
    let panel: LiveActivityPanel

    /// Nil when there is nothing to show at all.
    init?(state: LiveActivityState, panel: LiveActivityPanel) {
        self.state = state
        self.panel = panel
        let list = panel.addresses
        guard list?.ipv4 != nil || list?.ipv6 != nil || list?.publicIPv4 != nil || list?.mac != nil
                || panel.wifiDetail != nil else { return nil }
    }

    private struct Row {
        let label: LocalizedStringKey
        let value: String
        let copy: String?
        var lines = 1
    }

    private var rows: [Row] {
        let list = panel.addresses
        var rows: [Row] = []
        if let value = list?.ipv4 { rows.append(Row(label: "IPv4", value: value, copy: "ipv4")) }
        if let value = list?.ipv6 { rows.append(Row(label: "IPv6", value: value, copy: "ipv6")) }
        if let value = list?.publicIPv4 { rows.append(Row(label: "Public", value: value, copy: "public")) }
        if let value = list?.mac { rows.append(Row(label: "MAC", value: value, copy: "mac")) }
        if let signal = panel.wifiDetail { rows.append(Row(label: "Wi-Fi", value: signal, copy: nil, lines: 2)) }
        return rows
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                if index > 0 {
                    Rectangle()
                        .fill(PanelInk.hairline)
                        .frame(height: 1)
                }
                PanelAddressRow(
                    label: row.label, value: row.value, copyRow: row.copy, lines: row.lines,
                    copied: panel.copied, state: state)
            }
        }
        .background(PanelInk.card, in: RoundedRectangle(cornerRadius: PanelSpace.md))
    }
}

struct PanelAddressRow: View {
    let label: LocalizedStringKey
    let value: String
    /// The row's name in `netisland://copy/<name>`; nil for a row that only shows.
    var copyRow: String? = nil
    /// Lines the value takes: one, except the Wi-Fi signal, which the app
    /// sends ready-made on two.
    var lines = 1
    let copied: String?
    let state: LiveActivityState

    var body: some View {
        let isCopied = copyRow != nil && copied == copyRow
        let row = HStack(alignment: .firstTextBaseline, spacing: PanelSpace.sm) {
            Text(label)
                .font(PanelFont.callout)
                .foregroundStyle(PanelInk.secondary)
                .frame(width: PanelSpace.label, alignment: .leading)
            Text(value)
                .font(PanelFont.body)
                .monospacedDigit()
                .foregroundStyle(PanelInk.primary)
                .lineLimit(lines)
                .truncationMode(.middle)
                // A multi-line value keeps its lines: a tight height proposal
                // would otherwise fold it into one truncated line.
                .fixedSize(horizontal: false, vertical: lines > 1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if copyRow != nil {
                Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                    .font(PanelFont.footnote)
                    .foregroundStyle(isCopied ? PanelInk.primary : PanelInk.secondary)
                if isCopied {
                    Text("Copied")
                        .font(PanelFont.caption)
                        .foregroundStyle(PanelInk.secondary)
                }
            }
        }
        .padding(.horizontal, PanelSpace.md)
        .padding(.vertical, PanelSpace.xs)
        if let copyRow {
            Link(destination: CapsuleAction.copyAddress(copyRow).url(in: state)) { row }
                .buttonStyle(.plain)
                .accessibilityLabel(String(format: String(localized: "Copy %@"), value))
        } else {
            row
        }
    }
}

extension PanelSpace {
    /// The width of an address row's label.
    static let label: CGFloat = 48
}

/// The two things the capsule's own menu could never offer, because the
/// capsule has none: Settings and Quit. Quit carries the payload's token; a
/// payload without one (a state trimmed to the bone) still offers Settings.
struct PanelFooter: View {
    let token: String?

    var body: some View {
        HStack(spacing: PanelSpace.md) {
            Link(destination: CapsuleAction.openSettings.url(token: token ?? "")) {
                PanelPill(label: String(localized: "Settings…"), systemImage: "gearshape", fillsWidth: true)
            }
            .buttonStyle(.plain)
            if let token {
                Link(destination: CapsuleAction.quit.url(token: token)) {
                    PanelPill(label: String(localized: "Quit NetIsland"), systemImage: "power", fillsWidth: true)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, PanelSpace.sm)
        .overlay(alignment: .top) {
            Rectangle()
                .fill(PanelInk.hairline)
                .frame(height: 1)
        }
    }
}
