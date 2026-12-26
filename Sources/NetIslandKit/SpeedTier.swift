import Foundation

/// How loud one direction reads right now: idle dims, active keeps the
/// native ink, hot turns bold and takes the direction hue. The menu bar
/// stays silent — loudness is weight and hue, never animation.
public enum SpeedTier: Equatable, Sendable {
    case idle, active, hot

    /// 1 MB/s: above this, a direction is "running hot".
    public static let hotFloor = 1_048_576.0

    /// An idle direction leaves idle only past this raised floor, so a
    /// stream hovering right at `Traffic.idleFloor` never flips the ink
    /// between dimmed and bright every sample.
    public static let idleExitFloor = Traffic.idleFloor * 1.2

    /// Stateless single-sample classification, no hysteresis.
    public static func of(_ bytesPerSecond: Double) -> SpeedTier {
        if bytesPerSecond < Traffic.idleFloor { return .idle }
        if bytesPerSecond >= hotFloor { return .hot }
        return .active
    }

    /// Hysteresis classification against the previous tier: an idle
    /// direction stays idle until the rate clears `idleExitFloor`; an
    /// active one stays active until it drops below `Traffic.idleFloor`.
    /// Either boundary rate therefore holds its tier — no flicker.
    public static func resolve(_ bytesPerSecond: Double, previous: SpeedTier) -> SpeedTier {
        if bytesPerSecond >= hotFloor { return .hot }
        if previous == .idle {
            return bytesPerSecond > idleExitFloor ? .active : .idle
        }
        return bytesPerSecond < Traffic.idleFloor ? .idle : .active
    }
}
