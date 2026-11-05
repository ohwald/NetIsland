import SwiftUI

/// Motion tokens. Every animation in the app goes through here, so a
/// per-feature speed setting and Reduce Motion can apply everywhere.
/// Never hard-code a duration or spring in a view.
nonisolated enum Motion {
    /// Card expand: soft bounce on an occasional, playful surface
    /// (AUDIT.md §4 bounce range 0.1–0.3; user requested springy).
    /// Animate width, never opacity, when growing the island shape.
    static func expand(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.82)
    }

    /// Collapse runs staged: content fades, the shape shrinks, the window
    /// orders out. Width again, never opacity on the shape.
    static let dismissShrink: Animation? = .easeIn(duration: 0.25)

    /// Hover growth: the wing extends from the notch with a spring — the
    /// island morphs like a Live Activity pill, it never slides or jumps.
    /// Under Reduce Motion the state flips with no animation.
    static func hoverGrow(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.8)
    }

    /// Presses and small flips.
    static let quick: Animation? = .snappy(duration: 0.15)

    /// Selection moving through a live list.
    static let select: Animation? = .snappy(duration: 0.2)

    /// Speed digits roll: readable without smearing (AUDIT.md §2,
    /// occasional text changes 200–250 ms). The number rolls, the unit
    /// suffix never does.
    /// Apply as `.contentTransition(.numericText())` + `.animation(numberRoll, value:)`.
    static let numberRoll: Animation? = .snappy(duration: 0.25)

    /// Views never animate their first layout: overlays wait one frame,
    /// then use `appear`. Under Reduce Motion this is `nil`.
    static func appear(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.2)
    }

    /// How long the card window stays on screen during the staged collapse
    /// before it orders out (content 0.1 -> shrink 0.25 -> out 0.65).
    static let dismissOut: TimeInterval = 0.65
}
