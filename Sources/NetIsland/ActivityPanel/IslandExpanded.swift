import SwiftUI

// The import is conditional: these files compile into the capsule's extension
// too (PanelTokens.swift says how).
#if canImport(NetIslandKit)
import NetIslandKit
#endif

/// The graph in a card. The minute's peak is not written in here: in a card
/// this short, the label would sit on the curve wherever it went. The panel
/// puts it under the upload speed, the island in its caption row.
struct PanelGraphCard: View {
    let net: LiveActivityNetworkIntel?
    var height: CGFloat = PanelSpace.graphHeight

    var body: some View {
        if let net {
            PanelGraph(
                down: net.graphDown,
                up: net.graphUp,
                tick: net.graphTick,
                step: net.graphStep,
                ceilingKB: net.graphCeiling,
                intervalSeconds: net.sampleIntervalSeconds ?? 1,
                downColor: PanelHues.curveDown(net),
                upColor: PanelHues.curveUp(net))
                .frame(height: height)
                .padding(PanelSpace.sm)
                .background(PanelInk.card, in: RoundedRectangle(cornerRadius: PanelSpace.md))
        }
    }
}

/// The Dynamic Island's bottom region: the graph, a line of the minute's
/// figures, and the breakdown tabs, inside the island's inset. Apple gives
/// the expanded island 160 pt in all, so this stays compact.
struct IslandExpandedInset: View {
    let state: LiveActivityState
    let cornerRadius: CGFloat

    var body: some View {
        let net = state.network
        let token = state.panel?.token ?? ""
        VStack(spacing: PanelSpace.sm) {
            PanelGraphCard(net: net, height: PanelSpace.islandGraphHeight)
            HStack(spacing: PanelSpace.sm) {
                if let ms = net?.latencyMs {
                    Text(String(format: String(localized: "RTT %@"), "\(ms) ms"))
                        .foregroundStyle((net?.latencySpike ?? false) ? PanelInk.warning : PanelInk.secondary)
                }
                if let count = net?.activeConnections, count > 0 {
                    Text(String(format: String(localized: "%@ conn"), String(count)))
                        .foregroundStyle(PanelInk.secondary)
                }
                if let peak = net?.peakText {
                    Text("Peak \(peak)")
                        .foregroundStyle(PanelInk.secondary)
                }
                Spacer(minLength: PanelSpace.xs)
                Text("↓ \(net?.totalDown ?? "") ↑ \(net?.totalUp ?? "")")
                    .foregroundStyle(PanelInk.primary)
                    .font(PanelFont.caption.weight(.semibold))
            }
            .font(PanelFont.caption)
            .monospacedDigit()
            .lineLimit(1)
            if !state.offline {
                if net?.confirmingReset == true {
                    PanelResetPrompt(token: token)
                } else {
                    PanelLensBlock(net: net, token: token)
                }
            }
        }
        .padding(.vertical, PanelSpace.sm)
        .padding(.horizontal, PanelSpace.md)
        .frame(maxWidth: .infinity)
        .background(PanelInk.inset, in: RoundedRectangle(cornerRadius: cornerRadius))
    }
}
