import ActivityKit
import Foundation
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

@main
@available(macOS 27.3, *)
struct NetSpeedActivityBundle: WidgetBundle {
    var body: some Widget {
        NetSpeedLiveActivity()
    }
}

/// System Live Activity, in three tiers:
/// - Compact: two slots beside each other with per-direction short units
///   (↓ 18.6M | ↑ 3.1K), or a mark when offline or while a notice shows
/// - Minimal: the dominant speed (↓19M), or the mark's symbol alone
/// - Expanded on a Dynamic Island: speeds either side of the network's name,
///   and the graph with the breakdowns below
/// - The menu bar's dropdown: the whole panel (Sources/NetIsland/ActivityPanel),
///   which the app renders in a window too, for snapshots.
///
/// The views come from `Sources/NetIsland/ActivityPanel/`, which build.sh
/// compiles into this extension as well as into the app.
@available(macOS 27.3, *)
struct NetSpeedLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LiveNetSpeedAttributes.self) { context in
            // Tech Talk 111467 (3:20): return the menu-bar expanded popover
            // view directly — wrapping it in a root GeometryReader collapses
            // SwiftUI's intrinsic sizeThatFits to a small size, clipping the
            // bottom and wrapping numbers mid-digit.
            CapsulePanel(state: context.state)
        } dynamicIsland: { context in
            let net = context.state.network
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    PanelSpeedCluster(
                        arrow: "↓",
                        value: context.state.down,
                        unit: context.state.resolvedDownUnit,
                        caption: "Download",
                        bold: true,
                        alignment: .leading,
                        arrowColor: PanelHues.arrowDown(net))
                }
                DynamicIslandExpandedRegion(.trailing) {
                    PanelSpeedCluster(
                        arrow: "↑",
                        value: context.state.up,
                        unit: context.state.resolvedUpUnit,
                        caption: "Upload",
                        bold: false,
                        alignment: .trailing,
                        arrowColor: PanelHues.arrowUp(net))
                }
                DynamicIslandExpandedRegion(.center) {
                    PanelBearerBadge(state: context.state)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    IslandExpandedInset(state: context.state, cornerRadius: 28)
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
                                .font(PanelCompact.arrowFont)
                                .foregroundStyle(PanelHues.arrowDown(net))
                            Text(context.state.pillDown)
                                .font(PanelCompact.valueFont)
                                .monospacedDigit()
                                .foregroundStyle(PanelInk.primary)
                                .contentTransition(.identity)
                                .fixedSize(horizontal: true, vertical: false)
                            Text(context.state.shortDownUnit)
                                .font(PanelCompact.unitFont)
                                .foregroundStyle(PanelInk.secondary)
                                .contentTransition(.identity)
                        }
                        .transaction { $0.animation = nil }
                        .frame(width: PanelCompact.slotWidth, alignment: .trailing)
                    }
                }
            } compactTrailing: {
                HStack(spacing: 0) {
                    if let mark = CapsuleMark(context.state) {
                        mark.word
                    } else {
                        HStack(spacing: 2) {
                            Text("↑")
                                .font(PanelCompact.arrowFont)
                                .foregroundStyle(PanelHues.arrowUp(net))
                            Text(context.state.pillUp)
                                .font(PanelCompact.valueFont)
                                .monospacedDigit()
                                .foregroundStyle(PanelInk.primary)
                                .contentTransition(.identity)
                                .fixedSize(horizontal: true, vertical: false)
                            Text(context.state.shortUpUnit)
                                .font(PanelCompact.unitFont)
                                .foregroundStyle(PanelInk.secondary)
                                .contentTransition(.identity)
                        }
                        .transaction { $0.animation = nil }
                        .frame(width: PanelCompact.slotWidth, alignment: .leading)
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
                            .foregroundStyle(PanelInk.inkArrows)
                        Text(context.state.minimalDigits ?? "0")
                            .font(.system(size: 11, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(PanelInk.primary)
                        Text(context.state.minimalUnit ?? context.state.shortDownUnit)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(PanelInk.secondary)
                    }
                }
            }
            .keylineTint(PanelInk.keyline)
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
            case .warning: PanelInk.warning
            case .calm: PanelInk.secondary
            case .primary: PanelInk.primary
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
            .font(PanelCompact.valueFont)
            .monospacedDigit()
            .foregroundStyle(wordInk.color)
            .lineLimit(1)
            .frame(maxWidth: 112, alignment: .leading)
    }
}
