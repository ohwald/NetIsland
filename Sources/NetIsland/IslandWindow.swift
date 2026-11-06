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
            context.duration = 0.35
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            context.allowsImplicitAnimation = true
            panel.setFrame(target, display: true)
        }
        if !expanded { updateGapRange() }
    }

    /// The island frame cached when the card opened.
    private var preExpandFrame: NSRect?
    private var dodgeTimer: Timer?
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
    private var pendingLayout: (dodge: CGFloat, leftOnly: Bool)?
    private var pendingLayoutCount = 0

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
    /// stay visible and clickable. Measurement is AX-first (macOS 27
    /// composites icons inside the menu-bar window, invisible to
    /// CGWindowList); the layer-25 window scan covers older builds. Capped at
    /// 240 pt; skipped while the card is open.
    func refreshDodge() {
        guard let panel, !model.expanded, !model.pill,
              let screen = (panel.screen ?? Self.notchScreen ?? NSScreen.main),
              let left = screen.auxiliaryTopLeftArea,
              let right = screen.auxiliaryTopRightArea,
              UserDefaults.standard.object(forKey: "dodgeIcons") == nil
                  || UserDefaults.standard.bool(forKey: "dodgeIcons") else { return }
        let notchRight = right.minX

        // AX and CGWindowList frames are TOP-LEFT-origin; NSScreen frames
        // are BOTTOM-left-origin. Convert before any geometry — the naive
        // numeric intersect only works while the notch screen is the
        // topmost display (it breaks the moment an external monitor
        // becomes primary and the notch screen goes secondary).
        let primaryHeight = NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY
        func flipped(_ f: CGRect) -> CGRect {
            CGRect(x: f.minX, y: primaryHeight - f.maxY, width: f.width, height: f.height)
        }
        // AX frames (macOS 27 composites icons inside the menu-bar window):
        // count only icons ON THIS SCREEN, right of the notch. Track both
        // the run's extent and its leading gap (first icon's distance from
        // the cutout).
        var occupied: CGFloat = 0
        var leadingGap = CGFloat.greatestFiniteMagnitude
        for (axFrame, _) in AXExtras.iconFrames() {
            let frame = flipped(axFrame)
            guard frame.minX > notchRight, screen.frame.intersects(frame) else { continue }
            occupied = max(occupied, frame.maxX - notchRight)
            leadingGap = min(leadingGap, frame.minX - notchRight)
        }
        // Older builds expose status items as separate layer-25 windows.
        let legacy = MenuDodge.extents(notchLeft: left.maxX, notchRight: notchRight,
                                       screenFrame: screen.frame,
                                       bandHeight: screen.safeAreaInsets.top,
                                       windows: menuBarWindows().map {
                                           (frame: flipped($0.frame), layer: $0.layer, number: $0.number)
                                       },
                                       excluding: panel.windowNumber).right
        occupied = max(occupied, legacy)

        // Layout decision (final): the safe state is LEFT-ONLY — both
        // clusters left of the cutout, the icons right of it untouched and
        // clickable. The two-sided layout engages only when the run is
        // MEASURED and provably fits:
        // - the run starts far from the cutout (leading gap ≥ flank): hug,
        //   dodge 0 — the flank lands in the gap, nothing covered;
        // - the whole run fits right of the cutout (run + flank + margin ≤
        //   available): dodge past the run.
        // Anything else (no measurable icons — macOS 27.2 composites them
        // into MenuBarAgent and per-app AX reads return nothing — or a run
        // wider than the available space) stays LEFT-ONLY. Entering
        // left-only is immediate (safe); leaving it requires two
        // consecutive fitting measurements (the AX read occasionally
        // returns partial frames that must not un-protect the icons).
        let decision = Self.geometry(on: screen).layoutDecision(
            occupied: occupied, leadingGap: leadingGap, notchRight: notchRight)
        if decision.leftOnly {
            // Safe state: engage immediately.
            applyLayout(decision, panel: panel, on: screen)
            pendingLayout = nil
            pendingLayoutCount = 0
        } else if let pending = pendingLayout, !pending.leftOnly,
                  pending.dodge == decision.dodge {
            pendingLayoutCount += 1
            if pendingLayoutCount >= 2 {
                applyLayout(decision, panel: panel, on: screen)
                pendingLayout = nil
                pendingLayoutCount = 0
            }
        } else {
            pendingLayout = decision
            pendingLayoutCount = 1
        }
        updateGapRange()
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

    /// On-screen windows as (frame, layer, windowNumber) in top-left coords.
    private func menuBarWindows() -> [(frame: CGRect, layer: Int, number: Int)] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID)
            as? [[String: Any]] else { return [] }
        return list.compactMap { entry in
            guard let layer = entry[kCGWindowLayer as String] as? Int,
                  let bounds = entry[kCGWindowBounds as String] as? [String: CGFloat],
                  let number = entry[kCGWindowNumber as String] as? Int else { return nil }
            return (CGRect(x: bounds["X"] ?? 0, y: bounds["Y"] ?? 0,
                           width: bounds["Width"] ?? 0, height: bounds["Height"] ?? 0),
                    layer, number)
        }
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

