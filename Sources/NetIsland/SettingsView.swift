import NetIslandKit
import SwiftUI

/// The Settings window (Command-Comma). One single Display Mode picker enforces
/// mutual exclusion across the four readout surfaces: System capsule (hero on
/// macOS 27.3+), Left of notch, Notch flanks, and Menu bar icons.
struct SettingsView: View {
    @AppStorage("displayMode") private var storedMode = Self.defaultModeRaw

    private static var defaultModeRaw: String {
        if #available(macOS 27.3, *) { return DisplayMode.systemPill.rawValue }
        return DisplayMode.notchFlanks.rawValue
    }

    private var activeMode: DisplayMode {
        let supportsPill: Bool
        if #available(macOS 27.3, *) { supportsPill = true } else { supportsPill = false }
        return DisplayMode.resolved(storedMode, supportsSystemPill: supportsPill)
    }

    var body: some View {
        Form {
            Section("Display mode") {
                DisplayModeSettings(storedMode: $storedMode)
            }
            if activeMode.showsNSPanelFlanks {
                Section("Notch layout") {
                    DisplaySettings(mode: activeMode)
                    if activeMode == .notchFlanks {
                        DodgeSettings()
                    }
                }
            } else {
                Section("Speeds") {
                    FlankSourcePicker()
                }
            }
            Section("General") {
                LaunchAtLoginSettings()
                #if !APP_STORE
                NetworkDiagnosticsSettings()
                #endif
            }
            Section("Appearance") {
                AppearanceSettings()
            }
            Section("Updates") {
                #if !APP_STORE
                UpdateSettings()
                #else
                LabeledContent("Version") {
                    Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
                        .foregroundStyle(.secondary)
                }
                Text("Updates are delivered by the App Store.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                #endif
                SupportSettings()
                LegalSettings()
            }
        }
        .formStyle(.grouped)
        .fitsContent(max: 910)
        .frame(width: 520)
        .noInitialFocus()
    }
}

/// Mutually exclusive selector for the four collapsed presentation modes.
struct DisplayModeSettings: View {
    @Binding var storedMode: String

    private var availableModes: [DisplayMode] {
        if #available(macOS 27.3, *) {
            return DisplayMode.available(supportsSystemPill: true)
        }
        return DisplayMode.available(supportsSystemPill: false)
    }

    var body: some View {
        Picker("Show speeds in", selection: $storedMode) {
            ForEach(availableModes, id: \.rawValue) { mode in
                Text(label(for: mode)).tag(mode.rawValue)
            }
        }
        .onChange(of: storedMode) { _, newValue in
            let supportsPill: Bool
            if #available(macOS 27.3, *) { supportsPill = true } else { supportsPill = false }
            let resolved = DisplayMode.resolved(newValue, supportsSystemPill: supportsPill)
            IslandWindowController.shared.model.setDisplayMode(resolved)
        }
    }

    private func label(for mode: DisplayMode) -> String {
        // Plain-String context (Picker option built by hand): localize here,
        // SwiftUI would only auto-localize a literal Text.
        switch mode {
        case .systemPill:   return String(localized: "System capsule (Dynamic Island)")
        case .notchLeft:    return String(localized: "Left of notch")
        case .notchFlanks:  return String(localized: "Notch flanks (left & right)")
        case .menuBarIcons: return String(localized: "Menu bar icons")
        }
    }
}

struct FlankSourcePicker: View {
    @AppStorage("flankSource") private var flankSource = FlankSource.total.rawValue

    var body: some View {
        Picker("Speeds show", selection: $flankSource) {
            Text("All interfaces (total)").tag(FlankSource.total.rawValue)
            Text("Split by interface").tag(FlankSource.split.rawValue)
            Text("Follow active").tag(FlankSource.active.rawValue)
        }
        .onChange(of: flankSource) { _, newValue in
            IslandWindowController.shared.model
                .setFlankSource(FlankSource(rawValue: newValue) ?? .total)
        }
    }
}

/// Options specific to the self-drawn NSPanel notch modes (`.notchLeft` /
/// `.notchFlanks`). Hidden when System capsule or Menu bar icons owns the bar.
struct DisplaySettings: View {
    let mode: DisplayMode
    @AppStorage("islandPlacement") private var placement = "notched"
    @AppStorage("avoidOverflowIcons") private var avoidOverflow = false
    @State private var granted = AXExtras.trusted

    var body: some View {
        FlankSourcePicker()
        Picker("Show island on", selection: $placement) {
            Text("Notched display").tag("notched")
            Text("Main display (pill)").tag("main")
        }
        .onChange(of: placement) { _, _ in
            IslandWindowController.shared.applyPlacementChange()
        }
        Toggle("Hide speeds when menu bar icons expand", isOn: $avoidOverflow)
            .onChange(of: avoidOverflow) { _, newValue in
                if newValue { AXExtras.requestAccessibility() }
                IslandWindowController.shared.refreshOverflowMonitoring()
            }
            .task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(2))
                    granted = AXExtras.trusted
                }
            }
        if avoidOverflow {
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
}

/// Icon dodging needs the Accessibility grant; shown only in `.notchFlanks`.
struct DodgeSettings: View {
    @AppStorage("dodgeIcons") private var dodgeIcons = true
    @State private var granted = AXExtras.granted
    @State private var tick = 0

    var body: some View {
        Group {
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

/// Launch at login: SMAppService registration; fails softly (the toggle
/// stays off) when the app runs unpackaged from `swift run`.
struct LaunchAtLoginSettings: View {
    @State private var launchAtLogin = LaunchAtLogin.isEnabled

    var body: some View {
        Toggle("Launch at login", isOn: Binding(
            get: { launchAtLogin },
            set: { newValue in
                if LaunchAtLogin.setEnabled(newValue) {
                    launchAtLogin = newValue
                } else {
                    launchAtLogin = LaunchAtLogin.isEnabled
                }
            }
        ))
    }
}
