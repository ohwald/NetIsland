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

    /// Flag emoji for the ISO code; empty when the code is malformed.
    public var flag: String {
        let letters = countryCode.uppercased().unicodeScalars
        guard letters.count == 2, letters.allSatisfy({ $0.value >= 65 && $0.value <= 90 }) else {
            return ""
        }
        return String(String.UnicodeScalarView(letters.map { Unicode.Scalar(0x1F1E6 + ($0.value - 65))! }))
    }

    /// Short form for the 160 pt notch gap: flag + country code — always
    /// fits, never truncates mid-glyph.
    public var notchText: String {
        let f = flag
        return f.isEmpty ? countryCode : "\(f) \(countryCode)"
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
        return try parse(data)
    }

    /// ipwho.is's payload is snake_case; `country_code` feeds the flag and
    /// the notch text — decoding camelCase silently lost it (empty country
    /// code everywhere), so the key map is explicit and tested.
    static func parse(_ data: Data) throws -> GeoLocation {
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

        enum CodingKeys: String, CodingKey {
            case success, ip, city
            case countryCode = "country_code"
        }
    }
}
