import Foundation

/// Connection medium shown in the Live Activity `.center` region.
public enum NetworkBearer: String, Codable, Hashable, Sendable {
    case wifi = "Wi-Fi"
    case ethernet = "Ethernet"
    case cellular5G = "5G Hotspot"
    case offline = "Offline"
    case other = "Network"

    /// True when traffic traverses a metered/personal-hotspot cellular link
    /// so the UI highlights it with `Surface.warning`.
    public var isMetered: Bool { self == .cellular5G }

    /// Pure classifier from NWPath properties so it is unit-testable without
    /// a live NWPathMonitor.
    public static func classify(
        satisfied: Bool,
        usesWifi: Bool,
        usesWired: Bool,
        usesCellular: Bool,
        isExpensive: Bool
    ) -> NetworkBearer {
        guard satisfied else { return .offline }
        if usesCellular || (usesWifi && isExpensive) { return .cellular5G }
        if usesWired { return .ethernet }
        if usesWifi { return .wifi }
        return .other
    }
}

/// Explicit VPN routing classification so the UI never displays an ambiguous
/// bare percentage (e.g. "VPN 38%" without saying split-tunnel vs. global).
public enum VpnRoutingStatus: Equatable, Sendable {
    case direct
    case split(percent: Int, interface: String)
    case full(interface: String)

    /// Threshold at or above which tunnel traffic is treated as a full VPN
    /// (allowing minor local LAN / mDNS bytes on the physical interface).
    public static let fullThresholdPercent = 95

    public static func classify(
        vpnActive: Bool,
        vpnPercent: Int,
        interface: String
    ) -> VpnRoutingStatus {
        let clamped = max(0, min(100, vpnPercent))
        guard vpnActive, clamped > 0 else { return .direct }
        let name = interface.isEmpty ? "utun" : interface
        if clamped >= fullThresholdPercent {
            return .full(interface: name)
        }
        return .split(percent: clamped, interface: name)
    }

    /// Compact pill label shown next to Wi-Fi / Ethernet. Nil when direct so
    /// the header stays uncluttered without a misleading "VPN 0%" badge.
    public var badgeText: String? {
        switch self {
        case .direct:
            return nil
        case .split(let percent, _):
            return "Split · \(percent)% VPN"
        case .full:
            return "Full VPN · 100%"
        }
    }

    /// Explicit route summary shown in the Route/Geo breakdown.
    public var detailText: String {
        switch self {
        case .direct:
            return "Direct"
        case .split(let percent, let iface):
            return "\(percent)% \(iface) · \(100 - percent)% direct"
        case .full(let iface):
            return "100% via \(iface)"
        }
    }
}

/// One proportional share slice (e.g. "Chrome", 48%) used by the four
/// switchable network lenses in the Live Activity expanded inset.
public struct NetworkShareItem: Codable, Hashable, Sendable {
    public var label: String
    public var percent: Int

    public init(label: String, percent: Int) {
        self.label = label
        self.percent = percent
    }

    /// Packs weighted counts into at most `maxNamed` top items plus an
    /// optional "Other" bucket whose percentages sum to 100.
    public static func topShares(
        from weights: [String: UInt64],
        maxNamed: Int = 2,
        otherLabel: String = "Other"
    ) -> [NetworkShareItem] {
        let positive = weights.filter { $0.value > 0 }
        let total = positive.values.reduce(0, +)
        guard total > 0 else { return [] }

        let sorted = positive.sorted { a, b in
            a.value != b.value ? a.value > b.value : a.key < b.key
        }

        var buckets: [(String, UInt64)] = Array(sorted.prefix(maxNamed))
        let rest = sorted.dropFirst(maxNamed).reduce(UInt64(0)) { $0 + $1.value }
        if rest > 0 {
            buckets.append((otherLabel, rest))
        }

        // Convert to integer percentages summing to 100 (largest-remainder
        // method so small slices never vanish into a 99% or 101% bar).
        let exact = buckets.map { Double($0.1) * 100.0 / Double(total) }
        var floors = exact.map { Int($0.rounded(.down)) }
        var remainder = 100 - floors.reduce(0, +)
        let order = exact.enumerated()
            .sorted { ($0.element - Double(floors[$0.offset])) > ($1.element - Double(floors[$1.offset])) }
            .map(\.offset)
        var i = 0
        while remainder > 0, i < order.count {
            floors[order[i]] += 1
            remainder -= 1
            i += 1
        }

        return zip(buckets, floors)
            .filter { $0.1 > 0 }
            .map { NetworkShareItem(label: $0.0.0, percent: $0.1) }
    }
}

/// Rolling latency & jitter summary for the Live Activity upper inset band.
public struct LatencyTracker: Sendable, Equatable {
    public static let defaultCapacity = 20
    public static let spikeThresholdMs = 100

    public private(set) var samples: [Int] = []
    private let capacity: Int

    public init(capacity: Int = defaultCapacity) {
        self.capacity = max(1, capacity)
    }

    public mutating func record(_ ms: Int) {
        let clamped = max(1, ms)
        samples.append(clamped)
        if samples.count > capacity {
            samples.removeFirst(samples.count - capacity)
        }
    }

    public mutating func reset() {
        samples.removeAll()
    }

    public var currentMs: Int? { samples.last }
    public var minMs: Int? { samples.min() }
    public var maxMs: Int? { samples.max() }

    /// Mean absolute difference between consecutive RTT probes.
    public var jitterMs: Int {
        guard samples.count > 1 else { return 0 }
        var sum = 0
        for i in 1..<samples.count {
            sum += abs(samples[i] - samples[i - 1])
        }
        return Int((Double(sum) / Double(samples.count - 1)).rounded())
    }

    public var isSpike: Bool {
        guard let currentMs else { return false }
        return currentMs >= Self.spikeThresholdMs
    }

    /// Compact range + jitter string: "18–31 ms · ±3".
    public var rangeSummary: String {
        guard let lo = minMs, let hi = maxMs else { return "" }
        if lo == hi { return "\(lo) ms · ±0" }
        return "\(lo)–\(hi) ms · ±\(jitterMs)"
    }
}

/// Rolling VPN vs Direct traffic share computed from `Traffic.counters()` deltas.
public struct VPNSplitTracker: Sendable, Equatable {
    public private(set) var vpnBytes: UInt64 = 0
    public private(set) var physicalBytes: UInt64 = 0
    public private(set) var activeTunnel: String?

    public init() {}

    /// Records one counter delta tick. Because tunneled traffic on macOS is
    /// counted on BOTH `utun*` and the underlying physical `en*` interface,
    /// the denominator is `max(physicalBytes, vpnBytes)` so full-tunnel traffic
    /// reports 100% rather than 50%.
    public mutating func record(previous: [InterfaceCounters], now: [InterfaceCounters]) {
        let prevMap = Dictionary(uniqueKeysWithValues: previous.map { ($0.name, $0) })
        var bestTunnel: (name: String, bytes: UInt64)?
        for cur in now {
            guard !InterfaceSpeed.hidden(cur.name), let prev = prevMap[cur.name] else { continue }
            let dIn = cur.bytesIn >= prev.bytesIn ? cur.bytesIn - prev.bytesIn : 0
            let dOut = cur.bytesOut >= prev.bytesOut ? cur.bytesOut - prev.bytesOut : 0
            let delta = dIn + dOut
            let isTunnel = cur.name.hasPrefix("utun")
                || cur.name.hasPrefix("ipsec")
                || cur.name.hasPrefix("ppp")
            if isTunnel {
                vpnBytes += delta
                if delta > 0, (bestTunnel == nil || delta > bestTunnel!.bytes) {
                    bestTunnel = (cur.name, delta)
                }
            } else {
                physicalBytes += delta
            }
        }
        // A tunnel that is no longer in the interface list has hung up.
        // Without this the name stuck for the rest of the session, and no
        // "VPN disconnected" could ever fire outside unit tests.
        if let tunnel = activeTunnel, !now.contains(where: { $0.name == tunnel }) {
            activeTunnel = nil
        }
        if let bestTunnel {
            activeTunnel = bestTunnel.name
        }
    }

    public mutating func reset() {
        vpnBytes = 0
        physicalBytes = 0
    }

    public var vpnPercent: Int {
        let denom = max(physicalBytes, vpnBytes)
        guard denom > 0 else { return 0 }
        let ratio = min(1.0, Double(vpnBytes) / Double(denom))
        return Int((ratio * 100.0).rounded())
    }
}

/// Parsed snapshot from one `nettop -L 1 -n -x -J bytes_in,bytes_out` sample.
public struct NettopSnapshot: Sendable, Equatable {
    public var appBytes: [String: UInt64]
    public var protocolBytes: [String: UInt64]
    public var remoteIPBytes: [String: UInt64]
    public var activeConnections: Int

    public init(
        appBytes: [String: UInt64] = [:],
        protocolBytes: [String: UInt64] = [:],
        remoteIPBytes: [String: UInt64] = [:],
        activeConnections: Int = 0
    ) {
        self.appBytes = appBytes
        self.protocolBytes = protocolBytes
        self.remoteIPBytes = remoteIPBytes
        self.activeConnections = activeConnections
    }
}

/// Single-pass parser for `nettop -L 1 -n -x -J bytes_in,bytes_out`.
public enum NettopParser {
    public static func parse(_ output: String) -> NettopSnapshot {
        var appBytes: [String: UInt64] = [:]
        var protocolBytes: [String: UInt64] = [:]
        var remoteIPBytes: [String: UInt64] = [:]
        var activeConnections = 0

        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix(",") { continue }

            let cols = line.split(separator: ",", omittingEmptySubsequences: false)
            guard cols.count >= 3 else { continue }
            let key = String(cols[0])
            let bytesIn = UInt64(cols[1]) ?? 0
            let bytesOut = UInt64(cols[2]) ?? 0
            let total = bytesIn &+ bytesOut

            if isSocketLine(key) {
                guard let parsed = parseSocket(key) else { continue }
                if !isLocalOrWildcard(parsed.remoteIP) {
                    activeConnections += 1
                    if total > 0 {
                        remoteIPBytes[parsed.remoteIP, default: 0] &+= total
                    }
                }
                if total > 0 {
                    let proto = classifyProtocol(transport: parsed.transport, port: parsed.remotePort)
                    protocolBytes[proto, default: 0] &+= total
                }
            } else {
                // Process summary row: "<ProcessName>.<PID>"
                let app = normalizedAppName(from: key)
                if total > 0 {
                    appBytes[app, default: 0] &+= total
                }
            }
        }

        return NettopSnapshot(
            appBytes: appBytes,
            protocolBytes: protocolBytes,
            remoteIPBytes: remoteIPBytes,
            activeConnections: activeConnections
        )
    }

    /// Maps process names like `Google Chrome Helper.1234` → `Chrome`,
    /// `com.apple.WebKit.Networking.456` → `Safari`, `Xcode.789` → `Xcode`.
    public static func normalizedAppName(from processKey: String) -> String {
        // Strip trailing ".<pid>"
        let base: Substring
        if let dot = processKey.lastIndex(of: "."),
           processKey[processKey.index(after: dot)...].allSatisfy(\.isNumber) {
            base = processKey[..<dot]
        } else {
            base = Substring(processKey)
        }
        let name = String(base)
        let lower = name.lowercased()
        if lower.contains("chrome") { return "Chrome" }
        if lower.contains("webkit") || lower.contains("safari") { return "Safari" }
        if lower.contains("firefox") { return "Firefox" }
        if lower.contains("arc") && lower.contains("helper") { return "Arc" }
        if lower.contains("code helper") || lower == "electron" { return "VS Code" }
        if lower.contains("slack") { return "Slack" }
        if lower.contains("telegram") { return "Telegram" }
        if lower.contains("clash") || lower.contains("mihomo") { return "Mihomo" }
        if lower.contains("surge") { return "Surge" }
        if lower.contains("tailscale") { return "Tailscale" }
        if lower.hasPrefix("nsurlsessiond") || lower.hasPrefix("cloudd") { return "iCloud" }
        return name
    }

    /// Classifies transport + remote port into readable protocol buckets.
    public static func classifyProtocol(transport: String, port: Int?) -> String {
        let isUDP = transport.hasPrefix("udp")
        let isTCP = transport.hasPrefix("tcp")
        switch port {
        case 443 where isUDP:
            return "QUIC / H3"
        case 443 where isTCP, 8443 where isTCP:
            return "TLS / H2"
        case 53, 853, 5353:
            return "DNS"
        case 80 where isTCP:
            return "HTTP"
        case 22 where isTCP:
            return "SSH"
        default:
            return "Other"
        }
    }

    /// Extracts a registrable display domain (e.g. `api.github.com` → `github.com`,
    /// `ec2-1-2-3-4.compute.amazonaws.com` → `amazonaws.com`).
    public static func registrableDomain(from hostname: String) -> String? {
        let trimmed = hostname.trimmingCharacters(in: CharacterSet(charactersIn: ". \t\n")).lowercased()
        guard !trimmed.isEmpty, trimmed.contains(".") else { return nil }
        // Reject raw IP addresses returned when PTR lookup fails.
        if trimmed.allSatisfy({ $0.isNumber || $0 == "." || $0 == ":" }) { return nil }
        let parts = trimmed.split(separator: ".")
        guard parts.count >= 2 else { return trimmed }
        let lastTwo = parts.suffix(2).joined(separator: ".")
        // Handle common 2-level public suffixes like `.co.uk`, `.com.cn`, `.com.hk`.
        let secondLevel: Set<String> = ["co.uk", "com.cn", "com.hk", "co.jp", "com.tw", "com.au", "org.uk"]
        if parts.count >= 3, secondLevel.contains(lastTwo) {
            return parts.suffix(3).joined(separator: ".")
        }
        return lastTwo
    }

    /// True for loopback, link-local, RFC1918 private, or wildcard addresses
    /// (also treats RFC2544 `198.18.0.0/15` proxy fake-IPs as non-public for GeoIP).
    public static func isPrivateOrFakeIP(_ ip: String) -> Bool {
        if isLocalOrWildcard(ip) { return true }
        if ip.hasPrefix("10.") || ip.hasPrefix("192.168.") { return true }
        if ip.hasPrefix("198.18.") || ip.hasPrefix("198.19.") { return true }
        if ip.hasPrefix("172.") {
            let parts = ip.split(separator: ".")
            if parts.count >= 2, let second = Int(parts[1]), (16...31).contains(second) {
                return true
            }
        }
        if ip.hasPrefix("fc") || ip.hasPrefix("fd") { return true }
        return false
    }

    private static func isSocketLine(_ key: String) -> Bool {
        key.hasPrefix("tcp4 ") || key.hasPrefix("tcp6 ")
            || key.hasPrefix("udp4 ") || key.hasPrefix("udp6 ")
    }

    private struct ParsedSocket {
        var transport: String
        var remoteIP: String
        var remotePort: Int?
    }

    private static func parseSocket(_ key: String) -> ParsedSocket? {
        guard let sp = key.firstIndex(of: " ") else { return nil }
        let transport = String(key[..<sp])
        let rest = key[key.index(after: sp)...]
        guard let arrow = rest.range(of: "<->") else { return nil }
        let remote = String(rest[arrow.upperBound...])
        if remote.isEmpty || remote == "*:*" || remote == "*.*" {
            return ParsedSocket(transport: transport, remoteIP: "*", remotePort: nil)
        }
        if transport.hasSuffix("6") {
            // IPv6 in nettop uses "." before the port: "2606:4700::1.443"
            if let dot = remote.lastIndex(of: ".") {
                let ip = String(remote[..<dot])
                let port = Int(remote[remote.index(after: dot)...])
                return ParsedSocket(transport: transport, remoteIP: ip, remotePort: port)
            }
            return ParsedSocket(transport: transport, remoteIP: remote, remotePort: nil)
        } else {
            if let colon = remote.lastIndex(of: ":") {
                let ip = String(remote[..<colon])
                let port = Int(remote[remote.index(after: colon)...])
                return ParsedSocket(transport: transport, remoteIP: ip, remotePort: port)
            }
            return ParsedSocket(transport: transport, remoteIP: remote, remotePort: nil)
        }
    }

    private static func isLocalOrWildcard(_ ip: String) -> Bool {
        ip.isEmpty || ip == "*" || ip == "0.0.0.0" || ip == "::"
            || ip == "::1" || ip.hasPrefix("127.") || ip.hasPrefix("fe80:")
    }
}

/// Accumulates session deltas from consecutive `NettopSnapshot`s so traffic
/// shares reflect the current session (and cleanly zero on Reset!).
public struct NettopSessionTracker: Sendable, Equatable {
    private var previous: NettopSnapshot?
    public private(set) var sessionAppBytes: [String: UInt64] = [:]
    public private(set) var sessionProtocolBytes: [String: UInt64] = [:]
    public private(set) var sessionRemoteIPBytes: [String: UInt64] = [:]
    public private(set) var activeConnections: Int = 0

    public init() {}

    public mutating func ingest(_ current: NettopSnapshot) {
        activeConnections = current.activeConnections
        defer { previous = current }
        guard let prev = previous else {
            // Seed with the first snapshot's existing breakdown only if no
            // session deltas exist yet? No: keep session accurate by taking
            // deltas from tick 2 onwards; on tick 1 anchor baseline cleanly.
            return
        }
        accumulateDelta(from: prev.appBytes, to: current.appBytes, into: &sessionAppBytes)
        accumulateDelta(from: prev.protocolBytes, to: current.protocolBytes, into: &sessionProtocolBytes)
        accumulateDelta(from: prev.remoteIPBytes, to: current.remoteIPBytes, into: &sessionRemoteIPBytes)
    }

    public mutating func reset() {
        sessionAppBytes.removeAll()
        sessionProtocolBytes.removeAll()
        sessionRemoteIPBytes.removeAll()
        // Keep `previous` anchored so the next tick computes a clean delta from now.
    }

    public var appShares: [NetworkShareItem] {
        NetworkShareItem.topShares(from: sessionAppBytes, maxNamed: 2)
    }

    public var protocolShares: [NetworkShareItem] {
        NetworkShareItem.topShares(from: sessionProtocolBytes, maxNamed: 2)
    }

    public func domainShares(ipToDomain: [String: String]) -> [NetworkShareItem] {
        var weights: [String: UInt64] = [:]
        for (ip, bytes) in sessionRemoteIPBytes {
            guard bytes > 0, let domain = ipToDomain[ip] else { continue }
            weights[domain, default: 0] &+= bytes
        }
        return NetworkShareItem.topShares(from: weights, maxNamed: 2)
    }

    public func regionShares(ipToCountry: [String: String]) -> [NetworkShareItem] {
        var weights: [String: UInt64] = [:]
        for (ip, bytes) in sessionRemoteIPBytes {
            guard bytes > 0, let code = ipToCountry[ip] else { continue }
            weights[code, default: 0] &+= bytes
        }
        return NetworkShareItem.topShares(from: weights, maxNamed: 2, otherLabel: "Other")
    }

    private func accumulateDelta(
        from prev: [String: UInt64],
        to cur: [String: UInt64],
        into target: inout [String: UInt64]
    ) {
        for (k, curVal) in cur {
            let prevVal = prev[k] ?? 0
            let delta = curVal >= prevVal ? curVal - prevVal : curVal
            if delta > 0 {
                target[k, default: 0] &+= delta
            }
        }
    }
}
