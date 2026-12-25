import Foundation
import Testing
@testable import NetIslandKit

@Suite struct DiagnosticsReportTests {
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
}
