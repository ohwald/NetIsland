import SwiftUI

/// The Settings window (Command-Comma). NetIsland v1 has one topic:
/// appearance. The form sizes to its content, so the window grows to fit and
/// shows no scroll bar it does not need.
struct SettingsView: View {
    var body: some View {
        Form {
            AppearanceSettings()
        }
        .formStyle(.grouped)
        .fitsContent()
        .frame(width: 520)
        .noInitialFocus()
    }
}
