import AppKit
import NetIslandKit
import os
import SwiftUI

// NetIsland — the speed readout is the system's Live Activity capsule in the
// menu bar (macOS 27.3+); the only window the app owns is Settings
// (Command-Comma), which the capsule's panel opens.
//   APP_SNAPSHOT=<dir> NetIsland          save PNGs of Settings, light and dark, then quit
//   APP_SNAPSHOT_PAGES=settings           limit the pages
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
        .commands {
            CommandGroup(after: .appInfo) {
                #if !APP_STORE
                Button("Check for Updates") {
                    UpdateCenter.shared.checkFromMenu()
                }
                .keyboardShortcut("u", modifiers: .command)
                #endif
                Button("Export Diagnostics…") {
                    DiagnosticsSupport.presentExportPanel()
                }
                .keyboardShortcut("r", modifiers: [.command, .option])
                Button("Report a Problem…") {
                    DiagnosticsSupport.reportOnGitHub()
                }
                .keyboardShortcut("b", modifiers: [.command, .option])
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Menu-bar agent: no Dock icon (LSUIElement + accessory policy, so
        // launching never steals focus from the frontmost app). A capture
        // run keeps .regular — its windows must behave like ordinary app
        // windows. The self-test opens no window and stays out of sight.
        if Snapshot.isActive {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate()
        } else {
            NSApp.setActivationPolicy(.accessory)
        }
        UserDefaults.standard.register(defaults: [
            "checkForUpdatesAutomatically": true,
            "localNettopEnabled": true,
            "reverseDNSEnabled": false,
            "latencyProbeEnabled": false,
            "publicIPEnabled": false,
            "peerGeoSource": PeerGeoSource.off.rawValue,
            "speedUnit": SpeedUnit.autoBytes.rawValue,
            "refreshInterval": RefreshInterval.oneSecond.rawValue,
            "wifiSignalEnabled": false,
            "notifyConnectionChange": false,
            "notifyPublicIPChange": false,
            "notifyVPNDrop": false,
            "usageBillingStartDay": 1,
        ])
        // A self-test that died before its end left its Settings writes in
        // place. Put the person's own values back before anything reads them.
        let restored = SettingsJournal.restore()
        if !restored.isEmpty {
            Logger(subsystem: "com.nux.netisland", category: "settings")
                .notice("Restored Settings left behind by an interrupted self-test: \(restored.sorted().joined(separator: ", "), privacy: .public)")
        }
        // The capsule is a macOS 27.3 Live Activity. Launch Services already
        // refuses to start the app on an older system (LSMinimumSystemVersion);
        // this covers a binary started by hand, and a build whose SDK lacked
        // Mac Live Activities.
        NetIslandActivityOverlay.install()
        guard #available(macOS 27.3, *), SystemIslandHook.isInstalled else {
            refuseToRun()
            return
        }
        // A self-test or a capture run must not put a second capsule in the
        // menu bar, beside the person's own: from here on the seam goes
        // nowhere, and the self-test counts anything that asks for one.
        if SelfTest.requested || Snapshot.isActive {
            SystemIslandHook.activate = { SelfTest.noteCapsuleRequest() }
            SystemIslandHook.deactivate = {}
            SystemIslandHook.update = { _, _ in }
            SystemIslandHook.refresh = {}
            SystemIslandHook.showAgain = {}
            SystemIslandHook.retryNow = {}
        } else {
            SystemIslandHook.activate?()
        }
        // What the capsule's driver reports back, for Settings to explain.
        SystemIslandHook.hiddenChanged = { IslandModel.shared.noteCapsuleHidden($0) }
        SystemIslandHook.enabledChanged = { IslandModel.shared.noteLiveActivitiesAllowed($0) }
        SettingsOpener.installHost()
        let model = IslandModel.shared
        model.onQuitRequested = { NSApp.terminate(nil) }
        model.start()
        Snapshot.runIfRequested()
        SelfTest.runIfRequested()
        // Auto-check for updates, at most once a day; snapshot/selftest runs
        // never touch the network (UpdateCenter.checksAllowed). Never in MAS.
        #if !APP_STORE
        UpdateCenter.shared.start()
        #endif
        // Automation runs do not touch the user's session-exit marker.
        if !SelfTest.requested && !Snapshot.isActive {
            DiagnosticsSupport.markSessionStart(
                otherInstanceRunning: DiagnosticsSupport.otherInstanceIsRunning()
            )
        }
    }

    /// The island panel hiding itself (fullscreen, M4) must not quit the app.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Opening NetIsland again (Finder, Spotlight) opens its only window.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        SettingsOpener.shared.openIfPossible()
        return false
    }

    /// Handles the URLs the capsule's panel opens (`netisland://settings`,
    /// `netisland://lens/next`, `netisland://reset/confirm`, `netisland://quit`).
    /// The model decides what a URL may do: quit and copy need the token the
    /// app put in the capsule.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == CapsuleAction.scheme {
            IslandModel.shared.handle(url)
        }
    }

    /// The self-test's result becomes the exit code, after a normal quit.
    func applicationWillTerminate(_ notification: Notification) {
        IslandModel.shared.flushUsageLedger()
        if !SelfTest.requested && !Snapshot.isActive {
            DiagnosticsSupport.markCleanExit(
                otherInstanceRunning: DiagnosticsSupport.otherInstanceIsRunning()
            )
        }
        SystemIslandHook.deactivate?()
        if SelfTest.requested { exit(SelfTest.exitCode) }
    }

    /// Says why the app cannot run, then quits. Only reachable when something
    /// other than Launch Services started the binary.
    private func refuseToRun() {
        let log = Logger(subsystem: "com.nux.netisland", category: "launch")
        if #available(macOS 27.3, *) {
            log.fault("this build has no Live Activity overlay (ActivityKit/); refusing to run without a surface")
        } else {
            log.error("NetIsland needs macOS 27.3 or later")
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = String(localized: "NetIsland needs macOS 27.3 or later")
            alert.informativeText = String(localized: "The speed capsule in the menu bar is a Live Activity, which macOS introduced in version 27.3.")
            alert.alertStyle = .informational
            alert.runModal()
        }
        NSApp.terminate(nil)
    }
}
