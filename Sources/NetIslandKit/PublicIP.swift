import Foundation

/// The machine's public IP, from a plain-text HTTPS endpoint. Best-effort:
/// the caller caches and degrades to "—" when offline.
public enum PublicIP {
    /// Plain IPv4/IPv6 text, trimmed. Throws on any network or parse failure.
    public static func fetch() async throws -> String {
        var request = URLRequest(url: URL(string: "https://ipinfo.io/ip")!)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 5
        let (data, _) = try await URLSession.shared.data(for: request)
        let text = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.contains("."), !text.contains("\n") else {
            throw URLError(.cannotParseResponse)
        }
        return text
    }
}
