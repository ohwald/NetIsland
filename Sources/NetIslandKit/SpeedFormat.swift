import Foundation

/// Display unit mode for the island readouts.
public enum SpeedUnit: String, CaseIterable, Sendable, Equatable {
    /// Auto-scaled byte units (KB/s → MB/s → …) — the default.
    case autoBytes = "autoBytes"
    /// Always shown in KB/s.
    case fixedKB = "fixedKB"
    /// Always shown in MB/s.
    case fixedMB = "fixedMB"
    /// Auto-scaled bit units (Kbps → Mbps → …).
    case autoBits = "autoBits"

    /// The stored preference string, or `.autoBytes` for anything else.
    public static func resolved(_ raw: String?) -> SpeedUnit {
        SpeedUnit(rawValue: raw ?? "") ?? .autoBytes
    }
}

/// Formats bytes-per-second for the island: auto-scaled units, one decimal.
/// Suffixes switch at 1000 (KB/s → MB/s → GB/s → TB/s); the value never
/// rounds up into the next unit (999.95 KB/s shows as 1.0 MB/s).
public enum SpeedFormat {
    public typealias SpeedUnit = NetIslandKit.SpeedUnit
    public static let units = ["KB/s", "MB/s", "GB/s", "TB/s"]

    public static let bitUnits = ["Kbps", "Mbps", "Gbps", "Tbps"]

    /// 0 → ("0.0", "KB/s"); 1_000_000 → ("1.0", "MB/s");
    /// 18_400_000 → ("18.4", "MB/s"); 1.2 GB/s → ("1.2", "GB/s").
    /// Negative input reads as zero.
    /// `unit` picks the display mode: auto-scaled bytes (default), fixed
    /// KB/s or MB/s, or auto-scaled bits (117_500_000 B/s → "940.0 Mbps").
    public static func format(_ bytesPerSecond: Double, unit: SpeedUnit = .autoBytes)
        -> (value: String, unit: String)
    {
        switch unit {
        case .autoBytes:
            return formatBytesPerSecond(max(0, bytesPerSecond), units: units)
        case .fixedKB:
            let kb = max(0, bytesPerSecond) / 1000
            return kb < 1000
                ? (String(format: "%.1f", kb), "KB/s")
                : (String(format: "%.0f", kb), "KB/s")
        case .fixedMB:
            let mb = max(0, bytesPerSecond) / 1_000_000
            return mb < 10
                ? (String(format: "%.2f", mb), "MB/s")
                : (String(format: "%.1f", mb), "MB/s")
        case .autoBits:
            return formatBytesPerSecond(max(0, bytesPerSecond) * 8, units: bitUnits)
        }
    }

    /// The shared scaling walk for `.autoBytes` and `.autoBits`: divide by
    /// 1000 while the rounded tenth would print as 1000.0 or more (safe
    /// against double noise at 999.95), landing small values in the first unit.
    private static func formatBytesPerSecond(_ scaled: Double, units scale: [String])
        -> (value: String, unit: String)
    {
        var value = scaled
        // -1 = bare count; the first division lands in scale[0].
        var index = -1
        while index < scale.count - 1, round(value * 10) >= 10000 {
            value /= 1000
            index += 1
        }
        if index < 0 {
            value /= 1000
            index = 0
        }
        return (String(format: "%.1f", value), scale[index])
    }

    /// The unit to show once for a pair when both directions share it.
    public static func sharedUnit(_ a: (value: String, unit: String),
                                  _ b: (value: String, unit: String)) -> String? {
        a.unit == b.unit ? a.unit : nil
    }

    /// Shortened unit for Dynamic Island compact/minimal slots
    /// (HIG recommends shortened units to keep leading & trailing balanced):
    /// bit units lose the trailing "ps" ("Mbps" → "Mb") and byte units keep
    /// their first letter ("KB/s" → "K", "MB/s" → "M", "GB/s" → "G", "TB/s" → "T").
    public static func shortUnit(_ unit: String) -> String {
        switch unit {
        case "Kbps": return "Kb"
        case "Mbps": return "Mb"
        case "Gbps": return "Gb"
        case "Tbps": return "Tb"
        default:
            guard let first = unit.first else { return "" }
            return String(first)
        }
    }

    /// Calm compact readout for the 13 pt system capsule pill:
    /// - < 0.05 KB/s → ("0", "K")
    /// - < 10 → 1 decimal ("1.3", "M") so low MB/s stays informative
    /// - ≥ 10 → rounded integer ("400", "K") — max 3 digits, eliminates
    ///   high-frequency ".1/.4/.7" decimal flicker and allows a larger 13 pt
    ///   font inside the compact slot without ellipsis truncation.
    /// Values rounding to 1000 promote cleanly to ("1.0", nextUnit).
    public static func compact(_ bytesPerSecond: Double, unit: SpeedUnit = .autoBytes)
        -> (value: String, unit: String)
    {
        // Fixed units never promote: same calm readout, capped digits.
        if unit == .fixedKB || unit == .fixedMB {
            let full = format(bytesPerSecond, unit: unit)
            let num = Double(full.value) ?? 0
            if num < 0.05 { return ("0", shortUnit(full.unit)) }
            if num < 10 { return (full.value, shortUnit(full.unit)) }
            let rounded = Int(num.rounded())
            let cap = unit == .fixedKB ? 99_999 : 9_999
            return ("\(min(max(rounded, 0), cap))", shortUnit(full.unit))
        }
        let scale = unit == .autoBits ? bitUnits : units
        let full = format(bytesPerSecond, unit: unit)
        let num = Double(full.value) ?? 0
        let idx = scale.firstIndex(of: full.unit) ?? 0
        if num < 0.05 {
            return ("0", shortUnit(full.unit))
        }
        if num < 10 {
            return (full.value, shortUnit(full.unit))
        }
        let rounded = Int(num.rounded())
        if rounded >= 1000, idx < scale.count - 1 {
            return ("1.0", shortUnit(scale[idx + 1]))
        }
        return ("\(rounded)", shortUnit(full.unit))
    }

    /// Data totals in auto byte units without the "/s": 4 GB total reads
    /// "4.0 GB" and can never flip to a bit unit.
    public static func formatBytes(_ bytes: Double) -> String {
        let formatted = format(bytes)
        return "\(formatted.value) \(formatted.unit.replacingOccurrences(of: "/s", with: ""))"
    }

    /// Dominant live speed for Dynamic Island minimal (37–45×37 pt) and
    /// limited-width (28×28 pt) presentations: e.g. 18.6 MB/s down, 3.1 KB/s
    /// up → ("↓", "19", "M"). Rounds to an integer so it stays legible inside
    /// a 45 pt oval without tiny text. `unit` picks the display mode.
    public static func minimal(down: Double, up: Double, unit: SpeedUnit = .autoBytes)
        -> (arrow: String, digits: String, unit: String)
    {
        let dominant = down >= up ? down : up
        let arrow = down >= up ? "↓" : "↑"
        let formatted = format(dominant, unit: unit)
        let rounded = Int((Double(formatted.value) ?? 0).rounded())
        return (arrow, "\(rounded)", shortUnit(formatted.unit))
    }
}
