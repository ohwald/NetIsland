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
    public static func covered(windows: [WindowList.Entry],
                               screenTopLeftFrame: CGRect) -> Bool {
        windows.contains { window in
            window.layer == 0
                && abs(window.frame.origin.x - screenTopLeftFrame.origin.x) < 2
                && abs(window.frame.origin.y - screenTopLeftFrame.origin.y) < 2
                && abs(window.frame.width - screenTopLeftFrame.width) < 2
                && abs(window.frame.height - screenTopLeftFrame.height) < 2
        }
    }

    /// Live check for one screen. `screenFrame` is the AppKit frame
    /// (bottom-left origin); `primaryMaxY` converts it to the top-left space.
    public static func coversScreen(_ screenFrame: CGRect, primaryMaxY: CGFloat) -> Bool {
        let topLeft = CGRect(x: screenFrame.origin.x,
                             y: primaryMaxY - screenFrame.maxY,
                             width: screenFrame.width, height: screenFrame.height)
        return covered(windows: WindowList.onScreen(), screenTopLeftFrame: topLeft)
    }
}
