import SwiftUI

/// Motion tokens. Every animation in the app goes through here, so a
/// per-feature speed setting and Reduce Motion can apply everywhere.
/// Never hard-code a duration or spring in a view.
nonisolated enum Motion {
    /// The island's signature spring — response and damping shared by the
    /// AppKit window-frame spring (IslandWindow.swift's SpringFrameAnimator)
    /// and the SwiftUI card-content bloom, so both read as ONE pull-out
    /// motion. Card expand: soft bounce on an occasional, playful surface
    /// (AUDIT.md §4 bounce range 0.1–0.3; user requested springy).
    /// Animate width, never opacity, when growing the island shape.
    static let springResponse: Double = 0.4
    static let springDamping: Double = 0.82

    static func expand(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil
            : .spring(response: springResponse, dampingFraction: springDamping)
    }

    /// The card content blooms out of the notch while the pull-out spring
    /// is still landing (0.18 s into a ~0.4 s response): the shape leads,
    /// the content follows — never a plain fade on a growing shape.
    static let revealDelay: TimeInterval = 0.18

    /// The collapse (retract-into-the-notch) spring: snappier than the
    /// expand (exits read better quick — AUDIT.md §2) and it must be fully
    /// settled by `collapseDuration`, because the flanks swap in exactly
    /// then and the panel snaps to the strip in the same run-loop turn.
    static let retractResponse: Double = 0.3

    /// Card content fade during the one-piece collapse: the content fades ON
    /// the shrinking shape (parallel), never before it (AUDIT.md §2 — exits
    /// ease-out). Under Reduce Motion the hide is instant; opacity feedback
    /// survives.
    /// Critically damped spring for frequent hover/peek transitions (Apple
    /// Fluid Interfaces §4: zero overshoot when there is no flick momentum).
    static let hoverDamping: Double = 1.0

    static func dismissFade(reduceMotion: Bool) -> Animation? {
        // Under Reduce Motion keep a gentle opacity transition while motion
        // (position/scale springs) is dropped (Apple HIG §14 / AUDIT §6).
        .easeOut(duration: 0.15)
    }

    /// Hover growth: the wing extends from the notch with a critically damped
    /// spring — smooth settle, zero bounce on a frequent hover surface.
    /// Under Reduce Motion the state flips with no animation.
    static func hoverGrow(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .spring(response: 0.3, dampingFraction: hoverDamping)
    }

    /// Presses and small flips. Under Reduce Motion the state flips with
    /// no animation.
    static func quick(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .snappy(duration: 0.15)
    }

    /// Speed digits roll: readable without smearing (AUDIT.md §2,
    /// occasional text changes 200–250 ms). The number rolls, the unit
    /// suffix never does.
    /// Apply as `.contentTransition(.numericText())` + `.animation(numberRoll, value:)`.
    /// Do not use this on the 1 Hz collapsed readout: `numericText` keeps
    /// CoreGraphics glyph bitmaps alive for every digit change.
    static let numberRoll: Animation? = .snappy(duration: 0.25)

    /// Inserted content (card rows, feedback swaps) fades in with `appear`
    /// under the view's `animating` gate. Views never animate their first
    /// layout. Under Reduce Motion this is `nil`.
    static func appear(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.2)
    }

    /// Hover intent: the peek arms only after the pointer rests this long
    /// on the notch — brushing it on the way to a menu bar icon never pops
    /// the row (the wing material still flips at once).
    static let hoverIntentDelay: Duration = .milliseconds(90)

    /// Pointer-exit debounce: the peek retracts this long after hover-out,
    /// so dithering across the notch's bottom edge — or onto the peeked
    /// row — never bounces the strip.
    static let hoverExitDelay: Duration = .milliseconds(120)

    /// Speed-tier ink flips (idle dim ⇄ active ink) fade quickly instead of
    /// stepping. Under Reduce Motion the state flips with no animation.
    static func tierFade(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.15)
    }

    /// The one-piece collapse clock: the window shrink (AppKit) and the
    /// card-mounted hold (model) share this single duration, so the flanks
    /// swap in exactly as the shape lands.
    static let collapseDuration: TimeInterval = 0.35
    /// How long the "Copied" flash holds before the value returns.
    static let copiedHold: TimeInterval = 1.5
}
