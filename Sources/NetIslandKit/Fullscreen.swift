import CoreGraphics
import Foundation

/// Detects a fullscreen app space covering a screen, from the window
/// server's on-screen list (no permission needed).
public enum Fullscreen {
    /// True when an on-screen normal-layer (0) window covers the given
    /// screen frame in the top-left-origin coordinate space CGWindowBounds
    /// uses (within a 2 px rounding tolerance). Only such windows are
    /// fullscreen spaces; our own status-bar-level panel and the menu bar
    /// sit on higher layers.
    public static func covered(windows: [(bounds: CGRect, layer: Int)],
                               screenTopLeftFrame: CGRect) -> Bool {
        windows.contains { window in
            window.layer == 0
                && abs(window.bounds.origin.x - screenTopLeftFrame.origin.x) < 2
                && abs(window.bounds.origin.y - screenTopLeftFrame.origin.y) < 2
                && abs(window.bounds.width - screenTopLeftFrame.width) < 2
                && abs(window.bounds.height - screenTopLeftFrame.height) < 2
        }
    }

    /// Live check for one screen. `screenFrame` is the AppKit frame
    /// (bottom-left origin); `primaryMaxY` converts it to the top-left space.
    public static func coversScreen(_ screenFrame: CGRect, primaryMaxY: CGFloat) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID)
            as? [[String: Any]] else { return false }
        let windows = list.compactMap { entry -> (bounds: CGRect, layer: Int)? in
            guard let layer = entry[kCGWindowLayer as String] as? Int,
                  let bounds = entry[kCGWindowBounds as String] as? [String: CGFloat] else { return nil }
            return (CGRect(x: bounds["X"] ?? 0, y: bounds["Y"] ?? 0,
                           width: bounds["Width"] ?? 0, height: bounds["Height"] ?? 0), layer)
        }
        let topLeft = CGRect(x: screenFrame.origin.x,
                             y: primaryMaxY - screenFrame.maxY,
                             width: screenFrame.width, height: screenFrame.height)
        return covered(windows: windows, screenTopLeftFrame: topLeft)
    }
}
