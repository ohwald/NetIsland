import NetIslandKit
import SwiftUI

/// The Settings window (Command-Comma). One single Display Mode picker enforces
/// mutual exclusion across the four readout surfaces: System capsule (hero on
/// macOS 27.3+), Left of notch, Notch flanks, and Menu bar icons.
struct SettingsView: View {
    @AppStorage("displayMode") private var storedMode = Self.defaultModeRaw
    @State private var selectedTab: Int = {
        guard let raw = ProcessInfo.processInfo.environment["APP_SETTINGS_TAB"],
              let value = Int(raw), (0..<4).contains(value) else { return 0 }
        return value
    }()

    private static var defaultModeRaw: String {
        DisplayMode.resolved(nil, supportsSystemPill: IslandModel.systemPillEffective).rawValue
    }

    private var activeMode: DisplayMode {
        DisplayMode.resolved(storedMode, supportsSystemPill: IslandModel.systemPillEffective)
    }

    var body: some View {
        TabView(selection: $selectedTab) {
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
                        SpeedUnitPicker()
                        RefreshIntervalPicker()
                    }
                }
            }
            .formStyle(.grouped)
            .fitsContent(max: 680)
            .tag(0)
            .tabItem { Label("Display", systemImage: "display") }

            Form {
                Section("General") {
                    LaunchAtLoginSettings()
                    UsageCycleSettings()
                }
                Section("Notifications") {
                    NotificationsSettings()
                }
            }
            .formStyle(.grouped)
            .fitsContent(max: 680)
            .tag(1)
            .tabItem { Label("General", systemImage: "gearshape") }

            Form {
                Section("Network services") {
                    NetworkServicesSettings()
                }
            }
            .formStyle(.grouped)
            .fitsContent(max: 680)
            .tag(2)
            .tabItem { Label("Network", systemImage: "network") }

            Form {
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
            .fitsContent(max: 680)
            .tag(3)
            .tabItem { Label("More", systemImage: "ellipsis.circle") }
        }
        .frame(width: 520)
        .noInitialFocus()
    }
}

/// Mutually exclusive selector for the four collapsed presentation modes.
struct DisplayModeSettings: View {
    @Binding var storedMode: String

    private var availableModes: [DisplayMode] {
        DisplayMode.available(supportsSystemPill: IslandModel.systemPillEffective)
    }

    /// Resolves any stored mode (such as `"systemPill"` migrated onto a
    /// pre-27.3 Mac or non-overlay build) into an available option so SwiftUI
    /// never renders a blank/unmatched Picker selection.
    private var selection: Binding<DisplayMode> {
        Binding(
            get: {
                DisplayMode.resolved(storedMode, supportsSystemPill: IslandModel.systemPillEffective)
            },
            set: { next in
                storedMode = next.rawValue
                IslandWindowController.shared.model.setDisplayMode(next)
            }
        )
    }

    var body: some View {
        Picker("Show speeds in", selection: selection) {
            ForEach(availableModes, id: \.self) { mode in
                Text(label(for: mode)).tag(mode)
            }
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
struct SpeedUnitPicker: View {
    @AppStorage("speedUnit") private var speedUnit = SpeedUnit.autoBytes.rawValue

    var body: some View {
        Picker("Speed unit", selection: $speedUnit) {
            Text("Auto (KB/s, MB/s)").tag(SpeedUnit.autoBytes.rawValue)
            Text("Fixed KB/s").tag(SpeedUnit.fixedKB.rawValue)
            Text("Fixed MB/s").tag(SpeedUnit.fixedMB.rawValue)
            Text("Bits (Kbps, Mbps)").tag(SpeedUnit.autoBits.rawValue)
        }
        .onChange(of: speedUnit) { _, newValue in
            IslandWindowController.shared.model.setSpeedUnit(SpeedUnit.resolved(newValue))
        }
    }
}

struct RefreshIntervalPicker: View {
    @AppStorage("refreshInterval") private var interval = RefreshInterval.oneSecond.rawValue

    var body: some View {
        Picker("Refresh interval", selection: $interval) {
            Text("1 s (live)").tag(RefreshInterval.oneSecond.rawValue)
            Text("3 s (balanced)").tag(RefreshInterval.threeSeconds.rawValue)
            Text("5 s (low power)").tag(RefreshInterval.fiveSeconds.rawValue)
        }
        .onChange(of: interval) { _, newValue in
            IslandWindowController.shared.model.setRefreshInterval(RefreshInterval.resolved(newValue))
        }
    }
}

struct DisplaySettings: View {
    let mode: DisplayMode
    @AppStorage("islandPlacement") private var placement = "notched"
    @AppStorage("notchPosition") private var notchPosition = NotchPositionPreference.auto.rawValue
    @AppStorage("flankWidthTier") private var widthTier = FlankWidthTier.medium.rawValue
    @AppStorage("avoidOverflowIcons") private var avoidOverflow = false

    private var hasNotch: Bool {
        placement == "notched" && !IslandWindowController.shared.model.pill
    }

    var body: some View {
        FlankSourcePicker()
        SpeedUnitPicker()
        RefreshIntervalPicker()
        Picker("Show island on", selection: $placement) {
            Text("Notched display").tag("notched")
            Text("Main display (pill)").tag("main")
        }
        .onChange(of: placement) { _, _ in
            IslandWindowController.shared.applyPlacementChange()
        }
        if hasNotch && mode == .notchFlanks {
            Picker("Position", selection: $notchPosition) {
                Text("Auto").tag(NotchPositionPreference.auto.rawValue)
                Text("Straddle notch").tag(NotchPositionPreference.straddle.rawValue)
                Text("Left flank").tag(NotchPositionPreference.leftFlank.rawValue)
            }
            .onChange(of: notchPosition) { _, newValue in
                IslandWindowController.shared.model
                    .setNotchPosition(NotchPositionPreference.resolved(newValue))
            }
        }
        Picker("Flank width", selection: $widthTier) {
            Text("Auto").tag(FlankWidthTier.auto.rawValue)
            Text("Compact").tag(FlankWidthTier.compact.rawValue)
            Text("Medium").tag(FlankWidthTier.medium.rawValue)
            Text("Wide").tag(FlankWidthTier.wide.rawValue)
        }
        .onChange(of: widthTier) { _, newValue in
            IslandWindowController.shared.model
                .setWidthTier(FlankWidthTier.resolved(newValue))
        }
        #if APP_STORE
        StoreSandboxNote()
        #else
        Toggle("Hide speeds when menu bar icons expand", isOn: $avoidOverflow)
            .onChange(of: avoidOverflow) { _, newValue in
                if newValue { AXExtras.requestAccessibility() }
                IslandWindowController.shared.refreshOverflowMonitoring()
            }
        if avoidOverflow {
            AccessibilityStatusRow()
        }
        #endif
    }
}

/// Icon dodging needs the Accessibility grant; shown only in `.notchFlanks`.
struct DodgeSettings: View {
    @AppStorage("dodgeIcons") private var dodgeIcons = true

    var body: some View {
        #if APP_STORE
        // DisplaySettings already carries the note: this struct sits in the
        // same Notch layout section, so a second one would read as a repeat.
        EmptyView()
        #else
        Toggle("Dodge menu bar icons", isOn: $dodgeIcons)
        if dodgeIcons {
            AccessibilityStatusRow()
        }
        #endif
    }
}

#if APP_STORE
/// App Store builds cannot read other apps' UI: the sandbox refuses those
/// reads, so icon avoidance and overflow hiding are not offered at all.
/// Shown in place of those toggles instead of a control that does nothing.
private struct StoreSandboxNote: View {
    var body: some View {
        Label("Icon avoidance is not available in the App Store build", systemImage: "hand.raised.slash")
            .font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
#endif

/// Shared Accessibility grant badge + System Settings deep link; polls only
/// while visible in the Settings window.
private struct AccessibilityStatusRow: View {
    @State private var granted = AXExtras.trusted

    var body: some View {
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
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                granted = AXExtras.trusted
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

/// Monthly billing cycle start day + local usage history reset.
struct UsageCycleSettings: View {
    @AppStorage("usageBillingStartDay") private var billingStartDay = 1
    @State private var cleared = false

    var body: some View {
        Picker("Monthly cycle starts on", selection: $billingStartDay) {
            ForEach(1...28, id: \.self) { day in
                Text(String(format: String(localized: "Day %d"), day)).tag(day)
            }
        }
        .onChange(of: billingStartDay) { _, newValue in
            IslandWindowController.shared.model.setUsageBillingStartDay(newValue)
        }
        LabeledContent("Local usage history") {
            HStack(spacing: Space.sm) {
                if cleared {
                    Text("Cleared")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button("Clear Usage History") {
                    IslandWindowController.shared.model.resetUsageHistory()
                    cleared = true
                }
            }
        }
    }
}

/// Opt-in local macOS notifications for connection, public IP, and VPN events.
/// All switches default OFF; authorization is requested only when enabled.
struct NotificationsSettings: View {
    @AppStorage("notifyConnectionChange") private var notifyConnection = false
    @AppStorage("notifyPublicIPChange") private var notifyPublicIP = false
    @AppStorage("notifyVPNDrop") private var notifyVPN = false
    @State private var denied = false

    var body: some View {
        Toggle("Network disconnected or reconnected", isOn: $notifyConnection)
            .onChange(of: notifyConnection) { _, on in handleToggle(on) }
        Toggle("Public IP address changed", isOn: $notifyPublicIP)
            .onChange(of: notifyPublicIP) { _, on in handleToggle(on) }
        Toggle("VPN tunnel disconnected", isOn: $notifyVPN)
            .onChange(of: notifyVPN) { _, on in handleToggle(on) }
        if denied {
            LabeledContent("Notification permission") {
                Button("Open System Settings…") {
                    NSWorkspace.shared.open(
                        URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!
                    )
                }
            }
        }
    }

    private func handleToggle(_ turnedOn: Bool) {
        guard turnedOn else { return }
        Task {
            let granted = await LocalNotifier.shared.requestAuthorizationIfNeeded()
            denied = !granted && LocalNotifier.canUseNotificationCenter
        }
    }
}
