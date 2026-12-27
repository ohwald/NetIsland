import Testing
import Foundation
@testable import NetIslandKit

struct SpeedFormatTests {
    @Test func formatTable() {
        // The story's acceptance table.
        #expect(SpeedFormat.format(0) == ("0.0", "KB/s"))
        #expect(SpeedFormat.format(999.9 * 1000) == ("999.9", "KB/s"))
        #expect(SpeedFormat.format(1_000_000) == ("1.0", "MB/s"))
        #expect(SpeedFormat.format(18_400_000) == ("18.4", "MB/s"))
        #expect(SpeedFormat.format(1.2 * 1_000_000_000) == ("1.2", "GB/s"))
    }

    @Test func boundaryDoesNotRoundUp() {
        // 999.95 KB/s rounds to 1000.0 — it must print as 1.0 MB/s instead.
        #expect(SpeedFormat.format(999.95 * 1000) == ("1.0", "MB/s"))
        #expect(SpeedFormat.format(999.94 * 1000) == ("999.9", "KB/s"))
    }

    @Test func clampAndNegatives() {
        // Beyond TB/s the unit list ends; the number simply grows.
        #expect(SpeedFormat.format(1_500 * 1_000_000_000_000) == ("1500.0", "TB/s"))
        #expect(SpeedFormat.format(-5) == ("0.0", "KB/s"))
    }

    @Test func subKilobyteValuesLandInKB() {
        // Below 1000 B/s the loop never divides; the value must still be
        // labelled in KB/s, never as raw bytes.
        #expect(SpeedFormat.format(500) == ("0.5", "KB/s"))
        #expect(SpeedFormat.format(1) == ("0.0", "KB/s"))
        #expect(SpeedFormat.format(999) == ("1.0", "KB/s"))
    }

    @Test func sharedUnitOnlyWhenEqual() {
        let a = SpeedFormat.format(1_000_000)
        let b = SpeedFormat.format(18_400_000)
        #expect(SpeedFormat.sharedUnit(a, b) == "MB/s")
        let c = SpeedFormat.format(2_000)
        #expect(SpeedFormat.sharedUnit(a, c) == nil)
    }

    // MARK: SpeedUnit modes

    @Test func resolvedDefaultsToAutoBytes() {
        #expect(SpeedFormat.SpeedUnit.resolved(nil) == .autoBytes)
        #expect(SpeedFormat.SpeedUnit.resolved("") == .autoBytes)
        #expect(SpeedFormat.SpeedUnit.resolved("garbage") == .autoBytes)
        #expect(SpeedFormat.SpeedUnit.resolved("fixedMB") == .fixedMB)
        #expect(SpeedFormat.SpeedUnit.resolved("autoBits") == .autoBits)
    }

    @Test func autoBytesMatchesLegacyOutput() {
        let plain = SpeedFormat.format(1_000_000)
        let explicit = SpeedFormat.format(1_000_000, unit: .autoBytes)
        #expect(plain == explicit)
        #expect(plain == ("1.0", "MB/s"))
    }

    @Test func fixedKBStaysInKB() {
        #expect(SpeedFormat.format(500, unit: .fixedKB) == ("0.5", "KB/s"))
        #expect(SpeedFormat.format(117_500_000, unit: .fixedKB) == ("117500", "KB/s"))
        #expect(SpeedFormat.format(-5, unit: .fixedKB) == ("0.0", "KB/s"))
    }

    @Test func fixedMBStaysInMB() {
        #expect(SpeedFormat.format(1_000_000, unit: .fixedMB) == ("1.00", "MB/s"))
        #expect(SpeedFormat.format(18_400_000, unit: .fixedMB) == ("18.4", "MB/s"))
        #expect(SpeedFormat.format(500, unit: .fixedMB) == ("0.00", "MB/s"))
    }

    @Test func autoBitsScalesAcrossBitUnits() {
        // 117_500_000 B/s * 8 = 940_000_000 bps = 940.0 Mbps.
        #expect(SpeedFormat.format(117_500_000, unit: .autoBits) == ("940.0", "Mbps"))
        #expect(SpeedFormat.format(1_000_000, unit: .autoBits) == ("8.0", "Mbps"))
        #expect(SpeedFormat.format(500, unit: .autoBits) == ("4.0", "Kbps"))
        #expect(SpeedFormat.format(-1, unit: .autoBits) == ("0.0", "Kbps"))
        #expect(SpeedFormat.format(2_000_000_000, unit: .autoBits) == ("16.0", "Gbps"))
    }

    @Test func shortUnitMapsBitUnits() {
        #expect(SpeedFormat.shortUnit("Kbps") == "Kb")
        #expect(SpeedFormat.shortUnit("Mbps") == "Mb")
        #expect(SpeedFormat.shortUnit("Gbps") == "Gb")
        #expect(SpeedFormat.shortUnit("Tbps") == "Tb")
        #expect(SpeedFormat.shortUnit("KB/s") == "K")
        #expect(SpeedFormat.shortUnit("MB/s") == "M")
    }

    @Test func compactAutoBits() {
        #expect(SpeedFormat.compact(117_500_000, unit: .autoBits) == ("940", "Mb"))
        #expect(SpeedFormat.compact(500, unit: .autoBits) == ("4.0", "Kb"))
        // 999.95 Mbps rounds to 1000 and promotes cleanly.
        let promote = SpeedFormat.compact(999_940_000 / 8.0, unit: .autoBits)
        #expect(promote == ("1.0", "Gb"))
    }

    @Test func compactFixedUnitsDoNotPromote() {
        #expect(SpeedFormat.compact(500, unit: .fixedKB) == ("0.5", "K"))
        #expect(SpeedFormat.compact(1_300, unit: .fixedKB) == ("1.3", "K"))
        #expect(SpeedFormat.compact(50_000, unit: .fixedKB) == ("50", "K"))
        #expect(SpeedFormat.compact(1_000_000, unit: .fixedMB) == ("1.00", "M"))
        #expect(SpeedFormat.compact(20_000_000, unit: .fixedMB) == ("20", "M"))
    }

    @Test func compactAutoBytesUnchanged() {
        #expect(SpeedFormat.compact(1_000_000) == SpeedFormat.compact(1_000_000, unit: .autoBytes))
        #expect(SpeedFormat.compact(1_000_000) == ("1.0", "M"))
    }

    @Test func minimalWithBits() {
        #expect(SpeedFormat.minimal(down: 117_500_000, up: 1_000, unit: .autoBits)
            == ("↓", "940", "Mb"))
        #expect(SpeedFormat.minimal(down: 1_000, up: 2_000_000, unit: .autoBits)
            == ("↑", "16", "Mb"))
        #expect(SpeedFormat.minimal(down: 18_600_000, up: 3_100)
            == ("↓", "19", "M"))
    }

    @Test func formatBytesNeverShowsBitsOrPerSecond() {
        #expect(SpeedFormat.formatBytes(4_000_000_000) == "4.0 GB")
        #expect(SpeedFormat.formatBytes(1_000_000) == "1.0 MB")
        #expect(SpeedFormat.formatBytes(0) == "0.0 KB")
    }
}

struct TrafficTests {
    private func counters(_ name: String, in: UInt64, out: UInt64) -> InterfaceCounters {
        InterfaceCounters(name: name, bytesIn: `in`, bytesOut: out)
    }

    @Test func speedsFromTwoSnapshots() {
        let before = [counters("en0", in: 1_000, out: 2_000), counters("utun5", in: 10_000, out: 20_000)]
        let after = [counters("en0", in: 3_000, out: 3_000), counters("utun5", in: 11_000, out: 22_000)]
        let speeds = Traffic.speeds(from: before, to: after, elapsed: 2)
        #expect(speeds.count == 2)
        let wifi = speeds.first { $0.name == "en0" }
        #expect(wifi?.bytesInPerSecond == 1000) // 2000 bytes / 2 s
        #expect(wifi?.bytesOutPerSecond == 500)
        let vpn = speeds.first { $0.name == "utun5" }
        #expect(vpn?.totalPerSecond == 1500)
        #expect(vpn?.isVPN == true)
    }

    @Test func newAndMissingInterfacesProduceNoSample() {
        let before = [counters("en0", in: 1, out: 1)]
        let after = [counters("en0", in: 2, out: 2), counters("utun5", in: 5, out: 5)]
        let speeds = Traffic.speeds(from: before, to: after, elapsed: 1)
        // utun5 had no previous snapshot, so only en0 is reported.
        #expect(speeds.map(\.name) == ["en0"])
    }

    @Test func counterResetClampsToZero() {
        let before = [counters("utun5", in: 1_000, out: 1_000)]
        let after = [counters("utun5", in: 10, out: 10)] // tunnel recreated
        let speeds = Traffic.speeds(from: before, to: after, elapsed: 1)
        #expect(speeds.first?.totalPerSecond == 0)
    }

    @Test func zeroElapsedReportsNothing() {
        let sample = [counters("en0", in: 1, out: 1)]
        #expect(Traffic.speeds(from: sample, to: sample, elapsed: 0).isEmpty)
    }

    @Test func sampleGapRejectsSleepAndPauseIntervals() {
        // Ordinary 1 Hz jitter is a live sample.
        #expect(!Traffic.isSampleGap(1.0, interval: 1))
        #expect(!Traffic.isSampleGap(1.2, interval: 1))
        #expect(!Traffic.isSampleGap(3.0, interval: 1))
        // Sleep, fullscreen pause, and a stalled timer are gaps: dividing
        // by these intervals would publish a skewed first reading.
        #expect(Traffic.isSampleGap(3.1, interval: 1))
        #expect(Traffic.isSampleGap(60, interval: 1))
        #expect(Traffic.isSampleGap(3600, interval: 1))
        #expect(Traffic.isSampleGap(0, interval: 1))
        #expect(Traffic.isSampleGap(-1, interval: 1))
        // A 5 s cadence still treats a short stall as live, and a sleep as a gap.
        #expect(!Traffic.isSampleGap(5.4, interval: 5))
        #expect(!Traffic.isSampleGap(11.0, interval: 5))
        #expect(Traffic.isSampleGap(11.1, interval: 5))
        #expect(Traffic.isSampleGap(120, interval: 5))
        // A sleep-length delta divided by 1 s would look like a spike; the
        // same delta divided by the sleep duration would look like idle.
        let before = [counters("en0", in: 1_000, out: 1_000)]
        let after = [counters("en0", in: 1_000 + 50_000_000, out: 1_000)]
        let skewed = Traffic.speeds(from: before, to: after, elapsed: 3600)
        #expect((skewed.first?.bytesInPerSecond ?? 0) < 20_000)
        #expect(Traffic.isSampleGap(3600, interval: 1))
    }

    @Test func activeSelectionPicksMaxAndSkipsHidden() {
        let speeds = [
            InterfaceSpeed(name: "en0", bytesInPerSecond: 100, bytesOutPerSecond: 10),
            InterfaceSpeed(name: "utun5", bytesInPerSecond: 4_000, bytesOutPerSecond: 400),
            InterfaceSpeed(name: "lo0", bytesInPerSecond: 9_000, bytesOutPerSecond: 9_000),
        ]
        let active = Traffic.active(in: speeds)
        #expect(active?.name == "utun5") // a moving tunnel wins over the busier-looking physical NIC
        #expect(Traffic.active(in: []) == nil)
        let idle = [InterfaceSpeed(name: "en0", bytesInPerSecond: 0, bytesOutPerSecond: 0)]
        #expect(Traffic.active(in: idle)?.name == "en0") // idle still names the fallback interface
    }

    @Test func totalSumsVisibleInterfacesAndSkipsHidden() {
        // Default flank source: a mixed setup reads as one total; the
        // hidden interfaces (loopback, AirDrop) never leak into the sum.
        let speeds = [
            InterfaceSpeed(name: "en0", bytesInPerSecond: 100, bytesOutPerSecond: 50),
            InterfaceSpeed(name: "en1", bytesInPerSecond: 4_000, bytesOutPerSecond: 400),
            InterfaceSpeed(name: "utun5", bytesInPerSecond: 30, bytesOutPerSecond: 20),
            InterfaceSpeed(name: "lo0", bytesInPerSecond: 9_000, bytesOutPerSecond: 9_000),
        ]
        let total = Traffic.total(in: speeds)
        #expect(total?.bytesInPerSecond == 4_130)
        #expect(total?.bytesOutPerSecond == 470)
        #expect(Traffic.total(in: []) == nil)
    }

    @Test func totalExcludesPhysicalWhenQualifyingVPN() {
        // Active VPN session: the physical NIC carries the encapsulated
        // copy — do not add tunnel + physical. Count VPN interfaces only.
        let speeds = [
            InterfaceSpeed(name: "en0", bytesInPerSecond: 400_000, bytesOutPerSecond: 20_000),
            InterfaceSpeed(name: "utun6", bytesInPerSecond: 300_000, bytesOutPerSecond: 18_000),
        ]
        #expect(Traffic.hasQualifyingTunnel(in: speeds))
        let total = Traffic.total(in: speeds)
        #expect(total?.bytesInPerSecond == 300_000)
        #expect(total?.bytesOutPerSecond == 18_000)
    }

    @Test func idleTunnelYieldsToBusierPhysical() {
        // A tunnel below the traffic floor must not hijack the display.
        let speeds = [
            InterfaceSpeed(name: "en0", bytesInPerSecond: 50_000, bytesOutPerSecond: 5_000),
            InterfaceSpeed(name: "utun5", bytesInPerSecond: 10, bytesOutPerSecond: 10),
        ]
        #expect(Traffic.active(in: speeds)?.name == "en0")
    }

    @Test func backgroundTunnelsDoNotHijackBusyPhysical() {
        // macOS keeps system utuns alive with 1 KiB heartbeats. A tunnel only
        // a fraction as busy as the physical NIC must not take the display —
        // Regression (measured en0=292 KB/s vs utun6=7 KB/s).
        let speeds = [
            InterfaceSpeed(name: "utun3", bytesInPerSecond: 500, bytesOutPerSecond: 400),
            InterfaceSpeed(name: "utun5", bytesInPerSecond: 4_000, bytesOutPerSecond: 4_000),
            InterfaceSpeed(name: "utun9", bytesInPerSecond: 12_000, bytesOutPerSecond: 12_000),
            InterfaceSpeed(name: "en0", bytesInPerSecond: 90_000, bytesOutPerSecond: 9_000),
        ]
        #expect(Traffic.active(in: speeds)?.name == "en0")
        let withoutBusiest = speeds.filter { $0.name != "utun9" }
        #expect(Traffic.active(in: withoutBusiest)?.name == "en0")
    }

    @Test func kibHeartbeatDoesNotDisplaceBusyPhysical() {
        // Exact shape of the live probe: one 1 KiB-batch tunnel heartbeat
        // against a physical NIC carrying 40x more.
        let speeds = [
            InterfaceSpeed(name: "en0", bytesInPerSecond: 288_000, bytesOutPerSecond: 4_096),
            InterfaceSpeed(name: "utun6", bytesInPerSecond: 7_168, bytesOutPerSecond: 0),
        ]
        #expect(Traffic.active(in: speeds)?.name == "en0")
    }

    @Test func realVpnSessionStillPrefersTheTunnel() {
        // Encapsulated VPN traffic shows on both the tunnel and the physical
        // NIC at a similar magnitude. Prefer the tunnel so the bytes are not
        // double-counted.
        let speeds = [
            InterfaceSpeed(name: "en0", bytesInPerSecond: 320_000, bytesOutPerSecond: 20_000),
            InterfaceSpeed(name: "utun6", bytesInPerSecond: 300_000, bytesOutPerSecond: 18_000),
        ]
        #expect(Traffic.active(in: speeds)?.name == "utun6")
    }

    @Test func hiddenInterfaceRules() {
        #expect(InterfaceSpeed.hidden("lo0"))
        #expect(InterfaceSpeed.hidden("awdl0"))
        #expect(!InterfaceSpeed.hidden("utun5"))
        #expect(!InterfaceSpeed.hidden("en0"))
    }

    @Test func liveCountersSanity() {
        // On any Mac this returns at least one physical interface with
        // cumulative counters; parsing must stay stable across calls.
        let first = Traffic.counters()
        #expect(!first.isEmpty)
        #expect(first.allSatisfy { !$0.name.isEmpty && !InterfaceSpeed.hidden($0.name) })
        let second = Traffic.counters()
        let names = Set(second.map(\.name))
        #expect(first.allSatisfy { names.contains($0.name) })
    }

    @Test func countersNameInterfacesExactlyAsTheSystemDoes() {
        // The name is read from the sysctl buffer itself; the system's own
        // index → name lookup is the oracle it has to agree with.
        var expected: Set<String> = []
        for index in 1...255 {
            var buffer = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
            guard if_indextoname(UInt32(index), &buffer) != nil else { continue }
            let name = String(decoding: buffer.prefix(while: { $0 != 0 }).map { UInt8(bitPattern: $0) },
                              as: UTF8.self)
            if !InterfaceSpeed.hidden(name) { expected.insert(name) }
        }
        #expect(!expected.isEmpty)
        #expect(Set(Traffic.counters().map(\.name)) == expected)
    }

    // MARK: Tick deltas

    @Test func tickDeltaIgnoresCounterReset() {
        let previous = [counters("en0", in: 10_000, out: 20_000)]
        let now = [counters("en0", in: 500, out: 600)]  // reboot reset
        let tick = Traffic.tick(previous: previous, now: now, elapsed: 1,
                                everActive: ["en0"], followActive: false)
        #expect(tick.deltaIn == 0)
        #expect(tick.deltaOut == 0)
    }

    @Test func tickDeltaSumsPositiveGrowth() {
        let previous = [
            counters("en0", in: 1_000, out: 2_000),
            counters("en1", in: 10, out: 10),
        ]
        let now = [
            counters("en0", in: 3_000, out: 2_500),
            counters("en1", in: 10, out: 10),
        ]
        let tick = Traffic.tick(previous: previous, now: now, elapsed: 1,
                                everActive: ["en0", "en1"], followActive: false)
        #expect(tick.deltaIn == 2_000)
        #expect(tick.deltaOut == 500)
    }

    @Test func tickDeltaDeduplicatesVPN() {
        // A qualifying tunnel carrying the same volume: only the tunnel counts.
        let previous = [
            counters("en0", in: 100_000, out: 100_000),
            counters("utun4", in: 1_000, out: 1_000),
        ]
        let now = [
            counters("en0", in: 150_000, out: 150_000),
            counters("utun4", in: 101_000, out: 101_000),
        ]
        let tick = Traffic.tick(previous: previous, now: now, elapsed: 1,
                                everActive: ["en0", "utun4"], followActive: false)
        // The tunnel qualifies, so only utun4's delta counts — the
        // encapsulated en0 copy is excluded.
        #expect(tick.deltaIn == 100_000)
        #expect(tick.deltaOut == 100_000)
    }

    @Test func tickDeltaExcludesHiddenInterfaces() {
        let previous = [counters("en0", in: 0, out: 0), counters("lo0", in: 5, out: 5)]
        let now = [counters("en0", in: 100, out: 100), counters("lo0", in: 500, out: 500)]
        let tick = Traffic.tick(previous: previous, now: now, elapsed: 1,
                                everActive: ["en0"], followActive: false)
        #expect(tick.deltaIn == 100)
        #expect(tick.deltaOut == 100)
    }
}

struct AddressTests {
    @Test func macFormattingIsLowercaseColonPairs() {
        // A locally administered address (no vendor prefix), with letters
        // so lowercase is really tested.
        #expect(Traffic.formatMAC([0x02, 0x0a, 0x0b, 0x0c, 0x0d, 0x0e])
                == "02:0a:0b:0c:0d:0e")
        #expect(Traffic.formatMAC([0x00, 0x11, 0x22]) == nil)
        #expect(Traffic.formatMAC([]) == nil)
    }

    @Test func publicIPv6SkipsNonGlobalAddresses() {
        let addresses = [
            "en0": ["192.168.1.12", "fe80::835:ebf6:1beb:2a0d"],
            "lo0": ["::1"],
            "utun3": ["fd00::1", "fc00::1"],
        ]
        #expect(Traffic.publicIPv6(in: addresses) == nil)
    }

    @Test func publicIPv6ReturnsGlobalUnicast() {
        // RFC 3849 documentation address: global unicast, and nobody's.
        let v6 = "2001:db8:34:5678::1"
        #expect(Traffic.publicIPv6(in: ["en0": ["192.168.1.12", v6]]) == v6)
    }

    @Test func tickBuildsStableRowsVpnAwareTotalsAndHeadline() {
        let prev = [
            InterfaceCounters(name: "en0", bytesIn: 1_000_000, bytesOut: 100_000),
            InterfaceCounters(name: "utun6", bytesIn: 500_000, bytesOut: 50_000),
            InterfaceCounters(name: "lo0", bytesIn: 999_999, bytesOut: 999_999),
        ]
        let now = [
            InterfaceCounters(name: "en0", bytesIn: 1_400_000, bytesOut: 120_000),
            InterfaceCounters(name: "utun6", bytesIn: 800_000, bytesOut: 60_000),
            InterfaceCounters(name: "lo0", bytesIn: 1_999_999, bytesOut: 1_999_999),
        ]
        let t = Traffic.tick(
            previous: prev, now: now, elapsed: 1,
            everActive: ["en1"], followActive: false
        )
        // Loopback excluded; previously seen en1 kept at 0 in name-sorted order.
        #expect(t.interfaces.map(\.name) == ["en0", "en1", "utun6"])
        #expect(t.interfaces[1].bytesInPerSecond == 0)
        // utun6 carries 300K vs en0 400K (>= 50% dominance) → VPN-aware total counts utun6 only.
        #expect(t.rawTotalsIn == 800_000)
        #expect(t.headline?.bytesInPerSecond == 300_000)
        #expect(t.flankRows.count == 2)
    }

    @Test func activityPayloadWindowLabelsAndPeakText() throws {
        func intel(interval: Int?, peak: String?) -> LiveActivityNetworkIntel {
            LiveActivityNetworkIntel(
                bearer: "wifi", bearerMetered: false,
                vpnActive: false, vpnInterface: "", vpnPercent: 0,
                latencyMs: nil, latencyRange: "", latencySpike: false,
                activeConnections: 0, lens: 0, confirmingReset: false,
                sessionSince: "boot", totalDown: "0 KB", totalUp: "0 KB",
                graphDown: [], graphUp: [],
                peakText: peak, sampleIntervalSeconds: interval,
                geoShares: [], appShares: [], domainShares: [], protocolShares: []
            )
        }
        let one = intel(interval: 1, peak: "940.0 Mbps")
        #expect(one.windowSpanLabel == "60 s")
        #expect(one.windowLeftLabel == "-60 s")
        #expect(one.windowMidLabel == "-30 s")

        let three = intel(interval: 3, peak: nil)
        #expect(three.windowSpanLabel == "3 m")
        #expect(three.windowLeftLabel == "-3 m")
        #expect(three.windowMidLabel == "-90 s")

        let five = intel(interval: 5, peak: "12.5 MB/s")
        #expect(five.windowSpanLabel == "5 m")
        #expect(five.windowLeftLabel == "-5 m")
        #expect(five.windowMidLabel == "-2.5 m")

        // Archived payloads without the new optional fields default to 1 s.
        let legacy = intel(interval: nil, peak: nil)
        #expect(legacy.windowSpanLabel == "60 s")
        let encoded = try JSONEncoder().encode(one)
        let decoded = try JSONDecoder().decode(LiveActivityNetworkIntel.self, from: encoded)
        #expect(decoded.peakText == "940.0 Mbps")
        #expect(decoded.sampleIntervalSeconds == 1)
    }
}
