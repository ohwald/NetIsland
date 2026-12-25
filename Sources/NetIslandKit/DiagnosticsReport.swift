import Foundation

/// Local-only environment summary for bug reports. Pure value logic: builds
/// text and URLs, never touches the network or writes files.
public struct DiagnosticsContext: Sendable, Equatable {
    public let version: String
    public let build: String
    public let macOS: String
    public let arch: String
    public let crashFileNames: [String]
    public let lastExitUnexpected: Bool

    public init(version: String, build: String, macOS: String, arch: String,
                crashFileNames: [String] = [], lastExitUnexpected: Bool = false) {
        self.version = version
        self.build = build
        self.macOS = macOS
        self.arch = arch
        self.crashFileNames = crashFileNames
        self.lastExitUnexpected = lastExitUnexpected
    }

    public static func current(crashFileNames: [String] = [],
                               lastExitUnexpected: Bool = false,
                               bundle: Bundle = .main) -> DiagnosticsContext {
        let info = bundle.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "dev"
        let build = info?["CFBundleVersion"] as? String ?? "0"
        let os = ProcessInfo.processInfo.operatingSystemVersion
        let osString = "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"
        #if arch(arm64)
        let arch = "arm64"
        #elseif arch(x86_64)
        let arch = "x86_64"
        #else
        let arch = "other"
        #endif
        return DiagnosticsContext(version: version, build: build, macOS: osString, arch: arch,
                                  crashFileNames: crashFileNames.map { scrubPaths($0) },
                                  lastExitUnexpected: lastExitUnexpected)
    }

    /// Replaces `/Users/<name>` prefixes with `~` so local usernames are not
    /// pasted into public issues or packed into shared archives. Leaves
    /// `/usr`, `/System` and relative paths alone.
    public static func scrubPaths(_ text: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"/Users/[^/\s"']+"#) else { return text }
        let range = NSRange(text.startIndex..., in: text)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: "~")
    }

    /// Compact Markdown summary for the pre-filled GitHub issue body.
    public func issueBody(maxLength: Int = 6000) -> String {
        let crashes = crashFileNames.isEmpty
            ? "None found locally"
            : "\(crashFileNames.count) (\(crashFileNames.joined(separator: ", ")))"
        let cleanExit = lastExitUnexpected ? "No (crashed or force-quit)" : "Yes"
        let text = """
        ### Environment
        - App version: \(version) (\(build))
        - macOS: \(macOS)
        - Architecture: \(arch)
        - Previous session exited cleanly: \(cleanExit)
        - Local crash reports: \(crashes)

        ### What happened
        <!-- Describe what you expected and what happened. Steps to reproduce help a lot. -->

        _If you exported a diagnostics zip, drag it into this issue. Nothing is uploaded automatically._
        """
        if text.count <= maxLength { return text }
        let end = text.index(text.startIndex, offsetBy: maxLength)
        return String(text[..<end])
    }

    /// Pre-filled GitHub issue URL. Uses `URLComponents.queryItems` so
    /// characters like `+`, `&` and newlines survive intact.
    public func githubIssueURL(repository: String = "ohwald/NetIsland") -> URL? {
        guard var components = URLComponents(string: "https://github.com/\(repository)/issues/new") else {
            return nil
        }
        components.queryItems = [
            URLQueryItem(name: "labels", value: "bug"),
            URLQueryItem(name: "title", value: "Bug: "),
            URLQueryItem(name: "body", value: issueBody()),
        ]
        return components.url
    }
}
