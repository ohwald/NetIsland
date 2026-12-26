import Foundation
import NetIslandKit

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

/// Which network breakdown lens the Dynamic Island / menu-bar Live Activity
/// shows in its bottom concentric strip (1 lens at a time to stay ≤ 160 pt).
enum LiveActivityLens: Int, CaseIterable, Codable, Hashable, Sendable {
    case routeGeo = 0
    case apps = 1
    case domains = 2
    case protocols = 3

    var next: LiveActivityLens {
        LiveActivityLens(rawValue: (rawValue + 1) % Self.allCases.count) ?? .routeGeo
    }

    /// Next lens for the current diagnostics capability: without the
    /// background sampler, Apps/Domains/Protocols have no data and stay hidden.
    func next(diagnosticsAvailable: Bool) -> LiveActivityLens {
        diagnosticsAvailable ? next : .routeGeo
    }

    static func resolve(_ lens: LiveActivityLens, diagnosticsAvailable: Bool) -> LiveActivityLens {
        diagnosticsAvailable ? lens : .routeGeo
    }
}

/// The full snapshot pushed into the system Live Activity:
/// - Per-direction units (`downUnit` / `upUnit`) + compact short units (`K`/`M`/`G`)
///   so mixed speeds (`18.6 MB/s` down + `3.1 KB/s` up) render accurately.
/// - Minimal live dominant speed (`minimalArrow`/`minimalDigits`/`minimalUnit`).
/// - Network intelligence: bearer (`Wi-Fi`/`5G Hotspot`), VPN split ratio,
///   latency & jitter, active connection count, 4 switchable breakdown lenses,
///   and inline reset confirmation state.
/// Equatable so unchanged snapshots never cross the seam (change-only).
struct IslandCardSnapshot: Equatable, Sendable {
    var down: String
    var downUnit: String
    var up: String
    var upUnit: String
    /// Calm compact values for the 13 pt pill (integer >= 10, 1 decimal < 10).
    var compactDown: String
    var compactDownUnit: String
    var compactUp: String
    var compactUpUnit: String
    /// Legacy alias (= `downUnit`) kept for archived-state compatibility.
    var unit: String
    var minimalArrow: String
    var minimalDigits: String
    var minimalUnit: String
    var offline: Bool
    /// The graph ring in slot order (KB/s): a sample's slot is its count mod
    /// `IslandModel.graphRingCapacity`, so the capsule panel can morph each
    /// segment by a pure leftward slide. 60 visible, the rest off the strip.
    var graphDown: [Int]
    var graphUp: [Int]
    /// Sticky axis ceiling in KB/s, computed in the model; the capsule panel
    /// renders with exactly this scale instead of re-deriving its own.
    var graphCeilingKB: Int?
    var peak: String
    var rows: [IslandCardRow]
    var totalDown: String
    var totalUp: String
    var publicIP: String
    var region: String
    var mac: String
    var ipv6: String
    var connected: Bool

    // Network intelligence fields (design/screens/liveActivity.elyx)
    var bearer: String
    var bearerMetered: Bool
    var vpnActive: Bool
    var vpnInterface: String
    var vpnPercent: Int
    var latencyMs: Int?
    var latencyRange: String
    var latencySpike: Bool
    var activeConnections: Int
    var lens: Int
    var confirmingReset: Bool
    var sessionSince: String
    var geoShares: [NetworkShareItem]
    var appShares: [NetworkShareItem]
    var domainShares: [NetworkShareItem]
    var protocolShares: [NetworkShareItem]
}

/// The seam between the app and the ActivityKit overlay (ActivityKit/*.swift,
/// compiled into the app only when the SDK supports Mac Live Activities —
/// Xcode 27.3+). This file must compile on every SDK: no ActivityKit types
/// cross this boundary, only plain values in closures.
enum SystemIslandHook {
    /// Install the overlay. Called once at app launch.
    static var activate: (() -> Void)?
    /// Push a card snapshot and the sample count it was taken at (the graph
    /// ring's head). Units are the full display form ("KB/s", "MB/s"). The
    /// count rides beside the snapshot: it changes every second and must not
    /// defeat the change-only comparison.
    static var update: ((IslandCardSnapshot, Int) -> Void)?
    /// Tear the activity down (quit, user toggle off).
    static var deactivate: (() -> Void)?
}
