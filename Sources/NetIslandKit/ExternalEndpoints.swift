import Foundation

/// How the app resolves remote peer IPs to 2-letter ISO country codes.
/// Default is `.off`: zero third-party network traffic unless the user opts in.
public enum PeerGeoSource: String, Codable, Sendable, CaseIterable {
    /// Disabled (default). No lookups run.
    case off
    /// Pure offline lookup against a user-supplied MaxMind DB (`.mmdb`) file.
    case localMMDB
    /// Opt-in HTTPS request to a user-configured URL template containing `{ip}`.
    case customEndpoint

    public static func resolved(_ raw: String?) -> PeerGeoSource {
        guard let raw, let value = PeerGeoSource(rawValue: raw) else { return .off }
        return value
    }
}

/// Parses a user-supplied TCP latency target (`host:port`, `[ipv6]:port`, or
/// bare `host` defaulting to port 443). Pure validation — never hard-codes a
/// default provider.
public enum LatencyTarget {
    public static func parse(_ raw: String) -> (host: String, port: UInt16)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.contains("://"),
              !trimmed.contains("/"),
              !trimmed.contains(" ") else { return nil }

        // Bracketed IPv6: [2606:4700:4700::1111]:443 or [::1]
        if trimmed.hasPrefix("[") {
            guard let close = trimmed.firstIndex(of: "]") else { return nil }
            let host = String(trimmed[trimmed.index(after: trimmed.startIndex)..<close])
            guard !host.isEmpty else { return nil }
            let rest = trimmed[trimmed.index(after: close)...]
            if rest.isEmpty { return (host, 443) }
            guard rest.hasPrefix(":"),
                  let port = UInt16(rest.dropFirst()),
                  port > 0 else { return nil }
            return (host, port)
        }

        // Bare IPv6 (multiple colons, no brackets): default port 443.
        let colonCount = trimmed.filter { $0 == ":" }.count
        if colonCount > 1 {
            return (trimmed, 443)
        }

        if let colon = trimmed.lastIndex(of: ":") {
            let host = String(trimmed[..<colon])
            let portText = String(trimmed[trimmed.index(after: colon)...])
            guard !host.isEmpty, let port = UInt16(portText), port > 0 else { return nil }
            return (host, port)
        }

        return (trimmed, 443)
    }
}

/// Validates user-supplied HTTPS endpoints so optional third-party lookups
/// never downgrade to plaintext or accept malformed URLs.
public enum EndpointValidation {
    public static func validateHTTPS(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let components = URLComponents(string: trimmed),
              components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty,
              let url = components.url else { return nil }
        return url
    }

    /// Expands a peer-IP URL template (e.g. `https://example.com/geo/{ip}`)
    /// into a validated HTTPS URL. Rejects any IP containing URL meta-chars.
    public static func peerGeoURL(template: String, ip: String) -> URL? {
        let trimmed = template.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanIP = ip.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !cleanIP.isEmpty else { return nil }
        let allowed = CharacterSet(charactersIn: "0123456789abcdefABCDEF.:")
        guard cleanIP.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }

        let expanded: String
        if trimmed.contains("{ip}") {
            expanded = trimmed.replacingOccurrences(of: "{ip}", with: cleanIP)
        } else if trimmed.hasSuffix("/") {
            expanded = trimmed + cleanIP
        } else {
            return nil
        }
        return validateHTTPS(expanded)
    }
}
