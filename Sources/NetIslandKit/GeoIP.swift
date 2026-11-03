import Foundation

/// What a website would infer about this machine's public presence:
/// the geo-IP of the current public exit.
public struct GeoLocation: Codable, Sendable, Equatable {
    public var ip: String
    public var city: String
    public var countryCode: String

    public init(ip: String, city: String, countryCode: String) {
        self.ip = ip
        self.city = city
        self.countryCode = countryCode
    }

    /// "Hong Kong HK" — empty parts collapse away.
    public var shortText: String {
        [city, countryCode].filter { !$0.isEmpty }.joined(separator: " ")
    }
}

/// Fetches the geolocation of the current public IP from ipwho.is
/// (HTTPS, keyless; probe-verified reachable — docs/research/platform.md).
/// One fetch serves both the region and the public IP.
public enum GeoIP {
    public static func fetch() async throws -> GeoLocation {
        var request = URLRequest(url: URL(string: "https://ipwho.is/")!)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 5
        let (data, _) = try await URLSession.shared.data(for: request)
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        guard payload.success else { throw URLError(.cannotParseResponse) }
        return GeoLocation(ip: payload.ip, city: payload.city ?? "",
                           countryCode: payload.countryCode ?? "")
    }

    private struct Payload: Decodable {
        let success: Bool
        let ip: String
        let city: String?
        let countryCode: String?
    }
}
