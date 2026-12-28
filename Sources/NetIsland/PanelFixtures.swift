import NetIslandKit
import SwiftUI

/// Fixed states of the capsule's panel for capture runs: every section, the
/// sections that only show with data, and the states that replace content.
/// Documentation values only (RFC 5737, RFC 3849, a fictional city): captures
/// end up in the README and on the site, so they must never show a real
/// address, network name or location.
enum PanelFixtures {
    static let all: [(name: String, state: LiveActivityState)] = [
        ("panel-default", defaultState),
        ("panel-route", routeOnlyState),
        ("panel-full", fullState),
        ("panel-offline", offlineState),
        ("panel-apps", appsState),
        ("panel-reset", resetState),
        ("panel-longname", longNameState),
    ]

    /// A minute of traffic that ends calmly — or, from `fadeFrom`, drops to
    /// nothing at its newest end, as the minute looks once the network is
    /// gone.
    private static func graph(fadeFrom: Int? = nil) -> (down: [Int], up: [Int]) {
        func level(_ index: Int, base: Double, wave: Double, period: Double) -> Int {
            var leaving = 1.0
            if let fadeFrom, index >= fadeFrom {
                leaving = max(0, 1 - Double(index - fadeFrom) / 10)
            }
            return Int((base + wave * sin(Double(index) / period)) * leaving)
        }
        let down = (0..<73).map { level($0, base: 14_000, wave: 6_000, period: 9) }
        let up = (0..<73).map { level($0, base: 1_800, wave: 900, period: 7) }
        return (down, up)
    }

    /// The graph reads its arrays as a ring whose newest sample sits at
    /// `(tick - 1) % 73`. A whole number of turns puts the newest sample at
    /// the array's end, so a fixture reads left to right, oldest to newest.
    private static let ringTurns = PanelGraph.capacity * 3

    private static func intel(
        lens: Int = 0, confirmingReset: Bool = false, bearer: String = "Wi-Fi",
        metered: Bool = false, latencyMs: Int? = nil, connections: Int = 0,
        appShares: [LiveActivityShare] = [], vpnActive: Bool = false,
        downHex: UInt32 = 0xA8A8AD, upHex: UInt32 = 0xA8A8AD, fadeFrom: Int? = nil,
        breakdowns: Bool = true, geoShares: [LiveActivityShare] = []
    ) -> LiveActivityNetworkIntel {
        let curves = graph(fadeFrom: fadeFrom)
        return LiveActivityNetworkIntel(
            bearer: bearer, bearerMetered: metered,
            vpnActive: vpnActive, vpnInterface: vpnActive ? "utun5" : "", vpnPercent: vpnActive ? 100 : 0,
            latencyMs: latencyMs, latencyRange: latencyMs.map { "\($0)–\($0 + 6) ms" } ?? "",
            latencySpike: false, activeConnections: connections,
            lens: lens, confirmingReset: confirmingReset, sessionSince: "09:41",
            totalDown: "2.4 GB", totalUp: "860 MB",
            graphDown: curves.down, graphUp: curves.up,
            graphTick: ringTurns, graphStep: 1, graphCeiling: 20_000,
            accentHex: nil, peakText: "19.4 MB/s", sampleIntervalSeconds: 1,
            downHex: downHex, upHex: upHex, breakdownsAvailable: breakdowns,
            geoShares: geoShares,
            appShares: appShares,
            domainShares: [], protocolShares: [])
    }

    private static let en0 = LiveActivityInterfaceRow(
        name: "en0", kind: String(localized: "Wi-Fi"), address: "192.0.2.10", down: "18.6 MB/s", up: "3.1 KB/s")
    private static let utun5 = LiveActivityInterfaceRow(
        name: "utun5", kind: String(localized: "VPN"), address: "2001:db8:34:5678::1", down: nil, up: nil)

    private static func speeds(offline: Bool = false) -> (
        down: String, downUnit: String, up: String, upUnit: String, compactDown: String,
        compactDownUnit: String, compactUp: String, compactUpUnit: String) {
        offline
            ? ("0.0", "KB/s", "0.0", "KB/s", "0", "K", "0", "K")
            : ("18.6", "MB/s", "3.1", "KB/s", "18.6", "M", "3.1", "K")
    }

    private static func state(
        offline: Bool = false, notice: LiveActivityNotice? = nil,
        panel: LiveActivityPanel?, network: LiveActivityNetworkIntel?
    ) -> LiveActivityState {
        let values = speeds(offline: offline)
        return LiveActivityState(
            down: values.down, downUnit: values.downUnit, up: values.up, upUnit: values.upUnit,
            compactDown: values.compactDown, compactDownUnit: values.compactDownUnit,
            compactUp: values.compactUp, compactUpUnit: values.compactUpUnit,
            unit: values.downUnit, minimalArrow: "↓", minimalDigits: offline ? "0" : "19",
            minimalUnit: offline ? "K" : "M", offline: offline, notice: notice, panel: panel, network: network)
    }

    /// A Mac on Wi-Fi with public-IP lookup off: the panel most people see.
    /// No shares by country, so the route block has the row to itself.
    static let defaultState = state(
        panel: LiveActivityPanel(
            link: "Wi-Fi · Example-WiFi", region: "Springfield · US",
            interfaces: [en0, utun5],
            addresses: LiveActivityAddresses(
                ipv4: "192.0.2.10", ipv6: "2001:db8:34:5678::1", publicIPv4: nil, mac: "02:00:00:00:00:01"),
            usage: LiveActivityUsage(today: "1.8 GB", week: "9.6 GB", month: "32.4 GB", bars: [6, 30, 100]),
            wifiDetail: nil, token: "kB3xY9pQm2Rt7Wn4Zc1Lda", copied: nil, metered: false),
        network: intel(vpnActive: false))

    /// The store build, or the nettop sampler switched off: the Route
    /// breakdown alone, with no tabs to pick another — the approved design
    /// exactly.
    static let routeOnlyState = state(
        panel: defaultState.panel,
        network: intel(breakdowns: false))

    /// Everything at once: six interfaces, the public address, Wi-Fi details,
    /// latency and connections, a copied row, and a theme with two hues.
    static let fullState = state(
        panel: LiveActivityPanel(
            link: "Wi-Fi · Example-WiFi", region: "Springfield · US",
            interfaces: [
                en0, utun5,
                LiveActivityInterfaceRow(name: "en7", kind: String(localized: "Ethernet"), address: "192.0.2.20", down: "1.2 MB/s", up: "400 KB/s"),
                LiveActivityInterfaceRow(name: "en8", kind: String(localized: "Ethernet"), address: "169.254.100.1", down: nil, up: nil),
                LiveActivityInterfaceRow(name: "utun6", kind: String(localized: "VPN"), address: "10.8.0.2", down: "220 KB/s", up: nil),
                LiveActivityInterfaceRow(
                    name: "utun9", kind: String(localized: "VPN"),
                    address: "2001:db8:34:5678:9abc:def0:1234:5678", down: "940.0 Mbps", up: "940.0 Mbps"),
            ],
            addresses: LiveActivityAddresses(
                ipv4: "192.0.2.10", ipv6: "2001:db8:34:5678:9abc:def0:1234:5678", publicIPv4: "203.0.113.9",
                mac: "02:00:00:00:00:01"),
            usage: LiveActivityUsage(today: "12.8 GB", week: "86.4 GB", month: "312.9 GB", bars: [4, 28, 100]),
            wifiDetail: WiFiSignalInfo(rssi: -52, channel: 149, band: .ghz5, channelWidthMHz: 80, transmitRateMbps: 866)
                .panelDetail(quality: String(localized: "Good")),
            token: "kB3xY9pQm2Rt7Wn4Zc1Lda", copied: "ipv4", metered: false),
        network: intel(
            lens: 0, latencyMs: 23, connections: 142, vpnActive: true,
            downHex: 0x0A84FF, upHex: 0xFF9F0A,
            geoShares: [LiveActivityShare(label: "US", percent: 62), LiveActivityShare(label: "DE", percent: 21),
                        LiveActivityShare(label: "Other", percent: 17)]))

    /// The network gone: no breakdowns, no addresses, and the minute's curve
    /// run down to nothing.
    static let offlineState = state(
        offline: true,
        panel: LiveActivityPanel(
            link: String(localized: "Offline"), region: nil, interfaces: [],
            addresses: nil,
            usage: LiveActivityUsage(today: "1.8 GB", week: "9.6 GB", month: "32.4 GB", bars: [6, 30, 100]),
            wifiDetail: nil, token: "kB3xY9pQm2Rt7Wn4Zc1Lda", copied: nil, metered: false),
        network: intel(bearer: "Offline", fadeFrom: 58))

    /// The Apps breakdown on a hotspot, with its warning colour.
    static let appsState = state(
        panel: LiveActivityPanel(
            link: String(localized: "5G Hotspot"), region: "Springfield · US",
            interfaces: [LiveActivityInterfaceRow(name: "en0", kind: String(localized: "Wi-Fi"), address: "192.0.2.10", down: "4.2 MB/s", up: "120 KB/s")],
            addresses: LiveActivityAddresses(ipv4: "192.0.2.10", ipv6: nil, publicIPv4: nil, mac: nil),
            usage: LiveActivityUsage(today: "640 MB", week: "9.6 GB", month: "32.4 GB", bars: [2, 30, 100]),
            wifiDetail: nil, token: "kB3xY9pQm2Rt7Wn4Zc1Lda", copied: nil, metered: true),
        network: intel(
            lens: 1, bearer: "5G Hotspot", metered: true,
            appShares: [LiveActivityShare(label: "Safari", percent: 48), LiveActivityShare(label: "Example App", percent: 31),
                        LiveActivityShare(label: "Other", percent: 21)]))

    /// The reset prompt, asked in place of the session row's reset button.
    static let resetState = state(
        panel: defaultState.panel,
        network: intel(confirmingReset: true))

    /// A long Wi-Fi name with the live figures: the network keeps its row.
    static let longNameState = state(
        panel: LiveActivityPanel(
            link: "Wi-Fi · Example-WiFi Guest Network 5GHz", region: "Springfield · US",
            interfaces: [en0],
            addresses: LiveActivityAddresses(
                ipv4: "192.0.2.10", ipv6: nil, publicIPv4: nil, mac: "02:00:00:00:00:01"),
            usage: LiveActivityUsage(today: "1.8 GB", week: "9.6 GB", month: "32.4 GB", bars: [6, 30, 100]),
            wifiDetail: WiFiSignalInfo(rssi: -67, channel: 6, band: .ghz2_4, transmitRateMbps: 120)
                .panelDetail(quality: String(localized: "Fair")),
            token: "kB3xY9pQm2Rt7Wn4Zc1Lda", copied: nil, metered: false),
        network: intel(latencyMs: 41, connections: 38))
}

/// The capsule's panel as the popover shows it: on a dark translucent
/// surface over the desktop. The system draws the real surface; this is its
/// stand-in for captures, drawn off screen.
struct PanelPreview: View {
    let state: LiveActivityState

    var body: some View {
        CapsulePanel(state: state)
            .background(
                Color(red: 0.10, green: 0.10, blue: 0.11).opacity(0.97),
                in: RoundedRectangle(cornerRadius: Radius.lg, style: .continuous))
            .padding(Space.xl)
            .background(
                LinearGradient(
                    colors: [Color(red: 0.05, green: 0.07, blue: 0.13), Color(red: 0.09, green: 0.11, blue: 0.18)],
                    startPoint: .top, endPoint: .bottom))
            .environment(\.colorScheme, .dark)
    }
}
