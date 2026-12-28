import Foundation
import Testing

@testable import NetIslandKit

/// The capsule's timing: replaced before the system's limit, read by the
/// clock when it goes away.
@Suite("Live Activity schedule")
struct LiveActivityScheduleTests {
    private let start = Date(timeIntervalSince1970: 1_700_000_000)
    private let schedule = LiveActivitySchedule.standard

    @Test("The capsule is replaced a quarter of an hour before the system's eight hours")
    func standardSchedule() {
        #expect(schedule.lifetime == 8 * 3600)
        #expect(schedule.renewalDue(from: start) == start.addingTimeInterval(7 * 3600 + 45 * 60))
        #expect(schedule.renewalRetry == 10 * 60)
        #expect(schedule.repeatWindow == 30 * 60)
        #expect(schedule == LiveActivitySchedule.scaled(lifetime: 8 * 3600))
    }

    @Test("A shorter lifetime keeps the proportions")
    func scaledSchedule() {
        let minute = LiveActivitySchedule.scaled(lifetime: 60)
        #expect(minute.renewalDue(from: start) == start.addingTimeInterval(60 - 60.0 / 32))
        #expect(minute.renewalRetry == 60.0 / 48)
        #expect(minute.repeatWindow == 60.0 / 16)
    }

    @Test("A replacement is asked for when due, and not again before the retry interval")
    func renewal() {
        let due = schedule.renewalDue(from: start)
        #expect(!schedule.shouldRenew(now: due.addingTimeInterval(-1), startedAt: start, lastAttempt: nil))
        #expect(schedule.shouldRenew(now: due, startedAt: start, lastAttempt: nil))
        #expect(schedule.shouldRenew(now: due.addingTimeInterval(3600), startedAt: start, lastAttempt: nil))

        // The system refused at `due`: the old capsule stays, and ten minutes pass first.
        #expect(!schedule.shouldRenew(now: due.addingTimeInterval(599), startedAt: start, lastAttempt: due))
        #expect(schedule.shouldRenew(now: due.addingTimeInterval(600), startedAt: start, lastAttempt: due))
    }

    @Test("A removal at the limit is the system's; one before it is, too — once")
    func removals() {
        let early = start.addingTimeInterval(2 * 3600)
        #expect(schedule.readRemoval(now: early, startedAt: start, previousRemoval: nil) == .interrupted)

        let due = schedule.renewalDue(from: start)
        #expect(schedule.readRemoval(now: due, startedAt: start, previousRemoval: nil) == .expired)
        // Well before `due` is early; at it, the limit is the likelier cause.
        #expect(schedule.readRemoval(now: due.addingTimeInterval(-1), startedAt: start, previousRemoval: nil) == .interrupted)
        // The system's own end is not a person, whatever went before.
        #expect(schedule.readRemoval(now: due.addingTimeInterval(900), startedAt: start, previousRemoval: early) == .expired)
    }

    @Test("Two early removals in a row are a person hiding the capsule")
    func hiddenByPerson() {
        let first = start.addingTimeInterval(2 * 3600)
        // The capsule came back half a minute later, and went again ten minutes after that.
        let secondStart = first.addingTimeInterval(30)
        let second = secondStart.addingTimeInterval(10 * 60)
        #expect(schedule.readRemoval(now: second, startedAt: secondStart, previousRemoval: first) == .hidden)

        // Half an hour after the first is no longer "in a row".
        let later = first.addingTimeInterval(schedule.repeatWindow)
        #expect(schedule.readRemoval(now: later, startedAt: secondStart, previousRemoval: first) == .interrupted)
        #expect(schedule.readRemoval(now: later.addingTimeInterval(-1), startedAt: secondStart, previousRemoval: first) == .hidden)
    }

    @Test("Across a day: a loss, a loss again, a replacement at its limit, a loss — read in that order")
    func lossLog() {
        var log = CapsuleLossLog()
        let schedule = LiveActivitySchedule.standard
        let boot = Date(timeIntervalSince1970: 1_700_000_000)

        // Ten o'clock: the capsule goes before its time. Once.
        #expect(log.read(now: boot.addingTimeInterval(2 * 3600), startedAt: boot, schedule: schedule) == .interrupted)
        // It came back half a minute later; ten minutes on, it goes again. That is a person.
        let back = boot.addingTimeInterval(2 * 3600 + 30)
        #expect(log.read(now: back.addingTimeInterval(600), startedAt: back, schedule: schedule) == .hidden)

        // Shown again from Settings, the memory is new: the next early loss is once more.
        log = CapsuleLossLog()
        let shown = back.addingTimeInterval(1200)
        #expect(log.read(now: shown.addingTimeInterval(600), startedAt: shown, schedule: schedule) == .interrupted)

        // The replacement at 7 h 45 min ends the old capsule by the app's hand, which is not read at all. The next one runs to its limit if the app was asleep for the replacement: that is the system's, and it clears the memory.
        let fresh = shown.addingTimeInterval(3600)
        let limit = schedule.renewalDue(from: fresh).addingTimeInterval(600)
        #expect(log.read(now: limit, startedAt: fresh, schedule: schedule) == .expired)
        #expect(log.lastEarlyRemoval == nil)
        let next = limit.addingTimeInterval(30)
        #expect(log.read(now: next.addingTimeInterval(600), startedAt: next, schedule: schedule) == .interrupted)
    }
}
