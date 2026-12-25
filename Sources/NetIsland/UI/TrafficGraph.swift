import NetIslandKit
import SwiftUI

/// The 60 s rolling graph: download as the solid accent curve, upload at 45 %
/// opacity. Axis-free minimal styling. A rigid conveyor: the newest sample
/// enters AT the right edge and the frozen path slides left, so peaks ride
/// with time and never morph or grow. Before 60 samples exist the strip
/// extends leftward from the right edge; a hairline baseline shows first.
struct TrafficGraph: View {
    let model: IslandModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Continuous leftward flow is live animation: off under Reduce Motion
    /// and in snapshot mode, and only meaningful once two samples exist.
    private var flowing: Bool {
        !reduceMotion && !Snapshot.isActive && model.history.count >= 2
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottomLeading) {
                if model.history.count < 2 {
                    Rectangle()
                        .fill(Surface.islandHairline)
                        .frame(height: 1)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                } else {
                    TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !flowing)) { timeline in
                        // Elapsed fraction of the current second feeds ONLY the
                        // offset: between samples the path geometry is frozen,
                        // so the strip glides left linearly and peaks never
                        // morph. No Animation API — phase is the clock.
                        let fraction = flowing
                            ? min(max(timeline.date.timeIntervalSince(model.lastSampleDateForGraph ?? timeline.date), 0), 1)
                            : 0
                        ZStack {
                            curve(\.down, width: geo.size.width, height: geo.size.height)
                                .stroke(downInk, lineWidth: Line.hairline)
                            curve(\.up, width: geo.size.width, height: geo.size.height)
                                .stroke(upInk, lineWidth: Line.hairline)
                        }
                        .offset(x: -fraction * geo.size.width / 59) // grid: ok conveyor slide — continuous time flow, not a layout nudge
                    }
                }
            }
            .clipped()
        }
        .accessibilityElement()
        .accessibilityLabel(spokenSummary) // the chart speaks as one line, not two curves
    }

    /// One-line summary so VoiceOver can describe a chart it cannot see.
    private var spokenSummary: String {
        let peak = SpeedFormat.format(model.peakSpeed)
        return "Speed over the last 60 seconds. Peak \(peak.value) \(peak.unit)."
    }

    /// Direction themes color each curve its own hue; Ink keeps the accent
    /// + opacity distinction (both curves one hue there, so the legend
    /// arrows carry the direction).
    private var downInk: Color {
        Palette.separatesDirections ? Palette.downOnIsland : Palette.accent
    }
    private var upInk: Color {
        Palette.separatesDirections ? Palette.upOnIsland : Palette.accent.opacity(0.45)
    }

    /// Polyline over the samples, x frozen between samples: index 0 (oldest)
    /// sits one slot left of the right edge per missing sample, the newest
    /// AT the right edge — never offscreen, so a burst appears instantly as
    /// a vertical stroke at "now" instead of growing in. The TimelineView
    /// offset does all motion; this path only changes when a sample lands.
    /// Scaled to `scaledCeiling` (floored at 4 KB/s so idle traffic still
    /// reads as a line, not a zero edge). Slot = width / 59 matches the
    /// 60-sample window, so a full strip spans exactly the graph width.
    private func curve(_ keyPath: KeyPath<SpeedSample, Double>, width: CGFloat,
                       height: CGFloat) -> Path {
        let values = model.history.map { $0[keyPath: keyPath] }
        let ceiling = Self.scaledCeiling(max(values.max() ?? 0, 4096))
        let slotWidth = width / 59
        var path = Path()
        for (index, value) in values.enumerated() {
            let x = width - CGFloat(values.count - 1 - index) * slotWidth
            let h = CGFloat(value / ceiling) * height
            let point = CGPoint(x: x, y: height - h)
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }

    /// Quantized axis ceiling (1/2/5×10ᵏ): the scale changes only when a
    /// sample crosses a step, and then instantly — an animated rescale would
    /// move data the user is reading (the whole point of the conveyor).
    static func scaledCeiling(_ raw: Double) -> Double {
        let magnitude = pow(10, floor(log10(raw)))
        let fraction = raw / magnitude
        let step: Double = fraction <= 1 ? 1 : fraction <= 2 ? 2 : fraction <= 5 ? 5 : 10
        return step * magnitude
    }
}

/// Legend: which curve is which direction. Meaning never rests on color or
/// opacity alone — arrows always carry the direction.
struct GraphLegend: View {
    let peak: String

    var body: some View {
        HStack(spacing: Space.sm) {
            legend("↓", Palette.separatesDirections ? Palette.downOnIsland : Palette.accent)
            legend("↑", Palette.separatesDirections ? Palette.upOnIsland : Palette.accent.opacity(0.45))
            Spacer()
            Text("Peak \(peak)").font(.caption).foregroundStyle(Surface.islandSecondary)
            Text("60 s").font(.caption).foregroundStyle(Surface.islandSecondary)
        }
        .font(.system(size: 11, weight: .medium))
    }

    private func legend(_ arrow: String, _ ink: Color) -> some View {
        HStack(spacing: 2) {
            Capsule()
                .fill(ink)
                .frame(width: 12, height: 2)
            Text(arrow).foregroundStyle(Surface.islandSecondary)
        }
    }
}
