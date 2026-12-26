import Darwin
import Foundation
import Network
import os
import NetIslandKit
/// Snapshot of background network telemetry delivered from
/// `NetworkTelemetrySampler` to `@MainActor` `IslandModel`.
struct NetworkTelemetry: Sendable, Equatable {
    var activeConnections: Int = 0
    var latencyMs: Int?
    var latencyRange: String = ""
    var latencySpike: Bool = false
    var appShares: [NetworkShareItem] = []
    var protocolShares: [NetworkShareItem] = []
    var domainShares: [NetworkShareItem] = []
    var regionShares: [NetworkShareItem] = []
}

#if !APP_STORE
/// Developer ID direct-distribution background collector:
/// - Runs `/usr/bin/nettop -L 1 -n -x -J bytes_in,bytes_out` off the main
///   thread (~50 ms every 5 s) for active connections, per-app traffic,
///   protocol share (QUIC/TLS/DNS), and remote peer IPs.
/// - Measures live TCP handshake RTT (1.1.1.1:443, fallback 223.5.5.5:443)
///   for latency & jitter.
/// - Lazily caches reverse-DNS domains (`getnameinfo`) and remote IP country
///   codes (`ipwho.is/<ip>`) for the busiest public peer IPs (at most 4 new
///   IPs per cycle so network overhead stays negligible).
actor NetworkTelemetrySampler {
    private var loopTask: Task<Void, Never>?
    private var session = NettopSessionTracker()
    private var latency = LatencyTracker()
    private var ipToDomain: [String: String] = [:]
    private var ipToCountry: [String: String] = [:]
    private var failedLookups: Set<String> = []
    private var onUpdate: (@Sendable (NetworkTelemetry) -> Void)?

    /// Starts the 5-second background polling loop. Idempotent.
    func start(onUpdate: @escaping @Sendable (NetworkTelemetry) -> Void) {
        self.onUpdate = onUpdate
        guard loopTask == nil else { return }
        loopTask = Task.detached(priority: .utility) { [weak self] in
            // Seed baseline immediately so the first 5 s tick yields deltas.
            await self?.tick()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                if Task.isCancelled { break }
                await self?.tick()
            }
        }
    }

    /// Pauses background sampling (used in fullscreen and on quit).
    func stop() {
        loopTask?.cancel()
        loopTask = nil
    }

    /// Zeroes session accumulators (called when the user confirms Reset).
    func resetSession() {
        session.reset()
        latency.reset()
        emit()
    }

    private func tick() async {
        // 1. Socket & per-app counters from nettop (~50 ms).
        if let raw = Self.runNettop() {
            let snap = NettopParser.parse(raw)
            session.ingest(snap)
        }

        // 2. Live RTT probe (non-blocking TCP connect, 2 s timeout).
        if let rtt = await Self.probeLatencyMs() {
            latency.record(rtt)
        }

        // 3. Lazy reverse-DNS + GeoIP for top public remote IPs (capped).
        await resolveTopRemoteIPs(limit: 4)

        emit()
    }

    private func emit() {
        let telemetry = NetworkTelemetry(
            activeConnections: session.activeConnections,
            latencyMs: latency.currentMs,
            latencyRange: latency.rangeSummary,
            latencySpike: latency.isSpike,
            appShares: session.appShares,
            protocolShares: session.protocolShares,
            domainShares: session.domainShares(ipToDomain: ipToDomain),
            regionShares: session.regionShares(ipToCountry: ipToCountry)
        )
        onUpdate?(telemetry)
    }

    private func resolveTopRemoteIPs(limit: Int) async {
        let candidates = session.sessionRemoteIPBytes
            .filter { $0.value > 0 && !NettopParser.isPrivateOrFakeIP($0.key) }
            .sorted { $0.value > $1.value }
            .map(\.key)

        var resolved = 0
        for ip in candidates where resolved < limit {
            let needDomain = ipToDomain[ip] == nil
            let needGeo = ipToCountry[ip] == nil
            guard (needDomain || needGeo), !failedLookups.contains(ip) else { continue }
            resolved += 1

            if needDomain {
                if let host = Self.reverseDNS(ip),
                   let domain = NettopParser.registrableDomain(from: host) {
                    ipToDomain[ip] = domain
                }
            }
            if needGeo {
                if let cc = await Self.fetchCountryCode(for: ip) {
                    ipToCountry[ip] = cc
                } else {
                    failedLookups.insert(ip)
                }
            }
        }
    }

    // MARK: - Subprocess & probes (nonisolated static)

    private static func runNettop() -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
        process.arguments = ["-L", "1", "-n", "-x", "-J", "bytes_in,bytes_out"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return nil
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Lightweight TCP handshake RTT to 1.1.1.1:443 (falls back to 223.5.5.5:443).
    private static func probeLatencyMs() async -> Int? {
        if let ms = await tcpConnectMs(host: "1.1.1.1", port: 443, timeoutSeconds: 1.8) {
            return ms
        }
        return await tcpConnectMs(host: "223.5.5.5", port: 443, timeoutSeconds: 1.8)
    }

    private static func tcpConnectMs(host: String, port: UInt16, timeoutSeconds: Double) async -> Int? {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return nil }
        let start = ContinuousClock.now
        let connection = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        let queue = DispatchQueue(label: "NetIsland.latencyProbe")

        return await withCheckedContinuation { continuation in
            let done = OSAllocatedUnfairLock(initialState: false)
            let finish: @Sendable (Int?) -> Void = { value in
                let first = done.withLock { flag -> Bool in
                    if flag { return false }
                    flag = true
                    return true
                }
                guard first else { return }
                connection.stateUpdateHandler = nil
                connection.cancel()
                continuation.resume(returning: value)
            }

            connection.stateUpdateHandler = { @Sendable state in
                switch state {
                case .ready:
                    let elapsed = ContinuousClock.now - start
                    let ms = Int((Double(elapsed.components.seconds) * 1000.0
                        + Double(elapsed.components.attoseconds) / 1e15).rounded())
                    finish(max(1, ms))
                case .failed, .cancelled:
                    finish(nil)
                default:
                    break
                }
            }
            connection.start(queue: queue)
            queue.asyncAfter(deadline: .now() + timeoutSeconds) { @Sendable in
                finish(nil)
            }
        }
    }

    /// Synchronous PTR lookup (`getnameinfo`) — safe because it runs on our
    /// utility actor off the main thread.
    private static func reverseDNS(_ ip: String) -> String? {
        var hostBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        var addr4 = sockaddr_in()
        if inet_pton(AF_INET, ip, &addr4.sin_addr) == 1 {
            addr4.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            addr4.sin_family = sa_family_t(AF_INET)
            let ok = withUnsafePointer(to: &addr4) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    getnameinfo(sa, socklen_t(MemoryLayout<sockaddr_in>.size),
                                &hostBuffer, socklen_t(hostBuffer.count),
                                nil, 0, NI_NAMEREQD) == 0
                }
            }
            return ok ? hostBuffer.withUnsafeBufferPointer {
                String(cString: $0.baseAddress!)
            } : nil
        }

        var addr6 = sockaddr_in6()
        if inet_pton(AF_INET6, ip, &addr6.sin6_addr) == 1 {
            addr6.sin6_len = UInt8(MemoryLayout<sockaddr_in6>.size)
            addr6.sin6_family = sa_family_t(AF_INET6)
            let ok = withUnsafePointer(to: &addr6) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    getnameinfo(sa, socklen_t(MemoryLayout<sockaddr_in6>.size),
                                &hostBuffer, socklen_t(hostBuffer.count),
                                nil, 0, NI_NAMEREQD) == 0
                }
            }
            return ok ? hostBuffer.withUnsafeBufferPointer {
                String(cString: $0.baseAddress!)
            } : nil
        }
        return nil
    }

    private static func fetchCountryCode(for ip: String) async -> String? {
        guard let url = URL(string: "https://ipwho.is/\(ip)") else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 3
        req.cachePolicy = .returnCacheDataElseLoad
        guard let (data, _) = try? await URLSession.shared.data(for: req) else { return nil }
        struct MiniGeo: Decodable {
            let success: Bool
            let countryCode: String?
            enum CodingKeys: String, CodingKey {
                case success
                case countryCode = "country_code"
            }
        }
        guard let parsed = try? JSONDecoder().decode(MiniGeo.self, from: data),
              parsed.success,
              let code = parsed.countryCode, !code.isEmpty else { return nil }
        return code.uppercased()
    }
}
#endif
