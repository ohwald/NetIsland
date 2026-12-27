import AppKit
import NetIslandKit
import os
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
        // launching never steals focus from the frontmost app). Automation
        // keeps .regular — snapshot and self-test windows must behave like
        // ordinary app windows.
        if Snapshot.isActive || SelfTest.requested {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate()
        } else {
            NSApp.setActivationPolicy(.accessory)
        }
        UserDefaults.standard.register(defaults: [
            "dodgeIcons": true,
            "checkForUpdatesAutomatically": true,
            "localNettopEnabled": true,
            "nettopOnlyWhenExpanded": true,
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
            "flankWidthTier": FlankWidthTier.medium.rawValue,
            "notchPosition": NotchPositionPreference.auto.rawValue,
            "usageBillingStartDay": 1,
        ])
        // A self-test that died before its end left its Settings writes in
        // place. Put the person's own values back before anything reads them.
        let restored = SettingsJournal.restore()
        if !restored.isEmpty {
            Logger(subsystem: "com.nux.netisland", category: "settings")
                .notice("Restored Settings left behind by an interrupted self-test: \(restored.sorted().joined(separator: ", "), privacy: .public)")
        }
        // ActivityKit overlay (Xcode 27.3+): installs the seam closures; the
        // single DisplayMode decides whether to activate it (strictly mutually
        // exclusive with NSPanel flanks and the menu bar icon readout).
        NetIslandActivityOverlay.install()
        SettingsOpener.installHost()
        IslandWindowController.shared.show()
        let model = IslandModel.shared
        if ProcessInfo.processInfo.environment["APP_MENUBAR_ITEM"] == "1" {
            model.setDisplayMode(.menuBarIcons, persist: false)
        } else {
            model.applyDisplayMode()
        }
        HotKey.register()
        // The capsule does not need the panel, so the sampler does not wait
        // for it: it starts whether or not a screen took the island.
        model.start()
        model.onQuitRequested = { NSApp.terminate(nil) }
        Snapshot.runIfRequested()
        SelfTest.runIfRequested()
        // Auto-check for updates, at most once a day; snapshot/selftest runs
        // never touch the network (UpdateCenter.checksAllowed). Never in MAS.
        #if !APP_STORE
        UpdateCenter.shared.start()
        #endif
        // Automation runs do not touch the user's session-exit marker.
        if !SelfTest.requested && !Snapshot.isActive {
            DiagnosticsSupport.markSessionStart()
        }
    }

    /// The island panel hiding itself (fullscreen, M4) must not quit the app.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Handles deep links from the system Live Activity (`netisland://card`,
    /// `netisland://lens/next`, `netisland://settings`, `netisland://quit`).
    /// The model decides what a URL may do: quit and copy need the token it
    /// put in the capsule.
    func application(_ application: NSApplication, open urls: [URL]) {
        let model = IslandModel.shared
        for url in urls where url.scheme == "netisland" {
            if url.host == "card" {
                // Only expand the NSPanel card when an NSPanel surface owns
                // the display mode; clicking inside the system capsule popover
                // must never spawn a clipped legacy notch card.
                if model.displayMode.showsNSPanelFlanks {
                    model.setExpanded(true)
                }
                continue
            }
            model.handle(url)
        }
    }

    /// The self-test's result becomes the exit code, after a normal quit.
    func applicationWillTerminate(_ notification: Notification) {
        IslandModel.shared.flushUsageLedger()
        if !SelfTest.requested && !Snapshot.isActive { DiagnosticsSupport.markCleanExit() }
        SystemIslandHook.deactivate?()
        if SelfTest.requested { exit(SelfTest.exitCode) }
    }
}
