import Foundation

/// One calendar day of traffic, keyed by `"YYYY-MM-DD"` in the ledger's
/// calendar. Bytes are session deltas already deduplicated across VPN
/// interfaces (`Traffic.Tick.deltaIn`/`deltaOut`).
public struct DailyUsage: Codable, Equatable, Sendable {
    public var day: String
    public var bytesIn: Double
    public var bytesOut: Double

    public init(day: String, bytesIn: Double = 0, bytesOut: Double = 0) {
        self.day = day
        self.bytesIn = bytesIn
        self.bytesOut = bytesOut
    }
}

/// Aggregated totals over a range of days.
public struct UsageSummary: Equatable, Sendable {
    public var bytesIn: Double
    public var bytesOut: Double

    public init(bytesIn: Double = 0, bytesOut: Double = 0) {
        self.bytesIn = bytesIn
        self.bytesOut = bytesOut
    }

    public var total: Double { bytesIn + bytesOut }
}

/// Rolling per-day traffic ledger. Pure Foundation, no persistence logic
/// beyond `encode`/`decode`; file storage lives in `UsageStore`.
public struct UsageLedger: Codable, Equatable, Sendable {
    public var days: [String: DailyUsage]

    /// Days kept in the ledger; entries older than this are pruned on record.
    public static let retentionDays = 400

    public init(days: [String: DailyUsage] = [:]) {
        self.days = days
    }

    /// `"YYYY-MM-DD"` key for a date, calendar-independent of the device's
    /// time zone when a fixed calendar is passed in.
    public static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
    }

    /// Adds a positive traffic delta to the day containing `date`; non-positive,
    /// NaN, or infinite values are ignored (counter resets never subtract).
    /// Prunes days older than `retentionDays` before `date`.
    public mutating func record(
        bytesIn: Double, bytesOut: Double, at date: Date, calendar: Calendar = .current
    ) {
        guard bytesIn.isFinite && bytesIn > 0 || bytesOut.isFinite && bytesOut > 0 else { return }
        let key = Self.dayKey(for: date, calendar: calendar)
        var day = days[key] ?? DailyUsage(day: key)
        if bytesIn.isFinite && bytesIn > 0 { day.bytesIn += bytesIn }
        if bytesOut.isFinite && bytesOut > 0 { day.bytesOut += bytesOut }
        days[key] = day
        prune(before: date, calendar: calendar)
    }

    private mutating func prune(before anchor: Date, calendar: Calendar) {
        guard let cutoff = calendar.date(byAdding: .day, value: -Self.retentionDays, to: anchor)
        else { return }
        let cutoffStart = calendar.startOfDay(for: cutoff)
        days = days.filter { key, _ in
            guard let dayDate = date(fromKey: key, calendar: calendar) else { return false }
            return dayDate >= cutoffStart
        }
    }

    private func date(fromKey key: String, calendar: Calendar) -> Date? {
        let parts = key.split(separator: "-")
        guard parts.count == 3,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              let date = calendar.date(from: DateComponents(year: year, month: month, day: day))
        else { return nil }
        return calendar.startOfDay(for: date)
    }

    /// Traffic recorded today.
    public func today(at date: Date, calendar: Calendar = .current) -> UsageSummary {
        summary(keys: [Self.dayKey(for: date, calendar: calendar)])
    }

    /// Traffic from the start of the current calendar week through `date`.
    public func thisWeek(at date: Date, calendar: Calendar = .current) -> UsageSummary {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: date) else {
            return today(at: date, calendar: calendar)
        }
        return summary(keys: dayKeys(from: week.start, through: date, calendar: calendar))
    }

    /// Traffic for the active billing cycle. `billingStartDay` is clamped to
    /// `1...28` so every month contains it; the cycle starts on that day of
    /// the current month when today is on or after it, else the previous
    /// month's, and runs through `date`.
    public func thisMonth(
        at date: Date, billingStartDay: Int = 1, calendar: Calendar = .current
    ) -> UsageSummary {
        let startDay = min(max(billingStartDay, 1), 28)
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let cycleYear: Int
        let cycleMonth: Int
        if (comps.day ?? 1) >= startDay {
            cycleYear = comps.year ?? 0
            cycleMonth = comps.month ?? 1
        } else {
            let shifted = calendar.date(byAdding: .month, value: -1, to: date) ?? date
            let prev = calendar.dateComponents([.year, .month], from: shifted)
            cycleYear = prev.year ?? 0
            cycleMonth = prev.month ?? 1
        }
        var start = calendar.date(from: DateComponents(year: cycleYear, month: cycleMonth, day: startDay))
        start = start.map(calendar.startOfDay(for:))
        guard let cycleStart = start else { return UsageSummary() }
        return summary(keys: dayKeys(from: cycleStart, through: date, calendar: calendar))
    }

    /// Every day key from `start` (its day included) through the day
    /// containing `date`, inclusive.
    private func dayKeys(
        from start: Date, through date: Date, calendar: Calendar
    ) -> [String] {
        var keys: [String] = []
        var cursor = calendar.startOfDay(for: start)
        let last = calendar.startOfDay(for: date)
        while cursor <= last {
            keys.append(Self.dayKey(for: cursor, calendar: calendar))
            guard let next = calendar.date(byAdding: .day, value: 1, to: cursor),
                  next > cursor else { break }
            cursor = next
        }
        return keys
    }

    private func summary(keys: [String]) -> UsageSummary {
        var result = UsageSummary()
        var seen = Set<String>()
        for key in keys where !seen.contains(key) {
            seen.insert(key)
            if let day = days[key] {
                result.bytesIn += day.bytesIn
                result.bytesOut += day.bytesOut
            }
        }
        return result
    }

    /// Clears today's entry; earlier days are untouched.
    public mutating func resetToday(at date: Date, calendar: Calendar = .current) {
        days.removeValue(forKey: Self.dayKey(for: date, calendar: calendar))
    }

    /// Clears the whole ledger.
    public mutating func resetAll() {
        days.removeAll()
    }

    // MARK: Persistence payload

    public func encode() throws -> Data {
        try JSONEncoder().encode(self)
    }

    public static func decode(_ data: Data) throws -> UsageLedger {
        try JSONDecoder().decode(UsageLedger.self, from: data)
    }
}

/// File-backed storage for `UsageLedger`. Loads tolerate missing or corrupt
/// files by returning an empty ledger; saves are atomic.
public enum UsageStore {
    /// `APP_USAGE_STORE` override, else
    /// `~/Library/Application Support/NetIsland/usage.json`.
    public static func defaultFileURL() -> URL {
        if let override = ProcessInfo.processInfo.environment["APP_USAGE_STORE"], !override.isEmpty {
            return URL(fileURLWithPath: override)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("NetIsland/usage.json")
    }

    /// Loads the ledger at `url`; a missing or corrupt file yields an empty
    /// ledger rather than an error.
    public static func load(from url: URL = defaultFileURL()) -> UsageLedger {
        guard let data = try? Data(contentsOf: url),
              let ledger = try? UsageLedger.decode(data) else {
            return UsageLedger()
        }
        return ledger
    }

    /// Atomically writes the ledger, creating parent directories as needed.
    public static func save(_ ledger: UsageLedger, to url: URL = defaultFileURL()) throws {
        let data = try ledger.encode()
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
    }
}
