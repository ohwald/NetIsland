import AppKit
import NetIslandKit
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
/// above app windows on every Space (docs/research/platform.md, NotchKit
/// pattern). Frame geometry comes from the notch screen at runtime; nothing
/// about the notch is hard-coded.
@MainActor
final class GapPassThroughContainer: NSView {
    /// The gap's x range in this view's coordinates.
    var gapRange: Range<CGFloat> = 0..<0

    override func hitTest(_ point: NSPoint) -> NSView? {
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
    private static func geometry(on screen: NSScreen) -> NotchGeometry {
        let metrics = NotchGeometry.Metrics(
            flank: Island.flankWidth,
            clearance: Island.cloneClearance,
            pillWidth: Island.pillWidth,
            pillHeight: Island.pillHeight,
            pillTopMargin: Island.pillTopMargin,
            cardWidth: Island.cardWidth,
            cardHeight: Island.cardHeight)
        return NotchGeometry(screenFrame: screen.frame,
                            leftArea: screen.auxiliaryTopLeftArea,
                            rightArea: screen.auxiliaryTopRightArea,
                            topInset: screen.safeAreaInsets.top,
                            metrics: metrics)
    }

    /// The dodge gap's x range inside the content container: everything
    /// between the notch zone's end and the ↑ cluster — dead to the mouse.
    static func gapRange(width: CGFloat, dodgeRight: CGFloat) -> Range<CGFloat> {
        NotchGeometry.gapRange(width: width, dodge: dodgeRight,
                               flank: Island.flankWidth)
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
                            slot: CGFloat = 0, leftOnly: Bool = false) -> NSRect? {
        Self.geometry(on: screen).islandFrame(slot: slot, dodge: dodgeRight,
                                              leftOnly: leftOnly)
    }

    func show() {
        guard panel == nil else { return }
        // Placement is the person's choice, not an auto-detection: no
        // heuristic handles every multi-display arrangement. On the main
        // display the opaque pill keeps other menu-bar items from showing
        // through; on the notched display the island keeps its original look.
        if Self.placement == .notched, let screen = Self.notchScreen,
           let frame = Self.islandFrame(on: screen, dodgeRight: model.dodgeRight,
                                        slot: model.regionSlotWidth,
                                        leftOnly: model.leftOnly) {
            setUpPanel(frame: frame, on: screen, pill: false)
            model.setIslandHeight(screen.safeAreaInsets.top)
        } else if let screen = Self.pillScreen {
            // Notchless / secondary display: a floating capsule near the top
            // edge. Its opaque surface is what keeps other items from
            // showing through.
            setUpPanel(frame: Self.pillFrame(on: screen), on: screen, pill: true)
            model.setIslandHeight(Island.pillHeight)
        } else {
            print("ISLAND no screen — island not shown")
            return
        }
        model.onExpandedChange = { [weak self] expanded in
            MainActor.assumeIsolated { self?.resize(expanded: expanded) }
        }
        model.onRegionChange = { [weak self] in
            MainActor.assumeIsolated { self?.syncSlotFrame() }
        }
        model.onFullscreenChange = { [weak self] hidden in
            MainActor.assumeIsolated { self?.setFullscreen(hidden) }
        }
        let dodgeTimer = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshDodge() }
        }
        RunLoop.main.add(dodgeTimer, forMode: .common)
        self.dodgeTimer = dodgeTimer
        // S-034: a frontmost switch swaps the app-menu run instantly — the
        // run's width is the left flank's constraint, so remeasure NOW
        // instead of waiting the 5 s poll. The poll stays as the backstop
        // for slower changes (clock width, indicators, Live Activities).
        frontmostObserver = NotificationCenter.default.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshDodge() }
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
        container.gapRange = Self.gapRange(width: frame.width, dodgeRight: model.dodgeRight)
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
    static func pillFrame(on screen: NSScreen) -> NSRect {
        Self.geometry(on: screen).pillFrame()
    }

    /// Expanded card frame for a screen: same top-center anchor as the island.
    static func expandedFrame(on screen: NSScreen) -> NSRect {
        Self.geometry(on: screen).expandedFrame()
    }

    /// Instance wrappers so SelfTest can assert against the same geometry
    /// the controller uses (statics are not visible to @MainActor SelfTest
    /// closures through `Self`).
    func expandedFrameOn(_ screen: NSScreen) -> NSRect {
        Self.expandedFrame(on: screen)
    }

    func pillFrameOn(_ screen: NSScreen) -> NSRect {
        Self.pillFrame(on: screen)
    }

    /// Expanding resizes the panel to the card; collapsing restores the
    /// exact pre-expansion frame (auxiliary areas can shift by a point when
    /// the menu bar reflows, so the frame is cached, not recomputed).
    func resize(expanded: Bool) {
        // Follow the panel's own screen: in the secondary-display layout the
        // pill is on the notchless main display, so the card must open there
        // instead of jumping back to the built-in screen.
        guard let panel, let screen = (panel.screen ?? Self.notchScreen) else { return }
        let target: NSRect
        if expanded {
            preExpandFrame = panel.frame
            target = Self.expandedFrame(on: screen)
        } else {
            target = preExpandFrame ?? (Self.islandFrame(on: screen, dodgeRight: model.dodgeRight,
                                                         slot: model.regionSlotWidth,
                                                         leftOnly: model.leftOnly) ?? panel.frame)
            preExpandFrame = nil
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Motion.collapseDuration
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            context.allowsImplicitAnimation = true
            panel.setFrame(target, display: true)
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
    }

    // MARK: Card dismissal (2026-11-15 user request)

    /// Global clicks outside the panel collapse the expanded card at once;
    /// the pointer staying away does so after `dismissalGrace`. Both paths
    /// are armed only while expanded, and never during automation runs —
    /// snapshot/self-test pointer state is whatever the machine happens to
    /// be doing. The self-test drives `scheduleCardDismissal` directly
    /// instead.
    ///
    /// The away check POLLS the cursor at 2 Hz instead of NSTrackingArea
    /// enter/exit: the tracking area on the container (plain-object owner,
    /// hosting subview under the pointer) never delivered mouseExited on the
    /// live panel — the poll is deterministic and matches the app's other
    /// cadences (1 Hz traffic, 5 s dodge). Debug with APP_DEBUG_DISMISSAL=1.
    private var dismissalMonitor: Any?
    private var dismissalPoll: Timer?
    private var lastPointerInside = Date()
    private var dismissalWork: DispatchWorkItem?
    /// Injectable so the self-test can watch the trigger fire without
    /// waiting the real 2.5 s.
    var dismissalGrace: TimeInterval = CardDismissal.grace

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
        // A hotkey-expanded card with the pointer elsewhere is already
        // "away": the lastInside anchor starts at arm time, so the grace
        // runs from here exactly like it would from an exit.
        lastPointerInside = Date()
        let poll = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.model.expanded else { return }
                if self.pointerIsOverPanel {
                    self.lastPointerInside = Date()
                    return
                }
                let away = Date().timeIntervalSince(self.lastPointerInside)
                self.debugDismissal(String(format: "pointer away %.1f s", away))
                guard away >= self.dismissalGrace else { return }
                self.debugDismissal("away grace elapsed → collapse")
                self.model.setExpanded(false)
            }
        }
        RunLoop.main.add(poll, forMode: .common)
        dismissalPoll = poll
        debugDismissal(String(format: "armed, grace %.1f s, pointer %@",
                              dismissalGrace, pointerIsOverPanel ? "inside" : "outside"))
    }

    private func disarmCardDismissal() {
        if let monitor = dismissalMonitor {
            NSEvent.removeMonitor(monitor)
            dismissalMonitor = nil
        }
        dismissalPoll?.invalidate()
        dismissalPoll = nil
        cancelCardDismissal()
    }

    private var pointerIsOverPanel: Bool {
        guard let panel else { return false }
        // NSEvent.mouseLocation and NSWindow frames share the bottom-left
        // global space.
        return panel.frame.contains(NSEvent.mouseLocation)
    }

    /// Self-test seam: fire the away trigger without the automation gate or
    /// the real cursor. The live path is the poll above.
    func scheduleCardDismissal() {
        cancelCardDismissal()
        guard model.expanded else { return }
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.model.expanded else { return }
                self.debugDismissal("away-grace trigger fired → collapse")
                self.model.setExpanded(false)
            }
        }
        dismissalWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + dismissalGrace, execute: work)
    }

    func cancelCardDismissal() {
        dismissalWork?.cancel()
        dismissalWork = nil
    }

    /// The island frame cached when the card opened.
    private var preExpandFrame: NSRect?
    private var dodgeTimer: Timer?
    /// Polls macOS's "show hidden menu bar items" toggle while the matching
    /// Settings switch is on.
    private var overflowTimer: Timer?
    /// Fires the dodge remeasure on frontmost switches (S-034) — the app
    /// menu run, the left flank's constraint, changes with the frontmost app.
    private var frontmostObserver: NSObjectProtocol?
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
        dodgeTimer?.invalidate()
        dodgeTimer = nil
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
        model.pill ? Self.pillFrame(on: screen)
                   : Self.islandFrame(on: screen, dodgeRight: model.dodgeRight,
                                      slot: model.regionSlotWidth,
                                      leftOnly: model.leftOnly)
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
        guard let container = panel?.contentView as? GapPassThroughContainer else { return }
        container.gapRange = Self.gapRange(width: container.bounds.width,
                                           dodgeRight: model.dodgeRight)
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
        guard let panel, !model.expanded, !model.pill,
              let screen = (panel.screen ?? Self.notchScreen ?? NSScreen.main),
              screen.auxiliaryTopLeftArea != nil,
              screen.auxiliaryTopRightArea != nil,
              UserDefaults.standard.object(forKey: "dodgeIcons") == nil
                  || UserDefaults.standard.bool(forKey: "dodgeIcons") else { return }
        let geometry = Self.geometry(on: screen)
        let plan = dodgeConductor.tick(MenuDodge.Context(
            eligible: true,
            geometry: geometry,
            primaryHeight: NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY,
            ownWindow: panel.windowNumber,
            axIcons: Self.measuredIcons(geometry: geometry),
            legacyWindows: WindowList.onScreen(),
            slot: model.regionSlotWidth,
            menuRunEnd: AXExtras.frontmostMenuRunEnd(),
            menuClearance: Island.menuClearance,
            forceLeftOnly: model.flankSource == .split))
        switch plan {
        case .apply(let dodge, let leftOnly):
            model.setFlanksSuppressed(false)
            applyLayout((dodge: dodge, leftOnly: leftOnly), panel: panel, on: screen)
        case .suppress:
            // The frontmost app's menus reach the flank: the speeds yield
            // (S-034). The frame stays — an empty surface is invisible and
            // the next clearing tick re-applies through the debounce.
            model.setFlanksSuppressed(true)
        case .hold:
            break
        }
        updateGapRange()
    }

    /// The icon-run sources, MERGED (S-031): per-app `AXExtrasMenuBar`
    /// (macOS 26–27.1's primary source; on 27.2 only some third-party apps —
    /// 微信, live probe — still expose their own items) plus the MenuBarAgent
    /// composite chain (27.0+, every visible item including the system ones
    /// and the overflow toggle). A partial source must never outvote the
    /// complete one: the tick aggregates occupied by max and the leading gap
    /// by min, so a union can only make the verdict MORE conservative — the
    /// earlier ladder (per-app first) measured 微信 alone, missed the system
    /// icons and the toggle entirely, and hugged straight onto the chevron.
    /// Both sources report top-left-origin frames, `MenuDodge.tick`'s
    /// input contract.
    private static func measuredIcons(geometry: NotchGeometry) -> [CGRect] {
        var icons = AXExtras.iconFrames().map(\.frame)
        guard let left = geometry.leftArea, let right = geometry.rightArea else { return icons }
        // AX frames are top-left-origin; x is shared with NSScreen
        // coordinates (only y flips), so the cutout's x-range carries over.
        let cutout = CGRect(x: left.maxX, y: 0,
                            width: right.minX - left.maxX, height: geometry.topInset)
        icons += MenuBarChain.visible(frames: AXExtras.menuBarChildrenFrames(),
                                      cutout: cutout,
                                      keep: AXExtras.overflowToggleFrames())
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
            if model.expanded { model.setExpanded(false) }
            panel.orderOut(nil)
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
        if Self.placement == .notched, let screen = Self.notchScreen {
            model.setPill(false)
            model.setIslandHeight(screen.safeAreaInsets.top)
            panel.setFrame(model.expanded ? Self.expandedFrame(on: screen)
                : (Self.islandFrame(on: screen, dodgeRight: model.dodgeRight,
                                    slot: model.regionSlotWidth,
                                    leftOnly: model.leftOnly)
                   ?? Self.pillFrame(on: screen)), display: true)
        } else if let screen = Self.pillScreen {
            model.setPill(true)
            model.setIslandHeight(Island.pillHeight)
            model.setDodgeRight(0) // pill screens never dodge; stale offset would overflow the capsule
            panel.setFrame(Self.pillFrame(on: screen), display: true)
        }
        updateGapRange()
        refreshDodge()
        refreshOverflowMonitoring()
    }
}

