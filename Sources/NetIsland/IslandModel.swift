import AppKit
import CoreWLAN
import Foundation
import Network
import Observation
import NetIslandKit

/// One graph sample: bytes per second for the displayed interface.
struct SpeedSample: Sendable, Equatable {
    var down: Double
    var up: Double
}

/// Samples interface counters and publishes the network's speed to the
/// capsule in the menu bar. The capsule renders only after the first
/// complete sample pair — no placeholder flash.
@MainActor
@Observable
final class IslandModel {
    /// The app's one sampling engine. It used to belong to the island's
    /// window controller, which started it from `show()` — a capsule that
    /// needs no window must not depend on one being on screen.
    static let shared = IslandModel()

    private(set) var isReady = false
    /// Bytes per second, download (received) and upload (sent).
    private(set) var download = 0.0
    private(set) var upload = 0.0
    private(set) var interfaceName = ""
    /// Interfaces that have carried traffic this session, by name — the
    /// capsule panel's rows.
    private(set) var interfaces: [InterfaceSpeed] = []
    /// Cumulative bytes across non-hidden interfaces, minus the reset
    /// baseline: since boot until a reset, then since that reset.
    private(set) var totalsIn: Double = 0
    private(set) var totalsOut: Double = 0
    /// When the totals were last zeroed (nil = counting since boot).
    private(set) var totalsResetDate: Date?
    /// Persistent local usage totals across reboots (daily / weekly / monthly).
    private(set) var usageToday = UsageSummary()
    private(set) var usageWeek = UsageSummary()
    private(set) var usageMonth = UsageSummary()
    private(set) var usageBillingStartDay: Int = 1
    @ObservationIgnored private var usageLedger = UsageLedger()
    @ObservationIgnored private var lastUsageSave: Date = .distantPast
    /// Display speed unit (auto bytes, fixed KB/s, fixed MB/s, or auto bits Mbps).
    private(set) var speedUnit: SpeedUnit = .autoBytes
    /// Core sysctl polling cadence (1 s / 3 s / 5 s).
    private(set) var refreshInterval: RefreshInterval = .oneSecond
    /// Opt-in Wi-Fi signal details (default OFF — zero CoreWLAN/Location popups).
    private(set) var wifiSignalEnabled: Bool = false
    private(set) var wifiSignal: WiFiSignalInfo?
    @ObservationIgnored private var wifiPollCounter = 0
    /// Keeps on-demand `nettop` awake for 60 s after a Live Activity lens tap.
    @ObservationIgnored private var lensDemandTask: Task<Void, Never>?
    /// The kernel counters at the last reset (persisted). Raw totals below
    /// the baseline mean the kernel reset (reboot, interface reattach) —
    /// the baseline re-anchors there so the display never goes negative.
    @ObservationIgnored private var totalsBaselineIn: Double = 0
    @ObservationIgnored private var totalsBaselineOut: Double = 0
    @ObservationIgnored private var rawTotalsIn: Double = 0
    @ObservationIgnored private var rawTotalsOut: Double = 0
    /// name → ip strings for the detail rows, refreshed on every poll.
    private(set) var addresses: [String: [String]] = [:]
    /// Public IP and region from a geo-IP fetch, refreshed when the network
    /// changes.
    private(set) var region: GeoLocation?
    /// The last copied value, shown as "Copied" feedback for a moment, and
    /// the capsule row (see `addressValue(forRow:)`) to show it on.
    private(set) var copied: String?
    private(set) var copiedRow: String?
    /// Recent one-second samples, oldest first. Longer than the visible
    /// minute: the capsule panel's graph draws them as a ring, one slot per
    /// sample, so a sample keeps its place between pushes (see
    /// `graphRingCapacity`).
    private(set) var history: [SpeedSample] = []
    /// Count of samples recorded so far. A sample's slot in the capsule
    /// panel's graph ring is its count mod `graphRingCapacity`.
    private(set) var sampleTick = 0
    /// Sticky graph axis ceiling in bytes/s, shared by the capsule panel
    /// via the payload. Rises the moment a sample needs more headroom;
    /// decays only after the whole window sits far below it for a while — a
    /// per-second rescale makes peaks look like they breathe on spiky
    /// traffic, which is exactly what the axis must not do.
    private(set) var graphCeiling: Double = 5000
    @ObservationIgnored private var ceilingLowStreak = 0
    /// A fullscreen app covers the screen the capsule's display shows: the
    /// menu bar hides, so sampling pauses.
    private(set) var fullscreen = false
    /// Active network bearer from NWPathMonitor (Wi-Fi / Ethernet / 5G Hotspot).
    private(set) var bearer: NetworkBearer = .wifi
    private(set) var liveActivityLens: LiveActivityLens = .routeGeo
    /// Inline reset confirmation prompt shown inside the Live Activity inset.
    private(set) var confirmingReset = false
    /// Rolling VPN vs Direct split tracker (fed by the 1 Hz counter ticks).
    @ObservationIgnored private var vpnSplit = VPNSplitTracker()
    /// Which short hints the capsule shows in place of its speeds, and when
    /// (`CapsuleNoticeTracker` decides). Persisted.
    private(set) var noticeConfig: CapsuleNoticeConfig
    @ObservationIgnored private var notices = CapsuleNoticeTracker()
    /// True once NWPathMonitor has reported. Until then the bearer is a
    /// guess, and nothing is announced on a guess.
    @ObservationIgnored private var pathKnown = false
    /// The interfaces in the latest counter snapshot.
    @ObservationIgnored private var presentInterfaces: Set<String> = []
    /// The hint the capsule shows right now, in place of its speeds.
    private(set) var capsuleNotice: CapsuleNotice?
    @ObservationIgnored private var noticeTask: Task<Void, Never>?
    /// How long a hint stays on the capsule.
    static let capsuleNoticeHold: Duration = .seconds(3)
    /// A Wi-Fi name on the capsule is cut to this many characters.
    static let capsuleNoticeWordLimit = 12
    /// Samples between two Wi-Fi name reads. The name is also read whenever
    /// the network path changes.
    private static let wifiNameEvery = 10
    @ObservationIgnored private var wifiNamePollCounter = 0
    /// The Wi-Fi network name as the notice rules last read it. They announce
    /// a new one for three seconds; the panel's link chip keeps it.
    @ObservationIgnored private var lastWiFiName: String?
    /// Background telemetry sampler (nettop + RTT + lazy rDNS/Geo, every 5 s).
    /// Compiled out of App Store builds so no nettop child process exists there.
    #if !APP_STORE
    @ObservationIgnored private let telemetrySampler = NetworkTelemetrySampler()
    #endif
    /// Latest telemetry snapshot from `telemetrySampler`.
    private(set) var telemetry = NetworkTelemetry()
    /// True when local `nettop` traffic breakdown is enabled (purely local,
    /// zero outbound network requests). Store builds always report false.
    var networkDiagnosticsAvailable: Bool {
        #if APP_STORE
        return false
        #else
        return currentTelemetryConfig().localNettopEnabled
        #endif
    }

    /// Opt-in public IP + region fetch (default OFF — zero third-party calls
    /// until the user explicitly enables it and configures an HTTPS endpoint).
    var publicIPEnabled: Bool {
        UserDefaults.standard.bool(forKey: "publicIPEnabled")
    }

    var publicIPEndpoint: String {
        UserDefaults.standard.string(forKey: "publicIPEndpoint") ?? ""
    }

    func currentTelemetryConfig() -> NetworkTelemetryConfig {
        let d = UserDefaults.standard
        // Pure-local nettop defaults ON (honoring legacy networkDiagnosticsEnabled
        // if an upgrading user explicitly turned it off before the split).
        let localNettop: Bool
        if d.object(forKey: "localNettopEnabled") != nil {
            localNettop = d.bool(forKey: "localNettopEnabled")
        } else if d.object(forKey: "networkDiagnosticsEnabled") != nil {
            localNettop = d.bool(forKey: "networkDiagnosticsEnabled")
        } else {
            localNettop = true
        }
        return NetworkTelemetryConfig(
            localNettopEnabled: localNettop,
            reverseDNSEnabled: d.bool(forKey: "reverseDNSEnabled"),
            latencyProbeEnabled: d.bool(forKey: "latencyProbeEnabled"),
            latencyTarget: d.string(forKey: "latencyTarget") ?? "",
            peerGeoSource: PeerGeoSource.resolved(d.string(forKey: "peerGeoSource")),
            peerGeoMMDBPath: d.string(forKey: "peerGeoMMDBPath") ?? "",
            peerGeoEndpointTemplate: d.string(forKey: "peerGeoEndpointTemplate") ?? ""
        )
    }

    init() {
        // The totals reset baseline survives relaunch; reboots re-baseline
        // automatically because the kernel counters restart near zero.
        let defaults = UserDefaults.standard
        totalsBaselineIn = defaults.double(forKey: "totalsBaselineIn")
        totalsBaselineOut = defaults.double(forKey: "totalsBaselineOut")
        totalsResetDate = defaults.object(forKey: "totalsResetDate") as? Date

        if let envUnit = ProcessInfo.processInfo.environment["APP_SPEED_UNIT"] {
            speedUnit = SpeedUnit.resolved(envUnit)
        } else {
            speedUnit = SpeedUnit.resolved(defaults.string(forKey: "speedUnit"))
        }
        refreshInterval = RefreshInterval.resolved(defaults.integer(forKey: "refreshInterval"))
        wifiSignalEnabled = defaults.bool(forKey: "wifiSignalEnabled")
        noticeConfig = CapsuleNoticeConfig(
            recovered: defaults.object(forKey: "noticeRecovered") as? Bool ?? true,
            bearerChanged: defaults.object(forKey: "noticeBearerChanged") as? Bool ?? true,
            vpnDropped: defaults.object(forKey: "noticeVPNDropped") as? Bool ?? false,
            wifiRenamed: defaults.object(forKey: "noticeWiFiRenamed") as? Bool ?? false)
        let storedBillingDay = defaults.integer(forKey: "usageBillingStartDay")
        usageBillingStartDay = storedBillingDay > 0 ? min(max(storedBillingDay, 1), 28) : 1

        // A capture run loads the store it was given (tools/snap.sh passes a
        // fixed one), so its numbers are the same on every Mac. The
        // self-test starts from an empty ledger and records its own fixtures.
        if !SelfTest.requested {
            usageLedger = UsageStore.load()
            refreshUsageSummaries()
        }
    }

    /// Recomputes today / this week / this month summaries from the local ledger.
    private func refreshUsageSummaries(at now: Date = Date()) {
        usageToday = usageLedger.today(at: now)
        usageWeek = usageLedger.thisWeek(at: now)
        usageMonth = usageLedger.thisMonth(at: now, billingStartDay: usageBillingStartDay)
    }

    func flushUsageLedger() {
        guard !Snapshot.isActive, !SelfTest.requested else { return }
        try? UsageStore.save(usageLedger)
        lastUsageSave = Date()
    }

    func setUsageBillingStartDay(_ day: Int) {
        let clamped = min(max(day, 1), 28)
        guard usageBillingStartDay != clamped else { return }
        usageBillingStartDay = clamped
        UserDefaults.standard.set(clamped, forKey: "usageBillingStartDay")
        refreshUsageSummaries()
    }

    func resetUsageHistory() {
        usageLedger.resetAll()
        refreshUsageSummaries()
        flushUsageLedger()
    }

    func setSpeedUnit(_ unit: SpeedUnit, persist: Bool = true) {
        guard speedUnit != unit else { return }
        speedUnit = unit
        if persist {
            UserDefaults.standard.set(unit.rawValue, forKey: "speedUnit")
        }
        publishSystemIsland(force: true)
    }

    func setRefreshInterval(_ interval: RefreshInterval, persist: Bool = true) {
        guard refreshInterval != interval else { return }
        refreshInterval = interval
        if persist {
            UserDefaults.standard.set(interval.rawValue, forKey: "refreshInterval")
        }
        if timer != nil {
            stopTimer()
            startTimer()
        }
    }

    func setWifiSignalEnabled(_ enabled: Bool, persist: Bool = true) {
        guard wifiSignalEnabled != enabled else { return }
        wifiSignalEnabled = enabled
        if persist {
            UserDefaults.standard.set(enabled, forKey: "wifiSignalEnabled")
        }
        if enabled {
            refreshWifiSignal()
        } else {
            wifiSignal = nil
        }
    }

    func refreshWifiSignal() {
        guard wifiSignalEnabled, !Snapshot.isActive else {
            if !wifiSignalEnabled { wifiSignal = nil }
            return
        }
        wifiSignal = WiFiSignalMonitor.shared.readCurrentSignal()
    }

    /// Zeroes the displayed totals: the current kernel counters become the
    /// new baseline (persisted, so a reset survives relaunch; a reboot's
    /// counter reset re-anchors automatically).
    func resetTotals() {
        totalsBaselineIn = rawTotalsIn
        totalsBaselineOut = rawTotalsOut
        totalsResetDate = Date()
        totalsIn = 0
        totalsOut = 0
        confirmingReset = false
        vpnSplit.reset()
        UserDefaults.standard.set(totalsBaselineIn, forKey: "totalsBaselineIn")
        UserDefaults.standard.set(totalsBaselineOut, forKey: "totalsBaselineOut")
        UserDefaults.standard.set(totalsResetDate, forKey: "totalsResetDate")
        #if !APP_STORE
        let sampler = telemetrySampler
        Task { await sampler.resetSession() }
        #endif
        publishSystemIsland(force: true)
    }

    /// Cycles the Live Activity bottom breakdown lens (Route/Geo → Apps →
    /// Domains → Protocols) and immediately pushes the updated snapshot.
    func cycleIslandLens() {
        confirmingReset = false
        liveActivityLens = liveActivityLens.next(diagnosticsAvailable: networkDiagnosticsAvailable)
        bumpLiveActivityTelemetryDemand()
        publishSystemIsland(force: true)
    }

    /// Selects a specific Live Activity breakdown lens directly (0=Route,
    /// 1=Apps, 2=Domains, 3=Protocols) from the popover tab bar.
    func setIslandLens(_ rawValue: Int) {
        guard let lens = LiveActivityLens(rawValue: rawValue) else { return }
        confirmingReset = false
        liveActivityLens = LiveActivityLens.resolve(lens, diagnosticsAvailable: networkDiagnosticsAvailable)
        bumpLiveActivityTelemetryDemand()
        publishSystemIsland(force: true)
    }

    /// Wakes on-demand `nettop` for 60 s after a Live Activity lens tap so
    /// Apps/Domains/Protocols populate immediately while folded state stays idle.
    private func bumpLiveActivityTelemetryDemand() {
        #if !APP_STORE
        lensDemandTask?.cancel()
        let sampler = telemetrySampler
        Task { await sampler.setDemandActive(true) }
        lensDemandTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(60))
            guard let self, !Task.isCancelled else { return }
            self.lensDemandTask = nil
            let s = self.telemetrySampler
            await s.setDemandActive(false)
        }
        #endif
    }

    /// Enters the inline "Restart session stats?" prompt inside the Live
    /// Activity inset so a stray tap cannot wipe hours of traffic history.
    func requestResetConfirmation() {
        guard !confirmingReset else { return }
        confirmingReset = true
        publishSystemIsland(force: true)
    }

    func confirmResetTotals() {
        // Require the inline confirmation state so an unsolicited
        // `netisland://reset/confirm` URL cannot silently wipe totals.
        guard confirmingReset else { return }
        resetTotals()
    }

    func cancelResetConfirmation() {
        guard confirmingReset else { return }
        confirmingReset = false
        publishSystemIsland(force: true)
    }

    /// Badge text for a detail row: VPN (tunnel prefixes), Wi-Fi (any
    /// CoreWLAN interface — macOS can carry several, e.g. a USB wireless
    /// adapter), or Ethernet.
    func typeLabel(for speed: InterfaceSpeed) -> String {
        if speed.isVPN { return String(localized: "VPN") }
        if wifiInterfaceNames.contains(speed.name) { return String(localized: "Wi-Fi") }
        return String(localized: "Ethernet")
    }

    /// Cached once per session (like `hardwareMACs`) so CoreWLAN is not
    /// queried on every 1 Hz sample.
    @ObservationIgnored private var cachedWifiInterfaceNames: Set<String>?
    private var wifiInterfaceNames: Set<String> {
        if let cached = cachedWifiInterfaceNames { return cached }
        let names = Set(CWWiFiClient.shared().interfaces()?.compactMap(\.interfaceName) ?? [])
        cachedWifiInterfaceNames = names
        return names
    }

    /// First IP to show for an interface, IPv4 preferred; nil when unknown.
    func ipText(for name: String) -> String? {
        addresses[name]?.first
    }

    /// Public IPv4 for the panel's address row: the geo fetch's own IP.
    var publicIPText: String? { region?.ip }

    /// Proof that a URL came from the capsule this app filled in itself
    /// (see `CapsuleAction`). Fresh at every launch.
    private(set) var actionToken = CapsuleAction.makeToken()

    /// What the capsule's Quit button does. The app delegate terminates;
    /// the self-test only looks.
    var onQuitRequested: (() -> Void)?

    /// The person hid the capsule — it went away twice in a row, which the
    /// system alone does not do. It stays away until they show it again in
    /// Settings. The capsule's driver reports it.
    private(set) var capsuleHidden = false

    /// Whether macOS lets NetIsland show a capsule at all: Live Activities
    /// can be switched off per app in System Settings. The driver reports
    /// it; true until it says otherwise.
    private(set) var liveActivitiesAllowed = true

    /// Settings' answer to a hidden capsule.
    func showCapsuleAgain() {
        SystemIslandHook.showAgain?()
    }

    /// What the capsule's driver reports back (SystemIslandHook).
    func noteCapsuleHidden(_ hidden: Bool) { capsuleHidden = hidden }
    func noteLiveActivitiesAllowed(_ allowed: Bool) { liveActivitiesAllowed = allowed }

    /// The screen was unlocked or turned on. macOS refuses a capsule asked
    /// for while the Mac slept, so one that is still owed is asked for again
    /// now — unless the person hid it, or macOS has Live Activities off.
    func notePersonReturned() {
        guard !capsuleHidden, liveActivitiesAllowed else { return }
        SystemIslandHook.retryNow?()
    }

    /// Runs what a capsule URL asks for. The capsule has no menu of its own,
    /// so its panel's buttons reach the app only this way. Returns false
    /// when the URL is not one of the capsule's, or asks for something that
    /// needs the token without carrying the current one.
    @discardableResult
    func handle(_ url: URL) -> Bool {
        guard let action = CapsuleAction.parse(url, token: actionToken) else { return false }
        switch action {
        case .openSettings:
            SettingsOpener.shared.openIfPossible()
        case .showLens(let index):
            setIslandLens(index)
        case .nextLens:
            cycleIslandLens()
        case .promptReset:
            requestResetConfirmation()
        case .confirmReset:
            confirmResetTotals()
        case .cancelReset:
            cancelResetConfirmation()
        case .quit:
            onQuitRequested?()
        case .copyAddress(let row):
            copyAddress(named: row)
        }
        return true
    }

    /// The address a capsule row name stands for. "ipv4" is the headline
    /// interface's address; any other name is looked up as an interface of
    /// that name, so a row can copy its own address. Nil for anything the
    /// app has no address for — a URL never carries text of its own.
    func addressValue(forRow row: String) -> String? {
        switch row {
        case "ipv4": ipText(for: interfaceName)
        case "ipv6": publicIPv6
        case "public": publicIPText
        case "mac": macAddress
        default: ipText(for: row)
        }
    }

    /// How long a copied row reads "Copied".
    private static let copiedHold: Duration = .seconds(1.5)

    /// Copies to the pasteboard and flashes "Copied" on the row.
    func copy(_ value: String, row: String? = nil) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(value, forType: .string)
        copied = value
        copiedRow = row
        // The panel's row reads "Copied" until the hold ends.
        if row != nil { publishSystemIsland(force: true) }
        Task { [weak self] in
            try? await Task.sleep(for: Self.copiedHold)
            guard let self, self.copied == value else { return }
            self.copied = nil
            let wasARow = self.copiedRow != nil
            self.copiedRow = nil
            if wasARow { self.publishSystemIsland(force: true) }
        }
    }

    /// Puts one of the panel's addresses on the clipboard, by the row name
    /// the capsule sends. A row the app has no address for does nothing.
    func copyAddress(named row: String) {
        guard let value = addressValue(forRow: row) else { return }
        copy(value, row: row)
    }

    /// The network signature: busiest interface + its IP. Changes whenever
    /// the network — or its public exit — changes.
    func networkSignature() -> String? {
        guard let first = interfaces.first else { return nil }
        return first.name + "/" + (ipText(for: first.name) ?? "noip")
    }

    func refreshRegionIfNeeded() {
        refreshRegion(signature: networkSignature())
    }

    /// Region cache keyed by network signature. A cache hit publishes at
    /// once; a miss fetches immediately when the network changed (user
    /// action), with a 15 s cooldown when retrying the same network. A
    /// failed fetch for a changed network clears the stale region — wrong
    /// region is worse than no region.
    /// Single region mutation point.
    private func setRegion(_ value: GeoLocation?) {
        guard region != value else { return }
        region = value
        if !Snapshot.isActive, !SelfTest.requested {
            LocalNotifier.shared.observePublicIP(value?.ip)
        }
    }

    /// Applies changes to the opt-in public IP / region settings: clears
    /// cached region when disabled or when the endpoint changes, and triggers
    /// a fresh lookup when enabled with a valid HTTPS URL.
    func reloadPublicIPSettings() {
        regionCache.removeAll()
        regionSignature = nil
        if !publicIPEnabled || EndpointValidation.validateHTTPS(publicIPEndpoint) == nil {
            setRegion(nil)
            return
        }
        refreshRegionIfNeeded()
    }

    func refreshRegion(signature: String?) {
        guard !regionInFlight else { return }
        // Opt-in only: never issue third-party requests unless the user
        // explicitly enabled Public IP & Region and supplied an HTTPS endpoint.
        guard publicIPEnabled,
              let endpoint = EndpointValidation.validateHTTPS(publicIPEndpoint) else {
            if !Snapshot.isActive, (region != nil || regionSignature != nil) {
                setRegion(nil)
                regionSignature = nil
            }
            return
        }
        guard networkSatisfied else {
            // Offline: a stale region would read as truth.
            if region != nil || regionSignature != nil {
                setRegion(nil)
                regionSignature = nil
            }
            return
        }
        guard let signature else {
            // No network to geolocate: a stale region would read as truth.
            if region != nil || regionSignature != nil {
                setRegion(nil)
                regionSignature = nil
            }
            return
        }
        guard signature != regionSignature else { return }
        if let cached = regionCache[signature] {
            setRegion(cached)
            regionSignature = signature
            return
        }
        let changedNetwork = regionSignature != nil || region != nil
        guard changedNetwork || Date().timeIntervalSince(regionAttempt) > 15 else { return }
        regionInFlight = true
        regionAttempt = Date()
        Task { [weak self] in
            let location = try? await GeoIP.fetch(endpoint: endpoint)
            guard let self else { return }
            regionInFlight = false
            guard let location else {
                // Stale region for a changed network reads as truth; drop it.
                if signature != self.regionSignature { self.setRegion(nil) }
                return
            }
            if self.regionCache.count >= 32 { self.regionCache.removeAll() }
            self.regionCache[signature] = location
            self.setRegion(location)
            self.regionSignature = signature
        }
    }

    /// Region cache keyed by network signature (internal for SelfTest).
    @ObservationIgnored var regionCache: [String: GeoLocation] = [:]
    /// Interfaces that have carried traffic this session: the stable row set.
    @ObservationIgnored var everActive: Set<String> = []
    /// True while a geo fetch is running.
    private(set) var regionInFlight = false
    /// NWPathMonitor verdict. False = disconnected: the capsule shows it
    /// as offline and the region clears until the network recovers.
    var networkSatisfied = true
    /// The signature the published region belongs to (internal for SelfTest).
    @ObservationIgnored var regionSignature: String?
    @ObservationIgnored private var regionAttempt: Date = .distantPast

    @ObservationIgnored private var previous: [InterfaceCounters] = []
    @ObservationIgnored private var lastSample: Date?
    /// Monotonic instant of the last counter snapshot. Wall-clock `Date`
    /// jumps across sleep; this clock still includes sleep, so a wake
    /// sample sees a large gap and re-seeds instead of dividing by it.
    @ObservationIgnored private var lastSampleInstant: ContinuousClock.Instant?
    /// Set on sleep and on entering fullscreen so the next sample re-seeds
    /// even if the elapsed time happens to fall under the gap ceiling.
    @ObservationIgnored private var sampleGapPending = false

    /// Highest speed in the rolling window, for the panel's peak label.
    /// The graph itself floors its own scale at 4 KB/s so idle
    /// traffic still reads as a line; the label reports the true maximum.
    var peakSpeed: Double {
        speedWindow.reduce(0.0) { max($0, max($1.down, $1.up)) }
    }

    /// The newest 60 samples: the rolling window the graph shows.
    var speedWindow: ArraySlice<SpeedSample> { history.suffix(60) }

    /// Slots in the capsule panel's graph ring. The panel animates by
    /// morphing each shape from the previous push, so every sample must keep
    /// one slot for its whole life: 60 visible, one waiting to enter on the
    /// right, and `graphParkSlots` leaving on the left and as many parked on
    /// the right. Parked slots are the next to be overwritten; keeping them
    /// off the strip lets a push that advanced several samples at once (the
    /// 3 s pacing) move every slot by the same distance.
    static let graphRingCapacity = 73
    static let graphParkSlots = 6
    /// Hardware MAC of the active Interface (IOKit); nil for a tunnel that
    /// has no link-layer address.
    var macAddress: String? { hardwareMACs[interfaceName] }

    /// First global-unicast IPv6 address, if this network has one.
    var publicIPv6: String? { Traffic.publicIPv6(in: addresses) ?? snapshotIPv6 }

    /// Snapshot-only fixture: this Mac has no global-unicast IPv6, so pin
    /// one to make the long-address truncation reviewable.
    @ObservationIgnored private(set) var snapshotIPv6: String?
    @ObservationIgnored private var hardwareMACs: [String: String] = [:]

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var activity: NSObjectProtocol?
    /// Fullscreen exit wake watchers: Space switch + app switch (instant) and
    /// a lightweight 2 s watchdog that checks ONLY `publishFullscreen()` so
    /// same-space overlays (screenshot UI, borderless video) can never leave
    /// the sampler stuck paused after closing.
    @ObservationIgnored private var fullscreenObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var fullscreenWatchdog: Timer?
    @ObservationIgnored private var wakeObserver: NSObjectProtocol?
    @ObservationIgnored private var sleepObserver: NSObjectProtocol?
    /// The screen unlocked, the display turned on (see `notePersonReturned`).
    @ObservationIgnored private var returnObservers: [NSObjectProtocol] = []

    func start() {
        guard timer == nil else { return }
        hardwareMACs = Traffic.hardwareMACs() // stable for the session
        // Keeps the 1 Hz sampler un-napped while the island is visible, and
        // still lets the Mac sleep when it is idle. `.userInitiated` would
        // not: it includes `idleSystemSleepDisabled`, which held a
        // PreventUserIdleSystemSleep assertion for as long as the app ran.
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep],
            reason: "NetIsland samples network counters at 1 Hz"
        )
        startTimer()
        // Offline: the region clears (no fetches while unsatisfied); on
        // recovery the next poll refetches. Also classifies bearer (Wi-Fi /
        // Ethernet / 5G Hotspot) directly from NWPath.
        monitor.pathUpdateHandler = { @Sendable [weak self] path in
            let satisfied = path.status == .satisfied
            let nextBearer = NetworkBearer.classify(
                satisfied: satisfied,
                usesWifi: path.usesInterfaceType(.wifi),
                usesWired: path.usesInterfaceType(.wiredEthernet),
                usesCellular: path.usesInterfaceType(.cellular),
                isExpensive: path.isExpensive
            )
            Task { @MainActor in
                self?.setNetworkPath(satisfied: satisfied, bearer: nextBearer)
            }
        }
        monitor.start(queue: DispatchQueue(label: "NetIsland.networkPath"))
        observeSystemWake()
        startTelemetrySampler()
        sample()
    }
    private func startTelemetrySampler() {
        #if !APP_STORE
        let config = currentTelemetryConfig()
        guard !Snapshot.isActive, config.anyActive else {
            stopTelemetrySampler()
            return
        }
        let sampler = telemetrySampler
        Task { [weak self] in
            await sampler.start(config: config) { @Sendable [weak self] next in
                Task { @MainActor in self?.applyTelemetry(next) }
            }
        }
        #endif
    }

    private func stopTelemetrySampler() {
        #if !APP_STORE
        let sampler = telemetrySampler
        Task { await sampler.stop() }
        #endif
    }

    /// Re-applies all network service toggles (local nettop, reverse DNS,
    /// latency probe, peer-IP geo source) immediately.
    func reloadTelemetrySettings() {
        #if !APP_STORE
        let config = currentTelemetryConfig()
        if !config.localNettopEnabled {
            liveActivityLens = .routeGeo
        }
        if config.anyActive && !Snapshot.isActive {
            let sampler = telemetrySampler
            let demand = lensDemandTask != nil
            Task { [weak self] in
                await sampler.setDemandActive(demand)
                await sampler.start(config: config) { @Sendable [weak self] next in
                    Task { @MainActor in self?.applyTelemetry(next) }
                }
            }
        } else {
            stopTelemetrySampler()
            telemetry = NetworkTelemetry()
            publishSystemIsland(force: true)
        }
        #endif
    }

    private func applyTelemetry(_ next: NetworkTelemetry) {
        guard telemetry != next else { return }
        telemetry = next
        publishSystemIsland()
    }

    private func startTimer() {
        guard timer == nil else { return }
        let interval = refreshInterval.seconds
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sample() }
        }
        // Allow macOS to coalesce wakeups slightly for lower Energy Impact.
        timer.tolerance = interval * 0.1
        // .common: keep ticking while menus or other run-loop modes are active.
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    func stop() {
        flushUsageLedger()
        lensDemandTask?.cancel()
        lensDemandTask = nil
        noticeTask?.cancel()
        noticeTask = nil
        capsuleNotice = nil
        stopTimer()
        stopTelemetrySampler()
        stopFullscreenWatchers()
        stopObservingSystemWake()
        monitor.cancel()
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        self.activity = nil
    }
    @ObservationIgnored private let monitor = NWPathMonitor()

    func setNetworkPath(satisfied: Bool, bearer nextBearer: NetworkBearer) {
        pathKnown = true
        let changed = (networkSatisfied != satisfied) || (bearer != nextBearer)
        guard changed else { return }
        networkSatisfied = satisfied
        bearer = satisfied ? nextBearer : .offline
        addressesStale = true
        if !Snapshot.isActive, !SelfTest.requested {
            LocalNotifier.shared.observeConnection(satisfied: satisfied, bearer: bearer)
        }
        if wifiSignalEnabled {
            refreshWifiSignal()
        }
        // The network just changed: judge it now, with the Wi-Fi name in hand.
        wifiNamePollCounter = 0
        evaluateCapsuleNotice(readWiFiName: true)
        refreshRegionIfNeeded()
        publishSystemIsland()
    }
    /// One poll. The first poll only records a baseline; every later one
    /// publishes speeds for the busiest interface in the window. A gap
    /// (sleep, fullscreen pause, stalled timer) re-seeds the baseline and
    /// records the byte delta without publishing a rate divided by the gap.
    func sample() {
        let now = Traffic.counters()
        let instant = ContinuousClock.now
        defer {
            lastSample = Date()
            lastSampleInstant = instant
        }
        guard let lastInstant = lastSampleInstant, !sampleGapPending else {
            if sampleGapPending, lastSampleInstant != nil, !previous.isEmpty {
                recordGapUsage(previous: previous, now: now)
            }
            sampleGapPending = false
            previous = now
            return
        }
        let elapsed = Self.seconds(from: lastInstant, to: instant)
        if Traffic.isSampleGap(elapsed, interval: refreshInterval.seconds) {
            recordGapUsage(previous: previous, now: now)
            rebaselineCapsuleNotices()
            previous = now
            refreshRegionIfNeeded()
            publishFullscreen()
            return
        }
        apply(previous: previous, now: now, elapsed: elapsed)
        previous = now
        refreshRegionIfNeeded()
        publishFullscreen()
    }

    /// Marks the next sample as a baseline seed. Sleep and fullscreen both
    /// pause useful sampling while kernel counters keep moving.
    func noteSampleGap() {
        sampleGapPending = true
        // The middle of the gap went unwatched: what it changed is not news.
        rebaselineCapsuleNotices()
    }

    private static func seconds(from start: ContinuousClock.Instant,
                                to end: ContinuousClock.Instant) -> TimeInterval {
        let duration = start.duration(to: end)
        return TimeInterval(duration.components.seconds)
            + TimeInterval(duration.components.attoseconds) / 1e18
    }

    /// Sleep and fullscreen still move the kernel counters. Record those
    /// bytes in the usage ledger and totals, but do not publish a speed.
    private func recordGapUsage(previous: [InterfaceCounters], now: [InterfaceCounters]) {
        // Cadence elapsed is only a stand-in so tick can name the counted
        // interfaces; the published speed is discarded. The byte deltas
        // themselves do not depend on elapsed.
        let tick = Traffic.tick(
            previous: previous, now: now, elapsed: refreshInterval.seconds,
            everActive: everActive
        )
        if rawTotalsIn != tick.rawTotalsIn { rawTotalsIn = tick.rawTotalsIn }
        if rawTotalsOut != tick.rawTotalsOut { rawTotalsOut = tick.rawTotalsOut }
        if rawTotalsIn < totalsBaselineIn { totalsBaselineIn = rawTotalsIn }
        if rawTotalsOut < totalsBaselineOut { totalsBaselineOut = rawTotalsOut }
        let nextTotalsIn = max(0, rawTotalsIn - totalsBaselineIn)
        let nextTotalsOut = max(0, rawTotalsOut - totalsBaselineOut)
        if totalsIn != nextTotalsIn { totalsIn = nextTotalsIn }
        if totalsOut != nextTotalsOut { totalsOut = nextTotalsOut }
        if tick.deltaIn > 0 || tick.deltaOut > 0 {
            let nowDate = Date()
            usageLedger.record(bytesIn: tick.deltaIn, bytesOut: tick.deltaOut, at: nowDate)
            refreshUsageSummaries(at: nowDate)
        }
    }

    /// A fullscreen app hides the menu bar, and with it the capsule, so the
    /// sampler PAUSES instead of running under someone's video. The exit is
    /// detected by a workspace space-change observer, which wakes sampling
    /// the moment the fullscreen space is left — no timer needed while
    /// paused (the 1 s return).
    /// Single-display scope: on an external display the capsule would
    /// freeze during the built-in screen's fullscreen.
    func publishFullscreen() {
        let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 }
            ?? NSScreen.main
        guard let screen else { return }
        let covered = Fullscreen.coversScreen(
            screen.frame,
            primaryMaxY: NSScreen.screens[0].frame.maxY
        )
        guard covered != fullscreen else { return }
        fullscreen = covered
        if covered {
            stopTimer()
            stopTelemetrySampler()
            noteSampleGap()
            startFullscreenWatchers()
        } else {
            stopFullscreenWatchers()
            startTimer()
            startTelemetrySampler()
            sample()
        }
    }

    private func startFullscreenWatchers() {
        let nc = NSWorkspace.shared.notificationCenter
        if fullscreenObservers.isEmpty {
            let names: [NSNotification.Name] = [
                NSWorkspace.activeSpaceDidChangeNotification,
                NSWorkspace.didActivateApplicationNotification,
            ]
            fullscreenObservers = names.map { name in
                nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.publishFullscreen() }
                }
            }
        }
        if fullscreenWatchdog == nil {
            let wd = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.publishFullscreen() }
            }
            RunLoop.main.add(wd, forMode: .common)
            fullscreenWatchdog = wd
        }
    }

    private func stopFullscreenWatchers() {
        let nc = NSWorkspace.shared.notificationCenter
        for obs in fullscreenObservers { nc.removeObserver(obs) }
        fullscreenObservers.removeAll()
        fullscreenWatchdog?.invalidate()
        fullscreenWatchdog = nil
    }

    private func observeSystemWake() {
        guard wakeObserver == nil else { return }
        let nc = NSWorkspace.shared.notificationCenter
        sleepObserver = nc.addObserver(
            forName: NSWorkspace.willSleepNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.noteSampleGap() }
        }
        wakeObserver = nc.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.noteSampleGap()
                self.publishFullscreen()
                if !self.fullscreen {
                    self.startTimer()
                    self.startTelemetrySampler()
                    self.sample()
                    self.publishSystemIsland(force: true)
                }
            }
        }
        // The person coming back is the moment a capsule the system refused
        // can be asked for again.
        for name in [NSWorkspace.sessionDidBecomeActiveNotification,
                     NSWorkspace.screensDidWakeNotification] {
            returnObservers.append(
                nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.notePersonReturned() }
                }
            )
        }
    }

    private func stopObservingSystemWake() {
        let nc = NSWorkspace.shared.notificationCenter
        for observer in returnObservers { nc.removeObserver(observer) }
        returnObservers.removeAll()
        if let sleepObserver {
            nc.removeObserver(sleepObserver)
            self.sleepObserver = nil
        }
        if let wakeObserver {
            nc.removeObserver(wakeObserver)
            self.wakeObserver = nil
        }
    }
    /// Testable core of `sample`: two snapshots in, published state out.
    func apply(previous: [InterfaceCounters], now: [InterfaceCounters], elapsed: TimeInterval) {
        let tick = Traffic.tick(
            previous: previous, now: now, elapsed: elapsed,
            everActive: everActive
        )
        vpnSplit.record(previous: previous, now: now)
        presentInterfaces = Set(now.map(\.name))
        wifiNamePollCounter += 1
        let readWiFiName = wifiNamePollCounter >= Self.wifiNameEvery
        if readWiFiName { wifiNamePollCounter = 0 }
        evaluateCapsuleNotice(readWiFiName: readWiFiName)
        // Values that did not change are not written: an @Observable
        // property notifies on assignment, equal or not, and this runs once
        // a second for as long as the app is open.
        if !isReady { isReady = true }
        everActive = tick.everActive
        if interfaces != tick.interfaces { interfaces = tick.interfaces }
        if rawTotalsIn != tick.rawTotalsIn { rawTotalsIn = tick.rawTotalsIn }
        if rawTotalsOut != tick.rawTotalsOut { rawTotalsOut = tick.rawTotalsOut }
        // The kernel counters reset on reboot or interface reattach: a raw
        // total below the baseline re-anchors it, so the displayed total
        // never goes negative.
        if rawTotalsIn < totalsBaselineIn { totalsBaselineIn = rawTotalsIn }
        if rawTotalsOut < totalsBaselineOut { totalsBaselineOut = rawTotalsOut }
        let nextTotalsIn = max(0, rawTotalsIn - totalsBaselineIn)
        let nextTotalsOut = max(0, rawTotalsOut - totalsBaselineOut)
        if totalsIn != nextTotalsIn { totalsIn = nextTotalsIn }
        if totalsOut != nextTotalsOut { totalsOut = nextTotalsOut }
        if tick.deltaIn > 0 || tick.deltaOut > 0 {
            let nowDate = Date()
            usageLedger.record(bytesIn: tick.deltaIn, bytesOut: tick.deltaOut, at: nowDate)
            refreshUsageSummaries(at: nowDate)
            if !Snapshot.isActive, !SelfTest.requested,
               nowDate.timeIntervalSince(lastUsageSave) >= 30 {
                flushUsageLedger()
            }
        }
        if !Snapshot.isActive, !SelfTest.requested {
            // A tunnel that is still in the interface list, connected or idle.
            let activeVPN = vpnSplit.activeTunnel
                ?? presentInterfaces.sorted().first { InterfaceSpeed.isVPN(named: $0) }
            LocalNotifier.shared.observeVPN(activeInterface: activeVPN, networkSatisfied: networkSatisfied)
        }
        if wifiSignalEnabled {
            wifiPollCounter += 1
            if wifiPollCounter >= 3 {
                wifiPollCounter = 0
                refreshWifiSignal()
            }
        }
        refreshAddresses(interfaceNames: tick.interfaces.map(\.name))
        guard let active = tick.active, let headline = tick.headline else {
            // Nothing moved on any interface: keep the interface name.
            publishHeadline(down: 0, up: 0)
            recordSample(SpeedSample(down: 0, up: 0))
            publishSystemIsland()
                return
        }
        publishHeadline(down: headline.bytesInPerSecond, up: headline.bytesOutPerSecond)
        if interfaceName != active.name { interfaceName = active.name }
        recordSample(SpeedSample(down: download, up: upload))
        publishSystemIsland()
    }

    /// Publishes the headline speeds only when a value changed.
    /// `@Observable` notifies on assignment even when the new value equals
    /// the old one, and this runs once a second for as long as the app is open.
    private func publishHeadline(down: Double, up: Double) {
        if download != down { download = down }
        if upload != up { upload = up }
    }

    /// How often the interface addresses are re-read between network
    /// changes. They change only when the network does, while the sample
    /// that used to re-read them runs once a second.
    private static let addressesRefreshInterval: TimeInterval = 5
    @ObservationIgnored private var addressesRefreshedAt = Date.distantPast
    @ObservationIgnored private var addressesInterfaceKey = ""
    /// Set by a network-path change, so the next sample re-reads at once.
    @ObservationIgnored private var addressesStale = false

    /// Snapshot fixture: fixed headline speeds, for a capture taken with the
    /// sampler stopped, so the collapsed island does not read 0.0 KB/s.
    func seedSpeedsForSnapshot(down: Double, up: Double) {
        download = down
        upload = up
        // The interface rows agree with the headline: the busiest interface
        // carries it and the others idle.
        guard let busiest = interfaces.first else { return }
        interfaces = [InterfaceSpeed(name: busiest.name, bytesInPerSecond: down, bytesOutPerSecond: up)]
            + interfaces.dropFirst().map { InterfaceSpeed(name: $0.name, bytesInPerSecond: 0, bytesOutPerSecond: 0) }
    }

    /// Replaces this Mac's interface and hardware addresses with
    /// documentation values for the rest of a capture run.
    func seedNetworkForSnapshot() {
        var seeded: [String: [String]] = [:]
        var macs: [String: String] = [:]
        for (offset, interface) in interfaces.enumerated() {
            seeded[interface.name] = ["192.0.2.\(10 + offset)"]
            macs[interface.name] = String(format: "02:00:00:00:00:%02X", 1 + offset)
        }
        addresses = seeded
        hardwareMACs = macs
    }

    private func refreshAddresses(interfaceNames: [String]) {
        // A capture run keeps its seeded addresses.
        guard !Snapshot.isActive else { return }
        let key = interfaceNames.joined(separator: "\u{1F}")
        let now = Date()
        guard addressesStale || key != addressesInterfaceKey
                || now.timeIntervalSince(addressesRefreshedAt) >= Self.addressesRefreshInterval else { return }
        addressesStale = false
        addressesInterfaceKey = key
        addressesRefreshedAt = now
        let next = Traffic.addresses()
        if next != addresses { addresses = next }
    }

    /// Last snapshot pushed through the seam — change-only updates: the
    /// widget re-renders only when something actually changed (HIG; battery).
    @ObservationIgnored private var lastIslandSnapshot: LiveActivityState?
    /// Calm update cadence for the peripheral system capsule: passive 1 Hz
    /// speed jiggles wait 3 s between Live Activity updates, while state flips,
    /// unit-tier jumps (K↔M), and user interactions push immediately.
    @ObservationIgnored private var lastSystemIslandPush: Date?
    /// The capsule is redrawn by the system at every push, screen or no
    /// screen: about half a second of CPU across the system's renderer and
    /// the extension per push, measured 2026-12-29 (a traditional
    /// status-item app such as Stats does the same job for about 1%). Six
    /// seconds instead of three halves the cost, and was declined: the
    /// numbers read as live only at this pace. Notices and state changes
    /// push at once either way.
    private static let systemIslandInterval: TimeInterval = 3.0

    /// The formatted snapshot shared by both readout seams: per-direction
    /// units so mixed speeds (e.g. 18.6 MB/s down + 3.1 KB/s up) render
    /// faithfully everywhere instead of forcing one shared unit.
    private var speedPayload: (down: String, downUnit: String, up: String, upUnit: String, offline: Bool) {
        let down = SpeedFormat.format(download, unit: speedUnit)
        let up = SpeedFormat.format(upload, unit: speedUnit)
        return (down.value, down.unit, up.value, up.unit, !networkSatisfied)
    }

    // MARK: - Capsule notices

    /// Feeds the network's state to the notice rules and, when they produce
    /// a hint, puts it on the capsule at once. The rules are `CapsuleNoticeTracker`.
    private func evaluateCapsuleNotice(readWiFiName: Bool) {
        guard pathKnown, !Snapshot.isActive else { return }
        let sample = CapsuleNoticeSample(
            satisfied: networkSatisfied,
            bearer: bearer,
            wifiName: readWiFiName ? currentWiFiName() : nil,
            tunnel: vpnSplit.activeTunnel,
            presentInterfaces: presentInterfaces)
        guard let notice = notices.evaluate(sample, config: noticeConfig, at: Date()) else {
            // Offline is the capsule's own state, and it stays until the
            // network is back: a hint would only stand in its way.
            if !networkSatisfied { clearCapsuleNotice() }
            return
        }
        showCapsuleNotice(notice)
    }

    /// The Wi-Fi network name, when a change of it is something the capsule
    /// announces and macOS lets the app read it. Nil reads as unknown, which
    /// is never a change. Whatever was read last stays in the panel's link
    /// chip for as long as the Mac is on that network.
    private func currentWiFiName() -> String? {
        guard noticeConfig.wifiRenamed, bearer == .wifi,
              WiFiSignalMonitor.shared.locationAuthorized else {
            lastWiFiName = nil
            return nil
        }
        lastWiFiName = WiFiSignalMonitor.shared.readCurrentSignal()?.ssid
        return lastWiFiName
    }

    /// Shows a hint on the capsule and takes it off again after its hold.
    private func showCapsuleNotice(_ notice: CapsuleNotice) {
        noticeTask?.cancel()
        capsuleNotice = notice
        publishSystemIsland(force: true)
        noticeTask = Task { [weak self] in
            try? await Task.sleep(for: Self.capsuleNoticeHold)
            guard let self, !Task.isCancelled, self.capsuleNotice == notice else { return }
            self.clearCapsuleNotice()
        }
    }

    private func clearCapsuleNotice() {
        noticeTask?.cancel()
        noticeTask = nil
        guard capsuleNotice != nil else { return }
        capsuleNotice = nil
        publishSystemIsland(force: true)
    }

    /// Forgets what the capsule knows about the network, so the next sample
    /// is a baseline again and nothing is announced. Takes the current hint
    /// off. For after a sleep or a pause, whose middle nobody watched.
    func rebaselineCapsuleNotices() {
        notices.reset()
        clearCapsuleNotice()
    }

    func setNoticeConfig(_ config: CapsuleNoticeConfig, persist: Bool = true) {
        guard noticeConfig != config else { return }
        noticeConfig = config
        // Off means off: the panel's link chip goes back to "Wi-Fi" at once.
        if !config.wifiRenamed { lastWiFiName = nil }
        guard persist else { return }
        let defaults = UserDefaults.standard
        defaults.set(config.recovered, forKey: "noticeRecovered")
        defaults.set(config.bearerChanged, forKey: "noticeBearerChanged")
        defaults.set(config.vpnDropped, forKey: "noticeVPNDropped")
        defaults.set(config.wifiRenamed, forKey: "noticeWiFiRenamed")
    }

    /// The hint as the capsule's payload carries it: a kind its views know,
    /// and a word ready to show. A network name is cut, everything else is
    /// translated here — the capsule's extension only renders.
    private func liveNotice(_ notice: CapsuleNotice) -> LiveActivityNotice {
        let word: String
        if notice.wordIsNetworkName {
            word = String(notice.word.prefix(Self.capsuleNoticeWordLimit))
        } else {
            word = String(localized: String.LocalizationValue(notice.word))
        }
        return LiveActivityNotice(kind: notice.payloadKind, word: word, warning: notice.isWarning)
    }

    // MARK: - Panel

    /// What the capsule's panel shows beyond the speeds and the graph, built
    /// from what the model already holds on every push. The capsule's
    /// extension only renders it.
    private func livePanel() -> LiveActivityPanel {
        // The network's name, and the Wi-Fi network's when the app may read it:
        // from the signal details, or from the name the notice rules last read.
        var link = String(localized: String.LocalizationValue(bearer.rawValue))
        if bearer == .wifi, let name = wifiSignal?.ssid ?? lastWiFiName {
            link += " · \(name)"
        }
        let regionChip = region.map { location in
            "\(location.city) · \(location.countryCode)"
        }
        // Rows for the interfaces that are still here, in name order.
        let rows = interfaces
            .filter { presentInterfaces.contains($0.name) }
            .prefix(LiveActivityPanel.maxInterfaceRows)
            .map { speed in
                LiveActivityInterfaceRow(
                    name: speed.name,
                    kind: typeLabel(for: speed),
                    address: ipText(for: speed.name),
                    down: panelSpeed(speed.bytesInPerSecond),
                    up: panelSpeed(speed.bytesOutPerSecond))
            }
        let list = LiveActivityAddresses(
            ipv4: ipText(for: interfaceName),
            ipv6: publicIPv6,
            publicIPv4: publicIPText,
            mac: macAddress)
        let signal = wifiSignalEnabled ? wifiSignal : nil
        return LiveActivityPanel(
            link: link,
            region: regionChip,
            interfaces: Array(rows),
            addresses: [list.ipv4, list.ipv6, list.publicIPv4, list.mac].contains(where: { $0 != nil })
                ? list : nil,
            usage: LiveActivityUsage(
                today: speedTotal(usageToday.bytesIn + usageToday.bytesOut),
                week: speedTotal(usageWeek.bytesIn + usageWeek.bytesOut),
                month: speedTotal(usageMonth.bytesIn + usageMonth.bytesOut),
                bars: LiveActivityUsage.barPercents(
                    today: usageToday.bytesIn + usageToday.bytesOut,
                    week: usageWeek.bytesIn + usageWeek.bytesOut,
                    month: usageMonth.bytesIn + usageMonth.bytesOut)),
            wifiDetail: signal.map { signal in
                signal.panelDetail(quality: String(localized: String.LocalizationValue(Self.qualityKey(signal.quality))))
            },
            token: actionToken,
            copied: copiedRow,
            metered: bearer.isMetered)
    }

    /// The strings table's word for a signal's quality.
    private static func qualityKey(_ quality: WiFiSignalInfo.SignalQuality) -> String {
        switch quality {
        case .excellent: "Excellent"
        case .good: "Good"
        case .fair: "Fair"
        case .weak: "Weak"
        }
    }

    /// A row's speed with its unit. Nil below a kilobyte a second, which the
    /// panel shows as idle.
    private func panelSpeed(_ bytesPerSecond: Double) -> String? {
        guard bytesPerSecond >= 1024 else { return nil }
        let formatted = SpeedFormat.format(bytesPerSecond, unit: speedUnit)
        return "\(formatted.value) \(formatted.unit)"
    }

    // MARK: - Payload

    /// Pushes the current snapshot into the capsule: per-direction
    /// compact/minimal speeds AND the network-intelligence expanded payload.
    /// Unchanged snapshots never cross the seam; passive ticks pace to
    /// `systemIslandInterval` so the capsule stays calm.
    func publishSystemIsland(force: Bool = false) {
        // Skip the per-second ring & string allocations in a binary built
        // without the ActivityKit overlay (nothing is listening).
        guard force || SelfTest.requested || SystemIslandHook.isInstalled else { return }
        let payload = speedPayload
        let compactDown = SpeedFormat.compact(download, unit: speedUnit)
        let compactUp = SpeedFormat.compact(upload, unit: speedUnit)
        let minimal = SpeedFormat.minimal(down: download, up: upload, unit: speedUnit)
        let vpnIface = vpnSplit.activeTunnel
            ?? presentInterfaces.sorted().first { InterfaceSpeed.isVPN(named: $0) } ?? ""
        let vpnActive = !vpnIface.isEmpty || vpnSplit.vpnPercent > 0
        let geoShares: [NetworkShareItem]
        if !telemetry.regionShares.isEmpty {
            geoShares = telemetry.regionShares
        } else if let code = region?.countryCode, !code.isEmpty {
            geoShares = [NetworkShareItem(label: code.uppercased(), percent: 100)]
        } else {
            geoShares = []
        }

        let sinceText: String
        if let resetDate = totalsResetDate {
            sinceText = Self.sessionTimeFormatter.string(from: resetDate)
        } else {
            sinceText = "boot"
        }

        let peak = SpeedFormat.format(peakSpeed, unit: speedUnit)
        let intel = LiveActivityNetworkIntel(
            bearer: bearer.rawValue,
            bearerMetered: bearer.isMetered,
            vpnActive: vpnActive,
            vpnInterface: vpnIface,
            vpnPercent: vpnSplit.vpnPercent,
            latencyMs: telemetry.latencyMs,
            latencyRange: telemetry.latencyRange,
            latencySpike: telemetry.latencySpike,
            activeConnections: telemetry.activeConnections,
            lens: liveActivityLens.rawValue,
            confirmingReset: confirmingReset,
            sessionSince: sinceText,
            totalDown: speedTotal(totalsIn),
            totalUp: speedTotal(totalsOut),
            graphDown: graphRing(\.down),
            graphUp: graphRing(\.up),
            graphCeiling: Int((graphCeiling / 1024).rounded()),
            accentHex: ThemeStore.shared.theme.shades?.base,
            peakText: "\(peak.value) \(peak.unit)",
            sampleIntervalSeconds: refreshInterval.rawValue,
            downHex: ThemeStore.shared.speedTheme.down.dark,
            upHex: ThemeStore.shared.speedTheme.up.dark,
            breakdownsAvailable: networkDiagnosticsAvailable,
            geoShares: geoShares.map { .init(label: $0.label, percent: $0.percent) },
            appShares: telemetry.appShares.map { .init(label: $0.label, percent: $0.percent) },
            domainShares: telemetry.domainShares.map { .init(label: $0.label, percent: $0.percent) },
            protocolShares: telemetry.protocolShares.map { .init(label: $0.label, percent: $0.percent) }
        )
        let snapshot = LiveActivityState(
            down: payload.down,
            downUnit: payload.downUnit,
            up: payload.up,
            upUnit: payload.upUnit,
            compactDown: compactDown.value,
            compactDownUnit: compactDown.unit,
            compactUp: compactUp.value,
            compactUpUnit: compactUp.unit,
            unit: payload.downUnit,
            minimalArrow: minimal.arrow,
            minimalDigits: minimal.digits,
            minimalUnit: minimal.unit,
            offline: payload.offline,
            notice: capsuleNotice.map { liveNotice($0) },
            panel: livePanel(),
            network: intel
        ).trimmedForBudget()
        if snapshot == lastIslandSnapshot { return }
        let urgent = force
            || SelfTest.requested
            || Snapshot.isActive
            || lastIslandSnapshot == nil
            || snapshot.offline != lastIslandSnapshot?.offline
            || snapshot.network?.bearer != lastIslandSnapshot?.network?.bearer
            || snapshot.network?.lens != lastIslandSnapshot?.network?.lens
            || snapshot.network?.confirmingReset != lastIslandSnapshot?.network?.confirmingReset
            || snapshot.network?.accentHex != lastIslandSnapshot?.network?.accentHex
            || snapshot.compactDownUnit != lastIslandSnapshot?.compactDownUnit
            || snapshot.compactUpUnit != lastIslandSnapshot?.compactUpUnit
        if !urgent, let lastPush = lastSystemIslandPush,
           Date().timeIntervalSince(lastPush) < Self.systemIslandInterval {
            return
        }
        lastSystemIslandPush = Date()
        lastIslandSnapshot = snapshot
        SystemIslandHook.update?(snapshot, sampleTick)
    }

    /// Pushes what is on screen into the capsule again, changed or not. A
    /// capsule just asked for starts out empty, and a renewal ends the old
    /// capsule only once the new one shows the same thing.
    func refreshSystemIsland() {
        guard let last = lastIslandSnapshot else { return }
        SystemIslandHook.update?(last, sampleTick)
    }

    private static let sessionTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    private func speedTotal(_ bytes: Double) -> String {
        SpeedFormat.formatBytes(bytes)
    }

    /// Graph buffer: one sample per poll, oldest drops first.
    func recordSample(_ sample: SpeedSample) {
        history.append(sample)
        if history.count > Self.graphRingCapacity {
            history.removeFirst(history.count - Self.graphRingCapacity)
        }
        sampleTick += 1
        updateGraphCeiling()
    }

    /// The graph ring in slot order for the capsule panel (KB/s). Slots no
    /// sample has reached yet read 0; the panel never draws those.
    private func graphRing(_ keyPath: KeyPath<SpeedSample, Double>) -> [Int] {
        var ring = [Int](repeating: 0, count: Self.graphRingCapacity)
        let count = history.count
        for (offset, sample) in history.enumerated() {
            let tick = sampleTick - (count - 1 - offset)
            ring[tick % Self.graphRingCapacity] = Int((sample[keyPath: keyPath] / 1024).rounded())
        }
        return ring
    }

    /// How many consecutive seconds the window may sit at ≤ ¼ of the
    /// ceiling before the ceiling decays one step.
    static let ceilingIdleStreakLimit = 15

    private func updateGraphCeiling() {
        let windowMax = max(max(speedWindow.map(\.down).max() ?? 0,
                                speedWindow.map(\.up).max() ?? 0), 4096)
        let target = Self.scaledCeilingBytes(windowMax)
        if target > graphCeiling {
            // Traffic needs more headroom: rise at once.
            graphCeiling = target
            ceilingLowStreak = 0
        } else if windowMax * 4 <= graphCeiling {
            ceilingLowStreak += 1
            if ceilingLowStreak >= Self.ceilingIdleStreakLimit {
                graphCeiling = target
                ceilingLowStreak = 0
            }
        } else {
            ceilingLowStreak = 0
        }
    }

    /// Quantized axis ceiling (1/2/5×10ᵏ): coarse steps + the sticky rule
    /// above keep the scale stable while traffic wiggles inside a step.
    static func scaledCeilingBytes(_ raw: Double) -> Double {
        let magnitude = pow(10, floor(log10(raw)))
        let fraction = raw / magnitude
        let step: Double = fraction <= 1 ? 1 : fraction <= 2 ? 2 : fraction <= 5 ? 5 : 10
        return step * magnitude
    }

    /// Snapshot-only fixture so the IPv6 row (and its middle truncation) is
    /// reviewable on a machine with no global-unicast IPv6.
    func seedIPv6ForSnapshot() {
        snapshotIPv6 = "2001:db8:34:5678::1"
    }

    /// Snapshot fixture: pins a region so the island and the card show their
    /// region slot. Documentation values only (RFC 5737, a fictional city):
    /// captures end up in the README and on the site, so they must never
    /// show the real location of the Mac that made them.
    func seedRegionForSnapshot() {
        let location = GeoLocation(ip: "203.0.113.9", city: "Springfield", countryCode: "US")
        setRegion(location)
        if let signature = networkSignature() {
            regionCache[signature] = location
            regionSignature = signature
        }
    }

    /// Snapshot/preview fixture: a plausible minute of traffic that tapers to
    /// idle at the end, so appending live samples doesn't draw a cliff.
    /// Only ever called from snapshot mode.
    func seedHistoryForSnapshot() {
        let count = Self.graphRingCapacity
        history = (0..<count).map { i in
            let wave = sin(Double(i) / 9)
            let age = count - 1 - i
            let taper = age < 5 ? Double(age) / 5 : 1
            return SpeedSample(down: (14_000_000 + wave * 6_000_000) * taper,
                               up: (1_800_000 + cos(Double(i) / 7) * 900_000) * taper)
        }
        sampleTick = count
        updateGraphCeiling()
    }
}
