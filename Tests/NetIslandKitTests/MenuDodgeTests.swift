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

/// Table tests for the tick cadence: the coordinate flip, the AX × legacy
/// merge and the two-confirmation debounce — the pipeline whose bugs lived
/// in the controller unreachable by any test surface (FIXLOG 45, S-030).
/// Geometry matches the NotchGeometryTests golden: the notched display is
/// SECONDARY at -1496..0, the primary notchless display is 0..1920×1080, so
/// the flip reference is 1080. AX/legacy frames are TOP-LEFT-origin, as the
/// real adapters report them.
@Suite struct MenuDodgeTickTests {
    private let geometry = NotchGeometry(
        screenFrame: CGRect(x: -1496, y: 113, width: 1496, height: 967),
        leftArea: CGRect(x: -1496, y: 1052.5, width: 668, height: 27.5),
        rightArea: CGRect(x: -668, y: 1052.5, width: 668, height: 27.5),
        topInset: 27.5,
        metrics: NotchGeometry.Metrics(
            flank: 84, clearance: 60,
            pillWidth: 200, pillHeight: 28, pillTopMargin: 8,
            cardWidth: 340, cardHeight: 468))

    /// A status icon on THIS screen, right of the cutout, in top-left coords.
    private func icon(_ minX: CGFloat, _ width: CGFloat) -> CGRect {
        CGRect(x: minX, y: 0, width: width, height: 24)
    }

    private func tick(_ dodge: inout MenuDodge, icons: [CGRect],
                      windows: [WindowList.Entry] = [], eligible: Bool = true) -> MenuDodge.Plan {
        dodge.tick(MenuDodge.Context(
            eligible: eligible, geometry: geometry, primaryHeight: 1080,
            ownWindow: 1, axIcons: icons, legacyWindows: windows))
    }

    @Test func emptyBarEngagesLeftOnlyImmediately() {
        var dodge = MenuDodge()
        #expect(tick(&dodge, icons: []) == .apply(dodge: 0, leftOnly: true, width: .medium))
    }

    @Test func twoSidedNeedsTwoIdenticalTicks() {
        // Icon at -600..-544: after the flip it sits in the menu-bar band;
        // occupied = 124, leadingGap = 68, available = 584 → dodge = 132.
        let icons = [icon(-600, 56)]
        var dodge = MenuDodge()
        #expect(tick(&dodge, icons: icons) == .hold)
        #expect(tick(&dodge, icons: icons) == .apply(dodge: 132, leftOnly: false, width: .medium))
    }

    @Test func liveActivityPillVoidsTheHug() {
        // Live probe 2026-11-24: the system's Live Activity pill sits at
        // notchRight+34 — leadingGap 34 < flank+8, so the hug branch (dodge
        // 0, the ↑ cluster parked beside the notch) must never fire; the
        // run dodges past it instead (111 + 8 = 119, under the two-flank cap).
        let pill = icon(-634, 77)
        var dodge = MenuDodge()
        #expect(tick(&dodge, icons: [pill]) == .hold)
        #expect(tick(&dodge, icons: [pill]) == .apply(dodge: 119, leftOnly: false, width: .medium))
    }

    @Test func pillWithFarIconsGoesLeftOnlyImmediately() {
        // The live bar on 2026-11-24: pill at notchRight+34, real icons
        // ~254 out → occupied 292.5 breaches the two-flank cap. Entering
        // left-only is immediate (safe): the pill and icons stay untouched,
        // both clusters sit left of the cutout while the pill shows.
        let pill = icon(-634, 77)
        let far = icon(-414, 38.5)
        var dodge = MenuDodge()
        #expect(tick(&dodge, icons: [pill, far]) == .apply(dodge: 0, leftOnly: true, width: .medium))
    }

    @Test func legacyLayer25WindowsFeedTheSameMerge() {
        // No AX answer (macOS 27 composites the icons): the layer-25 scan
        // measures occupied, but only AX can measure the LEADING GAP — so
        // the legacy path's infinite gap lands in the hug branch: two-sided
        // with dodge 0, never dodge-past. Pinned as today's behavior;
        // changing it would be a decision, not a refactor.
        let windows: [WindowList.Entry] = [(icon(-600, 56), 25, 9)]
        var dodge = MenuDodge()
        #expect(tick(&dodge, icons: [], windows: windows) == .hold)
        #expect(tick(&dodge, icons: [], windows: windows) == .apply(dodge: 0, leftOnly: false, width: .medium))
    }

    @Test func mergeTakesTheFarthestOccupiedEdge() {
        // AX sees one icon, the legacy scan sees another farther right:
        // occupied = 158 → dodge = 166, still under the two-flank cap.
        let windows: [WindowList.Entry] = [(icon(-544, 34), 25, 9)]
        var dodge = MenuDodge()
        #expect(tick(&dodge, icons: [icon(-600, 56)], windows: windows) == .hold)
        #expect(tick(&dodge, icons: [icon(-600, 56)], windows: windows)
                == .apply(dodge: 166, leftOnly: false, width: .medium))
    }

    @Test func ineligibleTickFreezesTheDebounce() {
        // The controller's guard (card open, pill, dodge off) must not
        // advance or reset the pending count: icons → ineligible → icons
        // still applies on the third eligible tick.
        let icons = [icon(-600, 56)]
        var dodge = MenuDodge()
        #expect(tick(&dodge, icons: icons) == .hold)
        #expect(tick(&dodge, icons: [], eligible: false) == .hold)
        #expect(tick(&dodge, icons: icons) == .apply(dodge: 132, leftOnly: false, width: .medium))
    }

    @Test func overWideRunHugsAtCompactInstead() {
        // The S-030 cap kills the medium dodge-past (300 ≫ two flanks) and
        // the hug (gap 68 < 92) — but the COMPACT hug threshold is only 64,
        // so the ladder finds a compact straddle that parks the small
        // flank in the gap. Still debounced (straddle from fresh state).
        let icons = [icon(-600, 300)]
        var dodge = MenuDodge()
        #expect(tick(&dodge, icons: icons) == .hold)
        #expect(tick(&dodge, icons: icons) == .apply(dodge: 0, leftOnly: false, width: .compact))
    }

    @Test func wideLeadingGapHugsInsteadOfDodging() {
        // Icon far from the cutout (gap 268 ≥ flank + 8): the flank lands
        // in the gap, dodge 0 — still a two-sided layout, still debounced.
        let icons = [icon(-400, 20)]
        var dodge = MenuDodge()
        #expect(tick(&dodge, icons: icons) == .hold)
        #expect(tick(&dodge, icons: icons) == .apply(dodge: 0, leftOnly: false, width: .medium))
    }

    @Test func leavingLeftOnlyRequiresTwoConfirmations() {
        // Safe state first, then icons appear: one fitting tick holds, a
        // blip with a different dodge restarts the count, only two
        // consecutive identical measurements engage. The blip run is kept
        // under the two-flank cap (occupied 160 + 8 = 168): above it the
        // decision would fall straight back to left-only.
        var dodge = MenuDodge()
        #expect(tick(&dodge, icons: []) == .apply(dodge: 0, leftOnly: true, width: .medium))
        #expect(tick(&dodge, icons: [icon(-600, 56)]) == .hold)
        #expect(tick(&dodge, icons: [icon(-600, 56), icon(-540, 32)]) == .hold)
        #expect(tick(&dodge, icons: [icon(-600, 56), icon(-540, 32)])
                == .apply(dodge: 168, leftOnly: false, width: .medium))
    }

    @Test func engagedTwoSidedReappliesEverySecondTick() {
        // Documented cadence: after engaging, the next identical tick
        // records pending again (hold) and the following one re-applies —
        // a same-frame setFrame, invisible but pinned so a change is a
        // decision, not an accident.
        let icons = [icon(-600, 56)]
        var dodge = MenuDodge()
        _ = tick(&dodge, icons: icons)
        #expect(tick(&dodge, icons: icons) == .apply(dodge: 132, leftOnly: false, width: .medium))
        #expect(tick(&dodge, icons: icons) == .hold)
        #expect(tick(&dodge, icons: icons) == .apply(dodge: 132, leftOnly: false, width: .medium))
    }
}

/// Table tests for the left-flank guard (S-034): the frontmost app's menu
/// run vs the island's left edge. Fixture mapping — cutout left = -828; the
/// live 335 pt ZCode run ends 436.5 pt left of the cutout → -1264.5 here;
/// a synthetic 900 pt run ends 128.5 pt RIGHT of the cutout → -699.5 (the
/// guard is defensive: the system never lets menus cross the notch).
@Suite struct MenuDodgeMenuGuardTests {
    /// Same golden geometry as MenuDodgeTickTests: notched display SECONDARY
    /// at -1496..0, primary notchless 0..1920×1080, cutout -828..-668.
    private let geometry = NotchGeometry(
        screenFrame: CGRect(x: -1496, y: 113, width: 1496, height: 967),
        leftArea: CGRect(x: -1496, y: 1052.5, width: 668, height: 27.5),
        rightArea: CGRect(x: -668, y: 1052.5, width: 668, height: 27.5),
        topInset: 27.5,
        metrics: NotchGeometry.Metrics(
            flank: 84, clearance: 60,
            pillWidth: 200, pillHeight: 28, pillTopMargin: 8,
            cardWidth: 340, cardHeight: 468))

    private func tickWithMenus(_ dodge: inout MenuDodge, icons: [CGRect],
                               menuRunEnd: CGFloat?) -> MenuDodge.Plan {
        dodge.tick(MenuDodge.Context(
            eligible: true, geometry: geometry, primaryHeight: 1080,
            ownWindow: 1, axIcons: icons, legacyWindows: [],
            slot: 56, menuRunEnd: menuRunEnd, menuClearance: 16))
    }

    @Test func collidingMenuRunStepsDownToCompactLeftOnly() {
        // Left-only at the preferred rung (medium) puts the left edge at
        // -1112, under a run ending at -1100 (+16 clearance) — but the
        // COMPACT rung's left edge (-1056) still clears, so the ladder
        // steps down instead of suppressing. Narrowing is safe: first tick.
        var dodge = MenuDodge()
        #expect(tickWithMenus(&dodge, icons: [], menuRunEnd: -1100)
                == .apply(dodge: 0, leftOnly: true, width: .compact))
    }

    @Test func clearingMenuRunKeepsLeftOnly() {
        // The live 335 pt ZCode run translated into fixture space ends far
        // left of the island's left edge — no constraint, left-only applies.
        var dodge = MenuDodge()
        #expect(tickWithMenus(&dodge, icons: [], menuRunEnd: -1264.5)
                == .apply(dodge: 0, leftOnly: true, width: .medium))
    }

    @Test func synthetic900ptRunSuppresses() {
        var dodge = MenuDodge()
        #expect(tickWithMenus(&dodge, icons: [], menuRunEnd: -699.5) == .suppress)
    }

    @Test func collidingMenusSuppressEvenAtTheCompactRung() {
        // The right side fits (hug), but the run ends at -940 — with the
        // 16 pt clearance the island's left edge must stay at or under
        // -924−. Even the compact straddle (-940) and the compact
        // left-only (-1056) sit right of that: every rung blocked, so the
        // flanks still yield entirely.
        let icons = [CGRect(x: -600, y: 0, width: 56, height: 24)]
        var dodge = MenuDodge()
        #expect(tickWithMenus(&dodge, icons: icons, menuRunEnd: -940) == .suppress)
    }

    @Test func clearingMenusReleaseSuppressThroughTheDebounce() {
        // Suppress resets the debounce; after the run clears, two-sided
        // needs its two confirming ticks again.
        let icons = [CGRect(x: -600, y: 0, width: 56, height: 24)]
        var dodge = MenuDodge()
        #expect(tickWithMenus(&dodge, icons: icons, menuRunEnd: -940) == .suppress)
        #expect(tickWithMenus(&dodge, icons: icons, menuRunEnd: nil) == .hold)
        #expect(tickWithMenus(&dodge, icons: icons, menuRunEnd: nil)
                == .apply(dodge: 132, leftOnly: false, width: .medium))
    }

    @Test func unreadableMenusFailOpen() {
        // nil menuRunEnd = no left constraint: the right-side decision stands.
        var dodge = MenuDodge()
        #expect(tickWithMenus(&dodge, icons: [], menuRunEnd: nil)
                == .apply(dodge: 0, leftOnly: true, width: .medium))
    }
}
/// Table tests for the S-033 safety ladder: width rungs, position
/// preferences and the width-aware debounce. Same golden geometry as
/// MenuDodgeTickTests (cutout -828..-668, screen -1496..0, primary 1080).
@Suite struct MenuDodgeLadderTests {
    private let geometry = NotchGeometry(
        screenFrame: CGRect(x: -1496, y: 113, width: 1496, height: 967),
        leftArea: CGRect(x: -1496, y: 1052.5, width: 668, height: 27.5),
        rightArea: CGRect(x: -668, y: 1052.5, width: 668, height: 27.5),
        topInset: 27.5,
        metrics: NotchGeometry.Metrics(
            flank: 84, clearance: 60,
            pillWidth: 200, pillHeight: 28, pillTopMargin: 8,
            cardWidth: 340, cardHeight: 468))

    private func icon(_ minX: CGFloat, _ width: CGFloat) -> CGRect {
        CGRect(x: minX, y: 0, width: width, height: 24)
    }

    private func tick(_ dodge: inout MenuDodge, icons: [CGRect],
                      menuRunEnd: CGFloat? = nil,
                      position: NotchPositionPreference = .auto,
                      width: FlankWidthTier = .auto) -> MenuDodge.Plan {
        dodge.tick(MenuDodge.Context(
            eligible: true, geometry: geometry, primaryHeight: 1080,
            ownWindow: 1, axIcons: icons, legacyWindows: [],
            slot: 56, menuRunEnd: menuRunEnd, menuClearance: 16,
            forceLeftOnly: false, positionPreference: position,
            widthPreference: width))
    }

    @Test func autoWidthPicksWideWithPlentyOfRoom() {
        // Gap 168 ≥ wide hug threshold (128 + 8): the flank lands in the
        // gap at the top rung.
        let icons = [icon(-500, 20)]
        var dodge = MenuDodge()
        #expect(tick(&dodge, icons: icons) == .hold)
        #expect(tick(&dodge, icons: icons) == .apply(dodge: 0, leftOnly: false, width: .wide))
    }

    @Test func autoWidthStepsDownToMedium() {
        // Gap 100 is too small for the wide hug (136) and the run's 300 pt
        // extent breaks the wide two-flank cap (256) — but the medium hug
        // (92) fits, so the ladder lands on medium.
        let icons = [icon(-568, 200)]
        var dodge = MenuDodge()
        #expect(tick(&dodge, icons: icons) == .hold)
        #expect(tick(&dodge, icons: icons) == .apply(dodge: 0, leftOnly: false, width: .medium))
    }

    @Test func autoWidthStepsDownToCompact() {
        // Gap 78 fails the medium hug (92) and the 258 pt run breaks the
        // medium cap (168); only the compact hug (64) fits.
        let icons = [icon(-590, 180)]
        var dodge = MenuDodge()
        #expect(tick(&dodge, icons: icons) == .hold)
        #expect(tick(&dodge, icons: icons) == .apply(dodge: 0, leftOnly: false, width: .compact))
    }

    @Test func leftMenuCollisionAtWideStepsDownToMedium() {
        // A run ending at -990 (+16 clearance) blocks the wide straddle
        // (left edge -1012) — left-only would reach even further left, so
        // the ladder steps DOWN the width: the medium straddle (-968)
        // clears and keeps the island straddling.
        let icons = [icon(-600, 56)]
        var dodge = MenuDodge()
        #expect(tick(&dodge, icons: icons, menuRunEnd: -990) == .hold)
        #expect(tick(&dodge, icons: icons, menuRunEnd: -990)
                == .apply(dodge: 132, leftOnly: false, width: .medium))
    }

    @Test func extreme900ptMenuRunStillSuppresses() {
        // The synthetic 900 pt run (ends -699.5, needs ≥ -715.5) leaves no
        // rung clear — every straddle and every left-only frame sits right
        // of it — so the flanks yield entirely.
        var dodge = MenuDodge()
        #expect(tick(&dodge, icons: [], menuRunEnd: -699.5) == .suppress)
    }

    @Test func leftFlankPreferenceStaysLeftOnlyEvenWithEmptyBar() {
        // The pinned position wins over the right-side decision: even an
        // icon run that would straddle cleanly keeps both clusters left,
        // at the medium rung the fixed width pin selects.
        var dodge = MenuDodge()
        #expect(tick(&dodge, icons: [], position: .leftFlank, width: .medium)
                == .apply(dodge: 0, leftOnly: true, width: .medium))
        #expect(tick(&dodge, icons: [icon(-600, 56)], position: .leftFlank, width: .medium)
                == .apply(dodge: 0, leftOnly: true, width: .medium))
    }

    @Test func narrowingWidthEngagesImmediately() {
        // Engaged at medium; extra far icons break the medium cap (168),
        // so the ladder lands on a compact straddle — a narrowing is safe
        // and engages on the FIRST tick.
        var dodge = MenuDodge()
        _ = tick(&dodge, icons: [icon(-600, 56)], width: .medium)
        #expect(tick(&dodge, icons: [icon(-600, 56)], width: .medium)
                == .apply(dodge: 132, leftOnly: false, width: .medium))
        let crowded = [icon(-600, 56), icon(-500, 100)]
        #expect(tick(&dodge, icons: crowded, width: .medium)
                == .apply(dodge: 0, leftOnly: false, width: .compact))
    }

    @Test func wideningWidthNeedsTwoConfirmations() {
        // Engaged at compact; the crowd clears and the wide hug fits —
        // widening must wait for two consecutive identical ticks.
        var dodge = MenuDodge()
        _ = tick(&dodge, icons: [icon(-590, 180)])
        #expect(tick(&dodge, icons: [icon(-590, 180)])
                == .apply(dodge: 0, leftOnly: false, width: .compact))
        // (priming tick + confirming tick, per the two-tick straddle rule)
        let clear = [icon(-500, 20)]
        #expect(tick(&dodge, icons: clear) == .hold)
        #expect(tick(&dodge, icons: clear) == .apply(dodge: 0, leftOnly: false, width: .wide))
    }
}
