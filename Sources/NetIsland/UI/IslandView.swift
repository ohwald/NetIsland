import NetIslandKit
import SwiftUI

/// The island surface, in Apple's notch language: collapsed, the speeds
/// flank the notch in native menu-bar ink (adaptive, nothing painted over
/// the notch); hovering materializes the black island around them; clicking
/// expands the detail card.
struct IslandView: View {
    let model: IslandModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Live-animation gate: snapshot captures settle animations so they are
    /// deterministic; Reduce Motion turns them off entirely.
    private var animating: Bool { !reduceMotion && !Snapshot.isActive }

    var body: some View {
        let expandAnimation = Motion.expand(reduceMotion: reduceMotion)
        return ZStack(alignment: .top) {
            if model.expanded {
                expandedContent
            } else if model.isReady {
                flanks
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(expandAnimation, value: model.expanded)
    }

    // MARK: Collapsed — speeds flank the notch

    private var flanks: some View {
        GeometryReader { geo in
            // Window = left flank | notch | dodge | right flank. The notch's
            // width comes from the frame, never hard-coded.
            let notchWidth = max(geo.size.width - 2 * Island.flankWidth - model.dodgeRight, 0)
            let down = SpeedFormat.format(model.download)
            let up = SpeedFormat.format(model.upload)
            let shared = SpeedFormat.sharedUnit(down, up)
            ZStack {
                // Pill screens: always the capsule; notch screens: the black
                // island materializes on hover, concave ears toward the menu
                // bar line. On hover it also covers the dodge gap — the
                // icons behind hide for the hover moment and return on
                // mouse-out; at rest the gap stays transparent.
                if model.pill {
                    Capsule()
                        .fill(Surface.island)
                } else {
                    IslandShape()
                        .fill(Surface.island)
                        .opacity(model.hovered ? 1 : 0)
                        .accessibilityHidden(true)
                }
                HStack(spacing: 0) {
                    // ↓ hugs the notch's left edge. On hover the region
                    // takes the slot: pixels drawn over the hardware notch
                    // are swallowed by the housing, so the region rides the
                    // visible flank instead of the notch area.
                    leftFlank(down: down, shared: shared)
                        .frame(width: Island.flankWidth)
                    // The notch itself stays clear — the hardware housing
                    // already reads as black.
                    Color.clear
                        .frame(width: notchWidth)
                    // Dodge gap: transparent — the status icons behind stay
                    // visible (clicks here hit the island's expand tap;
                    // documented trade-off).
                    if model.dodgeRight > 0 {
                        Color.clear.frame(width: model.dodgeRight)
                    }
                    // ↑ hugs the notch's right side past the dodged icons;
                    // the shared unit rides on the trailing cluster.
                    flank("↑", up, shared: shared, leading: true)
                        .frame(width: Island.flankWidth)
                }
            }
        }
        .frame(height: model.islandHeight)
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
        .onHover { model.setHovered($0) }
        .onTapGesture { model.setExpanded(true) }
        // One button element for VoiceOver — no per-fragment chatter.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.setExpanded(true) } // default action = AXPress
        .animation(Motion.hover, value: model.hovered)
        .animation(Motion.quick, value: model.dodgeRight)
    }

    /// Left slot: ↓ at rest, the region while hovered (trailing so it hugs
    /// the notch's left edge inside the material).
    @ViewBuilder
    private func leftFlank(down: (value: String, unit: String), shared: String?) -> some View {
        if model.hovered, let region = model.region, !region.notchText.isEmpty {
            Text(region.notchText)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Surface.islandSecondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        } else {
            flank("↓", down, shared: shared, leading: false)
        }
    }

    /// One speed cluster. `leading` = sits at the notch's right edge with the
    /// arrow reading first; the shared unit rides on the trailing cluster.
    /// At rest the cluster is native menu-bar ink (adaptive); on the
    /// materialized island (hover, pill) it switches to the fixed island
    /// inks — the documented black-surface exception.
    private func flank(_ arrow: String, _ formatted: (value: String, unit: String),
                       shared: String?, leading: Bool) -> some View {
        let materialized = model.pill || model.hovered
        let dimmed = model.isIdle && !materialized
        let ink: Color = materialized ? (dimmed ? Surface.islandSecondary : Surface.islandText) : .primary
        let muted: Color = materialized ? Surface.islandSecondary : .secondary
        return HStack(spacing: 2) {
            Text(arrow).foregroundStyle(muted)
            Text(formatted.value)
                .foregroundStyle(dimmed ? muted : ink)
                .contentTransition(animating ? .numericText() : .identity)
                .animation(animating ? Motion.numberRoll : nil, value: formatted.value)
            if shared == nil {
                Text(formatted.unit).foregroundStyle(muted)
            } else if !leading {
                Text(shared!).foregroundStyle(muted)
            }
        }
        .font(.system(size: 11, weight: .semibold).monospacedDigit())
        .frame(maxWidth: .infinity, maxHeight: .infinity,
               alignment: leading ? .leading : .trailing)
    }

    // MARK: Expanded — the detail card

    @ViewBuilder
    private var expandedContent: some View {
        UnevenRoundedRectangle(topLeadingRadius: 0, bottomLeadingRadius: Radius.islandBottom,
                               bottomTrailingRadius: Radius.islandBottom, topTrailingRadius: 0)
            .fill(Surface.island)
            .frame(height: Island.cardHeight)
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
            .onTapGesture { model.setExpanded(false) }
            .accessibilityHidden(true) // decorative material; the card speaks
        CardView(model: model)
            .padding(.top, model.islandHeight)
            .opacity(model.collapsing ? 0 : 1)
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: "Collapse") { model.setExpanded(false) }
    }

    // MARK: Shared

    private var accessibilityText: String {
        if !model.isReady { return "Network speed" }
        let down = SpeedFormat.format(model.download)
        let up = SpeedFormat.format(model.upload)
        let region = model.region.map { " Region \($0.shortText)." } ?? ""
        let action = model.expanded ? "Double-tap to collapse." : "Click for details."
        return "Network speed. Download \(down.value) \(down.unit). Upload \(up.value) \(up.unit).\(region) \(model.interfaceName). \(action)"
    }
}

/// The expanded detail card. Content blocks land here story by story
/// (S-007 graph ✓, S-008 rows ✓, S-009 totals ✓, S-010 IPs ✓).
struct CardView: View {
    let model: IslandModel

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            GraphLegend()
            TrafficGraph(model: model)
                .frame(height: 88)
                .allowsHitTesting(false)
            interfaceRows
            Divider().overlay(Surface.islandHairline)
            publicRow
            regionRow
            totalsRow
            Spacer(minLength: 0)
        }
        .padding(Island.cardPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .foregroundStyle(Surface.islandText)
        .contentShape(.rect)
        // Tap anywhere on the card collapses it; the copy buttons take
        // priority over this gesture.
        .onTapGesture { model.setExpanded(false) }
    }

    /// One row per moving interface, busiest first.
    private var interfaceRows: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            ForEach(model.interfaces, id: \.name) { speed in
                row(speed)
            }
        }
    }

    private func row(_ speed: InterfaceSpeed) -> some View {
        let down = SpeedFormat.format(speed.bytesInPerSecond)
        let up = SpeedFormat.format(speed.bytesOutPerSecond)
        let shared = SpeedFormat.sharedUnit(down, up)
        let dimmed = speed.totalPerSecond < Traffic.idleFloor
        let valueInk: Color = dimmed ? Surface.islandSecondary : Surface.islandText
        return HStack(spacing: Space.sm) {
            Text(model.typeLabel(for: speed))
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(speed.isVPN ? Palette.accentText : Surface.islandSecondary)
                .padding(.horizontal, Space.xs)
                .background(Capsule().fill(Surface.islandHairline))
            Text(speed.name)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(valueInk)
            Spacer(minLength: Space.sm)
            if let ip = model.ipText(for: speed.name) {
                copyButton(ip)
            } else {
                Text("—")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Surface.islandSecondary)
                    .frame(maxWidth: 108, alignment: .trailing)
            }
            Text(speedLabel(down: down, up: up, shared: shared))
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(valueInk)
                .frame(minWidth: 124, alignment: .trailing)
        }
    }

    /// Public IPv4: fetched when the card opens, "…" while loading, "—" when
    /// the endpoint is unreachable.
    private var publicRow: some View {
        HStack(spacing: Space.sm) {
            Text("Public")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Surface.islandSecondary)
                .padding(.horizontal, Space.xs)
                .background(Capsule().fill(Surface.islandHairline))
            Text("IPv4")
                .font(.system(size: 10))
                .foregroundStyle(Surface.islandSecondary)
            Spacer(minLength: Space.sm)
            copyButton(model.publicIPText ?? (model.publicIPLoading ? "…" : "—"),
                       loading: model.publicIPLoading)
        }
    }

    /// Region row: city + country + flag, omitted entirely when unknown.
    @ViewBuilder
    private var regionRow: some View {
        if let region = model.region {
            HStack(spacing: Space.sm) {
                Text("Region")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Surface.islandSecondary)
                    .padding(.horizontal, Space.xs)
                    .background(Capsule().fill(Surface.islandHairline))
                Text(region.shortText)
                    .font(.system(size: 11, weight: .medium))
                Text(Self.flag(for: region.countryCode))
                    .font(.system(size: 12))
                Spacer(minLength: Space.sm)
            }
        }
    }

    /// Regional-indicator flag for an ISO code ("HK" → 🇭🇰); empty when the
    /// code is not two ASCII letters.
    static func flag(for countryCode: String) -> String {
        let letters = countryCode.uppercased().unicodeScalars
        guard letters.count == 2, letters.allSatisfy({ $0.value >= 65 && $0.value <= 90 }) else {
            return ""
        }
        return String(String.UnicodeScalarView(letters.map {
            Unicode.Scalar(0x1F1E6 + ($0.value - 65))!
        }))
    }

    /// An IP rendered as a copy button: tap copies exactly the shown text and
    /// flashes "Copied" in place.
    private func copyButton(_ value: String, loading: Bool = false) -> some View {
        let copied = model.copied == value
        return Button {
            if !loading { model.copy(value) }
        } label: {
            HStack(spacing: Space.xs) {
                if copied {
                    Text("Copied")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Palette.accentText)
                } else {
                    Text(loading ? "…" : value)
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(Surface.islandSecondary)
                    if !loading, value != "—" {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 9))
                            .foregroundStyle(Surface.islandSecondary)
                    }
                }
            }
            .lineLimit(1)
            .truncationMode(.middle)
            .frame(maxWidth: 128, alignment: .trailing)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(value == "—")
        .help(loading ? "Public IP is loading" : "Copy \(value)")
        .accessibilityLabel(copied ? "Copied" : "Copy \(value)")
    }

    /// Boot-cumulative bytes: quiet caption row under the interfaces. Totals
    /// are quantities, not rates — the "/s" comes off the unit.
    private var totalsRow: some View {
        let inText = SpeedFormat.format(model.totalsIn)
        let outText = SpeedFormat.format(model.totalsOut)
        return HStack(spacing: Space.sm) {
            Text("Since boot").font(.caption).foregroundStyle(Surface.islandSecondary)
            Spacer()
            Text("↓\(inText.value) \(inText.unit.replacingOccurrences(of: "/s", with: ""))  ↑\(outText.value) \(outText.unit.replacingOccurrences(of: "/s", with: ""))")
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(Surface.islandSecondary)
        }
    }

    private func speedLabel(down: (value: String, unit: String),
                            up: (value: String, unit: String),
                            shared: String?) -> String {
        if let shared { return "↓\(down.value) ↑\(up.value) \(shared)" }
        return "↓\(down.value)\(down.unit) ↑\(up.value)\(up.unit)"
    }
}
