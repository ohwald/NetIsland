import CoreGraphics

/// Fixed dimensions of the island and card. The notch's own size is never
/// hard-coded — read it at runtime from `NSScreen.safeAreaInsets` and the
/// screen frame (185×32 pt on a 14″, 220×38 pt on a 16″; docs/research/design.md).
/// Every value sits on the 4 pt grid. Never hard-code these in a view.
enum Island {
    /// Expanded card width.
    static let cardWidth: CGFloat = 340
    /// Expanded card height. Fixed in v1: the content blocks are known.
    static let cardHeight: CGFloat = 340
    /// Card content never grows past this height; it scrolls beyond it.
    static let cardMaxHeight: CGFloat = 480

    /// Pill fallback (displays without a notch): capsule height and top margin.
    static let pillHeight: CGFloat = 28
    static let pillTopMargin: CGFloat = 8

    /// How far the island silhouette extends past each notch edge, so the
    /// concave ears (Radius.islandEar) have room to blend.
    static let earOverhang: CGFloat = 12

    /// Horizontal padding of content inside the card.
    static let cardPadding: CGFloat = 20
}
