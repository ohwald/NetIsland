import Foundation
import Darwin

/// Cumulative byte counters for one interface, from the kernel's route table.
public struct InterfaceCounters: Sendable, Equatable {
    public var name: String
    public var bytesIn: UInt64
    public var bytesOut: UInt64

    public init(name: String, bytesIn: UInt64, bytesOut: UInt64) {
        self.name = name
        self.bytesIn = bytesIn
        self.bytesOut = bytesOut
    }
}

/// Per-second throughput for one interface, computed from two counter snapshots.
public struct InterfaceSpeed: Sendable, Equatable {
    public var name: String
    public var bytesInPerSecond: Double
    public var bytesOutPerSecond: Double

    public init(name: String, bytesInPerSecond: Double, bytesOutPerSecond: Double) {
        self.name = name
        self.bytesInPerSecond = bytesInPerSecond
        self.bytesOutPerSecond = bytesOutPerSecond
    }

    /// Interfaces that never carry user traffic: loopback, AirDrop links.
    /// VPN tunnels (utun, ipsec, ppp) are *not* hidden — they carry user traffic.
    public static func hidden(_ name: String) -> Bool {
        name.hasPrefix("lo") || name.hasPrefix("awdl") || name.hasPrefix("llw")
    }

    public var isVPN: Bool {
        name.hasPrefix("utun") || name.hasPrefix("ipsec") || name.hasPrefix("ppp")
            || name.hasPrefix("tun") || name.hasPrefix("tap")
    }

    public var totalPerSecond: Double { bytesInPerSecond + bytesOutPerSecond }
}

/// Reads per-interface byte counters via the Darwin route sysctl
/// `sysctl(CTL_NET, PF_ROUTE, 0, AF_UNSPEC, NET_RT_IFLIST2, 0)` and turns
/// two snapshots into speeds.
///
/// Why not `getifaddrs`: its `if_data` holds only 32-bit counters on macOS and
/// overflows within hours at gigabit speeds; `NET_RT_IFLIST2` carries
/// `if_data64` (docs/research/platform.md).
public enum Traffic {
    /// The if_msghdr2 message type in the route table (net/route.h RTM_IFINFO2).
    static let rtmIfInfo2: UInt8 = 0x12
    /// Offsets inside `if_msghdr2` (arm64, from the macOS SDK's net/if.h and
    /// net/if_mib.h; verified against `netstat -I en0 -b` byte-for-byte):
    /// msglen u16 @0, version u8 @2, type u8 @3, ifm_addrs int @4,
    /// ifm_flags int @8, ifm_index u16 @12; if_data64 @32 holds
    /// ifi_ibytes u64 @+64 and ifi_obytes u64 @+72.
    static let indexOffset = 12
    static let inOffset = 32 + 64
    static let outOffset = 32 + 72

    /// One snapshot of every named interface's cumulative counters.
    /// Loopback and Apple-internal links are left out.
    public static func counters() -> [InterfaceCounters] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, AF_UNSPEC, NET_RT_IFLIST2, 0]
        var length = 0
        guard sysctl(&mib, 6, nil, &length, nil, 0) == 0, length > 0 else { return [] }
        var buffer = [UInt8](repeating: 0, count: length)
        guard sysctl(&mib, 6, &buffer, &length, nil, 0) == 0 else { return [] }

        var result: [InterfaceCounters] = []
        buffer.withUnsafeBytes { raw in
            var offset = 0
            let end = length
            while offset + 4 <= end {
                let msglen = Int(raw.loadUnaligned(fromByteOffset: offset, as: UInt16.self))
                // Short, non-interface messages (addresses, routes) are legal
                // in the stream — skip them. An undecodable length ends the walk.
                guard msglen >= 4, offset + msglen <= end else { break }
                let type = raw.loadUnaligned(fromByteOffset: offset + 3, as: UInt8.self)
                // Counter reads extend through outOffset + 8: a truncated
                // record must not be parsed.
                if type == rtmIfInfo2, msglen >= outOffset + 8 {
                    let index = Int(raw.loadUnaligned(fromByteOffset: offset + indexOffset, as: UInt16.self))
                    let bytesIn = raw.loadUnaligned(fromByteOffset: offset + inOffset, as: UInt64.self)
                    let bytesOut = raw.loadUnaligned(fromByteOffset: offset + outOffset, as: UInt64.self)
                    if let name = interfaceName(index), !InterfaceSpeed.hidden(name) {
                        result.append(InterfaceCounters(name: name, bytesIn: bytesIn, bytesOut: bytesOut))
                    }
                }
                offset += msglen
            }
        }
        return result
    }

    /// `if_indextoname` into a fixed buffer; nil when the index has no name.
    static func interfaceName(_ index: Int) -> String? {
        let index = UInt32(index)
        var name = [CChar](repeating: 0, count: Int(IFNAMSIZ))
        guard if_indextoname(index, &name) != nil else { return nil }
        return String(decoding: name.prefix(while: { $0 != 0 }).map { UInt8(max(0, $0)) }, as: UTF8.self)
    }

    /// Per-second speeds from two snapshots. Interfaces missing from either
    /// side (new, gone, or counter reset) produce no sample; a counter that
    /// moved backwards clamps to zero instead of reporting negative speed.
    public static func speeds(from previous: [InterfaceCounters],
                              to now: [InterfaceCounters],
                              elapsed: TimeInterval) -> [InterfaceSpeed] {
        guard elapsed > 0 else { return [] }
        let before = Dictionary(uniqueKeysWithValues: previous.map { ($0.name, $0) })
        var result: [InterfaceSpeed] = []
        for after in now {
            guard let old = before[after.name] else { continue }
            let inDelta = delta(from: old.bytesIn, to: after.bytesIn)
            let outDelta = delta(from: old.bytesOut, to: after.bytesOut)
            result.append(InterfaceSpeed(
                name: after.name,
                bytesInPerSecond: Double(inDelta) / elapsed,
                bytesOutPerSecond: Double(outDelta) / elapsed
            ))
        }
        return result
    }

    /// Unsigned wrap-safe difference; a reset counter reads as no traffic.
    static func delta(from old: UInt64, to new: UInt64) -> UInt64 {
        new >= old ? new - old : 0
    }

    /// The interface to show. VPN traffic is encapsulated, so the physical NIC
    /// underneath double-counts it and can otherwise beat the tunnel in raw
    /// bytes — a moving tunnel is preferred when it is the real channel.
    /// But macOS keeps several utun interfaces alive (system services) and
    /// their 1 KiB counter batches can exceed the traffic floor while the
    /// physical NIC carries 10-40x more real traffic, so a tunnel must also
    /// reach a fraction of the busiest interface's rate before it wins.
    /// Without a qualifying tunnel, the busiest non-hidden interface wins.
    /// nil when the list is empty.
    public static func active(in speeds: [InterfaceSpeed]) -> InterfaceSpeed? {
        let visible = speeds.filter { !InterfaceSpeed.hidden($0.name) }
        guard let busiest = visible.max(by: { $0.totalPerSecond < $1.totalPerSecond }) else {
            return nil
        }
        let movingTunnels = visible.filter { $0.isVPN && $0.totalPerSecond > tunnelTrafficFloor }
        guard let tunnel = movingTunnels.max(by: { $0.totalPerSecond < $1.totalPerSecond }) else {
            return busiest
        }
        return tunnel.totalPerSecond >= busiest.totalPerSecond * tunnelDominance
            ? tunnel : busiest
    }

    /// Above this the tunnel counts as "carrying traffic" (1 KB/s).
    static let tunnelTrafficFloor: Double = 1024

    /// A moving tunnel must reach this fraction of the busiest interface to
    /// win over it: background utun heartbeats fall below, while a real VPN
    /// session (encapsulated on both interfaces) sits well above.
    static let tunnelDominance: Double = 0.5

    /// Below this combined speed the flanks dim their digits (idle).
    public static let idleFloor: Double = 1024

    /// Interface IP addresses via `getifaddrs`: name → ip strings
    /// (IPv4 first, then IPv6). Link-layer entries are skipped.
    public static func addresses() -> [String: [String]] {
        var result: [String: [String]] = [:]
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return result }
        defer { freeifaddrs(pointer) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            defer { cursor = entry.pointee.ifa_next }
            guard let address = entry.pointee.ifa_addr,
                  let nameBytes = entry.pointee.ifa_name else { continue }
            let name = String(cString: nameBytes)
            let family = address.pointee.sa_family
            guard family == UInt8(AF_INET) || family == UInt8(AF_INET6) else { continue }
            if let ip = Self.string(from: address, family: family) {
                result[name, default: []].append(ip)
            }
        }
        return result.mapValues { values in
            // IPv4 before IPv6, each sorted for stable display.
            values.sorted { ($0.contains(":") ? 1 : 0, $0) < ($1.contains(":") ? 1 : 0, $1) }
        }
    }

    /// inet_ntop over typed sockaddr casts; nil for anything malformed.
    static func string(from address: UnsafeMutablePointer<sockaddr>, family: UInt8) -> String? {
        var host = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        let raw = UnsafeMutableRawPointer(address)
        let ok: Bool
        if family == UInt8(AF_INET) {
            let sin = raw.assumingMemoryBound(to: sockaddr_in.self)
            ok = withUnsafeBytes(of: sin.pointee.sin_addr) { buffer in
                inet_ntop(AF_INET, buffer.baseAddress, &host, socklen_t(INET6_ADDRSTRLEN)) != nil
            }
        } else {
            let sin6 = raw.assumingMemoryBound(to: sockaddr_in6.self)
            ok = withUnsafeBytes(of: sin6.pointee.sin6_addr) { buffer in
                inet_ntop(AF_INET6, buffer.baseAddress, &host, socklen_t(INET6_ADDRSTRLEN)) != nil
            }
        }
        guard ok else { return nil }
        return String(decoding: host.prefix(while: { $0 != 0 }).map { UInt8(max(0, $0)) }, as: UTF8.self)
    }
}
