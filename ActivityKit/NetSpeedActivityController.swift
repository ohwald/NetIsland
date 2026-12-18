@preconcurrency import ActivityKit
import Foundation

/// App-side twin of the widget extension's ActivityAttributes: the system
/// matches activities to the rendering extension by type name, and the
/// ContentState travels as Codable JSON — the two declarations must stay
/// field-identical (see ActivityKit/NetSpeedActivityWidget.swift).
/// The state carries the whole island card (S-040): the compact pill reads
/// down/up/unit; the expanded dropdown card reads the rest.
nonisolated struct LiveNetSpeedAttributes: ActivityAttributes {
    /// The expanded dropdown card (S-040). OPTIONAL on purpose: WidgetKit
    /// re-decodes archived activities with the CURRENT extension code, and
    /// a required new key makes pre-card archives fail to decode — the
    /// whole pill then renders nothing. An optional field decodes as nil
    /// for those, and the views fall back to the compact readout.
    struct Card: Codable, Hashable {
        var graphDown: [Int]
        var graphUp: [Int]
        var peak: String
        var rows: [Row]
        var totalDown: String
        var totalUp: String
        var publicIP: String
        var region: String
        var mac: String
        var ipv6: String
        var connected: Bool
    }

    struct Row: Codable, Hashable {
        var name: String
        var badge: String
        var ip: String
        var down: String
        var up: String
        var unit: String
    }

    struct ContentState: Codable, Hashable {
        var down: String
        var up: String
        var unit: String
        var offline: Bool
        var card: Card?
    }
    var interfaceName: String
}

/// App-side driver of the system Live Activity: requests it when the user
/// enables the system island (macOS 27.3+ required), pushes each 1 Hz
/// snapshot through SystemIslandHook.update, and ends it on quit or toggle.
/// Compiled only by build.sh when the SDK supports Mac Live Activities.
@MainActor @available(macOS 27.3, *)
enum SystemIslandActivity {
    private struct ActivityBox: @unchecked Sendable {
        // Main-thread-only by design: the box exists so the update/end
        // Tasks can hold the reference without a sending error.
        let activity: Activity<LiveNetSpeedAttributes>?
    }

    private nonisolated(unsafe) static var activity: Activity<LiveNetSpeedAttributes>?

    /// The ActivityKit overlay's install hook — see ActivityKit/README.md.
    static func install() {
        SystemIslandHook.activate = { activate() }
        SystemIslandHook.update = { snapshot in update(snapshot) }
        SystemIslandHook.deactivate = { deactivate() }
        if UserDefaults.standard.bool(forKey: "systemIsland") { activate() }
    }

    private static func activate() {
        guard activity == nil else { return }
        endStaleActivities()
        let attributes = LiveNetSpeedAttributes(interfaceName: "—")
        let state = LiveNetSpeedAttributes.ContentState(
            down: "0.0", up: "0.0", unit: "KB/s", offline: false,
            card: nil
        )
        do {
            activity = try Activity.request(
                attributes: attributes,
                content: .init(state: state, staleDate: nil)
            )
        } catch let error as ActivityAuthorizationError {
            // unsupportedTarget is opaque alone; the system's own reason and
            // recovery text name the actual gate (27.3). No automatic
            // retry: each request attempt makes the system flash a loading
            // pill in the menu bar, and attempts do not open the gate —
            // the cache warms on its own schedule. The Settings toggle
            // (off/on) is the manual retry.
            print("ISLAND activity request failed: \(error) — " +
                "reason: \(error.failureReason ?? "none"), " +
                "recovery: \(error.recoverySuggestion ?? "none")")
        } catch {
            print("ISLAND activity request failed: \(error)")
        }
    }

    /// A killed process leaves its activity orphaned, and the system keeps
    /// rendering the last payload forever — a frozen, wrong readout. The
    /// system matches activities by app + attributes type, so any of our
    /// processes can end any past instance's leftovers before requesting.
    private static func endStaleActivities() {
        let stale = Activity<LiveNetSpeedAttributes>.activities
        print("ISLAND stale activities = \(stale.count)")
        for old in stale {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
        }
    }

    private static func update(_ snapshot: IslandCardSnapshot) {
        let box = ActivityBox(activity: activity)
        Task { @MainActor in
            guard let activity = box.activity else { return }
            let state = LiveNetSpeedAttributes.ContentState(
                down: snapshot.down,
                up: snapshot.up,
                unit: snapshot.unit,
                offline: snapshot.offline,
                card: LiveNetSpeedAttributes.Card(
                    graphDown: snapshot.graphDown,
                    graphUp: snapshot.graphUp,
                    peak: snapshot.peak,
                    rows: snapshot.rows.map {
                        LiveNetSpeedAttributes.Row(
                            name: $0.name, badge: $0.badge, ip: $0.ip,
                            down: $0.down, up: $0.up, unit: $0.unit)
                    },
                    totalDown: snapshot.totalDown,
                    totalUp: snapshot.totalUp,
                    publicIP: snapshot.publicIP,
                    region: snapshot.region,
                    mac: snapshot.mac,
                    ipv6: snapshot.ipv6,
                    connected: snapshot.connected
                )
            )
            await activity.update(
                ActivityContent(state: state, staleDate: nil)
            )
        }
    }

    private static func deactivate() {
        let box = ActivityBox(activity: activity)
        Task { @MainActor in
            guard let running = box.activity else { return }
            await running.end(nil, dismissalPolicy: .immediate)
        }
        activity = nil
    }
}
