import AppKit
import SwiftUI

/// Bridge so non-SwiftUI code can open the Settings scene with the
/// supported API: a zero-size view captures the `openSettings` environment
/// action. The capsule's `netisland://settings` URL and the app's own
/// reopen both go through here — the capsule belongs to the system, so
/// Settings is the app's only window.
@MainActor
final class SettingsOpener: ObservableObject {
    static let shared = SettingsOpener()
    /// Set by `SettingsCapture` once its view is on screen.
    var open: (() -> Void)?

    /// The window that hosts the capture. Kept so it is never released.
    private static var host: NSPanel?

    @discardableResult
    func openIfPossible() -> Bool {
        guard let open else { return false }
        open()
        return true
    }

    /// `openSettings` only exists inside a view that is on screen, and the
    /// app has no window of its own to put it in. This one is zero-size and
    /// parked far off the screen: it only has to exist.
    static func installHost() {
        guard host == nil else { return }
        let panel = NSPanel(
            contentRect: NSRect(x: -10_000, y: -10_000, width: 0, height: 0),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .init(Int.min)
        // Never key, never in the window cycle or the Windows menu, and
        // still there when another app is frontmost.
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isExcludedFromWindowsMenu = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.contentView = NSHostingView(rootView: SettingsCapture())
        panel.orderFrontRegardless()
        host = panel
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
