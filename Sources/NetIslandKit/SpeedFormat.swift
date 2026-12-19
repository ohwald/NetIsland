import Foundation

/// Formats bytes-per-second for the island: auto-scaled units, one decimal.
/// Suffixes switch at 1000 (KB/s → MB/s → GB/s → TB/s); the value never
/// rounds up into the next unit (999.95 KB/s shows as 1.0 MB/s).
public enum SpeedFormat {
    public static let units = ["KB/s", "MB/s", "GB/s", "TB/s"]

    /// 0 → ("0.0", "KB/s"); 1_000_000 → ("1.0", "MB/s");
    /// 18_400_000 → ("18.4", "MB/s"); 1.2 GB/s → ("1.2", "GB/s").
    /// Negative input reads as zero.
    public static func format(_ bytesPerSecond: Double) -> (value: String, unit: String) {
        var value = max(0, bytesPerSecond)
        // -1 = bytes; the first division lands in units[0] (KB/s).
        var index = -1
        // Move up while the value would print as 1000.0 or more. Comparing
        // the rounded tenth is safe against double noise at 999.95.
        while index < units.count - 1, round(value * 10) >= 10000 {
            value /= 1000
            index += 1
        }
        // Values under 1000 B/s never went through the loop: land them in KB/s.
        if index < 0 {
            value /= 1000
            index = 0
        }
        return (String(format: "%.1f", value), units[index])
    }

    /// The unit to show once for a pair when both directions share it.
    public static func sharedUnit(_ a: (value: String, unit: String),
                                  _ b: (value: String, unit: String)) -> String? {
        a.unit == b.unit ? a.unit : nil
    }

    /// Shortened single-letter unit for Dynamic Island compact/minimal slots
    /// (HIG recommends shortened units to keep leading & trailing balanced):
    /// "KB/s" → "K", "MB/s" → "M", "GB/s" → "G", "TB/s" → "T".
    public static func shortUnit(_ unit: String) -> String {
        guard let first = unit.first else { return "" }
        return String(first)
    }

    /// Calm compact readout for the 13 pt system capsule pill:
    /// - < 0.05 KB/s → ("0", "K")
    /// - < 10 → 1 decimal ("1.3", "M") so low MB/s stays informative
    /// - ≥ 10 → rounded integer ("400", "K") — max 3 digits, eliminates
    ///   high-frequency ".1/.4/.7" decimal flicker and allows a larger 13 pt
    ///   font inside the compact slot without ellipsis truncation.
    /// Values rounding to 1000 promote cleanly to ("1.0", nextUnit).
    public static func compact(_ bytesPerSecond: Double) -> (value: String, unit: String) {
        let full = format(bytesPerSecond)
        let num = Double(full.value) ?? 0
        let idx = units.firstIndex(of: full.unit) ?? 0
        if num < 0.05 {
            return ("0", shortUnit(full.unit))
        }
        if num < 10 {
            return (full.value, shortUnit(full.unit))
        }
        let rounded = Int(num.rounded())
        if rounded >= 1000, idx < units.count - 1 {
            return ("1.0", shortUnit(units[idx + 1]))
        }
        return ("\(rounded)", shortUnit(full.unit))
    }

    /// Dominant live speed for Dynamic Island minimal (37–45×37 pt) and
    /// limited-width (28×28 pt) presentations: e.g. 18.6 MB/s down, 3.1 KB/s
    /// up → ("↓", "19", "M"). Rounds to an integer so it stays legible inside
    /// a 45 pt oval without tiny text.
    public static func minimal(down: Double, up: Double)
        -> (arrow: String, digits: String, unit: String)
    {
        let dominant = down >= up ? down : up
        let arrow = down >= up ? "↓" : "↑"
        let formatted = format(dominant)
        let rounded = Int((Double(formatted.value) ?? 0).rounded())
        return (arrow, "\(rounded)", shortUnit(formatted.unit))
    }
}
