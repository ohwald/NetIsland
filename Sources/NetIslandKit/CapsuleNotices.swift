import Foundation

/// One short hint the capsule shows in place of its speeds for a few
/// seconds. Offline is not a notice: it is the capsule's persistent state.
public enum CapsuleNotice: Equatable, Sendable {
    /// The network came back after it was down.
    case recovered
    /// The network stayed up but now leaves through another bearer.
    case bearerChanged(NetworkBearer)
    /// The Wi-Fi network name changed while staying on Wi-Fi.
    case wifiRenamed(String)
    /// The VPN tunnel that carried traffic is gone.
    case vpnDropped

    /// The capsule's word. `wifiRenamed` carries its own, a network name;
    /// every other word is a localization key, which the app translates
    /// before the payload carries it.
    public var word: String {
        switch self {
        case .recovered: "Recovered"
        case .bearerChanged(let bearer): bearer.noticeWord
        case .wifiRenamed(let name): name
        case .vpnDropped: "VPN Dropped"
        }
    }

    /// True when `word` is a Wi-Fi network name, to show as it is.
    public var wordIsNetworkName: Bool {
        if case .wifiRenamed = self { true } else { false }
    }

    /// The payload's machine value for this notice — what the capsule's
    /// views pick their icon by: "recovered", "bearer", "wifi" or "vpn".
    public var payloadKind: String {
        switch self {
        case .recovered: "recovered"
        case .bearerChanged: "bearer"
        case .wifiRenamed: "wifi"
        case .vpnDropped: "vpn"
        }
    }

    /// Notices that need attention always carry the warning colour — and
    /// a word or an icon, never colour alone.
    public var isWarning: Bool {
        switch self {
        case .bearerChanged(.cellular5G), .vpnDropped: true
        default: false
        }
    }
}

extension NetworkBearer {
    /// The word the capsule shows when the bearer changes.
    public var noticeWord: String {
        switch self {
        case .wifi: "Wi-Fi"
        case .ethernet: "Ethernet"
        case .cellular5G: "Hotspot"
        case .offline, .other: "Network"
        }
    }
}

/// Which capsule notices the person turned on.
public struct CapsuleNoticeConfig: Sendable, Equatable {
    public var recovered: Bool = true
    public var bearerChanged: Bool = true
    public var vpnDropped: Bool = false
    public var wifiRenamed: Bool = false

    public init(
        recovered: Bool = true,
        bearerChanged: Bool = true,
        vpnDropped: Bool = false,
        wifiRenamed: Bool = false
    ) {
        self.recovered = recovered
        self.bearerChanged = bearerChanged
        self.vpnDropped = vpnDropped
        self.wifiRenamed = wifiRenamed
    }
}

/// What the tracker sees on one sample.
public struct CapsuleNoticeSample: Sendable, Equatable {
    public var satisfied: Bool
    public var bearer: NetworkBearer
    /// The Wi-Fi network name, or nil when unknown (off Wi-Fi, no Location
    /// grant, or the notice is off). Nil never reads as a change.
    public var wifiName: String?
    /// The tunnel interface carrying traffic, or nil when there is none.
    public var tunnel: String?
    /// The interfaces present in this counter snapshot.
    public var presentInterfaces: Set<String>

    public init(
        satisfied: Bool,
        bearer: NetworkBearer,
        wifiName: String? = nil,
        tunnel: String? = nil,
        presentInterfaces: Set<String> = []
    ) {
        self.satisfied = satisfied
        self.bearer = bearer
        self.wifiName = wifiName
        self.tunnel = tunnel
        self.presentInterfaces = presentInterfaces
    }
}

/// Pure, side-effect-free tracker that turns network samples into capsule
/// notices. Feed it one sample per tick; it returns at most one notice.
///
/// Rules, in priority order:
/// 1. The first sample only records the baseline — launching the app, or
///    waking from sleep, never announces anything. A baseline taken while
///    offline leaves the bearer unknown: the first connection is then a
///    recovery, whatever bearer it uses.
/// 2. Going offline is silent (the capsule takes over on its own). Coming
///    back is `.recovered` — unless the Mac now leaves through another
///    bearer, which is announced as that bearer change instead: landing on
///    a phone hotspot after a drop matters more than "it is back".
/// 3. A bearer change while online is `.bearerChanged`.
/// 4. A tunnel that was armed (carried traffic on two consecutive ticks)
///    and then left the interface list is `.vpnDropped`. An idle VPN whose
///    interface still exists is connected; another tunnel taking over is a
///    switch. Neither is a drop.
///
/// Cooldowns suppress repeats, not state: a transition inside a cooldown is
/// recorded and stays silent, so nothing replays later.
public struct CapsuleNoticeTracker: Sendable {
    private var hasBaseline = false
    private var wasSatisfied = true
    /// The bearer the network last left through. Nil until the tracker has
    /// seen the Mac online, so starting offline never guesses.
    private var lastBearer: NetworkBearer?
    private var lastWifiName: String?
    /// The tunnel seen on the previous tick. Two ticks make a tunnel "real".
    private var candidateTunnel: String?
    private var armedTunnel: String?
    private var lastConnectionNotice: Date?
    private var lastVPNNotice: Date?

    public var connectionCooldown: TimeInterval
    public var vpnCooldown: TimeInterval

    public init(connectionCooldown: TimeInterval = 15, vpnCooldown: TimeInterval = 30) {
        self.connectionCooldown = connectionCooldown
        self.vpnCooldown = vpnCooldown
    }

    /// Forgets everything. Call after sleep or a sampling gap so the next
    /// sample is a baseline again.
    public mutating func reset() {
        self = CapsuleNoticeTracker(
            connectionCooldown: connectionCooldown, vpnCooldown: vpnCooldown)
    }

    public mutating func evaluate(
        _ sample: CapsuleNoticeSample,
        config: CapsuleNoticeConfig,
        at now: Date
    ) -> CapsuleNotice? {
        guard hasBaseline else {
            hasBaseline = true
            wasSatisfied = sample.satisfied
            if sample.satisfied { lastBearer = sample.bearer }
            lastWifiName = sample.wifiName
            candidateTunnel = sample.tunnel
            armedTunnel = nil
            return nil
        }

        // --- VPN (checked first: it never depends on being online) ---
        let vpnNotice: CapsuleNotice? = trackTunnel(
            carrying: sample.tunnel, present: sample.presentInterfaces,
            online: sample.satisfied, config: config, at: now)

        // --- Connection and bearer ---
        // While offline the last online bearer stays the baseline, so coming
        // back on the same bearer is a recovery and not also a "change".
        let cameOnline = !wasSatisfied && sample.satisfied
        // A bearer change needs a known baseline: after starting offline
        // there is nothing to change from, and coming online is a recovery.
        let bearerChanged = sample.satisfied && lastBearer != sample.bearer
        let knownBearer = lastBearer != nil
        wasSatisfied = sample.satisfied
        if sample.satisfied { lastBearer = sample.bearer }

        var connectionNotice: CapsuleNotice?
        if cameOnline || bearerChanged {
            let cooling = lastConnectionNotice.map { now.timeIntervalSince($0) < connectionCooldown } ?? false
            if !cooling {
                // A reconnect onto another bearer is that bearer change:
                // landing on a phone hotspot after a drop matters more than
                // hearing that the network is back.
                if bearerChanged, knownBearer || !cameOnline, config.bearerChanged {
                    lastConnectionNotice = now
                    connectionNotice = .bearerChanged(sample.bearer)
                } else if cameOnline, config.recovered {
                    lastConnectionNotice = now
                    connectionNotice = .recovered
                }
            }
        }

        // --- Wi-Fi name ---
        // A nil name (off Wi-Fi, no grant) never reads as a change.
        var wifiNotice: CapsuleNotice?
        if let name = sample.wifiName {
            if config.wifiRenamed, sample.satisfied, sample.bearer == .wifi,
               let last = lastWifiName, name != last {
                wifiNotice = .wifiRenamed(name)
            }
            lastWifiName = name
        }

        // One notice per tick; the rarest and most important wins.
        if let vpnNotice { return vpnNotice }
        if let connectionNotice { return connectionNotice }
        return wifiNotice
    }

    /// Arms a tunnel after it carries traffic on two consecutive ticks. Once
    /// armed, the tunnel stays "up" while its interface exists — an idle VPN
    /// is still connected — and drops only when the interface leaves the
    /// list. Going offline disarms without a notice: a VPN that ends because
    /// the network ended is not news.
    private mutating func trackTunnel(
        carrying reported: String?,
        present: Set<String>,
        online: Bool,
        config: CapsuleNoticeConfig,
        at now: Date
    ) -> CapsuleNotice? {
        guard online else {
            candidateTunnel = nil
            armedTunnel = nil
            return nil
        }
        if let armed = armedTunnel {
            if present.contains(armed) { return nil }
            // The armed tunnel left the interface list.
            armedTunnel = nil
            candidateTunnel = nil
            if let reported, present.contains(reported) {
                // Another tunnel took over in the same tick: a switch, not a drop.
                candidateTunnel = reported
                return nil
            }
            guard config.vpnDropped else { return nil }
            if let last = lastVPNNotice, now.timeIntervalSince(last) < vpnCooldown {
                return nil
            }
            lastVPNNotice = now
            return .vpnDropped
        }
        if let reported, present.contains(reported) {
            if reported == candidateTunnel {
                armedTunnel = reported
            }
            candidateTunnel = reported
        } else {
            candidateTunnel = nil
        }
        return nil
    }
}
