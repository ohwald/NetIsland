import NetIslandKit
import SwiftUI

/// The 60 s rolling graph: download as the solid accent curve, upload at 45 %
/// opacity. Axis-free minimal styling; the curve grows from the left edge
/// until 60 samples exist. A hairline baseline shows before data arrives.
struct TrafficGraph: View {
    let history: [SpeedSample]

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottomLeading) {
                if history.count < 2 {
                    Rectangle()
                        .fill(Surface.islandHairline)
                        .frame(height: 1)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                } else {
                    curve(\.down, in: geo.size)
                        .stroke(Palette.accent, lineWidth: Line.hairline)
                    curve(\.up, in: geo.size)
                        .stroke(Palette.accent.opacity(0.45), lineWidth: Line.hairline)
                }
            }
        }
        .accessibilityHidden(true) // the island's VoiceOver label carries the values
    }

    /// Polyline over the samples, scaled to the window's peak (floored at
    /// 4 KB/s so idle traffic still reads as a line, not a zero edge).
    private func curve(_ keyPath: KeyPath<SpeedSample, Double>, in size: CGSize) -> Path {
        let values = history.map { $0[keyPath: keyPath] }
        let peak = max(values.max() ?? 0, 4096)
        let span = max(values.count - 1, 1)
        var path = Path()
        for (index, value) in values.enumerated() {
            let x = size.width * CGFloat(index) / CGFloat(span)
            let height = CGFloat(value / peak) * size.height
            let point = CGPoint(x: x, y: size.height - height)
            if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
        }
        return path
    }
}

/// Legend: which curve is which direction. Meaning never rests on opacity
/// alone — arrows carry the direction.
struct GraphLegend: View {
    var body: some View {
        HStack(spacing: Space.sm) {
            legend("↓", opacity: 1)
            legend("↑", opacity: 0.45)
            Spacer()
            Text("60 s").font(.caption).foregroundStyle(Surface.islandSecondary)
        }
        .font(.system(size: 11, weight: .medium))
    }

    private func legend(_ arrow: String, opacity: Double) -> some View {
        HStack(spacing: 2) {
            Capsule()
                .fill(Palette.accent.opacity(opacity))
                .frame(width: 12, height: 2)
            Text(arrow).foregroundStyle(Surface.islandSecondary)
        }
    }
}
