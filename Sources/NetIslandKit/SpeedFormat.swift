import Foundation

/// Persisted speed display unit: bytes (KB/s…) or bits (Mbps…).
public enum SpeedUnit: String, Sendable {
    case bytes
    case bits

    public static var current: SpeedUnit {
        SpeedUnit(rawValue: UserDefaults.standard.string(forKey: "speedUnit") ?? "") ?? .bytes
    }
}

/// Formats bytes-per-second for the island: auto-scaled units, one decimal.
/// Suffixes switch at 1000 (KB/s → MB/s → GB/s → TB/s, or Kbps → Mbps → …);
/// the value never rounds up into the next unit (999.95 KB/s shows as 1.0 MB/s).
public enum SpeedFormat {
    public static let byteUnits = ["KB/s", "MB/s", "GB/s", "TB/s"]
    public static let bitUnits = ["Kbps", "Mbps", "Gbps", "Tbps"]

    /// Back-compat alias used by older call sites / comments.
    public static var units: [String] { byteUnits }

    /// Formats a bytes-per-second rate using the persisted `speedUnit`
    /// preference (bytes by default). Negative input reads as zero.
    public static func format(_ bytesPerSecond: Double) -> (value: String, unit: String) {
        format(bytesPerSecond, unit: SpeedUnit.current)
    }

    /// 0 → ("0.0", "KB/s"); 1_000_000 → ("1.0", "MB/s");
    /// bits mode: 1_000_000 B/s → ("8.0", "Mbps").
    public static func format(_ bytesPerSecond: Double, unit: SpeedUnit) -> (value: String, unit: String) {
        let units = unit == .bits ? bitUnits : byteUnits
        var value = max(0, bytesPerSecond)
        if unit == .bits { value *= 8 }
        // -1 = base unit before first named suffix; first division lands in units[0].
        var index = -1
        while index < units.count - 1, round(value * 10) >= 10000 {
            value /= 1000
            index += 1
        }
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
