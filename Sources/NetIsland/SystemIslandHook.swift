import Foundation

/// One interface row of the island card, pre-formatted for the widget
/// (the extension has no model: everything travels in the activity state).
struct IslandCardRow: Equatable, Sendable {
    var name: String
    var badge: String
    var ip: String
    var down: String
    var up: String
    var unit: String
}

/// The full island-card snapshot pushed into the system Live Activity
/// (S-040): compact-pill speeds AND the expanded dropdown card's content.
/// Equatable so unchanged snapshots never cross the seam (change-only),
/// and small enough for the 4 KB activity content budget (graph samples
/// travel as integer KB/s).
struct IslandCardSnapshot: Equatable, Sendable {
    var down: String
    var up: String
    var unit: String
    var offline: Bool
    var graphDown: [Int]
    var graphUp: [Int]
    var peak: String
    var rows: [IslandCardRow]
    var totalDown: String
    var totalUp: String
    var publicIP: String
    var region: String
    var mac: String
    var ipv6: String
    var connected: Bool
}

/// The seam between the app and the ActivityKit overlay (ActivityKit/*.swift,
/// compiled into the app only when the SDK supports Mac Live Activities —
/// Xcode 27.3+). This file must compile on every SDK: no ActivityKit types
/// cross this boundary, only plain values in closures.
///
/// Lifecycle: AppDelegate installs `activate`/`deactivate`; the 1 Hz sampler
/// calls `update` with the current snapshot when it changed; the overlay
/// decides whether a system Live Activity should exist (macOS 27.3+ and the
/// user toggle).
enum SystemIslandHook {
    /// Install the overlay. Called once at app launch.
    static var activate: (() -> Void)?
    /// Push a card snapshot. Units are the full display form ("KB/s").
    static var update: ((IslandCardSnapshot) -> Void)?
    /// Tear the activity down (quit, user toggle off).
    static var deactivate: (() -> Void)?
}
