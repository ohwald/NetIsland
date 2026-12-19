import AppKit
import SwiftUI

// NetIsland — the island panel is an NSPanel (IslandWindow.swift), not a
// SwiftUI scene; the only scene is Settings (Command-Comma).
//   APP_SNAPSHOT=<dir> NetIsland          save PNGs of island and Settings, light and dark, then quit
//   APP_SNAPSHOT_PAGES=island,settings    limit the pages
//   NetIsland --selftest                  run the self-test and quit 0 or 1 (tools/selftest.sh)
//   APP_ACCENT=<id> NetIsland             run with another accent from Theme.all (UI/Theme.swift)
//   APP_GRID=1 NetIsland                  draw the 8 pt grid and layout probes

@main
struct NetIslandApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        Settings {
            SettingsView()
                .themed()
                .overlay { if GridOverlay.enabled { GridOverlay() } }
        }
        .windowResizability(.contentSize)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Started from a terminal, the process is not a foreground app yet.
        // The island itself never activates (nonactivating panel).
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        UserDefaults.standard.register(defaults: ["dodgeIcons": true, "systemIsland": false])
        // ActivityKit overlay (Xcode 27.3+): the seam no-ops at runtime on
        // older systems — the pill appears when the OS catches up (README
        // step 2, wired 2026-11-16).
        NetIslandActivityOverlay.install()
        SystemIslandHook.activate?()
        // S-038: restore the persisted choice — the flanks yield to the
        // system readout from launch, not only after a Settings visit.
        IslandWindowController.shared.model.setSystemIslandActive(
            UserDefaults.standard.bool(forKey: "systemIsland"))
        IslandWindowController.shared.show()
        // S-039: the iStat-style status item beside the other menu bar icons.
        // APP_MENUBAR_ITEM=1 forces it on for a run, like the other APP_* knobs.
        MenuBarReadout.shared.setEnabled(
            ProcessInfo.processInfo.environment["APP_MENUBAR_ITEM"].map { $0 == "1" }
                ?? UserDefaults.standard.bool(forKey: "menuBarItem"))
        HotKey.register()
        Snapshot.runIfRequested()
        SelfTest.runIfRequested()
    }

    /// The island panel hiding itself (fullscreen, M4) must not quit the app.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Handles deep links from the system Live Activity (`netisland://card`,
    /// `netisland://lens/next`, `netisland://reset/prompt|confirm|cancel`).
    func application(_ application: NSApplication, open urls: [URL]) {
        let model = IslandWindowController.shared.model
        for url in urls where url.scheme == "netisland" {
            switch (url.host, url.path) {
            case ("card", _):
                model.setExpanded(true)
            case ("lens", "/next"), ("lens", ""):
                model.cycleIslandLens()
            case ("reset", "/prompt"), ("reset", ""):
                model.requestResetConfirmation()
            case ("reset", "/confirm"):
                model.confirmResetTotals()
            case ("reset", "/cancel"):
                model.cancelResetConfirmation()
            default:
                break
            }
        }
    }

    /// The self-test's result becomes the exit code, after a normal quit.
    func applicationWillTerminate(_ notification: Notification) {
        SystemIslandHook.deactivate?()
        if SelfTest.requested { exit(SelfTest.exitCode) }
    }
}
