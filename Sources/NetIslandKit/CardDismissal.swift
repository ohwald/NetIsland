import Foundation

/// Expanded-card dismissal (user request 2026-11-15): the card must not
/// demand a second click on the island to close. It dismisses itself when
/// the pointer has stayed away from it for `grace` seconds, and at once on
/// any click outside the panel. Clicks inside our own app never count — the
/// card's own tap already collapses, and the Settings window's controls
/// must keep working while the card is up.
public enum CardDismissal {
    /// Seconds the pointer may stay off the expanded card before it
    /// dismisses itself.
    public static let grace: TimeInterval = 2.5
}
