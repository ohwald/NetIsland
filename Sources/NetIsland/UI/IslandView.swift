import NetIslandKit
import SwiftUI

/// The collapsed island: `↓down ↑up` with one shared unit when the two
/// directions share it. Fixed black with white ink (Surface.island — must
/// blend with the hardware notch, see design/DESIGN-SYSTEM.md).
struct IslandView: View {
    let model: IslandModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            IslandShape().fill(Surface.island)
            if model.isReady {
                content
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private var content: some View {
        let down = SpeedFormat.format(model.download)
        let up = SpeedFormat.format(model.upload)
        let shared = SpeedFormat.sharedUnit(down, up)
        return HStack(spacing: Space.sm) {
            direction("↓", down, shared: shared)
            direction("↑", up, shared: shared)
            if let shared {
                Text(shared).foregroundStyle(Surface.islandSecondary)
            }
        }
        .font(.system(size: 12, weight: .semibold).monospacedDigit())
        .foregroundStyle(Surface.islandText)
        .contentTransition(.numericText())
        .animation(reduceMotion ? nil : Motion.numberRoll, value: model.download)
        .animation(reduceMotion ? nil : Motion.numberRoll, value: model.upload)
    }

    /// One direction: arrow, value — the unit shows per-direction only when
    /// the two directions use different ones.
    private func direction(_ arrow: String, _ formatted: (value: String, unit: String),
                           shared: String?) -> some View {
        HStack(spacing: 2) {
            Text(arrow).foregroundStyle(Surface.islandSecondary)
            Text(formatted.value)
            if shared == nil {
                Text(formatted.unit).foregroundStyle(Surface.islandSecondary)
            }
        }
    }

    private var accessibilityText: String {
        guard model.isReady else { return "Network speed" }
        let down = SpeedFormat.format(model.download)
        let up = SpeedFormat.format(model.upload)
        return "Network speed. Download \(down.value) \(down.unit). Upload \(up.value) \(up.unit). \(model.interfaceName). Click for details."
    }
}
