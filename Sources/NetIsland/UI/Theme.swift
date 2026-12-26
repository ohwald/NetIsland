import AppKit
import NetIslandKit
import Observation
import SwiftUI

/// One accent color in three shades. Everything else is Apple's look.
/// People pick the accent in Settings > Appearance (AppearanceSettings.swift).
/// Light and dark mode follow the Mac: there is no app-specific mode setting.
///   APP_ACCENT=mint NetIsland     run with another accent, to compare
struct Theme: Identifiable, Hashable {
    struct Shades: Hashable {
        let light: UInt32
        let base: UInt32
        let deep: UInt32
    }

    let id: String
    let name: String
    /// nil follows the accent color in System Settings.
    let shades: Shades?
    /// Text on the accent: white, or dark ink for bright accents like yellow.
    var darkText = false

    /// For `.tint`. nil keeps the system accent.
    var tint: Color? { shades.map { Color(hex: $0.base) } }
    /// The flat accent color.
    var accent: Color { tint ?? .accentColor }
    /// Accent-colored text and symbols on a plain or tinted background: the
    /// deep shade in light mode, the light shade in dark mode, so both read.
    var accentText: Color { shades.map { Color(light: $0.deep, dark: $0.light) } ?? .accentColor }
    /// Accent-color theme, localized at the display edge: `name` is the
    /// English key in the strings tables.
    var displayName: String { String(localized: String.LocalizationValue(name)) }
    /// Text and symbols on an accent fill.
    var onAccent: Color { darkText ? Color(hex: 0x16161C) : .white }

    static let all: [Theme] = [
        Theme(id: "system", name: "System", shades: nil),
        Theme(id: "blue", name: "Blue", shades: .init(light: 0x7CC0FF, base: 0x0A84FF, deep: 0x0064D2)),
        Theme(id: "indigo", name: "Indigo", shades: .init(light: 0xA5ADFF, base: 0x5E6AD2, deep: 0x4650B8)),
        Theme(id: "violet", name: "Violet", shades: .init(light: 0xB9A6FF, base: 0x7B5CFF, deep: 0x6342E6)),
        Theme(id: "pink", name: "Pink", shades: .init(light: 0xFF9CCB, base: 0xE84A93, deep: 0xC0306F)),
        Theme(id: "red", name: "Red", shades: .init(light: 0xFF8A9A, base: 0xE11D48, deep: 0xBE123C)),
        Theme(id: "orange", name: "Orange", shades: .init(light: 0xFFB87A, base: 0xF97316, deep: 0xC2410C)),
        Theme(id: "yellow", name: "Yellow", shades: .init(light: 0xFFE17A, base: 0xF5B800, deep: 0x946800), darkText: true),
        Theme(id: "mint", name: "Mint", shades: .init(light: 0x8EEBC4, base: 0x2BC48A, deep: 0x0F7A55), darkText: true),
        Theme(id: "teal", name: "Teal", shades: .init(light: 0x8BE9F5, base: 0x06B6D4, deep: 0x0E7490), darkText: true),
        Theme(id: "graphite", name: "Graphite", shades: .init(light: 0xC7C7CC, base: 0x7C7C84, deep: 0x55555C)),
    ]
}

/// Direction color pairs for download/upload, per speed theme. Arrows,
/// direction glyphs and curves take the hue; digits keep native ink. Each
/// direction carries a LIGHT variant (darkened for the light menu bar) and
/// a DARK variant (readable on the fixed black surfaces — card, pill, hover
/// wing). Hue pairs sit ≥ 150° apart so ↓ and ↑ never read as sisters.
///   APP_SPEEDTHEME=pulse NetIsland     run with another speed theme
struct SpeedTheme: Identifiable, Hashable {
    struct Direction: Hashable {
        let light: UInt32
        let dark: UInt32
        /// Adaptive: for native menu-bar ink.
        var adaptive: Color { Color(light: light, dark: dark) }
        /// NSColor twin of `adaptive` for AppKit-drawn surfaces (the menu
        /// bar status item): resolves against the drawing appearance.
        var adaptiveNSColor: NSColor {
            NSColor(name: nil) { appearance in
                switch appearance.bestMatch(from: [.aqua, .darkAqua,
                                                   .accessibilityHighContrastAqua,
                                                   .accessibilityHighContrastDarkAqua]) {
                case .darkAqua, .accessibilityHighContrastDarkAqua: NSColor(hex: dark)
                default: NSColor(hex: light)
                }
            }
        }
        /// Fixed dark variant: for the always-black island surfaces.
        var onIsland: Color { Color(hex: dark) }
    }

    let id: String
    let name: String
    /// Speed theme, localized at the display edge: `name` is the English
    /// key in the strings tables.
    var displayName: String { String(localized: String.LocalizationValue(name)) }
    let down: Direction
    let up: Direction
    /// False for Ink: both directions share one hue, so the curves keep the
    /// accent + opacity distinction and the legend arrows carry direction.
    let separatesDirections: Bool

    static let all: [SpeedTheme] = [
        SpeedTheme(id: "ink", name: "Ink",
                   down: .init(light: 0x5E5E63, dark: 0xA8A8AD),
                   up: .init(light: 0x5E5E63, dark: 0xA8A8AD),
                   separatesDirections: false),
        SpeedTheme(id: "pulse", name: "Pulse",
                   down: .init(light: 0x0071E3, dark: 0x0A84FF),
                   up: .init(light: 0xC25E00, dark: 0xFF9F0A),
                   separatesDirections: true),
        SpeedTheme(id: "neon", name: "Neon",
                   down: .init(light: 0x0090B8, dark: 0x64D2FF),
                   up: .init(light: 0xD70015, dark: 0xFF375F),
                   separatesDirections: true),
        SpeedTheme(id: "aurora", name: "Aurora",
                   down: .init(light: 0x218739, dark: 0x30D158),
                   up: .init(light: 0x7D3AAF, dark: 0xBF5AF2),
                   separatesDirections: true),
    ]
}

/// How loud one direction reads right now: idle dims, active keeps the
/// native ink, hot turns bold and takes the direction hue. The menu bar
/// stays silent — loudness is weight and hue, never animation.
enum SpeedTier: Equatable {
    case idle, active, hot

    /// 1 MB/s: above this, a direction is "running hot".
    static let hotFloor = 1_048_576.0

    static func of(_ bytesPerSecond: Double) -> SpeedTier {
        if bytesPerSecond < Traffic.idleFloor { return .idle }
        if bytesPerSecond >= hotFloor { return .hot }
        return .active
    }
}

/// The chosen accent and speed theme, saved in UserDefaults. Views that
/// read `theme` or `speedTheme` redraw when either changes.
@Observable
final class ThemeStore {
    static let shared = ThemeStore()

    /// The accent the app ships with. Keep "system", so the app follows the
    /// accent people chose for their Mac.
    static let defaultID = "system"

    /// The speed theme the app ships with: the monochrome look, unchanged.
    static let defaultSpeedID = "ink"

    /// The app's brand color, or nil. Like Apple's own apps, the brand shows
    /// only while the Mac's accent is Multicolor (System Settings >
    /// Appearance). Any other Mac accent wins. Example:
    /// Theme(id: "brand", name: "Brand", shades: .init(light: 0x8EEBC4, base: 0x2BC48A, deep: 0x0F7A55), darkText: true)
    static let brand: Theme? = nil

    var themeID: String {
        didSet {
            UserDefaults.standard.set(themeID, forKey: "appearance.accent")
            IslandWindowController.shared.model.publishSystemIsland(force: true)
        }
    }

    var speedThemeID: String {
        didSet { UserDefaults.standard.set(speedThemeID, forKey: "appearance.speedTheme") }
    }

    /// True while the Mac's accent is Multicolor.
    private(set) var macIsMulticolor = ThemeStore.readMulticolor()

    var theme: Theme {
        let chosen = Theme.all.first { $0.id == themeID } ?? Theme.all[0]
        if chosen.id == "system", macIsMulticolor, let brand = Self.brand {
            return Theme(id: "system", name: "System", shades: brand.shades, darkText: brand.darkText)
        }
        return chosen
    }

    var speedTheme: SpeedTheme {
        SpeedTheme.all.first { $0.id == speedThemeID } ?? SpeedTheme.all[0]
    }

    private init() {
        themeID = ProcessInfo.processInfo.environment["APP_ACCENT"]
            ?? UserDefaults.standard.string(forKey: "appearance.accent") ?? Self.defaultID
        speedThemeID = ProcessInfo.processInfo.environment["APP_SPEEDTHEME"]
            ?? UserDefaults.standard.string(forKey: "appearance.speedTheme") ?? Self.defaultSpeedID
        NotificationCenter.default.addObserver(forName: NSColor.systemColorsDidChangeNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.macIsMulticolor = ThemeStore.readMulticolor() }
        }
    }

    /// The Mac stores no accent number while the accent is Multicolor.
    private static func readMulticolor() -> Bool {
        UserDefaults.standard.object(forKey: "AppleAccentColor") == nil
    }
}

/// Accent and direction tokens for views. Never hard-code an accent or
/// direction hex in a view.
enum Palette {
    static var accent: Color { ThemeStore.shared.theme.accent }
    static var accentText: Color { ThemeStore.shared.theme.accentText }
    static var onAccent: Color { ThemeStore.shared.theme.onAccent }

    static var speed: SpeedTheme { ThemeStore.shared.speedTheme }
    /// Download hue, adaptive — for native menu-bar ink.
    static var down: Color { speed.down.adaptive }
    /// Download hue on the fixed black surfaces (card, pill, hover wing).
    static var downOnIsland: Color { speed.down.onIsland }
    /// Upload hue, adaptive — for native menu-bar ink.
    static var up: Color { speed.up.adaptive }
    /// Upload hue on the fixed black surfaces.
    static var upOnIsland: Color { speed.up.onIsland }
    /// False for Ink: the curves keep the accent + opacity distinction.
    static var separatesDirections: Bool { speed.separatesDirections }
}

extension View {
    /// Applies the chosen accent to everything below. Put it on every scene's root.
    func themed() -> some View {
        modifier(Themed())
    }
}

private struct Themed: ViewModifier {
    private var store = ThemeStore.shared

    func body(content: Content) -> some View {
        content.tint(store.theme.tint)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(nsColor: NSColor(hex: hex))
    }

    /// A color with a light and a dark value: Color(light: 0x0064D2, dark: 0x7CC0FF).
    /// Add the two high-contrast values for Increase Contrast; they default
    /// to the normal ones.
    init(light: UInt32, dark: UInt32, highContrastLight: UInt32? = nil, highContrastDark: UInt32? = nil) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            switch appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua,
                                               .accessibilityHighContrastDarkAqua]) {
            case .darkAqua: NSColor(hex: dark)
            case .accessibilityHighContrastAqua: NSColor(hex: highContrastLight ?? light)
            case .accessibilityHighContrastDarkAqua: NSColor(hex: highContrastDark ?? dark)
            default: NSColor(hex: light)
            }
        })
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}
