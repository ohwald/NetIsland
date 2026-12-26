import CoreGraphics
import Foundation
import Testing
@testable import NetIslandKit

/// Table tests for the 27.2 chain filter, fed the 2026-11-15 live probe of
/// this Mac's menu bar (1728×33 pt, cutout 771.5..956.5): 9 hidden items
/// parked at 913..1023 (stacked, several duplicated, grazing the cutout),
/// the overflow toggle at 1006.5, and 15 visible icons tiling 1031.5..1708
/// with 8–16 pt gaps. All frames are TOP-LEFT-origin, as AX reports them.
@Suite struct MenuBarChainTests {
    /// (minX, width) pairs from the probe's 25 MenuBarAgent children.
    static let parked: [(CGFloat, CGFloat)] = [
        (985.5, 38), (913.5, 110), (931.5, 92), (985.5, 38), (989.5, 34),
        (985.5, 38), (991.5, 32), (989.5, 34), (991.5, 32),
    ]
    static let visible: [(CGFloat, CGFloat)] = [
        (1520.5, 26), (1373.5, 22), (1449.5, 16), (1604.5, 103.5), (1411.5, 22),
        (1562.5, 26), (1247.5, 38), (1285.5, 44), (1107.5, 37), (1174.5, 73),
        (1329.5, 36), (1473.5, 39), (1144.5, 30), (1031.5, 40), (1071.5, 36),
    ]
    static let toggle: (CGFloat, CGFloat) = (1006.5, 18)
    static let cutout = CGRect(x: 771.5, y: 0, width: 185, height: 33)

    private func bar(_ pair: (CGFloat, CGFloat)) -> CGRect {
        CGRect(x: pair.0, y: 0, width: pair.1, height: 33)
    }

    private var liveFrames: [CGRect] {
        Self.parked.map(bar) + Self.visible.map(bar) + [bar(Self.toggle)]
    }

    @Test func liveSnapshotYieldsExactlyTheVisibleChain() {
        let chain = MenuBarChain.visible(frames: liveFrames, cutout: Self.cutout)
        #expect(chain.count == 15)
        #expect(chain.first?.minX == 1031.5)
        #expect(chain.last?.maxX == 1708)
        // The survivors tile: no positive-area overlap between any two.
        for (a, b) in zip(chain, chain.dropFirst()) {
            #expect(b.minX >= a.maxX)
        }
    }

    @Test func quietBarPassesThrough() {
        let frames = Self.visible.map(bar)
        let chain = MenuBarChain.visible(frames: frames, cutout: Self.cutout)
        #expect(chain == frames.sorted { $0.minX < $1.minX })
    }

    @Test func parkedPileAloneDrops() {
        let chain = MenuBarChain.visible(frames: Self.parked.map(bar), cutout: Self.cutout)
        #expect(chain.isEmpty)
    }

    @Test func cutoutIntersectingFramesDrop() {
        // A real icon half over the cutout zone cannot exist — treat it as
        // parked noise, whatever its overlap situation.
        let frames = [CGRect(x: 940, y: 0, width: 40, height: 33)]
        #expect(MenuBarChain.visible(frames: frames, cutout: Self.cutout).isEmpty)
    }

    @Test func duplicatedFramesDropTogether() {
        // Two AX copies of the same item: both must go, the survivor set
        // must never contain a stacked pair.
        let frames = [bar((985.5, 38)), bar((985.5, 38)), bar((1040, 40))]
        let chain = MenuBarChain.visible(frames: frames, cutout: Self.cutout)
        #expect(chain == [bar((1040, 40))])
    }

    @Test func zeroSizedFramesDrop() {
        let frames = [CGRect(x: 1040, y: 0, width: 0, height: 33),
                      CGRect(x: 1040, y: 0, width: 40, height: 0),
                      bar((1040, 40))]
        #expect(MenuBarChain.visible(frames: frames, cutout: Self.cutout) == [bar((1040, 40))])
    }

    @Test func touchingEdgesStay() {
        // Tiled icons that merely share an edge are not an overlap.
        let frames = [bar((1000, 10)), bar((1010, 10))]
        #expect(MenuBarChain.visible(frames: frames, cutout: Self.cutout).count == 2)
    }

    @Test func loneParkedFrameSurvivesAsADocumentedPhantom() {
        // One hidden item has no overlap partner and may sit clear of the
        // cutout, so it survives. Harmless: a parked pile only exists when
        // the system overflowed the bar, and a run past the two-flank cap
        // (or a <flank+8 gap) still lands left-only in the tick.
        let frames = [bar((985.5, 38))]
        #expect(MenuBarChain.visible(frames: frames, cutout: Self.cutout) == frames)
    }

    @Test func overflowToggleIsForcedThroughTheRules() {
        // The toggle overlaps the parked pile, so the plain rules drop it —
        // but it is visible UI the island must measure: forced through
        // `keep`, it leads the chain and the hug's gap check sees it.
        let chain = MenuBarChain.visible(frames: liveFrames, cutout: Self.cutout,
                                         keep: [bar(Self.toggle)])
        #expect(chain.count == 16)
        #expect(chain.first?.minX == Self.toggle.0)
        #expect(chain.last?.maxX == 1708)
    }

    @Test func liveActivityPillIsForcedThroughTheRules() {
        // Live probe 2026-11-24: the system's Live Activity pill (menu-bar
        // presentation, macOS 27.3+) renders as an AXMenuBarItem
        // `live-activity-pill-…` at notchRight+34, its trailing edge
        // grazing the parked pile — the overlap rule drops it exactly like
        // the toggle, unless it goes through `keep`. Dropped, the hug
        // trusts the gap and paints the ↑ cluster under the pill.
        let pill = bar((990.5, 77))
        #expect(!MenuBarChain.visible(frames: liveFrames + [pill],
                                      cutout: Self.cutout).contains(pill))
        let chain = MenuBarChain.visible(frames: liveFrames + [pill], cutout: Self.cutout,
                                         keep: [bar(Self.toggle), pill])
        #expect(chain.contains(pill))
    }
}

/// End-to-end: the live probe's chain, shifted into the tick suite's golden
/// geometry (cutout -853..-668, primary display 0..1920×1080), drives
/// `MenuDodge.tick` — the acceptance path for the 27.2 two-sided revival.
@Suite struct MenuBarChainFeedTests {
    private static let shift: CGFloat = -1624.5  // live 956.5 → test notchRight -668
    private let geometry = NotchGeometry(
        screenFrame: CGRect(x: -1496, y: 113, width: 1496, height: 967),
        leftArea: CGRect(x: -1496, y: 1052.5, width: 668, height: 27.5),
        rightArea: CGRect(x: -668, y: 1052.5, width: 668, height: 27.5),
        topInset: 27.5,
        metrics: NotchGeometry.Metrics(
            flank: 84, clearance: 60,
            pillWidth: 200, pillHeight: 28, pillTopMargin: 8,
            cardWidth: 340, cardHeight: 468))

    private func liveChain(_ pairs: [(CGFloat, CGFloat)],
                           keep: [(CGFloat, CGFloat)] = []) -> [CGRect] {
        MenuBarChain.visible(
            frames: pairs.map { CGRect(x: $0.0 + Self.shift, y: 0, width: $0.1, height: 33) },
            cutout: CGRect(x: 771.5 + Self.shift, y: 0, width: 185, height: 33),
            keep: keep.map { CGRect(x: $0.0 + Self.shift, y: 0, width: $0.1, height: 33) })
    }

    private func tick(_ dodge: inout MenuDodge, icons: [CGRect]) -> MenuDodge.Plan {
        dodge.tick(MenuDodge.Context(
            eligible: true, geometry: geometry, primaryHeight: 1080,
            ownWindow: 1, axIcons: icons, legacyWindows: []))
    }

    @Test func crowdedLiveChainFallsToCompactHug() {
        // The full 2026-11-15 bar: 15 visible icons from -593 to 83.5 —
        // gap 75 < flank+8 (92) and occupied 751.5 ≫ two flanks, so the
        // medium rung is dead. The S-033 ladder steps down to compact,
        // whose hug threshold (56 + 8 = 64) the 75 pt gap clears: a
        // compact straddle hugs instead of going left-only. Fresh straddle
        // still goes through the two-tick debounce.
        var dodge = MenuDodge()
        #expect(tick(&dodge, icons: liveChain(MenuBarChainTests.visible)) == .hold)
        #expect(tick(&dodge, icons: liveChain(MenuBarChainTests.visible))
                == .apply(dodge: 0, leftOnly: false, width: .compact))
    }

    @Test func quietChainRevivesTheTwoSidedHug() {
        // One icon 121.5 pt right of the cutout (≥ flank+8): the flank lands
        // in the gap — the layout 27.2 lost when per-app AX went composite.
        var dodge = MenuDodge()
        #expect(tick(&dodge, icons: liveChain([(1078, 40)])) == .hold)
        #expect(tick(&dodge, icons: liveChain([(1078, 40)])) == .apply(dodge: 0, leftOnly: false, width: .medium))
    }

    @Test func compactChainDodgesPastUnderTheCap() {
        // A compact run (gap 89.5 just under the hug threshold, occupied
        // 145.5): the panel widens past it — under the two-flank cap, still
        // debounced.
        var dodge = MenuDodge()
        #expect(tick(&dodge, icons: liveChain([(1046, 56)])) == .hold)
        #expect(tick(&dodge, icons: liveChain([(1046, 56)])) == .apply(dodge: 153.5, leftOnly: false, width: .medium))
    }

    @Test func overflowToggleInTheGapBlocksTheHug() {
        // The toggle kept in the chain sits 50 pt right of the cutout: the
        // hug must refuse (the flank would land on the chevron) and a
        // compact run behind it still dodges past, leaving the toggle in
        // the transparent, clickable gap.
        let icons = liveChain([(1078, 30)], keep: [MenuBarChainTests.toggle])
        var dodge = MenuDodge()
        #expect(tick(&dodge, icons: icons) == .hold)
        #expect(tick(&dodge, icons: icons) == .apply(dodge: 159.5, leftOnly: false, width: .medium))
    }

    @Test func crowdedLiveChainWithToggleStaysLeftOnlyImmediately() {
        // The full 2026-11-15 bar with the toggle forced in: gap 50, run to
        // 751.5 — the safe state engages on the first tick.
        var dodge = MenuDodge()
        #expect(tick(&dodge, icons: liveChain(MenuBarChainTests.visible,
                                              keep: [MenuBarChainTests.toggle]))
                == .apply(dodge: 0, leftOnly: true, width: .medium))
    }
}
