import SwiftUI

/// The 60 s speed curve, as a conveyor. Shared by the capsule's panel and the
/// Dynamic Island's expanded inset; both hand it the ring the app sends.
struct PanelGraph: View {
    /// The model's graph ring: 60 slots visible, one waiting to enter on the
    /// right, and `parkSlots` leaving on the left and as many parked on the
    /// right. Must match `IslandModel.graphRingCapacity`.
    static let capacity = 73
    static let parkSlots = 6
    /// The app paces pushes to one per 3 s. Two pushes in a row stay
    /// seamless while their steps add up to `parkSlots` + 1, so any run of
    /// steps up to this one slides; a larger step is a gap the system
    /// throttled, and redraws in place.
    static let slideLimit = 3

    let down: [Int]
    let up: [Int]
    /// Sample count of the newest sample (the ring head) and the samples
    /// advanced since the previous push. Nil on payloads from older builds,
    /// which carried a plain window: those draw as one static polyline.
    let tick: Int?
    let step: Int?
    /// Sticky axis ceiling in KB/s from the model; nil falls back locally.
    let ceilingKB: Int?
    /// Sampling cadence in seconds (1, 3, or 5) so the conveyor glides at 1 slot
    /// per sampling interval.
    let intervalSeconds: Int
    let downColor: Color
    let upColor: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The strip slides only while a push is one slot per second: at most
    /// `slideLimit` samples, and no Reduce Motion.
    private var slide: Bool {
        guard !reduceMotion, let step else { return false }
        return (1...Self.slideLimit).contains(step)
    }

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
        // WidgetKit morphs each shape from its previous push and pairs
        // vertices by their place in the path. A window redrawn oldest-first
        // would make every point rise or fall to its neighbour's value; the
        // ring keeps each sample in a segment of its own, so the morph is a
        // rigid slide. A sliding push advanced `step` samples and slides
        // `step * intervalSeconds` seconds: one slot per sampling interval.
        .animation(slide ? .linear(duration: Double((step ?? 1) * max(intervalSeconds, 1))) : nil, value: tick)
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

    /// One view per ring slot, holding the piece from its sample to the next
    /// younger one. A slot keeps its sample between pushes and moves left by
    /// exactly the step, like every other slot, so peaks keep their height.
    private func ring(tick: Int, in size: CGSize) -> some View {
        let slot = size.width / 59
        let ceiling = ceiling
        let head = (tick - 1) % Self.capacity
        let count = min(down.count, up.count, Self.capacity)
        let sampled = min(tick, Self.capacity)
        // Breaks in the ring, all off the strip's right end: the piece from
        // the last parked slot back to the oldest one still leaving, and on
        // a sliding push the pieces through the slots it moved from leaving
        // to parked. Drawn, those would sweep across the strip; they return
        // next push where they belong, off the right end.
        let parked = slide ? (step ?? 0) : 0
        return ForEach(0..<count, id: \.self) { k in
            let next = (k + 1) % Self.capacity
            let age = (head - k + Self.capacity) % Self.capacity
            let nextAge = age == 0 ? Self.capacity - 1 : age - 1
            let afterHead = (k - head + Self.capacity) % Self.capacity
            if !(Self.parkSlots - max(parked, 1) < afterHead && afterHead <= Self.parkSlots),
               age < sampled, nextAge < sampled {
                PanelConveyorSegment(
                    downA: Self.point(down[k], age: age, ceiling: ceiling, slot: slot, height: size.height),
                    downB: Self.point(down[next], age: nextAge, ceiling: ceiling, slot: slot, height: size.height),
                    upA: Self.point(up[k], age: age, ceiling: ceiling, slot: slot, height: size.height),
                    upB: Self.point(up[next], age: nextAge, ceiling: ceiling, slot: slot, height: size.height),
                    base: size.height,
                    downColor: downColor,
                    upColor: upColor)
            }
        }
    }

    /// Where a sample sits `age` seconds after it was taken: age 0 waits one
    /// slot right of the strip, 1-60 span it, 61-66 leave on the left, and
    /// the oldest six park right of age 0, oldest nearest. A parked slot is
    /// the next to be overwritten, so a multi-sample push moves it by the
    /// same distance as everything else.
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
            Self.area(down, maxValue: maxValue, in: size)
                .fill(downColor.opacity(0.18))
            Self.curve(down, maxValue: maxValue, in: size)
                .stroke(downColor, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))  // grid: ok a stroke width, a visual weight like Radius.hairline
            Self.area(up, maxValue: maxValue, in: size)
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

    private static func area(_ values: [Int], maxValue: Int, in size: CGSize) -> Path {
        var path = curve(values, maxValue: maxValue, in: size)
        guard values.count > 1 else { return path }
        path.addLine(to: CGPoint(x: size.width, y: size.height))
        path.addLine(to: CGPoint(x: 0, y: size.height))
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

/// One slot-to-slot piece of both curves. A view of its own, so WidgetKit
/// pairs it with itself on the next push and the morph only slides it left.
struct PanelConveyorSegment: View {
    let downA: CGPoint
    let downB: CGPoint
    let upA: CGPoint
    let upB: CGPoint
    let base: CGFloat
    let downColor: Color
    let upColor: Color

    var body: some View {
        ZStack {
            Self.area(downA, downB, base: base).fill(downColor.opacity(0.18))
            Self.line(downA, downB)
                .stroke(downColor, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))  // grid: ok a stroke width, a visual weight like Radius.hairline
            Self.area(upA, upB, base: base).fill(upColor.opacity(0.15))
            Self.line(upA, upB)
                .stroke(upColor, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))  // grid: ok a stroke width, a visual weight like Radius.hairline
        }
        // Segments only ever appear off the strip's right end and disappear
        // off its left; a transition would add nothing but a fade there.
        .transition(.identity)
    }

    private static func line(_ a: CGPoint, _ b: CGPoint) -> Path {
        Path { p in
            p.move(to: a)
            p.addLine(to: b)
        }
    }

    private static func area(_ a: CGPoint, _ b: CGPoint, base: CGFloat) -> Path {
        Path { p in
            p.move(to: a)
            p.addLine(to: b)
            p.addLine(to: CGPoint(x: b.x, y: base))
            p.addLine(to: CGPoint(x: a.x, y: base))
            p.closeSubpath()
        }
    }
}
