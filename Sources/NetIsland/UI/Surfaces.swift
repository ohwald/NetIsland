import AppKit
import SwiftUI

/// Surfaces and their inks.
///
/// The island and card are a **documented exception** to "no fixed black in
/// chrome" (mac-design): the shape must blend with the hardware notch, which
/// is pure black in both appearances. Everything drawn on that black is
/// fixed white — `.primary` would flip to black in light mode and vanish.
/// Views outside the island never use these; they use system colors.
enum Surface {
    /// Island and card fill: fixed black, all appearances.
    static let island = Color.black
    /// Primary text and symbols on the island: fixed white.
    static let islandText = Color.white
    /// Secondary text on the island (labels, units, dimmed digits).
    static let islandSecondary = Color.white.opacity(0.55)
    /// Hairlines and separators on the island.
    static let islandHairline = Color.white.opacity(0.12)
    /// The card's top edge: light catching the material where it meets the
    /// menu bar (§12 materialize). Brighter than a hairline, dimmer than ink.
    static let islandTopGlow = Color.white.opacity(0.18)

    /// Hover fill on system surfaces (Settings rows, card rows if they ever
    /// leave the island black). Four appearance values: Increase Contrast
    /// doubles the alpha.
    static let hover = hoverFill(normal: 0.06, highContrast: 0.12)

    private static func hoverFill(normal: CGFloat, highContrast: CGFloat) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let base: NSColor
            let alpha: CGFloat
            switch appearance.bestMatch(from: [.aqua, .darkAqua, .accessibilityHighContrastAqua,
                                               .accessibilityHighContrastDarkAqua]) {
            case .aqua:
                base = .black; alpha = normal
            case .accessibilityHighContrastAqua:
                base = .black; alpha = highContrast
            case .accessibilityHighContrastDarkAqua:
                base = .white; alpha = highContrast
            default:
                base = .white; alpha = normal
            }
            return base.withAlphaComponent(alpha)
        })
    }

    /// One warning color (traffic alerts, v2 notifications).
    static let warning = Color.orange
}
