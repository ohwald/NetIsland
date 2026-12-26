import Testing
@testable import NetIslandKit

struct SpeedTierTests {
    // MARK: of — the three stateless thresholds

    @Test func belowTheIdleFloorIsIdle() {
        #expect(SpeedTier.of(0) == .idle)
        #expect(SpeedTier.of(Traffic.idleFloor - 1) == .idle)
    }

    @Test func atTheIdleFloorIsActive() {
        #expect(SpeedTier.of(Traffic.idleFloor) == .active)
    }

    @Test func atTheHotFloorIsHot() {
        #expect(SpeedTier.of(SpeedTier.hotFloor - 1) == .active)
        #expect(SpeedTier.of(SpeedTier.hotFloor) == .hot)
    }

    // MARK: resolve — hysteresis at both boundaries

    @Test func idleStaysIdleAtExactlyTheIdleFloor() {
        #expect(SpeedTier.resolve(Traffic.idleFloor, previous: .idle) == .idle)
    }

    @Test func idleStaysIdleAtTheExitFloorAndLeavesJustAbove() {
        #expect(SpeedTier.resolve(SpeedTier.idleExitFloor, previous: .idle) == .idle)
        #expect(SpeedTier.resolve(SpeedTier.idleExitFloor.nextUp, previous: .idle) == .active)
    }

    @Test func activeDropsToIdleJustBelowTheIdleFloor() {
        #expect(SpeedTier.resolve(Traffic.idleFloor.nextDown, previous: .active) == .idle)
    }

    @Test func activeStaysActiveBetweenTheFloors() {
        #expect(SpeedTier.resolve(Traffic.idleFloor, previous: .active) == .active)
        #expect(SpeedTier.resolve(SpeedTier.idleExitFloor, previous: .active) == .active)
    }

    @Test func hotWinsOverBothBoundaries() {
        #expect(SpeedTier.resolve(SpeedTier.hotFloor, previous: .idle) == .hot)
        #expect(SpeedTier.resolve(SpeedTier.hotFloor, previous: .active) == .hot)
        #expect(SpeedTier.resolve(SpeedTier.hotFloor, previous: .hot) == .hot)
    }

    @Test func hotWithARateBetweenTheFloorsResolvesToActive() {
        #expect(SpeedTier.resolve(Traffic.idleFloor * 1.1, previous: .hot) == .active)
    }
}
