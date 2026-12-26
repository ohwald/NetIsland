import Testing
import Foundation
@testable import NetIslandKit

struct GeoIPTests {
    /// The payload shape common geolocation services return: snake_case
    /// keys. The decoder must read `country_code` — a camelCase miss
    /// silently emptied the country code, killing the flag, the hover notch
    /// text, and the card's country (regression for the region swap).
    /// Documentation values only (RFC 5737, a fictional city).
    @Test func parsesSnakeCaseCountryCode() throws {
        let json = """
        {"ip": "203.0.113.9", "success": true, "type": "IPv4",
         "continent": "North America", "continent_code": "NA",
         "country": "United States", "country_code": "US", "city": "Springfield"}
        """
        let region = try GeoIP.parse(Data(json.utf8))
        #expect(region.ip == "203.0.113.9")
        #expect(region.city == "Springfield")
        #expect(region.countryCode == "US")
        #expect(region.shortText == "Springfield US")
        #expect(region.notchText == "🇺🇸 US")
    }

    /// A failed probe must not decode into a region.
    @Test func unsuccessfulPayloadThrows() {
        let json = #"{"ip": "1.2.3.4", "success": false}"#
        #expect(throws: URLError.self) {
            try GeoIP.parse(Data(json.utf8))
        }
    }

    /// Provider-agnostic JSON parsing: ipinfo/self-hosted shapes (`country` 2-letter
    /// code, camelCase `countryCode`, nested `country.iso_code`, `query` IP key).
    @Test func parsesProviderAgnosticShapes() throws {
        let ipinfo = #"{"ip": "8.8.8.8", "city": "Mountain View", "country": "US"}"#
        let r1 = try GeoIP.parse(Data(ipinfo.utf8))
        #expect(r1.ip == "8.8.8.8")
        #expect(r1.city == "Mountain View")
        #expect(r1.countryCode == "US")

        let camel = #"{"query": "1.1.1.1", "city": "Sydney", "countryCode": "au"}"#
        let r2 = try GeoIP.parse(Data(camel.utf8))
        #expect(r2.ip == "1.1.1.1")
        #expect(r2.countryCode == "AU")

        let nested = #"{"country": {"iso_code": "jp"}}"#
        #expect(GeoIP.parseCountryCode(Data(nested.utf8)) == "JP")
        #expect(GeoIP.parseCountryCode(Data(#"{"success": false, "country_code": "US"}"#.utf8)) == nil)
    }

    /// Endpoint validation: HTTPS only, safe IP template substitution, RTT host:port parse.
    @Test func validatesEndpointsAndLatencyTargets() {
        #expect(EndpointValidation.validateHTTPS("https://geo.example.com/json") != nil)
        #expect(EndpointValidation.validateHTTPS("http://geo.example.com/json") == nil)
        #expect(EndpointValidation.validateHTTPS("") == nil)

        #expect(EndpointValidation.peerGeoURL(template: "https://geo.example.com/{ip}", ip: "1.1.1.1")?.absoluteString == "https://geo.example.com/1.1.1.1")
        #expect(EndpointValidation.peerGeoURL(template: "https://geo.example.com/ip/", ip: "2001:4860::8888")?.absoluteString == "https://geo.example.com/ip/2001:4860::8888")
        #expect(EndpointValidation.peerGeoURL(template: "http://geo.example.com/{ip}", ip: "1.1.1.1") == nil)
        #expect(EndpointValidation.peerGeoURL(template: "https://geo.example.com/{ip}", ip: "1.1.1.1/evil") == nil)
        #expect(EndpointValidation.peerGeoURL(template: "https://geo.example.com/no-placeholder", ip: "1.1.1.1") == nil)

        let t1 = LatencyTarget.parse("1.1.1.1:443")
        #expect(t1?.host == "1.1.1.1" && t1?.port == 443)
        let t2 = LatencyTarget.parse("my-gateway.local")
        #expect(t2?.host == "my-gateway.local" && t2?.port == 443)
        let t3 = LatencyTarget.parse("[2606:4700:4700::1111]:853")
        #expect(t3?.host == "2606:4700:4700::1111" && t3?.port == 853)
        #expect(LatencyTarget.parse("https://1.1.1.1") == nil)
        #expect(LatencyTarget.parse("1.1.1.1:0") == nil)
        #expect(LatencyTarget.parse("") == nil)
    }

    /// Ephemeral session must not write to disk cache.
    @Test func geoIPSessionIsEphemeral() {
        #expect(GeoIP.ephemeralSession.configuration.urlCache == nil)
        #expect(GeoIP.ephemeralSession.configuration.httpShouldSetCookies == false)
    }
}
