import NetIslandKit
import SwiftUI

/// The Settings window (Command-Comma), and the only window the app owns.
/// The capsule's panel opens it from its footer; opening NetIsland again in
/// Finder or Spotlight opens it too.
struct SettingsView: View {
    @State private var selectedTab: Int = {
        guard let raw = ProcessInfo.processInfo.environment["APP_SETTINGS_TAB"],
              let value = Int(raw), (0..<4).contains(value) else { return 0 }
        return value
    }()

    var body: some View {
        TabView(selection: $selectedTab) {
            Form {
                Section("Speeds") {
                    SpeedUnitPicker()
                    RefreshIntervalPicker()
                }
                // Only while there is something to do about the capsule.
                if IslandModel.shared.capsuleHidden || !IslandModel.shared.liveActivitiesAllowed {
                    Section("Capsule") {
                        CapsuleStatusSettings()
                    }
                }
                Section("Capsule notices") {
                    CapsuleNoticeSettings()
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
            IslandModel.shared.setSpeedUnit(SpeedUnit.resolved(newValue))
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
            IslandModel.shared.setRefreshInterval(RefreshInterval.resolved(newValue))
        }
    }
}

/// Which network changes the capsule announces: a symbol and a word in
/// place of the speeds, for a few seconds. Offline is not a switch — it is
/// the capsule's state for as long as the network is down.
/// The two states Settings is the only way out of, each shown only while it
/// is true: the capsule hidden by the person, and Live Activities switched
/// off for the app in System Settings.
struct CapsuleStatusSettings: View {
    var hidden = IslandModel.shared.capsuleHidden
    var liveActivitiesAllowed = IslandModel.shared.liveActivitiesAllowed

    var body: some View {
        if hidden {
            LabeledContent("Capsule hidden") {
                Button("Show Again") { IslandModel.shared.showCapsuleAgain() }
            }
            Text("The capsule was removed twice in a row, so NetIsland stopped bringing it back.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        if !liveActivitiesAllowed {
            LabeledContent("Live Activities") {
                Button("Open System Settings…") {
                    NSWorkspace.shared.open(
                        URL(string: "x-apple.systempreferences:com.apple.Lock-Screen-Settings.extension")!
                    )
                }
            }
            Text("macOS has Live Activities turned off for NetIsland, so the capsule cannot appear.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

struct CapsuleNoticeSettings: View {
    @AppStorage("noticeRecovered") private var recovered = true
    @AppStorage("noticeBearerChanged") private var bearerChanged = true
    @AppStorage("noticeVPNDropped") private var vpnDropped = false
    @AppStorage("noticeWiFiRenamed") private var wifiRenamed = false

    var body: some View {
        Toggle("Network is back", isOn: $recovered)
            .onChange(of: recovered) { _, _ in apply() }
        Toggle("Network changed (Wi-Fi, Ethernet, hotspot)", isOn: $bearerChanged)
            .onChange(of: bearerChanged) { _, _ in apply() }
        Toggle("VPN disconnected", isOn: $vpnDropped)
            .onChange(of: vpnDropped) { _, _ in apply() }
        Toggle("Wi-Fi network name changed", isOn: $wifiRenamed)
            .help("Needs Location permission: macOS only lets an app read the Wi-Fi network name with it.")
            .onChange(of: wifiRenamed) { _, on in
                apply()
                // Asked for here, on this switch, and nowhere else.
                if on, !WiFiSignalMonitor.shared.locationAuthorized {
                    WiFiSignalMonitor.shared.requestLocationForSSID()
                }
            }
    }

    private func apply() {
        IslandModel.shared.setNoticeConfig(CapsuleNoticeConfig(
            recovered: recovered, bearerChanged: bearerChanged,
            vpnDropped: vpnDropped, wifiRenamed: wifiRenamed))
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
            IslandModel.shared.setUsageBillingStartDay(newValue)
        }
        LabeledContent("Local usage history") {
            HStack(spacing: Space.sm) {
                if cleared {
                    Text("Cleared")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button("Clear Usage History") {
                    IslandModel.shared.resetUsageHistory()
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
