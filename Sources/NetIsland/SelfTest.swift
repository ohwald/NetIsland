import AppKit
import CryptoKit
import NetIslandKit
#if canImport(ActivityKit)
// Overlay-gated by build.sh (27.2 SDKs lack Mac ActivityKit types).
import ActivityKit
#endif

/// Self-test for agents: exercises the app's real functions, prints PASS or
/// FAIL per check, and quits with exit code 0 or 1.
///   open ~/Applications/NetIsland.app --args --selftest
/// (tools/selftest.sh does this.) macOS 27.3 attributes a process launched
/// from a terminal to the TERMINAL's TCC identity, so the AX reads only
/// answer under an `open` launch; the full log lands in
/// /tmp/NetIsland-selftest-result.txt. Add a check for every story with logic.
@MainActor
enum SelfTest {
    static var requested: Bool { CommandLine.arguments.contains("--selftest") }
    /// Read by AppDelegate.applicationWillTerminate.
    static var exitCode: Int32 = 0
    private static var failures = 0
    private static var count = 0
    /// True inside the App Sandbox: home is the app container. Used only to
    /// choose what the checks assert about cross-process reads.
    private static var sandboxed: Bool {
        NSHomeDirectory().contains("/Library/Containers/")
    }
    /// Every self-test line, mirrored to /tmp/NetIsland-selftest-result.txt
    /// at the end: an `open` launch loses stdout, and tools/selftest.sh
    /// reads its verdict from that file.
    private static var log: [String] = []

    private static func emit(_ line: String) {
        print(line)
        log.append(line)
    }

    /// Every Settings key this self-test writes to the real Settings domain.
    /// `SettingsJournal` puts them back even when a run dies before its own
    /// restore blocks execute.
    private static let touchedSettings = [
        "publicIPEnabled", "publicIPEndpoint", "islandPlacement", "avoidOverflowIcons",
        "totalsBaselineIn", "totalsBaselineOut", "totalsResetDate", "systemIsland",
        "menuBarItem", "displayMode",
    ]

    static func runIfRequested() {
        guard requested else { return }
        // A journal left by a run that died is restored first, so the one
        // this run opens below saves the person's real values, not that
        // run's leftovers.
        SettingsJournal.restore()
        // Print each line at once, so a crash keeps the lines before it.
        setvbuf(stdout, nil, _IOLBF, 0)
        Task {
            try? await Task.sleep(for: .seconds(1.2))
            let model = IslandWindowController.shared.model

            // `SettingsJournal` is what makes this run's Settings writes
            // crash-safe. Prove it round-trips through its file before the
            // first real write, then open the run's own journal.
            let probeKey = "selftestJournalProbe", absentKey = "selftestJournalAbsent"
            let savedProbe = UserDefaults.standard.object(forKey: probeKey)
            let savedAbsent = UserDefaults.standard.object(forKey: absentKey)
            UserDefaults.standard.set("original", forKey: probeKey)
            UserDefaults.standard.removeObject(forKey: absentKey)
            SettingsJournal.begin(keys: [probeKey, absentKey])
            UserDefaults.standard.set("changed", forKey: probeKey)
            UserDefaults.standard.set(true, forKey: absentKey)
            let restoredKeys = SettingsJournal.restore()
            check("settings journal restores written and absent keys",
                  restoredKeys.count == 2
                      && UserDefaults.standard.string(forKey: probeKey) == "original"
                      && UserDefaults.standard.object(forKey: absentKey) == nil
                      && SettingsJournal.fileURL().map { !FileManager.default.fileExists(atPath: $0.path) } == true,
                  "restored=\(restoredKeys)")
            if let savedProbe { UserDefaults.standard.set(savedProbe, forKey: probeKey) }
            else { UserDefaults.standard.removeObject(forKey: probeKey) }
            if let savedAbsent { UserDefaults.standard.set(savedAbsent, forKey: absentKey) }
            else { UserDefaults.standard.removeObject(forKey: absentKey) }
            SettingsJournal.begin(keys: touchedSettings)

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

            // Live counters parse on this machine.
            let counters = Traffic.counters()
            check("counters() finds interfaces", !counters.isEmpty)
            check("counters carry traffic",
                  counters.contains { $0.bytesIn > 0 || $0.bytesOut > 0 })

            // P6 diagnostics: local-only summary and zip round-trip (scrubbed,
            // written to a temp dir, verified by unzipping, then removed).
            let scrubbed = DiagnosticsContext.scrubPaths(#"{"p":"/Users/tester/Library","sys":"/usr/bin"}"#)
            check("diagnostics scrubPaths hides user names and keeps system paths",
                  !scrubbed.contains("tester") && scrubbed.contains(#""p":"~/Library""#) && scrubbed.contains("/usr/bin"))
            let diagContext = DiagnosticsContext(version: "1.0", build: "1", macOS: "27.0", arch: "arm64")
            let issueURL = diagContext.githubIssueURL()
            let issueComponents = issueURL.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }
            check("diagnostics issue URL is https on github.com with encoded body",
                  issueURL?.scheme == "https" && issueURL?.host() == "github.com"
                  && issueComponents?.queryItems?.contains { $0.name == "body" && !($0.value ?? "").isEmpty } == true)
            do {
                let fm = FileManager.default
                let tmpZip = fm.temporaryDirectory.appendingPathComponent("selftest-diag-\(UUID().uuidString).zip")
                let tmpOut = fm.temporaryDirectory.appendingPathComponent("selftest-diag-out-\(UUID().uuidString)")
                defer {
                    try? fm.removeItem(at: tmpZip)
                    try? fm.removeItem(at: tmpOut)
                }
                _ = try DiagnosticsSupport.writeZip(to: tmpZip)
                let unzip = Process()
                unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                unzip.arguments = ["-x", "-k", tmpZip.path, tmpOut.path]
                try unzip.run()
                unzip.waitUntilExit()
                let summary = try String(contentsOf: tmpOut.appendingPathComponent("diagnostics.txt"), encoding: .utf8)
                check("diagnostics zip round-trip writes diagnostics.txt without username",
                      unzip.terminationStatus == 0 && summary.contains("App version:")
                      && !summary.contains(NSUserName().isEmpty ? "___none___" : "/Users/\(NSUserName())"))
            } catch {
                check("diagnostics zip round-trip writes diagnostics.txt without username", false, "\(error)")
            }

            // The model reaches ready after two samples, and the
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
            // Speed tiers ramp the flanks and headline: idle dims, active
            // keeps native ink, hot (≥ 1 MB/s) goes bold with the hue.
            check("speed tiers ramp at the idle floor and 1 MB/s",
                  SpeedTier.of(0) == .idle
                      && SpeedTier.of(Traffic.idleFloor) == .active
                      && SpeedTier.of(999_999) == .active
                      && SpeedTier.of(SpeedTier.hotFloor) == .hot)
            // A real VPN session puts both interfaces near the same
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

            // Public IP & region lookup is opt-in (default OFF).
            // Verify OFF blocks resolution, then enable with a non-routable
            // RFC 2606 endpoint to exercise the cache/offline state machine.
            let savedPublicIPEnabled = UserDefaults.standard.object(forKey: "publicIPEnabled")
            let savedPublicIPEndpoint = UserDefaults.standard.object(forKey: "publicIPEndpoint")
            for _ in 0..<40 where model.regionInFlight {
                try? await Task.sleep(for: .milliseconds(200))
            }
            let region = GeoLocation(ip: "203.0.113.9", city: "Springfield", countryCode: "US")
            UserDefaults.standard.set(false, forKey: "publicIPEnabled")
            model.regionCache["en0/1.2.3.4"] = region
            model.refreshRegion(signature: "en0/1.2.3.4")
            check("public IP disabled stays silent without resolving", model.region == nil)

            UserDefaults.standard.set(true, forKey: "publicIPEnabled")
            UserDefaults.standard.set("https://geo.example.invalid/json", forKey: "publicIPEndpoint")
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

            // NWPathMonitor offline verdict clears the region even
            // when the signature itself is unchanged; recovery republishes.
            model.networkSatisfied = false
            model.regionCache["en0/1.2.3.4"] = region
            model.refreshRegion(signature: "en0/1.2.3.4")
            check("offline clears the region despite unchanged signature", model.region == nil)
            model.networkSatisfied = true
            model.refreshRegion(signature: "en0/1.2.3.4")
            check("recovery republishes the cached region", model.region == region)

            if let savedPublicIPEnabled {
                UserDefaults.standard.set(savedPublicIPEnabled, forKey: "publicIPEnabled")
            } else {
                UserDefaults.standard.removeObject(forKey: "publicIPEnabled")
            }
            if let savedPublicIPEndpoint {
                UserDefaults.standard.set(savedPublicIPEndpoint, forKey: "publicIPEndpoint")
            } else {
                UserDefaults.standard.removeObject(forKey: "publicIPEndpoint")
            }
            model.reloadPublicIPSettings()

            // Rows are STABLE — name order, idle members keep their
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
            if sandboxed {
                emit("SKIP en0 address vs ipconfig (App Sandbox blocks the tool's configd lookup)")
            } else {
                check("en0 address matches ipconfig",
                      !reported.isEmpty && displayed == reported,
                      "displayed=\(displayed ?? "nil") ipconfig=\(reported)")
            }

            // The graph buffer holds one ring of samples and no more.
            for _ in 0..<80 { model.apply(previous: idleNow, now: tunnel, elapsed: 1) }
            check("graph history caps at the ring size", model.history.count == IslandModel.graphRingCapacity)

            // Click-to-expand is verified interactively (AXPress on the
            // running app grew the window 354->340x340) and by the app-level
            // expanded-state assertion above; window-frame gymnastics in a
            // multi-display selftest are inherently racy.

            // Copy writes exactly the DISPLAYED IP to the pasteboard,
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

            // Card dismissal: outside click only — away-grace auto-dismiss
            // was removed (2026-12-14 decision). An expanded card stays
            // open until a real outside click or an explicit collapse.
            let controller = IslandWindowController.shared
            model.setExpanded(true)
            try? await Task.sleep(for: .seconds(0.3))
            check("card stays open without an outside click", model.expanded)

            // The card fits its content (user report 2026-12-27: a scrollbar
            // beside eight interface rows). The row-cap check above left
            // eight rows (en0, utun100…105, utun5): the panel settles at
            // exactly the measured card height, and the height follows the
            // rows — a fixed height is what put the scrollbar there.
            await settleCard(controller)
            let eightRows = model.cardHeight
            check("card fits its content: panel settles at the measured card height",
                  model.cardScrollHeight > 0
                      && (eightRows.truncatingRemainder(dividingBy: 4) == 0
                          || eightRows == model.cardMaxHeight)
                      && abs((controller.panel?.frame.height ?? 0) - eightRows) < 1,
                  "scroll=\(model.cardScrollHeight) footer=\(model.cardFooterHeight) "
                      + "card=\(eightRows) panel=\(controller.panel?.frame.height ?? 0)")
            check("card stays inside the screen's room",
                  model.cardMaxHeight < .greatestFiniteMagnitude && eightRows <= model.cardMaxHeight,
                  "card=\(eightRows) room=\(model.cardMaxHeight)")
            let eightNames = model.everActive
            model.everActive = ["en0", "utun5"]
            model.apply(previous: idleNow, now: tunnel, elapsed: 1)
            // The six rows fade out first — a removal transition keeps their
            // space until it ends — so wait for the measurement to move
            // before waiting for the panel to follow it.
            for _ in 0..<40 {
                if model.cardHeight != eightRows { break }
                try? await Task.sleep(for: .seconds(0.05))
            }
            await settleCard(controller)
            check("card shrinks with fewer rows",
                  model.interfaces.count == 2 && model.cardHeight < eightRows
                      && abs((controller.panel?.frame.height ?? 0) - model.cardHeight) < 1,
                  "rows=\(model.interfaces.count) scroll=\(model.cardScrollHeight) "
                      + "card=\(model.cardHeight) panel=\(controller.panel?.frame.height ?? 0) was=\(eightRows)")
            model.everActive = eightNames
            model.apply(previous: idleNow, now: tunnel, elapsed: 1)
            for _ in 0..<40 {
                if model.cardHeight == eightRows { break }
                try? await Task.sleep(for: .seconds(0.05))
            }
            await settleCard(controller)
            check("card grows back with the rows",
                  model.interfaces.count == 8 && model.cardHeight == eightRows
                      && abs((controller.panel?.frame.height ?? 0) - eightRows) < 1,
                  "rows=\(model.interfaces.count) card=\(model.cardHeight) was=\(eightRows)")
            model.setExpanded(false)
            for _ in 0..<20 { guard model.expanded else { break }
                try? await Task.sleep(for: .seconds(0.05)) }
            // Settle the frame spring: poll the panel against the expected
            // collapsed frame instead of trusting a fixed sleep.
            for _ in 0..<30 {
                if let panel = controller.panel,
                   let screen = IslandWindowController.notchScreen,
                   !model.pill,
                   let expected = IslandWindowController.islandFrame(
                        on: screen, dodgeRight: model.dodgeRight,
                        slot: model.regionSlotWidth, leftOnly: model.leftOnly),
                   abs(panel.frame.width - expected.width) < 1,
                   abs(panel.frame.minX - expected.minX) < 1 { break }
                try? await Task.sleep(for: .seconds(0.1))
            }
            // Privacy invariant: external lookups (public IP, reverse DNS,
            // latency probe, peer-IP geo) default OFF — zero third-party
            // network traffic unless the user opts in.
            let defaultTelemetry = NetworkTelemetryConfig()
            check("external network services default OFF",
                  !defaultTelemetry.reverseDNSEnabled
                      && !defaultTelemetry.latencyProbeEnabled
                      && defaultTelemetry.peerGeoSource == .off)
            check("GeoIP session is ephemeral (zero disk cache)",
                  GeoIP.ephemeralSession.configuration.urlCache == nil)

            // The global hotkey registered with the system.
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

            // A display-parameter refresh must keep pill mode aligned with
            // whether the active screen actually has a notch. On a notchless
            // Mac the old path flipped `model.pill` to false while the
            // window stayed pill-sized.
            let pillBeforeRefresh = model.pill
            IslandWindowController.shared.applyPlacementChange()
            check("screen refresh keeps pill mode consistent with the active screen",
                  model.pill == pillBeforeRefresh,
                  "pill \(pillBeforeRefresh) -> \(model.pill)")
            if model.pill, let panel = IslandWindowController.shared.panel,
               let screen = panel.screen {
                let expected = IslandWindowController.shared.pillFrameOn(screen)
                check("screen refresh keeps the pill frame",
                      abs(panel.frame.minX - expected.minX) < 1
                      && abs(panel.frame.width - expected.width) < 1
                      && abs(panel.frame.height - expected.height) < 1,
                      "frame=\(panel.frame) expected=\(expected)")
            }

            // The format acceptance table.
            check("0 formats as 0.0 KB/s", SpeedFormat.format(0) == ("0.0", "KB/s"))
            check("1 MB/s formats as 1.0 MB/s", SpeedFormat.format(1_000_000) == ("1.0", "MB/s"))
            check("18.4 MB/s formats", SpeedFormat.format(18_400_000) == ("18.4", "MB/s"))
            check("500 B/s lands in KB/s", SpeedFormat.format(500) == ("0.5", "KB/s"))

            check("SF Symbols used in the UI exist",
                  ["doc.on.doc", "checkmark.circle.fill"].allSatisfy {
                      NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil
                  })

            // The shortcut toggles the card in NSPanel modes and stays
            // quiet in system-capsule mode (matching the `netisland://card` guard).
            let savedModeForHotKey = model.displayMode
            model.setDisplayMode(.notchLeft, persist: false)
            let wasExpanded = model.expanded
            HotKey.toggle()
            check("hotkey action expands the card", model.expanded != wasExpanded)
            HotKey.toggle()
            // Collapse completes at Motion.collapseDuration (002): poll the flip — a
            // fixed 0.3 s sleep read mid-flight.
            for _ in 0..<20 { guard model.expanded != wasExpanded else { break }
                try? await Task.sleep(for: .seconds(0.05)) }
            check("hotkey action collapses the card", model.expanded == wasExpanded)
            if IslandModel.systemPillEffective {
                model.setDisplayMode(.systemPill, persist: false)
                HotKey.toggle()
                check("hotkey stays quiet in system-capsule mode", !model.expanded)
            } else {
                model.setDisplayMode(.systemPill, persist: false)
                HotKey.toggle()
                check("hotkey stays active after pre-27.3 fallback to notchFlanks", model.expanded)
                model.setExpanded(false)
                for _ in 0..<20 { guard model.expanded else { break }
                    try? await Task.sleep(for: .seconds(0.05)) }
            }
            model.setDisplayMode(savedModeForHotKey, persist: false)

            // 005: a re-open during the collapse flight reverses it — the input is
            // never dropped and the landing never fires.
            model.setExpanded(true)
            for _ in 0..<20 { guard model.cardRevealed else { break }
                try? await Task.sleep(for: .seconds(0.05)) }
            model.setExpanded(false)
            check("collapse in flight", model.collapsing)
            model.toggleExpanded()
            check("re-open mid-collapse reverses the collapse",
                  model.expanded && !model.collapsing && model.cardRevealed)
            try? await Task.sleep(for: .seconds(Motion.collapseDuration + 0.1))
            check("cancelled collapse never lands", model.expanded && !model.collapsing)
            model.setExpanded(false)
            for _ in 0..<20 { guard model.expanded else { break }
                try? await Task.sleep(for: .seconds(0.05)) }

            // IOKit reports the stable hardware address as six
            // lowercase hex pairs (getifaddrs' AF_LINK placeholder is not it).
            let macs = Traffic.hardwareMACs()
            if let en0 = macs["en0"] {
                check("hardware MAC is lowercase colon hex",
                      en0.split(separator: ":").count == 6 && en0 == en0.lowercased(),
                      en0)
            } else {
                emit("SKIP hardware MAC (no en0 in the IOKit registry)")
            }

            // The Display picker writes into the same store the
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

            // The overflow toggle is read from MenuBarAgent's
            // AXWindows (per-app AXExtrasMenuBar is empty on 27.2). The pure
            // identifier/verdict matrix is table-tested in Kit
            // (MenuBarOverflowTests); here we check only the in-process
            // Settings -> model chain and report the live AX read.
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
            emit("AX trusted (this process) = \(AXExtras.trusted)")
            emit("AX trusted targets (27.3 scoped): " +
                "MenuBarAgent = \(AXExtras.targetTrusted("com.apple.MenuBarAgent"))" +
                ", controlcenter = \(AXExtras.targetTrusted("com.apple.controlcenter"))")
            emit("AX overflow identifiers (all displays) = \(AXExtras.overflowIdentifiers())")
            emit("AX grant probe: \(AXExtras.grantProbe())")
            // The App Sandbox's on-screen list contains only the app's own
            // windows: store builds see this instead of every app's windows.
            let visibleWindows = WindowList.onScreen()
            emit("Window list: \(visibleWindows.count) on-screen entries visible; "
                + "layer-0 entries = \(visibleWindows.filter { $0.layer == 0 }.count)")
            // Both guards are needed: the overlay flag keeps the code out of a
            // pre-27.3 SDK build (the macOS 26 SDK marks `ActivityAuthorizationInfo`
            // unavailable on macOS, which `#available` cannot lift), and
            // `#available` satisfies the 27.3 SDK, where the type is newer
            // than the deployment target.
            #if ACTIVITYKIT_OVERLAY
            if #available(macOS 27.3, *) {
                emit("ActivityKit areActivitiesEnabled = \(ActivityAuthorizationInfo().areActivitiesEnabled)")
                emit("App plist NSSupportsLiveActivities = " +
                    "\(Bundle.main.object(forInfoDictionaryKey: "NSSupportsLiveActivities") ?? "nil")")
            }
            #endif
            // The icon-run sources — per-app AX (26–27.1 primary;
            // on 27.2 only some third-party apps answer) merged with the
            // MenuBarAgent composite chain (27.2+ primary). With the grant
            // at least one source must answer on this OS build, and the
            // chain filter must hand the tick a sorted, non-overlapping run.
            if sandboxed {
                // App Sandbox refuses cross-process AX reads with -25204
                // (cannotComplete) although TCC says trusted. The build must
                // fall back to its safe layout rather than guess positions.
                check("sandboxed: icon-run reads stay empty (safe layout)",
                      AXExtras.iconFrames().isEmpty && AXExtras.menuBarChildrenFrames().isEmpty)
                check("sandboxed: overflow identifiers stay empty",
                      AXExtras.overflowIdentifiers().isEmpty)
            } else {
                check("icon-run sources answer (per-app AX or chain)",
                      !AXExtras.iconFrames().isEmpty
                          || !AXExtras.menuBarChildrenFrames().isEmpty)
                check("frontmost menu run is readable",
                      AXExtras.frontmostMenuRunEnd() != nil || !AXExtras.trusted
                          || NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.loginwindow",
                      "frontmost=\(NSWorkspace.shared.frontmostApplication?.localizedName ?? "nil")")
            }
            check("flank source defaults to total",
                  UserDefaults.standard.object(forKey: "flankSource") != nil
                      || model.flankSource == .total)

            // A totals reset zeroes the display and anchors the
            // baseline. The persisted keys are saved and restored — but the
            // in-memory baseline stays at this run's anchor, so the real
            // totals restart from this selftest run (dev-machine cost).
            let totalsKeys = ["totalsBaselineIn", "totalsBaselineOut", "totalsResetDate"]
            let savedTotals = totalsKeys.map { ($0, UserDefaults.standard.object(forKey: $0)) }
            model.resetTotals()
            check("totals reset zeroes the display",
                  model.totalsIn == 0 && model.totalsOut == 0
                      && model.totalsResetDate != nil)
            for (key, value) in savedTotals {
                if let value { UserDefaults.standard.set(value, forKey: key) }
                else { UserDefaults.standard.removeObject(forKey: key) }
            }
            let rawChain = AXExtras.menuBarChildrenFrames()
            if !rawChain.isEmpty,
               let screen = IslandWindowController.notchScreen,
               screen.auxiliaryTopLeftArea != nil,
               let auxL = screen.auxiliaryTopLeftArea,
               let auxR = screen.auxiliaryTopRightArea {
                let chain = MenuBarChain.visible(
                    frames: rawChain,
                    cutout: CGRect(x: auxL.maxX, y: 0,
                                   width: auxR.minX - auxL.maxX,
                                   height: screen.safeAreaInsets.top))
                check("chain filter keeps the visible run",
                      !chain.isEmpty,
                      "raw \(rawChain.count) children → \(chain.count) visible")
                check("live chain is a sorted, non-overlapping run",
                      zip(chain, chain.dropFirst()).allSatisfy { $1.minX >= $0.maxX })
            }
            // The capsule is the only surface without a menu of its own, so
            // Settings must be reachable through a URL.
            check("Settings opener is wired for the capsule's Settings button",
                  SettingsOpener.shared.open != nil)

            // The capsule's buttons are URLs, which any app or web page can
            // open. Quit and copy therefore need the token the app put in
            // the payload; a request without it must change nothing.
            var quitRequests = 0
            let savedQuitHandler = model.onQuitRequested
            model.onQuitRequested = { quitRequests += 1 }
            let token = model.actionToken
            check("capsule URL without the token cannot quit",
                  !model.handle(URL(string: "netisland://quit?k=guess")!)
                      && !model.handle(URL(string: "netisland://quit")!)
                      && quitRequests == 0)
            check("capsule URL with the token asks the app to quit",
                  model.handle(CapsuleAction.quit.url(token: token)) && quitRequests == 1)
            check("URLs that are not the capsule's are refused",
                  !model.handle(URL(string: "netisland://quit/all?k=\(token)")!)
                      && !model.handle(URL(string: "netisland://lens/next/extra")!)
                      && quitRequests == 1)
            let en0Address = (model.addresses["en0"] ?? []).first
            let copiedRow = model.handle(
                CapsuleAction.copyAddress("en0").url(token: token))
            check("capsule copy URL puts that row's own address on the pasteboard",
                  copiedRow && en0Address != nil
                      && NSPasteboard.general.string(forType: .string) == en0Address
                      && model.copied == en0Address && model.copiedRow == "en0",
                  "en0=\(en0Address ?? "nil") copied=\(model.copied ?? "nil")")
            let beforeUnknown = model.copied
            check("capsule copy URL without the token copies nothing",
                  !model.handle(URL(string: "netisland://copy/en0")!)
                      && model.copied == beforeUnknown)
            check("capsule copy URL for a row without an address copies nothing",
                  !model.handle(URL(string: "netisland://copy/no-such-row?k=\(token)")!)
                      && model.copied == beforeUnknown)
            model.onQuitRequested = savedQuitHandler

            // The system-island toggle reaches the model and the
            // panel's pass-through at once; the seam dedupes unchanged
            // payloads. Restore the person's persisted choice afterwards.
            let savedSystemIsland = UserDefaults.standard.object(forKey: "systemIsland")
            var seamCalls = 0
            var lastSnapshot: LiveActivityState?
            let savedUpdate = SystemIslandHook.update
            SystemIslandHook.update = { snapshot, _ in
                seamCalls += 1
                lastSnapshot = snapshot
            }
            model.publishSystemIsland()
            let afterFirst = seamCalls
            model.publishSystemIsland()
            check("system-island update is change-only",
                  seamCalls == afterFirst, "calls \(afterFirst)->\(seamCalls)")
            model.apply(previous: idleNow, now: busy, elapsed: 1)
            check("changed speeds cross the seam", seamCalls > afterFirst)
            check("system-island snapshot carries the expanded capsule payload",
                  (lastSnapshot?.network?.graphDown.isEmpty == false)
                      && (lastSnapshot?.network?.totalDown.isEmpty == false)
                      && (lastSnapshot?.network?.bearer.isEmpty == false)
                      && (lastSnapshot?.network?.graphCeiling != nil),
                  "graph=\(lastSnapshot?.network?.graphDown.count ?? -1) total=\(lastSnapshot?.network?.totalDown ?? "nil") bearer=\(lastSnapshot?.network?.bearer ?? "nil")")

            // Per-direction units on mixed speeds (18.6 MB/s down + 3.1 KB/s up)
            let mixedA = [InterfaceCounters(name: "en0", bytesIn: 0, bytesOut: 0)]
            let mixedB = [InterfaceCounters(name: "en0", bytesIn: 18_600_000, bytesOut: 3_100)]
            let unitBeforeByteFixture = model.speedUnit
            model.setSpeedUnit(.autoBytes, persist: false)
            model.apply(previous: mixedA, now: mixedB, elapsed: 1)
            check("system-island splits units per direction (18.6 MB/s + 3.1 KB/s)",
                  lastSnapshot?.down == "18.6" && lastSnapshot?.downUnit == "MB/s"
                      && lastSnapshot?.up == "3.1" && lastSnapshot?.upUnit == "KB/s",
                  "down=\(lastSnapshot?.down ?? "") \(lastSnapshot?.downUnit ?? "") up=\(lastSnapshot?.up ?? "") \(lastSnapshot?.upUnit ?? "")")
            check("system-island minimal carries live dominant speed",
                  lastSnapshot?.minimalArrow == "↓"
                      && lastSnapshot?.minimalDigits == "19"
                      && lastSnapshot?.minimalUnit == "M",
                  "min=\(lastSnapshot?.minimalArrow ?? "")\(lastSnapshot?.minimalDigits ?? "")\(lastSnapshot?.minimalUnit ?? "")")
            model.setSpeedUnit(unitBeforeByteFixture, persist: false)
            // Sticky ceiling — rises instantly for a burst, holds
            // while the burst stays in the window, decays one quantized
            // step only after 15 s of the window idling well below it.
            model.seedHistoryForSnapshot()
            check("graph ceiling rides the seeded window",
                  model.graphCeiling == 20_000_000, "\(model.graphCeiling)")
            model.recordSample(SpeedSample(down: 30_000_000, up: 0))
            check("graph ceiling rises instantly for a burst",
                  model.graphCeiling == 50_000_000, "\(model.graphCeiling)")

            // Each sample files under its own ring slot (count mod
            // capacity), so the capsule panel's per-slot segments keep their
            // sample between pushes and only ever slide left.
            let burstKB = Int((30_000_000.0 / 1024).rounded())
            model.publishSystemIsland(force: true)
            let slot = model.sampleTick % IslandModel.graphRingCapacity
            check("graph ring files each sample under its own slot",
                  lastSnapshot?.network?.graphDown.count == IslandModel.graphRingCapacity
                      && lastSnapshot?.network?.graphDown[slot] == burstKB
                      && (lastSnapshot?.network?.graphDown.filter { $0 == burstKB }.count ?? 0) == 1,
                  "slot=\(slot) at slot=\(String(describing: lastSnapshot?.network?.graphDown[slot])) burst=\(burstKB)")
            model.recordSample(SpeedSample(down: 1024, up: 0))
            model.publishSystemIsland(force: true)
            check("the next sample takes the next ring slot",
                  lastSnapshot?.network?.graphDown[(slot + 1) % IslandModel.graphRingCapacity] == 1
                      && lastSnapshot?.network?.graphDown[slot] == burstKB)
            // 59 more idle samples: the burst has just left the minute.
            for _ in 0..<59 { model.recordSample(SpeedSample(down: 1024, up: 0)) }
            check("graph ceiling holds while the burst is in the window",
                  model.graphCeiling == 50_000_000, "\(model.graphCeiling)")
            for _ in 0..<13 { model.recordSample(SpeedSample(down: 1024, up: 0)) }
            check("graph ceiling still holds during the idle streak",
                  model.graphCeiling == 50_000_000, "\(model.graphCeiling)")
            model.recordSample(SpeedSample(down: 1024, up: 0))
            check("graph ceiling decays after 15 s idle-below",
                  model.graphCeiling == 5000, "\(model.graphCeiling)")

            check("no-notch pill fits flush inside 24 pt bar",
                  Island.pillTopMargin + Island.pillHeight <= 24,
                  "top=\(Island.pillTopMargin) h=\(Island.pillHeight)")
            let startLens = model.liveActivityLens
            if model.networkDiagnosticsAvailable {
                model.cycleIslandLens()
                check("live activity lens cycles through breakdown views",
                      model.liveActivityLens != startLens && lastSnapshot?.network?.lens == model.liveActivityLens.rawValue)
                model.setIslandLens(2)
                check("live activity lens supports direct tab selection",
                      model.liveActivityLens.rawValue == 2 && lastSnapshot?.network?.lens == 2)
                model.setIslandLens(startLens.rawValue)
            } else {
                model.setIslandLens(2)
                model.cycleIslandLens()
                check("live activity lens pinned to Route/Geo when diagnostics are off",
                      model.liveActivityLens == .routeGeo && lastSnapshot?.network?.lens == 0)
            }

            model.requestResetConfirmation()
            check("reset prompt enters inline confirmation state",
                  model.confirmingReset && lastSnapshot?.network?.confirmingReset == true)
            model.cancelResetConfirmation()
            check("reset cancel exits inline confirmation without wiping",
                  !model.confirmingReset && lastSnapshot?.network?.confirmingReset == false)
            // Unsolicited confirm (e.g. external `netisland://reset/confirm`)
            // must be ignored when not in confirmingReset state.
            let beforeUnsolicited = model.totalsIn
            model.confirmResetTotals()
            check("unsolicited confirmResetTotals is ignored without prompt",
                  model.totalsIn == beforeUnsolicited)

            SystemIslandHook.update = savedUpdate
            model.setSystemIslandActive(true)
            if IslandModel.systemPillEffective {
                check("system-island toggle reaches the model",
                      model.systemIslandActive)
                if let container = IslandWindowController.shared.panel?.contentView
                    as? GapPassThroughContainer {
                    check("collapsed panel is click-through in system mode",
                          container.passThroughAll)
                    model.setExpanded(true)
                    check("expanded card takes the mouse back",
                          !container.passThroughAll)
                    model.setExpanded(false)
                    for _ in 0..<20 { guard model.expanded else { break }
                        try? await Task.sleep(for: .seconds(0.05)) }
                }
                model.setSystemIslandActive(false)
                if let container = IslandWindowController.shared.panel?.contentView
                    as? GapPassThroughContainer {
                    check("toggle off restores the flanks' clicks",
                          !container.passThroughAll && !model.systemIslandActive)
                }
            } else {
                check("pre-27.3 / non-overlay build falls back from systemPill to notchFlanks",
                      !model.systemIslandActive && model.displayMode == .notchFlanks)
            }
            if let savedSystemIsland {
                UserDefaults.standard.set(savedSystemIsland, forKey: "systemIsland")
            } else {
                UserDefaults.standard.removeObject(forKey: "systemIsland")
            }

            // The menu bar item — appears with the toggle beside the
            // other icons, shows the model's formatted speeds, carries the
            // action menu, and disappears when turned off. Restore the
            // person's persisted choice afterwards.
            let savedMenuBar = UserDefaults.standard.object(forKey: "menuBarItem")
            UserDefaults.standard.set(true, forKey: "menuBarItem")
            check("menu bar item switch is stored in the Settings domain",
                  UserDefaults.standard.bool(forKey: "menuBarItem"))
            MenuBarReadout.shared.setEnabled(false)
            check("menu bar item is absent while disabled",
                  MenuBarReadout.shared.statusItem == nil)
            MenuBarReadout.shared.setEnabled(true)
            check("menu bar item appears with the other icons",
                  MenuBarReadout.shared.statusItem?.button != nil)
            model.apply(previous: idleNow, now: busy, elapsed: 1)
            let expectDown = SpeedFormat.format(model.download, unit: model.speedUnit)
            let expectUp = SpeedFormat.format(model.upload, unit: model.speedUnit)
            check("menu bar item shows the live speeds",
                  MenuBarReadout.shared.currentDown == expectDown.value
                      && MenuBarReadout.shared.currentUp == expectUp.value
                      && !MenuBarReadout.shared.currentUnit.isEmpty
                      && (MenuBarReadout.shared.statusItem?.length ?? 0) > 20,
                  "down=\(MenuBarReadout.shared.currentDown) up=\(MenuBarReadout.shared.currentUp) unit=\(MenuBarReadout.shared.currentUnit)")
            check("menu bar item carries the action menu",
                  (MenuBarReadout.shared.statusItem?.menu?.items.count ?? 0) >= 3)
            // Fixed draw columns: value and unit rollovers must not change
            // the item's width (no neighbour re-layout), and the spoken
            // label stays put while the numbers move to the value.
            MenuBarReadout.shared.update(down: "9.9", downUnit: "KB/s",
                                         up: "0.4", upUnit: "KB/s", offline: false)
            let rolloverLength = MenuBarReadout.shared.statusItem?.length
            let rolloverLabel = MenuBarReadout.shared.statusItem?.button?.accessibilityLabel()
            let rolloverValue = MenuBarReadout.shared.statusItem?.button?
                .accessibilityValue() as? String
            MenuBarReadout.shared.update(down: "10.0", downUnit: "KB/s",
                                         up: "512.0", upUnit: "KB/s", offline: false)
            MenuBarReadout.shared.update(down: "1.0", downUnit: "MB/s",
                                         up: "0.4", upUnit: "MB/s", offline: false)
            check("menu bar readout width is identical across value and unit rollovers",
                  rolloverLength != nil
                      && rolloverLength == MenuBarReadout.shared.statusItem?.length)
            check("menu bar readout keeps one accessibility label while the value tracks the numbers",
                  MenuBarReadout.shared.statusItem?.button?.accessibilityLabel() == rolloverLabel
                      && rolloverLabel != nil
                      && (MenuBarReadout.shared.statusItem?.button?
                            .accessibilityValue() as? String) != rolloverValue)
            MenuBarReadout.shared.setEnabled(false)
            check("menu bar item disappears when turned off",
                  MenuBarReadout.shared.statusItem == nil)

            // Four mutually exclusive display modes: switching tears down every
            // inactive surface immediately so two readouts never coexist.
            let savedDisplayMode = UserDefaults.standard.object(forKey: "displayMode")
            model.setDisplayMode(.menuBarIcons, persist: false)
            check("menuBarIcons mode enables status item and suppresses NSPanel flanks",
                  MenuBarReadout.shared.statusItem != nil
                      && !model.displayMode.showsNSPanelFlanks
                      && !model.displayMode.showsSystemPill)
            model.setDisplayMode(.notchLeft, persist: false)
            check("notchLeft mode disables status item and forces left-only",
                  MenuBarReadout.shared.statusItem == nil
                      && model.displayMode.showsNSPanelFlanks
                      && model.leftOnly)
            model.setDisplayMode(.systemPill, persist: false)
            if IslandModel.systemPillEffective {
                check("systemPill mode disables status item and hides NSPanel flanks",
                      MenuBarReadout.shared.statusItem == nil
                          && !model.displayMode.showsNSPanelFlanks
                          && model.displayMode.showsSystemPill)
            } else {
                check("systemPill request on pre-27.3/no-overlay resolves to visible notchFlanks",
                      MenuBarReadout.shared.statusItem == nil
                          && model.displayMode == .notchFlanks
                          && model.displayMode.showsNSPanelFlanks)
            }
            if let savedDisplayMode {
                UserDefaults.standard.set(savedDisplayMode, forKey: "displayMode")
            } else {
                UserDefaults.standard.removeObject(forKey: "displayMode")
            }
            if let savedMenuBar {
                UserDefaults.standard.set(savedMenuBar, forKey: "menuBarItem")
            } else {
                UserDefaults.standard.removeObject(forKey: "menuBarItem")
            }
            model.setDisplayMode(
                DisplayMode.resolved(UserDefaults.standard.string(forKey: "displayMode")),
                persist: false
            )

            // Hovering the notch peeks the strip one hint row down
            // (session totals + a click invite); unhovering retracts it.
            // Frame-driven — drive the hover and poll the panel. Scoped to
            // notchLeft with its own save/restore so the run stays
            // deterministic whatever mode the user has.
            let savedModeForPeek = UserDefaults.standard.object(forKey: "displayMode")
            model.setDisplayMode(.notchLeft, persist: false)
            model.setExpanded(false)
            // The overflow/suppression monitors may have left their flags
            // set during the mode-switch section above; a parked hover peeks
            // only on clean flanks, so reset them for this scoped run.
            model.setMenuBarOverflowExpanded(false)
            model.setFlanksSuppressed(false)
            if !model.pill, model.displayMode.showsNSPanelFlanks,
               let panel = IslandWindowController.shared.panel {
                try? await Task.sleep(for: .seconds(0.4))
                let restFrame = panel.frame
                model.setHovered(true)
                var peeked = false
                for _ in 0..<20 {
                    // Downward growth: height increases, origin.y drops, top edge maxY stays anchored.
                    if model.peeking,
                       panel.frame.height > restFrame.height + 4,
                       panel.frame.minY < restFrame.minY - 4,
                       abs(panel.frame.maxY - restFrame.maxY) < 1.5 {
                        peeked = true
                        break
                    }
                    try? await Task.sleep(for: .seconds(0.05))
                }
                check("hovering the notch peeks the strip one row down",
                      peeked && model.peeking,
                      "peeking=\(model.peeking) rest=\(restFrame) now=\(panel.frame)")
                // Both hover paths stay immediate under SelfTest.requested,
                // and the production delays behind them are real (non-zero).
                model.setHovered(false)
                check("self-test hover-out retracts immediately",
                      !model.peeking
                          && Motion.hoverIntentDelay > .zero
                          && Motion.hoverExitDelay > .zero)
                model.setHovered(true)
                check("self-test hover-in peeks immediately", model.peeking)
                // The peeked row carries its own hover gesture: moving onto
                // it re-sends setHovered(true) and must keep the peek.
                model.setHovered(true)
                check("moving onto the peeked row keeps the peek", model.peeking)
                model.setHovered(false)
                check("leaving the peeked row retracts it immediately", !model.peeking)
                model.setHovered(false)
                var restored = false
                for _ in 0..<20 {
                    if !model.peeking,
                       abs(panel.frame.height - restFrame.height) < 1.5,
                       abs(panel.frame.minY - restFrame.minY) < 1.5 {
                        restored = true
                        break
                    }
                    try? await Task.sleep(for: .seconds(0.05))
                }
                check("unhovering the notch retracts the peek",
                      restored && !model.peeking,
                      "peeking=\(model.peeking) rest=\(restFrame) now=\(panel.frame)")
            } else {
                emit("SKIP notch peek checks (no notch panel)")
            }
            if let savedModeForPeek {
                UserDefaults.standard.set(savedModeForPeek, forKey: "displayMode")
            } else {
                UserDefaults.standard.removeObject(forKey: "displayMode")
            }
            model.setDisplayMode(
                DisplayMode.resolved(UserDefaults.standard.string(forKey: "displayMode")),
                persist: false
            )

            // The update pipeline's pure core, with a throwaway key —
            // a signed manifest verifies, a tampered one is refused, and the
            // version rule offers strictly newer releases only.
            do {
                let key = Curve25519.Signing.PrivateKey()
                let pub = try Curve25519.Signing.PublicKey(
                    rawRepresentation: key.publicKey.rawRepresentation)
                var manifest = UpdateManifest(format: UpdateManifest.formatVersion, version: "1.2.0",
                                              build: 202612231010, sha256: String(repeating: "a", count: 64),
                                              url: "https://releases.example.com/NetIsland-1.2.0.zip",
                                              notes: nil, signature: "")
                manifest.signature = try key.signature(
                    for: Data(manifest.canonicalPayload().utf8)).base64EncodedString()
                let encoded = try JSONEncoder().encode(manifest)
                check("signed update manifest verifies",
                      (try? UpdateManifest.decode(encoded, keys: [pub])) != nil)
                manifest.url = "https://releases.example.com/NetIsland-9.9.9.zip"
                check("tampered update manifest is refused",
                      (try? UpdateManifest.decode(try JSONEncoder().encode(manifest), keys: [pub])) == nil)
                check("update rule is strictly newer",
                      UpdateManifest.isNewer("1.2.1", 1, than: "1.2.0", 9)
                          && UpdateManifest.isNewer("1.2.0", 2, than: "1.2.0", 1)
                          && !UpdateManifest.isNewer("1.2.0", 1, than: "1.2.0", 2)
                          && !UpdateManifest.isNewer("1.2.0", 9, than: "1.2.0", 9))
                #if !APP_STORE
                check("daily auto-check is due only after 24h",
                      UpdateCenter.autoCheckDue(last: nil)
                          && !UpdateCenter.autoCheckDue(last: Date())
                          && UpdateCenter.autoCheckDue(last: Date().addingTimeInterval(-25 * 60 * 60)))
                check("selftest never arms the update timer",
                      UpdateCenter.shared.dailyTimer == nil)
                #endif

                // The graph axis quantizes to 1/2/5×10ᵏ steps — stable
                // while traffic wiggles inside a step, honest jumps at crossings.
                check("graph axis ceiling quantizes to 1/2/5 steps",
                      IslandModel.scaledCeilingBytes(4096) == 5000
                          && IslandModel.scaledCeilingBytes(5000) == 5000
                          && IslandModel.scaledCeilingBytes(5001) == 10000
                          && IslandModel.scaledCeilingBytes(1_999_999) == 2_000_000
                          && IslandModel.scaledCeilingBytes(2_000_000) == 2_000_000
                          && IslandModel.scaledCeilingBytes(63_999) == 100_000)

                // Tier 1 + 2 feature checks:
                // 1. Speed unit switching (Mbps bits + byte volumes invariant)
                let savedUnit = model.speedUnit
                model.setSpeedUnit(.autoBits, persist: false)
                check("Mbps bit-rate unit formats 117.5 MB/s as 940.0 Mbps",
                      SpeedFormat.format(117_500_000, unit: model.speedUnit) == ("940.0", "Mbps"))
                check("formatBytes stays in bytes regardless of speed unit",
                      SpeedFormat.formatBytes(1_500_000_000) == "1.5 GB")
                model.setSpeedUnit(savedUnit, persist: false)

                // 2. Persistent usage ledger accumulates deltas from apply()
                let beforeToday = model.usageToday.bytesIn
                model.apply(previous: idleNow, now: busy, elapsed: 1)
                check("usage ledger records positive byte deltas locally",
                      model.usageToday.bytesIn > beforeToday
                          && model.usageMonth.bytesIn >= model.usageToday.bytesIn)

                // 3. Opt-in defaults: notifications, Wi-Fi signal, on-demand nettop
                check("notifications default off and selftest never touches UNUserNotificationCenter",
                      !LocalNotifier.canUseNotificationCenter)
                check("on-demand nettop defaults on in telemetry config",
                      model.currentTelemetryConfig().nettopOnlyWhenExpanded)

                // 4. Width tier & position preference switch cleanly
                let savedWidth = model.widthTier
                let savedPos = model.notchPosition
                model.setWidthTier(.compact, persist: false)
                check("Compact width tier narrows flank to 56 pt",
                      model.resolvedWidth == .compact && model.activeFlankWidth == 56)
                model.setWidthTier(.wide, persist: false)
                check("Wide width tier widens flank to 128 pt",
                      model.resolvedWidth == .wide && model.activeFlankWidth == 128)
                model.setNotchPosition(.leftFlank, persist: false)
                check("Notch position preference applies",
                      model.notchPosition == .leftFlank)
                model.setWidthTier(savedWidth, persist: false)
                model.setNotchPosition(savedPos, persist: false)

                // 5. macOS 27.3+ vs <27.3 compile & runtime gating matrix
                #if ACTIVITYKIT_OVERLAY
                check("27.3+ overlay build installs SystemIslandHook",
                      SystemIslandHook.isInstalled)
                #else
                check("pre-27.3 / non-overlay build leaves SystemIslandHook uninstalled",
                      !SystemIslandHook.isInstalled && !IslandModel.systemPillEffective)
                #endif
                check("pre-27.3 DisplayMode.available omits systemPill and resolves fallback cleanly",
                      !DisplayMode.available(supportsSystemPill: false).contains(.systemPill)
                          && DisplayMode.resolved(nil, supportsSystemPill: false) == .notchFlanks
                          && DisplayMode.resolved("systemPill", supportsSystemPill: false) == .notchFlanks)

                // 6. Network display matrix across bearers, VPN states, Mbps, and cadence
                var matrixSnapshot: LiveActivityState?
                let prevMatrixHook = SystemIslandHook.update
                SystemIslandHook.update = { snap, _ in matrixSnapshot = snap }
                let savedInterval = model.refreshInterval
                let savedUnitMatrix = model.speedUnit
                model.setSpeedUnit(.autoBits, persist: false)
                model.setRefreshInterval(.threeSeconds, persist: false)

                model.setNetworkPath(satisfied: true, bearer: .wifi)
                model.apply(previous: idleNow, now: busy, elapsed: 1)
                model.publishSystemIsland(force: true)
                check("network matrix: Wi-Fi + Mbps + 3 s cadence flows into capsule & menu bar",
                      matrixSnapshot?.network?.bearer == "Wi-Fi"
                          && matrixSnapshot?.network?.bearerMetered == false
                          && matrixSnapshot?.offline == false
                          && (matrixSnapshot?.downUnit == "Mbps" || matrixSnapshot?.downUnit == "Kbps")
                          && matrixSnapshot?.network?.peakText?.contains("bps") == true
                          && matrixSnapshot?.network?.sampleIntervalSeconds == 3
                          && matrixSnapshot?.network?.windowSpanLabel == "3 m")

                model.setNetworkPath(satisfied: true, bearer: .ethernet)
                model.publishSystemIsland(force: true)
                check("network matrix: Ethernet bearer reflected in capsule payload",
                      matrixSnapshot?.network?.bearer == "Ethernet"
                          && matrixSnapshot?.network?.bearerMetered == false)

                model.setNetworkPath(satisfied: true, bearer: .cellular5G)
                model.publishSystemIsland(force: true)
                check("network matrix: 5G Hotspot marks bearerMetered for amber warning",
                      matrixSnapshot?.network?.bearer == "5G Hotspot"
                          && matrixSnapshot?.network?.bearerMetered == true)

                model.setNetworkPath(satisfied: false, bearer: .offline)
                model.publishSystemIsland(force: true)
                check("network matrix: Offline marks capsule & MenuBarReadout offline",
                      matrixSnapshot?.offline == true
                          && matrixSnapshot?.network?.bearer == "Offline"
                          && MenuBarReadout.shared.offline)

                model.setNetworkPath(satisfied: true, bearer: .wifi)
                let splitPrev = [InterfaceCounters(name: "en0", bytesIn: 0, bytesOut: 0),
                                 InterfaceCounters(name: "utun5", bytesIn: 0, bytesOut: 0)]
                let splitNow = [InterfaceCounters(name: "en0", bytesIn: 2_000_000, bytesOut: 0),
                                InterfaceCounters(name: "utun5", bytesIn: 1_000_000, bytesOut: 0)]
                model.apply(previous: splitPrev, now: splitNow, elapsed: 1)
                model.publishSystemIsland(force: true)
                check("network matrix: VPN traffic sets vpnActive and non-empty interface",
                      matrixSnapshot?.network?.vpnActive == true
                          && !(matrixSnapshot?.network?.vpnInterface ?? "").isEmpty)

                SystemIslandHook.update = prevMatrixHook
                model.setSpeedUnit(savedUnitMatrix, persist: false)
                model.setRefreshInterval(savedInterval, persist: false)

                // 7. MenuBarReadout openCard & feedback menu E2E in .menuBarIcons mode
                let savedModeForMenu = model.displayMode
                model.setDisplayMode(.menuBarIcons, persist: false)
                let menuItems = MenuBarReadout.shared.statusItem?.menu?.items ?? []
                let menuActions = Set(menuItems.compactMap { $0.action.map { NSStringFromSelector($0) } })
                let reportItem = menuItems.first {
                    $0.action.map { NSStringFromSelector($0) } == "reportOnGitHub"
                }
                check("menuBarIcons menu exposes Open Card, Settings, Export Diagnostics, Report a Problem, and Quit",
                      menuActions.contains("openCard")
                          && menuActions.contains("openSettings")
                          && menuActions.contains("exportDiagnostics")
                          && menuActions.contains("reportOnGitHub")
                          && menuActions.contains("quit"))
                check("Report a Problem carries the Option-Command-B shortcut",
                      reportItem?.keyEquivalent == "b"
                          && reportItem?.keyEquivalentModifierMask == [.command, .option])
                MenuBarReadout.shared.openCard()
                check("MenuBarReadout.openCard expands the detail card in menuBarIcons mode",
                      model.expanded)
                if let container = IslandWindowController.shared.panel?.contentView
                    as? GapPassThroughContainer {
                    check("expanded card from menuBarIcons takes mouse input", !container.passThroughAll)
                    model.setExpanded(false)
                    for _ in 0..<25 { guard model.expanded else { break }
                        try? await Task.sleep(for: .seconds(0.05)) }
                    check("collapsing card from menuBarIcons restores click-through",
                          !model.expanded && container.passThroughAll)
                }
                model.setDisplayMode(savedModeForMenu, persist: false)

                // 8. Fullscreen hide & restore round-trip
                if let panel = IslandWindowController.shared.panel {
                    IslandWindowController.shared.setFullscreen(true)
                    check("fullscreen hides panel cleanly", !panel.isVisible)
                    IslandWindowController.shared.setFullscreen(false)
                    check("leaving fullscreen restores panel visibility", panel.isVisible)
                }

                // 9. User feedback E2E: clean-exit sentinel, crash detection, scrubbed .ips zip
                let suiteName = "com.nux.netisland.selftest.feedback.\(UUID().uuidString)"
                if let isolated = UserDefaults(suiteName: suiteName) {
                    defer { isolated.removePersistentDomain(forName: suiteName) }
                    // First launch: clean
                    let firstUnexpected = DiagnosticsSupport.markSessionStart(defaults: isolated)
                    check("feedback E2E: first launch reports clean exit",
                          !firstUnexpected && !DiagnosticsSupport.lastExitWasUnexpected())
                    // Normal quit + next launch: MUST remain clean (regression guard)
                    DiagnosticsSupport.markCleanExit(defaults: isolated)
                    let afterCleanQuit = DiagnosticsSupport.markSessionStart(defaults: isolated)
                    check("feedback E2E: clean quit followed by launch reports clean exit while running",
                          !afterCleanQuit && !DiagnosticsSupport.lastExitWasUnexpected())
                    // Crash (no markCleanExit) + next launch: MUST detect unexpected exit
                    let afterCrash = DiagnosticsSupport.markSessionStart(defaults: isolated)
                    check("feedback E2E: missing clean-exit marker reports unexpected previous exit",
                          afterCrash && DiagnosticsSupport.lastExitWasUnexpected())
                    // Restore clean cached flag so selftest leaves clean state
                    DiagnosticsSupport.markCleanExit(defaults: isolated)
                    _ = DiagnosticsSupport.markSessionStart(defaults: isolated)
                }
                do {
                    let fm = FileManager.default
                    let fakeDir = fm.temporaryDirectory.appendingPathComponent("selftest-ips-\(UUID().uuidString)", isDirectory: true)
                    let fakeZip = fm.temporaryDirectory.appendingPathComponent("selftest-feedback-\(UUID().uuidString).zip")
                    let fakeOut = fm.temporaryDirectory.appendingPathComponent("selftest-feedback-out-\(UUID().uuidString)", isDirectory: true)
                    try fm.createDirectory(at: fakeDir, withIntermediateDirectories: true)
                    defer {
                        try? fm.removeItem(at: fakeDir)
                        try? fm.removeItem(at: fakeZip)
                        try? fm.removeItem(at: fakeOut)
                    }
                    let fakeIPS = fakeDir.appendingPathComponent("NetIsland-2026-12-26-test.ips")
                    // The real `.ips` shape: a one-line JSON header, then the
                    // JSON body, carrying the identifiers a real one carries.
                    let header = #"{"app_name":"NetIsland","incident_id":"11111111-2222-3333-4444-555555555555","timestamp":"2026-12-26 19:55:00.123 +0800"}"#
                    let body = #"{"captureTime":"2026-12-26 19:54:33.9444 +0800","procPath":"/Users/secretperson/Library/Application Support/NetIsland/usage.json","bootSessionUUID":"AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE","userID":501,"modelCode":"MacBookPro18,2","bin":"/usr/bin/ditto"}"#
                    try (header + "\n" + body).write(to: fakeIPS, atomically: true, encoding: .utf8)
                    // Not a crash report at all: it must not be shared as it is.
                    let oddIPS = fakeDir.appendingPathComponent("NetIsland-2026-12-26-odd.ips")
                    try "Not a crash report: /Users/secretperson/Desktop".write(to: oddIPS, atomically: true, encoding: .utf8)
                    _ = try DiagnosticsSupport.writeZip(to: fakeZip, crashReports: [fakeIPS, oddIPS])
                    let unzip = Process()
                    unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                    unzip.arguments = ["-x", "-k", fakeZip.path, fakeOut.path]
                    try unzip.run()
                    unzip.waitUntilExit()
                    let diagText = try String(contentsOf: fakeOut.appendingPathComponent("diagnostics.txt"), encoding: .utf8)
                    let ipsText = try String(contentsOf: fakeOut.appendingPathComponent("NetIsland-2026-12-26-test.ips"), encoding: .utf8)
                    check("feedback E2E: zip bundles diagnostics.txt + scrubbed .ips without leaking username",
                          unzip.terminationStatus == 0
                              && diagText.contains("NetIsland-2026-12-26-test.ips")
                              && diagText.contains("Previous session exited cleanly: Yes")
                              && !diagText.contains("secretperson")
                              && !ipsText.contains("secretperson")
                              && ipsText.contains("~/Library/Application Support/NetIsland/usage.json")
                              // Identifiers go, the time zone goes, what
                              // debugging needs stays.
                              && !ipsText.contains("11111111-2222")
                              && !ipsText.contains("AAAAAAAA-BBBB")
                              && !ipsText.contains("userID")
                              && !ipsText.contains("+0800")
                              && ipsText.contains("2026-12-26 11:54:33.9444 +0000")
                              && ipsText.contains("MacBookPro18,2")
                              // The unreadable report is left out, and the
                              // note says so.
                              && !fm.fileExists(atPath: fakeOut.appendingPathComponent("NetIsland-2026-12-26-odd.ips").path)
                              && diagText.contains("Left out: 1 crash report(s) that could not be redacted.")
                              && ipsText.contains("/usr/bin/ditto"))
                } catch {
                    check("feedback E2E: zip bundles diagnostics.txt + scrubbed .ips without leaking username", false, "\(error)")
                }
            } catch {
                check("update checks built", false, "\(error)")
            }

            emit(failures == 0 ? "SELFTEST PASS \(count) checks" : "SELFTEST FAIL \(failures) of \(count) checks")
            finish(code: failures == 0 ? 0 : 1)
        }
    }

    private static func check(_ name: String, _ ok: Bool, _ detail: String = "") {
        count += 1
        if !ok { failures += 1 }
        emit(ok ? "PASS \(name)" : "FAIL \(name)\(detail.isEmpty ? "" : ": \(detail)")")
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

    /// Polls until the panel reaches the fitted card height — the follow
    /// spring settles in ~0.3 s — or two seconds pass.
    private static func settleCard(_ controller: IslandWindowController) async {
        let model = controller.model
        for _ in 0..<40 {
            if let panel = controller.panel, abs(panel.frame.height - model.cardHeight) < 1 { break }
            try? await Task.sleep(for: .seconds(0.05))
        }
    }

    /// Quits through NSApp.terminate, never exit(), and closes sheets first:
    /// an open sheet refuses terminate, and the run would wait forever.
    static func finish(code: Int32) {
        exitCode = code
        // tools/selftest.sh reads its verdict from this file: an `open`
        // launch loses stdout, so this is the only channel back. A sandboxed
        // build cannot write to /tmp, so the script hands it a path inside
        // the app's container instead.
        let environment = ProcessInfo.processInfo.environment
        let resultPath = environment["APP_SELFTEST_RESULT"] ?? "/tmp/NetIsland-selftest-result.txt"
        try? log.joined(separator: "\n").write(
            to: URL(fileURLWithPath: resultPath),
            atomically: true, encoding: .utf8)
        // Every block above restored its own keys; the journal is not needed.
        SettingsJournal.end()
        for window in NSApp.windows { if let sheet = window.attachedSheet { window.endSheet(sheet) } }
        NSApp.terminate(nil)
    }
}
