import Foundation

/// Upper bounds on untrusted network payloads the app will accept.
enum NetworkByteLimit {
    /// Signed `latest.json` manifest.
    static let updateManifest = 65_536
    /// GeoIP / peer-country JSON bodies.
    static let geoIP = 32_768
    /// Release zip downloaded by the self-updater (compressed app bundle).
    static let updateArchive = 256 * 1024 * 1024
    /// Local `nettop` sample written to stdout.
    static let nettopSample = 2 * 1024 * 1024
}

func throwIfOverLimit(_ count: Int, limit: Int) throws {
    guard count <= limit else { throw URLError(.dataLengthExceedsMaximum) }
}