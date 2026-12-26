import AppKit
import ApplicationServices
import Foundation
import NetIslandKit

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

    /// Per-target verdict under the 27.3 scoped model: a process-level
    /// `trusted` can stay false while specific targets answer reads, and a
    /// scoped grant ("Choose Apps") authorizes only the listed targets.
    ///
    /// The scoped option is a macOS 27.3 API. On earlier releases HIServices
    /// does not know the key: when this process is not yet Accessibility-
    /// trusted, the lookup yields NULL and `CFGetTypeID` is called without a
    /// nil check (`EXC_BAD_ACCESS` at `0x8`). Those releases only support the
    /// process-level verdict, which is what `AXIsProcessTrusted()` returns.
    static func targetTrusted(_ bundleID: String) -> Bool {
        if #available(macOS 27.3, *) {
            return AXIsProcessTrustedWithOptions(
                ["AXTrustedCheckOptionTargetBundleIdentifier": bundleID] as CFDictionary)
        }
        return AXIsProcessTrusted()
    }

    /// 27.3 grant canaries: cross-app reads that must answer under a valid
    /// grant regardless of where the system composes the menu bar. Status 0
    /// means the grant works; a negative status means reads are refused.
    static func grantProbe() -> String {
        var out: [String] = []
        if let front = NSWorkspace.shared.frontmostApplication {
            let el = AXUIElementCreateApplication(front.processIdentifier)
            var title: CFTypeRef?
            let status = AXUIElementCopyAttributeValue(el, "AXTitle" as CFString, &title)
            out.append("frontmost \(front.localizedName ?? "?") AXTitle status=\(status.rawValue)")
        }
        if let agent = NSWorkspace.shared.runningApplications.first(where: {
            $0.bundleIdentifier == "com.apple.MenuBarAgent"
        }) {
            let el = AXUIElementCreateApplication(agent.processIdentifier)
            var windows: CFTypeRef?
            let status = AXUIElementCopyAttributeValue(el, "AXWindows" as CFString, &windows)
            out.append("MenuBarAgent AXWindows status=\(status.rawValue)")
        }
        return out.joined(separator: "; ")
    }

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
        if let controlCenter, readExtras(of: controlCenter).1 { return true }
        // macOS 27.2: the per-app extras trees answer empty (the icons live
        // in the MenuBarAgent composite) — the composite's own readable
        // children are the canary there.
        return !menuBarChildrenFrames().isEmpty
    }

    /// (frame, owning app name) for every visible status icon.
    ///
    /// [macOS 27.2] per-app `AXExtrasMenuBar` reads return empty: the icons
    /// are composited into MenuBarAgent. `overflowIdentifiers()` and
    /// `iconsReachLeft(of:on:)` below read MenuBarAgent's AXWindows directly —
    /// that is the path that DOES work there.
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

    /// Raw frames of every child of every MenuBarAgent window (top-left
    /// origin, exactly as AX reports them). macOS 27.2 composites ALL
    /// status items — visible and parked-hidden — into these windows;
    /// `MenuBarChain.visible` filters the visible run. [] when the AX tree
    /// cannot be read (grant missing / re-signed), matching `iconFrames()`.
    ///
    /// MenuBarAgent exposes one window per bar, but this build lists the
    /// SAME bar twice (two identical full-width windows on one display —
    /// live probe 2026-11-15). Identical-bar windows are merged by value:
    /// their children describe the same items, and the cross-window twins
    /// would all trip `MenuBarChain`'s overlap rule and kill the run.
    static func menuBarChildrenFrames() -> [CGRect] {
        guard let windows = menuBarWindows() else { return [] }
        var bars: [(frame: CGRect, items: [CGRect])] = []
        for window in windows {
            guard let frame = attributeFrame(of: window) else { continue }
            let items = ((value(window, "AXChildren") as? [AXUIElement]) ?? [])
                .compactMap { child -> CGRect? in
                    guard let f = attributeFrame(of: child),
                          f.width > 0, f.height > 0 else { return nil }
                    return f
                }
            if let i = bars.firstIndex(where: { $0.frame == frame }) {
                for item in items where !bars[i].items.contains(item) {
                    bars[i].items.append(item)
                }
            } else {
                bars.append((frame, items))
            }
        }
        return bars.flatMap(\.items)
    }

    /// Frames of macOS's overflow toggles (the AXButtons identified by
    /// `MenuBarOverflow.isOverflowToggle`) on EVERY display's bar. The
    /// toggle is real, visible UI — but it overlaps the parked pile by
    /// construction, so `MenuBarChain`'s overlap rule would drop it and the
    /// hug's leading-gap check would trust a gap the toggle occupies. The
    /// caller forces these through the chain's `keep` parameter.
    static func overflowToggleFrames() -> [CGRect] {
        guard let windows = menuBarWindows() else { return [] }
        var out: [CGRect] = []
        for window in windows {
            guard let children = value(window, "AXChildren") as? [AXUIElement] else { continue }
            for child in children {
                guard let id = value(child, "AXIdentifier") as? String,
                      MenuBarOverflow.isOverflowToggle(id),
                      let frame = attributeFrame(of: child),
                      frame.width > 0, frame.height > 0 else { continue }
                out.append(frame)
            }
        }
        return out
    }

    /// Frames of the system's Live Activity pills (their menu-bar
    /// presentation, macOS 27.3+): MenuBarAgent children whose AXIdentifier
    /// carries the `live-activity-pill-` prefix (live probe 2026-11-24:
    /// `live-activity-pill-com.apple.chrono.WidgetRenderer-Activities`).
    /// macOS places them immediately right of the cutout — exactly where
    /// the hug parks the ↑ cluster — and they have NO own window (composited
    /// into the bar), so the layer-25 scan cannot see them. Their trailing
    /// edge grazes the parked-hidden pile, so the chain's overlap rule
    /// drops them: they must be forced through `keep` like the overflow
    /// toggle. [] when the AX tree cannot be read.
    static func liveActivityPillFrames() -> [CGRect] {
        guard let windows = menuBarWindows() else { return [] }
        var out: [CGRect] = []
        for window in windows {
            guard let children = value(window, "AXChildren") as? [AXUIElement] else { continue }
            for child in children {
                guard let id = value(child, "AXIdentifier") as? String,
                      id.hasPrefix("live-activity-pill-"),
                      let frame = attributeFrame(of: child),
                      frame.width > 0, frame.height > 0 else { continue }
                out.append(frame)
            }
        }
        return out
    }

    /// Global x where the frontmost app's menu run ends (top-left-origin
    /// space — x is shared with NSScreen coordinates), or nil when the AX
    /// tree is unreadable. The run starts at the Apple menu (~10 pt) and
    /// its max maxX is the left flank's constraint.
    static func frontmostMenuRunEnd() -> CGFloat? {
        guard let front = NSWorkspace.shared.frontmostApplication else { return nil }
        let app = AXUIElementCreateApplication(front.processIdentifier)
        guard let raw = value(app, "AXMenuBar") else { return nil }
        let bar = raw as! AXUIElement
        var maxX: CGFloat?
        for item in (value(bar, "AXChildren") as? [AXUIElement]) ?? [] {
            guard let frame = attributeFrame(of: item), frame.width > 0 else { continue }
            maxX = max(maxX ?? 0, frame.maxX)
        }
        return maxX
    }

    /// `AXIdentifier` of macOS's overflow toggle on EVERY display.
    /// MenuBarAgent exposes one AXWindow per display and the toggles are
    /// independent: macOS clones the status-item row onto a secondary menu
    /// bar, so expanding the PRIMARY toggle can cover the island on the
    /// SECONDARY display. Watching only the island's own screen missed that.
    /// Empty when the AX tree cannot be read (grant missing / re-signed).
    static func overflowIdentifiers() -> [String] {
        guard let windows = menuBarWindows() else { return [] }
        var ids: [String] = []
        for window in windows {
            guard let children = value(window, "AXChildren") as? [AXUIElement] else { continue }
            for child in children where role(of: child) == "AXButton" {
                guard let id = value(child, "AXIdentifier") as? String,
                      MenuBarOverflow.isOverflowToggle(id) else { continue }
                ids.append(id)
            }
        }
        return ids
    }

    /// Whether any status icon on `screen` has spread left of `threshold`
    /// (the island's left edge). This does not depend on a particular
    /// toggle's identifier, so third-party menu-bar managers that replace
    /// the system toggle are covered too. Only the AX read lives here; the
    /// verdict is `MenuBarOverflow.iconsReachLeft` in Kit.
    /// nil when the AX tree is unreadable.
    static func iconsReachLeft(of threshold: CGFloat, on screen: NSScreen) -> Bool? {
        guard let windows = menuBarWindows() else { return nil }
        var leftmost: CGFloat?
        for window in windows where belongsToScreen(window, screen) {
            guard let children = value(window, "AXChildren") as? [AXUIElement] else { continue }
            for child in children {
                guard let f = attributeFrame(of: child), f.width > 0 else { continue }
                leftmost = min(leftmost ?? .greatestFiniteMagnitude, f.minX)
            }
        }
        return MenuBarOverflow.iconsReachLeft(of: threshold, leftmostIconX: leftmost)
    }

    private static func menuBarWindows() -> [AXUIElement]? {
        // Try the read itself rather than gating on `trusted`: an ad-hoc
        // re-sign can make AXIsProcessTrusted() report false even while the
        // existing TCC grant still allows this read.
        guard let agent = NSWorkspace.shared.runningApplications.first(where: {
            $0.bundleIdentifier == "com.apple.MenuBarAgent"
        }) else { return nil }
        let app = AXUIElementCreateApplication(agent.processIdentifier)
        return value(app, "AXWindows") as? [AXUIElement]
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
        // Position and size in ONE round trip: every Accessibility call is
        // a synchronous message to another process, and the icon run is read
        // once a second while the overflow monitor is on.
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(
            element, [kAXPositionAttribute, kAXSizeAttribute] as CFArray, [], &values) == .success,
            let pair = values as? [Any], pair.count == 2 else { return nil }
        // A failed attribute comes back as its AXError, not as an AXValue.
        let types = pair.map { CFGetTypeID($0 as CFTypeRef) }
        guard types == [AXValueGetTypeID(), AXValueGetTypeID()] else { return nil }
        var point = CGPoint.zero
        var sizeValue = CGSize.zero
        guard AXValueGetValue(pair[0] as! AXValue, .cgPoint, &point),
              AXValueGetValue(pair[1] as! AXValue, .cgSize, &sizeValue) else { return nil }
        return CGRect(origin: point, size: sizeValue)
    }
}
