import CoreGraphics

/// Pure layout arithmetic for the notch island. The app target converts
/// `NSScreen` into these plain values; nothing here imports AppKit, so the
/// geometry behind four past layout bugs is finally unit-testable.
///
/// Frames use NSScreen coordinates (bottom-left origin), matching the values
/// the controller feeds to `NSPanel.setFrame`.
public struct NotchGeometry {
    public var screenFrame: CGRect
    public var leftArea: CGRect?
    public var rightArea: CGRect?
    public var topInset: CGFloat
    public var metrics: Metrics

    /// Fixed dimensions, normally `UI/Layout.swift`'s `Island` constants.
    /// Kept as a value so tests can use any grid, not just the shipped one.
    public struct Metrics {
        public var flank: CGFloat
        public var clearance: CGFloat
        public var pillWidth: CGFloat
        public var pillHeight: CGFloat
        public var pillTopMargin: CGFloat
        public var cardWidth: CGFloat
        public var cardHeight: CGFloat

        public init(flank: CGFloat, clearance: CGFloat, pillWidth: CGFloat,
                    pillHeight: CGFloat, pillTopMargin: CGFloat,
                    cardWidth: CGFloat, cardHeight: CGFloat) {
            self.flank = flank
            self.clearance = clearance
            self.pillWidth = pillWidth
            self.pillHeight = pillHeight
            self.pillTopMargin = pillTopMargin
            self.cardWidth = cardWidth
            self.cardHeight = cardHeight
        }
    }

    public init(screenFrame: CGRect, leftArea: CGRect?, rightArea: CGRect?,
                topInset: CGFloat, metrics: Metrics) {
        self.screenFrame = screenFrame
        self.leftArea = leftArea
        self.rightArea = rightArea
        self.topInset = topInset
        self.metrics = metrics
    }

    /// Collapsed island frame, anchored at the notch's LEFT edge. Normal
    /// mode spans the cutout plus the right flank and dodge; left-only keeps
    /// the whole panel LEFT of the cutout so pixels never land on the
    /// housing (framebuffer captures still show them). nil when the screen
    /// has no notch or the auxiliary areas do not describe one.
    public func islandFrame(slot: CGFloat, dodge: CGFloat, leftOnly: Bool) -> CGRect? {
        guard topInset > 0,
              let left = leftArea, let right = rightArea else { return nil }
        let notchWidth = screenFrame.width - left.width - right.width
        guard notchWidth > 40, notchWidth < screenFrame.width / 2 else { return nil }
        let width: CGFloat
        let x: CGFloat
        if leftOnly {
            width = slot + 2 * metrics.flank + metrics.clearance
            x = left.maxX - width
        } else {
            width = slot + 2 * metrics.flank + notchWidth + dodge
            x = left.maxX - metrics.flank - slot
        }
        return CGRect(x: x,
                      y: screenFrame.maxY - topInset,
                      width: width,
                      height: topInset)
    }

    /// The notch band itself: the cutout's x-range at the menu-bar strip's
    /// y and height. The expand/collapse spring anchors the panel here —
    /// black on the black housing, so a shape can appear or vanish at this
    /// rect with nothing visible — before growing outward (or after
    /// retracting). nil when the screen has no usable notch.
    public func notchFrame() -> CGRect? {
        guard topInset > 0,
              let left = leftArea, let right = rightArea else { return nil }
        let notchWidth = screenFrame.width - left.width - right.width
        guard notchWidth > 40, notchWidth < screenFrame.width / 2 else { return nil }
        return CGRect(x: left.maxX, y: screenFrame.maxY - topInset,
                      width: notchWidth, height: topInset)
    }

    /// Opaque capsule for a notchless display: centered, below the top edge.
    public func pillFrame() -> CGRect {
        CGRect(x: screenFrame.midX - metrics.pillWidth / 2,
               y: screenFrame.maxY - metrics.pillTopMargin - metrics.pillHeight,
               width: metrics.pillWidth,
               height: metrics.pillHeight)
    }

    /// Height of a card that shows content `content` tall in full: the
    /// content plus the chrome around it (the notch band `island`, the card
    /// padding above and below, the footer block and the spacing above it),
    /// rounded UP to the 4 pt grid so the scroll area is never a fraction
    /// short of its content, and never past `max` (the room the screen
    /// has) — beyond that the card stops growing and the content scrolls.
    public static func fittedCardHeight(content: CGFloat, footer: CGFloat,
                                        island: CGFloat, padding: CGFloat,
                                        spacing: CGFloat, max: CGFloat) -> CGFloat {
        let ideal = content + footer + spacing + 2 * padding + island
        return min((ideal / 4).rounded(.up) * 4, max)
    }

    /// Expanded card frame: same top-center anchor as the island.
    public func expandedFrame() -> CGRect {
        CGRect(x: screenFrame.midX - metrics.cardWidth / 2,
               y: screenFrame.maxY - metrics.cardHeight,
               width: metrics.cardWidth,
               height: metrics.cardHeight)
    }

    /// Chooses the two-sided layout only when the measured status-icon run
    /// provably fits right of the cutout; otherwise the safe left-only
    /// layout wins. Inputs come from the controller's AX / CGWindowList
    /// scan. `notchRight` is a GLOBAL x, so the budget is measured from the
    /// screen's right edge (`maxX`) — using `frame.width` mixed global and
    /// relative coordinates and over-counted the space on secondary
    /// displays.
    public func layoutDecision(occupied: CGFloat, leadingGap: CGFloat,
                               notchRight: CGFloat) -> (dodge: CGFloat, leftOnly: Bool) {
        let available = screenFrame.maxX - notchRight - metrics.flank
        var leftOnly = true
        var dodge: CGFloat = 0
        if occupied > 0, leadingGap >= metrics.flank + 8 {
            leftOnly = false
        } else if occupied > 0, occupied + 8 + metrics.flank <= available,
                  // A large dodge means the icon run stretches far right of
                  // the cutout. Pushing the ↑ cluster past it moves the panel
                  // hundreds of points, splits the two clusters, and lands
                  // them on OTHER menu-bar widgets: the 27.2 AX read only
                  // sees some of those icons, so "the space past the run" is
                  // not actually empty. Live case (2026-11-06): icons at
                  // 1048..1123 and 1197..1295 gave occupied 338.5, dodge
                  // 346.5 and a 756 pt panel whose ↑ cluster overlapped the
                  // other speed widgets. Cap the shift at two flanks; beyond
                  // that the stable left-only layout wins (short dodges past
                  // a compact icon run still work).
                  occupied + 8 <= 2 * metrics.flank {
            leftOnly = false
            dodge = occupied + 8
        }
        return (dodge: dodge, leftOnly: leftOnly)
    }

    /// The dodge gap's x range inside the content container: everything
    /// between the notch zone's end and the ↑ cluster — dead to the mouse.
    public static func gapRange(width: CGFloat, dodge: CGFloat,
                                flank: CGFloat) -> Range<CGFloat> {
        let start = max(width - flank - dodge, 0)
        return start..<(start + dodge)
    }

    /// Whether the collapsed island should render as a floating capsule.
    /// Notched placement keeps the island only when the chosen screen
    /// actually produced an island frame. The controller's `notchScreen`
    /// falls back to the main display, so a notchless Mac would otherwise
    /// drop pill mode on the next screen-parameter refresh.
    public static func usesPill(placementNotched: Bool,
                                islandFrameAvailable: Bool) -> Bool {
        !placementNotched || !islandFrameAvailable
    }
}
