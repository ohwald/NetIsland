import Foundation
import NetIslandKit
import os
import UserNotifications

/// Opt-in local macOS notification bridge for network state events
/// (offline/reconnected, public IP change, VPN disconnect).
///
/// Strictly local (`UNUserNotificationCenter`), zero third-party push servers,
/// and NEVER requests authorization unless the user explicitly enables at least
/// one alert toggle in Settings. Safely no-ops outside a bundled `.app` or
/// during automation (`Snapshot` / `SelfTest`).
@MainActor
final class LocalNotifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = LocalNotifier()
    private nonisolated static let log = Logger(subsystem: "com.nux.netisland", category: "notifications")

    private var evaluator = NetworkAlertEvaluator()
    private var delegateInstalled = false

    /// Registers `self` as the notification center delegate so local banners
    /// still appear even when NetIsland's Settings or Card is frontmost.
    private func ensureDelegate() {
        guard !delegateInstalled, Self.canUseNotificationCenter else { return }
        UNUserNotificationCenter.current().delegate = self
        delegateInstalled = true
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    /// True only when running inside a proper `.app` bundle and not under
    /// automated test/snapshot harnesses. Calling `UNUserNotificationCenter.current()`
    /// from an unpackaged binary throws an uncatchable ObjC exception.
    static var canUseNotificationCenter: Bool {
        !Snapshot.isActive
            && !SelfTest.requested
            && Bundle.main.bundleURL.pathExtension == "app"
            && Bundle.main.bundleIdentifier != nil
    }

    var config: NetworkAlertConfig {
        let d = UserDefaults.standard
        return NetworkAlertConfig(
            notifyConnectionChange: d.bool(forKey: "notifyConnectionChange"),
            notifyPublicIPChange: d.bool(forKey: "notifyPublicIPChange"),
            notifyVPNDrop: d.bool(forKey: "notifyVPNDrop")
        )
    }

    /// Requests user authorization ONLY when explicitly triggered by enabling
    /// a notification toggle in Settings.
    func requestAuthorizationIfNeeded() async -> Bool {
        guard Self.canUseNotificationCenter else { return false }
        ensureDelegate()
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional:
            return true
        case .notDetermined:
            do {
                return try await center.requestAuthorization(options: [.alert, .sound])
            } catch {
                Self.log.warning("notification auth failed: \(error.localizedDescription, privacy: .public)")
                return false
            }
        case .denied:
            return false
        @unknown default:
            return false
        }
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        guard Self.canUseNotificationCenter else { return .notDetermined }
        return await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    func observeConnection(satisfied: Bool, bearer: NetworkBearer, at now: Date = Date()) {
        if let event = evaluator.evaluateConnection(
            satisfied: satisfied, bearer: bearer, config: config, at: now
        ) {
            post(event)
        }
    }

    func observePublicIP(_ ip: String?) {
        if let event = evaluator.evaluatePublicIP(ip, config: config) {
            post(event)
        }
    }

    func observeVPN(activeInterface: String?, networkSatisfied: Bool, at now: Date = Date()) {
        if let event = evaluator.evaluateVPN(
            activeInterface: activeInterface,
            networkSatisfied: networkSatisfied,
            config: config,
            at: now
        ) {
            post(event)
        }
    }

    private func post(_ event: NetworkAlertEvent) {
        guard Self.canUseNotificationCenter else { return }
        ensureDelegate()
        let content = UNMutableNotificationContent()
        content.sound = .default

        switch event {
        case .disconnected:
            content.title = String(localized: "Network Disconnected")
            content.body = String(localized: "Internet connection is offline.")
        case .reconnected(let bearer):
            content.title = String(localized: "Network Reconnected")
            content.body = String(
                format: String(localized: "Connected via %@."),
                Self.localizedBearer(bearer)
            )
        case .publicIPChanged(let old, let new):
            content.title = String(localized: "Public IP Changed")
            content.body = String(
                format: String(localized: "%@ → %@"),
                old, new
            )
        case .vpnDisconnected(let iface):
            content.title = String(localized: "VPN Disconnected")
            content.body = String(
                format: String(localized: "Tunnel %@ is no longer active."),
                iface
            )
        }

        let request = UNNotificationRequest(
            identifier: "netisland.\(UUID().uuidString)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(request) { error in
            if let error {
                Self.log.warning("notification post failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private static func localizedBearer(_ bearer: NetworkBearer) -> String {
        switch bearer {
        case .wifi: return String(localized: "Wi-Fi")
        case .ethernet: return String(localized: "Ethernet")
        case .cellular5G: return String(localized: "5G Hotspot")
        case .offline: return String(localized: "Offline")
        case .other: return String(localized: "Network")
        }
    }
}
