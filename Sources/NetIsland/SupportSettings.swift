import AppKit
import NetIslandKit
import SwiftUI
import UniformTypeIdentifiers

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
            Button("Report a Problem…") {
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

/// Provider-agnostic, opt-in network service settings.
/// Pure local counters and local `nettop` breakdown make zero outbound requests;
/// every network-querying or external lookup feature defaults OFF and never
/// binds to a fixed third-party service.
struct NetworkServicesSettings: View {
    @AppStorage("publicIPEnabled") private var publicIPEnabled = false
    @AppStorage("publicIPEndpoint") private var publicIPEndpoint = ""
    @AppStorage("wifiSignalEnabled") private var wifiSignalEnabled = false
    @State private var wifiLocationGranted = false

    #if !APP_STORE
    @AppStorage("localNettopEnabled") private var localNettopEnabled = true
    @AppStorage("nettopOnlyWhenExpanded") private var nettopOnlyWhenExpanded = true
    @AppStorage("reverseDNSEnabled") private var reverseDNSEnabled = false
    @AppStorage("latencyProbeEnabled") private var latencyProbeEnabled = false
    @AppStorage("latencyTarget") private var latencyTarget = ""
    @AppStorage("peerGeoSource") private var peerGeoSourceRaw = PeerGeoSource.off.rawValue
    @AppStorage("peerGeoMMDBPath") private var peerGeoMMDBPath = ""
    @AppStorage("peerGeoEndpointTemplate") private var peerGeoEndpointTemplate = ""
    @State private var mmdbStatus: String?
    #endif

    var body: some View {
        Toggle("Public IP & region", isOn: $publicIPEnabled)
            .help("Off by default. Fetches your public IP and region from an HTTPS JSON endpoint you provide. Responses stay in memory only.")
            // No endpoint is suggested: which service sees your public IP is
            // your choice, and the app names no vendor.
            .onChange(of: publicIPEnabled) { _, _ in
                IslandWindowController.shared.model.reloadPublicIPSettings()
            }
        if publicIPEnabled {
            TextField("HTTPS endpoint", text: $publicIPEndpoint,
                      prompt: Text(verbatim: "https://example.com/json"))
                .textFieldStyle(.roundedBorder)
                .onChange(of: publicIPEndpoint) { _, _ in
                    IslandWindowController.shared.model.reloadPublicIPSettings()
                }
            if publicIPEndpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Text("Enter the HTTPS URL of a service that returns your public IP as JSON.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !publicIPEndpoint.isEmpty && EndpointValidation.validateHTTPS(publicIPEndpoint) == nil {
                Text("Enter a valid https:// URL.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("Any HTTPS JSON endpoint returning ip, city and country_code fields works.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        Toggle("Wi-Fi signal details", isOn: $wifiSignalEnabled)
            .help("Off by default. Shows RSSI, channel, and link rate in the card using CoreWLAN. Only requests Location permission if you choose to show the Wi-Fi network name.")
            .onChange(of: wifiSignalEnabled) { _, newValue in
                IslandWindowController.shared.model.setWifiSignalEnabled(newValue)
                if newValue {
                    wifiLocationGranted = WiFiSignalMonitor.shared.locationAuthorized
                }
            }
        if wifiSignalEnabled && !wifiLocationGranted {
            LabeledContent("Wi-Fi network name (SSID)") {
                Button("Allow Location Access…") {
                    WiFiSignalMonitor.shared.onAuthorizationChange = {
                        wifiLocationGranted = WiFiSignalMonitor.shared.locationAuthorized
                        IslandWindowController.shared.model.refreshWifiSignal()
                    }
                    WiFiSignalMonitor.shared.requestLocationForSSID()
                }
            }
            Text("macOS requires Location permission to read the SSID. RSSI, channel, and link rate work without it.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        #if !APP_STORE
        Toggle("Local traffic breakdown (nettop)", isOn: $localNettopEnabled)
            .help("Runs local nettop for per-app and protocol shares. Makes no network requests.")
            .onChange(of: localNettopEnabled) { _, _ in
                IslandWindowController.shared.model.reloadTelemetrySettings()
            }
        if localNettopEnabled {
            Toggle("Collect only while panel is open", isOn: $nettopOnlyWhenExpanded)
                .help("Saves battery by pausing nettop while collapsed; only local sysctl counters run in the background.")
                .onChange(of: nettopOnlyWhenExpanded) { _, _ in
                    IslandWindowController.shared.model.reloadTelemetrySettings()
                }
        }

        Toggle("Reverse DNS for domains", isOn: $reverseDNSEnabled)
            .help("Off by default. Queries your system DNS server (PTR) to label peer IPs in the Domains tab.")
            .onChange(of: reverseDNSEnabled) { _, _ in
                IslandWindowController.shared.model.reloadTelemetrySettings()
            }

        Toggle("Latency probe (RTT)", isOn: $latencyProbeEnabled)
            .help("Off by default. Measures TCP handshake latency to a host:port you specify.")
            .onChange(of: latencyProbeEnabled) { _, _ in
                IslandWindowController.shared.model.reloadTelemetrySettings()
            }
        if latencyProbeEnabled {
            TextField("Target host:port", text: $latencyTarget,
                      prompt: Text("host:443"))
                .textFieldStyle(.roundedBorder)
                .onChange(of: latencyTarget) { _, _ in
                    IslandWindowController.shared.model.reloadTelemetrySettings()
                }
            if !latencyTarget.isEmpty && LatencyTarget.parse(latencyTarget) == nil {
                Text("Enter host or host:port (for example, gateway.local:443).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }

        Picker("Peer IP country", selection: $peerGeoSourceRaw) {
            Text("Off").tag(PeerGeoSource.off.rawValue)
            Text("Local .mmdb file (offline)").tag(PeerGeoSource.localMMDB.rawValue)
            Text("Custom HTTPS endpoint").tag(PeerGeoSource.customEndpoint.rawValue)
        }
        .onChange(of: peerGeoSourceRaw) { _, _ in
            refreshMMDBStatus()
            IslandWindowController.shared.model.reloadTelemetrySettings()
        }

        switch PeerGeoSource.resolved(peerGeoSourceRaw) {
        case .off:
            EmptyView()
        case .localMMDB:
            LabeledContent("Database file") {
                HStack(spacing: Space.sm) {
                    Text(mmdbDisplayName)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Button("Choose .mmdb File…") {
                        chooseMMDBFile()
                    }
                    if !peerGeoMMDBPath.isEmpty {
                        Button("Clear") {
                            peerGeoMMDBPath = ""
                            mmdbStatus = nil
                            IslandWindowController.shared.model.reloadTelemetrySettings()
                        }
                    }
                }
            }
            if let mmdbStatus {
                Text(mmdbStatus)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .customEndpoint:
            TextField("Endpoint template", text: $peerGeoEndpointTemplate,
                      prompt: Text("https://example.com/{ip}"))
                .textFieldStyle(.roundedBorder)
                .onChange(of: peerGeoEndpointTemplate) { _, _ in
                    IslandWindowController.shared.model.reloadTelemetrySettings()
                }
            if !peerGeoEndpointTemplate.isEmpty
                && EndpointValidation.peerGeoURL(template: peerGeoEndpointTemplate, ip: "1.1.1.1") == nil {
                Text("Use an https:// URL containing {ip} or ending with /.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Sends connected peer IPs to this HTTPS URL. Responses stay in memory only.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        #endif
    }

    #if !APP_STORE
    private var mmdbDisplayName: String {
        let trimmed = peerGeoMMDBPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return String(localized: "No file selected") }
        return URL(fileURLWithPath: trimmed).lastPathComponent
    }

    private func chooseMMDBFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if let mmdbType = UTType(filenameExtension: "mmdb") {
            panel.allowedContentTypes = [mmdbType]
        }
        if panel.runModal() == .OK, let url = panel.url {
            peerGeoMMDBPath = url.path
            refreshMMDBStatus()
            IslandWindowController.shared.model.reloadTelemetrySettings()
        }
    }

    private func refreshMMDBStatus() {
        let trimmed = peerGeoMMDBPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            mmdbStatus = nil
            return
        }
        do {
            let reader = try MMDBReader(fileURL: URL(fileURLWithPath: trimmed))
            let name = reader.databaseType.isEmpty ? "MMDB" : reader.databaseType
            mmdbStatus = String(format: String(localized: "Loaded offline database: %@"), name)
        } catch {
            mmdbStatus = String(localized: "Could not read this .mmdb file.")
        }
    }
    #endif
}
