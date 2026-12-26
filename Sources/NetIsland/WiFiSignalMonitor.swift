import CoreLocation
import CoreWLAN
import Foundation
import NetIslandKit

/// Opt-in Wi-Fi signal inspector (CoreWLAN + lazy CoreLocation for SSID).
///
/// Privacy & zero-popup guarantee:
/// - Does NOTHING until the user explicitly enables "Wi-Fi signal details"
///   in Settings (`wifiSignalEnabled`, default OFF).
/// - `CLLocationManager` is created lazily ONLY when the user opts in and asks
///   to reveal the SSID (macOS 14+ redacts `CWInterface.ssid()` without
///   Location permission). RSSI, noise, channel, band, and Tx rate still work
///   even if Location permission is declined.
@MainActor
final class WiFiSignalMonitor: NSObject, CLLocationManagerDelegate {
    static let shared = WiFiSignalMonitor()

    private var locationManager: CLLocationManager?
    var onAuthorizationChange: (() -> Void)?

    /// Current CoreLocation authorization status without triggering any prompt.
    var locationAuthorized: Bool {
        let status = locationManager?.authorizationStatus ?? CLLocationManager().authorizationStatus
        return status == .authorizedAlways || status == .authorized
    }

    /// Reads the current primary Wi-Fi interface metrics synchronously.
    /// Returns nil when Wi-Fi is off, disassociated, or unavailable.
    func readCurrentSignal() -> WiFiSignalInfo? {
        guard let iface = CWWiFiClient.shared().interface(),
              iface.powerOn(),
              let wlanChannel = iface.wlanChannel() else { return nil }
        let rssi = iface.rssiValue()
        let noise = iface.noiseMeasurement()
        // Disassociated interfaces report 0 dBm RSSI.
        guard rssi < 0 else { return nil }

        let band: WiFiSignalInfo.Band
        switch wlanChannel.channelBand {
        case .band2GHz: band = .ghz2_4
        case .band5GHz: band = .ghz5
        case .band6GHz: band = .ghz6
        case .bandUnknown: band = .unknown
        @unknown default: band = .unknown
        }

        let widthMHz: Int?
        switch wlanChannel.channelWidth {
        case .width20MHz: widthMHz = 20
        case .width40MHz: widthMHz = 40
        case .width80MHz: widthMHz = 80
        case .width160MHz: widthMHz = 160
        case .widthUnknown: widthMHz = nil
        @unknown default: widthMHz = nil
        }

        let rawSSID = iface.ssid()?.trimmingCharacters(in: .whitespacesAndNewlines)
        let ssid = (rawSSID?.isEmpty == false) ? rawSSID : nil

        return WiFiSignalInfo(
            ssid: ssid,
            rssi: rssi,
            noise: noise,
            channel: wlanChannel.channelNumber,
            band: band,
            channelWidthMHz: widthMHz,
            transmitRateMbps: iface.transmitRate()
        )
    }

    /// Lazily requests Location Services authorization so macOS 14+ exposes
    /// the current Wi-Fi SSID. Only invoked on explicit user action in Settings.
    func requestLocationForSSID() {
        guard !Snapshot.isActive, !SelfTest.requested else { return }
        if locationManager == nil {
            let mgr = CLLocationManager()
            mgr.delegate = self
            locationManager = mgr
        }
        locationManager?.requestWhenInUseAuthorization()
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor [weak self] in
            self?.onAuthorizationChange?()
        }
    }
}
