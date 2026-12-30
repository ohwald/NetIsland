import CryptoKit
import Foundation

/// What a successful check yields: the fields the UI and the installer
/// need, already signature-verified.
public struct UpdateOffer: Sendable, Equatable {
    public let version: String
    public let build: Int
    public let zipURL: URL
    public let sha256: String
    public let notes: String?

    public init(version: String, build: Int, zipURL: URL, sha256: String, notes: String?) {
        self.version = version
        self.build = build
        self.zipURL = zipURL
        self.sha256 = sha256
        self.notes = notes
    }

    init(manifest: UpdateManifest) {
        self.init(version: manifest.version, build: manifest.build,
                  zipURL: manifest.releaseURL ?? URL(fileURLWithPath: "/dev/null"),
                  sha256: manifest.sha256, notes: manifest.notes)
    }
}

public enum UpdateError: Error, Equatable, Sendable, LocalizedError {
    case notConfigured
    case insecureFeed
    case feedStatus(Int)
    case insecureRelease
    case hostMismatch
    case hashMismatch
    case appNotFound
    case bundleIDMismatch
    case notAppBundle
    case toolFailed(tool: String, status: Int32)
    case replaceFailed
    case versionMismatch
    case differentDeveloper
    case translocated
    case feedTooLarge
    case releaseTooLarge
    case notNotarized

    public var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "No update feed is configured in this copy."
        case .insecureFeed:
            return "The update feed must be served over HTTPS."
        case .feedStatus(let code):
            return "The update feed returned HTTP \(code)."
        case .insecureRelease:
            return "The release must be served over HTTPS."
        case .hostMismatch:
            return "The release must live on the update feed's own server."
        case .hashMismatch:
            return "The downloaded release does not match its signed checksum."
        case .appNotFound:
            return "The downloaded archive does not contain a NetIsland.app."
        case .bundleIDMismatch:
            return "The downloaded app carries a different bundle ID."
        case .notAppBundle:
            return "This copy does not run from an app bundle, so it cannot self-update."
        case .toolFailed(let tool, let status):
            switch tool {
            case "codesign": return "The downloaded app failed its code signature check."
            case "ditto": return "The update archive could not be unpacked."
            default: return "\(tool) failed (exit \(status))."
            }
        case .replaceFailed:
            return "The new version could not be moved into place."
        case .versionMismatch:
            return "The downloaded app's version does not match its signed manifest."
        case .differentDeveloper:
            return "The downloaded app is signed by a different developer than this copy."
        case .translocated:
            return "This copy runs from a temporary App Translocation path. Move NetIsland to your Applications folder, relaunch, and update again."
        case .feedTooLarge:
            return "The update feed returned more data than expected."
        case .releaseTooLarge:
            return "The downloaded release is larger than expected."
        case .notNotarized:
            return "The downloaded app is not accepted by Gatekeeper."
        }
    }
}

/// Checks the feed, verifies the manifest, and decides whether an update is
/// offered. `check` moves bytes; `evaluate` is the pure, unit-tested decision.
public struct UpdateChecker: Sendable {
    public let feedURL: URL
    public let currentVersion: String
    public let currentBuild: Int
    public let keys: [Curve25519.Signing.PublicKey]

    public init(feedURL: URL, currentVersion: String, currentBuild: Int,
                keys: [Curve25519.Signing.PublicKey] = UpdateTrust.publicKeys) {
        self.feedURL = feedURL
        self.currentVersion = currentVersion
        self.currentBuild = currentBuild
        self.keys = keys
    }

    /// The checker for the running app; nil when the copy carries no feed
    /// URL — dev builds and release builds made without UPDATE_FEED_URL.
    public static func configured(bundle: Bundle = .main) -> UpdateChecker? {
        guard
            let raw = bundle.object(forInfoDictionaryKey: "NetIslandUpdateFeedURL") as? String,
            let url = URL(string: raw), url.scheme == "https", url.host != nil,
            let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
            let build = (bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String).flatMap(Int.init)
        else { return nil }
        return UpdateChecker(feedURL: url, currentVersion: version, currentBuild: build)
    }

    public func check() async throws -> UpdateOffer? {
        // Refuse a plain-http feed before a single byte is fetched, not after.
        guard feedURL.scheme == "https" else { throw UpdateError.insecureFeed }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 120
        let session = URLSession(configuration: configuration)
        let (data, response) = try await session.data(from: feedURL)
        // Pin the delivered URL to https — a redirect landing on plain http
        // is refused here (and App Transport Security would refuse it too).
        guard let finalURL = response.url, finalURL.scheme == "https",
              let http = response as? HTTPURLResponse else { throw UpdateError.insecureFeed }
        guard http.statusCode == 200 else { throw UpdateError.feedStatus(http.statusCode) }
        try throwIfOverLimit(data.count, limit: NetworkByteLimit.updateManifest)
        let manifest = try UpdateManifest.decode(data, keys: keys)
        return try Self.evaluate(manifest, feedURL: feedURL,
                                 currentVersion: currentVersion, currentBuild: currentBuild)
    }

    /// The whole decision, no network. The manifest's signature and shape
    /// are already verified by `decode`; here only delivery and freshness
    /// are judged.
    public static func evaluate(_ manifest: UpdateManifest, feedURL: URL,
                                currentVersion: String, currentBuild: Int) throws -> UpdateOffer? {
        guard let url = manifest.releaseURL, url.scheme == "https", url.host != nil else {
            throw UpdateError.insecureRelease
        }
        // Pin the release to the feed's host: a leaked signing key must not
        // widen the blast radius past the feed's own server.
        guard url.host == feedURL.host else { throw UpdateError.hostMismatch }
        guard UpdateManifest.isNewer(manifest.version, manifest.build,
                                     than: currentVersion, currentBuild) else { return nil }
        return UpdateOffer(manifest: manifest)
    }
}
