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

/// Drives the island: samples interface counters once a second and publishes
/// the speed of the busiest interface. The island renders only after the
/// first complete sample pair — no placeholder flash.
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
    /// Per-direction presentation tier, hysteresis-resolved per sample
    /// (`SpeedTier.resolve`): idle dims the flank ink, hot goes bold.
    private(set) var downloadTier: SpeedTier = .idle
    private(set) var uploadTier: SpeedTier = .idle
    private(set) var interfaceName = ""
    /// All non-hidden interfaces, busiest first (the card's detail rows).
    private(set) var interfaces: [InterfaceSpeed] = []
    /// What the flanks (and the card headline) aggregate — persisted, the
    /// default is total. Any interface mix is measured per-interface
    /// by Traffic; the source only chooses the aggregation.
    private(set) var flankSource: FlankSource = .total
    /// Split source: the two interfaces the flanks break out (top by current
    /// speed, displayed name-ordered so rows never swap positions).
    private(set) var flankRows: [InterfaceSpeed] = []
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
    /// Flank width tier preference, live resolved tier, and
    /// notch position preference.
    private(set) var widthTier: FlankWidthTier = .medium
    private(set) var resolvedWidth: ResolvedFlankWidth = .medium
    private(set) var notchPosition: NotchPositionPreference = .auto
    var activeFlankWidth: CGFloat { resolvedWidth.flankWidth }
    var activePillWidth: CGFloat { resolvedWidth.pillWidth }
    /// Fires when width tier or notch position preference changes so the
    /// window controller immediately re-evaluates the layout ladder.
    var onNotchLayoutPreferenceChange: (() -> Void)?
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
    /// Public IP and region from a geo-IP fetch; refreshed when the network
    /// changes and when the card opens. `publicIPLoading` tracks the fetch.
    private(set) var region: GeoLocation?
    /// The last copied value, shown as "Copied" feedback for a moment, and
    /// the capsule row (see `addressValue(forRow:)`) to show it on.
    private(set) var copied: String?
    private(set) var copiedRow: String?
    /// Collapsed island strip size for the current screen (set by the window
    /// controller; the view and hit-testing read it).
    private(set) var islandHeight: CGFloat = 0
    /// The card is as tall as its content (user report 2026-12-27: a
    /// scrollbar beside eight interface rows — the card used to be a fixed
    /// height). CardView measures its scroll content and footer block while
    /// it is on screen; `cardHeight` is the panel height that shows all of
    /// it, capped by `cardMaxHeight`, the room the controller says the
    /// screen has. Past the cap the card stops and the content scrolls.
    private(set) var cardScrollHeight: CGFloat = 0
    private(set) var cardFooterHeight: CGFloat = 0
    private(set) var cardMaxHeight: CGFloat = .greatestFiniteMagnitude
    /// Expanded card height for the content on screen. Until the card has
    /// been measured once this is the layout constant.
    var cardHeight: CGFloat {
        guard cardScrollHeight > 0 else { return min(Island.cardHeight, cardMaxHeight) }
        return NotchGeometry.fittedCardHeight(
            content: cardScrollHeight, footer: cardFooterHeight,
            island: islandHeight, padding: Island.cardPadding,
            spacing: Space.md, max: cardMaxHeight)
    }
    /// Recent one-second samples, oldest first. Longer than the visible
    /// minute: the capsule panel's graph slides samples in from the right
    /// and out on the left (see `graphRingCapacity`). The card reads
    /// `speedWindow`.
    private(set) var history: [SpeedSample] = []
    /// Count of samples recorded so far. A sample's slot in the capsule
    /// panel's graph ring is its count mod `graphRingCapacity`.
    private(set) var sampleTick = 0
    /// Sticky graph axis ceiling in bytes/s, shared by the card graph and
    /// the capsule panel via the payload. Rises the moment a sample needs
    /// more headroom; decays only after the whole window sits far below it
    /// for a while — a per-second rescale makes peaks look like they breathe
    /// on spiky traffic, which is exactly what the axis must not do.
    private(set) var graphCeiling: Double = 5000
    @ObservationIgnored private var ceilingLowStreak = 0
    /// Card expansion. `collapsing` hides card content before the shrink.
    private(set) var expanded = false
    private(set) var collapsing = false
    /// The staged pull-out reveal: false while the shape is still growing
    /// out of the notch band, true once the content blooms (spring scale +
    /// fade) — the content follows the shape, it never rides the resize.
    private(set) var cardRevealed = false
    /// The staged-collapse completion, so a collapse in flight is visible to
    /// the state machine (a re-open cancels it and reverses).
    private var collapseTask: Task<Void, Never>?
    /// The card-content bloom timer (Motion.revealDelay after expand).
    @ObservationIgnored private var revealTask: Task<Void, Never>?
    /// Pointer over the collapsed flanks: the island material shows.
    private(set) var hovered = false
    /// Debounces pointer-exit dither along the notch bottom edge
    /// (Motion.hoverExitDelay).
    @ObservationIgnored private var hoverExitTask: Task<Void, Never>?
    /// Arms the peek after Motion.hoverIntentDelay, so a pointer that only
    /// brushes the notch never pops the row.
    @ObservationIgnored private var hoverEnterTask: Task<Void, Never>?
    /// Pointer parked on the notch: the strip peeks one hint row below the
    /// notch — live download speed, region, and a click invite — so the notch
    /// reads as clickable (2026-12-26 user request). The window controller
    /// animates the frame; the view renders the row.
    private(set) var peeking = false
    var onPeekChange: (() -> Void)?
    /// A fullscreen app covers the notch screen: the island hides.
    private(set) var fullscreen = false
    /// The single mutually exclusive collapsed presentation mode:
    /// - `.systemPill`: macOS 27.3+ Live Activity capsule / Dynamic Island
    /// - `.notchLeft`: both ↓ and ↑ left of the notch
    /// - `.notchFlanks`: ↓ left, ↑ right of the notch (14″/16″/pill fallback)
    /// - `.menuBarIcons`: two-row iStat-style readout inside menu bar icons
    private(set) var displayMode: DisplayMode = .notchFlanks
    /// True when the system Live Activity owns the readout (compat view).
    var systemIslandActive: Bool { displayMode.showsSystemPill }
    /// Active network bearer from NWPathMonitor (Wi-Fi / Ethernet / 5G Hotspot).
    private(set) var bearer: NetworkBearer = .wifi
    private(set) var liveActivityLens: LiveActivityLens = .routeGeo
    /// Inline reset confirmation prompt shown inside the Live Activity inset.
    private(set) var confirmingReset = false
    /// Rolling VPN vs Direct split tracker (fed by the 1 Hz counter ticks).
    @ObservationIgnored private var vpnSplit = VPNSplitTracker()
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
        let nettopOnlyWhenExpanded: Bool
        if d.object(forKey: "nettopOnlyWhenExpanded") != nil {
            nettopOnlyWhenExpanded = d.bool(forKey: "nettopOnlyWhenExpanded")
        } else {
            nettopOnlyWhenExpanded = true
        }
        return NetworkTelemetryConfig(
            localNettopEnabled: localNettop,
            nettopOnlyWhenExpanded: nettopOnlyWhenExpanded,
            reverseDNSEnabled: d.bool(forKey: "reverseDNSEnabled"),
            latencyProbeEnabled: d.bool(forKey: "latencyProbeEnabled"),
            latencyTarget: d.string(forKey: "latencyTarget") ?? "",
            peerGeoSource: PeerGeoSource.resolved(d.string(forKey: "peerGeoSource")),
            peerGeoMMDBPath: d.string(forKey: "peerGeoMMDBPath") ?? "",
            peerGeoEndpointTemplate: d.string(forKey: "peerGeoEndpointTemplate") ?? ""
        )
    }
    /// No notch on this screen: the island renders as a floating capsule.
    private(set) var pill = false
    /// status-item run (points; 0 = hug the notch). The window widens to
    /// match; the freed gap keeps the icons visible and clickable.
    private(set) var dodgeRight: CGFloat = 0
    /// True when no status-item run could be measured right of the notch —
    /// a secondary-display menu bar clones the primary's icons and neither
    /// AX nor CGWindowList exposes the clones. Both speed clusters then sit
    /// LEFT of the cutout so the cloned icons stay visible and clickable
    /// with no dodge at all.
    private(set) var leftOnly = true
    /// True while macOS's "show hidden menu bar items" toggle is expanded on
    /// the island's screen. The collapsed speeds step aside, like the app
    /// menu does, so the expanded status icons stay legible and clickable.
    private(set) var menuBarOverflowExpanded = false

    /// True only when BOTH the running macOS version is 27.3+ AND the
    /// ActivityKit overlay is installed in this binary.
    static var systemPillEffective: Bool {
        DisplayMode.systemPillSupported && SystemIslandHook.isInstalled
    }

    /// Single point of truth for switching between the four mutually exclusive
    /// display modes. Always tears down the inactive surfaces immediately so
    /// two readouts can never coexist.
    func setDisplayMode(_ mode: DisplayMode, persist: Bool = true) {
        let resolved = mode == .systemPill && !Self.systemPillEffective ? .notchFlanks : mode
        displayMode = resolved
        if persist {
            UserDefaults.standard.set(resolved.rawValue, forKey: "displayMode")
            UserDefaults.standard.set(resolved.showsSystemPill, forKey: "systemIsland")
            UserDefaults.standard.set(resolved.showsMenuBarItem, forKey: "menuBarItem")
        }
        applyDisplayMode()
    }

    /// Reconciles every readout surface (Live Activity, NSStatusItem, NSPanel)
    /// to the active `displayMode`. Called at launch and on every mode switch.
    func applyDisplayMode() {
        MenuBarReadout.shared.setEnabled(displayMode.showsMenuBarItem)
        if displayMode.showsMenuBarItem {
            publishMenuBar()
        }
        if displayMode.showsSystemPill {
            SystemIslandHook.activate?()
            publishSystemIsland(force: true)
        } else {
            SystemIslandHook.deactivate?()
        }
        if displayMode.forcesLeftOnly {
            leftOnly = true
            dodgeRight = 0
        }
        onDisplayModeChange?(displayMode)
        onSystemIslandChange?(displayMode.showsSystemPill)
    }

    /// Legacy adapter kept for SelfTest compatibility.
    func setSystemIslandActive(_ value: Bool) {
        setDisplayMode(value ? .systemPill : .notchFlanks, persist: false)
    }
    func setMenuBarOverflowExpanded(_ value: Bool) {
        guard menuBarOverflowExpanded != value else { return }
        menuBarOverflowExpanded = value
    }

    /// The frontmost app's menu run overlaps the island's left flank:
    /// the speeds yield until the run clears — same surface
    /// treatment as the overflow expand, the flanks render nothing.
    private(set) var flanksSuppressed = false

    func setFlanksSuppressed(_ value: Bool) {
        guard flanksSuppressed != value else { return }
        flanksSuppressed = value
    }

    init() {
        // Persisted choice; a snapshot run can force a mode via the env.
        if let forced = ProcessInfo.processInfo.environment["APP_FLANK_MODE"],
           let forced = FlankSource(rawValue: forced) {
            flankSource = forced
        } else {
            flankSource = FlankSource(
                rawValue: UserDefaults.standard.string(forKey: "flankSource") ?? "") ?? .total
        }
        if Snapshot.isActive {
            displayMode = .notchFlanks
        } else {
            displayMode = DisplayMode.resolved(
                UserDefaults.standard.string(forKey: "displayMode"),
                supportsSystemPill: Self.systemPillEffective
            )
        }
        if displayMode.forcesLeftOnly { leftOnly = true }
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
        let storedBillingDay = defaults.integer(forKey: "usageBillingStartDay")
        usageBillingStartDay = storedBillingDay > 0 ? min(max(storedBillingDay, 1), 28) : 1
        if let envWidth = ProcessInfo.processInfo.environment["APP_WIDTH_TIER"] {
            widthTier = FlankWidthTier.resolved(envWidth)
        } else {
            widthTier = FlankWidthTier.resolved(defaults.string(forKey: "flankWidthTier"))
        }
        resolvedWidth = widthTier.fixedTier ?? .medium
        notchPosition = NotchPositionPreference.resolved(defaults.string(forKey: "notchPosition"))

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
        publishMenuBar()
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

    func setWidthTier(_ tier: FlankWidthTier, persist: Bool = true) {
        guard widthTier != tier else { return }
        widthTier = tier
        if persist {
            UserDefaults.standard.set(tier.rawValue, forKey: "flankWidthTier")
        }
        if let fixed = tier.fixedTier {
            resolvedWidth = fixed
        }
        onNotchLayoutPreferenceChange?()
    }

    func setResolvedWidth(_ width: ResolvedFlankWidth) {
        guard resolvedWidth != width else { return }
        resolvedWidth = width
    }

    func setNotchPosition(_ position: NotchPositionPreference, persist: Bool = true) {
        guard notchPosition != position else { return }
        notchPosition = position
        if persist {
            UserDefaults.standard.set(position.rawValue, forKey: "notchPosition")
        }
        onNotchLayoutPreferenceChange?()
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
            if !self.expanded {
                let s = self.telemetrySampler
                await s.setDemandActive(false)
            }
        }
        #endif
    }

    private func syncTelemetryDemand() {
        #if !APP_STORE
        let active = expanded || lensDemandTask != nil
        let sampler = telemetrySampler
        Task { await sampler.setDemandActive(active) }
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

    func setFlankSource(_ value: FlankSource) {
        guard flankSource != value else { return }
        flankSource = value
        UserDefaults.standard.set(value.rawValue, forKey: "flankSource")
        // The next 1 Hz sample applies the new aggregation.
    }

    func setDodgeRight(_ value: CGFloat) {
        guard dodgeRight != value else { return }
        dodgeRight = value
    }

    func setLeftOnly(_ value: Bool) {
        guard leftOnly != value else { return }
        leftOnly = value
    }

    /// Reserved width of the hover region slot: nonzero once a region is
    /// known — the panel frame always includes it so hover growth is a pure
    /// in-window shape animation (no window moves).
    var regionSlotWidth: CGFloat {
        guard let region, !region.notchText.isEmpty else { return 0 }
        return Island.regionSlotWidth
    }
    /// Called when the fullscreen verdict flips; the controller orders the
    /// panel out and back.
    var onFullscreenChange: ((Bool) -> Void)?
    /// Called whenever the mutually exclusive display mode changes.
    var onDisplayModeChange: ((DisplayMode) -> Void)?
    /// Called by the view on toggle; the window controller resizes the panel.
    var onExpandedChange: ((Bool) -> Void)?
    /// Called when the fitted card height changes — CardView measured more
    /// or less content. While the card is open the controller springs the
    /// panel to the new height.
    var onCardHeightChange: (() -> Void)?
    /// Fired exactly when the staged collapse lands (the flanks swap in):
    /// the controller snaps the panel from the notch band to the strip in
    /// the same run-loop turn, so no frame ever shows the black shape at
    /// the strip.
    var onCollapseLanded: (() -> Void)?
    /// Called whenever the region mutates; the window controller re-syncs
    /// the panel frame with the reserved region slot.
    var onRegionChange: (() -> Void)?
    /// Called when the system-island toggle flips; the controller makes the
    /// collapsed panel click-through (or takes the mouse back).
    var onSystemIslandChange: ((Bool) -> Void)?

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

    /// Click, hotkey, and accessibility action all land here.
    func toggleExpanded() {
        // A collapse in flight is logically collapsed: toggling re-opens
        // (reversal), it never sends a second collapse into the guard.
        setExpanded(!(expanded && !collapsing))
    }

    func setExpanded(_ value: Bool) {
        // Re-open mid-collapse is a REVERSAL, not a no-op: `expanded` stays
        // true through the flight, so the equality guard must let it through.
        guard expanded != value || (value && collapsing) else { return }
        if value {
            refreshPublicIPIfNeeded()
            refreshWifiSignal()
            // The card owns the strip; a peek must not survive into it.
            peeking = false
            // No pending intent task may land after the expansion.
            hoverEnterTask?.cancel()
            hoverEnterTask = nil
        }
        revealTask?.cancel()
        revealTask = nil
        guard value else {
            // One-piece collapse: the shape starts shrinking NOW while the content
            // fades on top of it; the flanks swap in when the shrink lands — never
            // mid-flight, which re-laid-out the content and jittered (002).
            guard !collapsing else { return }
            collapsing = true
            cardRevealed = false
            onExpandedChange?(false)
            collapseTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(Motion.collapseDuration))
                // `expanded` is still true here — flipping it is this task's
                // whole job; a reversal sets `collapsing` false first, so the
                // guard below kills a cancelled landing.
                guard let self, self.collapsing else { return }
                self.expanded = false
                self.collapsing = false
                self.syncTelemetryDemand()
                // The pointer may be parked on the strip again: re-derive
                // the peek from the last hover before the landing callback.
                if !self.pill { self.setPeeking(self.hovered) }
                self.onCollapseLanded?()
            }
            return
        }
        // Reversal: cancel the staged landing so the flanks never swap in and
        // the panel never snaps to the strip; the shape re-springs from its
        // current frame (resize retargets from panel.frame).
        collapseTask?.cancel()
        collapseTask = nil
        let reversing = collapsing
        collapsing = false
        expanded = true
        // Reversal: the content is fading out ON the shrinking shape; fade it
        // back in on the re-growing shape (dismissFade's reverse) — the
        // one-piece language, never a second bloom. Fresh expand stages the
        // bloom as before; snapshots settle instantly.
        if reversing { cardRevealed = true } else { cardRevealed = Snapshot.isActive }
        syncTelemetryDemand()
        onExpandedChange?(true)
        guard !cardRevealed else { return }
        revealTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Motion.revealDelay))
            guard let self, !Task.isCancelled, self.expanded, !self.collapsing else { return }
            self.cardRevealed = true
        }
    }

    /// Pointer over the collapsed flanks: the island material shows.
    /// Entry is immediate; exit waits 80 ms (skipped in automation) so minor
    /// cursor dither along the notch border does not flicker the peek band.
    func setHovered(_ value: Bool) {
        guard !expanded, !Snapshot.isActive else { return }
        if value {
            hoverExitTask?.cancel()
            hoverExitTask = nil
            guard !hovered else {
                // Still hovered, but a jitter out and back inside the exit
                // delay cancelled the pending peek: arm it again.
                if !peeking, hoverEnterTask == nil { armPeek() }
                return
            }
            // The wing material flips at once; only the peek waits for the
            // pointer to rest (Motion.hoverIntentDelay).
            hovered = true
            armPeek()
        } else {
            hoverEnterTask?.cancel()
            hoverEnterTask = nil
            guard hovered else { return }
            if SelfTest.requested {
                hoverExitTask?.cancel()
                hoverExitTask = nil
                hovered = false
                setPeeking(false)
                return
            }
            guard hoverExitTask == nil else { return }
            hoverExitTask = Task { [weak self] in
                try? await Task.sleep(for: Motion.hoverExitDelay)
                guard let self, !Task.isCancelled else { return }
                self.hoverExitTask = nil
                self.hovered = false
                self.setPeeking(false)
            }
        }
    }

    /// Arms the peek once the pointer has rested on the island for
    /// `Motion.hoverIntentDelay`. The self-test path is immediate for
    /// determinism.
    private func armPeek() {
        if SelfTest.requested {
            setPeeking(true)
            return
        }
        hoverEnterTask = Task { [weak self] in
            try? await Task.sleep(for: Motion.hoverIntentDelay)
            guard let self, !Task.isCancelled else { return }
            self.hoverEnterTask = nil
            self.setPeeking(true)
        }
    }

    /// Arms/disarms the peek. Retracting is always allowed — an expanded
    /// card must never leave a stale peek behind; arming needs a collapsed
    /// strip with its flanks actually shown, never in snapshot runs.
    func setPeeking(_ value: Bool) {
        guard peeking != value, !pill, !Snapshot.isActive,
              !(value && (expanded || menuBarOverflowExpanded || flanksSuppressed)) else { return }
        peeking = value
        onPeekChange?()
    }

    /// Snapshot fixture: pins the hover state so the wing material renders.
    /// `setHovered` is gated off in snapshot mode for determinism; this is
    /// the only force path (mirrors the seed*ForSnapshot family).
    func forceHoverForSnapshot() {
        hovered = true
    }

    /// Snapshot fixture: pins the hover + peek band so the downward peek row
    /// is visually verified in snapshots.
    func forcePeekForSnapshot() {
        hovered = true
        peeking = true
    }

    /// Pill fallback switches the collapsed material to a capsule; the
    /// controller sets the matching strip height.
    func setPill(_ value: Bool) {
        guard pill != value else { return }
        pill = value
    }

    func setIslandHeight(_ height: CGFloat) {
        islandHeight = height
    }

    /// CardView's measured heights, reported from its layout. Only a change
    /// of a point or more is written: the layout reports every pass, and an
    /// equal write would notify on every tick.
    func setCardScrollHeight(_ height: CGFloat) {
        guard abs(height - cardScrollHeight) >= 1 else { return }
        let before = cardHeight
        cardScrollHeight = height
        cardHeightChanged(from: before)
    }

    func setCardFooterHeight(_ height: CGFloat) {
        guard abs(height - cardFooterHeight) >= 1 else { return }
        let before = cardHeight
        cardFooterHeight = height
        cardHeightChanged(from: before)
    }

    /// The controller states the room the screen has for the card. It sets
    /// the panel frame itself right after, so this does not call back.
    func setCardMaxHeight(_ height: CGFloat) {
        guard height != cardMaxHeight else { return }
        cardMaxHeight = height
    }

    private func cardHeightChanged(from before: CGFloat) {
        guard cardHeight != before else { return }
        onCardHeightChange?()
    }

    /// Public IPv4 for the card row: the geo fetch's own IP.
    var publicIPText: String? { region?.ip }

    /// Proof that a URL came from the capsule this app filled in itself
    /// (see `CapsuleAction`). Fresh at every launch.
    private(set) var actionToken = CapsuleAction.makeToken()

    /// What the capsule's Quit button does. The app delegate terminates;
    /// the self-test only looks.
    var onQuitRequested: (() -> Void)?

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

    /// Copies to the pasteboard and flashes "Copied" on the row.
    func copy(_ value: String, row: String? = nil) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(value, forType: .string)
        copied = value
        copiedRow = row
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(Motion.copiedHold))
            if self?.copied == value {
                self?.copied = nil
                self?.copiedRow = nil
            }
        }
    }

    /// Puts one of the panel's addresses on the clipboard, by the row name
    /// the capsule sends. A row the app has no address for does nothing.
    func copyAddress(named row: String) {
        guard let value = addressValue(forRow: row) else { return }
        copy(value, row: row)
    }

    /// Fetches region + public IP when the card opens, at most once per
    /// network per 15 s (failure cooldown). Best-effort.
    func refreshPublicIPIfNeeded() {
        refreshRegionIfNeeded()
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
    /// Single region mutation point: fires `onRegionChange` so the window
    /// controller can re-sync the frame with the reserved region slot.
    private func setRegion(_ value: GeoLocation?) {
        guard region != value else { return }
        region = value
        if !Snapshot.isActive, !SelfTest.requested {
            LocalNotifier.shared.observePublicIP(value?.ip)
        }
        onRegionChange?()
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
    /// Drives the public-row loading state and the offline region rule.
    var publicIPLoading: Bool { regionInFlight }
    /// Below Traffic.idleFloor the flanks dim their digits.
    var isIdle: Bool { download + upload < Traffic.idleFloor }
    /// NWPathMonitor verdict. False = disconnected: the region clears and
    /// fetches stop until the network recovers. Observable because the Card
    /// shows it as Connection; SelfTest also sets it directly.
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

    /// When the most recent 1 Hz sample was taken — the graph flows the
    /// polyline left between samples from this date. Read-only view over
    /// `lastSample`; the ring buffer itself stays encapsulated.
    var lastSampleDateForGraph: Date? { lastSample }

    /// Highest Speed in the rolling window, for the Card's Peak label.
    /// The graph itself floors its own scale at 4 KB/s so idle
    /// traffic still reads as a line; the label reports the true maximum.
    var peakSpeed: Double {
        speedWindow.reduce(0.0) { max($0, max($1.down, $1.up)) }
    }

    /// The newest 60 samples: the rolling window the graphs show.
    var speedWindow: ArraySlice<SpeedSample> { history.suffix(60) }

    /// Compact span label for the 60-sample window ("60 s", "3 m", "5 m").
    var graphWindowLabel: String {
        LiveActivityNetworkIntel.formatWindowSpan(seconds: refreshInterval.rawValue * 60)
    }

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
            let demand = expanded || lensDemandTask != nil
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
        stopTimer()
        stopTelemetrySampler()
        stopFullscreenWatchers()
        stopObservingSystemWake()
        monitor.cancel()
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        self.activity = nil
    }
    @ObservationIgnored private let monitor = NWPathMonitor()

    func setNetworkSatisfied(_ satisfied: Bool) {
        setNetworkPath(satisfied: satisfied, bearer: satisfied ? bearer : .offline)
    }

    func setNetworkPath(satisfied: Bool, bearer nextBearer: NetworkBearer) {
        let changed = (networkSatisfied != satisfied) || (bearer != nextBearer)
        guard changed else { return }
        networkSatisfied = satisfied
        bearer = satisfied ? nextBearer : .offline
        addressesStale = true
        if !Snapshot.isActive, !SelfTest.requested {
            LocalNotifier.shared.observeConnection(satisfied: satisfied, bearer: bearer)
        }
        if wifiSignalEnabled && expanded {
            refreshWifiSignal()
        }
        refreshRegionIfNeeded()
        publishSystemIsland()
        publishMenuBar()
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
            everActive: everActive, followActive: flankSource == .active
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

    /// Fullscreen apps win the notch screen: the island gets out of the way
    /// (no black bar over someone's video) AND the sampler PAUSES — nothing
    /// visible renders in fullscreen (the island is ordered out, the pill
    /// hides with the menu bar), so the 1 Hz work stops instead of running
    /// under someone's video. The exit is detected by a workspace
    /// space-change observer, which wakes sampling the moment the fullscreen
    /// space is left — no timer needed while paused (the 1 s return).
    /// Single-display scope: on an external display the pill would freeze
    /// during the built-in screen's fullscreen — acceptable for v1.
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
        onFullscreenChange?(covered)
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
    }

    private func stopObservingSystemWake() {
        let nc = NSWorkspace.shared.notificationCenter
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
            everActive: everActive, followActive: flankSource == .active
        )
        vpnSplit.record(previous: previous, now: now)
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
            let activeVPN = vpnSplit.activeTunnel ?? tick.interfaces.first(where: \.isVPN)?.name
            LocalNotifier.shared.observeVPN(activeInterface: activeVPN, networkSatisfied: networkSatisfied)
        }
        if wifiSignalEnabled && expanded {
            wifiPollCounter += 1
            if wifiPollCounter >= 3 {
                wifiPollCounter = 0
                refreshWifiSignal()
            }
        }
        refreshAddresses(interfaceNames: tick.interfaces.map(\.name))
        if flankRows != tick.flankRows { flankRows = tick.flankRows }
        guard let active = tick.active, let headline = tick.headline else {
            // Nothing moved on any interface: keep the interface name.
            publishHeadline(down: 0, up: 0)
            recordSample(SpeedSample(down: 0, up: 0))
            publishSystemIsland()
            publishMenuBar()
            return
        }
        publishHeadline(down: headline.bytesInPerSecond, up: headline.bytesOutPerSecond)
        if interfaceName != active.name { interfaceName = active.name }
        recordSample(SpeedSample(down: download, up: upload))
        publishSystemIsland()
        publishMenuBar()
    }

    /// Publishes the collapsed/card headline only when a value changed.
    /// `@Observable` notifies on assignment even when the new value equals
    /// the old one, and this runs once a second for as long as the app is open.
    private func publishHeadline(down: Double, up: Double) {
        if download != down { download = down }
        if upload != up { upload = up }
        let nextDownTier = SpeedTier.resolve(download, previous: downloadTier)
        let nextUpTier = SpeedTier.resolve(upload, previous: uploadTier)
        if downloadTier != nextDownTier { downloadTier = nextDownTier }
        if uploadTier != nextUpTier { uploadTier = nextUpTier }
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
        downloadTier = SpeedTier.of(down)
        uploadTier = SpeedTier.of(up)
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
    private static let systemIslandInterval: TimeInterval = 3.0

    /// The formatted snapshot shared by both readout seams: per-direction
    /// units so mixed speeds (e.g. 18.6 MB/s down + 3.1 KB/s up) render
    /// faithfully everywhere instead of forcing one shared unit.
    private var speedPayload: (down: String, downUnit: String, up: String, upUnit: String, offline: Bool) {
        let down = SpeedFormat.format(download, unit: speedUnit)
        let up = SpeedFormat.format(upload, unit: speedUnit)
        return (down.value, down.unit, up.value, up.unit, !networkSatisfied)
    }

    /// Pushes the current snapshot into the menu bar item. A cheap
    /// no-op while the item is off; identical payloads never redraw.
    func publishMenuBar() {
        let payload = speedPayload
        MenuBarReadout.shared.update(
            down: payload.down, downUnit: payload.downUnit,
            up: payload.up, upUnit: payload.upUnit,
            offline: payload.offline
        )
    }

    /// Pushes the current snapshot into the system-island seam: per-direction
    /// compact/minimal speeds AND the network-intelligence expanded payload.
    /// Unchanged snapshots never cross the seam; passive ticks pace to 3 s so
    /// the peripheral capsule stays calm.
    func publishSystemIsland(force: Bool = false) {
        // Skip all per-second ring & string allocations when another surface
        // owns the menu bar (SelfTest injects its own hook closure).
        guard force || SelfTest.requested || displayMode.showsSystemPill else { return }
        let payload = speedPayload
        let compactDown = SpeedFormat.compact(download, unit: speedUnit)
        let compactUp = SpeedFormat.compact(upload, unit: speedUnit)
        let minimal = SpeedFormat.minimal(down: download, up: upload, unit: speedUnit)
        let vpnIface = vpnSplit.activeTunnel ?? interfaces.first(where: \.isVPN)?.name ?? ""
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
            network: intel
        )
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
