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

    /// Replaces home-directory prefixes with `~` so local usernames are not
    /// pasted into public issues or packed into shared archives. Leaves
    /// `/usr`, `/System` and relative paths alone.
    public static func scrubPaths(_ text: String) -> String {
        var result = text
        let home = NSHomeDirectory()
        if !home.isEmpty {
            result = result.replacingOccurrences(of: home, with: "~")
            // Crash reports sometimes omit `/private` while `NSHomeDirectory()` keeps it.
            if home.hasPrefix("/private") {
                let sansPrivate = String(home.dropFirst("/private".count))
                result = result.replacingOccurrences(of: sansPrivate, with: "~")
            }
        }
        for rootHome in ["/private/var/root", "/var/root"] {
            result = result.replacingOccurrences(of: rootHome, with: "~")
        }
        // Any other `/Users/<name>` path prefix: the segment may contain
        // spaces, apostrophes, or non-ASCII, but stops at `/` or `"` so JSON
        // and other quoted text keep their closing delimiters.
        guard let regex = try? NSRegularExpression(pattern: #"/Users/[^/"]+"#) else { return result }
        let range = NSRange(result.startIndex..., in: result)
        return regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: "~")
    }

    /// Keys of a macOS crash report (`.ips`) whose values identify the Mac,
    /// the user or one boot session. They are removed before a report leaves
    /// this Mac. The hardware model, the OS build and the backtrace stay: a
    /// maintainer needs them, and they identify no one.
    private static let crashReportKeysToRemove: Set<String> = [
        "bootSessionUUID", "sleepWakeUUID", "crashReporterKey", "incident", "incident_id",
        "deviceIdentifierForVendor", "userID",
    ]

    /// A wall-clock timestamp with a numeric or zoned UTC offset, the way
    /// crash reports write them: "2026-12-26 19:54:33.9444 +0800".
    private static let timestampPattern =
        #"(\d{4}-\d{2}-\d{2})[ T](\d{2}:\d{2}:\d{2})(\.\d{1,9})?\s*(Z|[+-]\d{2}:?\d{2}|[A-Z]{2,5})"#

    private static let utcCalendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US_POSIX")
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    /// Redacts a crash report for sharing. Paths under `/Users/<name>` collapse
    /// to `~`, the identifying keys above are removed, and every timestamp
    /// keeps its instant but is re-expressed in UTC, because an offset gives
    /// away the time zone. A `.ips` file is two JSON documents, a one-line
    /// header and the body. Returns nil for anything else: a report in a
    /// format this does not recognize cannot be redacted, so the caller must
    /// leave it out rather than share it as it is.
    public static func scrubbedCrashReport(_ text: String) -> String? {
        guard let lineBreak = text.firstIndex(of: "\n"),
              var header = jsonObject(String(text[..<lineBreak])),
              var report = jsonObject(String(text[text.index(after: lineBreak)...])) else {
            return nil
        }
        redact(&header)
        redact(&report)
        return [serialized(header, pretty: false), serialized(report, pretty: true)].joined(separator: "\n")
    }

    private static func jsonObject(_ text: String) -> [String: Any]? {
        text.data(using: .utf8)
            .flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
    }

    private static func serialized(_ object: [String: Any], pretty: Bool) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: object,
                                                options: [.sortedKeys, .withoutEscapingSlashes,
                                                          pretty ? .prettyPrinted : []]))
            ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    /// Removes the identifying keys and redacts every string, recursively.
    private static func redact(_ object: inout [String: Any]) {
        for key in object.keys where crashReportKeysToRemove.contains(key) {
            object.removeValue(forKey: key)
        }
        for (key, value) in object {
            switch value {
            case var nested as [String: Any]:
                redact(&nested)
                object[key] = nested
            case let array as [Any]:
                object[key] = array.map { element -> Any in
                    switch element {
                    case var nested as [String: Any]:
                        redact(&nested)
                        return nested
                    case let string as String:
                        return redacted(string)
                    default:
                        return element
                    }
                }
            case let string as String:
                object[key] = redacted(string)
            default:
                break
            }
        }
    }

    private static func redacted(_ text: String) -> String {
        // A timestamp starts with a four-digit year; anything else skips the scan.
        guard let first = text.first, first.isNumber,
              let regex = try? NSRegularExpression(pattern: timestampPattern) else {
            return scrubPaths(text)
        }
        let source = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: source.length))
        var result = ""
        var cursor = 0
        for match in matches {
            result += source.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            result += inUTC(source, match) ?? source.substring(with: match.range)
            cursor = match.range.location + match.range.length
        }
        result += source.substring(from: cursor)
        return scrubPaths(result)
    }

    /// The matched timestamp re-expressed in UTC, or nil when it carries no
    /// offset we can resolve (it is then left exactly as it was).
    private static func inUTC(_ source: NSString, _ match: NSTextCheckingResult) -> String? {
        let zoneRange = match.range(at: 4)
        guard zoneRange.location != NSNotFound,
              let offset = utcOffsetSeconds(source.substring(with: zoneRange)) else { return nil }
        let date = source.substring(with: match.range(at: 1))
            .split(separator: "-").compactMap { Int($0) }
        let clock = source.substring(with: match.range(at: 2))
            .split(separator: ":").compactMap { Int($0) }
        guard date.count == 3, clock.count == 3 else { return nil }
        var components = DateComponents()
        components.year = date[0]
        components.month = date[1]
        components.day = date[2]
        components.hour = clock[0]
        components.minute = clock[1]
        components.second = clock[2]
        components.timeZone = TimeZone(secondsFromGMT: offset)
        guard let instant = utcCalendar.date(from: components) else { return nil }
        let utc = utcCalendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: instant)
        let fractionRange = match.range(at: 3)
        let fraction = fractionRange.location == NSNotFound ? "" : source.substring(with: fractionRange)
        return String(format: "%04d-%02d-%02d %02d:%02d:%02d", utc.year!, utc.month!, utc.day!,
                      utc.hour!, utc.minute!, utc.second!) + fraction + " +0000"
    }

    /// Seconds east of UTC for "Z", "+0800", "-05:30" or a zone abbreviation
    /// such as "PST"; nil when the text names no known zone.
    private static func utcOffsetSeconds(_ zone: String) -> Int? {
        if zone == "Z" { return 0 }
        let compact = zone.replacingOccurrences(of: ":", with: "")
        let digits = compact.filter(\.isNumber)
        guard compact.hasPrefix("+") || compact.hasPrefix("-"), digits.count == 4,
              let hours = Int(digits.prefix(2)), let minutes = Int(digits.suffix(2)),
              hours < 24, minutes < 60 else {
            return TimeZone(abbreviation: zone)?.secondsFromGMT()
        }
        let magnitude = hours * 3600 + minutes * 60
        return compact.hasPrefix("-") ? -magnitude : magnitude
    }

    /// Whether the user's preferred language is Chinese, so the pre-filled
    /// issue can keep technical labels in English and still give readable
    /// instructions.
    public static func prefersChineseGuidance(
        languages: [String] = Locale.preferredLanguages
    ) -> Bool {
        languages.first?.lowercased().hasPrefix("zh") == true
    }

    /// Compact Markdown summary for the pre-filled GitHub issue body.
    /// Environment labels stay in English so a maintainer can scan them;
    /// the placeholder and the drag-in note follow the user's language.
    public func issueBody(
        maxLength: Int = 6000,
        chineseGuidance: Bool = DiagnosticsContext.prefersChineseGuidance()
    ) -> String {
        let crashes = crashFileNames.isEmpty
            ? "None found locally"
            : "\(crashFileNames.count) (\(crashFileNames.joined(separator: ", ")))"
        let cleanExit = lastExitUnexpected ? "No (crashed or force-quit)" : "Yes"
        let placeholder = chineseGuidance
            ? "<!-- 请描述你期望发生什么、实际发生了什么。如能复现，请写出步骤。 -->"
            : "<!-- Describe what you expected and what happened. Steps to reproduce help a lot. -->"
        let attachNote = chineseGuidance
            ? "_如果已导出诊断压缩包，请把它拖进这条反馈。诊断报告保存在本机，不会自动上传。_"
            : "_If you exported a diagnostics zip, drag it into this issue. Nothing is uploaded automatically._"
        let text = """
        ### Environment
        - App version: \(version) (\(build))
        - macOS: \(macOS)
        - Architecture: \(arch)
        - Previous session exited cleanly: \(cleanExit)
        - Local crash reports: \(crashes)

        ### What happened
        \(placeholder)

        \(attachNote)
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
