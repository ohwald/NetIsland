@preconcurrency import ActivityKit
import Foundation

/// App-side twin of the widget extension's ActivityAttributes: the system
/// matches activities to the rendering extension by type name, and the
/// ContentState travels as Codable JSON — the two declarations must stay
/// field-identical (see ActivityKit/NetSpeedActivityWidget.swift).
nonisolated struct LiveNetSpeedAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var down: String
        var up: String
        var unit: String
        var offline: Bool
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
    private nonisolated(unsafe) static var retryTask: Task<Void, Never>?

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
        guard activity == nil else { return }
        endStaleActivities()
        let attributes = LiveNetSpeedAttributes(interfaceName: "—")
        let state = LiveNetSpeedAttributes.ContentState(
            down: "0.0", up: "0.0", unit: "K", offline: false
        )
        do {
            activity = try Activity.request(
                attributes: attributes,
                content: .init(state: state, staleDate: nil)
            )
        } catch let error as ActivityAuthorizationError {
            // unsupportedTarget is opaque alone; the system's own reason and
            // recovery text name the actual gate (27.3).
            print("ISLAND activity request failed: \(error) — " +
                "reason: \(error.failureReason ?? "none"), " +
                "recovery: \(error.recoverySuggestion ?? "none")")
            scheduleActivationRetry()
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

    /// After every rebuild chronod drops its renderer record and requests
    /// fail until its async pipeline re-caches the descriptors — observed
    /// to take tens of minutes. Keep asking while the toggle is on; the
    /// pill comes alive the moment the gate opens, then updates at 1 Hz.
    private static func scheduleActivationRetry() {
        retryTask?.cancel()
        retryTask = Task { @MainActor in
            var attempts = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(15))
                if Task.isCancelled { return }
                guard activity == nil else { return }
                attempts += 1
                do {
                    let attributes = LiveNetSpeedAttributes(interfaceName: "—")
                    let state = LiveNetSpeedAttributes.ContentState(
                        down: "0.0", up: "0.0", unit: "K", offline: false
                    )
                    activity = try Activity.request(
                        attributes: attributes,
                        content: .init(state: state, staleDate: nil)
                    )
                    print("ISLAND activity request succeeded on retry \(attempts)")
                    return
                } catch {
                    if attempts == 1 || attempts % 20 == 0 {
                        print("ISLAND activity retry \(attempts) failed: \(error)")
                    }
                }
            }
        }
    }

    private static func update(down: String, up: String, unit: String, offline: Bool) {
        let box = ActivityBox(activity: activity)
        Task { @MainActor in
            guard let activity = box.activity else { return }
            let state = LiveNetSpeedAttributes.ContentState(
                down: down, up: up, unit: unit, offline: offline
            )
            await activity.update(
                ActivityContent(state: state, staleDate: nil)
            )
        }
    }

    private static func deactivate() {
        retryTask?.cancel()
        retryTask = nil
        let box = ActivityBox(activity: activity)
        Task { @MainActor in
            guard let running = box.activity else { return }
            await running.end(nil, dismissalPolicy: .immediate)
        }
        activity = nil
    }
}
