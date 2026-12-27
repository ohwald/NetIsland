import CoreGraphics

/// Fixed dimensions of the island and card. The notch's own size is never
/// hard-coded — read it at runtime from `NSScreen.safeAreaInsets` and the
/// screen frame (185×32 pt on a 14″, 220×38 pt on a 16″).
/// Every value sits on the 4 pt grid. Never hard-code these in a view.
enum Island {
    /// Expanded card width.
    static let cardWidth: CGFloat = 340
    /// Expanded card height BEFORE the card has been measured. The card is
    /// not a fixed height: CardView reports how tall its content is and
    /// `IslandModel.cardHeight` fits the panel to it (within the room the
    /// screen has). The blocks are variable — up to eight interface rows,
    /// optional Wi-Fi rows, the Usage and address blocks — and the fixed
    /// 680 put a scrollbar beside eight rows (user report 2026-12-27).
    /// This is the first frame of a very first open, while the measurement
    /// lands, and the fallback if it never does.
    static let cardHeight: CGFloat = 680
    /// The fitted card stops this far above the usable area's floor (the
    /// Dock). Past it the card stops growing and the content scrolls —
    /// the one case a scroller is honest.
    static let cardBottomMargin: CGFloat = 24

    /// Pill fallback (displays without a notch): 22 pt capsule at top 1 pt
    /// sits flush inside the standard 24 pt non-notch menu bar (0 pt overhang;
    /// the old 28 pt @ top 8 pt hung 12 pt down into app title bars).
    static let pillHeight: CGFloat = 22
    static let pillTopMargin: CGFloat = 1
    static let pillWidth: CGFloat = 200
    /// Collapsed speed flanks: each cluster's width beside the notch
    /// (fits "↓18.6 MB/s" and the trailing "↑12.3 KB/s" cluster at 11 pt).
    /// The notch itself stays clear.
    static let flankWidth: CGFloat = 84

    /// Fixed-width fields inside a flank (2026-11-15, user brief): the
    /// arrow+value PAIR and the unit each get a constant slot so a longer
    /// number never slides the cluster. The pair is one glued field — the
    /// arrow always hugs its digits — and the leftover width lands on the
    /// cluster's OUTER edge, never at the ↓|↑ seam (a seam-side gap made
    /// the ↑ arrow read as part of the download group). Widths are
    /// MEASURED at the flank font (11 pt semibold monospacedDigit), not
    /// estimated: "999.9" = 32.81, "↓" = 8.89, "MB/s" = 27.20 — the first
    /// estimate (32/26) wrapped "120.3" mid-number. SpeedFormat's ≤ "999.9"
    /// invariant keeps the fields clip-free.
    static let flankPairWidth: CGFloat = 45
    static let flankUnitWidth: CGFloat = 29

    /// Hover region slot: extends the window leftward on hover so the flag
    /// + country shows beside ↓ instead of replacing it (fits
    /// "🇭🇰 HK" + padding at 11 pt).
    static let regionSlotWidth: CGFloat = 56

    /// Left-only mode: space kept clear between the ↑ cluster and the
    /// cutout's left edge. Secondary-display menu bars clone the primary's
    /// icons and the clones hug the cutout, but their frames are invisible
    /// to AX and CGWindowList — this fixed clearance covers the leading
    /// chevron so it stays visible and clickable.
    static let cloneClearance: CGFloat = 60

    /// Minimum gap between the frontmost app's menu run and the island's
    /// left edge. A run that reaches past this yields the speeds.
    static let menuClearance: CGFloat = 16

    /// Horizontal padding of content inside the card.
    static let cardPadding: CGFloat = 20
}
