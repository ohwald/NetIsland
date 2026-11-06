import AppKit
import ApplicationServices
import Foundation

/// Reads the on-screen frames of every status icon from the Accessibility
/// tree, plus macOS's "show hidden menu bar items" toggle state.
///
/// Requires the Accessibility grant; until it is given, reads return
/// empty/nil and the island falls back to its safe layout.
@MainActor
enum AXExtras {
    /// True when at least one app's extras tree answers an AX read.
    static var granted: Bool {
        !iconFrames().isEmpty || canaryReadable
    }

    /// The process-level Accessibility verdict. Unlike `granted`, this does
    /// not depend on a particular AX tree answering.
    static var trusted: Bool { AXIsProcessTrusted() }

    /// Asks macOS once to grant Accessibility (system prompt). Call only
    /// from a user-initiated settings toggle, never at launch.
    static func requestAccessibility() {
        // Swift 6 flags the SDK's global `kAXTrustedCheckOptionPrompt` as
        // shared mutable state; the literal is the same CFString key.
        _ = AXIsProcessTrustedWithOptions(
            ["AXTrustedCheckOptionPrompt": true] as CFDictionary)
    }

    private static var controlCenter: NSRunningApplication? {
        NSWorkspace.shared.runningApplications.first {
            $0.bundleIdentifier == "com.apple.controlcenter"
        }
    }

    private static var canaryReadable: Bool {
        guard let controlCenter else { return false }
        return readExtras(of: controlCenter).1
    }

    /// (frame, owning app name) for every visible status icon.
    ///
    /// [macOS 27.2] per-app `AXExtrasMenuBar` reads return empty: the icons
    /// are composited into MenuBarAgent. `overflowIdentifier(on:)` below is
    /// the path that DOES work there — it reads MenuBarAgent's AXWindows.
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

    /// `AXIdentifier` of macOS's overflow toggle on `screen`'s menu bar.
    /// MenuBarAgent exposes one AXWindow per display; its DIRECT children
    /// carry accurate global frames — only the nested `AXMenuBar` frames are
    /// in a wrong coordinate space. nil when Accessibility is not trusted or
    /// the toggle is absent.
    static func overflowIdentifier(on screen: NSScreen) -> String? {
        // Try the read itself rather than gating on `trusted`: an ad-hoc
        // re-sign can make AXIsProcessTrusted() report false even while the
        // existing TCC grant still allows this read. A denied read returns
        // nil here and the caller falls back to showing the speeds.
        guard let agent = NSWorkspace.shared.runningApplications.first(where: {
            $0.bundleIdentifier == "com.apple.MenuBarAgent"
        }) else { return nil }
        let app = AXUIElementCreateApplication(agent.processIdentifier)
        guard let windows = value(app, "AXWindows") as? [AXUIElement] else { return nil }
        for window in windows where belongsToScreen(window, screen) {
            guard let children = value(window, "AXChildren") as? [AXUIElement] else { continue }
            for child in children where role(of: child) == "AXButton" {
                guard let id = value(child, "AXIdentifier") as? String,
                      id.hasPrefix("menu-bar-overflow-indicator") else { continue }
                return id
            }
        }
        return nil
    }

    /// Collapsed: `menu-bar-overflow-indicator`; expanded:
    /// `menu-bar-overflow-indicator-expanded`. Verified with AXPress on
    /// macOS 27.2 — primary and secondary displays toggle independently.
    static func isExpanded(identifier: String) -> Bool {
        identifier.hasSuffix("-expanded")
    }

    private static func belongsToScreen(_ window: AXUIElement, _ screen: NSScreen) -> Bool {
        guard let f = attributeFrame(of: window) else { return false }
        return abs(f.minX - screen.frame.minX) < 2
            && abs(f.width - screen.frame.width) < 2
    }

    private static func value(_ e: AXUIElement, _ key: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, key as CFString, &v) == .success ? v : nil
    }

    private static func role(of e: AXUIElement) -> String {
        (value(e, "AXRole") as? String) ?? ""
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
