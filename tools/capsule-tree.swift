#!/usr/bin/env swift
// Reads the capsule from the menu bar's Accessibility tree: what a screen
// capture cannot show, because a capture of the menu bar comes out black
// while a capsule is on it (macOS 27.3).
// Usage: swift tools/capsule-tree.swift [part of a capsule's name]
// Lists every Live Activity on the bar with its frame and its compact text.
// For the first one whose name matches (any NetIsland by default) it also
// lists the panel, if that is open: every row with its text and its frame.
// The system lays the panel out at 0.8, and reports the frames of buttons
// and of the selected tab as if it were not scaled: compare text with text
// and buttons with buttons.
// It only reads; nothing is pressed.

import AppKit
import ApplicationServices

func attribute(_ element: AXUIElement, _ name: String) -> AnyObject? {
    var value: AnyObject?
    guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
    return value
}

/// An attribute that is an element (a parent).
func elementAttribute(_ element: AXUIElement, _ name: String) -> AXUIElement? {
    guard let value = attribute(element, name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    return unsafeBitCast(value, to: AXUIElement.self)
}

func string(_ element: AXUIElement, _ name: String) -> String {
    (attribute(element, name) as? String) ?? ""
}

func children(_ element: AXUIElement) -> [AXUIElement] {
    guard let values = attribute(element, kAXChildrenAttribute) as? [AnyObject] else { return [] }
    return values.filter { CFGetTypeID($0) == AXUIElementGetTypeID() }.map { unsafeBitCast($0, to: AXUIElement.self) }
}

func frame(_ element: AXUIElement) -> CGRect {
    var frame = CGRect.zero
    if let value = attribute(element, kAXPositionAttribute) { AXValueGetValue(unsafeBitCast(value, to: AXValue.self), .cgPoint, &frame.origin) }
    if let value = attribute(element, kAXSizeAttribute) { AXValueGetValue(unsafeBitCast(value, to: AXValue.self), .cgSize, &frame.size) }
    return frame
}

func point(_ frame: CGRect) -> String {
    "\(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))x\(Int(frame.height))"
}

func role(_ element: AXUIElement) -> String {
    let subrole = string(element, kAXSubroleAttribute)
    return string(element, kAXRoleAttribute) + (subrole.isEmpty ? "" : "/" + subrole)
}

/// The words inside a view, depth first, each with its frame.
func texts(_ element: AXUIElement, _ depth: Int, buttons: Bool) -> [(String, CGRect)] {
    guard depth < 16 else { return [] }
    let elementRole = string(element, kAXRoleAttribute)
    var own: [String] = []
    switch elementRole {
    case "AXStaticText": own = [string(element, kAXValueAttribute)]
    case "AXButton" where buttons: own = ["[" + string(element, kAXDescriptionAttribute) + "]"]
    case "AXImage" where buttons: own = ["(icon " + string(element, kAXDescriptionAttribute) + ")"]
    default: break
    }
    return own.map { ($0, frame(element)) } + children(element).flatMap { texts($0, depth + 1, buttons: buttons) }
}

func topElement(_ start: AXUIElement, of pid: pid_t) -> AXUIElement? {
    var top = start
    for _ in 0..<12 {
        guard let parent = elementAttribute(top, kAXParentAttribute) else { return nil }
        var parentPID: pid_t = 0
        AXUIElementGetPid(parent, &parentPID)
        if parentPID != pid || string(parent, kAXRoleAttribute) == "AXApplication" { break }
        top = parent
    }
    return top
}

let wanted = (CommandLine.arguments.dropFirst().first ?? "NetIsland").lowercased()
guard let agent = NSWorkspace.shared.runningApplications.first(where: { $0.localizedName == "MenuBarAgent" }) else {
    print("no menu bar agent is running")
    exit(1)
}
let agentElement = AXUIElementCreateApplication(agent.processIdentifier)
guard string(agentElement, kAXRoleAttribute) == "AXApplication" else {
    print("the menu bar cannot be read: does this terminal have Accessibility access?")
    exit(1)
}

/// The bar's items. The agent answers no menu bar attribute, so they are
/// found by walking its tree, two levels down at most.
func barItems(_ element: AXUIElement, _ depth: Int) -> [AXUIElement] {
    guard depth < 3 else { return [] }
    if string(element, kAXRoleAttribute) == "AXMenuBarItem" { return [element] }
    return children(element).flatMap { barItems($0, depth + 1) }
}

var capsule: AXUIElement?
for item in barItems(agentElement, 0) where string(item, kAXSubroleAttribute) == "AXLiveActivity" {
    let name = string(item, kAXDescriptionAttribute)
    let frame = frame(item)
    print("capsule '\(name)' \(point(frame)): "
          + texts(item, 0, buttons: false).map(\.0).filter { !$0.isEmpty }.joined(separator: " "))
    if capsule == nil, name.lowercased().contains(wanted) { capsule = item }
}
guard let capsule else { print("no capsule on the bar matches '\(wanted)'"); exit(1) }

// The panel opens right under its capsule. Any other element there belongs
// to a window behind it: then the panel is closed.
let capsuleFrame = frame(capsule)
var under: AXUIElement?
AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(),
                                 Float(capsuleFrame.midX), Float(capsuleFrame.maxY + 8), &under)
guard let hit = under, let top = topElement(hit, of: agent.processIdentifier),
      role(top) == "AXWindow/AXHostedViewSceneWindow" else {
    print("panel: closed (click the capsule to open it)")
    exit(0)
}
print("panel \(point(frame(top)))")
for (text, textFrame) in texts(top, 0, buttons: true) where !text.isEmpty {
    print("  \(point(textFrame).padding(toLength: 16, withPad: " ", startingAt: 0)) \(text)")
}
