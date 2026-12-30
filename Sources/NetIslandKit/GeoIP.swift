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

    /// "Springfield US" — empty parts collapse away.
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

/// Provider-agnostic HTTPS geolocation client. Never hard-codes a vendor URL
/// and always uses an ephemeral `URLSession` (zero disk cache, zero cookies)
/// so IP/region responses stay strictly in memory.
public enum GeoIP {
    /// Ephemeral session shared by opt-in public-IP and peer-IP lookups:
    /// no on-disk URLCache, no persistent cookies, no credential storage.
    public static let ephemeralSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.timeoutIntervalForRequest = 5
        config.timeoutIntervalForResource = 10
        return URLSession(configuration: config)
    }()

    /// Fetches public IP + region from a user-configured HTTPS endpoint.
    public static func fetch(endpoint: URL) async throws -> GeoLocation {
        guard endpoint.scheme?.lowercased() == "https" else {
            throw URLError(.unsupportedURL)
        }
        var request = URLRequest(url: endpoint)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 5
        let (data, response) = try await ephemeralSession.data(for: request)
        guard let finalURL = response.url, finalURL.scheme?.lowercased() == "https" else {
            throw URLError(.unsupportedURL)
        }
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw URLError(.badServerResponse)
        }
        try throwIfOverLimit(data.count, limit: NetworkByteLimit.geoIP)
        return try parse(data)
    }

    /// Fetches a 2-letter ISO country code from a user-configured HTTPS peer-IP
    /// endpoint. Ephemeral session — responses are never written to disk.
    public static func fetchCountryCode(endpoint: URL) async -> String? {
        guard endpoint.scheme?.lowercased() == "https" else { return nil }
        var request = URLRequest(url: endpoint)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 3
        guard let (data, response) = try? await ephemeralSession.data(for: request) else {
            return nil
        }
        guard let finalURL = response.url, finalURL.scheme?.lowercased() == "https" else {
            return nil
        }
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            return nil
        }
        guard data.count <= NetworkByteLimit.geoIP else { return nil }
        return parseCountryCode(data)
    }

    /// Parses common JSON geolocation payloads from any standard service or
    /// self-hosted Worker (`ip`/`query`/`ip_address`, `city`, and
    /// `country_code`/`countryCode`/`country`). Rejects explicit `"success": false`.
    public static func parse(_ data: Data) throws -> GeoLocation {
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw URLError(.cannotParseResponse)
        }
        if let ok = obj["success"] as? Bool, !ok {
            throw URLError(.cannotParseResponse)
        }
        let ip = firstNonEmptyString(in: obj, keys: ["ip", "query", "ip_address", "ipAddress"])
        guard let ip else { throw URLError(.cannotParseResponse) }
        let city = firstNonEmptyString(in: obj, keys: ["city", "regionName", "region"]) ?? ""
        let code = extractCountryCode(from: obj) ?? ""
        return GeoLocation(ip: ip, city: city, countryCode: code)
    }

    /// Extracts an uppercased 2-letter ISO country code from a JSON payload.
    public static func parseCountryCode(_ data: Data) -> String? {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        if let ok = obj["success"] as? Bool, !ok { return nil }
        return extractCountryCode(from: obj)
    }

    private static func firstNonEmptyString(in obj: [String: Any], keys: [String]) -> String? {
        for key in keys {
            if let s = obj[key] as? String {
                let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return nil
    }

    private static func extractCountryCode(from obj: [String: Any]) -> String? {
        for key in ["country_code", "countryCode", "iso_code", "country"] {
            if let s = obj[key] as? String, let iso = normalizeISO2(s) {
                return iso
            }
        }
        if let nested = obj["country"] as? [String: Any],
           let s = nested["iso_code"] as? String ?? nested["code"] as? String,
           let iso = normalizeISO2(s) {
            return iso
        }
        if let nested = obj["geo"] as? [String: Any],
           let s = nested["country_code"] as? String,
           let iso = normalizeISO2(s) {
            return iso
        }
        return nil
    }

    private static func normalizeISO2(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard trimmed.count == 2,
              trimmed.unicodeScalars.allSatisfy({ $0.value >= 65 && $0.value <= 90 }) else {
            return nil
        }
        return trimmed
    }
}
