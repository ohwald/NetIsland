import Foundation
import Testing

@testable import NetIslandKit

/// The capsule's panel is the app's only menu, and its buttons are URLs —
/// which anything on the Mac can open. These tests pin what a URL may ask
/// for, and that the two requests with consequences need the token.
@Suite("Capsule actions")
struct CapsuleActionTests {
    private let token = "kB3xY9pQm2Rt7Wn4Zc1Lda"

    private func parse(_ text: String, token: String? = nil) -> CapsuleAction? {
        guard let url = URL(string: text) else { return nil }
        return CapsuleAction.parse(url, token: token ?? self.token)
    }

    @Test("Opening Settings needs no token")
    func settingsNeedsNoToken() {
        #expect(parse("netisland://settings", token: "") == .openSettings)
        #expect(parse("netisland://settings/", token: "") == .openSettings)
    }

    @Test("Lens and reset requests read as before")
    func lensAndReset() {
        #expect(parse("netisland://lens/2") == .showLens(2))
        #expect(parse("netisland://lens/next") == .nextLens)
        #expect(parse("netisland://lens") == .nextLens)
        #expect(parse("netisland://lens/next/extra") == nil)
        #expect(parse("netisland://lens/whatever") == nil)
        #expect(parse("netisland://reset/prompt") == .promptReset)
        #expect(parse("netisland://reset") == .promptReset)
        #expect(parse("netisland://reset/confirm") == .confirmReset)
        #expect(parse("netisland://reset/cancel") == .cancelReset)
        #expect(parse("netisland://reset/anything") == nil)
    }

    @Test("Quit works only with the current token")
    func quitNeedsTheToken() {
        #expect(parse("netisland://quit?k=\(token)") == .quit)
        #expect(parse("netisland://quit?k=\(token)&x=1") == .quit)
        // A guessed, stale or missing token is refused.
        #expect(parse("netisland://quit?k=wrong") == nil)
        #expect(parse("netisland://quit") == nil)
        #expect(parse("netisland://quit?k=") == nil)
        #expect(parse("netisland://quit?x=\(token)") == nil)
        // An app without a token refuses everything.
        #expect(parse("netisland://quit?k=\(token)", token: "") == nil)
        #expect(parse("netisland://quit/now?k=\(token)") == nil)
    }

    @Test("Copy names a row and works only with the current token")
    func copyNeedsTheToken() {
        #expect(parse("netisland://copy/ipv4?k=\(token)") == .copyAddress("ipv4"))
        #expect(parse("netisland://copy/public?k=\(token)") == .copyAddress("public"))
        #expect(parse("netisland://copy/ipv4") == nil)
        #expect(parse("netisland://copy?k=\(token)") == nil)
        #expect(parse("netisland://copy/?k=\(token)") == nil)
    }

    @Test("Anything else is not a capsule action")
    func otherURLsAreRefused() {
        #expect(parse("https://example.com/quit?k=\(token)") == nil)
        #expect(parse("netisland://card") == nil)
        #expect(parse("netisland://quit.evil?k=\(token)") == nil)
        #expect(parse("netisland://settings/extra") == nil)
        #expect(CapsuleAction.parse(URL(string: "netisland://settings")!, token: "") == .openSettings)
    }

    @Test("Every action builds a URL that reads back as itself")
    func roundTrip() {
        let actions: [CapsuleAction] = [
            .openSettings, .showLens(0), .showLens(3), .nextLens,
            .promptReset, .confirmReset, .cancelReset, .quit,
            .copyAddress("ipv4"), .copyAddress("ipv6"), .copyAddress("public"), .copyAddress("mac"),
        ]
        for action in actions {
            let url = action.url(token: token)
            #expect(url.scheme == "netisland", "\(action)")
            #expect(CapsuleAction.parse(url, token: token) == action, "\(action)")
        }
    }

    @Test("A token is random, URL-safe and never reused")
    func tokensAreRandom() {
        let first = CapsuleAction.makeToken()
        let second = CapsuleAction.makeToken()
        #expect(first.count == 22)
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        #expect(first.unicodeScalars.allSatisfy { allowed.contains($0) })
        #expect(first != second)
    }
}
