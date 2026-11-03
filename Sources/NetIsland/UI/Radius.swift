import SwiftUI

/// Corner radii. Values are category-standard for notch islands:
/// concave "ears" that blend into the notch and a convex bottom
/// (see docs/research/design.md, NotchShape measurements).
/// Never hard-code a radius in a view.
nonisolated enum Radius {
    /// Chips and key caps.
    static let xs: CGFloat = 6
    /// Controls.
    static let sm: CGFloat = 8
    /// Row hover fills.
    static let row: CGFloat = 10
    /// Cards.
    static let md: CGFloat = 12
    /// Widgets.
    static let lg: CGFloat = 18
    /// Floating glass.
    static let xl: CGFloat = 26

    // Island geometry (the notch silhouette).
    /// Concave ear radius where the island meets the menu bar.
    static let islandEar: CGFloat = 10
    /// Convex bottom corners of island and card.
    static let islandBottom: CGFloat = 16
    /// A capsule (pill fallback) uses height / 2 — see Island.pillHeight.
}
