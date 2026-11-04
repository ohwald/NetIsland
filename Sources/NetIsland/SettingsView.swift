import SwiftUI

/// The Settings window (Command-Comma). NetIsland v1 has one topic:
/// appearance. The form sizes to its content, so the window grows to fit and
/// shows no scroll bar it does not need.
struct SettingsView: View {
    var body: some View {
        Form {
            Section("Menu bar") {
                DodgeSettings()
            }
            Section("Appearance") {
                AppearanceSettings()
            }
        }
        .formStyle(.grouped)
        .fitsContent()
        .frame(width: 520)
        .noInitialFocus()
    }
}

/// Icon dodging needs the Accessibility grant; show its state and a button
/// that opens the right pane, polling while the view is visible.
struct DodgeSettings: View {
    @AppStorage("dodgeIcons") private var dodgeIcons = true
    @State private var granted = AXExtras.granted
    @State private var tick = 0

    var body: some View {
        Section {
            Toggle("Dodge menu bar icons", isOn: $dodgeIcons)
            if dodgeIcons {
                LabeledContent {
                    if granted {
                        Label("Granted", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                            .labelStyle(.titleAndIcon)
                    } else {
                        Button("Open System Settings…") {
                            NSWorkspace.shared.open(
                                URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
                            )
                        }
                    }
                } label: {
                    Text("Accessibility")
                }
            }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                granted = AXExtras.granted
                tick += 1
            }
        }
    }
}
