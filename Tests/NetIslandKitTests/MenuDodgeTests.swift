import CoreGraphics
import Foundation
import Testing
@testable import NetIslandKit

struct MenuDodgeTests {
    private let notchLeft: CGFloat = 646   // aux-left ends
    private let notchRight: CGFloat = 866  // aux-right begins
    private let screenFrame = CGRect(x: 0, y: 0, width: 1512, height: 982)

    private func window(_ x: CGFloat, _ width: CGFloat, layer: Int = 25, number: Int = 2) -> (frame: CGRect, layer: Int, number: Int) {
        (CGRect(x: x, y: 0, width: width, height: 24), layer, number)
    }

    @Test func emptyBarMeansNoDodge() {
        let extents = MenuDodge.extents(notchLeft: notchLeft, notchRight: notchRight,
                                        screenFrame: screenFrame, bandHeight: 32,
                                        windows: [], excluding: nil)
        #expect(extents.left == 0 && extents.right == 0)
    }

    @Test func statusItemRightOfNotchIsMeasured() {
        // Icon at 866..910: occupies 44 pt past the notch's right edge.
        let windows = [window(866, 44)]
        let extents = MenuDodge.extents(notchLeft: notchLeft, notchRight: notchRight,
                                        screenFrame: screenFrame, bandHeight: 32,
                                        windows: windows, excluding: nil)
        #expect(extents.right == 44)
    }

    @Test func overlappingRunTakesFarthestEdge() {
        let windows = [window(866, 44), window(900, 60)]
        let extents = MenuDodge.extents(notchLeft: notchLeft, notchRight: notchRight,
                                        screenFrame: screenFrame, bandHeight: 32,
                                        windows: windows, excluding: nil)
        #expect(extents.right == 94) // 900 + 60 - 866
    }

    @Test func ownWindowAndMenuBackdropExcluded() {
        // Our panel (number 1) sits at the notch; the menu-bar backdrop is
        // full-width. Neither may contribute.
        let windows: [(frame: CGRect, layer: Int, number: Int)] = [
            (CGRect(x: 646, y: 0, width: 354, height: 32), 25, 1), // ours
            (CGRect(x: 0, y: 0, width: 1512, height: 32), 25, 9),  // backdrop
        ]
        let extents = MenuDodge.extents(notchLeft: notchLeft, notchRight: notchRight,
                                        screenFrame: screenFrame, bandHeight: 32,
                                        windows: windows, excluding: 1)
        #expect(extents.right == 0 && extents.left == 0)
    }

    @Test func leftSideMeasuredTowardAppMenus() {
        let windows = [window(600, 40)] // 640 < 646: ends 6 pt left of the notch
        let extents = MenuDodge.extents(notchLeft: notchLeft, notchRight: notchRight,
                                        screenFrame: screenFrame, bandHeight: 32,
                                        windows: windows, excluding: nil)
        #expect(extents.left == 6)
    }

    @Test func iconsOnOtherDisplaysExcluded() {
        // A status item on ANOTHER display (a negative-x screen) must not
        // push this screen's flanks — the cross-display bug.
        let windows = [window(-1200, 44)]
        let extents = MenuDodge.extents(notchLeft: notchLeft, notchRight: notchRight,
                                        screenFrame: screenFrame, bandHeight: 32,
                                        windows: windows, excluding: nil)
        #expect(extents.right == 0 && extents.left == 0)
    }

    @Test func fullHeightWindowsExcluded() {
        // A fullscreen-app window covers the band too but is not a status item.
        let windows: [(frame: CGRect, layer: Int, number: Int)] = [
            (CGRect(x: 866, y: 0, width: 700, height: 982), 25, 3),
        ]
        let extents = MenuDodge.extents(notchLeft: notchLeft, notchRight: notchRight,
                                        screenFrame: screenFrame, bandHeight: 32,
                                        windows: windows, excluding: nil)
        #expect(extents.right == 0)
    }
}
