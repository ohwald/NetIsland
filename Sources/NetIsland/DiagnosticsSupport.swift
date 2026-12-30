import AppKit
import Foundation
import NetIslandKit
import UniformTypeIdentifiers

/// App-layer glue for user-initiated diagnostics export and feedback.
/// Nothing here sends a network request; export runs only after the user
/// picks a destination in NSSavePanel.
@MainActor
enum DiagnosticsSupport {
    private static let cleanExitKey = "sessionCleanExit"
    /// Cached at `markSessionStart()` before `cleanExitKey` is flipped to
    /// `false` for the running session; otherwise querying `UserDefaults`
    /// while the app is alive would always report an unexpected exit.
    private static var previousSessionUnexpected = false

    /// True when another copy of this bundle is already running. A second
    /// launch would otherwise see the first copy's in-flight `false` sentinel
    /// and report a dirty exit that never happened.
    static func otherInstanceIsRunning(
        bundleIdentifier: String? = Bundle.main.bundleIdentifier
    ) -> Bool {
        guard let bundleIdentifier else { return false }
        let pid = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
            .contains { $0.processIdentifier != pid && !$0.isTerminated }
    }

    /// Records process start and returns whether the previous session ended
    /// without going through normal termination. First launch reports false.
    /// A second instance leaves the running copy's sentinel alone and reports
    /// a clean previous exit.
    @discardableResult
    static func markSessionStart(
        defaults: UserDefaults = .standard,
        otherInstanceRunning: Bool = false
    ) -> Bool {
        if otherInstanceRunning {
            previousSessionUnexpected = false
            return false
        }
        let hadPrevious = defaults.object(forKey: cleanExitKey) != nil
        let unexpected = hadPrevious && !defaults.bool(forKey: cleanExitKey)
        previousSessionUnexpected = unexpected
        defaults.set(false, forKey: cleanExitKey)
        return unexpected
    }

    static func markCleanExit(
        defaults: UserDefaults = .standard,
        otherInstanceRunning: Bool = false
    ) {
        // A second instance quitting must not mark the still-running copy clean.
        guard !otherInstanceRunning else { return }
        defaults.set(true, forKey: cleanExitKey)
    }

    /// Whether the session *before* this launch ended unexpectedly (crash or
    /// force-quit). Always reflects the launch-time snapshot rather than the
    /// in-flight `false` sentinel written by `markSessionStart()`.
    static func lastExitWasUnexpected() -> Bool {
        previousSessionUnexpected
    }

    static func recentCrashReports(limit: Int = 3) -> [URL] {
        guard let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first else {
            return []
        }
        let dir = library.appendingPathComponent("Logs/DiagnosticReports", isDirectory: true)
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.contentModificationDateKey], options: [.skipsHiddenFiles]
        ) else { return [] }
        let ips = urls.filter { $0.lastPathComponent.hasPrefix("NetIsland") && $0.pathExtension == "ips" }
        let sorted = ips.sorted { lhs, rhs in
            let l = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let r = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return l > r
        }
        return Array(sorted.prefix(limit))
    }

    static func currentContext() -> DiagnosticsContext {
        DiagnosticsContext.current(crashFileNames: recentCrashReports().map(\.lastPathComponent),
                                   lastExitUnexpected: lastExitWasUnexpected())
    }

    static func reportOnGitHub() {
        guard let url = currentContext().githubIssueURL() else { return }
        NSWorkspace.shared.open(url)
    }

    /// Shows the standard save panel and writes the zip to the user-chosen
    /// location. Returns the saved URL on success.
    @discardableResult
    static func presentExportPanel() -> URL? {
        let stamp = ISO8601DateFormatter().string(from: Date())
            .replacingOccurrences(of: ":", with: "")
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.zip]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = "NetIsland-Diagnostics-\(stamp).zip"
        let response = panel.runModal()
        guard response == .OK, let url = panel.url else { return nil }
        do {
            return try writeZip(to: url)
        } catch {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = String(localized: "Could not export diagnostics")
            alert.informativeText = error.localizedDescription
            alert.runModal()
            return nil
        }
    }

    /// Writes `diagnostics.txt` plus scrubbed `.ips` files and zips them with
    /// `/usr/bin/ditto` into a staging directory that is always cleaned up.
    /// `crashReports` defaults to `recentCrashReports()`; tests may pass a
    /// synthetic list to verify `.ips` scrubbing end-to-end.
    @discardableResult
    static func writeZip(to destination: URL, crashReports: [URL]? = nil) throws -> URL {
        let fm = FileManager.default
        let staging = fm.temporaryDirectory
            .appendingPathComponent("NetIslandDiagnostics-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: staging) }

        let reports = crashReports ?? recentCrashReports()
        var includedNames: [String] = []
        var leftOut = 0
        for crashURL in reports {
            guard let raw = try? String(contentsOf: crashURL, encoding: .utf8) else { continue }
            // A report this cannot redact is left out, never shared as it is.
            guard let scrubbed = DiagnosticsContext.scrubbedCrashReport(raw) else {
                leftOut += 1
                continue
            }
            let out = staging.appendingPathComponent(crashURL.lastPathComponent)
            try scrubbed.write(to: out, atomically: true, encoding: .utf8)
            includedNames.append(crashURL.lastPathComponent)
        }

        let context = DiagnosticsContext.current(crashFileNames: includedNames,
                                                 lastExitUnexpected: lastExitWasUnexpected())
        var text = context.issueBody() + "\n\nIncluded files: diagnostics.txt"
            + (includedNames.isEmpty ? "" : ", \(includedNames.joined(separator: ", "))") + "\n"
            + (leftOut == 0 ? "" : "Left out: \(leftOut) crash report(s) that could not be redacted.\n")
        #if APP_STORE
        if crashReports == nil && reports.isEmpty {
            // The sandboxed build cannot read DiagnosticReports; say so
            // instead of implying there were no crashes.
            text += "Crash reports: not available to this build (App Sandbox).\n"
        }
        #endif
        try text.write(to: staging.appendingPathComponent("diagnostics.txt"),
                       atomically: true, encoding: .utf8)

        if fm.fileExists(atPath: destination.path) {
            try fm.removeItem(at: destination)
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-c", "-k", "--sequesterRsrc", staging.path, destination.path]
        let errPipe = Pipe()
        process.standardError = errPipe
        try process.run()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let detail = String(data: errData, encoding: .utf8) ?? "status \(process.terminationStatus)"
            throw NSError(domain: "DiagnosticsSupport", code: Int(process.terminationStatus), userInfo: [
                NSLocalizedDescriptionKey: detail.trimmingCharacters(in: .whitespacesAndNewlines),
            ])
        }
        return destination
    }
}
