import SwiftUI

// This folder compiles into two places: the app, and the capsule's extension
// (build.sh compiles these files together with ActivityPayload.swift and
// CapsuleActions.swift from the Kit, from source, into the extension's own
// module). So in the app the payload's types come from the NetIslandKit
// module, and in the extension from the same module as the views: the import
// is only made where there is a module to import.
#if canImport(NetIslandKit)
import NetIslandKit
#endif

// The capsule's panel, in files that compile into two places: the app (which
// renders them in a window for snapshots) and the capsule's extension (which
// shows them in the menu bar). So nothing here may need the app's own tokens
// (`Space`, `Palette`, `ThemeStore`): the payload carries every colour, and
// the spacing lives here. Spacing stays on the 4 pt grid like the rest of the app.

/// Spacing for the capsule's panel.
enum PanelSpace {
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
    static let xl: CGFloat = 20
    /// The graph's height in the capsule's panel, inside a card of 56 pt
    /// (matched to the approved design), and on the Dynamic Island, where
    /// the whole expanded view has 160 pt.
    static let graphHeight: CGFloat = 40
    static let islandGraphHeight: CGFloat = 32
}

/// Inks of the capsule's dark surfaces: white, and dims of it. Fixed in both
/// appearances, because the capsule and its panel are dark in both.
enum PanelInk {
    static let primary = Color.white
    static let secondary = Color.white.opacity(0.55)
    static let tertiary = Color.white.opacity(0.38)
    static let hairline = Color.white.opacity(0.12)
    static let keyline = Color.white.opacity(0.16)
    /// A card on the panel's surface.
    static let card = Color.white.opacity(0.06)
    /// An inset with a graph in it.
    static let inset = Color.white.opacity(0.08)
    /// A button's resting fill.
    static let control = Color.white.opacity(0.14)
    static let warning = Color(red: 0xFF / 255, green: 0x9F / 255, blue: 0x0A / 255)
    /// System blue, for an accent the payload does not name.
    static let systemBlue = Color(red: 0x0A / 255, green: 0x84 / 255, blue: 0xFF / 255)
    /// Ink's arrows: both directions, one grey.
    static let inkArrows = Color(red: 0xA8 / 255, green: 0xA8 / 255, blue: 0xAD / 255)
    /// The upload curve when both directions share a hue (Ink).
    static let inkSecondCurve = Color(red: 0x5A / 255, green: 0xD8 / 255, blue: 0xA6 / 255)

    static func hex(_ value: UInt32) -> Color {
        Color(red: Double((value >> 16) & 0xFF) / 255,
              green: Double((value >> 8) & 0xFF) / 255,
              blue: Double(value & 0xFF) / 255)
    }
}

/// Direction colours of the speed theme, read from the payload. Three cases:
/// a theme with two hues (Pulse, Neon, Aurora) colours arrows and curves;
/// Ink, whose hues are equal, keeps grey arrows, the accent for the download
/// curve and a plain second line; a payload from before the hues (nil) is
/// drawn as Ink.
enum PanelHues {
    private static func separated(_ net: LiveActivityNetworkIntel?) -> (down: Color, up: Color)? {
        guard let net, let down = net.downHex, let up = net.upHex, down != up else { return nil }
        return (PanelInk.hex(down), PanelInk.hex(up))
    }

    /// The accent the payload names, else system blue.
    static func accent(_ net: LiveActivityNetworkIntel?) -> Color {
        net?.accentHex.map(PanelInk.hex) ?? PanelInk.systemBlue
    }

    static func arrowDown(_ net: LiveActivityNetworkIntel?) -> Color {
        separated(net)?.down ?? PanelInk.inkArrows
    }

    static func arrowUp(_ net: LiveActivityNetworkIntel?) -> Color {
        separated(net)?.up ?? PanelInk.inkArrows
    }

    static func curveDown(_ net: LiveActivityNetworkIntel?) -> Color {
        separated(net)?.down ?? accent(net)
    }

    static func curveUp(_ net: LiveActivityNetworkIntel?) -> Color {
        separated(net)?.up ?? PanelInk.inkSecondCurve
    }
}

/// The compact capsule in the menu bar: two slots beside each other.
enum PanelCompact {
    /// Each slot's width, matched to Apple's own menu-bar pills. The compact
    /// value is at most five characters ("999.9"), so arrow, value and unit
    /// fit without an ellipsis.
    static let slotWidth: CGFloat = 58
    static let valueFont = Font.system(size: 13, weight: .semibold)
    static let unitFont = Font.system(size: 11, weight: .semibold)
    static let arrowFont = Font.system(size: 11, weight: .bold)
}

/// Font sizes of the capsule's panel. Text sizes are not spacing: they follow
/// the system text styles and sit wherever the type needs them.
enum PanelFont {
    static let caption = Font.system(size: 10, weight: .medium)
    static let footnote = Font.system(size: 11, weight: .medium)
    static let callout = Font.system(size: 12, weight: .medium)
    static let body = Font.system(size: 13, weight: .semibold)
    static let emphasis = Font.system(size: 17, weight: .semibold)
    static let title = Font.system(size: 32, weight: .bold)
    static let unitLarge = Font.system(size: 15, weight: .medium)

    static let arrowSmall = Font.system(size: 11, weight: .bold)
    static let arrowLarge = Font.system(size: 20, weight: .semibold)
}
