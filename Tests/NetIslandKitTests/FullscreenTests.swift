import CoreGraphics
import Foundation
import Testing
@testable import NetIslandKit

struct FullscreenTests {
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)

    @Test func fullscreenWindowCoversScreen() {
        let windows: [WindowList.Entry] = [
            (CGRect(x: 0, y: 25, width: 1512, height: 35), 25, 7), // our panel, status-bar layer
            (CGRect(x: 0, y: 0, width: 1512, height: 982), 0, 3),  // fullscreen app
        ]
        #expect(Fullscreen.covered(windows: windows, screenTopLeftFrame: screen))
    }

    @Test func partialWindowIsNotFullscreen() {
        let windows: [WindowList.Entry] = [
            (CGRect(x: 0, y: 0, width: 1512, height: 900), 0, 3), // leaves 82 pt uncovered
        ]
        #expect(!Fullscreen.covered(windows: windows, screenTopLeftFrame: screen))
    }

    @Test func higherLayerWindowsDoNotCount() {
        let windows: [WindowList.Entry] = [
            (CGRect(x: 0, y: 0, width: 1512, height: 982), 25, 7), // our layer only
        ]
        #expect(!Fullscreen.covered(windows: windows, screenTopLeftFrame: screen))
    }

    @Test func splitViewDoesNotHideTheIsland() {
        // Split-screen fills the screen with two half-width windows — no
        // single window covers the whole screen, so the island stays put
        // (user requirement: split view shows it normally in the menu bar).
        let half = CGRect(x: 0, y: 0, width: 756, height: 982)
        let other = CGRect(x: 756, y: 0, width: 756, height: 982)
        let windows: [WindowList.Entry] = [
            (half, 0, 3), (other, 0, 4),
        ]
        #expect(!Fullscreen.covered(windows: windows, screenTopLeftFrame: screen))
    }

    @Test func onePixelTolerance() {
        let windows: [WindowList.Entry] = [
            (CGRect(x: 0, y: 1, width: 1512, height: 981), 0, 3),
        ]
        #expect(Fullscreen.covered(windows: windows, screenTopLeftFrame: screen))
    }
}
