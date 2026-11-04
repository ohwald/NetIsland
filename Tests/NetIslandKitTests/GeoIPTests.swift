import Testing
import Foundation
@testable import NetIslandKit

struct GeoIPTests {
    /// ipwho.is's real payload shape (2026-11): snake_case keys. The decoder
    /// must read `country_code` — a camelCase miss silently emptied the
    /// country code, killing the flag, the hover notch text, and the card's
    /// country (regression for the S-012 region swap).
    @Test func parsesSnakeCaseCountryCode() throws {
        let json = """
        {"ip": "45.78.40.214", "success": true, "type": "IPv4",
         "continent": "Asia", "continent_code": "AS",
         "country": "Hong Kong", "country_code": "HK", "city": "Hong Kong"}
        """
        let region = try GeoIP.parse(Data(json.utf8))
        #expect(region.ip == "45.78.40.214")
        #expect(region.city == "Hong Kong")
        #expect(region.countryCode == "HK")
        #expect(region.shortText == "Hong Kong HK")
        #expect(region.notchText == "🇭🇰 HK")
    }

    /// A failed probe must not decode into a region.
    @Test func unsuccessfulPayloadThrows() {
        let json = #"{"ip": "1.2.3.4", "success": false}"#
        #expect(throws: URLError.self) {
            try GeoIP.parse(Data(json.utf8))
        }
    }
}
