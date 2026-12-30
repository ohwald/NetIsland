import CryptoKit
import Foundation

/// A signed update manifest — the `latest.json` asset attached to a release
/// (docs/RELEASE.md). The `signature` is an Ed25519 signature (base64, 64
/// bytes) over `canonicalPayload()`: exactly the fields that decide an
/// install, in the exact byte format tools/sign_update.sh signs. Everything
/// else (`notes`, unknown JSON keys) is display-only.
public struct UpdateManifest: Codable, Sendable, Equatable {
    public static let formatVersion = 1

    public var format: Int
    /// Marketing version ("1.2.0"), compared against CFBundleShortVersionString.
    public var version: String
    /// CFBundleVersion (YYYYMMDDHHMM); breaks ties when versions are equal.
    public var build: Int
    /// Lowercase hex SHA-256 of the release zip.
    public var sha256: String
    /// The zip's https URL; must sit on the feed's own host.
    public var url: String
    /// Release notes for the update UI. When `notesSignature` is present the
    /// bytes are covered by a second Ed25519 signature; older published
    /// manifests without that field stay valid (notes are best-effort).
    public var notes: String?
    /// Optional base64 Ed25519 signature over `canonicalNotesPayload()`.
    public var notesSignature: String?
    /// base64 Ed25519 signature over canonicalPayload().
    public var signature: String

    public init(format: Int, version: String, build: Int, sha256: String,
                url: String, notes: String?, notesSignature: String? = nil, signature: String) {
        self.format = format
        self.version = version
        self.build = build
        self.sha256 = sha256
        self.url = url
        self.notes = notes
        self.notesSignature = notesSignature
        self.signature = signature
    }

    public var releaseURL: URL? { URL(string: url) }

    /// The exact bytes the release key signs. tools/sign_update.sh builds
    /// the same string with printf — keep both in lockstep.
    public func canonicalPayload() -> String {
        "netisland-update v1\nversion:\(version)\nbuild:\(build)\nsha256:\(sha256)\nurl:\(url)"
    }

    /// The exact bytes signed for release notes. Lockstep with
    /// tools/sign_update.sh (`netisland-update-notes v1`).
    public func canonicalNotesPayload() -> String? {
        guard let notes else { return nil }
        return "netisland-update-notes v1\n\(notes)"
    }

    // MARK: Verify

    public enum ManifestError: Error, Equatable, Sendable, LocalizedError {
        case malformed
        case unknownFormat
        case badSignature

        public var errorDescription: String? {
            switch self {
            case .malformed: return "The update manifest is malformed."
            case .unknownFormat: return "The update manifest uses an unknown format."
            case .badSignature: return "The update is not signed with a trusted key."
            }
        }
    }

    /// Decodes and verifies. Fails closed: an unknown format, a broken
    /// structure, or a signature none of `keys` produced is refused.
    public static func decode(_ data: Data, keys: [Curve25519.Signing.PublicKey]) throws -> UpdateManifest {
        let manifest: UpdateManifest
        do { manifest = try JSONDecoder().decode(UpdateManifest.self, from: data) }
        catch { throw ManifestError.malformed }
        guard manifest.format == formatVersion else { throw ManifestError.unknownFormat }
        guard isValid(manifest) else { throw ManifestError.malformed }
        guard let signature = Data(base64Encoded: manifest.signature), signature.count == 64,
              !keys.isEmpty else { throw ManifestError.badSignature }
        let payload = Data(manifest.canonicalPayload().utf8)
        guard keys.contains(where: { $0.isValidSignature(signature, for: payload) }) else {
            throw ManifestError.badSignature
        }
        try verifyNotesSignature(manifest, keys: keys)
        return manifest
    }

    /// When a manifest ships `notesSignature`, the notes must match; legacy
    /// manifests without it keep today's behavior.
    private static func verifyNotesSignature(_ manifest: UpdateManifest,
                                             keys: [Curve25519.Signing.PublicKey]) throws {
        guard manifest.notes != nil else { return }
        guard let notesSignature = manifest.notesSignature else { return }
        guard let payload = manifest.canonicalNotesPayload(),
              let signature = Data(base64Encoded: notesSignature), signature.count == 64 else {
            throw ManifestError.badSignature
        }
        guard keys.contains(where: { $0.isValidSignature(signature, for: Data(payload.utf8)) }) else {
            throw ManifestError.badSignature
        }
    }

    private static func isValid(_ manifest: UpdateManifest) -> Bool {
        guard !manifest.version.isEmpty, manifest.build > 0 else { return false }
        guard manifest.sha256.count == 64, manifest.sha256.allSatisfy(\.isHexDigit) else { return false }
        guard let url = manifest.releaseURL, url.scheme == "https", url.host != nil else { return false }
        return true
    }

    // MARK: Version rule

    /// Strictly newer only — equal or older offers are refused, so a
    /// replayed old manifest can never downgrade the app. An unparseable
    /// version on either side means "no update" (fail closed).
    public static func isNewer(_ candidateVersion: String, _ candidateBuild: Int,
                               than currentVersion: String, _ currentBuild: Int) -> Bool {
        guard let candidate = parse(candidateVersion), let current = parse(currentVersion) else { return false }
        let width = max(candidate.count, current.count)
        // Compare element-wise, padding "1.2" to "1.2.0" with zeros.
        for i in 0..<width {
            let left = i < candidate.count ? candidate[i] : 0
            let right = i < current.count ? current[i] : 0
            if left != right { return left > right }
        }
        return candidateBuild > currentBuild
    }

    private static func parse(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".")
        guard !parts.isEmpty else { return nil }
        var numbers = [Int]()
        for part in parts {
            guard let number = Int(part), number >= 0 else { return nil }
            numbers.append(number)
        }
        return numbers
    }
}
