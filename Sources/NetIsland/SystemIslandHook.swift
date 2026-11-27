import Foundation

/// The seam between the app and the ActivityKit overlay (ActivityKit/*.swift,
/// compiled into the app only when the SDK supports Mac Live Activities —
/// Xcode 27.3+). This file must compile on every SDK: no ActivityKit types
/// cross this boundary, only plain values in closures.
///
/// Lifecycle: AppDelegate installs `activate`/`deactivate`; the 1 Hz sampler
/// calls `update` with the current speeds; the overlay decides whether a
/// system Live Activity should exist (macOS 27.3+ and the user toggle).
enum SystemIslandHook {
    /// Install the overlay. Called once at app launch.
    static var activate: (() -> Void)?
    /// Push a speed snapshot. Units are the full display form ("KB/s").
    static var update: ((_ down: String, _ up: String, _ unit: String,
                         _ offline: Bool) -> Void)?
    /// Tear the activity down (quit, user toggle off).
    static var deactivate: (() -> Void)?
}
