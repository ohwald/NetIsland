import AppKit
import SwiftUI

/// Support row inside Settings > Updates: local diagnostics export and
/// pre-filled GitHub issue link. Both act only on explicit clicks and upload
/// nothing on their own. Shared with the menu item (Export Diagnostics, ⌥⌘R).
struct SupportSettings: View {
    @State private var savedName: String?

    var body: some View {
        if DiagnosticsSupport.lastExitWasUnexpected() {
            Text("Last session did not exit cleanly.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        HStack {
            Button("Export Diagnostics…") {
                if let url = DiagnosticsSupport.presentExportPanel() {
                    savedName = url.lastPathComponent
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
            }
            .help("Prepared locally. Nothing is uploaded automatically.")
            Button("Report on GitHub…") {
                DiagnosticsSupport.reportOnGitHub()
            }
            .help("Opens a pre-filled GitHub issue in your browser. Nothing is sent until you submit it.")
        }
        if let savedName {
            Text("Saved: \(savedName)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

/// Opt-out switch for background nettop / RTT / peer-IP lookups (direct
/// GitHub builds only; compiled out of the App Store build).
struct NetworkDiagnosticsSettings: View {
    @AppStorage("networkDiagnosticsEnabled") private var enabled = true

    var body: some View {
        Toggle("Background network diagnostics", isOn: $enabled)
            .help("Run nettop traffic breakdown, TCP latency probes and peer IP country lookups. Turning off leaves only local interface counters.")
            .onChange(of: enabled) { _, newValue in
                IslandWindowController.shared.model.setNetworkDiagnosticsEnabled(newValue)
            }
    }
}
