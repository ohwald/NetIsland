import Foundation

/// The four mutually exclusive presentation modes for NetIsland's collapsed
/// speed readout. Exactly ONE surface is active at any time — never two or
/// three simultaneously.
public enum DisplayMode: String, CaseIterable, Codable, Hashable, Sendable {
    /// Hero mode on macOS 27.3+: system Live Activity capsule in the menu bar
    /// (or Dynamic Island on OLED MacBooks).
    case systemPill
    /// Both ↓ and ↑ clusters packed cleanly to the left of the notch cutout
    /// (falls back to a flush 22 pt pill on notchless displays).
    case notchLeft
    /// ↓ left of the notch, ↑ right of the notch, adapting to runtime
    /// `NSScreen.safeAreaInsets` across 14″ / 16″ / non-notch Mac models.
    case notchFlanks
    /// Compact two-row iStat-style readout inside the menu bar status icon area.
    case menuBarIcons

    /// True when the self-drawn NSPanel renders collapsed speed flanks.
    public var showsNSPanelFlanks: Bool {
        self == .notchLeft || self == .notchFlanks
    }

    /// True when the NSPanel must keep both clusters left of the notch cutout.
    public var forcesLeftOnly: Bool {
        self == .notchLeft
    }

    /// True when the iStat-style `NSStatusItem` readout owns the menu bar.
    public var showsMenuBarItem: Bool {
        self == .menuBarIcons
    }

    /// True when the macOS 27.3+ system Live Activity capsule owns the readout.
    public var showsSystemPill: Bool {
        self == .systemPill
    }

    /// True on macOS 27.3+ where system Live Activities own the capsule.
    public static var systemPillSupported: Bool {
        if #available(macOS 27.3, *) { return true }
        return false
    }

    /// Modes selectable on the current OS build.
    public static func available(supportsSystemPill: Bool = systemPillSupported) -> [DisplayMode] {
        supportsSystemPill
            ? [.systemPill, .notchLeft, .notchFlanks, .menuBarIcons]
            : [.notchLeft, .notchFlanks, .menuBarIcons]
    }

    /// Resolves a stored preference string with safe fallback for older macOS.
    public static func resolved(_ raw: String?, supportsSystemPill: Bool = systemPillSupported) -> DisplayMode {
        let defaultMode: DisplayMode = supportsSystemPill ? .systemPill : .notchFlanks
        guard let raw, let parsed = DisplayMode(rawValue: raw) else {
            return defaultMode
        }
        if parsed == .systemPill && !supportsSystemPill {
            return .notchFlanks
        }
        return parsed
    }
}
