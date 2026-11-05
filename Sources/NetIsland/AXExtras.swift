import AppKit
import ApplicationServices
import Foundation

/// Reads the on-screen frames of every status icon from the Accessibility
/// tree (menu bar extras of each running app, plus Control Center's system
/// items). macOS 27 composites all icons inside the menu-bar window, so
/// CGWindowList cannot see them individually — AX is the only measurement.
///
/// Requires the Accessibility grant; until it is given, `granted` is false
/// and every call returns an empty list (the flanks fall back to covering).
@MainActor
enum AXExtras {
    /// True when at least one app's extras tree answers an AX read.
    static var granted: Bool {
        !iconFrames().isEmpty || canaryReadable
    }

    /// Control Center always exposes an extras menu bar; if even that read
    /// fails, Accessibility is not granted.
    private static var canaryReadable: Bool {
        guard let controlCenter else { return false }
        return readExtras(of: controlCenter).1
    }

    private static var controlCenter: NSRunningApplication? {
        NSWorkspace.shared.runningApplications.first {
            $0.bundleIdentifier == "com.apple.controlcenter"
        }
    }

    /// (frame, owning app name) for every visible status icon.
    ///
    /// [macOS 27.2+ probe] the status icons are composited into the
    /// MenuBarAgent window and per-app AXExtrasMenuBar reads return empty;
    /// MenuBarAgent's own AX tree DOES list the icons but its frames are in
    /// a wrong coordinate space (offset ~320 pt from the visible positions)
    /// — unusable for measurement, so this returns per-app reads only. The
    /// island falls back to the left-only layout when the run is
    /// unmeasurable (docs/research/dynamic-island.md).
    static func iconFrames() -> [(frame: CGRect, app: String)] {
        var out: [(frame: CGRect, app: String)] = []
        for app in NSWorkspace.shared.runningApplications
        where app.activationPolicy == .regular || app.bundleIdentifier == "com.apple.controlcenter" {
            let (menu, readable) = readExtras(of: app)
            guard readable, let menu else { continue }
            for frame in itemFrames(of: menu) {
                out.append((frame, app.localizedName ?? ""))
            }
        }
        return out
    }

    /// (extras menu element, readable?) for one app.
    private static func readExtras(of app: NSRunningApplication) -> (AXUIElement?, Bool) {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        var extras: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, "AXExtrasMenuBar" as CFString, &extras)
        guard status == .success, let menu = extras else { return (nil, false) }
        return ((menu as! AXUIElement), true)
    }

    private static func itemFrames(of menu: AXUIElement) -> [CGRect] {
        var children: CFTypeRef?
        guard AXUIElementCopyAttributeValue(menu, kAXChildrenAttribute as CFString, &children) == .success,
              let items = children as? [AXUIElement] else { return [] }
        return items.compactMap { item in
            guard let frame = attributeFrame(of: item) else { return nil }
            return frame.width > 0 && frame.height > 0 ? frame : nil
        }
    }

    private static func attributeFrame(of element: AXUIElement) -> CGRect? {
        var position: CFTypeRef?
        var size: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &position) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &size) == .success,
              let position = position, let size = size else { return nil }
        var point = CGPoint.zero
        var sizeValue = CGSize.zero
        guard AXValueGetValue(position as! AXValue, .cgPoint, &point),
              AXValueGetValue(size as! AXValue, .cgSize, &sizeValue) else { return nil }
        return CGRect(origin: point, size: sizeValue)
    }
}
