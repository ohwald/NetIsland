import Foundation

/// User-tunable sampling cadence for the network monitor.
public enum RefreshInterval: Int, CaseIterable, Sendable, Equatable {
    case oneSecond = 1
    case threeSeconds = 3
    case fiveSeconds = 5

    public var seconds: TimeInterval { TimeInterval(rawValue) }

    /// Resolves a persisted raw value, falling back to `.oneSecond` for
    /// unknown or legacy values.
    public static func resolved(_ raw: Int) -> RefreshInterval {
        RefreshInterval(rawValue: raw) ?? .oneSecond
    }
}

/// Notification preferences for network alerts.
public struct NetworkAlertConfig: Sendable, Equatable {
    public var notifyConnectionChange: Bool = false
    public var notifyPublicIPChange: Bool = false
    public var notifyVPNDrop: Bool = false

    public var anyEnabled: Bool {
        notifyConnectionChange || notifyPublicIPChange || notifyVPNDrop
    }

    public init(
        notifyConnectionChange: Bool = false,
        notifyPublicIPChange: Bool = false,
        notifyVPNDrop: Bool = false
    ) {
        self.notifyConnectionChange = notifyConnectionChange
        self.notifyPublicIPChange = notifyPublicIPChange
        self.notifyVPNDrop = notifyVPNDrop
    }
}

/// An alert-worthy network transition produced by `NetworkAlertEvaluator`.
public enum NetworkAlertEvent: Equatable, Sendable {
    case disconnected
    case reconnected(bearer: NetworkBearer)
    case publicIPChanged(old: String, new: String)
    case vpnDisconnected(interface: String)
}

/// Pure, side-effect-free evaluator for network transition alerts.
///
/// Feed it samples at a steady cadence; it returns at most one event per call.
public struct NetworkAlertEvaluator: Sendable {
    // Connection state
    private var hasConnectionBaseline = false
    private var lastSatisfied = true
    private var lastConnectionEvent: Date?

    // Public IP state
    private var lastKnownIP: String?

    // VPN state
    private var activeStreak = 0
    private var lastVPNInterface: String?
    private var vpnArmed = false
    private var lastVPNAlert: Date?

    public var connectionCooldown: TimeInterval
    public var vpnCooldown: TimeInterval

    public init(connectionCooldown: TimeInterval = 15, vpnCooldown: TimeInterval = 30) {
        self.connectionCooldown = connectionCooldown
        self.vpnCooldown = vpnCooldown
    }

    /// Evaluates a reachability sample for connect/disconnect transitions.
    ///
    /// The first call only records the baseline; state is advanced even when
    /// notifications are disabled so enabling a toggle later never replays a
    /// stale transition.
    public mutating func evaluateConnection(
        satisfied: Bool,
        bearer: NetworkBearer,
        config: NetworkAlertConfig,
        at now: Date
    ) -> NetworkAlertEvent? {
        guard hasConnectionBaseline else {
            hasConnectionBaseline = true
            lastSatisfied = satisfied
            return nil
        }

        let transitioned = lastSatisfied != satisfied
        lastSatisfied = satisfied
        guard transitioned else { return nil }
        guard config.notifyConnectionChange else { return nil }

        if satisfied {
            if let last = lastConnectionEvent, now.timeIntervalSince(last) < connectionCooldown {
                return nil
            }
            lastConnectionEvent = now
            return .reconnected(bearer: bearer)
        } else {
            lastConnectionEvent = now
            return .disconnected
        }
    }

    /// Evaluates a public IP sample. `nil` or empty input is ignored so an
    /// offline clear never resets the baseline.
    public mutating func evaluatePublicIP(
        _ ip: String?,
        config: NetworkAlertConfig
    ) -> NetworkAlertEvent? {
        guard let ip, !ip.isEmpty else { return nil }

        guard let known = lastKnownIP else {
            lastKnownIP = ip
            return nil
        }
        guard ip != known else { return nil }

        lastKnownIP = ip
        guard config.notifyPublicIPChange else { return nil }
        return .publicIPChanged(old: known, new: ip)
    }

    /// Evaluates a VPN presence sample. Drop detection arms only after the
    /// same tunnel is seen on at least two consecutive ticks.
    public mutating func evaluateVPN(
        activeInterface: String?,
        networkSatisfied: Bool,
        config: NetworkAlertConfig,
        at now: Date
    ) -> NetworkAlertEvent? {
        guard networkSatisfied else {
            // Offline: tear down armed state silently.
            activeStreak = 0
            vpnArmed = false
            return nil
        }

        guard let iface = activeInterface else {
            let wasArmed = vpnArmed
            activeStreak = 0
            vpnArmed = false
            let previous = lastVPNInterface
            lastVPNInterface = nil
            guard wasArmed, let previous, config.notifyVPNDrop else { return nil }
            if let last = lastVPNAlert, now.timeIntervalSince(last) < vpnCooldown {
                return nil
            }
            lastVPNAlert = now
            return .vpnDisconnected(interface: previous)
        }

        if iface == lastVPNInterface {
            activeStreak += 1
        } else {
            // New or different tunnel: restart streak; a switch is not a drop.
            activeStreak = 1
            lastVPNInterface = iface
            vpnArmed = false
            return nil
        }

        if !vpnArmed && activeStreak >= 2 {
            vpnArmed = true
        }
        return nil
    }
}
