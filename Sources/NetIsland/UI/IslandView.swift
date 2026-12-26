import AppKit
import NetIslandKit
import SwiftUI

/// The island surface, in Apple's notch language: collapsed, the speeds
/// flank the notch in native menu-bar ink (adaptive, nothing painted over
/// the notch); hovering materializes the black island around them; clicking
/// expands the detail card (UI/CardView.swift).
struct IslandView: View {
    let model: IslandModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Live-animation gate: snapshot captures settle animations so they are
    /// deterministic; Reduce Motion turns them off entirely.
    private var animating: Bool { !reduceMotion && !Snapshot.isActive }

    var body: some View {
        return ZStack(alignment: .top) {
            if model.expanded {
                expandedContent
            } else if model.isReady && !model.menuBarOverflowExpanded
                        && !model.flanksSuppressed && model.displayMode.showsNSPanelFlanks {
                if model.flankSource == .split {
                    splitFlanks
                } else {
                    // macOS expanded its hidden status icons across this menu
                    // bar: step aside exactly like the app menu does, so the
                    // transparent speed ink never renders over the icons.
                    flanks
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .overlay(alignment: .bottom) {
            // The peek's one-line invitation under the notch: the
            // frame spring leads, the row fades in on the settled band.
            if model.peeking, !model.expanded {
                PeekHintRow(model: model)
                    // The row keeps the hover alive and takes the click:
                    // moving onto the invited row must not retract it (the
                    // re-enter cancels the pending exit), and clicking it
                    // expands the card like the notch itself.
                    .contentShape(.rect)
                    .onHover { model.setHovered($0) }
                    .onTapGesture { model.setExpanded(true) }
                    .transition(.opacity)
            }
        }
        .animation(animating ? Motion.dismissFade(reduceMotion: reduceMotion) : nil,
                   value: model.peeking)
        // No crossfade on the branch swap: the window-frame spring carries
        // the pull-out (the black shape leads), the card content stages its
        // own bloom below, and a fade here only read as 渐隐渐出
        // (user feedback 2026-11-24).
    }

    // MARK: Collapsed — speeds flank the notch

    private var flanks: some View {
        GeometryReader { geo in
            // Left-only mode keeps the window entirely LEFT of the cutout:
            // region slot | ↓ | ↑ | clone clearance — nothing renders over
            // the cutout strip (the system pill on OLED units) or the
            // cloned icons. Otherwise: region slot | ↓ | notch | dodge |
            // ↑. The notch's width comes from the frame, never hard-coded.
            let flankW = model.activeFlankWidth
            let tier = model.resolvedWidth
            let clearance = model.leftOnly ? Island.cloneClearance : 0
            let notchWidth = max(geo.size.width - 2 * flankW
                                 - model.dodgeRight - clearance - model.regionSlotWidth, 0)
            let interactiveWidth = geo.size.width - clearance - notchWidth
            let down = SpeedFormat.format(model.download, unit: model.speedUnit)
            let up = SpeedFormat.format(model.upload, unit: model.speedUnit)
            ZStack(alignment: .leading) {
                if model.pill {
                    Capsule()
                        .fill(Surface.island)
                } else if !model.leftOnly {
                    let wingWidth = model.regionSlotWidth + flankW + notchWidth
                    IslandWingShape()
                        .fill(Surface.island)
                        .frame(width: model.hovered ? wingWidth : 0)
                        .frame(width: wingWidth, alignment: .trailing)
                        .accessibilityHidden(true)
                }
                HStack(spacing: 0) {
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
                        flank("↓", down, direction: Palette.speed.down,
                              bps: model.download, keyPath: \.down,
                              leading: false, tier: tier,
                              speedTier: model.downloadTier,
                              materialized: model.pill
                                  || (model.hovered && !model.leftOnly))
                            .frame(width: flankW)
                        if model.leftOnly {
                            // No measurable icon run right of the cutout
                            // (secondary-display menu bars clone the
                            // primary's icons; AX and CGWindowList see only
                            // the originals): keep ↑ left of the cutout
                            // too. Trailing-aligned — the box's slack
                            // separates it from the ↓ cluster.
                            flank("↑", up, direction: Palette.speed.up,
                                  bps: model.upload, keyPath: \.up,
                                  leading: false, tier: tier,
                                  speedTier: model.uploadTier,
                                  materialized: model.pill)
                                .frame(width: flankW)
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
                        // status icons behind at all times.
                        Color.clear
                            .frame(width: model.dodgeRight)
                            .allowsHitTesting(false)
                        // ↑ hugs the notch's right side past the dodged
                        // icons; own unit always. Native ink always — the
                        // wing never covers this side. Click expands; the
                        // dodge cleared any icons from underneath.
                        flank("↑", up, direction: Palette.speed.up,
                              bps: model.upload, keyPath: \.up,
                              leading: true, tier: tier,
                              speedTier: model.uploadTier,
                              materialized: model.pill)
                            .frame(width: flankW)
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
                // collapse) never receives mouseEntered — sync hover once
                // using AppKit screen → window conversion so both sides share
                // the same top-left window coordinate space.
                guard !Snapshot.isActive,
                      let panel = IslandWindowController.shared.panel else { return }
                let winPt = panel.convertPoint(fromScreen: NSEvent.mouseLocation)
                let topY = panel.frame.height - winPt.y
                model.setHovered(winPt.x >= 0 && winPt.x <= interactiveWidth
                                 && topY >= 0 && topY <= model.islandHeight)
            }
        }
        .frame(height: model.islandHeight)
        .frame(maxWidth: .infinity)
        // One button element for VoiceOver, no per-fragment chatter. The
        // label and the hint never change; the live numbers ride in the
        // value. A label rewritten every second makes VoiceOver re-announce
        // without end.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Network speed")
        .accessibilityHint("Click for details.")
        .accessibilityValue(Text(accessibilityText))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.setExpanded(true) } // default action = AXPress
        .animation(animating ? Motion.hoverGrow(reduceMotion: reduceMotion) : nil,
                   value: model.hovered)
        .animation(animating ? Motion.quick(reduceMotion: reduceMotion) : nil,
                   value: model.dodgeRight)
    }

    /// One speed cluster. `leading` = sits at the notch's right edge with the
    /// arrow reading first. Every cluster carries its own unit — rendering a
    /// shared unit once left the other side a bare number, which read as a
    /// missing unit (user feedback 2026-11-05). Materialized clusters (pill
    /// capsule, or the ↓ cluster under the hover wing) use the fixed island
    /// inks — the documented black-surface exception; otherwise native
    /// menu-bar ink (adaptive). The arrow takes the speed theme's direction
    /// hue (adaptive natively, the dark variant on black); digits keep
    /// native ink except at the hot tier, where they go bold and take the
    /// hue too. Tiers are per direction: a hot download never dims an idle
    /// upload. They arrive hysteresis-resolved from the model
    /// (`SpeedTier.resolve`), so a stream hovering at the idle floor never
    /// flickers the ink, and the flip fades.
    @ViewBuilder
    private func flank(_ arrow: String, _ formatted: (value: String, unit: String),
                       direction: SpeedTheme.Direction, bps: Double,
                       keyPath: KeyPath<SpeedSample, Double>,
                       leading: Bool, tier widthTier: ResolvedFlankWidth,
                       speedTier: SpeedTier, materialized: Bool) -> some View {
        let dimmed = speedTier == .idle && !materialized
        let hot = speedTier == .hot
        let hue: Color = materialized ? direction.onIsland : direction.adaptive
        let ink: Color = dimmed ? mutedInk(materialized: materialized)
            : (hot ? hue : (materialized ? Surface.islandText : .primary))
        let arrowInk: Color = dimmed ? mutedInk(materialized: materialized) : hue
        let fieldAlignment: Alignment = leading ? .leading : .trailing
        let compactReadout = SpeedFormat.compact(bps, unit: model.speedUnit)

        Group {
            switch widthTier {
            case .compact:
                // Compact: arrow + compact value + short unit, no slack.
                HStack(spacing: 2) {
                    Text(arrow).foregroundStyle(arrowInk)
                    Text(compactReadout.value)
                        .fontWeight(hot ? .bold : .semibold)
                        .foregroundStyle(ink)
                        .contentTransition(animating ? .numericText() : .identity)
                        .animation(animating ? Motion.numberRoll : nil, value: compactReadout.value)
                        .fixedSize(horizontal: true, vertical: false)
                    Text(compactReadout.unit)
                        .foregroundStyle(mutedInk(materialized: materialized))
                        .fixedSize(horizontal: true, vertical: false)
                }
            case .medium:
                // Medium: byte-identical to shipped fixed-field readout.
                HStack(spacing: 2) {
                    HStack(spacing: 2) {
                        Text(arrow).foregroundStyle(arrowInk)
                        Text(formatted.value)
                            .fontWeight(hot ? .bold : .semibold)
                            .foregroundStyle(ink)
                            .contentTransition(animating ? .numericText() : .identity)
                            .animation(animating ? Motion.numberRoll : nil, value: formatted.value)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .frame(width: Island.flankPairWidth, alignment: fieldAlignment)
                    Text(formatted.unit).foregroundStyle(mutedInk(materialized: materialized))
                        .fixedSize(horizontal: true, vertical: false)
                        .frame(width: Island.flankUnitWidth, alignment: fieldAlignment)
                }
            case .wide:
                // Wide: live readout + mini 60-sample sparkline strip
                // composed solely from existing history (zero new queries).
                HStack(spacing: Space.xs) {
                    if !leading {
                        FlankMiniSparkline(samples: model.speedWindow,
                                           keyPath: keyPath,
                                           ceiling: model.graphCeiling,
                                           stroke: hue)
                            .frame(width: 36, height: 12)
                    }
                    HStack(spacing: 2) {
                        HStack(spacing: 2) {
                            Text(arrow).foregroundStyle(arrowInk)
                            Text(formatted.value)
                                .fontWeight(hot ? .bold : .semibold)
                                .foregroundStyle(ink)
                                .contentTransition(animating ? .numericText() : .identity)
                                .animation(animating ? Motion.numberRoll : nil, value: formatted.value)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .frame(width: Island.flankPairWidth, alignment: fieldAlignment)
                        Text(formatted.unit).foregroundStyle(mutedInk(materialized: materialized))
                            .fixedSize(horizontal: true, vertical: false)
                            .frame(width: Island.flankUnitWidth, alignment: fieldAlignment)
                    }
                    if leading {
                        FlankMiniSparkline(samples: model.speedWindow,
                                           keyPath: keyPath,
                                           ceiling: model.graphCeiling,
                                           stroke: hue)
                            .frame(width: 36, height: 12)
                    }
                }
            }
        }
        .font(.system(size: 11, weight: .semibold).monospacedDigit())
        // Tier flips (idle dim ⇄ active ink) fade instead of stepping.
        .animation(animating ? Motion.tierFade(reduceMotion: reduceMotion) : nil,
                   value: dimmed)
        .frame(maxWidth: .infinity, maxHeight: .infinity,
               alignment: leading ? .leading : .trailing)
    }

    /// The muted ink: secondary while materialized, secondary adaptive on
    /// the menu bar.
    private func mutedInk(materialized: Bool) -> Color {
        materialized ? Surface.islandSecondary : .secondary
    }

    // MARK: Split source — one row per interface

    /// One row per interface, both directions WITH units, name at the
    /// trailing edge — the only split layout that fits the band without
    /// dropping information. Rows cannot straddle the cutout, so the tick
    /// is forced left-only; top two by current speed, name-ordered so rows
    /// never swap. The full breakdown stays in the card.
    private var splitFlanks: some View {
        ZStack(alignment: .trailing) {
            if model.pill {
                Capsule()
                    .fill(Surface.island)
            }
            VStack(alignment: .trailing, spacing: 2) {
                ForEach(model.flankRows, id: \.name) { row in
                    splitRow(row)
                }
            }
            .padding(.trailing, Space.sm)
            .padding(.leading, Island.flankWidth)
        }
        .contentShape(.rect)
        .onTapGesture { model.setExpanded(true) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Network speed")
        .accessibilityHint("Click for details.")
        .accessibilityValue(Text(splitAccessibilityText))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.setExpanded(true) }
    }

    private func splitRow(_ row: InterfaceSpeed) -> some View {
        let down = SpeedFormat.format(row.bytesInPerSecond, unit: model.speedUnit)
        let up = SpeedFormat.format(row.bytesOutPerSecond, unit: model.speedUnit)
        let downTier = SpeedTier.of(row.bytesInPerSecond)
        let upTier = SpeedTier.of(row.bytesOutPerSecond)
        func cluster(_ arrow: String, _ formatted: (value: String, unit: String),
                     direction: SpeedTheme.Direction, tier: SpeedTier) -> some View {
            let hot = tier == .hot
            let dimmed = tier == .idle
            return HStack(spacing: 2) {
                Text(arrow).foregroundStyle(dimmed ? mutedInk(materialized: false) : direction.adaptive)
                Text(formatted.value)
                    .fontWeight(hot ? .bold : .semibold)
                    .foregroundStyle(dimmed ? mutedInk(materialized: false)
                                     : (hot ? direction.adaptive : Surface.islandText))
                    .contentTransition(animating ? .numericText() : .identity)
                    .animation(animating ? Motion.numberRoll : nil, value: formatted.value)
                Text(formatted.unit).foregroundStyle(mutedInk(materialized: false))
            }
        }
        return HStack(spacing: Space.xs) {
            cluster("↓", down, direction: Palette.speed.down, tier: downTier)
            cluster("↑", up, direction: Palette.speed.up, tier: upTier)
            Text(row.name).foregroundStyle(Surface.islandSecondary)
        }
        .font(.system(size: 11, weight: .semibold).monospacedDigit())
    }

    private var splitAccessibilityText: String {
        model.flankRows.map { row in
            let down = SpeedFormat.format(row.bytesInPerSecond, unit: model.speedUnit)
            let up = SpeedFormat.format(row.bytesOutPerSecond, unit: model.speedUnit)
            return String(localized: "\(row.name): Download \(down.value) \(down.unit). Upload \(up.value) \(up.unit).")
        }.joined(separator: " ")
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
            .frame(width: Island.cardWidth,
                   height: Island.cardHeight - model.islandHeight,
                   alignment: .top)
            .padding(.top, model.islandHeight)
            // The bloom (2026-11-24): the content does NOT ride the window
            // resize — it waits tucked against the notch band (scaled down,
            // transparent, pulled up), then springs out toward its place
            // while the shape lands. A pull-out from the notch, not a fade.
            .scaleEffect(model.cardRevealed ? 1 : 0.94, anchor: .top)
            .offset(y: model.cardRevealed ? 0 : -Space.sm) // grid: ok bloom transform, transient motion — not layout spacing
            .opacity(model.cardRevealed ? 1 : 0)
            .animation(animating ? Motion.expand(reduceMotion: reduceMotion) : nil,
                       value: model.cardRevealed)
            .opacity(model.collapsing ? 0 : 1)
            .animation(animating ? Motion.dismissFade(reduceMotion: reduceMotion) : nil,
                       value: model.collapsing)
            .accessibilityElement(children: .contain)
            .accessibilityAction(named: "Collapse") { model.setExpanded(false) }
    }

    // MARK: Shared

    private var accessibilityText: String {
        let down = SpeedFormat.format(model.download, unit: model.speedUnit)
        let up = SpeedFormat.format(model.upload, unit: model.speedUnit)
        var parts = [String(localized: "Download \(down.value) \(down.unit), Upload \(up.value) \(up.unit)")]
        if let region = model.region {
            parts.append(String(localized: "Region \(region.shortText)."))
        }
        if model.isReady { parts.append(model.interfaceName) }
        return parts.joined(separator: " ")
    }
}

/// The peek's one-line invitation: today's totals on the left, the click
/// invite on the right. It sits on the island black — the hover that arms
/// the peek also materializes the wing, so the ink always has its surface.
private struct PeekHintRow: View {
    let model: IslandModel

    var body: some View {
        let down = SpeedFormat.format(model.download, unit: model.speedUnit)
        HStack(spacing: Space.sm) {
            Text("\(down.value) \(down.unit) ↓")
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundStyle(Surface.islandSecondary)
            if let region = model.region, !region.city.isEmpty {
                Text("\(region.city) \(region.countryCode.uppercased()) \(CardView.flag(for: region.countryCode))")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Surface.islandSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: Space.sm)
            Label("Click to expand", systemImage: "chevron.down")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Surface.islandText)
                .labelStyle(.titleAndIcon)
        }
        .padding(.horizontal, Space.sm)
        .padding(.vertical, Space.xs)
        .frame(maxWidth: .infinity)
        .frame(height: IslandWindowController.peekRowHeight)
        .background(Surface.island)
    }
}

/// Tiny 12 pt speed-trend strip for Wide flanks. Reads only the existing
/// 60-sample window and sticky ceiling — zero extra timers or queries.
private struct FlankMiniSparkline: View {
    let samples: ArraySlice<SpeedSample>
    let keyPath: KeyPath<SpeedSample, Double>
    let ceiling: Double
    let stroke: Color

    var body: some View {
        Canvas { context, size in
            guard samples.count >= 2 else { return }
            let scale = max(ceiling, 4096)
            let values = samples.map { $0[keyPath: keyPath] }
            let count = values.count
            let step = size.width / CGFloat(max(count - 1, 1))
            var path = Path()
            for (i, v) in values.enumerated() {
                let x = CGFloat(i) * step
                let norm = min(max(v / scale, 0), 1)
                let y = size.height - CGFloat(norm) * (size.height - 2) - 1
                if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
            context.stroke(path, with: .color(stroke.opacity(0.85)), lineWidth: Line.hairline)
        }
        .accessibilityHidden(true)
    }
}
