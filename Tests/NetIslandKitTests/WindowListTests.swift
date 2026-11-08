import CoreGraphics
import Foundation
import Testing
@testable import NetIslandKit

/// Table tests for the shared CGWindowList parse. The live query
/// (`WindowList.onScreen`) is the one line that touches the window server;
/// everything a consumer can get wrong is here.
struct WindowListTests {
    // The bounds dict is pinned to [String: CGFloat] because that is the
    // shape a bridged CFDictionary delivers; a [String: Double] literal
    // would fail the parse's conditional cast, as this test's first run
    // proved.
    private let full: [String: Any] = [
        kCGWindowLayer as String: 25,
        kCGWindowBounds as String: ["X": 1100.0, "Y": 0.0, "Width": 36.0, "Height": 24.0] as [String: CGFloat],
        kCGWindowNumber as String: 412,
    ]

    @Test func parsesFrameLayerNumber() {
        let entry = WindowList.parse(full)
        #expect(entry != nil)
        #expect(entry?.frame == CGRect(x: 1100, y: 0, width: 36, height: 24))
        #expect(entry?.layer == 25)
        #expect(entry?.number == 412)
    }

    @Test func missingBoundsKeysDefaultToZero() {
        var partial = full
        partial[kCGWindowBounds as String] = ["X": 512.0] as [String: CGFloat]
        let entry = WindowList.parse(partial)
        #expect(entry?.frame == CGRect(x: 512, y: 0, width: 0, height: 0))
    }

    @Test func dropsEntriesWithoutLayer() {
        var broken = full
        broken.removeValue(forKey: kCGWindowLayer as String)
        #expect(WindowList.parse(broken) == nil)
    }

    @Test func dropsEntriesWithoutBounds() {
        var broken = full
        broken.removeValue(forKey: kCGWindowBounds as String)
        #expect(WindowList.parse(broken) == nil)
    }

    @Test func dropsEntriesWithoutWindowNumber() {
        // The dodge keys its exclusion on the window number, so an entry
        // without one must not survive the parse.
        var broken = full
        broken.removeValue(forKey: kCGWindowNumber as String)
        #expect(WindowList.parse(broken) == nil)
    }

    @Test func listParseDropsBrokenEntriesKeepsGood() {
        var broken = full
        broken.removeValue(forKey: kCGWindowNumber as String)
        let list = [broken, full, [:]]
        let parsed = WindowList.parse(list)
        #expect(parsed.count == 1)
        #expect(parsed.first?.number == 412)
    }

    @Test func emptyListParsesEmpty() {
        #expect(WindowList.parse([]).isEmpty)
    }
}
