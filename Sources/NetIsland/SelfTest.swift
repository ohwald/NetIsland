import AppKit
import CryptoKit
import NetIslandKit
#if canImport(ActivityKit)
// Overlay-gated by build.sh (27.2 SDKs lack Mac ActivityKit types).
import ActivityKit
#endif

/// Self-test for agents: exercises the app's real functions, prints PASS or
/// FAIL per check, and quits with exit code 0 or 1.
///   tools/selftest.sh                     (recommended: a copy with a
///                                         Settings domain of its own, so the
///                                         run cannot touch the NetIsland in
///                                         the menu bar)
///   <build>/NetIsland.app --args --selftest   the direct way, on the app's
///                                         own Settings domain
/// Add a check for every story with logic.
///
/// The run never asks the system for a capsule — a self-test's would sit in
/// the menu bar beside the person's own — so what it proves about the
/// capsule is what crosses the seam, not what the system draws.
@MainActor
enum SelfTest {
    static var requested: Bool { CommandLine.arguments.contains("--selftest") }
    /// Read by AppDelegate.applicationWillTerminate.
    static var exitCode: Int32 = 0
    private static var failures = 0
    private static var count = 0
    /// How many times the run asked for a capsule. Must stay zero.
    private static var capsuleRequests = 0
    static func noteCapsuleRequest() { capsuleRequests += 1 }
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
        "publicIPEnabled", "publicIPEndpoint",
        "totalsBaselineIn", "totalsBaselineOut", "totalsResetDate",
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
            let model = IslandModel.shared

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

            // Smoke step: the real 1 Hz sampler and NWPathMonitor's
            // background-queue -> main-actor hop run together. Let them
            // tick a few times and assert the sampler is still advancing —
            // the only check that catches a Swift 6 dispatch_assert_queue
            // trap on a background queue.
            let smokeTick = model.sampleTick
            try? await Task.sleep(for: .seconds(2.6))
            check("background smoke: sampler and path monitor keep running",
                  model.isReady && model.sampleTick > smokeTick,
                  "samples=\(smokeTick)->\(model.sampleTick)")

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

            // The model reaches ready after two samples.
            model.sample()
            try? await Task.sleep(for: .seconds(1.1))
            model.sample()
            check("model is ready after two samples", model.isReady)

            // Everything below is deterministic: freeze the sampler.
            model.stop()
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

            // Row cap: many moving interfaces still show at most eight rows,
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

            // Copy writes exactly the DISPLAYED IP to the pasteboard.
            let displayedIP = model.ipText(for: model.interfaces.first?.name ?? "en0")
                ?? "203.0.113.9"
            model.copy(displayedIP)
            check("copy writes the displayed IP to the pasteboard",
                  NSPasteboard.general.string(forType: .string) == displayedIP
                  && model.copied == displayedIP)

            // A pause (fullscreen, sleep) must not become a speed divided by
            // the gap: the first sample after it only re-seeds the baseline.
            model.apply(previous: idleNow, now: busy, elapsed: 1)
            let speedBeforePause = model.download
            model.noteSampleGap()
            model.sample()
            check("the first sample after a pause re-seeds instead of publishing a rate",
                  model.download == speedBeforePause,
                  "before=\(speedBeforePause) after=\(model.download)")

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

            // The format acceptance table.
            check("0 formats as 0.0 KB/s", SpeedFormat.format(0) == ("0.0", "KB/s"))
            check("1 MB/s formats as 1.0 MB/s", SpeedFormat.format(1_000_000) == ("1.0", "MB/s"))
            check("18.4 MB/s formats", SpeedFormat.format(18_400_000) == ("18.4", "MB/s"))
            check("500 B/s lands in KB/s", SpeedFormat.format(500) == ("0.5", "KB/s"))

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

            // The capsule is the only surface without a menu of its own, so
            // Settings must be reachable through a URL — from its panel's
            // footer, and from opening the app again in Finder or Spotlight.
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
            let clipboardBefore = NSPasteboard.general.string(forType: .string)
            check("capsule copy URL without the token copies nothing",
                  !model.handle(URL(string: "netisland://copy/en0")!)
                      && model.copied == beforeUnknown
                      && NSPasteboard.general.string(forType: .string) == clipboardBefore)
            // Recognized, but the app has no address for that row: the
            // clipboard keeps what was on it.
            check("capsule copy URL for a row without an address copies nothing",
                  model.handle(URL(string: "netisland://copy/no-such-row?k=\(token)")!)
                      && model.copied == beforeUnknown
                      && NSPasteboard.general.string(forType: .string) == clipboardBefore)
            model.onQuitRequested = savedQuitHandler

            // The seam dedupes unchanged payloads. (SelfTest injects its own
            // hook closure; the real one is a no-op in this run.)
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
            check("capsule update is change-only",
                  seamCalls == afterFirst, "calls \(afterFirst)->\(seamCalls)")
            model.apply(previous: idleNow, now: busy, elapsed: 1)
            check("changed speeds cross the seam", seamCalls > afterFirst)
            check("capsule snapshot carries the expanded payload",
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
            check("capsule splits units per direction (18.6 MB/s + 3.1 KB/s)",
                  lastSnapshot?.down == "18.6" && lastSnapshot?.downUnit == "MB/s"
                      && lastSnapshot?.up == "3.1" && lastSnapshot?.upUnit == "KB/s",
                  "down=\(lastSnapshot?.down ?? "") \(lastSnapshot?.downUnit ?? "") up=\(lastSnapshot?.up ?? "") \(lastSnapshot?.upUnit ?? "")")
            check("capsule minimal carries live dominant speed",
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
            // capacity), so the capsule panel's graph finds every sample by
            // its age and a sample keeps its neighbours between pushes.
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

            let startLens = model.liveActivityLens
            if model.networkDiagnosticsAvailable {
                model.cycleIslandLens()
                check("capsule lens cycles through breakdown views",
                      model.liveActivityLens != startLens && lastSnapshot?.network?.lens == model.liveActivityLens.rawValue)
                model.setIslandLens(2)
                check("capsule lens supports direct tab selection",
                      model.liveActivityLens.rawValue == 2 && lastSnapshot?.network?.lens == 2)
                model.setIslandLens(startLens.rawValue)
            } else {
                model.setIslandLens(2)
                model.cycleIslandLens()
                check("capsule lens pinned to Route/Geo when diagnostics are off",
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
            // The same request through the capsule's URL path.
            let beforeUnsolicitedURL = model.totalsIn
            model.handle(URL(string: "netisland://reset/confirm")!)
            check("unsolicited reset URL is ignored without prompt",
                  model.totalsIn == beforeUnsolicitedURL)

            // Capsule notices: the wiring. The rules are table-tested in Kit
            // (CapsuleNoticeTests); here a hint must reach the capsule the
            // moment the rules produce one, leave after its hold, and never
            // outstay offline or a pause.
            let savedNoticeConfig = model.noticeConfig
            model.setNoticeConfig(CapsuleNoticeConfig(), persist: false)
            check("capsule notices default on for a recovery and a network change, off for a VPN drop and a Wi-Fi name",
                  model.noticeConfig.recovered && model.noticeConfig.bearerChanged
                      && !model.noticeConfig.vpnDropped && !model.noticeConfig.wifiRenamed)
            model.rebaselineCapsuleNotices()
            model.setNetworkPath(satisfied: true, bearer: .wifi)
            model.apply(previous: idleNow, now: busy, elapsed: 1)
            check("a baseline sample announces nothing",
                  model.capsuleNotice == nil && lastSnapshot?.notice == nil,
                  String(describing: lastSnapshot?.notice))
            model.setNetworkPath(satisfied: true, bearer: .ethernet)
            check("a network change reaches the capsule at once, as its name",
                  model.capsuleNotice == .bearerChanged(.ethernet)
                      && lastSnapshot?.notice?.kind == "bearer"
                      && lastSnapshot?.notice?.word == String(localized: "Ethernet")
                      && lastSnapshot?.notice?.warning == false,
                  String(describing: lastSnapshot?.notice))
            model.setNetworkPath(satisfied: false, bearer: .offline)
            check("going offline takes the hint off: offline is the capsule's state, not a hint",
                  model.capsuleNotice == nil && lastSnapshot?.notice == nil && lastSnapshot?.offline == true)
            model.rebaselineCapsuleNotices()
            model.apply(previous: idleNow, now: idleNow, elapsed: 1)
            model.setNetworkPath(satisfied: true, bearer: .wifi)
            check("coming back on the same network is a recovery",
                  model.capsuleNotice == .recovered && lastSnapshot?.notice?.kind == "recovered",
                  String(describing: lastSnapshot?.notice))
            var hintGone = false
            for _ in 0..<100 {
                if model.capsuleNotice == nil { hintGone = true; break }
                try? await Task.sleep(for: .milliseconds(100))
            }
            check("the hint leaves after its hold, and the capsule is told",
                  hintGone && lastSnapshot?.notice == nil)

            // A VPN: two samples with the tunnel arm it; then the tunnel
            // leaves the interface list. Silent while its notice is off.
            model.rebaselineCapsuleNotices()
            model.apply(previous: idleNow, now: vpn, elapsed: 1)
            model.apply(previous: vpn, now: tunnel, elapsed: 1)
            model.apply(previous: tunnel, now: busy, elapsed: 1)
            check("a VPN drop is silent while its notice is off", model.capsuleNotice == nil)
            model.setNoticeConfig(
                CapsuleNoticeConfig(recovered: false, bearerChanged: false, vpnDropped: true), persist: false)
            model.rebaselineCapsuleNotices()
            model.apply(previous: idleNow, now: vpn, elapsed: 1)
            model.apply(previous: vpn, now: tunnel, elapsed: 1)
            check("a VPN that goes idle but stays connected is not a drop", model.capsuleNotice == nil)
            model.apply(previous: tunnel, now: busy, elapsed: 1)
            check("a dropped VPN reaches the capsule when its notice is on, as a warning",
                  model.capsuleNotice == .vpnDropped && lastSnapshot?.notice?.kind == "vpn"
                      && lastSnapshot?.notice?.word == String(localized: "VPN Dropped")
                      && lastSnapshot?.notice?.warning == true,
                  String(describing: lastSnapshot?.notice))
            model.noteSampleGap()
            check("a pause takes the hint off and forgets what the capsule knew",
                  model.capsuleNotice == nil && lastSnapshot?.notice == nil)
            model.setNoticeConfig(savedNoticeConfig, persist: false)
            check("SF Symbols the capsule shows exist",
                  ["exclamationmark.triangle.fill", "checkmark", "arrow.left.arrow.right", "wifi",
                   "arrow.clockwise", "doc.on.doc", "gearshape", "power", "globe", "network", "personalhotspot"].allSatisfy {
                      NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil })

            // The panel's content rides in the same payload as the speeds.
            model.apply(previous: idleNow, now: busy, elapsed: 1)
            let expectedRowSpeed = SpeedFormat.format(18_000_000, unit: model.speedUnit).value + " "
                + SpeedFormat.format(18_000_000, unit: model.speedUnit).unit
            if let panel = lastSnapshot?.panel, let row = panel.interfaces.first {
                check("capsule payload carries the panel: a row per interface still present, with its address",
                      panel.interfaces.count == 1 && row.name == "en0"
                          && row.kind == model.typeLabel(for: InterfaceSpeed(name: "en0", bytesInPerSecond: 0, bytesOutPerSecond: 0))
                          && row.down == expectedRowSpeed
                          && row.address == en0Address
                          && panel.addresses?.ipv4 == en0Address
                          && panel.token == token
                          && panel.usage?.bars?.isEmpty == false
                          && panel.metered == false,
                      "rows=\(panel.interfaces.count) down=\(row.down ?? "nil") address=\(row.address ?? "nil")")
            } else {
                check("capsule payload carries the panel: a row per interface still present, with its address",
                      false, "panel=\(String(describing: lastSnapshot?.panel))")
            }
            check("the payload carries the speed theme's direction colours",
                  lastSnapshot?.network?.downHex == ThemeStore.shared.speedTheme.down.dark
                      && lastSnapshot?.network?.upHex == ThemeStore.shared.speedTheme.up.dark)
            // No tab is a dead end: the panel offers the breakdown tabs only
            // while the nettop sampler can fill them (never in a store build).
            check("the panel offers the breakdown tabs only while the sampler can fill them",
                  lastSnapshot?.network?.breakdownsAvailable == model.networkDiagnosticsAvailable
                      && lastSnapshot?.network?.offersBreakdownTabs == model.networkDiagnosticsAvailable,
                  "available=\(model.networkDiagnosticsAvailable) payload=\(String(describing: lastSnapshot?.network?.breakdownsAvailable))")
            // The automation copy has no Location grant, so it can read no
            // Wi-Fi name: the link chip names the bearer alone.
            check("the link chip names the network's kind, and no name the app may not read",
                  lastSnapshot?.panel?.link == String(localized: String.LocalizationValue(model.bearer.rawValue))
                      && lastSnapshot?.panel?.wifiDetail == nil,
                  "link=\(lastSnapshot?.panel?.link ?? "nil")")
            check("every payload stays inside the capsule's budget",
                  lastSnapshot?.fitsBudget == true, "bytes=\(lastSnapshot?.encodedByteCount ?? -1)")
            model.handle(CapsuleAction.copyAddress("ipv4").url(token: token))
            check("a copy from the panel's address row reaches the capsule, and that row reads Copied",
                  lastSnapshot?.panel?.copied == "ipv4")
            // A capsule just asked for starts out empty: the driver has the
            // app push what is on screen again, changed or not.
            var repushed = 0
            SystemIslandHook.update = { _, _ in repushed += 1 }
            model.refreshSystemIsland()
            check("a renewed capsule gets the content on screen pushed again, without a new sample and without asking for a capsule",
                  repushed == 1 && capsuleRequests == 0, "pushes=\(repushed)")
            model.showCapsuleAgain()
            check("asking to show the capsule again never reports one hidden when no capsule was",
                  !model.capsuleHidden)
            // Settings shows its capsule section only on the driver's word.
            model.noteCapsuleHidden(true)
            model.noteLiveActivitiesAllowed(false)
            check("Settings can be told the capsule is hidden and Live Activities are off",
                  model.capsuleHidden && !model.liveActivitiesAllowed)
            model.noteCapsuleHidden(false)
            model.noteLiveActivitiesAllowed(true)
            check("and told everything is back to normal", !model.capsuleHidden && model.liveActivitiesAllowed)
            // The screen unlocked or the display came on after a sleep:
            // macOS refuses a capsule asked for while the Mac slept, so one
            // still owed is asked for again at once — unless the person hid
            // it, or macOS has Live Activities off for the app.
            var askedAgain = 0
            let savedRetryNow = SystemIslandHook.retryNow
            SystemIslandHook.retryNow = { askedAgain += 1 }
            model.notePersonReturned()
            check("unlocking the screen asks at once for a capsule the system still owes", askedAgain == 1)
            model.noteCapsuleHidden(true)
            model.notePersonReturned()
            model.noteCapsuleHidden(false)
            model.noteLiveActivitiesAllowed(false)
            model.notePersonReturned()
            check("not for a capsule the person hid, nor with Live Activities off", askedAgain == 1)
            model.noteLiveActivitiesAllowed(true)
            model.notePersonReturned()
            check("and again once Live Activities are back on", askedAgain == 2 && !model.capsuleHidden)
            SystemIslandHook.retryNow = savedRetryNow

            SystemIslandHook.update = savedUpdate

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

                // 3. Opt-in defaults: notifications stay off, and this run
                // never touches the notification system.
                check("notifications default off and selftest never touches UNUserNotificationCenter",
                      !LocalNotifier.canUseNotificationCenter)

                // 4. The capsule's code is in this build, and the run never
                // asked the system for one.
                #if ACTIVITYKIT_OVERLAY
                check("27.3+ overlay build installs SystemIslandHook",
                      SystemIslandHook.isInstalled)
                #endif
                check("self-test never asks for a capsule", capsuleRequests == 0,
                      "requests=\(capsuleRequests)")
                #if ACTIVITYKIT_OVERLAY
                // Not a check: the system's answer, for the log. It says
                // whether a capsule can appear at all on this Mac.
                if #available(macOS 27.3, *) {
                    emit("ActivityKit areActivitiesEnabled = \(ActivityAuthorizationInfo().areActivitiesEnabled)")
                    emit("App plist NSSupportsLiveActivities = " +
                        "\(Bundle.main.object(forInfoDictionaryKey: "NSSupportsLiveActivities") ?? "nil")")
                }
                #endif

                // 5. Network display matrix across bearers, VPN states, Mbps, and cadence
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
                check("network matrix: Wi-Fi + Mbps + 3 s cadence flows into the capsule",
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
                check("network matrix: Offline marks the capsule offline",
                      matrixSnapshot?.offline == true
                          && matrixSnapshot?.network?.bearer == "Offline")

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

                // 6. User feedback E2E: clean-exit sentinel, crash detection, scrubbed .ips zip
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
                    // A second instance must not treat the running copy's
                    // in-flight sentinel as a crash, and must not mark that
                    // copy clean when the second instance quits.
                    DiagnosticsSupport.markCleanExit(defaults: isolated)
                    _ = DiagnosticsSupport.markSessionStart(defaults: isolated)
                    let secondInstance = DiagnosticsSupport.markSessionStart(
                        defaults: isolated, otherInstanceRunning: true)
                    check("feedback E2E: a second instance does not report an unexpected exit",
                          !secondInstance && !DiagnosticsSupport.lastExitWasUnexpected())
                    DiagnosticsSupport.markCleanExit(defaults: isolated, otherInstanceRunning: true)
                    check("feedback E2E: a second instance quitting leaves the running copy marked dirty",
                          isolated.object(forKey: "sessionCleanExit") != nil
                              && !isolated.bool(forKey: "sessionCleanExit"))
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
