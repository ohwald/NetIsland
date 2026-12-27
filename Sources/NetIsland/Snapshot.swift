import AppKit
import IOKit.pwr_mgt
import NetIslandKit
import SwiftUI

/// Screenshot mode for agents.
///   APP_SNAPSHOT=/tmp/shots ~/Applications/NetIsland.app/Contents/MacOS/NetIsland
/// writes island-light.png / island-dark.png and settings-light.png /
/// settings-dark.png, then quits. Each PNG gets a <page>-<mode>-layout.json
/// with the grid probes (tools/check-layout.swift).
/// APP_SNAPSHOT_PAGES=island,settings limits the pages.
/// Add APP_ACCENT=<id> to see the pages in another accent.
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
            // The island needs two 1 Hz samples before it renders.
            try? await Task.sleep(for: .seconds(2.5))
            // Seed before any capture: the island strip shows the region too.
            if only?.contains("island") ?? true || only?.contains("card") ?? true {
                IslandWindowController.shared.model.seedRegionForSnapshot()
                // No real address, hardware address or network name of this
                // Mac may reach a published capture.
                IslandWindowController.shared.model.seedNetworkForSnapshot()
            }
            // Agent fixture: render the collapsed surface as it
            // looks while macOS's hidden status icons are expanded. The
            // speeds must be gone, leaving the menu bar fully legible.
            if ProcessInfo.processInfo.environment["APP_SNAPSHOT_OVERFLOW"] == "1" {
                IslandWindowController.shared.model.setMenuBarOverflowExpanded(true)
            }
            // Agent fixture: capture the hover state — the wing materialized
            // over the region slot and the ↓ cluster (the pointer cannot be
            // moved programmatically, so the state is forced instead). The
            // dodge decision is a 5 s timer and the capture fires at 2.5 s,
            // so run it here — twice, because two-sided needs two identical
            // ticks (the debounce) — before the shot.
            if ProcessInfo.processInfo.environment["APP_SNAPSHOT_HOVER"] == "1" {
                let controller = IslandWindowController.shared
                controller.model.forceHoverForSnapshot()
                controller.refreshDodge()
                try? await Task.sleep(for: .seconds(0.15))
                controller.refreshDodge()
            }
            if ProcessInfo.processInfo.environment["APP_SNAPSHOT_PEEK"] == "1" {
                let controller = IslandWindowController.shared
                controller.model.setDisplayMode(.notchLeft, persist: false)
                controller.model.forcePeekForSnapshot()
                controller.applyPeek()
                try? await Task.sleep(for: .seconds(0.15))
            }
            // Agent fixture: the flanks yielding to a colliding menu
            // run — the surface renders nothing, leaving the menu bar fully
            // legible.
            if ProcessInfo.processInfo.environment["APP_SNAPSHOT_MENUCOLLIDE"] == "1" {
                IslandWindowController.shared.model.setFlanksSuppressed(true)
            }
            // The island strip shows the REAL system menu bar — NSApp
            // appearance cannot restyle it, so capture once as-is.
            if only?.contains("island") ?? true {
                if let island = IslandWindowController.shared.panel {
                    // screencapture -R measures from the primary display's
                    // TOP-left; NSScreen frames measure from its BOTTOM-left.
                    let primaryHeight = NSScreen.screens[0].frame.maxY
                    // The strip follows the live panel frame: the window is
                    // anchored at the notch's LEFT edge and its width carries
                    // the dodge offset, so fixed centering math goes stale.
                    let frame = island.frame
                    let strip = NSRect(x: frame.minX - 20,
                                       y: primaryHeight - frame.maxY,
                                       width: frame.width + 40,
                                       height: frame.height)
                    capture(to: "\(dir)/island.png", window: island, region: strip)
                } else {
                    print("SNAPSHOT no island panel")
                }
                // The window alone, in the notch-flanks layout: the README's
                // and the site's "collapsed state".
                let model = IslandWindowController.shared.model
                // From here on the run shows seeded values only: no live
                // sample may overwrite them between the seed and the capture.
                model.stop()
                model.seedSpeedsForSnapshot(down: 4_600_000, up: 318_200)
                model.setDisplayMode(.notchFlanks, persist: false)
                IslandWindowController.shared.refreshDodge()
                try? await Task.sleep(for: .seconds(0.4))
                if let island = IslandWindowController.shared.panel {
                    capture(to: "\(dir)/island-window.png", window: island)
                }
                model.applyDisplayMode()
            }
            for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", NSAppearance.Name.darkAqua)] {
                NSApp.appearance = NSAppearance(named: appearance)
                if only?.contains("card") ?? true {
                    let island = IslandWindowController.shared.panel
                    // Expand for the shot, collapse afterwards; capture the
                    // wallpaper region so the card shows in context. Seed the
                    // graph so the curves are reviewable.
                    let model = IslandWindowController.shared.model
                    model.seedHistoryForSnapshot()
                    model.seedIPv6ForSnapshot()
                    if only?.contains("island") ?? true || only?.contains("card") ?? true {
                        // The island and card shots include the region; seed it
                        // so the review shows the real layout.
                        model.seedRegionForSnapshot()
                    }
                    model.setDisplayMode(.notchFlanks, persist: false)
                    // Agent fixture (APP_SNAPSHOT_ROWS=8): a card full of
                    // rows — eight moving interfaces, the row cap, as on a
                    // Mac with several VPN tunnels — to review the card
                    // fitting its content. The sampler stops so no live
                    // sample overwrites the rows.
                    if ProcessInfo.processInfo.environment["APP_SNAPSHOT_ROWS"] == "8" {
                        model.stop()
                        model.everActive = Set(["en0", "utun5"] + (100..<106).map { "utun\($0)" })
                        let names = model.everActive.sorted()
                        let idle = names.map { InterfaceCounters(name: $0, bytesIn: 1_000_000, bytesOut: 0) }
                        let moving = names.enumerated().map { index, name in
                            InterfaceCounters(name: name,
                                              bytesIn: UInt64(1_000_000 + (index + 1) * 2_000_000),
                                              bytesOut: 0)
                        }
                        model.apply(previous: idle, now: moving, elapsed: 1)
                    }
                    model.setExpanded(true)
                    try? await Task.sleep(for: .seconds(0.9))
                    // The window alone: the README's and the site's "detail card".
                    if name == "light" { capture(to: "\(dir)/card-window.png", window: island) }
                    if let screen = island?.screen ?? NSScreen.main {
                        let primaryHeight = NSScreen.screens[0].frame.maxY
                        // The region follows the fitted card: a card full of
                        // rows is taller than the layout's fallback height.
                        let region = NSRect(x: screen.frame.midX - 200,
                                            y: primaryHeight - screen.frame.maxY,
                                            width: 400, height: model.cardHeight + 40)
                        capture(to: "\(dir)/card-\(name).png", window: island, region: region)
                    }
                    IslandWindowController.shared.model.setExpanded(false)
                    model.applyDisplayMode()
                    try? await Task.sleep(for: .seconds(0.8))
                }
                if only?.contains("settings") ?? true {
                    let island = IslandWindowController.shared.panel
                    if openSettings() {
                        try? await Task.sleep(for: .seconds(1))
                        try? await Task.sleep(for: .seconds(0.8))
                        let settings = NSApp.windows.first {
                            $0.isVisible && $0 !== island && !$0.isSheet && $0.frame.width < 800
                        }
                        capture(to: "\(dir)/settings-\(name).png", window: settings)
                    } else {
                        print("SNAPSHOT settings did not open")
                    }
                }
            }
            print("SNAPSHOT done \(dir)")
            // An open sheet refuses terminate, and the run would wait forever.
            for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
            NSApp.terminate(nil)
        }
    }

    /// Captures the real window with screencapture, so glass and materials
    /// look exactly as on screen. That needs Screen Recording permission for
    /// the app that started this one (your terminal, or Claude). Without it,
    /// falls back to drawing the view hierarchy, which leaves glass blank.
    private static func capture(to path: String, window requested: NSWindow? = nil, region: NSRect? = nil) {
        // Another app can hide this one while snapshots run. Hidden windows
        // cannot be captured.
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        if let region {
            try? FileManager.default.removeItem(atPath: path)
            let shot = Process()
            shot.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
            shot.arguments = ["-x", "-R", "\(Int(region.origin.x)),\(Int(region.origin.y)),\(Int(region.width)),\(Int(region.height))", path]
            try? shot.run()
            shot.waitUntilExit()
            if FileManager.default.fileExists(atPath: path) {
                print("SNAPSHOT \(path)")
            } else {
                print("SNAPSHOT region capture failed \(path)")
            }
            GridProbes.shared.write(to: path.replacingOccurrences(of: ".png", with: "-layout.json"), window: region.size)
            return
        }
        // The island is a non-activating panel: order it front without key.
        if let panel = requested as? NSPanel, panel.styleMask.contains(.nonactivatingPanel) {
            panel.orderFrontRegardless()
        }
        guard let window = requested ?? NSApp.windows.first(where: { $0.canBecomeMain && !$0.isSheet }) else {
            print("SNAPSHOT no window")
            return
        }
        if !panelStyle(window) {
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

    /// Opens the Settings scene through the environment action captured at
    /// launch (IslandWindow.swift). The legacy `showSettingsWindow:` selector
    /// reports success on macOS 26 but never creates the window.
    @discardableResult
    static func openSettings() -> Bool {
        SettingsOpener.shared.openIfPossible()
    }

    private static func panelStyle(_ window: NSWindow) -> Bool {
        guard let panel = window as? NSPanel else { return false }
        return panel.styleMask.contains(.nonactivatingPanel)
    }
}
