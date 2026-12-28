import Foundation

/// What the capsule's panel asks the app to do, carried in the URLs its
/// buttons open:
///
/// - `netisland://settings` — opens the Settings window.
/// - `netisland://lens/<n>` shows another breakdown, `lens/next` cycles.
/// - `netisland://reset/prompt`, `/confirm`, `/cancel` — the inline "restart
///   session stats" prompt.
/// - `netisland://quit?k=<token>` — quits NetIsland.
/// - `netisland://copy/<row>?k=<token>` — puts an address on the clipboard.
///
/// The capsule is the app's only surface, so it is also its only menu — and
/// a URL is something any web page or app can open. Quitting and writing to
/// the clipboard therefore need the token the app put in the capsule's
/// payload: a request without the current one is refused here, before it
/// reaches the app. The other actions are harmless or confirm themselves.
public enum CapsuleAction: Equatable, Sendable {
    case openSettings
    case showLens(Int)
    case nextLens
    case promptReset
    case confirmReset
    case cancelReset
    case quit
    /// Copies the address `row` names. The app looks the value up itself —
    /// a URL never carries text to copy.
    case copyAddress(String)

    public static let scheme = "netisland"

    /// The action `url` asks for, or nil when it is not one of the capsule's
    /// URLs, or needs the token and does not carry the current `token`.
    public static func parse(_ url: URL, token: String) -> CapsuleAction? {
        guard url.scheme?.lowercased() == scheme,
              let host = url.host?.lowercased() else { return nil }
        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        switch host {
        case "settings" where path.isEmpty:
            return .openSettings
        case "lens" where path == "next" || path.isEmpty:
            return .nextLens
        case "lens":
            // A number picks a lens; anything else is not one of the capsule's.
            return Int(path).map { .showLens($0) }
        case "reset" where path == "prompt" || path.isEmpty:
            return .promptReset
        case "reset" where path == "confirm":
            return .confirmReset
        case "reset" where path == "cancel":
            return .cancelReset
        case "quit" where path.isEmpty:
            return carries(token, in: url) ? .quit : nil
        case "copy" where !path.isEmpty:
            return carries(token, in: url) ? .copyAddress(path) : nil
        default:
            return nil
        }
    }

    /// The URL the panel's button opens for this action.
    public func url(token: String) -> URL {
        var parts = URLComponents()
        parts.scheme = Self.scheme
        switch self {
        case .openSettings:
            parts.host = "settings"
        case .showLens(let index):
            parts.host = "lens"
            parts.path = "/\(index)"
        case .nextLens:
            parts.host = "lens"
            parts.path = "/next"
        case .promptReset:
            parts.host = "reset"
            parts.path = "/prompt"
        case .confirmReset:
            parts.host = "reset"
            parts.path = "/confirm"
        case .cancelReset:
            parts.host = "reset"
            parts.path = "/cancel"
        case .quit:
            parts.host = "quit"
            parts.queryItems = [URLQueryItem(name: "k", value: token)]
        case .copyAddress(let row):
            parts.host = "copy"
            parts.path = "/\(row)"
            parts.queryItems = [URLQueryItem(name: "k", value: token)]
        }
        // A scheme and a host always make a valid URL.
        return parts.url!
    }

    /// True when the URL's query carries the app's current token as `k`.
    private static func carries(_ token: String, in url: URL) -> Bool {
        guard !token.isEmpty,
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let key = items.first(where: { $0.name == "k" })?.value
        else { return false }
        return key == token
    }

    /// A fresh token: 16 random bytes as 22 base64url characters.
    public static func makeToken() -> String {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<16).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
