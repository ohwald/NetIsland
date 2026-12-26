import Testing
import Foundation
@testable import NetIslandKit

struct UsageHistoryTests {
    /// Fixed GMT calendar so day keys and week/month boundaries are stable.
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "GMT")!
        return c
    }

    private func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    @Test func dayKeyFormat() {
        let cal = calendar
        #expect(UsageLedger.dayKey(for: date(2026, 3, 5, calendar: cal), calendar: cal)
            == "2026-03-05")
        #expect(UsageLedger.dayKey(for: date(2026, 12, 31, calendar: cal), calendar: cal)
            == "2026-12-31")
    }

    @Test func recordAccumulatesPerDay() {
        let cal = calendar
        var ledger = UsageLedger()
        let d1 = date(2026, 6, 1, 8, calendar: cal)
        let d2 = date(2026, 6, 1, 23, calendar: cal)
        let d3 = date(2026, 6, 2, 8, calendar: cal)
        ledger.record(bytesIn: 100, bytesOut: 10, at: d1, calendar: cal)
        ledger.record(bytesIn: 50, bytesOut: 5, at: d2, calendar: cal)
        ledger.record(bytesIn: 1_000, bytesOut: 100, at: d3, calendar: cal)
        #expect(ledger.days["2026-06-01"]?.bytesIn == 150)
        #expect(ledger.days["2026-06-01"]?.bytesOut == 15)
        #expect(ledger.days["2026-06-02"]?.bytesIn == 1_000)
        let today = ledger.today(at: d3, calendar: cal)
        #expect(today == UsageSummary(bytesIn: 1_000, bytesOut: 100))
    }

    @Test func recordIgnoresInvalidDeltas() {
        let cal = calendar
        var ledger = UsageLedger()
        let day = date(2026, 6, 1, calendar: cal)
        ledger.record(bytesIn: -5, bytesOut: 10, at: day, calendar: cal)
        ledger.record(bytesIn: 10, bytesOut: .nan, at: day, calendar: cal)
        ledger.record(bytesIn: .infinity, bytesOut: 1, at: day, calendar: cal)
        ledger.record(bytesIn: 0, bytesOut: 0, at: day, calendar: cal)
        // Only the valid side of each call lands; the invalid half is ignored.
        #expect(ledger.days["2026-06-01"] == DailyUsage(day: "2026-06-01", bytesIn: 10, bytesOut: 11))
        // A positive delta on one side still records (per-value validation).
        ledger.record(bytesIn: 7, bytesOut: 0, at: day, calendar: cal)
        ledger.record(bytesIn: 0, bytesOut: 3, at: day, calendar: cal)
        ledger.record(bytesIn: 20, bytesOut: 2, at: day, calendar: cal)
        #expect(ledger.days["2026-06-01"] == DailyUsage(day: "2026-06-01", bytesIn: 37, bytesOut: 16))
    }

    @Test func retentionPruning() {
        let cal = calendar
        var ledger = UsageLedger()
        let now = date(2026, 6, 1, calendar: cal)
        // One day just inside the cutoff, one just outside.
        let kept = cal.date(byAdding: .day, value: -UsageLedger.retentionDays + 1, to: now)!
        let dropped = cal.date(byAdding: .day, value: -UsageLedger.retentionDays - 1, to: now)!
        ledger.record(bytesIn: 1, bytesOut: 1, at: kept, calendar: cal)
        ledger.record(bytesIn: 2, bytesOut: 2, at: dropped, calendar: cal)
        ledger.record(bytesIn: 3, bytesOut: 3, at: now, calendar: cal)
        #expect(ledger.days.count == 2)
        #expect(ledger.days["2026-06-01"] != nil)
        #expect(ledger.days[UsageLedger.dayKey(for: kept, calendar: cal)] != nil)
    }

    @Test func thisWeekSumsCalendarWeek() {
        let cal = calendar
        var ledger = UsageLedger()
        // GMT weeks start Sunday: the week containing Jun 4 2026 is
        // Sun May 31 – Sat Jun 6. Days after `date` are excluded.
        ledger.record(bytesIn: 10, bytesOut: 1, at: date(2026, 5, 31, calendar: cal), calendar: cal)
        ledger.record(bytesIn: 20, bytesOut: 2, at: date(2026, 6, 1, calendar: cal), calendar: cal)
        ledger.record(bytesIn: 40, bytesOut: 4, at: date(2026, 6, 4, calendar: cal), calendar: cal)
        ledger.record(bytesIn: 80, bytesOut: 8, at: date(2026, 6, 5, calendar: cal), calendar: cal)
        let summary = ledger.thisWeek(at: date(2026, 6, 4, calendar: cal), calendar: cal)
        #expect(summary == UsageSummary(bytesIn: 70, bytesOut: 7))
    }

    @Test func billingCycleDefaultMonthStart() {
        let cal = calendar
        var ledger = UsageLedger()
        ledger.record(bytesIn: 100, bytesOut: 10, at: date(2026, 5, 28, calendar: cal), calendar: cal)
        ledger.record(bytesIn: 200, bytesOut: 20, at: date(2026, 6, 1, calendar: cal), calendar: cal)
        ledger.record(bytesIn: 400, bytesOut: 40, at: date(2026, 6, 10, calendar: cal), calendar: cal)
        // Cycle starts Jun 1; the May 28 entry is excluded.
        let summary = ledger.thisMonth(at: date(2026, 6, 10, calendar: cal), calendar: cal)
        #expect(summary == UsageSummary(bytesIn: 600, bytesOut: 60))
    }

    @Test func billingCycleCustomDayRollover() {
        let cal = calendar
        var ledger = UsageLedger()
        ledger.record(bytesIn: 100, bytesOut: 0, at: date(2026, 5, 14, calendar: cal), calendar: cal)
        ledger.record(bytesIn: 200, bytesOut: 0, at: date(2026, 5, 15, calendar: cal), calendar: cal)
        ledger.record(bytesIn: 400, bytesOut: 0, at: date(2026, 6, 3, calendar: cal), calendar: cal)
        // Today Jun 3 with billing start 15: cycle began May 15.
        let midCycle = ledger.thisMonth(at: date(2026, 6, 3, calendar: cal),
                                        billingStartDay: 15, calendar: cal)
        #expect(midCycle == UsageSummary(bytesIn: 600, bytesOut: 0))
        // Today May 20 with billing start 15: cycle began May 15 the same month.
        let sameMonth = ledger.thisMonth(at: date(2026, 5, 20, calendar: cal),
                                         billingStartDay: 15, calendar: cal)
        #expect(sameMonth == UsageSummary(bytesIn: 200, bytesOut: 0))
    }

    @Test func billingStartDayClampsTo128() {
        let cal = calendar
        var ledger = UsageLedger()
        ledger.record(bytesIn: 100, bytesOut: 0, at: date(2026, 5, 30, calendar: cal), calendar: cal)
        ledger.record(bytesIn: 200, bytesOut: 0, at: date(2026, 6, 5, calendar: cal), calendar: cal)
        // billingStartDay 0 → 1, 99 → 28.
        let start1 = ledger.thisMonth(at: date(2026, 6, 5, calendar: cal),
                                      billingStartDay: 0, calendar: cal)
        #expect(start1 == UsageSummary(bytesIn: 200, bytesOut: 0))
        let start28 = ledger.thisMonth(at: date(2026, 6, 5, calendar: cal),
                                       billingStartDay: 99, calendar: cal)
        // Cycle runs May 28 – Jun 5, so both recorded days are inside it.
        #expect(start28 == UsageSummary(bytesIn: 300, bytesOut: 0))
    }

    @Test func jsonRoundtrip() throws {
        let cal = calendar
        var ledger = UsageLedger()
        ledger.record(bytesIn: 1_234.5, bytesOut: 678.25, at: date(2026, 6, 1, calendar: cal), calendar: cal)
        ledger.record(bytesIn: 10, bytesOut: 1, at: date(2026, 6, 2, calendar: cal), calendar: cal)
        let data = try ledger.encode()
        let decoded = try UsageLedger.decode(data)
        #expect(decoded == ledger)
    }

    @Test func storeSaveLoadRoundtrip() throws {
        let cal = calendar
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("NetIsland-usage-tests-\(UUID().uuidString)")
        let url = dir.appendingPathComponent("nested/usage.json")
        defer { try? FileManager.default.removeItem(at: dir) }

        var ledger = UsageLedger()
        ledger.record(bytesIn: 512, bytesOut: 64, at: date(2026, 6, 1, calendar: cal), calendar: cal)
        try UsageStore.save(ledger, to: url)
        #expect(FileManager.default.fileExists(atPath: url.path))
        let loaded = UsageStore.load(from: url)
        #expect(loaded == ledger)
    }

    @Test func loadMissingOrCorruptReturnsEmpty() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("NetIsland-usage-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let missing = dir.appendingPathComponent("usage.json")
        #expect(UsageStore.load(from: missing) == UsageLedger())

        let corrupt = dir.appendingPathComponent("corrupt.json")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: corrupt)
        #expect(UsageStore.load(from: corrupt) == UsageLedger())
    }

    @Test func defaultFileURLOverride() {
        setenv("APP_USAGE_STORE", "/tmp/some-usage.json", 1)
        defer { unsetenv("APP_USAGE_STORE") }
        #expect(UsageStore.defaultFileURL().path == "/tmp/some-usage.json")
    }

    @Test func resetTodayAndAll() {
        let cal = calendar
        var ledger = UsageLedger()
        let d1 = date(2026, 6, 1, calendar: cal)
        let d2 = date(2026, 6, 2, calendar: cal)
        ledger.record(bytesIn: 10, bytesOut: 1, at: d1, calendar: cal)
        ledger.record(bytesIn: 20, bytesOut: 2, at: d2, calendar: cal)
        ledger.resetToday(at: d2, calendar: cal)
        #expect(ledger.days.count == 1)
        #expect(ledger.today(at: d1, calendar: cal).total == 11)
        ledger.resetAll()
        #expect(ledger.days.isEmpty)
    }
}
