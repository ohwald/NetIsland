#if !APP_STORE
import NetIslandKit
import SwiftUI

/// Settings > More > Updates: the auto-check toggle, the running version, and the
/// check → download → restart flow, all inline. The state behind it lives
/// in UpdateCenter, shared with the menu bar item and the launch check.
struct UpdateSettings: View {
    private let center = UpdateCenter.shared
    @AppStorage("checkForUpdatesAutomatically") private var autoCheck = true

    var body: some View {
        Toggle("Check for updates automatically", isOn: $autoCheck)
        LabeledContent("Version") {
            Text(center.currentVersionText)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        if center.isConfigured {
            flow
        } else {
            Text("No update feed is configured in this copy.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var flow: some View {
        switch center.phase {
        case .checking:
            HStack {
                Text("Checking…").foregroundStyle(.secondary)
                ProgressView().controlSize(.small)
            }
        case .downloading:
            HStack {
                Text("Downloading and verifying…").foregroundStyle(.secondary)
                ProgressView().controlSize(.small)
            }
        case .ready:
            LabeledContent {
                Button("Restart to Install", action: center.restartToInstall)
                    .buttonStyle(.borderedProminent)
            } label: {
                Text("NetIsland \(center.offer?.version ?? "") is ready to install")
            }
        case .idle:
            HStack {
                Button("Check for Updates") {
                    Task { try? await center.check() }
                }
                .disabled(center.phase != .idle)
                if center.offer != nil {
                    Button("Download and Install") {
                        Task { try? await center.downloadAndInstall() }
                    }
                }
            }
            if let offer = center.offer {
                Text("NetIsland \(offer.version) is available.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let message = center.message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        if let error = center.error {
            Label(error, systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}
#endif
