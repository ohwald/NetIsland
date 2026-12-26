#if !APP_STORE
import AppKit
import NetIslandKit
import SwiftUI

/// The update flow behind every surface: the Settings section, the menu bar
/// item and app-menu command, and the launch auto-check. Phases:
/// idle → checking → idle (offer / message / error set) → downloading →
/// ready → the app relaunches into `installedURL` and exits.
@MainActor
@Observable
final class UpdateCenter {
    static let shared = UpdateCenter()

    enum Phase: Equatable { case idle, checking, downloading, ready }

    private(set) var phase: Phase = .idle
    private(set) var offer: UpdateOffer?
    /// Set after an up-to-date check: "You're up to date."
    private(set) var message: String?
    private(set) var error: String?
    /// The verified, already-swapped-in bundle; set while phase is .ready.
    private(set) var installedURL: URL?
    /// Repeating daily timer; non-nil once start() armed the auto-check.
    @ObservationIgnored private(set) var dailyTimer: Timer?

    private let checker: UpdateChecker?
    /// Auto-check at most once a day, and again every 24h while running.
    static let autoCheckInterval: TimeInterval = 24 * 60 * 60

    var isConfigured: Bool { checker != nil }

    var currentVersionText: String {
        let version = (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "–"
        if let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String, !build.isEmpty {
            return "\(version) (\(build))"
        }
        return version
    }

    private init() {
        checker = UpdateChecker.configured()
    }

    // MARK: Launch

    /// Snapshot, grid, and self-test runs never touch the network.
    static var checksAllowed: Bool {
        let environment = ProcessInfo.processInfo.environment
        return environment["APP_SNAPSHOT"] == nil
            && environment["APP_GRID"] == nil
            && !CommandLine.arguments.contains("--selftest")
    }

    private var autoCheckEnabled: Bool {
        UserDefaults.standard.object(forKey: "checkForUpdatesAutomatically") == nil
            || UserDefaults.standard.bool(forKey: "checkForUpdatesAutomatically")
    }

    /// A long-lived menu-bar app must not have to relaunch to discover an
    /// update: check at launch, then once every 24h on the main run loop.
    /// Silent: only an available update speaks (through the menu's alert).
    func start() {
        guard Self.checksAllowed, isConfigured, dailyTimer == nil else { return }
        autoCheck()
        let timer = Timer.scheduledTimer(withTimeInterval: Self.autoCheckInterval,
                                         repeats: true) { @Sendable _ in
            Task { @MainActor in UpdateCenter.shared.autoCheck() }
        }
        // A daily background check is never urgent; let the system coalesce it.
        timer.tolerance = 60 * 60
        dailyTimer = timer
    }

    static func autoCheckDue(last: Date?, now: Date = .now) -> Bool {
        guard let last else { return true }
        return now.timeIntervalSince(last) >= autoCheckInterval
    }

    private func autoCheck() {
        // Only an idle app auto-checks: a download in flight or a staged
        // install (.ready) must never be disturbed by the daily timer.
        guard autoCheckEnabled, phase == .idle else { return }
        let last = UserDefaults.standard.object(forKey: "lastUpdateCheck") as? Date
        guard Self.autoCheckDue(last: last) else { return }
        Task {
            // The daily auto-check yields to any work the user started.
            guard phase == .idle else { return }
            guard let offer = try? await check() else { return }
            present(offer)
        }
    }

    // MARK: Check

    /// Shared core for the Settings button, the menu items, and the
    /// auto-check.
    @discardableResult
    func check() async throws -> UpdateOffer? {
        guard let checker else { throw UpdateError.notConfigured }
        // In-flight work owns the state; a staged install (.ready) must never
        // be clobbered by another check — the disk already holds the new
        // version and only the restart remains.
        guard phase == .idle else { return offer }
        // Stamp the attempt, not the success: an offline launch must not
        // re-check on every start.
        UserDefaults.standard.set(Date(), forKey: "lastUpdateCheck")
        phase = .checking
        error = nil
        message = nil
        do {
            let offer = try await checker.check()
            self.offer = offer
            message = offer == nil ? String(localized: "You're up to date.") : nil
            phase = .idle
            return offer
        } catch let caught {
            phase = .idle
            error = caught.localizedDescription
            throw caught
        }
    }

    /// Menu bar item / app-menu path: the Settings window may be closed, so
    /// the outcome speaks through alerts.
    func checkFromMenu() {
        // A staged install's remaining step is the restart, not a re-check.
        if phase == .ready { offerRestart(); return }
        Task {
            // Re-checked inside the task: between the click and this body
            // the auto-check may have started one, and a busy phase must
            // never be misreported as "up to date".
            guard phase == .idle else { return }
            do {
                if let offer = try await check() {
                    present(offer)
                } else {
                    say(String(localized: "You're up to date"),
                        String(localized: "NetIsland \(currentVersionText) is the latest version."))
                }
            } catch let caught {
                say(String(localized: "Update check failed"), caught.localizedDescription)
            }
        }
    }

    // MARK: Install

    func downloadAndInstall() async throws {
        guard let offer, phase == .idle else { return }
        // Set synchronously before the first await: a second click's task
        // sees .downloading and never runs a second swap.
        phase = .downloading
        error = nil
        do {
            installedURL = try await UpdateInstaller.install(offer)
            phase = .ready
        } catch let caught {
            phase = .idle
            error = caught.localizedDescription
            throw caught
        }
    }

    /// Phase .ready: the disk already holds the verified version; this
    /// relaunches the app into it. `open -n` forces a fresh instance — the
    /// old one is still alive for a moment, and a plain launch would only
    /// activate it. Spawn is a Process argument array, never a shell; the
    /// child outlives this process as it terminates.
    func restartToInstall() {
        // Consume the URL: a double click cannot spawn two instances.
        guard let url = installedURL else { return }
        installedURL = nil
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = ["-n", url.path]
        try? process.run()
        NSApp.terminate(nil)
    }

    // MARK: Alerts (the menu-triggered flow)

    private func present(_ offer: UpdateOffer) {
        let alert = NSAlert()
        alert.messageText = String(localized: "NetIsland \(offer.version) is available")
        alert.informativeText = offer.notes ?? String(localized: "Download, verify, and restart to install.")
        alert.addButton(withTitle: String(localized: "Download and Install"))
        alert.addButton(withTitle: String(localized: "Not Now"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Task {
            do {
                try await downloadAndInstall()
                if phase == .ready { offerRestart() }
            } catch let caught {
                say(String(localized: "Update failed"), caught.localizedDescription)
            }
        }
    }

    private func offerRestart() {
        let alert = NSAlert()
        alert.messageText = String(localized: "Restart to install NetIsland \(offer?.version ?? "")?")
        alert.informativeText = String(localized: "The new version is verified and in place. The app relaunches right away.")
        alert.addButton(withTitle: String(localized: "Restart to Install"))
        alert.addButton(withTitle: String(localized: "Later"))
        if alert.runModal() == .alertFirstButtonReturn {
            restartToInstall()
        }
    }

    private func say(_ title: String, _ body: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = body
        alert.runModal()
    }
}
#endif
