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
        }
        let zip = FileManager.default.temporaryDirectory
            .appendingPathComponent("NetIsland-update-\(UUID().uuidString).zip")
        do {
            try? FileManager.default.removeItem(at: zip)
            try FileManager.default.moveItem(at: location, to: zip)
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
                               bundleID: String = Bundle.main.bundleIdentifier ?? "") async throws -> URL {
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
        do {
            guard let replaced = try FileManager.default.replaceItemAt(runningBundle, withItemAt: staged) else {
                throw UpdateError.replaceFailed
            }
            return replaced
        } catch {
            throw UpdateError.replaceFailed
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
