import AppKit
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
final class IslandWindowController: NSObject {
    static let shared = IslandWindowController()

    /// Exposed for the self-test and snapshot mode.
    private(set) var panel: NSPanel?
    let model = IslandModel()

    /// The screen the island sits on: a notch screen when one is attached.
    static var notchScreen: NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.screens.first
    }

    /// Island frame for a screen: centered on the notch, its full height,
    /// widened by the speed flanks (Island.flankWidth) on both sides. nil when
    /// the screen has no notch or the auxiliary areas do not describe one.
    static func islandFrame(on screen: NSScreen) -> NSRect? {
        guard screen.safeAreaInsets.top > 0 else { return nil }
        guard let left = screen.auxiliaryTopLeftArea,
              let right = screen.auxiliaryTopRightArea else { return nil }
        let notchWidth = screen.frame.width - left.width - right.width
        // Collapsed: the speeds flank the notch (Island.flankWidth per side);
        // the notch itself is never painted over.
        guard notchWidth > 40, notchWidth < screen.frame.width / 2 else { return nil }
        let width = notchWidth + 2 * Island.flankWidth
        let height = screen.safeAreaInsets.top
        return NSRect(x: screen.frame.midX - width / 2,
                      y: screen.frame.maxY - height,
                      width: width,
                      height: height)
    }

    func show() {
        guard panel == nil else { return }
        if let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }),
           let frame = Self.islandFrame(on: screen) {
            setUpPanel(frame: frame, on: screen, pill: false)
            model.setIslandHeight(screen.safeAreaInsets.top)
        } else if let screen = NSScreen.main {
            // Notchless display: a floating capsule near the top edge.
            setUpPanel(frame: Self.pillFrame(on: screen), on: screen, pill: true)
            model.setIslandHeight(Island.pillHeight)
        } else {
            print("ISLAND no screen — island not shown")
            return
        }
        model.onExpandedChange = { [weak self] expanded in
            MainActor.assumeIsolated { self?.resize(expanded: expanded) }
        }
        model.onFullscreenChange = { [weak self] hidden in
            MainActor.assumeIsolated { self?.setFullscreen(hidden) }
        }
        model.start()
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
        panel.contentView = hosting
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
        NSRect(x: screen.frame.midX - Island.pillWidth / 2,
               y: screen.frame.maxY - Island.pillTopMargin - Island.pillHeight,
               width: Island.pillWidth,
               height: Island.pillHeight)
    }

    /// Expanded card frame for a screen: same top-center anchor as the island.
    static func expandedFrame(on screen: NSScreen) -> NSRect {
        NSRect(x: screen.frame.midX - Island.cardWidth / 2,
               y: screen.frame.maxY - Island.cardHeight,
               width: Island.cardWidth,
               height: Island.cardHeight)
    }

    /// Expanding resizes the panel to the card; collapsing restores the
    /// exact pre-expansion frame (auxiliary areas can shift by a point when
    /// the menu bar reflows, so the frame is cached, not recomputed).
    func resize(expanded: Bool) {
        guard let panel, let screen = Self.notchScreen else { return }
        let target: NSRect
        if expanded {
            preExpandFrame = panel.frame
            target = Self.expandedFrame(on: screen)
        } else {
            target = preExpandFrame ?? (Self.islandFrame(on: screen) ?? panel.frame)
            preExpandFrame = nil
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.35
            context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            context.allowsImplicitAnimation = true
            panel.animator().setFrame(target, display: true)
        }
    }

    /// The island frame cached when the card opened.
    private var preExpandFrame: NSRect?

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

    /// Dock/Display changes: recompute frame and pill/island mode (the
    /// cached pre-expand frame no longer applies — geometry changed).
    @objc private func screenChanged() {
        guard let panel else { return }
        let notch = NSScreen.screens.first { $0.safeAreaInsets.top > 0 }
        if let screen = notch, let frame = Self.islandFrame(on: screen) {
            model.setPill(false)
            model.setIslandHeight(screen.safeAreaInsets.top)
            panel.setFrame(model.expanded ? Self.expandedFrame(on: screen) : frame, display: true)
        } else if let screen = NSScreen.main {
            model.setPill(true)
            model.setIslandHeight(Island.pillHeight)
            panel.setFrame(model.expanded ? Self.expandedFrame(on: screen)
                                          : Self.pillFrame(on: screen), display: true)
        }
    }
}

