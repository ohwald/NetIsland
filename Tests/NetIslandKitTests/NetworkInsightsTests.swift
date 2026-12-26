import Foundation
import Testing
@testable import NetIslandKit

struct NetworkInsightsTests {
    @Test func shortUnitAndMinimalFormat() {
        #expect(SpeedFormat.shortUnit("KB/s") == "K")
        #expect(SpeedFormat.shortUnit("MB/s") == "M")
        #expect(SpeedFormat.shortUnit("GB/s") == "G")
        #expect(SpeedFormat.shortUnit("TB/s") == "T")

        // Calm compact pill formatting: 0 -> "0 K", <10 -> 1 decimal, >=10 -> integer
        #expect(SpeedFormat.compact(0) == ("0", "K"))
        #expect(SpeedFormat.compact(1_300_000) == ("1.3", "M"))
        #expect(SpeedFormat.compact(399_500) == ("400", "K"))
        #expect(SpeedFormat.compact(999_600) == ("1.0", "M"))

        // Mixed 18.6 MB/s down + 3.1 KB/s up -> dominant download rounded integer
        let downDom = SpeedFormat.minimal(down: 18_600_000, up: 3_100)
        #expect(downDom == ("↓", "19", "M"))

        // Upload dominant
        let upDom = SpeedFormat.minimal(down: 500, up: 4_200_000)
        #expect(upDom == ("↑", "4", "M"))

        // Idle -> 0K
        let idle = SpeedFormat.minimal(down: 0, up: 0)
        #expect(idle == ("↓", "0", "K"))
    }
    @Test func bearerClassification() {
        #expect(NetworkBearer.classify(satisfied: false, usesWifi: true, usesWired: false, usesCellular: false, isExpensive: false) == .offline)
        #expect(NetworkBearer.classify(satisfied: true, usesWifi: true, usesWired: false, usesCellular: false, isExpensive: false) == .wifi)
        #expect(NetworkBearer.classify(satisfied: true, usesWifi: false, usesWired: true, usesCellular: false, isExpensive: false) == .ethernet)
        // Personal Hotspot reports Wi-Fi + isExpensive
        let hotspot = NetworkBearer.classify(satisfied: true, usesWifi: true, usesWired: false, usesCellular: false, isExpensive: true)
        #expect(hotspot == .cellular5G)
        #expect(hotspot.isMetered)
        // Direct cellular
        #expect(NetworkBearer.classify(satisfied: true, usesWifi: false, usesWired: false, usesCellular: true, isExpensive: true) == .cellular5G)
    }

    @Test func topSharesSumsToOneHundred() {
        let shares = NetworkShareItem.topShares(from: [
            "Chrome": 480,
            "Xcode": 290,
            "Safari": 130,
            "Slack": 100,
        ], maxNamed: 2)
        #expect(shares.count == 3)
        #expect(shares[0] == NetworkShareItem(label: "Chrome", percent: 48))
        #expect(shares[1] == NetworkShareItem(label: "Xcode", percent: 29))
        #expect(shares[2] == NetworkShareItem(label: "Other", percent: 23))
        #expect(shares.reduce(0) { $0 + $1.percent } == 100)

        // Uneven thirds must still sum to exactly 100
        let thirds = NetworkShareItem.topShares(from: ["A": 1, "B": 1, "C": 1], maxNamed: 2)
        #expect(thirds.reduce(0) { $0 + $1.percent } == 100)

        // Empty weights -> empty result
        #expect(NetworkShareItem.topShares(from: [:]).isEmpty)
    }

    @Test func latencyTrackerStatsAndSpike() {
        var tracker = LatencyTracker(capacity: 4)
        #expect(tracker.currentMs == nil)
        #expect(!tracker.isSpike)

        tracker.record(20)
        tracker.record(26)
        tracker.record(22)
        #expect(tracker.currentMs == 22)
        #expect(tracker.minMs == 20)
        #expect(tracker.maxMs == 26)
        #expect(tracker.jitterMs == 5) // (|26-20| + |22-26|) / 2 = 5
        #expect(tracker.rangeSummary == "20–26 ms · ±5")
        #expect(!tracker.isSpike)

        tracker.record(142)
        #expect(tracker.isSpike)

        tracker.reset()
        #expect(tracker.currentMs == nil)
        #expect(tracker.rangeSummary.isEmpty)
    }

    @Test func vpnSplitAvoidsDoubleCounting() {
        var vpn = VPNSplitTracker()
        let t0 = [
            InterfaceCounters(name: "en0", bytesIn: 1000, bytesOut: 0),
            InterfaceCounters(name: "utun4", bytesIn: 500, bytesOut: 0),
        ]
        // Full-tunnel burst: 1000 B on both en0 and utun4 -> 100% VPN (not 50%)
        let t1 = [
            InterfaceCounters(name: "en0", bytesIn: 2000, bytesOut: 0),
            InterfaceCounters(name: "utun4", bytesIn: 1500, bytesOut: 0),
        ]
        vpn.record(previous: t0, now: t1)
        #expect(vpn.vpnPercent == 100)
        #expect(vpn.activeTunnel == "utun4")

        // Additional 1000 B direct on en0 only -> 1000 / 2000 = 50% VPN
        let t2 = [
            InterfaceCounters(name: "en0", bytesIn: 3000, bytesOut: 0),
            InterfaceCounters(name: "utun4", bytesIn: 1500, bytesOut: 0),
        ]
        vpn.record(previous: t1, now: t2)
        #expect(vpn.vpnPercent == 50)

        vpn.reset()
        #expect(vpn.vpnPercent == 0)
    }

    @Test func nettopParserAndSessionDeltas() {
        let sample1 = """
        ,bytes_in,bytes_out,
        launchd.1,0,0,
        tcp4 127.0.0.1:8021<->*:*,100,0,
        Google Chrome Helper.120,1000,200,
        udp4 192.168.1.10:51000<->140.82.114.4:443,600,100,
        tcp4 192.168.1.10:51001<->17.253.144.10:443,400,100,
        Xcode.330,500,0,
        udp4 192.168.1.10:51002<->1.1.1.1:53,500,0,
        """
        let sample2 = """
        ,bytes_in,bytes_out,
        Google Chrome Helper.120,2500,500,
        udp4 192.168.1.10:51000<->140.82.114.4:443,1600,200,
        tcp4 192.168.1.10:51001<->17.253.144.10:443,900,300,
        Xcode.330,1100,0,
        udp4 192.168.1.10:51002<->1.1.1.1:53,1100,0,
        """

        let s1 = NettopParser.parse(sample1)
        #expect(s1.activeConnections == 3) // loopback excluded
        #expect(s1.appBytes["Chrome"] == 1200)
        #expect(s1.protocolBytes["QUIC / H3"] == 700)
        #expect(s1.protocolBytes["TLS / H2"] == 500)
        #expect(s1.protocolBytes["DNS"] == 500)

        var tracker = NettopSessionTracker()
        tracker.ingest(s1)
        #expect(tracker.appShares.isEmpty) // tick 1 anchors baseline
        tracker.ingest(NettopParser.parse(sample2))

        // Delta: Chrome +1800 (75%), Xcode +600 (25%)
        #expect(tracker.appShares == [
            NetworkShareItem(label: "Chrome", percent: 75),
            NetworkShareItem(label: "Xcode", percent: 25),
        ])
        // Delta protocols: QUIC +1100 (46%), TLS +700 (29%), DNS +600 (25%)
        #expect(tracker.protocolShares.first?.label == "QUIC / H3")
        #expect(tracker.protocolShares.reduce(0) { $0 + $1.percent } == 100)

        // Domain & geo projection
        let domains = tracker.domainShares(ipToDomain: [
            "140.82.114.4": "github.com",
            "17.253.144.10": "icloud.com",
        ])
        #expect(domains.first?.label == "github.com")

        let regions = tracker.regionShares(ipToCountry: [
            "140.82.114.4": "US",
            "17.253.144.10": "HK",
        ])
        #expect(regions.first?.label == "US")

        tracker.reset()
        #expect(tracker.appShares.isEmpty)
        #expect(tracker.protocolShares.isEmpty)
    }

    @Test func registrableDomainAndFakeIPHelpers() {
        #expect(NettopParser.registrableDomain(from: "api.github.com.") == "github.com")
        #expect(NettopParser.registrableDomain(from: "news.bbc.co.uk") == "bbc.co.uk")
        #expect(NettopParser.registrableDomain(from: "1.1.1.1") == nil)
        #expect(NettopParser.isPrivateOrFakeIP("198.18.18.6"))
        #expect(NettopParser.isPrivateOrFakeIP("192.168.1.42"))
        #expect(!NettopParser.isPrivateOrFakeIP("140.82.114.4"))
    }

    @Test func displayModesAreStrictlyMutuallyExclusive() {
        // Every mode activates EXACTLY ONE readout surface — never two or zero.
        for mode in DisplayMode.allCases {
            let activeSurfaces = [
                mode.showsSystemPill,
                mode.showsMenuBarItem,
                mode.showsNSPanelFlanks,
            ].filter { $0 }.count
            #expect(activeSurfaces == 1)
        }
        // Hero default on 27.3+ is systemPill; older macOS (< 27.3) or non-overlay
        // builds omit systemPill and fall back cleanly to notchFlanks.
        #expect(DisplayMode.resolved(nil, supportsSystemPill: true) == .systemPill)
        #expect(DisplayMode.resolved(nil, supportsSystemPill: false) == .notchFlanks)
        #expect(DisplayMode.resolved("systemPill", supportsSystemPill: false) == .notchFlanks)
        #expect(DisplayMode.resolved("notchLeft", supportsSystemPill: false) == .notchLeft)
        #expect(DisplayMode.resolved("menuBarIcons", supportsSystemPill: false) == .menuBarIcons)
        #expect(DisplayMode.resolved("garbage", supportsSystemPill: true) == .systemPill)
        #expect(DisplayMode.resolved("garbage", supportsSystemPill: false) == .notchFlanks)
        #expect(DisplayMode.available(supportsSystemPill: true) == [.systemPill, .notchLeft, .notchFlanks, .menuBarIcons])
        #expect(DisplayMode.available(supportsSystemPill: false) == [.notchLeft, .notchFlanks, .menuBarIcons])
    }

    @Test func vpnRoutingStatusDistinguishesDirectSplitAndFull() {
        let direct = VpnRoutingStatus.classify(vpnActive: false, vpnPercent: 0, interface: "")
        #expect(direct == .direct)
        #expect(direct.badgeText == nil)
        #expect(direct.detailText == "Direct")

        let zeroWhileFlagged = VpnRoutingStatus.classify(vpnActive: true, vpnPercent: 0, interface: "utun4")
        #expect(zeroWhileFlagged == .direct)

        let split = VpnRoutingStatus.classify(vpnActive: true, vpnPercent: 38, interface: "utun4")
        #expect(split == .split(percent: 38, interface: "utun4"))
        #expect(split.badgeText == "Split · 38% VPN")
        #expect(split.detailText == "38% utun4 · 62% direct")

        let full = VpnRoutingStatus.classify(vpnActive: true, vpnPercent: 98, interface: "utun4")
        #expect(full == .full(interface: "utun4"))
        #expect(full.badgeText == "Full VPN · 100%")
        #expect(full.detailText == "100% via utun4")
    }
}
