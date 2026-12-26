import Foundation

/// Single wire-format payload shared between `NetIsland` (via `NetIslandKit`)
/// and the standalone `NetIslandActivity.appex` widget extension (compiled
/// directly into the appex by `build.sh`). Pure Foundation only — compiles on
/// every macOS SDK without importing ActivityKit.
public struct LiveActivityShare: Codable, Hashable, Sendable {
    public var label: String
    public var percent: Int

    public init(label: String, percent: Int) {
        self.label = label
        self.percent = percent
    }
}

/// Network-intelligence payload for the expanded Dynamic Island / menu-bar
/// Live Activity popover. All fields added after the initial release are
/// optional so WidgetKit can re-decode archived activities cleanly.
public struct LiveActivityNetworkIntel: Codable, Hashable, Sendable {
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
    public var graphDown: [Int]
    public var graphUp: [Int]
    /// Sample count when the push was made; combined with ring capacity it
    /// places every slot in the capsule's sliding graph conveyor.
    public var graphTick: Int?
    /// Samples elapsed since the previous push so the slide moves 1 slot/s.
    public var graphStep: Int?
    /// Sticky quantized axis ceiling in KB/s, computed in the model.
    public var graphCeiling: Int?
    /// User's chosen accent RGB hex from Settings > Appearance (nil = system blue).
    public var accentHex: UInt32?
    /// Formatted peak speed matching the user's `SpeedUnit` preference (e.g.
    /// "940.0 Mbps" or "18.4 MB/s"); nil on older payloads falls back locally.
    public var peakText: String?
    /// Sampling cadence in seconds (1, 3, or 5); nil defaults to 1 s.
    public var sampleIntervalSeconds: Int?
    public var geoShares: [LiveActivityShare]
    public var appShares: [LiveActivityShare]
    public var domainShares: [LiveActivityShare]
    public var protocolShares: [LiveActivityShare]

    public init(
        bearer: String,
        bearerMetered: Bool,
        vpnActive: Bool,
        vpnInterface: String,
        vpnPercent: Int,
        latencyMs: Int?,
        latencyRange: String,
        latencySpike: Bool,
        activeConnections: Int,
        lens: Int,
        confirmingReset: Bool,
        sessionSince: String,
        totalDown: String,
        totalUp: String,
        graphDown: [Int],
        graphUp: [Int],
        graphTick: Int? = nil,
        graphStep: Int? = nil,
        graphCeiling: Int? = nil,
        accentHex: UInt32? = nil,
        peakText: String? = nil,
        sampleIntervalSeconds: Int? = nil,
        geoShares: [LiveActivityShare],
        appShares: [LiveActivityShare],
        domainShares: [LiveActivityShare],
        protocolShares: [LiveActivityShare]
    ) {
        self.bearer = bearer
        self.bearerMetered = bearerMetered
        self.vpnActive = vpnActive
        self.vpnInterface = vpnInterface
        self.vpnPercent = vpnPercent
        self.latencyMs = latencyMs
        self.latencyRange = latencyRange
        self.latencySpike = latencySpike
        self.activeConnections = activeConnections
        self.lens = lens
        self.confirmingReset = confirmingReset
        self.sessionSince = sessionSince
        self.totalDown = totalDown
        self.totalUp = totalUp
        self.graphDown = graphDown
        self.graphUp = graphUp
        self.graphTick = graphTick
        self.graphStep = graphStep
        self.graphCeiling = graphCeiling
        self.accentHex = accentHex
        self.peakText = peakText
        self.sampleIntervalSeconds = sampleIntervalSeconds
        self.geoShares = geoShares
        self.appShares = appShares
        self.domainShares = domainShares
        self.protocolShares = protocolShares
    }

    /// Compact span label for the 60-sample window (e.g. "60 s", "3 m", "5 m").
    public var windowSpanLabel: String {
        Self.formatWindowSpan(seconds: max(sampleIntervalSeconds ?? 1, 1) * 60)
    }

    /// Left-edge axis label for the 60-sample sparkline (e.g. "-60 s", "-3 m").
    public var windowLeftLabel: String { "-\(windowSpanLabel)" }

    /// Midpoint axis label for the 60-sample sparkline (e.g. "-30 s", "-90 s", "-2.5 m").
    public var windowMidLabel: String {
        let half = max(sampleIntervalSeconds ?? 1, 1) * 30
        if half < 120 { return "-\(half) s" }
        if half % 60 == 0 { return "-\(half / 60) m" }
        return String(format: "-%.1f m", Double(half) / 60.0)
    }

    public static func formatWindowSpan(seconds: Int) -> String {
        if seconds >= 120, seconds % 60 == 0 { return "\(seconds / 60) m" }
        return "\(seconds) s"
    }
}

/// Top-level `ActivityAttributes.ContentState` shared verbatim by app and appex.
/// Backwards-compatible: every field added beyond `down`/`up`/`unit`/`offline`
/// is optional so WidgetKit can decode older archived activities cleanly.
public struct LiveActivityState: Codable, Hashable, Sendable {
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
    public var network: LiveActivityNetworkIntel?

    public var resolvedDownUnit: String { downUnit ?? unit }
    public var resolvedUpUnit: String { upUnit ?? unit }
    public var shortDownUnit: String { compactDownUnit ?? resolvedDownUnit.first.map(String.init) ?? "K" }
    public var shortUpUnit: String { compactUpUnit ?? resolvedUpUnit.first.map(String.init) ?? "K" }
    public var pillDown: String { compactDown ?? down }
    public var pillUp: String { compactUp ?? up }

    public init(
        down: String,
        downUnit: String?,
        up: String,
        upUnit: String?,
        compactDown: String?,
        compactDownUnit: String?,
        compactUp: String?,
        compactUpUnit: String?,
        unit: String,
        minimalArrow: String?,
        minimalDigits: String?,
        minimalUnit: String?,
        offline: Bool,
        network: LiveActivityNetworkIntel?
    ) {
        self.down = down
        self.downUnit = downUnit
        self.up = up
        self.upUnit = upUnit
        self.compactDown = compactDown
        self.compactDownUnit = compactDownUnit
        self.compactUp = compactUp
        self.compactUpUnit = compactUpUnit
        self.unit = unit
        self.minimalArrow = minimalArrow
        self.minimalDigits = minimalDigits
        self.minimalUnit = minimalUnit
        self.offline = offline
        self.network = network
    }
}
