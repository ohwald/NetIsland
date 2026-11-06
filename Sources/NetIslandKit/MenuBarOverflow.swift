import CoreGraphics

/// Pure decisions about macOS's "show hidden menu bar items" toggle.
///
/// The app target reads identifiers and icon frames from the Accessibility
/// tree; these functions turn those plain values into a layout verdict.
/// Keeping them here — with no AppKit, ApplicationServices or main-actor
/// dependency — is what makes the whole matrix unit-testable. Live probes
/// measured the collapsed/expanded identifier pair and a secondary display
/// whose leftmost icon moved from -684 to -1310 against an island at
/// -1112..-828 (docs/architecture-review-2026-11-06.md, M9).
public enum MenuBarOverflow {
    /// Prefix of macOS's overflow toggle AXIdentifier. Third-party menu-bar
    /// managers use other identifiers, so callers must not rely on this to
    /// detect expansion — the icon-position check covers them instead.
    public static let identifierPrefix = "menu-bar-overflow-indicator"

    public static func isOverflowToggle(_ identifier: String) -> Bool {
        identifier.hasPrefix(identifierPrefix)
    }

    /// Collapsed: `menu-bar-overflow-indicator`; expanded:
    /// `menu-bar-overflow-indicator-expanded`. Primary and secondary
    /// displays toggle independently (verified with AXPress on macOS 27.2).
    public static func isExpanded(identifier: String) -> Bool {
        identifier.hasSuffix("-expanded")
    }

    public static func anyExpanded(in identifiers: [String]) -> Bool {
        identifiers.contains { isExpanded(identifier: $0) }
    }

    /// Whether the leftmost status icon has spread left of the island's left
    /// edge. nil means the geometry could not be read, which is not a reason
    /// to hide anything.
    public static func iconsReachLeft(of threshold: CGFloat,
                                      leftmostIconX: CGFloat?) -> Bool? {
        guard let leftmostIconX else { return nil }
        return leftmostIconX < threshold
    }

    /// Hide the collapsed speeds when any toggle is expanded, or when icons
    /// have physically reached the island. The geometric check never applies
    /// to the pill — it sits mid-screen with the whole icon run to its left,
    /// so applying it would hide the pill's speeds permanently (S-029).
    public static func shouldHideSpeeds(toggleExpanded: Bool,
                                        iconsIntrude: Bool?,
                                        isPill: Bool) -> Bool {
        toggleExpanded || (!isPill && iconsIntrude == true)
    }
}
