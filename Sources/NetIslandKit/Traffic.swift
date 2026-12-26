import Foundation
import Darwin
import IOKit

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

extension Traffic {
    /// Sum across non-hidden interfaces (default flank source) without
    /// double-counting an active VPN session: when a qualifying tunnel is
    /// present (same dominance rules as `active`), the physical NICs are
    /// excluded so the encapsulated copy is not added on top of the tunnel.
    public static func total(in speeds: [InterfaceSpeed]) -> InterfaceSpeed? {
        let counted = countedForTotal(in: speeds)
        guard !counted.isEmpty else { return nil }
        return InterfaceSpeed(
            name: "all",
            bytesInPerSecond: counted.reduce(0) { $0 + $1.bytesInPerSecond },
            bytesOutPerSecond: counted.reduce(0) { $0 + $1.bytesOutPerSecond })
    }

    /// Interfaces that contribute to a non-double-counting total: VPN
    /// interfaces only while a qualifying tunnel is active.
    public static func countedForTotal(in speeds: [InterfaceSpeed]) -> [InterfaceSpeed] {
        let visible = speeds.filter { !InterfaceSpeed.hidden($0.name) }
        guard hasQualifyingTunnel(in: visible) else { return visible }
        return visible.filter(\.isVPN)
    }

    /// Names of the interfaces currently counted toward the total, for the
    /// cumulative counters in the model.
    public static func countedNames(in speeds: [InterfaceSpeed]) -> Set<String> {
        Set(countedForTotal(in: speeds).map(\.name))
    }

    /// True when a moving tunnel carries at least `tunnelDominance` of the
    /// busiest interface's traffic — a real VPN session, not a heartbeat.
    public static func hasQualifyingTunnel(in speeds: [InterfaceSpeed]) -> Bool {
        guard let busiest = speeds.max(by: { $0.totalPerSecond < $1.totalPerSecond }) else {
            return false
        }
        let movingTunnels = speeds.filter { $0.isVPN && $0.totalPerSecond > tunnelTrafficFloor }
        guard let tunnel = movingTunnels.max(by: { $0.totalPerSecond < $1.totalPerSecond }) else {
            return false
        }
        return tunnel.totalPerSecond >= busiest.totalPerSecond * tunnelDominance
    }
}

/// Reads per-interface byte counters via the Darwin route sysctl
/// `sysctl(CTL_NET, PF_ROUTE, 0, AF_UNSPEC, NET_RT_IFLIST2, 0)` and turns
/// two snapshots into speeds.
///
/// Why not `getifaddrs`: its `if_data` holds only 32-bit counters on macOS and
/// overflows within hours at gigabit speeds; `NET_RT_IFLIST2` carries
/// `if_data64`.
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
                    if let name = interfaceName(in: raw, messageAt: offset, length: msglen, index: index),
                       !InterfaceSpeed.hidden(name) {
                        result.append(InterfaceCounters(name: name, bytesIn: bytesIn, bytesOut: bytesOut))
                    }
                }
                offset += msglen
            }
        }
        return result
    }

    /// The interface's name, read from the link address that follows each
    /// `if_msghdr2` in the sysctl buffer we already have. `if_indextoname`
    /// walks the whole interface list again on every call, which cost one
    /// syscall per interface per second; it stays only as the fallback for a
    /// message that carries no link address.
    static func interfaceName(in raw: UnsafeRawBufferPointer, messageAt offset: Int, length: Int,
                              index: Int) -> String? {
        // ifm_addrs is a bitmask of the addresses that follow the header,
        // in `rt_sockaddr` slot order; RTAX_IFP is the interface's own link
        // address, which holds the name.
        var slots = Int32(raw.loadUnaligned(fromByteOffset: offset + 4, as: Int32.self))
        var cursor = offset + roundUp(MemoryLayout<if_msghdr2>.size)
        let end = offset + length
        var slot = 0
        while slots != 0, cursor + MemoryLayout<sockaddr_dl>.size <= end {
            if slots & 1 != 0 {
                let saLen = Int(raw.loadUnaligned(fromByteOffset: cursor, as: UInt8.self))
                if slot == RTAX_IFP {
                    let family = Int32(raw.loadUnaligned(fromByteOffset: cursor + 1, as: UInt8.self))
                    guard family == AF_LINK else { break }
                    let link = raw.loadUnaligned(fromByteOffset: cursor, as: sockaddr_dl.self)
                    let start = cursor + MemoryLayout<sockaddr_dl>.offset(of: \.sdl_data)! // grid: ok MemoryLayout key path, not a view offset
                    let nameLength = Int(link.sdl_nlen)
                    guard start + nameLength <= end, nameLength > 0 else { break }
                    return String(decoding: raw[start..<(start + nameLength)], as: UTF8.self)
                }
                cursor += roundUp(saLen)
            }
            slots >>= 1
            slot += 1
        }
        return interfaceName(index)
    }

    /// Rounds a sockaddr length up to the route socket's 4-byte alignment
    /// (the kernel's ROUNDUP macro, net/route.h).
    static func roundUp(_ length: Int) -> Int {
        length > 0 ? (1 + ((length - 1) | (MemoryLayout<UInt32>.size - 1))) : MemoryLayout<UInt32>.size
    }

    /// `if_indextoname` into a fixed buffer; nil when the index has no name.
    static func interfaceName(_ index: Int) -> String? {
        let index = UInt32(index)
        var name = [CChar](repeating: 0, count: Int(IFNAMSIZ))
        guard if_indextoname(index, &name) != nil else { return nil }
        return String(decoding: name.prefix(while: { $0 != 0 }).map { UInt8(max(0, $0)) }, as: UTF8.self)
    }

    /// True when two samples are too far apart, or unordered, to form a
    /// rate. Sleep, a fullscreen pause, and a stalled timer all land here:
    /// dividing the counter delta by the whole gap would publish a skewed
    /// speed. The ceiling is two cadences plus one second, so a 1 s timer
    /// with ordinary jitter still counts as a live sample.
    public static func isSampleGap(_ elapsed: TimeInterval,
                                   interval: TimeInterval) -> Bool {
        let cadence = max(interval, 1)
        return elapsed <= 0 || elapsed > cadence * 2 + 1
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

    /// Six octets as lowercase colon-separated hex; nil for any other length.
    static func formatMAC(_ bytes: [UInt8]) -> String? {
        guard bytes.count == 6 else { return nil }
        return bytes.map { String(format: "%02x", $0) }.joined(separator: ":")
    }

    /// Hardware (link-layer) address of every interface, from IOKit's
    /// `IOEthernetInterface` registry. This is the stable device address
    /// that `networksetup -getmacaddress` reports — not `getifaddrs`' AF_LINK
    /// placeholder (`02:00:00:00:00:00`) and not the current private Wi-Fi
    /// address from `ifconfig`. No permission prompt, no shell.
    public static func hardwareMACs() -> [String: String] {
        var result: [String: String] = [:]
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault,
                                           IOServiceMatching("IOEthernetInterface"),
                                           &iterator) == KERN_SUCCESS else { return result }
        defer { IOObjectRelease(iterator) }
        while true {
            let service = IOIteratorNext(iterator)
            guard service != 0 else { break }
            defer { IOObjectRelease(service) }
            guard let bsdRef = IORegistryEntryCreateCFProperty(service, "BSD Name" as CFString,
                                                               kCFAllocatorDefault, 0),
                  let bsd = bsdRef.takeRetainedValue() as? String else { continue }
            var parent: io_object_t = 0
            guard IORegistryEntryGetParentEntry(service, kIOServicePlane, &parent) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(parent) }
            guard let macRef = IORegistryEntryCreateCFProperty(parent, "IOMACAddress" as CFString,
                                                               kCFAllocatorDefault, 0),
                  let data = macRef.takeRetainedValue() as? Data,
                  let formatted = formatMAC([UInt8](data)) else { continue }
            result[bsd] = formatted
        }
        return result
    }

    /// First global-unicast IPv6 address across the interfaces, if any.
    /// Link-local (`fe80`), unique-local (`fc`/`fd`) and loopback (`::1`)
    /// are not public and must not be shown.
    public static func publicIPv6(in addresses: [String: [String]]) -> String? {
        for name in addresses.keys.sorted() {
            for ip in addresses[name] ?? [] where ip.contains(":") {
                let lower = ip.lowercased()
                if lower.hasPrefix("fe80") || lower.hasPrefix("fc") || lower.hasPrefix("fd")
                    || lower == "::1" { continue }
                return ip
            }
        }
        return nil
    }

    /// Pure result of one 1 Hz traffic counter sample, ready to publish on the
    /// UI model. Keeping aggregation in Kit makes it unit-testable without
    /// launching the app.
    public struct Tick: Sendable, Equatable {
        /// Stable name-sorted list of up to 8 interfaces that have moved bytes.
        public var interfaces: [InterfaceSpeed]
        /// Updated set of ever-active interface names.
        public var everActive: Set<String>
        /// Top two non-hidden interfaces by current speed (for split flanks).
        public var flankRows: [InterfaceSpeed]
        /// VPN-aware raw cumulative totals across counted interfaces.
        public var rawTotalsIn: Double
        public var rawTotalsOut: Double
        /// Busiest tunnel-aware interface (nil when all interfaces are idle).
        public var active: InterfaceSpeed?
        /// Headline speed for the chosen mode (`followActive` vs total).
        public var headline: InterfaceSpeed?
        /// Sum of positive per-interface byte deltas across counted
        /// interfaces this tick. Counter wraps and reboots never subtract;
        /// VPN-tunnel dedup matches `countedForTotal`.
        public var deltaIn: Double
        public var deltaOut: Double
    }

    /// Computes one tick's stable row list, VPN-aware totals, split flanks,
    /// and headline from two counter snapshots.
    public static func tick(
        previous: [InterfaceCounters],
        now: [InterfaceCounters],
        elapsed: TimeInterval,
        everActive previousActive: Set<String>,
        followActive: Bool,
        rowCap: Int = 8
    ) -> Tick {
        let speeds = Self.speeds(from: previous, to: now, elapsed: elapsed)
        var everActive = previousActive
        for speed in speeds where !InterfaceSpeed.hidden(speed.name) && speed.totalPerSecond > 0 {
            everActive.insert(speed.name)
        }
        var rows: [InterfaceSpeed] = []
        rows.reserveCapacity(min(everActive.count, rowCap))
        for name in everActive.sorted() {
            let speed = speeds.first { $0.name == name }
                ?? InterfaceSpeed(name: name, bytesInPerSecond: 0, bytesOutPerSecond: 0)
            rows.append(speed)
        }
        let interfaces = Array(rows.prefix(rowCap))
        let countedNames = Self.countedNames(in: speeds)
        let rawTotalsIn = Double(now.filter { countedNames.contains($0.name) }.reduce(0) { $0 + $1.bytesIn })
        let rawTotalsOut = Double(now.filter { countedNames.contains($0.name) }.reduce(0) { $0 + $1.bytesOut })
        var deltaIn = 0.0
        var deltaOut = 0.0
        for current in now where countedNames.contains(current.name) {
            // Only the growth since the last snapshot counts; a reboot or
            // counter reset (now < previous) reads as zero, never negative.
            if let before = previous.first(where: { $0.name == current.name }) {
                if current.bytesIn > before.bytesIn {
                    deltaIn += Double(current.bytesIn - before.bytesIn)
                }
                if current.bytesOut > before.bytesOut {
                    deltaOut += Double(current.bytesOut - before.bytesOut)
                }
            }
        }
        let flankRows = Array(speeds
            .filter { !InterfaceSpeed.hidden($0.name) }
            .sorted { a, b in
                a.totalPerSecond != b.totalPerSecond
                    ? a.totalPerSecond > b.totalPerSecond
                    : a.name < b.name
            }
            .prefix(2))
        let active = Self.active(in: speeds)
        let headline: InterfaceSpeed?
        if let active {
            headline = followActive ? active : (Self.total(in: speeds) ?? active)
        } else {
            headline = nil
        }
        return Tick(
            interfaces: interfaces,
            everActive: everActive,
            flankRows: flankRows,
            rawTotalsIn: rawTotalsIn,
            rawTotalsOut: rawTotalsOut,
            active: active,
            headline: headline,
            deltaIn: deltaIn,
            deltaOut: deltaOut
        )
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
