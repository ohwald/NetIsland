import Foundation

/// One slice of a traffic breakdown ("Chrome", 48). Part of the single
/// wire-format payload shared between `NetIsland` (via `NetIslandKit`) and
/// the standalone `NetIslandActivity.appex` widget extension (compiled
/// directly into the appex by `build.sh`). Pure Foundation only — compiles
/// on every macOS SDK without importing ActivityKit.
public struct LiveActivityShare: Codable, Hashable, Sendable {
    /// A lens row shows a label and its percentage on one truncated line,
    /// so the tail of a long name was never visible anyway. App and domain
    /// names have no natural length, and unbounded ones overflowed the 4 KB
    /// limit; this cap is what keeps a worst-case state small.
    public static let maxLabelCharacters = 20

    public var label: String
    public var percent: Int

    public init(label: String, percent: Int) {
        self.label = String(label.prefix(Self.maxLabelCharacters))
        self.percent = percent
    }
}

/// Network-intelligence payload for the expanded Dynamic Island / menu-bar
/// Live Activity popover. All fields added after the initial release are
/// optional so WidgetKit can re-decode archived activities cleanly.
public struct LiveActivityNetworkIntel: Codable, Hashable, Sendable {
    public var bearer: String
    public var bearerMetered: Bool
    public var vpnActive: Bool
    public var vpnInterface: String
    public var vpnPercent: Int
    public var latencyMs: Int?
    public var latencyRange: String
    public var latencySpike: Bool
    public var activeConnections: Int
    public var lens: Int
    public var confirmingReset: Bool
    public var sessionSince: String
    public var totalDown: String
    public var totalUp: String
    public var graphDown: [Int]
    public var graphUp: [Int]
    /// Sample count when the push was made; combined with ring capacity it
    /// places every slot in the capsule's sliding graph conveyor.
    public var graphTick: Int?
    /// Samples elapsed since the previous push so the slide moves 1 slot/s.
    public var graphStep: Int?
    /// Sticky quantized axis ceiling in KB/s, computed in the model.
    public var graphCeiling: Int?
    /// User's chosen accent RGB hex from Settings > Appearance (nil = system blue).
    public var accentHex: UInt32?
    /// The speed theme's download and upload hues for dark surfaces
    /// (Settings > Appearance > Speed colors). Nil on older payloads, which
    /// the capsule drew with the accent and a fixed green. Equal hues mean
    /// the Ink theme, whose curves keep the accent and a plain second line.
    public var downHex: UInt32?
    public var upHex: UInt32?
    /// False — or nil, from an app older than this field — when only the
    /// Route breakdown has data behind it: a store build, or the nettop
    /// sampler switched off. The panel then shows no tab bar, so no tab is
    /// a dead end.
    public var breakdownsAvailable: Bool?
    /// Formatted peak speed matching the user's `SpeedUnit` preference (e.g.
    /// "940.0 Mbps" or "18.4 MB/s"); nil on older payloads falls back locally.
    public var peakText: String?
    /// Sampling cadence in seconds (1, 3, or 5); nil defaults to 1 s.
    public var sampleIntervalSeconds: Int?
    public var geoShares: [LiveActivityShare]
    public var appShares: [LiveActivityShare]
    public var domainShares: [LiveActivityShare]
    public var protocolShares: [LiveActivityShare]

    public init(
        bearer: String,
        bearerMetered: Bool,
        vpnActive: Bool,
        vpnInterface: String,
        vpnPercent: Int,
        latencyMs: Int?,
        latencyRange: String,
        latencySpike: Bool,
        activeConnections: Int,
        lens: Int,
        confirmingReset: Bool,
        sessionSince: String,
        totalDown: String,
        totalUp: String,
        graphDown: [Int],
        graphUp: [Int],
        graphTick: Int? = nil,
        graphStep: Int? = nil,
        graphCeiling: Int? = nil,
        accentHex: UInt32? = nil,
        peakText: String? = nil,
        sampleIntervalSeconds: Int? = nil,
        downHex: UInt32? = nil,
        upHex: UInt32? = nil,
        breakdownsAvailable: Bool? = nil,
        geoShares: [LiveActivityShare],
        appShares: [LiveActivityShare],
        domainShares: [LiveActivityShare],
        protocolShares: [LiveActivityShare]
    ) {
        self.bearer = bearer
        self.bearerMetered = bearerMetered
        self.vpnActive = vpnActive
        self.vpnInterface = vpnInterface
        self.vpnPercent = vpnPercent
        self.latencyMs = latencyMs
        self.latencyRange = latencyRange
        self.latencySpike = latencySpike
        self.activeConnections = activeConnections
        self.lens = lens
        self.confirmingReset = confirmingReset
        self.sessionSince = sessionSince
        self.totalDown = totalDown
        self.totalUp = totalUp
        self.graphDown = graphDown
        self.graphUp = graphUp
        self.graphTick = graphTick
        self.graphStep = graphStep
        self.graphCeiling = graphCeiling
        self.accentHex = accentHex
        self.peakText = peakText
        self.sampleIntervalSeconds = sampleIntervalSeconds
        self.downHex = downHex
        self.upHex = upHex
        self.breakdownsAvailable = breakdownsAvailable
        self.geoShares = geoShares
        self.appShares = appShares
        self.domainShares = domainShares
        self.protocolShares = protocolShares
    }

    /// Whether the panel offers the tabs that pick a breakdown: only when
    /// the Apps, Domains and Protocols ones have data behind them.
    public var offersBreakdownTabs: Bool { breakdownsAvailable == true }

    /// Compact span label for the 60-sample window (e.g. "60 s", "3 m", "5 m").
    public var windowSpanLabel: String {
        Self.formatWindowSpan(seconds: max(sampleIntervalSeconds ?? 1, 1) * 60)
    }

    /// Left-edge axis label for the 60-sample sparkline (e.g. "-60 s", "-3 m").
    public var windowLeftLabel: String { "-\(windowSpanLabel)" }

    /// Midpoint axis label for the 60-sample sparkline (e.g. "-30 s", "-90 s", "-2.5 m").
    public var windowMidLabel: String {
        let half = max(sampleIntervalSeconds ?? 1, 1) * 30
        if half < 120 { return "-\(half) s" }
        if half % 60 == 0 { return "-\(half / 60) m" }
        return String(format: "-%.1f m", Double(half) / 60.0)
    }

    public static func formatWindowSpan(seconds: Int) -> String {
        if seconds >= 120, seconds % 60 == 0 { return "\(seconds / 60) m" }
        return "\(seconds) s"
    }
}

/// One interface row in the capsule panel: name, what it is, its address,
/// and the speed it carries right now.
public struct LiveActivityInterfaceRow: Codable, Hashable, Sendable {
    /// "en0"
    public var name: String
    /// "Wi-Fi", "Ethernet" or "VPN" — localized by the app, shown as is.
    public var kind: String
    /// First address, IPv4 preferred. Nil for a tunnel with no address.
    public var address: String?
    /// Compact speeds, already formatted ("18.6M", "3.1K"). Idle rows send nil.
    public var down: String?
    public var up: String?

    public init(name: String, kind: String, address: String?, down: String?, up: String?) {
        self.name = name
        self.kind = kind
        self.address = address
        self.down = down
        self.up = up
    }
}

/// The addresses the panel lists, each one tap-to-copy through
/// `netisland://copy/<name>?k=<token>`. A name ("ipv4", "ipv6", "public")
/// only picks a value the app looks up itself, so no URL can put arbitrary
/// text on the clipboard.
public struct LiveActivityAddresses: Codable, Hashable, Sendable {
    /// The Mac's LAN address ("192.0.2.10").
    public var ipv4: String?
    /// A global-unicast address, if the network has one.
    public var ipv6: String?
    /// From the opt-in public-IP lookup.
    public var publicIPv4: String?
    /// The headline interface's hardware address, for a network interface.
    public var mac: String?

    public init(ipv4: String?, ipv6: String?, publicIPv4: String?, mac: String? = nil) {
        self.ipv4 = ipv4
        self.ipv6 = ipv6
        self.publicIPv4 = publicIPv4
        self.mac = mac
    }
}

/// Daily, weekly and monthly traffic, already formatted.
public struct LiveActivityUsage: Codable, Hashable, Sendable {
    public var today: String
    public var week: String
    public var month: String
    /// How full the bar under each figure is, today, week and month, 0–100,
    /// with the largest of the three full. Nil on payloads from before the bars.
    public var bars: [Int]?

    public init(today: String, week: String, month: String, bars: [Int]? = nil) {
        self.today = today
        self.week = week
        self.month = month
        self.bars = bars
    }

    /// How full the three bars are for today's, this week's and this month's
    /// bytes: the largest is 100, the others follow it, and nothing above 0
    /// sits below 3, so a figure with traffic always shows a mark.
    public static func barPercents(today: Double, week: Double, month: Double) -> [Int] {
        let largest = max(today, week, month, 1)
        func percent(_ bytes: Double) -> Int { bytes <= 0 ? 0 : max(3, Int((bytes / largest * 100).rounded())) }
        return [percent(today), percent(week), percent(month)]
    }
}

/// A short notice the capsule shows in place of its speeds, for a few
/// seconds. `kind` is a raw machine value; the word is localized by the app
/// and travels ready to render.
public struct LiveActivityNotice: Codable, Hashable, Sendable {
    /// "recovered", "bearer", "wifi", "vpn".
    public var kind: String
    /// The word the capsule shows ("Recovered", "以太网").
    public var word: String
    /// True for the ones that need attention: always with an icon and a word.
    public var warning: Bool

    public init(kind: String, word: String, warning: Bool) {
        self.kind = kind
        self.word = word
        self.warning = warning
    }
}

/// What the capsule's expanded panel shows beyond speeds and the graph.
public struct LiveActivityPanel: Codable, Hashable, Sendable {
    /// Rows the app sends at most. A Mac rarely has more than two or three
    /// interfaces that moved, and six busy ones still fit the budget.
    public static let maxInterfaceRows = 6

    /// Link chip ("Wi-Fi · Example-WiFi") and region chip ("Springfield · US").
    public var link: String?
    public var region: String?
    public var interfaces: [LiveActivityInterfaceRow]
    public var addresses: LiveActivityAddresses?
    public var usage: LiveActivityUsage?
    /// The Wi-Fi signal on two fixed lines, when the person turned the
    /// details on. The network's name is not repeated here: the link chip
    /// shows it, and one line of the panel cannot hold name and signal.
    public var wifiDetail: String?
    /// Authenticates what the panel's buttons ask the app to do —
    /// `netisland://quit?k=<token>`, `netisland://copy/ipv4?k=<token>`.
    /// Random for every activity and never reused: the app acts only on a
    /// request that carries its current token, so a web page or another app
    /// can't quit NetIsland or replace the clipboard by opening a URL.
    public var token: String?
    /// The address row that just showed "Copied" ("ipv4", "ipv6" or
    /// "public"); nil the rest of the time.
    public var copied: String?
    /// True when the network is metered (a phone hotspot).
    public var metered: Bool

    public init(
        link: String?, region: String?, interfaces: [LiveActivityInterfaceRow],
        addresses: LiveActivityAddresses?, usage: LiveActivityUsage?,
        wifiDetail: String?, token: String?, copied: String?,
        metered: Bool
    ) {
        self.link = link
        self.region = region
        self.interfaces = interfaces
        self.addresses = addresses
        self.usage = usage
        self.wifiDetail = wifiDetail
        self.token = token
        self.copied = copied
        self.metered = metered
    }
}

/// Top-level `ActivityAttributes.ContentState` shared verbatim by app and appex.
/// Backwards-compatible: every field added beyond `down`/`up`/`unit`/`offline`
/// is optional so WidgetKit can decode older archived activities cleanly.
public struct LiveActivityState: Codable, Hashable, Sendable {
    public var down: String
    public var downUnit: String?
    public var up: String
    public var upUnit: String?
    public var compactDown: String?
    public var compactDownUnit: String?
    public var compactUp: String?
    public var compactUpUnit: String?
    public var unit: String
    public var minimalArrow: String?
    public var minimalDigits: String?
    public var minimalUnit: String?
    public var offline: Bool
    public var network: LiveActivityNetworkIntel?
    /// A short notice replacing the compact speeds for a few seconds.
    public var notice: LiveActivityNotice?
    /// The expanded panel's content beyond speeds and the graph.
    public var panel: LiveActivityPanel?

    public var resolvedDownUnit: String { downUnit ?? unit }
    public var resolvedUpUnit: String { upUnit ?? unit }
    public var shortDownUnit: String { compactDownUnit ?? resolvedDownUnit.first.map(String.init) ?? "K" }
    public var shortUpUnit: String { compactUpUnit ?? resolvedUpUnit.first.map(String.init) ?? "K" }
    public var pillDown: String { compactDown ?? down }
    public var pillUp: String { compactUp ?? up }

    /// Apple's limit on a Live Activity's combined static and dynamic data.
    public static let budgetBytes = 4096
    /// Room kept free for the attribute and for whatever the system adds
    /// around the state. A margin, not a measured overhead.
    public static let budgetHeadroom = 384

    public init(
        down: String,
        downUnit: String?,
        up: String,
        upUnit: String?,
        compactDown: String?,
        compactDownUnit: String?,
        compactUp: String?,
        compactUpUnit: String?,
        unit: String,
        minimalArrow: String?,
        minimalDigits: String?,
        minimalUnit: String?,
        offline: Bool,
        notice: LiveActivityNotice? = nil,
        panel: LiveActivityPanel? = nil,
        network: LiveActivityNetworkIntel? = nil
    ) {
        self.down = down
        self.downUnit = downUnit
        self.up = up
        self.upUnit = upUnit
        self.compactDown = compactDown
        self.compactDownUnit = compactDownUnit
        self.compactUp = compactUp
        self.compactUpUnit = compactUpUnit
        self.unit = unit
        self.minimalArrow = minimalArrow
        self.minimalDigits = minimalDigits
        self.minimalUnit = minimalUnit
        self.offline = offline
        self.notice = notice
        self.panel = panel
        self.network = network
    }

    /// Bytes this state takes once encoded for the system.
    public var encodedByteCount: Int {
        (try? JSONEncoder().encode(self).count) ?? .max
    }

    /// True when the encoded state fits Apple's 4 KB limit with room to
    /// spare.
    public var fitsBudget: Bool {
        encodedByteCount <= Self.budgetBytes - Self.budgetHeadroom
    }

    /// This state with its content removed, least missed first, until it
    /// fits. Speeds, the notice, the offline flag and the graph always stay.
    public func trimmedForBudget() -> LiveActivityState {
        if fitsBudget { return self }
        var next = Self.cappingText(in: self)
        for drop in Self.drops {
            if next.fitsBudget { return next }
            drop(&next)
        }
        if next.fitsBudget { return next }
        // Last resort: the whole panel goes. Speeds, the notice, the offline
        // flag and the graph stay.
        next.panel = nil
        return next
    }

    /// Text the app formats or relays is cut to this many characters once a
    /// state is over the line. Real values are far shorter — an SSID is 32
    /// bytes at most, an IPv6 address 45 characters — so only a bug or an
    /// old archive ever gets cut.
    private static let textCap = 64

    private static func capped(_ text: String) -> String {
        String(text.prefix(textCap))
    }

    /// Cuts every text field down to its cap, and breakdown labels that came
    /// in through an old archive down to `LiveActivityShare.maxLabelCharacters`
    /// (decoding an archive bypasses the initializer that caps them).
    private static func cappingText(in state: LiveActivityState) -> LiveActivityState {
        var next = state
        if var notice = next.notice {
            notice.word = capped(notice.word)
            next.notice = notice
        }
        if var panel = next.panel {
            panel.link = panel.link.map(capped)
            panel.region = panel.region.map(capped)
            panel.wifiDetail = panel.wifiDetail.map(capped)
            panel.interfaces = panel.interfaces.map { row in
                var row = row
                row.address = row.address.map(capped)
                return row
            }
            if let list = panel.addresses {
                panel.addresses = LiveActivityAddresses(
                    ipv4: list.ipv4.map(capped),
                    ipv6: list.ipv6.map(capped),
                    publicIPv4: list.publicIPv4.map(capped),
                    mac: list.mac.map(capped))
            }
            next.panel = panel
        }
        if var intel = next.network {
            func relabel(_ shares: [LiveActivityShare]) -> [LiveActivityShare] {
                shares.map { LiveActivityShare(label: $0.label, percent: $0.percent) }
            }
            intel.geoShares = relabel(intel.geoShares)
            intel.appShares = relabel(intel.appShares)
            intel.domainShares = relabel(intel.domainShares)
            intel.protocolShares = relabel(intel.protocolShares)
            next.network = intel
        }
        return next
    }

    /// What goes, in the order a person misses it least. Written as
    /// closures: this file is also compiled into the capsule's extension
    /// by bare `swiftc`, in Swift 5 mode, where a bare function reference is
    /// not `Sendable`.
    private static let drops: [@Sendable (inout LiveActivityState) -> Void] = [
        { dropRowsBeyondTheCap(&$0) },
        { dropWiFiDetail(&$0) },
        { dropRowAddresses(&$0) },
        { dropAppDomainAndProtocolShares(&$0) },
        { dropGeoShares(&$0) },
        { dropRowsFromTheBottom(&$0) },
        { dropAddressesAndUsage(&$0) },
        { dropChips(&$0) },
    ]

    private static func dropRowsBeyondTheCap(_ state: inout LiveActivityState) {
        guard var panel = state.panel, panel.interfaces.count > LiveActivityPanel.maxInterfaceRows else { return }
        panel.interfaces.removeLast(panel.interfaces.count - LiveActivityPanel.maxInterfaceRows)
        state.panel = panel
    }

    private static func dropWiFiDetail(_ state: inout LiveActivityState) {
        state.panel?.wifiDetail = nil
    }

    /// Rows keep their name, kind and speeds; only the address column goes.
    private static func dropRowAddresses(_ state: inout LiveActivityState) {
        guard var panel = state.panel else { return }
        panel.interfaces = panel.interfaces.map { row in
            var row = row
            row.address = nil
            return row
        }
        state.panel = panel
    }

    private static func dropAppDomainAndProtocolShares(_ state: inout LiveActivityState) {
        guard var intel = state.network else { return }
        intel.appShares = []
        intel.domainShares = []
        intel.protocolShares = []
        state.network = intel
    }

    private static func dropGeoShares(_ state: inout LiveActivityState) {
        guard var intel = state.network else { return }
        intel.geoShares = []
        state.network = intel
    }

    private static func dropRowsFromTheBottom(_ state: inout LiveActivityState) {
        while !state.fitsBudget, (state.panel?.interfaces.isEmpty ?? true) == false {
            state.panel?.interfaces.removeLast()
        }
    }

    private static func dropAddressesAndUsage(_ state: inout LiveActivityState) {
        guard var panel = state.panel else { return }
        panel.addresses = nil
        panel.usage = nil
        state.panel = panel
    }

    private static func dropChips(_ state: inout LiveActivityState) {
        guard var panel = state.panel else { return }
        panel.link = nil
        panel.region = nil
        state.panel = panel
    }
}
