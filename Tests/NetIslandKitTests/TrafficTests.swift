import Testing
import Foundation
@testable import NetIslandKit

struct SpeedFormatTests {
    @Test func formatTable() {
        // The story's acceptance table (S-003).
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

    @Test func idleTunnelYieldsToBusierPhysical() {
        // A tunnel below the traffic floor must not hijack the display.
        let speeds = [
            InterfaceSpeed(name: "en0", bytesInPerSecond: 50_000, bytesOutPerSecond: 5_000),
            InterfaceSpeed(name: "utun5", bytesInPerSecond: 10, bytesOutPerSecond: 10),
        ]
        #expect(Traffic.active(in: speeds)?.name == "en0")
    }

    @Test func busiestMovingTunnelWinsOverBackgroundTunnels() {
        // Several tunnels move at once (macOS keeps system utuns alive):
        // the island follows the busiest one, not an arbitrary first.
        let speeds = [
            InterfaceSpeed(name: "utun3", bytesInPerSecond: 500, bytesOutPerSecond: 400),
            InterfaceSpeed(name: "utun5", bytesInPerSecond: 4_000, bytesOutPerSecond: 4_000),
            InterfaceSpeed(name: "utun9", bytesInPerSecond: 12_000, bytesOutPerSecond: 12_000),
            InterfaceSpeed(name: "en0", bytesInPerSecond: 90_000, bytesOutPerSecond: 9_000),
        ]
        #expect(Traffic.active(in: speeds)?.name == "utun9")
        let withoutBusiest = speeds.filter { $0.name != "utun9" }
        #expect(Traffic.active(in: withoutBusiest)?.name == "utun5")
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
}
