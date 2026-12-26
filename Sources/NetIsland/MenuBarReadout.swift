import AppKit
import NetIslandKit
import os

/// S-039: an iStat-style readout in the system status area beside the other
/// icons — two stacked rows (download over upload), monospaced digits, the
/// direction arrows in the speed theme's hues. Lives beside the island, not
/// instead of it: the island, the card and the optional system-island pill
/// keep working untouched. Clicking the item opens a small menu (Open Card,
/// Settings…, Check for Updates, Quit) so the app is reachable from the menu
/// bar too.
@MainActor
final class MenuBarReadout: NSObject {
    static let shared = MenuBarReadout()
    private static let log = Logger(subsystem: "com.nux.netisland", category: "menubar")

    private(set) var statusItem: NSStatusItem?
    private let readoutView = ReadoutView()
    /// The last payload pushed by the model — the self-test's assertion seam.
    private(set) var currentDown = ""
    private(set) var currentDownUnit = ""
    private(set) var currentUp = ""
    private(set) var currentUpUnit = ""
    /// Legacy alias (= `currentDownUnit`) for existing self-test assertions.
    var currentUnit: String { currentDownUnit }
    private(set) var offline = false
    /// The button's spoken summary (VoiceOver + the self-test's assertion).
    var accessibilityText: String { statusItem?.button?.accessibilityLabel() ?? "" }

    /// Creates or removes the status item. Idempotent; the Settings toggle
    /// and launch both land here.
    func setEnabled(_ on: Bool) {
        if on {
            guard statusItem == nil else { return }
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.menu = buildMenu()
            if let button = item.button {
                button.title = ""
                button.addSubview(readoutView)
                readoutView.frame = button.bounds
                readoutView.autoresizingMask = [.width, .height]
            }
            statusItem = item
            applyPayload()
        } else {
            if let item = statusItem { NSStatusBar.system.removeStatusItem(item) }
            readoutView.removeFromSuperview()
            statusItem = nil
        }
        Self.log.debug("menu bar status item \(on ? "enabled" : "disabled", privacy: .public)")
    }

    /// The model's 1 Hz push. Identical payloads never redraw: the status
    /// bar is not touched while the numbers hold still.
    func update(down: String, downUnit: String, up: String, upUnit: String, offline: Bool) {
        if currentDown == down, currentDownUnit == downUnit,
           currentUp == up, currentUpUnit == upUnit,
           self.offline == offline { return }
        currentDown = down
        currentDownUnit = downUnit
        currentUp = up
        currentUpUnit = upUnit
        self.offline = offline
        applyPayload()
    }

    private func applyPayload() {
        guard let item = statusItem else { return }
        readoutView.down = currentDown.isEmpty ? "0.0" : currentDown
        readoutView.downUnit = currentDownUnit.isEmpty ? "KB/s" : currentDownUnit
        readoutView.up = currentUp.isEmpty ? "0.0" : currentUp
        readoutView.upUnit = currentUpUnit.isEmpty ? "KB/s" : currentUpUnit
        readoutView.offline = offline
        let width = readoutView.intrinsicWidth
        item.length = width
        if let button = item.button {
            readoutView.frame = button.bounds
            button.setAccessibilityLabel(offline
                ? "Network speed offline"
                : "Download \(readoutView.down) \(readoutView.downUnit), Upload \(readoutView.up) \(readoutView.upUnit)")
        }
        readoutView.needsDisplay = true
    }

    // MARK: Menu

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        let card = NSMenuItem(title: String(localized: "Open Card"),
                              action: #selector(openCard), keyEquivalent: "n")
        card.keyEquivalentModifierMask = [.command, .option]
        card.target = self
        menu.addItem(card)
        let settings = NSMenuItem(title: String(localized: "Settings…"),
                                  action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        #if !APP_STORE
        let updates = NSMenuItem(title: String(localized: "Check for Updates"),
                                 action: #selector(checkForUpdates), keyEquivalent: "u")
        updates.target = self
        menu.addItem(updates)
        #endif
        menu.addItem(.separator())
        let exportDiag = NSMenuItem(title: String(localized: "Export Diagnostics…"),
                                    action: #selector(exportDiagnostics), keyEquivalent: "r")
        exportDiag.keyEquivalentModifierMask = [.command, .option]
        exportDiag.target = self
        menu.addItem(exportDiag)
        let reportBug = NSMenuItem(title: String(localized: "Report on GitHub…"),
                                   action: #selector(reportOnGitHub), keyEquivalent: "")
        reportBug.target = self
        menu.addItem(reportBug)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: String(localized: "Quit NetIsland"),
                              action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        return menu
    }

    @objc func openCard() {
        IslandWindowController.shared.model.setExpanded(true)
    }

    @objc private func openSettings() {
        _ = SettingsOpener.shared.openIfPossible()
    }

    @objc private func exportDiagnostics() {
        if let url = DiagnosticsSupport.presentExportPanel() {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }

    @objc private func reportOnGitHub() {
        DiagnosticsSupport.reportOnGitHub()
    }

    #if !APP_STORE
    @objc private func checkForUpdates() {
        UpdateCenter.shared.checkFromMenu()
    }
    #endif

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

/// Draws the two stacked speed rows. Custom drawing (not a SwiftUI host)
/// keeps clicks on the status button, which opens the menu; the view lets
/// every click fall through (`hitTest` → nil).
@MainActor
final class ReadoutView: NSView {
    var down = "0.0"
    var downUnit = "KB/s"
    var up = "0.0"
    var upUnit = "KB/s"
    var offline = false
    private let rowFont = NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium)
    private let arrowFont = NSFont.systemFont(ofSize: 9, weight: .semibold)
    private let unitFont = NSFont.systemFont(ofSize: 9, weight: .regular)
    private let rowHeight: CGFloat = 11
    private let padX: CGFloat = Space.xs

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    private func row(_ arrow: String, _ value: String, _ unit: String,
                     tone: NSColor) -> NSAttributedString {
        let s = NSMutableAttributedString()
        s.append(NSAttributedString(string: arrow, attributes: [
            .font: arrowFont, .foregroundColor: tone,
        ]))
        s.append(NSAttributedString(string: " " + value, attributes: [
            .font: rowFont, .foregroundColor: NSColor.labelColor,
        ]))
        s.append(NSAttributedString(string: " " + unit, attributes: [
            // secondaryLabelColor drops too faint over colored/dark wallpapers;
            // labelColor at 72% stays crisp in both light and dark menu bars.
            .font: unitFont, .foregroundColor: NSColor.labelColor.withAlphaComponent(0.72),
        ]))
        return s
    }

    private var rows: [NSAttributedString] {
        if offline {
            return [NSAttributedString(string: "⚠ Offline", attributes: [
                .font: rowFont, .foregroundColor: NSColor.secondaryLabelColor,
            ])]
        }
        return [
            row("↓", down, downUnit, tone: Palette.speed.down.adaptiveNSColor),
            row("↑", up, upUnit, tone: Palette.speed.up.adaptiveNSColor),
        ]
    }
    var intrinsicWidth: CGFloat {
        let w = rows.map { ceil($0.size().width) }.max() ?? 0
        return w + padX * 2
    }

    override var intrinsicContentSize: NSSize {
        NSSize(width: intrinsicWidth, height: 24)
    }

    override func draw(_ dirtyRect: NSRect) {
        // The menu bar's look follows the wallpaper tinting, not the app's
        // appearance: in dark mode over a light wallpaper the menu text is
        // black. Resolve label/secondary/tint colors in the status button's
        // appearance (the way the button draws its own title), else the
        // readout renders white-on-light and disappears.
        let appearance = superview?.effectiveAppearance ?? effectiveAppearance
        appearance.performAsCurrentDrawingAppearance {
            let lines = rows
            let total = CGFloat(lines.count) * rowHeight
            var y = max(0, (bounds.height - total) / 2)
            for line in lines {
                line.draw(at: NSPoint(x: padX, y: y))
                y += rowHeight
            }
        }
    }
}
