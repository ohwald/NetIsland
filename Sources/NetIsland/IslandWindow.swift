import AppKit
import NetIslandKit
import os
import SwiftUI

/// Bridge so non-SwiftUI code (Snapshot) can open the Settings scene with
/// the supported API: a zero-size view in the island panel captures the
/// `openSettings` environment action at launch.
@MainActor
final class SettingsOpener: ObservableObject {
    static let shared = SettingsOpener()
    var open: (() -> Void)?

    func openIfPossible() -> Bool {
        guard let open else { return false }
        open()
        return true
    }
}

private struct SettingsCapture: View {
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onAppear { SettingsOpener.shared.open = { openSettings() } }
    }
}


/// The borderless panel that pins the island over the notch.
///
/// Level `.statusBar` with `canJoinAllSpaces` + `fullScreenAuxiliary` keeps it
/// above app windows on every Space (the NotchKit pattern). Frame geometry
/// comes from the notch screen at runtime; nothing about the notch is
/// hard-coded.
@MainActor
final class GapPassThroughContainer: NSView {
    /// The gap's x range in this view's coordinates.
    var gapRange: Range<CGFloat> = 0..<0
    /// The system Live Activity owns the collapsed readout — the
    /// whole panel is dead to the mouse so the system pill and the icons
    /// behind stay clickable. The card (expanded) resets this.
    var passThroughAll = false

    override func hitTest(_ point: NSPoint) -> NSView? {
        if passThroughAll { return nil }
        let local = convert(point, from: superview)
        if gapRange.contains(local.x) { return nil }
        return super.hitTest(point)
    }
}

@MainActor
final class IslandWindowController: NSObject {
    static let shared = IslandWindowController()

    /// The pure geometry for a screen. The only place NSScreen is converted
    /// into plain numbers; the arithmetic lives in Kit where table tests
    /// cover it. Shipped Island dimensions are passed in as values.
    private static func geometry(on screen: NSScreen,
                                 flankWidth: CGFloat = Island.flankWidth,
                                 pillWidth: CGFloat = Island.pillWidth,
                                 cardHeight: CGFloat = Island.cardHeight) -> NotchGeometry {
        let metrics = NotchGeometry.Metrics(
            flank: flankWidth,
            clearance: Island.cloneClearance,
            pillWidth: pillWidth,
            pillHeight: Island.pillHeight,
            pillTopMargin: Island.pillTopMargin,
            cardWidth: Island.cardWidth,
            cardHeight: cardHeight)
        return NotchGeometry(screenFrame: screen.frame,
                            leftArea: screen.auxiliaryTopLeftArea,
                            rightArea: screen.auxiliaryTopRightArea,
                            topInset: screen.safeAreaInsets.top,
                            metrics: metrics)
    }

    /// The dodge gap's x range inside the content container: everything
    /// between the notch zone's end and the ↑ cluster — dead to the mouse.
    static func gapRange(width: CGFloat, dodgeRight: CGFloat,
                         flankWidth: CGFloat = Island.flankWidth) -> Range<CGFloat> {
        NotchGeometry.gapRange(width: width, dodge: dodgeRight,
                               flank: flankWidth)
    }

    /// Exposed for the self-test and snapshot mode.
    private(set) var panel: NSPanel?
    let model = IslandModel()

    /// The screen the island sits on: the BUILT-IN display when it has a
    /// notch (external monitors with camera housings also report top
    /// insets), falling back to any notched screen.
    static var notchScreen: NSScreen? {
        let notched = NSScreen.screens.filter { $0.safeAreaInsets.top > 0 }
        let builtin = notched.first { screen in
            guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
                as? NSNumber else { return false }
            return CGDisplayIsBuiltin(CGDirectDisplayID(number.int32Value)) != 0
        }
        return builtin ?? notched.first ?? NSScreen.main
    }

    /// Which display the island occupies. Multi-display arrangements cannot
    /// be auto-resolved reliably: macOS clones status items onto a secondary
    /// menu bar and AX measurement is unreliable on 27.2, so a notched
    /// display that is not primary overlaps them. The person chooses instead
    /// (Settings > Display); defaults to the notched display, which is the
    /// original single-display look.
    enum Placement: String {
        case notched
        case main
    }

    static var placement: Placement {
        Placement(rawValue: UserDefaults.standard.string(forKey: "islandPlacement") ?? "")
            ?? .notched
    }

    /// Where the pill goes: a display WITHOUT a notch, so the opaque capsule
    /// is never centred behind the housing. Falls back to the main screen.
    static var pillScreen: NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top == 0 } ?? NSScreen.main
    }

    /// Collapsed island frame. The arithmetic (and its rationale) lives in
    /// `NetIslandKit/NotchGeometry.swift`; this wrapper only converts the
    /// screen. nil when the screen has no usable notch.
    static func islandFrame(on screen: NSScreen, dodgeRight: CGFloat = 0,
                            slot: CGFloat = 0, leftOnly: Bool = false,
                            flankWidth: CGFloat = Island.flankWidth) -> NSRect? {
        Self.geometry(on: screen, flankWidth: flankWidth)
            .islandFrame(slot: slot, dodge: dodgeRight, leftOnly: leftOnly)
    }

    func show() {
        guard panel == nil else { return }
        // Placement is the person's choice, not an auto-detection: no
        // heuristic handles every multi-display arrangement. On the main
        // display the opaque pill keeps other menu-bar items from showing
        // through; on the notched display the island keeps its original look.
        if let surface = collapsedSurface() {
            setUpPanel(frame: surface.frame, on: surface.screen, pill: surface.pill)
            model.setIslandHeight(surface.pill ? Island.pillHeight
                                               : surface.screen.safeAreaInsets.top)
        } else {
            Logger(subsystem: "com.nux.netisland", category: "window")
                .warning("no screen available — island not shown")
            return
        }
        model.onExpandedChange = { [weak self] expanded in
            MainActor.assumeIsolated { self?.resize(expanded: expanded) }
        }
        model.onCardHeightChange = { [weak self] in
            MainActor.assumeIsolated { self?.cardHeightChanged() }
        }
        model.onPeekChange = { [weak self] in
            MainActor.assumeIsolated { self?.applyPeek() }
        }
        model.onCollapseLanded = { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                // Always restore click-through on collapse (including notchless
                // screens in `.menuBarIcons` / `.systemPill` modes).
                self.syncSystemIslandPassThrough()
                // The retract spring is settled (retractResponse lands inside
                // collapseDuration) and the flanks just swapped in: snap the
                // panel from the notch band to the strip — the shape is
                // notch-sized and invisible, so the move shows nothing.
                guard let panel = self.panel, !self.model.pill,
                      let screen = panel.screen ?? Self.notchScreen else { return }
                self.frameSpring.stop()
                if let target = self.collapsedFrame(on: screen) {
                    panel.setFrame(target, display: true)
                }
                self.updateGapRange()
                self.applyPeek()
            }
        }
        model.onRegionChange = { [weak self] in
            MainActor.assumeIsolated { self?.syncSlotFrame() }
        }
        model.onFullscreenChange = { [weak self] hidden in
            MainActor.assumeIsolated { self?.setFullscreen(hidden) }
        }
        model.onDisplayModeChange = { [weak self] _ in
            MainActor.assumeIsolated { self?.applyDisplayModeChange() }
        }
        model.onSystemIslandChange = { [weak self] _ in
            MainActor.assumeIsolated { self?.syncSystemIslandPassThrough() }
        }
        model.onNotchLayoutPreferenceChange = { [weak self] in
            MainActor.assumeIsolated { self?.applyNotchLayoutPreferenceChange() }
        }
        syncSystemIslandPassThrough()
        // The poll is re-armed after every measurement (`armDodgePoll`);
        // its first run keeps the old five-second delay. It is the backstop
        // for slower changes: the clock's width, indicators, Live
        // Activities, and apps that add a status item while launching.
        dodgePolling = true
        armDodgePoll(after: Self.dodgeTightPoll)
        // A frontmost switch swaps the app-menu run instantly — the
        // run's width is the left flank's constraint, so remeasure NOW
        // instead of waiting for the poll. Apps that add a status item
        // while launching are picked up by the poll: their icon joins the
        // free end of the run, away from the island. (Observing every
        // launch and quit was tried and removed: on a Mac where helpers
        // come and go all the time it cost more than the poll saved.)
        workspaceObservers = [NSWorkspace.didActivateApplicationNotification].map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshDodge() }
            }
        }
        refreshDodge()
        model.start()
        refreshOverflowMonitoring()
    }

    /// Creates the borderless panel with its collapsed frame.
    private func setUpPanel(frame: NSRect, on screen: NSScreen, pill: Bool) {
        let panel = NSPanel(contentRect: frame,
                            styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered,
                            defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovableByWindowBackground = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.ignoresMouseEvents = false

        let hosting = NSHostingView(rootView:
            IslandView(model: model)
                .themed()
                .overlay { SettingsCapture() }
        )
        hosting.sizingOptions = []
        let container = GapPassThroughContainer(frame: frame)
        container.autoresizesSubviews = true
        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)
        container.gapRange = Self.gapRange(width: frame.width, dodgeRight: model.dodgeRight,
                                           flankWidth: model.activeFlankWidth)
        panel.contentView = container
        panel.orderFrontRegardless()
        self.panel = panel
        model.setPill(pill)

        NotificationCenter.default.addObserver(
            self, selector: #selector(screenChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
    }

    /// Pill frame for a screen: centered, floating below the top edge.
    static func pillFrame(on screen: NSScreen, pillWidth: CGFloat = Island.pillWidth) -> NSRect {
        Self.geometry(on: screen, pillWidth: pillWidth).pillFrame()
    }

    /// Expanded card frame for a screen: same top-center anchor as the
    /// island. The height is the fitted card (`model.cardHeight`), never a
    /// layout constant — the card is as tall as its content.
    static func expandedFrame(on screen: NSScreen, cardHeight: CGFloat) -> NSRect {
        Self.geometry(on: screen, cardHeight: cardHeight).expandedFrame()
    }

    /// The fitted card never runs into the Dock: it stops
    /// `Island.cardBottomMargin` above the usable area's floor. Past that
    /// the content scrolls.
    static func cardMaxHeight(on screen: NSScreen) -> CGFloat {
        (screen.frame.maxY - screen.visibleFrame.minY - Island.cardBottomMargin)
            .rounded(.down)
    }

    /// Instance wrappers so SelfTest can assert against the same geometry
    /// the controller uses (statics are not visible to @MainActor SelfTest
    /// closures through `Self`).
    func expandedFrameOn(_ screen: NSScreen) -> NSRect {
        Self.expandedFrame(on: screen, cardHeight: model.cardHeight)
    }

    func pillFrameOn(_ screen: NSScreen) -> NSRect {
        Self.pillFrame(on: screen, pillWidth: model.activePillWidth)
    }

    /// Expanding pulls the card out of THE NOTCH: the panel first snaps to
    /// the notch band (black shape on black housing — nothing visible) and
    /// springs outward from there. Collapsing retracts into the notch, and
    /// when the model's collapse clock fires (flanks swap in) the panel
    /// snaps to the strip in the same run-loop turn. Anchoring at the notch
    /// is what kills the old mid-flight state where a black rectangle slid
    /// between the collapsed strip's position and the card (user report
    /// 2026-11-24, second screenshot: the strip parked at the left-only
    /// frame mid-animation). Pill screens have no notch: they spring
    /// between their own frames as before. Reduce Motion (or snapshot
    /// runs) snaps throughout.
    func resize(expanded: Bool) {
        // Follow the panel's own screen: in the secondary-display layout the
        // pill is on the notchless main display, so the card must open there
        // instead of jumping back to the built-in screen.
        guard let panel, let screen = (panel.screen ?? Self.notchScreen) else { return }
        // The room this screen has caps the fitted card. The frame is set
        // below, so the model does not call back for it.
        model.setCardMaxHeight(Self.cardMaxHeight(on: screen))
        if expanded && !panel.isVisible {
            panel.orderFrontRegardless()
        }
        let springLikeOld = Snapshot.isActive
            || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            || !panel.isVisible
        if model.pill {
            // Notchless: no notch to anchor at — plain spring between frames.
            let target = expanded
                ? Self.expandedFrame(on: screen, cardHeight: model.cardHeight)
                : (preExpandFrame ?? Self.pillFrame(on: screen))
            if expanded { preExpandFrame = panel.frame } else { preExpandFrame = nil }
            frameSpring.stop()
            if springLikeOld {
                panel.setFrame(target, display: true)
            } else {
                frameSpring.spring(panel: panel, from: panel.frame, to: target) { }
            }
        } else if let notch = Self.geometry(on: screen).notchFrame() {
            let wasInFlight = frameSpring.isRunning
            if expanded {
                if !wasInFlight { preExpandFrame = panel.frame }
                let dest = Self.expandedFrame(on: screen, cardHeight: model.cardHeight)
                if springLikeOld {
                    frameSpring.stop()
                    panel.setFrame(dest, display: true)
                } else if wasInFlight {
                    // Mid-collapse reversal: retarget from the live on-screen
                    // frame without snapping back to the notch band.
                    frameSpring.spring(panel: panel, from: panel.frame, to: dest) { }
                } else {
                    panel.setFrame(notch, display: true)
                    frameSpring.spring(panel: panel, from: notch, to: dest) { }
                }
            } else {
                if springLikeOld {
                    frameSpring.stop()
                    panel.setFrame(collapsedFrame(on: screen) ?? notch, display: true)
                } else {
                    frameSpring.spring(panel: panel, from: panel.frame, to: notch,
                                       response: Motion.retractResponse) { }
                }
            }
        } else {
            // No usable notch geometry (shouldn't happen where the island
            // lives): behave like the pre-notch-anchor spring.
            let target = expanded
                ? Self.expandedFrame(on: screen, cardHeight: model.cardHeight)
                : (preExpandFrame ?? (Self.islandFrame(on: screen, dodgeRight: model.dodgeRight,
                                                       slot: model.regionSlotWidth,
                                                       leftOnly: model.leftOnly) ?? panel.frame))
            if expanded { preExpandFrame = panel.frame } else { preExpandFrame = nil }
            frameSpring.stop()
            if springLikeOld {
                panel.setFrame(target, display: true)
            } else {
                frameSpring.spring(panel: panel, from: panel.frame, to: target) { }
            }
        }
        // Craft ①: the card floats above desktop content, so it carries the
        // system shadow (bigger surfaces read as thicker materials). The
        // collapsed island keeps no shadow — it must read as one surface
        // with the hardware notch.
        panel.hasShadow = expanded
        if expanded {
            // The dodge gap is a collapsed-state pass-through; on the card
            // it would eat every click in its x-range, so collapsing meant
            // hunting for the notch strip (user report 2026-11-15).
            (panel.contentView as? GapPassThroughContainer)?.gapRange = 0..<0
            armCardDismissal()
        } else {
            updateGapRange()
            disarmCardDismissal()
        }
        syncSystemIslandPassThrough()
    }

    /// CardView measured more or less content while the card is open — a
    /// VPN tunnel's row came or went, an address resolved: the panel
    /// follows the fitted height. Mid-expand the running spring retargets
    /// from the live frame: a first open's measurement lands a frame or
    /// two into the flight, while the content is still tucked against the
    /// notch. Zero overshoot (the hover spring) — a card that fits its
    /// content must not bounce past it. Reduce Motion and snapshot runs
    /// snap, same rule as resize.
    private func cardHeightChanged() {
        guard model.expanded, !model.collapsing, let panel,
              let screen = (panel.screen ?? Self.notchScreen) else { return }
        let dest = Self.expandedFrame(on: screen, cardHeight: model.cardHeight)
        guard abs(panel.frame.height - dest.height) >= 1 else { return }
        let instant = Snapshot.isActive
            || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            || !panel.isVisible
        if instant {
            frameSpring.stop()
            panel.setFrame(dest, display: true)
        } else {
            frameSpring.spring(panel: panel, from: panel.frame, to: dest,
                               response: Motion.retractResponse,
                               damping: Motion.hoverDamping) { }
        }
    }

    // MARK: Notch peek (2026-12-26 user request)

    /// The peek's one-line band under the notch strip (4 pt grid).
    static let peekRowHeight: CGFloat = 20

    /// Hovering the notch slides the strip downward one hint row — live
    /// download speed, region, and a click invite — keeping the top edge
    /// anchored at `screen.maxY`. Reduce Motion and snapshot runs set the
    /// frame directly (same rule as resize).
    func applyPeek() {
        guard let panel, let screen = (panel.screen ?? Self.notchScreen),
              !model.expanded, !model.pill else { return }
        guard let target = collapsedFrame(on: screen) else { return }
        let instant = Snapshot.isActive
            || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            || !panel.isVisible
        if instant {
            frameSpring.stop()
            panel.setFrame(target, display: true)
        } else {
            frameSpring.spring(panel: panel, from: panel.frame, to: target,
                               response: Motion.retractResponse,
                               damping: Motion.hoverDamping) { }
        }
        updateGapRange()
    }

    // MARK: Card dismissal (outside click only; 2026-12-14 decision)

    /// Global clicks outside the panel collapse the expanded card at once.
    /// Armed only while expanded, and never during automation runs —
    /// snapshot/self-test pointer state is whatever the machine happens to
    /// be doing.
    ///
    /// There is no pointer-away auto-dismiss (it superseded the 2026-11-15
    /// grace on the user's call): staring at the card must not close it.
    /// Debug with APP_DEBUG_DISMISSAL=1.
    private var dismissalMonitor: Any?
    private var keyDismissalMonitor: Any?

    private func debugDismissal(_ line: String) {
        guard ProcessInfo.processInfo.environment["APP_DEBUG_DISMISSAL"] == "1" else { return }
        FileHandle.standardError.write(Data("dismissal: \(line)\n".utf8))
    }

    private func armCardDismissal() {
        disarmCardDismissal()
        guard !Snapshot.isActive, !SelfTest.requested else { return }
        // Own-app clicks never reach a global monitor, so this fires exactly
        // for clicks on the desktop, other apps, and dead menu-bar space.
        dismissalMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.model.expanded else { return }
                self.debugDismissal("outside click → collapse")
                self.model.setExpanded(false)
            }
        }
        // Local Esc key dismissal when NetIsland owns key focus (zero extra
        // TCC permissions — no global key monitor).
        keyDismissalMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53, let self, self.model.expanded {
                self.debugDismissal("escape key → collapse")
                self.model.setExpanded(false)
                return nil
            }
            return event
        }
        debugDismissal("armed, outside click + local Esc")
    }

    private func disarmCardDismissal() {
        if let monitor = dismissalMonitor {
            NSEvent.removeMonitor(monitor)
            dismissalMonitor = nil
        }
        if let monitor = keyDismissalMonitor {
            NSEvent.removeMonitor(monitor)
            keyDismissalMonitor = nil
        }
    }

    /// The island frame cached when the card opened.
    private var preExpandFrame: NSRect?
    /// The expand/collapse window spring (the notch pull-out).
    private var frameSpring = SpringFrameAnimator()
    private var dodgeTimer: Timer?
    /// The backstop poll's two intervals. Tight while the status icons are
    /// within `dodgeTightSlack` of the flank, so a new icon could reach the
    /// island soon; relaxed once four or more icons would have to appear at
    /// once. Reading the menu bar through Accessibility is the app's
    /// largest idle cost, so it is spent only where it can matter.
    static let dodgeTightPoll: TimeInterval = 5
    static let dodgeRelaxedPoll: TimeInterval = 30
    static let dodgeTightSlack: CGFloat = 96
    /// False once the self-test stops the cadence; `refreshDodge` may still
    /// be called directly, but then it does not re-arm the poll.
    private var dodgePolling = false
    private var workspaceObservers: [NSObjectProtocol] = []
    /// Polls macOS's "show hidden menu bar items" toggle while the matching
    /// Settings switch is on.
    private var overflowTimer: Timer?
    /// Ask for Accessibility at most once per launch when the AX read is
    /// denied — a re-signed ad-hoc build loses its previous TCC grant.
    private var askedForAccessibility = false
    /// Debounce state for the layout decision: the AX read can return
    /// partial icon frames mid-refresh (a MenuBarAgent tree under
    /// construction), so a layout flip requires two consecutive identical
    /// measurements.
    /// The dodge decision module: holds the two-confirmation debounce
    /// state between ticks; this controller only feeds it plain values
    /// and applies the plan.
    private var dodgeConductor = MenuDodge()

    /// Self-test: stops the dodge cadence so frame checks are deterministic.
    func stopDodgeTimer() {
        dodgePolling = false
        dodgeTimer?.invalidate()
        dodgeTimer = nil
    }

    /// (Re-)arms the one-shot backstop poll. `refreshDodge` calls it on
    /// every exit path, so the poll never stops by accident while the
    /// window is alive.
    private func armDodgePoll(after interval: TimeInterval) {
        dodgeTimer?.invalidate()
        guard dodgePolling else { return }
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshDodge() }
        }
        timer.tolerance = interval * 0.2
        RunLoop.main.add(timer, forMode: .common)
        dodgeTimer = timer
    }

    /// Settings changed the overflow-avoidance switch, or the display
    /// arrangement changed: start/stop the 1 Hz AX poll accordingly. The
    /// timer only exists while the switch is on, so the default costs nothing.
    func refreshOverflowMonitoring() {
        overflowTimer?.invalidate()
        overflowTimer = nil
        guard UserDefaults.standard.bool(forKey: "avoidOverflowIcons") else {
            model.setMenuBarOverflowExpanded(false)
            return
        }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkMenuBarOverflow() }
        }
        RunLoop.main.add(timer, forMode: .common)
        overflowTimer = timer
        checkMenuBarOverflow()
    }

    private func checkMenuBarOverflow() {
        let ids = AXExtras.overflowIdentifiers()
        guard !ids.isEmpty else {
            // No grant yet (or MenuBarAgent has no toggle): show the speeds
            // rather than hide them on a stale guess, and ask once.
            model.setMenuBarOverflowExpanded(false)
            if !askedForAccessibility {
                askedForAccessibility = true
                AXExtras.requestAccessibility()
            }
            return
        }
        // Any display's toggle counts: macOS clones the status row onto a
        // secondary menu bar, so expanding the primary `»` can cover the
        // island on the secondary display. A third-party manager that
        // replaces the toggle is caught by the icon-position check instead.
        let toggleExpanded = MenuBarOverflow.anyExpanded(in: ids)
        var iconsIntrude: Bool?
        if let screen = panel?.screen ?? Self.notchScreen, let panel {
            iconsIntrude = AXExtras.iconsReachLeft(of: panel.frame.minX, on: screen)
        }
        model.setMenuBarOverflowExpanded(MenuBarOverflow.shouldHideSpeeds(
            toggleExpanded: toggleExpanded, iconsIntrude: iconsIntrude,
            isPill: model.pill))
    }

    /// Collapsed frame for the current state (island or pill), including the
    /// current dodge offset, the reserved region slot, and the layout mode.
    private func collapsedFrame(on screen: NSScreen) -> NSRect? {
        if model.pill { return Self.pillFrame(on: screen, pillWidth: model.activePillWidth) }
        guard var frame = Self.islandFrame(on: screen, dodgeRight: model.dodgeRight,
                                           slot: model.regionSlotWidth,
                                           leftOnly: model.leftOnly,
                                           flankWidth: model.activeFlankWidth) else { return nil }
        // AppKit origin is bottom-left: growing downward keeps `frame.maxY`
        // flush with `screen.maxY` and extends the bottom edge by one band.
        // Including peek here ensures layout/dodge ticks never clobber it.
        if model.peeking {
            frame.origin.y -= Self.peekRowHeight
            frame.size.height += Self.peekRowHeight
        }
        return frame
    }

    /// Region mutations change the reserved slot width: re-sync the panel
    /// frame (immediate, so the first card session already leaves the wide
    /// frame in place).
    private func syncSlotFrame() {
        guard let panel, !model.expanded, !model.pill,
              let screen = (panel.screen ?? Self.notchScreen ?? NSScreen.main),
              let target = collapsedFrame(on: screen),
              abs(panel.frame.width - target.width) > 0.5
              || abs(panel.frame.minX - target.minX) > 0.5 else { return }
        panel.setFrame(target, display: true)
        updateGapRange()
    }

    /// Re-derives the pass-through gap from the current panel width and
    /// dodge offset.
    private func updateGapRange() {
        // While peeking the whole strip is ours: the dodge gap pass-through
        // would eat clicks and hover in its x-range exactly when the strip
        // invites them.
        guard let container = panel?.contentView as? GapPassThroughContainer else { return }
        if model.peeking {
            container.gapRange = 0..<0
            return
        }
        container.gapRange = Self.gapRange(width: container.bounds.width,
                                           dodgeRight: model.dodgeRight,
                                           flankWidth: model.activeFlankWidth)
    }

    /// While `.systemPill` or `.menuBarIcons` owns the collapsed readout, the
    /// NSPanel renders nothing and MUST be click-through (`passThroughAll`) so
    /// the system pill and icons stay clickable. The expanded card always takes
    /// the mouse back.
    private func syncSystemIslandPassThrough() {
        guard let container = panel?.contentView as? GapPassThroughContainer else { return }
        container.passThroughAll = !model.displayMode.showsNSPanelFlanks && !model.expanded
    }

    /// Re-syncs width tier and position preference immediately.
    private func applyNotchLayoutPreferenceChange() {
        guard let panel, !model.expanded,
              let screen = (panel.screen ?? Self.notchScreen ?? NSScreen.main) else { return }
        if model.pill {
            model.setResolvedWidth(model.widthTier.fixedTier ?? .medium)
            panel.setFrame(Self.pillFrame(on: screen, pillWidth: model.activePillWidth), display: true)
            updateGapRange()
            return
        }
        let dodgeOn = UserDefaults.standard.object(forKey: "dodgeIcons") == nil
            || UserDefaults.standard.bool(forKey: "dodgeIcons")
        if !dodgeOn || model.displayMode.forcesLeftOnly || model.notchPosition == .leftFlank {
            let resolved = model.widthTier.fixedTier ?? .medium
            model.setResolvedWidth(resolved)
            let leftOnly = model.displayMode.forcesLeftOnly || model.notchPosition == .leftFlank
            applyLayout((dodge: 0, leftOnly: leftOnly), panel: panel, on: screen)
        } else {
            refreshDodge()
        }
    }

    /// Re-syncs pass-through and collapsed notch geometry whenever the user
    /// switches between the four display modes.
    private func applyDisplayModeChange() {
        syncSystemIslandPassThrough()
        guard let panel, !model.expanded, !model.pill,
              let screen = (panel.screen ?? Self.notchScreen ?? NSScreen.main) else { return }
        if model.displayMode == .notchLeft {
            model.setResolvedWidth(model.widthTier.fixedTier ?? .medium)
            applyLayout((dodge: 0, leftOnly: true), panel: panel, on: screen)
        } else if model.displayMode == .notchFlanks {
            // Immediately spread to left+right unless dodge decides otherwise.
            let dodgeOn = UserDefaults.standard.object(forKey: "dodgeIcons") == nil
                || UserDefaults.standard.bool(forKey: "dodgeIcons")
            if !dodgeOn {
                model.setResolvedWidth(model.widthTier.fixedTier ?? .medium)
                applyLayout((dodge: 0, leftOnly: model.notchPosition == .leftFlank),
                            panel: panel, on: screen)
            } else {
                refreshDodge()
            }
        }
        updateGapRange()
    }
    /// Measures the status-item run beside the notch and widens the window so
    /// the right flank sits in free space — the icons behind the dodge gap
    /// stay visible and clickable. Measurement follows the source ladder
    /// (`measuredIcons`); the layer-25 window scan covers builds old enough
    /// to still expose per-item windows. Capped at two flanks; skipped while
    /// the card is open.
    ///
    /// The flip, the AX × legacy merge, the layout decision and the
    /// two-confirmation debounce live in Kit's `MenuDodge.tick` — this
    /// function is the adapter: plain values in from NSScreen, AXExtras and
    /// WindowList, the returned plan applied out. The guard runs first so
    /// an ineligible tick costs no AX read, matching the old early return
    /// (which also left the debounce state untouched).
    func refreshDodge() {
        // Free space between the right flank and the nearest status icon.
        // With the card open nothing is measured and the long interval is
        // fine; with no icons at all it is effectively infinite.
        var slack: CGFloat = model.expanded ? .greatestFiniteMagnitude : 0
        defer {
            // Every exit path re-arms the backstop poll: tight unless the
            // icon run is far from the flank.
            armDodgePoll(after: slack >= Self.dodgeTightSlack
                         ? Self.dodgeRelaxedPoll : Self.dodgeTightPoll)
        }
        guard let panel, !model.expanded, !model.pill,
              model.displayMode.showsNSPanelFlanks,
              let screen = (panel.screen ?? Self.notchScreen ?? NSScreen.main),
              screen.auxiliaryTopLeftArea != nil,
              screen.auxiliaryTopRightArea != nil else { return }
        if model.displayMode.forcesLeftOnly {
            model.setFlanksSuppressed(false)
            applyLayout((dodge: 0, leftOnly: true), panel: panel, on: screen)
            updateGapRange()
            return
        }
        guard UserDefaults.standard.object(forKey: "dodgeIcons") == nil
                  || UserDefaults.standard.bool(forKey: "dodgeIcons") else { return }
        let geometry = Self.geometry(on: screen, flankWidth: model.activeFlankWidth,
                                     pillWidth: model.activePillWidth)
        let icons = Self.measuredIcons(geometry: geometry)
        // Same frame space as `MenuDodge.tick`: icon frames are top-left
        // origin, x shared with the screen, and only the run right of the
        // cutout counts.
        let notchRight = geometry.rightArea?.minX ?? 0
        let nearest = icons.filter { $0.minX > notchRight }.map(\.minX).min()
        if let nearest { slack = nearest - notchRight - model.activeFlankWidth }
        let plan = dodgeConductor.tick(MenuDodge.Context(
            eligible: true,
            geometry: geometry,
            primaryHeight: NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY,
            ownWindow: panel.windowNumber,
            axIcons: icons,
            legacyWindows: WindowList.onScreen(),
            slot: model.regionSlotWidth,
            menuRunEnd: AXExtras.frontmostMenuRunEnd(),
            menuClearance: Island.menuClearance,
            forceLeftOnly: model.flankSource == .split,
            positionPreference: model.notchPosition,
            widthPreference: model.widthTier))
        switch plan {
        case .apply(let dodge, let leftOnly, let width):
            model.setFlanksSuppressed(false)
            model.setResolvedWidth(width)
            applyLayout((dodge: dodge, leftOnly: leftOnly), panel: panel, on: screen)
        case .suppress:
            // The frontmost app's menus reach the flank: the speeds yield.
            // The frame stays — an empty surface is invisible and
            // the next clearing tick re-applies through the debounce.
            model.setFlanksSuppressed(true)
        case .hold:
            break
        }
        updateGapRange()
    }

    /// The icon-run sources, MERGED: per-app `AXExtrasMenuBar`
    /// (macOS 26–27.1's primary source; on 27.2 only some third-party apps —
    /// 微信, live probe — still expose their own items) plus the MenuBarAgent
    /// composite chain (27.0+, every visible item including the system ones
    /// and the overflow toggle). A partial source must never outvote the
    /// complete one: the tick aggregates occupied by max and the leading gap
    /// by min, so a union can only make the verdict MORE conservative — the
    /// earlier ladder (per-app first) measured 微信 alone, missed the system
    /// icons and the toggle entirely, and hugged straight onto the chevron.
    /// Both sources report top-left-origin frames, `MenuDodge.tick`'s
    /// input contract. Kept through the overlap rule (their frames graze
    /// the parked pile, so the rule would drop them all):
    /// - the overflow toggle (real UI that overlaps the pile by design),
    /// - the system's Live Activity pills (`live-activity-pill-`
    ///   identifiers, macOS 27.3+, placed notch-adjacent — without them the
    ///   hug trusts an "empty" gap a pill occupies and paints the ↑ cluster
    ///   under it, user report 2026-11-24),
    /// - ANY frame ≥ 90 pt wide starting inside the hug zone
    ///   [cutout.maxX, cutout.maxX + flank): the pills' unidentified
    ///   sibling containers render as plain AXGroups (live probe
    ///   2026-11-24: a game-score pill as a 130 pt group at notchRight+13),
    ///   and any other wide obstacle parked beside the notch counts too.
    private static func measuredIcons(geometry: NotchGeometry) -> [CGRect] {
        var icons = AXExtras.iconFrames().map(\.frame)
        guard let left = geometry.leftArea, let right = geometry.rightArea else { return icons }
        // AX frames are top-left-origin; x is shared with NSScreen
        // coordinates (only y flips), so the cutout's x-range carries over.
        let cutout = CGRect(x: left.maxX, y: 0,
                            width: right.minX - left.maxX, height: geometry.topInset)
        let children = AXExtras.menuBarChildrenFrames()
        let hugZone = cutout.maxX..<(cutout.maxX + Island.flankWidth)
        let wideInHugZone = children.filter { frame in
            frame.width >= 90 && hugZone.contains(frame.minX)
        }
        icons += MenuBarChain.visible(frames: children,
                                      cutout: cutout,
                                      keep: AXExtras.overflowToggleFrames()
                                          + AXExtras.liveActivityPillFrames()
                                          + wideInHugZone)
        return icons
    }

    /// Applies a measured layout decision to the panel.
    private func applyLayout(_ decision: (dodge: CGFloat, leftOnly: Bool),
                             panel: NSPanel, on screen: NSScreen) {
        model.setDodgeRight(decision.dodge)
        model.setLeftOnly(decision.leftOnly)
        guard !model.expanded, let target = collapsedFrame(on: screen) else { return }
        // Direct setFrame: animated variants have silently no-opped on this
        // borderless nonactivating panel mid-setup.
        panel.setFrame(target, display: true)
        updateGapRange()
    }

    /// Fullscreen app on the notch screen: the island steps aside entirely —
    /// collapse first so returning lands on the strip, not a floating card.
    func setFullscreen(_ hidden: Bool) {
        guard let panel else { return }
        if hidden {
            frameSpring.stop()
            // Order out FIRST: resize() snaps a hidden panel instead of
            // springing it — no display-link flight on an invisible window.
            panel.orderOut(nil)
            if model.expanded { model.setExpanded(false) }
        } else {
            panel.orderFrontRegardless()
        }
    }

    /// Settings changed the placement — run the same layout decision.
    func applyPlacementChange() { screenChanged() }

    /// Dock/Display changes: recompute frame and pill/island mode (the
    /// cached pre-expand frame no longer applies — geometry changed).
    @objc private func screenChanged() {
        guard let panel else { return }
        preExpandFrame = nil
        frameSpring.stop()
        guard let surface = collapsedSurface() else { return }
        model.setPill(surface.pill)
        if surface.pill {
            model.setResolvedWidth(model.widthTier.fixedTier ?? .medium)
            model.setIslandHeight(Island.pillHeight)
            model.setDodgeRight(0) // pill screens never dodge; stale offset would overflow the capsule
        } else {
            model.setIslandHeight(surface.screen.safeAreaInsets.top)
            // The room this screen has caps the fitted card. The frame is set
            // below, so the model does not call back for it.
            model.setCardMaxHeight(Self.cardMaxHeight(on: surface.screen))
        }
        panel.setFrame(model.expanded ? Self.expandedFrame(on: surface.screen, cardHeight: model.cardHeight)
                                      : surface.frame, display: true)
        updateGapRange()
        refreshDodge()
        refreshOverflowMonitoring()
    }

    /// Collapsed screen, pill flag, and frame for the current placement.
    /// Shared by `show()` and `screenChanged()` so a display-parameter
    /// refresh cannot leave the window pill-sized while `model.pill` flips
    /// to false on a Mac whose `notchScreen` is only the main-display fallback.
    private func collapsedSurface() -> (screen: NSScreen, pill: Bool, frame: NSRect)? {
        let islandFrame: NSRect?
        let islandScreen: NSScreen?
        if Self.placement == .notched, let screen = Self.notchScreen {
            islandScreen = screen
            islandFrame = Self.islandFrame(on: screen, dodgeRight: model.dodgeRight,
                                           slot: model.regionSlotWidth,
                                           leftOnly: model.leftOnly,
                                           flankWidth: model.activeFlankWidth)
        } else {
            islandScreen = nil
            islandFrame = nil
        }
        let pill = NotchGeometry.usesPill(placementNotched: Self.placement == .notched,
                                          islandFrameAvailable: islandFrame != nil)
        if !pill, let screen = islandScreen, let frame = islandFrame {
            return (screen, false, frame)
        }
        guard let screen = Self.pillScreen else { return nil }
        return (screen, true, Self.pillFrame(on: screen, pillWidth: model.activePillWidth))
    }
}

