import SwiftUI

/// The Settings window (Command-Comma). NetIsland v1 has one topic:
/// appearance. The form sizes to its content, so the window grows to fit and
/// shows no scroll bar it does not need.
struct SettingsView: View {
    var body: some View {
        Form {
            Section("Menu bar") {
                MenuBarItemSettings()
                DodgeSettings()
            }
            Section("Display") {
                DisplaySettings()
            }
            if #available(macOS 27.3, *) {
                Section("System island") {
                    SystemIslandSettings()
                }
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

/// The person chooses which display the island uses. No auto-detection:
/// multi-display arrangements vary too much (cloned status items on a
/// secondary menu bar, unreliable AX measurement on 27.2).
struct DisplaySettings: View {
    @AppStorage("islandPlacement") private var placement = "notched"
    @AppStorage("avoidOverflowIcons") private var avoidOverflow = false
    @AppStorage("flankSource") private var flankSource = FlankSource.total.rawValue
    @State private var granted = AXExtras.trusted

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
        Picker("Show island on", selection: $placement) {
            Text("Notched display").tag("notched")
            Text("Main display (pill)").tag("main")
        }
        .onChange(of: placement) { _, _ in
            IslandWindowController.shared.applyPlacementChange()
        }
        Toggle("Hide speeds when menu bar icons expand", isOn: $avoidOverflow)
            .onChange(of: avoidOverflow) { _, newValue in
                // Only a person turning this on triggers the one-time
                // Accessibility prompt — never at launch.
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

/// The system Live Activity (menu bar / Dynamic Island, macOS 27.3+):
/// shows the live speeds rendered by the system with its own springs.
/// Hidden on older systems — the overlay cannot run there.
struct SystemIslandSettings: View {
    @AppStorage("systemIsland") private var systemIsland = false

    var body: some View {
        Toggle("Show speeds in the system island", isOn: $systemIsland)
            .onChange(of: systemIsland) { _, on in
                // S-038: immediate, no relaunch — the seam requests/ends the
                // Live Activity and the collapsed flanks yield at once.
                IslandWindowController.shared.model.setSystemIslandActive(on)
                if on { SystemIslandHook.activate?() }
                else { SystemIslandHook.deactivate?() }
            }
    }
}

/// S-039: an iStat-style two-row readout in the system status area beside
/// the other icons (down over up), independent of the island readout.
struct MenuBarItemSettings: View {
    @AppStorage("menuBarItem") private var menuBarItem = false

    var body: some View {
        Toggle("Show speeds with the menu bar icons", isOn: $menuBarItem)
            .onChange(of: menuBarItem) { _, on in
                MenuBarReadout.shared.setEnabled(on)
                if on { IslandWindowController.shared.model.publishMenuBar() }
            }
    }
}

/// Icon dodging needs the Accessibility grant; show its state and a button
/// that opens the right pane, polling while the view is visible.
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
