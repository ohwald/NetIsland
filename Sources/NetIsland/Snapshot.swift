import AppKit
import IOKit.pwr_mgt
import SwiftUI

/// Screenshot mode for agents.
///   APP_SNAPSHOT=/tmp/shots <app>/Contents/MacOS/NetIsland
/// writes settings-light.png / settings-dark.png, and the capsule's panel in
/// each of its states (panel-default.png, panel-full.png, …), then quits.
/// Each Settings PNG gets a <page>-<mode>-layout.json with the grid probes
/// (tools/check-layout.swift). APP_SNAPSHOT_PAGES=settings or =panel limits
/// the pages. Add APP_ACCENT=<id> to see the pages in another accent.
///
/// The panel is the system's popover, which no app can capture for another;
/// so the app draws it itself, from fixtures (PanelFixtures.swift), in a
/// window kept off the screen. Nothing of a capture run shows, and the
/// capsule in the menu bar is never asked for.
enum Snapshot {
    /// True while snapshot mode runs: views settle animations so captures
    /// are deterministic.
    static let isActive: Bool = {
        // Read once for the process: the environment is a bridged dictionary
        // rebuilt on every access, and this is consulted several times per sample.
        !(ProcessInfo.processInfo.environment["APP_SNAPSHOT"] ?? "").isEmpty
    }()

    static func runIfRequested() {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["APP_SNAPSHOT"], !dir.isEmpty else { return }
        let only = env["APP_SNAPSHOT_PAGES"].map { Set($0.split(separator: ",").map(String.init)) }
        Task {
            // A sleeping display gives screencapture nothing. Declaring user
            // activity wakes it; the assertion keeps it on until the run quits.
            var activity: IOPMAssertionID = 0
            IOPMAssertionDeclareUserActivity("Snapshots" as CFString, kIOPMUserActiveLocal, &activity)
            var awake: IOPMAssertionID = 0
            IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                                        IOPMAssertionLevel(kIOPMAssertionLevelOn), "Snapshots" as CFString, &awake)
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", NSAppearance.Name.darkAqua)] {
                NSApp.appearance = NSAppearance(named: appearance)
                if only?.contains("settings") ?? true {
                    if openSettings() {
                        try? await Task.sleep(for: .seconds(1))
                        try? await Task.sleep(for: .seconds(0.8))
                        let settings = NSApp.windows.first {
                            $0.isVisible && !$0.isSheet && $0.frame.width < 800
                        }
                        capture(to: "\(dir)/settings-\(name).png", window: settings)
                    } else {
                        print("SNAPSHOT settings did not open")
                    }
                }
            }
            if only?.contains("panel") ?? true {
                await capturePanels(to: dir)
            }
            print("SNAPSHOT done \(dir)")
            // An open sheet refuses terminate, and the run would wait forever.
            for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
            NSApp.terminate(nil)
        }
    }

    /// Captures the real window with screencapture, so glass and materials
    /// look exactly as on screen. That needs Screen Recording permission for
    /// the app that started this one (your terminal, or the agent). Without
    /// it, falls back to drawing the view hierarchy, which leaves glass blank.
    private static func capture(to path: String, window requested: NSWindow? = nil) {
        // Another app can hide this one while snapshots run. Hidden windows
        // cannot be captured.
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        guard let window = requested ?? NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) else {
            print("SNAPSHOT no window")
            return
        }
        if !window.isKeyWindow {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            // An inactive window draws gray traffic lights and dimmed
            // switches. Give it a moment to become key; the system declines
            // the activation while another app holds the foreground, and
            // then the capture is taken as it is and said so below.
            for _ in 0..<10 where !window.isKeyWindow {
                Thread.sleep(forTimeInterval: 0.2)
            }
        }
        // Said out loud: an inactive capture does not count as reviewed.
        print("SNAPSHOT key=\(window.isKeyWindow) active=\(NSApp.isActive)")
        let size = window.contentView?.bounds.size ?? .zero
        GridProbes.shared.write(to: path.replacingOccurrences(of: ".png", with: "-layout.json"), window: size)
        try? FileManager.default.removeItem(atPath: path)
        // The first capture of a run sometimes misses the window. Try three times.
        for _ in 1...3 {
            let shot = Process()
            shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            shot.arguments = ["-x", "-o", "-l", String(window.windowNumber), path]
            try? shot.run()
            shot.waitUntilExit()
            if FileManager.default.fileExists(atPath: path) {
                print("SNAPSHOT \(path)")
                return
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        guard let view = window.contentView?.superview ?? window.contentView,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: path))
            print("SNAPSHOT \(path) (fallback: no Screen Recording permission, glass is blank)")
        }
    }

    /// Draws every state of the capsule's panel off screen and saves each
    /// as a PNG. The window never comes on screen and the app is not
    /// activated, so a run does not get in anyone's way.
    private static func capturePanels(to dir: String) async {
        for fixture in PanelFixtures.all {
            await drawOffScreen(PanelPreview(state: fixture.state), to: "\(dir)/\(fixture.name).png")
        }
        await drawOffScreen(CapsuleSettingsPreview(), to: "\(dir)/settings-capsule.png")
    }

    /// One view, drawn in a window kept off the screen and saved as a PNG.
    private static func drawOffScreen<V: View>(_ view: V, to path: String) async {
        let host = NSHostingView(rootView: view)
        // Measured once at its ideal size. With no sizing option,
        // `fittingSize` is the smallest size the view can be squeezed into,
        // which folds two-line rows into one truncated line. The option goes
        // off again so the view does not resize its window.
        host.sizingOptions = [.intrinsicContentSize]
        let size = host.fittingSize
        host.sizingOptions = []
        let panel = NSPanel(
            contentRect: NSRect(x: -10_000, y: -10_000, width: size.width, height: size.height),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.contentView = host
        // A view draws only once its window is ordered in, wherever that is.
        panel.orderFrontRegardless()
        try? await Task.sleep(for: .milliseconds(700))
        host.layoutSubtreeIfNeeded()
        if let image = bitmap(of: host, size: host.bounds.size) {
            try? image.write(to: URL(fileURLWithPath: path))
            print("SNAPSHOT \(path) \(Int(host.bounds.width))×\(Int(host.bounds.height))")
        } else {
            print("SNAPSHOT capture failed \(path)")
        }
        panel.close()
    }

    /// Settings' Display tab as it looks while the capsule is hidden and
    /// Live Activities are off — the only two states its capsule section has.
    private struct CapsuleSettingsPreview: View {
        var body: some View {
            Form {
                Section("Speeds") {
                    SpeedUnitPicker()
                    RefreshIntervalPicker()
                }
                Section("Capsule") {
                    CapsuleStatusSettings(hidden: true, liveActivitiesAllowed: false)
                }
                Section("Capsule notices") {
                    CapsuleNoticeSettings()
                }
            }
            .formStyle(.grouped)
            .frame(width: 520)
            .background(Color(nsColor: .windowBackgroundColor))
            .environment(\.colorScheme, .dark)
        }
    }

    /// The view hierarchy drawn into a PNG, without the screen.
    private static func bitmap(of view: NSView, size: CGSize) -> Data? {
        guard size.width > 0, size.height > 0,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: rep)
        return rep.representation(using: .png, properties: [:])
    }

    /// Opens the Settings scene through the environment action the host
    /// window captured at launch (SettingsOpener.swift). The legacy
    /// `showSettingsWindow:` selector reports success on macOS 26 but never
    /// creates the window.
    @discardableResult
    static func openSettings() -> Bool {
        SettingsOpener.shared.openIfPossible()
    }
}
