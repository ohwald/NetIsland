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
            let clearance = model.leftOnly ? Island.cloneClearance : 0
            let notchWidth = max(geo.size.width - 2 * Island.flankWidth
                                 - model.dodgeRight - clearance - model.regionSlotWidth, 0)
            let interactiveWidth = geo.size.width - clearance - notchWidth
            let down = SpeedFormat.format(model.download)
            let up = SpeedFormat.format(model.upload)
            ZStack(alignment: .leading) {
                // Pill screens: always the capsule; notch screens: the black
                // wing materializes ONLY while the pointer is over the notch
                // zone or the left wing — hovering the dodge gap or the
                // arrows never shows it, so the icons behind stay visible
                // and clickable. Left-only mode has no wing at all: hover is
                // the region fading in beside the speeds, so the cloned
                // icons and the system pill strip stay untouched.
                //
                // The wing anchors at the panel's LEADING edge: its width is
                // slot + ↓ flank + notch, so a leading anchor ends it flush
                // at the notch's right edge, over the region text and the ↓
                // cluster. (A trailing anchor slid the whole wing right by
                // the ↑ flank — region text stranded on the glass, the ear
                // bite floating mid-bar, and the wing painted over ↑, where
                // light-mode native ink went black-on-black. FIXLOG.)
                //
                // It materializes as a WIPE, not a fade: the square right
                // edge stays glued to the notch housing while the width
                // springs 0 → full (Motion.hoverGrow on `hovered` below), so
                // the black pulls out of the notch leftward like a liquid
                // island — the ear bite travels with the growing edge. The
                // full-width outer frame reserves the footprint so nothing
                // else ever re-flows.
                if model.pill {
                    Capsule()
                        .fill(Surface.island)
                } else if !model.leftOnly {
                    let wingWidth = model.regionSlotWidth + Island.flankWidth + notchWidth
                    IslandWingShape()
                        .fill(Surface.island)
                        .frame(width: model.hovered ? wingWidth : 0)
                        .frame(width: wingWidth, alignment: .trailing)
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
                        flank("↓", down, direction: Palette.speed.down,
                              bps: model.download, leading: false,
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
                            flank("↑", up, direction: Palette.speed.up, bps: model.upload,
                                  leading: false, materialized: model.pill)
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
                        flank("↑", up, direction: Palette.speed.up, bps: model.upload,
                              leading: true, materialized: model.pill)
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
    /// upload.
    private func flank(_ arrow: String, _ formatted: (value: String, unit: String),
                       direction: SpeedTheme.Direction, bps: Double,
                       leading: Bool, materialized: Bool) -> some View {
        let tier = SpeedTier.of(bps)
        let dimmed = tier == .idle && !materialized
        let hot = tier == .hot
        let hue: Color = materialized ? direction.onIsland : direction.adaptive
        let ink: Color = dimmed ? mutedInk(materialized: materialized)
            : (hot ? hue : (materialized ? Surface.islandText : .primary))
        let arrowInk: Color = dimmed ? mutedInk(materialized: materialized) : hue
        // Fixed fields (user brief 2026-11-15): the arrow+value PAIR is one
        // glued field — the arrow always hugs its digits — and the slack
        // lands on the cluster's OUTER edge, never at the ↓|↑ seam (a
        // seam-side gap made the ↑ arrow read as part of the download
        // group). Mirrored around the notch: the ↓ flank pins its right
        // (notch-side) edge, the ↑ flank its left. SpeedFormat's ≤ "999.9"
        // invariant means the fields never clip.
        let fieldAlignment: Alignment = leading ? .leading : .trailing
        return HStack(spacing: 2) {
            HStack(spacing: 2) {
                Text(arrow).foregroundStyle(arrowInk)
                Text(formatted.value)
                    .fontWeight(hot ? .bold : .semibold)
                    .foregroundStyle(ink)
                    .contentTransition(animating ? .numericText() : .identity)
                    .animation(animating ? Motion.numberRoll : nil, value: formatted.value)
                    // The field is measured for the widest invariant value
                    // ("999.9"); fixedSize guarantees a number can never
                    // wrap mid-digit even if that estimate ever drifts.
                    .fixedSize(horizontal: true, vertical: false)
            }
            .frame(width: Island.flankPairWidth, alignment: fieldAlignment)
            Text(formatted.unit).foregroundStyle(mutedInk(materialized: materialized))
                .fixedSize(horizontal: true, vertical: false)
                .frame(width: Island.flankUnitWidth, alignment: fieldAlignment)
        }
        .font(.system(size: 11, weight: .semibold).monospacedDigit())
        .frame(maxWidth: .infinity, maxHeight: .infinity,
               alignment: leading ? .leading : .trailing)
    }

    /// The muted ink: secondary while materialized, secondary adaptive on
    /// the menu bar.
    private func mutedInk(materialized: Bool) -> Color {
        materialized ? Surface.islandSecondary : .secondary
    }

    // MARK: Split source (S-036) — one row per interface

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
        .accessibilityLabel(splitAccessibilityText)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { model.setExpanded(true) }
    }

    private func splitRow(_ row: InterfaceSpeed) -> some View {
        let down = SpeedFormat.format(row.bytesInPerSecond)
        let up = SpeedFormat.format(row.bytesOutPerSecond)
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
            let down = SpeedFormat.format(row.bytesInPerSecond)
            let up = SpeedFormat.format(row.bytesOutPerSecond)
            return "\(row.name): Download \(down.value) \(down.unit). Upload \(up.value) \(up.unit)."
        }.joined(separator: " ")
    }

    // MARK: Expanded — the detail card

    @ViewBuilder
    private var expandedContent: some View {
        let cardShape = UnevenRoundedRectangle(
            topLeadingRadius: 0, bottomLeadingRadius: Radius.islandBottom,
            bottomTrailingRadius: Radius.islandBottom, topTrailingRadius: 0
        )
        cardShape
            .fill(Surface.island)
            .overlay {
                CardSpeedRing(
                    tier: SpeedLoadTier.of(totalBytesPerSecond: model.download + model.upload),
                    offline: !model.networkSatisfied,
                    animating: animating,
                    reduceMotion: reduceMotion
                )
                .clipShape(cardShape)
            }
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
        if !model.isReady { return "Network speed" }
        let down = SpeedFormat.format(model.download)
        let up = SpeedFormat.format(model.upload)
        let region = model.region.map { " Region \($0.shortText)." } ?? ""
        let action = model.expanded ? "Double-tap to collapse." : "Click for details."
        return "Network speed. Download \(down.value) \(down.unit). Upload \(up.value) \(up.unit).\(region) \(model.interfaceName). \(action)"
    }
}

/// Inner edge ring for the self-drawn expanded card, matching the Live
/// Activity's three-tier speed glow (idle silent, active calm static rim,
/// fast ≥ 1 MB/s luminous rim with slow 3.5 s breathe when motion is allowed).
private struct CardSpeedRing: View {
    let tier: SpeedLoadTier
    let offline: Bool
    let animating: Bool
    let reduceMotion: Bool
    @State private var pulseHigh = false

    private var shape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(
            topLeadingRadius: 0, bottomLeadingRadius: Radius.islandBottom,
            bottomTrailingRadius: Radius.islandBottom, topTrailingRadius: 0
        )
    }

    var body: some View {
        Group {
            if offline {
                shape.strokeBorder(Surface.warning.opacity(0.65), lineWidth: Line.hairline)
            } else if tier == .fast {
                ZStack {
                    shape.strokeBorder(Palette.accent.opacity(pulseHigh ? 0.92 : 0.48), lineWidth: Line.hairline)
                    shape.strokeBorder(Palette.accent.opacity(pulseHigh ? 0.34 : 0.14), lineWidth: Space.xs)
                        .blur(radius: Space.xs)
                }
                .onAppear {
                    guard animating else { return }
                    withAnimation(Motion.breathe(reduceMotion: reduceMotion)) {
                        pulseHigh = true
                    }
                }
                .onDisappear { pulseHigh = false }
            } else if tier == .active {
                shape.strokeBorder(Palette.accent.opacity(0.32), lineWidth: Line.hairline)
            } else {
                EmptyView()
            }
        }
        .allowsHitTesting(false)
    }
}
