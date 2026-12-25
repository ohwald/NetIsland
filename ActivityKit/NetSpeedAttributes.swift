import Foundation

/// Reference copy of the system Live Activity payload (Dynamic Island +
/// menu-bar dropdown on macOS 27.3+). The live declarations are the app-side
/// twin in ActivityKit/NetSpeedActivityController.swift and the widget's in
/// ActivityKit/NetSpeedActivityWidget.swift — all three must stay
/// field-identical. Compiled only by build.sh when the SDK supports Mac Live
/// Activities (see ActivityKit/README.md).
public struct NetSpeedActivityAttributesPayload: Codable, Hashable, Sendable {
    public struct Share: Codable, Hashable, Sendable {
        public var label: String
        public var percent: Int
    }

    public struct NetworkIntel: Codable, Hashable, Sendable {
        public var bearer: String
        public var bearerMetered: Bool
        public var vpnActive: Bool
        public var vpnInterface: String
        public var vpnPercent: Int
        public var latencyMs: Int?
        public var latencyRange: String
        public var latencySpike: Bool
        public var activeConnections: Int
        public var lens: Int
        public var confirmingReset: Bool
        public var sessionSince: String
        public var totalDown: String
        public var totalUp: String
        /// The graph ring in slot order (KB/s): a sample's slot is its count
        /// mod the ring capacity, so it keeps one slot for its life and the
        /// panel's per-segment morph is a pure leftward slide.

        public var graphDown: [Int]
        public var graphUp: [Int]
        /// Sample count of the newest sample (the head of the graph ring) and
        /// the samples advanced since the previous push. The panel slides
        /// every ring segment left by that many slots over that many seconds.
        /// Optional so archived payloads re-decode.
        public var graphTick: Int?
        public var graphStep: Int?
        /// Sticky axis ceiling in KB/s, computed in the model; the panel
        /// renders with exactly this scale instead of re-deriving its own.
        public var graphCeiling: Int?
        public var geoShares: [Share]
        public var appShares: [Share]
        public var domainShares: [Share]
        public var protocolShares: [Share]
    }

    public var down: String
    public var downUnit: String?
    public var up: String
    public var upUnit: String?
    public var compactDown: String?
    public var compactDownUnit: String?
    public var compactUp: String?
    public var compactUpUnit: String?
    public var unit: String
    public var minimalArrow: String?
    public var minimalDigits: String?
    public var minimalUnit: String?
    public var offline: Bool
    public var network: NetworkIntel?
}
