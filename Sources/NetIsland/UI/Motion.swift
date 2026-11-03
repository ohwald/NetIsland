import SwiftUI

/// Motion tokens. Every animation in the app goes through here, so a
/// per-feature speed setting and Reduce Motion can apply everywhere.
/// Never hard-code a duration or spring in a view.
nonisolated enum Motion {
    /// Card expand: critically damped — a click carries no momentum, so no
    /// overshoot (apple-design defaults). Response 0.35 keeps the category's
    /// timing. Animate width, never opacity, when growing the island shape.
    static func expand(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 1.0)
    }

    /// Collapse runs staged: content fades, the shape shrinks, the window
    /// orders out. Width again, never opacity on the shape.
    static let dismissShrink: Animation? = .easeIn(duration: 0.25)

    /// Hover feedback: appears at once, never shifts layout.
    static let hover: Animation? = .easeOut(duration: 0.12)

    /// Presses and small flips.
    static let quick: Animation? = .snappy(duration: 0.15)

    /// Selection moving through a live list.
    static let select: Animation? = .snappy(duration: 0.2)

    /// Speed digits: the number rolls, the unit suffix never does.
    /// Apply as `.contentTransition(.numericText())` + `.animation(quick, value:)`.
    static let numberRoll = quick

    /// Views never animate their first layout: overlays wait one frame,
    /// then use `appear`. Under Reduce Motion this is `nil`.
    static func appear(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.2)
    }

    /// How long the card window stays on screen during the staged collapse
    /// before it orders out (content 0.1 -> shrink 0.25 -> out 0.65).
    static let dismissOut: TimeInterval = 0.65
}
