import CoreGraphics
import Testing
import NetIslandKit

/// The whole overflow verdict matrix, without launching the app. These are
/// the 11 assertions that used to live in the in-process SelfTest — the
/// S-029 pill regression is the case a table test would have caught before
/// commit. Golden coordinates come from the live CGWindowList probe in
/// `NotchGeometryTests`: island at -1112..-828, leftmost icon -684 collapsed
/// vs -1310 expanded.
@Suite struct MenuBarOverflowTests {

    @Test func identifiesTheSystemToggle() {
        #expect(MenuBarOverflow.isOverflowToggle("menu-bar-overflow-indicator"))
        #expect(MenuBarOverflow.isOverflowToggle("menu-bar-overflow-indicator-expanded"))
        #expect(!MenuBarOverflow.isOverflowToggle("third-party-toggle"))
        #expect(!MenuBarOverflow.isOverflowToggle("other-button"))
    }

    @Test func expandedIdentifierCarriesTheSuffix() {
        #expect(!MenuBarOverflow.isExpanded(identifier: "menu-bar-overflow-indicator"))
        #expect(MenuBarOverflow.isExpanded(identifier: "menu-bar-overflow-indicator-expanded"))
        #expect(!MenuBarOverflow.isExpanded(identifier: "other-button"))
        #expect(!MenuBarOverflow.isExpanded(identifier: ""))
    }

    @Test func anyExpandedLooksAcrossEveryDisplay() {
        #expect(!MenuBarOverflow.anyExpanded(in: []))
        #expect(!MenuBarOverflow.anyExpanded(in: [
            "menu-bar-overflow-indicator", "menu-bar-overflow-indicator"]))
        #expect(MenuBarOverflow.anyExpanded(in: [
            "menu-bar-overflow-indicator", "menu-bar-overflow-indicator-expanded"]))
        #expect(!MenuBarOverflow.anyExpanded(in: ["third-party-toggle", "other-button"]))
    }

    @Test func iconPositionUsesGlobalCoordinates() {
        let threshold: CGFloat = -1112
        #expect(MenuBarOverflow.iconsReachLeft(of: threshold, leftmostIconX: nil) == nil)
        #expect(MenuBarOverflow.iconsReachLeft(of: threshold, leftmostIconX: -684) == false)
        #expect(MenuBarOverflow.iconsReachLeft(of: threshold, leftmostIconX: -1310) == true)
        #expect(MenuBarOverflow.iconsReachLeft(of: threshold, leftmostIconX: threshold) == false)
    }

    @Test func hideDecisionCoversTheWholeMatrix() {
        // Collapsed and clear: show the speeds.
        #expect(!MenuBarOverflow.shouldHideSpeeds(
            toggleExpanded: false, iconsIntrude: false, isPill: false))
        // Any display's toggle expanded: hide.
        #expect(MenuBarOverflow.shouldHideSpeeds(
            toggleExpanded: true, iconsIntrude: false, isPill: false))
        // Icons physically reached the island: hide.
        #expect(MenuBarOverflow.shouldHideSpeeds(
            toggleExpanded: false, iconsIntrude: true, isPill: false))
        // Unreadable AX tree is never a reason to hide.
        #expect(!MenuBarOverflow.shouldHideSpeeds(
            toggleExpanded: false, iconsIntrude: nil, isPill: false))
    }

    @Test func pillNeverHidesOnAGeometricHint() {
        // S-029 regression: the pill sits mid-screen with the whole icon run
        // to its left, so a leftmost-icon comparison is always true there.
        #expect(!MenuBarOverflow.shouldHideSpeeds(
            toggleExpanded: false, iconsIntrude: true, isPill: true))
        #expect(!MenuBarOverflow.shouldHideSpeeds(
            toggleExpanded: false, iconsIntrude: nil, isPill: true))
        // A real toggle expansion still wins on the pill.
        #expect(MenuBarOverflow.shouldHideSpeeds(
            toggleExpanded: true, iconsIntrude: nil, isPill: true))
    }
}
