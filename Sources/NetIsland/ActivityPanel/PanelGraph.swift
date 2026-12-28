import SwiftUI

/// The 60 s speed curve, drawn from the ring the app sends. Shared by the
/// capsule's panel and the Dynamic Island's expanded inset. Still: the
/// system draws this view in its own process, at the display's refresh
/// rate, for as long as an animation runs, with the panel shut included.
struct PanelGraph: View {
    /// The model's graph ring: 60 slots visible, one waiting to enter on the
    /// right, and `parkSlots` leaving on the left and as many parked on the
    /// right. Must match `IslandModel.graphRingCapacity`.
    static let capacity = 73
    static let parkSlots = 6

    let down: [Int]
    let up: [Int]
    /// Sample count of the newest sample (the ring head). Nil on payloads
    /// from older builds, which carried a plain window: those draw as one
    /// static polyline.
    let tick: Int?
    /// Sticky axis ceiling in KB/s from the model; nil falls back locally.
    let ceilingKB: Int?
    let downColor: Color
    let upColor: Color

    private var ceiling: Int {
        ceilingKB.map { max($0, 4) } ?? Self.scaledCeiling(max(4, (down + up).max() ?? 0))
    }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Self.gridlines(in: geo.size)
                    .stroke(Color.white.opacity(0.07), lineWidth: 1)
                if let tick {
                    ring(tick: tick, in: geo.size)
                } else {
                    windowStrip(in: geo.size)
                }
            }
        }
        .clipped()
        // Redrawn in place at every push, never animated. A slide that
        // lasted as long as the push interval had the system animate about
        // 290 shapes without a pause: a quarter of a core for the old strip,
        // 140% for this panel with the panel shut (measured 2026-12-29).
        .transaction { $0.animation = nil }
    }

    /// Highest sample in the visible minute. A ring payload also carries
    /// samples waiting to enter and ones that already left.
    static func windowPeakKB(down: [Int], up: [Int], tick: Int?) -> Int {
        guard let tick else { return max(0, (down + up).max() ?? 0) }
        let head = (tick - 1) % capacity
        var peak = 0
        for k in 0..<min(capacity, down.count, up.count) {
            let age = (head - k + capacity) % capacity
            if (1...60).contains(age) { peak = max(peak, down[k], up[k]) }
        }
        return peak
    }

    /// Both curves from the ring, one path each: from the oldest sample
    /// still leaving to the one waiting on the right. Ages 61 to 66 lie
    /// left of the strip and age 0 right of it; the clip takes them.
    private func ring(tick: Int, in size: CGSize) -> some View {
        let slot = size.width / 59
        let ceiling = ceiling
        let head = (tick - 1) % Self.capacity
        let count = min(down.count, up.count, Self.capacity)
        let oldest = min(tick - 1, Self.capacity - Self.parkSlots - 1)
        var downLine = Path(), upLine = Path()
        var firstDown = CGPoint.zero, firstUp = CGPoint.zero
        var lastDown = CGPoint.zero, lastUp = CGPoint.zero
        for age in stride(from: oldest, through: 0, by: -1) {
            let k = (head - age + Self.capacity) % Self.capacity
            guard k < count else { continue }
            let d = Self.point(down[k], age: age, ceiling: ceiling, slot: slot, height: size.height)
            let u = Self.point(up[k], age: age, ceiling: ceiling, slot: slot, height: size.height)
            if age == oldest {
                downLine.move(to: d)
                upLine.move(to: u)
                firstDown = d
                firstUp = u
            } else {
                downLine.addLine(to: d)
                upLine.addLine(to: u)
            }
            lastDown = d
            lastUp = u
        }
        return ZStack {
            Self.area(downLine, from: firstDown, to: lastDown, base: size.height)
                .fill(downColor.opacity(0.18))
            downLine
                .stroke(downColor, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))  // grid: ok a stroke width, a visual weight like Radius.hairline
            Self.area(upLine, from: firstUp, to: lastUp, base: size.height)
                .fill(upColor.opacity(0.15))
            upLine
                .stroke(upColor, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))  // grid: ok a stroke width, a visual weight like Radius.hairline
        }
    }

    /// Where a sample sits `age` seconds after it was taken: age 0 waits one
    /// slot right of the strip, 1-60 span it, and 61-66 leave on the left.
    static func x(_ age: Int, slot: CGFloat) -> CGFloat {
        let column = age < capacity - parkSlots ? 60 - age : 60 + capacity - age
        return CGFloat(column) * slot
    }

    private static func point(_ kb: Int, age: Int, ceiling: Int, slot: CGFloat,
                              height: CGFloat) -> CGPoint {
        CGPoint(x: x(age, slot: slot),
                y: height * (1 - CGFloat(min(kb, ceiling)) / CGFloat(ceiling)))
    }

    /// Horizontal reference lines at 25%, 50% and 75%.
    private static func gridlines(in size: CGSize) -> Path {
        Path { p in
            for frac in [0.25, 0.5, 0.75] {
                let y = size.height * frac
                p.move(to: CGPoint(x: 0, y: y))
                p.addLine(to: CGPoint(x: size.width, y: y))
            }
        }
    }

    /// Payloads from before the ring: a window oldest-first, drawn whole.
    private func windowStrip(in size: CGSize) -> some View {
        let maxValue = ceiling
        return ZStack {
            Self.area(Self.curve(down, maxValue: maxValue, in: size), in: size)
                .fill(downColor.opacity(0.18))
            Self.curve(down, maxValue: maxValue, in: size)
                .stroke(downColor, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))  // grid: ok a stroke width, a visual weight like Radius.hairline
            Self.area(Self.curve(up, maxValue: maxValue, in: size), in: size)
                .fill(upColor.opacity(0.15))
            Self.curve(up, maxValue: maxValue, in: size)
                .stroke(upColor, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))  // grid: ok a stroke width, a visual weight like Radius.hairline
        }
    }

    private static func curve(_ values: [Int], maxValue: Int, in size: CGSize) -> Path {
        var path = Path()
        let count = values.count
        guard count > 1, size.width > 0, size.height > 0 else { return path }
        func pt(_ i: Int, _ v: Int) -> CGPoint {
            CGPoint(
                x: size.width * CGFloat(i) / CGFloat(count - 1),
                y: size.height * (1 - CGFloat(v) / CGFloat(maxValue))
            )
        }
        path.move(to: pt(0, values[0]))
        for i in 1..<count { path.addLine(to: pt(i, values[i])) }
        return path
    }

    /// A curve closed down to the strip's floor.
    private static func area(_ line: Path, in size: CGSize) -> Path {
        var path = line
        path.addLine(to: CGPoint(x: size.width, y: size.height))
        path.addLine(to: CGPoint(x: 0, y: size.height))
        path.closeSubpath()
        return path
    }

    /// A ring curve closed down to the strip's floor, between its own ends.
    private static func area(_ line: Path, from first: CGPoint, to last: CGPoint, base: CGFloat) -> Path {
        var path = line
        path.addLine(to: CGPoint(x: last.x, y: base))
        path.addLine(to: CGPoint(x: first.x, y: base))
        path.closeSubpath()
        return path
    }

    /// Quantized axis ceiling (1/2/5×10ᵏ) for payloads that carry none.
    private static func scaledCeiling(_ raw: Int) -> Int {
        let magnitude = pow(10, floor(log10(Double(raw))))
        let fraction = Double(raw) / magnitude
        let step: Double = fraction <= 1 ? 1 : fraction <= 2 ? 2 : fraction <= 5 ? 5 : 10
        return Int(step * magnitude)
    }
}
