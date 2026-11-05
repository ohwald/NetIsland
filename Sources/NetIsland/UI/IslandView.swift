import AppKit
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
            // Window = region slot | left flank | notch | dodge | right
            // flank. The notch's width comes from the frame, never
            // hard-coded; the slot exists only while hovered (the controller
            // widens the window to match — see syncHoverFrame).
            let notchWidth = max(geo.size.width - 2 * Island.flankWidth
                                 - model.dodgeRight - slotWidth, 0)
            let down = SpeedFormat.format(model.download)
            let up = SpeedFormat.format(model.upload)
            ZStack(alignment: .leading) {
                // Pill screens: always the capsule; notch screens: the black
                // wing materializes ONLY while the pointer is over the notch
                // zone or the wing itself — hovering the dodge gap or the
                // arrows never shows it, so the icons behind stay visible
                // and clickable. The wing ends flush at the notch's right
                // edge; the housing continues the black.
                if model.pill {
                    Capsule()
                        .fill(Surface.island)
                } else {
                    IslandWingShape()
                        .fill(Surface.island)
                        .frame(width: slotWidth + Island.flankWidth
                               + (model.leftOnly ? Island.flankWidth : 0) + notchWidth)
                        .opacity(model.hovered ? 1 : 0)
                        .accessibilityHidden(true)
                }
                HStack(spacing: 0) {
                    // INTERACTIVE ZONE: region slot + speed cluster(s) + the
                    // notch area. Hover here materializes the wing and click
                    // expands. On hover the region extends into the slot
                    // left of ↓ — pixels drawn over the hardware notch are
                    // swallowed by the housing, so the region rides visible
                    // space beside the speeds instead of the notch area.
                    HStack(spacing: 0) {
                        Color.clear
                            .frame(width: slotWidth)
                            .overlay(alignment: .trailing) {
                                if model.hovered, let region = model.region,
                                   !region.notchText.isEmpty {
                                    Text(region.notchText)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(Surface.islandSecondary)
                                        .lineLimit(1)
                                        .padding(.trailing, Space.xs)
                                }
                            }
                        // ↓ hugs the notch's left edge, own unit always.
                        flank("↓", down, leading: false,
                              materialized: model.pill || model.hovered)
                            .frame(width: Island.flankWidth)
                        if model.leftOnly {
                            // No measurable icon run right of the cutout
                            // (secondary-display menu bars clone the
                            // primary's icons; AX and CGWindowList see only
                            // the originals): keep ↑ left of the cutout so
                            // the cloned icons stay visible and clickable.
                            // Trailing-aligned — the box's slack separates
                            // it from the ↓ cluster.
                            flank("↑", up, leading: false,
                                  materialized: model.pill || model.hovered)
                                .frame(width: Island.flankWidth)
                        } else {
                            // The notch itself stays clear — the hardware
                            // housing already reads as black.
                            Color.clear
                                .frame(width: notchWidth)
                        }
                    }
                    .contentShape(.rect)
                    .onHover { model.setHovered($0) }
                    .onTapGesture { model.setExpanded(true) }
                    if !model.leftOnly {
                        // Dodge gap: pass-through — no content shape, no
                        // gesture, no hit testing, so clicks reach the
                        // status icons behind at all times (S-020).
                        Color.clear
                            .frame(width: model.dodgeRight)
                            .allowsHitTesting(false)
                        // ↑ hugs the notch's right side past the dodged
                        // icons; own unit always. Native ink always — the
                        // wing never covers this side. Click expands; the
                        // dodge cleared any icons from underneath.
                        flank("↑", up, leading: true, materialized: model.pill)
                            .frame(width: Island.flankWidth)
                            .contentShape(.rect)
                            .onTapGesture { model.setExpanded(true) }
                    }
                }
            }
            .onAppear {
                // A view mounted under a stationary pointer (launch, card
                // collapse) never receives mouseEntered — sync the hover
                // state once from the cursor position.
                guard !Snapshot.isActive else { return }
                let strip = geo.frame(in: .global)
                let pointer = NSEvent.mouseLocation
                let zoneMaxX = strip.minX + slotWidth + Island.flankWidth + notchWidth
                model.setHovered(pointer.x >= strip.minX && pointer.x <= zoneMaxX
                                 && pointer.y >= strip.minY && pointer.y <= strip.maxY)
            }
        }
        .frame(height: model.islandHeight)
        .frame(maxWidth: .infinity)
        // One button element for VoiceOver — no per-fragment chatter.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.setExpanded(true) } // default action = AXPress
        .animation(Motion.hover, value: model.hovered)
        .animation(Motion.quick, value: model.dodgeRight)
    }

    /// Width of the region slot left of ↓: exists while hovered with a
    /// region (and never on the pill capsule, whose width is fixed).
    private var slotWidth: CGFloat {
        guard model.hovered, !model.pill,
              let region = model.region, !region.notchText.isEmpty else { return 0 }
        return Island.regionSlotWidth
    }

    /// One speed cluster. `leading` = sits at the notch's right edge with the
    /// arrow reading first. Every cluster carries its own unit — rendering a
    /// shared unit once left the other side a bare number, which read as a
    /// missing unit (user feedback 2026-11-05). Materialized clusters (pill
    /// capsule, or the ↓ cluster under the hover wing) use the fixed island
    /// inks — the documented black-surface exception; otherwise native
    /// menu-bar ink (adaptive).
    private func flank(_ arrow: String, _ formatted: (value: String, unit: String),
                       leading: Bool, materialized: Bool) -> some View {
        let dimmed = model.isIdle && !materialized
        let ink: Color = materialized ? (dimmed ? Surface.islandSecondary : Surface.islandText) : .primary
        let muted: Color = materialized ? Surface.islandSecondary : .secondary
        return HStack(spacing: 2) {
            Text(arrow).foregroundStyle(muted)
            Text(formatted.value)
                .foregroundStyle(dimmed ? muted : ink)
                .contentTransition(animating ? .numericText() : .identity)
                .animation(animating ? Motion.numberRoll : nil, value: formatted.value)
            Text(formatted.unit).foregroundStyle(muted)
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
