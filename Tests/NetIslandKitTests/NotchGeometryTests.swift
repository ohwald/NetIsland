import CoreGraphics
import Testing
import NetIslandKit

/// Golden values measured with CGWindowList + NSScreen on 2026-11-06: the
/// built-in notched display was SECONDARY at -1496..0 and the island window
/// read x=-1112..-828, y=0, w=284. The primary (notchless) display was
/// 0..1920 and the pill landed at x=860..1060, y=8. Keeping these numbers
/// here is what four past geometry bugs never had: a test seam.
@Suite struct NotchGeometryTests {
    private let metrics = NotchGeometry.Metrics(
        flank: 84, clearance: 60,
        pillWidth: 200, pillHeight: 28, pillTopMargin: 8,
        cardWidth: 340, cardHeight: 468)

    private func secondaryNotched() -> NotchGeometry {
        NotchGeometry(
            screenFrame: CGRect(x: -1496, y: 113, width: 1496, height: 967),
            leftArea: CGRect(x: -1496, y: 1052.5, width: 668, height: 27.5),
            rightArea: CGRect(x: -668, y: 1052.5, width: 668, height: 27.5),
            topInset: 27.5,
            metrics: metrics)
    }

    private func primaryNotchless() -> NotchGeometry {
        NotchGeometry(
            screenFrame: CGRect(x: 0, y: 0, width: 1920, height: 1080),
            leftArea: nil, rightArea: nil, topInset: 0,
            metrics: metrics)
    }

    @Test func leftOnlyFrameMatchesLiveWindowMeasurement() {
        let f = secondaryNotched().islandFrame(slot: 56, dodge: 0, leftOnly: true)
        #expect(f?.origin.x == -1112)
        #expect(f?.origin.y == 1052.5)
        #expect(f?.width == 284)
        #expect(f?.height == 27.5)
        // Past bug: the up-cluster used to be drawn inside the physical
        // cutout and swallowed by the housing. The panel's right edge must
        // stay at or left of the cutout's left edge (-828).
        #expect((f?.maxX ?? .infinity) <= -827)
    }

    @Test func notchFrameIsExactlyTheCutoutBand() {
        // The expand/collapse spring's anchor: black on the housing, so a
        // shape may appear or vanish here unseen. The cutout spans
        // -828..-668 at the strip's y and height.
        let f = secondaryNotched().notchFrame()
        #expect(f?.origin.x == -828)
        #expect(f?.width == 160)
        #expect(f?.origin.y == 1052.5)
        #expect(f?.height == 27.5)
    }

    @Test func notchFrameNilWithoutANotch() {
        #expect(primaryNotchless().notchFrame() == nil)
    }

    @Test func twoSidedFrameSpansTheCutout() {
        let f = secondaryNotched().islandFrame(slot: 56, dodge: 0, leftOnly: false)
        #expect(f?.origin.x == -968)
        #expect(f?.width == 384)
        #expect(f?.maxX == -584) // past the cutout's right edge (-668)
    }

    @Test func dodgeWidensOnlyTheTwoSidedFrame() {
        let g = secondaryNotched()
        #expect(g.islandFrame(slot: 56, dodge: 40, leftOnly: false)?.width == 424)
        // Left-only is pinned by clearance, not by the measured icon run.
        #expect(g.islandFrame(slot: 56, dodge: 40, leftOnly: true)?.width == 284)
    }

    @Test func slotWidensBothModesAndMovesTheAnchor() {
        let g = secondaryNotched()
        let left = g.islandFrame(slot: 100, dodge: 0, leftOnly: true)
        #expect(left?.width == 328)
        #expect(left?.origin.x == -1156)
        let two = g.islandFrame(slot: 100, dodge: 0, leftOnly: false)
        #expect(two?.width == 428)
        #expect(two?.origin.x == -1012)
    }

    @Test func noNotchOrUnusableAreasYieldNoIslandFrame() {
        #expect(primaryNotchless().islandFrame(slot: 56, dodge: 0, leftOnly: true) == nil)
        var g = secondaryNotched()
        g.leftArea = nil
        #expect(g.islandFrame(slot: 56, dodge: 0, leftOnly: true) == nil)
        g = secondaryNotched()
        g.rightArea = nil
        #expect(g.islandFrame(slot: 56, dodge: 0, leftOnly: true) == nil)
        // A degenerate notch (too narrow) must not produce a frame.
        g = secondaryNotched()
        g.leftArea = CGRect(x: -1496, y: 1052.5, width: 740, height: 27.5)
        g.rightArea = CGRect(x: -756, y: 1052.5, width: 740, height: 27.5)
        #expect(g.islandFrame(slot: 56, dodge: 0, leftOnly: true) == nil)
    }

    @Test func pillAndCardFramesMatchLiveMeasurement() {
        let g = primaryNotchless()
        let pill = g.pillFrame()
        #expect(pill.origin.x == 860)
        #expect(pill.origin.y == 1044)
        #expect(pill.width == 200)
        #expect(pill.height == 28)
        let card = g.expandedFrame()
        #expect(card.origin.x == 790)
        #expect(card.origin.y == 612)
        #expect(card.width == 340)
        #expect(card.height == 468)
    }

    @Test func fittedCardHeightIsContentPlusChromeRoundedUp() {
        // User report 2026-12-27: eight interface rows overflowed the fixed
        // card and a scrollbar showed. The fitted card is the measured
        // scroll content + the footer block + their spacing + the padding
        // above and below + the notch band.
        let fitted = NotchGeometry.fittedCardHeight(
            content: 560.4, footer: 23.2, island: 32, padding: 20,
            spacing: 12, max: .greatestFiniteMagnitude)
        // 560.4 + 23.2 + 12 + 40 + 32 = 667.6 → the next 4 pt line.
        #expect(fitted == 668)
        // Already on the grid: no extra band.
        let exact = NotchGeometry.fittedCardHeight(
            content: 548.8, footer: 23.2, island: 32, padding: 20,
            spacing: 12, max: .greatestFiniteMagnitude)
        #expect(exact == 656)
    }

    @Test func fittedCardHeightNeverStopsShortOfItsContent() {
        // Text heights are fractional; every fraction must round the
        // scroll area to at least the content, never under it (an
        // under-fit is exactly the scrollbar this function exists to end).
        for fraction in stride(from: 0.0, through: 0.99, by: 0.01) {
            let content = 500 + fraction
            let fitted = NotchGeometry.fittedCardHeight(
                content: content, footer: 23.2, island: 32, padding: 20,
                spacing: 12, max: .greatestFiniteMagnitude)
            let scrollArea = fitted - 23.2 - 12 - 40 - 32
            #expect(scrollArea >= content - 0.000001)
            #expect(fitted.truncatingRemainder(dividingBy: 4) == 0)
        }
    }

    @Test func fittedCardHeightStopsAtTheScreensRoom() {
        // More content than the screen has room for: the card caps and the
        // content scrolls — the one case a scroller is honest.
        let capped = NotchGeometry.fittedCardHeight(
            content: 900, footer: 23.2, island: 32, padding: 20,
            spacing: 12, max: 852)
        #expect(capped == 852)
        // Under the cap the content decides.
        let roomy = NotchGeometry.fittedCardHeight(
            content: 560.4, footer: 23.2, island: 32, padding: 20,
            spacing: 12, max: 852)
        #expect(roomy == 668)
    }

    @Test func layoutDecisionFallsBackToLeftOnlyWhenIconsDoNotFit() {
        let g = secondaryNotched()
        let cutoutRight: CGFloat = -668
        // No measurable icons (27.2 composites them into MenuBarAgent):
        // stay in the safe left-only state.
        let idle = g.layoutDecision(occupied: 0, leadingGap: .infinity,
                                    notchRight: cutoutRight)
        #expect(idle.leftOnly == true && idle.dodge == 0)
        // A run starting far from the cutout: hug the gap, no dodge.
        let hug = g.layoutDecision(occupied: 200, leadingGap: 100,
                                   notchRight: cutoutRight)
        #expect(hug.leftOnly == false && hug.dodge == 0)
        // A measurable run that fits: dodge past it.
        let dodge = g.layoutDecision(occupied: 100, leadingGap: 20,
                                     notchRight: cutoutRight)
        #expect(dodge.leftOnly == false && dodge.dodge == 108)
        // A run wider than the available space: back to left-only.
        let tooWide = g.layoutDecision(occupied: 3000, leadingGap: 20,
                                       notchRight: cutoutRight)
        #expect(tooWide.leftOnly == true && tooWide.dodge == 0)
    }

    @Test func dodgeBudgetUsesTheScreensRightEdgeNotItsWidth() {
        // secondaryNotched() spans -1496..0; the cutout's right edge is
        // -668, so the real space right of it is 668 - 84 (flank) = 584 pt.
        // The old `screenFrame.width - notchRight` read
        // 1496 - (-668) - 84 = 2080 pt, so a 1000 pt status-icon run
        // wrongly flipped the layout to two-sided and put the ↑ flank on
        // top of the cloned menu-bar items.
        let decision = secondaryNotched().layoutDecision(
            occupied: 1000, leadingGap: 20, notchRight: -668)
        #expect(decision.leftOnly == true)
        #expect(decision.dodge == 0)
    }

    @Test func longIconRunKeepsLeftOnlyInsteadOfDriftingThePanel() {
        // Live 2026-11-06, single built-in display, Accessibility granted:
        // two status icons at 1048..1123 and 1197..1295 gave occupied 338.5
        // and leadingGap 91.5 (just under the 92 pt hug threshold). The old
        // rule returned dodge 346.5, producing a 756 pt panel at 631..1387
        // whose ↑ cluster overlapped the other menu-bar speed widgets. It
        // engaged only ~10 s after launch (5 s timer x 2 confirmations), so
        // the speeds visibly "drifted" from their original position.
        let g = NotchGeometry(
            screenFrame: CGRect(x: 0, y: 0, width: 1728, height: 1117),
            leftArea: CGRect(x: 0, y: 1085, width: 771.5, height: 32),
            rightArea: CGRect(x: 956.5, y: 1085, width: 771.5, height: 32),
            topInset: 32,
            metrics: metrics)
        let long = g.layoutDecision(occupied: 338.5, leadingGap: 91.5,
                                    notchRight: 956.5)
        #expect(long.leftOnly == true)
        #expect(long.dodge == 0)
        // A compact run still dodges, so the feature is not simply disabled.
        let compact = g.layoutDecision(occupied: 100, leadingGap: 20,
                                       notchRight: 956.5)
        #expect(compact.leftOnly == false)
        #expect(compact.dodge == 108)
    }

    @Test func dodgeBudgetIsUnchangedOnThePrimaryDisplay() {
        // On a primary display maxX == width, so the fix must be a no-op
        // there: 1496 - 668 - 84 = 744 pt. Use a COMPACT run: a long run
        // now falls back to left-only on every display, so pinning
        // a 600 pt dodge here would freeze the very behaviour that drifted
        // the panel onto other menu-bar widgets. The budget is unchanged.
        let primary = NotchGeometry(
            screenFrame: CGRect(x: 0, y: 0, width: 1496, height: 967),
            leftArea: CGRect(x: 0, y: 939.5, width: 668, height: 27.5),
            rightArea: CGRect(x: 668, y: 939.5, width: 668, height: 27.5),
            topInset: 27.5,
            metrics: metrics)
        let decision = primary.layoutDecision(
            occupied: 100, leadingGap: 20, notchRight: 668)
        #expect(decision.leftOnly == false)
        #expect(decision.dodge == 108)
    }

    @Test func gapRangeMatchesPassThroughGap() {
        let gap = NotchGeometry.gapRange(width: 284, dodge: 40, flank: 84)
        #expect(gap.lowerBound == 160)
        #expect(gap.upperBound == 200)
        let idle = NotchGeometry.gapRange(width: 284, dodge: 0, flank: 84)
        #expect(idle.lowerBound == 200 && idle.upperBound == 200)
        // A dodge wider than the free space clamps at zero, not negative.
        let clamped = NotchGeometry.gapRange(width: 100, dodge: 200, flank: 84)
        #expect(clamped.lowerBound == 0 && clamped.upperBound == 200)
    }

    @Test func pillModeFollowsWhetherTheScreenHasAnIslandFrame() {
        // Notched placement on a screen that yields an island frame: island.
        #expect(!NotchGeometry.usesPill(placementNotched: true, islandFrameAvailable: true))
        // Notched placement on a notchless fallback screen: stay on the pill.
        // `notchScreen` falls back to the main display, so a screen-parameter
        // refresh used to flip `model.pill` to false while the window stayed
        // pill-sized.
        #expect(NotchGeometry.usesPill(placementNotched: true, islandFrameAvailable: false))
        // Main-display placement is always the pill, notch or not.
        #expect(NotchGeometry.usesPill(placementNotched: false, islandFrameAvailable: true))
        #expect(NotchGeometry.usesPill(placementNotched: false, islandFrameAvailable: false))
        #expect(primaryNotchless().islandFrame(slot: 0, dodge: 0, leftOnly: true) == nil)
        #expect(secondaryNotched().islandFrame(slot: 0, dodge: 0, leftOnly: true) != nil)
    }
}
