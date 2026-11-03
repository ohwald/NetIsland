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
    /// widened by the ear overhang on both sides.
    static func islandFrame(on screen: NSScreen) -> NSRect? {
        guard screen.safeAreaInsets.top > 0 else { return nil }
        let left = screen.auxiliaryTopLeftArea ?? .zero
        let right = screen.auxiliaryTopRightArea ?? .zero
        let notchWidth = screen.frame.width - left.width - right.width
        let width = notchWidth + 2 * Island.earOverhang
        let height = screen.safeAreaInsets.top
        return NSRect(x: screen.frame.midX - width / 2,
                      y: screen.frame.maxY - height,
                      width: width,
                      height: height)
    }

    func show() {
        guard panel == nil, let screen = Self.notchScreen, let frame = Self.islandFrame(on: screen) else {
            print("ISLAND no notch screen — island not shown (pill fallback ships in M4)")
            return
        }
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

        model.start()

        NotificationCenter.default.addObserver(
            self, selector: #selector(screenChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil
        )
    }

    /// Dock/Display changes: recompute the frame for the current notch screen.
    @objc private func screenChanged() {
        guard let panel, let screen = Self.notchScreen, let frame = Self.islandFrame(on: screen) else { return }
        panel.setFrame(frame, display: true)
    }
}

