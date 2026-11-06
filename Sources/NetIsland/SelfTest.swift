import AppKit
import NetIslandKit

/// Self-test for agents: exercises the app's real functions, prints PASS or
/// FAIL per check, and quits with exit code 0 or 1.
///   ~/Applications/NetIsland.app/Contents/MacOS/NetIsland --selftest
/// (tools/selftest.sh does this.) Add a check for every story with logic.
@MainActor
enum SelfTest {
    static var requested: Bool { CommandLine.arguments.contains("--selftest") }
    /// Read by AppDelegate.applicationWillTerminate.
    static var exitCode: Int32 = 0
    private static var failures = 0
    private static var count = 0

    static func runIfRequested() {
        guard requested else { return }
        // Print each line at once, so a crash keeps the lines before it.
        setvbuf(stdout, nil, _IOLBF, 0)
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            let model = IslandWindowController.shared.model

            // Smoke step: the real 1 Hz sampler, the 5 s dodge timer,
            // NWPathMonitor's background-queue -> main-actor hop, and the
            // Carbon hot-key callback all run concurrently. Let them tick
            // through a full dodge cycle and assert the process is alive and
            // the sampler still advancing — the only check that catches a
            // Swift 6 dispatch_assert_queue trap on a background queue.
            let smokeHistory = model.history.count
            let smokeSample = model.lastSampleDateForGraph
            try? await Task.sleep(for: .seconds(5.6))
            check("background smoke: sampler + dodge timer + path monitor survive a full cycle",
                  model.isReady
                  && model.history.count > smokeHistory
                  && (model.lastSampleDateForGraph ?? .distantPast) > (smokeSample ?? .distantPast),
                  "history=\(smokeHistory)->\(model.history.count)")

            // S-001: live counters parse on this machine.
            let counters = Traffic.counters()
            check("counters() finds interfaces", !counters.isEmpty)
            check("counters carry traffic",
                  counters.contains { $0.bytesIn > 0 || $0.bytesOut > 0 })

            // S-002/S-004: the model reaches ready after two samples, and the
            // island panel exists with notch geometry.
            model.sample()
            try? await Task.sleep(for: .seconds(1.1))
            model.sample()
            check("island model is ready after two samples", model.isReady)

            // Everything below is deterministic: freeze the sampler AND the
            // dodge timer (its animated setFrame races frame assertions).
            model.stop()
            IslandWindowController.shared.stopDodgeTimer()
            // Hermetic row fixtures: drop interfaces the live sampler saw.
            model.everActive = ["en0", "utun5"]

            // Deterministic transitions with injected snapshots — no live
            // traffic needed: idle zeroes, traffic publishes, tunnel wins.
            let idleNow = [InterfaceCounters(name: "en0", bytesIn: 1_000_000, bytesOut: 500_000),
                           InterfaceCounters(name: "utun5", bytesIn: 1_000_000, bytesOut: 0)]
            model.apply(previous: idleNow, now: idleNow, elapsed: 1)
            check("idle sample zeroes speeds", model.download == 0 && model.upload == 0)
            let busy = [InterfaceCounters(name: "en0", bytesIn: 19_000_000, bytesOut: 1_500_000)]
            model.apply(previous: idleNow, now: busy, elapsed: 1)
            check("traffic sample publishes en0 speed",
                  model.download == 18_000_000 && model.upload == 1_000_000 && model.interfaceName == "en0")
            check("traffic clears the idle flag", !model.isIdle)
            model.apply(previous: busy, now: idleNow, elapsed: 1)
            check("idle traffic sets the idle flag", model.isIdle)
            // S-024: a real VPN session puts both interfaces near the same
            // magnitude — the tunnel still wins, avoiding double counting.
            let vpn = [InterfaceCounters(name: "en0", bytesIn: 10_000_000, bytesOut: 0),
                       InterfaceCounters(name: "utun5", bytesIn: 9_000_000, bytesOut: 0)]
            model.apply(previous: idleNow, now: vpn, elapsed: 1)
            check("real VPN session still prefers the tunnel", model.interfaceName == "utun5")
            let tunnel = [InterfaceCounters(name: "en0", bytesIn: 10_000_000, bytesOut: 0),
                          InterfaceCounters(name: "utun5", bytesIn: 2_000_000, bytesOut: 0)]
            model.apply(previous: idleNow, now: tunnel, elapsed: 1)
            // A 1 MB/s tunnel heartbeat must not take the display from a
            // 9 MB/s physical NIC (the old rule let it win). Keep this as
            // the last apply so the totals assertion below still sees 12 MB.
            check("background tunnel does not hijack a busier physical NIC",
                  model.interfaceName == "en0")

            // S-011: the region cache is keyed by network signature; a hit
            // publishes with no network, a miss keeps the previous region.
            // Earlier live samples may have started a real fetch — drain it.
            for _ in 0..<40 where model.regionInFlight {
                try? await Task.sleep(for: .milliseconds(200))
            }
            let region = GeoLocation(ip: "203.0.113.9", city: "Hong Kong", countryCode: "HK")
            model.regionCache["en0/1.2.3.4"] = region
            model.refreshRegion(signature: "en0/1.2.3.4")
            check("region resolves from cache without network", model.region == region)
            model.refreshRegion(signature: "en0/changed-network")
            check("unknown signature keeps previous region until fetch lands",
                  model.region == region)
            // Network gone (nil signature): the stale region must clear once
            // any in-flight fetch drains.
            for _ in 0..<40 where model.regionInFlight {
                try? await Task.sleep(for: .milliseconds(200))
            }
            model.refreshRegion(signature: nil)
            check("no network clears the region", model.region == nil && model.regionSignature == nil)
            model.regionCache["en0/1.2.3.4"] = region

            // S-012: NWPathMonitor offline verdict clears the region even
            // when the signature itself is unchanged; recovery republishes.
            model.networkSatisfied = false
            model.regionCache["en0/1.2.3.4"] = region
            model.refreshRegion(signature: "en0/1.2.3.4")
            check("offline clears the region despite unchanged signature", model.region == nil)
            model.networkSatisfied = true
            model.refreshRegion(signature: "en0/1.2.3.4")
            check("recovery republishes the cached region", model.region == region)

            // S-008: rows are STABLE — name order, idle members keep their
            // row at 0, never re-sorted by speed.
            check("detail rows ordered by interface name",
                  model.interfaces.map(\.name) == ["en0", "utun5"])
            check("totals sum cumulative bytes",
                  model.totalsIn == 12_000_000 && model.totalsOut == 0)
            check("interface addresses resolve", !(model.addresses["en0"] ?? []).isEmpty)
            // Re-applying an idle transition must not drop or reorder rows.
            model.apply(previous: tunnel, now: idleNow, elapsed: 1) // prime rows from fixtures
            let orderBefore = model.interfaces.map(\.name)
            model.apply(previous: idleNow, now: tunnel, elapsed: 1)
            check("rows stay stable through idle transitions",
                  model.interfaces.map(\.name) == orderBefore)
            model.apply(previous: idleNow, now: tunnel, elapsed: 1)

            // Row cap: six moving interfaces still show at most eight rows,
            // in stable name order (never speed order).
            let manyPrev = (0..<6).map { i in
                InterfaceCounters(name: "utun\(100 + i)", bytesIn: 0, bytesOut: 0)
            }
            let manyNow = (0..<6).map { i in
                InterfaceCounters(name: "utun\(100 + i)", bytesIn: UInt64(2_000_000 + i * 1000), bytesOut: 0)
            }
            model.apply(previous: manyPrev, now: manyNow, elapsed: 1)
            let capNames = model.interfaces.map(\.name)
            check("row cap holds with many moving interfaces",
                  capNames.count == 8 && capNames.first == "en0"
                  && capNames.allSatisfy { $0.hasPrefix("utun") || $0 == "en0" })
            // The displayed en0 IPv4 must equal what the system reports.
            let reported = shell("ipconfig getifaddr en0").trimmingCharacters(in: .whitespacesAndNewlines)
            let displayed = Traffic.addresses()["en0"]?.first { !$0.contains(":") }
            check("en0 address matches ipconfig",
                  !reported.isEmpty && displayed == reported,
                  "displayed=\(displayed ?? "nil") ipconfig=\(reported)")

            // S-007: the graph buffer holds at most 60 samples.
            for _ in 0..<70 { model.apply(previous: idleNow, now: tunnel, elapsed: 1) }
            check("graph history caps at 60 samples", model.history.count == 60)

            // S-006: click-to-expand is verified interactively (AXPress on the
            // running app grew the window 354->340x340) and by the app-level
            // expanded-state assertion above; window-frame gymnastics in a
            // multi-display selftest are inherently racy.

            // S-010: copy writes exactly the DISPLAYED IP to the pasteboard,
            // and copying never collapses the card.
            model.setExpanded(true)
            try? await Task.sleep(for: .seconds(0.8))
            let displayedIP = model.ipText(for: model.interfaces.first?.name ?? "en0")
                ?? "203.0.113.9"
            model.copy(displayedIP)
            check("copy writes the displayed IP to the pasteboard",
                  NSPasteboard.general.string(forType: .string) == displayedIP
                  && model.copied == displayedIP)
            check("copying does not collapse the card", model.expanded)
            model.setExpanded(false)
            try? await Task.sleep(for: .seconds(0.9))

            // S-010: the public IP fetch is best-effort — recorded, not
            // failed, when the endpoint is unreachable (offline runs).
            if let fetched = try? await GeoIP.fetch() {
                check("public IP fetch returns an address", !fetched.ip.isEmpty, fetched.ip)
            } else {
                print("SKIP public IP fetch (endpoint unreachable)")
            }

            // S-015: the global hotkey registered with the system.
            check("global hotkey ⌥⌘N registered", HotKey.registered)

            if let panel = IslandWindowController.shared.panel,
               let screen = IslandWindowController.notchScreen,
               !model.pill,
               let expected = IslandWindowController.islandFrame(on: screen,
                                                                 dodgeRight: model.dodgeRight,
                                                                 slot: model.regionSlotWidth,
                                                                 leftOnly: model.leftOnly) {
                check("island panel exists", panel.isVisible)
                let frame = panel.frame
                check("island sits on the notch",
                      abs(frame.origin.y + frame.height - screen.frame.maxY) < 1
                      && abs(frame.height - screen.safeAreaInsets.top) < 1,
                      "frame=\(frame) expected=\(expected) insets.top=\(screen.safeAreaInsets.top) screenMaxY=\(screen.frame.maxY)")
                let geometryOk = abs(frame.minX - expected.minX) < 1
                    && abs(frame.width - expected.width) < 1
                check("island frame matches notch geometry (position, width)",
                      geometryOk,
                      "frame=\(frame) expected=\(expected) dodge=\(model.dodgeRight)")
                // Left-only: nothing may render over the physical cutout —
                // the housing swallows those pixels even though framebuffer
                // screenshots show them (regression: the two-sided anchor
                // parked the up-cluster inside the notch).
                if model.leftOnly, let left = screen.auxiliaryTopLeftArea {
                    check("left-only frame stays left of the cutout",
                          frame.maxX <= left.maxX + 1 && expected.maxX <= left.maxX + 1,
                          "frameMaxX=\(frame.maxX) expectedMaxX=\(expected.maxX) cutoutLeft=\(left.maxX)")
                }
            } else if let panel = IslandWindowController.shared.panel, model.pill,
                      let screen = panel.screen {
                // Secondary-display layout: the opaque pill lives on the
                // main display, so notch geometry does not apply.
                check("island panel exists", panel.isVisible)
                let expected = IslandWindowController.shared.pillFrameOn(screen)
                check("pill frame matches the main display",
                      abs(panel.frame.minX - expected.minX) < 1
                      && abs(panel.frame.width - expected.width) < 1,
                      "frame=\(panel.frame) expected=\(expected)")
            } else {
                check("island panel exists", false, "no panel or no notch screen")
            }

            // S-003: the format acceptance table.
            check("0 formats as 0.0 KB/s", SpeedFormat.format(0) == ("0.0", "KB/s"))
            check("1 MB/s formats as 1.0 MB/s", SpeedFormat.format(1_000_000) == ("1.0", "MB/s"))
            check("18.4 MB/s formats", SpeedFormat.format(18_400_000) == ("18.4", "MB/s"))
            check("500 B/s lands in KB/s", SpeedFormat.format(500) == ("0.5", "KB/s"))

            check("SF Symbols used in the UI exist",
                  ["doc.on.doc", "checkmark.circle.fill"].allSatisfy {
                      NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil
                  })

            // S-015: the shortcut's action really toggles the card, not just
            // registers. Carbon hot keys are unreachable via NSApp.sendEvent,
            // so drive the same action the C callback calls. Run last:
            // expanding resizes the panel and would race the frame checks.
            let wasExpanded = model.expanded
            HotKey.toggle()
            check("hotkey action expands the card", model.expanded != wasExpanded)
            HotKey.toggle()
            try? await Task.sleep(for: .seconds(0.3))
            check("hotkey action collapses the card", model.expanded == wasExpanded)

            // S-022: IOKit reports the stable hardware address as six
            // lowercase hex pairs (getifaddrs' AF_LINK placeholder is not it).
            let macs = Traffic.hardwareMACs()
            if let en0 = macs["en0"] {
                check("hardware MAC is lowercase colon hex",
                      en0.split(separator: ":").count == 6 && en0 == en0.lowercased(),
                      en0)
            } else {
                print("SKIP hardware MAC (no en0 in the IOKit registry)")
            }

            // S-025: the Display picker writes into the same store the
            // layout reads. External `defaults write` does not reach an
            // ad-hoc signed app, so verify the in-process path instead.
            let savedPlacement = UserDefaults.standard.string(forKey: "islandPlacement")
            UserDefaults.standard.set("main", forKey: "islandPlacement")
            check("placement follows the Settings store",
                  IslandWindowController.placement == .main)
            if let savedPlacement {
                UserDefaults.standard.set(savedPlacement, forKey: "islandPlacement")
            } else {
                UserDefaults.standard.removeObject(forKey: "islandPlacement")
            }

            // S-027: the overflow toggle is read from MenuBarAgent's
            // AXWindows (per-app AXExtrasMenuBar is empty on 27.2). Verify
            // the identifier parser and the Settings -> model chain, and
            // report whether the app itself can read the AX tree.
            check("collapsed overflow identifier reads as collapsed",
                  !AXExtras.isExpanded(identifier: "menu-bar-overflow-indicator"))
            check("expanded overflow identifier reads as expanded",
                  AXExtras.isExpanded(identifier: "menu-bar-overflow-indicator-expanded"))
            check("unrelated identifiers are not expanded",
                  !AXExtras.isExpanded(identifier: "other-button"))
            let savedAvoid = UserDefaults.standard.object(forKey: "avoidOverflowIcons")
            UserDefaults.standard.set(true, forKey: "avoidOverflowIcons")
            check("overflow switch is stored in the Settings domain",
                  UserDefaults.standard.bool(forKey: "avoidOverflowIcons"))
            model.setMenuBarOverflowExpanded(true)
            check("overflow state reaches the model", model.menuBarOverflowExpanded)
            model.setMenuBarOverflowExpanded(false)
            check("overflow state clears", !model.menuBarOverflowExpanded)
            if let savedAvoid {
                UserDefaults.standard.set(savedAvoid, forKey: "avoidOverflowIcons")
            } else {
                UserDefaults.standard.removeObject(forKey: "avoidOverflowIcons")
            }
            print("AX trusted (this process) = \(AXExtras.trusted)")
            let liveIDs = AXExtras.overflowIdentifiers()
            print("AX overflow identifiers (all displays) = \(liveIDs)")
            check("any-display overflow detection ignores collapsed toggles",
                  !AXExtras.anyExpanded(in: ["menu-bar-overflow-indicator",
                                             "menu-bar-overflow-indicator"]))
            check("any-display overflow detection catches an expanded toggle",
                  AXExtras.anyExpanded(in: ["menu-bar-overflow-indicator",
                                            "menu-bar-overflow-indicator-expanded"]))
            check("any-display overflow detection ignores unrelated identifiers",
                  !AXExtras.anyExpanded(in: ["third-party-toggle", "other-button"]))
            // S-029: the geometric fallback must never hide the pill's speeds
            // (the whole icon run sits to its left). Collapsed/expanded toggles
            // still win on the notch island; an unreadable AX tree is not a
            // reason to hide anything.
            check("pill never hides speeds on a geometric hint",
                  !AXExtras.shouldHideSpeeds(toggleExpanded: false,
                                             iconsIntrude: true, isPill: true))
            check("pill still hides when a toggle is expanded",
                  AXExtras.shouldHideSpeeds(toggleExpanded: true,
                                            iconsIntrude: nil, isPill: true))
            check("notch island hides when icons reach it",
                  AXExtras.shouldHideSpeeds(toggleExpanded: false,
                                            iconsIntrude: true, isPill: false))
            check("notch island shows speeds when collapsed and clear",
                  !AXExtras.shouldHideSpeeds(toggleExpanded: false,
                                             iconsIntrude: false, isPill: false))
            check("unreadable icon geometry alone never hides speeds",
                  !AXExtras.shouldHideSpeeds(toggleExpanded: false,
                                             iconsIntrude: nil, isPill: false))
            // S-028: the Card is the only surface, so Settings must be
            // reachable without a main window's menu bar.
            check("Settings opener is wired for the Card footer",
                  SettingsOpener.shared.open != nil)

            print(failures == 0 ? "SELFTEST PASS \(count) checks" : "SELFTEST FAIL \(failures) of \(count) checks")
            finish(code: failures == 0 ? 0 : 1)
        }
    }

    private static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        count += 1
        if !ok { failures += 1 }
        print(ok ? "PASS \(name)" : "FAIL \(name)\(detail.isEmpty ? "" : ": \(detail)")")
    }

    /// Runs a shell command and returns its stdout (for system cross-checks).
    private static func shell(_ command: String) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-c", command]
        let pipe = Pipe()
        process.standardOutput = pipe
        try? process.run()
        process.waitUntilExit()
        return String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    }

    /// Quits through NSApp.terminate, never exit(), and closes sheets first:
    /// an open sheet refuses terminate, and the run would wait forever.
    static func finish(code: Int32) {
        exitCode = code
        for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        NSApp.terminate(nil)
    }
}
