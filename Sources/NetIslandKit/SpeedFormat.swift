import Foundation

/// Formats bytes-per-second for the island: auto-scaled units, one decimal.
/// Suffixes switch at 1000 (KB/s → MB/s → GB/s → TB/s); the value never
/// rounds up into the next unit (999.95 KB/s shows as 1.0 MB/s).
public enum SpeedFormat {
    public static let units = ["KB/s", "MB/s", "GB/s", "TB/s"]

    /// 0 → ("0.0", "KB/s"); 1_000_000 → ("1.0", "MB/s");
    /// 18_400_000 → ("18.4", "MB/s"); anything past 999.9 TB clamps to
    /// ("999.9", "TB+"). Negative input reads as zero.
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
        if index == units.count - 1, round(value * 10) >= 10000 {
            return ("999.9", "TB+")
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
}
