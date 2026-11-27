import CoreGraphics
import Foundation

/// Reads the window server's on-screen list (permission-free: bounds, layer
/// and window number only; titles are TCC-gated). One parse shared by every
/// consumer — Fullscreen's coverage verdict and the dodge's layer-25 scan —
/// so a parsing regression lands in a table test, not in a live probe.
public enum WindowList {
    public typealias Entry = (frame: CGRect, layer: Int, number: Int)

    /// Pure parse of one CGWindowListCopyWindowInfo entry. nil when the
    /// entry lacks a layer, bounds, or window number — the API always
    /// provides all three, so dropping keeps the parse strict and the
    /// dodge (which keys on the window number) safe by construction.
    public static func parse(_ entry: [String: Any]) -> Entry? {
        guard let layer = entry[kCGWindowLayer as String] as? Int,
              let bounds = entry[kCGWindowBounds as String] as? [String: CGFloat],
              let number = entry[kCGWindowNumber as String] as? Int else { return nil }
        return (CGRect(x: bounds["X"] ?? 0, y: bounds["Y"] ?? 0,
                       width: bounds["Width"] ?? 0, height: bounds["Height"] ?? 0),
                layer, number)
    }

    /// Pure parse of a whole result list; entries that fail to parse drop.
    public static func parse(_ list: [[String: Any]]) -> [Entry] {
        list.compactMap(parse)
    }

    /// Live query: on-screen windows as (frame, layer, number) in the
    /// top-left-origin coordinate space CGWindowBounds uses.
    public static func onScreen() -> [Entry] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID)
            as? [[String: Any]] else { return [] }
        return parse(list)
    }
}
