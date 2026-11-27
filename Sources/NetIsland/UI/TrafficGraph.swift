import NetIslandKit
import SwiftUI

/// The 60 s rolling graph: download as the solid accent curve, upload at 45 %
/// opacity. Axis-free minimal styling; the curve grows from the left edge
/// until 60 samples exist. A hairline baseline shows before data arrives.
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
                        // Elapsed fraction of the current second: the polyline
                        // translates smoothly instead of jumping slot-per-second.
                        let fraction = flowing
                            ? min(max(timeline.date.timeIntervalSince(model.lastSampleDateForGraph ?? timeline.date), 0), 1)
                            : 0
                        ZStack {
                            curve(\.down, height: geo.size.height,
                                  slotWidth: geo.size.width / 59, phase: fraction)
                                .stroke(downInk, lineWidth: Line.hairline)
                            curve(\.up, height: geo.size.height,
                                  slotWidth: geo.size.width / 59, phase: fraction)
                                .stroke(upInk, lineWidth: Line.hairline)
                        }
                    }
                }
            }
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

    /// Polyline over the samples, scaled to the window's peak (floored at
    /// 4 KB/s so idle traffic still reads as a line, not a zero edge).
    /// `phase` (0–1) is the elapsed fraction of the current second; each
    /// point slides left by it so the flow is continuous between samples.
    private func curve(_ keyPath: KeyPath<SpeedSample, Double>, height: CGFloat,
                       slotWidth: CGFloat, phase: CGFloat) -> Path {
        let values = model.history.map { $0[keyPath: keyPath] }
        let peak = max(values.max() ?? 0, 4096)
        var path = Path()
        for (index, value) in values.enumerated() {
            let x = (CGFloat(index) + 1 - phase) * slotWidth
            let h = CGFloat(value / peak) * height
            let point = CGPoint(x: x, y: height - h)
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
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
