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
            // Left-only mode keeps the window entirely LEFT of the cutout:
            // region slot | ↓ | ↑ | clone clearance — nothing renders over
            // the cutout strip (the system pill on OLED units) or the
            // cloned icons. Otherwise: region slot | ↓ | notch | dodge |
            // ↑. The notch's width comes from the frame, never hard-coded.
            let clearance = model.leftOnly ? Island.cloneClearance : 0
            let notchWidth = max(geo.size.width - 2 * Island.flankWidth
                                 - model.dodgeRight - clearance - model.regionSlotWidth, 0)
            let interactiveWidth = geo.size.width - clearance - notchWidth
            let down = SpeedFormat.format(model.download)
            let up = SpeedFormat.format(model.upload)
            ZStack(alignment: .trailing) {
                // Pill screens: always the capsule; notch screens: the black
                // wing materializes ONLY while the pointer is over the notch
                // zone or the left wing — hovering the dodge gap or the
                // arrows never shows it, so the icons behind stay visible
                // and clickable. Left-only mode has no wing at all: hover is
                // the region fading in beside the speeds, so the cloned
                // icons and the system pill strip stay untouched.
                if model.pill {
                    Capsule()
                        .fill(Surface.island)
                } else if !model.leftOnly {
                    IslandWingShape()
                        .fill(Surface.island)
                        .frame(width: model.regionSlotWidth + Island.flankWidth + notchWidth)
                        .opacity(model.hovered ? 1 : 0)
                        .accessibilityHidden(true)
                }
                HStack(spacing: 0) {
                    // INTERACTIVE ZONE: region slot + speed clusters (+ the
                    // notch area outside left-only). Hover materializes the
                    // wing there and click expands. The slot is reserved at
                    // full width ALWAYS — the region text fades into it on
                    // hover, so nothing ever shifts layout. (Pixels drawn
                    // over the hardware notch are swallowed by the housing;
                    // the region rides visible space beside the speeds.)
                    HStack(spacing: 0) {
                        Color.clear
                            .frame(width: model.regionSlotWidth)
                            .overlay(alignment: .trailing) {
                                if model.hovered, let region = model.region,
                                   !region.notchText.isEmpty {
                                    Text(region.notchText)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(model.leftOnly
                                                         ? Color.secondary
                                                         : Surface.islandSecondary)
                                        .lineLimit(1)
                                        .padding(.trailing, Space.xs)
                                        .transition(.opacity)
                                }
                            }
                        // ↓ hugs the notch's left edge, own unit always.
                        flank("↓", down, leading: false,
                              materialized: model.pill
                                  || (model.hovered && !model.leftOnly))
                            .frame(width: Island.flankWidth)
                        if model.leftOnly {
                            // No measurable icon run right of the cutout
                            // (secondary-display menu bars clone the
                            // primary's icons; AX and CGWindowList see only
                            // the originals): keep ↑ left of the cutout
                            // too. Trailing-aligned — the box's slack
                            // separates it from the ↓ cluster.
                            flank("↑", up, leading: false, materialized: model.pill)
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
                    if model.leftOnly {
                        // Clone clearance: transparent, never hit-tested —
                        // the leading cloned icons (the « overflow chevron
                        // hugs the cutout) stay visible and clickable.
                        Color.clear
                            .frame(width: clearance)
                            .allowsHitTesting(false)
                        // The cutout strip itself: never painted, never
                        // interactive — the system pill (OLED) or the
                        // housing reads as black.
                        Color.clear
                            .frame(width: notchWidth)
                            .allowsHitTesting(false)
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
                let zoneMaxX = strip.minX + interactiveWidth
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
        .animation(Motion.hoverGrow(reduceMotion: reduceMotion), value: model.hovered)
        .animation(Motion.quick, value: model.dodgeRight)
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
/// (S-007 graph ✓, S-008 rows ✓, S-009 totals ✓, S-010 IPs ✓,
/// S-021 headline + sections ✓).
struct CardView: View {
    let model: IslandModel

    var body: some View {
        VStack(alignment: .leading, spacing: Space.lg) {
            headline
            speedSection
            interfacesSection
            addressesSection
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

    // MARK: Headline (S-021) — the numbers a glance is for.

    private var headline: some View {
        let down = SpeedFormat.format(model.download)
        let up = SpeedFormat.format(model.upload)
        return HStack(spacing: Space.xxl) {
            headlineValue("Download", arrow: "↓", down)
            headlineValue("Upload", arrow: "↑", up)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Download \(down.value) \(down.unit). Upload \(up.value) \(up.unit).")
    }

    private func headlineValue(_ label: String, arrow: String,
                               _ formatted: (value: String, unit: String)) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                Text(arrow)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(Surface.islandSecondary)
                Text(formatted.value)
                    .font(.system(size: 28, weight: .semibold).monospacedDigit())
                Text(formatted.unit)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Surface.islandSecondary)
            }
            Text(label)
                .font(.caption)
                .foregroundStyle(Surface.islandSecondary)
        }
    }

    // MARK: Sections (S-021) — titled groups, each a VoiceOver heading.

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Surface.islandSecondary)
            .accessibilityAddTraits(.isHeader)
    }

    private var speedSection: some View {
        let peak = SpeedFormat.format(model.peakSpeed)
        return VStack(alignment: .leading, spacing: Space.xs) {
            sectionHeader("Speed")
            GraphLegend(peak: "\(peak.value) \(peak.unit)")
            TrafficGraph(model: model)
                .frame(height: 88)
                .allowsHitTesting(false)
        }
    }

    private var interfacesSection: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            sectionHeader("Interfaces")
            interfaceRows
            connectionRow
            totalRow("Total Download", model.totalsIn, arrow: "↓")
            totalRow("Total Upload", model.totalsOut, arrow: "↑")
        }
    }

    private var addressesSection: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            sectionHeader("Addresses")
            publicRow
            regionRow
            // S-022: both rows are omitted when there is no value — never a
            // dash. The copy button truncates a long IPv6 in the middle but
            // still copies the full literal.
            if let mac = model.macAddress { addressRow("MAC Address", mac) }
            if let ipv6 = model.publicIPv6 { addressRow("IPv6", ipv6) }
        }
    }

    private func addressRow(_ label: String, _ value: String) -> some View {
        HStack(spacing: Space.sm) {
            Text(label).font(.caption).foregroundStyle(Surface.islandSecondary)
            Spacer()
            copyButton(value)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(label) \(value)")
        .accessibilityAction(named: "Copy") { model.copy(value) }
    }

    private var connectionRow: some View {
        HStack(spacing: Space.sm) {
            Text("Connection").font(.caption).foregroundStyle(Surface.islandSecondary)
            Spacer()
            Text(model.networkSatisfied ? "Connected" : "Disconnected")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(model.networkSatisfied ? Surface.islandText : Surface.warning)
        }
        .accessibilityElement(children: .combine)
    }

    private func totalRow(_ label: String, _ bytes: Double, arrow: String) -> some View {
        let text = SpeedFormat.format(bytes)
        return HStack(spacing: Space.sm) {
            Text(label).font(.caption).foregroundStyle(Surface.islandSecondary)
            Spacer()
            Text("\(arrow)\(text.value) \(text.unit.replacingOccurrences(of: "/s", with: ""))")
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(Surface.islandText)
        }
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

    private func speedLabel(down: (value: String, unit: String),
                            up: (value: String, unit: String),
                            shared: String?) -> String {
        if let shared { return "↓\(down.value) ↑\(up.value) \(shared)" }
        return "↓\(down.value)\(down.unit) ↑\(up.value)\(up.unit)"
    }
}
