import CryptoKit
import Foundation

/// Installs a verified offer: download, pin the bytes to the signed SHA-256,
/// unpack beside the running app (same volume → atomic rename), re-check the
/// bundle identity and code signature, then swap. Never touches a shell —
/// every tool runs through Process with an argument array.
public enum UpdateInstaller {
    /// Downloads the offer's zip and pins it to the manifest's SHA-256.
    /// file:// URLs are accepted so tests can drive the pipeline offline.
    public static func download(_ offer: UpdateOffer) async throws -> URL {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 600
        let session = URLSession(configuration: configuration)
        let (location, response) = try await session.download(from: offer.zipURL)
        if offer.zipURL.scheme != "file" {
            guard response.url?.scheme == "https" else { throw UpdateError.insecureRelease }
            if let http = response as? HTTPURLResponse, http.expectedContentLength > 0 {
                try throwIfOverLimit(Int(http.expectedContentLength), limit: NetworkByteLimit.updateArchive)
            }
        }
        let zip = FileManager.default.temporaryDirectory
            .appendingPathComponent("NetIsland-update-\(UUID().uuidString).zip")
        do {
            try? FileManager.default.removeItem(at: zip)
            try FileManager.default.moveItem(at: location, to: zip)
            if offer.zipURL.scheme != "file" {
                let bytes = try zip.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                try throwIfOverLimit(bytes, limit: NetworkByteLimit.updateArchive)
            }
            let hash = try sha256Hex(of: zip)
            guard hash == offer.sha256.lowercased() else { throw UpdateError.hashMismatch }
            return zip
        } catch {
            try? FileManager.default.removeItem(at: zip)
            throw error
        }
    }

    /// Unpacks the zip into `destination` (which must not exist yet) and
    /// validates the result: exactly one NetIsland.app, the expected bundle
    /// ID, a valid code signature. Returns the staged app URL.
    public static func stage(zip: URL, destination: URL, expectedBundleID: String,
                             verifyCodeSignature: Bool = true) throws -> URL {
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: false)
        do {
            try run("/usr/bin/ditto", ["-x", "-k", zip.path, destination.path])
            let entries = try FileManager.default.contentsOfDirectory(
                at: destination, includingPropertiesForKeys: [.isDirectoryKey])
            guard entries.count == 1,
                  entries[0].lastPathComponent == "NetIsland.app",
                  (try? entries[0].resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true else {
                throw UpdateError.appNotFound
            }
            let app = entries[0]
            // The zip is hash-pinned and signed, so this can only trip on a
            // corrupt archive; still, never promote a path that escaped the
            // staging directory through a symlink.
            // The trailing "/" matters: a bare hasPrefix would also accept a
            // SIBLING like "stage-evil", which shares the string prefix but
            // is outside the staging directory.
            guard app.resolvingSymlinksInPath().path
                .hasPrefix(destination.resolvingSymlinksInPath().path + "/") else {
                throw UpdateError.appNotFound
            }
            guard Bundle(url: app)?.bundleIdentifier == expectedBundleID else {
                throw UpdateError.bundleIDMismatch
            }
            if verifyCodeSignature {
                try run("/usr/bin/codesign", ["--verify", "--strict", app.path])
            }
            return app
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
    }

    /// The full sequence. Returns the installed (replaced) app URL, ready to
    /// relaunch. `runningBundle`/`bundleID` default to this app; tests
    /// inject a fixture.
    public static func install(_ offer: UpdateOffer,
                               runningBundle: URL = Bundle.main.bundleURL,
                               bundleID: String = Bundle.main.bundleIdentifier ?? "",
                               teamIdentifier: @Sendable (URL) -> String? = UpdateInstaller.teamIdentifier(of:),
                               assessGatekeeper: @Sendable (URL) throws -> Void = UpdateInstaller.assessGatekeeper)
        async throws -> URL {
        guard runningBundle.pathExtension == "app" else { throw UpdateError.notAppBundle }
        // A quarantined copy launched from Downloads runs App Translocated
        // from an ephemeral mount; swapping THAT would leave the real
        // install untouched. Refuse with a clear fix.
        guard !runningBundle.path.contains("/AppTranslocation/") else { throw UpdateError.translocated }
        let zip = try await download(offer)
        defer { try? FileManager.default.removeItem(at: zip) }
        // Stage beside the target: replaceItemAt is a same-volume rename,
        // the only atomic move APFS gives us.
        let home = runningBundle.deletingLastPathComponent()
        let staging = home.appendingPathComponent(".NetIsland-update-\(UUID().uuidString)", isDirectory: true)
        // Success or failure, no litter in ~/Applications: after a successful
        // swap the app has moved out and the staging directory is empty.
        defer { try? FileManager.default.removeItem(at: staging) }
        let staged = try stage(zip: zip, destination: staging, expectedBundleID: bundleID)
        // The bundle in the zip must be the version the signed manifest
        // promised — catches a mis-built archive before it replaces anything.
        guard let stagedBundle = Bundle(url: staged),
              (stagedBundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) == offer.version,
              (stagedBundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String).flatMap(Int.init) == offer.build else {
            throw UpdateError.versionMismatch
        }
        // A leaked release key must not be enough to install another
        // developer's build: once this copy carries a Team Identifier, the
        // update has to carry the same one. `stage` already verified the
        // update's signature, so "no team" there is a real answer, not an
        // unreadable one.
        guard sameDeveloper(running: teamIdentifier(runningBundle), staged: teamIdentifier(staged)) else {
            throw UpdateError.differentDeveloper
        }
        // Production Developer ID builds are notarized; ad-hoc/local copies
        // have no team to enforce against and skip this check.
        if teamIdentifier(runningBundle) != nil {
            try assessGatekeeper(staged)
        }
        do {
            guard let replaced = try FileManager.default.replaceItemAt(runningBundle, withItemAt: staged) else {
                throw UpdateError.replaceFailed
            }
            return replaced
        } catch {
            throw UpdateError.replaceFailed
        }
    }

    /// Whether an update may replace the running copy. A copy signed without
    /// a team (ad-hoc, a local development identity, or not a signed bundle
    /// at all) has nothing to compare against and accepts any team; a copy
    /// with a team accepts only its own.
    public static func sameDeveloper(running: String?, staged: String?) -> Bool {
        running == nil || running == staged
    }

    /// The code-signing team of a bundle (`codesign -dv`), or nil when it has
    /// none: an ad-hoc or self-signed bundle, or a path that is not a signed
    /// bundle.
    public static func teamIdentifier(of bundle: URL) -> String? {
        guard let output = try? capture("/usr/bin/codesign", ["-dv", "--verbose=2", bundle.path]) else {
            return nil
        }
        guard let line = output.split(separator: "\n").first(where: { $0.hasPrefix("TeamIdentifier=") }) else {
            return nil
        }
        let team = line.dropFirst("TeamIdentifier=".count).trimmingCharacters(in: .whitespaces)
        return (team.isEmpty || team == "not set") ? nil : team
    }

    /// Gatekeeper assessment for a staged app (`spctl -a -t execute`).
    public static func assessGatekeeper(_ app: URL) throws {
        do {
            try run("/usr/sbin/spctl", ["-a", "-t", "execute", app.path])
        } catch let error as UpdateError {
            if case .toolFailed(tool: "spctl", _) = error { throw UpdateError.notNotarized }
            throw error
        }
    }

    /// Runs a tool with an argument array — never a shell.
    private static func run(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw UpdateError.toolFailed(tool: (tool as NSString).lastPathComponent,
                                         status: process.terminationStatus)
        }
    }

    /// Runs a tool with an argument array and returns what it wrote to its
    /// error stream (`codesign -d` reports there). Non-zero exit throws.
    private static func capture(_ tool: String, _ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        let errPipe = Pipe()
        process.standardError = errPipe
        try process.run()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw UpdateError.toolFailed(tool: (tool as NSString).lastPathComponent,
                                         status: process.terminationStatus)
        }
        return String(decoding: errData, as: UTF8.self)
    }

    /// Streaming SHA-256 so the app zip never double-loads memory.
    public static func sha256Hex(of file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
