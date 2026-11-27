import Foundation

/// What the collapsed flanks (and the card headline) aggregate (user brief
/// 2026-11-15). Traffic measures EVERY interface independently — wired,
/// multiple wireless, tunnels — so any mix is supported; the source only
/// chooses the aggregation. The default is TOTAL: the most complete
/// readout.
enum FlankSource: String {
    /// Sum across all non-hidden interfaces.
    case total
    /// One row per interface (top two by current speed, name-ordered).
    case split
    /// The single active interface (tunnel-aware busiest) — the behavior
    /// before this setting existed.
    case active
}
