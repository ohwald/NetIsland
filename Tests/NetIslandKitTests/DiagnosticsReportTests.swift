import Foundation
import Testing
@testable import NetIslandKit

@Suite struct DiagnosticsReportTests {
    @Test func scrubsUsernamesWithSpacesQuotesAndNonASCII() {
        #expect(DiagnosticsContext.scrubPaths("/Users/John Smith/Library/Logs") == "~/Library/Logs")
        #expect(DiagnosticsContext.scrubPaths("/Users/O'Brien/Desktop/x") == "~/Desktop/x")
        #expect(DiagnosticsContext.scrubPaths("/Users/张三/Documents") == "~/Documents")
        #expect(!DiagnosticsContext.scrubPaths("/Users/John Smith/x").contains("John"))
        #expect(!DiagnosticsContext.scrubPaths("/Users/O'Brien/x").contains("Brien"))
    }

    @Test func scrubsVarRootStyleHomePaths() {
        #expect(DiagnosticsContext.scrubPaths("/private/var/root/Applications/NetIsland.app")
            == "~/Applications/NetIsland.app")
        #expect(DiagnosticsContext.scrubPaths("/var/root/Library/Logs") == "~/Library/Logs")
    }

    @Test func scrubsPathsInJSONWithoutEatingClosingQuotes() {
        #expect(DiagnosticsContext.scrubPaths(#""path":"/Users/bob""#) == #""path":"~""#)
    }

    @Test func scrubsUserHomePathsWithoutTouchingSystemPaths() {
        let raw = #"{"thread":"/Users/alice/Library/App","other":"/usr/bin/ditto","json":"/Users/bob"}"#
        let scrubbed = DiagnosticsContext.scrubPaths(raw)
        #expect(!scrubbed.contains("alice"))
        #expect(!scrubbed.contains("bob"))
        #expect(scrubbed.contains("~/Library/App"))
        #expect(scrubbed.contains(#""other":"/usr/bin/ditto""#))
        #expect(scrubbed.contains(#""json":"~""#))
        #expect(DiagnosticsContext.scrubPaths("/System/Library/Frameworks") == "/System/Library/Frameworks")
    }

    @Test func issueURLSurvivesSpecialCharactersRoundTrip() throws {
        let context = DiagnosticsContext(version: "1.2.3", build: "45", macOS: "27.3.0", arch: "arm64",
                                         crashFileNames: ["NetIsland-1.ips"], lastExitUnexpected: true)
        // Build a body with characters that break naive percent-encoding.
        let trickyBody = "path ~/Library a+b & c=d? e\n第二行中文"
        guard var components = URLComponents(url: context.githubIssueURL()!, resolvingAgainstBaseURL: false) else {
            Issue.record("expected components")
            return
        }
        let existing = components.queryItems ?? []
        let bodyIndex = existing.firstIndex { $0.name == "body" }!
        components.queryItems?[bodyIndex].value = trickyBody
        let url = components.url!
        #expect(url.host() == "github.com")
        let decoded = URLComponents(url: url, resolvingAgainstBaseURL: false)?
            .queryItems?.first { $0.name == "body" }?.value
        #expect(decoded == trickyBody)
        #expect(components.url!.scheme == "https")
    }

    @Test func summaryIncludesEnvironmentAndCapsLength() {
        let context = DiagnosticsContext(version: "0.4", build: "100", macOS: "27.3.0", arch: "arm64",
                                         crashFileNames: [], lastExitUnexpected: false)
        let body = context.issueBody()
        #expect(body.contains("0.4 (100)"))
        #expect(body.contains("27.3.0"))
        #expect(body.contains("arm64"))
        #expect(!body.contains("/Users/"))
        let longContext = DiagnosticsContext(version: String(repeating: "x", count: 9000),
                                             build: "1", macOS: "27.0", arch: "arm64")
        #expect(longContext.issueBody(maxLength: 500).count == 500)
    }

    @Test func feedbackBodyReflectsCleanVsUnexpectedExitAndCrashFiles() {
        let clean = DiagnosticsContext(version: "0.6", build: "20261226", macOS: "15.4.0", arch: "arm64",
                                       crashFileNames: [], lastExitUnexpected: false)
        #expect(clean.issueBody().contains("Previous session exited cleanly: Yes"))
        #expect(clean.issueBody().contains("None found locally"))

        let crashed = DiagnosticsContext(version: "0.6", build: "20261226", macOS: "27.3.0", arch: "arm64",
                                         crashFileNames: ["NetIsland-1.ips", "NetIsland-2.ips"],
                                         lastExitUnexpected: true)
        #expect(crashed.issueBody().contains("Previous session exited cleanly: No (crashed or force-quit)"))
        #expect(crashed.issueBody().contains("2 (NetIsland-1.ips, NetIsland-2.ips)"))
        #expect(clean.issueBody(chineseGuidance: false).contains("Describe what you expected"))
        #expect(clean.issueBody(chineseGuidance: false).contains("Nothing is uploaded automatically"))

        let chinese = clean.issueBody(chineseGuidance: true)
        #expect(chinese.contains("Previous session exited cleanly: Yes"))
        #expect(chinese.contains("App version: 0.6 (20261226)"))
        #expect(chinese.contains("请描述你期望发生什么"))
        #expect(chinese.contains("不会自动上传"))
        #expect(DiagnosticsContext.prefersChineseGuidance(languages: ["zh-Hans-CN", "en"]))
        #expect(!DiagnosticsContext.prefersChineseGuidance(languages: ["en-US", "zh-Hans"]))

        // File URLs with /Users/<name> must also scrub cleanly.
        let fileURLRaw = "file:///Users/alice/Desktop/NetIsland.app"
        #expect(DiagnosticsContext.scrubPaths(fileURLRaw) == "file://~/Desktop/NetIsland.app")
    }

    /// The shape of a macOS 27 `.ips` file (a one-line header and a JSON
    /// body), carrying every kind of identifier a real one carries.
    private static let crashReport = """
    {"app_name":"NetIsland","app_version":"0.6","bug_type":"309","bundleID":"com.nux.netisland","incident_id":"601FABA8-29A1-4A98-B580-311EF358FE34","name":"NetIsland-2026-12-26-103433.ips","timestamp":"2026-12-26 19:55:00.123 +0800","os_version":"macOS 27.3 (26C62)"}
    {"captureTime":"2026-12-26 19:54:33.9444 +0800","cpuType":"ARM-64","modelCode":"MacBookPro18,2","procPath":"/Users/alice/Applications/NetIsland.app/Contents/MacOS/NetIsland","userID":501,"bootSessionUUID":"5DC851C8-1C7F-43DE-8CB8-E0A6E3FB970E","crashReporterKey":"4B12C348-EBF4-D4E3-4A5E-48088DC242F8","incident":"601FABA8-29A1-4A98-B580-311EF358FE34","sleepWakeUUID":"DF30226A-7535-4B79-BC1E-4A424E4FEF42","storeInfo":{"deviceIdentifierForVendor":"55B89C4E-9F05-5CE9-BF3E-93C1B2A262D9","receiptType":"Production"},"osVersion":{"train":"macOS 27.3","build":"26C62"},"usedImages":[{"name":"NetIsland","path":"/Users/alice/Applications/NetIsland.app/Contents/MacOS/NetIsland"},{"name":"libsystem_c.dylib","path":"/usr/lib/system/libsystem_c.dylib"}],"threads":[{"id":12345,"frames":[{"imageOffset":12,"symbol":"main","imageIndex":0}]}],"exception":{"signals":"SIGTRAP"},"procStartAbsTime":13823614622264}
    """

    @Test func crashReportLosesIdentifiersAndKeepsWhatDebuggingNeeds() throws {
        let scrubbed = try #require(DiagnosticsContext.scrubbedCrashReport(Self.crashReport))
        for identifier in ["alice", "601FABA8", "5DC851C8", "4B12C348", "DF30226A", "55B89C4E",
                           "userID", "+0800"] {
            #expect(!scrubbed.contains(identifier), "\(identifier) survived redaction")
        }

        // Still two JSON documents, with everything a maintainer needs.
        let documents = scrubbed.split(separator: "\n", maxSplits: 1).map(String.init)
        #expect(documents.count == 2)
        let header = try JSONSerialization.jsonObject(with: Data(documents[0].utf8)) as? [String: Any]
        let report = try JSONSerialization.jsonObject(with: Data(documents[1].utf8)) as? [String: Any]
        #expect(header?["bundleID"] as? String == "com.nux.netisland")
        #expect(header?["app_version"] as? String == "0.6")
        #expect(header?["timestamp"] as? String == "2026-12-26 11:55:00.123 +0000")
        #expect(report?["modelCode"] as? String == "MacBookPro18,2")
        #expect(report?["cpuType"] as? String == "ARM-64")
        #expect(report?["captureTime"] as? String == "2026-12-26 11:54:33.9444 +0000")
        #expect((report?["osVersion"] as? [String: Any])?["build"] as? String == "26C62")
        #expect(report?["procStartAbsTime"] as? Int == 13_823_614_622_264)
        let images = report?["usedImages"] as? [[String: Any]]
        #expect(images?.count == 2)
        #expect(images?[0]["path"] as? String == "~/Applications/NetIsland.app/Contents/MacOS/NetIsland")
        #expect(images?[1]["path"] as? String == "/usr/lib/system/libsystem_c.dylib")
        let threads = report?["threads"] as? [[String: Any]]
        let frames = threads?.first?["frames"] as? [[String: Any]]
        #expect(frames?.first?["symbol"] as? String == "main")
    }

    @Test func crashReportTimestampsKeepTheirInstantButLoseTheZone() throws {
        func redacted(_ stamp: String) throws -> String {
            let text = "{\"a\":1}\n{\"t\":\"\(stamp)\"}"
            let scrubbed = try #require(DiagnosticsContext.scrubbedCrashReport(text))
            let body = try JSONSerialization.jsonObject(with: Data(scrubbed.split(separator: "\n", maxSplits: 1)[1].utf8))
            return try #require((body as? [String: Any])?["t"] as? String)
        }
        #expect(try redacted("2026-12-26 19:54:33.9444 +0800") == "2026-12-26 11:54:33.9444 +0000")
        // West of UTC crosses midnight forward.
        #expect(try redacted("2026-12-26 23:30:00.0000 -0500") == "2026-12-27 04:30:00.0000 +0000")
        #expect(try redacted("2026-12-26 08:00:00 +05:30") == "2026-12-26 02:30:00 +0000")
        #expect(try redacted("2026-12-26 11:00:00Z") == "2026-12-26 11:00:00 +0000")
        // No offset means nothing to hide: the value is left exactly as it was.
        #expect(try redacted("2026-12-26 11:00:00") == "2026-12-26 11:00:00")
    }

    @Test func textThatIsNotACrashReportIsRefusedNotPassedThrough() {
        // One JSON document, not two.
        #expect(DiagnosticsContext.scrubbedCrashReport(#"{"procPath":"/Users/alice/app"}"#) == nil)
        // Two lines, but the body is not JSON.
        #expect(DiagnosticsContext.scrubbedCrashReport("{\n\"/Users/alice/x\": 1,}") == nil)
        // A path, a URL: not a crash report at all.
        #expect(DiagnosticsContext.scrubbedCrashReport("/Users/alice/Library") == nil)
        #expect(DiagnosticsContext.scrubbedCrashReport("") == nil)
    }
}
