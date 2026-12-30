import CryptoKit
import Foundation
import Testing
@testable import NetIslandKit

/// The update pipeline's rules: what a signature covers, the strictly-newer
/// version rule, https + host pinning, and a real zip → stage → replace
/// round-trip against /usr/bin/ditto and codesign.
@Suite struct UpdateTests {
    private let privateKey = Curve25519.Signing.PrivateKey()

    /// A manifest signed by the suite's own key (not the release key).
    private func signedManifest(version: String = "1.2.0", build: Int = 202612231010,
                                url: String? = nil) throws -> UpdateManifest {
        let releaseURL = url ?? "https://releases.example.com/NetIsland-\(version).zip"
        var manifest = UpdateManifest(format: UpdateManifest.formatVersion, version: version,
                                      build: build, sha256: String(repeating: "ab", count: 32),
                                      url: releaseURL, notes: "Faster island.", signature: "")
        let payload = Data(manifest.canonicalPayload().utf8)
        manifest.signature = try privateKey.signature(for: payload).base64EncodedString()
        try signNotesIfPresent(&manifest)
        return manifest
    }

    private func signNotesIfPresent(_ manifest: inout UpdateManifest) throws {
        guard let notesPayload = manifest.canonicalNotesPayload() else { return }
        manifest.notesSignature = try privateKey.signature(
            for: Data(notesPayload.utf8)).base64EncodedString()
    }

    private var selfKey: Curve25519.Signing.PublicKey {
        get throws {
            try Curve25519.Signing.PublicKey(rawRepresentation: privateKey.publicKey.rawRepresentation)
        }
    }

    private func decode(_ manifest: UpdateManifest,
                        keys: [Curve25519.Signing.PublicKey]? = nil) throws -> UpdateManifest {
        let data = try JSONEncoder().encode(manifest)
        return try UpdateManifest.decode(data, keys: keys ?? [try selfKey])
    }

    // MARK: Manifest

    @Test func payloadMatchesTheShellSigningFormat() {
        let manifest = UpdateManifest(format: 1, version: "1.2.0", build: 202612231010,
                                      sha256: "AB", url: "https://x/y.zip", notes: nil, signature: "")
        #expect(manifest.canonicalPayload()
            == "netisland-update v1\nversion:1.2.0\nbuild:202612231010\nsha256:AB\nurl:https://x/y.zip")
    }

    @Test func signedManifestVerifies() throws {
        #expect(try decode(signedManifest()).version == "1.2.0")
    }

    @Test func tamperedFieldBreaksTheSignature() throws {
        var manifest = try signedManifest()
        manifest.url = "https://releases.example.com/NetIsland-9.9.9.zip"
        #expect(throws: UpdateManifest.ManifestError.self) { try decode(manifest) }
    }

    @Test func legacyManifestAllowsUnsignedNotes() throws {
        var manifest = try signedManifest()
        manifest.notesSignature = nil
        manifest.notes = "Rewritten display-only notes."
        #expect(try decode(manifest).notes == "Rewritten display-only notes.")
    }

    @Test func signedNotesRejectTampering() throws {
        var manifest = try signedManifest()
        manifest.notes = "Malicious notes."
        #expect(throws: UpdateManifest.ManifestError.self) { try decode(manifest) }
    }

    @Test func notesSignatureUsesTheShellFormat() throws {
        var manifest = try signedManifest()
        manifest.notesSignature = nil
        #expect(manifest.canonicalNotesPayload() == "netisland-update-notes v1\nFaster island.")
        try signNotesIfPresent(&manifest)
        #expect(try decode(manifest).notes == "Faster island.")
    }

    @Test func foreignKeyIsRefused() throws {
        let stranger = Curve25519.Signing.PrivateKey()
        let strangerKey = try Curve25519.Signing.PublicKey(rawRepresentation: stranger.publicKey.rawRepresentation)
        #expect(throws: UpdateManifest.ManifestError.self) {
            try decode(signedManifest(), keys: [strangerKey])
        }
    }

    @Test func unknownFormatIsRefused() throws {
        var manifest = try signedManifest()
        manifest.format = 99
        #expect(throws: UpdateManifest.ManifestError.self) { try decode(manifest) }
    }

    @Test func brokenSignatureEncodingIsRefused() throws {
        var manifest = try signedManifest()
        manifest.signature = "not base64 !!"
        #expect(throws: UpdateManifest.ManifestError.self) { try decode(manifest) }
    }

    @Test func insecureReleaseURLIsRefusedByDecode() throws {
        let manifest = try signedManifest(url: "http://releases.example.com/NetIsland-1.2.0.zip")
        #expect(throws: UpdateManifest.ManifestError.self) { try decode(manifest) }
    }

    // MARK: Version rule

    private func newer(_ candidateVersion: String, _ candidateBuild: Int,
                       than currentVersion: String, _ currentBuild: Int) -> Bool {
        UpdateManifest.isNewer(candidateVersion, candidateBuild, than: currentVersion, currentBuild)
    }

    @Test func strictlyNewerOnly() {
        #expect(newer("1.2.1", 1, than: "1.2.0", 999))
        #expect(newer("1.2.0", 2, than: "1.2.0", 1))    // build breaks the version tie
        #expect(!newer("1.2.0", 1, than: "1.2.0", 2))   // replayed older build refused
        #expect(!newer("1.2.0", 1, than: "1.2.0", 1))
        #expect(!newer("1.1.9", 9, than: "1.2.0", 1))
        #expect(newer("1.10", 0, than: "1.9.9", 9))     // numeric, not lexical
        #expect(newer("1.2", 5, than: "1.2.0", 4))      // "1.2" == "1.2.0", build decides
        #expect(!newer("abc", 5, than: "1.2.0", 4))     // unparseable candidate fails closed
        #expect(!newer("1.2.0", 5, than: "", 4))        // unparseable current fails closed
    }

    // MARK: Evaluate (no network)

    private let feed = URL(string: "https://releases.example.com/latest.json")!

    @Test func evaluateRejectsOffHostReleases() throws {
        let offHost = try signedManifest(url: "https://mirror.example.net/NetIsland-1.2.0.zip")
        #expect(throws: UpdateError.self) {
            try UpdateChecker.evaluate(offHost, feedURL: feed, currentVersion: "1.0", currentBuild: 1)
        }
    }

    @Test func evaluateOffersOnlyStrictlyNewer() throws {
        let equal = try signedManifest(version: "1.2.0", build: 100)
        #expect(try UpdateChecker.evaluate(equal, feedURL: feed, currentVersion: "1.2.0", currentBuild: 100) == nil)
        let older = try signedManifest(version: "1.1.0", build: 99)
        #expect(try UpdateChecker.evaluate(older, feedURL: feed, currentVersion: "1.2.0", currentBuild: 100) == nil)
        let newer = try signedManifest(version: "1.3.0", build: 101)
        let offer = try UpdateChecker.evaluate(newer, feedURL: feed, currentVersion: "1.2.0", currentBuild: 200)
        #expect(offer?.version == "1.3.0" && offer?.build == 101
                && offer?.zipURL.absoluteString == "https://releases.example.com/NetIsland-1.3.0.zip")
    }

    // MARK: Installer round-trip (real ditto + codesign)

    private struct Fixture {
        let root: URL
        let zip: URL
        let bundleID: String
    }

    /// A real app bundle: written, ad-hoc signed, and ditto-zipped.
    private func makeFixture() throws -> Fixture {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("np-update-\(UUID().uuidString)", isDirectory: true)
        let app = root.appendingPathComponent("NetIsland.app", isDirectory: true)
        try FileManager.default.createDirectory(
            at: app.appendingPathComponent("Contents/MacOS", isDirectory: true),
            withIntermediateDirectories: true)
        let bundleID = "com.nux.netisland.update-test"
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
        <key>CFBundleIdentifier</key><string>\(bundleID)</string>
        <key>CFBundleName</key><string>NetIsland</string>
        <key>CFBundleExecutable</key><string>NetIsland</string>
        <key>CFBundlePackageType</key><string>APPL</string>
        <key>CFBundleShortVersionString</key><string>9.9.9</string>
        <key>CFBundleVersion</key><string>202612230000</string>
        </dict></plist>
        """
        try plist.write(to: app.appendingPathComponent("Contents/Info.plist"), atomically: true, encoding: .utf8)
        let binary = app.appendingPathComponent("Contents/MacOS/NetIsland")
        try Data("#!/bin/sh\n".utf8).write(to: binary)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: binary.path)
        try runTool("/usr/bin/codesign", ["--force", "--sign", "-", app.path])
        let zip = root.appendingPathComponent("NetIsland-9.9.9.zip")
        try runTool("/usr/bin/ditto", ["-c", "-k", "--sequesterRsrc", "--keepParent", app.path, zip.path])
        return Fixture(root: root, zip: zip, bundleID: bundleID)
    }

    private func runTool(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw UpdateError.toolFailed(tool: (tool as NSString).lastPathComponent,
                                         status: process.terminationStatus)
        }
    }

    @Test func sha256HexMatchesTheKnownDigest() throws {
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("np-hash-\(UUID().uuidString)")
        try Data("hello".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(try UpdateInstaller.sha256Hex(of: file)
            == "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824")
    }

    @Test func stageRoundTripAndRejections() throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let staged = try UpdateInstaller.stage(zip: fixture.zip,
                                               destination: fixture.root.appendingPathComponent("stage"),
                                               expectedBundleID: fixture.bundleID)
        #expect(staged.lastPathComponent == "NetIsland.app")

        // A foreign bundle ID is refused.
        #expect(throws: UpdateError.self) {
            try UpdateInstaller.stage(zip: fixture.zip,
                                      destination: fixture.root.appendingPathComponent("stage2"),
                                      expectedBundleID: "com.other.app")
        }

        // An archive without a NetIsland.app is refused.
        let stray = fixture.root.appendingPathComponent("stray.txt")
        try Data("x".utf8).write(to: stray)
        let strayZip = fixture.root.appendingPathComponent("stray.zip")
        try runTool("/usr/bin/ditto", ["-c", "-k", stray.path, strayZip.path])
        #expect(throws: UpdateError.self) {
            try UpdateInstaller.stage(zip: strayZip,
                                      destination: fixture.root.appendingPathComponent("stage3"),
                                      expectedBundleID: fixture.bundleID)
        }
    }

    @Test func checkRefusesAnHTTPFeedBeforeFetching() async {
        let checker = UpdateChecker(feedURL: URL(string: "http://releases.example.com/latest.json")!,
                                    currentVersion: "1.0", currentBuild: 1, keys: [])
        await #expect(throws: UpdateError.self) { _ = try await checker.check() }
    }

    @Test func stageRefusesSymlinkEscapeSharingThePathPrefix() throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        // The zip's only top-level entry is a symlink named NetIsland.app that
        // resolves into "stage-evil", a SIBLING of the staging dir "stage" —
        // a bare string hasPrefix would wave it through, the trailing-"/"
        // containment check must not. The target is a fully valid app, so the
        // prefix check is the only thing standing between escape and refusal.
        let payload = fixture.root.appendingPathComponent("payload", isDirectory: true)
        try FileManager.default.createDirectory(at: payload, withIntermediateDirectories: false)
        let evil = fixture.root.appendingPathComponent("stage-evil", isDirectory: true)
        try FileManager.default.createDirectory(at: evil, withIntermediateDirectories: false)
        try FileManager.default.copyItem(at: fixture.root.appendingPathComponent("NetIsland.app"),
                                         to: evil.appendingPathComponent("NetIsland.app"))
        try FileManager.default.createSymbolicLink(
            at: payload.appendingPathComponent("NetIsland.app"),
            withDestinationURL: evil.appendingPathComponent("NetIsland.app"))
        let zip = fixture.root.appendingPathComponent("evil.zip")
        try runTool("/usr/bin/ditto", ["-c", "-k", payload.path, zip.path])
        #expect(throws: UpdateError.self) {
            try UpdateInstaller.stage(zip: zip, destination: fixture.root.appendingPathComponent("stage"),
                                      expectedBundleID: fixture.bundleID)
        }
    }

    @Test func installRefusesAManifestThatLiesAboutTheStagedVersion() async throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let running = fixture.root.appendingPathComponent("Running/NetIsland.app", isDirectory: true)
        try FileManager.default.createDirectory(at: running, withIntermediateDirectories: true)
        let hash = try UpdateInstaller.sha256Hex(of: fixture.zip)
        // Same version string, different build than the app inside the zip.
        let offer = UpdateOffer(version: "9.9.9", build: 202612239999, zipURL: fixture.zip,
                                sha256: hash, notes: nil)
        await #expect(throws: UpdateError.self) {
            _ = try await UpdateInstaller.install(offer, runningBundle: running, bundleID: fixture.bundleID,
                                                  assessGatekeeper: { _ in })
        }
        #expect(!FileManager.default.fileExists(atPath: running.appendingPathComponent("Contents/Info.plist").path))
    }

    @Test func installRefusesAnAppTranslocatedCopy() async {
        let running = URL(fileURLWithPath: "/private/var/folders/xx/AppTranslocation/AAAA/d/NetIsland.app")
        let offer = UpdateOffer(version: "9.9.9", build: 1,
                                zipURL: URL(string: "https://releases.example.com/NetIsland-9.9.9.zip")!,
                                sha256: String(repeating: "0", count: 64), notes: nil)
        await #expect(throws: UpdateError.self) {
            _ = try await UpdateInstaller.install(offer, runningBundle: running, bundleID: "com.nux.netisland")
        }
    }

    @Test func installReplacesTheRunningBundle() async throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        // A stand-in "running" app; the marker proves the swap happened.
        let running = fixture.root.appendingPathComponent("Running/NetIsland.app", isDirectory: true)
        try FileManager.default.createDirectory(at: running, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: running.appendingPathComponent("old-marker"))
        let hash = try UpdateInstaller.sha256Hex(of: fixture.zip)
        let offer = UpdateOffer(version: "9.9.9", build: 202612230000, zipURL: fixture.zip,
                                sha256: hash, notes: nil)
        let installed = try await UpdateInstaller.install(offer, runningBundle: running,
                                                          bundleID: fixture.bundleID,
                                                          assessGatekeeper: { _ in })
        #expect(installed.path == running.path)
        #expect(!FileManager.default.fileExists(atPath: running.appendingPathComponent("old-marker").path))
        #expect(FileManager.default.fileExists(atPath: installed.appendingPathComponent("Contents/Info.plist").path))
        // No staging-directory litter beside the app.
        let leftovers = try FileManager.default.contentsOfDirectory(
            atPath: running.deletingLastPathComponent().path)
            .filter { $0.hasPrefix(".NetIsland-update-") }
        #expect(leftovers.isEmpty)
    }

    // MARK: Same developer

    @Test func sameDeveloperIsTheRule() {
        // A copy without a team has nothing to compare against.
        #expect(UpdateInstaller.sameDeveloper(running: nil, staged: nil))
        #expect(UpdateInstaller.sameDeveloper(running: nil, staged: "TEAM1"))
        // A copy with a team accepts only its own — including "no team".
        #expect(UpdateInstaller.sameDeveloper(running: "TEAM1", staged: "TEAM1"))
        #expect(!UpdateInstaller.sameDeveloper(running: "TEAM1", staged: "TEAM2"))
        #expect(!UpdateInstaller.sameDeveloper(running: "TEAM1", staged: nil))
    }

    @Test func teamIdentifierIsReadFromTheRealSignature() throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        // The fixture is ad-hoc signed: a real signature with no team.
        #expect(UpdateInstaller.teamIdentifier(of: fixture.root.appendingPathComponent("NetIsland.app")) == nil)
        // Not a signed bundle at all.
        #expect(UpdateInstaller.teamIdentifier(of: fixture.root) == nil)
    }

    @Test func installRefusesAnotherDevelopersBuildAndLeavesTheCopyAlone() async throws {
        let fixture = try makeFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }
        let running = fixture.root.appendingPathComponent("Running/NetIsland.app", isDirectory: true)
        try FileManager.default.createDirectory(at: running, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: running.appendingPathComponent("old-marker"))
        let offer = UpdateOffer(version: "9.9.9", build: 202612230000, zipURL: fixture.zip,
                                sha256: try UpdateInstaller.sha256Hex(of: fixture.zip), notes: nil)
        // This copy carries a team; the update claims another one.
        await #expect(throws: UpdateError.differentDeveloper) {
            _ = try await UpdateInstaller.install(offer, runningBundle: running, bundleID: fixture.bundleID,
                                                  teamIdentifier: { $0 == running ? "TEAM1" : "TEAM2" },
                                                  assessGatekeeper: { _ in })
        }
        #expect(FileManager.default.fileExists(atPath: running.appendingPathComponent("old-marker").path))
        // A staging failure must not leave litter beside the copy either.
        let leftovers = try FileManager.default.contentsOfDirectory(
            atPath: running.deletingLastPathComponent().path)
            .filter { $0.hasPrefix(".NetIsland-update-") }
        #expect(leftovers.isEmpty)

        // The same team on both sides installs.
        let installed = try await UpdateInstaller.install(offer, runningBundle: running,
                                                          bundleID: fixture.bundleID,
                                                          teamIdentifier: { _ in "TEAM1" },
                                                          assessGatekeeper: { _ in })
        #expect(!FileManager.default.fileExists(atPath: installed.appendingPathComponent("old-marker").path))
    }
}
