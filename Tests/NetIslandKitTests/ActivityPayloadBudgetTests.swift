import Foundation
import Testing

@testable import NetIslandKit

/// The capsule's state has to fit Apple's 4 KB limit on every push. These
/// tests pin the largest state the app can build, and the order in which
/// content goes if one ever doesn't.
@Suite("Live Activity payload budget")
struct ActivityPayloadBudgetTests {
    private let line = LiveActivityState.budgetBytes - LiveActivityState.budgetHeadroom

    /// Three shares — the app's maximum per lens — with labels at the cap.
    private func shares() -> [LiveActivityShare] {
        let label = String(repeating: "x", count: LiveActivityShare.maxLabelCharacters)
        return [
            LiveActivityShare(label: label, percent: 98),
            LiveActivityShare(label: label, percent: 2),
            LiveActivityShare(label: "Other", percent: 0),
        ]
    }

    /// The largest panel the app builds: the row cap of busy IPv6 rows,
    /// three addresses, usage, the Wi-Fi signal on its two lines, both
    /// chips, a token and the "Copied" mark.
    private func fullPanel() -> LiveActivityPanel {
        LiveActivityPanel(
            link: "Wi-Fi · Example-WiFi", region: "Springfield · US",
            interfaces: (0..<LiveActivityPanel.maxInterfaceRows).map { index in
                LiveActivityInterfaceRow(
                    name: "utun1\(index)", kind: "Ethernet",
                    address: "2001:db8:34:5678:9abc:def0:1234:5678",
                    down: "999.9 Mbps", up: "999.9 Mbps")
            },
            addresses: LiveActivityAddresses(
                ipv4: "192.168.255.255", ipv6: "2001:db8:34:5678:9abc:def0:1234:5678",
                publicIPv4: "203.0.113.255", mac: "02:00:00:00:00:01"),
            usage: LiveActivityUsage(today: "1023.9 GB", week: "1023.9 GB", month: "1023.9 GB",
                                     bars: [100, 80, 60]),
            wifiDetail: "-40 dBm · 极佳 · 866 Mbps\nCh 149 · 5 GHz · 80 MHz",
            token: String(repeating: "k", count: 22), copied: "ipv6", metered: true)
    }

    /// Just under a gigabyte a second, in KB/s: the widest a graph sample
    /// gets before it costs a seventh digit.
    private static let widestSixDigitKB = 999_999

    /// The largest state the app can push below a gigabyte a second: every
    /// speed at its widest, a notice on top, a full graph of six-digit
    /// samples, the two direction hues, three shares in each lens, and the
    /// full panel.
    private func fullState() -> LiveActivityState {
        LiveActivityState(
            down: "1023.9", downUnit: "KB/s", up: "1023.9", upUnit: "KB/s",
            compactDown: "999.9", compactDownUnit: "M", compactUp: "999.9", compactUpUnit: "M",
            unit: "KB/s", minimalArrow: "↓", minimalDigits: "999", minimalUnit: "M",
            offline: false,
            notice: LiveActivityNotice(kind: "wifi", word: String(repeating: "名", count: 12), warning: false),
            panel: fullPanel(),
            network: LiveActivityNetworkIntel(
                bearer: "5G Hotspot", bearerMetered: true, vpnActive: true,
                vpnInterface: "utun107", vpnPercent: 100, latencyMs: 999,
                latencyRange: "999–999 ms ±999", latencySpike: true, activeConnections: 99999,
                lens: 3, confirmingReset: true, sessionSince: "23:59",
                totalDown: "1023.9 GB", totalUp: "1023.9 GB",
                graphDown: Array(repeating: Self.widestSixDigitKB, count: 73),
                graphUp: Array(repeating: Self.widestSixDigitKB, count: 73),
                graphTick: 9_999_999, graphStep: 5, graphCeiling: 9_999_999,
                accentHex: 0xFFFFFF, peakText: "1023.9 GB/s", sampleIntervalSeconds: 5,
                downHex: 0x0A84FF, upHex: 0xFF9F0A, breakdownsAvailable: true,
                geoShares: shares(), appShares: shares(), domainShares: shares(), protocolShares: shares()))
    }

    /// Graph samples are never dropped, so they can push a state just past
    /// the line without touching anything a drop could take.
    private func fill(_ state: inout LiveActivityState, over target: Int) {
        while state.encodedByteCount <= target {
            state.network?.graphDown.append(0)
        }
    }

    /// One line saying which content a state still has, for failure messages
    /// that would otherwise print several kilobytes of state.
    private func sketch(_ state: LiveActivityState) -> String {
        guard let panel = state.panel else { return "no panel" }
        let rows = panel.interfaces
        return [
            "wifiDetail=\(panel.wifiDetail != nil)",
            "rowAddresses=\(rows.contains { $0.address != nil })", "rows=\(rows.count)",
            "app=\(state.network?.appShares.count ?? 0)", "domain=\(state.network?.domainShares.count ?? 0)",
            "protocol=\(state.network?.protocolShares.count ?? 0)", "geo=\(state.network?.geoShares.count ?? 0)",
            "addresses=\(panel.addresses != nil)", "usage=\(panel.usage != nil)",
            "chips=\(panel.link != nil)",
        ].joined(separator: " ")
    }

    @Test("A typical state is far below the limit")
    func typicalStateIsSmall() {
        let state = LiveActivityState(
            down: "18.6", downUnit: "MB/s", up: "3.1", upUnit: "KB/s",
            compactDown: "18.6", compactDownUnit: "M", compactUp: "3.1", compactUpUnit: "K",
            unit: "MB/s", minimalArrow: "↓", minimalDigits: "18.6", minimalUnit: "M",
            offline: false, notice: nil,
            panel: LiveActivityPanel(
                link: "Wi-Fi · Example-WiFi", region: "Springfield · US",
                interfaces: [LiveActivityInterfaceRow(name: "en0", kind: "Wi-Fi", address: "192.0.2.10", down: "18.6M", up: "3.1K")],
                addresses: LiveActivityAddresses(ipv4: "192.0.2.10", ipv6: nil, publicIPv4: nil),
                usage: LiveActivityUsage(today: "1.8 GB", week: "9.6 GB", month: "32.4 GB"),
                wifiDetail: nil, token: "a1b2c3d4e5f6a7b8c9d0e1f2", copied: nil, metered: false),
            network: LiveActivityNetworkIntel(
                bearer: "Wi-Fi", bearerMetered: false, vpnActive: false, vpnInterface: "", vpnPercent: 0,
                latencyMs: nil, latencyRange: "", latencySpike: false, activeConnections: 0,
                lens: 0, confirmingReset: false, sessionSince: "boot", totalDown: "2.4 GB", totalUp: "860 MB",
                graphDown: Array(repeating: 0, count: 73), graphUp: Array(repeating: 0, count: 73),
                geoShares: [], appShares: [], domainShares: [], protocolShares: []))
        #expect(state.encodedByteCount < 1500)
    }

    @Test("The largest state the app can build fits without trimming")
    func largestStateFitsUntouched() {
        let full = fullState()
        #expect(full.fitsBudget)
        #expect(full.trimmedForBudget() == full)
        // With room to spare, so a small field added later can't use it all.
        #expect(full.encodedByteCount <= line - 64, "full state is \(full.encodedByteCount) B, line is \(line)")
    }

    @Test("A gigabyte a second and more costs the Wi-Fi detail line, and nothing else")
    func sevenDigitGraphsOnlyLoseWiFiDetail() {
        var fast = fullState()
        fast.network?.graphDown = Array(repeating: 9_999_999, count: 73)
        fast.network?.graphUp = Array(repeating: 9_999_999, count: 73)
        #expect(!fast.fitsBudget, "the fixture is not oversized")

        let trimmed = fast.trimmedForBudget()
        #expect(trimmed.fitsBudget)
        var expected = fast
        expected.panel?.wifiDetail = nil
        let matches = trimmed == expected
        #expect(matches, "more than the Wi-Fi detail went: \(sketch(trimmed))")
    }

    @Test("Usage bars are relative to the largest figure, and empty figures show none")
    func usageBars() {
        #expect(LiveActivityUsage.barPercents(today: 1.8e9, week: 9.6e9, month: 32.4e9) == [6, 30, 100])
        // A month that just began: today is the largest.
        #expect(LiveActivityUsage.barPercents(today: 5e8, week: 5e8, month: 5e8) == [100, 100, 100])
        // Nothing today: no bar, and no crash on an all-zero ledger.
        #expect(LiveActivityUsage.barPercents(today: 0, week: 4e9, month: 4e9) == [0, 100, 100])
        #expect(LiveActivityUsage.barPercents(today: 0, week: 0, month: 0) == [0, 0, 0])
        // A figure with traffic is never too small to see.
        #expect(LiveActivityUsage.barPercents(today: 1e6, week: 0, month: 1e12) == [3, 0, 100])
    }

    @Test("Breakdown labels are capped where they are built")
    func labelsAreCappedWhereBuilt() {
        let share = LiveActivityShare(label: String(repeating: "x", count: 256), percent: 50)
        #expect(share.label.count == LiveActivityShare.maxLabelCharacters)
    }

    @Test("An old archive keeps its long labels until the state needs the room")
    func archivedLabelsAreCutOnlyWhenOverBudget() throws {
        // Decoding goes around the initializer that caps labels.
        let archived = Data(#"{"label":"\#(String(repeating: "z", count: 300))","percent":1}"#.utf8)
        let decoded = try JSONDecoder().decode(LiveActivityShare.self, from: archived)
        #expect(decoded.label.count == 300)

        // A state that fits is returned exactly as it came in.
        var small = fullState()
        small.network?.appShares = [decoded]
        small.network?.domainShares = []
        small.network?.protocolShares = []
        small.network?.geoShares = []
        small.panel = nil
        #expect(small.fitsBudget)
        #expect(small.trimmedForBudget() == small)

        // An oversized one gets the label cut and loses nothing else.
        var bulky = fullState()
        bulky.network?.appShares = [decoded]
        #expect(!bulky.fitsBudget)
        let trimmed = bulky.trimmedForBudget()
        #expect(trimmed.fitsBudget)
        #expect(trimmed.network?.appShares.first?.label.count == LiveActivityShare.maxLabelCharacters)
        #expect(trimmed.network?.appShares.first?.percent == 1)
        var expected = bulky
        expected.network?.appShares = [LiveActivityShare(label: String(repeating: "z", count: 300), percent: 1)]
        #expect(trimmed == expected)
    }

    @Test("Oversized text is cut before anything is dropped")
    func oversizedTextIsCutFirst() {
        let base = fullState()
        let fields: [(name: String, write: (inout LiveActivityState, String) -> Void, length: (LiveActivityState) -> Int?)] = [
            ("link chip", { $0.panel?.link = $1 }, { $0.panel?.link?.count }),
            ("region chip", { $0.panel?.region = $1 }, { $0.panel?.region?.count }),
            ("Wi-Fi signal", { $0.panel?.wifiDetail = $1 }, { $0.panel?.wifiDetail?.count }),
            ("IPv6 address", { $0.panel?.addresses?.ipv6 = $1 }, { $0.panel?.addresses?.ipv6?.count }),
            ("row address", { $0.panel?.interfaces[0].address = $1 }, { $0.panel?.interfaces.first?.address?.count }),
            ("notice word", { $0.notice?.word = $1 }, { $0.notice?.word.count }),
        ]
        let long = String(repeating: "w", count: 300)
        let cut = String(repeating: "w", count: 64)
        for field in fields {
            var state = base
            field.write(&state, long)
            var expected = base
            field.write(&expected, cut)

            #expect(!state.fitsBudget, "\(field.name): the fixture is not oversized")
            let trimmed = state.trimmedForBudget()
            #expect(field.length(trimmed) == 64, "\(field.name) is not cut to 64")
            let matches = trimmed == expected
            #expect(matches, "\(field.name): \(sketch(trimmed))")
        }
    }

    @Test("Rows beyond the cap go first, and nothing else")
    func rowsBeyondTheCapGoFirst() {
        let base = fullState()
        var state = base
        state.panel?.interfaces += (0..<2).map { index in
            LiveActivityInterfaceRow(name: "utun9\(index)", kind: "VPN", address: "10.0.0.\(index)", down: "1K", up: nil)
        }
        #expect(!state.fitsBudget)
        let trimmed = state.trimmedForBudget()
        #expect(trimmed.fitsBudget)
        #expect(trimmed.panel?.interfaces.count == LiveActivityPanel.maxInterfaceRows)
        // Exactly the state the app would have built.
        let same = trimmed == base
        #expect(same, "trimming changed more than the extra rows")
    }

    @Test("Content goes in this order: the Wi-Fi signal, row addresses, the breakdown, rows, addresses, chips, the panel")
    func dropsFollowTheOrder() {
        // Each step starts from the previous step's result, pushed just
        // over the line again with graph samples that nothing drops.
        var state = fullState()

        func expectNext(_ name: String, over margin: Int = 0, dropping drop: (inout LiveActivityState) -> Void) {
            fill(&state, over: line + margin)
            var expected = state
            drop(&expected)
            let trimmed = state.trimmedForBudget()
            #expect(trimmed.fitsBudget, "after \"\(name)\" the state is still over the line")
            let matches = trimmed == expected
            #expect(matches, "after \"\(name)\": \(sketch(trimmed))")
            state = trimmed
        }

        expectNext("the Wi-Fi signal") { $0.panel?.wifiDetail = nil }
        expectNext("row addresses") { state in
            guard var panel = state.panel else { return }
            panel.interfaces = panel.interfaces.map { row in
                var row = row
                row.address = nil
                return row
            }
            state.panel = panel
        }
        expectNext("app, domain and protocol lenses") { state in
            state.network?.appShares = []
            state.network?.domainShares = []
            state.network?.protocolShares = []
        }
        expectNext("region lens") { $0.network?.geoShares = [] }
        // A row without its address is about 65 bytes: 100 over the line
        // takes the last two.
        expectNext("rows from the bottom", over: 100) { state in
            var rows: [LiveActivityInterfaceRow] = state.panel?.interfaces ?? []
            rows.removeLast(2)
            state.panel?.interfaces = rows
        }
        // Four rows are about 260 bytes: 300 over the line takes them all,
        // then the address list and usage.
        expectNext("the address list and usage", over: 300) { state in
            state.panel?.interfaces = []
            state.panel?.addresses = nil
            state.panel?.usage = nil
        }
        expectNext("the chips") { state in
            state.panel?.link = nil
            state.panel?.region = nil
        }
        expectNext("the panel itself") { $0.panel = nil }
        #expect(state.notice != nil)
        #expect(state.network?.graphDown.isEmpty == false)
    }

    @Test("Speeds, the notice, the offline flag and the graph survive anything")
    func essentialsAlwaysSurvive() {
        var state = fullState()
        // Far more rows and longer labels than the app sends, to force
        // every drop at once.
        state.panel?.interfaces = (0..<400).map { index in
            LiveActivityInterfaceRow(name: "utun\(index)", kind: "VPN", address: "10.0.0.\(index)", down: "1K", up: "1K")
        }
        state.network?.appShares = (0..<50).map { _ in
            LiveActivityShare(label: String(repeating: "z", count: 300), percent: 1)
        }
        state.offline = true
        #expect(!state.fitsBudget)

        let trimmed = state.trimmedForBudget()
        #expect(trimmed.fitsBudget)
        #expect(trimmed.encodedByteCount <= line)
        #expect(trimmed.down == state.down)
        #expect(trimmed.up == state.up)
        #expect(trimmed.notice == state.notice)
        #expect(trimmed.offline)
        #expect(trimmed.network?.graphDown == state.network?.graphDown)
        #expect(trimmed.network?.graphUp == state.network?.graphUp)
        #expect(trimmed.network?.bearer == state.network?.bearer)
    }

    @Test("An activity archived before the notice and panel existed still decodes")
    func archivedStateDecodes() throws {
        let json = """
        {"down":"18.6","downUnit":"MB/s","up":"3.1","upUnit":"KB/s","unit":"MB/s","offline":false}
        """
        let state = try JSONDecoder().decode(LiveActivityState.self, from: Data(json.utf8))
        #expect(state.notice == nil)
        #expect(state.panel == nil)
        #expect(state.pillDown == "18.6")
    }

    @Test("An archive from when the panel still carried the Wi-Fi name decodes without it")
    func archivedWiFiNameIsIgnored() throws {
        let object = try #require(
            JSONSerialization.jsonObject(with: JSONEncoder().encode(fullPanel())) as? [String: Any])
        var withName = object
        withName["wifiName"] = "Example-WiFi"
        let decoded = try JSONDecoder().decode(
            LiveActivityPanel.self, from: JSONSerialization.data(withJSONObject: withName))
        #expect(decoded == fullPanel())
    }

    @Test("An archive from before the breakdown tabs were announced decodes, and offers none")
    func archivedBreakdownsDecode() throws {
        let json = """
        {"bearer":"Wi-Fi","bearerMetered":false,"vpnActive":false,"vpnInterface":"","vpnPercent":0,"latencyRange":"","latencySpike":false,"activeConnections":0,"lens":1,"confirmingReset":false,"sessionSince":"boot","totalDown":"0 B","totalUp":"0 B","graphDown":[],"graphUp":[],"geoShares":[],"appShares":[],"domainShares":[],"protocolShares":[]}
        """
        let intel = try JSONDecoder().decode(LiveActivityNetworkIntel.self, from: Data(json.utf8))
        #expect(intel.breakdownsAvailable == nil)
        // No tab is a dead end: without the app's word, there are no tabs.
        #expect(!intel.offersBreakdownTabs)
        #expect(fullState().network?.offersBreakdownTabs == true)
    }

    @Test("Nil optional fields are left out of the encoded state")
    func nilsAreNotEncoded() throws {
        var panel = fullPanel()
        panel.copied = nil
        let state = LiveActivityState(
            down: "1", downUnit: nil, up: "1", upUnit: nil, compactDown: nil, compactDownUnit: nil,
            compactUp: nil, compactUpUnit: nil, unit: "KB/s", minimalArrow: nil, minimalDigits: nil,
            minimalUnit: nil, offline: false, notice: nil, panel: panel)
        let text = String(decoding: try JSONEncoder().encode(state), as: UTF8.self)
        #expect(!text.contains("notice"))
        #expect(!text.contains("network"))
        #expect(text.contains("token"))
        #expect(!text.contains("copied"))
    }
}
