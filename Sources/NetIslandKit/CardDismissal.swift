import Foundation

/// Expanded-card dismissal: the card closes only when the user clicks
/// outside the panel (desktop, other apps, dead menu-bar space). Own-app
/// clicks never count — the card's own tap already collapses, and the
/// Settings window's controls must keep working while the card is up.
///
/// There is no pointer-away auto-dismiss: staring at the card must not
/// close it.
public enum CardDismissal {
    /// Retained for SelfTest / call-site compatibility. Auto-dismiss after
    /// pointer-away was removed; outside-click is the only live path.
    public static let grace: TimeInterval = .infinity
}
