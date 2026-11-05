import ActivityKit
import Foundation

/// App-side driver of the system Live Activity: requests it when the user
/// enables the system island (macOS 27.3+ required), pushes each 1 Hz
/// snapshot through SystemIslandHook.update, and ends it on quit or toggle.
/// Compiled only by build.sh when the SDK supports Mac Live Activities.
@MainActor
enum SystemIslandActivity {
    private static var activity: Activity<LiveNetSpeedAttributes>?

    /// The ActivityKit overlay's install hook — see ActivityKit/README.md.
    static func install() {
        SystemIslandHook.activate = { activate() }
        SystemIslandHook.update = { down, up, unit, offline in
            update(down: down, up: up, unit: unit, offline: offline)
        }
        SystemIslandHook.deactivate = { deactivate() }
        if UserDefaults.standard.bool(forKey: "systemIsland") { activate() }
    }

    private static func activate() {
        guard #available(macOS 27.3, *), activity == nil else { return }
        let attributes = LiveNetSpeedAttributes(interfaceName: "—")
        let state = LiveNetSpeedAttributes.ContentState(
            down: "0.0", up: "0.0", unit: "K", offline: false
        )
        do {
            activity = try Activity.request(
                attributes: attributes,
                content: .init(state: state, staleDate: nil)
            )
        } catch {
            print("ISLAND activity request failed: \(error)")
        }
    }

    private static func update(down: String, up: String, unit: String, offline: Bool) {
        guard #available(macOS 27.3, *), let activity else { return }
        let state = LiveNetSpeedAttributes.ContentState(
            down: down, up: up, unit: unit, offline: offline
        )
        Task {
            await activity.update(
                ActivityContent(state: state, staleDate: nil)
            )
        }
    }

    private static func deactivate() {
        guard let activity else { return }
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
        self.activity = nil
    }
}
