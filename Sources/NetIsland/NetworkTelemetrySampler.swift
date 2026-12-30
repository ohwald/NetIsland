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

/// Configuration for `NetworkTelemetrySampler`.
/// Pure local `nettop` traffic breakdown is decoupled from every external
/// lookup; all outbound/network-querying features default to OFF and never
/// bind to a fixed third-party service.
struct NetworkTelemetryConfig: Sendable, Equatable {
    /// Local `/usr/bin/nettop` per-app & protocol breakdown (zero network traffic).
    /// It runs on demand only — for a minute after a lens is tapped — so
    /// the rest of the time pure `sysctl` counters run, for minimal CPU and
    /// Energy Impact. The system does not say whether the capsule's panel is
    /// open, so a tap on a breakdown lens is the one sign that someone is
    /// looking at it.
    var localNettopEnabled: Bool = true
    /// Opt-in PTR reverse-DNS lookup via the system resolver (default OFF).
    var reverseDNSEnabled: Bool = false
    /// Opt-in TCP handshake RTT probe to a user-configured `host:port` (default OFF).
    var latencyProbeEnabled: Bool = false
    var latencyTarget: String = ""
    /// Opt-in peer IP → country resolution (default `.off`):
    /// `.localMMDB` reads a user-chosen `.mmdb` file purely offline;
    /// `.customEndpoint` queries a user-supplied HTTPS URL template with `{ip}`.
    var peerGeoSource: PeerGeoSource = .off
    var peerGeoMMDBPath: String = ""
    var peerGeoEndpointTemplate: String = ""

    var anyActive: Bool {
        localNettopEnabled || latencyProbeEnabled
    }
}

#if !APP_STORE
/// Developer ID direct-distribution background collector:
/// - Runs `/usr/bin/nettop -L 1 -n -x -J bytes_in,bytes_out` off the main
///   thread (~50 ms every 5 s) when `localNettopEnabled` is on.
/// - Runs TCP handshake RTT probes ONLY when `latencyProbeEnabled` is on AND
///   the user has configured a valid `host:port` target.
/// - Runs reverse-DNS PTR lookups ONLY when `reverseDNSEnabled` is on.
/// - Resolves peer IP country codes ONLY when `peerGeoSource` is `.localMMDB`
///   (pure offline via `MMDBReader`) or `.customEndpoint` (ephemeral HTTPS
///   session, zero disk cache).
actor NetworkTelemetrySampler {
    private var loopTask: Task<Void, Never>?
    private var config = NetworkTelemetryConfig()
    private var demandActive = false
    private var session = NettopSessionTracker()
    private var latency = LatencyTracker()
    private var ipToDomain: [String: String] = [:]
    private var ipToCountry: [String: String] = [:]
    private var failedGeoLookups: Set<String> = []
    private var failedDomainLookups: Set<String> = []
    private var mmdbPathLoaded: String = ""
    private var mmdbReader: MMDBReader?
    private var onUpdate: (@Sendable (NetworkTelemetry) -> Void)?

    /// Applies updated settings, invalidating stale caches when a capability
    /// is disabled or its source changes.
    func updateConfig(_ next: NetworkTelemetryConfig) {
        let old = config
        config = next

        if !next.localNettopEnabled {
            session.reset()
        }
        if !next.latencyProbeEnabled || old.latencyTarget != next.latencyTarget {
            latency.reset()
        }
        if !next.reverseDNSEnabled {
            ipToDomain.removeAll()
            failedDomainLookups.removeAll()
        }
        if old.peerGeoSource != next.peerGeoSource
            || old.peerGeoMMDBPath != next.peerGeoMMDBPath
            || old.peerGeoEndpointTemplate != next.peerGeoEndpointTemplate {
            ipToCountry.removeAll()
            failedGeoLookups.removeAll()
        }
        reloadMMDBIfNeeded()
        emit()
    }

    /// Starts the 5-second background polling loop. Idempotent.
    func start(config: NetworkTelemetryConfig,
               onUpdate: @escaping @Sendable (NetworkTelemetry) -> Void) {
        self.onUpdate = onUpdate
        updateConfig(config)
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

    /// Notifies the sampler whether someone is inspecting the per-app and
    /// protocol breakdown (a lens was tapped in the capsule's panel).
    /// Entering demand triggers an immediate tick; leaving it stops
    /// spawning `nettop` until the next tap.
    func setDemandActive(_ active: Bool) {
        let wasActive = demandActive
        demandActive = active
        if active && !wasActive && config.localNettopEnabled {
            Task { [weak self] in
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

    private func reloadMMDBIfNeeded() {
        guard config.peerGeoSource == .localMMDB else {
            mmdbReader = nil
            mmdbPathLoaded = ""
            return
        }
        let path = config.peerGeoMMDBPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !path.isEmpty else {
            mmdbReader = nil
            mmdbPathLoaded = ""
            return
        }
        guard path != mmdbPathLoaded else { return }
        mmdbPathLoaded = path
        mmdbReader = try? MMDBReader(fileURL: URL(fileURLWithPath: path))
    }

    private func tick() async {
        let shouldRunNettop = config.localNettopEnabled && demandActive

        // 1. Local socket & per-app counters from nettop (~50 ms, zero network).
        if shouldRunNettop, let raw = Self.runNettop() {
            let snap = NettopParser.parse(raw)
            session.ingest(snap)
        }

        // 2. Opt-in TCP handshake RTT probe to user-configured host:port.
        if config.latencyProbeEnabled,
           let target = LatencyTarget.parse(config.latencyTarget),
           let rtt = await Self.tcpConnectMs(host: target.host, port: target.port, timeoutSeconds: 1.8) {
            latency.record(rtt)
        }

        // 3. Opt-in reverse-DNS and/or peer-IP country resolution.
        if shouldRunNettop {
            await resolveTopRemoteIPs()
        }

        if shouldRunNettop || config.latencyProbeEnabled {
            emit()
        }
    }

    private func emit() {
        let telemetry = NetworkTelemetry(
            activeConnections: config.localNettopEnabled ? session.activeConnections : 0,
            latencyMs: config.latencyProbeEnabled ? latency.currentMs : nil,
            latencyRange: config.latencyProbeEnabled ? latency.rangeSummary : "",
            latencySpike: config.latencyProbeEnabled ? latency.isSpike : false,
            appShares: config.localNettopEnabled ? session.appShares : [],
            protocolShares: config.localNettopEnabled ? session.protocolShares : [],
            domainShares: (config.localNettopEnabled && config.reverseDNSEnabled)
                ? session.domainShares(ipToDomain: ipToDomain) : [],
            regionShares: (config.localNettopEnabled && config.peerGeoSource != .off)
                ? session.regionShares(ipToCountry: ipToCountry) : []
        )
        onUpdate?(telemetry)
    }

    private func resolveTopRemoteIPs() async {
        let doDNS = config.reverseDNSEnabled
        let geoSource = config.peerGeoSource
        guard doDNS || geoSource != .off else { return }

        let candidates = session.sessionRemoteIPBytes
            .filter { $0.value > 0 && !NettopParser.isPrivateOrFakeIP($0.key) }
            .sorted { $0.value > $1.value }
            .map(\.key)

        // Local MMDB lookups are pure in-memory microseconds — resolve up to 32.
        if geoSource == .localMMDB, let reader = mmdbReader {
            var count = 0
            for ip in candidates where count < 32 {
                if ipToCountry[ip] != nil || failedGeoLookups.contains(ip) { continue }
                count += 1
                if let cc = reader.countryCode(for: ip) {
                    ipToCountry[ip] = cc
                } else {
                    failedGeoLookups.insert(ip)
                }
            }
        }

        // Network-touching lookups (PTR DNS / custom HTTPS endpoint) stay capped at 4/tick.
        let doCustomGeo = (geoSource == .customEndpoint)
        guard doDNS || doCustomGeo else { return }
        let template = config.peerGeoEndpointTemplate

        var networkCount = 0
        for ip in candidates where networkCount < 4 {
            let needDomain = doDNS && ipToDomain[ip] == nil && !failedDomainLookups.contains(ip)
            let needGeo = doCustomGeo && ipToCountry[ip] == nil && !failedGeoLookups.contains(ip)
            guard needDomain || needGeo else { continue }
            networkCount += 1

            if needDomain {
                if let host = Self.reverseDNS(ip),
                   let domain = NettopParser.registrableDomain(from: host) {
                    ipToDomain[ip] = domain
                } else {
                    failedDomainLookups.insert(ip)
                }
            }
            if needGeo {
                if let url = EndpointValidation.peerGeoURL(template: template, ip: ip),
                   let cc = await GeoIP.fetchCountryCode(endpoint: url) {
                    ipToCountry[ip] = cc
                } else {
                    failedGeoLookups.insert(ip)
                }
            }
        }
    }

    // MARK: - Subprocess & probes (nonisolated static)

    private static let nettopTimeoutSeconds: TimeInterval = 15

    /// Thread-safe stdout accumulation for the `nettop` child process.
    private final class NettopOutputCollector: @unchecked Sendable {
        private let lock = OSAllocatedUnfairLock(initialState: (Data(), false))

        func append(_ chunk: Data) {
            lock.withLock { state in
                state.0.append(chunk)
                if state.0.count > NetworkByteLimit.nettopSample { state.1 = true }
            }
        }

        func markFailed() {
            lock.withLock { state in state.1 = true }
        }

        func failed() -> Bool {
            lock.withLock { state in state.1 }
        }

        func snapshot() -> (Data, Bool) {
            lock.withLock { state in state }
        }
    }

    private static func runNettop() -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/nettop")
        process.arguments = ["-L", "1", "-n", "-x", "-J", "bytes_in,bytes_out"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        let handle = pipe.fileHandleForReading
        let collector = NettopOutputCollector()

        do {
            try process.run()
        } catch {
            return nil
        }

        let readerFinished = DispatchSemaphore(value: 0)
        let reader = Thread {
            defer { readerFinished.signal() }
            while true {
                let chunk: Data
                do { chunk = try handle.read(upToCount: 65_536) ?? Data() }
                catch { collector.markFailed(); break }
                if chunk.isEmpty { break }
                collector.append(chunk)
                if collector.failed() { break }
            }
        }
        reader.start()

        let deadline = Date().addingTimeInterval(nettopTimeoutSeconds)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if process.isRunning {
            process.terminate()
        }
        _ = readerFinished.wait(timeout: .now() + 2)
        process.waitUntilExit()
        try? handle.close()

        let (collected, readFailed) = collector.snapshot()
        let tooBig = readFailed || collected.count > NetworkByteLimit.nettopSample
        guard process.terminationStatus == 0, !tooBig else { return nil }
        return String(data: collected, encoding: .utf8)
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
}
#endif
