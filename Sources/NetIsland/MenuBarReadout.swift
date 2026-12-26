import AppKit
import NetIslandKit
import os

/// An iStat-style readout in the system status area beside the other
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
    /// The button's spoken summary (VoiceOver + the self-test's assertion):
    /// the static label plus the live value, which changes per second.
    var accessibilityText: String {
        guard let button = statusItem?.button else { return "" }
        let label = button.accessibilityLabel() ?? ""
        let value = button.accessibilityValue() as? String ?? ""
        return value.isEmpty ? label : label + ", " + value
    }

    /// Creates or removes the status item. Idempotent; the Settings toggle
    /// and launch both land here.
    func setEnabled(_ on: Bool) {
        if on {
            guard statusItem == nil else { return }
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.menu = buildMenu()
            if let button = item.button {
                button.title = ""
                // The spoken label is static — the live numbers move to the
                // accessibility value (applyPayload) so the label is never
                // rewritten every second.
                button.setAccessibilityLabel(String(localized: "Network Speed"))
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
            if offline {
                button.setAccessibilityValue(String(localized: "Offline"))
            } else {
                button.setAccessibilityValue(String(
                    localized: "Download \(readoutView.down) \(readoutView.downUnit), Upload \(readoutView.up) \(readoutView.upUnit)"))
            }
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
        let reportBug = NSMenuItem(title: String(localized: "Report a Problem…"),
                                   action: #selector(reportOnGitHub), keyEquivalent: "b")
        reportBug.keyEquivalentModifierMask = [.command, .option]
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

/// Draws the two stacked speed rows in fixed columns: arrow, value column,
/// unit column. The value column pins to the sentinel width — auto units
/// never print wider than "1023.9" (bigger values roll into the next unit) —
/// and the value is right-aligned inside it, so the last digit never moves;
/// a unit change swaps the label in place. The status item's width therefore
/// holds still across value and unit rollovers and the neighbour icons never
/// re-layout. Custom drawing (not a SwiftUI host) keeps clicks on the status
/// button, which opens the menu; the view lets every click fall through
/// (`hitTest` → nil).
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

    /// One drawn line. `valueColumnWidth` is 0 until `alignedRows()` lays
    /// the speed rows into one shared column, and stays 0 for the offline
    /// banner: it has no columns, draws like plain text, and borrows the
    /// stable width like every other payload.
    private struct ReadoutRow {
        let arrow: NSAttributedString
        let value: NSAttributedString
        let unit: NSAttributedString
        let arrowWidth: CGFloat
        let valueWidth: CGFloat
        let unitWidth: CGFloat
        let valueColumnWidth: CGFloat
    }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    // MARK: Metrics

    private func width(of text: NSAttributedString) -> CGFloat {
        ceil(text.size().width)
    }

    private func width(of text: String, font: NSFont) -> CGFloat {
        ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    /// The sentinel pins the value column: in the auto unit modes every
    /// live value is at most this wide.
    private lazy var sentinelValueWidth = width(of: "1023.9", font: rowFont)
    private lazy var spaceWidth = width(of: " ", font: rowFont)

    /// The stable item width: sentinel value and the widest unit of either
    /// unit family, for both arrows, plus the side padding. Constant across
    /// every payload in the auto unit modes; a fixed-unit value wider than
    /// the sentinel grows the item through `intrinsicWidth` instead.
    private lazy var stableWidth: CGFloat = {
        var widest = CGFloat(0)
        for arrow in ["↓", "↑"] {
            let arrowW = width(of: arrow, font: arrowFont)
            for unit in SpeedFormat.units + SpeedFormat.bitUnits {
                widest = max(widest, arrowW + spaceWidth + sentinelValueWidth
                                  + spaceWidth + width(of: unit, font: unitFont))
            }
        }
        return widest + padX * 2
    }()

    // MARK: Rows

    private func row(_ arrow: String, _ value: String, _ unit: String,
                     tone: NSColor) -> ReadoutRow {
        let valueAttr = NSAttributedString(string: value, attributes: [
            .font: rowFont, .foregroundColor: NSColor.labelColor,
        ])
        let unitAttr = NSAttributedString(string: unit, attributes: [
            // secondaryLabelColor drops too faint over colored/dark wallpapers;
            // labelColor at 72% stays crisp in both light and dark menu bars.
            .font: unitFont, .foregroundColor: NSColor.labelColor.withAlphaComponent(0.72),
        ])
        let valueW = width(of: valueAttr)
        return ReadoutRow(arrow: NSAttributedString(string: arrow, attributes: [
            .font: arrowFont, .foregroundColor: tone,
        ]), value: valueAttr, unit: unitAttr,
            arrowWidth: width(of: arrow, font: arrowFont),
            valueWidth: valueW,
            unitWidth: width(of: unitAttr),
            valueColumnWidth: 0)
    }

    /// Both speed rows share one value column, so their units line up even
    /// when a fixed-unit value is wider than the sentinel.
    private func alignedRows() -> [ReadoutRow] {
        let current = rows
        let column = max(sentinelValueWidth, current.map(\.valueWidth).max() ?? 0)
        return current.map { row in
            row.valueColumnWidth == 0 ? row : ReadoutRow(
                arrow: row.arrow, value: row.value, unit: row.unit,
                arrowWidth: row.arrowWidth, valueWidth: row.valueWidth,
                unitWidth: row.unitWidth, valueColumnWidth: column)
        }
    }

    private var rows: [ReadoutRow] {
        if offline {
            let banner = NSAttributedString(string: "⚠ Offline", attributes: [
                .font: rowFont, .foregroundColor: NSColor.secondaryLabelColor,
            ])
            return [ReadoutRow(arrow: banner, value: NSAttributedString(),
                               unit: NSAttributedString(),
                               arrowWidth: width(of: banner),
                               valueWidth: 0, unitWidth: 0, valueColumnWidth: 0)]
        }
        return [
            row("↓", down, downUnit, tone: Palette.speed.down.adaptiveNSColor),
            row("↑", up, upUnit, tone: Palette.speed.up.adaptiveNSColor),
        ]
    }

    /// The live row width; the item takes the max of this and `stableWidth`.
    private func rowWidth(_ row: ReadoutRow) -> CGFloat {
        guard row.valueColumnWidth > 0 else { return row.arrowWidth }
        return row.arrowWidth + spaceWidth + row.valueColumnWidth
            + spaceWidth + row.unitWidth
    }

    var intrinsicWidth: CGFloat {
        let w = alignedRows().map { rowWidth($0) }.max() ?? 0
        return max(stableWidth, w + padX * 2)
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
            let lines = alignedRows()
            let total = CGFloat(lines.count) * rowHeight
            var y = max(0, (bounds.height - total) / 2)
            for line in lines {
                line.arrow.draw(at: NSPoint(x: padX, y: y))
                if line.valueColumnWidth > 0 {
                    let valueX = padX + line.arrowWidth + spaceWidth
                    // Right-aligned in its column: the last digit never moves.
                    line.value.draw(at: NSPoint(
                        x: valueX + line.valueColumnWidth - line.valueWidth, y: y))
                    line.unit.draw(at: NSPoint(
                        x: valueX + line.valueColumnWidth + spaceWidth, y: y))
                }
                y += rowHeight
            }
        }
    }
}
