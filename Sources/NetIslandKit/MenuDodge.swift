import CoreGraphics
import Foundation

/// Measures how far the status-item run occupies the menu bar beside the
/// notch, so the flanks can dodge into free space instead of covering icons.
/// Windows come from `CGWindowListCopyWindowInfo(.optionOnScreenOnly)` —
/// permission-free (bounds and layer only; titles are TCC-gated).
public enum MenuDodge {
    /// Occupied extent measured outward from each notch edge (points).
    /// Only status-window-layer (25) icon-sized windows inside the menu-bar
    /// band count; the full-width menu-bar backdrop and our own panel are
    /// excluded (pass the panel's window number to exclude it).
    public static func extents(notchLeft: CGFloat, notchRight: CGFloat,
                               bandTop: CGFloat, bandHeight: CGFloat,
                               windows: [(frame: CGRect, layer: Int, number: Int)],
                               excluding ownWindow: Int?) -> (left: CGFloat, right: CGFloat) {
        var right: CGFloat = 0
        var left: CGFloat = 0
        for window in windows {
            guard window.layer == 25, window.number != (ownWindow ?? -1) else { continue }
            let frame = window.frame
            // Icon-sized windows inside the menu-bar band. The full-width
            // menu-bar backdrop (which also sits at layer 25 on some builds)
            // fails the height and width checks.
            guard frame.height <= bandHeight + 4, frame.width <= 300,
                  frame.minY >= bandTop - 4, frame.maxY <= bandTop + bandHeight + 4 else { continue }
            // Right side: status items live right of the notch and grow
            // rightward. Scan a corridor of 400 pt.
            if frame.maxX > notchRight, frame.minX < notchRight + 400 {
                right = max(right, frame.maxX - notchRight)
            }
            // Left side: app-menu territory. Status items here are rare
            // (rare utilities); measure to the window's near edge.
            if frame.minX < notchLeft, frame.maxX > notchLeft - 400 {
                left = max(left, notchLeft - frame.maxX)
            }
        }
        return (left, right)
    }
}
