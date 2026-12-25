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
